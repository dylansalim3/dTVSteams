import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/duboku/duboku_service.dart';
import 'package:dtvsteams/girigiri/girigiri_service.dart';
import 'package:dtvsteams/main.dart';
import 'package:dtvsteams/services/global_search_service.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/ui/duboku_screen.dart';
import 'package:dtvsteams/ui/girigiri_screen.dart';
import 'package:dtvsteams/ui/global_search_widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SettingsManager().resetForTesting();
    GlobalSearchService.testSearchOverride = null;
  });

  tearDown(() {
    GlobalSearchService.testSearchOverride = null;
  });

  group('SettingsManager & GlobalSearchService Unit Tests', () {
    test('globalSearchEnabled defaults to true and toggles cleanly', () async {
      expect(SettingsManager().globalSearchEnabled, isTrue);
      await SettingsManager().setGlobalSearchEnabled(false);
      expect(SettingsManager().globalSearchEnabled, isFalse);
      await SettingsManager().setGlobalSearchEnabled(true);
      expect(SettingsManager().globalSearchEnabled, isTrue);
    });

    test('buildOrderedOtherSources excludes active source and covers all 10 sources', () {
      for (final source in GlobalSearchSourceId.values) {
        final others = GlobalSearchService.buildOrderedOtherSources(source);
        expect(others.contains(source), isFalse);
        expect(others.length, GlobalSearchSourceId.values.length - 1);
      }
    });

    test('matchTvEpisodes matches title/date/showName case-insensitively and deduplicates', () {
      final eps = [
        CatalogEpisode(
          id: 'ep-1',
          title: '綜藝玩很大 2026-11-08 台北站',
          date: '2026-11-08',
          url: 'https://example.com/1',
          showName: '綜藝玩很大',
        ),
        CatalogEpisode(
          id: 'ep-1',
          title: '重複 ID 應略過',
          date: '2026-11-08',
          url: 'https://example.com/1',
          showName: '綜藝玩很大',
        ),
        CatalogEpisode(
          id: 'ep-2',
          title: '飢餓遊戲 澎湖特輯',
          date: '2026-10-01',
          url: 'https://example.com/2',
          showName: '飢餓遊戲',
        ),
      ];
      final byLocation = GlobalSearchService.matchTvEpisodes(eps, '台北');
      expect(byLocation.length, 1);
      expect(byLocation.first.id, 'ep-1');
      expect(byLocation.first.source, GlobalSearchSourceId.tv);

      final byShow = GlobalSearchService.matchTvEpisodes(eps, '飢餓遊戲');
      expect(byShow.length, 1);
      expect(byShow.first.id, 'ep-2');
    });

    test('runAcrossSources resolves all sources concurrently and isolates errors', () async {
      GlobalSearchService.testSearchOverride = (source, query) async {
        if (source == GlobalSearchSourceId.kubb) {
          throw Exception('Simulated timeout');
        }
        if (source == GlobalSearchSourceId.girigiri) {
          return [
            GlobalSearchResultItem(
              source: source,
              id: 'giri-99',
              title: 'Giri全局測試動畫 ($query)',
              score: '9.3',
              status: '全12話',
            ),
          ];
        }
        return const [];
      };

      final resolved = <GlobalSearchSourceGroup>[];
      final groups = await const GlobalSearchService().runAcrossSources(
        query: '測試',
        sources: GlobalSearchService.buildOrderedOtherSources(GlobalSearchSourceId.duboku),
        onSourceResolved: resolved.add,
      );

      expect(groups.length, GlobalSearchSourceId.values.length - 1);
      expect(resolved.length, groups.length);
      final kubbGroup = groups.firstWhere((g) => g.source == GlobalSearchSourceId.kubb);
      expect(kubbGroup.status, GlobalSearchSourceStatus.error);
      final giriGroup = groups.firstWhere((g) => g.source == GlobalSearchSourceId.girigiri);
      expect(giriGroup.status, GlobalSearchSourceStatus.done);
      expect(giriGroup.items.single.title, 'Giri全局測試動畫 (測試)');
    });
  });

  group('GlobalSearch Widgets & Screen Integration', () {
    testWidgets('GlobalSearchSwitchRow displays slower-speed notice and toggles', (tester) async {
      bool enabled = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => GlobalSearchSwitchRow(
                enabled: enabled,
                onToggle: (next) => setState(() => enabled = next),
              ),
            ),
          ),
        ),
      );

      expect(find.text('全局搜索（搜尋全部片源）'), findsOneWidget);
      expect(find.textContaining('搜尋速度會較單片源慢'), findsOneWidget);

      await tester.tap(find.byKey(const Key('global_search_switch')));
      await tester.pumpAndSettle();

      expect(enabled, isFalse);
      expect(find.textContaining('速度較快'), findsOneWidget);
    });

    testWidgets('GlobalSearchResultsSection renders grouped results and empty notice', (tester) async {
      bool disabledTapped = false;
      GlobalSearchResultItem? selectedItem;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: GlobalSearchResultsSection(
                query: '測試',
                groups: const [
                  GlobalSearchSourceGroup(
                    source: GlobalSearchSourceId.girigiri,
                    status: GlobalSearchSourceStatus.done,
                    items: [
                      GlobalSearchResultItem(
                        source: GlobalSearchSourceId.girigiri,
                        id: 'giri-1',
                        title: 'Giri測試番劇',
                        score: '9.5',
                        status: '連載中',
                      ),
                    ],
                  ),
                ],
                onSelectItem: (item) => selectedItem = item,
                onDisableGlobalSearch: () => disabledTapped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('全局搜索「測試」(1)'), findsOneWidget);
      expect(find.text('GiriGiri愛'), findsOneWidget);
      expect(find.text('Giri測試番劇'), findsOneWidget);

      await tester.tap(find.text('Giri測試番劇'));
      await tester.pumpAndSettle();
      expect(selectedItem?.id, 'giri-1');

      await tester.tap(find.byKey(const Key('global_search_disable_btn')));
      await tester.pumpAndSettle();
      expect(disabledTapped, isTrue);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: GlobalSearchResultsSection(
                query: '不存在片名',
                groups: [
                  GlobalSearchSourceGroup(
                    source: GlobalSearchSourceId.duboku,
                    status: GlobalSearchSourceStatus.done,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('其他片源找不到符合「不存在片名」的影片'), findsOneWidget);
    });

    testWidgets('HomeScreen reveals 全局搜索 switch on focus and searches across portals', (tester) async {
      GlobalSearchService.testSearchOverride = (source, query) async {
        if (source == GlobalSearchSourceId.duboku) {
          return [
            GlobalSearchResultItem(
              source: GlobalSearchSourceId.duboku,
              id: 'db-77',
              title: '獨播庫全局電影',
              status: 'HD',
            ),
          ];
        }
        return const [];
      };

      final sampleEpisodes = [
        CatalogEpisode(
          id: 'ep-1',
          title: '綜藝玩很大 2026-11-08 台北站',
          date: '2026-11-08',
          url: 'https://example.com/1',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            autoRefresh: false,
            initialEpisodes: sampleEpisodes,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch panel hidden until focused
      expect(find.text('全局搜索（搜尋全部片源）'), findsNothing);

      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();

      expect(find.text('全局搜索（搜尋全部片源）'), findsOneWidget);
      expect(find.textContaining('搜尋速度會較單片源慢'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '電影');
      await tester.tap(find.byKey(const Key('home_search_submit_btn')));
      await tester.pumpAndSettle();

      expect(find.text('全局搜索「電影」(1)'), findsOneWidget);
      expect(find.text('獨播庫全局電影'), findsOneWidget);

      // Turn global search off via 切回單片源搜尋
      await tester.tap(find.byKey(const Key('global_search_disable_btn')));
      await tester.pumpAndSettle();

      expect(SettingsManager().globalSearchEnabled, isFalse);
      expect(find.text('獨播庫全局電影'), findsNothing);
    });

    testWidgets('DubokuScreen and GirigiriScreen expose 全局搜索 toggle and display cross-source results', (tester) async {
      GlobalSearchService.testSearchOverride = (source, query) async {
        if (source == GlobalSearchSourceId.tv) {
          return [
            GlobalSearchResultItem(
              source: GlobalSearchSourceId.tv,
              id: 'tv-1',
              title: '台灣綜藝全局搜尋結果',
              status: '2026-11-08',
              tvEpisode: CatalogEpisode(
                id: 'tv-1',
                title: '台灣綜藝全局搜尋結果',
                date: '2026-11-08',
                url: 'https://example.com/tv-1',
              ),
            ),
          ];
        }
        return const [];
      };

      final dubokuClient = MockClient((req) async {
        if (req.url.toString().contains('/vodsearch')) {
          return http.Response('<ul class="myui-vodlist__media"></ul>', 200);
        }
        return http.Response('<html><body></body></html>', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: DubokuScreen(
            service: DubokuService(client: dubokuClient),
            initialSearchQuery: '憲哥',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('全局搜索（搜尋全部片源）'), findsOneWidget);
      expect(find.text('台灣綜藝全局搜尋結果'), findsOneWidget);

      final giriClient = MockClient((req) async {
        return http.Response('<html><body></body></html>', 200);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: GirigiriScreen(
            service: GirigiriService(client: giriClient),
            initialSearchQuery: '憲哥',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('全局搜索（搜尋全部片源）'), findsOneWidget);
      expect(find.text('台灣綜藝全局搜尋結果'), findsOneWidget);
    });
  });
}
