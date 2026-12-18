import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/services/update_manager.dart';
import 'package:dtvsteams/ui/about_update_dialog.dart';
import 'package:dtvsteams/ui/xiaobao_screen.dart';
import 'package:dtvsteams/xiaobao/xiaobao_models.dart';
import 'package:dtvsteams/xiaobao/xiaobao_service.dart';

const String _sampleHomeHtml = '''
<!DOCTYPE html><html><body>
<div class="myui-panel">
  <div class="myui-panel__head">
    <h3 class="title">本月热门电视剧</h3>
    <a class="more" href="/index.php/vod/show/id/2/by/hits.html">更多</a>
  </div>
  <ul class="myui-vodlist">
    <li>
      <div class="myui-vodlist__box">
        <a class="myui-vodlist__thumb" href="/index.php/vod/detail/id/35269584.html" title="玫瑰战争(粤)" data-original="/upload/vod/rose.webp">
          <span class="pic-tag"><span class="tag">8.5</span></span>
          <span class="pic-text">已完结</span>
        </a>
        <div class="myui-vodlist__detail">
          <h4 class="title"><a href="/index.php/vod/detail/id/35269584.html" title="玫瑰战争(粤)">玫瑰战争(粤)</a></h4>
          <p class="text">主演：杨茜尧,陈豪</p>
        </div>
      </div>
    </li>
  </ul>
</div>
</body></html>
''';

const String _sampleUpdatesHtml = '''
<!DOCTYPE html><html><body>
<div class="myui-panel">
  <div class="myui-panel_hd">
    <h3 class="title">电视剧最近更新</h3>
    <a class="more" href="/index.php/vod/show/id/2.html">更多</a>
  </div>
  <div class="myui-panel_bd">
    <ul class="myui-vodlist__media">
      <li>
        <a class="myui-vodlist__thumb" href="/index.php/vod/detail/id/35269584.html" title="玫瑰战争(粤)" data-original="/upload/vod/rose.webp"></a>
        <div class="detail">
          <h4 class="title"><a href="/index.php/vod/detail/id/35269584.html">玫瑰战争(粤)</a></h4>
          <p>主演：杨茜尧,陈豪</p>
          <p>类型：香港剧 地区：中国香港</p>
        </div>
      </li>
    </ul>
  </div>
</div>
</body></html>
''';

const String _sampleCategoryHtml = '''
<!DOCTYPE html><html><body>
<ul class="myui-screen__list">
  <li><a class="btn text-muted">类型</a></li>
  <li><a class="btn" href="/index.php/vod/show/id/2.html">全部</a></li>
  <li><a class="btn" href="/index.php/vod/show/id/202.html">香港剧</a></li>
</ul>
<ul class="myui-screen__list">
  <li><a class="btn text-muted">地区</a></li>
  <li><a class="btn" href="/index.php/vod/show/id/202.html">全部</a></li>
  <li><a class="btn" href="/index.php/vod/show/id/202/area/%E4%B8%AD%E5%9B%BD%E9%A6%99%E6%B8%AF.html">中国香港</a></li>
</ul>
<ul class="myui-screen__list">
  <li><a class="btn text-muted">年份</a></li>
  <li><a class="btn" href="/index.php/vod/show/id/202.html">全部</a></li>
  <li><a class="btn" href="/index.php/vod/show/id/202/year/2026.html">2026</a></li>
</ul>
<ul class="myui-vodlist">
  <li>
    <div class="myui-vodlist__box">
      <a class="myui-vodlist__thumb" href="/index.php/vod/detail/id/35269584.html" title="玫瑰战争(粤)" data-original="/upload/vod/rose.webp">
        <span class="pic-tag"><span class="tag">8.5</span></span>
        <span class="pic-text">已完结</span>
      </a>
      <div class="myui-vodlist__detail">
        <h4 class="title"><a href="/index.php/vod/detail/id/35269584.html" title="玫瑰战争(粤)">玫瑰战争(粤)</a></h4>
      </div>
    </div>
  </li>
</ul>
<ul class="myui-page">
  <li class="visible-xs"><a class="btn">1/4</a></li>
</ul>
</body></html>
''';

const String _sampleSearchHtml = '''
<!DOCTYPE html><html><body>
<ul class="myui-vodlist__media" id="searchList">
  <li>
    <a class="myui-vodlist__thumb" href="/index.php/vod/detail/id/35269584.html" title="玫瑰战争(粤)" data-original="/upload/vod/rose.webp">
      <span class="pic-text">已完结</span>
    </a>
    <div class="detail">
      <h4 class="title"><a href="/index.php/vod/detail/id/35269584.html">玫瑰战争(粤)</a></h4>
      <p>导演：钟澍佳</p>
      <p>主演：杨茜尧,陈豪</p>
      <p>分类：香港剧 地区：中国香港 年份：2026</p>
      <p>简介：影后关子盈悬案追查。</p>
    </div>
  </li>
</ul>
</body></html>
''';

const String _sampleDetailHtml = '''
<!DOCTYPE html><html><body>
<div class="myui-content__thumb">
  <a class="myui-vodlist__thumb" href="/index.php/vod/play/id/35269584/sid/1/nid/1.html">
    <img src="/template/mytheme/statics/images/loading.gif" data-original="/upload/vod/rose.webp" />
  </a>
</div>
<div class="myui-content__detail">
  <h1 class="title">玫瑰战争(粤)</h1>
  <span class="branch">8.5</span>
  <p class="data">分类：香港剧 地区：中国香港 / 中国大陆 年份：2026</p>
  <p class="data">更新：已完结/2026-11-27</p>
  <p class="data">主演：杨茜尧 陈豪</p>
  <p class="data">导演：钟澍佳</p>
</div>
<div id="desc"><div class="data">一宗骇人的碎尸案。</div></div>
<div class="myui-panel">
  <div class="myui-panel__head"><h3 class="title">高清-Ⓓ</h3></div>
  <div class="myui-panel_bd">
    <ul class="myui-content__list">
      <li><a href="/index.php/vod/play/id/35269584/sid/1/nid/1.html">第01集</a></li>
      <li><a href="/index.php/vod/play/id/35269584/sid/1/nid/2.html">第02集</a></li>
    </ul>
  </div>
</div>
<div class="myui-panel">
  <div class="myui-panel__head"><h3 class="title">高清-Ⓘ</h3></div>
  <div class="myui-panel_bd">
    <ul class="myui-content__list">
      <li><a href="/index.php/vod/play/id/35269584/sid/3/nid/1.html">第01集</a></li>
    </ul>
  </div>
</div>
<div class="myui-panel">
  <div class="myui-panel__head"><h3 class="title">猜你喜欢</h3></div>
  <div class="tab-content myui-panel_bd">
    <ul id="type" class="myui-vodlist__bd tab-pane fade in active clearfix">
      <li>
        <a class="myui-vodlist__thumb" href="/index.php/vod/detail/id/35185330.html" title="璀璨之城" data-original="/upload/vod/city.webp"></a>
        <h4 class="title"><a href="/index.php/vod/detail/id/35185330.html">璀璨之城</a></h4>
      </li>
    </ul>
  </div>
</div>
</body></html>
''';

void main() {
  group('XiaobaoService unit tests', () {
    test('builds expected URLs and extracts IDs cleanly', () {
      expect(XiaobaoService.extractVodId('xbtv_35269584'), '35269584');
      expect(
        XiaobaoService.extractVodId('https://www.xiaobaotv.tv/movie/detail/35269584.html'),
        '35269584',
      );
      expect(
        XiaobaoService.extractVodId('/movie/play/35269584-1-2.html'),
        '35269584',
      );
      expect(
        XiaobaoService.categoryUrl(202),
        'https://ibaotv.com/index.php/vod/show/id/34.html',
      );
      expect(
        XiaobaoService.categoryUrl(
          202,
          page: 3,
          filter: const XiaobaoFilterState(
            sortBy: 1,
            area: '中国香港',
            year: '2026',
          ),
        ),
        'https://ibaotv.com/index.php/vod/show/id/34/area/%E4%B8%AD%E5%9B%BD%E9%A6%99%E6%B8%AF/year/2026/by/hits/page/3.html',
      );
      expect(
        XiaobaoService.searchUrl('玫瑰战争', page: 1),
        'https://ibaotv.com/index.php/vod/search.html?wd=%E7%8E%AB%E7%91%B0%E6%88%98%E4%BA%89',
      );
      expect(
        XiaobaoService.searchUrl('玫瑰战争', page: 2),
        'https://ibaotv.com/index.php/vod/search/page/2/wd/%E7%8E%AB%E7%91%B0%E6%88%98%E4%BA%89.html',
      );
    });

    test('parses home, recent updates, category filters, detail playlists, and play URLs', () {
      final home = XiaobaoService.parseHomeHtml(_sampleHomeHtml);
      expect(home.length, 1);
      expect(home.first.title, '本月热门电视剧');
      expect(home.first.typeId, 2);
      expect(home.first.items.first.id, 'ibao_35269584');
      expect(
        home.first.items.first.posterUrl,
        'https://ibaotv.com/upload/vod/rose.webp',
      );

      final updates = XiaobaoService.parseRecentUpdatesHtml(_sampleUpdatesHtml);
      expect(updates.length, 1);
      expect(updates.first.title, '电视剧最近更新');
      expect(updates.first.items.first.region, '中国香港');

      final cat = XiaobaoService.parseCategoryHtml(_sampleCategoryHtml, currentPage: 1);
      expect(cat.items.length, 1);
      expect(cat.currentPage, 1);
      expect(cat.totalPages, 4);
      expect(cat.filterGroups.map((g) => g.key), ['type', 'area', 'year']);
      expect(cat.filterGroups[1].options.last.value, '中国香港');

      final search = XiaobaoService.parseSearchHtml(_sampleSearchHtml);
      expect(search.items.length, 1);
      expect(search.items.first.director, '钟澍佳');

      final detail = XiaobaoService.parseDetailHtml(_sampleDetailHtml, 'ibao_35269584');
      expect(detail.title, '玫瑰战争(粤)');
      expect(detail.score, '8.5');
      expect(detail.sourceGroups.length, 2);
      expect(detail.sourceGroups[0].name, '高清-Ⓓ');
      expect(detail.sourceGroups[0].episodes.length, 2);
      expect(detail.sourceGroups[1].name, '高清-Ⓘ');
      expect(detail.relatedItems.length, 1);
      expect(detail.relatedItems.first.id, 'ibao_35185330');

      const playHtmlEnc0 = '''
      <script>var player_aaaa={"flag":"play","encrypt":0,"url":"https:\\/\\/svip.dyttplay1.com\\/2026\\/index.m3u8"};</script>
      ''';
      expect(
        XiaobaoService.parsePlayStreamUrl(playHtmlEnc0),
        'https://svip.dyttplay1.com/2026/index.m3u8',
      );

      const playHtmlEnc2 = '''
      <script>var player_aaaa={"flag":"play","encrypt":2,"url":"aHR0cHMlM0ElMkYlMkZjZG4udGVzdCUyRjIubTN1OA=="};</script>
      ''';
      expect(
        XiaobaoService.parsePlayStreamUrl(playHtmlEnc2),
        'https://cdn.test/2.m3u8',
      );
    });

    test('integrates with CatalogParser, ShowChannels, and DefaultHomePage', () {
      expect(CatalogParser.detectShowId('xbtv_35269584'), 'xiaobao');
      expect(CatalogParser.detectShowName('xbtv_35269584'), '小寶影院');
      expect(ShowChannels.getEmoji('xiaobao'), '🍿');
      expect(ShowChannels.getShowName('xiaobao'), '小寶影院');
      expect(DefaultHomePage.fromKey('xiaobao'), DefaultHomePage.xiaobao);
    });
  });

  group('XiaobaoScreen widget tests', () {
    late Directory tempDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      tempDir = await Directory.systemTemp.createTemp('dtv_xiaobao_test_');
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
      XiaobaoScreen.clearRecentSearchesForTesting();
    });

    http.Response htmlResp(String body) => http.Response(
          body,
          200,
          headers: const {'content-type': 'text/html; charset=utf-8'},
        );

    testWidgets('navigates home -> 港劇 -> detail -> batch download -> scoped library -> search & switcher',
        (WidgetTester tester) async {
      final client = MockClient((req) async {
        final u = req.url.toString();
        if (u == 'https://ibaotv.com/') return htmlResp(_sampleHomeHtml);
        if (u.contains('/label/new.html')) return htmlResp(_sampleUpdatesHtml);
        if (u.contains('/index.php/vod/show/id/')) return htmlResp(_sampleCategoryHtml);
        if (u.contains('/search')) return htmlResp(_sampleSearchHtml);
        if (u.contains('/index.php/vod/detail/id/')) return htmlResp(_sampleDetailHtml);
        return http.Response('not found', 404);
      });

      final service = XiaobaoService(client: client);
      await tester.pumpWidget(MaterialApp(home: XiaobaoScreen(service: service)));
      await tester.pumpAndSettle();

      // Home section & unified left navbar
      expect(find.text('dTV'), findsOneWidget);
      expect(find.text('小寶影院'), findsOneWidget);
      expect(find.text('本月热门电视剧'), findsOneWidget);

      // Switch to 港劇 tab
      await tester.tap(find.widgetWithText(FilterChip, '港劇'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 4'), findsOneWidget);
      expect(find.text('玫瑰战争(粤)'), findsOneWidget);

      // Open Detail screen
      await tester.tap(find.text('玫瑰战争(粤)'));
      await tester.pumpAndSettle();
      expect(find.text('劇情簡介'), findsOneWidget);
      expect(find.text('高清-Ⓓ'), findsOneWidget);
      expect(find.text('高清-Ⓘ'), findsOneWidget);
      expect(find.text('第01集'), findsOneWidget);

      // Open Batch Download sheet & verify quick-select chips
      await tester.tap(find.byKey(const Key('xiaobao_batch_download_btn')));
      await tester.pumpAndSettle();
      expect(find.text('選擇下載集數'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Favorite & verify scoped DownloadsScreen
      await tester.tap(find.byTooltip('加入收藏'));
      await tester.pumpAndSettle();
      expect(FavoritesManager().isFavorite('xbtv_ibao_35269584'), isTrue);

      await tester.tap(find.byTooltip('小寶影院下載庫'));
      await tester.pumpAndSettle();
      expect(find.text('下載資料夾 (Downloads)'), findsOneWidget);

      await tester.tap(find.text('收藏 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('我的收藏 (Favorites)'), findsOneWidget);
      expect(find.text('玫瑰战争(粤)'), findsOneWidget);

      // Pop back to XiaobaoScreen and test Search + Channel Switcher
      Navigator.of(tester.element(find.text('我的收藏 (Favorites)'))).pop();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('劇情簡介'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('xiaobao_search_nav_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '玫瑰战争');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('玫瑰战争(粤)'), findsOneWidget);

      await tester.tap(find.text('小寶影院'));
      await tester.pumpAndSettle();
      expect(find.text('切換節目頻道 (Channels)'), findsOneWidget);
      expect(find.byKey(const Key('xiaobao_entry_button')), findsOneWidget);
    });

    testWidgets('AboutUpdateDialog exposes xiaobao in 4-way DefaultHomePage selector',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => AboutUpdateDialog.show(ctx, UpdateManager()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final xiaobaoTile = find.byKey(const ValueKey('default_home_xiaobao'));
      expect(xiaobaoTile, findsOneWidget);
      await tester.ensureVisible(xiaobaoTile);
      await tester.tap(xiaobaoTile);
      await tester.pumpAndSettle();
      expect(SettingsManager().defaultHomePage, DefaultHomePage.xiaobao);
    });
  });
}
