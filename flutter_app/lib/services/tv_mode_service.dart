import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Platform & screen-class detector for Android TV Box, Tablet/iPad, and
/// Android Phone / iPhone so TV-only ergonomics (overscan margins, TV feed
/// layout) apply automatically on TVs while keeping mobile untouched.
class DeviceProfile extends ChangeNotifier {
  static const bool isTvFlavor = bool.fromEnvironment('FLUTTER_TV_APP');
  static const MethodChannel _channel = MethodChannel('com.dtvsteams.dtvsteams/playback');
  static final DeviceProfile _instance = DeviceProfile._internal();

  factory DeviceProfile() => _instance;
  DeviceProfile._internal();

  bool _initialized = false;
  bool _isTvDevice = false;
  bool? _testTvOverride;

  bool get isTvDevice => _testTvOverride ?? (isTvFlavor || _isTvDevice);

  @visibleForTesting
  void setTvOverrideForTest(bool? value) {
    _testTvOverride = value;
    notifyListeners();
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      final result = await _channel.invokeMethod<bool>('isAndroidTv');
      if (result != null && result != _isTvDevice) {
        _isTvDevice = result;
        notifyListeners();
      }
    } catch (_) {
      // Safe no-op in widget tests or older hosts
    }
  }

  /// True on Android TV boxes or wide tablet/iPad viewports (`>= 840dp` wide
  /// and `>= 500dp` tall, so landscape phones stay on the compact mobile feed).
  static bool isWideOrTv(BuildContext context) {
    if (_instance.isTvDevice) return true;
    final size = MediaQuery.sizeOf(context);
    return size.width >= 840 && size.height >= 500;
  }

  /// Cross-axis column count for picture-first grids on wide screens & TVs.
  static int gridColumns(double width, {bool isTv = false}) {
    if (width >= 1080) return 3;
    if (width >= 840 || isTv) return 2;
    return 1;
  }

  /// Overscan breathing room reserved strictly for Android TV boxes so
  /// Android phones & iPhones keep full edge-to-edge mobile layout.
  static EdgeInsets tvOverscanPadding(BuildContext context) {
    if (!_instance.isTvDevice) return EdgeInsets.zero;
    return const EdgeInsets.symmetric(horizontal: 20, vertical: 10);
  }
}
