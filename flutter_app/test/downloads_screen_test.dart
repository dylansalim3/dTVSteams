import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/ui/downloads_screen.dart';
import 'package:dtvsteams/ui/episode_card.dart';
import 'package:dtvsteams/ui/media_library_row.dart';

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

      // 2. Verify Netflix-style MediaLibraryRow is used for each show in descending order
      final rows = find.byType(MediaLibraryRow);
      expect(rows, findsNWidgets(2));

      // Newer date (2026-11-21) appears first under the TV collapsible source section
      expect(find.byType(MediaSourceSection), findsOneWidget);
      expect(find.text('電視節目'), findsOneWidget);
      final row0 = tester.widget<MediaLibraryRow>(rows.at(0));
      final row1 = tester.widget<MediaLibraryRow>(rows.at(1));
      expect(row0.sourceLabel, isNull);
      expect(row0.title, contains('2026-11-21'));
      expect(row1.title, contains('2026-11-08'));
      expect(row1.subtitle, contains('2 集 | 110.0 MB'));

      // 3. Tap the newer show row -> opens DownloadShowEpisodesScreen (secondary detail page)
      await tester.tap(rows.first);
      await tester.pumpAndSettle();

      expect(find.byType(DownloadShowEpisodesScreen), findsOneWidget);
      expect(find.text('Part 1'), findsOneWidget);
      expect(find.byKey(const Key('download_view_more_episodes_btn')), findsOneWidget);

      // 4. Tap top-right Edit/Delete button -> opens delete selection bottom sheet
      await tester.tap(find.byKey(const Key('show_downloads_edit_btn')));
      await tester.pumpAndSettle();

      expect(find.text('選擇要刪除的集數'), findsOneWidget);
      expect(find.text('刪除所選 (1 集)'), findsOneWidget);

      // Confirm deletion
      await tester.tap(find.byKey(const Key('delete_sheet_confirm_btn')));
      await tester.pumpAndSettle();

      expect(f3.existsSync(), isFalse);
      Navigator.of(tester.element(find.byType(DownloadShowEpisodesScreen))).pop();
      await tester.pumpAndSettle();

      // After deleting 2026-11-21, only 1 show row remains
      expect(find.byType(MediaLibraryRow), findsOneWidget);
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

      // Collapsible source section groups under 電視節目; row keeps show title without separate source tag
      expect(find.text('電視節目'), findsOneWidget);
      expect(find.textContaining('綜藝玩很大'), findsWidgets);
      expect(tester.widget<MediaLibraryRow>(find.byType(MediaLibraryRow)).sourceLabel, isNull);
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

      expect(find.textContaining('1 下載中 · 1 排隊中'), findsWidgets);

      // Tap show row -> opens secondary DownloadShowEpisodesScreen listing 第1集, 第2集, 第3集
      await tester.tap(find.byKey(ValueKey('dl_show_${ep.id}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(DownloadShowEpisodesScreen), findsOneWidget);
      expect(find.text('第1集'), findsOneWidget);
      expect(find.text('第2集'), findsOneWidget);
      expect(find.text('第3集'), findsOneWidget);

      // Tap top-right edit button -> opens selection bottom sheet
      await tester.tap(find.byKey(const Key('show_downloads_edit_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('選擇要刪除的集數'), findsOneWidget);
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

      // Return to DownloadsScreen and tap AppBar delete sweep button
      Navigator.of(tester.element(find.byType(DownloadShowEpisodesScreen))).pop();
      await tester.pumpAndSettle();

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

    testWidgets('DownloadManager syncs Android background download service and checks battery exemption',
        (WidgetTester tester) async {
      final calls = <MethodCall>[];
      const bgChannel = MethodChannel('com.dtvsteams.dtvsteams/background_download');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(bgChannel, (call) async {
        calls.add(call);
        if (call.method == 'isIgnoringBatteryOptimizations') {
          return false;
        }
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(bgChannel, null),
      );

      manager.setDirectoryForTesting(tempDir.path);
      manager.addItemForTesting(DownloadItem(
        episodeId: 'xbtv_bg_test',
        episodeTitle: '背景下載測試',
        showId: 'xiaobao',
        showName: '小寶影院',
        partLabel: '第1集',
        partUrl: 'https://www.xiaobaotv.tv/movie/play/1-1-1.html',
        localFilePath: '${tempDir.path}/xbtv_bg.ts',
        date: '2026',
        downloadedBytes: 256,
        totalBytes: 1024,
        status: DownloadStatus.downloading,
      ));
      await tester.pump();

      expect(
        calls.any((c) =>
            c.method == 'startOrUpdateDownloadService' &&
            (c.arguments as Map)['title'].toString().contains('背景下載測試')),
        isTrue,
      );

      await tester.pumpWidget(const MaterialApp(home: DownloadsScreen()));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('開啟電池豁免以確保背景與鎖屏持續下載'), findsOneWidget);
      await tester.tap(find.byKey(const Key('downloads_battery_exempt_btn')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(calls.any((c) => c.method == 'requestIgnoreBatteryOptimizations'), isTrue);

      // Stopping/deleting remaining active download stops foreground service cleanly
      await manager.deleteAllDownloads();
      await tester.pump();
      expect(calls.any((c) => c.method == 'stopDownloadService'), isTrue);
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

    testWidgets(
        '4-source collapsible sections isolate duplicate titles across sources and sort time descending across Downloads, Favorites, and History',
        (WidgetTester tester) async {
      final favorites = FavoritesManager()..clearForTesting();
      final history = PlaybackHistoryManager()..clearForTesting();
      addTearDown(() {
        favorites.clearForTesting();
        history.clearForTesting();
      });

      final fTv = File('${tempDir.path}/tv_dup.mp4')..writeAsBytesSync([1]);
      final fDb = File('${tempDir.path}/db_dup.ts')..writeAsBytesSync([1]);
      final fKbOlder = File('${tempDir.path}/kb_old.ts')..writeAsBytesSync([1]);
      final fKbNewer = File('${tempDir.path}/kb_new.ts')..writeAsBytesSync([1]);
      final fXb = File('${tempDir.path}/xb_dup.ts')..writeAsBytesSync([1]);

      // Add duplicate title "玫瑰戰爭" across 4 sources + two Kubb items ordered by updatedAtMs
      manager.addItemForTesting(DownloadItem(
        episodeId: 'https://srgoideas.com/rose',
        episodeTitle: '綜藝玩很大 玫瑰戰爭',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: 'https://srgoideas.com/rose/1',
        localFilePath: fTv.path,
        date: '2026-11-20',
        updatedAtMs: 1000,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'dbku_999',
        episodeTitle: '獨播庫 玫瑰戰爭',
        showId: 'dbku',
        showName: '獨播庫',
        partLabel: '第1集',
        partUrl: 'https://www.dbku.tv/vodplay/999-1-1.html',
        localFilePath: fDb.path,
        date: '2026',
        updatedAtMs: 2000,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'kubb_101',
        episodeTitle: '酷播 較早電影',
        showId: 'kubb',
        showName: '酷播',
        partLabel: 'HD',
        partUrl: 'https://kubb.tv/v-101/',
        localFilePath: fKbOlder.path,
        date: '2026',
        updatedAtMs: 1500,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'kubb_102',
        episodeTitle: '酷播 玫瑰戰爭',
        showId: 'kubb',
        showName: '酷播',
        partLabel: 'HD',
        partUrl: 'https://kubb.tv/v-102/',
        localFilePath: fKbNewer.path,
        date: '2026',
        updatedAtMs: 3000,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'xbtv_505',
        episodeTitle: '小寶影院 玫瑰戰爭',
        showId: 'xiaobao',
        showName: '小寶影院',
        partLabel: '第1集',
        partUrl: 'https://www.xiaobaotv.tv/movie/play/505-1-1.html',
        localFilePath: fXb.path,
        date: '2026',
        updatedAtMs: 4000,
        status: DownloadStatus.completed,
      ));

      await favorites.addFavorite(CatalogEpisode(
        id: 'dbku_999',
        title: '獨播庫 玫瑰戰爭',
        date: '2026',
        url: 'https://www.dbku.tv/voddetail/999.html',
        showId: 'dbku',
        showName: '獨播庫',
        parts: [],
      ));
      await favorites.addFavorite(CatalogEpisode(
        id: 'xbtv_505',
        title: '小寶影院 玫瑰戰爭',
        date: '2026',
        url: 'https://www.xiaobaotv.tv/movie/detail/505.html',
        showId: 'xiaobao',
        showName: '小寶影院',
        parts: [],
      ));

      final now = DateTime.now();
      history.addRecordForTesting(PlaybackRecord(
        episodeId: 'kubb_101',
        partLabel: 'HD',
        positionMs: 1000,
        durationMs: 10000,
        updatedAt: now.subtract(const Duration(hours: 2)),
        episodeTitle: '酷播 較早紀錄',
        showName: '酷播',
      ));
      history.addRecordForTesting(PlaybackRecord(
        episodeId: 'kubb_102',
        partLabel: 'HD',
        positionMs: 2000,
        durationMs: 10000,
        updatedAt: now,
        episodeTitle: '酷播 最新紀錄',
        showName: '酷播',
      ));

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: DownloadsScreen()));
      await tester.pumpAndSettle();

      // Downloads tab renders 4 separate collapsible sections with no redundant row sourceLabel
      expect(find.byType(MediaSourceSection), findsNWidgets(4));
      expect(find.text('電視節目'), findsOneWidget);
      expect(find.text('獨播庫'), findsOneWidget);
      expect(find.text('酷播'), findsOneWidget);
      expect(find.text('小寶影院'), findsOneWidget);

      final dlRows = tester.widgetList<MediaLibraryRow>(find.byType(MediaLibraryRow)).toList();
      expect(dlRows.length, 5);
      expect(dlRows.every((r) => r.sourceLabel == null), isTrue);
      // Within 酷播 section, newer download (updatedAtMs 3000) precedes older (1500)
      final kubbTitles = dlRows
          .where((r) => r.title == '玫瑰戰爭' || r.title == '較早電影')
          .map((r) => r.title)
          .toList();
      expect(kubbTitles.indexOf('玫瑰戰爭'), lessThan(kubbTitles.indexOf('較早電影')));

      // Collapsing 酷播 hides its 2 rows without affecting other sources
      await tester.tap(find.byKey(const Key('source_section_kubb')));
      await tester.pumpAndSettle();
      expect(find.text('較早電影'), findsNothing);
      expect(find.byType(MediaLibraryRow), findsNWidgets(3));

      // Switch to Favorites tab -> collapsible source headers & no row sourceLabel
      await tester.tap(find.textContaining('收藏'));
      await tester.pumpAndSettle();
      expect(find.byType(MediaSourceSection), findsNWidgets(2));
      expect(find.text('獨播庫'), findsOneWidget);
      expect(find.text('小寶影院'), findsOneWidget);
      expect(
        tester.widgetList<MediaLibraryRow>(find.byType(MediaLibraryRow)).every((r) => r.sourceLabel == null),
        isTrue,
      );

      // Switch to History tab -> flat merged list (no section headers), newest
      // record first, each row badged with its source.
      await tester.tap(find.text('觀看紀錄').last);
      await tester.pumpAndSettle();
      expect(find.byType(MediaSourceSection), findsNothing);
      final histRows = tester.widgetList<MediaLibraryRow>(find.byType(MediaLibraryRow)).toList();
      expect(histRows.length, 2);
      // Every history row carries a source badge.
      expect(histRows.every((r) => r.sourceLabel == '酷播'), isTrue);
      expect(histRows.first.title, '最新紀錄');
      expect(histRows.last.title, '較早紀錄');
    });

    testWidgets(
        'TV show 3-part episode deduplicates mixed disk-scanned/URL IDs, avoids 4-part inflation, and sorts Part 1..3 cleanly',
        (WidgetTester tester) async {
      manager.setDirectoryForTesting(tempDir.path);
      final f1 = File('${tempDir.path}/mr_player_2026-11-22_綜藝玩很大_2026-11-22_台中_前輩說了算_Part 1.mp4')
        ..writeAsBytesSync(List.filled(200, 1));
      final f2 = File('${tempDir.path}/mr_player_2026-11-22_綜藝玩很大_2026-11-22_台中_前輩說了算_Part 2.mp4')
        ..writeAsBytesSync(List.filled(300, 2));
      final f3 = File('${tempDir.path}/mr_player_2026-11-22_綜藝玩很大_2026-11-22_台中_前輩說了算_Part 3.mp4')
        ..writeAsBytesSync(List.filled(100, 3));

      // Simulate disk-scanned Part 1 with date_title ID, plus Part 3 & Part 2 out of order with URL ID,
      // plus a duplicate Part1 entry with slightly different ID format.
      manager.addItemForTesting(DownloadItem(
        episodeId: '2026-11-22_綜藝玩很大 2026-11-22 台中 前輩說了算',
        episodeTitle: '綜藝玩很大 2026-11-22 台中 前輩說了算',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: '',
        localFilePath: f1.path,
        date: '2026-11-22',
        downloadedBytes: 200 * 1024 * 1024,
        totalBytes: 200 * 1024 * 1024,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-22/',
        episodeTitle: '綜藝玩很大 2026-11-22 台中 前輩說了算',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 3',
        partUrl: 'https://srgoideas.com/ep22/3/',
        localFilePath: f3.path,
        date: '2026-11-22',
        downloadedBytes: 100 * 1024 * 1024,
        totalBytes: 300 * 1024 * 1024,
        status: DownloadStatus.downloading,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-22/',
        episodeTitle: '綜藝玩很大 2026-11-22 台中 前輩說了算',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 2',
        partUrl: 'https://srgoideas.com/ep22/2/',
        localFilePath: f2.path,
        date: '2026-11-22',
        downloadedBytes: 300 * 1024 * 1024,
        totalBytes: 300 * 1024 * 1024,
        status: DownloadStatus.completed,
      ));
      // Duplicate Part1 alias pointing to same episode
      manager.addItemForTesting(DownloadItem(
        episodeId: 'https://srgoideas.com/%E7%B6%9C%E8%97%9D%E7%8E%A9%E5%BE%88%E5%A4%A7-2026-11-22',
        episodeTitle: '綜藝玩很大 2026-11-22 台中 前輩說了算',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part1',
        partUrl: 'https://srgoideas.com/ep22/',
        localFilePath: f1.path,
        date: '2026-11-22',
        downloadedBytes: 200 * 1024 * 1024,
        totalBytes: 200 * 1024 * 1024,
        status: DownloadStatus.completed,
      ));

      await tester.pumpWidget(const MaterialApp(home: DownloadsScreen()));
      await tester.pump(const Duration(milliseconds: 100));

      // Must collapse into exactly 1 show row with 3 parts (600.0 MB total), NOT duplicated or inflated to 4!
      expect(find.byType(MediaLibraryRow), findsOneWidget);
      expect(find.textContaining('600.0 MB • 1 部節目 (1 下載中)'), findsOneWidget);
      final row = tester.widget<MediaLibraryRow>(find.byType(MediaLibraryRow));
      expect(row.subtitle, equals('3 集 (1 下載中) | 600.0 MB'));

      // Tap into DownloadShowEpisodesScreen -> parts must be ordered Part 1, Part 2, Part 3
      await tester.tap(find.byType(MediaLibraryRow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(DownloadShowEpisodesScreen), findsOneWidget);
      final partRows = tester.widgetList<MediaLibraryRow>(find.byType(MediaLibraryRow)).toList();
      expect(partRows.map((r) => r.title).toList(), equals(['Part 1', 'Part 2', 'Part 3']));
      expect(find.byKey(const ValueKey('pause_episode_item_Part 3')), findsOneWidget);
    });

    test('Network drop pauses download with waitingForNetwork and auto-resumes via Range once connection resumes',
        () async {
      manager.setDirectoryForTesting(tempDir.path);
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_net_resume/',
        title: '綜藝玩很大 2026-12-01 宜蘭 網路續傳測試',
        date: '2026-12-01',
        url: 'https://srgoideas.com/ep_net_resume/',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        parts: [
          CatalogPart(
            label: 'Part 1',
            url: 'https://srgoideas.com/ep_net_resume/',
            streamUrl: 'https://cdn.example.com/resume.mp4',
          ),
        ],
      );

      // Seed valid partial file (1200 bytes) on disk and simulate connection loss (SocketException)
      final partPath =
          '${tempDir.path}/mr_player_2026-12-01_綜藝玩很大_2026-12-01_宜蘭_網路續傳測試_Part 1.mp4';
      File(partPath).writeAsBytesSync(List.filled(1200, 0x41));

      final offlineClient = MockClient.streaming((request, bodyStream) async {
        throw const SocketException('Network is unreachable');
      });

      final firstOk = await manager.startDownload(
        ep,
        ep.parts.first,
        client: offlineClient,
        retryDelay: Duration.zero,
      );
      expect(firstOk, isFalse);

      final waitingItem = manager.getItem(ep.id, 'Part 1', showId: 'mr_player', title: ep.title);
      expect(waitingItem, isNotNull);
      expect(waitingItem!.status, DownloadStatus.paused);
      expect(waitingItem.waitingForNetwork, isTrue);
      expect(waitingItem.error, contains('連線恢復後將自動續傳'));
      expect(manager.waitingForNetworkDownloads, hasLength(1));

      // Connection returns -> handleNetworkRestoredForTesting automatically resumes with Range bytes=1200-
      String? seenRangeHeader;
      final onlineClient = MockClient.streaming((request, bodyStream) async {
        if (request.url.toString() == ep.parts.first.url) {
          return http.StreamedResponse(
            Stream.value(
              '<video><source src="https://cdn.example.com/resume.mp4"></video>'.codeUnits,
            ),
            200,
          );
        }
        seenRangeHeader = request.headers['Range'];
        final remaining = List.filled(800, 0x42);
        return http.StreamedResponse(
          Stream.value(remaining),
          206,
          contentLength: remaining.length,
        );
      });

      final resumedCount = await manager.handleNetworkRestoredForTesting(client: onlineClient);
      expect(resumedCount, equals(1));
      expect(seenRangeHeader, equals('bytes=1200-'));
      expect(manager.isDownloaded(ep.id, 'Part 1', showId: 'mr_player', title: ep.title), isTrue);
      expect(waitingItem.waitingForNetwork, isFalse);
      expect(waitingItem.downloadedBytes, equals(2000));
      expect(File(partPath).lengthSync(), equals(2000));
    });

    test('Manual pause does not auto-resume on network restore, while explicit resumePendingDownloads resumes it',
        () async {
      manager.setDirectoryForTesting(tempDir.path);
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_manual_pause/',
        title: '綜藝玩很大 2026-12-02 台北 手動暫停測試',
        date: '2026-12-02',
        url: 'https://srgoideas.com/ep_manual_pause/',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_manual_pause/'),
        ],
      );

      final partPath =
          '${tempDir.path}/mr_player_2026-12-02_綜藝玩很大_2026-12-02_台北_手動暫停測試_Part 1.mp4';
      File(partPath).writeAsBytesSync(List.filled(1200, 0x31));
      final item = DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: ep.parts.first.url,
        localFilePath: partPath,
        date: ep.date,
        downloadedBytes: 1200,
        totalBytes: 2000,
        status: DownloadStatus.downloading,
      );
      manager.addItemForTesting(item);

      await manager.pauseDownload(item);
      expect(item.status, DownloadStatus.paused);
      expect(item.waitingForNetwork, isFalse);

      int fetchCount = 0;
      final client = MockClient.streaming((request, bodyStream) async {
        fetchCount++;
        if (request.url.toString() == ep.parts.first.url) {
          return http.StreamedResponse(
            Stream.value('<video><source src="https://cdn.example.com/p.mp4"></video>'.codeUnits),
            200,
          );
        }
        final rem = List.filled(800, 0x32);
        return http.StreamedResponse(Stream.value(rem), 206, contentLength: rem.length);
      });

      // Network restore ignores manually paused item
      final autoCount = await manager.handleNetworkRestoredForTesting(client: client);
      expect(autoCount, equals(0));
      expect(fetchCount, equals(0));

      // Explicit user resume resumes and completes it
      final manualCount = await manager.resumePendingDownloads(
        client: client,
        retryDelay: Duration.zero,
      );
      expect(manualCount, equals(1));
      expect(manager.isDownloaded(ep.id, 'Part 1', showId: 'mr_player', title: ep.title), isTrue);
    });

    test('pauseDownload cancels active streaming MP4 immediately, and pauseAllDownloads + scoped resumePendingDownloads work accurately',
        () async {
      manager.setDirectoryForTesting(tempDir.path);
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_instant_pause/',
        title: '綜藝玩很大 2026-12-03 高雄 即時暫停測試',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_instant_pause/',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        parts: [
          CatalogPart(
            label: 'Part 1',
            url: 'https://srgoideas.com/ep_instant_pause/',
            streamUrl: 'https://cdn.example.com/stream_pause.mp4',
          ),
        ],
      );

      final chunkController = StreamController<List<int>>();
      final streamStarted = Completer<void>();
      final streamClient = MockClient.streaming((request, bodyStream) async {
        if (request.url.toString() == ep.parts.first.url) {
          return http.StreamedResponse(
            Stream.value('<video><source src="https://cdn.example.com/stream_pause.mp4"></video>'.codeUnits),
            200,
          );
        }
        if (!streamStarted.isCompleted) streamStarted.complete();
        return http.StreamedResponse(chunkController.stream, 200, contentLength: 5000);
      });

      final dlFuture = manager.startDownload(
        ep,
        ep.parts.first,
        client: streamClient,
        retryDelay: Duration.zero,
      );

      await streamStarted.future;
      chunkController.add(List.filled(1400, 0x41));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final item = manager.getItem(ep.id, 'Part 1', showId: 'mr_player', title: ep.title)!;
      await manager.pauseDownload(item);

      // Sending another chunk after pause must NOT advance downloadedBytes or hang dlFuture
      if (!chunkController.isClosed) {
        chunkController.add(List.filled(1000, 0x42));
      }
      final ok = await dlFuture.timeout(const Duration(seconds: 2));
      expect(ok, isFalse);
      expect(item.status, DownloadStatus.paused);
      expect(File(item.localFilePath).lengthSync(), equals(1400));
      await chunkController.close();

      // Add a paused TV item and a paused Kubb item, plus an active queued item
      final tvQueued = DownloadItem(
        episodeId: 'tv_q',
        episodeTitle: 'TV排隊',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: 'https://srgoideas.com/tv_q/',
        localFilePath: '${tempDir.path}/tv_q.mp4',
        date: '2026-12-03',
        status: DownloadStatus.queued,
      );
      final kubbPaused = DownloadItem(
        episodeId: 'kubb_500',
        episodeTitle: '酷播電影',
        showId: 'kubb',
        showName: '酷播',
        partLabel: 'HD',
        partUrl: 'https://kubb.tv/play/500/',
        localFilePath: '${tempDir.path}/kubb_500.ts',
        date: '2026',
        status: DownloadStatus.paused,
      );
      manager.addItemForTesting(tvQueued);
      manager.addItemForTesting(kubbPaused);

      final pausedCount = await manager.pauseAllDownloads(
        filter: (it) => it.showId == 'mr_player',
      );
      expect(pausedCount, equals(1));
      expect(tvQueued.status, DownloadStatus.paused);

      final requested = <String>[];
      final scopedClient = MockClient.streaming((request, bodyStream) async {
        requested.add(request.url.toString());
        if (request.url.toString() == ep.parts.first.url) {
          return http.StreamedResponse(
            Stream.value('<video><source src="https://cdn.example.com/stream_pause.mp4"></video>'.codeUnits),
            200,
          );
        }
        if (request.url.toString().contains('stream_pause.mp4')) {
          return http.StreamedResponse(Stream.value(List.filled(600, 0x43)), 206, contentLength: 600);
        }
        return http.StreamedResponse(
          Stream.value('<video><source src="https://cdn.example.com/tv_q.mp4"></video>'.codeUnits),
          200,
        );
      });

      await manager.resumePendingDownloads(
        filter: (it) => it.showId == 'mr_player',
        client: scopedClient,
        retryDelay: Duration.zero,
      );
      expect(requested.any((u) => u.contains('kubb.tv')), isFalse);
      expect(kubbPaused.status, DownloadStatus.paused);
    });

    test('disk scan does not report a saved remote playlist as downloaded', () async {
      manager.setDirectoryForTesting(tempDir.path);
      final file = File('${tempDir.path}/kubb_2026-12-16_Example_Part 1.mp4')
        ..writeAsStringSync('#EXTM3U\n#EXTINF:5,\nhttps://cdn.example/segment.ts\n');
      await manager.refreshDisk();
      final item = manager.items.values.firstWhere((item) => item.localFilePath == file.path);
      expect(item.status, DownloadStatus.failed);
      expect(manager.isDownloaded(item.episodeId, item.partLabel, showId: item.showId, title: item.episodeTitle), isFalse);
    });

    test('unsupported HLS layouts cannot be marked as completed downloads', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tempDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
        SettingsManager().resetForTesting();
        manager.resetInitializedForTesting();
      });
      SettingsManager().resetForTesting(customDownloadPath: tempDir.path);
      manager.setDirectoryForTesting(tempDir.path);
      for (final tag in ['#EXT-X-MAP:URI="init.mp4"', '#EXT-X-BYTERANGE:100@0']) {
        final ep = CatalogEpisode(id: 'https://example.com/${tag.hashCode}', title: tag, date: '',
          url: 'https://example.com/video', showId: 'kubb',
          parts: [CatalogPart(label: 'Part 1', url: '', streamUrl: 'https://cdn.example/playlist.m3u8')]);
        final client = MockClient((request) async => request.url.path.endsWith('.m3u8')
            ? http.Response('#EXTM3U\n$tag\n#EXTINF:5,\nsegment.ts\n#EXT-X-ENDLIST\n', 200)
            : http.Response.bytes(List.filled(188 * 4, 0x47), 200));
        expect(await manager.startDownload(ep, ep.parts.first, client: client, retryDelay: Duration.zero), isFalse);
        expect(manager.isDownloaded(ep.id, 'Part 1', showId: ep.showId, title: ep.title), isFalse);
      }
    });

    test('each source downloads HLS media, including playlists without a file extension', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tempDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
        SettingsManager().resetForTesting();
        manager.resetInitializedForTesting();
      });
      SettingsManager().resetForTesting(customDownloadPath: tempDir.path);
      manager.setDirectoryForTesting(tempDir.path);
      final segment = List<int>.generate(188 * 4, (i) => i % 188 == 0 ? 0x47 : 0x55);
      const sources = ['mr_player', 'dbku', 'kubb', 'xiaobao', 'nunuyy', 'huarenok', 'kkys20', 'girigiri', 'kazumi', 'xifanacg'];
      for (final source in sources) {
        for (final mode in ['suffix', 'mime', 'body']) {
          final playlistPath = mode == 'suffix' ? 'stream.m3u8' : 'stream';
          final day = mode == 'suffix' ? '01' : mode == 'mime' ? '02' : '03';
          final ep = CatalogEpisode(
            id: 'https://example.com/$source/$mode', title: '$source $mode', date: '2026-12-$day',
            url: 'https://example.com/$source/$mode', showId: source,
            parts: [CatalogPart(label: 'Part 1', url: '', streamUrl: 'https://cdn.example.com/$playlistPath')],
          );
          var fetchedSegment = false;
          final client = MockClient((request) async {
            if (request.url.path.endsWith('/segment.ts')) {
              fetchedSegment = true;
              return http.Response.bytes(segment, 200);
            }
            return http.Response('#EXTM3U\n#EXTINF:4,\nsegment.ts\n#EXT-X-ENDLIST\n', 200,
                headers: {'content-type': mode == 'mime' ? 'application/vnd.apple.mpegurl' : 'text/plain'});
          });
          expect(await manager.startDownload(ep, ep.parts.first, client: client, retryDelay: Duration.zero), isTrue,
              reason: '$source $mode');
          expect(fetchedSegment, isTrue, reason: '$source $mode');
          final file = manager.getLocalFile(ep.id, 'Part 1', showId: source, title: ep.title);
          expect(file, isNotNull, reason: '$source $mode');
          expect(await file!.readAsBytes(), segment, reason: '$source $mode');
          expect(DownloadManager.isHlsPlaylistFile(file), isFalse);
        }
      }
    });

    test('HLS partial .hls_parts bytes are preserved in downloadedBytes across network drop and init() reload',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
        return tempDir.path;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
        SettingsManager().resetForTesting();
        manager.resetInitializedForTesting();
      });

      SettingsManager().resetForTesting(customDownloadPath: tempDir.path);
      manager.setDirectoryForTesting(tempDir.path);

      final ep = CatalogEpisode(
        id: 'xbtv_hls_partial',
        title: 'HLS 續傳進度測試',
        date: '2026',
        url: 'https://www.xiaobaotv.tv/movie/detail/88.html',
        showId: 'xiaobao',
        showName: '小寶影院',
        parts: [
          CatalogPart(
            label: '第1集',
            url: '',
            streamUrl: 'https://cdn.example.com/hls/index.m3u8',
          ),
        ],
      );

      final hlsClient = MockClient((request) async {
        final u = request.url.toString();
        if (u.endsWith('index.m3u8')) {
          return http.Response(
            '#EXTM3U\n#EXTINF:5.0,\nseg0.ts\n#EXTINF:5.0,\nseg1.ts\n',
            200,
          );
        }
        if (u.endsWith('seg0.ts')) {
          return http.Response.bytes(List.filled(512, 0x55), 200);
        }
        throw const SocketException('Network is unreachable');
      });

      final ok = await manager.startDownload(
        ep,
        ep.parts.first,
        client: hlsClient,
        retryDelay: Duration.zero,
      );
      expect(ok, isFalse);

      final partialItem = manager.getItem(ep.id, '第1集', showId: 'xiaobao', title: ep.title);
      expect(partialItem, isNotNull);
      expect(partialItem!.status, DownloadStatus.paused);
      expect(partialItem.waitingForNetwork, isTrue);
      expect(partialItem.downloadedBytes, equals(512));

      // Reload from manifest.json via init() and verify HLS partial bytes remain 512
      manager.clearForTesting();
      manager.resetInitializedForTesting();
      await manager.init();

      final reloaded = manager.getItem(ep.id, '第1集', showId: 'xiaobao', title: ep.title);
      expect(reloaded, isNotNull);
      expect(reloaded!.downloadedBytes, equals(512));
    });

    testWidgets('DownloadsScreen renders without overflow on 340px width, supports Pause All, and shows scoped empty state',
        (WidgetTester tester) async {
      addTearDown(() {
        SettingsManager().resetForTesting();
      });

      SettingsManager().resetForTesting(customDownloadPath: tempDir.path);
      manager.setDirectoryForTesting(tempDir.path);

      manager.addItemForTesting(DownloadItem(
        episodeId: 'kubb_1',
        episodeTitle: '酷播測試電影',
        showId: 'kubb',
        showName: '酷播',
        partLabel: 'HD',
        partUrl: 'https://kubb.tv/play/1/',
        localFilePath: '${tempDir.path}/kubb_1.ts',
        date: '2026',
        status: DownloadStatus.downloading,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: 'kubb_2',
        episodeTitle: '酷播暫停電影',
        showId: 'kubb',
        showName: '酷播',
        partLabel: 'HD',
        partUrl: 'https://kubb.tv/play/2/',
        localFilePath: '${tempDir.path}/kubb_2.ts',
        date: '2026',
        status: DownloadStatus.paused,
      ));

      tester.view.physicalSize = const Size(340, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(
        home: DownloadsScreen(kubbOnly: true),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('downloads_pause_all_btn')), findsOneWidget);
      expect(find.byKey(const Key('downloads_resume_all_btn')), findsOneWidget);
      expect(find.text('還原預設'), findsOneWidget);
      expect(find.text('變更位置'), findsOneWidget);

      await tester.tap(find.byKey(const Key('downloads_pause_all_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(manager.activeDownloads, isEmpty);
      expect(find.textContaining('已暫停 1 個下載任務'), findsOneWidget);

      // Scoped empty state for xiaobaoOnly shows 小寶影院 instead of generic or Duboku text
      await tester.pumpWidget(const MaterialApp(
        home: DownloadsScreen(xiaobaoOnly: true),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('尚無小寶影院離線影片'), findsOneWidget);
      expect(find.text('返回瀏覽小寶影院'), findsOneWidget);
    });

    testWidgets('DownloadShowEpisodesScreen confirms before single delete and guards empty partUrl resume',
        (WidgetTester tester) async {
      manager.setDirectoryForTesting(tempDir.path);
      final f1 = File('${tempDir.path}/confirm_p1.mp4')..writeAsBytesSync(List.filled(256, 1));
      final ep = CatalogEpisode(
        id: 'ep_confirm_del',
        title: '綜藝玩很大 2026-12-04 確認測試',
        date: '2026-12-04',
        url: 'https://srgoideas.com/confirm/',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/confirm/1'),
          CatalogPart(label: 'Part 2', url: ''),
        ],
      );

      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: ep.parts[0].url,
        localFilePath: f1.path,
        date: ep.date,
        downloadedBytes: 256,
        totalBytes: 256,
        status: DownloadStatus.completed,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 2',
        partUrl: '',
        localFilePath: '${tempDir.path}/confirm_p2.mp4',
        date: ep.date,
        status: DownloadStatus.paused,
      ));

      await tester.pumpWidget(MaterialApp(
        home: DownloadShowEpisodesScreen(episode: ep),
      ));
      await tester.pumpAndSettle();

      // Tapping paused item with empty partUrl shows helpful message instead of fake resume toast
      await tester.tap(find.byKey(const ValueKey('dl_part_Part 2_1')));
      await tester.pump();
      expect(find.text('此項目缺少下載來源網址，請前往詳情頁重新下載'), findsOneWidget);

      // Tapping single delete icon asks for confirmation first
      await tester.tap(find.byKey(const ValueKey('delete_episode_item_Part 1')));
      await tester.pumpAndSettle();
      expect(find.text('刪除離線檔案'), findsOneWidget);
      expect(f1.existsSync(), isTrue);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(f1.existsSync(), isTrue);

      await tester.tap(find.byKey(const ValueKey('delete_episode_item_Part 1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除'));
      await tester.pumpAndSettle();
      expect(f1.existsSync(), isFalse);
      expect(find.textContaining('已刪除 Part 1'), findsOneWidget);
    });

    testWidgets('YouTubeEpisodeCard distinguishes waiting-for-network/paused badges from hard-failed and hides batch button when all parts active/queued',
        (WidgetTester tester) async {
      manager.setDirectoryForTesting(tempDir.path);
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/badge_test/',
        title: '綜藝玩很大 2026-12-05 狀態區分測試',
        date: '2026-12-05',
        url: 'https://srgoideas.com/badge_test/',
        showId: 'mr_player',
        showName: '綜藝玩很大',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/badge_test/1'),
          CatalogPart(label: 'Part 2', url: 'https://srgoideas.com/badge_test/2'),
        ],
      );

      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: ep.parts[0].url,
        localFilePath: '${tempDir.path}/badge_p1.mp4',
        date: ep.date,
        status: DownloadStatus.paused,
        waitingForNetwork: true,
      ));
      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 2',
        partUrl: ep.parts[1].url,
        localFilePath: '${tempDir.path}/badge_p2.mp4',
        date: ep.date,
        status: DownloadStatus.downloading,
      ));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: YouTubeEpisodeCard(
            episode: ep,
            onPlayTapped: () {},
            onPartTapped: (_) {},
          ),
        ),
      ));
      await tester.pump();

      expect(find.text('等待網路 1'), findsOneWidget);
      expect(find.textContaining('下載失敗'), findsNothing);

      // Now make Part 1 queued as well -> all parts active/queued, so batch button in sheet must be hidden
      manager.addItemForTesting(DownloadItem(
        episodeId: ep.id,
        episodeTitle: ep.title,
        showId: 'mr_player',
        showName: '綜藝玩很大',
        partLabel: 'Part 1',
        partUrl: ep.parts[0].url,
        localFilePath: '${tempDir.path}/badge_p1.mp4',
        date: ep.date,
        status: DownloadStatus.queued,
      ));

      await tester.tap(find.byType(TripleCircleDownloadButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('下載分段管理'), findsOneWidget);
      expect(find.textContaining('一鍵下載全集'), findsNothing);
    });

    test('All 9 VOD portal screens open unified DownloadsScreen without single-source scoping', () {
      const portalFiles = [
        'lib/ui/duboku_screen.dart',
        'lib/ui/kubb_screen.dart',
        'lib/ui/xiaobao_screen.dart',
        'lib/ui/nunuyy_screen.dart',
        'lib/ui/huarenok_screen.dart',
        'lib/ui/kkys20_screen.dart',
        'lib/ui/girigiri_screen.dart',
        'lib/ui/kazumi_screen.dart',
        'lib/ui/xifanacg_screen.dart',
      ];
      final scopedFlagRegex = RegExp(
        r'\b(dubokuOnly|kubbOnly|xiaobaoOnly|nunuyyOnly|huarenokOnly|kkys20Only|girigiriOnly|kazumiOnly|xifanacgOnly)\s*:\s*true',
      );
      for (final path in portalFiles) {
        final content = File(path).readAsStringSync();
        expect(
          scopedFlagRegex.hasMatch(content),
          isFalse,
          reason: '$path must open unified DownloadsScreen across all sources',
        );
      }
    });
  });
}
