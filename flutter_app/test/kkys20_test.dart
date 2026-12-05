import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/kkys20/kkys20_models.dart';
import 'package:dtvsteams/kkys20/kkys20_service.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/ui/kkys20_screen.dart';
import 'package:dtvsteams/ui/media_library_row.dart';

const String _sampleHomeHtml = '''
<!DOCTYPE html><html><body>
<div class="section-box">
  <div class="section-header">
    <h2 class="section-header-title">正在熱映</h2>
  </div>
  <div class="section-body">
    <a class="v-item" href="/detail/202620131.html">
      <div class="v-item-cover"><img data-original="/pic/202620131.jpg" alt="不夜港"></div>
      <div class="v-item-top-left"><span>6.2</span></div>
      <div class="v-item-bottom"><span>第14集</span></div>
      <div class="v-item-title">不夜港</div>
    </a>
    <a class="v-item" href="/detail/202613232.html">
      <div class="v-item-cover"><img data-original="/pic/202613232.jpg" alt="純真年代"></div>
      <div class="v-item-bottom"><span>第20集</span></div>
      <div class="v-item-title">純真年代</div>
    </a>
  </div>
</div>
<div class="section-box">
  <div class="section-header"><h2 class="section-header-title">熱門連續劇</h2></div>
  <div class="section-body">
    <a class="v-item" href="/detail/202600001.html">
      <div class="v-item-cover"><img data-original="/pic/202600001.jpg" alt="太平年"></div>
      <div class="v-item-title">太平年</div>
    </a>
  </div>
</div>
<div class="section-box">
  <div class="section-header"><h2 class="section-header-title">空的區塊</h2></div>
  <div class="section-body"></div>
</div>
</body></html>
''';

const String _sampleCategoryHtml = '''
<!DOCTYPE html><html><body>
<div class="channel-list">
  <a class="v-item" href="/detail/202620131.html">
    <div class="v-item-cover"><img data-original="/pic/202620131.jpg" alt="不夜港"></div>
    <div class="v-item-top-left"><span>6.2</span></div>
    <div class="v-item-bottom"><span>第14集</span></div>
    <div class="v-item-title">不夜港</div>
  </a>
</div>
</body></html>
''';

const String _sampleSearchHtml = '''
<!DOCTYPE html><html><body>
<div class="search-result-list">
  <a class="search-result-item" href="/detail/202620131.html">
    <div class="search-result-item-cover"><img data-original="/pic/202620131.jpg"></div>
    <div class="title">不夜港</div>
    <div class="search-result-item-header"><div>電視劇</div></div>
  </a>
</div>
</body></html>
''';

const String _sampleDetailHtml = '''
<!DOCTYPE html><html><head><title>不夜港-可可影視</title></head><body>
<div class="detail-title"><strong>www.kkys20.com</strong><strong>不夜港</strong></div>
<div class="detail-pic"><img data-original="/pic/202620131.jpg"></div>
<div class="detail-tags"><a class="detail-tags-item">2026</a><a class="detail-tags-item">大陸</a></div>
<div class="detail-desc">繁城故事。</div>
<div class="detail-info-row"><div class="detail-info-row-side">導演：</div><div class="detail-info-row-main">張敖</div></div>
<div class="detail-info-row"><div class="detail-info-row-side">演員：</div><div class="detail-info-row-main">陽兵卓, 田軒寧</div></div>
<div class="detail-info-row"><div class="detail-info-row-side">類型：</div><div class="detail-info-row-main">動作 愛情</div></div>
<div class="detail-info-row"><div class="detail-info-row-side">備註：</div><div class="detail-info-row-main">更新至14集</div></div>
<div class="source-list">
  <a class="source-item"><span class="source-item-label">KKYS 線路</span><span class="source-item-sublabel">高速</span></a>
  <a class="source-item"><span class="source-item-label">4K 線路</span><span class="source-item-sublabel">APP</span></a>
</div>
<div class="episode-list">
  <a class="episode-item" href="/play/202620131-1-1.html"><span>第01集</span></a>
  <a class="episode-item" href="/play/202620131-1-2.html"><span>第02集</span></a>
</div>
<div class="episode-list">
  <a class="episode-item" href="/play/202620131-2-1.html"><span>第01集</span></a>
</div>
<div class="section-box fs-margin-section">
  <div class="section-header-title">好片推荐</div>
  <a class="v-item" href="/detail/202620131.html"><div class="v-item-title">不夜港</div></a>
  <a class="v-item" href="/detail/4954.html"><div class="v-item-title">好片推薦測試</div></a>
</div>
</body></html>
''';

void main() {
  group('Kkys20Service unit tests', () {
    test('extractVodId handles prefixed IDs, detail URLs and play slugs', () {
      expect(Kkys20Service.extractVodId('kkys_202620131'), '202620131');
      expect(Kkys20Service.extractVodId('https://www.kkys20.com/detail/456.html'), '456');
      expect(Kkys20Service.extractVodId('https://www.kkys20.com/play/789-1-1.html'), '789');
      expect(Kkys20Service.detailUrl('kkys_202620131'), 'https://www.kkys20.com/detail/202620131.html');
      expect(
        Kkys20Service.playUrl('202620131-1-1'),
        'https://www.kkys20.com/play/202620131-1-1.html',
      );
    });

    test('categoryUrl and searchUrl build the expected MacCMS paths', () {
      expect(Kkys20Service.categoryUrl('home'), 'https://www.kkys20.com/');
      expect(Kkys20Service.categoryUrl('2'), 'https://www.kkys20.com/show/2------1.html');
      expect(Kkys20Service.categoryUrl('2', page: 3), 'https://www.kkys20.com/show/2------3.html');
      expect(
        Kkys20Service.categoryUrl(
          '1',
          page: 2,
          filter: const Kkys20FilterState(
            genre: '剧情',
            country: '中国大陆',
            language: '国语',
            year: '2025',
            sortBy: '4',
          ),
        ),
        'https://www.kkys20.com/show/1-%E5%89%A7%E6%83%85-%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86-%E5%9B%BD%E8%AF%AD-2025-4-2.html',
      );
      expect(Kkys20Service.categoryUrl('new'), 'https://www.kkys20.com/label/new.html');
      expect(Kkys20Service.categoryUrl('new', page: 2), 'https://www.kkys20.com/new/2.html');
      expect(
        Kkys20Service.searchUrl('不夜港'),
        'https://www.kkys20.com/search?k=%E4%B8%8D%E5%A4%9C%E6%B8%AF',
      );
      expect(
        Kkys20Service.searchUrl('不夜港', page: 2),
        contains('page=2'),
      );
    });

    test('parses home sections, skipping empty blocks and resolving lazy posters', () {
      final sections = Kkys20Service.parseHomeHtml(_sampleHomeHtml);
      expect(sections.length, 2);
      expect(sections[0].title, '正在熱映');
      expect(sections[0].items.length, 2);
      expect(sections[0].items.first.id, '202620131');
      expect(sections[0].items.first.title, '不夜港');
      expect(sections[0].items.first.score, '6.2');
      expect(sections[0].items.first.status, '第14集');
      expect(
        sections[0].items.first.posterUrl,
        'https://www.kkys20.com/pic/202620131.jpg',
      );
      expect(sections[1].title, '熱門連續劇');
      expect(sections[1].items.first.id, '202600001');
    });

    test('parses category page items, filter groups, and page count', () {
      final res = Kkys20Service.parseCategoryHtml(_sampleCategoryHtml, currentPage: 1);
      expect(res.items.length, 1);
      expect(res.items.first.id, '202620131');
      expect(res.items.first.title, '不夜港');
      expect(res.currentPage, 1);
      // Fewer than 40 cards without next pager link means there is no next page.
      expect(res.totalPages, 1);

      const showHtml = '''
      <div class="filter-box fs-margin-section">
        <div class="filter-row">
          <div class="filter-row-side"><strong>类型:</strong></div>
          <div class="filter-row-main">
            <a href="/show/1-----3-1.html" class="filter-item filter-item-active">类型</a>
            <a href="/show/1-%E5%89%A7%E6%83%85----3-1.html" class="filter-item ">剧情</a>
          </div>
        </div>
        <div class="filter-row">
          <div class="filter-row-side"><strong>地区:</strong></div>
          <div class="filter-row-main">
            <a href="/show/1-----3-1.html" class="filter-item filter-item-active">全部</a>
            <a href="/show/1--%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86---3-1.html" class="filter-item ">大陆</a>
          </div>
        </div>
      </div>
      $_sampleCategoryHtml
      <div class="pagenation-box fs-margin-section"><a href="/show/1-----3-2.html" class="page-item-next">下一页</a></div>
      ''';
      final filteredRes = Kkys20Service.parseCategoryHtml(showHtml, currentPage: 1);
      expect(filteredRes.totalPages, 2);
      expect(filteredRes.filterGroups.map((g) => g.key), ['class', 'area']);
      expect(filteredRes.filterGroups[0].options.first.label, '全部');
      expect(filteredRes.filterGroups[0].options[1].value, '剧情');
      expect(filteredRes.filterGroups[1].options[1].label, '大陆');
      expect(filteredRes.filterGroups[1].options[1].value, '中国大陆');
    });

    test('parses search results', () {
      final res = Kkys20Service.parseSearchHtml(_sampleSearchHtml, currentPage: 1);
      expect(res.items.length, 1);
      expect(res.items.first.id, '202620131');
      expect(res.items.first.title, '不夜港');
      expect(res.items.first.remarks, '電視劇');
      expect(
        res.items.first.posterUrl,
        'https://www.kkys20.com/pic/202620131.jpg',
      );
    });

    test('parses detail with two source lines and their episodes', () {
      final detail = Kkys20Service.parseDetailHtml(_sampleDetailHtml, 'kkys_202620131');
      expect(detail.id, '202620131');
      expect(detail.title, '不夜港');
      expect(detail.year, '2026');
      expect(detail.region, '大陸');
      expect(detail.director, '張敖');
      expect(detail.actors, '陽兵卓, 田軒寧');
      expect(detail.category, '動作 愛情');
      expect(detail.status, '更新至14集');
      expect(detail.blurb, '繁城故事。');
      expect(
        detail.posterUrl,
        'https://www.kkys20.com/pic/202620131.jpg',
      );

      expect(detail.sourceGroups.length, 2);
      expect(detail.sourceGroups[0].name, 'KKYS 線路');
      expect(detail.sourceGroups[0].subtitle, '高速');
      expect(detail.sourceGroups[0].episodes.length, 2);
      expect(detail.sourceGroups[0].episodes.first.label, '第01集');
      expect(detail.sourceGroups[0].episodes.first.playPath, '202620131-1-1');
      expect(detail.sourceGroups[1].name, '4K 線路');
      expect(detail.sourceGroups[1].episodes.single.playPath, '202620131-2-1');
      expect(detail.relatedItems.length, 1);
      expect(detail.relatedItems.first.id, '4954');
      expect(detail.relatedItems.first.title, '好片推薦測試');
    });

    test('parses play page m3u8 and returns empty for the APP-only line', () {
      const playHtml = '''
        <script>const playSource = {
          src: "https://cdn.kkys20.test/hls/index.m3u8",
          type: "hls"
        };</script>
      ''';
      expect(
        Kkys20Service.parsePlayStreamUrl(playHtml),
        'https://cdn.kkys20.test/hls/index.m3u8',
      );

      const appOnlyHtml = '''
        <script>const playSource = {
          src: "",
          type: "hls"
        };</script>
      ''';
      expect(Kkys20Service.parsePlayStreamUrl(appOnlyHtml), '');
      expect(Kkys20Service.parsePlayStreamUrl('<html></html>'), '');
    });

    test('categories expose typeSlug and the expected ids', () {
      expect(Kkys20Categories.movie.typeSlug, '1');
      expect(Kkys20Categories.tv.typeSlug, '2');
      expect(Kkys20Categories.updates.typeSlug, 'new');
      expect(Kkys20Categories.all.length, 7);
      const item = Kkys20VodItem(
        id: '7',
        title: 't',
        detailUrl: '',
        posterUrl: '',
      );
      expect(item.vodKey, 'kkys_7');
    });
  });

  group('kkys20 mapping tests', () {
    test('parser, show channels, settings and media source map kkys20', () {
      expect(CatalogParser.detectShowId('kkys_123'), 'kkys20');
      expect(CatalogParser.detectShowId('https://www.kkys20.com/detail/123.html'), 'kkys20');
      expect(CatalogParser.detectShowName('kkys_123'), '可可影視');
      expect(ShowChannels.getEmoji('kkys20'), '🍫');
      expect(ShowChannels.getShowName('kkys20'), '可可影視');
      expect(DefaultHomePage.fromKey('kkys20'), DefaultHomePage.kkys20);
      expect(detectMediaSource(episodeId: 'kkys_123'), MediaSourceKind.kkys20);
      expect(detectMediaSource(showId: 'kkys20'), MediaSourceKind.kkys20);
      expect(detectMediaSource(showName: '可可影視'), MediaSourceKind.kkys20);
    });
  });

  group('Kkys20Screen widget tests', () {
    late Directory tempDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      tempDir = await Directory.systemTemp.createTemp('dtv_kkys20_test_');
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
      Kkys20Screen.clearRecentSearchesForTesting();
    });

    http.Response htmlResp(String body) => http.Response(
          body,
          200,
          headers: const {'content-type': 'text/html; charset=utf-8'},
        );

    testWidgets('renders home -> category -> detail -> favorite with a mock client',
        (WidgetTester tester) async {
      final requested = <String>[];
      const showCategoryHtml = '''
      <div class="filter-box fs-margin-section">
        <div class="filter-row">
          <div class="filter-row-side"><strong>类型:</strong></div>
          <div class="filter-row-main">
            <a href="/show/2-----3-1.html" class="filter-item filter-item-active">全部</a>
            <a href="/show/2-%E5%89%A7%E6%83%85----3-1.html" class="filter-item ">剧情</a>
          </div>
        </div>
      </div>
      $_sampleCategoryHtml
      ''';
      final client = MockClient((req) async {
        final u = req.url.toString();
        requested.add(u);
        if (u == 'https://www.kkys20.com/') return htmlResp(_sampleHomeHtml);
        if (u.contains('/show/2')) return htmlResp(showCategoryHtml);
        if (u.contains('/search')) return htmlResp(_sampleSearchHtml);
        if (u.contains('/detail/202620131.html')) return htmlResp(_sampleDetailHtml);
        return http.Response('Not found', 404);
      });

      final service = Kkys20Service(client: client);
      await tester.pumpWidget(MaterialApp(home: Kkys20Screen(service: service)));
      await tester.pumpAndSettle();

      // Home rendered from the mocked client.
      expect(requested, contains('https://www.kkys20.com/'));
      expect(find.text('正在熱映'), findsOneWidget);
      expect(find.text('熱門連續劇'), findsOneWidget);
      expect(find.text('不夜港'), findsWidgets);

      // Category drill-down.
      await tester.tap(
        find.ancestor(
          of: find.text('連續劇'),
          matching: find.byType(FilterChip),
        ),
      );
      await tester.pumpAndSettle();
      expect(requested.any((u) => u.contains('/show/2------1.html')), isTrue);
      expect(find.text('不夜港'), findsOneWidget);

      // Apply category filter from filter sheet.
      await tester.tap(find.text('篩選'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('剧情'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('套用篩選'));
      await tester.pumpAndSettle();
      expect(requested.any((u) => u.contains('/show/2-%E5%89%A7%E6%83%85-----1.html')), isTrue);

      // Detail page with both source lines and episodes.
      await tester.tap(find.text('不夜港').first);
      await tester.pumpAndSettle();
      expect(find.text('不夜港'), findsWidgets);
      expect(find.text('第01集'), findsOneWidget);
      expect(find.text('第02集'), findsOneWidget);

      // Favoriting persists with the kkys_ episode id prefix.
      await tester.tap(find.byIcon(Icons.favorite_border_rounded));
      await tester.pumpAndSettle();
      expect(FavoritesManager().isFavorite('kkys_202620131'), isTrue);
    });
  });

  group('Kkys20 download pipeline', () {
    test('resolves the play page, sends a kkys20 Referer and writes .ts', () async {
      final seenHeaders = <String, Map<String, String>>{};
      final client = MockClient((req) async {
        final u = req.url.toString();
        seenHeaders[u] = req.headers;
        if (u == 'https://www.kkys20.com/play/9999-1-1.html') {
          return http.Response(
            '<script>const playSource = { src: "https://cdn.kkys20.test/hls/index.m3u8" };</script>',
            200,
          );
        }
        if (u == 'https://cdn.kkys20.test/hls/index.m3u8') {
          return http.Response(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\n720p/mixed.m3u8\n',
            200,
          );
        }
        if (u == 'https://cdn.kkys20.test/hls/720p/mixed.m3u8') {
          return http.Response('#EXTM3U\n#EXTINF:4.0,\nseg0.ts\n', 200);
        }
        if (u == 'https://cdn.kkys20.test/hls/720p/seg0.ts') {
          return http.Response.bytes(List<int>.filled(4096, 0x47), 200);
        }
        return http.Response('not found', 404);
      });

      final ep = CatalogEpisode(
        id: 'kkys_9999',
        title: '不夜港',
        date: '2026',
        url: 'https://www.kkys20.com/detail/9999.html',
        showId: 'kkys20',
        showName: '可可影視',
        parts: [
          CatalogPart(
            label: '第01集',
            url: 'https://www.kkys20.com/play/9999-1-1.html',
            title: '不夜港 - 第01集',
          ),
        ],
      );

      final ok = await DownloadManager().startDownload(ep, ep.parts.first, client: client);
      expect(ok, isTrue);
      final item = DownloadManager().getItem(
        'kkys_9999',
        '第01集',
        showId: 'kkys20',
        title: '不夜港',
      );
      expect(item, isNotNull);
      expect(item!.status, DownloadStatus.completed);
      expect(item.localFilePath.endsWith('.ts'), isTrue);
      expect(File(item.localFilePath).lengthSync(), 4096);
      expect(
        seenHeaders['https://cdn.kkys20.test/hls/720p/seg0.ts']?['Referer'],
        'https://www.kkys20.com/detail/9999.html',
      );
      expect(
        seenHeaders['https://cdn.kkys20.test/hls/720p/seg0.ts']?['Origin'],
        'https://www.kkys20.com',
      );
    });

    test('resolvePlayableStream auto-advances past APP-only 4K line', () async {
      const detailWith4kFirst = '''
<!DOCTYPE html><html><head><title>兩京十五日-可可影視</title></head><body>
<div class="detail-title"><strong>兩京十五日</strong></div>
<div class="source-list">
  <a class="source-item"><span class="source-item-label">4K</span><span class="source-item-sublabel">APP</span></a>
  <a class="source-item"><span class="source-item-label">超清2</span><span class="source-item-sublabel">高速</span></a>
</div>
<div class="episode-list">
  <a class="episode-item" href="/play/317638-1-1.html"><span>第01集</span></a>
</div>
<div class="episode-list">
  <a class="episode-item" href="/play/317638-2-1.html"><span>第01集</span></a>
</div>
</body></html>
''';
      final client = MockClient((req) async {
        final u = req.url.toString();
        if (u == 'https://www.kkys20.com/play/317638-1-1.html') {
          return http.Response('<script>const playSource = { src: "" };</script>', 200);
        }
        if (u == 'https://www.kkys20.com/detail/317638.html') {
          return http.Response(
            detailWith4kFirst,
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }
        if (u == 'https://www.kkys20.com/play/317638-2-1.html') {
          return http.Response(
            '<script>const playSource = { src: "https://cdn.kkys20.test/317638/index.m3u8" };</script>',
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final resolved = await Kkys20Service(client: client).resolvePlayableStream(
        'https://www.kkys20.com/play/317638-1-1.html',
      );
      expect(resolved, 'https://cdn.kkys20.test/317638/index.m3u8');
    });
  });
}
