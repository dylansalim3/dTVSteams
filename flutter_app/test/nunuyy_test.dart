import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/nunuyy/nunuyy_models.dart';
import 'package:dtvsteams/nunuyy/nunuyy_service.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/services/update_manager.dart';
import 'package:dtvsteams/ui/about_update_dialog.dart';
import 'package:dtvsteams/ui/media_library_row.dart';
import 'package:dtvsteams/ui/nunuyy_screen.dart';

const String _sampleHomeHtml = '''
<!DOCTYPE html><html><body>
<div class="lists lists-thumb-top">
  <header>
    <h3>正在上映</h3>
    <dl><dt>电影</dt><dt>电视剧</dt></dl>
  </header>
  <div class="lists-content">
    <ul>
      <li>
        <a href="/vod/202620131.html" class="thumbnail"><img src="/pic2/202620131.jpg" class="thumb" alt="不夜港"></a>
        <h2><a href="/vod/202620131.html">不夜港</a></h2>
        <div class="note"><span>第14集</span></div>
        <footer><span class="rate">6.2</span></footer>
      </li>
    </ul>
  </div>
  <div class="lists-content">
    <ul>
      <li>
        <a href="/vod/202613232.html" class="thumbnail"><img data-src="/pic2/202613232.jpg" class="thumb lazy" alt="纯真年代"></a>
        <h2><a href="/vod/202613232.html">纯真年代</a></h2>
        <div class="note"><span>第20集</span></div>
      </li>
    </ul>
  </div>
</div>
<div class="lists lists-rank">
  <header><h3>排行榜</h3></header>
  <ul><li><h2><a href="/vod/999.html">Skip</a></h2></li></ul>
</div>
</body></html>
''';

const String _sampleCategoryHtml = '''
<!DOCTYPE html><html><body>
<div class="lists-content filter">
  <dl><dt>分类:</dt><dd><a href="/type-tv/">全部</a><a href="/type-tv/?genre=ju-qing">剧情</a></dd></dl>
  <dl><dt>地区:</dt><dd><a href="/type-tv/">全部</a><a href="/type-tv/?country=cn">大陆</a></dd></dl>
  <dl><dt>年代:</dt><dd><a href="/type-tv/">全部</a><a href="/type-tv/?year=2026">2026</a></dd></dl>
</div>
<div class="lists-content">
  <ul>
    <li>
      <a href="/vod/202620131.html" class="thumbnail">
        <img data-src="/pic2/202620131.jpg" class="thumb lazy" alt="不夜港">
        <div class="countrie"><span class="orange">2026</span><span class="orange">大陆</span></div>
      </a>
      <h2><a href="/vod/202620131.html">不夜港</a></h2>
      <div class="note"><span>第14集</span></div>
      <footer><span class="rate">6.2</span></footer>
    </li>
  </ul>
</div>
</body></html>
''';

const String _sampleDetailHtml = '''
<!DOCTYPE html><html><body>
<h1 class="product-title">不夜港 <span>(2026)</span></h1>
<img src="/pic/202620131.jpg" class="thumb detail-img" />
<span class="rate">6.2</span>
<div class="product-excerpt">导演：<span><a href="javascript:;">张敖</a></span></div>
<div class="product-excerpt">主演：<span><a href="javascript:;">阳兵卓</a> <a href="javascript:;">田轩宁</a></span></div>
<div class="product-excerpt">类型：<span><a href="javascript:;">动作</a> <a href="javascript:;">爱情</a></span></div>
<div class="product-excerpt">制片国家/地区：<span><a href="javascript:;">大陆</a></span></div>
<div class="product-excerpt">剧情简介：<span>繁城故事。</span></div>
<ul id="eps-ul">
  <li class="play-btn" ep_slug="other"><a href="javascript:;">其他版本</a></li>
  <li class="play-btn" ep_slug="ep1"><a href="javascript:;">第01集</a></li>
  <li class="play-btn" ep_slug="ep2"><a href="javascript:;">第02集</a></li>
</ul>
</body></html>
''';

void main() {
  group('NunuyyService unit tests', () {
    test('extractVodId handles prefixed IDs, vod URLs, and play slugs', () {
      expect(NunuyyService.extractVodId('nnvod_202620131'), '202620131');
      expect(NunuyyService.extractVodId('https://www.nunuyy5.com/vod/202620131.html'), '202620131');
      expect(NunuyyService.extractVodId('202620131-ep1'), '202620131');
    });

    test('categoryUrl and searchUrl encode query params properly', () {
      expect(NunuyyService.categoryUrl('tv'), 'https://www.nunuyy5.com/type-tv/');
      final filtered = NunuyyService.categoryUrl(
        'movie',
        page: 2,
        filter: const NunuyyFilterState(genre: 'ju-qing', country: 'hk', year: '2026', sortBy: 'click'),
      );
      expect(filtered, contains('/type-movie/?'));
      expect(filtered, contains('genre=ju-qing'));
      expect(filtered, contains('country=hk'));
      expect(filtered, contains('year=2026'));
      expect(filtered, contains('ob=click'));
      expect(filtered, contains('page=2'));

      expect(
        NunuyyService.searchUrl('不夜港', page: 2),
        contains('/vodsearch?q=%E4%B8%8D%E5%A4%9C%E6%B8%AF&page=2'),
      );
    });

    test('parses home sections skipping rank blocks and handling lazy data-src', () {
      final sections = NunuyyService.parseHomeHtml(_sampleHomeHtml);
      expect(sections.length, 2);
      expect(sections[0].title, '正在熱映 · 電影');
      expect(sections[0].typeSlug, 'movie');
      expect(sections[1].title, '正在熱映 · 電視劇');
      expect(sections[1].items.first.posterUrl, 'https://www.nunuyy5.com/pic2/202613232.jpg');
    });

    test('parses category items and dynamic filters (genre, country, year)', () {
      final res = NunuyyService.parseCategoryHtml(_sampleCategoryHtml, currentPage: 1);
      expect(res.items.length, 1);
      expect(res.items.first.title, '不夜港');
      expect(res.items.first.remarks, '2026 · 大陆');
      expect(res.filterGroups.map((g) => g.key), ['genre', 'country', 'year']);

      const mixedYearHtml = '''
        <div class="lists-content">
          <ul>
            <li><a href="/vod/203073913.html"><div class="countrie"><span>2030</span></div></a><h2><a>执行外传</a></h2></li>
            <li><a href="/vod/200713126.html"><div class="countrie"><span>2007</span></div></a><h2><a>大明王朝</a></h2></li>
            <li><a href="/vod/202620546.html"><div class="countrie"><span>2026</span></div></a><h2><a>太平年</a></h2></li>
            <li><a href="/vod/202627840.html"><div class="countrie"><span>2026</span></div></a><h2><a>生命树</a></h2></li>
            <li><a href="/vod/201957352.html"><div class="countrie"><span>2019</span></div></a><h2><a>摩登家庭</a></h2></li>
          </ul>
        </div>
      ''';
      final sorted = NunuyyService.parseCategoryHtml(mixedYearHtml, currentPage: 1);
      expect(sorted.items.map((e) => e.id).toList(), ['202620546', '202627840', '201957352', '200713126', '203073913']);
    });

    test('parses detail excluding ep_slug=other and decodes play JSON', () {
      final detail = NunuyyService.parseDetailHtml(_sampleDetailHtml, '202620131');
      expect(detail.title, '不夜港');
      expect(detail.year, '2026');
      expect(detail.director, '张敖');
      expect(detail.actors, '阳兵卓, 田轩宁');
      expect(detail.sourceGroups.length, 1);
      expect(detail.sourceGroups.first.episodes.length, 2);
      expect(detail.sourceGroups.first.episodes.first.playPath, '202620131-ep1');

      const playJson =
          '{"video_plays":[{"play_data":"https://pptv.qqqrst.com/bad/index.m3u8","src_site":"sdzy2"},{"play_data":"https%3A%2F%2Fv.fengbao14.com%2Fvideo%2Findex.m3u8","src_site":"bfzy"}]}';
      expect(NunuyyService.parsePlayJson(playJson), 'https://v.fengbao14.com/video/index.m3u8');
    });

    test('Parser, ShowChannels, DefaultHomePage & MediaSourceKind map nunuyy correctly', () {
      expect(CatalogParser.detectShowId('nnvod_202620131'), 'nunuyy');
      expect(CatalogParser.detectShowName('nnvod_202620131'), '努努影院');
      expect(ShowChannels.getEmoji('nunuyy'), '🎞️');
      expect(ShowChannels.getShowName('nunuyy'), '努努影院');
      expect(DefaultHomePage.fromKey('nunuyy'), DefaultHomePage.nunuyy);
      expect(detectMediaSource(episodeId: 'nnvod_202620131'), MediaSourceKind.nunuyy);
    });
  });

  group('NunuyyScreen widget tests', () {
    late Directory tempDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      tempDir = await Directory.systemTemp.createTemp('dtv_nunuyy_test_');
      DownloadManager().setDirectoryForTesting(tempDir.path);
    });

    tearDownAll(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    setUp(() {
      FavoritesManager().clearForTesting();
      PlaybackHistoryManager().clearForTesting();
      DownloadManager().clearForTesting();
      DownloadManager().setDirectoryForTesting(tempDir.path);
      SettingsManager().setDefaultHomePage(DefaultHomePage.tvShows);
      NunuyyScreen.clearRecentSearchesForTesting();
    });

    http.Response htmlResp(String body) => http.Response(
          body,
          200,
          headers: const {'content-type': 'text/html; charset=utf-8'},
        );

    testWidgets('browses home -> category -> detail -> favorite -> scoped library -> search & switcher',
        (WidgetTester tester) async {
      final client = MockClient((req) async {
        final u = req.url.toString();
        if (u == 'https://www.nunuyy5.com/') return htmlResp(_sampleHomeHtml);
        if (u.contains('/type-tv/')) return htmlResp(_sampleCategoryHtml);
        if (u.contains('/vodsearch')) return htmlResp(_sampleCategoryHtml);
        if (u.contains('/vod/202620131.html')) return htmlResp(_sampleDetailHtml);
        return http.Response('Not found', 404);
      });

      final service = NunuyyService(client: client);
      await tester.pumpWidget(MaterialApp(home: NunuyyScreen(service: service)));
      await tester.pumpAndSettle();

      expect(find.text('正在熱映 · 電影'), findsOneWidget);
      expect(find.text('不夜港'), findsOneWidget);

      await tester.tap(find.text('電視劇'));
      await tester.pumpAndSettle();
      expect(find.text('不夜港'), findsOneWidget);

      await tester.tap(find.text('不夜港').first);
      await tester.pumpAndSettle();
      expect(find.text('第01集'), findsOneWidget);
      expect(find.text('其他版本'), findsNothing);

      await tester.tap(find.byIcon(Icons.favorite_border_rounded));
      await tester.pumpAndSettle();
      expect(FavoritesManager().isFavorite('nnvod_202620131'), isTrue);

      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nunuyy_search_nav_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('nunuyy_search_input')), '不夜港');
      await tester.tap(find.widgetWithText(ElevatedButton, '搜尋'));
      await tester.pumpAndSettle();
      expect(find.text('「不夜港」搜尋結果'), findsOneWidget);

      await tester.tap(find.text('努努影院').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nunuyy_entry_button')), findsOneWidget);
    });

    testWidgets('AboutUpdateDialog exposes nunuyy in DefaultHomePage selector',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => AboutUpdateDialog.show(ctx, UpdateManager()),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final tile = find.byKey(const ValueKey('default_home_nunuyy'));
      expect(tile, findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(SettingsManager().defaultHomePage, DefaultHomePage.nunuyy);
    });

    test('DownloadManager resolves nnvod_ API, unwraps master HLS playlist, sends nunuyy Referer, and writes .ts',
        () async {
      final seenHeaders = <String, Map<String, String>>{};
      final client = MockClient((req) async {
        final u = req.url.toString();
        seenHeaders[u] = req.headers;
        if (u == 'https://www.nunuyy5.com/nnvod/202620131-ep1') {
          return http.Response(
            '{"video_plays":[{"play_data":"https%3A%2F%2Fcdn.nunuyy.test%2Fvod%2Findex.m3u8","src_site":"bfzy"}]}',
            200,
          );
        }
        if (u == 'https://cdn.nunuyy.test/vod/index.m3u8') {
          return http.Response(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\n720p/mixed.m3u8\n',
            200,
          );
        }
        if (u == 'https://cdn.nunuyy.test/vod/720p/mixed.m3u8') {
          return http.Response(
            '#EXTM3U\n#EXTINF:4.0,\nseg0.ts\n',
            200,
          );
        }
        if (u == 'https://cdn.nunuyy.test/vod/720p/seg0.ts') {
          return http.Response.bytes(List<int>.filled(4096, 0x47), 200);
        }
        return http.Response('not found', 404);
      });

      final ep = CatalogEpisode(
        id: 'nnvod_202620131',
        title: '不夜港',
        date: '2026',
        url: 'https://www.nunuyy5.com/vod/202620131.html',
        showId: 'nunuyy',
        showName: '努努影院',
        parts: [
          CatalogPart(
            label: '第01集',
            url: 'https://www.nunuyy5.com/nnvod/202620131-ep1',
            title: '不夜港 - 第01集',
          ),
        ],
      );

      final ok = await DownloadManager().startDownload(ep, ep.parts.first, client: client);
      expect(ok, isTrue);
      final item = DownloadManager().getItem('nnvod_202620131', '第01集', showId: 'nunuyy', title: '不夜港');
      expect(item, isNotNull);
      expect(item!.status, DownloadStatus.completed);
      expect(item.localFilePath.endsWith('.ts'), isTrue);
      expect(File(item.localFilePath).lengthSync(), 4096);
      expect(seenHeaders['https://cdn.nunuyy.test/vod/720p/seg0.ts']?['Referer'], 'https://www.nunuyy5.com/');
    });
  });
}
