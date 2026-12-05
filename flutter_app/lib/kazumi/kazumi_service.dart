import 'dart:convert';
import 'package:http/http.dart' as http;
import '../girigiri/girigiri_service.dart';
import 'kazumi_models.dart';

/// Client for Kazumi (Bangumi catalog + KazumiRules stream sources: GiriGiri + XifanACG).
class KazumiService {
  static const String bgmApiBase = 'https://api.bgm.tv';
  static const String bgmUserAgent = 'Predidit/Kazumi (https://github.com/Predidit/Kazumi)';
  static const String xifanApiBase = 'https://api.xifanacg.com';
  static const String xifanWebBase = 'https://next.xifanacg.com';
  static const String xifanAnonKey = 'sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA';

  static const List<String> _defaultTags = [
    '奇幻', '科幻', '恋爱', '喜剧', '动作', '日常', '校园', '悬疑', '热血', '冒险',
    '治愈', '异世界', '漫画改', '小说改', '原创', '音乐', '运动', '百合',
  ];

  final http.Client _client;

  KazumiService({http.Client? client}) : _client = client ?? http.Client();

  static String extractSubjectId(String input) {
    final trimmed = input.trim();
    final clean = trimmed.startsWith('kzmi_')
        ? trimmed.substring('kzmi_'.length).trim()
        : trimmed;
    final match = RegExp(r'/subject/(\d+)').firstMatch(clean);
    if (match != null) return match.group(1)!;
    if (RegExp(r'^\d+$').hasMatch(clean)) return clean;
    return clean;
  }

  static String detailUrl(String idOrPath) {
    final cleanId = extractSubjectId(idOrPath);
    return 'https://bgm.tv/subject/$cleanId';
  }

  static bool isKazumiPlayUrl(String url) {
    final clean = url.trim();
    return clean.startsWith('xifan:') || clean.startsWith('moonci:');
  }

  static String upgradePosterUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '';
    if (value.startsWith('//')) return 'https:$value';
    if (value.startsWith('http://lain.bgm.tv/')) {
      return 'https://${value.substring(7)}';
    }
    return value;
  }

  static List<KazumiFilterGroup> buildFilterGroups() {
    final currentYear = DateTime.now().year;
    final years = <KazumiFilterOption>[
      const KazumiFilterOption(label: '全部', value: ''),
      for (int y = currentYear; y >= 2010; y--)
        KazumiFilterOption(label: '$y', value: '$y'),
    ];
    return [
      KazumiFilterGroup(
        title: '類型',
        key: 'tag',
        options: [
          const KazumiFilterOption(label: '全部', value: ''),
          for (final t in _defaultTags) KazumiFilterOption(label: t, value: t),
        ],
      ),
      KazumiFilterGroup(title: '年份', key: 'year', options: years),
    ];
  }

  static KazumiVodItem? mapBgmSubjectItem(Map<String, dynamic> item) {
    final id = (item['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final nameCn = (item['name_cn'] ?? '').toString().trim();
    final nameRaw = (item['name'] ?? '').toString().trim();
    final title = nameCn.isNotEmpty ? nameCn : nameRaw;
    if (title.isEmpty) return null;

    final images = item['images'] is Map
        ? Map<String, dynamic>.from(item['images'] as Map)
        : const <String, dynamic>{};
    final poster = [
      images['large'],
      images['common'],
      images['medium'],
      images['small'],
    ].map((e) => (e ?? '').toString().trim()).firstWhere((s) => s.isNotEmpty, orElse: () => '');

    final ratingMap = item['rating'] is Map ? item['rating'] as Map : null;
    final scoreRaw = ratingMap?['score'] ?? item['score'];
    final scoreNum = double.tryParse((scoreRaw ?? '').toString()) ?? 0.0;
    final airDate = ((item['date'] ?? item['air_date']) ?? '').toString().trim();
    final yearMatch = RegExp(r'^(\d{4})').firstMatch(airDate);
    final eps = int.tryParse(((item['eps'] ?? item['total_episodes']) ?? '').toString()) ?? 0;
    final status = eps > 0 ? '全$eps話' : airDate;

    return KazumiVodItem(
      id: id,
      title: title,
      detailUrl: detailUrl(id),
      posterUrl: upgradePosterUrl(poster),
      score: scoreNum > 0 ? scoreNum.toStringAsFixed(1) : '',
      status: status,
      year: yearMatch != null ? yearMatch.group(1)! : '',
      categoryName: (item['platform'] ?? '動畫').toString(),
      overview: GirigiriService.decodeHtmlEntities(
        (item['summary'] ?? '').toString().replaceAll(RegExp(r'<[^>]+>'), ' '),
      ).replaceAll(RegExp(r'\s+'), ' ').trim(),
    );
  }

  static String _normalizeTitle(String raw) {
    return raw.toLowerCase().replaceAll(
          RegExp(r'[\s\u3000·・:：!！?？,，.。"“”‘’()（）\[\]【】\-_~～/]+'),
          '',
        );
  }

  static List<String> titleVariants(Map<String, dynamic> subject) {
    final out = <String>[];
    final seen = <String>{};
    for (final raw in [subject['name_cn'], subject['name']]) {
      final clean = (raw ?? '').toString().trim();
      if (clean.isNotEmpty && seen.add(clean)) {
        out.add(clean);
      }
      final stripped = clean
          .replaceAll(RegExp(r'第[一二三四五六七八九十\d]+[季部期篇]'), '')
          .replaceAll(RegExp(r'\bSeason\s*\d+\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\bPart\s*\d+\b', caseSensitive: false), '')
          .trim();
      if (stripped.length >= 2 && seen.add(stripped)) {
        out.add(stripped);
      }
    }
    return out;
  }

  static int scoreCandidateTitle(String candidate, List<String> targets) {
    final candNorm = _normalizeTitle(candidate);
    if (candNorm.isEmpty) return -1;
    int best = 0;
    for (var i = 0; i < targets.length; i++) {
      final targetNorm = _normalizeTitle(targets[i]);
      if (targetNorm.isEmpty) continue;
      final bonus = i == 0 ? 10 : 0;
      if (candNorm == targetNorm) {
        best = best > (1000 + bonus) ? best : (1000 + bonus);
      } else if (candNorm.contains(targetNorm) || targetNorm.contains(candNorm)) {
        final diff = (candNorm.length - targetNorm.length).abs();
        final s = 700 + bonus - (diff * 5).clamp(0, 200);
        if (s > best) best = s;
      } else {
        final chars = targetNorm.split('').toSet();
        int overlap = 0;
        for (final ch in chars) {
          if (candNorm.contains(ch)) overlap++;
        }
        final ratio = overlap / (targetNorm.isEmpty ? 1 : targetNorm.length);
        if (ratio >= 0.45) {
          final s = (ratio * 400).round() + bonus;
          if (s > best) best = s;
        }
      }
    }
    return best;
  }

  Map<String, String> get _bgmHeaders => const {
        'User-Agent': bgmUserAgent,
        'Accept': 'application/json',
      };

  Map<String, String> get _xifanHeaders => const {
        'apikey': xifanAnonKey,
        'Authorization': 'Bearer $xifanAnonKey',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Referer': '$xifanWebBase/',
        'Origin': xifanWebBase,
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
      };

  Future<dynamic> _bgmGet(String path) async {
    final res = await _client
        .get(Uri.parse('$bgmApiBase$path'), headers: _bgmHeaders)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Bangumi HTTP ${res.statusCode}');
    }
    return jsonDecode(res.body);
  }

  Future<KazumiPageResult> _postBgmSearch({
    String keyword = '',
    String sort = 'heat',
    String categoryTag = '',
    String tag = '',
    String year = '',
    int page = 1,
    int limit = 24,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final offset = (safePage - 1) * limit;
    final tags = <String>[
      if (categoryTag.trim().isNotEmpty) categoryTag.trim(),
      if (tag.trim().isNotEmpty && tag.trim() != categoryTag.trim()) tag.trim(),
    ];
    final filter = <String, dynamic>{'type': [2]};
    if (tags.isNotEmpty) filter['tag'] = tags;
    final y = year.trim();
    if (RegExp(r'^\d{4}$').hasMatch(y)) {
      final yInt = int.parse(y);
      filter['air_date'] = ['>=$yInt-01-01', '<${yInt + 1}-01-01'];
    }
    final res = await _client
        .post(
          Uri.parse('$bgmApiBase/v0/search/subjects?limit=$limit&offset=$offset'),
          headers: {..._bgmHeaders, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'keyword': keyword.trim(),
            'sort': sort.trim().isEmpty ? 'heat' : sort.trim(),
            'filter': filter,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Bangumi Search HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (decoded['data'] as List? ?? []);
    final items = list
        .whereType<Map>()
        .map((e) => mapBgmSubjectItem(Map<String, dynamic>.from(e)))
        .whereType<KazumiVodItem>()
        .toList();
    final total = int.tryParse((decoded['total'] ?? items.length).toString()) ?? items.length;
    final totalPages = ((total + limit - 1) ~/ limit).clamp(1, 9999);
    return KazumiPageResult(
      items: items,
      currentPage: safePage,
      totalPages: totalPages,
      totalCount: total,
    );
  }

  Future<List<KazumiHomeSection>> fetchHome() async {
    final results = await Future.wait([
      _bgmGet('/calendar').catchError((_) => const []),
      _postBgmSearch(sort: 'heat', page: 1, limit: 14),
      _postBgmSearch(sort: 'rank', page: 1, limit: 14),
      _postBgmSearch(sort: 'heat', categoryTag: '剧场版', page: 1, limit: 12),
    ]);
    final sections = <KazumiHomeSection>[];
    final calRaw = results[0];
    if (calRaw is List && calRaw.isNotEmpty) {
      final todayId = DateTime.now().toUtc().add(const Duration(hours: 8)).weekday;
      final todayGroup = calRaw.whereType<Map>().firstWhere(
            (g) => (g['weekday'] is Map && g['weekday']['id'] == todayId),
            orElse: () => calRaw.whereType<Map>().first,
          );
      final cnDay = (todayGroup['weekday'] is Map
              ? (todayGroup['weekday']['cn'] ?? '今日')
              : '今日')
          .toString();
      final todayItems = (todayGroup['items'] as List? ?? [])
          .whereType<Map>()
          .map((e) => mapBgmSubjectItem(Map<String, dynamic>.from(e)))
          .whereType<KazumiVodItem>()
          .take(14)
          .toList();
      if (todayItems.isNotEmpty) {
        sections.add(KazumiHomeSection(title: '今日放送（$cnDay）', typeId: 'calendar', items: todayItems));
      }
      final seen = <String>{};
      final weekItems = <KazumiVodItem>[];
      for (final day in calRaw.whereType<Map>()) {
        for (final raw in (day['items'] as List? ?? []).whereType<Map>()) {
          final mapped = mapBgmSubjectItem(Map<String, dynamic>.from(raw));
          if (mapped != null && seen.add(mapped.id)) {
            weekItems.add(mapped);
          }
        }
      }
      if (weekItems.isNotEmpty) {
        sections.add(KazumiHomeSection(
          title: '本週新番時間表',
          typeId: 'calendar',
          items: weekItems.take(18).toList(),
        ));
      }
    }
    final hot = results[1] as KazumiPageResult;
    if (hot.items.isNotEmpty) {
      sections.add(KazumiHomeSection(title: '熱門動畫', typeId: 'tv', items: hot.items));
    }
    final top = results[2] as KazumiPageResult;
    if (top.items.isNotEmpty) {
      sections.add(KazumiHomeSection(title: '高分經典排行', typeId: 'home', items: top.items));
    }
    final movie = results[3] as KazumiPageResult;
    if (movie.items.isNotEmpty) {
      sections.add(KazumiHomeSection(title: '動畫劇場版', typeId: 'movie', items: movie.items));
    }
    return sections;
  }

  Future<KazumiPageResult> fetchCategory({
    required String typeId,
    int page = 1,
    KazumiFilterState filter = const KazumiFilterState(),
  }) async {
    final tid = typeId.trim().isEmpty ? 'home' : typeId.trim();
    final filterGroups = buildFilterGroups();
    if (tid == 'calendar' && !filter.hasActiveFilters) {
      final cal = await _bgmGet('/calendar');
      final seen = <String>{};
      final items = <KazumiVodItem>[];
      if (cal is List) {
        for (final day in cal.whereType<Map>()) {
          for (final raw in (day['items'] as List? ?? []).whereType<Map>()) {
            final mapped = mapBgmSubjectItem(Map<String, dynamic>.from(raw));
            if (mapped != null && seen.add(mapped.id)) {
              items.add(mapped);
            }
          }
        }
      }
      return KazumiPageResult(
        items: items,
        currentPage: 1,
        totalPages: 1,
        totalCount: items.length,
        filterGroups: filterGroups,
      );
    }
    final categoryTag = switch (tid) {
      'tv' => 'TV',
      'movie' => '剧场版',
      'ova' => 'OVA',
      _ => '',
    };
    final res = await _postBgmSearch(
      sort: filter.sortBy,
      categoryTag: categoryTag,
      tag: filter.tag,
      year: filter.year,
      page: page,
      limit: 24,
    );
    return KazumiPageResult(
      items: res.items,
      currentPage: res.currentPage,
      totalPages: res.totalPages,
      totalCount: res.totalCount,
      filterGroups: filterGroups,
    );
  }

  Future<KazumiPageResult> search(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) {
      return const KazumiPageResult(items: [], currentPage: 1, totalPages: 1);
    }
    return _postBgmSearch(keyword: q, sort: 'match', page: page, limit: 24);
  }

  Future<List<KazumiSourceGroup>> _queryGirigiriRule(List<String> targets) async {
    final giri = GirigiriService(client: _client);
    for (final kw in targets.take(2)) {
      try {
        final searchRes = await giri.search(kw, page: 1);
        var bestId = '';
        var bestScore = 0;
        for (final item in searchRes.items) {
          final s = scoreCandidateTitle(item.title, targets);
          if (s > bestScore) {
            bestScore = s;
            bestId = item.id;
          }
        }
        if (bestScore < 220 || bestId.isEmpty) continue;
        final detail = await giri.fetchDetail(bestId);
        final groups = <KazumiSourceGroup>[];
        for (final sg in detail.sourceGroups) {
          final eps = sg.episodes
              .where((e) => e.playPath.startsWith('http://') || e.playPath.startsWith('https://'))
              .map((e) => KazumiEpisodeLink(label: e.label, playPath: e.playPath))
              .toList();
          if (eps.isNotEmpty) {
            groups.add(KazumiSourceGroup(name: '[GiriGiri] ${sg.name}', episodes: eps));
          }
        }
        if (groups.isNotEmpty) return groups;
      } catch (_) {}
    }
    return const [];
  }

  Future<List<KazumiSourceGroup>> _queryXifanRule(List<String> targets) async {
    for (final kw in targets.take(2)) {
      try {
        final searchRes = await _client
            .post(
              Uri.parse('$xifanApiBase/rest/v1/rpc/search_animes'),
              headers: _xifanHeaders,
              body: jsonEncode({
                'search_term': kw,
                'page_number': 1,
                'items_per_page': 8,
                'sort_by': 'view_count',
                'sort_order': 'desc',
              }),
            )
            .timeout(const Duration(seconds: 7));
        if (searchRes.statusCode < 200 || searchRes.statusCode >= 300) continue;
        final rows = jsonDecode(searchRes.body);
        if (rows is! List) continue;
        int bestId = 0;
        int bestScore = 0;
        for (final row in rows.whereType<Map>()) {
          final title = ((row['title'] ?? row['title_original']) ?? '').toString();
          final id = int.tryParse((row['id'] ?? '').toString()) ?? 0;
          final s = scoreCandidateTitle(title, targets);
          if (s > bestScore && id > 0) {
            bestScore = s;
            bestId = id;
          }
        }
        if (bestScore < 220 || bestId <= 0) continue;
        final detailRes = await _client
            .post(
              Uri.parse('$xifanApiBase/rest/v1/rpc/get_anime_detail'),
              headers: _xifanHeaders,
              body: jsonEncode({'p_id': bestId}),
            )
            .timeout(const Duration(seconds: 7));
        if (detailRes.statusCode < 200 || detailRes.statusCode >= 300) continue;
        final detail = jsonDecode(detailRes.body) as Map<String, dynamic>;
        final sources = (detail['sources'] as List? ?? []);
        final groups = <KazumiSourceGroup>[];
        for (final src in sources.whereType<Map>()) {
          final srcId = int.tryParse((src['id'] ?? '').toString()) ?? 0;
          if (srcId <= 0) continue;
          final srcName = ((src['name'] ?? src['code']) ?? '稀飯').toString().trim();
          final eps = <KazumiEpisodeLink>[];
          final rawEps = (src['episodes'] as List? ?? []).whereType<Map>().toList();
          for (var i = 0; i < rawEps.length; i++) {
            final ep = rawEps[i];
            final epId = int.tryParse((ep['id'] ?? '').toString()) ?? 0;
            if (epId <= 0) continue;
            final title = (ep['title'] ?? '').toString().trim();
            final epNum = (ep['episode_number'] ?? '').toString().trim();
            final label = title.isNotEmpty
                ? title
                : (epNum.isNotEmpty ? '第$epNum話' : '第${i + 1}話');
            eps.add(KazumiEpisodeLink(label: label, playPath: 'xifan:$epId:$srcId'));
          }
          if (eps.isNotEmpty) {
            groups.add(KazumiSourceGroup(name: '[稀飯動漫] $srcName', episodes: eps));
          }
        }
        if (groups.isNotEmpty) return groups;
      } catch (_) {}
    }
    return const [];
  }

  static String _extractInfobox(Map<String, dynamic> subj, List<String> keys) {
    final arr = subj['infobox'];
    if (arr is! List) return '';
    for (final entry in arr.whereType<Map>()) {
      final k = (entry['key'] ?? '').toString().trim();
      if (!keys.contains(k)) continue;
      final v = entry['value'];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      if (v is List) {
        final joined = v
            .whereType<Map>()
            .map((e) => (e['v'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .join(' / ');
        if (joined.isNotEmpty) return joined;
      }
    }
    return '';
  }

  Future<KazumiVodDetail> fetchDetail(String idOrUrl) async {
    final id = extractSubjectId(idOrUrl);
    if (id.isEmpty) throw Exception('缺少 Kazumi 條目 ID');

    final resPair = await Future.wait([
      _bgmGet('/v0/subjects/$id'),
      _bgmGet('/v0/subjects/$id/subjects').catchError((_) => const []),
    ]);
    final subj = Map<String, dynamic>.from(resPair[0] as Map);
    final relRaw = resPair[1];
    final targets = titleVariants(subj);

    final ruleGroups = await Future.wait([
      _queryGirigiriRule(targets),
      _queryXifanRule(targets),
    ]);
    final sourceGroups = <KazumiSourceGroup>[...ruleGroups[0], ...ruleGroups[1]];

    final mapped = mapBgmSubjectItem(subj);
    final tags = (subj['tags'] as List? ?? [])
        .whereType<Map>()
        .take(4)
        .map((t) => (t['name'] ?? '').toString().trim())
        .where((s) => s.isNotEmpty)
        .join(' / ');

    final relatedItems = <KazumiVodItem>[];
    final seenRel = <String>{id};
    if (relRaw is List) {
      for (final rel in relRaw.whereType<Map>()) {
        if (rel['type'] != 2) continue;
        final item = mapBgmSubjectItem(Map<String, dynamic>.from(rel));
        if (item != null && seenRel.add(item.id)) {
          relatedItems.add(item);
        }
      }
    }

    return KazumiVodDetail(
      id: mapped?.id ?? id,
      title: mapped?.title ?? id,
      posterUrl: mapped?.posterUrl ?? '',
      score: mapped?.score ?? '',
      category: tags.isNotEmpty ? tags : (mapped?.categoryName ?? '動畫'),
      year: mapped?.year ?? '',
      region: '日本',
      director: _extractInfobox(subj, ['导演', '监督', '动画制作']),
      actors: _extractInfobox(subj, ['别名', '配音', '主演']),
      blurb: mapped?.overview ?? '',
      status: (subj['date'] ?? '').toString(),
      sourceGroups: sourceGroups,
      relatedItems: relatedItems.take(12).toList(),
    );
  }

  Future<String?> resolvePlayStreamUrl(String rawPath) async {
    final clean = rawPath.trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('xifan:')) {
      final parts = clean.split(':');
      if (parts.length < 3) return null;
      final epId = int.tryParse(parts[1]) ?? 0;
      final srcId = int.tryParse(parts[2]) ?? 0;
      if (epId <= 0 || srcId <= 0) return null;
      final res = await _client
          .post(
            Uri.parse('$xifanApiBase/functions/v1/issue-web-playback'),
            headers: _xifanHeaders,
            body: jsonEncode({
              'action': 'fallback',
              'episode_id': epId,
              'source_id': srcId,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final url = (data['url'] ?? '').toString().trim();
      return url.isEmpty ? null : url;
    }
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return clean;
    }
    return null;
  }
}
