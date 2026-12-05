import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/main.dart';
import 'package:dtvsteams/services/playback_bridge.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/services/update_manager.dart';
import 'package:dtvsteams/ui/about_update_dialog.dart';
import 'package:dtvsteams/ui/duboku_screen.dart';
import 'package:dtvsteams/ui/kubb_screen.dart';
import 'package:dtvsteams/ui/player_screen.dart';

class _FakeVideoPlayerController extends VideoPlayerController {
  _FakeVideoPlayerController()
      : super.networkUrl(Uri.parse('https://example.com/test.mp4')) {
    value = VideoPlayerValue(
      duration: const Duration(minutes: 45),
      size: const Size(1280, 720),
      position: const Duration(seconds: 1),
      isInitialized: true,
      isPlaying: true,
    );
  }

  @override
  Future<void> initialize() async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsManager Unit Tests', () {
    test('Default values are enabled (true)', () {
      final manager = SettingsManager();
      manager.resetForTesting();
      expect(manager.backgroundPlay, isTrue);
      expect(manager.autoPip, isTrue);
      expect(manager.keepScreenAwake, isTrue);
      expect(manager.defaultHomePage, DefaultHomePage.tvShows);
    });

    test('Toggling settings updates values and notifies listeners', () async {
      final manager = SettingsManager();
      manager.resetForTesting();

      int notifyCount = 0;
      manager.addListener(() => notifyCount++);

      await manager.setBackgroundPlay(false);
      expect(manager.backgroundPlay, isFalse);
      expect(notifyCount, 1);

      await manager.setAutoPip(false);
      expect(manager.autoPip, isFalse);
      expect(notifyCount, 2);

      await manager.setKeepScreenAwake(false);
      expect(manager.keepScreenAwake, isFalse);
      expect(notifyCount, 3);

      // Re-setting to same value does not notify needlessly
      await manager.setBackgroundPlay(false);
      expect(notifyCount, 3);

      // Brightness mode switching updates activeTheme counterpart and notifies
      expect(manager.themeBrightness, Brightness.dark);
      expect(manager.isDarkMode, isTrue);
      await manager.setThemeId('claude');
      expect(notifyCount, 4);
      expect(manager.activeTheme.brightness, Brightness.dark);

      await manager.setThemeBrightness(Brightness.light);
      expect(manager.themeBrightness, Brightness.light);
      expect(manager.isDarkMode, isFalse);
      expect(manager.activeTheme.id, 'claude');
      expect(manager.activeTheme.brightness, Brightness.light);
      expect(notifyCount, 5);

      await manager.toggleThemeBrightness();
      expect(manager.themeBrightness, Brightness.dark);
      expect(manager.activeTheme.brightness, Brightness.dark);
      expect(notifyCount, 6);

      await manager.setDefaultHomePage(DefaultHomePage.kubb);
      expect(manager.defaultHomePage, DefaultHomePage.kubb);
      expect(notifyCount, 7);

      await manager.setDefaultHomePage(DefaultHomePage.duboku);
      expect(manager.defaultHomePage, DefaultHomePage.duboku);
      expect(notifyCount, 8);
    });
  });

  group('PlaybackBridge Unit Tests', () {
    const channel = MethodChannel('com.dtvsteams.dtvsteams/playback');
    final List<MethodCall> calls = [];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        calls.add(call);
        return true;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('setKeepScreenOn dispatches method call to platform channel', () async {
      final bridge = PlaybackBridge();
      bridge.resetForTesting();

      await bridge.setKeepScreenOn(true);
      expect(calls.length, 1);
      expect(calls.first.method, 'setKeepScreenOn');
      expect(calls.first.arguments, {'enabled': true});
      expect(bridge.isScreenAwake, isTrue);

      await bridge.setKeepScreenOn(false);
      expect(calls.length, 2);
      expect(calls.last.method, 'setKeepScreenOn');
      expect(calls.last.arguments, {'enabled': false});
      expect(bridge.isScreenAwake, isFalse);
    });

    test('startBackgroundPlay and stopBackgroundPlay dispatch to native service', () async {
      final bridge = PlaybackBridge();
      bridge.resetForTesting();

      await bridge.startBackgroundPlay(title: '綜藝玩很大 2026-11-21', part: 'Part 1');
      expect(calls.any((c) => c.method == 'startBackgroundPlay'), isTrue);
      final startCall = calls.firstWhere((c) => c.method == 'startBackgroundPlay');
      expect(startCall.arguments['title'], '綜藝玩很大 2026-11-21');
      expect(startCall.arguments['part'], 'Part 1');
      expect(bridge.isBackgroundServiceRunning, isTrue);

      await bridge.stopBackgroundPlay();
      expect(calls.any((c) => c.method == 'stopBackgroundPlay'), isTrue);
      expect(bridge.isBackgroundServiceRunning, isFalse);
    });

    test('startBackgroundPlay and stopBackgroundPlay deduplicate redundant platform calls', () async {
      final bridge = PlaybackBridge();
      bridge.resetForTesting();

      // Stopping when not running is a no-op
      await bridge.stopBackgroundPlay();
      expect(calls, isEmpty);

      // Repeated start with same title/part only dispatches once
      await bridge.startBackgroundPlay(title: '綜藝玩很大 2026-11-21', part: 'Part 1');
      await bridge.startBackgroundPlay(title: '綜藝玩很大 2026-11-21', part: 'Part 1');
      expect(calls.where((c) => c.method == 'startBackgroundPlay').length, 1);

      // Repeated stop only dispatches once
      await bridge.stopBackgroundPlay();
      await bridge.stopBackgroundPlay();
      expect(calls.where((c) => c.method == 'stopBackgroundPlay').length, 1);
    });
  });

  group('Settings UI Integration Tests', () {
    testWidgets('AboutUpdateDialog displays playback preference toggles', (WidgetTester tester) async {
      final updateManager = UpdateManager();
      final settingsManager = SettingsManager();
      settingsManager.resetForTesting();

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => AboutUpdateDialog.show(ctx, updateManager),
              child: const Text('Open Settings'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();

      expect(find.text('播放偏好設定 (Settings)'), findsOneWidget);
      expect(find.text('背景播放 (鎖定螢幕繼續播放音訊)'), findsOneWidget);
      expect(find.text('切換應用自動進入畫中畫 (Auto PiP)'), findsOneWidget);
      expect(find.text('播放時保持螢幕常亮 (防止休眠)'), findsOneWidget);
      expect(find.text('自動連續播放下一段 / 下一集'), findsOneWidget);

      // Verify switches are toggled on by default (background play, auto pip, keep awake, auto play next, precache)
      expect(find.byType(Switch), findsNWidgets(5));
      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      expect(switches[0].value, isTrue);
      expect(switches[1].value, isTrue);
      expect(switches[2].value, isTrue);
      expect(switches[3].value, isTrue);
      expect(switches[4].value, isTrue);

      // Scroll and tap to toggle background play and auto-PiP off
      await tester.ensureVisible(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(settingsManager.backgroundPlay, isFalse);

      await tester.ensureVisible(find.byKey(const Key('settings_auto_pip_switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings_auto_pip_switch')));
      await tester.pumpAndSettle();
      expect(settingsManager.autoPip, isFalse);

      // Default homepage selector renders all 4 pages and updates SettingsManager
      await tester.ensureVisible(find.byKey(const ValueKey('default_home_kubb')));
      await tester.pumpAndSettle();
      expect(find.text('預設首頁 (Default Homepage)'), findsOneWidget);
      expect(find.byKey(const ValueKey('default_home_tv')), findsOneWidget);
      expect(find.byKey(const ValueKey('default_home_duboku')), findsOneWidget);
      expect(find.byKey(const ValueKey('default_home_kubb')), findsOneWidget);
      expect(find.byKey(const ValueKey('default_home_xiaobao')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('default_home_kubb')));
      await tester.pumpAndSettle();
      expect(settingsManager.defaultHomePage, DefaultHomePage.kubb);

      await tester.ensureVisible(find.byKey(const ValueKey('default_home_duboku')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('default_home_duboku')));
      await tester.pumpAndSettle();
      expect(settingsManager.defaultHomePage, DefaultHomePage.duboku);

      settingsManager.resetForTesting();

      // Verify SafeArea has top: true for status bar and notch clearance
      final safeAreas = tester.widgetList<SafeArea>(find.byType(SafeArea)).toList();
      final sheetSafeArea = safeAreas.firstWhere((sa) => sa.top == true && sa.bottom == true);
      expect(sheetSafeArea.top, isTrue);
      expect(sheetSafeArea.bottom, isTrue);
      expect(sheetSafeArea.minimum.top, greaterThanOrEqualTo(8.0));
    });

    testWidgets('PlayerScreen top OSD header includes settings tune button', (WidgetTester tester) async {
      final testEp = CatalogEpisode(
        id: 'https://srgoideas.com/tune_test/',
        title: '綜藝玩很大 2026-11-21 苗栗 歡樂無限',
        date: '2026-11-21',
        url: 'https://srgoideas.com/tune_test/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/tune_test/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(episode: testEp, initialPartIndex: 0),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Verify tune/settings button is rendered in player OSD
      expect(find.byIcon(Icons.tune), findsOneWidget);

      // Tap tune button to open playback settings bottom sheet
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      expect(find.text('播放偏好設定 (Settings)'), findsOneWidget);
      expect(find.text('背景播放 (鎖定螢幕繼續播放音訊)'), findsOneWidget);
      expect(find.text('播放中防止裝置休眠 (保持螢幕常亮)'), findsOneWidget);
    });

    testWidgets('Playback settings aspect-ratio and screen-lock rows open selectable pickers',
        (WidgetTester tester) async {
      final testEp = CatalogEpisode(
        id: 'https://srgoideas.com/picker_test/',
        title: '綜藝玩很大 2026-11-21 選擇測試',
        date: '2026-11-21',
        url: 'https://srgoideas.com/picker_test/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/picker_test/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(episode: testEp, initialPartIndex: 0),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Open the playback settings sheet.
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      // Tapping the aspect-ratio row opens a picker (does not just apply the next mode).
      await tester.ensureVisible(find.text('畫面比例縮放 (Aspect Ratio)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('畫面比例縮放 (Aspect Ratio)'));
      await tester.pumpAndSettle();

      expect(find.text('適應 (Fit)'), findsOneWidget);
      expect(find.text('填滿裁剪 (Fill)'), findsOneWidget);
      expect(find.text('拉伸 (Stretch)'), findsOneWidget);

      // Selecting a specific mode applies exactly that mode and closes the picker.
      await tester.tap(find.byKey(const ValueKey('scale_mode_option_stretch')));
      await tester.pumpAndSettle();
      expect(find.text('拉伸 (Stretch)'), findsNothing);

      // Re-open settings, the row subtitle now reflects the chosen mode.
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();
      expect(find.text('畫面比例：拉伸 (Stretch)'), findsOneWidget);

      // Screen-lock row opens a picker offering keep-unlocked / lock-now.
      await tester.ensureVisible(find.text('螢幕鎖定防誤觸 (Screen Lock)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('螢幕鎖定防誤觸 (Screen Lock)'));
      await tester.pumpAndSettle();

      expect(find.text('保持解鎖 (Keep Unlocked)'), findsOneWidget);
      expect(find.text('立即鎖定 (Lock Now)'), findsOneWidget);

      // Choosing "keep unlocked" leaves the player unlocked.
      await tester.tap(find.byKey(const ValueKey('screen_lock_option_keep_unlocked')));
      await tester.pumpAndSettle();
      expect(find.text('保持解鎖 (Keep Unlocked)'), findsNothing);
    });

    testWidgets('Portrait PlayerScreen omits green/red engine text, avoids overflow, and handles double-tap fast forward safely',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final testEp = CatalogEpisode(
        id: 'https://srgoideas.com/portrait_test/',
        title: '綜藝玩很大 2026-11-21 超長標題測試在窄螢幕下不會溢出或換行顯示異常',
        date: '2026-11-21',
        url: 'https://srgoideas.com/portrait_test/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/portrait_test/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(episode: testEp, initialPartIndex: 0),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.textContaining('ExoPlayer 1080p Engine'), findsNothing);
      expect(find.textContaining('本機離線播放'), findsNothing);

      // Simulate double-tap on the right side (fast forward)
      const rightTapPos = Offset(330, 420);
      await tester.tapAt(rightTapPos);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(rightTapPos);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('+10 秒'), findsOneWidget);

      // Wait for seek feedback timer (700ms) to expire cleanly
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('+10 秒'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Skip intro (30s) pill displays only for 5s upon entering PlayerScreen',
        (WidgetTester tester) async {
      final fakeController = _FakeVideoPlayerController();

      final testEp = CatalogEpisode(
        id: 'https://srgoideas.com/skip_intro_5s/',
        title: '綜藝玩很大 2026-11-29 5秒跳過片頭測試',
        date: '2026-11-29',
        url: 'https://srgoideas.com/skip_intro_5s/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/skip_intro_5s/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(
          episode: testEp,
          initialPartIndex: 0,
          testController: fakeController,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // Visible right after entering player and playback initializes
      expect(find.text('跳過片頭 (30s)'), findsOneWidget);

      // Still visible after 4 seconds
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('跳過片頭 (30s)'), findsOneWidget);

      // Automatically hidden once the 5s window elapses
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('跳過片頭 (30s)'), findsNothing);
    });

    testWidgets('HomeScreen launches Duboku or Kubb directly when set as default homepage',
        (WidgetTester tester) async {
      final settings = SettingsManager();
      addTearDown(settings.resetForTesting);

      settings.resetForTesting(defaultHomePage: DefaultHomePage.kubb);
      await tester.pumpWidget(
        const MaterialApp(
          key: ValueKey('kubb_app'),
          home: HomeScreen(key: ValueKey('kubb_home'), autoRefresh: false),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(KubbScreen), findsOneWidget);

      settings.resetForTesting(defaultHomePage: DefaultHomePage.duboku);
      await tester.pumpWidget(
        const MaterialApp(
          key: ValueKey('duboku_app'),
          home: HomeScreen(key: ValueKey('duboku_home'), autoRefresh: false),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(DubokuScreen), findsOneWidget);
    });

    test('SettingsManager precacheEnabled defaults to true and toggles cleanly', () async {
      final manager = SettingsManager();
      manager.resetForTesting();
      expect(manager.precacheEnabled, true);
      await manager.setPrecacheEnabled(false);
      expect(manager.precacheEnabled, false);
      await manager.setPrecacheEnabled(true);
      expect(manager.precacheEnabled, true);
      manager.resetForTesting();
    });

    testWidgets('Player OSD shows cached percentage and hides with OSD controls',
        (WidgetTester tester) async {
      final controller = _FakeVideoPlayerController()
        ..value = VideoPlayerValue(
          duration: const Duration(minutes: 40),
          size: const Size(1280, 720),
          position: const Duration(minutes: 1),
          buffered: [DurationRange(Duration.zero, const Duration(minutes: 8))],
          isInitialized: true,
          isPlaying: true,
        );

      final testEp = CatalogEpisode(
        id: 'https://srgoideas.com/cache_badge_test/',
        title: 'Pre-cache Badge Test',
        date: '2026-12-02',
        url: 'https://srgoideas.com/cache_badge_test/',
        parts: [
          CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/cache_badge_test/1'),
        ],
      );

      await tester.pumpWidget(MaterialApp(
        home: NativePlayerScreen(
          episode: testEp,
          initialPartIndex: 0,
          testController: controller,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      // OSD is initially visible: cached badge (8 / 40 = 20%) renders inside OSD overlay
      expect(find.byKey(const ValueKey('player_cached_percent_badge')), findsOneWidget);
      expect(find.text('已快取 20%'), findsOneWidget);
      final visibleOpacity = tester.widget<AnimatedOpacity>(
        find.byKey(const ValueKey('osd_controls_overlay')),
      );
      expect(visibleOpacity.opacity, 1.0);

      // Once OSD auto-hides after 4s idle, the cached badge hides alongside player controls
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));
      final hiddenOpacity = tester.widget<AnimatedOpacity>(
        find.byKey(const ValueKey('osd_controls_overlay')),
      );
      expect(hiddenOpacity.opacity, 0.0);
    });
  });
}
