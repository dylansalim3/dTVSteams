import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/services/global_search_service.dart';
import 'package:dtvsteams/services/share_service.dart';
import 'package:dtvsteams/services/tv_cast_service.dart';
import 'package:dtvsteams/services/tv_mode_service.dart';
import 'package:dtvsteams/ui/channel_switcher.dart';
import 'package:dtvsteams/ui/episode_card.dart';
import 'package:dtvsteams/ui/send_to_tv_sheet.dart';
import 'package:dtvsteams/ui/share_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.dtvsteams.dtvsteams/share');
  late Directory tempDir;
  final log = <MethodCall>[];

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('dtv_test_share_');
    log.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      log.add(methodCall);
      if (methodCall.method == 'shareFile' ||
          methodCall.method == 'shareFiles' ||
          methodCall.method == 'shareText') {
        return true;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('ShareService Tests', () {
    test('shareText returns false for empty text', () async {
      final success = await ShareService.shareText('');
      expect(success, isFalse);
      expect(log, isEmpty);
    });

    test('shareText invokes native channel when text is provided', () async {
      final success = await ShareService.shareText(
        'https://dtvsteams.pages.dev/?ep=123',
        title: '分享連結',
      );
      expect(success, isTrue);
      expect(log.length, 1);
      expect(log.first.method, 'shareText');
      expect(log.first.arguments['text'], 'https://dtvsteams.pages.dev/?ep=123');
      expect(log.first.arguments['title'], '分享連結');
    });

    test('shareVideoFile returns false when file does not exist', () async {
      final success = await ShareService.shareVideoFile('${tempDir.path}/non_existent.mp4');
      expect(success, isFalse);
      expect(log, isEmpty);
    });

    test('shareVideoFile invokes native channel when file exists', () async {
      final file = File('${tempDir.path}/video.mp4')..writeAsStringSync('dummy');
      final success = await ShareService.shareVideoFile(
        file.path,
        title: '綜藝玩很大 2026-11-08',
      );

      expect(success, isTrue);
      expect(log.length, 1);
      expect(log.first.method, 'shareFile');
      expect(log.first.arguments['filePath'], file.path);
      expect(log.first.arguments['title'], '綜藝玩很大 2026-11-08');
      expect(log.first.arguments['mimeType'], 'video/mp4');
    });

    test('shareVideoFiles filters out missing files and shares existing', () async {
      final f1 = File('${tempDir.path}/p1.mp4')..writeAsStringSync('p1');
      final f2 = File('${tempDir.path}/p2.mp4')..writeAsStringSync('p2');
      final nonExistent = '${tempDir.path}/missing.mp4';

      final success = await ShareService.shareVideoFiles(
        [f1.path, nonExistent, f2.path],
        title: '綜藝玩很大 全部分段',
      );

      expect(success, isTrue);
      expect(log.length, 1);
      expect(log.first.method, 'shareFiles');
      final paths = log.first.arguments['filePaths'] as List;
      expect(paths.length, 2);
      expect(paths, contains(f1.path));
      expect(paths, contains(f2.path));
      expect(paths, isNot(contains(nonExistent)));
    });
  });

  group('YouTubeEpisodeCard Action Button Tests', () {
    testWidgets('renders share link button in download and feed view', (WidgetTester tester) async {
      final ep = CatalogEpisode(
        id: 'ep1',
        title: '【綜藝玩很大】第450集 嘉義 經典大對決',
        date: '2026-11-08',
        url: 'https://example.com/ep1',
        overview: '測試簡介',
        parts: [CatalogPart(label: 'Part 1', url: 'https://example.com/p1')],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                YouTubeEpisodeCard(
                  episode: ep,
                  isDownloadView: true,
                  onPlayTapped: () {},
                  onPartTapped: (_) {},
                  onDeleteTapped: () {},
                ),
                YouTubeEpisodeCard(
                  episode: ep,
                  isDownloadView: false,
                  onPlayTapped: () {},
                  onPartTapped: (_) {},
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byTooltip('分享連結'), findsNWidgets(2));
      expect(find.byIcon(Icons.share_rounded), findsNWidgets(2));
      expect(find.byTooltip('刪除此集離線檔案'), findsOneWidget);
    });

    testWidgets('all list item action buttons share identical 44x44 touch targets and vertical center alignment',
        (WidgetTester tester) async {
      final ep = CatalogEpisode(
        id: 'ep_align',
        title: '【綜藝玩很大】對齊測試集數標題很長很長確保多行標題不影響頂部按鈕對齊',
        date: '2026-11-08',
        url: 'https://example.com/ep_align',
        overview: '測試簡介',
        parts: [CatalogPart(label: 'Part 1', url: 'https://example.com/p1')],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: YouTubeEpisodeCard(
              episode: ep,
              isDownloadView: true,
              onPlayTapped: () {},
              onPartTapped: (_) {},
              onDeleteTapped: () {},
            ),
          ),
        ),
      );

      expect(find.byTooltip('傳送到電視'), findsNothing);

      final playCenter = tester.getCenter(find.byTooltip('播放節目'));
      final favCenter = tester.getCenter(find.byTooltip('加入收藏'));
      final deleteCenter = tester.getCenter(find.byTooltip('刪除此集離線檔案'));
      final shareCenter = tester.getCenter(find.byTooltip('分享連結'));
      final downloadCenter = tester.getCenter(find.byType(TripleCircleDownloadButton));

      expect(favCenter.dy, equals(downloadCenter.dy));
      expect(deleteCenter.dy, equals(downloadCenter.dy));
      expect(shareCenter.dy, equals(downloadCenter.dy));
      expect(playCenter.dy, equals(downloadCenter.dy));

      // Download button is the last (rightmost) button in the action bar.
      expect(downloadCenter.dx, greaterThan(shareCenter.dx));
      expect(shareCenter.dx, greaterThan(deleteCenter.dx));
      expect(deleteCenter.dx, greaterThan(favCenter.dx));

      expect(tester.getSize(find.byTooltip('播放節目')), equals(const Size(44, 44)));
      expect(tester.getSize(find.byTooltip('加入收藏')), equals(const Size(44, 44)));
      expect(tester.getSize(find.byTooltip('刪除此集離線檔案')), equals(const Size(44, 44)));
      expect(tester.getSize(find.byTooltip('分享連結')), equals(const Size(44, 44)));
      expect(tester.getSize(find.byType(TripleCircleDownloadButton)), equals(const Size(44, 44)));

      // Every action button's painted circular background must use the smaller
      // 30x30 visual circle (matching TripleCircleDownloadButton's 30px ring).
      Size visualCircleSize(Finder actionFinder) {
        final circleFinder = find.descendant(
          of: actionFinder,
          matching: find.byWidgetPredicate((widget) {
            if (widget is! Container) return false;
            final deco = widget.decoration;
            return deco is BoxDecoration &&
                deco.shape == BoxShape.circle &&
                deco.color != null;
          }),
        );
        expect(circleFinder, findsOneWidget);
        return tester.getSize(circleFinder);
      }

      expect(visualCircleSize(find.byTooltip('播放節目')), equals(const Size(30, 30)));
      expect(visualCircleSize(find.byTooltip('加入收藏')), equals(const Size(30, 30)));
      expect(visualCircleSize(find.byTooltip('刪除此集離線檔案')), equals(const Size(30, 30)));
      expect(visualCircleSize(find.byTooltip('分享連結')), equals(const Size(30, 30)));
      expect(visualCircleSize(find.byType(TripleCircleDownloadButton)), equals(const Size(30, 30)));
    });
  });

  group('ShareDialog Widget Tests', () {
    testWidgets('renders QR Code, Copy URL, and Share Link buttons', (WidgetTester tester) async {
      final ep = CatalogEpisode(
        id: 'https://example.com/ep1',
        title: '【綜藝玩很大】第450集 嘉義 經典大對決',
        date: '2026-11-08',
        url: 'https://example.com/ep1',
        overview: '測試簡介',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://example.com/p1'),
          CatalogPart(label: 'Part 2', url: 'https://example.com/p2'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShareDialog(
              episode: ep,
              partIndex: 1,
            ),
          ),
        ),
      );

      // Verify QR Code image widget rendered
      expect(find.byType(QrImageView), findsOneWidget);

      // Verify URL preview contains ep and part parameter
      expect(find.textContaining('part=2'), findsOneWidget);

      // Verify Copy Button
      final copyBtn = find.text('複製');
      expect(copyBtn, findsOneWidget);

      // Tap Copy
      await tester.tap(copyBtn);
      await tester.pump();
      expect(find.text('已複製'), findsOneWidget);

      // Tap Share Link
      final shareLinkBtn = find.widgetWithText(ElevatedButton, '分享連結');
      expect(shareLinkBtn, findsOneWidget);
      await tester.tap(shareLinkBtn);
      await tester.pump();

      expect(log.any((call) => call.method == 'shareText'), isTrue);

      // Settle any remaining timers/snackbars
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('shows offline video transfer button when localFilePath exists', (WidgetTester tester) async {
      final localFile = File('${tempDir.path}/test_part.mp4')..writeAsStringSync('content');
      final ep = CatalogEpisode(
        id: 'https://example.com/ep1',
        title: '【綜藝玩很大】第450集 嘉義 經典大對決',
        date: '2026-11-08',
        url: 'https://example.com/ep1',
        overview: '測試簡介',
        parts: [CatalogPart(label: 'Part 1', url: 'https://example.com/p1')],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShareDialog(
              episode: ep,
              partIndex: 0,
              localFilePath: localFile.path,
            ),
          ),
        ),
      );

      final transferBtn = find.text('傳送本機離線影片檔 (MP4)');
      expect(transferBtn, findsOneWidget);

      await tester.tap(transferBtn);
      await tester.pump();

      expect(log.any((call) => call.method == 'shareFile'), isTrue);
    });
  });

  group('YouTube-style Cast Session Tests', () {
    tearDown(() {
      TvCastSessionManager.instance.disconnect();
    });

    test('TvCastSessionManager connects, casts to connected device, and disconnects', () async {
      final requests = <Map<String, dynamic>>[];
      final sender = TvCastSenderService(
        httpClient: MockClient((req) async {
          requests.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      );

      final session = TvCastSessionManager.instance;
      expect(session.isConnected, isFalse);

      await session.connectToTarget(
        const TvCastTarget(host: '192.168.1.88', name: '客廳 Samsung TV'),
        sender: sender,
      );
      expect(session.isConnected, isTrue);
      expect(session.connectedLabel, '客廳 Samsung TV');

      final err = await session.castPayload(
        const TvCastPayload(
          source: GlobalSearchSourceId.duboku,
          id: 'v999',
          title: '繁花',
        ),
        sender: sender,
      );
      expect(err, isNull);
      expect(requests, hasLength(1));
      expect(session.lastCastPayload?.title, '繁花');
      expect(session.isRemotePaused, isFalse);

      // Remote playback control commands (pause -> play -> seekBy -> stop)
      expect(await session.sendRemoteCommand('togglePlay', sender: sender), isNull);
      expect(session.isRemotePaused, isTrue);
      expect(requests.last['command'], 'pause');

      expect(await session.sendRemoteCommand('togglePlay', sender: sender), isNull);
      expect(session.isRemotePaused, isFalse);
      expect(requests.last['command'], 'play');

      expect(await session.sendRemoteCommand('seekBy', deltaSec: 10, sender: sender), isNull);
      expect(requests.last['command'], 'seekBy');
      expect(requests.last['deltaSec'], 10);

      expect(await session.sendRemoteCommand('stop', sender: sender), isNull);
      expect(session.lastCastPayload, isNull);

      // DLNA Smart TV SOAP AVTransport cast verification
      final dlnaSoapActions = <String>[];
      final dlnaSender = TvCastSenderService(
        httpClient: MockClient((req) async {
          dlnaSoapActions.add(req.headers['SOAPACTION'] ?? '');
          return http.Response('<s:Envelope/>', 200);
        }),
      );
      const dlnaTarget = TvCastTarget(
        host: '192.168.1.99',
        port: 49152,
        name: 'Sony Bravia DLNA',
        kind: TvCastTargetKind.dlna,
        controlUrl: 'http://192.168.1.99:49152/AVTransport/control',
      );
      expect(
        await dlnaSender.sendToTv(
          dlnaTarget,
          const TvCastPayload(
            source: GlobalSearchSourceId.duboku,
            id: 'v999',
            title: '繁花',
            resolvedMediaUrl: 'https://cdn.example.com/stream.m3u8',
          ),
        ),
        isNull,
      );
      expect(dlnaSoapActions.any((s) => s.contains('SetAVTransportURI')), isTrue);
      expect(dlnaSoapActions.any((s) => s.contains('#Play')), isTrue);

      session.disconnect();
      expect(session.isConnected, isFalse);
      expect(session.lastCastPayload, isNull);
    });

    testWidgets('showCastDeviceSheet connects pairing code without media and YouTubeMiniCastBar renders & disconnects',
        (WidgetTester tester) async {
      final session = TvCastSessionManager.instance;
      final dummySender = TvCastSenderService(
        httpClient: MockClient((_) async => http.Response('{}', 404)),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: session,
            builder: (context, _) => Scaffold(
              body: Builder(
                builder: (btnContext) => Center(
                  child: IconButton(
                    key: const Key('open_cast_sheet_btn'),
                    icon: const Icon(Icons.cast_rounded),
                    onPressed: () => showCastDeviceSheet(
                      btnContext,
                      senderService: dummySender,
                      sessionManager: session,
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: YouTubeMiniCastBar(
                sessionManager: session,
                onTap: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('youtube_mini_cast_bar')), findsNothing);

      await tester.tap(find.byKey(const Key('open_cast_sheet_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('投放到電視 (Cast)'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('send_to_tv_pair_code_input')));
      await tester.enterText(find.byKey(const Key('send_to_tv_pair_code_input')), 'k8m2xp');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('send_to_tv_pair_send_btn')));
      await tester.tap(find.byKey(const Key('send_to_tv_pair_send_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(session.isConnected, isTrue);
      expect(session.connectedPairingCode, 'K8M2XP');
      expect(find.byKey(const Key('youtube_mini_cast_bar')), findsOneWidget);
      expect(find.textContaining('已連線至 電視配對 K8M2XP'), findsOneWidget);

      await tester.tap(find.byKey(const Key('mini_cast_disconnect_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(session.isConnected, isFalse);
      expect(find.byKey(const Key('youtube_mini_cast_bar')), findsNothing);
    });

    testWidgets('showCastDeviceSheet reserves bottom navigation bar viewPadding so bottom controls are not cut off',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      tester.view.padding = const FakeViewPadding(top: 84, bottom: 126);
      tester.view.viewPadding = const FakeViewPadding(top: 84, bottom: 126);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);

      final session = TvCastSessionManager.instance;
      final dummySender = TvCastSenderService(
        httpClient: MockClient((_) async => http.Response('{}', 404)),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (btnContext) => Center(
                child: IconButton(
                  key: const Key('open_cast_nav_pad_btn'),
                  icon: const Icon(Icons.cast_rounded),
                  onPressed: () => showCastDeviceSheet(
                    btnContext,
                    senderService: dummySender,
                    sessionManager: session,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_cast_nav_pad_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final screenSize = tester.getSize(find.byType(Scaffold));
      final manualBtnRect = tester.getRect(find.byKey(const Key('send_to_tv_manual_btn')));
      expect(manualBtnRect.bottom, lessThanOrEqualTo(screenSize.height - 48.0));
    });

    testWidgets('showChannelSwitcherSheet uses 1 item per row on mobile/tablet and 3 items per row on TV',
        (WidgetTester tester) async {
      // Phone viewport (411dp wide), non-TV -> 1 column
      DeviceProfile().setTvOverrideForTest(false);
      addTearDown(() => DeviceProfile().setTvOverrideForTest(null));
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (btnCtx) => ElevatedButton(
                key: const Key('open_channels_btn'),
                onPressed: () => showUnifiedChannelPicker(
                  context: btnCtx,
                  activeId: ShowChannels.defaultChannel.id,
                  onSelectShow: (_) {},
                  onSelectDuboku: () {},
                  onSelectKubb: () {},
                  onSelectXiaobao: () {},
                  onSelectGirigiri: () {},
                  onSelectKazumi: () {},
                  onSelectXifanacg: () {},
                ),
                child: const Text('Channels'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_channels_btn')));
      await tester.pumpAndSettle();

      final phoneDuboku = tester.getRect(find.byKey(const Key('duboku_entry_button')));
      final phoneKubb = tester.getRect(find.byKey(const Key('kubb_entry_button')));
      final phoneXiaobao = tester.getRect(find.byKey(const Key('xiaobao_entry_button')));
      expect(phoneKubb.top, greaterThan(phoneDuboku.bottom - 1));
      expect(phoneXiaobao.top, greaterThan(phoneKubb.bottom - 1));
      expect(phoneDuboku.width, equals(phoneKubb.width));

      await tester.tap(find.byTooltip('關閉'));
      await tester.pumpAndSettle();

      // Tablet viewport (800dp wide), still non-TV mobile app -> 1 column
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 2.0;

      await tester.tap(find.byKey(const Key('open_channels_btn')));
      await tester.pumpAndSettle();

      final tabletDuboku = tester.getRect(find.byKey(const Key('duboku_entry_button')));
      final tabletKubb = tester.getRect(find.byKey(const Key('kubb_entry_button')));
      final tabletXiaobao = tester.getRect(find.byKey(const Key('xiaobao_entry_button')));
      expect(tabletKubb.top, greaterThan(tabletDuboku.bottom - 1));
      expect(tabletXiaobao.top, greaterThan(tabletKubb.bottom - 1));

      await tester.tap(find.byTooltip('關閉'));
      await tester.pumpAndSettle();

      // TV device -> 3 columns
      DeviceProfile().setTvOverrideForTest(true);
      await tester.tap(find.byKey(const Key('open_channels_btn')));
      await tester.pumpAndSettle();

      final tvDuboku = tester.getRect(find.byKey(const Key('duboku_entry_button')));
      final tvKubb = tester.getRect(find.byKey(const Key('kubb_entry_button')));
      final tvXiaobao = tester.getRect(find.byKey(const Key('xiaobao_entry_button')));
      expect(tvDuboku.top, equals(tvKubb.top));
      expect(tvXiaobao.top, equals(tvDuboku.top));
    });
  });
}
