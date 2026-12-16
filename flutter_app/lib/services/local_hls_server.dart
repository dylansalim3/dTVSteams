import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Plays downloaded MPEG-TS (`.ts`) files on Apple platforms.
///
/// AVPlayer (behind `video_player` on iOS/macOS) cannot open a raw `.ts`
/// file, so offline HLS downloads (segments concatenated into one `.ts`)
/// fail to initialise and the player falls back to streaming. AVPlayer does
/// play HLS, so we index the `.ts` into a VOD playlist of
/// `#EXT-X-BYTERANGE` segments and serve both over a loopback HTTP server.
class LocalHlsServer {
  LocalHlsServer._();
  static final LocalHlsServer instance = LocalHlsServer._();

  /// Whether a local file must be routed through this server to be playable.
  ///
  /// Checks the bytes, not only the extension: older downloads of HLS
  /// streams whose URL lacked `.m3u8` were saved as `.mp4` but hold MPEG-TS.
  static bool needsLocalHls(File file) {
    if (!(Platform.isIOS || Platform.isMacOS)) return false;
    if (file.path.toLowerCase().endsWith('.ts')) return true;
    return looksLikeMpegTs(file);
  }

  /// True when [file] starts with MPEG-TS packets (sync byte 0x47 every 188
  /// bytes), allowing a short junk prefix such as a fake image header.
  static bool looksLikeMpegTs(File file) {
    try {
      final raf = file.openSync();
      try {
        final head = raf.readSync(_tsPacket * 8);
        for (var start = 0; start < _tsPacket && start + _tsPacket * 3 <= head.length; start++) {
          if (head[start] == 0x47 && head[start + _tsPacket] == 0x47 && head[start + _tsPacket * 2] == 0x47) {
            return true;
          }
        }
        return false;
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  HttpServer? _server;
  Future<HttpServer>? _starting;
  final Map<String, String> _pathById = {};
  final Map<String, String> _playlistById = {};

  /// Returns a loopback `http://127.0.0.1:<port>/hls/<id>/index.m3u8` URL
  /// that plays [file]. Indexing a large file takes a moment the first time;
  /// the result is cached by file name and size.
  Future<Uri> playlistUriFor(File file) async {
    final server = await _ensureServer();
    final playlist = await _loadOrBuildPlaylist(file);
    final id = _idFor(file.path);
    _pathById[id] = file.path;
    _playlistById[id] = playlist;
    return Uri.parse('http://${InternetAddress.loopbackIPv4.address}:${server.port}/hls/$id/index.m3u8');
  }

  String _idFor(String path) {
    for (final e in _pathById.entries) {
      if (e.value == path) return e.key;
    }
    return '${_pathById.length + 1}${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
  }

  Future<HttpServer> _ensureServer() {
    final existing = _server;
    if (existing != null) return Future.value(existing);
    return _starting ??= () async {
      try {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen(_handle, onError: (Object e) => debugPrint('LocalHlsServer error: $e'));
        _server = server;
        return server;
      } finally {
        _starting = null;
      }
    }();
  }

  Future<String> _loadOrBuildPlaylist(File file) async {
    final size = await file.length();
    final name = file.path.split(Platform.pathSeparator).last;
    File? cacheFile;
    try {
      final tmp = await getTemporaryDirectory();
      final dir = Directory('${tmp.path}/hls_index');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final safe = name.replaceAll(RegExp(r'[^\w\-.]'), '_');
      cacheFile = File('${dir.path}/${safe.hashCode.toRadixString(16)}_${name.hashCode.toRadixString(16)}_$size.m3u8');
      if (cacheFile.existsSync()) {
        final cached = await cacheFile.readAsString();
        if (cached.startsWith('#EXTM3U') && cached.contains('#EXT-X-ENDLIST')) return cached;
      }
    } catch (e) {
      debugPrint('LocalHlsServer cache unavailable: $e');
      cacheFile = null;
    }

    final path = file.path;
    final segments = await Isolate.run(() => indexTsFile(path));
    final playlist = buildByteRangePlaylist(segments, mediaUri: 'media.ts');
    try {
      await cacheFile?.writeAsString(playlist, flush: true);
    } catch (_) {}
    return playlist;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final seg = req.uri.pathSegments;
      if (seg.length != 3 || seg[0] != 'hls') {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      final id = seg[1];
      if (seg[2] == 'index.m3u8') {
        final playlist = _playlistById[id];
        if (playlist == null) {
          res.statusCode = HttpStatus.notFound;
          return;
        }
        res.headers.contentType = ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8');
        res.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
        if (req.method != 'HEAD') res.write(playlist);
        return;
      }
      if (seg[2] == 'media.ts') {
        final path = _pathById[id];
        final f = path == null ? null : File(path);
        if (f == null || !f.existsSync()) {
          res.statusCode = HttpStatus.notFound;
          return;
        }
        await _serveFile(req, f);
        return;
      }
      res.statusCode = HttpStatus.notFound;
    } catch (e) {
      debugPrint('LocalHlsServer request failed: $e');
      try {
        res.statusCode = HttpStatus.internalServerError;
      } catch (_) {}
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> _serveFile(HttpRequest req, File f) async {
    final res = req.response;
    final len = f.lengthSync();
    res.headers.contentType = ContentType('video', 'mp2t');
    res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

    var start = 0;
    var end = len - 1;
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final m = range == null ? null : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
    if (m != null) {
      final a = m.group(1)!;
      final b = m.group(2)!;
      if (a.isEmpty && b.isNotEmpty) {
        start = math.max(0, len - int.parse(b));
      } else {
        start = a.isEmpty ? 0 : int.parse(a);
        if (b.isNotEmpty) end = math.min(int.parse(b), len - 1);
      }
      if (start > end || start >= len) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$len');
        return;
      }
      res.statusCode = HttpStatus.partialContent;
      res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$len');
    }
    res.contentLength = end - start + 1;
    if (req.method == 'HEAD') return;
    await res.addStream(f.openRead(start, end + 1));
  }
}

/// One byte range of a `.ts` file exposed as an HLS media segment.
class TsSegment {
  final int offset;
  final int length;
  final double duration;
  final bool discontinuity;
  const TsSegment(this.offset, this.length, this.duration, {this.discontinuity = false});
}

String buildByteRangePlaylist(List<TsSegment> segments, {required String mediaUri}) {
  var target = 1;
  for (final s in segments) {
    target = math.max(target, s.duration.ceil());
  }
  final b = StringBuffer()
    ..writeln('#EXTM3U')
    ..writeln('#EXT-X-VERSION:4')
    ..writeln('#EXT-X-PLAYLIST-TYPE:VOD')
    ..writeln('#EXT-X-TARGETDURATION:$target')
    ..writeln('#EXT-X-MEDIA-SEQUENCE:0');
  for (final s in segments) {
    if (s.discontinuity) b.writeln('#EXT-X-DISCONTINUITY');
    b
      ..writeln('#EXTINF:${s.duration.toStringAsFixed(3)},')
      ..writeln('#EXT-X-BYTERANGE:${s.length}@${s.offset}')
      ..writeln(mediaUri);
  }
  b.writeln('#EXT-X-ENDLIST');
  return b.toString();
}

const int _tsPacket = 188;
const int _ptsWrap = 1 << 33;

/// Scans an MPEG-TS file and splits it into HLS segments.
///
/// A downloaded HLS stream is its segments laid end to end, and each original
/// segment starts with a PAT packet, so segments are cut at PAT packets
/// (grouped to at least [minSegmentSeconds]). Durations come from the PES
/// presentation timestamps of the video stream (audio when there is none).
List<TsSegment> indexTsFile(String path, {double minSegmentSeconds = 4}) {
  final raf = File(path).openSync();
  try {
    final fileLen = raf.lengthSync();
    final buf = Uint8List(_tsPacket * 8192);

    final patOffsets = <int>[];
    final pesOffsets = <int, List<int>>{};
    final pesPts = <int, List<int>>{};
    int? videoPid;
    int? firstPesPid;

    var pos = 0;
    var dataStart = -1;
    while (pos + _tsPacket <= fileLen) {
      raf.setPositionSync(pos);
      final n = raf.readIntoSync(buf);
      if (n < _tsPacket) break;
      var i = 0;
      while (i + _tsPacket <= n) {
        if (buf[i] != 0x47 || (i + _tsPacket < n && buf[i + _tsPacket] != 0x47)) {
          // Lost sync: advance one byte until two packets line up.
          i++;
          continue;
        }
        final abs = pos + i;
        if (dataStart < 0) dataStart = abs;
        final b1 = buf[i + 1];
        final pid = ((b1 & 0x1f) << 8) | buf[i + 2];
        final pusi = (b1 & 0x40) != 0;
        final afc = (buf[i + 3] >> 4) & 0x3;
        if (pusi) {
          if (pid == 0) {
            patOffsets.add(abs);
          } else if (afc & 0x1 != 0) {
            var p = i + 4;
            if (afc & 0x2 != 0) p += 1 + buf[i + 4];
            if (p + 14 <= i + _tsPacket && buf[p] == 0 && buf[p + 1] == 0 && buf[p + 2] == 1) {
              final streamId = buf[p + 3];
              final isVideo = streamId >= 0xE0 && streamId <= 0xEF;
              final isAudio = streamId >= 0xC0 && streamId <= 0xDF || streamId == 0xBD;
              if (isVideo || isAudio) {
                if (isVideo) videoPid ??= pid;
                firstPesPid ??= pid;
                if ((buf[p + 7] & 0x80) != 0) {
                  final pts =
                      ((buf[p + 9] >> 1) & 0x07) << 30 |
                      buf[p + 10] << 22 |
                      (buf[p + 11] >> 1) << 15 |
                      buf[p + 12] << 7 |
                      (buf[p + 13] >> 1);
                  (pesOffsets[pid] ??= <int>[]).add(abs);
                  (pesPts[pid] ??= <int>[]).add(pts);
                }
              }
            }
          }
        }
        i += _tsPacket;
      }
      if (i == 0) i = 1;
      pos += i;
    }

    if (dataStart < 0) return const [];
    final timingPid = videoPid ?? firstPesPid;
    final offs = timingPid == null ? const <int>[] : pesOffsets[timingPid]!;
    final rawPts = timingPid == null ? const <int>[] : pesPts[timingPid]!;
    if (offs.isEmpty) {
      return [TsSegment(dataStart, fileLen - dataStart, 1.0)];
    }

    // Unwrap 33-bit PTS rollover.
    final pts = List<int>.filled(rawPts.length, 0);
    var wrap = 0;
    for (var k = 0; k < rawPts.length; k++) {
      if (k > 0 && rawPts[k] + wrap - pts[k - 1] < -(_ptsWrap >> 1)) wrap += _ptsWrap;
      pts[k] = rawPts[k] + wrap;
    }

    // Typical frame interval, used to close each segment's last frame.
    var frame = 3600; // 40ms @ 90kHz
    for (var k = 1; k < math.min(pts.length, 200); k++) {
      final d = pts[k] - pts[k - 1];
      if (d > 0 && d < frame) frame = d;
    }

    // Candidate cut points: original segment starts (PAT packets).
    final cuts = <int>[dataStart];
    for (final o in patOffsets) {
      if (o > cuts.last) cuts.add(o);
    }

    // Per candidate: index range into the PES list.
    final starts = <int>[];
    var k = 0;
    for (final c in cuts) {
      while (k < offs.length && offs[k] < c) {
        k++;
      }
      starts.add(k);
    }

    int minPts(int from, int to) {
      var v = pts[from];
      for (var j = from + 1; j < to; j++) {
        if (pts[j] < v) v = pts[j];
      }
      return v;
    }

    int maxPts(int from, int to) {
      var v = pts[from];
      for (var j = from + 1; j < to; j++) {
        if (pts[j] > v) v = pts[j];
      }
      return v;
    }

    // Group candidate cuts into segments of at least minSegmentSeconds.
    final minTicks = (minSegmentSeconds * 90000).round();
    final chosen = <int>[0];
    for (var c = 1; c < cuts.length; c++) {
      final prev = chosen.last;
      final a = starts[prev];
      final b = starts[c];
      if (b <= a) continue; // no frames since last cut
      if (b >= pts.length) break; // trailing data without frames
      final span = pts[b] - minPts(a, b);
      if (span >= minTicks || span < 0) chosen.add(c);
    }

    final out = <TsSegment>[];
    int? prevEnd;
    for (var s = 0; s < chosen.length; s++) {
      final c = chosen[s];
      final from = starts[c];
      final to = s + 1 < chosen.length ? starts[chosen[s + 1]] : pts.length;
      final byteStart = cuts[c];
      final byteEnd = s + 1 < chosen.length ? cuts[chosen[s + 1]] : fileLen;
      if (from >= to) continue;
      final lo = minPts(from, to);
      final hi = maxPts(from, to);
      var durTicks = hi - lo + frame;
      var disc = false;
      if (prevEnd != null) {
        final gap = lo - prevEnd;
        disc = gap < -frame || gap > 90000 * 5;
      }
      if (s + 1 < chosen.length) {
        final nextFrom = starts[chosen[s + 1]];
        final nextEnd = s + 2 < chosen.length ? starts[chosen[s + 2]] : pts.length;
        if (nextFrom < nextEnd) {
          final nextLo = minPts(nextFrom, nextEnd);
          final d = nextLo - lo;
          if (d > 0 && d <= durTicks + 90000 * 5) durTicks = math.max(d, frame);
        }
      }
      prevEnd = hi + frame;
      out.add(TsSegment(byteStart, byteEnd - byteStart, durTicks / 90000.0, discontinuity: disc));
    }
    if (out.isEmpty) return [TsSegment(dataStart, fileLen - dataStart, 1.0)];
    return out;
  } finally {
    raf.closeSync();
  }
}
