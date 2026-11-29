import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/ui/downloads_screen.dart';
import 'package:dtvsteams/ui/episode_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DownloadsScreen Unified Episode Card & Descending Sort Tests', () {
    late DownloadManager manager;
    late Directory tempDir;

    setUp(() {
      manager = DownloadManager();
      manager.clearForTesting();
      tempDir = Directory.systemTemp.createTempSync('dtv_test_downloads_');
    });

    tearDown(() {
      manager.clearForTesting();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets('DownloadsScreen groups downloads by episode and sorts descending by date', (WidgetTester tester) async {
      final f1 = File('${tempDir.path}/ep1_p1.mp4')..writeAsStringSync('ep1_p1');
      final f2 = File('${tempDir.path}/ep1_p2.mp4')..writeAsStringSync('ep1_p2');
      final f3 = File('${tempDir.path}/ep2_p1.mp4')..writeAsStringSync('ep2_p1');

      // Older episode: 2026-11-08
      manager.addItemForTesting(DownloadItem(
        episodeId: 'https://example.com/ep_older',
        episodeTitle: '綜藝玩很大 2026-11-08 台北 搗蛋鬼到你家',
        partLabel: 'Part 1',
        partUrl: 'https://example.com/ep_older/1',
        localFilePath: f1.path,
        date: '2026-11-08',
        totalBytes: 1024 * 1024 * 50,
        downloadedBytes: 1024 * 1024 * 50,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'https://example.com/ep_older',
        episodeTitle: '綜藝玩很大 2026-11-08 台北 搗蛋鬼到你家',
        partLabel: 'Part 2',
        partUrl: 'https://example.com/ep_older/2',
        localFilePath: f2.path,
        date: '2026-11-08',
        totalBytes: 1024 * 1024 * 60,
        downloadedBytes: 1024 * 1024 * 60,
        status: DownloadStatus.completed,
      ));

      // Newer episode: 2026-11-21
      manager.addItemForTesting(DownloadItem(
        episodeId: 'https://example.com/ep_newer',
        episodeTitle: '綜藝玩很大 2026-11-21 台南 美食大作戰',
        partLabel: 'Part 1',
        partUrl: 'https://example.com/ep_newer/1',
        localFilePath: f3.path,
        date: '2026-11-21',
        totalBytes: 1024 * 1024 * 80,
        downloadedBytes: 1024 * 1024 * 80,
        status: DownloadStatus.completed,
      ));

      await tester.pumpWidget(const MaterialApp(
        home: DownloadsScreen(),
      ));
      await tester.pumpAndSettle();

      // 1. Verify header stats render
      expect(find.text('下載資料夾 (Downloads)'), findsOneWidget);
      expect(find.text('本機離線空間'), findsOneWidget);
      expect(find.textContaining('2 部節目'), findsOneWidget);

      // 2. Verify YouTubeEpisodeCard is used for each episode
      final cards = find.byType(YouTubeEpisodeCard);
      expect(cards, findsNWidgets(2));

      // 3. Verify chronological descending order: newer date (2026-11-21) appears first
      final card0 = tester.widget<YouTubeEpisodeCard>(cards.at(0));
      final card1 = tester.widget<YouTubeEpisodeCard>(cards.at(1));
      expect(card0.episode.date, '2026-11-21');
      expect(card1.episode.date, '2026-11-08');

      // 4. Verify Part 1 & Part 2 chips exist for the grouped older episode
      expect(find.text('Part 1 (已下載)'), findsNWidgets(2));
      expect(find.text('Part 2 (已下載)'), findsOneWidget);

      // 5. Verify Delete Button is present on each download card
      final deleteButtons = find.byTooltip('刪除此集離線檔案');
      expect(deleteButtons, findsNWidgets(2));

      // 6. Tap delete button on first card to open delete selection bottom sheet
      await tester.tap(deleteButtons.first);
      await tester.pumpAndSettle();

      expect(find.text('選擇要刪除的集數'), findsOneWidget);
      expect(find.text('刪除所選 (1 集)'), findsOneWidget);

      // Confirm deletion
      await tester.tap(find.byKey(const Key('delete_sheet_confirm_btn')));
      await tester.pumpAndSettle();

      // After deleting 2026-11-21, only 1 episode card remains
      expect(find.byType(YouTubeEpisodeCard), findsOneWidget);
      expect(f3.existsSync(), isFalse);
    });

    testWidgets('Cross-show download isolation: shows sharing same broadcast date do NOT cross-contaminate downloads',
        (WidgetTester tester) async {
      final showAFile = File('${tempDir.path}/mr_player_2026-11-15_Part1.mp4')
        ..writeAsStringSync('mr_player_content');

      const showAUrl = 'https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-15-%e5%8f%b0%e4%b8%ad-%e5%89%8d%e8%bc%a9%e8%aa%aa%e4%ba%86%e7%ae%97/';
      const showBUrl = 'https://srgoideas.com/%e9%a3%a2%e9%a4%93%e9%81%8a%e6%88%b2-2026-11-15-%e8%aa%aa%e5%a5%bd%e7%9a%84%e6%8f%90%e6%97%a9%e4%b8%8b%e7%8f%ad%e4%b9%8b%e4%b8%bb%e8%ac%80%e9%a8%99%e4%bd%a0%e7%9a%84/';

      // Download Part 1 for Show A (綜藝玩很大, 2026-11-15)
      manager.addItemForTesting(DownloadItem(
        episodeId: showAUrl,
        episodeTitle: '綜藝玩很大 2026-11-15 台中 前輩說了算',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: showAUrl,
        localFilePath: showAFile.path,
        date: '2026-11-15',
        totalBytes: 50 * 1024 * 1024,
        downloadedBytes: 50 * 1024 * 1024,
        status: DownloadStatus.completed,
      ));

      // 1. Show A must be reported as downloaded
      expect(
        manager.isDownloaded(showAUrl, 'Part 1', showId: 'mr_player', title: '綜藝玩很大 2026-11-15 台中 前輩說了算'),
        isTrue,
      );
      expect(
        manager.getLocalFile(showAUrl, 'Part 1', showId: 'mr_player', title: '綜藝玩很大 2026-11-15 台中 前輩說了算'),
        isNotNull,
      );

      // 2. Show B on the exact same date (2026-11-15) must NEVER match Show A
      expect(
        manager.isDownloaded(showBUrl, 'Part 1', showId: 'hunger_games', title: '飢餓遊戲 2026-11-15 說好的提早下班之主謀騙你的'),
        isFalse,
      );
      expect(
        manager.getLocalFile(showBUrl, 'Part 1', showId: 'hunger_games', title: '飢餓遊戲 2026-11-15 說好的提早下班之主謀騙你的'),
        isNull,
      );
      expect(
        manager.getItem(showBUrl, 'Part 1', showId: 'hunger_games', title: '飢餓遊戲 2026-11-15 說好的提早下班之主謀騙你的'),
        isNull,
      );

      // 3. Render DownloadsScreen and verify show badge
      await tester.pumpWidget(const MaterialApp(
        home: DownloadsScreen(),
      ));
      await tester.pumpAndSettle();

      // Show badge with emoji should be visible
      expect(find.textContaining('🔥 綜藝玩很大'), findsWidgets);
    });

    testWidgets('DownloadsScreen bottom navigation switches between Downloads, Favorites, and History',
        (WidgetTester tester) async {
      final manager = DownloadManager();
      manager.clearForTesting();

      await tester.pumpWidget(const MaterialApp(
        home: DownloadsScreen(),
      ));
      await tester.pumpAndSettle();

      // Default tab: Downloads
      expect(find.text('下載資料夾 (Downloads)'), findsOneWidget);
      expect(find.byType(BottomNavigationBar), findsOneWidget);
      expect(find.text('下載'), findsOneWidget);
      expect(find.text('收藏'), findsOneWidget);
      expect(find.text('觀看紀錄'), findsOneWidget);

      // Switch to Favorites tab
      await tester.tap(find.text('收藏'));
      await tester.pumpAndSettle();
      expect(find.text('我的收藏 (Favorites)'), findsOneWidget);
      expect(find.text('尚未加入任何收藏'), findsOneWidget);

      // Switch to History tab
      await tester.tap(find.text('觀看紀錄').last);
      await tester.pumpAndSettle();
      expect(find.text('尚無觀看歷史紀錄'), findsOneWidget);
    });

    test('startDownload resets on HTTP 416 and succeeds on auto-retry; persistent failed state records error', () async {
      manager.setDirectoryForTesting(tempDir.path);
      final ep = CatalogEpisode(
        id: 'https://example.com/retry_ep',
        title: '綜藝玩很大 2026-11-25 台北 重試測試',
        date: '2026-11-25',
        url: 'https://example.com/retry_ep',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        parts: [
          CatalogPart(
            label: 'Part 1',
            url: '',
            streamUrl: 'https://cdn.example.com/video_ok.mp4',
          ),
          CatalogPart(
            label: 'Part 2',
            url: '',
            streamUrl: 'https://cdn.example.com/video_fail.mp4',
          ),
        ],
      );

      // Part 1: 1st request gets 416 (with stale partial file), retry gets 200 and succeeds
      final partialPath =
          '${tempDir.path}/mr_player_2026-11-25_綜藝玩很大_2026-11-25_台北_重試測試_Part 1.mp4';
      File(partialPath).writeAsBytesSync(List.filled(2048, 0x41));

      int part1Calls = 0;
      final retryClient = MockClient.streaming((request, bodyStream) async {
        part1Calls++;
        if (part1Calls == 1) {
          expect(request.headers['Range'], isNotNull);
          return http.StreamedResponse(const Stream.empty(), 416);
        }
        expect(request.headers['Range'], isNull);
        final payload = List.filled(1500, 0x42);
        return http.StreamedResponse(Stream.value(payload), 200, contentLength: payload.length);
      });

      final ok = await manager.startDownload(
        ep,
        ep.parts[0],
        client: retryClient,
        retryDelay: Duration.zero,
      );
      expect(ok, isTrue);
      expect(part1Calls, equals(2));
      expect(manager.isDownloaded(ep.id, 'Part 1', showId: 'mr_player', title: ep.title), isTrue);

      // Part 2: persistent HTTP 500 exhausts retries and persists failed state + error
      int part2Calls = 0;
      final failClient = MockClient.streaming((request, bodyStream) async {
        part2Calls++;
        return http.StreamedResponse(const Stream.empty(), 500);
      });

      final failOk = await manager.startDownload(
        ep,
        ep.parts[1],
        client: failClient,
        retryDelay: Duration.zero,
      );
      expect(failOk, isFalse);
      expect(part2Calls, equals(3));
      expect(manager.isFailed(ep.id, 'Part 2', showId: 'mr_player', title: ep.title), isTrue);
      final failedItem = manager.getItem(ep.id, 'Part 2', showId: 'mr_player', title: ep.title);
      expect(failedItem?.error, contains('500'));
      final manifestContent = File('${tempDir.path}/manifest.json').readAsStringSync();
      expect(manifestContent, contains('"status":"failed"'));
    });

    testWidgets('Failed download surfaces retry UI, sheet delete confirms, and episode delete clears failed+completed parts',
        (WidgetTester tester) async {
      manager.setDirectoryForTesting(tempDir.path);
      final fComp = File('${tempDir.path}/ep_mix_p1.mp4')..writeAsStringSync('complete_bytes');
      final fFail = File('${tempDir.path}/ep_mix_p2.mp4')..writeAsStringSync('partial_bytes');

      final ep = CatalogEpisode(
        id: 'https://example.com/mix_ep',
        title: '綜藝玩很大 2026-11-25 花蓮 失敗與刪除測試',
        date: '2026-11-25',
        url: 'https://example.com/mix_ep',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://example.com/p1'),
          CatalogPart(label: 'Part 2', url: 'https://example.com/p2'),
        ],
      );

      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: 'https://example.com/p1',
        localFilePath: fComp.path,
        date: ep.date,
        downloadedBytes: fComp.lengthSync(),
        totalBytes: fComp.lengthSync(),
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 2',
        partUrl: 'https://example.com/p2',
        localFilePath: fFail.path,
        date: ep.date,
        downloadedBytes: fFail.lengthSync(),
        totalBytes: 1000,
        status: DownloadStatus.failed,
        error: '網路連線中斷，請確認連線後重試',
      ));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: YouTubeEpisodeCard(
            episode: ep,
            isDownloadView: true,
            onPlayTapped: () {},
            onPartTapped: (_) {},
            onDeleteTapped: () async {
              await manager.deleteEpisodeDownloads(ep);
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Card surfaces failed badge and failed chip
      expect(find.text('下載失敗 1 • 點擊重試'), findsOneWidget);
      expect(find.text('Part 2 (失敗)'), findsOneWidget);

      // Open download selection sheet from failed badge
      await tester.tap(find.text('下載失敗 1 • 點擊重試'));
      await tester.pumpAndSettle();

      expect(find.text('重試下載 (Part 2)'), findsOneWidget);
      expect(find.text('網路連線中斷，請確認連線後重試'), findsOneWidget);

      // Tapping delete on completed Part 1 inside sheet requires confirmation
      await tester.tap(find.byTooltip('刪除下載檔案').first);
      await tester.pumpAndSettle();

      expect(find.text('刪除離線檔案'), findsOneWidget);
      await tester.tap(find.text('刪除'));
      await tester.pumpAndSettle();

      expect(fComp.existsSync(), isFalse);
      expect(find.textContaining('已刪除 Part 1'), findsOneWidget);

      // Close sheet and confirm episode-level delete removes remaining failed part too
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('刪除此集離線檔案'));
      await tester.pumpAndSettle();

      expect(fFail.existsSync(), isFalse);
      expect(manager.failedDownloads, isEmpty);
    });

    testWidgets('Download card allows deleting an individual part/episode inline without removing siblings',
        (WidgetTester tester) async {
      manager.setDirectoryForTesting(tempDir.path);
      final f1 = File('${tempDir.path}/ep_inline_p1.mp4')..writeAsBytesSync(List.filled(400, 1));
      final f2 = File('${tempDir.path}/ep_inline_p2.mp4')..writeAsBytesSync(List.filled(600, 2));

      manager.addItemForTesting(DownloadItem(
        episodeId: 'ep_inline',
        episodeTitle: '綜藝玩很大 2026-11-26 個別刪除測試',
        date: '2026-11-26',
        partLabel: 'Part 1',
        partUrl: 'https://srgoideas.com/inline/p1',
        localFilePath: f1.path,
        status: DownloadStatus.completed,
        downloadedBytes: 400,
        totalBytes: 400,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'ep_inline',
        episodeTitle: '綜藝玩很大 2026-11-26 個別刪除測試',
        date: '2026-11-26',
        partLabel: 'Part 2',
        partUrl: 'https://srgoideas.com/inline/p2',
        localFilePath: f2.path,
        status: DownloadStatus.completed,
        downloadedBytes: 600,
        totalBytes: 600,
      ));

      final ep = CatalogEpisode(
        id: 'ep_inline',
        title: '綜藝玩很大 2026-11-26 個別刪除測試',
        date: '2026-11-26',
        url: 'https://srgoideas.com/inline/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/inline/p1'),
          CatalogPart(label: 'Part 2', url: 'https://srgoideas.com/inline/p2'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: YouTubeEpisodeCard(
            episode: ep,
            isDownloadView: true,
            onPlayTapped: () {},
            onPartTapped: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('delete_part_Part 1')), findsOneWidget);
      expect(find.byKey(const ValueKey('delete_part_Part 2')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('delete_part_Part 1')));
      await tester.pumpAndSettle();
      expect(find.text('刪除離線檔案'), findsOneWidget);

      await tester.tap(find.text('刪除'));
      await tester.pumpAndSettle();

      expect(f1.existsSync(), isFalse);
      expect(f2.existsSync(), isTrue);
      expect(manager.isDownloaded('ep_inline', 'Part 1'), isFalse);
      expect(manager.isDownloaded('ep_inline', 'Part 2'), isTrue);
    });

    test('startBatchPartsDownload registers queued items immediately and atomic delete prevents queued workers from starting them',
        () async {
      manager.setDirectoryForTesting(tempDir.path);

      final ep1Started = Completer<void>();
      final ep2Started = Completer<void>();
      final unblockEp1 = Completer<void>();
      final unblockEp2 = Completer<void>();
      final requestedUrls = <String>[];

      final client = MockClient((req) async {
        final url = req.url.toString();
        requestedUrls.add(url);
        if (url.contains('ep1.mp4')) {
          if (!ep1Started.isCompleted) ep1Started.complete();
          await unblockEp1.future;
          return http.Response.bytes(List.filled(1500, 0x11), 200);
        }
        if (url.contains('ep2.mp4')) {
          if (!ep2Started.isCompleted) ep2Started.complete();
          await unblockEp2.future;
          return http.Response.bytes(List.filled(1500, 0x22), 200);
        }
        return http.Response.bytes(List.filled(1500, 0x33), 200);
      });

      final ep = CatalogEpisode(
        id: 'xbtv_queue_test',
        title: '排隊刪除測試劇集',
        date: '2026',
        url: 'https://www.xiaobaotv.tv/movie/detail/queue.html',
        showId: 'xiaobao',
        showName: '小寶影院',
        parts: [
          CatalogPart(label: '第1集', url: '', streamUrl: 'https://cdn.example.com/ep1.mp4'),
          CatalogPart(label: '第2集', url: '', streamUrl: 'https://cdn.example.com/ep2.mp4'),
          CatalogPart(label: '第3集', url: '', streamUrl: 'https://cdn.example.com/ep3.mp4'),
          CatalogPart(label: '第4集', url: '', streamUrl: 'https://cdn.example.com/ep4.mp4'),
        ],
      );

      final batchFuture = manager.startBatchPartsDownload(
        ep,
        ep.parts,
        concurrency: 2,
        client: client,
      );

      await Future.wait([ep1Started.future, ep2Started.future]);
      await Future<void>.delayed(Duration.zero);

      expect(manager.isDownloading(ep.id, '第1集', showId: 'xiaobao'), isTrue);
      expect(manager.isDownloading(ep.id, '第2集', showId: 'xiaobao'), isTrue);
      expect(manager.isQueued(ep.id, '第3集', showId: 'xiaobao'), isTrue);
      expect(manager.isQueued(ep.id, '第4集', showId: 'xiaobao'), isTrue);
      expect(manager.pendingDownloads.length, equals(4));

      // Delete ongoing 第1集 and queued 第3集 + 第4集, keeping only ongoing 第2集
      final itemsToDelete = [
        manager.getItem(ep.id, '第1集', showId: 'xiaobao')!,
        manager.getItem(ep.id, '第3集', showId: 'xiaobao')!,
        manager.getItem(ep.id, '第4集', showId: 'xiaobao')!,
      ];
      await manager.deleteDownloadItems(itemsToDelete);

      unblockEp1.complete();
      unblockEp2.complete();
      await batchFuture;

      expect(requestedUrls.any((u) => u.contains('ep3.mp4')), isFalse);
      expect(requestedUrls.any((u) => u.contains('ep4.mp4')), isFalse);
      expect(manager.getItem(ep.id, '第1集', showId: 'xiaobao'), isNull);
      expect(manager.getItem(ep.id, '第3集', showId: 'xiaobao'), isNull);
      expect(manager.getItem(ep.id, '第4集', showId: 'xiaobao'), isNull);
      expect(manager.isDownloaded(ep.id, '第2集', showId: 'xiaobao'), isTrue);
    });

    testWidgets('DownloadsScreen delete buttons open selection bottom sheet covering completed, active, and queued episodes',
        (WidgetTester tester) async {
      manager.setDirectoryForTesting(tempDir.path);
      final fDone = File('${tempDir.path}/xbtv_2026_測試影集_第1集.ts')..writeAsBytesSync(List.filled(500, 1));

      final ep = CatalogEpisode(
        id: 'xbtv_999',
        title: '測試影集',
        date: '2026',
        url: 'https://www.xiaobaotv.tv/movie/detail/999.html',
        showId: 'xiaobao',
        showName: '小寶影院',
        parts: [
          CatalogPart(label: '第1集', url: 'https://www.xiaobaotv.tv/movie/play/999-1-1.html'),
          CatalogPart(label: '第2集', url: 'https://www.xiaobaotv.tv/movie/play/999-1-2.html'),
          CatalogPart(label: '第3集', url: 'https://www.xiaobaotv.tv/movie/play/999-1-3.html'),
        ],
      );

      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'xiaobao',
        showName: '小寶影院',
        partLabel: '第1集',
        partUrl: ep.parts[0].url,
        localFilePath: fDone.path,
        date: ep.date,
        downloadedBytes: 500,
        totalBytes: 500,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'xiaobao',
        showName: '小寶影院',
        partLabel: '第2集',
        partUrl: ep.parts[1].url,
        localFilePath: '${tempDir.path}/xbtv_2026_測試影集_第2集.ts',
        date: ep.date,
        downloadedBytes: 250,
        totalBytes: 1000,
        status: DownloadStatus.downloading,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'xiaobao',
        showName: '小寶影院',
        partLabel: '第3集',
        partUrl: ep.parts[2].url,
        localFilePath: '${tempDir.path}/xbtv_2026_測試影集_第3集.ts',
        date: ep.date,
        downloadedBytes: 0,
        totalBytes: 0,
        status: DownloadStatus.queued,
      ));

      await tester.pumpWidget(const MaterialApp(
        home: DownloadsScreen(xiaobaoOnly: true),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('第3集 (排隊中)'), findsOneWidget);

      // Tap episode card delete icon -> opens selection bottom sheet
      await tester.tap(find.byTooltip('刪除此集離線檔案'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('選擇要刪除的集數'), findsOneWidget);
      expect(find.text('第1集'), findsOneWidget);
      expect(find.text('第2集'), findsOneWidget);
      expect(find.text('第3集'), findsOneWidget);
      expect(find.text('停止並刪除所選 (3 集)'), findsOneWidget);

      // Quick-select only active + queued episodes (第2集 & 第3集), keeping completed 第1集
      await tester.ensureVisible(find.text('僅選下載/排隊中 (2)'));
      await tester.tap(find.text('僅選下載/排隊中 (2)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('停止並刪除所選 (2 集)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('delete_sheet_confirm_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(manager.isDownloading(ep.id, '第2集', showId: 'xiaobao'), isFalse);
      expect(manager.isQueued(ep.id, '第3集', showId: 'xiaobao'), isFalse);
      expect(manager.getItem(ep.id, '第2集', showId: 'xiaobao'), isNull);
      expect(manager.getItem(ep.id, '第3集', showId: 'xiaobao'), isNull);
      expect(manager.isDownloaded(ep.id, '第1集', showId: 'xiaobao'), isTrue);
      expect(fDone.existsSync(), isTrue);

      // AppBar delete sweep button also opens selection bottom sheet for remaining item
      await tester.tap(find.byTooltip('選擇刪除下載項目'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('刪除小寶影院下載項目'), findsOneWidget);
      expect(find.text('刪除所選 (1 集)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete_sheet_confirm_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(manager.isDownloaded(ep.id, '第1集', showId: 'xiaobao'), isFalse);
      expect(fDone.existsSync(), isFalse);
    });

    test('Deleting one portal movie series does not affect another series released in the same year',
        () async {
      manager.setDirectoryForTesting(tempDir.path);
      final fileA = File('${tempDir.path}/xbtv_2026_玫瑰戰爭_第1集.ts')..writeAsBytesSync([1, 2, 3]);
      final fileB = File('${tempDir.path}/xbtv_2026_新聞女王2_第1集.ts')..writeAsBytesSync([4, 5, 6]);

      final seriesA = CatalogEpisode(
        id: 'xbtv_101',
        title: '玫瑰戰爭',
        date: '2026',
        url: 'https://www.xiaobaotv.tv/movie/detail/101.html',
        showId: 'xiaobao',
        showName: '小寶影院',
        parts: [CatalogPart(label: '第1集', url: 'https://www.xiaobaotv.tv/movie/play/101-1-1.html')],
      );
      final seriesB = CatalogEpisode(
        id: 'xbtv_202',
        title: '新聞女王2',
        date: '2026',
        url: 'https://www.xiaobaotv.tv/movie/detail/202.html',
        showId: 'xiaobao',
        showName: '小寶影院',
        parts: [CatalogPart(label: '第1集', url: 'https://www.xiaobaotv.tv/movie/play/202-1-1.html')],
      );

      manager.addItemForTesting(DownloadItem(
        episodeId: seriesA.id,
        episodeTitle: seriesA.title,
        showId: 'xiaobao',
        showName: '小寶影院',
        partLabel: '第1集',
        partUrl: seriesA.parts.first.url,
        localFilePath: fileA.path,
        date: '2026',
        downloadedBytes: 3,
        totalBytes: 3,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: seriesB.id,
        episodeTitle: seriesB.title,
        showId: 'xiaobao',
        showName: '小寶影院',
        partLabel: '第1集',
        partUrl: seriesB.parts.first.url,
        localFilePath: fileB.path,
        date: '2026',
        downloadedBytes: 3,
        totalBytes: 3,
        status: DownloadStatus.completed,
      ));

      await manager.deleteEpisodeDownloads(seriesA);

      expect(fileA.existsSync(), isFalse);
      expect(manager.isDownloaded(seriesA.id, '第1集', showId: 'xiaobao'), isFalse);
      expect(fileB.existsSync(), isTrue);
      expect(manager.isDownloaded(seriesB.id, '第1集', showId: 'xiaobao'), isTrue);
      expect(manager.getItemsForEpisode(seriesB).length, equals(1));
    });
  });
}
