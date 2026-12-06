import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../catalog/parser.dart';
import '../catalog/show_channel.dart';
import '../duboku/duboku_service.dart';
import '../girigiri/girigiri_service.dart';
import '../huarenok/huarenok_service.dart';
import '../kazumi/kazumi_service.dart';
import '../kkys20/kkys20_service.dart';
import '../kubb/kubb_service.dart';
import '../nunuyy/nunuyy_service.dart';
import '../xiaobao/xiaobao_service.dart';
import '../xifanacg/xifanacg_service.dart';
import 'global_search_service.dart';

class TvCastPayload {
  final GlobalSearchSourceId source;
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String showId;
  final int partIndex;
  final int groupIndex;
  final String url;

  const TvCastPayload({
    required this.source,
    required this.id,
    this.title = '',
    this.detailUrl = '',
    this.posterUrl = '',
    this.showId = '',
    this.partIndex = 0,
    this.groupIndex = 0,
    this.url = '',
  });

  static const Map<String, GlobalSearchSourceId> _portalPrefixes = {
    'dbku_': GlobalSearchSourceId.duboku,
    'kubb_': GlobalSearchSourceId.kubb,
    'xbtv_': GlobalSearchSourceId.xiaobao,
    'nnvod_': GlobalSearchSourceId.nunuyy,
    'hrok_': GlobalSearchSourceId.huarenok,
    'kkys_': GlobalSearchSourceId.kkys20,
    'giri_': GlobalSearchSourceId.girigiri,
    'kzmi_': GlobalSearchSourceId.kazumi,
    'xfan_': GlobalSearchSourceId.xifanacg,
  };

  static (GlobalSearchSourceId, String)? detectPortalFromEpisode({
    String showId = '',
    String episodeId = '',
    String url = '',
  }) {
    final eid = episodeId.trim();
    final lowerEid = eid.toLowerCase();
    for (final entry in _portalPrefixes.entries) {
      if (lowerEid.startsWith(entry.key)) {
        return (entry.value, eid.substring(entry.key.length));
      }
    }
    final sid = showId.trim().toLowerCase();
    final portalFromShowId = switch (sid) {
      'dbku' || 'duboku' => GlobalSearchSourceId.duboku,
      'kubb' => GlobalSearchSourceId.kubb,
      'xiaobao' => GlobalSearchSourceId.xiaobao,
      'nunuyy' => GlobalSearchSourceId.nunuyy,
      'huarenok' => GlobalSearchSourceId.huarenok,
      'kkys20' => GlobalSearchSourceId.kkys20,
      'girigiri' => GlobalSearchSourceId.girigiri,
      'kazumi' => GlobalSearchSourceId.kazumi,
      'xifanacg' => GlobalSearchSourceId.xifanacg,
      _ => null,
    };
    if (portalFromShowId != null && eid.isNotEmpty) {
      return (portalFromShowId, eid);
    }
    final lowerUrl = url.trim().toLowerCase();
    if (lowerUrl.contains('dbku.tv') || lowerUrl.contains('dbkk.cc')) {
      final raw = DubokuService.extractVodId(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.duboku, raw);
    }
    if (lowerUrl.contains('kubb.tv')) {
      final raw = KubbService.extractVodKey(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.kubb, raw);
    }
    if (lowerUrl.contains('xiaobaotv.tv')) {
      final raw = XiaobaoService.extractVodId(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.xiaobao, raw);
    }
    if (lowerUrl.contains('nunuyy')) {
      final raw = NunuyyService.extractVodId(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.nunuyy, raw);
    }
    if (lowerUrl.contains('huarenok') || lowerUrl.contains('huavod')) {
      final raw = HuarenokService.extractVodId(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.huarenok, raw);
    }
    if (lowerUrl.contains('kkys20') || lowerUrl.contains('kekys')) {
      final raw = Kkys20Service.extractVodId(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.kkys20, raw);
    }
    if (lowerUrl.contains('girigiri')) {
      final raw = GirigiriService.extractVodId(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.girigiri, raw);
    }
    if (lowerUrl.contains('bgm.tv') || lowerUrl.contains('bangumi.tv')) {
      final raw = KazumiService.extractSubjectId(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.kazumi, raw);
    }
    if (lowerUrl.contains('xifanacg')) {
      final raw = XifanacgService.extractAnimeId(url);
      if (raw.isNotEmpty) return (GlobalSearchSourceId.xifanacg, raw);
    }
    return null;
  }

  factory TvCastPayload.fromCatalogEpisode(
    CatalogEpisode ep, {
    int partIndex = 0,
    int groupIndex = 0,
  }) {
    final safePart = partIndex < 0 ? 0 : partIndex;
    final safeGroup = groupIndex < 0 ? 0 : groupIndex;
    final portalMatch = detectPortalFromEpisode(
      showId: ep.showId,
      episodeId: ep.id,
      url: ep.url,
    );
    if (portalMatch != null) {
      return TvCastPayload(
        source: portalMatch.$1,
        id: portalMatch.$2,
        title: ep.title,
        detailUrl: ep.url,
        posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
        partIndex: safePart,
        groupIndex: safeGroup,
      );
    }
    final detectedShowId = ep.showId.isNotEmpty
        ? ep.showId
        : CatalogParser.detectShowId('${ep.title} ${ep.id}');
    return TvCastPayload(
      source: GlobalSearchSourceId.tv,
      id: ep.id,
      title: ep.title,
      posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
      showId: detectedShowId.isNotEmpty
          ? detectedShowId
          : ShowChannels.defaultChannel.id,
      partIndex: safePart,
      groupIndex: safeGroup,
      url: ep.url.isNotEmpty ? ep.url : ep.id,
    );
  }

  Map<String, dynamic> toJson() => {
        'source': source.id,
        'id': id,
        'title': title,
        'detailUrl': detailUrl,
        'posterUrl': posterUrl,
        'showId': showId,
        'partIndex': partIndex,
        'groupIndex': groupIndex,
        'url': url,
      };

  String buildWebUrl() {
    if (source == GlobalSearchSourceId.tv) {
      final targetChannel =
          showId.isNotEmpty ? showId : ShowChannels.defaultChannel.id;
      final epVal = Uri.encodeComponent(id.isNotEmpty ? id : url);
      final partNum = partIndex + 1;
      if (partNum > 1) {
        return 'https://dtvsteams.pages.dev/shows/${Uri.encodeComponent(targetChannel)}/watch?ep=$epVal&part=$partNum';
      }
      return 'https://dtvsteams.pages.dev/shows/${Uri.encodeComponent(targetChannel)}/watch?ep=$epVal';
    }
    final base = 'https://dtvsteams.pages.dev/${source.id}/v/${Uri.encodeComponent(id)}';
    final params = <String>[];
    if (groupIndex > 0) params.add('g=$groupIndex');
    if (partIndex > 0) params.add('part=${partIndex + 1}');
    return params.isEmpty ? base : '$base?${params.join('&')}';
  }

  GlobalSearchResultItem toGlobalSearchItem() {
    return GlobalSearchResultItem(
      source: source,
      id: id,
      title: title.isNotEmpty ? title : id,
      detailUrl: detailUrl,
      posterUrl: posterUrl,
      tvEpisode: source == GlobalSearchSourceId.tv ? toCatalogEpisode() : null,
    );
  }

  CatalogEpisode toCatalogEpisode() {
    final targetUrl = url.isNotEmpty ? url : (detailUrl.isNotEmpty ? detailUrl : id);
    final resolvedShowId = showId.isNotEmpty
        ? showId
        : CatalogParser.detectShowId('$title $targetUrl');
    final ch = ShowChannels.all.firstWhere(
      (c) => c.id == resolvedShowId,
      orElse: () => ShowChannels.defaultChannel,
    );
    for (final ep in ch.fallbackEpisodes) {
      if (ep.id == id || ep.url == targetUrl) {
        return ep;
      }
    }
    final partCount = partIndex + 1 < 1 ? 1 : partIndex + 1;
    final parts = List.generate(partCount, (i) {
      final pUrl = i == 0
          ? targetUrl
          : '${targetUrl.replaceFirst(RegExp(r'/+$'), '')}/${i + 1}/';
      return CatalogPart(label: 'Part ${i + 1}', url: pUrl);
    });
    final dateMatch = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(title);
    return CatalogEpisode(
      id: id.isNotEmpty ? id : targetUrl,
      title: title.isNotEmpty ? title : '${ch.name} 推播節目',
      date: dateMatch?.group(0) ?? '',
      url: targetUrl,
      showId: ch.id,
      showName: ch.name,
      poster: posterUrl,
      parts: parts,
    );
  }
}

class TvCastParser {
  static final RegExp _portalDetailRoute = RegExp(r'^/([a-z0-9]+)/v/([^/?#]+)');
  static final RegExp _tvWatchRoute = RegExp(r'^/shows/([^/]+)/watch');

  static GlobalSearchSourceId? _sourceFromId(String raw) {
    final clean = raw.trim().toLowerCase();
    if (clean == 'dbku') return GlobalSearchSourceId.duboku;
    for (final s in GlobalSearchSourceId.values) {
      if (s.id == clean) return s;
    }
    return null;
  }

  static Uri? normalizeAppUri(String rawInput) {
    final raw = rawInput.trim();
    if (raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return null;
    if (parsed.scheme.toLowerCase() == 'dtvsteams') {
      final wrapped = parsed.queryParameters['url']?.trim() ?? '';
      if (wrapped.isNotEmpty) {
        return Uri.tryParse(wrapped);
      }
      final host = parsed.host.trim();
      if (host.isEmpty ||
          host.toLowerCase() == 'dtvsteams.pages.dev' ||
          host.toLowerCase() == 'open') {
        return Uri(
          scheme: 'https',
          host: 'dtvsteams.pages.dev',
          path: parsed.path.isEmpty ? '/' : parsed.path,
          queryParameters: parsed.queryParameters.isEmpty ? null : parsed.queryParameters,
        );
      }
      // e.g. dtvsteams://duboku/v/123 -> https://dtvsteams.pages.dev/duboku/v/123
      final normalizedPath = '/$host${parsed.path.startsWith('/') ? parsed.path : '/${parsed.path}'}';
      return Uri(
        scheme: 'https',
        host: 'dtvsteams.pages.dev',
        path: normalizedPath,
        queryParameters: parsed.queryParameters.isEmpty ? null : parsed.queryParameters,
      );
    }
    return parsed;
  }

  static TvCastPayload? parseCastLink(
    String rawInput, {
    String titleOverride = '',
  }) {
    final raw = rawInput.trim();
    if (raw.isEmpty) return null;
    final uri = normalizeAppUri(raw);
    if (uri == null) return null;

    final path = uri.path;
    final query = uri.queryParameters;
    final parsedPart = int.tryParse(query['part'] ?? '');
    final partIndex = (parsedPart != null && parsedPart > 0) ? parsedPart - 1 : 0;
    final parsedGroup = int.tryParse(query['g'] ?? '');
    final groupIndex = (parsedGroup != null && parsedGroup >= 0) ? parsedGroup : 0;

    final portalMatch = _portalDetailRoute.firstMatch(path);
    if (portalMatch != null) {
      final source = _sourceFromId(portalMatch.group(1) ?? '');
      final id = Uri.decodeComponent(portalMatch.group(2) ?? '');
      if (source != null &&
          source != GlobalSearchSourceId.tv &&
          id.isNotEmpty) {
        return TvCastPayload(
          source: source,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : '${source.label} ($id)',
          partIndex: partIndex,
          groupIndex: groupIndex,
        );
      }
    }

    final tvWatchMatch = _tvWatchRoute.firstMatch(path);
    if (tvWatchMatch != null) {
      final showId = Uri.decodeComponent(tvWatchMatch.group(1) ?? '');
      final ep = (query['ep'] ?? '').trim();
      if (ep.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.tv,
          id: ep,
          title: titleOverride,
          showId: showId,
          partIndex: partIndex,
          url: ep,
        );
      }
    }

    final epParam = (query['ep'] ?? '').trim();
    if (epParam.isNotEmpty) {
      final portalFromEp = TvCastPayload.detectPortalFromEpisode(
        episodeId: epParam,
        url: epParam,
      );
      if (portalFromEp != null) {
        return TvCastPayload(
          source: portalFromEp.$1,
          id: portalFromEp.$2,
          title: titleOverride.isNotEmpty ? titleOverride : '${portalFromEp.$1.label} (${portalFromEp.$2})',
          partIndex: partIndex,
          groupIndex: groupIndex,
        );
      }
      final showParam = (query['show'] ?? '').trim();
      return TvCastPayload(
        source: GlobalSearchSourceId.tv,
        id: epParam,
        title: titleOverride,
        showId: showParam.isNotEmpty ? showParam : CatalogParser.detectShowId(epParam),
        partIndex: partIndex,
        url: epParam,
      );
    }

    // Do not misclassify internal app browse/search URLs (e.g. /girigiri/search?q=...)
    // as external provider VOD pages via substring matching below.
    if (uri.host.toLowerCase() == 'dtvsteams.pages.dev' ||
        raw.toLowerCase().startsWith('dtvsteams://')) {
      return null;
    }

    final lower = raw.toLowerCase();
    if (lower.contains('dbku.tv') || lower.contains('dbkk.cc')) {
      final id = DubokuService.extractVodId(raw);
      if (id.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.duboku,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : '獨播庫 ($id)',
          detailUrl: raw,
        );
      }
    }
    if (lower.contains('kubb.tv')) {
      final key = KubbService.extractVodKey(raw);
      if (key.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.kubb,
          id: key,
          title: titleOverride.isNotEmpty ? titleOverride : '酷播 ($key)',
        );
      }
    }
    if (lower.contains('xiaobaotv.tv')) {
      final id = XiaobaoService.extractVodId(raw);
      if (id.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.xiaobao,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : '小寶影院 ($id)',
          detailUrl: raw,
        );
      }
    }
    if (lower.contains('nunuyy')) {
      final id = NunuyyService.extractVodId(raw);
      if (id.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.nunuyy,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : '努努影院 ($id)',
          detailUrl: raw,
        );
      }
    }
    if (lower.contains('huarenok') || lower.contains('huavod')) {
      final id = HuarenokService.extractVodId(raw);
      if (id.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.huarenok,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : '華人影院 ($id)',
          detailUrl: raw,
        );
      }
    }
    if (lower.contains('kkys20') || lower.contains('kekys')) {
      final id = Kkys20Service.extractVodId(raw);
      if (id.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.kkys20,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : '可可影視 ($id)',
          detailUrl: raw,
        );
      }
    }
    if (lower.contains('girigiri')) {
      final id = GirigiriService.extractVodId(raw);
      if (id.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.girigiri,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : 'GiriGiri愛 ($id)',
          detailUrl: raw,
        );
      }
    }
    if (lower.contains('bgm.tv') || lower.contains('bangumi.tv')) {
      final id = KazumiService.extractSubjectId(raw);
      if (id.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.kazumi,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : 'Kazumi ($id)',
          detailUrl: raw,
        );
      }
    }
    if (lower.contains('xifanacg')) {
      final id = XifanacgService.extractAnimeId(raw);
      if (id.isNotEmpty) {
        return TvCastPayload(
          source: GlobalSearchSourceId.xifanacg,
          id: id,
          title: titleOverride.isNotEmpty ? titleOverride : '稀飯動漫 ($id)',
          detailUrl: raw,
        );
      }
    }
    if (lower.contains('srgoideas.com')) {
      return TvCastPayload(
        source: GlobalSearchSourceId.tv,
        id: raw,
        title: titleOverride,
        showId: CatalogParser.detectShowId(raw),
        partIndex: partIndex,
        url: raw,
      );
    }
    return null;
  }

  static TvCastPayload? parseCastJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final link = (decoded['link'] ?? '').toString().trim();
      final title = (decoded['title'] ?? '').toString().trim();
      if (link.isNotEmpty) {
        return parseCastLink(link, titleOverride: title);
      }
      final source = _sourceFromId((decoded['source'] ?? '').toString());
      if (source == null) return null;
      final id = (decoded['id'] ?? '').toString().trim();
      final url = (decoded['url'] ?? '').toString().trim();
      final detailUrl = (decoded['detailUrl'] ?? '').toString().trim();
      final effectiveId = id.isNotEmpty ? id : (url.isNotEmpty ? url : detailUrl);
      if (effectiveId.isEmpty) return null;
      final rawPart = decoded['partIndex'];
      final partIndex = rawPart is num ? (rawPart.toInt() < 0 ? 0 : rawPart.toInt()) : 0;
      final rawGroup = decoded['groupIndex'];
      final groupIndex = rawGroup is num ? (rawGroup.toInt() < 0 ? 0 : rawGroup.toInt()) : 0;
      return TvCastPayload(
        source: source,
        id: effectiveId,
        title: title,
        detailUrl: detailUrl,
        posterUrl: (decoded['posterUrl'] ?? '').toString().trim(),
        showId: (decoded['showId'] ?? '').toString().trim(),
        partIndex: partIndex,
        groupIndex: groupIndex,
        url: url,
      );
    } catch (_) {
      return null;
    }
  }
}

class TvCastTarget {
  final String host;
  final int port;
  final String name;

  const TvCastTarget({
    required this.host,
    this.port = TvCastReceiverService.defaultHttpPort,
    this.name = 'dTVSteams TV',
  });

  String get displayAddress => '$host:$port';
  String get baseUrl => 'http://$host:$port';

  Map<String, dynamic> toJson() => {
        'host': host,
        'port': port,
        'name': name,
      };

  factory TvCastTarget.fromJson(Map<String, dynamic> json) {
    return TvCastTarget(
      host: (json['host'] ?? '').toString().trim(),
      port: (json['port'] as num?)?.toInt() ?? TvCastReceiverService.defaultHttpPort,
      name: (json['name'] ?? 'dTVSteams TV').toString().trim(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TvCastTarget && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);
}

class TvCastSenderService {
  final http.Client? httpClient;

  static final List<TvCastTarget> _memorySavedTargets = [];

  TvCastSenderService({this.httpClient});

  static TvCastTarget? parseManualAddress(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;
    final withScheme = trimmed.contains('://') ? trimmed : 'http://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.isEmpty) return null;
    final port = uri.hasPort ? uri.port : TvCastReceiverService.defaultHttpPort;
    return TvCastTarget(host: uri.host, port: port, name: uri.host);
  }

  Future<List<TvCastTarget>> loadSavedTargets() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/tv_cast_targets.json');
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          final loaded = decoded
              .whereType<Map<String, dynamic>>()
              .map(TvCastTarget.fromJson)
              .where((t) => t.host.isNotEmpty)
              .toList();
          if (loaded.isNotEmpty) {
            _memorySavedTargets
              ..clear()
              ..addAll(loaded);
          }
        }
      }
    } catch (_) {}
    return List.unmodifiable(_memorySavedTargets);
  }

  Future<void> saveTarget(TvCastTarget target) async {
    _memorySavedTargets.removeWhere((t) => t == target);
    _memorySavedTargets.insert(0, target);
    if (_memorySavedTargets.length > 5) {
      _memorySavedTargets.removeRange(5, _memorySavedTargets.length);
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/tv_cast_targets.json');
      await file.writeAsString(
        jsonEncode(_memorySavedTargets.map((t) => t.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<TvCastTarget?> pingTarget(TvCastTarget candidate) async {
    final client = httpClient;
    final ownsClient = client == null;
    final activeClient = client ?? http.Client();
    try {
      final res = await activeClient
          .get(Uri.parse('${candidate.baseUrl}/ping'))
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> &&
            decoded['ok'] == true &&
            decoded['app'] == 'dtvsteams-tv') {
          final name = (decoded['name'] ?? candidate.name).toString().trim();
          final port = (decoded['port'] as num?)?.toInt() ?? candidate.port;
          return TvCastTarget(
            host: candidate.host,
            port: port,
            name: name.isNotEmpty ? name : candidate.host,
          );
        }
      }
    } catch (_) {
    } finally {
      if (ownsClient) activeClient.close();
    }
    return null;
  }

  Future<List<TvCastTarget>> discoverTvs({
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    final found = <String, TvCastTarget>{};

    // 1. Check previously saved TV targets first
    final saved = await loadSavedTargets();
    await Future.wait(
      saved.map((t) async {
        final verified = await pingTarget(t);
        if (verified != null) {
          found['${verified.host}:${verified.port}'] = verified;
        }
      }),
    );

    if (kIsWeb) return found.values.toList(growable: false);

    // 2. UDP LAN discovery broadcast
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null) return;
        try {
          final msg = utf8.decode(dg.data);
          final decoded = jsonDecode(msg);
          if (decoded is Map<String, dynamic> &&
              decoded['ok'] == true &&
              decoded['app'] == 'dtvsteams-tv') {
            final host = (decoded['ip'] ?? dg.address.address).toString().trim();
            final port =
                (decoded['port'] as num?)?.toInt() ?? TvCastReceiverService.defaultHttpPort;
            final name = (decoded['name'] ?? 'dTVSteams TV').toString().trim();
            if (host.isNotEmpty) {
              found['$host:$port'] = TvCastTarget(host: host, port: port, name: name);
            }
          }
        } catch (_) {}
      });

      final payload = utf8.encode(TvCastReceiverService.discoveryMagic);
      final targets = <InternetAddress>{
        InternetAddress('255.255.255.255'),
      };
      try {
        final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
        for (final iface in ifaces) {
          for (final addr in iface.addresses) {
            final parts = addr.address.split('.');
            if (parts.length == 4) {
              targets.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
            }
          }
        }
      } catch (_) {}

      for (final targetAddr in targets) {
        try {
          socket.send(payload, targetAddr, TvCastReceiverService.defaultDiscoveryPort);
        } catch (_) {}
      }

      await Future<void>.delayed(timeout);
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }

    return found.values.toList(growable: false);
  }

  Future<String?> sendToTv(TvCastTarget target, TvCastPayload payload) async {
    final client = httpClient;
    final ownsClient = client == null;
    final activeClient = client ?? http.Client();
    try {
      final res = await activeClient
          .post(
            Uri.parse('${target.baseUrl}/cast'),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode(payload.toJson()),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['ok'] == true) {
          await saveTarget(target);
          return null;
        }
      }
      return '電視端回應錯誤 (HTTP ${res.statusCode})';
    } catch (e) {
      return '無法連線至電視 ${target.displayAddress}：$e';
    } finally {
      if (ownsClient) activeClient.close();
    }
  }

  static const String cloudRelayUrl = 'https://dtvsteams.pages.dev/api/tv-cast';
  static String _memorySavedPairingCode = '';

  static String? normalizePairingCode(String raw) {
    final cleaned = raw.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cleaned.length < 4 || cleaned.length > 8) return null;
    return cleaned;
  }

  Future<String> loadSavedPairingCode() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/tv_cast_pairing_code.txt');
      if (await file.exists()) {
        final raw = (await file.readAsString()).trim();
        final normalized = normalizePairingCode(raw);
        if (normalized != null) {
          _memorySavedPairingCode = normalized;
          return normalized;
        }
      }
    } catch (_) {}
    return _memorySavedPairingCode;
  }

  Future<void> savePairingCode(String code) async {
    final normalized = normalizePairingCode(code);
    if (normalized == null) return;
    _memorySavedPairingCode = normalized;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/tv_cast_pairing_code.txt');
      await file.writeAsString(normalized);
    } catch (_) {}
  }

  Future<String?> sendViaPairingCode(String rawCode, TvCastPayload payload) async {
    final code = normalizePairingCode(rawCode);
    if (code == null) {
      return '請輸入 4 至 8 位電視配對碼（於 Samsung TV 或電視瀏覽器點「電視配對」取得）';
    }
    final client = httpClient;
    final ownsClient = client == null;
    final activeClient = client ?? http.Client();
    try {
      final res = await activeClient
          .post(
            Uri.parse(cloudRelayUrl),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode({
              'action': 'send',
              'code': code,
              'payload': payload.toJson(),
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['ok'] == true) {
          await savePairingCode(code);
          return null;
        }
      }
      return '雲端配對傳送失敗 (HTTP ${res.statusCode})';
    } catch (e) {
      return '無法連線配對中繼服務：$e';
    } finally {
      if (ownsClient) activeClient.close();
    }
  }
}

class TvCastReceiverService {
  static const int defaultHttpPort = 8788;
  static const int defaultDiscoveryPort = 8789;
  static const String discoveryMagic = 'DTVSTEAMS_DISCOVER';

  static final TvCastReceiverService _instance = TvCastReceiverService._internal();
  factory TvCastReceiverService() => _instance;
  TvCastReceiverService._internal();

  HttpServer? _httpServer;
  RawDatagramSocket? _udpSocket;
  int _port = defaultHttpPort;
  void Function(TvCastPayload payload)? _onCastReceived;

  int get port => _port;
  bool get isRunning => _httpServer != null;

  void setOnCastReceived(void Function(TvCastPayload payload)? handler) {
    _onCastReceived = handler;
  }

  Future<String?> getLocalIpv4Address() async {
    if (kIsWeb) return null;
    try {
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final candidates = <(int, String)>[];
      for (final iface in ifaces) {
        final name = iface.name.toLowerCase();
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final ip = addr.address;
          final prio = (name.startsWith('wlan') || name.startsWith('eth') || name.startsWith('en'))
              ? 0
              : ((ip.startsWith('192.168.') || ip.startsWith('10.')) ? 1 : 2);
          candidates.add((prio, ip));
        }
      }
      if (candidates.isEmpty) return null;
      candidates.sort((a, b) => a.$1.compareTo(b.$1));
      return candidates.first.$2;
    } catch (_) {
      return null;
    }
  }

  Future<String?> receiverUrl() async {
    final ip = await getLocalIpv4Address();
    if (ip == null) return null;
    return 'http://$ip:$_port';
  }

  Future<void> start({
    int preferredHttpPort = defaultHttpPort,
    int discoveryPort = defaultDiscoveryPort,
  }) async {
    if (kIsWeb || _httpServer != null) return;
    try {
      try {
        _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, preferredHttpPort);
      } catch (_) {
        _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      }
      _port = _httpServer!.port;
      _httpServer!.listen(_handleHttpRequest);
    } catch (e) {
      debugPrint('[TvCastReceiverService] HTTP bind error: $e');
    }

    try {
      _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort);
      _udpSocket!.broadcastEnabled = true;
      _udpSocket!.listen((event) async {
        if (event != RawSocketEvent.read) return;
        final dg = _udpSocket?.receive();
        if (dg == null) return;
        final msg = utf8.decode(dg.data, allowMalformed: true).trim();
        if (msg.contains(discoveryMagic)) {
          final ip = await getLocalIpv4Address();
          final reply = jsonEncode({
            'ok': true,
            'app': 'dtvsteams-tv',
            'name': 'dTVSteams TV',
            'port': _port,
            'ip': ?ip,
          });
          try {
            _udpSocket?.send(utf8.encode(reply), dg.address, dg.port);
          } catch (_) {}
        }
      });
    } catch (e) {
      debugPrint('[TvCastReceiverService] UDP bind error: $e');
    }
  }

  Future<void> stop() async {
    await _httpServer?.close(force: true);
    _httpServer = null;
    _udpSocket?.close();
    _udpSocket = null;
  }

  void _addCors(HttpResponse res) {
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type');
  }

  Future<void> _handleHttpRequest(HttpRequest req) async {
    final res = req.response;
    _addCors(res);
    try {
      if (req.method == 'OPTIONS') {
        res.statusCode = HttpStatus.noContent;
        await res.close();
        return;
      }
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/ping') {
        res.statusCode = HttpStatus.ok;
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({
          'ok': true,
          'app': 'dtvsteams-tv',
          'name': 'dTVSteams TV',
          'port': _port,
        }));
        await res.close();
        return;
      }
      if (req.method == 'GET' && (path == '/' || path == '/index.html')) {
        res.statusCode = HttpStatus.ok;
        res.headers.contentType = ContentType.html;
        res.write(_buildReceiverHtml());
        await res.close();
        return;
      }
      if (req.method == 'POST' && path == '/cast') {
        final body = await utf8.decoder.bind(req).join();
        final payload = TvCastParser.parseCastJson(body);
        if (payload == null) {
          res.statusCode = HttpStatus.badRequest;
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({'ok': false, 'error': '無效的影片連結或資料格式'}));
          await res.close();
          return;
        }
        _onCastReceived?.call(payload);
        res.statusCode = HttpStatus.ok;
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({
          'ok': true,
          'source': payload.source.id,
          'id': payload.id,
          'title': payload.title,
        }));
        await res.close();
        return;
      }
      res.statusCode = HttpStatus.notFound;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode({'ok': false, 'error': 'Not found'}));
      await res.close();
    } catch (_) {
      try {
        res.statusCode = HttpStatus.internalServerError;
        await res.close();
      } catch (_) {}
    }
  }

  String _buildReceiverHtml() => '''<!doctype html>
<html lang="zh-Hant">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>傳送到電視 · dTVSteams TV</title>
  <style>
    :root { color-scheme: dark; }
    body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #0f1115; color: #f4f4f5; padding: 20px; }
    .card { max-width: 520px; margin: 24px auto; background: #181b22; border: 1px solid #2b303c; border-radius: 20px; padding: 20px; }
    h1 { margin: 0 0 6px; font-size: 20px; }
    .sub { margin: 0 0 16px; color: #a1a1aa; font-size: 13px; line-height: 1.5; }
    .badge { display: inline-block; background: rgba(34,197,94,.16); color: #4ade80; border: 1px solid rgba(34,197,94,.35); border-radius: 999px; padding: 3px 10px; font-size: 12px; font-weight: 600; margin-bottom: 12px; }
    textarea { width: 100%; box-sizing: border-box; min-height: 88px; border-radius: 12px; border: 1px solid #323846; background: #101218; color: #f4f4f5; padding: 12px; font-size: 14px; }
    .row { display: flex; gap: 10px; margin-top: 12px; }
    button { flex: 1; border: 0; border-radius: 12px; padding: 12px 16px; font-size: 15px; font-weight: 700; cursor: pointer; background: #e50914; color: #fff; }
    button.sec { flex: 0 0 auto; background: #262b36; color: #e4e4e7; }
    .msg { margin-top: 12px; font-size: 13px; color: #a1a1aa; }
    .ok { color: #4ade80; }
    .err { color: #f87171; }
  </style>
</head>
<body>
  <div class="card">
    <div class="badge">● 已連線：dTVSteams TV</div>
    <h1>📺 傳送到電視開播</h1>
    <p class="sub">貼上在手機網頁版（dtvsteams.pages.dev）或片源網站複製的劇集／電影／動漫連結，即可直接在電視端開啟。</p>
    <textarea id="link" placeholder="https://dtvsteams.pages.dev/duboku/v/12345"></textarea>
    <div class="row">
      <button id="sendBtn" type="button">🚀 傳送到電視</button>
      <button id="clearBtn" class="sec" type="button">清除</button>
    </div>
    <div id="status" class="msg"></div>
  </div>
  <script>
    const input = document.getElementById('link');
    const statusEl = document.getElementById('status');
    const sendBtn = document.getElementById('sendBtn');
    const clearBtn = document.getElementById('clearBtn');
    const params = new URLSearchParams(location.search);
    const prefill = params.get('link') || '';
    const preTitle = params.get('title') || '';
    if (prefill) input.value = prefill;
    async function sendCast() {
      const link = input.value.trim();
      if (!link) { statusEl.className = 'msg err'; statusEl.textContent = '請先貼上連結'; return; }
      sendBtn.disabled = true;
      statusEl.className = 'msg';
      statusEl.textContent = '正在傳送至電視...';
      try {
        const res = await fetch('/cast', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ link, title: preTitle })
        });
        const data = await res.json();
        if (res.ok && data.ok) {
          statusEl.className = 'msg ok';
          statusEl.textContent = '✅ 已成功傳送到電視：' + (data.title || data.id);
        } else {
          statusEl.className = 'msg err';
          statusEl.textContent = '❌ ' + (data.error || '無法辨識此連結格式');
        }
      } catch (e) {
        statusEl.className = 'msg err';
        statusEl.textContent = '❌ 無法連線至電視：' + e;
      } finally { sendBtn.disabled = false; }
    }
    sendBtn.addEventListener('click', sendCast);
    clearBtn.addEventListener('click', () => { input.value = ''; statusEl.textContent = ''; });
    if (prefill && params.get('autoplay') === '1') sendCast();
  </script>
</body>
</html>''';
}
