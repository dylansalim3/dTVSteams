import 'dart:convert';
import 'package:http/http.dart' as http;
import '../girigiri/girigiri_models.dart';
import '../girigiri/girigiri_service.dart';
import '../xifanacg/xifanacg_models.dart';
import '../xifanacg/xifanacg_service.dart';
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
  ({List<KazumiHomeSection> data, DateTime expiresAt})? _homeCache;
  final Map<String, ({KazumiVodDetail data, DateTime expiresAt})> _detailCache = {};
  DateTime? _bgmCooldownUntil;

  KazumiService({http.Client? client}) : _client = client ?? http.Client();

  bool get _isBgmInCooldown =>
      _bgmCooldownUntil != null && _bgmCooldownUntil!.isAfter(DateTime.now());

  void _markBgmUnavailable() {
    _bgmCooldownUntil = DateTime.now().add(const Duration(seconds: 60));
  }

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
    if (cleanId.startsWith('giri_')) {
      return GirigiriService.detailUrl(cleanId.substring(5));
    }
    if (cleanId.startsWith('xifan_')) {
      return XifanacgService.detailUrl(cleanId.substring(6));
    }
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

  Future<dynamic> _bgmGet(String path) async {
    if (_isBgmInCooldown) {
      throw Exception('Bangumi temporarily unavailable');
    }
    try {
      final res = await _client
          .get(Uri.parse('$bgmApiBase$path'), headers: _bgmHeaders)
          .timeout(const Duration(seconds: 5));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (res.statusCode >= 500) _markBgmUnavailable();
        throw Exception('Bangumi HTTP ${res.statusCode}');
      }
      final trimmed = res.body.trimLeft();
      if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
        _markBgmUnavailable();
        throw Exception('Bangumi returned non-JSON response');
      }
      return jsonDecode(trimmed);
    } catch (e) {
      if (e.toString().contains('TimeoutException') || e.toString().contains('SocketException')) {
        _markBgmUnavailable();
      }
      rethrow;
    }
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
    if (_isBgmInCooldown) {
      throw Exception('Bangumi temporarily unavailable');
    }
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
    final dynamic res;
    try {
      res = await _client
          .post(
            Uri.parse('$bgmApiBase/v0/search/subjects?limit=$limit&offset=$offset'),
            headers: {..._bgmHeaders, 'Content-Type': 'application/json'},
            body: jsonEncode({
              'keyword': keyword.trim(),
              'sort': sort.trim().isEmpty ? 'heat' : sort.trim(),
              'filter': filter,
            }),
          )
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      _markBgmUnavailable();
      rethrow;
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      if (res.statusCode >= 500) _markBgmUnavailable();
      throw Exception('Bangumi Search HTTP ${res.statusCode}');
    }
    final trimmed = res.body.trimLeft();
    if (!trimmed.startsWith('{')) {
      _markBgmUnavailable();
      throw Exception('Bangumi Search returned non-JSON response');
    }
    final decoded = jsonDecode(trimmed) as Map<String, dynamic>;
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

  static KazumiVodItem _fromGiriItem(dynamic item) {
    final rawId = item.id.toString();
    return KazumiVodItem(
      id: rawId.startsWith('giri_') ? rawId : 'giri_$rawId',
      title: item.title.toString(),
      detailUrl: item.detailUrl.toString(),
      posterUrl: item.posterUrl.toString(),
      score: item.score.toString(),
      status: item.status.toString(),
      year: item.year.toString(),
      region: item.region.toString().isNotEmpty ? item.region.toString() : '日本',
      categoryName: item.categoryName.toString(),
      overview: item.overview.toString(),
    );
  }

  static KazumiVodItem _fromXifanItem(dynamic item) {
    final rawId = item.id.toString();
    return KazumiVodItem(
      id: rawId.startsWith('xifan_') ? rawId : 'xifan_$rawId',
      title: item.title.toString(),
      detailUrl: item.detailUrl.toString(),
      posterUrl: item.posterUrl.toString(),
      score: item.score.toString(),
      status: item.status.toString(),
      year: item.year.toString(),
      region: item.region.toString().isNotEmpty ? item.region.toString() : '日本',
      categoryName: item.categoryName.toString(),
      overview: item.overview.toString(),
    );
  }

  Future<List<KazumiHomeSection>> _fetchFallbackHomeSections() async {
    final giri = GirigiriService(client: _client);
    final xifan = XifanacgService(client: _client);
    final emptyGiri = GirigiriPageResult(items: const [], currentPage: 1, totalPages: 1);
    final emptyXifan = XifanacgPageResult(items: const [], currentPage: 1, totalPages: 1);
    final results = await Future.wait<dynamic>([
      giri.fetchCategory(typeId: '2', page: 1).catchError((_) => emptyGiri),
      giri.fetchCategory(typeId: '2', page: 1, filter: const GirigiriFilterState(sortBy: 'hits')).catchError((_) => emptyGiri),
      giri.fetchCategory(typeId: '21', page: 1).catchError((_) => emptyGiri),
      xifan.fetchCategory(typeId: '1', page: 1).catchError((_) => emptyXifan),
      xifan.fetchCategory(typeId: '3', page: 1).catchError((_) => emptyXifan),
    ]);
    final giriRecent = (results[0] as GirigiriPageResult).items.take(14).map(_fromGiriItem).toList();
    final giriHot = (results[1] as GirigiriPageResult).items.take(14).map(_fromGiriItem).toList();
    final giriMovie = (results[2] as GirigiriPageResult).items.take(12).map(_fromGiriItem).toList();
    final xifanOngoing = (results[3] as XifanacgPageResult).items.take(14).map(_fromXifanItem).toList();
    final xifanMovie = (results[4] as XifanacgPageResult).items.take(12).map(_fromXifanItem).toList();

    final sections = <KazumiHomeSection>[];
    if (xifanOngoing.isNotEmpty) {
      sections.add(KazumiHomeSection(title: '連載新番（備援目錄）', typeId: 'calendar', items: xifanOngoing));
    } else if (giriRecent.isNotEmpty) {
      sections.add(KazumiHomeSection(title: '新番更新（備援目錄）', typeId: 'calendar', items: giriRecent));
    }
    if (giriHot.isNotEmpty) {
      sections.add(KazumiHomeSection(title: '熱門動畫（備援目錄）', typeId: 'tv', items: giriHot));
    }
    if (giriRecent.isNotEmpty && xifanOngoing.isNotEmpty) {
      sections.add(KazumiHomeSection(title: '日番精選（備援目錄）', typeId: 'home', items: giriRecent));
    }
    final movieItems = giriMovie.isNotEmpty ? giriMovie : xifanMovie;
    if (movieItems.isNotEmpty) {
      sections.add(KazumiHomeSection(title: '動畫劇場版（備援目錄）', typeId: 'movie', items: movieItems));
    }
    return sections;
  }

  Future<KazumiPageResult> _fetchFallbackCategory(
    String tid,
    int page,
    KazumiFilterState filter,
    List<KazumiFilterGroup> filterGroups,
  ) async {
    final giri = GirigiriService(client: _client);
    final giriTid = tid == 'movie' ? '21' : '2';
    final giriSort = switch (filter.sortBy) {
      'rank' => 'score',
      'match' => '',
      _ => 'hits',
    };
    try {
      final res = await giri.fetchCategory(
        typeId: giriTid,
        page: page,
        filter: GirigiriFilterState(
          vodClass: filter.tag,
          year: filter.year,
          version: tid == 'ova' ? 'OVA' : '',
          sortBy: giriSort,
        ),
      );
      if (res.items.isNotEmpty) {
        return KazumiPageResult(
          items: res.items.map(_fromGiriItem).toList(),
          currentPage: res.currentPage,
          totalPages: res.totalPages,
          totalCount: res.totalCount,
          filterGroups: filterGroups,
        );
      }
    } catch (_) {}

    final xifan = XifanacgService(client: _client);
    final xifanTid = switch (tid) {
      'movie' => '3',
      'tv' || 'calendar' => '1',
      _ => 'all',
    };
    final xifanSort = switch (filter.sortBy) {
      'rank' => 'bangumi_score',
      'match' => 'updated_at',
      _ => 'view_count',
    };
    final res = await xifan.fetchCategory(
      typeId: xifanTid,
      page: page,
      filter: XifanacgFilterState(
        tag: filter.tag,
        format: tid == 'ova' ? 'ova' : '',
        year: filter.year,
        sortBy: xifanSort,
      ),
    );
    return KazumiPageResult(
      items: res.items.map(_fromXifanItem).toList(),
      currentPage: res.currentPage,
      totalPages: res.totalPages,
      totalCount: res.totalCount,
      filterGroups: filterGroups,
    );
  }

  Future<KazumiPageResult> _fetchFallbackSearch(String query, int page) async {
    final giri = GirigiriService(client: _client);
    final xifan = XifanacgService(client: _client);
    final results = await Future.wait<dynamic>([
      giri.search(query, page: page).catchError((_) => GirigiriPageResult(items: const [], currentPage: page, totalPages: 1)),
      xifan.search(query, page: page).catchError((_) => XifanacgPageResult(items: const [], currentPage: page, totalPages: 1)),
    ]);
    final giriPage = results[0] as GirigiriPageResult;
    final xifanPage = results[1] as XifanacgPageResult;
    final items = <KazumiVodItem>[];
    final seen = <String>{};
    for (final it in giriPage.items) {
      final mapped = _fromGiriItem(it);
      if (seen.add(mapped.id)) items.add(mapped);
    }
    for (final it in xifanPage.items) {
      final mapped = _fromXifanItem(it);
      if (seen.add(mapped.id)) items.add(mapped);
    }
    return KazumiPageResult(
      items: items,
      currentPage: page,
      totalPages: items.length >= 24 ? page + 1 : page,
      totalCount: items.length,
    );
  }

  Future<List<KazumiHomeSection>> fetchHome() async {
    final cached = _homeCache;
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      return cached.data;
    }
    final emptyPage = const KazumiPageResult(items: [], currentPage: 1, totalPages: 1);
    final results = _isBgmInCooldown
        ? <dynamic>[const [], emptyPage, emptyPage, emptyPage]
        : await Future.wait([
            _bgmGet('/calendar').catchError((_) => const []),
            _postBgmSearch(sort: 'heat', page: 1, limit: 14).catchError((_) => emptyPage),
            _postBgmSearch(sort: 'rank', page: 1, limit: 14).catchError((_) => emptyPage),
            _postBgmSearch(sort: 'heat', categoryTag: '剧场版', page: 1, limit: 12).catchError((_) => emptyPage),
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
    if (sections.isEmpty) {
      sections.addAll(await _fetchFallbackHomeSections());
    }
    if (sections.isNotEmpty) {
      _homeCache = (data: sections, expiresAt: DateTime.now().add(const Duration(minutes: 5)));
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
      try {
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
        if (items.isNotEmpty) {
          return KazumiPageResult(
            items: items,
            currentPage: 1,
            totalPages: 1,
            totalCount: items.length,
            filterGroups: filterGroups,
          );
        }
      } catch (_) {}
      return _fetchFallbackCategory(tid, page, filter, filterGroups);
    }
    final categoryTag = switch (tid) {
      'tv' => 'TV',
      'movie' => '剧场版',
      'ova' => 'OVA',
      _ => '',
    };
    try {
      final res = await _postBgmSearch(
        sort: filter.sortBy,
        categoryTag: categoryTag,
        tag: filter.tag,
        year: filter.year,
        page: page,
        limit: 24,
      );
      if (res.items.isNotEmpty) {
        return KazumiPageResult(
          items: res.items,
          currentPage: res.currentPage,
          totalPages: res.totalPages,
          totalCount: res.totalCount,
          filterGroups: filterGroups,
        );
      }
    } catch (_) {}
    return _fetchFallbackCategory(tid, page, filter, filterGroups);
  }

  Future<KazumiPageResult> search(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) {
      return const KazumiPageResult(items: [], currentPage: 1, totalPages: 1);
    }
    try {
      final res = await _postBgmSearch(keyword: q, sort: 'match', page: page, limit: 24);
      if (res.items.isNotEmpty) return res;
    } catch (_) {}
    return _fetchFallbackSearch(q, page);
  }

  Future<List<KazumiSourceGroup>> _queryGirigiriRule(List<String> targets) async {
    final kws = targets.take(2).toList();
    if (kws.isEmpty) return const [];
    final giri = GirigiriService(client: _client);
    try {
      final pages = await Future.wait(
        kws.map((kw) async {
          try {
            return await giri.search(kw, page: 1);
          } catch (_) {
            return null;
          }
        }),
      ).timeout(const Duration(seconds: 5));
      var bestId = '';
      var bestScore = 0;
      for (final pageRes in pages) {
        if (pageRes == null) continue;
        for (final item in pageRes.items) {
          final s = scoreCandidateTitle(item.title, targets);
          if (s > bestScore) {
            bestScore = s;
            bestId = item.id;
          }
        }
      }
      if (bestScore < 220 || bestId.isEmpty) return const [];
      final detail = await giri.fetchDetail(bestId).timeout(const Duration(seconds: 5));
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
      return groups;
    } catch (_) {
      return const [];
    }
  }

  Future<List<KazumiSourceGroup>> _queryXifanRule(List<String> targets) async {
    final kws = targets.take(2).toList();
    if (kws.isEmpty) return const [];
    final xifan = XifanacgService(client: _client);
    try {
      final pages = await Future.wait(
        kws.map((kw) async {
          try {
            return await xifan.search(kw, page: 1);
          } catch (_) {
            return null;
          }
        }),
      ).timeout(const Duration(seconds: 5));
      var bestId = '';
      var bestScore = 0;
      for (final pageRes in pages) {
        if (pageRes == null) continue;
        for (final item in pageRes.items) {
          final s = scoreCandidateTitle(item.title, targets);
          if (s > bestScore && item.id.isNotEmpty) {
            bestScore = s;
            bestId = item.id;
          }
        }
      }
      if (bestScore < 220 || bestId.isEmpty) return const [];
      final detail = await xifan.fetchDetail(bestId).timeout(const Duration(seconds: 5));
      final groups = <KazumiSourceGroup>[];
      for (final sg in detail.sourceGroups) {
        final eps = sg.episodes
            .where((e) => e.playPath.isNotEmpty)
            .map((e) => KazumiEpisodeLink(label: e.label, playPath: 'xifan:${e.playPath}'))
            .toList();
        if (eps.isNotEmpty) {
          groups.add(KazumiSourceGroup(name: '[稀飯動漫] ${sg.name}', episodes: eps));
        }
      }
      return groups;
    } catch (_) {
      return const [];
    }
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
    final cached = _detailCache[id];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      return cached.data;
    }

    if (id.startsWith('giri_')) {
      final gDetail = await GirigiriService(client: _client).fetchDetail(id.substring(5));
      final giriGroups = <KazumiSourceGroup>[
        for (final sg in gDetail.sourceGroups)
          if (sg.episodes.any((e) => e.playPath.startsWith('http')))
            KazumiSourceGroup(
              name: '[GiriGiri] ${sg.name}',
              episodes: sg.episodes
                  .where((e) => e.playPath.startsWith('http'))
                  .map((e) => KazumiEpisodeLink(label: e.label, playPath: e.playPath))
                  .toList(),
            ),
      ];
      final xifanGroups = await _queryXifanRule(titleVariants({'name_cn': gDetail.title}));
      final detailOut = KazumiVodDetail(
        id: id,
        title: gDetail.title,
        posterUrl: gDetail.posterUrl,
        score: gDetail.score,
        category: gDetail.category,
        year: gDetail.year,
        region: gDetail.region.isNotEmpty ? gDetail.region : '日本',
        director: gDetail.director,
        actors: gDetail.actors,
        blurb: gDetail.blurb,
        status: gDetail.status,
        sourceGroups: [...giriGroups, ...xifanGroups],
        relatedItems: gDetail.relatedItems.map(_fromGiriItem).toList(),
      );
      _detailCache[id] = (data: detailOut, expiresAt: DateTime.now().add(const Duration(minutes: 5)));
      return detailOut;
    }

    if (id.startsWith('xifan_')) {
      final xDetail = await XifanacgService(client: _client).fetchDetail(id.substring(6));
      final xifanGroups = <KazumiSourceGroup>[
        for (final sg in xDetail.sourceGroups)
          if (sg.episodes.isNotEmpty)
            KazumiSourceGroup(
              name: '[稀飯動漫] ${sg.name}',
              episodes: sg.episodes
                  .map((e) => KazumiEpisodeLink(
                        label: e.label,
                        playPath: e.playPath.startsWith('xifan:') ? e.playPath : 'xifan:${e.playPath}',
                      ))
                  .toList(),
            ),
      ];
      final giriGroups = await _queryGirigiriRule(titleVariants({'name_cn': xDetail.title}));
      final detailOut = KazumiVodDetail(
        id: id,
        title: xDetail.title,
        posterUrl: xDetail.posterUrl,
        score: xDetail.score,
        category: xDetail.category,
        year: xDetail.year,
        region: '日本',
        director: xDetail.director,
        actors: xDetail.actors,
        blurb: xDetail.blurb,
        status: xDetail.status,
        sourceGroups: [...xifanGroups, ...giriGroups],
        relatedItems: const [],
      );
      _detailCache[id] = (data: detailOut, expiresAt: DateTime.now().add(const Duration(minutes: 5)));
      return detailOut;
    }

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

    final detailOut = KazumiVodDetail(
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
    _detailCache[id] = (data: detailOut, expiresAt: DateTime.now().add(const Duration(minutes: 5)));
    return detailOut;
  }

  Future<String?> resolvePlayStreamUrl(String rawPath) async {
    final clean = rawPath.trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('xifan:')) {
      return XifanacgService(client: _client).resolvePlayStreamUrl(clean);
    }
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return clean;
    }
    return null;
  }
}
