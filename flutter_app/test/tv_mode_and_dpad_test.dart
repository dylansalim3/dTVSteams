import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/main.dart';
import 'package:dtvsteams/services/playback_bridge.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/services/tv_mode_service.dart';
import 'package:dtvsteams/services/update_manager.dart';
import 'package:dtvsteams/ui/about_update_dialog.dart';
import 'package:dtvsteams/ui/channel_switcher.dart';
import 'package:dtvsteams/ui/media_library_row.dart';
import 'package:dtvsteams/ui/player_screen.dart';

class _FakeTvVideoPlayerController extends VideoPlayerController {
  _FakeTvVideoPlayerController()
      : super.networkUrl(Uri.parse('https://example.com/tv-test.mp4')) {
    value = VideoPlayerValue(
      duration: const Duration(minutes: 30),
      size: const Size(1280, 720),
      position: const Duration(seconds: 20),
      isInitialized: true,
      isPlaying: false,
    );
  }

  @override
  Future<void> initialize() async {}
  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true);
  }
  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }
  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
}

void main() {
  final sampleEpisodes = [
    CatalogEpisode(
      id: 'https://srgoideas.com/tv-test-1/',
      title: '綜藝玩很大 2026-11-29 花蓮 TV版特輯',
      date: '2026-11-29',
      url: 'https://srgoideas.com/tv-test-1/',
      showId: 'mr_player',
      showName: '綜藝玩很大',
      parts: [
        CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/tv-test-1/'),
        CatalogPart(label: 'Part 2', url: 'https://srgoideas.com/tv-test-1/2/'),
      ],
    ),
    CatalogEpisode(
      id: 'https://srgoideas.com/tv-test-2/',
      title: '綜藝玩很大 2026-11-22 台北 第二集',
      date: '2026-11-22',
      url: 'https://srgoideas.com/tv-test-2/',
      showId: 'mr_player',
      showName: '綜藝玩很大',
      parts: [
        CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/tv-test-2/'),
      ],
    ),
  ];

  tearDown(() {
    DeviceProfile().setTvOverrideForTest(null);
  });

  test('DeviceProfile distinguishes Phone (portrait & landscape) vs Android TV vs Wide Tablet', () {
    DeviceProfile().setTvOverrideForTest(false);
    expect(DeviceProfile.gridColumns(390), 1);
    expect(DeviceProfile.gridColumns(960, isTv: true), 2);
    expect(DeviceProfile.gridColumns(1280, isTv: true), 3);

    DeviceProfile().setTvOverrideForTest(true);
    expect(DeviceProfile().isTvDevice, true);
  });

  testWidgets('HomeScreen keeps 1-by-1 YouTubeEpisodeCard on Android/iPhone and uses TvPictureEpisodeCard grid on TV & Wide Tablet', (tester) async {
    Future<void> setViewport(Size logicalSize) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = logicalSize;
      await tester.pumpAndSettle();
    }

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // 1. Mobile Phone Portrait (Android Phone / iPhone: 412x915)
    DeviceProfile().setTvOverrideForTest(false);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(412, 915);

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(autoRefresh: false, initialEpisodes: sampleEpisodes),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(YouTubeEpisodeCard), findsWidgets);
    expect(find.byType(TvPictureEpisodeCard), findsNothing);
    expect(DeviceProfile.tvOverscanPadding(tester.element(find.byType(HomeScreen))), EdgeInsets.zero);

    // 2. Landscape iPhone / Android Phone (844x390): stays mobile compact feed
    await setViewport(const Size(844, 390));
    expect(find.byType(YouTubeEpisodeCard), findsWidgets);
    expect(find.byType(TvPictureEpisodeCard), findsNothing);

    // 3. Android TV Box (960x540 with isTvDevice = true): switches to Picture-First Grid + TV overscan padding
    DeviceProfile().setTvOverrideForTest(true);
    await setViewport(const Size(960, 540));

    expect(find.byType(TvPictureEpisodeCard), findsNWidgets(2));
    expect(find.byType(YouTubeEpisodeCard), findsNothing);
    expect(
      DeviceProfile.tvOverscanPadding(tester.element(find.byType(HomeScreen))),
      const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
    );

    // 4. Wide Tablet / iPad (1080x760 with isTvDevice = false): uses 3-col Picture-First Grid without TV overscan
    DeviceProfile().setTvOverrideForTest(false);
    await setViewport(const Size(1080, 760));

    expect(find.byType(YouTubeEpisodeCard), findsNothing);
    expect(find.byType(TvPictureEpisodeCard), findsNWidgets(2));
    expect(DeviceProfile.tvOverscanPadding(tester.element(find.byType(HomeScreen))), EdgeInsets.zero);
  });

  testWidgets('TvFocusableButton activates on Android TV remote select, enter, gamepad A, and contextMenu', (tester) async {
    int pressed = 0;
    int longPressed = 0;
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TvFocusableButton(
              focusNode: focusNode,
              autofocus: true,
              onPressed: () => pressed += 1,
              onLongPress: () => longPressed += 1,
              child: const SizedBox(width: 160, height: 48, child: Text('TV Action')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(focusNode.hasFocus, true);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(pressed, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(pressed, 2);

    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
    await tester.pump();
    expect(pressed, 3);

    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump();
    expect(longPressed, 1);
  });

  testWidgets('MediaSourceSection, MediaLibraryRow, and ChannelSwitcher respond to D-pad remote keys', (tester) async {
    bool toggledSection = false;
    bool tappedRow = false;
    ShowChannel? selectedChannel;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              MediaSourceSection(
                source: MediaSourceKind.xiaobao,
                itemCount: 1,
                expanded: true,
                onToggle: () => toggledSection = true,
                children: [
                  MediaLibraryRow(
                    title: '小寶測試劇集',
                    subtitle: '2026-11-29',
                    onTap: () => tappedRow = true,
                  ),
                ],
              ),
              Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showUnifiedChannelPicker(
                    context: ctx,
                    activeId: ShowChannels.defaultChannel.id,
                    onSelectShow: (ch) => selectedChannel = ch,
                    onSelectDuboku: () {},
                    onSelectKubb: () {},
                    onSelectXiaobao: () {},
                  ),
                  child: const Text('開啟頻道切換'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // Focus MediaSourceSection toggle and activate via D-pad Select
    final sectionTextElement = tester.element(find.text(MediaSourceKind.xiaobao.label));
    Focus.of(sectionTextElement).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(toggledSection, true);

    // Open Channel Switcher & press Enter on focused active channel
    await tester.tap(find.text('開啟頻道切換'));
    await tester.pumpAndSettle();
    expect(find.text('切換節目頻道 (Channels)'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(selectedChannel?.id, ShowChannels.defaultChannel.id);
    expect(tappedRow, false);
  });

  test('Android Gradle flavors, manifests, TV banner asset, and OTA asset matching for mobile vs tv APKs', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('create("mobile")'));
    expect(gradle, contains('create("tv")'));
    expect(gradle, contains('applicationIdSuffix = ".tv"'));

    final mainManifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(mainManifest, contains('android:label="@string/app_name"'));
    expect(mainManifest, isNot(contains('LEANBACK_LAUNCHER')));

    final tvManifest = File('android/app/src/tv/AndroidManifest.xml').readAsStringSync();
    expect(tvManifest, contains('android:banner="@drawable/tv_banner"'));
    expect(tvManifest, contains('android.software.leanback'));
    expect(tvManifest, contains('android.hardware.touchscreen" android:required="false"'));
    expect(tvManifest, contains('android.intent.category.LEANBACK_LAUNCHER'));

    final bannerFile = File('android/app/src/main/res/drawable-xhdpi/tv_banner.png');
    expect(bannerFile.existsSync(), true);
    expect(bannerFile.lengthSync(), greaterThan(1000));

    final mockAssets = [
      {'name': 'dTVSteams-v1.14.0.apk', 'browser_download_url': 'https://example.com/mobile-ver.apk', 'size': 50000000},
      {'name': 'dTVSteams-release.apk', 'browser_download_url': 'https://example.com/mobile-release.apk', 'size': 50000000},
      {'name': 'dTVSteams-tv-v1.14.0.apk', 'browser_download_url': 'https://example.com/tv-ver.apk', 'size': 50100000},
      {'name': 'dTVSteams-tv-release.apk', 'browser_download_url': 'https://example.com/tv-release.apk', 'size': 50100000},
    ];
    expect(UpdateManager.selectReleaseApkAsset(mockAssets, isTv: false).$1, 'https://example.com/mobile-release.apk');
    expect(UpdateManager.selectReleaseApkAsset(mockAssets, isTv: true).$1, 'https://example.com/tv-release.apk');

    final audioSvc = File('android/app/src/main/kotlin/com/dtvsteams/dtvsteams/BackgroundAudioService.kt').readAsStringSync();
    expect(audioSvc, contains('getLeanbackLaunchIntentForPackage'));
    final dlSvc = File('android/app/src/main/kotlin/com/dtvsteams/dtvsteams/BackgroundDownloadService.kt').readAsStringSync();
    expect(dlSvc, contains('getLeanbackLaunchIntentForPackage'));
  });

  testWidgets('TvFocusableSearchField guards TextField focus in TV mode until Select/Enter, and Escape exits edit mode', (tester) async {
    DeviceProfile().setTvOverrideForTest(true);
    final controller = TextEditingController();
    final textFocus = FocusNode();
    addTearDown(() {
      controller.dispose();
      textFocus.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TvFocusableSearchField(
              controller: controller,
              focusNode: textFocus,
              decoration: const InputDecoration(hintText: '搜尋節目'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Before activating, TextField is readOnly and cannot steal D-pad focus
    TextField tf = tester.widget<TextField>(find.byType(TextField));
    expect(tf.readOnly, true);
    expect(textFocus.hasFocus, false);

    // Focus the search bar wrapper and press Select to start typing
    final focusWidget = tester.widget<Focus>(
      find.descendant(
        of: find.byType(TvFocusableButton),
        matching: find.byType(Focus),
      ).first,
    );
    expect(focusWidget.focusNode, isNotNull);
    focusWidget.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    tf = tester.widget<TextField>(find.byType(TextField));
    expect(tf.readOnly, false);
    expect(textFocus.hasFocus, true);

    // Pressing Escape exits editing mode back to the search wrapper
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    tf = tester.widget<TextField>(find.byType(TextField));
    expect(tf.readOnly, true);
    expect(textFocus.hasFocus, false);
  });

  testWidgets('TvFocusableIconButton exposes a single focus stop without nested IconButton', (tester) async {
    int tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TvFocusableIconButton(
            autofocus: true,
            tooltip: '單一焦點測試',
            icon: const Icon(Icons.settings),
            onPressed: () => tapped++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(IconButton), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(tapped, 1);
  });

  testWidgets('NativePlayerScreen on TV disables auto-PiP, dismisses OSD first on Escape, and pops on second Escape', (tester) async {
    DeviceProfile().setTvOverrideForTest(true);
    const pipChannel = MethodChannel('com.dtvsteams.dtvsteams/pip');
    final List<MethodCall> pipCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pipChannel, (MethodCall call) async {
      pipCalls.add(call);
      if (call.method == 'isPipSupported') return true;
      if (call.method == 'setAutoPip') return true;
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pipChannel, null);
    });

    final fakeController = _FakeTvVideoPlayerController();
    addTearDown(fakeController.dispose);

    final testEp = CatalogEpisode(
      id: 'https://example.com/tv_player_test',
      title: 'TV 遙控器測試集數',
      date: '2026-12-01',
      url: 'https://example.com/tv_player_test',
      parts: [
        CatalogPart(
          label: 'Part 1',
          url: 'https://example.com/part1',
          streamUrl: 'https://example.com/stream.m3u8',
        ),
      ],
    );

    bool popped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).push(
                  MaterialPageRoute(
                    builder: (_) => NativePlayerScreen(
                      episode: testEp,
                      testController: fakeController,
                    ),
                  ),
                ).then((_) => popped = true);
              },
              child: const Text('Launch TV Player'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Launch TV Player'));
    await tester.pumpAndSettle();

    expect(find.byType(NativePlayerScreen), findsOneWidget);
    // Auto-PiP must stay disabled in TV mode
    expect(
      pipCalls.any((c) => c.method == 'setAutoPip' && c.arguments['enabled'] == true),
      isFalse,
    );

    // OSD starts visible -> first Escape dismisses OSD without popping route
    AnimatedOpacity osdOpacity = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey('osd_controls_overlay')),
    );
    expect(osdOpacity.opacity, 1.0);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(popped, isFalse);
    expect(find.byType(NativePlayerScreen), findsOneWidget);
    osdOpacity = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey('osd_controls_overlay')),
    );
    expect(osdOpacity.opacity, 0.0);

    // While OSD is hidden, D-pad Right seeks +10s
    expect(fakeController.value.position, const Duration(seconds: 20));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 100));
    expect(fakeController.value.position, const Duration(seconds: 30));

    // Wait out seek feedback timer (700ms)
    await tester.pump(const Duration(milliseconds: 800));

    // Second Escape when OSD is hidden exits the player route cleanly
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(popped, isTrue);
    expect(find.byType(NativePlayerScreen), findsNothing);
  });

  testWidgets('TV mode removes background play UI from Settings/Player and pauses playback when backgrounded',
      (tester) async {
    DeviceProfile().setTvOverrideForTest(true);
    SettingsManager().resetForTesting(backgroundPlay: true);
    PlaybackBridge().resetForTesting();
    addTearDown(() {
      DeviceProfile().setTvOverrideForTest(null);
      SettingsManager().resetForTesting(backgroundPlay: true);
      PlaybackBridge().resetForTesting();
    });

    final playbackCalls = <MethodCall>[];
    const playbackChannel = MethodChannel('com.dtvsteams.dtvsteams/playback');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(playbackChannel, (call) async {
      playbackCalls.add(call);
      return true;
    });
    const pipChannel = MethodChannel('com.dtvsteams.dtvsteams/pip');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pipChannel, (call) async {
      if (call.method == 'isPipSupported') return false;
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(playbackChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pipChannel, null);
    });

    final fakeController = _FakeTvVideoPlayerController();
    fakeController.value = fakeController.value.copyWith(isPlaying: true);
    addTearDown(fakeController.dispose);

    final testEp = CatalogEpisode(
      id: 'https://example.com/tv_no_bg',
      title: 'TV 禁止背景播放測試',
      date: '2026-12-06',
      url: 'https://example.com/tv_no_bg',
      parts: [
        CatalogPart(
          label: 'Part 1',
          url: 'https://example.com/part1',
          streamUrl: 'https://example.com/stream.m3u8',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => AboutUpdateDialog.show(ctx, UpdateManager()),
                  child: const Text('Open TV Settings'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.of(ctx).push(
                    MaterialPageRoute(
                      builder: (_) => NativePlayerScreen(
                        episode: testEp,
                        testController: fakeController,
                      ),
                    ),
                  ),
                  child: const Text('Open TV Player'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Settings dialog in TV mode must not show the background play switch
    await tester.tap(find.text('Open TV Settings'));
    await tester.pumpAndSettle();
    expect(find.text('背景播放 (鎖定螢幕繼續播放音訊)'), findsNothing);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Player in TV mode must not start BackgroundAudioService or hide setting under player settings
    await tester.tap(find.text('Open TV Player'));
    await tester.pumpAndSettle();

    expect(playbackCalls.any((c) => c.method == 'startBackgroundPlay'), isFalse);

    // Open in-player settings sheet -> background play switch is absent
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    expect(find.text('背景播放 (鎖定螢幕繼續播放音訊)'), findsNothing);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Lifecycle pause -> player pauses immediately in TV mode even if SettingsManager.backgroundPlay was true
    expect(fakeController.value.isPlaying, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(fakeController.value.isPlaying, isFalse);
  });
}
