import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'kkys20_models.dart';

/// Client and HTML parser for 可可影視 (https://www.kkys20.com/).
///
/// The site is a MacCMS-style template with a distinct CSS skin. Playback works
/// over plain HTTP: every source line except the default APP-only "4K" line
/// embeds a direct `.m3u8` in its `/play/{id}.html` page.
class Kkys20Service {
  static const String baseUrl = 'https://www.kkys20.com';

  /// Posters use `data-original="/vod1/..."` which the site rewrites client-side
  /// against a resource CDN (resourceDomainChecker.js). The origin returns 403
  /// for relative/hotlinked fetches, so resolve `/vod1/` paths against this CDN.
  static const String resourceBaseUrl = 'https://vres.jzxjlj.com';

  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8',
    'Accept-Language': 'zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7',
    'Referer': '$baseUrl/',
  };

  final http.Client _client;

  Kkys20Service({http.Client? client}) : _client = client ?? http.Client();

  static String extractVodId(String input) {
    final trimmed = input.trim();
    final clean = trimmed.startsWith('kkys_')
        ? trimmed.substring('kkys_'.length).trim()
        : trimmed;
    final detailMatch = RegExp(r'/detail/(\d+)\.html').firstMatch(clean);
    if (detailMatch != null) return detailMatch.group(1)!;
    final playMatch = RegExp(r'/play/(\d+)-').firstMatch(clean);
    if (playMatch != null) return playMatch.group(1)!;
    final digits = RegExp(r'(\d+)').firstMatch(clean);
    if (digits != null) return digits.group(1)!;
    return clean;
  }

  static String resolveAbsoluteUrl(String raw) {
    final s = raw.trim();
    if (s.isEmpty ||
        s.startsWith('data:') ||
        s.startsWith('javascript:') ||
        s.contains('logo_placeholder')) {
      return '';
    }
    if (s.startsWith('https://') || s.startsWith('http://')) {
      return s.replaceFirst(
        RegExp(r'^https?://(?:www\.)?kkys20\.com(?=/vod1/)', caseSensitive: false),
        resourceBaseUrl,
      );
    }
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('/vod1/') || s.startsWith('vod1/')) {
      return '$resourceBaseUrl/${s.replaceFirst(RegExp(r'^/+'), '')}';
    }
    if (s.startsWith('/')) return '$baseUrl$s';
    return '$baseUrl/${s.replaceFirst(RegExp(r'^\.?/'), '')}';
  }

  static String detailUrl(String idOrPath) {
    final cleanId = extractVodId(idOrPath);
    return '$baseUrl/detail/$cleanId.html';
  }

  static String playUrl(String playPathOrUrl) {
    var trimmed = playPathOrUrl.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed.split('#').first;
    }
    trimmed = trimmed
        .replaceFirst(RegExp(r'^/?play/'), '')
        .replaceFirst(RegExp(r'\.html$'), '')
        .replaceFirst(RegExp(r'^kkys_'), '')
        .split('#')
        .first
        .trim();
    return '$baseUrl/play/$trimmed.html';
  }

  static String categoryUrl(
    String catId, {
    int page = 1,
    Kkys20FilterState filter = const Kkys20FilterState(),
  }) {
    final id = catId.trim();
    if (id.isEmpty || id == 'home') return '$baseUrl/';
    final safePage = page < 1 ? 1 : page;
    if (id == 'new') {
      return safePage <= 1
          ? '$baseUrl/label/new.html'
          : '$baseUrl/new/$safePage.html';
    }
    final rawSort = filter.sortBy.trim();
    final sort = switch (rawSort) {
      'hits' => '3',
      'time' => '2',
      'score' => '4',
      _ => rawSort,
    };
    String enc(String v) => v.trim().isEmpty ? '' : Uri.encodeComponent(v.trim());
    return '$baseUrl/show/${Uri.encodeComponent(id)}-'
        '${enc(filter.genre)}-'
        '${enc(filter.country)}-'
        '${enc(filter.language)}-'
        '${enc(filter.year)}-'
        '${enc(sort)}-'
        '$safePage.html';
  }

  static String searchUrl(String query, {int page = 1}) {
    final params = <String, String>{'k': query.trim()};
    if (page > 1) params['page'] = page.toString();
    return Uri.parse('$baseUrl/search').replace(queryParameters: params).toString();
  }

  static String _cleanWs(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<List<Kkys20HomeSection>> fetchHome() async {
    Object? lastErr;
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/'), headers: defaultHeaders)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final secs = parseHomeHtml(res.body);
        if (secs.isNotEmpty) return secs;
      } else {
        lastErr = Exception('Kkys20 home HTTP ${res.statusCode}');
      }
    } catch (e) {
      lastErr = e;
    }
    final fallback = <Kkys20HomeSection>[];
    for (final (title, tid) in const [('今日更新', 'new'), ('近期熱門電影', '1'), ('近期熱門劇集', '2')]) {
      try {
        final page = await fetchCategory(tid, page: 1);
        if (page.items.isNotEmpty) {
          fallback.add(Kkys20HomeSection(
            title: title,
            items: page.items.take(18).toList(),
          ));
        }
      } catch (e) {
        lastErr ??= e;
      }
    }
    if (fallback.isNotEmpty) return fallback;
    if (lastErr != null) throw lastErr;
    return const [];
  }

  Future<Kkys20PageResult> fetchCategory(
    String catId, {
    int page = 1,
    Kkys20FilterState filter = const Kkys20FilterState(),
  }) async {
    final safePage = page < 1 ? 1 : page;
    final res = await _client.get(
      Uri.parse(categoryUrl(catId, page: safePage, filter: filter)),
      headers: defaultHeaders,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Kkys20 category HTTP ${res.statusCode}');
    }
    return parseCategoryHtml(res.body, currentPage: safePage);
  }

  /// Search requires a per-session `t` token scraped from any listing page.
  Future<String> _fetchSearchToken() async {
    final res = await _client.get(
      Uri.parse('$baseUrl/channel/1.html'),
      headers: defaultHeaders,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) return '';
    final m = RegExp(r'name="t"\s+value="([^"]+)"').firstMatch(res.body);
    return m?.group(1) ?? '';
  }

  Future<Kkys20PageResult> search(String query, {int page = 1}) async {
    final safePage = page < 1 ? 1 : page;
    if (query.trim().isEmpty) {
      return Kkys20PageResult(items: const [], currentPage: safePage, totalPages: 1);
    }
    final token = await _fetchSearchToken();
    var url = searchUrl(query, page: safePage);
    if (token.isNotEmpty) {
      final sep = url.contains('?') ? '&' : '?';
      url = '$url${sep}t=${Uri.encodeQueryComponent(token)}';
    }
    final res = await _client.get(Uri.parse(url), headers: defaultHeaders);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Kkys20 search HTTP ${res.statusCode}');
    }
    return parseSearchHtml(res.body, currentPage: safePage);
  }

  Future<Kkys20VodDetail> fetchDetail(String idOrUrl) async {
    final cleanId = extractVodId(idOrUrl);
    final res = await _client.get(
      Uri.parse(detailUrl(cleanId)),
      headers: defaultHeaders,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Kkys20 detail HTTP ${res.statusCode}');
    }
    return parseDetailHtml(res.body, cleanId);
  }

  static String normalizePlayPath(String rawPath, [String vodId = '']) {
    var clean = rawPath.trim().replaceAll(RegExp(r'^https?://[^/]+', caseSensitive: false), '');
    clean = clean
        .replaceFirst(RegExp(r'^/?play/'), '')
        .replaceFirst(RegExp(r'\.html$'), '')
        .replaceFirst(RegExp(r'^kkys_'), '')
        .split('#')
        .first
        .trim();
    if (clean.isEmpty) return '';
    if (clean.contains('-')) return clean;
    if (vodId.isNotEmpty) return '$vodId-1-$clean';
    return clean;
  }

  /// Returns the direct m3u8 embedded in the play page, or null when the line is
  /// APP-only (src empty) / unavailable.
  Future<String?> fetchPlayStreamUrl(String playPathOrUrl) async {
    final vodId = extractVodId(playPathOrUrl);
    final referer = vodId.isNotEmpty ? detailUrl(vodId) : '$baseUrl/';
    final res = await _client.get(
      Uri.parse(playUrl(playPathOrUrl)),
      headers: {...defaultHeaders, 'Referer': referer},
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Kkys20 play HTTP ${res.statusCode}');
    }
    final url = parsePlayStreamUrl(res.body);
    return url.isEmpty ? null : url;
  }

  /// Resolves a directly playable stream. When the requested line is APP-only
  /// (the default "4K" line embeds `src: ""`), walks other source groups for
  /// the same vod and returns the first real stream URL.
  Future<String?> resolvePlayableStream(String playPathOrUrl, {int maxExtraAttempts = 4}) async {
    try {
      final direct = await fetchPlayStreamUrl(playPathOrUrl);
      if (direct != null && direct.isNotEmpty) return direct;
    } catch (_) {}

    final vodId = extractVodId(playPathOrUrl);
    if (vodId.isEmpty) return null;
    Kkys20VodDetail detail;
    try {
      detail = await fetchDetail(vodId);
    } catch (_) {
      return null;
    }
    if (detail.sourceGroups.isEmpty) return null;

    final wanted = normalizePlayPath(playPathOrUrl, vodId);
    int wantedIdx = 0;
    for (final g in detail.sourceGroups) {
      for (int i = 0; i < g.episodes.length; i++) {
        if (g.episodes[i].playPath == wanted) {
          wantedIdx = i;
          break;
        }
      }
    }

    int attempts = 0;
    for (final g in detail.sourceGroups) {
      final candidates = wantedIdx > 0 ? <int>[wantedIdx, 0] : <int>[0];
      for (final idx in candidates) {
        if (idx < 0 || idx >= g.episodes.length) continue;
        final ep = g.episodes[idx];
        if (ep.playPath == wanted) continue;
        if (attempts >= maxExtraAttempts) return null;
        attempts++;
        try {
          final s = await fetchPlayStreamUrl(ep.playPath);
          if (s != null && s.isNotEmpty) return s;
        } catch (_) {}
      }
    }
    return null;
  }

  static List<Kkys20VodItem> _parseVItemCards(dynamic scope) {
    final items = <Kkys20VodItem>[];
    final seenIds = <String>{};
    for (final a in scope.querySelectorAll('a.v-item')) {
      final href = (a.attributes['href'] ?? '').trim();
      final m = RegExp(r'/detail/(\d+)\.html').firstMatch(href);
      if (m == null) continue;
      final id = m.group(1)!;
      if (!seenIds.add(id)) continue;

      final img = a.querySelector('.v-item-cover img[data-original]') ??
          a.querySelector('img[data-original]');
      var posterRaw = (img?.attributes['data-original'] ?? '').trim();
      if (posterRaw.contains('logo_placeholder') || posterRaw.isEmpty) {
        for (final im in a.querySelectorAll('img[data-original]')) {
          final raw = (im.attributes['data-original'] ?? '').trim();
          if (raw.isNotEmpty && !raw.contains('logo_placeholder')) {
            posterRaw = raw;
            break;
          }
        }
      }

      var title = '';
      for (final td in a.querySelectorAll('.v-item-title')) {
        final style = (td.attributes['style'] ?? '');
        if (style.contains('display: none') || style.contains('display:none')) {
          continue;
        }
        final t = _cleanWs(td.text);
        if (t.isNotEmpty) {
          title = t;
          break;
        }
      }
      if (title.isEmpty) {
        for (final im in a.querySelectorAll('img[alt]')) {
          final t = _cleanWs(im.attributes['alt'] ?? '');
          if (t.isNotEmpty && !t.contains('可可影视')) {
            title = t;
            break;
          }
        }
      }
      if (title.isEmpty) continue;

      final score = _cleanWs(a.querySelector('.v-item-top-left span')?.text ?? '');
      final status = _cleanWs(a.querySelector('.v-item-bottom span')?.text ?? '');

      items.add(
        Kkys20VodItem(
          id: id,
          title: title,
          detailUrl: detailUrl(id),
          posterUrl: resolveAbsoluteUrl(posterRaw),
          score: score,
          status: status,
          remarks: status,
        ),
      );
    }
    return items;
  }

  static List<Kkys20HomeSection> parseHomeHtml(String html) {
    final doc = html_parser.parse(html);
    final sections = <Kkys20HomeSection>[];
    for (final box in doc.querySelectorAll('div.section-box')) {
      final title = _cleanWs(box.querySelector('.section-header-title')?.text ?? '');
      if (title.isEmpty) continue;
      final items = _parseVItemCards(box);
      if (items.isNotEmpty) {
        sections.add(Kkys20HomeSection(title: title, items: items));
      }
    }
    return sections;
  }

  static int _computeTotalPages(int itemCount, int page, {dynamic doc}) {
    if (doc != null && doc.querySelector('a.page-item-next, .page-item-next') != null) {
      return page + 1;
    }
    if (itemCount <= 0) return page;
    return itemCount >= 40 ? page + 1 : page;
  }

  static List<Kkys20FilterGroup> parseFilterGroups(dynamic doc) {
    final groups = <Kkys20FilterGroup>[];
    for (final row in doc.querySelectorAll('.filter-box .filter-row')) {
      final rawTitle = _cleanWs(row.querySelector('.filter-row-side')?.text ?? '')
          .replaceAll(':', '')
          .replaceAll('：', '')
          .trim();
      final (key, title, slot) = switch (rawTitle) {
        '类型' || '類型' => ('class', '類型', 1),
        '地区' || '地區' => ('area', '地區', 2),
        '语言' || '語言' => ('lang', '語言', 3),
        '年份' => ('year', '年份', 4),
        _ => ('', '', -1),
      };
      if (slot < 0) continue;
      final options = <Kkys20FilterOption>[];
      final seen = <String>{};
      for (final a in row.querySelectorAll('.filter-row-main a')) {
        final rawLabel = _cleanWs(a.text);
        if (rawLabel.isEmpty) continue;
        final href = (a.attributes['href'] ?? '').trim();
        var val = '';
        if (href.isNotEmpty) {
          final slug = href
              .replaceFirst(RegExp(r'^https?://[^/]+', caseSensitive: false), '')
              .replaceFirst(RegExp(r'^/?show/', caseSensitive: false), '')
              .replaceFirst(RegExp(r'\.html$', caseSensitive: false), '');
          final parts = slug.split('-');
          if (parts.length >= 7) {
            try {
              val = Uri.decodeComponent(parts[slot]).trim();
            } catch (_) {
              val = parts[slot].trim();
            }
          }
        }
        final label = (val.isEmpty &&
                const {'类型', '類型', '地区', '地區', '语言', '語言', '年份'}.contains(rawLabel))
            ? '全部'
            : rawLabel;
        if (!seen.add(val)) continue;
        options.add(Kkys20FilterOption(label: label, value: val));
      }
      if (options.isNotEmpty) {
        groups.add(Kkys20FilterGroup(title: title, key: key, options: options));
      }
    }
    return groups;
  }

  static Kkys20PageResult parseCategoryHtml(String html, {int currentPage = 1}) {
    final doc = html_parser.parse(html);
    final items = _parseVItemCards(doc);
    return Kkys20PageResult(
      items: items,
      currentPage: currentPage,
      totalPages: _computeTotalPages(items.length, currentPage, doc: doc),
      filterGroups: parseFilterGroups(doc),
    );
  }

  static Kkys20PageResult parseSearchHtml(String html, {int currentPage = 1}) {
    final doc = html_parser.parse(html);
    final items = <Kkys20VodItem>[];
    final seenIds = <String>{};
    for (final a in doc.querySelectorAll('a.search-result-item')) {
      final href = (a.attributes['href'] ?? '').trim();
      final m = RegExp(r'/detail/(\d+)\.html').firstMatch(href);
      if (m == null) continue;
      final id = m.group(1)!;
      final title = _cleanWs(a.querySelector('.title')?.text ?? '');
      if (title.isEmpty || !seenIds.add(id)) continue;
      var posterRaw = '';
      for (final im in a.querySelectorAll('img[data-original]')) {
        final raw = (im.attributes['data-original'] ?? '').trim();
        if (raw.isNotEmpty && !raw.contains('logo_placeholder')) {
          posterRaw = raw;
          break;
        }
      }
      final category =
          _cleanWs(a.querySelector('.search-result-item-header div')?.text ?? '');
      items.add(
        Kkys20VodItem(
          id: id,
          title: title,
          detailUrl: detailUrl(id),
          posterUrl: resolveAbsoluteUrl(posterRaw),
          remarks: category,
        ),
      );
    }
    return Kkys20PageResult(
      items: items,
      currentPage: currentPage,
      totalPages: _computeTotalPages(items.length, currentPage),
    );
  }

  static Kkys20VodDetail parseDetailHtml(String html, String fallbackId) {
    final cleanId = extractVodId(fallbackId);
    final doc = html_parser.parse(html);

    var title = '';
    final titleBox = doc.querySelector('.detail-title');
    if (titleBox != null) {
      final strongs = titleBox
          .querySelectorAll('strong')
          .map((s) => _cleanWs(s.text))
          .where((t) => t.isNotEmpty)
          .toList();
      String? pick;
      for (final t in strongs) {
        final cjk = RegExp(r'[\u4e00-\u9fff]').hasMatch(t);
        final isDomain = RegExp(r'kys|kkys|\.com', caseSensitive: false).hasMatch(t);
        if (cjk && !isDomain) {
          pick = t;
          break;
        }
      }
      pick ??= strongs.firstWhere(
        (t) => !RegExp(r'kys|kkys|\.com', caseSensitive: false).hasMatch(t),
        orElse: () => '',
      );
      title = pick;
    }
    if (title.isEmpty) {
      final docTitle = doc.querySelector('title')?.text ?? '';
      title = _cleanWs(docTitle.split('-').first);
    }

    final picImg = doc.querySelector('.detail-pic img[data-original]');
    final posterUrl = resolveAbsoluteUrl((picImg?.attributes['data-original'] ?? '').trim());

    var year = '';
    var region = '';
    for (final a in doc.querySelectorAll('.detail-tags-item')) {
      final t = _cleanWs(a.text);
      if (t.isEmpty) continue;
      if (year.isEmpty && RegExp(r'^(19|20)\d{2}$').hasMatch(t)) {
        year = t;
      } else if (region.isEmpty && !RegExp(r'^(19|20)\d{2}$').hasMatch(t)) {
        region = t;
      }
    }

    final blurb = _cleanWs(doc.querySelector('.detail-desc')?.text ?? '');

    final info = <String, String>{};
    for (final row in doc.querySelectorAll('.detail-info-row')) {
      final key = _cleanWs(row.querySelector('.detail-info-row-side')?.text ?? '')
          .replaceAll(RegExp(r'[:：]'), '');
      final val = _cleanWs(row.querySelector('.detail-info-row-main')?.text ?? '');
      if (key.isNotEmpty && !info.containsKey(key)) info[key] = val;
    }
    final director = info['导演'] ?? info['導演'] ?? '';
    final actors = info['演员'] ?? info['演員'] ?? '';
    final category = info['类型'] ?? info['類型'] ?? '';
    final status = info['备注'] ?? info['備註'] ?? '';

    final sourceLines = <({String label, String subtitle})>[];
    for (final a in doc.querySelectorAll('a.source-item')) {
      sourceLines.add((
        label: _cleanWs(a.querySelector('.source-item-label')?.text ?? ''),
        subtitle: _cleanWs(a.querySelector('.source-item-sublabel')?.text ?? ''),
      ));
    }

    final episodeLists = <List<Kkys20EpisodeLink>>[];
    for (final list in doc.querySelectorAll('.episode-list')) {
      final eps = <Kkys20EpisodeLink>[];
      for (final a in list.querySelectorAll('a.episode-item')) {
        final href = (a.attributes['href'] ?? '').trim();
        final m = RegExp(r'/play/([^"]+?)\.html').firstMatch(href);
        if (m == null) continue;
        eps.add(
          Kkys20EpisodeLink(
            label: _cleanWs(a.querySelector('span')?.text ?? a.text),
            playPath: m.group(1)!,
          ),
        );
      }
      if (eps.isNotEmpty) episodeLists.add(eps);
    }

    final groups = <Kkys20SourceGroup>[];
    final n = sourceLines.length < episodeLists.length
        ? sourceLines.length
        : episodeLists.length;
    for (var i = 0; i < n; i++) {
      groups.add(
        Kkys20SourceGroup(
          name: sourceLines[i].label.isNotEmpty ? sourceLines[i].label : '線路 ${i + 1}',
          subtitle: sourceLines[i].subtitle,
          episodes: episodeLists[i],
        ),
      );
    }

    var relatedItems = const <Kkys20VodItem>[];
    for (final box in doc.querySelectorAll('div.section-box')) {
      final secTitle = _cleanWs(box.querySelector('.section-header-title')?.text ?? '');
      if (!(secTitle.contains('推荐') ||
          secTitle.contains('推薦') ||
          secTitle.contains('相关') ||
          secTitle.contains('相關') ||
          secTitle.contains('猜你'))) {
        continue;
      }
      final candidates = _parseVItemCards(box)
          .where((it) => it.id != cleanId)
          .take(12)
          .toList();
      if (candidates.isNotEmpty) {
        relatedItems = candidates;
        break;
      }
    }

    return Kkys20VodDetail(
      id: cleanId,
      title: title,
      posterUrl: posterUrl,
      category: category,
      year: year,
      region: region,
      director: director,
      actors: actors,
      blurb: blurb,
      status: status,
      sourceGroups: groups,
      relatedItems: relatedItems,
    );
  }

  /// Extracts the direct stream URL from a `/play/` page. Returns "" for the
  /// APP-only default line (src: "").
  static String parsePlayStreamUrl(String html) {
    final m = RegExp(r'const playSource\s*=\s*\{\s*src:\s*"([^"]*)"').firstMatch(html);
    if (m == null) return '';
    return resolveAbsoluteUrl(m.group(1)!);
  }
}
