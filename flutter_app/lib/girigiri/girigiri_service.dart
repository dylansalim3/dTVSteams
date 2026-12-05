import 'dart:convert';
import 'package:http/http.dart' as http;
import 'girigiri_models.dart';

/// Client and JSON parser for GiriGiri愛 (https://ani.girigirilove.com/).
///
/// The web app is backed by a JSON MacCMS-style API at
/// `https://m3u8.girigirilove.com/api.php` and returns direct `.m3u8` URLs
/// inside `Vod/get_detail` (`vod_play_from` + `vod_play_url`).
class GirigiriService {
  static const String webBaseUrl = 'https://ani.girigirilove.com';
  static const String apiBaseUrl = 'https://m3u8.girigirilove.com/api.php';
  static const String imageBaseUrl = 'https://jpg.girigirilove.com';

  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept': 'application/json, text/plain, */*',
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    'Referer': '$webBaseUrl/',
    'Origin': webBaseUrl,
  };

  static const List<String> _defaultClasses = [
    '喜剧', '爱情', '恐怖', '动作', '科幻', '剧情', '战争', '奇幻',
    '冒险', '悬疑', '校园', '后宫', '热血', '运动', '职场', '百合',
    '乙女', '机甲', '日常', '魔法少女', '异世界', '爱抖露', '音乐', '萌',
  ];
  static const List<String> _defaultAreas = ['十月', '一月', '七月', '四月'];
  static const List<String> _defaultYears = [
    '2026', '2025', '2024', '2023', '2022', '2021', '2020', '2019',
    '2018', '2017', '2016', '2015', '2014', '2013', '2012', '2011',
    '2010', '2009', '2008', '2007', '2006', '2005', '2004', '2003',
    '2002', '2001', '2000至90年代',
  ];
  static const List<String> _defaultVersions = ['TV番', '泡面番', 'OVA'];
  static const List<String> _defaultStates = ['小说改', '漫画改', '游戏改', '原创'];
  static const List<String> _defaultLangs = ['日语', '国语'];

  static List<GirigiriFilterGroup>? _cachedFilterGroups;

  final http.Client _client;

  GirigiriService({http.Client? client}) : _client = client ?? http.Client();

  static String extractVodId(String input) {
    final trimmed = input.trim();
    final clean = trimmed.startsWith('giri_')
        ? trimmed.substring('giri_'.length).trim()
        : trimmed;
    final pathMatch =
        RegExp(r'/(?:detail|play|video)/(\d+)').firstMatch(clean);
    if (pathMatch != null) return pathMatch.group(1)!;
    final idxMatch = RegExp(r'^(\d+)-\d+-\d+$').firstMatch(clean);
    if (idxMatch != null) return idxMatch.group(1)!;
    if (RegExp(r'^\d+$').hasMatch(clean)) return clean;
    return clean;
  }

  static String detailUrl(String idOrPath) {
    final cleanId = extractVodId(idOrPath);
    return '$webBaseUrl/detail/$cleanId';
  }

  static String decodeHtmlEntities(String input) {
    if (input.isEmpty) return '';
    var out = input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ');
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '');
      return (code != null && code > 0 && code <= 0x10FFFF)
          ? String.fromCharCode(code)
          : '';
    });
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '', radix: 16);
      return (code != null && code > 0 && code <= 0x10FFFF)
          ? String.fromCharCode(code)
          : '';
    });
    return out;
  }

  static String cleanText(String? input) {
    if (input == null || input.isEmpty) return '';
    return decodeHtmlEntities(input.replaceAll(RegExp(r'<[^>]+>'), ' '))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String normalizeImageUrl(String? raw) {
    final s = decodeHtmlEntities((raw ?? '').trim());
    if (s.isEmpty || s.startsWith('data:') || s.startsWith('javascript:')) {
      return '';
    }
    if (RegExp(r'^https?://jpg\.girigirilove\.net/', caseSensitive: false)
        .hasMatch(s)) {
      return s.replaceFirst(
        RegExp(r'^https?://jpg\.girigirilove\.net', caseSensitive: false),
        imageBaseUrl,
      );
    }
    if (s.startsWith('https://') || s.startsWith('http://')) return s;
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('/')) return '$imageBaseUrl$s';
    return '$imageBaseUrl/${s.replaceFirst(RegExp(r'^\.?/'), '')}';
  }

  static String _formatScore(dynamic rawScore) {
    final s = (rawScore ?? '').toString().trim();
    if (s.isEmpty || s == '0' || s == '0.0') return '';
    return s;
  }

  static String _formatVodTime(dynamic rawTime) {
    final n = int.tryParse((rawTime ?? '').toString().trim());
    if (n != null && n > 1000000000) {
      final dt = DateTime.fromMillisecondsSinceEpoch(n * 1000, isUtc: true);
      final mm = dt.month.toString().padLeft(2, '0');
      final dd = dt.day.toString().padLeft(2, '0');
      return '${dt.year}-$mm-$dd';
    }
    return (rawTime ?? '').toString().trim();
  }

  static GirigiriVodItem? mapVodRow(
    Map<String, dynamic> row, {
    String fallbackCategory = '',
  }) {
    final id = (row['vod_id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final title = cleanText((row['vod_name'] ?? '').toString());
    if (title.isEmpty) return null;

    final typeId = (row['type_id'] ?? '').toString().trim();
    final typeName = cleanText((row['type_name'] ?? '').toString());
    final mappedCat = GirigiriCategories.nameForId(typeId);
    final categoryName = typeName.isNotEmpty
        ? typeName
        : (mappedCat.isNotEmpty ? mappedCat : fallbackCategory);

    final rawPic = (row['vod_pic'] ?? '').toString().trim();
    final pic = rawPic.isNotEmpty
        ? rawPic
        : (row['vod_pic_thumb'] ?? '').toString().trim();
    final remarks = cleanText((row['vod_remarks'] ?? '').toString());

    return GirigiriVodItem(
      id: id,
      title: title,
      detailUrl: detailUrl(id),
      posterUrl: normalizeImageUrl(pic),
      score: _formatScore(row['vod_score']),
      status: remarks,
      remarks: remarks,
      year: cleanText((row['vod_year'] ?? '').toString()),
      region: cleanText((row['vod_area'] ?? '').toString()),
      categoryName: categoryName,
      actors: cleanText((row['vod_actor'] ?? '').toString()),
      overview: cleanText((row['vod_blurb'] ?? '').toString()),
    );
  }

  static GirigiriPageResult parseListPayload(
    Map<String, dynamic> payload, {
    int page = 1,
    int limit = 24,
    String fallbackCategory = '',
    List<GirigiriFilterGroup> filterGroups = const [],
  }) {
    final info = (payload['info'] as Map?)?.cast<String, dynamic>() ?? {};
    final rawRows = (info['rows'] as List?) ?? const [];
    final items = <GirigiriVodItem>[];
    final seen = <String>{};

    for (final raw in rawRows) {
      if (raw is! Map) continue;
      final item = mapVodRow(
        raw.cast<String, dynamic>(),
        fallbackCategory: fallbackCategory,
      );
      if (item == null || !seen.add(item.id)) continue;
      items.add(item);
    }

    final total = int.tryParse((info['total'] ?? '0').toString()) ?? 0;
    final safePage = page < 1 ? 1 : page;
    final safeLimit = limit < 1 ? 24 : limit;
    final totalPages = total > 0
        ? ((total + safeLimit - 1) ~/ safeLimit).clamp(1, 99999)
        : (items.length >= safeLimit ? safePage + 1 : safePage);

    return GirigiriPageResult(
      items: items,
      currentPage: safePage,
      totalPages: totalPages,
      totalCount: total > 0 ? total : items.length,
      filterGroups: filterGroups,
    );
  }

  static List<GirigiriSourceGroup> parsePlaySources(
    String vodId,
    String vodPlayFrom,
    String vodPlayUrl,
  ) {
    final fromParts = vodPlayFrom.split(r'$$$');
    final urlParts = vodPlayUrl.split(r'$$$');
    final maxLen =
        fromParts.length > urlParts.length ? fromParts.length : urlParts.length;
    final groups = <GirigiriSourceGroup>[];

    for (var gIdx = 0; gIdx < maxLen; gIdx++) {
      final rawName =
          gIdx < fromParts.length ? fromParts[gIdx].trim() : '';
      final rawUrls = gIdx < urlParts.length ? urlParts[gIdx].trim() : '';
      if (rawUrls.isEmpty) continue;

      final episodes = <GirigiriEpisodeLink>[];
      final tokens = rawUrls.split('#');
      for (var epIdx = 0; epIdx < tokens.length; epIdx++) {
        final token = tokens[epIdx].trim();
        if (token.isEmpty) continue;
        final dIdx = token.indexOf(r'$');
        String label;
        String streamUrl;
        if (dIdx >= 0) {
          label = cleanText(token.substring(0, dIdx));
          if (label.isEmpty) label = '第${episodes.length + 1}集';
          streamUrl = token.substring(dIdx + 1).trim();
        } else {
          label = '第${episodes.length + 1}集';
          streamUrl = token;
        }
        if (streamUrl.isEmpty) continue;
        final playPath =
            (streamUrl.startsWith('http://') || streamUrl.startsWith('https://'))
                ? streamUrl
                : '$vodId-$gIdx-$epIdx';
        episodes.add(GirigiriEpisodeLink(label: label, playPath: playPath));
      }

      if (episodes.isNotEmpty) {
        groups.add(
          GirigiriSourceGroup(
            name: rawName.isEmpty ? '線路 ${groups.length + 1}' : rawName,
            episodes: episodes,
          ),
        );
      }
    }
    return groups;
  }

  static GirigiriVodDetail parseDetailPayload(
    Map<String, dynamic> payload, {
    String fallbackId = '',
  }) {
    final info = (payload['info'] as Map?)?.cast<String, dynamic>() ?? {};
    final rawId = (info['vod_id'] ?? '').toString().trim();
    final id = rawId.isNotEmpty ? rawId : extractVodId(fallbackId);
    final typeId = (info['type_id'] ?? '').toString().trim();
    final typeName = cleanText((info['type_name'] ?? '').toString());
    final category =
        typeName.isNotEmpty ? typeName : GirigiriCategories.nameForId(typeId);
    final rawPic = (info['vod_pic'] ?? '').toString().trim();
    final pic = rawPic.isNotEmpty
        ? rawPic
        : (info['vod_pic_thumb'] ?? '').toString().trim();
    final overviewHtml = cleanText((info['vod_content'] ?? '').toString());
    final overviewBlurb = cleanText((info['vod_blurb'] ?? '').toString());
    final remarks = cleanText((info['vod_remarks'] ?? '').toString());
    final status = remarks.isNotEmpty ? remarks : _formatVodTime(info['vod_time']);
    final playFrom = (info['vod_play_from'] ?? '').toString();
    final playUrl = (info['vod_play_url'] ?? '').toString();

    return GirigiriVodDetail(
      id: id,
      title: cleanText((info['vod_name'] ?? '').toString()),
      posterUrl: normalizeImageUrl(pic),
      score: _formatScore(info['vod_score']),
      category: category,
      year: cleanText((info['vod_year'] ?? '').toString()),
      region: cleanText((info['vod_area'] ?? '').toString()),
      director: cleanText((info['vod_director'] ?? '').toString()),
      actors: cleanText((info['vod_actor'] ?? '').toString()),
      blurb: overviewHtml.isNotEmpty ? overviewHtml : overviewBlurb,
      status: status,
      sourceGroups: parsePlaySources(id, playFrom, playUrl),
      relatedItems: const [],
    );
  }

  static List<GirigiriFilterGroup> buildFilterGroups({
    List<String> classes = _defaultClasses,
    List<String> areas = _defaultAreas,
    List<String> years = _defaultYears,
    List<String> versions = _defaultVersions,
    List<String> states = _defaultStates,
    List<String> langs = _defaultLangs,
  }) {
    List<GirigiriFilterOption> toOpts(List<String> vals) => [
          const GirigiriFilterOption(label: '全部', value: ''),
          for (final v in vals) GirigiriFilterOption(label: v, value: v),
        ];
    return [
      GirigiriFilterGroup(title: '類型', key: 'class', options: toOpts(classes)),
      GirigiriFilterGroup(title: '季度', key: 'area', options: toOpts(areas)),
      GirigiriFilterGroup(title: '年份', key: 'year', options: toOpts(years)),
      GirigiriFilterGroup(title: '版本', key: 'version', options: toOpts(versions)),
      GirigiriFilterGroup(title: '改編', key: 'state', options: toOpts(states)),
      GirigiriFilterGroup(title: '語言', key: 'lang', options: toOpts(langs)),
    ];
  }

  Future<Map<String, dynamic>> _fetchJson(String path) async {
    final uri = Uri.parse(
      '$apiBaseUrl${path.startsWith('/') ? path : '/$path'}',
    );
    final res = await _client
        .get(uri, headers: defaultHeaders)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('GiriGiri API HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw Exception('GiriGiri API 格式錯誤');
    }
    final code = int.tryParse((decoded['code'] ?? '0').toString()) ?? 0;
    if (code != 1 && code != 200) {
      throw Exception((decoded['msg'] ?? 'GiriGiri API error').toString());
    }
    return decoded;
  }

  Future<List<GirigiriFilterGroup>> _fetchFilterGroups() async {
    if (_cachedFilterGroups != null) return _cachedFilterGroups!;
    try {
      final results = await Future.wait([
        _fetchJson('/Vod/get_class?type_id_1=0').catchError((_) => <String, dynamic>{}),
        _fetchJson('/Vod/get_area?type_id_1=0').catchError((_) => <String, dynamic>{}),
        _fetchJson('/Vod/get_year?type_id_1=0').catchError((_) => <String, dynamic>{}),
        _fetchJson('/Vod/getAllTagOption').catchError((_) => <String, dynamic>{}),
      ]);
      List<String> rows(Map<String, dynamic> map, String key, {bool reverse = false}) {
        final info = map['info'];
        if (info is! Map) return const [];
        final list = info[key];
        if (list is! List) return const [];
        final out = list.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
        return reverse ? out.reversed.toList() : out;
      }

      final classes = rows(results[0], 'rows');
      final areas = rows(results[1], 'rows');
      final years = rows(results[2], 'rows', reverse: true);
      final versions = rows(results[3], 'vod_version');
      final states = rows(results[3], 'vod_state');
      final langs = rows(results[3], 'vod_lang');

      _cachedFilterGroups = buildFilterGroups(
        classes: classes.isNotEmpty ? classes : _defaultClasses,
        areas: areas.isNotEmpty ? areas : _defaultAreas,
        years: years.isNotEmpty ? years : _defaultYears,
        versions: versions.isNotEmpty ? versions : _defaultVersions,
        states: states.isNotEmpty ? states : _defaultStates,
        langs: langs.isNotEmpty ? langs : _defaultLangs,
      );
      return _cachedFilterGroups!;
    } catch (_) {
      return buildFilterGroups();
    }
  }

  Future<List<GirigiriHomeSection>> fetchHome() async {
    final paths = [
      ('日番更新', '2', '/Vod/get_list?type_id=2&offset=0&limit=12'),
      ('熱門日番', '2', '/Vod/get_list?type_id=2&offset=0&limit=12&orderby=hits'),
      ('劇場版', '21', '/Vod/get_list?type_id=21&offset=0&limit=12'),
      ('美番精選', '3', '/Vod/get_list?type_id=3&offset=0&limit=12'),
      ('真人番劇', '20', '/Vod/get_list?type_id=20&offset=0&limit=12'),
    ];
    Object? firstErr;
    final responses = await Future.wait(
      paths.map((spec) => _fetchJson(spec.$3).then<Map<String, dynamic>?>((v) => v).catchError((Object e) {
            firstErr ??= e;
            return null;
          })),
    );
    final sections = <GirigiriHomeSection>[];
    for (var i = 0; i < paths.length; i++) {
      final payload = responses[i];
      if (payload == null) continue;
      final (title, typeId, _) = paths[i];
      final parsed = parseListPayload(
        payload,
        page: 1,
        limit: 12,
        fallbackCategory: GirigiriCategories.nameForId(typeId),
      );
      if (parsed.items.isNotEmpty) {
        sections.add(
          GirigiriHomeSection(title: title, typeId: typeId, items: parsed.items),
        );
      }
    }
    if (sections.isEmpty) {
      try {
        final fallbackPayload = await _fetchJson('/Vod/get_list?offset=0&limit=24');
        final parsed = parseListPayload(fallbackPayload, page: 1, limit: 24, fallbackCategory: '日番');
        if (parsed.items.isNotEmpty) {
          sections.add(GirigiriHomeSection(title: '精選動畫', typeId: '2', items: parsed.items));
        }
      } catch (e) {
        firstErr ??= e;
      }
    }
    if (sections.isEmpty && firstErr != null) {
      throw firstErr!;
    }
    return sections;
  }

  Future<GirigiriPageResult> fetchCategory({
    required String typeId,
    int page = 1,
    GirigiriFilterState filter = const GirigiriFilterState(),
  }) async {
    final effType = (typeId.trim().isEmpty || typeId.trim() == 'home')
        ? '2'
        : typeId.trim();
    final safePage = page < 1 ? 1 : page;
    const limit = 24;
    final offset = (safePage - 1) * limit;
    final qp = <String, String>{
      'type_id': effType,
      'offset': '$offset',
      'limit': '$limit',
      if (filter.sortBy.isNotEmpty) 'orderby': filter.sortBy,
      if (filter.vodClass.isNotEmpty) 'vod_class': filter.vodClass,
      if (filter.area.isNotEmpty) 'vod_area': filter.area,
      if (filter.year.isNotEmpty) 'vod_year': filter.year,
      if (filter.version.isNotEmpty) 'vod_version': filter.version,
      if (filter.state.isNotEmpty) 'vod_state': filter.state,
      if (filter.lang.isNotEmpty) 'vod_lang': filter.lang,
    };
    final qs = Uri(queryParameters: qp).query;
    final results = await Future.wait([
      _fetchJson('/Vod/get_list?$qs'),
      _fetchFilterGroups(),
    ]);
    return parseListPayload(
      results[0] as Map<String, dynamic>,
      page: safePage,
      limit: limit,
      fallbackCategory: GirigiriCategories.nameForId(effType),
      filterGroups: results[1] as List<GirigiriFilterGroup>,
    );
  }

  Future<GirigiriPageResult> search(String query, {int page = 1}) async {
    final q = query.trim();
    final safePage = page < 1 ? 1 : page;
    if (q.isEmpty) {
      return GirigiriPageResult(
        items: const [],
        currentPage: safePage,
        totalPages: 1,
      );
    }
    const limit = 24;
    final offset = (safePage - 1) * limit;
    final qs = Uri(queryParameters: {
      'vod_name': q,
      'offset': '$offset',
      'limit': '$limit',
    }).query;
    final payload = await _fetchJson('/Vod/get_list?$qs');
    return parseListPayload(payload, page: safePage, limit: limit);
  }

  Future<GirigiriVodDetail> fetchDetail(String idOrUrl) async {
    final vodId = extractVodId(idOrUrl);
    if (vodId.isEmpty) {
      throw Exception('缺少影片 ID');
    }
    final payload = await _fetchJson(
      '/Vod/get_detail?vod_id=${Uri.encodeQueryComponent(vodId)}',
    );
    final detail = parseDetailPayload(payload, fallbackId: vodId);
    final info = payload['info'];
    final rawTypeId = (info is Map ? info['type_id']?.toString() ?? '' : '').trim();
    final recTypeId = (rawTypeId.isNotEmpty && rawTypeId != '0') ? rawTypeId : '2';
    try {
      final relPayload = await _fetchJson(
        '/Vod/get_list?type_id=${Uri.encodeQueryComponent(recTypeId)}&offset=0&limit=13&orderby=hits',
      );
      final related = parseListPayload(
        relPayload,
        page: 1,
        limit: 13,
        fallbackCategory: detail.category.isNotEmpty
            ? detail.category
            : GirigiriCategories.nameForId(recTypeId),
      ).items.where((it) => it.id != vodId).take(12).toList();
      if (related.isNotEmpty) {
        return GirigiriVodDetail(
          id: detail.id,
          title: detail.title,
          posterUrl: detail.posterUrl,
          score: detail.score,
          category: detail.category,
          year: detail.year,
          region: detail.region,
          director: detail.director,
          actors: detail.actors,
          blurb: detail.blurb,
          status: detail.status,
          sourceGroups: detail.sourceGroups,
          relatedItems: related,
        );
      }
    } catch (_) {
      // Best-effort related fetch; never block detail view.
    }
    return detail;
  }
}
