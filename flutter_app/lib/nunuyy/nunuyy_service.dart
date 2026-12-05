import 'dart:convert';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'nunuyy_models.dart';

/// Client and HTML/JSON parser for Nunuyy (https://www.nunuyy5.com/).
class NunuyyService {
  static const String baseUrl = 'https://www.nunuyy5.com';

  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8',
    'Accept-Language': 'zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7',
    'Referer': '$baseUrl/',
  };

  final http.Client _client;

  NunuyyService({http.Client? client}) : _client = client ?? http.Client();

  static String extractVodId(String input) {
    final trimmed = input.trim();
    final clean = trimmed.startsWith('nnvod_')
        ? trimmed.substring('nnvod_'.length).trim()
        : trimmed;
    final vodMatch = RegExp(r'/vod/(\d+)(?:\.html)?').firstMatch(clean);
    if (vodMatch != null) return vodMatch.group(1)!;
    final playMatch = RegExp(r'(?:/nnvod/)?(\d+)-[a-zA-Z0-9_]+').firstMatch(clean);
    if (playMatch != null) return playMatch.group(1)!;
    final digits = RegExp(r'(\d+)').firstMatch(clean);
    if (digits != null) return digits.group(1)!;
    return clean;
  }

  static String resolveAbsoluteUrl(String raw) {
    final s = raw.trim();
    if (s.isEmpty || s.startsWith('data:') || s.startsWith('javascript:')) {
      return '';
    }
    if (s.startsWith('https://') || s.startsWith('http://')) return s;
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('/')) return '$baseUrl$s';
    return '$baseUrl/${s.replaceFirst(RegExp(r'^\.?/'), '')}';
  }

  static String detailUrl(String idOrPath) {
    final cleanId = extractVodId(idOrPath);
    return '$baseUrl/vod/$cleanId.html';
  }

  static String playApiUrl(String pathOrUrl) {
    var trimmed = pathOrUrl.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed.split('#').first;
    }
    trimmed = trimmed
        .replaceFirst(RegExp(r'^/?nnvod/'), '')
        .split('#')
        .first
        .trim();
    return '$baseUrl/nnvod/$trimmed';
  }

  static String categoryUrl(
    String typeSlug, {
    int page = 1,
    NunuyyFilterState? filter,
  }) {
    final safeSlug = ['movie', 'tv', 'show', 'anime'].contains(typeSlug.trim().toLowerCase())
        ? typeSlug.trim().toLowerCase()
        : 'tv';
    final f = filter ?? const NunuyyFilterState();
    final params = <String, String>{};
    if (f.genre.trim().isNotEmpty) params['genre'] = f.genre.trim();
    if (f.country.trim().isNotEmpty) params['country'] = f.country.trim();
    if (f.year.trim().isNotEmpty) params['year'] = f.year.trim();
    if (f.sortBy.trim().isNotEmpty) params['ob'] = f.sortBy.trim();
    if (page > 1) params['page'] = page.toString();

    final baseUri = Uri.parse('$baseUrl/type-$safeSlug/');
    if (params.isEmpty) return baseUri.toString();
    return baseUri.replace(queryParameters: params).toString();
  }

  static String searchUrl(String query, {int page = 1}) {
    final params = <String, String>{'q': query.trim()};
    if (page > 1) params['page'] = page.toString();
    return Uri.parse('$baseUrl/vodsearch').replace(queryParameters: params).toString();
  }

  Future<List<NunuyyHomeSection>> fetchHome() async {
    final res = await _client.get(Uri.parse('$baseUrl/'), headers: defaultHeaders);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Nunuyy home HTTP ${res.statusCode}');
    }
    return parseHomeHtml(res.body);
  }

  Future<NunuyyPageResult> fetchCategory(
    String typeSlug, {
    int page = 1,
    NunuyyFilterState? filter,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final f = filter ?? const NunuyyFilterState();
    final useCurrentYearDefault =
        f.year.trim().isEmpty && f.sortBy.trim().isEmpty;
    final primaryFilter = useCurrentYearDefault
        ? f.copyWith(year: DateTime.now().year.toString())
        : f;
    final url = categoryUrl(typeSlug, page: safePage, filter: primaryFilter);
    final res = await _client.get(Uri.parse(url), headers: defaultHeaders);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Nunuyy category HTTP ${res.statusCode}');
    }
    var parsed = parseCategoryHtml(res.body, currentPage: safePage);
    if (useCurrentYearDefault && parsed.items.isEmpty) {
      final fallbackUrl = categoryUrl(typeSlug, page: safePage, filter: f);
      final fallbackRes =
          await _client.get(Uri.parse(fallbackUrl), headers: defaultHeaders);
      if (fallbackRes.statusCode >= 200 && fallbackRes.statusCode < 300) {
        parsed = parseCategoryHtml(fallbackRes.body, currentPage: safePage);
      }
    }
    return parsed;
  }

  Future<NunuyyPageResult> search(String query, {int page = 1}) async {
    final safePage = page < 1 ? 1 : page;
    if (query.trim().isEmpty) {
      return NunuyyPageResult(items: const [], currentPage: safePage, totalPages: 1);
    }
    final res = await _client.get(
      Uri.parse(searchUrl(query, page: safePage)),
      headers: defaultHeaders,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Nunuyy search HTTP ${res.statusCode}');
    }
    return parseSearchHtml(res.body, currentPage: safePage);
  }

  Future<NunuyyVodDetail> fetchDetail(String idOrUrl) async {
    final cleanId = extractVodId(idOrUrl);
    final res = await _client.get(
      Uri.parse(detailUrl(cleanId)),
      headers: defaultHeaders,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Nunuyy detail HTTP ${res.statusCode}');
    }
    return parseDetailHtml(res.body, cleanId);
  }

  Future<String?> fetchPlayStreamUrl(String pathOrUrl) async {
    final apiUrl = playApiUrl(pathOrUrl);
    final vodId = extractVodId(pathOrUrl);
    final referer = vodId.isNotEmpty ? detailUrl(vodId) : '$baseUrl/';
    final res = await _client.get(
      Uri.parse(apiUrl),
      headers: {
        ...defaultHeaders,
        'Accept': 'application/json, text/javascript, */*; q=0.01',
        'Referer': referer,
        'X-Requested-With': 'XMLHttpRequest',
      },
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Nunuyy play HTTP ${res.statusCode}');
    }
    return parsePlayJson(res.body);
  }

  static String _cleanWs(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static const Map<String, (String, String)> _tabToCategory = {
    '电影': ('電影', 'movie'),
    '電影': ('電影', 'movie'),
    '电视剧': ('電視劇', 'tv'),
    '電視劇': ('電視劇', 'tv'),
    '综艺': ('綜藝', 'show'),
    '綜藝': ('綜藝', 'show'),
    '动漫': ('動漫', 'anime'),
    '動漫': ('動漫', 'anime'),
  };

  static const Map<String, String> _tradHeadingMap = {
    '正在上映': '正在熱映',
    '热门电影': '熱門電影',
    '热门电视剧': '熱門電視劇',
    '热门综艺': '熱門綜藝',
    '热门动漫': '熱門動漫',
  };

  static List<NunuyyVodItem> _parseCardNodes(Iterable<dynamic> liNodes) {
    final items = <NunuyyVodItem>[];
    final seenIds = <String>{};

    for (final li in liNodes) {
      final anchor = li.querySelector('a[href*="/vod/"]');
      if (anchor == null) continue;
      final href = (anchor.attributes['href'] ?? '').trim();
      if (!href.contains('/vod/')) continue;
      final id = extractVodId(href);
      if (id.isEmpty || !seenIds.add(id)) continue;

      final img = li.querySelector('img');
      final h2a = li.querySelector('h2 a');
      final title = _cleanWs(
        h2a != null ? h2a.text : (img?.attributes['alt'] ?? ''),
      );
      if (title.isEmpty) continue;

      final posterRaw = (img?.attributes['data-src'] ?? img?.attributes['src'] ?? '').trim();
      final posterUrl = resolveAbsoluteUrl(posterRaw);
      final status = _cleanWs(li.querySelector('div.note')?.text ?? '');
      final score = _cleanWs(li.querySelector('span.rate')?.text ?? '');

      var year = '';
      var region = '';
      for (final sp in li.querySelectorAll('div.countrie span')) {
        final t = _cleanWs(sp.text);
        if (t.isEmpty) continue;
        if (year.isEmpty && RegExp(r'^\d{4}$').hasMatch(t)) {
          year = t;
        } else if (region.isEmpty) {
          region = t;
        }
      }

      final remarks = [year, region].where((e) => e.isNotEmpty).join(' · ');
      items.add(
        NunuyyVodItem(
          id: id,
          title: title,
          detailUrl: detailUrl(id),
          posterUrl: posterUrl,
          score: score,
          status: status,
          year: year,
          region: region,
          remarks: remarks,
        ),
      );
    }

    return sortItemsNewestFirst(items);
  }

  static int _extractItemYear(String year, String id) {
    final trimmed = year.trim();
    if (RegExp(r'^(19|20)\d{2}$').hasMatch(trimmed)) {
      return int.parse(trimmed);
    }
    final m = RegExp(r'^(19|20)\d{2}').firstMatch(id.trim());
    if (m != null) {
      return int.parse(m.group(0)!);
    }
    return 0;
  }

  static List<NunuyyVodItem> sortItemsNewestFirst(
    List<NunuyyVodItem> items, {
    int? currentYear,
  }) {
    if (items.length <= 1) return items;
    final cur = currentYear ?? DateTime.now().year;
    (int, int) keyFor(NunuyyVodItem item) {
      final yr = _extractItemYear(item.year, item.id);
      if (yr > 0 && yr <= cur) return (2, yr);
      if (yr > cur) return (1, -yr);
      return (0, 0);
    }

    final indexed = items.asMap().entries.toList();
    indexed.sort((a, b) {
      final kA = keyFor(a.value);
      final kB = keyFor(b.value);
      if (kB.$1 != kA.$1) return kB.$1.compareTo(kA.$1);
      if (kB.$2 != kA.$2) return kB.$2.compareTo(kA.$2);
      return a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  static List<NunuyyHomeSection> parseHomeHtml(String html) {
    final doc = html_parser.parse(html);
    final sections = <NunuyyHomeSection>[];
    final typeRe = RegExp(r'/type-([a-z0-9]+)/');

    for (final block in doc.querySelectorAll('div.lists')) {
      final cls = block.classes;
      if (cls.contains('lists-rank') || cls.contains('list-like')) continue;

      final rawHeading = _cleanWs(block.querySelector('header h3, h3')?.text ?? '');
      final heading = _tradHeadingMap[rawHeading] ?? rawHeading;

      final dts = block
          .querySelectorAll('header dt, dl dt')
          .map((e) => _cleanWs(e.text))
          .toList();
      final uls = block.querySelectorAll('div.lists-content ul, ul');

      final hasTabs = dts.any(_tabToCategory.containsKey);
      if (hasTabs && uls.isNotEmpty) {
        for (var i = 0; i < dts.length && i < uls.length; i++) {
          final mapped = _tabToCategory[dts[i]];
          if (mapped == null) continue;
          final items = _parseCardNodes(uls[i].querySelectorAll('li'));
          if (items.isNotEmpty) {
            sections.add(
              NunuyyHomeSection(
                title: '${heading.isNotEmpty ? heading : "正在熱映"} · ${mapped.$1}',
                typeSlug: mapped.$2,
                items: items,
              ),
            );
          }
        }
        continue;
      }

      if (uls.isEmpty || heading.isEmpty) continue;
      final typeHref = block.querySelector('a[href*="/type-"]')?.attributes['href'] ?? '';
      final typeSlug = typeRe.firstMatch(typeHref)?.group(1);
      final items = _parseCardNodes(uls.first.querySelectorAll('li'));
      if (items.isNotEmpty) {
        sections.add(
          NunuyyHomeSection(
            title: heading,
            typeSlug: typeSlug,
            items: items,
          ),
        );
      }
    }

    return sections;
  }

  static List<NunuyyFilterGroup> _parseFilterGroups(dynamic doc) {
    final groups = <NunuyyFilterGroup>[];
    for (final dl in doc.querySelectorAll('div.lists-content.filter dl')) {
      final rawDt = _cleanWs(dl.querySelector('dt')?.text ?? '')
          .replaceFirst(RegExp(r'[:：]\s*$'), '');
      String? key;
      String? title;
      if (rawDt == '分类' || rawDt == '类型' || rawDt == '類型') {
        key = 'genre';
        title = '類型';
      } else if (rawDt == '地区' || rawDt == '地區') {
        key = 'country';
        title = '地區';
      } else if (rawDt == '年代' || rawDt == '年份') {
        key = 'year';
        title = '年份';
      } else {
        continue;
      }

      final options = <NunuyyFilterOption>[
        const NunuyyFilterOption(label: '全部', value: ''),
      ];
      final seenVals = <String>{''};

      for (final a in dl.querySelectorAll('dd a, a')) {
        final label = _cleanWs(a.text);
        if (label.isEmpty) continue;
        final href = a.attributes['href'] ?? '';
        final parsed = Uri.tryParse(resolveAbsoluteUrl(href));
        final val = parsed?.queryParameters[key] ?? '';
        if (seenVals.add(val)) {
          options.add(NunuyyFilterOption(label: label, value: val));
        }
      }

      if (options.length > 1) {
        groups.add(NunuyyFilterGroup(title: title, key: key, options: options));
      }
    }
    return groups;
  }

  static int _computeTotalPages(String html, int itemCount, int page) {
    var maxPage = itemCount >= 24 ? page + 1 : page;
    for (final m in RegExp(r'[?&]page=(\d+)').allMatches(html)) {
      final n = int.tryParse(m.group(1) ?? '');
      if (n != null && n > maxPage) maxPage = n;
    }
    return maxPage < page ? page : maxPage;
  }

  static NunuyyPageResult parseCategoryHtml(String html, {int currentPage = 1}) {
    final doc = html_parser.parse(html);
    dynamic gridEl;
    for (final el in doc.querySelectorAll('div.lists-content')) {
      if (!el.classes.contains('filter')) {
        gridEl = el;
        break;
      }
    }
    final items = gridEl != null
        ? _parseCardNodes(gridEl.querySelectorAll('ul li, li'))
        : <NunuyyVodItem>[];
    final filterGroups = _parseFilterGroups(doc);
    final totalPages = _computeTotalPages(html, items.length, currentPage);

    return NunuyyPageResult(
      items: items,
      currentPage: currentPage,
      totalPages: totalPages,
      filterGroups: filterGroups,
    );
  }

  static NunuyyPageResult parseSearchHtml(String html, {int currentPage = 1}) {
    final res = parseCategoryHtml(html, currentPage: currentPage);
    return NunuyyPageResult(
      items: res.items,
      currentPage: res.currentPage,
      totalPages: res.totalPages,
    );
  }

  static NunuyyVodDetail parseDetailHtml(String html, String fallbackId) {
    final cleanId = extractVodId(fallbackId);
    final doc = html_parser.parse(html);

    var title = '';
    var year = '';
    final h1 = doc.querySelector('h1.product-title, h1');
    if (h1 != null) {
      final spanText = _cleanWs(h1.querySelector('span')?.text ?? '');
      final ym = RegExp(r'(\d{4})').firstMatch(spanText);
      if (ym != null) year = ym.group(1)!;
      final fullH1 = _cleanWs(h1.text);
      title = spanText.isNotEmpty
          ? _cleanWs(fullH1.replaceFirst(spanText, ''))
          : fullH1;
    }

    final img = doc.querySelector('img.detail-img, img[src*="/pic"]');
    final posterUrl = resolveAbsoluteUrl(
      (img?.attributes['data-src'] ?? img?.attributes['src'] ?? '').trim(),
    );
    final score = _cleanWs(doc.querySelector('span.rate')?.text ?? '');

    var director = '';
    var actors = '';
    var category = '';
    var region = '';
    var blurb = '';

    for (final ex in doc.querySelectorAll('div.product-excerpt')) {
      final full = _cleanWs(ex.text);
      final links = ex
          .querySelectorAll('a')
          .map((a) => _cleanWs(a.text))
          .where((s) => s.isNotEmpty)
          .toList();

      if (full.startsWith('导演：') || full.startsWith('導演：') || full.startsWith('导演:')) {
        director = full.replaceFirst(RegExp(r'^导[演][:：]\s*|^導[演][:：]\s*'), '').trim();
      } else if (full.startsWith('主演：') || full.startsWith('主演:')) {
        actors = links.isNotEmpty
            ? links.join(', ')
            : full.replaceFirst(RegExp(r'^主演[:：]\s*'), '').trim();
      } else if (full.startsWith('类型：') || full.startsWith('類型：') || full.startsWith('类型:')) {
        category = links.isNotEmpty
            ? links.join(' / ')
            : full.replaceFirst(RegExp(r'^类[型][:：]\s*|^類[型][:：]\s*'), '').trim();
      } else if (full.startsWith('制片国家/地区：') ||
          full.startsWith('製片國家/地區：') ||
          full.startsWith('地区：') ||
          full.startsWith('地區：')) {
        region = full
            .replaceFirst(RegExp(r'^(?:制片国家/地区|製片國家/地區|地区|地區)[:：]\s*'), '')
            .trim();
      } else if (full.startsWith('剧情简介：') || full.startsWith('劇情簡介：') || full.startsWith('简介：')) {
        blurb = full.replaceFirst(RegExp(r'^(?:剧情简介|劇情簡介|简介)[:：]\s*'), '').trim();
      }
    }

    final episodes = <NunuyyEpisodeLink>[];
    final seenSlugs = <String>{};
    for (final li in doc.querySelectorAll('ul#eps-ul li')) {
      final slug = (li.attributes['ep_slug'] ?? '').trim();
      if (slug.isEmpty ||
          slug.toLowerCase() == 'other' ||
          !seenSlugs.add(slug)) {
        continue;
      }
      final label = _cleanWs(li.querySelector('a')?.text ?? li.text);
      episodes.add(
        NunuyyEpisodeLink(
          label: label.isNotEmpty ? label : slug,
          playPath: '$cleanId-$slug',
          sid: '1',
          nid: slug,
        ),
      );
    }

    final sourceGroups = episodes.isNotEmpty
        ? [NunuyySourceGroup(name: '努努雲播', episodes: episodes)]
        : const <NunuyySourceGroup>[];

    final relatedItems = _parseCardNodes(doc.querySelectorAll('div.list-like li'));

    return NunuyyVodDetail(
      id: cleanId,
      title: title,
      posterUrl: posterUrl,
      score: score,
      category: category,
      year: year,
      region: region,
      director: director,
      actors: actors,
      blurb: blurb,
      sourceGroups: sourceGroups,
      relatedItems: relatedItems,
    );
  }

  static int _cdnRank(String site, String url) {
    final s = site.toLowerCase();
    final u = url.toLowerCase();
    if (u.contains('top.1080pzy.co') ||
        u.contains('pptv.qqqrst.com') ||
        u.contains('hd.ijycnd.com') ||
        u.contains('play.jisuzyv.com') ||
        u.contains('suonizy') ||
        s == 'sdzy2' ||
        s == 'jyzy' ||
        s == 'jszy' ||
        s == 'snzy') {
      return 250;
    }
    if (s == 'lzzy' || u.contains('lzcdn') || u.contains('cdnlz')) return 10;
    if (s == 'bfzy' || u.contains('fengbao')) return 20;
    if (s == 'gszy' || u.contains('gsuus')) return 30;
    if (s == 'ffzy' || u.contains('ffzy') || u.contains('feifei')) return 40;
    if (s == 'hnzy' || u.contains('bfvvs')) return 50;
    if (s == 'ikzy' || u.contains('bfikuncdn')) return 60;
    if (s == 'xlzy' || u.contains('xluuss')) return 70;
    if (s == 'mdzy' || u.contains('modujx')) return 80;
    if (s.startsWith('wjzy')) return 90;
    if (s == 'ukzy' || s == 'yhzy') return 110;
    return 100;
  }

  static String? parsePlayJson(String jsonBody) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map) return null;
    final plays = decoded['video_plays'];
    if (plays is! List) return null;

    final candidates = <({int rank, int idx, String url})>[];
    for (var i = 0; i < plays.length; i++) {
      final item = plays[i];
      if (item is! Map) continue;
      var raw = (item['play_data'] ?? '').toString().trim();
      if (raw.isEmpty) continue;
      if (raw.contains('%3A%2F%2F') || raw.contains('%2F')) {
        try {
          raw = Uri.decodeComponent(raw);
        } catch (_) {}
      }
      final abs = resolveAbsoluteUrl(raw);
      if (abs.startsWith('http://') || abs.startsWith('https://')) {
        final site = (item['src_site'] ?? '').toString();
        final hlsPenalty = abs.toLowerCase().contains('.m3u8') ? 0 : 150;
        candidates.add((rank: _cdnRank(site, abs) + hlsPenalty, idx: i, url: abs));
      }
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final cmp = a.rank.compareTo(b.rank);
      return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
    });
    return candidates.first.url;
  }
}
