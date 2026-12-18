import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import '../duboku/duboku_service.dart';
import 'show_channel.dart';

class CatalogEpisode {
  final String id;
  final String title;
  final String date;
  final String url;
  final String showId;
  final String showName;
  final String overview;
  final String backdrop;
  final String poster;
  final int match;
  final String rating;
  final String duration;
  final String category;
  final List<String> tags;
  final int? top10;
  final List<CatalogPart> parts;

  CatalogEpisode({
    required this.id,
    required this.title,
    required this.date,
    required this.url,
    this.showId = '',
    this.showName = '',
    this.overview = '',
    this.backdrop = '',
    this.poster = '',
    this.match = 98,
    this.rating = '13+',
    this.duration = '45分',
    this.category = 'trending',
    this.tags = const ['綜藝', '熱門推薦'],
    this.top10,
    this.parts = const [],
  });

  CatalogEpisode copyWith({
    String? id,
    String? title,
    String? date,
    String? url,
    String? showId,
    String? showName,
    String? overview,
    String? backdrop,
    String? poster,
    int? match,
    String? rating,
    String? duration,
    String? category,
    List<String>? tags,
    int? top10,
    List<CatalogPart>? parts,
  }) {
    return CatalogEpisode(
      id: id ?? this.id,
      title: title ?? this.title,
      date: date ?? this.date,
      url: url ?? this.url,
      showId: showId ?? this.showId,
      showName: showName ?? this.showName,
      overview: overview ?? this.overview,
      backdrop: backdrop ?? this.backdrop,
      poster: poster ?? this.poster,
      match: match ?? this.match,
      rating: rating ?? this.rating,
      duration: duration ?? this.duration,
      category: category ?? this.category,
      tags: tags ?? this.tags,
      top10: top10 ?? this.top10,
      parts: parts ?? this.parts,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'date': date,
        'url': url,
        'showId': showId,
        'showName': showName,
        'overview': overview,
        'backdrop': backdrop,
        'poster': poster,
        'match': match,
        'rating': rating,
        'duration': duration,
        'category': category,
        'tags': tags,
        'top10': top10,
        'parts': parts.map((p) => p.toJson()).toList(),
      };

  factory CatalogEpisode.fromJson(Map<String, dynamic> json) {
    final title = json['title'] as String? ?? 'Untitled';
    final url = json['url'] as String? ?? '';
    final id = json['id'] as String? ?? '';
    var sId = json['showId'] as String? ?? '';
    var sName = json['showName'] as String? ?? '';
    if (sId.isEmpty) {
      sId = CatalogParser.detectShowId('$title $url $id');
    }
    if (sName.isEmpty) {
      sName = CatalogParser.detectShowName('$title $url $id');
    }

    return CatalogEpisode(
      id: id,
      title: title,
      date: json['date'] as String? ?? '',
      url: url,
      showId: sId,
      showName: sName,
      overview: json['overview'] as String? ?? '',
      backdrop: json['backdrop'] as String? ?? '',
      poster: json['poster'] as String? ?? '',
      match: (json['match'] as num?)?.toInt() ?? 95,
      rating: json['rating'] as String? ?? '13+',
      duration: json['duration'] as String? ?? '45分',
      category: json['category'] as String? ?? 'trending',
      tags: (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      top10: (json['top10'] as num?)?.toInt(),
      parts: (json['parts'] as List<dynamic>?)
              ?.map((e) => CatalogPart.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );
  }
}

class CatalogPart {
  final String label;
  final String url;
  final String title;
  final String duration;
  final String streamUrl;
  final String fallbackStreamUrl;

  CatalogPart({
    required this.label,
    required this.url,
    this.title = '',
    this.duration = '35分',
    this.streamUrl = '',
    this.fallbackStreamUrl = '',
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'url': url,
        'title': title,
        'duration': duration,
        'streamUrl': streamUrl,
        'fallbackStreamUrl': fallbackStreamUrl,
      };

  factory CatalogPart.fromJson(Map<String, dynamic> json) {
    return CatalogPart(
      label: json['label'] as String? ?? 'Part 1',
      url: json['url'] as String? ?? '',
      title: json['title'] as String? ?? '',
      duration: json['duration'] as String? ?? '35分',
      streamUrl: json['streamUrl'] as String? ?? '',
      fallbackStreamUrl: json['fallbackStreamUrl'] as String? ?? '',
    );
  }
}

class CatalogParser {
  static final RegExp _dateRegex = RegExp(r'\d{4}-\d{2}-\d{2}');
  static final RegExp _flexibleDateRegex = RegExp(r'(\d{4})[-./]?(\d{2})[-./]?(\d{2})');

  static const List<String> _knownLocations = [
    '台北', '新北', '基隆', '桃園', '新竹', '苗栗', '台中', '彰化',
    '南投', '雲林', '嘉義', '台南', '高雄', '屏東', '宜蘭', '花蓮',
    '台東', '澎湖', '金門', '馬祖', '沖繩', '關西', '東京', '北投',
  ];

  /// Parses date string into comparable DateTime, falling back to title regex
  static DateTime? extractDate(String? dateStr, String title) {
    if (dateStr != null && dateStr.isNotEmpty) {
      final normalized = dateStr.replaceAll('.', '-').replaceAll('/', '-').trim();
      final parsed = DateTime.tryParse(normalized);
      if (parsed != null) return parsed;
      final m = _flexibleDateRegex.firstMatch(normalized);
      if (m != null) {
        final y = int.tryParse(m.group(1)!);
        final mo = int.tryParse(m.group(2)!);
        final d = int.tryParse(m.group(3)!);
        if (y != null && mo != null && d != null) {
          return DateTime(y, mo, d);
        }
      }
    }
    final m = _flexibleDateRegex.firstMatch(title);
    if (m != null) {
      final y = int.tryParse(m.group(1)!);
      final mo = int.tryParse(m.group(2)!);
      final d = int.tryParse(m.group(3)!);
      if (y != null && mo != null && d != null) {
        return DateTime(y, mo, d);
      }
    }
    return null;
  }

  /// Sort comparator ordering episodes strictly descending by date (newest broadcast first)
  static int compareDateDescending(CatalogEpisode a, CatalogEpisode b) {
    final dateA = extractDate(a.date, a.title);
    final dateB = extractDate(b.date, b.title);
    if (dateA != null && dateB != null) {
      final cmp = dateB.compareTo(dateA); // Newest first
      if (cmp != 0) return cmp;
    } else if (dateA != null) {
      return -1; // a has date, b doesn't -> a comes first
    } else if (dateB != null) {
      return 1;
    }
    return b.title.compareTo(a.title);
  }

  /// Extract known location tag from title
  static String extractLocation(String title) {
    for (final loc in _knownLocations) {
      if (title.contains(loc)) return loc;
    }
    return '台灣';
  }

  /// Categorize episode by title content
  static String categorizeTitle(String title) {
    if (title.contains('搶孤') || title.contains('逃殺') || title.contains('奪壘') || title.contains('障礙')) {
      return 'action';
    }
    if (title.contains('搗蛋') || title.contains('罩') || title.contains('兄弟') || title.contains('泥漿') || title.contains('笑')) {
      return 'comedy';
    }
    if (title.contains('十週年') || title.contains('海外') || title.contains('特輯') || title.contains('沖繩')) {
      return 'originals';
    }
    return 'trending';
  }

  /// Helper to detect showId from title, url, or path
  static String detectShowId(String text) {
    var s = text;
    try {
      s = Uri.decodeComponent(text);
    } catch (_) {}
    final lower = s.toLowerCase();
    if (s.contains('綜藝玩很大') || lower.contains('mr_player') || lower.contains('mr-player')) return 'mr_player';
    if (s.contains('飢餓遊戲') || lower.contains('hunger_games') || lower.contains('hunger-games')) return 'hunger_games';
    if (s.contains('全明星運動會') || lower.contains('all_stars') || lower.contains('all-stars')) return 'all_stars';
    if (s.contains('小明星大跟班') || lower.contains('super_ent') || lower.contains('super-ent')) return 'super_ent';
    if (s.contains('11點熱吵店') || lower.contains('hot_shop') || lower.contains('hot-shop')) return 'hot_shop';
    if (lower.contains('dbku') || s.contains('獨播庫') || lower.contains('dbokutv')) return 'dbku';
    if (lower.contains('kubb') || s.contains('酷播')) return 'kubb';
    if (lower.contains('xbtv') || lower.contains('xiaobao') || s.contains('小寶影院')) return 'xiaobao';
    if (lower.contains('nnvod') || lower.contains('nunuyy') || s.contains('努努影院')) return 'nunuyy';
    if (lower.contains('hrok_') || lower.contains('huarenok') || lower.contains('huavod') || s.contains('華人影院') || s.contains('华人影院')) return 'huarenok';
    if (lower.contains('kkys_') || lower.contains('kkys20') || lower.contains('kekys') || s.contains('可可影視') || s.contains('可可影视')) return 'kkys20';
    if (lower.contains('giri_') || lower.contains('girigiri') || s.contains('ギリギリ')) return 'girigiri';
    if (lower.contains('kzmi_') || lower.contains('kazumi') || lower.contains('bgm.tv')) return 'kazumi';
    if (lower.contains('xfan_') || lower.contains('xifanacg') || s.contains('稀飯') || s.contains('稀饭')) return 'xifanacg';
    return _matchTvChannel(s, lower)?.id ?? '';
  }

  /// Matches any TV show channel (not just the hard-coded ones above) by its
  /// Chinese name, or by its id in the `{id}_{yyyy-mm-dd}` download file-name
  /// form. Without this, downloads of the newer shows lost their show id
  /// whenever metadata had to be re-derived (e.g. when iOS moved the app
  /// container and files were re-scanned), so their show icon disappeared.
  static ShowChannel? _matchTvChannel(String s, String lower) {
    for (final c in ShowChannels.all) {
      if (c.name.isNotEmpty && s.contains(c.name)) return c;
    }
    for (final c in ShowChannels.all) {
      if (RegExp('(^|[/\\s])${RegExp.escape(c.id)}_\\d{4}-\\d{2}-\\d{2}').hasMatch(lower)) return c;
    }
    return null;
  }

  /// Helper to detect showName from title, url, or showId
  static String detectShowName(String text) {
    var s = text;
    try {
      s = Uri.decodeComponent(text);
    } catch (_) {}
    final lower = s.toLowerCase();
    if (s.contains('綜藝玩很大') || lower.contains('mr_player')) return '綜藝玩很大';
    if (s.contains('飢餓遊戲') || lower.contains('hunger_games')) return '飢餓遊戲';
    if (s.contains('全明星運動會') || lower.contains('all_stars')) return '全明星運動會';
    if (s.contains('小明星大跟班') || lower.contains('super_ent')) return '小明星大跟班';
    if (s.contains('11點熱吵店') || lower.contains('hot_shop')) return '11點熱吵店';
    if (lower.contains('dbku') || s.contains('獨播庫') || lower.contains('dbokutv')) return '獨播庫';
    if (lower.contains('kubb') || s.contains('酷播')) return '酷播';
    if (lower.contains('xbtv') || lower.contains('xiaobao') || s.contains('小寶影院')) return '小寶影院';
    if (lower.contains('nnvod') || lower.contains('nunuyy') || s.contains('努努影院')) return '努努影院';
    if (lower.contains('hrok_') || lower.contains('huarenok') || lower.contains('huavod') || s.contains('華人影院') || s.contains('华人影院')) return '華人影院';
    if (lower.contains('kkys_') || lower.contains('kkys20') || lower.contains('kekys') || s.contains('可可影視') || s.contains('可可影视')) return '可可影視';
    if (lower.contains('giri_') || lower.contains('girigiri') || s.contains('ギリギリ')) return 'GiriGiri愛';
    if (lower.contains('kzmi_') || lower.contains('kazumi') || lower.contains('bgm.tv')) return 'Kazumi';
    if (lower.contains('xfan_') || lower.contains('xifanacg') || s.contains('稀飯') || s.contains('稀饭')) return '稀飯動漫';
    return _matchTvChannel(s, lower)?.name ?? '';
  }

  /// Removes redundant [showName] (with optional brackets or separators)
  /// from an episode title when the show badge already displays it in list cards.
  static String stripShowNameFromTitle(String title, {String showName = ''}) {
    final trimmed = title.trim();
    final targetShow = showName.trim();
    if (trimmed.isEmpty || targetShow.isEmpty) return trimmed;

    final escaped = RegExp.escape(targetShow);
    final pattern = RegExp(
      '(?:[【《\\[「(]\\s*)?$escaped(?:\\s*[】》\\]」)])?(?:\\s*[-–—:：|｜/·]\\s*|\\s+)?',
    );

    final cleaned = trimmed
        .replaceAll(pattern, ' ')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .replaceFirst(RegExp(r'^[-–—:：|｜/·\s]+'), '')
        .replaceFirst(RegExp(r'[-–—:：|｜/·\s]+$'), '')
        .trim();

    return cleaned.isNotEmpty ? cleaned : trimmed;
  }

  /// Native Dart port of parseList from catalog-core
  static List<CatalogEpisode> parseList(
    String html, {
    String? showId,
    String? defaultShowName,
  }) {
    final document = html_parser.parse(html);
    // Support WordPress category pages (.entry-title a, article h2 a) as well as legacy/plugin lists (ul.lcp_catlist a)
    final anchors = document.querySelectorAll('.entry-title a, ul.lcp_catlist a, article h2 a');
    final out = <CatalogEpisode>[];
    final seenUrls = <String>{};

    for (var i = 0; i < anchors.length; i++) {
      final a = anchors[i];
      final title = (a.text).trim();
      final url = a.attributes['href']?.trim() ?? '';
      if (title.isEmpty || url.isEmpty) continue;
      if (!seenUrls.add(url)) continue; // avoid duplicates across multi-selectors

      final match = _dateRegex.firstMatch(title);
      final date = match != null ? match.group(0)! : '';
      final location = extractLocation(title);
      final category = categorizeTitle(title);

      final epShowId = (showId != null && showId.isNotEmpty)
          ? showId
          : detectShowId('$title $url');
      final epShowName = (defaultShowName != null && defaultShowName.isNotEmpty)
          ? defaultShowName
          : detectShowName('$title $url $epShowId');

      final baseUrl = url.endsWith('/') ? url : '$url/';
      final defaultParts = [
        CatalogPart(
          label: 'Part 1',
          url: url,
          title: '$title (Part 1)',
          duration: '35分',
        ),
        CatalogPart(
          label: 'Part 2',
          url: '${baseUrl}2/',
          title: '$title (Part 2)',
          duration: '35分',
        ),
        CatalogPart(
          label: 'Part 3',
          url: '${baseUrl}3/',
          title: '$title (Part 3)',
          duration: '35分',
        ),
      ];

      String overview;
      if (title.contains('飢餓遊戲')) {
        overview = '飢餓遊戲全員挑戰飢餓指數與高難度關卡！充飢美食與殘酷淘汰賽全面引爆！';
      } else if (title.contains('全明星運動會')) {
        overview = '紅藍兩隊頂尖對決！挑戰各項體育極限，爭奪榮譽總冠軍！';
      } else if (title.contains('小明星大跟班')) {
        overview = '憲哥與Sandy父女聯手主持！麻辣話題與演藝圈八卦獨家大揭密！';
      } else if (title.contains('11點熱吵店')) {
        overview = '沈玉琳與Melody瘋狂開講！熱門辛辣話題、生活爆笑日常大解密！';
      } else if (epShowId == 'mr_player') {
        overview = '玩很大全員前進$location展開精采冒險！黃隊與黑隊宿命對決，爆笑遊戲與緊張刺激的命運金球爭奪戰！';
      } else {
        overview = '$epShowName精彩節目，歡迎收看！';
      }

      out.add(CatalogEpisode(
        id: url,
        title: title,
        date: date,
        url: url,
        showId: epShowId,
        showName: epShowName,
        overview: overview,
        match: 99 - (i % 10),
        rating: '13+',
        duration: '1小時 45分',
        category: category,
        tags: [location, epShowName.isNotEmpty ? epShowName : (defaultShowName ?? '台灣綜藝'), '熱門推薦'],
        top10: i < 5 ? (i + 1) : null,
        parts: defaultParts,
      ));
    }
    return out;
  }

  /// Native Dart port of parseParts from catalog-core
  static List<CatalogPart> parseParts(String html, String baseUrl) {
    final document = html_parser.parse(html);
    final items = document.querySelectorAll('ul.contentlist li');
    final out = <CatalogPart>[];

    for (final li in items) {
      final a = li.querySelector('a');
      if (a != null) {
        final label = a.text.trim();
        final rawHref = a.attributes['href']?.trim() ?? '';
        final url = rawHref.isNotEmpty ? _resolveUrl(rawHref, baseUrl) : baseUrl;
        out.add(CatalogPart(label: label, url: url, title: label));
      } else {
        final label = li.text.trim();
        if (label.isNotEmpty) {
          out.add(CatalogPart(label: label, url: baseUrl, title: label));
        }
      }
    }
    return out;
  }

  /// Native Dart port of parseStreamUrl from catalog-core with self-healing entity decoding
  static String? parseStreamUrl(String html) {
    final document = html_parser.parse(html);
    final source = document.querySelector('#playerdiv video source') ??
        document.querySelector('video source');
    if (source != null) {
      final src = source.attributes['src']?.trim() ?? '';
      if (src.isNotEmpty) {
        return src.replaceAll('&amp;', '&');
      }
    }
    final video = document.querySelector('#playerdiv video[src]') ??
        document.querySelector('video[src]');
    final videoSrc = video?.attributes['src']?.trim() ?? '';
    if (videoSrc.isNotEmpty) return videoSrc;
    final regexMatch = RegExp(r"""<source[^>]+src=['"]([^'"]+)['"]""", caseSensitive: false)
        .firstMatch(html);
    final rawSrc = regexMatch?.group(1);
    if (rawSrc != null && rawSrc.isNotEmpty) {
      return rawSrc.replaceAll('&amp;', '&');
    }
    return DubokuService.parsePlayStreamUrl(html);
  }

  static Future<String?> resolveStreamFromHtml(
    String html,
    String pageUrl, {
    http.Client? client,
  }) async {
    final embedded = parseStreamUrl(html);
    if (embedded != null) return embedded;
    final page = Uri.parse(pageUrl);
    if (page.host != 'srgoideas.com' && page.host != 'www.srgoideas.com') {
      return null;
    }
    final player = html_parser.parse(html).querySelector('.dynamic-stream-player');
    final postId = int.tryParse(player?.attributes['data-post-id'] ?? '');
    final part = int.tryParse(player?.attributes['data-part'] ?? '');
    if (postId == null || part == null) return null;

    final get = client?.get ?? http.get;

    final response = await get(
      page.resolve('/wp-json/stream/v1/player/$postId/$part'),
      headers: {'Accept': 'application/json', 'Referer': pageUrl},
    ).timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body);
    final markup = data is Map ? data['html'] : null;
    if (markup is! String) return null;
    final backupLiteral = RegExp(
      r'\bconst\s+backupUrl\s*=\s*("(?:[^"\\]|\\.)*")',
    ).firstMatch(markup)?.group(1);
    if (backupLiteral != null) {
      try {
        final backup = jsonDecode(backupLiteral) as String;
        if (backup.startsWith('https://') || backup.startsWith('http://')) {
          return backup.replaceAll('&amp;', '&');
        }
      } on FormatException {
        // Fall back to the regular video element.
      }
    }
    return parseStreamUrl(markup);
  }

  static final RegExp _dailymotionId = RegExp(
    r'''dailymotion\.com/(?:embed/video/|video/|player/[^"'\s<>]*?[?&](?:amp;)?video=)([A-Za-z0-9]+)''',
  );
  static final RegExp _youtubeId = RegExp(
    r'(?:youtube(?:-nocookie)?\.com/(?:embed/|watch\?v=)|youtu\.be/)([A-Za-z0-9_-]{11})',
  );

  /// Finds a third-party player (Dailymotion or YouTube) embedded in the
  /// page's player area. srgoideas uses these for shows such as 全民星攻略,
  /// which video_player cannot play, so the player offers to open them.
  static CatalogEmbed? parseEmbed(String html) {
    final playerDiv = html_parser.parse(html).querySelector('#playerdiv');
    final scope = playerDiv?.outerHtml ?? html;
    final dm = _dailymotionId.firstMatch(scope);
    if (dm != null) return CatalogEmbed(CatalogEmbed.dailymotion, dm.group(1)!);
    final yt = _youtubeId.firstMatch(scope);
    if (yt != null) return CatalogEmbed(CatalogEmbed.youtube, yt.group(1)!);
    return null;
  }

  static String _resolveUrl(String href, String base) {
    if (href.startsWith('http://') || href.startsWith('https://')) {
      return href;
    }
    final uri = Uri.parse(base);
    return uri.resolve(href).toString();
  }
}

/// A third-party video player embedded in a catalog page.
class CatalogEmbed {
  static const String dailymotion = 'dailymotion';
  static const String youtube = 'youtube';

  final String provider;
  final String videoId;

  const CatalogEmbed(this.provider, this.videoId);

  String get providerName => provider == youtube ? 'YouTube' : 'Dailymotion';

  String get watchUrl => provider == youtube
      ? 'https://www.youtube.com/watch?v=$videoId'
      : 'https://www.dailymotion.com/video/$videoId';
}
