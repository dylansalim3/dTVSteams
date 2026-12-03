import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridge to native Android WindowManager and Foreground Audio Service.
class PlaybackBridge {
  static const MethodChannel _channel = MethodChannel('com.dtvsteams.dtvsteams/playback');
  static final PlaybackBridge _instance = PlaybackBridge._internal();
  factory PlaybackBridge() => _instance;
  PlaybackBridge._internal() {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  bool _isScreenAwake = false;
  bool _isBackgroundServiceRunning = false;
  String? _activeBackgroundTitle;
  String? _activeBackgroundPart;
  bool _activeBackgroundPlaying = false;
  void Function(String action)? onMediaAction;

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onMediaAction') {
      final action = call.arguments as String?;
      if (action != null && action.isNotEmpty) {
        onMediaAction?.call(action);
      }
    }
    return null;
  }

  bool get isScreenAwake => _isScreenAwake;
  bool get isBackgroundServiceRunning => _isBackgroundServiceRunning;
  double _screenBrightness = -1.0;
  double get screenBrightness => _screenBrightness;

  /// Sets per-window screen brightness (0.01 to 1.0, or -1.0 to restore system auto).
  Future<void> setScreenBrightness(double brightness) async {
    _screenBrightness = brightness;
    try {
      await _channel.invokeMethod('setScreenBrightness', {'brightness': brightness});
    } catch (e) {
      debugPrint('[PlaybackBridge] setScreenBrightness error: $e');
    }
  }

  /// Gets current window screen brightness.
  Future<double> getScreenBrightness() async {
    try {
      final b = await _channel.invokeMethod<double>('getScreenBrightness');
      if (b != null) {
        _screenBrightness = b;
        return b;
      }
    } catch (e) {
      debugPrint('[PlaybackBridge] getScreenBrightness error: $e');
    }
    return 0.5;
  }

  /// Prevents the device screen from dimming/sleeping while playback is active.
  Future<void> setKeepScreenOn(bool enabled) async {
    if (_isScreenAwake == enabled) return;
    _isScreenAwake = enabled;
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': enabled});
    } catch (e) {
      debugPrint('[PlaybackBridge] setKeepScreenOn error: $e');
    }
  }

  /// Starts the Android Foreground MediaPlayback Service with a notification
  /// and acquires a CPU WakeLock + WifiLock so audio continues uninterrupted when locked.
  Future<void> startBackgroundPlay({
    required String title,
    required String part,
    bool isPlaying = true,
  }) async {
    if (_isBackgroundServiceRunning &&
        _activeBackgroundTitle == title &&
        _activeBackgroundPart == part &&
        _activeBackgroundPlaying == isPlaying) {
      return;
    }
    _isBackgroundServiceRunning = true;
    _activeBackgroundTitle = title;
    _activeBackgroundPart = part;
    _activeBackgroundPlaying = isPlaying;
    try {
      await _channel.invokeMethod('startBackgroundPlay', {
        'title': title,
        'part': part,
        'isPlaying': isPlaying,
      });
    } catch (e) {
      debugPrint('[PlaybackBridge] startBackgroundPlay error: $e');
    }
  }

  /// Stops the Android Foreground MediaPlayback Service and releases WakeLock.
  Future<void> stopBackgroundPlay() async {
    if (!_isBackgroundServiceRunning) return;
    _isBackgroundServiceRunning = false;
    _activeBackgroundTitle = null;
    _activeBackgroundPart = null;
    _activeBackgroundPlaying = false;
    try {
      await _channel.invokeMethod('stopBackgroundPlay');
    } catch (e) {
      debugPrint('[PlaybackBridge] stopBackgroundPlay error: $e');
    }
  }

  @visibleForTesting
  void resetForTesting() {
    _isScreenAwake = false;
    _isBackgroundServiceRunning = false;
    _activeBackgroundTitle = null;
    _activeBackgroundPart = null;
    _activeBackgroundPlaying = false;
    onMediaAction = null;
  }
}
