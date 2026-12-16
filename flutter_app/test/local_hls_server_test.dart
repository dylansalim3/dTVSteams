import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/local_hls_server.dart';

/// Builds a 188-byte TS packet. When [pts] is given the packet starts a
/// video PES carrying that PTS.
List<int> _packet(int pid, {bool pusi = false, int? pts}) {
  final p = Uint8List(188)..fillRange(0, 188, 0xff);
  p[0] = 0x47;
  p[1] = (pusi ? 0x40 : 0) | ((pid >> 8) & 0x1f);
  p[2] = pid & 0xff;
  p[3] = 0x10; // payload only
  if (pts != null) {
    final pes = [
      0,
      0,
      1,
      0xE0,
      0,
      0,
      0x80,
      0x80,
      5,
      0x21 | ((pts >> 29) & 0x0e),
      (pts >> 22) & 0xff,
      ((pts >> 14) & 0xfe) | 1,
      (pts >> 7) & 0xff,
      ((pts << 1) & 0xfe) | 1,
    ];
    p.setRange(4, 4 + pes.length, pes);
  } else if (pid == 0) {
    p[4] = 0;
  }
  return p;
}

/// One HLS-style segment: PAT, PMT, then [frames] video frames at 25fps.
List<int> _segment(int startPts, int frames) {
  final out = <int>[..._packet(0, pusi: true), ..._packet(0x1000, pusi: true)];
  for (var f = 0; f < frames; f++) {
    out.addAll(_packet(0x100, pusi: true, pts: startPts + f * 3600));
    out.addAll(_packet(0x100));
  }
  return out;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('hls_idx'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('indexes concatenated HLS segments into byte-range segments', () {
    // Six 2s segments (50 frames each) -> grouped into 4s segments.
    final bytes = <int>[];
    final starts = <int>[];
    for (var s = 0; s < 6; s++) {
      starts.add(bytes.length);
      bytes.addAll(_segment(126000 + s * 180000, 50));
    }
    final f = File('${dir.path}/a.ts')..writeAsBytesSync(bytes);

    final segs = indexTsFile(f.path);
    expect(segs.length, 3);
    expect(segs.map((s) => s.offset).toList(), [starts[0], starts[2], starts[4]]);
    expect(segs.fold<int>(0, (a, s) => a + s.length), bytes.length);
    for (final s in segs) {
      expect(s.duration, closeTo(4.0, 0.001));
      expect(s.discontinuity, isFalse);
    }

    final m3u8 = buildByteRangePlaylist(segs, mediaUri: 'media.ts');
    expect(m3u8, contains('#EXT-X-TARGETDURATION:4'));
    expect(m3u8, contains('#EXT-X-BYTERANGE:${segs[1].length}@${segs[1].offset}'));
    expect(m3u8.trim().endsWith('#EXT-X-ENDLIST'), isTrue);
  });

  test('marks timestamp jumps as discontinuities', () {
    final bytes = [..._segment(0, 100), ..._segment(90000 * 3600, 100)];
    final f = File('${dir.path}/b.ts')..writeAsBytesSync(bytes);
    final segs = indexTsFile(f.path);
    expect(segs.length, 2);
    expect(segs[0].duration, closeTo(4.0, 0.001));
    expect(segs[1].discontinuity, isTrue);
  });

  test('skips leading garbage before the first sync byte', () {
    final bytes = [1, 2, 3, ..._segment(0, 100)];
    final f = File('${dir.path}/c.ts')..writeAsBytesSync(bytes);
    final segs = indexTsFile(f.path);
    expect(segs.first.offset, 3);
    expect(segs.first.length, bytes.length - 3);
  });

  test('serves playlist and byte ranges over loopback', () async {
    final bytes = [for (var s = 0; s < 4; s++) ..._segment(s * 180000, 50)];
    final f = File('${dir.path}/d.ts')..writeAsBytesSync(bytes);
    final uri = await LocalHlsServer.instance.playlistUriFor(f);
    expect(uri.host, '127.0.0.1');

    final client = HttpClient();
    try {
      final pReq = await client.getUrl(uri);
      final pRes = await pReq.close();
      final body = await pRes.transform(const SystemEncoding().decoder).join();
      expect(pRes.statusCode, 200);
      expect(body, contains('#EXT-X-BYTERANGE'));

      final rReq = await client.getUrl(uri.resolve('media.ts'));
      rReq.headers.set(HttpHeaders.rangeHeader, 'bytes=188-375');
      final rRes = await rReq.close();
      final chunk = await rRes.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(rRes.statusCode, 206);
      expect(chunk, bytes.sublist(188, 376));
    } finally {
      client.close(force: true);
    }
  });

  test('detects MPEG-TS content regardless of extension', () {
    final ts = File('${dir.path}/a.mp4')..writeAsBytesSync([...List.filled(30, 0x89), ..._segment(0, 4)]);
    final mp4 = File('${dir.path}/b.mp4')
      ..writeAsBytesSync([0, 0, 0, 0x20, ...'ftypisom'.codeUnits, ...List.filled(1000, 0)]);
    expect(LocalHlsServer.looksLikeMpegTs(ts), isTrue);
    expect(LocalHlsServer.looksLikeMpegTs(mp4), isFalse);
  });

  test('flags downloads that saved an HLS playlist instead of video', () {
    final playlist = File('${dir.path}/p.mp4')
      ..writeAsStringSync('#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\nhttps://cdn.example/seg0.ts\n');
    final video = File('${dir.path}/v.ts')..writeAsBytesSync(_segment(0, 4));
    expect(DownloadManager.isHlsPlaylistFile(playlist), isTrue);
    expect(DownloadManager.isHlsPlaylistFile(video), isFalse);
  });
}
