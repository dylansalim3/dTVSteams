import 'dart:convert';
import 'package:http/http.dart' as http;
import 'xifanacg_models.dart';

/// Client for XifanACG / 稀飯動漫 (https://next.xifanacg.com/).
class XifanacgService {
  static const String webBaseUrl = 'https://next.xifanacg.com';
  static const String apiBaseUrl = 'https://api.xifanacg.com';
  static const List<String> apiBases = [
    'https://api.xifanacg.com',
    'https://supa.xifanacg.com',
    'https://api2.xifandm.net',
    'https://rzmsnqblptbceicadbyd.galentwww.cn',
  ];
  static const String anonKey = 'sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA';

  static const List<String> _defaultTags = [
    '奇幻', '科幻', '恋爱', '喜剧', '动作', '日常', '校园', '悬疑', '热血', '冒险',
    '治愈', '异世界', '漫画改', '轻小说改', '原创', '百合', '催泪',
  ];

  static final Map<String, ({String url, DateTime expiresAt})> _playCache = {};
  static final Map<String, DateTime> _baseCooldowns = {};

  static List<String> _orderedBases() {
    final now = DateTime.now();
    final ready = <String>[];
    final cooling = <String>[];
    for (final base in apiBases) {
      final until = _baseCooldowns[base];
      if (until == null || !until.isAfter(now)) {
        ready.add(base);
      } else {
        cooling.add(base);
      }
    }
    return [...ready, ...cooling];
  }

  final http.Client _client;

  XifanacgService({http.Client? client}) : _client = client ?? http.Client();

  static String extractAnimeId(String input) {
    final clean = input.trim().startsWith('xfan_')
        ? input.trim().substring('xfan_'.length).trim()
        : input.trim();
    final m = RegExp(r'/anime/(\d+)').firstMatch(clean);
    if (m != null) return m.group(1)!;
    if (RegExp(r'^\d+$').hasMatch(clean)) return clean;
    return clean;
  }

  static String detailUrl(String idOrPath) =>
      '$webBaseUrl/anime/${extractAnimeId(idOrPath)}';

  static String playPathUrl(String playPath) => 'xifan:${playPath.trim()}';

  static List<XifanacgFilterGroup> buildFilterGroups() {
    final currentYear = DateTime.now().year;
    final years = <XifanacgFilterOption>[
      const XifanacgFilterOption(label: '全部', value: ''),
      for (int y = currentYear; y >= 2010; y--)
        XifanacgFilterOption(label: '$y', value: '$y'),
    ];
    return [
      XifanacgFilterGroup(
        title: '標籤',
        key: 'tag',
        options: [
          const XifanacgFilterOption(label: '全部', value: ''),
          for (final t in _defaultTags) XifanacgFilterOption(label: t, value: t),
        ],
      ),
      const XifanacgFilterGroup(
        title: '形式',
        key: 'format',
        options: [
          XifanacgFilterOption(label: '全部', value: ''),
          XifanacgFilterOption(label: 'TV', value: 'tv'),
          XifanacgFilterOption(label: '劇場版', value: 'movie'),
          XifanacgFilterOption(label: 'OVA', value: 'ova'),
          XifanacgFilterOption(label: '其他', value: 'other'),
        ],
      ),
      XifanacgFilterGroup(title: '年份', key: 'year', options: years),
    ];
  }

  static XifanacgVodItem? mapAnimeRow(Map<String, dynamic> row, {String fallbackCategory = ''}) {
    final id = (row['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final title = ((row['title'] ?? row['title_original']) ?? '').toString().trim();
    if (title.isEmpty) return null;
    final scoreNum = double.tryParse((row['bangumi_score'] ?? '').toString()) ?? 0.0;
    final curEp = int.tryParse((row['current_episodes'] ?? '').toString()) ?? 0;
    final totalEp = int.tryParse((row['total_episodes'] ?? '').toString()) ?? 0;
    final isFinished = row['is_finished'] == true;
    final status = isFinished
        ? (totalEp > 0 ? '全$totalEp話' : '已完結')
        : (curEp > 0 ? '更新至第$curEp話' : (totalEp > 0 ? '共$totalEp話' : ''));
    final typeObj = row['anime_type'];
    final catName = (typeObj is Map ? (typeObj['name'] ?? '').toString().trim() : '')
        .isNotEmpty
        ? (typeObj as Map)['name'].toString().trim()
        : (fallbackCategory.isNotEmpty
            ? fallbackCategory
            : (row['format'] ?? '').toString().toUpperCase());
    final rawActors = row['actors'];
    final actors = rawActors is List
        ? rawActors.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).join(' / ')
        : (rawActors ?? '').toString().trim();

    return XifanacgVodItem(
      id: id,
      title: title,
      detailUrl: detailUrl(id),
      posterUrl: (row['cover_url'] ?? '').toString().trim(),
      score: scoreNum > 0 ? scoreNum.toStringAsFixed(1) : '',
      status: status,
      year: (row['release_year'] ?? '').toString(),
      categoryName: catName,
      actors: actors,
      overview: (row['description'] ?? '').toString().trim(),
    );
  }

  Map<String, String> get _headers => const {
        'apikey': anonKey,
        'Authorization': 'Bearer $anonKey',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Referer': '$webBaseUrl/',
        'Origin': webBaseUrl,
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
      };

  Future<dynamic> _rpcPost(String fnName, Map<String, dynamic> body) async {
    int lastStatus = 502;
    Object? lastError;
    for (final base in _orderedBases()) {
      try {
        final res = await _client
            .post(
              Uri.parse('$base/rest/v1/rpc/$fnName'),
              headers: _headers,
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 429) {
          _baseCooldowns[base] = DateTime.now().add(const Duration(seconds: 60));
          lastStatus = 429;
          continue;
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          lastStatus = res.statusCode;
          continue;
        }
        return jsonDecode(res.body);
      } catch (e) {
        lastError = e;
      }
    }
    if (lastError != null) {
      throw Exception('XifanACG HTTP $lastStatus ($lastError)');
    }
    throw Exception('XifanACG HTTP $lastStatus');
  }

  Future<List<XifanacgHomeSection>> fetchHome() async {
    final results = await Future.wait([
      _rpcPost('search_animes', {'filter_type_id': 1, 'page_number': 1, 'items_per_page': 12, 'sort_by': 'updated_at', 'sort_order': 'desc'}).catchError((_) => null),
      _rpcPost('search_animes', {'page_number': 1, 'items_per_page': 12, 'sort_by': 'view_count', 'sort_order': 'desc'}).catchError((_) => null),
      _rpcPost('search_animes', {'filter_type_id': 3, 'page_number': 1, 'items_per_page': 12, 'sort_by': 'updated_at', 'sort_order': 'desc'}).catchError((_) => null),
      _rpcPost('search_animes', {'filter_type_id': 2, 'page_number': 1, 'items_per_page': 12, 'sort_by': 'bangumi_score', 'sort_order': 'desc'}).catchError((_) => null),
      _rpcPost('search_animes', {'filter_type_id': 4, 'page_number': 1, 'items_per_page': 12, 'sort_by': 'updated_at', 'sort_order': 'desc'}).catchError((_) => null),
    ]);
    final specs = <(String, String, dynamic, String)>[
      ('連載新番', '1', results[0], '連載新番'),
      ('熱門排行榜', '2', results[1], '動漫'),
      ('劇場版', '3', results[2], '劇場版'),
      ('高分完結舊番', '2', results[3], '完結舊番'),
      ('美漫精選', '4', results[4], '美漫'),
    ];
    final sections = <XifanacgHomeSection>[];
    for (final (title, typeId, rawList, cat) in specs) {
      if (rawList is List) {
        final items = rawList
            .whereType<Map>()
            .map((r) => mapAnimeRow(Map<String, dynamic>.from(r), fallbackCategory: cat))
            .whereType<XifanacgVodItem>()
            .toList();
        if (items.isNotEmpty) {
          sections.add(XifanacgHomeSection(title: title, typeId: typeId, items: items));
        }
      }
    }
    if (sections.isEmpty) {
      final fallbackRaw = await _rpcPost('search_animes', {
        'page_number': 1,
        'items_per_page': 12,
        'sort_by': 'updated_at',
        'sort_order': 'desc',
      });
      if (fallbackRaw is List) {
        final items = fallbackRaw
            .whereType<Map>()
            .map((r) => mapAnimeRow(Map<String, dynamic>.from(r), fallbackCategory: '連載新番'))
            .whereType<XifanacgVodItem>()
            .toList();
        if (items.isNotEmpty) {
          sections.add(XifanacgHomeSection(title: '連載新番', typeId: '1', items: items));
        }
      }
    }
    return sections;
  }

  Future<XifanacgPageResult> fetchCategory({
    required String typeId,
    int page = 1,
    XifanacgFilterState filter = const XifanacgFilterState(),
  }) async {
    final safePage = page < 1 ? 1 : page;
    const limit = 24;
    final body = <String, dynamic>{
      'page_number': safePage,
      'items_per_page': limit,
      'sort_by': filter.sortBy.isEmpty ? 'updated_at' : filter.sortBy,
      'sort_order': 'desc',
    };
    final tidNum = int.tryParse(typeId.trim());
    if (tidNum != null && tidNum > 0) body['filter_type_id'] = tidNum;
    if (filter.tag.isNotEmpty) body['filter_meta_tags'] = [filter.tag];
    if (filter.format.isNotEmpty) body['filter_format'] = filter.format;
    final yInt = int.tryParse(filter.year.trim());
    if (yInt != null) body['filter_release_year'] = yInt;

    final raw = await _rpcPost('search_animes', body);
    final rows = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
    final items = rows.map((r) => mapAnimeRow(r)).whereType<XifanacgVodItem>().toList();
    final total = rows.isNotEmpty
        ? (int.tryParse((rows.first['total_count'] ?? items.length).toString()) ?? items.length)
        : items.length;
    final totalPages = ((total + limit - 1) ~/ limit).clamp(1, 9999);
    return XifanacgPageResult(
      items: items,
      currentPage: safePage,
      totalPages: totalPages,
      totalCount: total,
      filterGroups: buildFilterGroups(),
    );
  }

  Future<XifanacgPageResult> search(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return const XifanacgPageResult(items: [], currentPage: 1, totalPages: 1);
    final safePage = page < 1 ? 1 : page;
    const limit = 24;
    final raw = await _rpcPost('search_animes', {
      'search_term': q,
      'page_number': safePage,
      'items_per_page': limit,
      'sort_by': 'view_count',
      'sort_order': 'desc',
    });
    final rows = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
    final items = rows.map((r) => mapAnimeRow(r)).whereType<XifanacgVodItem>().toList();
    final total = rows.isNotEmpty
        ? (int.tryParse((rows.first['total_count'] ?? items.length).toString()) ?? items.length)
        : items.length;
    final totalPages = ((total + limit - 1) ~/ limit).clamp(1, 9999);
    return XifanacgPageResult(items: items, currentPage: safePage, totalPages: totalPages, totalCount: total);
  }

  static int _sourceRank(Map src) {
    final code = (src['code'] ?? '').toString().trim().toLowerCase();
    final name = (src['name'] ?? '').toString().trim();
    if (code == 'al' ||
        code == 'xfy2' ||
        name.contains('主线-2') ||
        name.contains('旧番主线')) {
      return 0;
    }
    if (code == 'cs' || name.contains('备用')) return 1;
    if (code == 'xfxf1' || name.contains('新番主线-1')) return 3;
    return 2;
  }

  static List<Map> sortSources(List<dynamic>? raw) {
    final list = (raw ?? []).whereType<Map>().toList();
    list.sort((a, b) => _sourceRank(a).compareTo(_sourceRank(b)));
    return list;
  }

  Future<XifanacgVodDetail> fetchDetail(String idOrUrl) async {
    final cleanId = extractAnimeId(idOrUrl);
    final pid = int.tryParse(cleanId);
    if (pid == null || pid <= 0) throw Exception('無效的稀飯動漫 ID');
    final data = Map<String, dynamic>.from(await _rpcPost('get_anime_detail', {'p_id': pid}) as Map);
    final anime = data['anime'] is Map ? Map<String, dynamic>.from(data['anime'] as Map) : null;
    if (anime == null) throw Exception('找不到該動畫詳情');
    final mapped = mapAnimeRow(anime);
    final tags = (anime['meta_tags'] as List? ?? [])
        .take(5)
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .join(' / ');

    final groups = <XifanacgSourceGroup>[];
    for (final src in sortSources(data['sources'] as List?)) {
      final srcId = int.tryParse((src['id'] ?? '').toString()) ?? 0;
      if (srcId <= 0) continue;
      final name = ((src['name'] ?? src['code']) ?? '線路 ${groups.length + 1}').toString().trim();
      final eps = <XifanacgEpisodeLink>[];
      final rawEps = (src['episodes'] as List? ?? []).whereType<Map>().toList();
      for (var i = 0; i < rawEps.length; i++) {
        final ep = rawEps[i];
        final epId = int.tryParse((ep['id'] ?? '').toString()) ?? 0;
        if (epId <= 0) continue;
        final t = (ep['title'] ?? '').toString().trim();
        final epNum = (ep['episode_number'] ?? '').toString().trim();
        final label = t.isNotEmpty ? t : (epNum.isNotEmpty ? '第$epNum話' : '第${i + 1}話');
        eps.add(XifanacgEpisodeLink(label: label, playPath: '$epId:$srcId'));
      }
      if (eps.isNotEmpty) groups.add(XifanacgSourceGroup(name: name, episodes: eps));
    }

    final relItems = <XifanacgVodItem>[];
    final seen = <String>{cleanId};
    for (final key in ['series_seasons', 'related']) {
      for (final raw in (data[key] as List? ?? []).whereType<Map>()) {
        final item = mapAnimeRow(Map<String, dynamic>.from(raw));
        if (item != null && seen.add(item.id)) relItems.add(item);
      }
    }

    return XifanacgVodDetail(
      id: cleanId,
      title: mapped?.title ?? cleanId,
      posterUrl: mapped?.posterUrl ?? '',
      score: mapped?.score ?? '',
      category: tags.isNotEmpty ? tags : (mapped?.categoryName ?? '動漫'),
      year: mapped?.year ?? '',
      director: (anime['director'] ?? '').toString(),
      actors: mapped?.actors ?? '',
      blurb: mapped?.overview ?? '',
      status: (anime['release_date'] ?? '').toString(),
      sourceGroups: groups,
      relatedItems: relItems.take(12).toList(),
    );
  }

  Future<String?> resolvePlayStreamUrl(String rawPath) async {
    final clean = rawPath.trim().startsWith('xifan:')
        ? rawPath.trim().substring(6)
        : rawPath.trim();
    final parts = clean.split(':');
    final epId = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
    final srcId = parts.length >= 2 ? int.tryParse(parts[1]) : null;
    if (epId == null || srcId == null || epId <= 0 || srcId <= 0) return null;

    final key = '$epId:$srcId';
    final cached = _playCache[key];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      return cached.url;
    }

    for (final base in _orderedBases()) {
      try {
        final res = await _client
            .post(
              Uri.parse('$base/functions/v1/issue-web-playback'),
              headers: _headers,
              body: jsonEncode({
                'action': 'fallback',
                'episode_id': epId,
                'source_id': srcId,
              }),
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 429) {
          int retrySec = 60;
          try {
            final errJson = jsonDecode(res.body);
            if (errJson is Map && errJson['retry_after'] != null) {
              retrySec = int.tryParse(errJson['retry_after'].toString()) ?? 60;
            }
          } catch (_) {}
          _baseCooldowns[base] =
              DateTime.now().add(Duration(seconds: retrySec.clamp(15, 180)));
          continue;
        }
        if (res.statusCode < 200 || res.statusCode >= 300) continue;
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final url = (data['url'] ?? '').toString().trim();
        if (url.isEmpty) continue;
        _playCache[key] = (url: url, expiresAt: DateTime.now().add(const Duration(minutes: 10)));
        return url;
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
