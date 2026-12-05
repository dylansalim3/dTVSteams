import 'dart:convert';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'huarenok_models.dart';

/// Client and HTML/JSON parser for HuarenOK (https://huarenok.com/).
class HuarenokService {
  static const String baseUrl = 'https://huarenok.com';
  static const String playerBaseUrl = 'https://huavod.com';
  static const List<String> fallbackBases = [baseUrl, playerBaseUrl];

  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8',
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    'Referer': '$baseUrl/',
  };

  final http.Client _client;

  HuarenokService({http.Client? client}) : _client = client ?? http.Client();

  static String extractVodId(String input) {
    final trimmed = input.trim();
    final clean = trimmed.startsWith('hrok_')
        ? trimmed.substring('hrok_'.length).trim()
        : trimmed;
    final match = RegExp(r'(?:voddetail/|vodplay/)?(\d+)').firstMatch(clean);
    return match?.group(1) ?? clean;
  }

  static String normalizeEpisodePath(String input) {
    final trimmed = input.trim();
    final match = RegExp(r'(\d+-\d+-\d+)').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed
        .replaceFirst(RegExp(r'^/+'), '')
        .replaceFirst(RegExp(r'\.html$', caseSensitive: false), '');
  }

  static String detailUrl(String vodId) => '$baseUrl/voddetail/${extractVodId(vodId)}.html';

  static String playPageUrl(String playPath) =>
      '$baseUrl/vodplay/${normalizeEpisodePath(playPath)}.html';

  static String playerEcUrl(String playPath) =>
      '$playerBaseUrl/Player/ec?episode=${Uri.encodeComponent(normalizeEpisodePath(playPath))}';

  static String buildCategoryUrl(
    String typeId, {
    int page = 1,
    HuarenokFilterState filter = const HuarenokFilterState(),
  }) {
    final effId = filter.subtype.trim().isNotEmpty
        ? filter.subtype.trim()
        : (typeId.trim().isNotEmpty && typeId.trim() != 'home' ? typeId.trim() : '1');
    final segs = <String>['/vodshow', effId];
    if (filter.area.trim().isNotEmpty) {
      segs.addAll(['area', Uri.encodeComponent(filter.area.trim())]);
    }
    if (filter.year.trim().isNotEmpty) {
      segs.addAll(['year', Uri.encodeComponent(filter.year.trim())]);
    }
    if (filter.lang.trim().isNotEmpty) {
      segs.addAll(['lang', Uri.encodeComponent(filter.lang.trim())]);
    }
    if (filter.sortBy.trim().isNotEmpty && filter.sortBy.trim() != 'time') {
      segs.addAll(['by', Uri.encodeComponent(filter.sortBy.trim())]);
    }
    if (page > 1) {
      segs.addAll(['page', '$page']);
    }
    return '$baseUrl${segs.join('/')}.html';
  }

  static String absolutizeUrl(String raw) {
    final t = raw.trim();
    if (t.isEmpty || t.startsWith('data:') || t.startsWith('javascript:')) return '';
    if (t.startsWith('http://') || t.startsWith('https://')) return t;
    if (t.startsWith('//')) return 'https:$t';
    if (t.startsWith('/')) return '$baseUrl$t';
    return '$baseUrl/$t';
  }

  static String _cleanText(String raw) => raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<String> _fetchHtml(String pathOrUrl, {String? referer}) async {
    final urls = pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')
        ? [pathOrUrl]
        : fallbackBases.map((b) => '$b${pathOrUrl.startsWith('/') ? '' : '/'}$pathOrUrl').toList();

    Object? lastErr;
    for (final url in urls) {
      try {
        final res = await _client
            .get(
              Uri.parse(url),
              headers: {
                ...defaultHeaders,
                'Referer': ?referer,
              },
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          return utf8.decode(res.bodyBytes, allowMalformed: true);
        }
        lastErr = Exception('HuarenOK HTTP ${res.statusCode}');
      } catch (e) {
        lastErr = e;
      }
    }
    throw Exception('HuarenOK request failed: $lastErr');
  }

  static List<HuarenokVodItem> _parseCards(String fragmentHtml) {
    final doc = html_parser.parseFragment(fragmentHtml);
    final boxes = doc.querySelectorAll('div.public-list-box');
    final items = <HuarenokVodItem>[];
    final seen = <String>{};
    final idRe = RegExp(r'/voddetail/(\d+)\.html');

    for (final box in boxes) {
      final expA = box.querySelector('a.public-list-exp');
      final titleA = box.querySelector('a.time-title');
      final href = expA?.attributes['href'] ?? titleA?.attributes['href'] ?? '';
      final id = idRe.firstMatch(href)?.group(1);
      if (id == null || !seen.add(id)) continue;

      final title = _cleanText(
        titleA?.attributes['title'] ??
            titleA?.text ??
            expA?.attributes['title'] ??
            '',
      );
      if (title.isEmpty) continue;

      final img = box.querySelector('img');
      final posterRaw = img?.attributes['data-src'] ?? img?.attributes['src'] ?? '';
      final posterUrl = posterRaw.startsWith('data:') ? '' : absolutizeUrl(posterRaw);

      final prb = _cleanText(box.querySelector('span.public-list-prb')?.text ?? '');
      final tag = _cleanText(box.querySelector('span.public-prt')?.text ?? '');
      final sub = _cleanText(box.querySelector('div.public-list-subtitle')?.text ?? '');
      final status = prb.isNotEmpty ? prb : tag;

      items.add(HuarenokVodItem(
        id: id,
        title: title,
        detailUrl: detailUrl(id),
        posterUrl: posterUrl,
        status: status,
        remarks: status.isNotEmpty ? status : sub,
      ));
    }
    return items;
  }

  static List<HuarenokHomeSection> parseHomeHtml(String html) {
    final h2Re = RegExp(r'<h2[^>]*>([\s\S]*?)</h2>', caseSensitive: false);
    final tagRe = RegExp(r'<[^>]+>');
    final matches = h2Re.allMatches(html).toList();
    final sections = <HuarenokHomeSection>[];
    final seenTitles = <String>{};
    const skip = {'友情链接', '搜索', '播放记录'};

    for (var i = 0; i < matches.length; i++) {
      final title = _cleanText((matches[i].group(1) ?? '').replaceAll(tagRe, ' '));
      if (title.isEmpty || skip.contains(title) || !seenTitles.add(title)) continue;
      final start = matches[i].end;
      final end = i + 1 < matches.length ? matches[i + 1].start : html.length;
      final items = _parseCards(html.substring(start, end));
      if (items.isEmpty) continue;

      String typeId = '1';
      if (title.contains('电视') || title.contains('剧集')) {
        typeId = '2';
      } else if (title.contains('综艺')) {
        typeId = '3';
      } else if (title.contains('动漫')) {
        typeId = '4';
      } else if (title.contains('短剧')) {
        typeId = '5';
      } else if (title.contains('纪录')) {
        typeId = '42';
      }
      sections.add(HuarenokHomeSection(
        title: title,
        typeId: typeId,
        items: items.take(18).toList(),
      ));
    }
    return sections;
  }

  static (int, int) _parsePageTip(String html, int fallbackPage) {
    final m = RegExp(r'当前\s*(\d+)\s*/\s*(\d+)\s*页').firstMatch(html);
    if (m != null) {
      final cur = int.tryParse(m.group(1) ?? '') ?? fallbackPage;
      final total = int.tryParse(m.group(2) ?? '') ?? cur;
      return (cur < 1 ? 1 : cur, total < cur ? cur : total);
    }
    final safe = fallbackPage < 1 ? 1 : fallbackPage;
    return (safe, safe);
  }

  static List<HuarenokFilterGroup> _parseFilterGroups(String html) {
    final doc = html_parser.parse(html);
    final casc = doc.querySelector('div.ec-casc-list');
    if (casc == null) return const [];

    final subRe = RegExp(r'/vodshow/(\d+)\.html');
    final areaRe = RegExp(r'/area/([^/.]+)\.html');
    final yearRe = RegExp(r'/year/([^/.]+)\.html');
    final langRe = RegExp(r'/lang/([^/.]+)\.html');

    final groups = <HuarenokFilterGroup>[];
    for (final row in casc.querySelectorAll('div.nav-swiper')) {
      final label = _cleanText(row.querySelector('div.filter-text')?.text ?? '');
      if (label.isEmpty || label == '频道') continue;
      final (key, title) = switch (label) {
        '分类' => ('subtype', '類型'),
        '地区' => ('area', '地區'),
        '年份' => ('year', '年份'),
        '语言' => ('lang', '語言'),
        _ => ('', ''),
      };
      if (key.isEmpty) continue;

      final options = <HuarenokFilterOption>[
        const HuarenokFilterOption(label: '全部', value: ''),
      ];
      final seen = <String>{};
      for (final a in row.querySelectorAll('a')) {
        final optLabel = _cleanText(a.text);
        final href = a.attributes['href'] ?? '';
        if (optLabel.isEmpty || optLabel == '全部' || href.startsWith('javascript:')) continue;
        String val = '';
        if (key == 'subtype') {
          val = subRe.firstMatch(href)?.group(1) ?? '';
        } else if (key == 'area') {
          final raw = areaRe.firstMatch(href)?.group(1);
          val = raw != null ? Uri.decodeComponent(raw) : optLabel;
        } else if (key == 'year') {
          val = yearRe.firstMatch(href)?.group(1) ?? optLabel;
        } else if (key == 'lang') {
          final raw = langRe.firstMatch(href)?.group(1);
          val = raw != null ? Uri.decodeComponent(raw) : optLabel;
        }
        if (val.isNotEmpty && seen.add(val)) {
          options.add(HuarenokFilterOption(label: optLabel, value: val));
        }
      }
      if (options.length > 1) {
        groups.add(HuarenokFilterGroup(title: title, key: key, options: options));
      }
    }
    return groups;
  }

  static HuarenokPageResult parseCategoryHtml(String html, {int currentPage = 1}) {
    final items = _parseCards(html);
    final filterGroups = _parseFilterGroups(html);
    final (cur, total) = _parsePageTip(html, currentPage);
    return HuarenokPageResult(
      items: items,
      currentPage: cur,
      totalPages: total,
      filterGroups: filterGroups,
    );
  }

  static HuarenokPageResult parseSearchHtml(String html, {int currentPage = 1}) {
    final doc = html_parser.parse(html);
    final idRe = RegExp(r'/voddetail/(\d+)\.html');
    final items = <HuarenokVodItem>[];
    final seen = <String>{};

    for (final box in doc.querySelectorAll('div.search-box')) {
      String? id;
      for (final a in box.querySelectorAll('a')) {
        final m = idRe.firstMatch(a.attributes['href'] ?? '');
        if (m != null) {
          id = m.group(1);
          break;
        }
      }
      if (id == null || !seen.add(id)) continue;

      final title = _cleanText(box.querySelector('div.thumb-txt a')?.text ?? '');
      if (title.isEmpty) continue;

      final img = box.querySelector('img');
      final posterRaw = img?.attributes['data-src'] ?? img?.attributes['src'] ?? '';
      final posterUrl = posterRaw.startsWith('data:') ? '' : absolutizeUrl(posterRaw);
      final status = _cleanText(box.querySelector('span.public-list-prb')?.text ?? '');
      final extra = _cleanText(box.querySelector('div.thumb-else')?.text ?? '');

      items.add(HuarenokVodItem(
        id: id,
        title: title,
        detailUrl: detailUrl(id),
        posterUrl: posterUrl,
        status: status.isNotEmpty ? status : extra,
        remarks: [status, extra].where((s) => s.isNotEmpty).take(2).join(' · '),
      ));
    }

    final (cur, total) = _parsePageTip(html, currentPage);
    return HuarenokPageResult(
      items: items,
      currentPage: cur,
      totalPages: total,
    );
  }

  static HuarenokVodDetail parseDetailHtml(String html, String fallbackId) {
    final cleanId = extractVodId(fallbackId);
    final doc = html_parser.parse(html);

    final title = _cleanText(doc.querySelector('h1.slide-info-title')?.text ?? '')
        .isNotEmpty
        ? _cleanText(doc.querySelector('h1.slide-info-title')?.text ?? '')
        : '影片 $cleanId';

    final posterEl = doc.querySelector('div.detail-pic img');
    final posterRaw = posterEl?.attributes['data-src'] ?? posterEl?.attributes['src'] ?? '';
    final posterUrl = posterRaw.startsWith('data:') ? '' : absolutizeUrl(posterRaw);

    final score = RegExp(r'<title>[\s\S]*?豆瓣\s*(\d+(?:\.\d+)?)')
            .firstMatch(html)
            ?.group(1) ??
        '';
    final year = RegExp(r'/vodsearch/year/([^".]+)\.html').firstMatch(html)?.group(1) ?? '';
    final areaRaw = RegExp(r'/vodsearch/area/([^".]+)\.html').firstMatch(html)?.group(1);
    final region = areaRaw != null ? Uri.decodeComponent(areaRaw) : '';
    final genres = doc
        .querySelectorAll("a[href*='/class/']")
        .map((a) => _cleanText(a.text))
        .where((s) => s.isNotEmpty)
        .toList();

    String director = '';
    String actors = '';
    String updatedAt = '';
    for (final div in doc.querySelectorAll('div.slide-info')) {
      final label = _cleanText(div.querySelector('strong')?.text ?? '');
      if (label.contains('导演')) {
        director = div
            .querySelectorAll('a')
            .map((a) => _cleanText(a.text))
            .where((s) => s.isNotEmpty)
            .join(', ');
      } else if (label.contains('演员')) {
        actors = div
            .querySelectorAll('a')
            .map((a) => _cleanText(a.text))
            .where((s) => s.isNotEmpty)
            .join(', ');
      } else if (label.contains('备注') && updatedAt.isEmpty) {
        updatedAt = _cleanText(div.text.replaceFirst(label, ''));
      }
    }

    final blurb = _cleanText(doc.querySelector('#height_limit')?.text ?? '');

    final tabLabels = doc
        .querySelectorAll('div.anthology-tab a.swiper-slide')
        .map((a) => _cleanText(a.text))
        .where((s) => s.isNotEmpty)
        .toList();

    final epRe = RegExp(r'/vodplay/([^/.]+)\.html');
    final sourceGroups = <HuarenokSourceGroup>[];
    final listBoxes = doc.querySelectorAll('ul.anthology-list-play');
    for (var idx = 0; idx < listBoxes.length; idx++) {
      final episodes = <HuarenokEpisodeLink>[];
      final seenEp = <String>{};
      for (final a in listBoxes[idx].querySelectorAll('a')) {
        final playPath = epRe.firstMatch(a.attributes['href'] ?? '')?.group(1);
        if (playPath == null || !seenEp.add(playPath)) continue;
        final label = _cleanText(a.text);
        final parts = playPath.split('-');
        episodes.add(HuarenokEpisodeLink(
          label: label.isNotEmpty ? label : '第${episodes.length + 1}集',
          playPath: playPath,
          sid: parts.length > 1 ? parts[1] : '1',
          nid: parts.length > 2 ? parts[2] : '1',
        ));
      }
      if (episodes.isNotEmpty) {
        sourceGroups.add(HuarenokSourceGroup(
          name: idx < tabLabels.length ? tabLabels[idx] : '線路 ${idx + 1}',
          episodes: episodes,
        ));
      }
    }

    final relIdx = html.indexOf('相关影片');
    final relatedItems = relIdx >= 0
        ? _parseCards(html.substring(
            relIdx,
            (relIdx + 45000).clamp(0, html.length),
          ))
            .where((it) => it.id != cleanId)
            .take(16)
            .toList()
        : const <HuarenokVodItem>[];

    return HuarenokVodDetail(
      id: cleanId,
      title: title,
      posterUrl: posterUrl,
      score: score,
      category: genres.join(' / '),
      year: year,
      region: region,
      director: director,
      actors: actors,
      blurb: blurb,
      updatedAt: updatedAt,
      sourceGroups: sourceGroups,
      relatedItems: relatedItems,
    );
  }

  static HuarenokPlayerConfig extractPlayerConfig(String html, String episodePath) {
    final ep = normalizeEpisodePath(episodePath);
    final parts = ep.split('-');
    final vid = parts.isNotEmpty ? parts[0] : '';
    final currentNid = parts.length > 2 ? parts[2] : '1';

    final cfgMatch = RegExp(r'ConFig\s*=\s*(\{[\s\S]*?\})\s*,\s*box\s*=')
        .firstMatch(html);
    if (cfgMatch == null) {
      throw Exception('Unable to parse HuarenOK player config');
    }
    final decoded = jsonDecode(cfgMatch.group(1)!) as Map<String, dynamic>;
    final inlineUrl = (decoded['url'] ?? '').toString().trim();
    final mt = (decoded['mt'] ?? '').toString().trim();
    final adMs = int.tryParse((decoded['ad_duration_ms'] ?? 0).toString()) ?? 0;

    final lines = <({String site, String label, String playPath})>[];
    final rawUrls = ((decoded['MesData'] as Map<String, dynamic>?)?['episodeList']
        as Map<String, dynamic>?)?['url'];
    if (rawUrls is List) {
      for (final src in rawUrls) {
        if (src is! Map<String, dynamic>) continue;
        final sid = (src['sid'] ?? '').toString();
        final label = (src['from'] ?? '').toString().trim();
        final eps = src['url'];
        String targetNid = currentNid;
        if (eps is List && eps.isNotEmpty) {
          final match = eps.cast<Map<String, dynamic>?>().firstWhere(
                (e) => e?['nid']?.toString() == currentNid,
                orElse: () => eps.first as Map<String, dynamic>?,
              );
          if (match?['nid'] != null) {
            targetNid = match!['nid'].toString();
          }
        }
        if (vid.isNotEmpty && sid.isNotEmpty) {
          lines.add((
            site: 'sid_$sid',
            label: label.isNotEmpty ? label : '線路 $sid',
            playPath: '$vid-$sid-$targetNid',
          ));
        }
      }
    }

    return HuarenokPlayerConfig(
      inlineUrl: inlineUrl,
      mt: mt,
      adDurationMs: adMs,
      lines: lines,
    );
  }

  Future<List<HuarenokHomeSection>> fetchHome() async {
    Object? lastErr;
    for (final base in fallbackBases) {
      try {
        final html = await _fetchHtml('$base/', referer: '$base/');
        final secs = parseHomeHtml(html);
        if (secs.isNotEmpty) return secs;
      } catch (e) {
        lastErr = e;
      }
    }
    final fallback = <HuarenokHomeSection>[];
    for (final (title, tid) in const [('最新電影', '1'), ('最新劇集', '2')]) {
      try {
        final page = await fetchCategory(tid, page: 1);
        if (page.items.isNotEmpty) {
          fallback.add(HuarenokHomeSection(
            title: title,
            typeId: tid,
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

  Future<HuarenokPageResult> fetchCategory(
    String typeId, {
    int page = 1,
    HuarenokFilterState filter = const HuarenokFilterState(),
  }) async {
    final url = buildCategoryUrl(typeId, page: page, filter: filter);
    final html = await _fetchHtml(url);
    return parseCategoryHtml(html, currentPage: page);
  }

  Future<HuarenokPageResult> search(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const HuarenokPageResult(items: [], currentPage: 1, totalPages: 1);
    }
    final url = '$baseUrl/vodsearch.html?wd=${Uri.encodeComponent(trimmed)}&page=$page';
    final html = await _fetchHtml(url);
    return parseSearchHtml(html, currentPage: page);
  }

  Future<HuarenokVodDetail> fetchDetail(String vodId) async {
    final cleanId = extractVodId(vodId);
    final html = await _fetchHtml('/voddetail/$cleanId.html');
    return parseDetailHtml(html, cleanId);
  }

  Future<({String? streamUrl, List<({String site, String label, String playPath})> lines})>
      fetchPlayResult(String pathOrUrl) async {
    final ep = normalizeEpisodePath(pathOrUrl);
    if (ep.isEmpty || !RegExp(r'^\d+-\d+-\d+$').hasMatch(ep)) {
      return (streamUrl: null, lines: const <({String site, String label, String playPath})>[]);
    }
    final pUrl = playerEcUrl(ep);
    final html = await _fetchHtml(
      pUrl,
      referer: '$playerBaseUrl/vodplay/$ep.html',
    );
    final cfg = extractPlayerConfig(html, ep);
    if (cfg.inlineUrl.isNotEmpty) {
      return (streamUrl: cfg.inlineUrl, lines: cfg.lines);
    }
    if (cfg.mt.isEmpty) {
      return (streamUrl: null, lines: cfg.lines);
    }

    // The player enforces a hard minimum token age (verified: fails at 19.5s,
    // succeeds at 20.0s for a 22s ad). Wait the server minimum, then resolve;
    // retry briefly if it still reports "too early" to absorb clock skew.
    final rawWaitMs = cfg.adDurationMs > 1800 ? cfg.adDurationMs - 1800 : 0;
    final waitMs = rawWaitMs > 20000 ? 20000 : rawWaitMs;
    if (waitMs > 0) {
      await Future.delayed(Duration(milliseconds: waitMs));
    }
    Map<String, dynamic>? json;
    for (var attempt = 0; attempt < 4; attempt++) {
      if (attempt > 0) {
        await Future.delayed(const Duration(milliseconds: 700));
      }
      final res = await _client
          .post(
            Uri.parse('$playerBaseUrl/Player/resolveUrl'),
            headers: {
              ...defaultHeaders,
              'Referer': pUrl,
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: 'token=${Uri.encodeComponent(cfg.mt)}',
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        return (streamUrl: null, lines: cfg.lines);
      }
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final url = (json['data'] as Map<String, dynamic>?)?['url']?.toString().trim();
      if (url != null && url.isNotEmpty) {
        return (streamUrl: url, lines: cfg.lines);
      }
      if (!(json['msg']?.toString() ?? '').contains('early')) break;
    }
    return (streamUrl: null, lines: cfg.lines);
  }

  Future<String?> fetchPlayStreamUrl(String pathOrUrl) async {
    final res = await fetchPlayResult(pathOrUrl);
    return res.streamUrl;
  }
}
