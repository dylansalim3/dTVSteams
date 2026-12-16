// Live probe: downloads the first episode of each source with the real
// DownloadManager and reports what landed on disk, so offline playback can be
// checked per source (e.g. with AVPlayer on macOS, which matches iOS).
//
// Hits the real sites, so it only runs when asked:
//   LIVE_PROBE=1 PROBE_OUT=/some/dir flutter test test/live/offline_download_probe_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/duboku/duboku_service.dart';
import 'package:dtvsteams/girigiri/girigiri_service.dart';
import 'package:dtvsteams/huarenok/huarenok_service.dart';
import 'package:dtvsteams/kazumi/kazumi_service.dart';
import 'package:dtvsteams/kkys20/kkys20_service.dart';
import 'package:dtvsteams/kubb/kubb_service.dart';
import 'package:dtvsteams/nunuyy/nunuyy_service.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/local_hls_server.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/xiaobao/xiaobao_service.dart';
import 'package:dtvsteams/xifanacg/xifanacg_service.dart';

typedef _Sample = ({String showId, String id, String title, String partLabel, String partUrl, String streamUrl});

/// Walks home sections → details until an item with episodes is found.
Future<_Sample> _firstEpisode<I, D>({
  required String showId,
  required String idPrefix,
  required Future<List<dynamic>> Function() home,
  required String Function(dynamic item) itemId,
  required Future<dynamic> Function(String id) detail,
  required List<dynamic> Function(dynamic detail) groups,
  required List<dynamic> Function(dynamic group) episodes,
  required String Function(dynamic ep) label,
  required String Function(dynamic ep) partUrl,
  String Function(dynamic ep)? streamUrl,
}) async {
  final sections = await home();
  Object? lastErr;
  for (final s in sections) {
    for (final item in (s.items as List).take(3)) {
      try {
        final d = await detail(itemId(item));
        for (final g in groups(d)) {
          final eps = episodes(g);
          if (eps.isEmpty) continue;
          final ep = eps.first;
          return (
            showId: showId,
            id: '$idPrefix${d.id}',
            title: d.title as String,
            partLabel: label(ep),
            partUrl: partUrl(ep),
            streamUrl: streamUrl?.call(ep) ?? '',
          );
        }
      } catch (e) {
        lastErr = e;
      }
    }
  }
  throw StateError('no episode found for $showId ($lastErr)');
}

final Map<String, Future<_Sample> Function()> _sources = {
  'kubb': () => _firstEpisode(
    showId: 'kubb',
    idPrefix: '',
    home: () => KubbService().fetchHome(),
    itemId: (i) => i.key,
    detail: (id) => KubbService().fetchDetail(id),
    groups: (d) => d.languageGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.name,
    partUrl: (e) => KubbService.playUrl(e.key),
  ),
  'xiaobao': () => _firstEpisode(
    showId: 'xiaobao',
    idPrefix: 'xbtv_',
    home: () => XiaobaoService().fetchHome(),
    itemId: (i) => i.id,
    detail: (id) => XiaobaoService().fetchDetail(id),
    groups: (d) => d.sourceGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.label,
    partUrl: (e) => XiaobaoService.playUrl(e.playPath),
  ),
  'nunuyy': () => _firstEpisode(
    showId: 'nunuyy',
    idPrefix: 'nnvod_',
    home: () => NunuyyService().fetchHome(),
    itemId: (i) => i.id,
    detail: (id) => NunuyyService().fetchDetail(id),
    groups: (d) => d.sourceGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.label,
    partUrl: (e) => NunuyyService.playApiUrl(e.playPath),
  ),
  'huarenok': () => _firstEpisode(
    showId: 'huarenok',
    idPrefix: 'hrok_',
    home: () => HuarenokService().fetchHome(),
    itemId: (i) => i.id,
    detail: (id) => HuarenokService().fetchDetail(id),
    groups: (d) => d.sourceGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.label,
    partUrl: (e) => HuarenokService.playPageUrl(e.playPath),
  ),
  'kkys20': () => _firstEpisode(
    showId: 'kkys20',
    idPrefix: 'kkys_',
    home: () => Kkys20Service().fetchHome(),
    itemId: (i) => i.id,
    detail: (id) => Kkys20Service().fetchDetail(id),
    groups: (d) => d.sourceGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.label,
    partUrl: (e) => Kkys20Service.playUrl(e.playPath),
  ),
  'dbku': () => _firstEpisode(
    showId: 'dbku',
    idPrefix: 'dbku_',
    home: () => DubokuService().fetchHome(),
    itemId: (i) => i.id,
    detail: (id) => DubokuService().fetchDetail(id),
    groups: (d) => d.sourceGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.label,
    partUrl: (e) => DubokuService.playUrl(e.playPath),
  ),
  'kazumi': () => _firstEpisode(
    showId: 'kazumi',
    idPrefix: 'kzmi_',
    home: () => KazumiService().fetchHome(),
    itemId: (i) => i.id,
    detail: (id) => KazumiService().fetchDetail(id),
    groups: (d) => d.sourceGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.label,
    partUrl: (e) => e.playPath,
    streamUrl: (e) => (e.playPath as String).startsWith('http') ? e.playPath : '',
  ),
  'girigiri': () => _firstEpisode(
    showId: 'girigiri',
    idPrefix: 'giri_',
    home: () => GirigiriService().fetchHome(),
    itemId: (i) => i.id,
    detail: (id) => GirigiriService().fetchDetail(id),
    groups: (d) => d.sourceGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.label,
    partUrl: (e) => e.playPath,
    streamUrl: (e) => (e.playPath as String).startsWith('http') ? e.playPath : '',
  ),
  'xifanacg': () => _firstEpisode(
    showId: 'xifanacg',
    idPrefix: 'xfan_',
    home: () => XifanacgService().fetchHome(),
    itemId: (i) => i.id,
    detail: (id) => XifanacgService().fetchDetail(id),
    groups: (d) => d.sourceGroups,
    episodes: (g) => g.episodes,
    label: (e) => e.label,
    partUrl: (e) => XifanacgService.playPathUrl(e.playPath),
  ),
};

/// Logs failed requests so a broken source shows which URL failed and why.
class _LoggingClient extends http.BaseClient {
  final http.Client _inner = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final res = await _inner.send(request);
    if (res.statusCode >= 400) {
      // ignore: avoid_print
      print('HTTP ${res.statusCode} ${request.method} ${request.url} headers=${request.headers}');
    }
    return res;
  }

  @override
  void close() => _inner.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding stubs HttpClient to fail every request; this probe needs
  // the real network.
  HttpOverrides.global = null;
  final live = Platform.environment['LIVE_PROBE'] != null;
  final only = Platform.environment['PROBE_SOURCES']?.split(',').toSet();
  final out = Directory(Platform.environment['PROBE_OUT'] ?? Directory.systemTemp.createTempSync('probe').path)
    ..createSync(recursive: true);
  final maxBytes = int.tryParse(Platform.environment['PROBE_MAX_BYTES'] ?? '') ?? 6 * 1024 * 1024;

  for (final entry in _sources.entries) {
    if (only != null && !only.contains(entry.key)) continue;
    test(
      'download probe: ${entry.key}',
      () async {
        final dir = Directory('${out.path}/${entry.key}')..createSync(recursive: true);
        SettingsManager().resetForTesting();
        DownloadManager().clearForTesting();
        DownloadManager().setDirectoryForTesting(dir.path);
        final report = <String, Object?>{'source': entry.key};
        try {
          final s = await entry.value().timeout(const Duration(seconds: 60));
          report.addAll({'title': s.title, 'part': s.partLabel, 'partUrl': s.partUrl});
          final episode = CatalogEpisode(
            id: s.id,
            title: s.title,
            date: '2026',
            url: '',
            showId: s.showId,
            showName: s.showId,
            parts: [CatalogPart(label: s.partLabel, url: s.partUrl, streamUrl: s.streamUrl)],
          );
          final ok = await DownloadManager()
              .startDownload(
                episode,
                episode.parts.first,
                maxBytes: maxBytes,
                retryDelay: Duration.zero,
                client: _LoggingClient(),
              )
              .timeout(const Duration(minutes: 4));
          final item = DownloadManager().items.values.firstOrNull;
          report['ok'] = ok;
          report['status'] = item?.status.name;
          report['error'] = item?.error;
          final path = item?.localFilePath ?? '';
          report['path'] = path;
          final f = File(path);
          if (path.isNotEmpty && f.existsSync()) {
            final head = f.openSync().readSync(16);
            report['size'] = f.lengthSync();
            report['head'] = head.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
            report['isPlaylist'] = DownloadManager.isHlsPlaylistFile(f);
            report['isTs'] = LocalHlsServer.looksLikeMpegTs(f);
          }
        } catch (e) {
          report['exception'] = '$e';
        }
        File('${dir.path}/report.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
        // ignore: avoid_print
        print('PROBE ${jsonEncode(report)}');
      },
      skip: !live,
      timeout: const Timeout(Duration(minutes: 6)),
    );
  }
}
