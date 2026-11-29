import 'dart:convert';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'duboku_models.dart';

/// Client and HTML/JS/HLS parser for Duboku (https://www.dbku.tv/ & https://www.dbkk.cc/)
/// reverse-engineered via api-anything.
class DubokuService {
  static const String baseUrl = 'https://www.dbku.tv';
  static const String dbkkBaseUrl = 'https://www.dbkk.cc';

  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7',
    'Referer': '$baseUrl/',
  };

  final http.Client _client;

  DubokuService({http.Client? client}) : _client = client ?? http.Client();

  /// Builds the MacCMS category/filter listing URL:
  /// `/vodshow/{typeId}-{area}-{by}-{class}-{lang}-{letter}---{page}---{year}.html`
  static String categoryUrl(
    int typeId, {
    int page = 1,
    DubokuFilterState? filter,
  }) {
    final safePage = page < 1 ? 1 : page;
    final f = filter ?? const DubokuFilterState();
    String enc(String v) => v.trim().isEmpty ? '' : Uri.encodeComponent(v.trim());
    return '$baseUrl/vodshow/$typeId-${enc(f.area)}-${enc(f.sortBy)}-${enc(f.subClass)}-${enc(f.lang)}-${enc(f.letter)}---$safePage---${enc(f.year)}.html';
  }

  /// Builds the MacCMS search URL.
  static String searchUrl(String query, {int page = 1}) {
    final trimmed = query.trim();
    if (page <= 1) {
      return '$baseUrl/vodsearch/-------------.html?wd=${Uri.encodeQueryComponent(trimmed)}';
    }
    return '$baseUrl/vodsearch/${Uri.encodeComponent(trimmed)}----------$page---.html';
  }

  /// Builds the dbkk.cc Hong Kong drama listing URL (`/vtype/tv.html?country=hk...`).
  static String dbkkHkCategoryUrl({
    int page = 1,
    DubokuFilterState? filter,
  }) {
    final safePage = page < 1 ? 1 : page;
    final f = filter ?? const DubokuFilterState();
    final params = <String, String>{
      'country': f.area == '台湾' ? 'tw' : 'hk',
    };
    if (f.subClass.isNotEmpty) {
      params['cat'] = f.subClass;
    }
    if (f.year.isNotEmpty) {
      params['year'] = f.year;
    }
    if (safePage > 1) {
      params['page'] = safePage.toString();
    }
    return Uri.parse('$dbkkBaseUrl/vtype/tv.html')
        .replace(queryParameters: params)
        .toString();
  }

  /// Builds the dbkk.cc search URL (`/vodsearch?wd=...`).
  static String dbkkSearchUrl(String query) {
    return Uri.parse('$dbkkBaseUrl/vodsearch')
        .replace(queryParameters: {'wd': query.trim()})
        .toString();
  }

  /// Builds the recent updates URL (`/label/new.html`).
  static String recentUpdatesUrl() => '$baseUrl/label/new.html';

  /// Builds the detail page URL for a VOD ID or path.
  static String detailUrl(String idOrPath) {
    final trimmed = idOrPath.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/detail/')) {
      return '$dbkkBaseUrl$trimmed';
    }
    if (trimmed.startsWith('/')) {
      return '$baseUrl$trimmed';
    }
    final cleanId = extractVodId(trimmed);
    if (cleanId.startsWith('cc_')) {
      return '$dbkkBaseUrl/detail/${cleanId.substring(3)}';
    }
    return '$baseUrl/voddetail/$cleanId.html';
  }

  /// Builds the play page URL for a `/vodplay/...html`, `/play/...`, `/dbkp/...`, or full URL.
  static String playUrl(String pathOrUrl) {
    final trimmed = pathOrUrl.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/play/') || trimmed.startsWith('/dbkp/')) {
      return '$dbkkBaseUrl$trimmed';
    }
    if (trimmed.startsWith('/')) {
      return '$baseUrl$trimmed';
    }
    return '$baseUrl/vodplay/$trimmed.html';
  }

  Future<List<DubokuHomeSection>> fetchHome() async {
    final res = await _client
        .get(Uri.parse('$baseUrl/'), headers: defaultHeaders)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Duboku home HTTP ${res.statusCode}');
    }
    return parseHomeHtml(res.body);
  }

  Future<List<DubokuHomeSection>> fetchRecentUpdates() async {
    final res = await _client
        .get(Uri.parse(recentUpdatesUrl()), headers: defaultHeaders)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Duboku updates HTTP ${res.statusCode}');
    }
    return parseRecentUpdatesHtml(res.body);
  }

  static String _normalizeTitleKey(String title) {
    return title
        .toLowerCase()
        .replaceAll(RegExp(r'[\s·・:：\-—_（）()《》【】\[\]]+'), '');
  }

  static bool _isDetailHref(String href) =>
      href.contains('/voddetail/') || href.contains('/detail/');

  static Map<String, String> _headersForUrl(String url) {
    if (url.contains('dbkk.cc')) {
      return {
        ...defaultHeaders,
        'Referer': '$dbkkBaseUrl/',
      };
    }
    return defaultHeaders;
  }

  Future<DubokuPageResult> fetchCategory(
    int typeId, {
    int page = 1,
    DubokuFilterState? filter,
  }) async {
    if (typeId == 20) {
      return _fetchHkCategory(page: page, filter: filter);
    }
    final url = categoryUrl(typeId, page: page, filter: filter);
    final res = await _client
        .get(Uri.parse(url), headers: defaultHeaders)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Duboku HTTP ${res.statusCode}');
    }
    return parseCategoryHtml(res.body, currentPage: page);
  }

  Future<DubokuPageResult> _fetchHkCategory({
    int page = 1,
    DubokuFilterState? filter,
  }) async {
    final dbkkUrl = dbkkHkCategoryUrl(page: page, filter: filter);
    final dbkuUrl = categoryUrl(20, page: page, filter: filter);

    Future<DubokuPageResult?> fetchDbkk() async {
      try {
        final res = await _client
            .get(Uri.parse(dbkkUrl), headers: _headersForUrl(dbkkUrl))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          return parseCategoryHtml(
            res.body,
            currentPage: page,
            sourceBaseUrl: dbkkBaseUrl,
          );
        }
      } catch (_) {}
      return null;
    }

    Future<DubokuPageResult?> fetchDbku() async {
      try {
        final res = await _client
            .get(Uri.parse(dbkuUrl), headers: defaultHeaders)
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          return parseCategoryHtml(
            res.body,
            currentPage: page,
            sourceBaseUrl: baseUrl,
          );
        }
      } catch (_) {}
      return null;
    }

    final results = await Future.wait([
      fetchDbkk(),
      if (page == 1) fetchDbku() else Future.value(null),
    ]);
    final dbkkRes = results[0];
    final dbkuRes = results[1];

    if (dbkkRes == null && dbkuRes == null) {
      throw Exception('Duboku HK drama fetch failed');
    }
    if (dbkkRes == null) return dbkuRes!;
    if (dbkuRes == null || page > 1) return dbkkRes;

    final merged = <DubokuVodItem>[];
    final seenIds = <String>{};
    final seenTitles = <String>{};
    for (final item in [...dbkkRes.items, ...dbkuRes.items]) {
      final titleKey = _normalizeTitleKey(item.title);
      if (!seenIds.add(item.id)) continue;
      if (titleKey.isNotEmpty && !seenTitles.add(titleKey)) continue;
      merged.add(item);
    }

    return DubokuPageResult(
      items: merged,
      currentPage: dbkkRes.currentPage,
      totalPages: dbkkRes.totalPages,
      filterGroups: dbkkRes.filterGroups.isNotEmpty
          ? dbkkRes.filterGroups
          : dbkuRes.filterGroups,
    );
  }

  Future<DubokuPageResult> search(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return DubokuPageResult(items: const [], currentPage: page, totalPages: 1);
    }
    final dbkuUrl = searchUrl(trimmed, page: page);
    final dbkkUrl = dbkkSearchUrl(trimmed);

    Object? lastError;

    Future<DubokuPageResult?> fetchDbku() async {
      try {
        final res = await _client
            .get(Uri.parse(dbkuUrl), headers: defaultHeaders)
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          return parseSearchHtml(
            res.body,
            currentPage: page,
            sourceBaseUrl: baseUrl,
          );
        }
        lastError = Exception('Duboku search HTTP ${res.statusCode}');
      } catch (e) {
        lastError = e;
      }
      return null;
    }

    Future<DubokuPageResult?> fetchDbkk() async {
      try {
        final res = await _client
            .get(Uri.parse(dbkkUrl), headers: _headersForUrl(dbkkUrl))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          return parseSearchHtml(
            res.body,
            currentPage: page,
            sourceBaseUrl: dbkkBaseUrl,
          );
        }
      } catch (_) {}
      return null;
    }

    final results = await Future.wait([
      fetchDbku(),
      if (page == 1) fetchDbkk() else Future.value(null),
    ]);
    final dbkuRes = results[0];
    final dbkkRes = results[1];

    if (dbkuRes == null && dbkkRes == null) {
      throw lastError ?? Exception('Duboku search failed');
    }
    if (dbkkRes == null || dbkkRes.items.isEmpty) return dbkuRes!;
    if (dbkuRes == null || dbkuRes.items.isEmpty) return dbkkRes;

    final merged = <DubokuVodItem>[];
    final seenIds = <String>{};
    final seenTitles = <String>{};
    for (final item in [...dbkuRes.items, ...dbkkRes.items]) {
      final titleKey = _normalizeTitleKey(item.title);
      if (!seenIds.add(item.id)) continue;
      if (titleKey.isNotEmpty && !seenTitles.add(titleKey)) continue;
      merged.add(item);
    }

    return DubokuPageResult(
      items: merged,
      currentPage: dbkuRes.currentPage,
      totalPages: dbkuRes.totalPages > dbkkRes.totalPages
          ? dbkuRes.totalPages
          : dbkkRes.totalPages,
    );
  }

  Future<DubokuVodDetail> fetchDetail(String idOrUrl) async {
    final url = detailUrl(idOrUrl);
    final sourceBase = url.contains('dbkk.cc') ? dbkkBaseUrl : baseUrl;
    final res = await _client
        .get(Uri.parse(url), headers: _headersForUrl(url))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Duboku detail HTTP ${res.statusCode}');
    }
    return parseDetailHtml(
      res.body,
      extractVodId(idOrUrl),
      sourceBaseUrl: sourceBase,
    );
  }

  Future<String?> fetchPlayStreamUrl(String playPathOrUrl) async {
    final url = playUrl(playPathOrUrl);
    final res = await _client
        .get(Uri.parse(url), headers: _headersForUrl(url))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Duboku play HTTP ${res.statusCode}');
    }
    final direct = parsePlayStreamUrl(res.body);
    if (direct != null && direct.isNotEmpty) return direct;

    // dbkk.cc /play/{id}-{ep} wrapper fetches /dbkp/{id}/{ep} dynamically via jQuery $.get
    final dbkpPath = extractDbkpPath(res.body);
    if (dbkpPath != null) {
      final dbkpUrl = '$dbkkBaseUrl$dbkpPath';
      final dbkpRes = await _client
          .get(Uri.parse(dbkpUrl), headers: _headersForUrl(dbkpUrl))
          .timeout(const Duration(seconds: 12));
      if (dbkpRes.statusCode == 200) {
        return parsePlayStreamUrl(dbkpRes.body);
      }
    }
    return null;
  }

  /// Extracts numeric VOD ID (or `cc_<id>` for dbkk.cc) from URLs, IDs, or `dbku_` keys.
  static String extractVodId(String input) {
    final trimmed = input.trim();
    final dbkuCcPrefix = RegExp(r'^dbku_(cc_\d+)$').firstMatch(trimmed);
    if (dbkuCcPrefix != null) return dbkuCcPrefix.group(1)!;
    final rawCc = RegExp(r'^(cc_\d+)$').firstMatch(trimmed);
    if (rawCc != null) return rawCc.group(1)!;
    final dbkuPrefix = RegExp(r'^dbku_(\d+)$').firstMatch(trimmed);
    if (dbkuPrefix != null) return dbkuPrefix.group(1)!;
    final detailMatch = RegExp(r'/voddetail/(\d+)\.html').firstMatch(trimmed);
    if (detailMatch != null) return detailMatch.group(1)!;
    final dbkkDetailMatch = RegExp(r'/detail/(\d+)').firstMatch(trimmed);
    if (dbkkDetailMatch != null) return 'cc_${dbkkDetailMatch.group(1)!}';
    final playMatch = RegExp(r'/vodplay/(\d+)-\d+-\d+\.html').firstMatch(trimmed);
    if (playMatch != null) return playMatch.group(1)!;
    final dbkkPlayMatch = RegExp(r'/(?:play|dbkp)/(\d+)[/-]').firstMatch(trimmed);
    if (dbkkPlayMatch != null) return 'cc_${dbkkPlayMatch.group(1)!}';
    final digits = RegExp(r'^\d+$').firstMatch(trimmed);
    if (digits != null) return digits.group(0)!;
    return trimmed;
  }

  static String resolveAbsoluteUrl(String raw, {String sourceBaseUrl = baseUrl}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    if (trimmed.startsWith('/')) {
      return '$sourceBaseUrl$trimmed';
    }
    return '$sourceBaseUrl/$trimmed';
  }

  /// Parses homepage panels (`热剧推荐`, `陆剧`, `日韩剧`, `台泰剧`, `短剧`, `电影`, `综艺`, `动漫`).
  static List<DubokuHomeSection> parseHomeHtml(String html) {
    final document = html_parser.parse(html);
    final sections = <DubokuHomeSection>[];

    for (final panel in document.querySelectorAll('.myui-panel')) {
      final heading = panel.querySelector('.myui-panel__head h3.title');
      if (heading == null) continue;
      final sectionTitle = heading.text.trim();
      if (sectionTitle.isEmpty) continue;

      final moreHref = panel.querySelector('.myui-panel__head a.more')?.attributes['href'] ?? '';
      final typeMatch = RegExp(r'/vodtype/(\d+)\.html').firstMatch(moreHref);
      final typeId = typeMatch != null ? int.tryParse(typeMatch.group(1)!) : null;

      final items = _parseVodListNodes(panel.querySelectorAll('ul.myui-vodlist li'));
      if (items.isNotEmpty) {
        sections.add(DubokuHomeSection(title: sectionTitle, typeId: typeId, items: items));
      }
    }
    return sections;
  }

  /// Parses `/label/new.html` recent updates panels.
  static List<DubokuHomeSection> parseRecentUpdatesHtml(String html) {
    final document = html_parser.parse(html);
    final sections = <DubokuHomeSection>[];

    final heads = document.querySelectorAll('.myui-panel_hd');
    for (final head in heads) {
      final title = head.querySelector('h3.title')?.text.trim() ?? '';
      if (title.isEmpty) continue;
      final moreHref = head.querySelector('a.more')?.attributes['href'] ?? '';
      final typeMatch = RegExp(r'/vodtype/(\d+)\.html').firstMatch(moreHref);
      final typeId = typeMatch != null ? int.tryParse(typeMatch.group(1)!) : null;

      final parent = head.parent;
      final body = parent?.querySelector('.myui-panel_bd');
      if (body == null) continue;

      final items = <DubokuVodItem>[];
      final seenIds = <String>{};
      for (final li in body.querySelectorAll('ul.myui-vodlist__media li')) {
        final thumb = li.querySelector('a.myui-vodlist__thumb');
        final titleAnchor = li.querySelector('h4.title a') ?? thumb;
        if (titleAnchor == null) continue;
        final href = titleAnchor.attributes['href']?.trim() ?? '';
        if (href.isEmpty || !href.contains('/voddetail/')) continue;
        final id = extractVodId(href);
        if (!seenIds.add(id)) continue;

        final itemTitle = titleAnchor.text.trim().isNotEmpty
            ? titleAnchor.text.trim()
            : (thumb?.attributes['title']?.trim() ?? '');
        if (itemTitle.isEmpty) continue;

        String actors = '';
        String categoryName = '';
        String region = '';
        for (final p in li.querySelectorAll('.detail p')) {
          final text = p.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (text.startsWith('主演：')) {
            actors = text.substring(3).trim();
          } else if (text.contains('类型：')) {
            final catM = RegExp(r'类型：\s*([^，\s]+)').firstMatch(text);
            final regM = RegExp(r'地区：\s*(\S+)').firstMatch(text);
            categoryName = catM?.group(1)?.trim() ?? '';
            region = regM?.group(1)?.trim() ?? '';
          }
        }

        items.add(
          DubokuVodItem(
            id: id,
            title: itemTitle,
            detailUrl: resolveAbsoluteUrl(href),
            posterUrl: _extractPoster(thumb),
            actors: actors,
            categoryName: categoryName,
            region: region,
          ),
        );
      }

      if (items.isNotEmpty) {
        sections.add(DubokuHomeSection(title: title, typeId: typeId, items: items));
      }
    }

    return sections;
  }

  /// Parses `ul.myui-vodlist li` cards and `ul.myui-screen__list` filters from `/vodshow/...html` or `/vtype/...`.
  static DubokuPageResult parseCategoryHtml(
    String html, {
    int currentPage = 1,
    String sourceBaseUrl = baseUrl,
  }) {
    final document = html_parser.parse(html);
    final items = _parseVodListNodes(
      document.querySelectorAll('ul.myui-vodlist li'),
      sourceBaseUrl: sourceBaseUrl,
    );
    final filterGroups = _parseFilterGroups(document);
    final pagination = _parsePagination(document, currentPage: currentPage);
    return DubokuPageResult(
      items: items,
      currentPage: pagination.$1,
      totalPages: pagination.$2,
      filterGroups: filterGroups,
    );
  }

  static List<DubokuVodItem> _parseVodListNodes(
    List<dynamic> nodes, {
    String sourceBaseUrl = baseUrl,
  }) {
    final items = <DubokuVodItem>[];
    final seenIds = <String>{};

    for (final li in nodes) {
      final thumb = li.querySelector('a.myui-vodlist__thumb');
      final titleAnchor = li.querySelector('h4.title a') ?? thumb;
      if (titleAnchor == null) continue;

      final href = (titleAnchor.attributes['href'] as String?)?.trim() ??
          (thumb?.attributes['href'] as String?)?.trim() ??
          '';
      if (href.isEmpty || !_isDetailHref(href)) continue;

      final id = extractVodId(href);
      if (!seenIds.add(id)) continue;

      final titleAttr = (titleAnchor.attributes['title'] as String?)?.trim() ?? '';
      final rawTitle = titleAttr.isNotEmpty ? titleAttr : (titleAnchor.text as String).trim();
      if (rawTitle.isEmpty) continue;

      final poster = _extractPoster(thumb, sourceBaseUrl: sourceBaseUrl);
      final score = (li.querySelector('span.pic-tag span.tag')?.text as String?)?.trim() ?? '';
      final status = (li.querySelector('span.pic-text')?.text as String?)?.trim() ?? '';
      final actors = (li.querySelector('p.text')?.text as String?)?.trim() ?? '';

      items.add(
        DubokuVodItem(
          id: id,
          title: rawTitle,
          detailUrl: resolveAbsoluteUrl(href, sourceBaseUrl: sourceBaseUrl),
          posterUrl: poster,
          score: score,
          status: status,
          actors: actors,
        ),
      );
    }
    return items;
  }

  static List<DubokuFilterGroup> _parseFilterGroups(dynamic document) {
    final groups = <DubokuFilterGroup>[];
    for (final ul in document.querySelectorAll('ul.myui-screen__list')) {
      final anchors = ul.querySelectorAll('li a');
      if (anchors.isEmpty) continue;
      final groupTitle = (anchors.first.text as String).trim();
      if (groupTitle.isEmpty) continue;

      final String key;
      if (groupTitle == '类型') {
        key = 'type';
      } else if (groupTitle == '剧情') {
        key = 'class';
      } else if (groupTitle == '地区') {
        key = 'area';
      } else if (groupTitle == '年份') {
        key = 'year';
      } else if (groupTitle == '语言') {
        key = 'lang';
      } else if (groupTitle == '字母') {
        key = 'letter';
      } else if (groupTitle == '排序') {
        key = 'by';
      } else {
        continue;
      }

      final options = <DubokuFilterOption>[];
      for (var i = 1; i < anchors.length; i++) {
        final a = anchors[i];
        final label = (a.text as String).trim();
        final href = (a.attributes['href'] as String?)?.trim() ?? '';
        if (label.isEmpty || href.isEmpty) continue;

        if (key != 'type' && (label == '全部' || label == '时间')) {
          options.add(DubokuFilterOption(label: label, value: ''));
          continue;
        }
        final val = _extractFilterValueFromHref(href, key) ?? label;
        options.add(DubokuFilterOption(label: label, value: val));
      }

      if (options.isNotEmpty) {
        groups.add(DubokuFilterGroup(title: groupTitle, key: key, options: options));
      }
    }
    return groups;
  }

  static String? _extractFilterValueFromHref(String href, String key) {
    if (href.contains('/vtype/')) {
      final uri = Uri.tryParse(href.replaceAll('&amp;', '&'));
      if (uri == null) return null;
      return switch (key) {
        'area' => uri.queryParameters['country'] == 'tw'
            ? '台湾'
            : (uri.queryParameters['country'] == 'hk' ? '香港' : uri.queryParameters['country']),
        'class' => uri.queryParameters['cat'] ?? '',
        'year' => uri.queryParameters['year'] ?? '',
        _ => null,
      };
    }

    final match = RegExp(r'/vodshow/([^/]+)\.html').firstMatch(href);
    if (match == null) return null;
    final parts = match.group(1)!.split('-');
    if (parts.length < 12) return null;

    final int idx = switch (key) {
      'type' => 0,
      'area' => 1,
      'by' => 2,
      'class' => 3,
      'lang' => 4,
      'letter' => 5,
      'year' => 11,
      _ => -1,
    };
    if (idx < 0 || idx >= parts.length) return null;
    final raw = parts[idx];
    if (raw.isEmpty) return '';
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }

  /// Parses `ul.myui-vodlist__media li` results from `/vodsearch/...html` or `/vodsearch?wd=...`.
  static DubokuPageResult parseSearchHtml(
    String html, {
    int currentPage = 1,
    String sourceBaseUrl = baseUrl,
  }) {
    final document = html_parser.parse(html);
    final nodes = document.querySelectorAll('ul.myui-vodlist__media li');
    final items = <DubokuVodItem>[];
    final seenIds = <String>{};

    for (final li in nodes) {
      final thumb = li.querySelector('a.myui-vodlist__thumb');
      final titleAnchor = li.querySelector('h4.title a') ?? thumb;
      if (titleAnchor == null) continue;

      final href = titleAnchor.attributes['href']?.trim() ??
          thumb?.attributes['href']?.trim() ??
          '';
      if (href.isEmpty || !_isDetailHref(href)) continue;

      final id = extractVodId(href);
      if (!seenIds.add(id)) continue;

      final rawTitle = titleAnchor.text.trim().isNotEmpty
          ? titleAnchor.text.trim()
          : (thumb?.attributes['title']?.trim() ?? '');
      if (rawTitle.isEmpty) continue;

      final poster = _extractPoster(thumb, sourceBaseUrl: sourceBaseUrl);
      final score = li.querySelector('span.tag')?.text.trim() ?? '';
      final status = li.querySelector('span.pic-text')?.text.trim() ?? '';

      String director = '';
      String actors = '';
      String categoryName = '';
      String region = '';
      String year = '';
      String overview = '';

      for (final p in li.querySelectorAll('div.detail p')) {
        final text = p.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.startsWith('导演：')) {
          director = text.substring(3).trim();
        } else if (text.startsWith('主演：')) {
          actors = text.substring(3).trim();
        } else if (text.startsWith('简介：')) {
          overview = text
              .substring(3)
              .replaceAll(RegExp(r'详情\s*>?\s*$'), '')
              .trim();
        } else if (text.contains('分类：')) {
          final catMatch = RegExp(r'分类：\s*([^\s地区年份]+)').firstMatch(text);
          final regMatch = RegExp(r'地区：\s*([^\s年份]+)').firstMatch(text);
          final yearMatch = RegExp(r'年份：\s*(\S+)').firstMatch(text);
          categoryName = catMatch?.group(1)?.trim() ?? '';
          region = regMatch?.group(1)?.trim() ?? '';
          year = yearMatch?.group(1)?.trim() ?? '';
        }
      }

      items.add(
        DubokuVodItem(
          id: id,
          title: rawTitle,
          detailUrl: resolveAbsoluteUrl(href, sourceBaseUrl: sourceBaseUrl),
          posterUrl: poster,
          score: score,
          status: status,
          actors: actors,
          director: director,
          categoryName: categoryName,
          region: region,
          year: year,
          overview: overview,
        ),
      );
    }

    final pagination = _parsePagination(document, currentPage: currentPage);
    return DubokuPageResult(
      items: items,
      currentPage: pagination.$1,
      totalPages: pagination.$2,
    );
  }

  /// Parses metadata + episode playlists from `/voddetail/{id}.html` or `/detail/{id}`.
  static DubokuVodDetail parseDetailHtml(
    String html,
    String fallbackId, {
    String sourceBaseUrl = baseUrl,
  }) {
    final document = html_parser.parse(html);
    final detailRoot = document.querySelector('div.myui-content__detail');
    final thumbRoot = document.querySelector('div.myui-content__thumb');

    final title = detailRoot?.querySelector('h1.title')?.text.trim() ??
        document.querySelector('h1.title')?.text.trim() ??
        '未知影片';

    final thumbImg = thumbRoot?.querySelector('img');
    final thumbAnchor = thumbRoot?.querySelector('a.myui-vodlist__thumb');
    final posterUrl = _extractPoster(thumbImg, sourceBaseUrl: sourceBaseUrl).isNotEmpty
        ? _extractPoster(thumbImg, sourceBaseUrl: sourceBaseUrl)
        : _extractPoster(thumbAnchor, sourceBaseUrl: sourceBaseUrl);

    final score = detailRoot?.querySelector('span.branch')?.text.trim() ?? '';

    String categoryName = '';
    String region = '';
    String year = '';
    String updatedAt = '';
    String actors = '';
    String director = '';
    String shortOverview = '';

    if (detailRoot != null) {
      for (final p in detailRoot.querySelectorAll('p.data')) {
        final text = p.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.contains('分类：')) {
          final catMatch = RegExp(r'分类：\s*([^\s地区年份]+)').firstMatch(text);
          final regMatch = RegExp(r'地区：\s*([^\s年份]+)').firstMatch(text);
          final yearMatch = RegExp(r'年份：\s*(\S+)').firstMatch(text);
          categoryName = catMatch?.group(1)?.trim() ?? categoryName;
          region = regMatch?.group(1)?.trim() ?? region;
          year = yearMatch?.group(1)?.trim() ?? year;
        } else if (text.startsWith('更新：')) {
          updatedAt = text.substring(3).trim();
        } else if (text.startsWith('主演：')) {
          actors = text.substring(3).trim();
        } else if (text.startsWith('导演：')) {
          director = text.substring(3).trim();
        } else if (text.startsWith('简介：')) {
          shortOverview = text
              .substring(3)
              .replaceAll(RegExp(r'详情\s*>?\s*$'), '')
              .trim();
        }
      }
    }

    final fullDesc = document.querySelector('#desc .data')?.text.trim() ??
        document.querySelector('#desc .sketch')?.text.trim() ??
        shortOverview;

    // Parse playlist tabs & panes
    final tabNames = <String, String>{};
    for (final a in document.querySelectorAll('.nav-tabs li a')) {
      final href = a.attributes['href']?.trim() ?? '';
      if (href.startsWith('#')) {
        tabNames[href.substring(1)] = a.text.trim();
      }
    }

    final sourceGroups = <DubokuSourceGroup>[];
    final panes = document.querySelectorAll('.tab-content .tab-pane');
    if (panes.isNotEmpty) {
      for (var i = 0; i < panes.length; i++) {
        final pane = panes[i];
        final paneId = pane.id;
        final groupName = (paneId.isNotEmpty && tabNames.containsKey(paneId))
            ? tabNames[paneId]!
            : '播放線路 ${i + 1}';
        final eps = _parseEpisodeList(pane.querySelectorAll('.myui-content__list li a'));
        if (eps.isNotEmpty) {
          sourceGroups.add(DubokuSourceGroup(name: groupName, episodes: eps));
        }
      }
    } else {
      final lists = document.querySelectorAll('ul.myui-content__list');
      for (var i = 0; i < lists.length; i++) {
        final eps = _parseEpisodeList(lists[i].querySelectorAll('li a'));
        if (eps.isNotEmpty) {
          sourceGroups.add(
            DubokuSourceGroup(name: '播放線路 ${i + 1}', episodes: eps),
          );
        }
      }
    }

    final (relatedTitle, relatedItems) = _parseDetailRelatedPanel(
      document,
      fallbackId,
      sourceBaseUrl: sourceBaseUrl,
    );

    return DubokuVodDetail(
      id: fallbackId,
      title: title,
      posterUrl: posterUrl,
      score: score,
      categoryName: categoryName,
      region: region,
      year: year,
      updatedAt: updatedAt,
      actors: actors,
      director: director,
      overview: fullDesc.isNotEmpty ? fullDesc : shortOverview,
      sourceGroups: sourceGroups,
      relatedTitle: relatedTitle,
      relatedItems: relatedItems,
    );
  }

  static (String, List<DubokuVodItem>) _parseDetailRelatedPanel(
    dynamic document,
    String currentId, {
    String sourceBaseUrl = baseUrl,
  }) {
    for (final box in document.querySelectorAll('.myui-panel-box, .myui-panel')) {
      final heading = (box.querySelector('.myui-panel__head h3.title')?.text as String?)?.trim() ?? '';
      if (heading.isEmpty || heading == '剧情简介' || heading.contains('视频列表') || heading.contains('网站通知')) {
        continue;
      }

      final items = <DubokuVodItem>[];
      final seen = <String>{currentId};

      // Poster cards if present
      for (final card in _parseVodListNodes(
        box.querySelectorAll('ul.myui-vodlist li'),
        sourceBaseUrl: sourceBaseUrl,
      )) {
        if (seen.add(card.id)) items.add(card);
      }

      // Media summary cards (e.g. #1 in sidebar)
      for (final li in box.querySelectorAll('ul.myui-vodlist__media li')) {
        final thumb = li.querySelector('a.myui-vodlist__thumb');
        final titleAnchor = li.querySelector('h4.title a') ?? thumb;
        final href = (titleAnchor?.attributes['href'] as String?)?.trim() ?? '';
        if (href.isEmpty || !_isDetailHref(href)) continue;
        final id = extractVodId(href);
        if (!seen.add(id)) continue;
        final title = ((thumb?.attributes['title'] as String?)?.trim().isNotEmpty == true)
            ? (thumb!.attributes['title'] as String).trim()
            : (titleAnchor?.text as String?)?.trim() ?? '';
        if (title.isEmpty) continue;
        items.add(
          DubokuVodItem(
            id: id,
            title: title,
            detailUrl: resolveAbsoluteUrl(href, sourceBaseUrl: sourceBaseUrl),
            posterUrl: _extractPoster(thumb, sourceBaseUrl: sourceBaseUrl),
          ),
        );
      }

      // Ranked text links (ul.myui-vodlist__text li a)
      for (final a in box.querySelectorAll('ul.myui-vodlist__text li a')) {
        final href = (a.attributes['href'] as String?)?.trim() ?? '';
        if (href.isEmpty || !_isDetailHref(href)) continue;
        final id = extractVodId(href);
        if (!seen.add(id)) continue;
        final attrTitle = (a.attributes['title'] as String?)?.trim() ?? '';
        final badgeText = (a.querySelector('span.badge')?.text as String?)?.trim() ?? '';
        final rawText = (a.text as String).trim();
        final cleanTitle = attrTitle.isNotEmpty
            ? attrTitle
            : (badgeText.isNotEmpty && rawText.startsWith(badgeText)
                ? rawText.substring(badgeText.length).trim()
                : rawText);
        if (cleanTitle.isEmpty) continue;
        items.add(
          DubokuVodItem(
            id: id,
            title: cleanTitle,
            detailUrl: resolveAbsoluteUrl(href, sourceBaseUrl: sourceBaseUrl),
          ),
        );
      }

      if (items.isNotEmpty) {
        return (heading, items);
      }
    }
    return ('', const []);
  }

  static List<DubokuEpisodeLink> _parseEpisodeList(List<dynamic> anchors) {
    final episodes = <DubokuEpisodeLink>[];
    final seen = <String>{};
    bool hasDbkkDescOrder = false;
    for (final a in anchors) {
      final href = (a.attributes['href'] as String?)?.trim() ?? '';
      final label = (a.text as String).trim();
      if (href.isEmpty || label.isEmpty) continue;

      final dbkuMatch = RegExp(r'/vodplay/\d+-(\d+)-(\d+)\.html').firstMatch(href);
      if (dbkuMatch != null && href.contains('/vodplay/')) {
        if (!seen.add(href)) continue;
        episodes.add(
          DubokuEpisodeLink(
            label: label,
            playPath: href,
            sid: dbkuMatch.group(1) ?? '1',
            nid: dbkuMatch.group(2) ?? '1',
          ),
        );
        continue;
      }

      final dbkkMatch = RegExp(r'/play/(\d+)-([a-zA-Z0-9_]+)').firstMatch(href);
      if (dbkkMatch != null) {
        final dbkpPath = '/dbkp/${dbkkMatch.group(1)}/${dbkkMatch.group(2)}';
        if (!seen.add(dbkpPath)) continue;
        hasDbkkDescOrder = true;
        episodes.add(
          DubokuEpisodeLink(
            label: label,
            playPath: dbkpPath,
            sid: '1',
            nid: dbkkMatch.group(2) ?? '1',
          ),
        );
      }
    }

    // dbkk.cc lists episodes newest-first (e.g. 第25集 .. 第1集); normalize ascending so index 0 is 第1集.
    if (hasDbkkDescOrder && episodes.length > 1) {
      int? extractEpNum(String label) {
        final m = RegExp(r'(\d+)').firstMatch(label);
        return m != null ? int.tryParse(m.group(1)!) : null;
      }
      final firstNum = extractEpNum(episodes.first.label);
      final lastNum = extractEpNum(episodes.last.label);
      if (firstNum != null && lastNum != null && firstNum > lastNum) {
        return episodes.reversed.toList();
      }
    }
    return episodes;
  }

  /// Extracts `var player_data = {...}` from `/vodplay/...html`.
  static DubokuPlayData? parsePlayerData(String html) {
    final match = RegExp(r'var\s+player_data\s*=\s*(\{[\s\S]*?\})\s*;?\s*</script>').firstMatch(html) ??
        RegExp(r'var\s+player_data\s*=\s*(\{[^\n\r]+\})').firstMatch(html);
    if (match == null) return null;

    try {
      final decoded = jsonDecode(match.group(1)!) as Map<String, dynamic>;
      final rawEncrypt = decoded['encrypt'];
      final encrypt = rawEncrypt is int
          ? rawEncrypt
          : int.tryParse(rawEncrypt?.toString() ?? '0') ?? 0;

      return DubokuPlayData(
        url: decoded['url']?.toString() ?? '',
        urlNext: decoded['url_next']?.toString() ?? '',
        from: decoded['from']?.toString() ?? '',
        encrypt: encrypt,
        trysee: (decoded['trysee'] as num?)?.toInt() ?? 0,
        linkNext: decoded['link_next']?.toString() ?? '',
        linkPre: decoded['link_pre']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  /// Extracts `/dbkp/{id}/{ep}` path from dbkk.cc `/play/{id}-{ep}` wrapper HTML.
  static String? extractDbkpPath(String html) {
    final m = RegExp(
      r"""/dbkp/\{0\}/\{1\}['"]\.replace\(['"]\{0\}['"],\s*['"]([^'"]+)['"]\)\.replace\(['"]\{1\}['"],\s*['"]([^'"]+)['"]\)""",
    ).firstMatch(html);
    if (m != null) {
      return '/dbkp/${m.group(1)}/${m.group(2)}';
    }
    final direct = RegExp(r"""['"](/dbkp/\d+/[a-zA-Z0-9_]+)['"]""").firstMatch(html);
    return direct?.group(1);
  }

  /// Parses all `(label, streamUrl)` lines from a dbkk.cc `/dbkp/{id}/{ep}` response.
  static List<(String label, String url)> parseDbkpStreams(String html) {
    final document = html_parser.parse(html);
    final results = <(String, String)>[];
    final seenUrls = <String>{};
    for (final a in document.querySelectorAll('a.xpbtn, a[url]')) {
      final rawUrl = (a.attributes['url'] ?? '').trim();
      if (rawUrl.isEmpty ||
          (!rawUrl.startsWith('http://') && !rawUrl.startsWith('https://'))) {
        continue;
      }
      if (!seenUrls.add(rawUrl)) continue;
      final label = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      results.add((label, rawUrl));
    }
    return results;
  }

  /// Parses and decodes the direct playable stream URL (`.m3u8` / `.mp4`) from `/vodplay/...html` or dbkk.cc `/dbkp/...`.
  static String? parsePlayStreamUrl(String html) {
    final data = parsePlayerData(html);
    if (data != null && data.url.isNotEmpty) {
      final decoded = decodePlayerUrl(data.url, encrypt: data.encrypt);
      if (decoded.isNotEmpty) return decoded;
    }

    final dbkpStreams = parseDbkpStreams(html);
    if (dbkpStreams.isNotEmpty) {
      // Prefer Cantonese (粤语/粵語) m3u8 lines first for HK dramas, then any playable stream.
      for (final item in dbkpStreams) {
        if ((item.$1.contains('粤') || item.$1.contains('粵')) &&
            item.$2.toLowerCase().contains('.m3u8')) {
          return item.$2;
        }
      }
      for (final item in dbkpStreams) {
        if (item.$2.toLowerCase().contains('.m3u8')) return item.$2;
      }
      return dbkpStreams.first.$2;
    }
    return null;
  }

  /// Mirrors MacCMS `MacPlayer.Init` decryption:
  /// - `encrypt == 1`: `unescape(url)`
  /// - `encrypt == 2`: `unescape(base64decode(url))`
  /// - `encrypt == 0`: raw `url`
  static String decodePlayerUrl(String rawUrl, {int encrypt = 0}) {
    if (rawUrl.isEmpty) return '';
    try {
      if (encrypt == 1) {
        return _jsUnescape(rawUrl);
      }
      if (encrypt == 2) {
        final bytes = base64Decode(rawUrl.trim());
        final b64Decoded = utf8.decode(bytes, allowMalformed: true);
        return _jsUnescape(b64Decoded);
      }
      return rawUrl;
    } catch (_) {
      return '';
    }
  }

  /// Parses a master or media HLS `.m3u8` playlist into absolute variant or segment URLs.
  static HlsPlaylistInfo parseHlsPlaylist(String m3u8Content, Uri baseUri) {
    final lines = const LineSplitter().convert(m3u8Content);
    final variants = <HlsVariant>[];
    final segments = <String>[];
    bool hasUnsupportedEncryption = false;

    int? pendingBandwidth;
    bool nextLineIsVariant = false;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXT-X-KEY:')) {
        if (!line.contains('METHOD=NONE')) {
          hasUnsupportedEncryption = true;
        }
        continue;
      }

      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
        pendingBandwidth = bwMatch != null ? int.tryParse(bwMatch.group(1)!) ?? 0 : 0;
        nextLineIsVariant = true;
        continue;
      }

      if (line.startsWith('#')) continue;

      final resolved = baseUri.resolve(line).toString();
      if (nextLineIsVariant) {
        variants.add(HlsVariant(url: resolved, bandwidth: pendingBandwidth ?? 0));
        pendingBandwidth = null;
        nextLineIsVariant = false;
      } else {
        segments.add(resolved);
      }
    }

    variants.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    return HlsPlaylistInfo(
      isMaster: variants.isNotEmpty && segments.isEmpty,
      variants: variants,
      segmentUrls: segments,
      hasUnsupportedEncryption: hasUnsupportedEncryption,
    );
  }

  static String _jsUnescape(String input) {
    final out = input.replaceAllMapped(RegExp(r'%u([0-9a-fA-F]{4})'), (m) {
      final code = int.parse(m.group(1)!, radix: 16);
      return String.fromCharCode(code);
    });
    try {
      return Uri.decodeComponent(out);
    } catch (_) {
      return out.replaceAllMapped(RegExp(r'%([0-9a-fA-F]{2})'), (m) {
        final code = int.parse(m.group(1)!, radix: 16);
        return String.fromCharCode(code);
      });
    }
  }

  static String _extractPoster(dynamic element, {String sourceBaseUrl = baseUrl}) {
    if (element == null) return '';
    final dataOrig = (element.attributes['data-original'] as String?)?.trim() ?? '';
    if (dataOrig.isNotEmpty && !dataOrig.contains('loading')) {
      return resolveAbsoluteUrl(dataOrig, sourceBaseUrl: sourceBaseUrl);
    }
    final src = (element.attributes['src'] as String?)?.trim() ?? '';
    if (src.isNotEmpty && !src.contains('loading')) {
      return resolveAbsoluteUrl(src, sourceBaseUrl: sourceBaseUrl);
    }
    return '';
  }

  static (int, int) _parsePagination(dynamic document, {int currentPage = 1}) {
    int parsedCurrent = currentPage;
    int totalPages = currentPage;

    final mobileIndicator = document.querySelector('ul.myui-page li.visible-xs a')?.text.trim() ?? '';
    final slashMatch = RegExp(r'^(\d+)\s*/\s*(\d+)$').firstMatch(mobileIndicator);
    if (slashMatch != null) {
      parsedCurrent = int.tryParse(slashMatch.group(1)!) ?? parsedCurrent;
      totalPages = int.tryParse(slashMatch.group(2)!) ?? totalPages;
    } else {
      for (final a in document.querySelectorAll('ul.myui-page li a')) {
        final href = (a.attributes['href'] as String?) ?? '';
        final m = RegExp(r'-(\d+)---[^/]*\.html').firstMatch(href);
        if (m != null) {
          final p = int.tryParse(m.group(1)!) ?? 1;
          if (p > totalPages) totalPages = p;
        }
        final qm = RegExp(r'[?&]page=(\d+)').firstMatch(href);
        if (qm != null) {
          final p = int.tryParse(qm.group(1)!) ?? 1;
          if (p > totalPages) totalPages = p;
        }
      }
    }

    if (totalPages < parsedCurrent) totalPages = parsedCurrent;
    return (parsedCurrent, totalPages);
  }
}
