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
  double _systemVolume = 1.0;
  double get systemVolume => _systemVolume;

  /// Sets system screen brightness when WRITE_SETTINGS is granted, falling back to per-window
  /// brightness (0.01 to 1.0, or -1.0 to clear window override). Returns true if system-level
  /// brightness was applied (or reset cleanly).
  Future<bool> setScreenBrightness(double brightness) async {
    _screenBrightness = brightness;
    try {
      final res = await _channel.invokeMethod<bool>('setScreenBrightness', {'brightness': brightness});
      return res ?? false;
    } catch (e) {
      debugPrint('[PlaybackBridge] setScreenBrightness error: $e');
      return false;
    }
  }

  /// Gets current system (or window override) screen brightness in [0.0, 1.0].
  Future<double> getScreenBrightness() async {
    try {
      final b = await _channel.invokeMethod<dynamic>('getScreenBrightness');
      if (b is num) {
        _screenBrightness = b.toDouble().clamp(0.0, 1.0);
        return _screenBrightness;
      }
    } catch (e) {
      debugPrint('[PlaybackBridge] getScreenBrightness error: $e');
    }
    return 0.5;
  }

  /// Returns true if the app is permitted to modify system brightness settings.
  Future<bool> canWriteSystemSettings() async {
    try {
      final res = await _channel.invokeMethod<bool>('canWriteSystemSettings');
      return res ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens the Android Modify System Settings screen for this app.
  Future<bool> requestWriteSystemSettings() async {
    try {
      final res = await _channel.invokeMethod<bool>('requestWriteSystemSettings');
      return res ?? false;
    } catch (e) {
      debugPrint('[PlaybackBridge] requestWriteSystemSettings error: $e');
      return false;
    }
  }

  /// Reads the current device media stream volume normalized to [0.0, 1.0],
  /// or returns null if the platform channel is unavailable (e.g. unit tests / desktop).
  Future<double?> getSystemVolume() async {
    try {
      final v = await _channel.invokeMethod<dynamic>('getSystemVolume');
      if (v is num) {
        _systemVolume = v.toDouble().clamp(0.0, 1.0);
        return _systemVolume;
      }
    } catch (e) {
      debugPrint('[PlaybackBridge] getSystemVolume error: $e');
    }
    return null;
  }

  /// Adjusts the device media stream volume (0.0 to 1.0).
  /// Returns true if the native system volume was updated.
  Future<bool> setSystemVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    _systemVolume = clamped;
    try {
      final ok = await _channel.invokeMethod<bool>('setSystemVolume', {'volume': clamped});
      return ok ?? false;
    } catch (e) {
      debugPrint('[PlaybackBridge] setSystemVolume error: $e');
      return false;
    }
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
