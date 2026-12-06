import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/main.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_bridge.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/services/tv_mode_service.dart';
import 'package:dtvsteams/ui/app_tokens.dart';
import 'package:dtvsteams/ui/channel_switcher.dart';
import 'package:dtvsteams/ui/media_library_row.dart';
import 'package:dtvsteams/ui/player_screen.dart';
import 'package:dtvsteams/ui/show_channel_icon.dart';

class _TrackingVideoPlayerController extends VideoPlayerController {
  int playCalls = 0;
  int pauseCalls = 0;
  double? lastVolume;

  _TrackingVideoPlayerController()
      : super.networkUrl(
          Uri.parse('https://example.com/lockscreen.m3u8'),
          videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
        ) {
    value = VideoPlayerValue(
      duration: const Duration(minutes: 40),
      size: const Size(1280, 720),
      position: const Duration(seconds: 5),
      isInitialized: true,
      isPlaying: true,
    );
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> play() async {
    playCalls++;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    value = value.copyWith(volume: volume);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Lockscreen Background Play, Dark SnackBar & Audio-Only Removal Tests', () {
    const playbackChannel = MethodChannel('com.dtvsteams.dtvsteams/playback');
    final List<MethodCall> playbackCalls = [];

    setUp(() {
      playbackCalls.clear();
      SettingsManager().resetForTesting();
      DeviceProfile().setTvOverrideForTest(false);
      PlaybackBridge().resetForTesting();
      FavoritesManager().clearAll();
      PlaybackHistoryManager().clearForTesting();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(playbackChannel, (MethodCall call) async {
        playbackCalls.add(call);
        if (call.method == 'getScreenBrightness') return 0.5;
        if (call.method == 'isAndroidTv') return false;
        return true;
      });
    });

    tearDown(() {
      DeviceProfile().setTvOverrideForTest(null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(playbackChannel, null);
    });

    testWidgets('Audio-only headphones button and radio overlay are removed from NativePlayerScreen',
        (WidgetTester tester) async {
      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_no_radio/',
        title: '綜藝玩很大 2026-12-03 播放測試',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_no_radio/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_no_radio/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(
          episode: ep,
          initialPartIndex: 0,
          testController: controller,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.headphones), findsNothing);
      expect(find.byIcon(Icons.headphones_outlined), findsNothing);
      expect(find.text('純音頻聽劇模式 · 70%+ 極致省電'), findsNothing);
      expect(find.text('返回視訊模式 (Return to Video)'), findsNothing);
    });

    testWidgets('Lockscreen lifecycle keeps playback running when backgroundPlay is enabled and pauses when disabled',
        (WidgetTester tester) async {
      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_lockscreen/',
        title: '綜藝玩很大 鎖屏背景播放測試',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_lockscreen/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_lockscreen/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(
          episode: ep,
          initialPartIndex: 0,
          testController: controller,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Lock screen triggers paused / hidden lifecycle states while backgroundPlay == true
      final beforeBackgroundPauseCalls = controller.pauseCalls;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      expect(controller.value.isPlaying, isTrue);
      expect(controller.pauseCalls, equals(beforeBackgroundPauseCalls));

      // Lockscreen MediaSession action can pause and resume playback via PlaybackBridge
      PlaybackBridge().onMediaAction?.call('pause');
      await tester.pump();
      expect(controller.value.isPlaying, isFalse);

      PlaybackBridge().onMediaAction?.call('play');
      await tester.pump();
      expect(controller.value.isPlaying, isTrue);

      // Resume screen
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(controller.value.isPlaying, isTrue);

      // When backgroundPlay is disabled, locking pauses playback and unlocking resumes it
      SettingsManager().resetForTesting(backgroundPlay: false);
      await tester.pump();

      final beforeDisabledPauseCalls = controller.pauseCalls;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(controller.pauseCalls, greaterThan(beforeDisabledPauseCalls));
      expect(controller.value.isPlaying, isFalse);

      final beforeResumePlayCalls = controller.playCalls;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(controller.playCalls, greaterThan(beforeResumePlayCalls));
      expect(controller.value.isPlaying, isTrue);
    });

    testWidgets('Dark mode DTVSteamsApp SnackBar theme renders visible white text on dark background',
        (WidgetTester tester) async {
      await tester.pumpWidget(const DTVSteamsApp());
      await tester.pump(const Duration(milliseconds: 100));

      final scaffoldCtx = tester.element(find.byType(HomeScreen));
      final theme = Theme.of(scaffoldCtx);
      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.onInverseSurface, Colors.white);
      expect(theme.snackBarTheme.contentTextStyle?.color, Colors.white);

      ScaffoldMessenger.of(scaffoldCtx).showSnackBar(
        SnackBar(
          content: const Text('🔓 螢幕已解鎖'),
          backgroundColor: const Color(0xFF262626),
          action: SnackBarAction(
            label: '確定',
            textColor: const Color(0xFFFF6B6B),
            onPressed: () {},
          ),
        ),
      );
      await tester.pump();

      final textWidget = tester.widget<Text>(find.text('🔓 螢幕已解鎖'));
      final defaultStyle = DefaultTextStyle.of(tester.element(find.text('🔓 螢幕已解鎖')));
      final effectiveColor = textWidget.style?.color ?? defaultStyle.style.color;
      expect(effectiveColor, Colors.white);
    });

    test('PlaybackBridge forwards isPlaying updates to BackgroundAudioService', () async {
      await PlaybackBridge().startBackgroundPlay(
        title: '綜藝玩很大',
        part: 'Part 1',
        isPlaying: true,
      );
      await PlaybackBridge().startBackgroundPlay(
        title: '綜藝玩很大',
        part: 'Part 1',
        isPlaying: false,
      );
      await PlaybackBridge().stopBackgroundPlay();

      final startCalls = playbackCalls.where((c) => c.method == 'startBackgroundPlay').toList();
      expect(startCalls, hasLength(2));
      expect(startCalls[0].arguments['isPlaying'], isTrue);
      expect(startCalls[1].arguments['isPlaying'], isFalse);
      expect(playbackCalls.any((c) => c.method == 'stopBackgroundPlay'), isTrue);
    });

    testWidgets('Two-finger pinch out zooms video and pinch in unzooms back to 1.0x',
        (WidgetTester tester) async {
      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_pinch_zoom/',
        title: '綜藝玩很大 Pinch Zoom Test',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_pinch_zoom/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_pinch_zoom/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(
          episode: ep,
          initialPartIndex: 0,
          testController: controller,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Before pinch: no zoom HUD
      expect(find.byKey(const ValueKey('player_zoom_hud')), findsNothing);

      // Pinch out with 2 fingers from center
      final center = tester.getCenter(find.byType(NativePlayerScreen));
      final p1 = await tester.startGesture(center - const Offset(30, 0), pointer: 11);
      final p2 = await tester.startGesture(center + const Offset(30, 0), pointer: 12);
      await tester.pump();
      await p1.moveBy(const Offset(-60, 0));
      await p2.moveBy(const Offset(60, 0));
      await tester.pump();
      await p1.up();
      await p2.up();
      await tester.pump();

      expect(find.byKey(const ValueKey('player_zoom_hud')), findsOneWidget);
      expect(find.textContaining('畫面縮放'), findsOneWidget);

      // Pinch back in cleanly to <= 1.08 -> snaps back to 原始比例 1.0x
      final p3 = await tester.startGesture(center - const Offset(120, 0), pointer: 13);
      final p4 = await tester.startGesture(center + const Offset(120, 0), pointer: 14);
      await tester.pump();
      await p3.moveBy(const Offset(95, 0));
      await p4.moveBy(const Offset(-95, 0));
      await tester.pump();
      await p3.up();
      await p4.up();
      await tester.pump();

      expect(find.text('原始比例 1.0x'), findsOneWidget);

      // Let 900ms HUD fade timer complete cleanly
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('NativePlayerScreen slider and active part button follow active non-red theme accent',
        (WidgetTester tester) async {
      SettingsManager().resetForTesting(themeId: 'claude', themeBrightness: Brightness.dark);
      AppColors.setThemeById('claude', brightness: Brightness.dark);
      final expectedAccent = AppColors.accent;
      expect(expectedAccent, const Color(0xFFD97757));

      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_theme_player/',
        title: '綜藝玩很大 主題配色測試',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_theme_player/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_theme_player/1'),
          CatalogPart(label: 'Part 2', url: 'https://srgoideas.com/ep_theme_player/2'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(
          episode: ep,
          initialPartIndex: 0,
          testController: controller,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      final slider = tester.widget<Slider>(find.byType(Slider));
      final sliderTheme = SliderTheme.of(tester.element(find.byWidget(slider)));
      expect(sliderTheme.activeTrackColor, expectedAccent);
      expect(sliderTheme.thumbColor, expectedAccent);

      final part1Text = tester.widget<Text>(find.text('Part 1'));
      expect(part1Text.style?.color, AppColors.onAccent);
    });

    testWidgets('PiP RemoteAction rewind and forward seek 10s and autoPip follows SettingsManager toggle',
        (WidgetTester tester) async {
      const pipChannel = MethodChannel('com.dtvsteams.dtvsteams/pip');
      final List<MethodCall> pipCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pipChannel, (MethodCall call) async {
        pipCalls.add(call);
        if (call.method == 'isPipSupported') return true;
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pipChannel, null);
      });

      SettingsManager().resetForTesting(autoPip: true);

      final controller = _TrackingVideoPlayerController();
      controller.value = controller.value.copyWith(
        position: const Duration(seconds: 40),
        duration: const Duration(minutes: 20),
      );
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_pip_seek_auto/',
        title: '綜藝玩很大 PiP Rewind/Forward & AutoPiP Test',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_pip_seek_auto/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_pip_seek_auto/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(
          episode: ep,
          initialPartIndex: 0,
          testController: controller,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Default ON -> native setAutoPip(enabled: true)
      final autoPipTrueCalls = pipCalls
          .where((c) => c.method == 'setAutoPip' && c.arguments['enabled'] == true)
          .toList();
      expect(autoPipTrueCalls, isNotEmpty);

      // Rewind & Fast-Forward PiP actions dispatch -10s / +10s
      Future<void> dispatchPipAction(String action) async {
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
          'com.dtvsteams.dtvsteams/pip',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('onPipAction', action),
          ),
          (_) {},
        );
      }

      await dispatchPipAction('forward');
      await tester.pump();
      expect(controller.value.position, const Duration(seconds: 50));

      await dispatchPipAction('rewind');
      await tester.pump();
      expect(controller.value.position, const Duration(seconds: 40));

      // Turning off autoPip via SettingsManager immediately syncs setAutoPip(enabled: false)
      SettingsManager().resetForTesting(autoPip: false);
      await tester.pump();
      final autoPipFalseCalls = pipCalls
          .where((c) => c.method == 'setAutoPip' && c.arguments['enabled'] == false)
          .toList();
      expect(autoPipFalseCalls, isNotEmpty);
    });

    testWidgets(
        'Screen lock removes center unlock button, blocks brightness/volume swipe, and requires 2s hold on side lock button',
        (WidgetTester tester) async {
      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_lock_hold/',
        title: '綜藝玩很大 Lock Screen Test',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_lock_hold/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_lock_hold/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(
          episode: ep,
          initialPartIndex: 0,
          testController: controller,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Lock screen via top bar lock button
      await tester.tap(find.byIcon(Icons.lock_open_rounded).first);
      await tester.pump(const Duration(milliseconds: 250));

      // Center unlock button is completely removed; side lock button is visible
      expect(find.text('點擊解鎖螢幕'), findsNothing);
      expect(find.byKey(const ValueKey('player_side_lock_button')), findsOneWidget);

      // Swiping left (brightness) and right (volume) while locked must NOT adjust brightness/volume or show HUD
      final size = tester.getSize(find.byType(NativePlayerScreen));
      await tester.dragFrom(
        Offset(size.width * 0.2, size.height * 0.6),
        const Offset(0, -140),
      );
      await tester.pump();
      expect(find.text('亮度'), findsNothing);

      await tester.dragFrom(
        Offset(size.width * 0.8, size.height * 0.6),
        const Offset(0, -140),
      );
      await tester.pump();
      expect(find.text('音量'), findsNothing);

      // Quick tap (< 1s) on side lock button does NOT unlock
      final sideBtnCenter = tester.getCenter(find.byKey(const ValueKey('player_side_lock_button')));
      final shortTap = await tester.startGesture(sideBtnCenter, pointer: 51);
      await tester.pump(const Duration(milliseconds: 300));
      await shortTap.up();
      await tester.pump();
      expect(find.byKey(const ValueKey('player_side_lock_button')), findsOneWidget);
      expect(find.textContaining('螢幕已解鎖'), findsNothing);

      // Hold side lock button for 1 full second unlocks and restores OSD
      final holdGesture = await tester.startGesture(sideBtnCenter, pointer: 52);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('player_unlock_hold_progress')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 950));
      await holdGesture.up();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('螢幕已解鎖'), findsOneWidget);
      expect(find.byKey(const ValueKey('player_side_lock_button')), findsNothing);
      expect(find.byIcon(Icons.lock_open_rounded), findsWidgets);
    });

    testWidgets('Landscape top OSD stays clear of status bar / cutout while using compact padding',
        (WidgetTester tester) async {
      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_landscape_safearea/',
        title: '綜藝玩很大 SafeArea Landscape Test',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_landscape_safearea/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_landscape_safearea/1'),
        ],
      );

      // Track SystemChrome calls so we verify landscape keeps immersiveSticky even with OSD open
      final systemUiModes = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'SystemChrome.setEnabledSystemUIOverlays') {
            systemUiModes.add('manual');
          } else if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
            systemUiModes.add(call.arguments?.toString() ?? '');
          }
          return null;
        },
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      // Landscape immersive (padding.top == 0 when status bar hidden): compact 4px top margin, zero excess gap
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(
          size: Size(840, 390),
          padding: EdgeInsets.only(left: 44),
        ),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(systemUiModes.last, contains('immersiveSticky'));
      final landscapeHeader = find.byKey(const ValueKey('player_top_osd_header'));
      final landscapeSafeArea = tester.widget<SafeArea>(
        find.descendant(of: landscapeHeader, matching: find.byType(SafeArea)),
      );
      expect(landscapeSafeArea.top, isTrue);
      expect(tester.getTopLeft(find.byIcon(Icons.arrow_back)).dy, lessThan(24));

      // Landscape with visible status bar / top cutout (padding.top == 32): SafeArea prevents overlap
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(
          size: Size(840, 390),
          padding: EdgeInsets.only(top: 32, left: 44),
        ),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(find.byIcon(Icons.arrow_back)).dy, greaterThanOrEqualTo(32));

      // Portrait: top SafeArea remains enabled and restores normal system chrome with OSD visible
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 840),
          padding: EdgeInsets.only(top: 44),
        ),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(systemUiModes.last, equals('manual'));
      expect(tester.getTopLeft(find.byIcon(Icons.arrow_back)).dy, greaterThanOrEqualTo(44));
    });

    testWidgets('Channel switcher selected item keeps identical dimensions to unselected items',
        (WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showUnifiedChannelPicker(
                context: ctx,
                activeId: 'mr_player',
                onSelectShow: (_) {},
                onSelectDuboku: () {},
                onSelectKubb: () {},
                onSelectXiaobao: () {},
              ),
              child: const Text('Open Picker'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      final selectedItem = find.byKey(const ValueKey('channel_picker_item_mr_player'));
      final unselectedItem = find.byKey(const ValueKey('channel_picker_item_hunger_games'));
      expect(selectedItem, findsOneWidget);
      expect(unselectedItem, findsOneWidget);

      final selectedSize = tester.getSize(selectedItem);
      final unselectedSize = tester.getSize(unselectedItem);
      expect(selectedSize.width, equals(unselectedSize.width));
      expect(selectedSize.height, equals(unselectedSize.height));

      // Verify no non-identity scale transform on selected row
      final selectedAnimatedContainer = tester.widget<AnimatedContainer>(
        find.descendant(of: selectedItem, matching: find.byType(AnimatedContainer)).first,
      );
      expect(selectedAnimatedContainer.transform, Matrix4.identity());
    });

    testWidgets('Mobile channel switcher renders all portals 1 item per row while TV keeps 3 columns',
        (WidgetTester tester) async {
      DeviceProfile().setTvOverrideForTest(false);
      addTearDown(() => DeviceProfile().setTvOverrideForTest(null));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showUnifiedChannelPicker(
                context: ctx,
                activeId: 'mr_player',
                onSelectShow: (_) {},
                onSelectDuboku: () {},
                onSelectKubb: () {},
                onSelectXiaobao: () {},
                onSelectGirigiri: () {},
                onSelectKazumi: () {},
              ),
              child: const Text('Open Picker'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      final duboku = find.byKey(const Key('duboku_entry_button'));
      final kubb = find.byKey(const Key('kubb_entry_button'));
      final xiaobao = find.byKey(const Key('xiaobao_entry_button'));
      final girigiri = find.byKey(const Key('girigiri_entry_button'));
      final kazumi = find.byKey(const Key('kazumi_entry_button'));

      expect(tester.getTopLeft(kubb).dy, greaterThan(tester.getTopLeft(duboku).dy));
      expect(tester.getTopLeft(xiaobao).dy, greaterThan(tester.getTopLeft(kubb).dy));
      expect(tester.getTopLeft(kazumi).dy, greaterThan(tester.getTopLeft(girigiri).dy));
      expect(tester.getSize(duboku).width, equals(tester.getSize(kubb).width));
    });

    testWidgets('BrandChannelNavbarLeft renders small show icon and ShowChannels resolves downloads thumbnails cleanly',
        (WidgetTester tester) async {
      // Stale TMDB poster and empty poster resolve to TV show scraped artwork or default film-strip icon
      expect(
        ShowChannels.resolveEpisodeThumbnail(
          'https://image.tmdb.org/t/p/w500/1E5baAaEse26fej7uHcjOgEE2t2.jpg',
          '',
          showId: 'mr_player',
          showName: '綜藝玩很大',
        ),
        'assets/media/shows/mr_player.jpg',
      );
      expect(
        ShowChannels.resolveEpisodeThumbnail(
          '',
          '',
          showId: 'dbku',
          showName: '獨播庫',
        ),
        ShowChannels.defaultThumbAsset,
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              BrandChannelNavbarLeft(
                emoji: '🔥',
                iconAsset: ShowChannels.mrPlayer.iconAsset,
                label: '綜藝玩很大',
                onSwitcherTap: () {},
                isCompact: false,
                isMedium: false,
              ),
            ],
          ),
        ),
      ));

      final img = tester.widget<Image>(find.byType(Image));
      expect((img.image as AssetImage).assetName, 'assets/media/shows/mr_player.jpg');
    });

    testWidgets('Side lock & unlock buttons shift past left safe area inset when landing inside safe area',
        (WidgetTester tester) async {
      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_lock_safearea/',
        title: '綜藝玩很大 Lock SafeArea Test',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_lock_safearea/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_lock_safearea/1'),
        ],
      );

      // 1. Without left safe area inset -> default 20px left margin preserved
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(840, 390), padding: EdgeInsets.zero),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      final osdLockBtn = find.byKey(const ValueKey('player_osd_side_lock_button'));
      expect(osdLockBtn, findsOneWidget);
      expect(tester.getTopLeft(osdLockBtn).dx, equals(20));

      // 2. With 44px left camera cutout / safe area -> lock button shifts cleanly past 44px (44 + 12 = 56)
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(840, 390), padding: EdgeInsets.only(left: 44)),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      final shiftedOsdX = tester.getTopLeft(osdLockBtn).dx;
      expect(shiftedOsdX, greaterThanOrEqualTo(44));
      expect(shiftedOsdX, equals(56));

      // 3. Lock screen via side button -> locked unlock button also clears 44px safe area
      await tester.tap(osdLockBtn);
      await tester.pump(const Duration(milliseconds: 250));

      final lockedSideBtn = find.byKey(const ValueKey('player_side_lock_button'));
      expect(lockedSideBtn, findsOneWidget);
      expect(tester.getTopLeft(lockedSideBtn).dx, greaterThanOrEqualTo(44));
      expect(tester.getTopLeft(lockedSideBtn).dx, equals(56));
    });

    testWidgets('Download/library rows and episode badges show scraped show artwork icons instead of emojis',
        (WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              MediaLibraryRow(
                title: '飢餓遊戲 2026-11-22 特別企劃',
                subtitle: '3 集 | 120 MB',
                sourceLabel: null,
                sourceShowId: 'hunger_games',
                thumbnailUrl: '',
                fallbackAsset: ShowChannels.hungerGames.iconAsset,
              ),
              const SizedBox(height: 8),
              MediaLibraryRow(
                title: '飢餓遊戲 2026-11-29 實景縮圖',
                subtitle: '1 集 | 40 MB',
                sourceLabel: null,
                sourceShowId: 'hunger_games',
                thumbnailUrl: 'https://i.ytimg.com/vi/sample/hqdefault.jpg',
                fallbackAsset: ShowChannels.hungerGames.iconAsset,
              ),
              const SizedBox(height: 8),
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ShowChannelIcon(showId: 'all_stars', showName: '全明星運動會', size: 14),
                  SizedBox(width: 4),
                  Text('全明星運動會'),
                ],
              ),
            ],
          ),
        ),
      ));
      await tester.pump();

      expect(
        find.descendant(
          of: find.widgetWithText(MediaLibraryRow, '飢餓遊戲 2026-11-22 特別企劃'),
          matching: find.image(AssetImage(ShowChannels.hungerGames.iconAsset)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(MediaLibraryRow, '飢餓遊戲 2026-11-29 實景縮圖'),
          matching: find.byType(ShowChannelIcon),
        ),
        findsOneWidget,
      );
      expect(find.image(AssetImage(ShowChannels.allStars.iconAsset)), findsOneWidget);
      expect(find.textContaining('⚡'), findsNothing);
      expect(find.textContaining('🏆'), findsNothing);
    });

    testWidgets('Landscape OSD shows 12h clock left of download button and edge swipes do not adjust volume/brightness',
        (WidgetTester tester) async {
      expect(NativePlayerScreen.format12HourClock(DateTime(2026, 12, 3, 0, 5)), '12:05 AM');
      expect(NativePlayerScreen.format12HourClock(DateTime(2026, 12, 3, 9, 4)), '9:04 AM');
      expect(NativePlayerScreen.format12HourClock(DateTime(2026, 12, 3, 12, 0)), '12:00 PM');
      expect(NativePlayerScreen.format12HourClock(DateTime(2026, 12, 3, 14, 48)), '2:48 PM');

      // Pure zone check with nav/status bar gutters
      const viewport = Size(840, 390);
      expect(NativePlayerScreen.isInVerticalAdjustmentZone(const Offset(140, 16), viewport), isFalse);
      expect(NativePlayerScreen.isInVerticalAdjustmentZone(const Offset(820, 200), viewport), isFalse);
      expect(NativePlayerScreen.isInVerticalAdjustmentZone(const Offset(12, 200), viewport), isFalse);
      expect(NativePlayerScreen.isInVerticalAdjustmentZone(const Offset(200, 375), viewport), isFalse);
      expect(NativePlayerScreen.isInVerticalAdjustmentZone(const Offset(140, 200), viewport), isTrue);
      expect(NativePlayerScreen.isInVerticalAdjustmentZone(const Offset(660, 200), viewport), isTrue);

      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_clock_and_swipe/',
        title: '綜藝玩很大 Clock & Swipe Zone Test',
        date: '2026-12-03',
        url: 'https://srgoideas.com/ep_clock_and_swipe/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_clock_and_swipe/1'),
        ],
      );

      // Portrait hides player OSD clock (system status bar already provides it)
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(390, 840)),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('player_osd_clock')), findsNothing);

      // Landscape shows 12-hour clock cleanly on the left side of download button
      tester.view.physicalSize = const Size(840, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(840, 390)),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      final clockFinder = find.byKey(const ValueKey('player_osd_clock'));
      final downloadFinder = find.byTooltip('下載此分段');
      expect(clockFinder, findsOneWidget);
      expect(downloadFinder, findsOneWidget);
      expect(tester.getCenter(clockFinder).dx, lessThan(tester.getCenter(downloadFinder).dx));

      double brightnessOpacity() => tester
          .widget<AnimatedOpacity>(find.byKey(const ValueKey('player_brightness_hud')))
          .opacity;
      double volumeOpacity() => tester
          .widget<AnimatedOpacity>(find.byKey(const ValueKey('player_volume_hud')))
          .opacity;

      expect(brightnessOpacity(), 0.0);
      expect(volumeOpacity(), 0.0);

      // Swipe from very top (y=12) or very right edge (x=820) or center deadzone (x=420) must NOT show HUD
      await tester.dragFrom(const Offset(140, 12), const Offset(0, 120));
      await tester.pump();
      expect(brightnessOpacity(), 0.0);
      expect(volumeOpacity(), 0.0);

      await tester.dragFrom(const Offset(820, 200), const Offset(0, -120));
      await tester.pump();
      expect(brightnessOpacity(), 0.0);
      expect(volumeOpacity(), 0.0);

      await tester.dragFrom(const Offset(420, 200), const Offset(0, -120));
      await tester.pump();
      expect(brightnessOpacity(), 0.0);
      expect(volumeOpacity(), 0.0);

      // Swipe inside left & right active zones DOES adjust brightness & volume
      await tester.dragFrom(const Offset(140, 220), const Offset(0, -120));
      await tester.pump();
      expect(brightnessOpacity(), 1.0);
      expect(volumeOpacity(), 0.0);

      await tester.dragFrom(const Offset(660, 220), const Offset(0, -120));
      await tester.pump();
      expect(volumeOpacity(), 1.0);
      expect(brightnessOpacity(), 0.0);

      // Let HUD fade timers complete before test teardown
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('Vertical swipes update system device brightness & volume via PlaybackBridge',
        (WidgetTester tester) async {
      final calls = <MethodCall>[];
      const playbackChannel = MethodChannel('com.dtvsteams.dtvsteams/playback');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(playbackChannel, (call) async {
        calls.add(call);
        if (call.method == 'getScreenBrightness') return 0.35;
        if (call.method == 'getSystemVolume') return 0.40;
        if (call.method == 'canWriteSystemSettings') return true;
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(playbackChannel, null),
      );

      tester.view.physicalSize = const Size(840, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_sys_ctrl/',
        title: '系統亮度音量測試',
        date: '2026-12-05',
        url: 'https://srgoideas.com/ep_sys_ctrl/',
        parts: [CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_sys_ctrl/1')],
      );

      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(840, 390)),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(calls.any((c) => c.method == 'getScreenBrightness'), isTrue);
      expect(calls.any((c) => c.method == 'getSystemVolume'), isTrue);

      // Left swipe up -> increases system brightness from 0.35
      await tester.dragFrom(const Offset(140, 220), const Offset(0, -100));
      await tester.pump();
      final brightCalls = calls.where((c) => c.method == 'setScreenBrightness').toList();
      expect(brightCalls, isNotEmpty);
      expect((brightCalls.last.arguments as Map)['brightness'] as double, greaterThan(0.35));

      // Right swipe up -> increases system volume from 0.40
      await tester.dragFrom(const Offset(660, 220), const Offset(0, -100));
      await tester.pump();
      final volCalls = calls.where((c) => c.method == 'setSystemVolume').toList();
      expect(volCalls, isNotEmpty);
      expect((volCalls.last.arguments as Map)['volume'] as double, greaterThan(0.40));

      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('YouTube-style pinch-to-zoom expands across black bars and snaps to fill screen',
        (WidgetTester tester) async {
      // 20:9 wide phone viewport (1000x450) playing 16:9 video -> left/right black bars in Fit mode
      tester.view.physicalSize = const Size(1000, 450);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = _TrackingVideoPlayerController();
      final ep = CatalogEpisode(
        id: 'https://srgoideas.com/ep_yt_zoom/',
        title: 'YouTube Pinch Fill Test',
        date: '2026-12-05',
        url: 'https://srgoideas.com/ep_yt_zoom/',
        parts: [CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/ep_yt_zoom/1')],
      );

      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(1000, 450)),
        child: MaterialApp(
          home: NativePlayerScreen(
            episode: ep,
            initialPartIndex: 0,
            testController: controller,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Before pinch: video is inside 16:9 AspectRatio (800x450 centered with 100px black bars each side)
      final aspectBox = tester.getSize(find.byType(AspectRatio));
      expect(aspectBox.width, closeTo(800.0, 1.0));

      // Moderate pinch-out (~1.25x) -> during gesture ClipRect must span full 1000x450 viewport (no black bar clipping)
      final center = tester.getCenter(find.byType(NativePlayerScreen));
      final p1 = await tester.startGesture(center - const Offset(100, 0), pointer: 21);
      final p2 = await tester.startGesture(center + const Offset(100, 0), pointer: 22);
      await tester.pump();
      await p1.moveBy(const Offset(-25, 0));
      await p2.moveBy(const Offset(25, 0));
      await tester.pump();

      final clipSizeDuringPinch = tester.getSize(find.byType(ClipRect).first);
      expect(clipSizeDuringPinch.width, equals(1000.0));
      expect(clipSizeDuringPinch.height, equals(450.0));

      // Release -> snaps cleanly to VideoScaleMode.fill (BoxFit.cover) filling the black bars!
      await p1.up();
      await p2.up();
      await tester.pump();

      expect(find.text('畫面縮放 · 已填滿螢幕'), findsOneWidget);
      final fittedBox = tester.widget<FittedBox>(find.byType(FittedBox));
      expect(fittedBox.fit, equals(BoxFit.cover));

      // Pinch back in -> snaps cleanly back to original 16:9 Fit
      final p3 = await tester.startGesture(center - const Offset(120, 0), pointer: 23);
      final p4 = await tester.startGesture(center + const Offset(120, 0), pointer: 24);
      await tester.pump();
      await p3.moveBy(const Offset(60, 0));
      await p4.moveBy(const Offset(-60, 0));
      await tester.pump();
      await p3.up();
      await p4.up();
      await tester.pump();

      expect(find.text('原始比例 1.0x'), findsOneWidget);
      expect(find.byType(AspectRatio), findsOneWidget);

      // Even a wide pinch-out (>2x) snaps strictly to Fill-All (2-state YouTube behavior)
      final p5 = await tester.startGesture(center - const Offset(30, 0), pointer: 25);
      final p6 = await tester.startGesture(center + const Offset(30, 0), pointer: 26);
      await tester.pump();
      await p5.moveBy(const Offset(-90, 0));
      await p6.moveBy(const Offset(90, 0));
      await tester.pump();
      await p5.up();
      await p6.up();
      await tester.pump();

      expect(find.text('畫面縮放 · 已填滿螢幕'), findsOneWidget);
      expect(tester.widget<FittedBox>(find.byType(FittedBox)).fit, equals(BoxFit.cover));

      await tester.pump(const Duration(seconds: 2));
    });
  });
}
