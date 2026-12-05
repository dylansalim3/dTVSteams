import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../ui/app_themes.dart';
import '../ui/app_tokens.dart';

enum DefaultHomePage {
  tvShows('tv', '綜藝節目', '📺'),
  duboku('duboku', '獨播庫', '🎬'),
  kubb('kubb', '酷播', '🎥'),
  xiaobao('xiaobao', '小寶影院', '🍿'),
  nunuyy('nunuyy', '努努影院', '🎞️'),
  huarenok('huarenok', '華人影院', '🏮'),
  kkys20('kkys20', '可可影視', '🍫'),
  girigiri('girigiri', 'GiriGiri愛', '🌸'),
  kazumi('kazumi', 'Kazumi', '🍙'),
  xifanacg('xifanacg', '稀飯動漫', '🍜');

  final String key;
  final String label;
  final String emoji;

  const DefaultHomePage(this.key, this.label, this.emoji);

  static DefaultHomePage fromKey(String? raw) {
    for (final value in values) {
      if (value.key == raw) return value;
    }
    return DefaultHomePage.tvShows;
  }
}

/// Manages application-wide playback and appearance preferences, persisting to disk.
class SettingsManager extends ChangeNotifier {
  static final SettingsManager _instance = SettingsManager._internal();
  factory SettingsManager() => _instance;
  SettingsManager._internal();

  bool _backgroundPlay = true; // Default ON: Background play & lock screen audio
  bool _autoPip = true; // Default ON: Auto-enter PiP when switching to another app
  bool _keepScreenAwake = true; // Default ON: Prevent sleep during playback
  bool _autoPlayNext = true; // Default ON: Auto-play next part/episode countdown
  bool _precacheEnabled = true; // Default ON: Pre-cache in background while playing
  bool _globalSearchEnabled = true; // Default ON: Search across all sources
  String? _customDownloadPath; // Null means default app storage
  String _themeId = AppThemes.defaultThemeId;
  Brightness _themeBrightness = Brightness.dark;
  DefaultHomePage _defaultHomePage = DefaultHomePage.tvShows;

  bool get backgroundPlay => _backgroundPlay;
  bool get autoPip => _autoPip;
  bool get keepScreenAwake => _keepScreenAwake;
  bool get autoPlayNext => _autoPlayNext;
  bool get precacheEnabled => _precacheEnabled;
  bool get globalSearchEnabled => _globalSearchEnabled;
  String? get customDownloadPath => _customDownloadPath;
  String get themeId => _themeId;
  Brightness get themeBrightness => _themeBrightness;
  DefaultHomePage get defaultHomePage => _defaultHomePage;
  bool get isDarkMode => _themeBrightness == Brightness.dark;
  AppThemePalette get activeTheme =>
      AppThemes.byId(_themeId, brightness: _themeBrightness);

  File? _settingsFile;
  bool _initialized = false;
  bool get isInitialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;
    try {
      final docDir = await getApplicationDocumentsDirectory();
      _settingsFile = File('${docDir.path}/app_settings.json');
      if (await _settingsFile!.exists()) {
        final content = await _settingsFile!.readAsString();
        final Map<String, dynamic> json = jsonDecode(content);
        if (json.containsKey('backgroundPlay')) {
          _backgroundPlay = json['backgroundPlay'] as bool? ?? true;
        }
        if (json.containsKey('autoPip')) {
          _autoPip = json['autoPip'] as bool? ?? true;
        }
        if (json.containsKey('keepScreenAwake')) {
          _keepScreenAwake = json['keepScreenAwake'] as bool? ?? true;
        }
        if (json.containsKey('autoPlayNext')) {
          _autoPlayNext = json['autoPlayNext'] as bool? ?? true;
        }
        if (json.containsKey('precacheEnabled')) {
          _precacheEnabled = json['precacheEnabled'] as bool? ?? true;
        } else if (json.containsKey('precachePercent')) {
          _precacheEnabled = ((json['precachePercent'] as num?)?.toInt() ?? 5) > 0;
        }
        if (json.containsKey('globalSearchEnabled')) {
          _globalSearchEnabled = json['globalSearchEnabled'] as bool? ?? true;
        }
        if (json.containsKey('customDownloadPath')) {
          _customDownloadPath = json['customDownloadPath'] as String?;
        }
        if (json.containsKey('defaultHomePage')) {
          _defaultHomePage =
              DefaultHomePage.fromKey(json['defaultHomePage'] as String?);
        }

        var appearanceChanged = false;
        if (json.containsKey('themeBrightness')) {
          final loadedBrightness =
              (json['themeBrightness'] as String?) == 'light'
                  ? Brightness.light
                  : Brightness.dark;
          if (_themeBrightness != loadedBrightness) {
            _themeBrightness = loadedBrightness;
            appearanceChanged = true;
          }
        }
        if (json.containsKey('themeId')) {
          final loadedId = json['themeId'] as String?;
          final resolved =
              AppThemes.byId(loadedId, brightness: _themeBrightness).id;
          if (_themeId != resolved) {
            _themeId = resolved;
            appearanceChanged = true;
          }
        }
        if (appearanceChanged) {
          AppColors.setThemeById(_themeId, brightness: _themeBrightness);
          AppSystemUi.restoreNormalChrome();
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[SettingsManager] init error: $e');
    } finally {
      _initialized = true;
    }
  }

  Future<void> setBackgroundPlay(bool value) async {
    if (_backgroundPlay == value) return;
    _backgroundPlay = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setAutoPip(bool value) async {
    if (_autoPip == value) return;
    _autoPip = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setKeepScreenAwake(bool value) async {
    if (_keepScreenAwake == value) return;
    _keepScreenAwake = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setAutoPlayNext(bool value) async {
    if (_autoPlayNext == value) return;
    _autoPlayNext = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setPrecacheEnabled(bool value) async {
    if (_precacheEnabled == value) return;
    _precacheEnabled = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setCustomDownloadPath(String? path) async {
    if (_customDownloadPath == path) return;
    _customDownloadPath = path;
    notifyListeners();
    await _persist();
  }

  Future<void> setThemeId(String id) async {
    final normalized = AppThemes.byId(id, brightness: _themeBrightness).id;
    if (_themeId == normalized) return;
    _themeId = normalized;
    AppColors.setThemeById(_themeId, brightness: _themeBrightness);
    AppSystemUi.restoreNormalChrome();
    notifyListeners();
    await _persist();
  }

  Future<void> setThemeBrightness(Brightness brightness) async {
    if (_themeBrightness == brightness) return;
    _themeBrightness = brightness;
    AppColors.setThemeById(_themeId, brightness: _themeBrightness);
    AppSystemUi.restoreNormalChrome();
    notifyListeners();
    await _persist();
  }

  Future<void> toggleThemeBrightness() =>
      setThemeBrightness(isDarkMode ? Brightness.light : Brightness.dark);

  Future<void> setDefaultHomePage(DefaultHomePage page) async {
    if (_defaultHomePage == page) return;
    _defaultHomePage = page;
    notifyListeners();
    await _persist();
  }

  Future<void> setGlobalSearchEnabled(bool value) async {
    if (_globalSearchEnabled == value) return;
    _globalSearchEnabled = value;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      if (_settingsFile == null) {
        final docDir = await getApplicationDocumentsDirectory();
        _settingsFile = File('${docDir.path}/app_settings.json');
      }
      final data = {
        'backgroundPlay': _backgroundPlay,
        'autoPip': _autoPip,
        'keepScreenAwake': _keepScreenAwake,
        'autoPlayNext': _autoPlayNext,
        'precacheEnabled': _precacheEnabled,
        'globalSearchEnabled': _globalSearchEnabled,
        'customDownloadPath': _customDownloadPath,
        'themeId': _themeId,
        'themeBrightness': _themeBrightness == Brightness.light ? 'light' : 'dark',
        'defaultHomePage': _defaultHomePage.key,
      };
      await _settingsFile!.writeAsString(jsonEncode(data));
    } catch (e) {
      debugPrint('[SettingsManager] persist error: $e');
    }
  }

  @visibleForTesting
  void resetForTesting({
    bool backgroundPlay = true,
    bool autoPip = true,
    bool keepScreenAwake = true,
    bool autoPlayNext = true,
    bool precacheEnabled = true,
    bool globalSearchEnabled = true,
    String? customDownloadPath,
    String themeId = AppThemes.defaultThemeId,
    Brightness themeBrightness = Brightness.dark,
    DefaultHomePage defaultHomePage = DefaultHomePage.tvShows,
  }) {
    _backgroundPlay = backgroundPlay;
    _autoPip = autoPip;
    _keepScreenAwake = keepScreenAwake;
    _autoPlayNext = autoPlayNext;
    _precacheEnabled = precacheEnabled;
    _globalSearchEnabled = globalSearchEnabled;
    _customDownloadPath = customDownloadPath;
    _defaultHomePage = defaultHomePage;
    _themeBrightness = themeBrightness;
    _themeId = AppThemes.byId(themeId, brightness: _themeBrightness).id;
    AppColors.setThemeById(_themeId, brightness: _themeBrightness);
    _initialized = true;
    notifyListeners();
  }
}
