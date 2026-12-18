import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../catalog/parser.dart';
import '../huarenok/huarenok_service.dart';
import '../kazumi/kazumi_service.dart';
import '../kkys20/kkys20_service.dart';
import '../kubb/kubb_service.dart';
import '../nunuyy/nunuyy_service.dart';
import '../xiaobao/xiaobao_service.dart';
import '../services/download_manager.dart';
import '../services/favorites_manager.dart';
import '../services/local_hls_server.dart';
import '../services/pip_manager.dart';
import '../services/playback_bridge.dart';
import '../services/playback_history_manager.dart';
import '../services/settings_manager.dart';
import '../services/sleep_timer_manager.dart';
import '../services/tv_cast_service.dart';
import '../services/tv_mode_service.dart';
import 'app_themes.dart';
import 'app_tokens.dart';
import 'downloads_screen.dart';
import 'history_screen.dart';
import 'send_to_tv_sheet.dart';
import 'share_dialog.dart';
import 'sleep_timer_sheet.dart';
import 'tv_focus.dart';

enum VideoScaleMode {
  fit, // 適應 (Fit / Contain)
  fill, // 填滿裁剪 (Fill / Cover)
  stretch, // 拉伸 (Stretch / Fill)
}

enum _VerticalDragTarget { none, brightness, volume }

class NativePlayerScreen extends StatefulWidget {
  final CatalogEpisode episode;
  final int initialPartIndex;
  final File? localFile;
  final bool offlineOnly;
  final List<CatalogEpisode>? playlist;
  final List<CatalogEpisode>? recommendations;
  final String recommendationsTitle;
  final void Function(CatalogEpisode item)? onRecommendationSelected;
  final VideoPlayerController? testController;

  const NativePlayerScreen({
    super.key,
    required this.episode,
    this.initialPartIndex = 0,
    this.localFile,
    this.offlineOnly = false,
    this.playlist,
    this.recommendations,
    this.recommendationsTitle = '相關推薦',
    this.onRecommendationSelected,
    @visibleForTesting this.testController,
  });

  static String format12HourClock(DateTime dt) {
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour12:$minute $period';
  }

  /// Excludes system edge-swipe gutters (top status bar pull-down, right/left nav bar reveal,
  /// bottom gesture bar) so revealing native system bars never adjusts brightness or volume.
  static bool isInVerticalAdjustmentZone(
    Offset pos,
    Size viewportSize, {
    EdgeInsets systemInsets = EdgeInsets.zero,
  }) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return false;
    final topGuard = math.max(48.0, systemInsets.top + 32.0);
    final bottomGuard = math.max(40.0, systemInsets.bottom + 28.0);
    final leftGuard = math.max(36.0, systemInsets.left + 28.0);
    final rightGuard = math.max(48.0, systemInsets.right + 32.0);
    return pos.dy >= topGuard &&
        pos.dy <= viewportSize.height - bottomGuard &&
        pos.dx >= leftGuard &&
        pos.dx <= viewportSize.width - rightGuard;
  }

  @override
  State<NativePlayerScreen> createState() => _NativePlayerScreenState();
}

class _NativePlayerScreenState extends State<NativePlayerScreen>
    with WidgetsBindingObserver, RouteAware {
  late CatalogEpisode _currentEpisode;
  late int _currentPartIndex;
  VideoPlayerController? _controller;
  String? _resolvedStreamUrl;
  bool _isLoading = true;
  String? _errorMessage;
  /// Set when the part is only available as a YouTube/Dailymotion embed, which
  /// video_player cannot play; the error overlay then offers to open it.
  CatalogEmbed? _externalEmbed;
  bool _showOsd = true;
  Timer? _osdTimer;
  double _playbackSpeed = 1.0;
  static const List<double> _availableSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  bool _isAutoAdvancing = false;

  // Auto-play next part/episode countdown state
  bool _showAutoPlayHud = false;
  int _autoPlayCountdown = 5;
  Timer? _autoPlayCountdownTimer;
  bool _autoPlayDismissedForThisPart = false;

  final DownloadManager _downloadManager = DownloadManager();
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();
  final FavoritesManager _favoritesManager = FavoritesManager();
  final PipManager _pipManager = PipManager();
  final SettingsManager _settingsManager = SettingsManager();
  final PlaybackBridge _playbackBridge = PlaybackBridge();
  final SleepTimerManager _sleepTimerManager = SleepTimerManager();
  bool _isExiting = false;
  PageRoute<dynamic>? _subscribedRoute;
  bool _isRouteCurrent = true;
  bool _autoPipActive = false;

  // Vertical swipe brightness & volume state
  double _currentBrightness = 0.5;
  double _currentVolume = 1.0;
  bool _promptedWriteSettings = false;
  bool _showBrightnessHud = false;
  bool _showVolumeHud = false;
  Timer? _hudFadeTimer;
  Timer? _clockTimer;
  String _clockText = NativePlayerScreen.format12HourClock(DateTime.now());
  bool _isVerticalDragging = false;
  _VerticalDragTarget _dragTarget = _VerticalDragTarget.none;
  double _dragStartY = 0;
  double _dragStartValue = 0;

  // Double-tap seek state
  bool _showSeekFeedback = false;
  bool _isSeekingForward = false;
  int _accumulatedSeekSeconds = 0;
  Timer? _seekFeedbackTimer;
  Timer? _singleTapDebounce;
  int _lastTapTime = 0;
  Offset _lastTapPosition = Offset.zero;

  // Press-and-hold 2x fast forward state
  bool _isFastForwarding = false;
  bool _showFastForwardHud = false;
  double _preFastForwardSpeed = 1.0;
  Timer? _longPressTimer;
  bool _isPointerDown = false;
  Offset _pointerDownPos = Offset.zero;

  // Video aspect ratio scale & pinch-to-zoom state
  VideoScaleMode _scaleMode = VideoScaleMode.fit;
  double _zoomScale = 1.0;
  double _pinchBaseZoom = 1.0;
  bool _isPinching = false;
  bool _pinchConvertedFromFill = false;
  bool _lastPinchSnappedFill = false;
  Size _lastViewportSize = Size.zero;
  bool _showZoomHud = false;
  Timer? _zoomHudTimer;
  final Set<int> _activePointerIds = <int>{};

  // Screen lock anti-touch state
  static const int _unlockHoldRequiredMs = 1000;
  bool _isScreenLocked = false;
  bool _showUnlockHint = false;
  Timer? _unlockHintTimer;
  Timer? _unlockHoldTimer;
  bool _isHoldingUnlock = false;
  int _unlockHoldElapsedMs = 0;
  double _unlockHoldProgress = 0.0;

  bool _wasPlayingBeforeLifecyclePause = false;
  bool _requestedNotifPermission = false;

  // Skip intro & smart stall fallback state (Feature 12)
  bool _skipIntroDismissedForThisPart = false;
  bool _skipIntroWindowActive = false;
  bool _hasStartedEntrySkipIntroTimer = false;
  Timer? _skipIntroTimer;
  bool _showStallFallbackHud = false;
  bool _completionCleanupShownForThisPart = false;
  DateTime? _bufferingStartTime;

  // TV remote / D-pad focus nodes
  final FocusNode _playerSurfaceFocusNode = FocusNode(debugLabel: 'player_surface');
  final FocusNode _centerPlayPauseFocusNode = FocusNode(debugLabel: 'player_center_play_pause');
  final FocusNode _osdBackFocusNode = FocusNode(debugLabel: 'player_osd_back');
  final FocusNode _errorRetryFocusNode = FocusNode(debugLabel: 'player_error_retry');
  final FocusNode _unlockFocusNode = FocusNode(debugLabel: 'player_unlock');
  // Focus/scroll targets for the currently-watching part/episode inside the OSD.
  final FocusNode _currentPartFocusNode = FocusNode(debugLabel: 'player_current_part');
  final ScrollController _partsScrollController = ScrollController();
  final GlobalKey _currentPartKey = GlobalKey();

  void _startEntrySkipIntroTimer() {
    if (_hasStartedEntrySkipIntroTimer || _skipIntroDismissedForThisPart) return;
    _hasStartedEntrySkipIntroTimer = true;
    _skipIntroTimer?.cancel();
    _skipIntroWindowActive = true;
    _skipIntroTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() {
        _skipIntroWindowActive = false;
        _skipIntroDismissedForThisPart = true;
      });
    });
  }

  Future<void> _safeSeekTo(VideoPlayerController? controller, Duration target) async {
    if (controller == null || _isExiting || !mounted) return;
    try {
      if (!controller.value.isInitialized || controller.value.hasError) return;
      await controller.seekTo(target);
    } catch (e) {
      debugPrint('[Player] seekTo ignored error: $e');
    }
  }

  Future<void> _safeSetPlaybackSpeed(VideoPlayerController? controller, double speed) async {
    if (controller == null || _isExiting || !mounted) return;
    try {
      if (!controller.value.isInitialized || controller.value.hasError) return;
      await controller.setPlaybackSpeed(speed);
    } catch (e) {
      debugPrint('[Player] setPlaybackSpeed ignored error: $e');
    }
  }

  bool get _canShowSkipIntro {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return false;
    if (_isScreenLocked ||
        _skipIntroDismissedForThisPart ||
        !_skipIntroWindowActive) {
      return false;
    }
    final pos = c.value.position;
    return pos >= Duration.zero && pos <= const Duration(seconds: 60) && c.value.isPlaying;
  }

  void _skipIntro() {
    final c = _controller;
    if (c == null) return;
    _skipIntroTimer?.cancel();
    final cur = c.value.position;
    final dur = c.value.duration;
    final target = cur + const Duration(seconds: 30);
    _safeSeekTo(c, dur > Duration.zero && target > dur ? dur : target);
    setState(() {
      _skipIntroWindowActive = false;
      _skipIntroDismissedForThisPart = true;
    });
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('⏩ 已為您跳過片頭 30 秒'),
        duration: Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // Tracks last applied native system UI bar visibility so we only toggle Chrome on state changes
  bool? _lastImmersiveUiState;
  bool _lastBuildIsLandscape = false;

  Color get _playerAccent => AppColors.accent;
  Color get _playerOnAccent => AppColors.onAccent;
  Color get _playerAccentOnDark {
    final c = AppColors.accent;
    if (AppThemePalette.contrastRatio(c, const Color(0xFF141414)) >= 3.5) {
      return c;
    }
    final darkAccent = AppThemes.byId(_settingsManager.themeId, brightness: Brightness.dark).accentForeground;
    if (AppThemePalette.contrastRatio(darkAccent, const Color(0xFF141414)) >= 3.5) {
      return darkAccent;
    }
    return AppColors.accentForeground;
  }

  /// Ensures side-mounted lock/unlock buttons clear any display cutout or system nav safe area
  /// while preserving the default 20px resting margin when no left safe-area inset is present.
  Positioned _buildSideLockPositioned({
    required BuildContext context,
    required EdgeInsets tvOverscan,
    required Widget child,
  }) {
    final safePad = MediaQuery.paddingOf(context);
    return Positioned(
      left: math.max(20.0, safePad.left + 12.0) + tvOverscan.left,
      top: safePad.top,
      bottom: safePad.bottom,
      child: Center(child: child),
    );
  }

  void _syncSystemUiMode({bool? isLandscape}) {
    final landscape = isLandscape ?? _lastBuildIsLandscape;
    // Keep landscape fullscreen in immersive sticky mode even while OSD is visible so the
    // Android/iOS status bar (clock/battery) never drops down over the top player controls.
    final shouldHideSystemBars =
        !_isExiting &&
        !_pipManager.isInPipMode.value &&
        (landscape || !_showOsd || _isScreenLocked);
    if (_lastImmersiveUiState == shouldHideSystemBars) return;
    _lastImmersiveUiState = shouldHideSystemBars;
    if (shouldHideSystemBars) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      AppSystemUi.restoreNormalChrome();
    }
  }

  void _handleMediaAction(String action) {
    final c = _controller;
    if (!mounted || _isExiting || c == null || !c.value.isInitialized) return;
    if (action == 'play') {
      c.play().then((_) {
        if (mounted) _syncPlaybackState();
      });
      _syncPlaybackState(playingOverride: true);
    } else if (action == 'pause') {
      c.pause().then((_) {
        if (mounted) _syncPlaybackState();
      });
      _syncPlaybackState(playingOverride: false);
    } else if (action == 'toggle') {
      _togglePlayPause();
    }
  }

  @override
  void initState() {
    super.initState();
    _currentEpisode = widget.episode;
    WidgetsBinding.instance.addObserver(this);
    _currentPartIndex = widget.initialPartIndex;
    _pipManager.isInPipMode.addListener(_onPipUpdate);
    _pipManager.onPipAction = _handlePipAction;
    if (DeviceProfile().isTvDevice) {
      TvCastReceiverService().setOnControlReceived(_handleRemoteCastControl);
    }
    _pipManager.setPlaybackState(false);
    _syncAutoPip(force: true);
    _playbackBridge.onMediaAction = _handleMediaAction;
    _downloadManager.addListener(_onDownloadUpdate);
    _historyManager.init();
    _settingsManager.init();
    _settingsManager.addListener(_onSettingsUpdate);
    _sleepTimerManager.addListener(_onSleepTimerUpdate);
    _sleepTimerManager.onExpired = _onSleepTimerExpired;
    _syncDeviceBrightnessAndVolume();
    _initPlayerForPart(_currentPartIndex);
    _focusOsdEntryIfTv();
    _clockTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || _isExiting) return;
      final next = NativePlayerScreen.format12HourClock(DateTime.now());
      if (next != _clockText) {
        setState(() => _clockText = next);
      }
    });
  }

  void _syncDeviceBrightnessAndVolume() {
    _playbackBridge.getScreenBrightness().then((b) {
      if (mounted && !_isVerticalDragging && !_isPointerDown) {
        setState(() => _currentBrightness = b);
      }
    });
    _playbackBridge.getSystemVolume().then((v) {
      if (mounted && v != null && !_isVerticalDragging && !_isPointerDown) {
        setState(() => _currentVolume = v);
      }
    });
  }

  CatalogEpisode? get _nextEpisode {
    final list = widget.playlist;
    if (list == null || list.isEmpty) return null;
    final curIdx = list.indexWhere((e) => e.id == _currentEpisode.id);
    if (curIdx >= 0 && curIdx + 1 < list.length) {
      return list[curIdx + 1];
    }
    return null;
  }

  bool get _hasNextPartOrEpisode {
    if (_currentPartIndex + 1 < _currentEpisode.parts.length) return true;
    return _nextEpisode != null;
  }

  String get _nextPlayTargetLabel {
    if (_currentPartIndex + 1 < _currentEpisode.parts.length) {
      return '下一段：${_currentEpisode.parts[_currentPartIndex + 1].label}';
    }
    final nextEp = _nextEpisode;
    if (nextEp != null) {
      return '下一集：${nextEp.title}';
    }
    return '';
  }

  void _startAutoPlayCountdown() {
    if (_showAutoPlayHud || !_settingsManager.autoPlayNext || _isScreenLocked || _autoPlayDismissedForThisPart) {
      return;
    }
    if (!_hasNextPartOrEpisode) return;

    _autoPlayCountdownTimer?.cancel();
    setState(() {
      _showAutoPlayHud = true;
      _autoPlayCountdown = 5;
    });

    _autoPlayCountdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_autoPlayCountdown <= 1) {
        timer.cancel();
        _proceedAutoPlayNext();
      } else {
        setState(() {
          _autoPlayCountdown--;
        });
      }
    });
  }

  void _cancelAutoPlayCountdown({bool permanentForThisPart = true}) {
    _autoPlayCountdownTimer?.cancel();
    _autoPlayCountdownTimer = null;
    if (mounted) {
      setState(() {
        _showAutoPlayHud = false;
        if (permanentForThisPart) {
          _autoPlayDismissedForThisPart = true;
        }
      });
    }
  }

  void _proceedAutoPlayNext() {
    _autoPlayCountdownTimer?.cancel();
    _autoPlayCountdownTimer = null;
    if (mounted) {
      setState(() {
        _showAutoPlayHud = false;
      });
    }

    if (_currentPartIndex + 1 < _currentEpisode.parts.length) {
      final nextPartIndex = _currentPartIndex + 1;
      _isAutoAdvancing = true;
      if (mounted) {
        ScaffoldMessenger.of(context).removeCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.playlist_play, color: _playerOnAccent, size: 20),
                const SizedBox(width: 8),
                Text(
                  '自動為您播放：${_currentEpisode.parts[nextPartIndex].label}',
                  style: TextStyle(color: _playerOnAccent),
                ),
              ],
            ),
            duration: const Duration(seconds: 2),
            backgroundColor: _playerAccent,
          ),
        );
      }
      _switchPart(nextPartIndex);
    } else if (_nextEpisode != null) {
      final nextEp = _nextEpisode!;
      if (mounted) {
        ScaffoldMessenger.of(context).removeCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.skip_next, color: _playerOnAccent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '自動為您播放下一集：${nextEp.title}',
                    style: TextStyle(color: _playerOnAccent),
                  ),
                ),
              ],
            ),
            duration: const Duration(seconds: 3),
            backgroundColor: _playerAccent,
          ),
        );
      }
      _switchToEpisode(nextEp, 0);
    } else {
      if (mounted) setState(() {});
    }
  }

  void _switchToEpisode(CatalogEpisode nextEpisode, int partIndex) {
    _persistCurrentPosition(force: true);
    _cancelAutoPlayCountdown(permanentForThisPart: false);
    setState(() {
      _currentEpisode = nextEpisode;
      _currentPartIndex = partIndex;
      _autoPlayDismissedForThisPart = false;
      _skipIntroDismissedForThisPart = false;
      _completionCleanupShownForThisPart = false;
      _isAutoAdvancing = false;
    });
    _initPlayerForPart(partIndex, forceLiveResolve: true);
  }

  void _onSleepTimerUpdate() {
    if (mounted) setState(() {});
  }

  void _onSleepTimerExpired() {
    if (!mounted || _isExiting) return;
    _controller?.pause();
    _syncPlaybackState();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          '睡眠定時已到達，播放已暫停',
          style: TextStyle(color: Colors.white),
        ),
        duration: const Duration(seconds: 8),
        backgroundColor: const Color(0xFF262626),
        action: SnackBarAction(
          label: '+15 分鐘',
          textColor: _playerAccentOnDark,
          onPressed: () {
            _sleepTimerManager.extend15Minutes();
            _controller?.play();
            _syncPlaybackState();
          },
        ),
      ),
    );
    setState(() {});
  }

  void _onSettingsUpdate() {
    if (mounted) {
      _syncPlaybackState();
      _syncAutoPip();
      setState(() {});
    }
  }

  void _syncPlaybackState({bool? playingOverride}) {
    if (_isExiting) {
      _playbackBridge.setKeepScreenOn(false);
      _playbackBridge.stopBackgroundPlay();
      return;
    }

    final value = _controller?.value;
    final isPlaying = playingOverride ?? (value?.isPlaying ?? false);
    final isActivePlayback = isPlaying || (value?.isBuffering ?? false);
    _pipManager.setPlaybackState(isPlaying);

    // 1. Keep Screen Awake
    if (isActivePlayback && _settingsManager.keepScreenAwake) {
      _playbackBridge.setKeepScreenOn(true);
    } else {
      _playbackBridge.setKeepScreenOn(false);
    }

    // 2. Background Audio Service: start once playback begins and keep active
    // across seeks, buffering, part switches, and transient pauses until player exit or disabled.
    final isInitialized = value?.isInitialized ?? false;
    final allowBackgroundPlay =
        !DeviceProfile().isTvDevice && _settingsManager.backgroundPlay;
    final shouldKeepBackgroundService = allowBackgroundPlay &&
        ((isInitialized && isPlaying) || _playbackBridge.isBackgroundServiceRunning);

    if (shouldKeepBackgroundService) {
      if (!_requestedNotifPermission) {
        _requestedNotifPermission = true;
        unawaited(_downloadManager.requestNotificationPermission());
      }
      final parts = _currentEpisode.parts;
      final partLabel = parts.isNotEmpty && _currentPartIndex < parts.length
          ? parts[_currentPartIndex].label
          : '播放中';
      _playbackBridge.startBackgroundPlay(
        title: _currentEpisode.title,
        part: partLabel,
        isPlaying: isPlaying,
      );
    } else {
      _playbackBridge.stopBackgroundPlay();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (_isExiting) return;

    final allowBackgroundPlay =
        !DeviceProfile().isTvDevice && _settingsManager.backgroundPlay;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      // If background play is disabled (or on TV) AND not in PiP mode, pause video playback
      if (!allowBackgroundPlay && !_pipManager.isInPipMode.value) {
        if (_controller?.value.isPlaying == true) {
          _wasPlayingBeforeLifecyclePause = true;
        }
        _controller?.pause();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_wasPlayingBeforeLifecyclePause) {
        _wasPlayingBeforeLifecyclePause = false;
        if (!allowBackgroundPlay) {
          _controller?.play();
        }
      }
      _lastImmersiveUiState = null;
      _syncSystemUiMode();
      _syncAutoPip();
      _syncDeviceBrightnessAndVolume();
    }
  }

  bool get _shouldEnableAutoPip =>
      mounted &&
      !_isExiting &&
      _isRouteCurrent &&
      !DeviceProfile().isTvDevice &&
      _settingsManager.autoPip;

  void _syncAutoPip({bool force = false}) {
    final shouldEnable = _shouldEnableAutoPip;
    if (!force && _autoPipActive == shouldEnable) return;
    _autoPipActive = shouldEnable;
    _pipManager.setAutoPip(shouldEnable, owner: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      appRouteObserver.subscribe(this, route);
      _isRouteCurrent = route.isCurrent;
      _syncAutoPip();
    }
  }

  @override
  void didPush() {
    _isRouteCurrent = true;
    _syncAutoPip();
  }

  @override
  void didPushNext() {
    // Another page route (e.g. Downloads / History) is now covering the player.
    _isRouteCurrent = false;
    _syncAutoPip();
  }

  @override
  void didPopNext() {
    _isRouteCurrent = true;
    _syncAutoPip(force: true);
  }

  @override
  void didPop() {
    _isRouteCurrent = false;
    _syncAutoPip();
  }

  void _onPipUpdate() {
    if (mounted) setState(() {});
  }

  void _handlePipAction(String action) {
    if (!mounted || _isExiting) return;
    final c = _controller;
    if (c == null) return;

    if (action == 'pause') {
      if (c.value.isPlaying) {
        c.pause().then((_) {
          if (mounted) _syncPlaybackState();
        });
      }
      _syncPlaybackState(playingOverride: false);
      setState(() => _showOsd = true);
      _osdTimer?.cancel();
      return;
    }

    if (action == 'play') {
      if (!c.value.isPlaying) {
        c.play().then((_) {
          if (mounted) _syncPlaybackState();
        });
      }
      _syncPlaybackState(playingOverride: true);
      _resetOsdTimer();
      setState(() {});
      return;
    }

    if (action == 'rewind') {
      _seekRelative(-10, fromPip: true);
      return;
    }

    if (action == 'forward') {
      _seekRelative(10, fromPip: true);
      return;
    }

    if (action == 'togglePlayPause') {
      _togglePlayPause();
    }
  }

  void _onDownloadUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _checkAndResumeHistory(VideoPlayerController controller, CatalogPart? part) async {
    if (part == null) return;
    final rec = _historyManager.getRecord(widget.episode.id, part.label);
    if (rec != null && rec.positionMs > 5000 && !rec.isCompleted && rec.positionMs < controller.value.duration.inMilliseconds - 3000) {
      await controller.seekTo(Duration(milliseconds: rec.positionMs));
    }
  }

  void _persistCurrentPosition({bool force = false}) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final parts = widget.episode.parts;
    final currentPart = parts.isNotEmpty && _currentPartIndex < parts.length ? parts[_currentPartIndex] : null;
    if (currentPart != null && controller.value.duration.inMilliseconds > 0) {
      _historyManager.savePosition(
        episodeId: widget.episode.id,
        partLabel: currentPart.label,
        partIndex: _currentPartIndex,
        positionMs: controller.value.position.inMilliseconds,
        durationMs: controller.value.duration.inMilliseconds,
        episodeTitle: widget.episode.title,
        thumbnailUrl: widget.episode.poster.isNotEmpty ? widget.episode.poster : widget.episode.backdrop,
        showName: widget.episode.showName,
        episode: widget.episode,
        forcePersist: force,
      );
    }
  }

  void _focusOsdEntryIfTv() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showOsd || _isScreenLocked) return;
      // Always scroll the currently-watching part into view (mobile + TV) so a
      // long part list reveals the part being played when the OSD appears.
      final partCtx = _currentPartKey.currentContext;
      if (partCtx != null) scrollItemIntoView(partCtx, alignment: 0.5);
      if (!DeviceProfile().isTvDevice) return;
      // On TV, land focus on the current part chip when there are multiple
      // parts; otherwise keep the existing center play/pause entry focus.
      final episode = _currentEpisode;
      if (!_isLoading &&
          _errorMessage == null &&
          episode.parts.length > 1 &&
          _currentPartFocusNode.context != null) {
        _currentPartFocusNode.requestFocus();
      } else if (!_isLoading && _errorMessage == null && _centerPlayPauseFocusNode.context != null) {
        _centerPlayPauseFocusNode.requestFocus();
      } else if (_osdBackFocusNode.context != null) {
        _osdBackFocusNode.requestFocus();
      }
    });
  }

  void _focusPlayerSurface() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _playerSurfaceFocusNode.context != null) {
        _playerSurfaceFocusNode.requestFocus();
      }
    });
  }

  void _dismissOsd() {
    _osdTimer?.cancel();
    if (_showOsd) {
      setState(() => _showOsd = false);
    }
    _focusPlayerSurface();
  }

  void _resetOsdTimer() {
    _osdTimer?.cancel();
    if (_showOsd && (_controller?.value.isPlaying ?? false)) {
      _osdTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && (_controller?.value.isPlaying ?? false)) {
          setState(() => _showOsd = false);
          _focusPlayerSurface();
        }
      });
    }
  }

  void _toggleOsd() {
    if (_isScreenLocked) {
      _showUnlockPrompt();
      return;
    }
    setState(() {
      _showOsd = !_showOsd;
      if (_showOsd) {
        _resetOsdTimer();
      }
    });
    if (_showOsd) {
      _syncDeviceBrightnessAndVolume();
      _focusOsdEntryIfTv();
    } else {
      _focusPlayerSurface();
    }
  }

  void _lockScreen() {
    HapticFeedback.mediumImpact();
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _singleTapDebounce?.cancel();
    _singleTapDebounce = null;
    _seekFeedbackTimer?.cancel();
    _seekFeedbackTimer = null;
    _unlockHoldTimer?.cancel();
    _unlockHoldTimer = null;
    _hudFadeTimer?.cancel();
    _activePointerIds.clear();
    _isPointerDown = false;
    setState(() {
      _isScreenLocked = true;
      _showOsd = false;
      _isVerticalDragging = false;
      _isPinching = false;
      _pinchConvertedFromFill = false;
      _isFastForwarding = false;
      _showFastForwardHud = false;
      _showSeekFeedback = false;
      _isSeekingForward = false;
      _accumulatedSeekSeconds = 0;
      _showBrightnessHud = false;
      _showVolumeHud = false;
      _showZoomHud = false;
      _isHoldingUnlock = false;
      _unlockHoldElapsedMs = 0;
      _unlockHoldProgress = 0.0;
    });
    _osdTimer?.cancel();
    _showUnlockPrompt();
  }

  void _unlockScreen() {
    HapticFeedback.lightImpact();
    _unlockHintTimer?.cancel();
    _unlockHoldTimer?.cancel();
    _unlockHoldTimer = null;
    setState(() {
      _isScreenLocked = false;
      _showUnlockHint = false;
      _isHoldingUnlock = false;
      _unlockHoldElapsedMs = 0;
      _unlockHoldProgress = 0.0;
      _showOsd = true;
    });
    _resetOsdTimer();
    _focusOsdEntryIfTv();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('🔓 螢幕已解鎖 (Screen Unlocked)'),
        duration: Duration(milliseconds: 1500),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _startUnlockHold() {
    if (!mounted || !_isScreenLocked) return;
    _unlockHintTimer?.cancel();
    _unlockHoldTimer?.cancel();
    setState(() {
      _showUnlockHint = true;
      _isHoldingUnlock = true;
      _unlockHoldElapsedMs = 0;
      _unlockHoldProgress = 0.0;
    });
    const stepMs = 50;
    _unlockHoldTimer = Timer.periodic(const Duration(milliseconds: stepMs), (timer) {
      if (!mounted || !_isScreenLocked || !_isHoldingUnlock) {
        timer.cancel();
        return;
      }
      _unlockHoldElapsedMs += stepMs;
      if (_unlockHoldElapsedMs >= _unlockHoldRequiredMs) {
        timer.cancel();
        _unlockHoldTimer = null;
        _unlockScreen();
      } else {
        setState(() {
          _unlockHoldProgress = (_unlockHoldElapsedMs / _unlockHoldRequiredMs).clamp(0.0, 1.0);
        });
      }
    });
  }

  void _cancelUnlockHold() {
    _unlockHoldTimer?.cancel();
    _unlockHoldTimer = null;
    if (_isHoldingUnlock || _unlockHoldProgress > 0) {
      if (mounted) {
        setState(() {
          _isHoldingUnlock = false;
          _unlockHoldElapsedMs = 0;
          _unlockHoldProgress = 0.0;
        });
      }
    }
    if (mounted && _isScreenLocked && _showUnlockHint) {
      _showUnlockPrompt();
    }
  }

  void _showUnlockPrompt() {
    _unlockHintTimer?.cancel();
    setState(() => _showUnlockHint = true);
    if (DeviceProfile().isTvDevice) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isScreenLocked && _showUnlockHint && _unlockFocusNode.context != null) {
          _unlockFocusNode.requestFocus();
        }
      });
    }
    _unlockHintTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _showUnlockHint = false);
        _focusPlayerSurface();
      }
    });
  }

  static int _computeBufferedPercent(List<DurationRange> buffered, Duration duration) {
    if (duration <= Duration.zero || buffered.isEmpty) return 0;
    var maxEnd = Duration.zero;
    for (final range in buffered) {
      if (range.end > maxEnd) maxEnd = range.end;
    }
    return ((maxEnd.inMilliseconds * 100) / duration.inMilliseconds).round().clamp(0, 100);
  }

  Future<void> _initPlayerForPart(int partIndex, {bool forceLiveResolve = true}) async {
    _osdTimer?.cancel();
    final oldController = _controller;
    oldController?.removeListener(_videoPlayerListener);

    setState(() {
      _controller = null;
      _isLoading = true;
      _errorMessage = null;
      _externalEmbed = null;
      _showOsd = true;
    });

    if (oldController != null) {
      try {
        await oldController.pause();
      } catch (_) {}
      await oldController.dispose();
    }

    final parts = widget.episode.parts;
    final part = parts.isNotEmpty && partIndex < parts.length ? parts[partIndex] : null;

    if (widget.testController != null) {
      final controller = widget.testController!;
      controller.addListener(_videoPlayerListener);
      if (mounted) {
        setState(() {
          _controller = controller;
          _resolvedStreamUrl = null;
          _isLoading = false;
          _isAutoAdvancing = false;
        });
        _startEntrySkipIntroTimer();
        _resetOsdTimer();
      }
      return;
    }

    // Check if offline local file is provided or already downloaded
    File? fileToPlay;
    if (widget.localFile != null && partIndex == widget.initialPartIndex && widget.localFile!.existsSync()) {
      fileToPlay = widget.localFile;
    } else if (part != null) {
      final downloaded = _downloadManager.getLocalFile(
        widget.episode.id,
        part.label,
        showId: widget.episode.showId,
        title: widget.episode.title,
      );
      if (downloaded != null && downloaded.existsSync()) {
        fileToPlay = downloaded;
      }
    }

    Object? localPlaybackError;
    if (fileToPlay != null) {
      VideoPlayerController? localController;
      try {
        final options = VideoPlayerOptions(
          allowBackgroundPlayback: !DeviceProfile().isTvDevice,
        );
        // AVPlayer (iOS/macOS) cannot open a raw .ts file; serve offline HLS
        // downloads as a local byte-range HLS playlist instead.
        final controller = LocalHlsServer.needsLocalHls(fileToPlay)
            ? VideoPlayerController.networkUrl(
                await LocalHlsServer.instance.playlistUriFor(fileToPlay),
                formatHint: VideoFormat.hls,
                videoPlayerOptions: options,
              )
            : VideoPlayerController.file(fileToPlay, videoPlayerOptions: options);
        localController = controller;
        if (!mounted || _isExiting) {
          await controller.dispose();
          return;
        }
        await controller.initialize();
        if (!mounted || _isExiting) {
          await controller.dispose();
          return;
        }
        await _checkAndResumeHistory(controller, part);
        controller.addListener(_videoPlayerListener);
        await controller.setPlaybackSpeed(_playbackSpeed);
        if (!mounted || _isExiting) {
          await controller.dispose();
          return;
        }
        await controller.play();

        if (mounted) {
          setState(() {
            _controller = controller;
            _isLoading = false;
            _isAutoAdvancing = false;
          });
          _syncPlaybackState(playingOverride: controller.value.isPlaying);
          _startEntrySkipIntroTimer();
          _resetOsdTimer();
        }
        return;
      } catch (e) {
        await localController?.dispose();
        debugPrint('Playing local file error: $e');
        localPlaybackError = e;
      }
    }

    // An explicitly downloaded item, or a failed local file, must never
    // silently resolve and play a remote stream.
    if (widget.offlineOnly || localPlaybackError != null) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isAutoAdvancing = false;
          _errorMessage = localPlaybackError == null
              ? '找不到離線檔案，請重新下載此集'
              : '離線檔案無法播放：$localPlaybackError\n(請重新下載此集)';
        });
      }
      return;
    }

    String? targetStreamUrl;
    CatalogEmbed? externalEmbed;

    // 1. Live Self-Healing Stream Token Resolution
    if (part != null && part.url.isNotEmpty && forceLiveResolve) {
      try {
        if (part.url.contains('kubb.tv/play/')) {
          final kubbStream = await KubbService().fetchPlayStreamUrl(part.url);
          if (kubbStream != null && kubbStream.isNotEmpty) {
            targetStreamUrl = kubbStream;
          }
        } else if (XiaobaoService.isPlayUrl(part.url)) {
          final xbStream = await XiaobaoService().fetchPlayStreamUrl(part.url);
          if (xbStream != null && xbStream.isNotEmpty) {
            targetStreamUrl = xbStream;
          }
        } else if (part.url.contains('nunuyy') && part.url.contains('/nnvod/')) {
          final nnStream = await NunuyyService().fetchPlayStreamUrl(part.url);
          if (nnStream != null && nnStream.isNotEmpty) {
            targetStreamUrl = nnStream;
          }
        } else if ((part.url.contains('huarenok') || part.url.contains('huavod')) &&
            part.url.contains('/vodplay/')) {
          final hrokStream = await HuarenokService().fetchPlayStreamUrl(part.url);
          if (hrokStream != null && hrokStream.isNotEmpty) {
            targetStreamUrl = hrokStream;
          }
        } else if (part.url.contains('kkys20.com') && part.url.contains('/play/')) {
          final kkysStream = await Kkys20Service().resolvePlayableStream(part.url);
          if (kkysStream != null && kkysStream.isNotEmpty) {
            targetStreamUrl = kkysStream;
          }
        } else if (KazumiService.isKazumiPlayUrl(part.url)) {
          final kzStream = await KazumiService().resolvePlayStreamUrl(part.url);
          if (kzStream != null && kzStream.isNotEmpty) {
            targetStreamUrl = kzStream;
          }
        } else if (part.url.toLowerCase().contains('.m3u8') ||
            part.url.toLowerCase().contains('.mp4') ||
            part.url.contains('girigirilove')) {
          targetStreamUrl = part.url;
        } else {
          final res = await http.get(
            Uri.parse(part.url),
            headers: {
              'User-Agent': 'Mozilla/5.0 (Linux; Android 14; sdk_gphone64_x86_64)',
              'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            },
          ).timeout(const Duration(seconds: 8));

          if (res.statusCode == 200) {
            final parsed = await CatalogParser.resolveStreamFromHtml(res.body, part.url);
            if (parsed != null && parsed.isNotEmpty) {
              targetStreamUrl = parsed;
            } else {
              externalEmbed = CatalogParser.parseEmbed(res.body);
            }
          }
        }
      } catch (e) {
        debugPrint('Live resolve notice: $e');
      }
    }

    // 2. Fallback to cached streamUrl if live scraping failed or skipped
    if (targetStreamUrl == null || targetStreamUrl.isEmpty) {
      if (part?.streamUrl.isNotEmpty == true) {
        targetStreamUrl = part!.streamUrl;
      } else if (part?.fallbackStreamUrl.isNotEmpty == true) {
        targetStreamUrl = part!.fallbackStreamUrl;
      }
    }

    if (targetStreamUrl == null || targetStreamUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _externalEmbed = externalEmbed;
          _errorMessage = externalEmbed != null
              ? '此集僅提供 ${externalEmbed.providerName} 版本，無法在 App 內播放'
              : '尚未取得可播放之串流連結\n請檢查網路連線或稍後重試';
        });
      }
      return;
    }

    // 3. Initialize ExoPlayer with streaming headers
    try {
      final uri = Uri.parse(targetStreamUrl);
      final isKubb = (part?.url.contains('kubb.tv') ?? false) ||
          targetStreamUrl.contains('kubb.tv') ||
          widget.episode.showId == 'kubb';
      final isXiaobao = XiaobaoService.isPortalUrl(part?.url ?? '') ||
          XiaobaoService.isPortalUrl(targetStreamUrl) ||
          widget.episode.showId == 'xiaobao';
      final isNunuyy = (part?.url.contains('nunuyy') ?? false) ||
          targetStreamUrl.contains('nunuyy') ||
          widget.episode.showId == 'nunuyy';
      final isHuarenok = (part?.url.contains('huarenok') ?? false) ||
          (part?.url.contains('huavod') ?? false) ||
          targetStreamUrl.contains('huavod') ||
          targetStreamUrl.contains('okhuaren') ||
          widget.episode.showId == 'huarenok';
      final isKkys20 = (part?.url.contains('kkys20') ?? false) ||
          targetStreamUrl.contains('kkys20') ||
          widget.episode.showId == 'kkys20';
      final isGirigiri = (part?.url.contains('girigirilove') ?? false) ||
          targetStreamUrl.contains('girigirilove') ||
          widget.episode.showId == 'girigiri';
      final isMoonci = (part?.url.startsWith('moonci:') ?? false) ||
          targetStreamUrl.contains('moonci.com');
      final isXifan = widget.episode.showId == 'xifanacg' ||
          (part?.url.startsWith('xifan:') ?? false) ||
          targetStreamUrl.contains('xifanacg') ||
          targetStreamUrl.contains('moedot.net') ||
          targetStreamUrl.contains('xfvod.pro');
      final isMoedotCdn = targetStreamUrl.contains('moedot.net');
      final isDbkk = (part?.url.contains('dbkk.cc') ?? false) ||
          targetStreamUrl.contains('dbkk.cc');
      final isDuboku = isDbkk ||
          targetStreamUrl.contains('dbokutv.com') ||
          targetStreamUrl.contains('dbku.tv') ||
          (part?.url.contains('dbku.tv') ?? false);
      final referer = isKubb
          ? 'https://www.kubb.tv/'
          : (isXiaobao
              ? '${XiaobaoService.baseUrl}/'
              : (isNunuyy
                  ? 'https://www.nunuyy5.com/'
                  : (isHuarenok
                      ? 'https://huavod.com/'
                      : (isKkys20
                          ? Kkys20Service.detailUrl(
                              Kkys20Service.extractVodId(part?.url ?? widget.episode.url),
                            )
                          : (isXifan
                              ? (isMoedotCdn ? '' : 'https://next.xifanacg.com/')
                              : (isMoonci
                                  ? 'https://www.moonci.com/'
                                  : (isGirigiri
                                      ? 'https://ani.girigirilove.com/'
                                      : (isDbkk
                                          ? 'https://www.dbkk.cc/'
                                          : (isDuboku ? 'https://www.dbku.tv/' : 'https://srgoideas.com/')))))))));
      final controller = VideoPlayerController.networkUrl(
        uri,
        httpHeaders: {
          if (referer.isNotEmpty) 'Referer': referer,
          if (isKubb) 'Origin': 'https://www.kubb.tv',
          if (isKkys20) 'Origin': 'https://www.kkys20.com',
          if (isMoonci && !isXifan) 'Origin': 'https://www.moonci.com',
          if (isGirigiri && !isXifan) 'Origin': 'https://ani.girigirilove.com',
          if (isXifan && !isMoedotCdn) 'Origin': 'https://next.xifanacg.com',
          'User-Agent': 'Mozilla/5.0 (Linux; Android 14; sdk_gphone64_x86_64)',
        },
        videoPlayerOptions: VideoPlayerOptions(
          allowBackgroundPlayback: !DeviceProfile().isTvDevice,
        ),
      );

      await controller.initialize();
      if (!mounted || _isExiting) {
        await controller.dispose();
        return;
      }
      await _checkAndResumeHistory(controller, part);
      controller.addListener(_videoPlayerListener);
      await controller.setPlaybackSpeed(_playbackSpeed);
      if (!mounted || _isExiting) {
        await controller.dispose();
        return;
      }

      // Non-blocking: start playback immediately and buffer ahead in background when enabled.
      await controller.play();

      if (mounted) {
        setState(() {
          _controller = controller;
          _resolvedStreamUrl = uri.toString();
          _isLoading = false;
          _isAutoAdvancing = false;
        });
        _syncPlaybackState(playingOverride: controller.value.isPlaying);
        _startEntrySkipIntroTimer();
        _resetOsdTimer();
      }
    } catch (e) {
      if (!forceLiveResolve && part != null && part.url.isNotEmpty) {
        return _initPlayerForPart(partIndex, forceLiveResolve: true);
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = '串流初始化失敗：$e\n(可能是過期權杖或網路波動，點擊下方重新解析並播放)';
        });
      }
    }
  }

  Future<void> _openExternalEmbed() async {
    final embed = _externalEmbed;
    if (embed == null) return;
    final opened = await launchUrl(
      Uri.parse(embed.watchUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('無法開啟 ${embed.watchUrl}')),
      );
    }
  }

  void _videoPlayerListener() {
    final controller = _controller;
    if (controller == null || !mounted || !controller.value.isInitialized) return;

    _syncPlaybackState();

    // Track real-time playback position
    if (controller.value.isPlaying) {
      _persistCurrentPosition(force: false);
    }

    // Autoplay next part/episode countdown when near end or finished
    if (!_isAutoAdvancing && controller.value.duration > const Duration(seconds: 2)) {
      final isFinished = controller.value.isCompleted ||
          (controller.value.position >= controller.value.duration - const Duration(milliseconds: 700));

      final remaining = controller.value.duration - controller.value.position;
      final isNearEnd = isFinished ||
          (controller.value.duration > const Duration(seconds: 8) && remaining <= const Duration(seconds: 5) && controller.value.isPlaying);

      if (isFinished) {
        // Offer quick cleanup for offline downloaded file once watched to completion
        if (!_completionCleanupShownForThisPart) {
          final parts = _currentEpisode.parts;
          final finishedPart = parts.isNotEmpty && _currentPartIndex < parts.length ? parts[_currentPartIndex] : null;
          if (finishedPart != null &&
              _downloadManager.isDownloaded(_currentEpisode.id, finishedPart.label,
                  showId: _currentEpisode.showId, title: _currentEpisode.title)) {
            _completionCleanupShownForThisPart = true;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '已看完「${finishedPart.label}」，可清理離線檔以節省空間',
                  style: const TextStyle(color: Colors.white),
                ),
                duration: const Duration(seconds: 4),
                backgroundColor: const Color(0xFF1E1E1E),
                action: SnackBarAction(
                  label: '刪除檔案',
                  textColor: _playerAccentOnDark,
                  onPressed: () => _downloadManager.deleteDownload(
                    _currentEpisode.id,
                    finishedPart.label,
                    showId: _currentEpisode.showId,
                    title: _currentEpisode.title,
                  ),
                ),
              ),
            );
          }
        }

        final isLastPart = _currentPartIndex >= _currentEpisode.parts.length - 1;
        if (_sleepTimerManager.isActive &&
            (_sleepTimerManager.mode == SleepTimerMode.endOfPart ||
             (_sleepTimerManager.mode == SleepTimerMode.endOfEpisode && isLastPart))) {
          _sleepTimerManager.onPartFinished(isLastPart: isLastPart);
          return;
        }
      }

      if (_showAutoPlayHud && controller.value.position < controller.value.duration - const Duration(seconds: 6)) {
        _cancelAutoPlayCountdown(permanentForThisPart: false);
      }

      if (isNearEnd && _settingsManager.autoPlayNext && !_isScreenLocked && !_autoPlayDismissedForThisPart && !_showAutoPlayHud) {
        if (_hasNextPartOrEpisode) {
          _startAutoPlayCountdown();
          return;
        }
      }
    }

    // Stall detection watchdog (Feature 12)
    if (controller.value.isBuffering && controller.value.isPlaying) {
      _bufferingStartTime ??= DateTime.now();
      if (DateTime.now().difference(_bufferingStartTime!).inSeconds >= 4 && !_showStallFallbackHud) {
        _showStallFallbackHud = true;
      }
    } else {
      _bufferingStartTime = null;
      if (_showStallFallbackHud && controller.value.isPlaying && !controller.value.isBuffering) {
        _showStallFallbackHud = false;
      }
    }

    setState(() {});
  }

  void _switchPart(int newIndex) {
    if (newIndex == _currentPartIndex && _controller != null) return;
    _persistCurrentPosition(force: true);
    _cancelAutoPlayCountdown(permanentForThisPart: false);
    setState(() {
      _currentPartIndex = newIndex;
      _autoPlayDismissedForThisPart = false;
      _skipIntroDismissedForThisPart = false;
      _completionCleanupShownForThisPart = false;
      _showStallFallbackHud = false;
      _bufferingStartTime = null;
      _isAutoAdvancing = false;
    });
    // Keep the newly-selected part focused/scrolled into view after a switch.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _currentPartKey.currentContext;
      if (ctx != null) scrollItemIntoView(ctx, alignment: 0.5);
      if (DeviceProfile().isTvDevice && _currentPartFocusNode.context != null) {
        _currentPartFocusNode.requestFocus();
      }
    });
    _initPlayerForPart(newIndex, forceLiveResolve: true);
  }

  void _setPlaybackSpeed(double nextSpeed) {
    final snapped = _availableSpeeds.reduce(
      (a, b) => (a - nextSpeed).abs() <= (b - nextSpeed).abs() ? a : b,
    );
    setState(() => _playbackSpeed = snapped);
    _safeSetPlaybackSpeed(_controller, snapped);
    _resetOsdTimer();
  }

  void _showPlaybackSpeedSlider() {
    _osdTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final currentIdx = _availableSpeeds
                .indexWhere((s) => (s - _playbackSpeed).abs() < 0.01)
                .clamp(0, _availableSpeeds.length - 1);
            final currentSpeed = _availableSpeeds[currentIdx];

            void selectIndex(int idx) {
              final clamped = idx.clamp(0, _availableSpeeds.length - 1);
              final targetSpeed = _availableSpeeds[clamped];
              setSheetState(() {});
              _setPlaybackSpeed(targetSpeed);
            }

            final mq = MediaQuery.of(ctx);
            final systemBottom =
                mq.viewPadding.bottom > mq.padding.bottom ? mq.viewPadding.bottom : mq.padding.bottom;

            return Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
                border: Border(top: BorderSide(color: AppColors.borderSubtle)),
              ),
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg + 2,
                AppSpacing.md,
                AppSpacing.lg + 2,
                systemBottom + AppSpacing.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.speed_rounded, color: AppColors.accentForeground, size: 20),
                      const SizedBox(width: AppSpacing.sm),
                      Text('播放倍速', style: AppType.title3Semibold),
                      const SizedBox(width: AppSpacing.sm),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.accentSoft,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(
                          '${currentSpeed}x',
                          key: const Key('playback_speed_sheet_value'),
                          style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        key: const Key('playback_speed_reset_btn'),
                        onPressed: currentSpeed == 1.0
                            ? null
                            : () => selectIndex(_availableSpeeds.indexOf(1.0)),
                        child: const Text('重設 1.0x'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      IconButton(
                        key: const Key('playback_speed_decrease_btn'),
                        tooltip: '減慢倍速',
                        onPressed: currentIdx > 0 ? () => selectIndex(currentIdx - 1) : null,
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(ctx).copyWith(
                            activeTrackColor: AppColors.accent,
                            inactiveTrackColor: AppColors.borderSubtle,
                            thumbColor: AppColors.accentForeground,
                            overlayColor: AppColors.accent.withValues(alpha: 0.16),
                            valueIndicatorColor: AppColors.accent,
                          ),
                          child: Slider(
                            key: const Key('playback_speed_slider'),
                            value: currentIdx.toDouble(),
                            min: 0,
                            max: (_availableSpeeds.length - 1).toDouble(),
                            divisions: _availableSpeeds.length - 1,
                            label: '${currentSpeed}x',
                            onChanged: (val) => selectIndex(val.round()),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const Key('playback_speed_increase_btn'),
                        tooltip: '加快倍速',
                        onPressed: currentIdx < _availableSpeeds.length - 1
                            ? () => selectIndex(currentIdx + 1)
                            : null,
                        icon: const Icon(Icons.add_circle_outline_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(_availableSpeeds.length, (i) {
                      final s = _availableSpeeds[i];
                      final isSelected = i == currentIdx;
                      return InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        onTap: () => selectIndex(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Text(
                            '${s}x',
                            style: AppType.caption1Semibold.copyWith(
                              color: isSelected ? AppColors.accentForeground : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      if (mounted) _resetOsdTimer();
    });
  }

  void _applyScaleMode(VideoScaleMode mode) {
    setState(() {
      _zoomScale = 1.0;
      _lastPinchSnappedFill = false;
      _showZoomHud = false;
      _scaleMode = mode;
    });

    final name = switch (_scaleMode) {
      VideoScaleMode.fit => '畫面比例：原始適應 (Fit)',
      VideoScaleMode.fill => '畫面比例：全螢幕填滿裁剪 (Fill)',
      VideoScaleMode.stretch => '畫面比例：全螢幕拉伸 (Stretch)',
    };

    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(name),
        duration: const Duration(milliseconds: 1200),
        behavior: SnackBarBehavior.floating,
      ),
    );
    _resetOsdTimer();
  }

  // OSD shortcut keeps the simple fit -> fill -> stretch -> fit cycle.
  void _cycleScaleMode() {
    final next = switch (_scaleMode) {
      VideoScaleMode.fit => VideoScaleMode.fill,
      VideoScaleMode.fill => VideoScaleMode.stretch,
      VideoScaleMode.stretch => VideoScaleMode.fit,
    };
    _applyScaleMode(next);
  }

  String _scaleModeLabel(VideoScaleMode mode) => switch (mode) {
        VideoScaleMode.fit => '適應 (Fit)',
        VideoScaleMode.fill => '填滿裁剪 (Fill)',
        VideoScaleMode.stretch => '拉伸 (Stretch)',
      };

  String _scaleModeSubtitle(VideoScaleMode mode) => switch (mode) {
        VideoScaleMode.fit => '保持原始比例，完整顯示畫面，兩側保留黑邊',
        VideoScaleMode.fill => '依螢幕比例放大並裁切邊緣，填滿全螢幕無黑邊',
        VideoScaleMode.stretch => '拉伸畫面填滿全螢幕，不保留原始比例',
      };

  IconData _scaleModeIconFor(VideoScaleMode mode) => switch (mode) {
        VideoScaleMode.fit => Icons.fit_screen,
        VideoScaleMode.fill => Icons.crop_free,
        VideoScaleMode.stretch => Icons.aspect_ratio,
      };

  IconData get _scaleModeIcon => switch (_scaleMode) {
        VideoScaleMode.fit => Icons.fit_screen,
        VideoScaleMode.fill => Icons.crop_free,
        VideoScaleMode.stretch => Icons.aspect_ratio,
      };

  String get _scaleModeTooltip => switch (_scaleMode) {
        VideoScaleMode.fit => '畫面比例：適應 (Fit)',
        VideoScaleMode.fill => '畫面比例：填滿 (Fill)',
        VideoScaleMode.stretch => '畫面比例：拉伸 (Stretch)',
      };

  double _estimateCoverZoomRatio(Size viewportSize) {
    final c = _controller;
    if (c == null || !c.value.isInitialized || viewportSize.height <= 0 || viewportSize.width <= 0) {
      return 1.35;
    }
    final videoAspect = c.value.aspectRatio > 0 ? c.value.aspectRatio : (16 / 9);
    final viewportAspect = viewportSize.width / viewportSize.height;
    final ratio = viewportAspect > videoAspect
        ? (viewportAspect / videoAspect)
        : (videoAspect / viewportAspect);
    return ratio.clamp(1.05, 4.5);
  }

  Widget _buildScaledVideoPlayer(VideoPlayerController controller) {
    final videoAspect = controller.value.aspectRatio > 0 ? controller.value.aspectRatio : (16 / 9);

    final Widget baseVideo = switch (_scaleMode) {
      VideoScaleMode.fit => AspectRatio(
          aspectRatio: videoAspect,
          child: VideoPlayer(controller),
        ),
      VideoScaleMode.fill => SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: controller.value.size.width > 0 ? controller.value.size.width : 1920,
              height: controller.value.size.height > 0 ? controller.value.size.height : 1080,
              child: VideoPlayer(controller),
            ),
          ),
        ),
      VideoScaleMode.stretch => SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.fill,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: controller.value.size.width > 0 ? controller.value.size.width : 1920,
              height: controller.value.size.height > 0 ? controller.value.size.height : 1080,
              child: VideoPlayer(controller),
            ),
          ),
        ),
    };

    if (_zoomScale == 1.0) {
      return Center(child: baseVideo);
    }

    // Clip at the full viewport bounds (outside AspectRatio) so pinching out
    // expands the video smoothly into the black bars just like YouTube mobile.
    return SizedBox.expand(
      child: ClipRect(
        child: Center(
          child: Transform.scale(
            scale: _zoomScale,
            alignment: Alignment.center,
            child: baseVideo,
          ),
        ),
      ),
    );
  }

  Future<void> _handleExitPlayer() async {
    if (_isExiting) return;
    _isExiting = true;
    _autoPipActive = false;
    _lastImmersiveUiState = false;

    // 0. Disable Auto-PiP & restore native chrome immediately so leaving never triggers PiP
    _pipManager.setAutoPip(false, owner: this);
    AppSystemUi.restoreNormalChrome();

    // 1. Instantly silence and pause audio/video
    try {
      await _controller?.pause();
    } catch (_) {}

    // Disable screen wakelock and background audio immediately
    try {
      await _playbackBridge.setKeepScreenOn(false);
      await _playbackBridge.stopBackgroundPlay();
      await _playbackBridge.setScreenBrightness(-1.0);
    } catch (_) {}

    // 2. Disable Auto-PiP immediately so system back gesture doesn't trigger PiP
    try {
      await _pipManager.setAutoPip(false, owner: this);
    } catch (_) {}

    // 3. Persist current watch history
    _persistCurrentPosition(force: true);

    // 4. Re-assert system navigation/status bar after native bridge calls complete
    AppSystemUi.restoreNormalChrome();
  }

  @override
  void deactivate() {
    _autoPipActive = false;
    _pipManager.setAutoPip(false, owner: this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    if (!_isExiting) {
      _syncAutoPip(force: true);
    }
  }

  void _handleRemoteCastControl(String command, int deltaSec) {
    if (!mounted || _isExiting) return;
    final c = _controller;
    switch (command) {
      case 'play':
        if (c != null && c.value.isInitialized && !c.value.isPlaying) {
          c.play();
          _syncPlaybackState(playingOverride: true);
        }
        break;
      case 'pause':
        if (c != null && c.value.isInitialized && c.value.isPlaying) {
          c.pause();
          _syncPlaybackState(playingOverride: false);
        }
        break;
      case 'togglePlay':
        if (c != null && c.value.isInitialized) {
          if (c.value.isPlaying) {
            c.pause();
            _syncPlaybackState(playingOverride: false);
          } else {
            c.play();
            _syncPlaybackState(playingOverride: true);
          }
        }
        break;
      case 'seekBy':
        if (deltaSec != 0) {
          _seekRelative(deltaSec, fromPip: true);
        }
        break;
      case 'stop':
        _exitPlayerFromRemote();
        break;
    }
  }

  @override
  void dispose() {
    _isExiting = true;
    if (DeviceProfile().isTvDevice) {
      TvCastReceiverService().setOnControlReceived(null);
    }
    _autoPipActive = false;
    appRouteObserver.unsubscribe(this);
    AppSystemUi.restoreNormalChrome();
    _playbackBridge.setKeepScreenOn(false);
    _playbackBridge.stopBackgroundPlay();
    _playbackBridge.setScreenBrightness(-1.0);
    _hudFadeTimer?.cancel();
    _clockTimer?.cancel();
    _settingsManager.removeListener(_onSettingsUpdate);
    _sleepTimerManager.removeListener(_onSleepTimerUpdate);
    if (_sleepTimerManager.onExpired == _onSleepTimerExpired) {
      _sleepTimerManager.onExpired = null;
    }
    _seekFeedbackTimer?.cancel();
    _singleTapDebounce?.cancel();
    _longPressTimer?.cancel();
    _unlockHintTimer?.cancel();
    _unlockHoldTimer?.cancel();
    _zoomHudTimer?.cancel();
    _skipIntroTimer?.cancel();
    _autoPlayCountdownTimer?.cancel();
    if (_playbackBridge.onMediaAction == _handleMediaAction) {
      _playbackBridge.onMediaAction = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    AppSystemUi.restoreNormalChrome();
    _persistCurrentPosition(force: true);
    _pipManager.setAutoPip(false, owner: this);
    if (_pipManager.onPipAction == _handlePipAction) {
      _pipManager.onPipAction = null;
    }
    _pipManager.isInPipMode.removeListener(_onPipUpdate);
    _downloadManager.removeListener(_onDownloadUpdate);
    _osdTimer?.cancel();
    _controller?.removeListener(_videoPlayerListener);
    try {
      _controller?.pause();
    } catch (_) {}
    _controller?.dispose();
    _playerSurfaceFocusNode.dispose();
    _centerPlayPauseFocusNode.dispose();
    _osdBackFocusNode.dispose();
    _errorRetryFocusNode.dispose();
    _unlockFocusNode.dispose();
    _currentPartFocusNode.dispose();
    _partsScrollController.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    final c = _controller;
    if (c == null) return;
    final nextPlaying = !c.value.isPlaying;
    if (nextPlaying) {
      c.play().then((_) {
        if (mounted) _syncPlaybackState();
      });
      _resetOsdTimer();
    } else {
      c.pause().then((_) {
        if (mounted) _syncPlaybackState();
      });
      setState(() => _showOsd = true);
      _osdTimer?.cancel();
    }
    _syncPlaybackState(playingOverride: nextPlaying);
    setState(() {});
  }

  void _showPlaybackSettingsSheet() {
    _osdTimer?.cancel();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final mediaQuery = MediaQuery.of(ctx);
        final bottomInset = mediaQuery.padding.bottom;
        final maxSheetHeight = mediaQuery.size.height * 0.75;
        return ListenableBuilder(
          listenable: _settingsManager,
          builder: (ctx, _) => ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSheetHeight),
            child: Container(
              decoration: const BoxDecoration(
                color: Color(0xFF1E1E1E),
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: SafeArea(
                top: true,
                bottom: true,
                minimum: const EdgeInsets.only(top: 8),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(18, 6, 18, (bottomInset + 16) / 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.tune, color: _playerAccentOnDark, size: 20),
                              const SizedBox(width: 8),
                              const Text(
                                '播放偏好設定 (Settings)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, color: Colors.white70),
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Material(
                            color: const Color(0xFF2A2A2A),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: const BorderSide(color: Colors.white12),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                if (!DeviceProfile().isTvDevice) ...[
                                  CompactSwitchTile(
                                    title: '背景播放 (鎖定螢幕繼續播放音訊)',
                                    subtitle: '螢幕關閉鎖定或切換應用時，背景繼續播放聲音',
                                    titleColor: Colors.white,
                                    subtitleColor: Colors.white60,
                                    value: _settingsManager.backgroundPlay,
                                    onChanged: (val) => _settingsManager.setBackgroundPlay(val),
                                  ),
                                  const Divider(color: Colors.white12, height: 1),
                                ],
                                CompactSwitchTile(
                                  key: const Key('player_settings_auto_pip_switch'),
                                  title: '切換應用自動進入畫中畫 (Auto PiP)',
                                  subtitle: '觀看影片切換至其他應用程式時，自動縮為畫中畫小視窗',
                                  titleColor: Colors.white,
                                  subtitleColor: Colors.white60,
                                  value: _settingsManager.autoPip,
                                  onChanged: (val) => _settingsManager.setAutoPip(val),
                                ),
                                const Divider(color: Colors.white12, height: 1),
                                CompactSwitchTile(
                                  title: '播放中防止裝置休眠 (保持螢幕常亮)',
                                  subtitle: '影片播放中螢幕不會因逾時自動變暗或關閉',
                                  titleColor: Colors.white,
                                  subtitleColor: Colors.white60,
                                  value: _settingsManager.keepScreenAwake,
                                  onChanged: (val) => _settingsManager.setKeepScreenAwake(val),
                                ),
                                const Divider(color: Colors.white12, height: 1),
                                CompactSwitchTile(
                                  title: '自動連續播放下一段 / 下一集',
                                  subtitle: '分段或整集播畢前浮現 5 秒倒數並自動續播',
                                  titleColor: Colors.white,
                                  subtitleColor: Colors.white60,
                                  value: _settingsManager.autoPlayNext,
                                  onChanged: (val) => _settingsManager.setAutoPlayNext(val),
                                ),
                                const Divider(color: Colors.white12, height: 1),
                                CompactSwitchTile(
                                  title: '播放預先快取 (Pre-cache)',
                                  subtitle: '線上串流播放時於背景預先快取後續片段，關閉或切換集數時自動清除快取',
                                  titleColor: Colors.white,
                                  subtitleColor: Colors.white60,
                                  value: _settingsManager.precacheEnabled,
                                  onChanged: (val) => _settingsManager.setPrecacheEnabled(val),
                                ),
                                const Divider(color: Colors.white12, height: 1),
                                ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                                  leading: Icon(
                                    _sleepTimerManager.isActive ? Icons.alarm_on : Icons.timer_outlined,
                                    size: 20,
                                    color: _sleepTimerManager.isActive ? _playerAccentOnDark : Colors.white70,
                                  ),
                                  title: const Text('睡眠定時器 (Sleep Timer)',
                                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                                  subtitle: Text(
                                    _sleepTimerManager.isActive
                                        ? '倒數中：${_sleepTimerManager.formattedTime}'
                                        : '定時自動暫停並停止背景音訊服務',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _sleepTimerManager.isActive ? _playerAccentOnDark : Colors.white60,
                                      fontSize: 11,
                                    ),
                                  ),
                                  trailing: const Icon(Icons.chevron_right, color: Colors.white38, size: 18),
                                  onTap: () {
                                    Navigator.of(ctx).pop();
                                    showSleepTimerSheet(context, onTimerChanged: () => setState(() {}));
                                  },
                                ),
                                const Divider(color: Colors.white12, height: 1),
                                ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                                  leading: Icon(_scaleModeIcon, color: _playerAccentOnDark, size: 20),
                                  title: const Text('畫面比例縮放 (Aspect Ratio)',
                                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                                  subtitle: Text(
                                    _scaleModeTooltip,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                                  ),
                                  trailing: const Icon(Icons.chevron_right, color: Colors.white38, size: 18),
                                  onTap: () {
                                    Navigator.of(ctx).pop();
                                    _showScaleModePicker();
                                  },
                                ),
                                const Divider(color: Colors.white12, height: 1),
                                ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                                  leading: Icon(Icons.history, color: _playerAccentOnDark, size: 20),
                                  title: const Text('觀看歷史紀錄 (Watch History)',
                                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                                  subtitle: const Text(
                                    '查看歷史播放清單與中斷點進度',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: Colors.white60, fontSize: 11),
                                  ),
                                  trailing: const Icon(Icons.chevron_right, color: Colors.white38, size: 18),
                                  onTap: () {
                                    Navigator.of(ctx).pop();
                                    Navigator.of(context).push(
                                      MaterialPageRoute(builder: (_) => const HistoryScreen()),
                                    );
                                  },
                                ),
                                const Divider(color: Colors.white12, height: 1),
                                ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                                  leading: Icon(Icons.lock_outline_rounded, color: _playerAccentOnDark, size: 20),
                                  title: const Text('螢幕鎖定防誤觸 (Screen Lock)',
                                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                                  subtitle: const Text(
                                    '鎖定所有控制項與手勢，防止誤觸',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: Colors.white60, fontSize: 11),
                                  ),
                                  trailing: const Icon(Icons.chevron_right, color: Colors.white38, size: 18),
                                  onTap: () {
                                    Navigator.of(ctx).pop();
                                    _showScreenLockPicker();
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ).then((_) {
      if (mounted) _resetOsdTimer();
    });
  }

  /// Lets the user pick a specific aspect-ratio scale mode from the settings
  /// sheet instead of blindly cycling to the next one.
  Future<void> _showScaleModePicker() {
    _osdTimer?.cancel();
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final bottomInset = MediaQuery.of(ctx).padding.bottom;
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF1E1E1E),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            top: true,
            bottom: true,
            minimum: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: EdgeInsets.fromLTRB(18, 6, 18, (bottomInset + 16) / 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.aspect_ratio, color: _playerAccentOnDark, size: 20),
                          const SizedBox(width: 8),
                          const Text(
                            '畫面比例縮放 (Aspect Ratio)',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, color: Colors.white70),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Material(
                    color: const Color(0xFF2A2A2A),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: Colors.white12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final mode in VideoScaleMode.values)
                          _buildOptionTile(
                            ctx: ctx,
                            key: ValueKey('scale_mode_option_${mode.name}'),
                            icon: _scaleModeIconFor(mode),
                            label: _scaleModeLabel(mode),
                            subtitle: _scaleModeSubtitle(mode),
                            isSelected: _scaleMode == mode,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              _applyScaleMode(mode);
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ).then((_) {
      if (mounted) _resetOsdTimer();
    });
  }

  /// Lets the user choose to lock the screen now (or keep it unlocked) instead
  /// of locking immediately when the settings row is tapped.
  List<CatalogEpisode> get _effectiveRecommendations {
    final explicit = widget.recommendations;
    if (explicit != null && explicit.isNotEmpty) {
      return explicit.where((e) => e.id != _currentEpisode.id).take(12).toList();
    }
    final pl = widget.playlist;
    if (pl != null && pl.length > 1) {
      // In-player episode selector: keep every playlist episode (including
      // the one currently playing) so it can be focused/scrolled into view.
      return List<CatalogEpisode>.from(pl);
    }
    return const [];
  }

  bool get _isPlaylistEpisodeSelector {
    final explicit = widget.recommendations;
    return (explicit == null || explicit.isEmpty) &&
        widget.playlist != null &&
        widget.playlist!.length > 1;
  }

  Future<void> _showRecommendationsSheet() {
    _osdTimer?.cancel();
    final recs = _effectiveRecommendations;
    final isEpisodeSelector = _isPlaylistEpisodeSelector;
    // Playlist-backed episode selector includes the current episode: focus
    // and scroll to it on open. Recommendations exclude it, so fall back to
    // the first recommendation there.
    String? focusEpisodeId =
        isEpisodeSelector && recs.any((e) => e.id == _currentEpisode.id)
            ? _currentEpisode.id
            : null;
    final sheetController = ScrollController();
    final sheetFocusNode = FocusNode(debugLabel: 'player_recommendations_entry');
    final sheetItemKey = GlobalKey();
    focusEpisodeId ??= recs.isNotEmpty ? recs.first.id : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Second frame: the sheet route is inserted after this callback is
      // registered, so wait one more frame for its items to mount.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = sheetItemKey.currentContext;
        if (ctx != null) {
          scrollItemIntoView(ctx);
          if (DeviceProfile().isTvDevice) sheetFocusNode.requestFocus();
        }
      });
    });
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final bottomInset = MediaQuery.of(ctx).padding.bottom;
        return Container(
          key: const ValueKey('player_recommendations_sheet'),
          decoration: const BoxDecoration(
            color: Color(0xFF1E1E1E),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            top: true,
            bottom: true,
            minimum: const EdgeInsets.only(top: 8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.72,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(18, 6, 18, (bottomInset + 16) / 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.auto_awesome_outlined, color: _playerAccentOnDark, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              isEpisodeSelector
                                  ? '選集 (${recs.length})'
                                  : '${widget.recommendationsTitle} (${recs.length})',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, color: Colors.white70),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView.separated(
                        controller: sheetController,
                        shrinkWrap: true,
                        itemCount: recs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final rec = recs[idx];
                          final meta = [
                            if (rec.showName.isNotEmpty) rec.showName,
                            if (rec.date.isNotEmpty) rec.date,
                          ].join(' · ');
                          final isEntry = rec.id == focusEpisodeId;
                          final isCurrent =
                              isEpisodeSelector && rec.id == _currentEpisode.id;
                          return Material(
                            key: isEntry ? sheetItemKey : null,
                            color: isCurrent
                                ? _playerAccent.withValues(alpha: 0.22)
                                : const Color(0xFF2A2A2A),
                            borderRadius: BorderRadius.circular(12),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              focusNode: isEntry ? sheetFocusNode : null,
                              autofocus: isEntry && DeviceProfile().isTvDevice,
                              onTap: () {
                                if (isCurrent) {
                                  Navigator.of(ctx).pop();
                                  return;
                                }
                                Navigator.of(ctx).pop();
                                final cb = widget.onRecommendationSelected;
                                if (cb != null) {
                                  unawaited(_handleExitPlayer());
                                  if (Navigator.of(context).canPop()) {
                                    Navigator.of(context).pop();
                                  }
                                  cb(rec);
                                } else if (rec.parts.isNotEmpty) {
                                  _switchToEpisode(rec, 0);
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: SizedBox(
                                        width: 54,
                                        height: 72,
                                        child: rec.poster.isNotEmpty
                                            ? Image.network(
                                                rec.poster,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) => Container(
                                                  color: Colors.white10,
                                                  alignment: Alignment.center,
                                                  child: const Icon(Icons.movie_outlined, color: Colors.white54),
                                                ),
                                              )
                                            : Container(
                                                color: Colors.white10,
                                                alignment: Alignment.center,
                                                child: const Icon(Icons.movie_outlined, color: Colors.white54),
                                              ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            rec.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (meta.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              meta,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white60,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (isCurrent) ...[
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: _playerAccent,
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '播放中',
                                          style: TextStyle(
                                            color: _playerOnAccent,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Icon(
                                      isCurrent ? Icons.play_circle_fill_rounded : Icons.play_circle_outline_rounded,
                                      color: _playerAccentOnDark,
                                      size: 22,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ).then((_) {
      sheetFocusNode.dispose();
      sheetController.dispose();
      if (mounted) _resetOsdTimer();
    });
  }

  Future<void> _showScreenLockPicker() {
    _osdTimer?.cancel();
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final bottomInset = MediaQuery.of(ctx).padding.bottom;
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF1E1E1E),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            top: true,
            bottom: true,
            minimum: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: EdgeInsets.fromLTRB(18, 6, 18, (bottomInset + 16) / 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, color: _playerAccentOnDark, size: 20),
                          const SizedBox(width: 8),
                          const Text(
                            '螢幕鎖定防誤觸 (Screen Lock)',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, color: Colors.white70),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Material(
                    color: const Color(0xFF2A2A2A),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: Colors.white12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        _buildOptionTile(
                          ctx: ctx,
                          key: const ValueKey('screen_lock_option_keep_unlocked'),
                          icon: Icons.lock_open_rounded,
                          label: '保持解鎖 (Keep Unlocked)',
                          subtitle: '維持目前可操作狀態，不鎖定控制項與手勢',
                          isSelected: !_isScreenLocked,
                          onTap: () => Navigator.of(ctx).pop(),
                        ),
                        const Divider(color: Colors.white12, height: 1),
                        _buildOptionTile(
                          ctx: ctx,
                          key: const ValueKey('screen_lock_option_lock_now'),
                          icon: Icons.lock_rounded,
                          label: '立即鎖定 (Lock Now)',
                          subtitle: '鎖定所有控制項與手勢，長按側邊按鈕 1 秒可解鎖',
                          isSelected: _isScreenLocked,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            if (!_isScreenLocked) _lockScreen();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ).then((_) {
      if (mounted) _resetOsdTimer();
    });
  }

  Widget _buildOptionTile({
    required BuildContext ctx,
    required Key key,
    required IconData icon,
    required String label,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? _playerAccent.withValues(alpha: 0.16) : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 20,
              color: isSelected ? _playerAccentOnDark : Colors.white38,
            ),
            const SizedBox(width: 10),
            Icon(icon, size: 18, color: isSelected ? Colors.white : Colors.white70),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _seekRelative(int seconds, {bool fromPip = false}) {
    if ((_isScreenLocked && !fromPip) || _isExiting || !mounted) return;
    final c = _controller;
    if (c == null || !c.value.isInitialized || c.value.hasError) return;
    final dur = c.value.duration;
    if (dur <= Duration.zero) return;
    final target = c.value.position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > dur ? dur : target);
    _safeSeekTo(c, clamped);
    if (!fromPip && !_pipManager.isInPipMode.value) {
      _resetOsdTimer();
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_isScreenLocked) {
      _activePointerIds.clear();
      _isPointerDown = false;
      return;
    }
    _activePointerIds.add(event.pointer);
    _isPointerDown = true;
    _pointerDownPos = event.localPosition;
    _longPressTimer?.cancel();
    if (_activePointerIds.length > 1) {
      _longPressTimer = null;
      _singleTapDebounce?.cancel();
      _singleTapDebounce = null;
      if (_isFastForwarding) {
        _isFastForwarding = false;
        _safeSetPlaybackSpeed(_controller, _preFastForwardSpeed);
        if (mounted) {
          setState(() {
            _showFastForwardHud = false;
          });
        }
      }
      return;
    }
    _longPressTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted &&
          _isPointerDown &&
          _activePointerIds.length == 1 &&
          !_isVerticalDragging &&
          !_isPinching &&
          !_showSeekFeedback) {
        final c = _controller;
        if (c != null && c.value.isInitialized && c.value.isPlaying) {
          _preFastForwardSpeed = _playbackSpeed;
          _isFastForwarding = true;
          _safeSetPlaybackSpeed(c, 2.0);
          HapticFeedback.lightImpact();
          _singleTapDebounce?.cancel();
          _singleTapDebounce = null;
          setState(() {
            _showFastForwardHud = true;
          });
        }
      }
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_isScreenLocked) return;
    if ((event.localPosition - _pointerDownPos).distance > 12 || _activePointerIds.length > 1) {
      _longPressTimer?.cancel();
      _longPressTimer = null;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _activePointerIds.remove(event.pointer);
    _isPointerDown = _activePointerIds.isNotEmpty;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    if (_isFastForwarding) {
      _isFastForwarding = false;
      _safeSetPlaybackSpeed(_controller, _preFastForwardSpeed);
      if (mounted) {
        setState(() {
          _showFastForwardHud = false;
        });
      }
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _activePointerIds.remove(event.pointer);
    _isPointerDown = _activePointerIds.isNotEmpty;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    if (_isFastForwarding) {
      _isFastForwarding = false;
      _safeSetPlaybackSpeed(_controller, _preFastForwardSpeed);
      if (mounted) {
        setState(() {
          _showFastForwardHud = false;
        });
      }
    }
  }

  void _handleScreenTapDown(TapDownDetails details, double screenWidth) {
    if (_isScreenLocked) {
      _showUnlockPrompt();
      return;
    }
    if (_isFastForwarding || _isPinching || _activePointerIds.length > 1 || screenWidth <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final pos = details.localPosition;
    final isDoubleTap = (now - _lastTapTime < 380) && ((pos - _lastTapPosition).distance < 120);

    if (isDoubleTap) {
      _singleTapDebounce?.cancel();
      _singleTapDebounce = null;
      _longPressTimer?.cancel();
      _longPressTimer = null;
      _lastTapTime = 0;

      final isLeft = pos.dx < screenWidth * 0.45;
      final isRight = pos.dx > screenWidth * 0.55;

      if (isLeft) {
        _triggerDoubleTapSeek(forward: false);
      } else if (isRight) {
        _triggerDoubleTapSeek(forward: true);
      } else {
        _toggleOsd();
      }
    } else {
      _lastTapTime = now;
      _lastTapPosition = pos;
      _singleTapDebounce?.cancel();
      _singleTapDebounce = Timer(const Duration(milliseconds: 260), () {
        if (mounted && !_isPointerDown && !_isFastForwarding && !_isVerticalDragging) {
          _toggleOsd();
        }
      });
    }
  }

  void _triggerDoubleTapSeek({required bool forward}) {
    if (!mounted || _isExiting || _isScreenLocked) return;
    _longPressTimer?.cancel();
    _longPressTimer = null;

    if (_showSeekFeedback && _isSeekingForward == forward) {
      _accumulatedSeekSeconds += 10;
    } else {
      _accumulatedSeekSeconds = 10;
      _isSeekingForward = forward;
    }

    _seekRelative(forward ? 10 : -10);

    setState(() {
      _showSeekFeedback = true;
    });

    _seekFeedbackTimer?.cancel();
    _seekFeedbackTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() {
          _showSeekFeedback = false;
          _isSeekingForward = false;
          _accumulatedSeekSeconds = 0;
        });
      }
    });
  }

  void _onPlayerScaleStart(ScaleStartDetails details, Size viewportSize) {
    if (_isScreenLocked) return;
    _longPressTimer?.cancel();
    _longPressTimer = null;

    if (details.pointerCount >= 2) {
      _beginPinchZoom(viewportSize);
      return;
    }

    _isPinching = false;
    final pos = details.localFocalPoint;
    _dragStartY = pos.dy;
    _isVerticalDragging = false;
    _dragTarget = _VerticalDragTarget.none;

    final mq = MediaQuery.of(context);
    final systemInsets = EdgeInsets.fromLTRB(
      math.max(mq.padding.left, mq.viewPadding.left),
      math.max(mq.padding.top, mq.viewPadding.top),
      math.max(mq.padding.right, mq.viewPadding.right),
      math.max(mq.padding.bottom, mq.viewPadding.bottom),
    );
    if (!NativePlayerScreen.isInVerticalAdjustmentZone(
      pos,
      viewportSize,
      systemInsets: systemInsets,
    )) {
      return;
    }

    if (pos.dx < viewportSize.width * 0.45) {
      _dragTarget = _VerticalDragTarget.brightness;
      _dragStartValue = _currentBrightness;
    } else if (pos.dx > viewportSize.width * 0.55) {
      _dragTarget = _VerticalDragTarget.volume;
      _dragStartValue = _currentVolume;
    }
  }

  void _beginPinchZoom(Size viewportSize) {
    _lastViewportSize = viewportSize;
    _isPinching = true;
    _isVerticalDragging = false;
    _showBrightnessHud = false;
    _showVolumeHud = false;
    _singleTapDebounce?.cancel();
    _singleTapDebounce = null;
    _zoomHudTimer?.cancel();
    if (_scaleMode == VideoScaleMode.fill) {
      _pinchBaseZoom = _estimateCoverZoomRatio(viewportSize);
      _pinchConvertedFromFill = true;
    } else {
      _pinchBaseZoom = _zoomScale;
      _pinchConvertedFromFill = false;
    }
  }

  void _onPlayerScaleUpdate(ScaleUpdateDetails details, Size viewportSize) {
    if (_isScreenLocked) return;
    _lastViewportSize = viewportSize;

    if (details.pointerCount >= 2 || _isPinching) {
      if (!_isPinching) {
        _beginPinchZoom(viewportSize);
      }
      _singleTapDebounce?.cancel();
      _singleTapDebounce = null;
      _zoomHudTimer?.cancel();

      final coverRatio = _estimateCoverZoomRatio(viewportSize);
      final nextScale = (_pinchBaseZoom * details.scale).clamp(0.92, coverRatio * 1.08);
      setState(() {
        if (_pinchConvertedFromFill && _scaleMode == VideoScaleMode.fill && (details.scale - 1.0).abs() > 0.02) {
          _scaleMode = VideoScaleMode.fit;
        }
        _zoomScale = nextScale;
        _lastPinchSnappedFill = nextScale >= coverRatio * 0.96;
        _showZoomHud = true;
      });
      return;
    }

    if (_dragTarget == _VerticalDragTarget.none) {
      return;
    }

    final deltaY = _dragStartY - details.localFocalPoint.dy;
    if (!_isVerticalDragging && deltaY.abs() < 10) {
      return;
    }

    _isVerticalDragging = true;
    _singleTapDebounce?.cancel();
    _singleTapDebounce = null;

    final change = deltaY / (viewportSize.height > 0 ? viewportSize.height * 0.65 : 400);
    final newValue = (_dragStartValue + change).clamp(0.0, 1.0);

    if (_dragTarget == _VerticalDragTarget.brightness) {
      _currentBrightness = newValue;
      _playbackBridge.setScreenBrightness(newValue).then((appliedSystem) async {
        if (!appliedSystem && !_promptedWriteSettings && mounted) {
          final canWrite = await _playbackBridge.canWriteSystemSettings();
          if (!canWrite && !_promptedWriteSettings && mounted) {
            _promptedWriteSettings = true;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('授權修改系統設定即可同步調整裝置系統亮度'),
                duration: const Duration(seconds: 4),
                action: SnackBarAction(
                  label: '前往授權',
                  textColor: _playerAccentOnDark,
                  onPressed: () => _playbackBridge.requestWriteSystemSettings(),
                ),
              ),
            );
          }
        }
      });
      _showBrightnessHud = true;
      _showVolumeHud = false;
    } else {
      _currentVolume = newValue;
      _playbackBridge.setSystemVolume(newValue).then((appliedSystem) {
        if (!appliedSystem && mounted) {
          _controller?.setVolume(newValue);
        } else if (appliedSystem && mounted) {
          _controller?.setVolume(1.0);
        }
      });
      _showVolumeHud = true;
      _showBrightnessHud = false;
    }

    _resetHudFadeTimer();
    setState(() {});
  }

  void _onPlayerScaleEnd(ScaleEndDetails details) {
    if (_isPinching) {
      _isPinching = false;
      final wasFromFill = _pinchConvertedFromFill;
      _pinchConvertedFromFill = false;
      final coverRatio = _estimateCoverZoomRatio(
        _lastViewportSize.isEmpty ? MediaQuery.of(context).size : _lastViewportSize,
      );
      final shouldFill = wasFromFill
          ? _zoomScale >= coverRatio * 0.92
          : _zoomScale > 1.08;
      if (shouldFill) {
        _scaleMode = VideoScaleMode.fill;
        _zoomScale = 1.0;
        _lastPinchSnappedFill = true;
      } else {
        _scaleMode = VideoScaleMode.fit;
        _zoomScale = 1.0;
        _lastPinchSnappedFill = false;
      }
      _resetZoomHudTimer();
      setState(() {});
    }
    if (_isVerticalDragging) {
      _resetHudFadeTimer();
    }
    _isVerticalDragging = false;
    _dragTarget = _VerticalDragTarget.none;
  }

  void _resetZoomHudTimer() {
    _zoomHudTimer?.cancel();
    _zoomHudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(() {
          _showZoomHud = false;
        });
      }
    });
  }

  void _resetHudFadeTimer() {
    _hudFadeTimer?.cancel();
    _hudFadeTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) {
        setState(() {
          _showBrightnessHud = false;
          _showVolumeHud = false;
        });
      }
    });
  }

  Widget _buildVerticalHud({
    required bool isLeft,
    required double value,
    required IconData icon,
    required String label,
  }) {
    return IgnorePointer(
      child: AnimatedOpacity(
        key: ValueKey(isLeft ? 'player_brightness_hud' : 'player_volume_hud'),
        duration: const Duration(milliseconds: 200),
        opacity: (isLeft ? _showBrightnessHud : _showVolumeHud) ? 1.0 : 0.0,
        child: Container(
          width: 52,
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Colors.white24, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 16,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 24),
              const SizedBox(height: 12),
              Container(
                width: 6,
                height: 100,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(3),
                ),
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: 6,
                  height: 100 * value,
                  decoration: BoxDecoration(
                    color: isLeft ? const Color(0xFFFFCC00) : _playerAccentOnDark,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${(value * 100).toInt()}%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildZoomHud() {
    final bool isFilled = _lastPinchSnappedFill || (_scaleMode == VideoScaleMode.fill && _zoomScale <= 1.02);
    final bool isDefault = !isFilled && _zoomScale <= 1.02;
    final String label = isFilled
        ? '畫面縮放 · 已填滿螢幕'
        : (isDefault ? '原始比例 1.0x' : '畫面縮放 ${_zoomScale.toStringAsFixed(1)}x');

    return IgnorePointer(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: _showZoomHud ? 1.0 : 0.0,
        child: Container(
          key: const ValueKey('player_zoom_hud'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white24, width: 1.0),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 14,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isDefault ? Icons.fit_screen : Icons.zoom_in,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFastForwardHud() {
    return IgnorePointer(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: _showFastForwardHud ? 1.0 : 0.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white24, width: 1.0),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 14,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.bolt, color: Color(0xFFFFCC00), size: 20),
              SizedBox(width: 6),
              Text(
                '2X 快進中',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  letterSpacing: 0.5,
                ),
              ),
              SizedBox(width: 6),
              Icon(Icons.fast_forward, color: Colors.white70, size: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAutoPlayHud() {
    final nextTarget = _nextPlayTargetLabel;
    final progress = (5 - _autoPlayCountdown) / 5.0;

    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF141414).withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.7),
            blurRadius: 18,
            spreadRadius: 2,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Circular Countdown Timer
          SizedBox(
            width: 36,
            height: 36,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: progress.clamp(0.0, 1.0),
                  strokeWidth: 3.2,
                  backgroundColor: Colors.white24,
                  valueColor: AlwaysStoppedAnimation<Color>(_playerAccentOnDark),
                ),
                Text(
                  '$_autoPlayCountdown',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Target info
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bolt, color: _playerAccentOnDark, size: 14),
                    const SizedBox(width: 4),
                    Text(
                      '即將自動播放',
                      style: TextStyle(
                        color: _playerAccentOnDark,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  nextTarget,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // Action Buttons
          TvFocusableButton(
            focusScale: 1.05,
            borderRadius: BorderRadius.circular(8),
            onPressed: _proceedAutoPlayNext,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _playerAccent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.play_arrow, color: _playerOnAccent, size: 16),
                  const SizedBox(width: 2),
                  Text('播放', style: TextStyle(color: _playerOnAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          TvFocusableIconButton(
            tooltip: '取消自動播放',
            size: 32,
            icon: const Icon(Icons.close, color: Colors.white70, size: 20),
            onPressed: () => _cancelAutoPlayCountdown(permanentForThisPart: true),
          ),
        ],
      ),
    );
  }

  void _triggerDownloadCurrentPart() {
    final parts = _currentEpisode.parts;
    if (parts.isEmpty || _currentPartIndex >= parts.length) return;
    final part = parts[_currentPartIndex];
    final messenger = ScaffoldMessenger.of(context);

    if (_downloadManager.isDownloaded(_currentEpisode.id, part.label,
        showId: _currentEpisode.showId, title: _currentEpisode.title)) {
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('已下載至本機：${_currentEpisode.title} - ${part.label}'),
          duration: const Duration(seconds: 5),
          persist: false,
          action: SnackBarAction(
            label: '前往下載庫',
            textColor: _playerAccentOnDark,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DownloadsScreen()),
              );
            },
          ),
        ),
      );
      return;
    }

    if (_downloadManager.isDownloading(_currentEpisode.id, part.label,
        showId: _currentEpisode.showId, title: _currentEpisode.title)) {
      final item = _downloadManager.getItem(_currentEpisode.id, part.label,
          showId: _currentEpisode.showId, title: _currentEpisode.title);
      final pct = item?.progressPercentage ?? '';
      final dlStr = _downloadManager.formatBytes(item?.downloadedBytes ?? 0);
      final totStr = item != null && item.totalBytes > 0 ? _downloadManager.formatBytes(item.totalBytes) : '';
      final sizeLabel = totStr.isNotEmpty ? '$dlStr / $totStr' : dlStr;
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('正在下載中 ($pct $sizeLabel)：${part.label}'),
          duration: const Duration(seconds: 5),
          persist: false,
          action: SnackBarAction(
            label: '查看進度',
            textColor: _playerAccentOnDark,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DownloadsScreen()),
              );
            },
          ),
        ),
      );
      return;
    }

    if (_downloadManager.isQueued(_currentEpisode.id, part.label,
        showId: _currentEpisode.showId, title: _currentEpisode.title)) {
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('已在下載佇列等待中：${part.label}'),
          duration: const Duration(seconds: 5),
          persist: false,
          action: SnackBarAction(
            label: '查看進度',
            textColor: _playerAccentOnDark,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DownloadsScreen()),
              );
            },
          ),
        ),
      );
      return;
    }

    final targetEpisode = _currentEpisode;
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '開始下載 ${targetEpisode.title} - ${part.label}',
          style: TextStyle(color: AppColors.onAccent),
        ),
        backgroundColor: AppColors.accent,
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(
          label: '查看進度',
          textColor: AppColors.onAccent,
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const DownloadsScreen()),
            );
          },
        ),
      ),
    );
    _downloadManager.startDownload(targetEpisode, part).then((ok) {
      if (!ok && mounted) {
        final failedItem = _downloadManager.getItem(
          targetEpisode.id,
          part.label,
          showId: targetEpisode.showId,
          title: targetEpisode.title,
        );
        if (failedItem?.status == DownloadStatus.failed) {
          messenger.removeCurrentSnackBar();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                '下載失敗 (${part.label})：${failedItem?.error ?? "請稍後重試"}',
                style: TextStyle(color: AppColors.textPrimary),
              ),
              backgroundColor: AppColors.warningSurface,
              duration: const Duration(seconds: 5),
              persist: false,
              action: SnackBarAction(
                label: '重試',
                textColor: AppColors.warning,
                onPressed: _triggerDownloadCurrentPart,
              ),
            ),
          );
        } else if (failedItem?.status == DownloadStatus.paused &&
            (failedItem?.waitingForNetwork ?? false)) {
          messenger.removeCurrentSnackBar();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                '網路連線中斷，連線恢復後將自動續傳：${part.label}',
                style: TextStyle(color: AppColors.textPrimary),
              ),
              backgroundColor: AppColors.warningSurface,
            ),
          );
        }
      }
    });
  }

  void _exitPlayerFromRemote() {
    _handleExitPlayer();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  KeyEventResult _handlePlayerKeyEvent(
    FocusNode node,
    KeyEvent event,
    VideoPlayerController? controller,
  ) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _togglePlayPause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlay) {
      controller?.play();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPause) {
      controller?.pause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaRewind) {
      _seekRelative(-10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      _seekRelative(10);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.gameButtonB) {
      if (DeviceProfile().isTvDevice &&
          _showOsd &&
          _errorMessage == null &&
          !_isScreenLocked) {
        _dismissOsd();
        return KeyEventResult.handled;
      }
      _exitPlayerFromRemote();
      return KeyEventResult.handled;
    }

    if (_showOsd) {
      _resetOsdTimer();
    }

    if (_isScreenLocked) {
      if (!_showUnlockHint) {
        _showUnlockPrompt();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final isArrow = key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown;
    final isSelect = key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.space;

    if (!isArrow && !isSelect) {
      return KeyEventResult.ignored;
    }

    // When focus is already on a child button/slider/HUD, let Flutter handle
    // focus traversal and activation directly.
    if (!_playerSurfaceFocusNode.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }

    // In TV mode while OSD or Error overlay is open, route D-pad into OSD controls
    // instead of swallowing arrows for blind seeks.
    if (DeviceProfile().isTvDevice && (_showOsd || _errorMessage != null)) {
      if (isArrow) {
        _focusOsdEntryIfTv();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // OSD is hidden (or non-TV root surface shortcut compatibility)
    if (key == LogicalKeyboardKey.arrowLeft) {
      _seekRelative(-10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _seekRelative(10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      _toggleOsd();
      return KeyEventResult.handled;
    }
    if (isSelect) {
      _togglePlayPause();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final isLandscape = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    _lastBuildIsLandscape = isLandscape;
    _syncSystemUiMode(isLandscape: isLandscape);
    final parts = _currentEpisode.parts;
    final currentPart = parts.isNotEmpty && _currentPartIndex < parts.length
        ? parts[_currentPartIndex]
        : null;

    final controller = _controller;
    final isInitialized = controller != null && controller.value.isInitialized;
    final isPlaying = isInitialized && controller.value.isPlaying;
    final position = isInitialized ? controller.value.position : Duration.zero;
    final duration = isInitialized ? controller.value.duration : Duration.zero;
    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    final isCurPartDownloaded = currentPart != null &&
        _downloadManager.isDownloaded(_currentEpisode.id, currentPart.label,
            showId: _currentEpisode.showId, title: _currentEpisode.title);
    final isLocalPlayback = (widget.localFile != null && _currentPartIndex == widget.initialPartIndex) || isCurPartDownloaded;
    final cachedPercent = isLocalPlayback
        ? 100
        : (isInitialized
            ? _computeBufferedPercent(controller.value.buffered, duration)
            : 0);
    final isCurPartDownloading = currentPart != null &&
        _downloadManager.isDownloading(_currentEpisode.id, currentPart.label,
            showId: _currentEpisode.showId, title: _currentEpisode.title);
    final isCurPartQueued = currentPart != null &&
        !isCurPartDownloaded &&
        !isCurPartDownloading &&
        _downloadManager.isQueued(_currentEpisode.id, currentPart.label,
            showId: _currentEpisode.showId, title: _currentEpisode.title);
    final isCurPartWaitingNet = currentPart != null &&
        !isCurPartDownloaded &&
        !isCurPartDownloading &&
        !isCurPartQueued &&
        _downloadManager.isWaitingForNetwork(_currentEpisode.id, currentPart.label,
            showId: _currentEpisode.showId, title: _currentEpisode.title);
    final isCurPartPaused = currentPart != null &&
        !isCurPartDownloaded &&
        !isCurPartDownloading &&
        !isCurPartQueued &&
        !isCurPartWaitingNet &&
        _downloadManager.isPaused(_currentEpisode.id, currentPart.label,
            showId: _currentEpisode.showId, title: _currentEpisode.title);
    final isCurPartHardFailed = currentPart != null &&
        !isCurPartDownloaded &&
        !isCurPartDownloading &&
        !isCurPartQueued &&
        !isCurPartWaitingNet &&
        !isCurPartPaused &&
        _downloadManager.isHardFailed(_currentEpisode.id, currentPart.label,
            showId: _currentEpisode.showId, title: _currentEpisode.title);
    final downloadItem = currentPart != null
        ? _downloadManager.getItem(_currentEpisode.id, currentPart.label,
            showId: _currentEpisode.showId, title: _currentEpisode.title)
        : null;

    if (_pipManager.isInPipMode.value) {
      return PopScope(
        canPop: true,
        onPopInvokedWithResult: (didPop, result) {
          _handleExitPlayer();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: isInitialized
                ? AspectRatio(
                    aspectRatio: controller.value.aspectRatio > 0 ? controller.value.aspectRatio : 16 / 9,
                    child: VideoPlayer(controller),
                  )
                : const SizedBox(),
          ),
        ),
      );
    }

    final tvOverscan = DeviceProfile.tvOverscanPadding(context);
    final shouldInterceptBackForOsd =
        DeviceProfile().isTvDevice && _showOsd && _errorMessage == null && !_isScreenLocked;

    return PopScope(
      canPop: !shouldInterceptBackForOsd,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && shouldInterceptBackForOsd) {
          _dismissOsd();
          return;
        }
        _handleExitPlayer();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _playerSurfaceFocusNode,
          autofocus: true,
          onKeyEvent: (node, event) => _handlePlayerKeyEvent(node, event, controller),
          child: Listener(
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => _handleScreenTapDown(details, MediaQuery.of(context).size.width),
              onScaleStart: _isScreenLocked
                  ? null
                  : (details) => _onPlayerScaleStart(details, MediaQuery.of(context).size),
              onScaleUpdate: _isScreenLocked
                  ? null
                  : (details) => _onPlayerScaleUpdate(details, MediaQuery.of(context).size),
              onScaleEnd: _isScreenLocked ? null : _onPlayerScaleEnd,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Video Surface View (Backed by native Android Media3 ExoPlayer)
                  Positioned.fill(
                    child: !isInitialized
                        ? Center(
                            child: _isLoading
                                ? Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      CircularProgressIndicator(color: _playerAccentOnDark),
                                      const SizedBox(height: 16),
                                      const Text(
                                        '正在連線即時串流... (Connecting live stream)',
                                        key: ValueKey('player_precache_status'),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: Colors.white70, fontSize: 13),
                                      ),
                                    ],
                                  )
                                : Container(color: Colors.black),
                          )
                        : _buildScaledVideoPlayer(controller),
                  ),

                // Error Overlay with Self-Healing Action
                if (_errorMessage != null)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 24),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.redAccent, width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.red.withValues(alpha: 0.2),
                            blurRadius: 20,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline, color: Colors.redAccent, size: 44),
                          const SizedBox(height: 14),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
                          ),
                          const SizedBox(height: 18),
                          TvFocusableButton(
                            focusNode: _errorRetryFocusNode,
                            autofocus: DeviceProfile().isTvDevice,
                            focusScale: 1.05,
                            borderRadius: BorderRadius.circular(8),
                            onPressed: _externalEmbed != null
                                ? _openExternalEmbed
                                : () => _initPlayerForPart(_currentPartIndex, forceLiveResolve: true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: _playerAccent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _externalEmbed != null ? Icons.open_in_new : Icons.refresh,
                                    color: _playerOnAccent,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      _externalEmbed != null ? '在 ${_externalEmbed!.providerName} 觀看' : '重新解析並重試 (Retry)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: _playerOnAccent, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Animated Double-Tap Seek Feedback Overlay
                if (_showSeekFeedback)
                  Positioned(
                    key: const ValueKey('seek_feedback_overlay'),
                    top: 0,
                    bottom: 0,
                    left: _isSeekingForward ? null : 0,
                    right: _isSeekingForward ? 0 : null,
                    width: MediaQuery.of(context).size.width * 0.42,
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: _isSeekingForward ? const Alignment(0.8, 0.0) : const Alignment(-0.8, 0.0),
                            radius: 1.2,
                            colors: [
                              Colors.white.withValues(alpha: 0.22),
                              Colors.white.withValues(alpha: 0.05),
                              Colors.transparent,
                            ],
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _isSeekingForward ? Icons.fast_forward : Icons.fast_rewind,
                              color: Colors.white,
                              size: 42,
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white24, width: 0.8),
                              ),
                              child: Text(
                                '${_isSeekingForward ? "+" : "-"}$_accumulatedSeekSeconds 秒',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Vertical Brightness Capsule HUD (Left)
                Positioned(
                  left: 32,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _buildVerticalHud(
                      isLeft: true,
                      value: _currentBrightness,
                      icon: _currentBrightness > 0.6
                          ? Icons.brightness_high
                          : (_currentBrightness > 0.25 ? Icons.brightness_medium : Icons.brightness_low),
                      label: '亮度',
                    ),
                  ),
                ),

                // Vertical Volume Capsule HUD (Right)
                Positioned(
                  right: 32,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _buildVerticalHud(
                      isLeft: false,
                      value: _currentVolume,
                      icon: _currentVolume == 0
                          ? Icons.volume_off
                          : (_currentVolume > 0.5 ? Icons.volume_up : Icons.volume_down),
                      label: '音量',
                    ),
                  ),
                ),

                // Top Fast-Forward 2X Capsule HUD
                if (_showFastForwardHud)
                  Positioned(
                    top: 28,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: _buildFastForwardHud(),
                    ),
                  ),

                // Top Pinch-to-Zoom Capsule HUD
                if (_showZoomHud && !_showFastForwardHud)
                  Positioned(
                    top: 28,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: _buildZoomHud(),
                    ),
                  ),

                // Animated OSD Controls
                ExcludeFocus(
                  excluding: !_showOsd || _isScreenLocked,
                  child: AnimatedOpacity(
                    key: const ValueKey('osd_controls_overlay'),
                    opacity: (_showOsd && !_isScreenLocked) ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 250),
                    child: IgnorePointer(
                      ignoring: !_showOsd || _isScreenLocked,
                      child: Stack(
                        children: [
                          // Left-side Floating Lock Button
                          _buildSideLockPositioned(
                            context: context,
                            tvOverscan: tvOverscan,
                            child: TvFocusableIconButton(
                              key: const ValueKey('player_osd_side_lock_button'),
                              tooltip: '鎖定螢幕 (防誤觸)',
                                size: 44,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(alpha: 0.65),
                                  border: Border.all(color: Colors.white24, width: 1),
                                ),
                                icon: const Icon(Icons.lock_open_rounded, color: Colors.white, size: 22),
                                onPressed: _lockScreen,
                            ),
                          ),
                          // Center Play / Pause Button
                          if (!_isLoading && _errorMessage == null)
                            Center(
                              child: TvFocusableIconButton(
                                key: const ValueKey('center_play_pause_button'),
                                focusNode: _centerPlayPauseFocusNode,
                                tooltip: isPlaying ? '暫停' : '播放',
                                size: 80,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(alpha: 0.55),
                                  border: Border.all(color: Colors.white24, width: 1),
                                ),
                                icon: Icon(
                                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 52,
                                ),
                                onPressed: _togglePlayPause,
                              ),
                            ),
                          // Top Gradient Header
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: Builder(
                              builder: (context) {
                                final isLandscape =
                                    MediaQuery.sizeOf(context).width >
                                        MediaQuery.sizeOf(context).height;
                                return Container(
                                  key: const ValueKey('player_top_osd_header'),
                                  padding: EdgeInsets.fromLTRB(
                                    12 + tvOverscan.left,
                                    (isLandscape ? 4.0 : 12.0) + tvOverscan.top,
                                    12 + tvOverscan.right,
                                    isLandscape ? 8.0 : 12.0,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [Colors.black.withValues(alpha: 0.85), Colors.transparent],
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                    ),
                                  ),
                                  child: SafeArea(
                                    top: true,
                                    bottom: false,
                                    child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final isPortraitOrNarrow = constraints.maxWidth < 600;
                                    final backBtn = TvFocusableIconButton(
                                      focusNode: _osdBackFocusNode,
                                      tooltip: '返回',
                                      size: 40,
                                      icon: const Icon(Icons.arrow_back, color: Colors.white, size: 24),
                                      onPressed: _exitPlayerFromRemote,
                                    );
                                    final titleWidget = Text(
                                      _currentEpisode.title,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    );

                                    final secondaryActions = <Widget>[
                                      if (isLandscape)
                                        Padding(
                                          key: const ValueKey('player_osd_clock'),
                                          padding: const EdgeInsets.only(right: 6),
                                          child: Text(
                                            _clockText,
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ),

                                      // Download Button in OSD
                                      TvFocusableIconButton(
                                        tooltip: isCurPartDownloaded
                                            ? '已下載'
                                            : (isCurPartDownloading
                                                ? '下載中'
                                                : (isCurPartQueued
                                                    ? '排隊下載中'
                                                    : (isCurPartWaitingNet
                                                        ? '等待網路恢復自動續傳'
                                                        : (isCurPartPaused
                                                            ? '已暫停下載 (點擊繼續)'
                                                            : (isCurPartHardFailed
                                                                ? '下載失敗 (點擊重試)'
                                                                : '下載此分段'))))),
                                        size: 40,
                                        icon: isCurPartDownloading
                                            ? SizedBox(
                                                width: 22,
                                                height: 22,
                                                child: CircularProgressIndicator(
                                                  value: (downloadItem != null && downloadItem.progress > 0)
                                                      ? downloadItem.progress
                                                      : null,
                                                  strokeWidth: 2.5,
                                                  color: _playerAccentOnDark,
                                                ),
                                              )
                                            : Icon(
                                                isCurPartDownloaded
                                                    ? Icons.download_done
                                                    : (isCurPartQueued
                                                        ? Icons.schedule_rounded
                                                        : (isCurPartWaitingNet
                                                            ? Icons.wifi_off_rounded
                                                            : (isCurPartPaused
                                                                ? Icons.pause_circle_outline_rounded
                                                                : (isCurPartHardFailed
                                                                    ? Icons.error_outline_rounded
                                                                    : Icons.download)))),
                                                color: isCurPartDownloaded
                                                    ? const Color(0xFF46D369)
                                                    : ((isCurPartQueued ||
                                                            isCurPartWaitingNet ||
                                                            isCurPartPaused ||
                                                            isCurPartHardFailed)
                                                        ? AppColors.warning
                                                        : Colors.white),
                                                size: 22,
                                              ),
                                        onPressed: _triggerDownloadCurrentPart,
                                      ),

                                      // Share Link Button in OSD
                                      TvFocusableIconButton(
                                        tooltip: '分享連結',
                                        size: 40,
                                        icon: const Icon(Icons.share_rounded, color: Colors.white, size: 22),
                                        onPressed: () {
                                          if (_isExiting || !_isRouteCurrent) return;
                                          final partLabel = (_currentPartIndex >= 0 &&
                                                  _currentPartIndex < _currentEpisode.parts.length)
                                              ? _currentEpisode.parts[_currentPartIndex].label
                                              : '';
                                          final localFile = partLabel.isNotEmpty
                                              ? _downloadManager.getLocalFile(
                                                  _currentEpisode.id,
                                                  partLabel,
                                                  showId: _currentEpisode.showId,
                                                  title: _currentEpisode.title,
                                                )
                                              : null;
                                          showShareDialog(
                                            context,
                                            _currentEpisode,
                                            partIndex: _currentPartIndex,
                                            localFilePath: localFile?.path,
                                          );
                                        },
                                      ),

                                      // Send to TV / YouTube-style Cast Button in OSD
                                      ListenableBuilder(
                                        listenable: TvCastSessionManager.instance,
                                        builder: (context, _) {
                                          final castSession = TvCastSessionManager.instance;
                                          final isConnected = castSession.isConnected;
                                          final rawPayload = TvCastPayload.fromCatalogEpisode(
                                            _currentEpisode,
                                            partIndex: _currentPartIndex,
                                          );
                                          final payload = TvCastPayload(
                                            source: rawPayload.source,
                                            id: rawPayload.id,
                                            title: rawPayload.title,
                                            detailUrl: rawPayload.detailUrl,
                                            posterUrl: rawPayload.posterUrl,
                                            showId: rawPayload.showId,
                                            partIndex: rawPayload.partIndex,
                                            groupIndex: rawPayload.groupIndex,
                                            url: rawPayload.url,
                                            resolvedMediaUrl: _resolvedStreamUrl ?? _controller?.dataSource ?? '',
                                          );
                                          return TvFocusableIconButton(
                                            tooltip: isConnected
                                                ? '已連線至 ${castSession.connectedLabel} (點擊投放或切換)'
                                                : '投放到電視',
                                            size: 40,
                                            icon: Icon(
                                              isConnected
                                                  ? Icons.cast_connected_rounded
                                                  : Icons.cast_rounded,
                                              color: isConnected
                                                  ? AppColors.accentForeground
                                                  : Colors.white,
                                              size: 22,
                                            ),
                                            onPressed: () {
                                              if (_isExiting || !_isRouteCurrent) return;
                                              final lastCast = castSession.lastCastPayload;
                                              final alreadyCastSameItem = isConnected &&
                                                  lastCast != null &&
                                                  lastCast.id == payload.id &&
                                                  lastCast.partIndex == payload.partIndex;
                                              if (isConnected && !alreadyCastSameItem) {
                                                castOrShowSendToTvSheet(context, payload);
                                              } else {
                                                showCastDeviceSheet(
                                                  context,
                                                  currentPayload: payload,
                                                );
                                              }
                                            },
                                          );
                                        },
                                      ),

                                      // PiP (Picture-in-Picture) Button in OSD.
                                      // Native PiP is Android-only; iOS has no
                                      // handler, so the button would do nothing.
                                      if (defaultTargetPlatform == TargetPlatform.android)
                                      TvFocusableIconButton(
                                        tooltip: '子母畫面 (Picture-in-Picture)',
                                        size: 40,
                                        icon: const Icon(Icons.picture_in_picture_alt, color: Colors.white, size: 22),
                                        onPressed: () {
                                          if (_isExiting || !_isRouteCurrent) return;
                                          _pipManager.enterPip(
                                            isPlaying: _controller?.value.isPlaying ?? false,
                                          );
                                        },
                                      ),

                                      // Aspect Ratio Scale Mode Button in OSD
                                      TvFocusableIconButton(
                                        tooltip: _scaleModeTooltip,
                                        size: 40,
                                        icon: Icon(_scaleModeIcon, color: Colors.white, size: 22),
                                        onPressed: _cycleScaleMode,
                                      ),

                                      const SizedBox(width: 4),

                                      // Speed Slider Button
                                      TvFocusableButton(
                                        key: const Key('player_speed_chip_btn'),
                                        focusScale: 1.06,
                                        borderRadius: BorderRadius.circular(14),
                                        onPressed: _showPlaybackSpeedSlider,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: _playbackSpeed != 1.0
                                                ? _playerAccent.withValues(alpha: 0.35)
                                                : Colors.white.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(14),
                                            border: Border.all(
                                              color: _playbackSpeed != 1.0 ? _playerAccentOnDark : Colors.white24,
                                            ),
                                          ),
                                          child: Text(
                                            '${_playbackSpeed}x',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),

                                      const SizedBox(width: 4),

                                      // Sleep Timer Button in OSD
                                      Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          TvFocusableIconButton(
                                            tooltip: _sleepTimerManager.isActive
                                                ? '睡眠定時器 (剩餘 ${_sleepTimerManager.badgeText})'
                                                : '睡眠定時器 (Sleep Timer)',
                                            size: 40,
                                            icon: Icon(
                                              _sleepTimerManager.isActive ? Icons.alarm_on : Icons.timer_outlined,
                                              color: _sleepTimerManager.isActive ? _playerAccentOnDark : Colors.white,
                                              size: 22,
                                            ),
                                            onPressed: () => showSleepTimerSheet(context, onTimerChanged: () => setState(() {})),
                                          ),
                                          if (_sleepTimerManager.isActive)
                                            Positioned(
                                              right: 4,
                                              top: 6,
                                              child: IgnorePointer(
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: _playerAccent,
                                                    borderRadius: BorderRadius.circular(8),
                                                  ),
                                                  child: Text(
                                                    _sleepTimerManager.badgeText,
                                                    style: TextStyle(
                                                      color: _playerOnAccent,
                                                      fontSize: 9,
                                                      fontWeight: FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),

                                      // Recommendations Button in OSD (when available)
                                      if (_effectiveRecommendations.isNotEmpty)
                                        TvFocusableIconButton(
                                          key: const ValueKey('player_recommendations_btn'),
                                          tooltip: '${widget.recommendationsTitle} (${_effectiveRecommendations.length})',
                                          size: 40,
                                          icon: const Icon(Icons.auto_awesome_outlined, color: Colors.white, size: 22),
                                          onPressed: _showRecommendationsSheet,
                                        ),

                                      // Playback Settings Button in OSD
                                      TvFocusableIconButton(
                                        tooltip: '播放偏好設定 (背景播放 / 防止休眠)',
                                        size: 40,
                                        icon: const Icon(Icons.tune, color: Colors.white, size: 22),
                                        onPressed: _showPlaybackSettingsSheet,
                                      ),

                                      // Favorite Button in OSD (Watch Later)
                                      ListenableBuilder(
                                        listenable: _favoritesManager,
                                        builder: (context, _) {
                                          final isFav = _favoritesManager.isFavorite(_currentEpisode.id);
                                          return TvFocusableIconButton(
                                            tooltip: isFav ? '已收藏 (點擊取消)' : '加入收藏',
                                            size: 40,
                                            icon: Icon(
                                              isFav ? Icons.favorite : Icons.favorite_border,
                                              color: isFav ? _playerAccentOnDark : Colors.white,
                                              size: 22,
                                            ),
                                            onPressed: () async {
                                              final added = await _favoritesManager.toggleFavorite(_currentEpisode);
                                              HapticFeedback.lightImpact();
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context).removeCurrentSnackBar();
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(
                                                    content: Text(added ? '❤️ 已加入收藏清單' : '已從收藏清單移除'),
                                                    duration: const Duration(milliseconds: 1200),
                                                    behavior: SnackBarBehavior.floating,
                                                  ),
                                                );
                                              }
                                            },
                                          );
                                        },
                                      ),
                                    ];

                                    final lockBtn = TvFocusableIconButton(
                                      tooltip: '鎖定螢幕 (防誤觸)',
                                      size: 40,
                                      icon: const Icon(Icons.lock_open_rounded, color: Colors.white, size: 22),
                                      onPressed: _lockScreen,
                                    );

                                    if (isPortraitOrNarrow) {
                                      return Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              backBtn,
                                              const SizedBox(width: 4),
                                              Expanded(child: titleWidget),
                                              lockBtn,
                                            ],
                                          ),
                                          SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            child: Row(children: secondaryActions),
                                          ),
                                        ],
                                      );
                                    }

                                    return Row(
                                      children: [
                                        backBtn,
                                        const SizedBox(width: 8),
                                        Expanded(child: titleWidget),
                                        ...secondaryActions,
                                        lockBtn,
                                      ],
                                    );
                                  },
                                ),
                              ),
                            );
                              },
                            ),
                          ),

                          // Bottom Gradient Controls
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              padding: EdgeInsets.fromLTRB(
                                20 + tvOverscan.left,
                                16,
                                20 + tvOverscan.right,
                                16 + tvOverscan.bottom,
                              ),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [Colors.transparent, Colors.black.withValues(alpha: 0.92)],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                ),
                              ),
                              child: SafeArea(
                                top: false,
                                bottom: true,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Parts Selector
                                    if (parts.length > 1) ...[
                                      SingleChildScrollView(
                                        controller: _partsScrollController,
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          children: [
                                            const Text(
                                              '分段 (Parts):',
                                              style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
                                            ),
                                            const SizedBox(width: 8),
                                            ...List.generate(parts.length, (idx) {
                                              final p = parts[idx];
                                              final isSelected = idx == _currentPartIndex;
                                              return Padding(
                                                key: isSelected ? _currentPartKey : null,
                                                padding: const EdgeInsets.only(right: 8.0),
                                                child: TvFocusableButton(
                                                  focusNode: isSelected ? _currentPartFocusNode : null,
                                                  focusScale: 1.05,
                                                  borderRadius: BorderRadius.circular(4),
                                                  onPressed: () => _switchPart(idx),
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                                    decoration: BoxDecoration(
                                                      color: isSelected
                                                          ? _playerAccent
                                                          : Colors.white.withValues(alpha: 0.15),
                                                      borderRadius: BorderRadius.circular(4),
                                                      border: Border.all(
                                                        color: isSelected ? _playerAccent : Colors.white24,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      p.label,
                                                      style: TextStyle(
                                                        color: isSelected ? _playerOnAccent : Colors.white,
                                                        fontSize: 12,
                                                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                    ],

                                    // Seek Progress Slider
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        activeTrackColor: _playerAccentOnDark,
                                        inactiveTrackColor: Colors.white24,
                                        thumbColor: _playerAccentOnDark,
                                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                        trackHeight: 3.0,
                                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                      ),
                                      child: Slider(
                                        value: progress,
                                        onChanged: (val) {
                                          if (duration > Duration.zero) {
                                            final targetMs = (val * duration.inMilliseconds).round();
                                            _safeSeekTo(_controller, Duration(milliseconds: targetMs));
                                            _resetOsdTimer();
                                          }
                                        },
                                      ),
                                    ),

                                    // Playback Time & Cached Percentage Row
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            '${_formatDuration(position)} / ${_formatDuration(duration)}',
                                            key: const ValueKey('player_time_display'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Colors.white70, fontSize: 13, fontFamily: 'monospace'),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          key: const ValueKey('player_cached_percent_badge'),
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(color: Colors.white24),
                                          ),
                                          child: Text(
                                            isLocalPlayback || _settingsManager.precacheEnabled
                                                ? '已快取 $cachedPercent%'
                                                : '預先快取：關閉',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Floating Auto-Play Next Part/Episode Countdown HUD
                if (_showAutoPlayHud && !_isScreenLocked)
                  Positioned(
                    bottom: (_showOsd ? 110 : 36) + tvOverscan.bottom,
                    left: 20 + tvOverscan.left,
                    right: 20 + tvOverscan.right,
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: _buildAutoPlayHud(),
                    ),
                  ),

                // Floating Skip Intro Pill (Feature 12)
                if (_canShowSkipIntro && !_showAutoPlayHud)
                  Positioned(
                    bottom: (_showOsd ? 110 : 36) + tvOverscan.bottom,
                    right: 20 + tvOverscan.right,
                    child: TvFocusableButton(
                      focusScale: 1.06,
                      borderRadius: BorderRadius.circular(20),
                      onPressed: _skipIntro,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white30, width: 1),
                          boxShadow: const [
                            BoxShadow(color: Colors.black54, blurRadius: 8, spreadRadius: 1),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              '跳過片頭 (30s)',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.fast_forward, color: _playerAccentOnDark, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Smart Buffering Stall / CDN Fallback HUD (Feature 12)
                if (_showStallFallbackHud && !_isScreenLocked)
                  Positioned(
                    top: 50 + tvOverscan.top,
                    left: 24 + tvOverscan.left,
                    right: 24 + tvOverscan.right,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1E1E).withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.7), width: 1),
                          boxShadow: const [
                            BoxShadow(color: Colors.black54, blurRadius: 12),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.wifi_tethering_error_rounded, color: Colors.orangeAccent, size: 18),
                            const SizedBox(width: 8),
                            const Text(
                              '網路卡頓緩衝中...',
                              style: TextStyle(color: Colors.white, fontSize: 12),
                            ),
                            const SizedBox(width: 10),
                            TvFocusableButton(
                              focusScale: 1.05,
                              borderRadius: BorderRadius.circular(12),
                              onPressed: () {
                                setState(() => _showStallFallbackHud = false);
                                _initPlayerForPart(_currentPartIndex, forceLiveResolve: true);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _playerAccent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '⚡ 換線重試',
                                  style: TextStyle(color: _playerOnAccent, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            TvFocusableIconButton(
                              tooltip: '關閉提示',
                              size: 28,
                              icon: const Icon(Icons.close, size: 16, color: Colors.white60),
                              onPressed: () => setState(() => _showStallFallbackHud = false),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Screen Locked Unlock Hint Overlay (side lock button only; hold 2s to unlock)
                if (_isScreenLocked)
                  ExcludeFocus(
                    excluding: !_showUnlockHint,
                    child: AnimatedOpacity(
                      opacity: _showUnlockHint ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(
                        ignoring: !_showUnlockHint,
                        child: Stack(
                          children: [
                            _buildSideLockPositioned(
                              context: context,
                              tvOverscan: tvOverscan,
                              child: Focus(
                                  focusNode: _unlockFocusNode,
                                  onKeyEvent: (node, event) {
                                    if (!DeviceProfile().isTvDevice || event is! KeyDownEvent) {
                                      return KeyEventResult.ignored;
                                    }
                                    final key = event.logicalKey;
                                    if (key == LogicalKeyboardKey.select ||
                                        key == LogicalKeyboardKey.enter ||
                                        key == LogicalKeyboardKey.numpadEnter ||
                                        key == LogicalKeyboardKey.gameButtonA) {
                                      _unlockScreen();
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: Tooltip(
                                    message: '長按 1 秒解除螢幕鎖定',
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _showUnlockPrompt(),
                                      child: Listener(
                                        behavior: HitTestBehavior.opaque,
                                        onPointerDown: (_) => _startUnlockHold(),
                                        onPointerUp: (_) => _cancelUnlockHold(),
                                        onPointerCancel: (_) => _cancelUnlockHold(),
                                        child: SizedBox(
                                          key: const ValueKey('player_side_lock_button'),
                                          width: 54,
                                          height: 54,
                                          child: Stack(
                                            alignment: Alignment.center,
                                            children: [
                                              Container(
                                                width: 46,
                                                height: 46,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: Colors.black.withValues(alpha: 0.8),
                                                  border: Border.all(
                                                    color: _playerAccentOnDark,
                                                    width: 1.5,
                                                  ),
                                                ),
                                                child: Icon(
                                                  _isHoldingUnlock
                                                      ? Icons.lock_open_rounded
                                                      : Icons.lock_rounded,
                                                  color: _playerAccentOnDark,
                                                  size: 24,
                                                ),
                                              ),
                                              if (_isHoldingUnlock)
                                                SizedBox(
                                                  key: const ValueKey('player_unlock_hold_progress'),
                                                  width: 54,
                                                  height: 54,
                                                  child: CircularProgressIndicator(
                                                    value: _unlockHoldProgress,
                                                    strokeWidth: 3.5,
                                                    backgroundColor: Colors.white24,
                                                    valueColor: AlwaysStoppedAnimation<Color>(
                                                      _playerAccentOnDark,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) {
      return '${d.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }
}
