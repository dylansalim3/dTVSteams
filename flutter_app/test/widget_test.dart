import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dtvsteams/main.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';

void main() {
  testWidgets('a channel without cached episodes does not show another show', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: HomeScreen(autoRefresh: false, initialChannelId: 'queen'),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Part 1'), findsNothing);
  });

  testWidgets('Smoke and YouTube 1-by-1 feed verification for HomeScreen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: HomeScreen(autoRefresh: false)),
    );

    for (int i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('dTV').evaluate().isNotEmpty) {
        break;
      }
    }

    // 1. Verify brand logos and header
    expect(find.text('dTV'), findsWidgets);
    expect(find.text('STEAMS'), findsOneWidget);

    // 2. Verify Downloads folder button in header
    expect(find.byTooltip('下載庫'), findsOneWidget);

    // 3. Verify search bar input
    expect(find.byType(TextField), findsOneWidget);

    // 4. Verify Category Filter Pills are removed
    expect(find.text('全部 (All)'), findsNothing);
    expect(find.text('🔥 熱門 (Trending)'), findsNothing);

    // 5. Verify YouTube 1-by-1 style Episode Cards & Part selectors exist
    expect(find.text('最新劇集與節目 (Episodes)'), findsOneWidget);
    expect(find.text('Part 1'), findsWidgets);
    expect(find.text('Part 2'), findsWidgets);

    // 6. Test search filter
    await tester.enterText(find.byType(TextField), '台北');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('最新劇集與節目 (Episodes)'), findsOneWidget);
  });

  testWidgets('Top navbar stays pinned while the episode feed scrolls', (
    WidgetTester tester,
  ) async {
    final episodes = List.generate(
      12,
      (i) => CatalogEpisode(
        id: 'ep-$i',
        title: '綜藝玩很大 2026-01-${(i + 1).toString().padLeft(2, '0')} 測試集數',
        date: '2026-01-${(i + 1).toString().padLeft(2, '0')}',
        url: 'https://example.com/ep-$i',
        parts: [CatalogPart(label: 'Part 1', url: 'https://example.com/$i')],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(initialEpisodes: episodes)),
    );
    await tester.pumpAndSettle();

    final navbarBefore = tester.getTopLeft(find.byTooltip('下載庫'));
    final scrollable = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0.0);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();

    // The feed really scrolled, so the assertion below is meaningful.
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0.0),
    );

    // ...while the navbar stayed exactly where it was.
    expect(tester.getTopLeft(find.byTooltip('下載庫')), navbarBefore);
    expect(find.text('dTV'), findsWidgets);
  });
}
