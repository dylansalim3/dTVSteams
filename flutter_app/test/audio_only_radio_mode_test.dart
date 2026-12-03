import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/main.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_bridge.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/ui/player_screen.dart';

class _TrackingVideoPlayerController extends VideoPlayerController {
  int playCalls = 0;
  int pauseCalls = 0;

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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Lockscreen Background Play, Dark SnackBar & Audio-Only Removal Tests', () {
    const playbackChannel = MethodChannel('com.dtvsteams.dtvsteams/playback');
    final List<MethodCall> playbackCalls = [];

    setUp(() {
      playbackCalls.clear();
      SettingsManager().resetForTesting();
      PlaybackBridge().resetForTesting();
      FavoritesManager().clearAll();
      PlaybackHistoryManager().clearForTesting();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(playbackChannel, (MethodCall call) async {
        playbackCalls.add(call);
        if (call.method == 'getScreenBrightness') return 0.5;
        return true;
      });
    });

    tearDown(() {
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
          content: const Text('已為您從上次進度 01:06 繼續播放'),
          backgroundColor: const Color(0xFF262626),
          action: SnackBarAction(
            label: '從頭播放',
            textColor: const Color(0xFFFF6B6B),
            onPressed: () {},
          ),
        ),
      );
      await tester.pump();

      final textWidget = tester.widget<Text>(find.text('已為您從上次進度 01:06 繼續播放'));
      final defaultStyle = DefaultTextStyle.of(tester.element(find.text('已為您從上次進度 01:06 繼續播放')));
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
  });
}
