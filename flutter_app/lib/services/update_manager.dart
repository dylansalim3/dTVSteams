import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'tv_mode_service.dart';

/// Representation of remote release information parsed from GitHub Releases
class AppUpdateInfo {
  final String latestVersion;
  final String currentVersion;
  final String releaseTitle;
  final String releaseNotes;
  final String apkDownloadUrl;
  final int apkSizeBytes;
  final String releaseHtmlUrl;
  final DateTime publishedAt;
  final bool hasUpdate;

  AppUpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    required this.apkSizeBytes,
    required this.releaseHtmlUrl,
    required this.publishedAt,
    required this.hasUpdate,
  });

  String get formattedSize {
    if (apkSizeBytes <= 0) return '約 50 MB';
    final mb = apkSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toJson() => {
        'latestVersion': latestVersion,
        'currentVersion': currentVersion,
        'releaseTitle': releaseTitle,
        'releaseNotes': releaseNotes,
        'apkDownloadUrl': apkDownloadUrl,
        'apkSizeBytes': apkSizeBytes,
        'releaseHtmlUrl': releaseHtmlUrl,
        'publishedAt': publishedAt.toIso8601String(),
        'hasUpdate': hasUpdate,
      };

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) => AppUpdateInfo(
        latestVersion: json['latestVersion'] as String? ?? '',
        currentVersion: json['currentVersion'] as String? ?? '',
        releaseTitle: json['releaseTitle'] as String? ?? '',
        releaseNotes: json['releaseNotes'] as String? ?? '',
        apkDownloadUrl: json['apkDownloadUrl'] as String? ?? '',
        apkSizeBytes: (json['apkSizeBytes'] as num?)?.toInt() ?? 0,
        releaseHtmlUrl: json['releaseHtmlUrl'] as String? ?? '',
        publishedAt: json['publishedAt'] != null
            ? DateTime.tryParse(json['publishedAt'] as String) ?? DateTime.now()
            : DateTime.now(),
        hasUpdate: json['hasUpdate'] as bool? ?? false,
      );
}

/// Service managing remote update discovery, background downloads, and native Android APK / iOS IPA handoff.
class UpdateManager extends ChangeNotifier {
  static const String fallbackAppVersion = '1.17.0';
  static String _nativeVersion = fallbackAppVersion;
  static int _nativeVersionCode = 12;

  static String get currentAppVersion => _nativeVersion;
  static int get currentAppVersionCode => _nativeVersionCode;

  static void setVersionForTesting(String version, {int code = 3}) {
    _nativeVersion = version;
    _nativeVersionCode = code;
  }
  static const String githubRepo = 'dylansalim3/dTVSteams';
  static const String latestReleaseEndpoint =
      'https://api.github.com/repos/$githubRepo/releases/latest';

  static const MethodChannel _channel = MethodChannel('com.dtvsteams.dtvsteams/update');

  bool _isChecking = false;
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedApkPath;
  AppUpdateInfo? _latestUpdate;
  bool _updateAvailable = false;
  String? _errorMessage;
  DateTime? _lastCheckedAt;
  String? _dismissedVersion;
  Future<void>? _initFuture;

  bool get isChecking => _isChecking;
  bool get isDownloading => _isDownloading;
  double get downloadProgress => _downloadProgress;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  String? get downloadedApkPath => _downloadedApkPath;
  AppUpdateInfo? get latestUpdate => _latestUpdate;
  bool get updateAvailable => _updateAvailable;
  String? get errorMessage => _errorMessage;
  DateTime? get lastCheckedAt => _lastCheckedAt;
  String? get dismissedVersion => _dismissedVersion;
  bool get isDownloaded => _downloadedApkPath != null && File(_downloadedApkPath!).existsSync();

  /// Initialize local update state & cache (idempotent, concurrent callers share the same Future).
  Future<void> init() => _initFuture ??= _doInit();

  Future<void> _doInit() async {
    try {
      if (!kIsWeb) {
        final versionData = await _channel.invokeMethod<Map<dynamic, dynamic>>('getAppVersion');
        if (versionData != null && versionData['versionName'] != null) {
          _nativeVersion = versionData['versionName'].toString();
          if (versionData['versionCode'] != null) {
            _nativeVersionCode = (versionData['versionCode'] as num).toInt();
          }
        }
      }
    } catch (_) {}
    try {
      final file = await _getCacheFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final json = jsonDecode(content) as Map<String, dynamic>;
        if (json['lastCheckedAt'] != null) {
          _lastCheckedAt = DateTime.tryParse(json['lastCheckedAt'] as String);
        }
        _dismissedVersion = json['dismissedVersion'] as String?;
        if (json['latestUpdate'] != null) {
          final cached = AppUpdateInfo.fromJson(json['latestUpdate'] as Map<String, dynamic>);
          // Re-evaluate against the real installed version so stale cache entries never trigger false prompts
          final actuallyNewer = isNewerVersion(cached.latestVersion, currentAppVersion);
          _latestUpdate = AppUpdateInfo(
            latestVersion: cached.latestVersion,
            currentVersion: currentAppVersion,
            releaseTitle: cached.releaseTitle,
            releaseNotes: cached.releaseNotes,
            apkDownloadUrl: cached.apkDownloadUrl,
            apkSizeBytes: cached.apkSizeBytes,
            releaseHtmlUrl: cached.releaseHtmlUrl,
            publishedAt: cached.publishedAt,
            hasUpdate: actuallyNewer,
          );
          _updateAvailable = actuallyNewer;
        }
      }

      // Check if previously downloaded APK for this exact release still exists
      final apkFile = await _getUpdateApkFile(version: _latestUpdate?.latestVersion);
      if (await apkFile.exists()) {
        if (_updateAvailable && (await apkFile.length()) > 1024 * 1024) {
          _downloadedApkPath = apkFile.path;
        } else if (!_updateAvailable) {
          try {
            await apkFile.delete();
          } catch (_) {}
          _downloadedApkPath = null;
        }
      } else {
        _downloadedApkPath = null;
      }
    } catch (e) {
      debugPrint('[UpdateManager] init error: $e');
    }
    notifyListeners();
  }

  /// Check GitHub releases for newer version.
  /// When [manual] is false, enforces a 12-hour cooldown to avoid API limits.
  Future<AppUpdateInfo?> checkForUpdate({
    bool manual = false,
    http.Client? client,
    String? currentVersionOverride,
    bool? isIosOverride,
  }) async {
    // Ensure native version and cached state are loaded before comparing versions
    if (_initFuture != null) {
      await _initFuture;
    }
    final currentVer = currentVersionOverride ?? currentAppVersion;

    if (!manual && _lastCheckedAt != null) {
      final elapsed = DateTime.now().difference(_lastCheckedAt!);
      if (elapsed < const Duration(hours: 12) && _latestUpdate != null) {
        debugPrint('[UpdateManager] Within 12h cooldown, returning cached update check');
        return _latestUpdate;
      }
    }

    _isChecking = true;
    _errorMessage = null;
    notifyListeners();

    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient.get(
        Uri.parse(latestReleaseEndpoint),
        headers: {
          'Accept': 'application/vnd.github.v3+json',
          'User-Agent': 'dTVSteams-Mobile-App',
        },
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        _errorMessage = '檢查更新失敗 (HTTP ${response.statusCode})';
        _isChecking = false;
        notifyListeners();
        return null;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final rawTag = data['tag_name'] as String? ?? '';
      final cleanTag = rawTag.startsWith('v') || rawTag.startsWith('V')
          ? rawTag.substring(1)
          : rawTag;

      final releaseTitle = data['name'] as String? ?? rawTag;
      final releaseNotes = data['body'] as String? ?? '此版本包含效能優化與問題修正。';
      final releaseHtmlUrl = data['html_url'] as String? ?? 'https://github.com/$githubRepo/releases';
      final publishedAtStr = data['published_at'] as String?;
      final publishedAt = publishedAtStr != null
          ? DateTime.tryParse(publishedAtStr) ?? DateTime.now()
          : DateTime.now();

      final bool isIos = isIosOverride ?? (!kIsWeb && Platform.isIOS);

      // Find platform release asset (.ipa on iOS; TV or Mobile .apk on Android)
      final picked = selectReleaseAsset(
        data['assets'] as List<dynamic>? ?? [],
        isTv: DeviceProfile().isTvDevice,
        isIos: isIos,
      );
      final String apkUrl = picked.$1;
      final int apkSize = picked.$2;

      final hasUpdate = isNewerVersion(cleanTag, currentVer);

      _latestUpdate = AppUpdateInfo(
        latestVersion: cleanTag,
        currentVersion: currentVer,
        releaseTitle: releaseTitle,
        releaseNotes: releaseNotes,
        apkDownloadUrl: apkUrl,
        apkSizeBytes: apkSize,
        releaseHtmlUrl: releaseHtmlUrl,
        publishedAt: publishedAt,
        hasUpdate: hasUpdate,
      );

      _updateAvailable = hasUpdate;
      _lastCheckedAt = DateTime.now();

      if (isIos) {
        _downloadedApkPath = null;
      } else if (!hasUpdate) {
        _downloadedApkPath = null;
        try {
          final staleApk = await _getUpdateApkFile(version: cleanTag);
          if (await staleApk.exists()) {
            await staleApk.delete();
          }
        } catch (_) {}
      } else {
        try {
          final versionApk = await _getUpdateApkFile(version: cleanTag);
          if (await versionApk.exists() && (await versionApk.length()) > 1024 * 1024) {
            _downloadedApkPath = versionApk.path;
          } else {
            _downloadedApkPath = null;
          }
        } catch (_) {
          _downloadedApkPath = null;
        }
      }

      await _persistState();
      return _latestUpdate;
    } catch (e) {
      _errorMessage = '網路連線異常，無法連線至更新伺服器: $e';
      return null;
    } finally {
      _isChecking = false;
      notifyListeners();
    }
  }

  /// Streams the remote APK file to local cache with live progress tracking
  Future<bool> startDownload({http.Client? client, String? targetPath}) async {
    if (!kIsWeb && Platform.isIOS) {
      return openIpaDownloadInBrowser();
    }
    if (_latestUpdate == null || _latestUpdate!.apkDownloadUrl.isEmpty) {
      _errorMessage = '未找到可用的 APK 安裝包下載連結';
      notifyListeners();
      return false;
    }

    _isDownloading = true;
    _downloadProgress = 0.0;
    _downloadedBytes = 0;
    _totalBytes = _latestUpdate!.apkSizeBytes;
    _errorMessage = null;
    notifyListeners();

    final targetFile = targetPath != null
        ? File(targetPath)
        : await _getUpdateApkFile(version: _latestUpdate!.latestVersion);
    final tempFile = File('${targetFile.path}.tmp');

    final httpClient = client ?? http.Client();
    IOSink? sink;

    try {
      if (await tempFile.exists()) await tempFile.delete();
      if (await targetFile.exists()) await targetFile.delete();

      final request = http.Request('GET', Uri.parse(_latestUpdate!.apkDownloadUrl));
      request.headers['User-Agent'] = 'dTVSteams-Mobile-App';

      final response = await httpClient.send(request);
      if (response.statusCode != 200) {
        throw Exception('下載失敗 (HTTP ${response.statusCode})');
      }

      if (response.contentLength != null && response.contentLength! > 0) {
        _totalBytes = response.contentLength!;
      }

      sink = tempFile.openWrite();
      await response.stream.listen((chunk) {
        sink?.add(chunk);
        _downloadedBytes += chunk.length;
        if (_totalBytes > 0) {
          _downloadProgress = (_downloadedBytes / _totalBytes).clamp(0.0, 1.0);
        }
        notifyListeners();
      }).asFuture();

      await sink.flush();
      await sink.close();
      sink = null;

      // Rename from .tmp to final .apk
      if (await targetFile.exists()) await targetFile.delete();
      await tempFile.rename(targetFile.path);

      _downloadedApkPath = targetFile.path;
      _downloadProgress = 1.0;
      _isDownloading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = '下載過程發生錯誤: $e';
      _isDownloading = false;
      try {
        await sink?.close();
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
      notifyListeners();
      return false;
    }
  }

  /// Checks if the app has permission to install unknown apps on Android 8.0+
  Future<bool> canRequestPackageInstalls() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final result = await _channel.invokeMethod<bool>('canRequestPackageInstalls');
        return result ?? true;
      } catch (e) {
        debugPrint('[UpdateManager] canRequestPackageInstalls failed: $e');
        return true;
      }
    }
    return true;
  }

  /// Opens the system settings toggle for "Install Unknown Apps"
  Future<bool> openInstallPermissionSettings() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final result = await _channel.invokeMethod<bool>('openInstallPermissionSettings');
        return result ?? false;
      } catch (e) {
        debugPrint('[UpdateManager] openInstallPermissionSettings failed: $e');
        return false;
      }
    }
    return false;
  }

  /// Launches the native Android package installer with FileProvider URI
  Future<bool> installApk() async {
    if (_downloadedApkPath == null) {
      _errorMessage = '找不到已下載的安裝檔，請重新下載';
      notifyListeners();
      return false;
    }

    final file = File(_downloadedApkPath!);
    if (!file.existsSync()) {
      _errorMessage = '安裝檔遺失，請重新下載';
      _downloadedApkPath = null;
      notifyListeners();
      return false;
    }

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final result = await _channel.invokeMethod<bool>('installApk', {
          'filePath': _downloadedApkPath,
        });
        return result ?? false;
      } on PlatformException catch (e) {
        _errorMessage = '啟動安裝程式失敗: ${e.message ?? e.code}';
        if (e.code == 'INVALID_APK' || e.code == 'DOWNGRADE_BLOCKED') {
          _downloadedApkPath = null;
          try {
            if (file.existsSync()) file.deleteSync();
          } catch (_) {}
        }
        notifyListeners();
        return false;
      } catch (e) {
        _errorMessage = '啟動安裝程式失敗: $e';
        notifyListeners();
        return false;
      }
    }
    return false;
  }

  /// Opens the release page or direct download in external web browser as safety net
  Future<bool> openBrowserFallback({String? url}) async {
    final targetUrl = (url != null && url.isNotEmpty)
        ? url
        : (_latestUpdate?.releaseHtmlUrl ?? 'https://github.com/$githubRepo/releases');
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      try {
        final result = await _channel.invokeMethod<bool>('openBrowserUrl', {'url': targetUrl});
        return result ?? false;
      } catch (e) {
        debugPrint('[UpdateManager] openBrowserFallback failed: $e');
        return false;
      }
    }
    return false;
  }

  /// Opens Safari on iOS directly to the latest `.ipa` download (or GitHub Release page)
  /// so the user can import/re-sign it via SideStore or AltStore.
  Future<bool> openIpaDownloadInBrowser() {
    final directIpa = _latestUpdate?.apkDownloadUrl ?? '';
    final target = directIpa.toLowerCase().endsWith('.ipa')
        ? directIpa
        : (_latestUpdate?.releaseHtmlUrl ?? 'https://github.com/$githubRepo/releases');
    return openBrowserFallback(url: target);
  }

  /// User dismissed prompt for this version
  void dismissVersion(String version) {
    _dismissedVersion = version;
    _persistState();
    notifyListeners();
  }

  /// Semantic version comparison logic. Returns true if [latest] is strictly newer than [current].
  static bool isNewerVersion(String latest, String current) {
    final cleanLatest = _cleanVersion(latest);
    final cleanCurrent = _cleanVersion(current);

    final latestParts = cleanLatest.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final currentParts = cleanCurrent.split('.').map((p) => int.tryParse(p) ?? 0).toList();

    final maxLen = latestParts.length > currentParts.length ? latestParts.length : currentParts.length;

    for (int i = 0; i < maxLen; i++) {
      final l = i < latestParts.length ? latestParts[i] : 0;
      final c = i < currentParts.length ? currentParts[i] : 0;

      if (l > c) return true;
      if (l < c) return false;
    }

    return false;
  }

  /// Selects the appropriate release asset URL & size for iOS (`.ipa`),
  /// Android TV (`dTVSteams-tv-release.apk`), or Android Mobile (`dTVSteams-release.apk`).
  static (String, int) selectReleaseAsset(
    List<dynamic> assets, {
    required bool isTv,
    bool isIos = false,
  }) {
    if (isIos) {
      final ipaAssets = <({String name, String url, int size})>[];
      for (final raw in assets) {
        if (raw is! Map) continue;
        final name = raw['name'] as String? ?? '';
        if (!name.toLowerCase().endsWith('.ipa')) continue;
        ipaAssets.add((
          name: name,
          url: raw['browser_download_url'] as String? ?? '',
          size: (raw['size'] as num?)?.toInt() ?? 0,
        ));
      }
      for (final asset in ipaAssets) {
        if (asset.name == 'dTVSteams-ios-unsigned.ipa') {
          return (asset.url, asset.size);
        }
      }
      for (final asset in ipaAssets) {
        if (asset.name.toLowerCase().contains('unsigned')) {
          return (asset.url, asset.size);
        }
      }
      if (ipaAssets.isNotEmpty) {
        return (ipaAssets.first.url, ipaAssets.first.size);
      }
      return ('', 0);
    }
    return selectReleaseApkAsset(assets, isTv: isTv);
  }

  /// Selects the appropriate release APK URL & size for either the dedicated
  /// Android TV build (`dTVSteams-tv-release.apk`) or Mobile build (`dTVSteams-release.apk`).
  static (String, int) selectReleaseApkAsset(
    List<dynamic> assets, {
    required bool isTv,
  }) {
    String fallbackUrl = '';
    int fallbackSize = 0;

    final apkAssets = <({String name, String url, int size})>[];
    for (final raw in assets) {
      if (raw is! Map) continue;
      final name = raw['name'] as String? ?? '';
      if (!name.toLowerCase().endsWith('.apk')) continue;
      apkAssets.add((
        name: name,
        url: raw['browser_download_url'] as String? ?? '',
        size: (raw['size'] as num?)?.toInt() ?? 0,
      ));
    }

    if (isTv) {
      for (final asset in apkAssets) {
        if (asset.name == 'dTVSteams-tv-release.apk') {
          return (asset.url, asset.size);
        }
      }
      for (final asset in apkAssets) {
        if (asset.name.toLowerCase().contains('-tv')) {
          return (asset.url, asset.size);
        }
      }
    }

    for (final asset in apkAssets) {
      final lower = asset.name.toLowerCase();
      if (lower.contains('-tv')) continue;
      if (asset.name == 'dTVSteams-release.apk') {
        return (asset.url, asset.size);
      }
      if (lower.contains('release') && fallbackUrl.isEmpty) {
        fallbackUrl = asset.url;
        fallbackSize = asset.size;
      }
    }

    if (fallbackUrl.isNotEmpty) {
      return (fallbackUrl, fallbackSize);
    }

    for (final asset in apkAssets) {
      if (!asset.name.toLowerCase().contains('-tv')) {
        return (asset.url, asset.size);
      }
    }

    if (apkAssets.isNotEmpty) {
      return (apkAssets.first.url, apkAssets.first.size);
    }
    return ('', 0);
  }

  static String _cleanVersion(String v) {
    var s = v.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1);
    }
    // Remove build metadata e.g. +1
    final plusIdx = s.indexOf('+');
    if (plusIdx != -1) {
      s = s.substring(0, plusIdx);
    }
    // Remove pre-release tags e.g. -beta
    final dashIdx = s.indexOf('-');
    if (dashIdx != -1) {
      s = s.substring(0, dashIdx);
    }
    return s;
  }

  Future<File> _getCacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/update_cache.json');
  }

  Future<File> _getUpdateApkFile({String? version}) async {
    Directory? targetDir;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final extDirs = await getExternalCacheDirectories();
        if (extDirs != null && extDirs.isNotEmpty) {
          targetDir = extDirs.first;
        }
      } catch (_) {}
    }
    targetDir ??= await getTemporaryDirectory();
    final safeVer = (version ?? '').trim().replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '');
    final fileName = safeVer.isNotEmpty ? 'dTVSteams-update-$safeVer.apk' : 'dTVSteams-update.apk';
    return File('${targetDir.path}/$fileName');
  }

  Future<void> _persistState() async {
    try {
      final file = await _getCacheFile();
      final map = {
        'lastCheckedAt': _lastCheckedAt?.toIso8601String(),
        'dismissedVersion': _dismissedVersion,
        'latestUpdate': _latestUpdate?.toJson(),
      };
      await file.writeAsString(jsonEncode(map));
    } catch (e) {
      debugPrint('[UpdateManager] _persistState error: $e');
    }
  }
}
