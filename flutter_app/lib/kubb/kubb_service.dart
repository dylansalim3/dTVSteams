import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'kubb_models.dart';

/// Client for Kubb TV (https://m.kubb.tv/ & https://www.kubb.tv/)
/// reverse-engineered via api-anything.
class KubbService {
  static const String webBaseUrl = 'https://www.kubb.tv';
  static const String mobileBaseUrl = 'https://m.kubb.tv';
  static const String apiM10BaseUrl = 'https://m10.kubb.tv';
  static const String rankBaseUrl = 'https://rankv21.kubb.tv';

  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
    'Accept': 'application/json, text/plain, */*',
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    'Referer': '$webBaseUrl/',
    'Origin': webBaseUrl,
  };

  final http.Client _client;
  String? _publicKey;
  String? _privateKey;

  KubbService({
    http.Client? client,
    String? initialPublicKey,
    String? initialPrivateKey,
  })  : _client = client ?? http.Client(),
        _publicKey = initialPublicKey,
        _privateKey = initialPrivateKey;

  static String playUrl(String episodeKey) {
    final clean = extractVodKey(episodeKey);
    return '$webBaseUrl/play/$clean';
  }

  static String extractVodKey(String input) {
    final trimmed = input.trim();
    if (trimmed.startsWith('kubb_')) {
      return trimmed.substring(5);
    }
    final playMatch = RegExp(r'/play/([a-zA-Z0-9_-]+)').firstMatch(trimmed);
    if (playMatch != null) return playMatch.group(1)!;
    return trimmed;
  }

  Future<void> _ensureSigningKeys({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _publicKey != null &&
        _publicKey!.isNotEmpty &&
        _privateKey != null &&
        _privateKey!.isNotEmpty) {
      return;
    }
    final res = await _client
        .get(Uri.parse('$webBaseUrl/'), headers: {
          'User-Agent': defaultHeaders['User-Agent']!,
          'Accept': 'text/html,application/xhtml+xml',
        })
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Kubb config HTTP ${res.statusCode}');
    }
    final match = RegExp(r'"pConfig"\s*:\s*(\{[^}]+\})').firstMatch(res.body);
    if (match == null) {
      throw Exception('Missing Kubb pConfig signing keys');
    }
    final decoded = jsonDecode(match.group(1)!) as Map<String, dynamic>;
    final pub = decoded['publicKey']?.toString() ?? '';
    final rawPriv = decoded['privateKey'];
    final priv = rawPriv is List && rawPriv.isNotEmpty
        ? rawPriv.first.toString()
        : (rawPriv?.toString() ?? '');
    if (pub.isEmpty || priv.isEmpty) {
      throw Exception('Empty Kubb signing keys');
    }
    _publicKey = pub;
    _privateKey = priv;
  }

  /// Signs a URL with `vv=<md5(pub + "&" + decodedQuery.toLowerCase() + "&" + priv)>&pub=<pub>`.
  String signUrl(String url) {
    final pub = _publicKey ?? '';
    final priv = _privateKey ?? '';
    if (pub.isEmpty || priv.isEmpty) return url;

    final qIdx = url.indexOf('?');
    final rawQuery = qIdx >= 0 ? url.substring(qIdx + 1) : '';
    if (rawQuery.contains('pub=') && rawQuery.contains('vv=')) {
      return url;
    }
    final decodedQuery = _decodeQueryForSignature(rawQuery);
    final payload = '$pub&${decodedQuery.toLowerCase()}&$priv';
    final vv = md5Hex(payload);
    final sep = rawQuery.isNotEmpty ? '&' : '?';
    return '$url${sep}vv=$vv&pub=${Uri.encodeQueryComponent(pub)}';
  }

  String _signFormBody(Map<String, String> params) {
    final pub = _publicKey ?? '';
    final priv = _privateKey ?? '';
    final decodedParts = params.entries.map((e) => '${e.key}=${e.value}').join('&');
    final encodedParts = params.entries
        .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final vv = md5Hex('$pub&${decodedParts.toLowerCase()}&$priv');
    return '$encodedParts&vv=$vv&pub=${Uri.encodeQueryComponent(pub)}';
  }

  static String _decodeQueryForSignature(String rawQuery) {
    if (rawQuery.isEmpty) return '';
    final parts = rawQuery.split('&');
    final out = <String>[];
    for (final part in parts) {
      final eqIdx = part.indexOf('=');
      if (eqIdx < 0) {
        out.add(part);
      } else {
        final key = part.substring(0, eqIdx);
        final rawVal = part.substring(eqIdx + 1);
        String decodedVal;
        try {
          decodedVal = Uri.decodeComponent(rawVal).replaceAll('+', ' ');
        } catch (_) {
          decodedVal = rawVal.replaceAll('+', ' ');
        }
        out.add('$key=$decodedVal');
      }
    }
    return out.join('&');
  }

  Future<Map<String, dynamic>> _getSignedJson(String url) async {
    await _ensureSigningKeys();
    for (var attempt = 0; attempt < 2; attempt++) {
      final signed = signUrl(url);
      final res = await _client
          .get(Uri.parse(signed), headers: defaultHeaders)
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        throw Exception('Kubb HTTP ${res.statusCode}');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as Map<String, dynamic>?;
      final code = (data?['code'] as num?)?.toInt() ?? 0;
      if (code == 1 && attempt == 0) {
        // Signature expired or rotated -> refresh pConfig once and retry
        await _ensureSigningKeys(forceRefresh: true);
        continue;
      }
      return body;
    }
    throw Exception('Kubb signed GET failed');
  }

  Future<Map<String, dynamic>> _postSignedForm(
    String url,
    Map<String, String> params,
  ) async {
    await _ensureSigningKeys();
    for (var attempt = 0; attempt < 2; attempt++) {
      final formBody = _signFormBody(params);
      final res = await _client
          .post(
            Uri.parse(url),
            headers: {
              ...defaultHeaders,
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: formBody,
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        throw Exception('Kubb POST HTTP ${res.statusCode}');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as Map<String, dynamic>?;
      final code = (data?['code'] as num?)?.toInt() ?? 0;
      if (code == 1 &&
          attempt == 0 &&
          (data?['msg']?.toString().contains('签名') ?? false)) {
        await _ensureSigningKeys(forceRefresh: true);
        continue;
      }
      return body;
    }
    throw Exception('Kubb signed POST failed');
  }

  Future<List<KubbHomeSection>> fetchHome() async {
    final res = await _client
        .get(
          Uri.parse(
            '$apiM10BaseUrl/v3/home/getAllVideo?cinema=1&set=1&size=13&isTopic=1&v=1&cacheable=1',
          ),
          headers: defaultHeaders,
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Kubb home HTTP ${res.statusCode}');
    }
    return parseHomeJson(res.body);
  }

  static List<KubbHomeSection> parseHomeJson(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final infoList = (decoded['data']?['info'] as List?) ?? const [];
    if (infoList.isEmpty || infoList.first is! Map) return const [];
    final info = Map<String, dynamic>.from(infoList.first as Map);

    const sectionSpecs = [
      ('tvList', '熱門電視劇', 'drama'),
      ('filmList', '熱門電影', 'movie'),
      ('varietyList', '熱門綜藝', 'variety'),
      ('animeList', '熱門動漫', 'anime'),
      ('shortDramaList', '熱門短劇', 'short'),
      ('shortList', '熱門短劇', 'short'),
      ('documentaryList', '紀錄片精選', 'documentary'),
    ];

    final sections = <KubbHomeSection>[];
    final seenCategories = <String>{};
    for (final spec in sectionSpecs) {
      final rawList = info[spec.$1];
      if (rawList is! List || rawList.isEmpty) continue;
      if (!seenCategories.add('${spec.$2}|${spec.$3}')) continue;
      final items = rawList
          .whereType<Map>()
          .map((m) => parseVodItemMap(Map<String, dynamic>.from(m)))
          .where((item) => item.key.isNotEmpty && item.title.isNotEmpty)
          .toList();
      if (items.isNotEmpty) {
        sections.add(
          KubbHomeSection(
            title: spec.$2,
            categoryId: spec.$3,
            items: items,
          ),
        );
      }
    }
    return sections;
  }

  Future<KubbPageResult> fetchCategory(
    KubbCategory category, {
    int page = 1,
    KubbFilterState? filter,
  }) async {
    final f = filter ?? const KubbFilterState();
    final effectiveRegion = f.region.isNotEmpty ? f.region : category.region;
    final uri = Uri.parse('$apiM10BaseUrl/api/list/Search').replace(
      queryParameters: {
        'cinema': '1',
        'page': page < 1 ? '1' : page.toString(),
        'size': '36',
        'orderby': f.sortBy.toString(),
        'desc': '1',
        'cid': category.cid,
        if (effectiveRegion.isNotEmpty) 'region': effectiveRegion,
        if (f.language.isNotEmpty) 'language': f.language,
        if (f.year.isNotEmpty) 'year': f.year,
        'isserial': '-1',
        'isIndex': '-1',
        'isfree': '-1',
        'isVertical': '-1',
        'v': '1',
      },
    );
    final res = await _client
        .get(uri, headers: defaultHeaders)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Kubb category HTTP ${res.statusCode}');
    }
    return parseCategoryJson(res.body, currentPage: page);
  }

  static KubbPageResult parseCategoryJson(String rawJson, {int currentPage = 1}) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final infoList = (decoded['data']?['info'] as List?) ?? const [];
    if (infoList.isEmpty || infoList.first is! Map) {
      return KubbPageResult(
        items: const [],
        currentPage: currentPage,
        totalPages: currentPage,
        totalCount: 0,
      );
    }
    final info = Map<String, dynamic>.from(infoList.first as Map);
    final totalCount = (info['recordcount'] as num?)?.toInt() ?? 0;
    final rawItems = (info['result'] as List?) ?? const [];
    final items = rawItems
        .whereType<Map>()
        .map((m) => parseVodItemMap(Map<String, dynamic>.from(m)))
        .where((item) => item.key.isNotEmpty && item.title.isNotEmpty)
        .toList();

    final totalPages = totalCount > 0 ? (totalCount / 36).ceil() : currentPage;
    return KubbPageResult(
      items: items,
      currentPage: currentPage,
      totalPages: totalPages < currentPage ? currentPage : totalPages,
      totalCount: totalCount,
    );
  }

  Future<List<KubbFilterGroup>> fetchFilterConditions() async {
    final res = await _client
        .get(
          Uri.parse(
            '$apiM10BaseUrl/v3/list/GetSearchCondition?version=1&v=1&cacheable=1',
          ),
          headers: defaultHeaders,
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('Kubb conditions HTTP ${res.statusCode}');
    }
    return parseFilterConditionsJson(res.body);
  }

  static List<KubbFilterGroup> parseFilterConditionsJson(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final infoList = (decoded['data']?['info'] as List?) ?? const [];
    if (infoList.isEmpty || infoList.first is! Map) return const [];
    final conds = (infoList.first as Map)['conditions'];
    if (conds is! Map) return const [];

    List<KubbFilterOption> parseOpts(String key) {
      final raw = conds[key];
      if (raw is! List) return const [];
      final opts = <KubbFilterOption>[
        const KubbFilterOption(label: '全部', value: ''),
      ];
      for (final entry in raw) {
        if (entry is! Map) continue;
        final title = entry['title']?.toString().trim() ?? '';
        final link = entry['link']?.toString().trim() ?? '';
        if (title.isEmpty || link.isEmpty || title == '全部') continue;
        opts.add(KubbFilterOption(label: title, value: link));
      }
      return opts;
    }

    final groups = <KubbFilterGroup>[];
    final regions = parseOpts('region');
    if (regions.length > 1) {
      groups.add(KubbFilterGroup(title: '地區', key: 'region', options: regions));
    }
    final languages = parseOpts('language');
    if (languages.length > 1) {
      groups.add(KubbFilterGroup(title: '語言', key: 'language', options: languages));
    }
    final years = parseOpts('year');
    if (years.length > 1) {
      groups.add(KubbFilterGroup(title: '年份', key: 'year', options: years));
    }
    return groups;
  }

  Future<KubbPageResult> search(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return KubbPageResult(
        items: const [],
        currentPage: page,
        totalPages: 1,
        totalCount: 0,
      );
    }
    final safePage = page < 1 ? 1 : page;
    final url =
        '$rankBaseUrl/v3/list/briefsearch?cinema=1&orderby=4&page=$safePage&size=36&desc=1&v=1';
    final jsonMap = await _postSignedForm(url, {'tags': trimmed});
    return parseSearchJson(jsonMap, currentPage: safePage);
  }

  static KubbPageResult parseSearchJson(
    Map<String, dynamic> decoded, {
    int currentPage = 1,
  }) {
    final infoList = (decoded['data']?['info'] as List?) ?? const [];
    if (infoList.isEmpty || infoList.first is! Map) {
      return KubbPageResult(
        items: const [],
        currentPage: currentPage,
        totalPages: currentPage,
        totalCount: 0,
      );
    }
    final info = Map<String, dynamic>.from(infoList.first as Map);
    final totalCount = (info['recordcount'] as num?)?.toInt() ?? 0;
    final rawItems = (info['result'] as List?) ?? const [];
    final items = rawItems
        .whereType<Map>()
        .map((m) => parseVodItemMap(Map<String, dynamic>.from(m)))
        .where((item) => item.key.isNotEmpty && item.title.isNotEmpty)
        .toList();
    final totalPages = totalCount > 0 ? (totalCount / 36).ceil() : currentPage;
    return KubbPageResult(
      items: items,
      currentPage: currentPage,
      totalPages: totalPages < currentPage ? currentPage : totalPages,
      totalCount: totalCount,
    );
  }

  Future<KubbVodDetail> fetchDetail(String videoKey) async {
    final cleanKey = extractVodKey(videoKey);
    final detailUrl =
        '$apiM10BaseUrl/v3/video/detail?cinema=1&device=1&player=CkPlayer&tech=HLS&country=HU&lang=cns&v=1&id=$cleanKey';
    final detailJson = await _getSignedJson(detailUrl);
    final infoList = (detailJson['data']?['info'] as List?) ?? const [];
    if (infoList.isEmpty || infoList.first is! Map) {
      throw Exception('Kubb detail not found ($cleanKey)');
    }
    final info = Map<String, dynamic>.from(infoList.first as Map);
    final cid = info['cid']?.toString() ?? '0,1,4';
    final title = info['title']?.toString().trim() ?? '未知影片';
    final primaryLang = info['lang']?.toString().trim().isNotEmpty == true
        ? info['lang'].toString().trim()
        : (info['language']?.toString().trim() ?? '預設線路');

    // Fetch playlists for primary language + alternate language versions (e.g. 粤语 / 国语)
    final langTargets = <(String label, String key)>[
      (primaryLang.isEmpty ? '預設' : primaryLang, cleanKey),
    ];
    final rawLangList = info['languageList'];
    if (rawLangList is List) {
      for (final entry in rawLangList) {
        if (entry is! Map) continue;
        final altTitle = entry['title']?.toString().trim() ?? '';
        final altKey = entry['link']?.toString().trim() ?? '';
        if (altKey.isNotEmpty && altKey != cleanKey) {
          langTargets.add((altTitle.isEmpty ? '其他語言' : altTitle, altKey));
        }
      }
    }

    Future<KubbLanguageGroup?> loadLangGroup((String, String) target) async {
      try {
        final plUrl =
            '$apiM10BaseUrl/v3/video/languagesplaylist?cinema=1&vid=${target.$2}&lsk=1&taxis=0&cid=${Uri.encodeQueryComponent(cid)}&v=1';
        final plJson = await _getSignedJson(plUrl);
        final plInfo = (plJson['data']?['info'] as List?) ?? const [];
        final eps = <KubbEpisodeLink>[];
        if (plInfo.isNotEmpty && plInfo.first is Map) {
          final rawPlayList = (plInfo.first as Map)['playList'];
          if (rawPlayList is List) {
            for (final ep in rawPlayList) {
              if (ep is! Map) continue;
              final epKey = ep['key']?.toString().trim() ?? '';
              final epName = ep['name']?.toString().trim() ?? '';
              if (epKey.isEmpty || epName.isEmpty) continue;
              eps.add(
                KubbEpisodeLink(
                  key: epKey,
                  name: epName,
                  updateDate: ep['updateDate']?.toString() ?? '',
                ),
              );
            }
          }
        }
        if (eps.isEmpty) {
          // Single-video entries (e.g. movies) play directly using the video key itself
          eps.add(KubbEpisodeLink(key: target.$2, name: '正片'));
        }
        return KubbLanguageGroup(
          name: target.$1,
          videoKey: target.$2,
          episodes: eps,
        );
      } catch (_) {
        return null;
      }
    }

    Future<List<KubbVodItem>> loadRelated() async {
      try {
        final vidId = (info['id'] as num?)?.toInt() ?? 0;
        final relUrl =
            '$rankBaseUrl/api/home/getRelativeVideo?cinema=1&cid=${Uri.encodeQueryComponent(cid)}&title=${Uri.encodeQueryComponent(title)}&size=10&set=1&id=$vidId&v=1';
        final relJson = await _getSignedJson(relUrl);
        final relInfo = (relJson['data']?['info'] as List?) ?? const [];
        return relInfo
            .whereType<Map>()
            .map((m) => parseVodItemMap(Map<String, dynamic>.from(m)))
            .where((item) => item.key.isNotEmpty && item.key != cleanKey)
            .toList();
      } catch (_) {
        return const [];
      }
    }

    final groupFutures = langTargets.map(loadLangGroup).toList();
    final relatedFuture = loadRelated();
    final loadedGroups = await Future.wait(groupFutures);
    final relatedItems = await relatedFuture;

    final groups = loadedGroups.whereType<KubbLanguageGroup>().toList();
    if (groups.isEmpty) {
      groups.add(
        KubbLanguageGroup(
          name: primaryLang,
          videoKey: cleanKey,
          episodes: [KubbEpisodeLink(key: cleanKey, name: '正片')],
        ),
      );
    }

    final stars = (info['stars'] as List?)?.map((e) => e.toString()).join(', ') ?? '';
    final directors = (info['directors'] as List?)?.map((e) => e.toString()).join(', ') ?? '';

    return KubbVodDetail(
      id: (info['id'] as num?)?.toInt() ?? 0,
      key: cleanKey,
      title: title,
      posterUrl: info['imgPath']?.toString() ?? '',
      score: info['score']?.toString() ?? '',
      categoryName: info['channel']?.toString() ?? '',
      region: info['regional']?.toString() ?? '',
      year: info['post_Year']?.toString() ?? '',
      updatedAt: info['add_date']?.toString() ?? '',
      actors: stars,
      director: directors,
      overview: info['contxt']?.toString() ?? '',
      cid: cid,
      lang: primaryLang,
      languageGroups: groups,
      relatedItems: relatedItems,
    );
  }

  static bool _isAdMediaEntry(Map entry) {
    final link = entry['link']?.toString().trim() ?? '';
    if (link.isNotEmpty) return true;
    final result = entry['result']?.toString().trim() ?? '';
    if (result.contains('/vod/anon-')) return true;
    final isHls = entry['isHls'] == true || result.contains('.m3u8');
    final duration = (entry['duration'] as num?)?.toInt() ?? 0;
    final bitrate = (entry['bitrate'] as num?)?.toInt() ?? 0;
    if (!isHls && duration > 0 && bitrate == 0) return true;
    return false;
  }

  /// Selects the clean film stream URL from a Kubb `video/play` info payload,
  /// bypassing injected pre-roll ad items (`link != null`, `duration > 0` bumpers).
  static String? selectStreamUrlFromPlayInfo(Map<String, dynamic> info) {
    String? nonHlsFallback;

    String? pickCleanStream(Iterable<Map> entries) {
      for (final entry in entries) {
        if (_isAdMediaEntry(entry)) continue;
        final candidate = entry['result']?.toString().trim() ?? '';
        if (candidate.isEmpty) continue;
        if (entry['isHls'] == true || candidate.contains('.m3u8')) {
          return candidate;
        }
        nonHlsFallback ??= candidate;
      }
      return null;
    }

    // 1. Check `clarity` first (clean video streams without pre-roll ads).
    if (info['clarity'] is List) {
      final clarityPaths = (info['clarity'] as List)
          .whereType<Map>()
          .map((c) => c['path'])
          .whereType<Map>();
      final hit = pickCleanStream(clarityPaths);
      if (hit != null) return hit;
    }

    // 2. Filter `flvPathList`, skipping pre-roll ad entries and preferring HLS (.m3u8).
    if (info['flvPathList'] is List) {
      final hit = pickCleanStream((info['flvPathList'] as List).whereType<Map>());
      if (hit != null) return hit;
    }

    return nonHlsFallback;
  }

  Future<String?> fetchPlayStreamUrl(String episodeKeyOrUrl) async {
    final epKey = extractVodKey(episodeKeyOrUrl);
    if (epKey.isEmpty) return null;

    for (final aFlag in const ['0', '1']) {
      final url =
          '$apiM10BaseUrl/v3/video/play?cinema=1&id=$epKey&lang=cns&usersign=1&region=GL.&device=1&a=$aFlag&isMasterSupport=1&v=1';
      final jsonMap = await _getSignedJson(url);
      final infoList = (jsonMap['data']?['info'] as List?) ?? const [];
      if (infoList.isEmpty || infoList.first is! Map) continue;
      final info = Map<String, dynamic>.from(infoList.first as Map);

      final rawStream = selectStreamUrlFromPlayInfo(info);
      if (rawStream != null && rawStream.isNotEmpty) {
        await _ensureSigningKeys();
        return signUrl(rawStream);
      }
    }
    return null;
  }

  static KubbVodItem parseVodItemMap(Map<String, dynamic> m) {
    // List/Home uses `key` + `image`; briefsearch stores key in `contxt` + `imgPath`
    final rawKey = m['key']?.toString().trim() ?? '';
    final key = rawKey.isNotEmpty ? rawKey : (m['contxt']?.toString().trim() ?? '');
    final rawImage = m['image']?.toString().trim() ?? '';
    final image = rawImage.isNotEmpty ? rawImage : (m['imgPath']?.toString().trim() ?? '');
    final rawScore = m['score']?.toString().trim() ?? '';
    final score = (rawScore.isEmpty || rawScore == '暂无评分')
        ? (m['rating']?.toString() ?? '')
        : rawScore;
    final rawOverview = m['contxt']?.toString().trim() ?? '';
    final overview = rawOverview == key ? '' : rawOverview;

    return KubbVodItem(
      key: key,
      title: m['title']?.toString().trim() ?? '',
      posterUrl: image,
      score: score,
      status: m['lastName']?.toString().trim() ?? '',
      actors: m['starring']?.toString().trim() ?? '',
      director: m['directed']?.toString().trim() ?? '',
      categoryName: m['cid']?.toString().trim() ?? (m['atypeName']?.toString().trim() ?? ''),
      region: m['regional']?.toString().trim() ?? '',
      year: m['year']?.toString() ?? '',
      lang: m['lang']?.toString().trim() ?? '',
      cid: m['videoClassID']?.toString() ?? (m['cidMapper']?.toString() ?? ''),
      overview: overview,
    );
  }

  /// Pure-Dart RFC 1321 MD5 digest in lowercase hex.
  static String md5Hex(String input) {
    final bytes = utf8.encode(input);
    const s = <int>[
      7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
      5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
      4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
      6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ];
    const k = <int>[
      0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
      0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
      0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
      0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
      0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
      0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
      0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
      0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
      0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
      0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
      0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
      0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
      0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
      0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
      0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
      0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
    ];

    final bitLen = bytes.length * 8;
    final padLen = ((56 - (bytes.length + 1) % 64) + 64) % 64;
    final padded = Uint8List(bytes.length + 1 + padLen + 8);
    padded.setAll(0, bytes);
    padded[bytes.length] = 0x80;
    final bd = ByteData.sublistView(padded);
    bd.setUint32(padded.length - 8, bitLen & 0xffffffff, Endian.little);
    bd.setUint32(padded.length - 4, (bitLen >> 32) & 0xffffffff, Endian.little);

    var a0 = 0x67452301;
    var b0 = 0xefcdab89;
    var c0 = 0x98badcfe;
    var d0 = 0x10325476;

    for (var offset = 0; offset < padded.length; offset += 64) {
      final m = List<int>.generate(
        16,
        (i) => bd.getUint32(offset + i * 4, Endian.little),
      );
      var a = a0;
      var b = b0;
      var c = c0;
      var d = d0;

      for (var i = 0; i < 64; i++) {
        int f;
        int g;
        if (i < 16) {
          f = (b & c) | ((~b) & d);
          g = i;
        } else if (i < 32) {
          f = (d & b) | ((~d) & c);
          g = (5 * i + 1) % 16;
        } else if (i < 48) {
          f = b ^ c ^ d;
          g = (3 * i + 5) % 16;
        } else {
          f = c ^ (b | (~d));
          g = (7 * i) % 16;
        }
        final temp = d;
        d = c;
        c = b;
        final sum = (a + f + k[i] + m[g]) & 0xffffffff;
        final rot = ((sum << s[i]) | (sum >>> (32 - s[i]))) & 0xffffffff;
        b = (b + rot) & 0xffffffff;
        a = temp;
      }

      a0 = (a0 + a) & 0xffffffff;
      b0 = (b0 + b) & 0xffffffff;
      c0 = (c0 + c) & 0xffffffff;
      d0 = (d0 + d) & 0xffffffff;
    }

    String toHex(int v) {
      final b = ByteData(4)..setUint32(0, v, Endian.little);
      return List.generate(
        4,
        (i) => b.getUint8(i).toRadixString(16).padLeft(2, '0'),
      ).join();
    }

    return '${toHex(a0)}${toHex(b0)}${toHex(c0)}${toHex(d0)}';
  }
}
