import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../catalog/parser.dart';
import '../duboku/duboku_service.dart';
import '../kubb/kubb_service.dart';
import '../xiaobao/xiaobao_service.dart';
import 'settings_manager.dart';

enum DownloadStatus { idle, queued, downloading, paused, completed, failed }

class _DownloadCancelToken {
  bool isCancelled = false;
  void cancel() => isCancelled = true;
}

class DownloadItem {
  final String episodeId;
  final String episodeTitle;
  final String showId;
  final String showName;
  final String partLabel;
  final String partUrl;
  String localFilePath;
  String poster;
  final String date;
  int totalBytes;
  int downloadedBytes;
  DownloadStatus status;
  String? error;
  double speedBytesPerSec;
  int updatedAtMs;

  DownloadItem({
    required this.episodeId,
    required this.episodeTitle,
    this.showId = '',
    this.showName = '',
    required this.partLabel,
    required this.partUrl,
    required this.localFilePath,
    this.poster = '',
    required this.date,
    this.totalBytes = 0,
    this.downloadedBytes = 0,
    this.status = DownloadStatus.idle,
    this.error,
    this.speedBytesPerSec = 0.0,
    this.updatedAtMs = 0,
  });

  double get progress => totalBytes > 0 ? (downloadedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
  String get progressPercentage => '${(progress * 100).toStringAsFixed(1)}%';

  String get etaString {
    if (speedBytesPerSec <= 0 || totalBytes <= downloadedBytes) return '';
    final remainingBytes = totalBytes - downloadedBytes;
    final remainingSec = (remainingBytes / speedBytesPerSec).round();
    if (remainingSec < 60) {
      return '剩餘約 $remainingSec 秒';
    } else if (remainingSec < 3600) {
      final m = remainingSec ~/ 60;
      final s = remainingSec % 60;
      return '剩餘約 $m 分 $s 秒';
    } else {
      final h = remainingSec ~/ 3600;
      final m = (remainingSec % 3600) ~/ 60;
      return '剩餘約 $h 小時 $m 分';
    }
  }

  Map<String, dynamic> toJson() => {
        'episodeId': episodeId,
        'episodeTitle': episodeTitle,
        'showId': showId,
        'showName': showName,
        'partLabel': partLabel,
        'partUrl': partUrl,
        'localFilePath': localFilePath,
        if (poster.isNotEmpty) 'poster': poster,
        'date': date,
        'totalBytes': totalBytes,
        'downloadedBytes': downloadedBytes,
        'status': status.name,
        if (updatedAtMs > 0) 'updatedAtMs': updatedAtMs,
        if (error != null && error!.isNotEmpty) 'error': error,
      };

  factory DownloadItem.fromJson(Map<String, dynamic> json) {
    final title = json['episodeTitle'] as String? ?? '';
    final epId = json['episodeId'] as String? ?? '';
    final path = json['localFilePath'] as String? ?? '';
    var sId = json['showId'] as String? ?? '';
    var sName = json['showName'] as String? ?? '';
    if (sId.isEmpty) {
      sId = CatalogParser.detectShowId('$title $epId $path');
    }
    if (sName.isEmpty) {
      sName = CatalogParser.detectShowName('$title $epId $path $sId');
    }

    return DownloadItem(
      episodeId: epId,
      episodeTitle: title,
      showId: sId,
      showName: sName,
      partLabel: json['partLabel'] as String? ?? 'Part 1',
      partUrl: json['partUrl'] as String? ?? '',
      localFilePath: path,
      poster: json['poster'] as String? ?? '',
      date: json['date'] as String? ?? '',
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      downloadedBytes: (json['downloadedBytes'] as num?)?.toInt() ?? 0,
      status: DownloadStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => DownloadStatus.idle,
      ),
      error: json['error'] as String?,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class DownloadManager extends ChangeNotifier {
  static final DownloadManager _instance = DownloadManager._internal();
  factory DownloadManager() => _instance;
  DownloadManager._internal();

  final Map<String, DownloadItem> _items = {};
  final Map<String, http.Client> _activeClients = {};
  final Map<String, _DownloadCancelToken> _activeCancelTokens = {};
  final Set<String> _queuedKeys = {};
  final Set<String> _inFlightStarts = {};
  String? _downloadDirectoryPath;
  bool _isInitialized = false;

  static const MethodChannel _bgDownloadChannel =
      MethodChannel('com.dtvsteams.dtvsteams/background_download');
  bool _bgServiceActive = false;
  DateTime _lastBgSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _requestedNotifThisSession = false;

  @override
  void notifyListeners() {
    super.notifyListeners();
    _syncBackgroundDownloadService();
  }

  /// Checks whether Android ignores battery optimization (Doze/App Standby) for background downloads.
  /// Returns `true` on non-Android platforms or when battery exemption is granted.
  Future<bool> isBatteryOptimizationIgnored() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      final ignored = await _bgDownloadChannel.invokeMethod<bool>('isIgnoringBatteryOptimizations');
      return ignored ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Prompts the user to allow unrestricted background battery usage so downloads finish cleanly
  /// when switching apps or turning off the screen.
  Future<bool> requestIgnoreBatteryOptimization() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      await _bgDownloadChannel.invokeMethod<bool>('requestIgnoreBatteryOptimizations');
      return await isBatteryOptimizationIgnored();
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestNotificationPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      final granted = await _bgDownloadChannel.invokeMethod<bool>('requestNotificationPermission');
      return granted ?? true;
    } catch (_) {
      return true;
    }
  }

  void _ensureNotificationRequestedForDownloads() {
    if (_requestedNotifThisSession) return;
    _requestedNotifThisSession = true;
    unawaited(requestNotificationPermission());
  }

  void _syncBackgroundDownloadService() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final active = activeDownloads;
    final queued = queuedDownloads;
    final shouldRun = active.isNotEmpty || queued.isNotEmpty;

    if (!shouldRun) {
      if (_bgServiceActive) {
        _bgServiceActive = false;
        unawaited(_bgDownloadChannel.invokeMethod<void>('stopDownloadService').catchError((_) {}));
      }
      return;
    }

    final now = DateTime.now();
    if (_bgServiceActive && now.difference(_lastBgSyncAt).inMilliseconds < 650) {
      return;
    }
    _bgServiceActive = true;
    _lastBgSyncAt = now;

    final primary = active.isNotEmpty ? active.first : queued.first;
    final progressPct = (primary.progress * 100).round().clamp(0, 100);
    final totalPending = active.length + queued.length;
    final title = active.isNotEmpty
        ? '背景下載中 ($totalPending): ${primary.episodeTitle}'
        : '背景下載佇列 ($totalPending): ${primary.episodeTitle}';
    final speedStr = primary.speedBytesPerSec > 0 ? ' • ${formatSpeed(primary.speedBytesPerSec)}' : '';
    final subtitle = active.isNotEmpty
        ? '${primary.partLabel} • $progressPct%$speedStr${queued.isNotEmpty ? " (另有 ${queued.length} 集排隊)" : ""}'
        : '${primary.partLabel} • 排隊準備下載';

    unawaited(
      _bgDownloadChannel.invokeMethod<void>('startOrUpdateDownloadService', {
        'title': title,
        'subtitle': subtitle,
        'progress': progressPct,
      }).catchError((_) {}),
    );
  }

  Map<String, DownloadItem> get items => Map.unmodifiable(_items);
  String get downloadDirectoryPath => _downloadDirectoryPath ?? '';
  bool get isInitialized => _isInitialized;

  bool get isUsingCustomDirectory {
    final custom = SettingsManager().customDownloadPath;
    return custom != null && custom.isNotEmpty;
  }

  Future<String> getDefaultDownloadDirectory() async {
    final docDir = await getApplicationDocumentsDirectory();
    return '${docDir.path}/dTVSteams_Downloads';
  }

  List<DownloadItem> get activeDownloads {
    final seen = <String>{};
    final list = <DownloadItem>[];
    for (final item in _items.values) {
      if (item.status == DownloadStatus.downloading) {
        final dedupKey = item.localFilePath.isNotEmpty
            ? item.localFilePath
            : _buildKey(item.episodeId, item.partLabel);
        if (seen.add(dedupKey)) {
          list.add(item);
        }
      }
    }
    return list;
  }

  List<DownloadItem> get queuedDownloads {
    final seen = <String>{};
    final list = <DownloadItem>[];
    for (final item in _items.values) {
      if (item.status == DownloadStatus.queued) {
        final dedupKey = item.localFilePath.isNotEmpty
            ? item.localFilePath
            : _buildKey(item.episodeId, item.partLabel);
        if (seen.add(dedupKey)) {
          list.add(item);
        }
      }
    }
    return list;
  }

  List<DownloadItem> get pendingDownloads {
    final seen = <String>{};
    final list = <DownloadItem>[];
    for (final item in [...activeDownloads, ...queuedDownloads]) {
      final dedupKey = item.localFilePath.isNotEmpty
          ? item.localFilePath
          : _buildKey(item.episodeId, item.partLabel);
      if (seen.add(dedupKey)) {
        list.add(item);
      }
    }
    return list;
  }

  List<DownloadItem> get completedDownloads {
    final seen = <String>{};
    final list = <DownloadItem>[];
    for (final item in _items.values) {
      if (item.status == DownloadStatus.completed) {
        if (seen.add(item.localFilePath)) {
          list.add(item);
        }
      }
    }
    return list;
  }

  List<DownloadItem> get failedDownloads {
    final seen = <String>{};
    final list = <DownloadItem>[];
    for (final item in _items.values) {
      if (item.status == DownloadStatus.failed || item.status == DownloadStatus.paused) {
        if (seen.add(item.localFilePath)) {
          list.add(item);
        }
      }
    }
    return list;
  }

  String _buildKey(String episodeId, String partLabel) => '${episodeId}_$partLabel';

  String _normalizeId(String id) {
    var s = id.trim();
    try {
      s = Uri.decodeComponent(s);
    } catch (_) {}
    if (s.endsWith('/')) s = s.substring(0, s.length - 1);
    return s.toLowerCase();
  }

  bool _isPortalSource(String showId, String episodeId) {
    return showId == 'dbku' ||
        showId == 'kubb' ||
        showId == 'xiaobao' ||
        episodeId.startsWith('dbku_') ||
        episodeId.startsWith('kubb_') ||
        episodeId.startsWith('xbtv_');
  }

  /// Unified matcher to locate a DownloadItem across various ID schemes (URL vs Date_Title)
  DownloadItem? _findItem(
    String episodeId,
    String partLabel, {
    String? showId,
    String? localFilePath,
    String? date,
    String? title,
  }) {
    final directKey = _buildKey(episodeId, partLabel);
    if (_items.containsKey(directKey)) {
      return _items[directKey];
    }

    final normPart = partLabel.toLowerCase().replaceAll(' ', '');

    // 1. Exact local file path match (most authoritative on disk)
    if (localFilePath != null && localFilePath.isNotEmpty) {
      for (final item in _items.values) {
        if (item.localFilePath == localFilePath) {
          _items[directKey] = item;
          return item;
        }
      }
    }

    // 2. Normalized episodeId match (URL percent-decode & trailing-slash agnostic)
    final normEpId = _normalizeId(episodeId);
    if (normEpId.isNotEmpty) {
      for (final item in _items.values) {
        if (item.partLabel.toLowerCase().replaceAll(' ', '') != normPart) continue;
        if (_normalizeId(item.episodeId) == normEpId) {
          _items[directKey] = item;
          return item;
        }
      }
    }

    // 3. Match by showId + YYYY-MM-DD broadcast date + partLabel for normal TV shows ONLY.
    // Portal series (Duboku, Kubb, Xiaobao) use release years like "2026" as `date`, so they MUST
    // match strictly by episodeId above and never cross-match another series released the same year.
    var effectiveShowId = (showId != null && showId.isNotEmpty)
        ? showId
        : CatalogParser.detectShowId('$episodeId ${title ?? ''}');
    if (_isPortalSource(effectiveShowId, episodeId)) {
      return null;
    }

    String? epDate = date;
    if (epDate == null || epDate.isEmpty) {
      final match = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(episodeId);
      if (match != null) epDate = match.group(0);
    }

    if (epDate != null &&
        RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(epDate) &&
        effectiveShowId.isNotEmpty) {
      for (final item in _items.values) {
        if (item.partLabel.toLowerCase().replaceAll(' ', '') != normPart) continue;

        final itemShowId = item.showId.isNotEmpty
            ? item.showId
            : CatalogParser.detectShowId('${item.episodeTitle} ${item.episodeId} ${item.localFilePath}');
        if (_isPortalSource(itemShowId, item.episodeId)) continue;

        // Strict guard: MUST belong to the SAME show!
        if (itemShowId.isNotEmpty && itemShowId != effectiveShowId) {
          continue;
        }

        if (item.date == epDate || item.episodeId.contains(epDate) || item.localFilePath.contains(epDate)) {
          _items[directKey] = item;
          return item;
        }
      }
    }

    return null;
  }

  @visibleForTesting
  void addItemForTesting(DownloadItem item) {
    _items[_buildKey(item.episodeId, item.partLabel)] = item;
    notifyListeners();
  }

  @visibleForTesting
  void clearForTesting() {
    for (final token in _activeCancelTokens.values) {
      token.cancel();
    }
    _activeCancelTokens.clear();
    _queuedKeys.clear();
    _items.clear();
    _activeClients.clear();
    _inFlightStarts.clear();
    _bgServiceActive = false;
    _requestedNotifThisSession = false;
    notifyListeners();
  }

  @visibleForTesting
  void setDirectoryForTesting(String path) {
    _downloadDirectoryPath = path;
    _isInitialized = true;
  }

  Future<void> init() async {
    if (_isInitialized) return;
    try {
      await SettingsManager().init();
      final defaultPath = await getDefaultDownloadDirectory();
      final customPath = SettingsManager().customDownloadPath;

      Directory downloadDir;
      if (customPath != null && customPath.isNotEmpty) {
        try {
          downloadDir = Directory(customPath);
          if (!await downloadDir.exists()) {
            await downloadDir.create(recursive: true);
          }
        } catch (e) {
          debugPrint('DownloadManager custom dir failed, fallback: $e');
          downloadDir = Directory(defaultPath);
          if (!await downloadDir.exists()) {
            await downloadDir.create(recursive: true);
          }
        }
      } else {
        downloadDir = Directory(defaultPath);
        if (!await downloadDir.exists()) {
          await downloadDir.create(recursive: true);
        }
      }
      _downloadDirectoryPath = downloadDir.path;

      // 1. Load existing manifest.json if exists & deduplicate entries
      final manifestFile = File('${downloadDir.path}/manifest.json');
      if (await manifestFile.exists()) {
        try {
          final content = await manifestFile.readAsString();
          final list = json.decode(content) as List<dynamic>;
          final seenPaths = <String>{};
          for (final raw in list) {
            final item = DownloadItem.fromJson(raw as Map<String, dynamic>);
            final dedupKey = item.localFilePath.isNotEmpty
                ? item.localFilePath
                : _buildKey(item.episodeId, item.partLabel);
            if (!seenPaths.add(dedupKey)) {
              continue;
            }

            final file = item.localFilePath.isNotEmpty ? File(item.localFilePath) : null;
            final exists = file != null && await file.exists();
            if (item.status == DownloadStatus.queued) {
              item.status = DownloadStatus.paused;
              item.downloadedBytes = exists ? await file.length() : 0;
              _items[_buildKey(item.episodeId, item.partLabel)] = item;
            } else if (item.status == DownloadStatus.failed || item.status == DownloadStatus.paused) {
              item.downloadedBytes = exists ? await file.length() : 0;
              _items[_buildKey(item.episodeId, item.partLabel)] = item;
            } else if (exists) {
              final len = await file.length();
              if (len <= 0) continue;
              item.downloadedBytes = len;
              if (item.totalBytes <= 0) item.totalBytes = len;
              item.status = DownloadStatus.completed;
              _items[_buildKey(item.episodeId, item.partLabel)] = item;
            }
          }
        } catch (e) {
          debugPrint('Error parsing manifest: $e');
        }
      }

      // 2. Scan download directory for any unindexed mp4 files on disk
      await _scanDirectoryForFiles(downloadDir);

      // 3. Immediately persist clean, deduplicated manifest to disk
      await _saveManifest();

      _isInitialized = true;
      notifyListeners();
    } catch (e) {
      debugPrint('DownloadManager init error: $e');
      _isInitialized = true;
    }
  }

  /// Scans download directory to register any video files on disk
  Future<void> _scanDirectoryForFiles(Directory downloadDir) async {
    try {
      final entities = downloadDir.listSync();
      for (final entity in entities) {
        if (entity is File && (entity.path.endsWith('.mp4') || entity.path.endsWith('.ts'))) {
          final isTs = entity.path.endsWith('.ts');
          final ext = isTs ? '.ts' : '.mp4';
          final fileName = entity.uri.pathSegments.last;
          final fileSize = entity.lengthSync();
          if (fileSize <= 0) continue;

          // Parse pattern: ({showId}_)?{date}_{sanitizedTitle}_{partLabel}.mp4/.ts
          final matchWithShow = RegExp(r'^([a-z_]+)_([0-9]{4}-[0-9]{2}-[0-9]{2})_(.+)_(Part\s*\d+)\.(?:mp4|ts)$', caseSensitive: false)
              .firstMatch(fileName);
          final matchWithoutShow = RegExp(r'^([0-9]{4}-[0-9]{2}-[0-9]{2})_(.+)_(Part\s*\d+)\.(?:mp4|ts)$', caseSensitive: false)
              .firstMatch(fileName);

          String showId = '';
          String date = '';
          String title = fileName.replaceAll(ext, '');
          String partLabel = 'Part 1';

          if (matchWithShow != null) {
            showId = matchWithShow.group(1) ?? '';
            date = matchWithShow.group(2) ?? '';
            title = (matchWithShow.group(3) ?? '').replaceAll('_', ' ');
            partLabel = (matchWithShow.group(4) ?? 'Part 1').replaceAll('_', ' ');
          } else if (matchWithoutShow != null) {
            date = matchWithoutShow.group(1) ?? '';
            title = (matchWithoutShow.group(2) ?? '').replaceAll('_', ' ');
            partLabel = (matchWithoutShow.group(3) ?? 'Part 1').replaceAll('_', ' ');
            showId = CatalogParser.detectShowId(title);
          } else if (isTs &&
              (fileName.startsWith('dbku_') ||
                  fileName.startsWith('kubb_') ||
                  fileName.startsWith('xbtv_'))) {
            showId = fileName.startsWith('kubb_')
                ? 'kubb'
                : (fileName.startsWith('xbtv_') ? 'xiaobao' : 'dbku');
            final stem = fileName.substring(0, fileName.length - 3);
            final parts = stem.split('_');
            if (parts.length >= 3) {
              date = parts[1];
              partLabel = parts.last;
              title = parts.sublist(2, parts.length - 1).join(' ');
            }
          }

          final showName = CatalogParser.detectShowName('$title $showId');

          // Check if already registered by localFilePath or date+part
          final existing = _findItem(
            '',
            partLabel,
            showId: showId,
            localFilePath: entity.path,
            date: date,
            title: title,
          );
          if (existing != null) {
            continue;
          }

          final epId = date.isNotEmpty ? '${date}_$title' : title;
          final item = DownloadItem(
            episodeId: epId,
            episodeTitle: title,
            showId: showId,
            showName: showName,
            partLabel: partLabel,
            partUrl: '',
            localFilePath: entity.path,
            date: date,
            totalBytes: fileSize,
            downloadedBytes: fileSize,
            status: DownloadStatus.completed,
          );

          _items[_buildKey(epId, partLabel)] = item;
        }
      }
    } catch (e) {
      debugPrint('Scan directory error: $e');
    }
  }

  Future<void> refreshDisk() async {
    if (_downloadDirectoryPath == null) return;
    await _scanDirectoryForFiles(Directory(_downloadDirectoryPath!));
    await _saveManifest();
    notifyListeners();
  }

  Future<void> _saveManifest() async {
    if (_downloadDirectoryPath == null) return;
    try {
      final manifestFile = File('$_downloadDirectoryPath/manifest.json');
      final seen = <String>{};
      final list = <Map<String, dynamic>>[];
      for (final item in _items.values) {
        if (item.status == DownloadStatus.completed ||
            item.status == DownloadStatus.failed ||
            item.status == DownloadStatus.paused) {
          final dedupKey = item.localFilePath.isNotEmpty
              ? item.localFilePath
              : _buildKey(item.episodeId, item.partLabel);
          if (seen.add(dedupKey)) {
            list.add(item.toJson());
          }
        }
      }
      manifestFile.writeAsStringSync(json.encode(list), flush: true);
    } catch (e) {
      debugPrint('Save manifest error: $e');
    }
  }

  /// Migrates all downloaded videos and manifest to [targetPath].
  /// Returns the count of files successfully migrated.
  Future<int> migrateDownloadDirectory(String targetPath) async {
    await init();
    final defaultPath = await getDefaultDownloadDirectory();

    final targetDir = Directory(targetPath);
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final oldDirPath = _downloadDirectoryPath;
    if (oldDirPath == null || oldDirPath == targetPath) {
      if (targetPath == defaultPath) {
        await SettingsManager().setCustomDownloadPath(null);
      } else {
        await SettingsManager().setCustomDownloadPath(targetPath);
      }
      notifyListeners();
      return 0;
    }

    final oldDir = Directory(oldDirPath);
    int migratedCount = 0;

    // 1. Migrate items tracked in memory
    for (final item in _items.values) {
      final oldFile = File(item.localFilePath);
      final fileName = oldFile.uri.pathSegments.isNotEmpty
          ? oldFile.uri.pathSegments.last
          : item.localFilePath.split(Platform.pathSeparator).last;
      final newFilePath = '$targetPath/$fileName';
      final newFile = File(newFilePath);

      if (await oldFile.exists()) {
        try {
          if (!await newFile.exists() || await newFile.length() != await oldFile.length()) {
            await oldFile.copy(newFilePath);
          }
          if (await newFile.exists() && await newFile.length() == await oldFile.length()) {
            try {
              await oldFile.delete();
            } catch (_) {}
            item.localFilePath = newFilePath;
            migratedCount++;
          }
        } catch (e) {
          debugPrint('Error migrating item ${oldFile.path}: $e');
        }
      } else {
        item.localFilePath = newFilePath;
      }
    }

    // 2. Scan old directory for any unindexed .mp4/.ts files on disk and move them
    if (await oldDir.exists()) {
      try {
        final entities = oldDir.listSync();
        for (final entity in entities) {
          if (entity is File && (entity.path.endsWith('.mp4') || entity.path.endsWith('.ts'))) {
            final fileName = entity.uri.pathSegments.last;
            final newFilePath = '$targetPath/$fileName';
            final newFile = File(newFilePath);
            try {
              if (!await newFile.exists()) {
                await entity.copy(newFilePath);
              }
              if (await newFile.exists()) {
                await entity.delete();
              }
            } catch (e) {
              debugPrint('Error moving unindexed file ${entity.path}: $e');
            }
          }
        }
      } catch (e) {
        debugPrint('Error scanning oldDir during migration: $e');
      }
    }

    // 3. Update active directory path
    _downloadDirectoryPath = targetPath;

    // 4. Save manifest in new directory
    await _saveManifest();

    // 5. Remove old manifest file
    try {
      final oldManifest = File('$oldDirPath/manifest.json');
      if (await oldManifest.exists()) {
        await oldManifest.delete();
      }
    } catch (_) {}

    // 6. Persist custom path in SettingsManager
    if (targetPath == defaultPath) {
      await SettingsManager().setCustomDownloadPath(null);
    } else {
      await SettingsManager().setCustomDownloadPath(targetPath);
    }

    // 7. Rescan the new directory to ensure all files are registered
    await _scanDirectoryForFiles(targetDir);
    await _saveManifest();

    notifyListeners();
    return migratedCount;
  }

  /// Resets download storage back to the default app documents directory.
  Future<int> resetToDefaultDownloadDirectory() async {
    final defaultPath = await getDefaultDownloadDirectory();
    return await migrateDownloadDirectory(defaultPath);
  }

  bool isDownloaded(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    if (item == null || item.status != DownloadStatus.completed) return false;
    return File(item.localFilePath).existsSync();
  }

  bool isDownloading(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    return item?.status == DownloadStatus.downloading;
  }

  bool isQueued(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    return item?.status == DownloadStatus.queued;
  }

  bool isActiveOrQueued(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    return item?.status == DownloadStatus.downloading || item?.status == DownloadStatus.queued;
  }

  bool isFailed(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    return item?.status == DownloadStatus.failed || item?.status == DownloadStatus.paused;
  }

  /// Returns all tracked [DownloadItem]s belonging to [episode] (completed, downloading, queued, failed, paused),
  /// ordered by [episode.parts] order with any orphan items appended.
  List<DownloadItem> getItemsForEpisode(CatalogEpisode episode) {
    final showId = episode.showId.isNotEmpty
        ? episode.showId
        : CatalogParser.detectShowId('${episode.title} ${episode.id}');
    final seen = <DownloadItem>{};
    final result = <DownloadItem>[];

    for (final part in episode.parts) {
      final item = _findItem(episode.id, part.label, showId: showId, title: episode.title);
      if (item != null &&
          item.status != DownloadStatus.idle &&
          seen.add(item)) {
        result.add(item);
      }
    }

    final normEpId = _normalizeId(episode.id);
    final isPortalEp = _isPortalSource(showId, episode.id);
    final hasCalendarDate = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(episode.date);
    for (final it in _items.values) {
      if (it.status == DownloadStatus.idle) continue;
      final sameId = _normalizeId(it.episodeId) == normEpId || it.episodeId == episode.id;
      final sameShowDate = !isPortalEp &&
          !_isPortalSource(it.showId, it.episodeId) &&
          showId.isNotEmpty &&
          it.showId == showId &&
          hasCalendarDate &&
          it.date == episode.date;
      if ((sameId || sameShowDate) && seen.add(it)) {
        result.add(it);
      }
    }
    return result;
  }

  DownloadItem? getItem(String episodeId, String partLabel, {String? showId, String? title}) {
    return _findItem(episodeId, partLabel, showId: showId, title: title);
  }

  File? getLocalFile(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    if (item != null && item.status == DownloadStatus.completed) {
      final f = File(item.localFilePath);
      if (f.existsSync()) return f;
    }
    return null;
  }

  void _cancelActiveKey(String key) {
    _queuedKeys.remove(key);
    _activeCancelTokens.remove(key)?.cancel();
    _activeClients.remove(key)?.close();
  }

  void cancelDownload(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    final key = _buildKey(episodeId, partLabel);
    _cancelActiveKey(key);
    if (item != null) {
      final itemKey = _buildKey(item.episodeId, item.partLabel);
      if (itemKey != key) {
        _cancelActiveKey(itemKey);
      }
      if (item.status == DownloadStatus.downloading || item.status == DownloadStatus.queued) {
        item.status = DownloadStatus.paused;
        item.speedBytesPerSec = 0;
        notifyListeners();
      }
    }
  }

  Future<void> finalizeDownload(String episodeId, String partLabel, {String? showId, String? title}) async {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    cancelDownload(episodeId, partLabel, showId: showId, title: title);

    if (item != null) {
      final file = File(item.localFilePath);
      if (file.existsSync()) {
        final len = file.lengthSync();
        if (len > 0) {
          item.downloadedBytes = len;
          item.totalBytes = len;
          item.status = DownloadStatus.completed;
          await _saveManifest();
          notifyListeners();
        }
      }
    }
  }

  bool _isValidPartialFile(File file) {
    if (!file.existsSync()) return false;
    final len = file.lengthSync();
    if (len < 1024) return false;
    try {
      final raf = file.openSync(mode: FileMode.read);
      try {
        final headerBytes = raf.readSync(64);
        final head = String.fromCharCodes(headerBytes).trimLeft().toLowerCase();
        if (head.startsWith('<html') ||
            head.startsWith('<!doc') ||
            head.startsWith('<?xml') ||
            head.startsWith('{')) {
          return false;
        }
      } finally {
        raf.closeSync();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  int _deleteFileQuietly(File file) {
    if (!file.existsSync()) return 0;
    try {
      final len = file.lengthSync();
      file.deleteSync();
      return len;
    } catch (_) {
      return 0;
    }
  }

  String _formatDownloadError(Object err) {
    if (err is _DownloadHttpException) {
      if (err.statusCode == 403 || err.statusCode == 410) {
        return '下載連結已失效 (HTTP ${err.statusCode})，請重試以重新取得網址';
      }
      if (err.statusCode == 404) {
        return '伺服器找不到此影片檔案 (HTTP 404)';
      }
      if (err.statusCode == 416) {
        return '續傳範圍無效 (HTTP 416)，請重試從頭下載';
      }
      return '伺服器連線異常 (HTTP ${err.statusCode})';
    }
    if (err is TimeoutException) {
      return '下載連線逾時，請檢查網路狀態後重試';
    }
    if (err is SocketException) {
      return '網路連線中斷，請確認連線後重試';
    }
    if (err is FileSystemException) {
      final msg = err.message.toLowerCase();
      if (msg.contains('space') || err.osError?.errorCode == 28) {
        return '裝置儲存空間不足，請釋出空間後再試';
      }
      return '無法寫入儲存空間：${err.message}';
    }
    final raw = err.toString().replaceFirst('Exception: ', '');
    return raw.isNotEmpty ? raw : '下載失敗，請稍後重試';
  }

  bool _shouldRetryError(Object err) {
    if (err is FileSystemException) {
      final msg = err.message.toLowerCase();
      if (msg.contains('space') || err.osError?.errorCode == 28) return false;
    }
    if (err is _DownloadHttpException) {
      return err.statusCode == 416 ||
          err.statusCode == 403 ||
          err.statusCode == 410 ||
          err.statusCode >= 500 ||
          err.statusCode == 429;
    }
    return err is TimeoutException || err is SocketException || err is HttpException;
  }

  String _resolveTargetPath(CatalogEpisode episode, CatalogPart part, {required String showId}) {
    final sanitizedTitle = episode.title
        .replaceAll(RegExp(r'[\\/:*?"<>| ]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final sanitizedPart = part.label.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final showPrefix = showId.isNotEmpty ? '${showId}_' : '';
    final isHlsHint = showId == 'dbku' ||
        showId == 'kubb' ||
        showId == 'xiaobao' ||
        part.url.contains('dbku.tv') ||
        part.url.contains('dbkk.cc') ||
        part.url.contains('kubb.tv') ||
        part.url.contains('xiaobaotv.tv') ||
        part.streamUrl.toLowerCase().contains('.m3u8');
    final initialExt = isHlsHint ? '.ts' : '.mp4';
    final filename = '$showPrefix${episode.date}_${sanitizedTitle}_$sanitizedPart$initialExt';
    return '$_downloadDirectoryPath/$filename';
  }

  Future<bool> startDownload(
    CatalogEpisode episode,
    CatalogPart part, {
    int? maxBytes,
    http.Client? client,
    Duration retryDelay = const Duration(milliseconds: 600),
  }) async {
    // Synchronous mutex to prevent race condition from double-tapping or multiple triggers
    final startLockKey = '${episode.date}_${episode.id}_${part.label}';
    if (_inFlightStarts.contains(startLockKey)) {
      debugPrint('startDownload already in flight for $startLockKey');
      return false;
    }
    _inFlightStarts.add(startLockKey);

    final key = _buildKey(episode.id, part.label);
    final cancelToken = _DownloadCancelToken();

    try {
      await init();

      final showId = episode.showId.isNotEmpty ? episode.showId : CatalogParser.detectShowId('${episode.title} ${episode.id}');
      final showName = episode.showName.isNotEmpty ? episode.showName : CatalogParser.detectShowName('${episode.title} ${episode.id}');

      var targetPath = _resolveTargetPath(episode, part, showId: showId);
      var targetFile = File(targetPath);

      // Check if already downloaded or existing file on disk is complete
      final existingItem = _findItem(
        episode.id,
        part.label,
        showId: showId,
        localFilePath: targetPath,
        date: episode.date,
        title: episode.title,
      );
      if (isDownloaded(episode.id, part.label, showId: showId, title: episode.title) ||
          (existingItem != null && existingItem.status == DownloadStatus.completed && targetFile.existsSync()) ||
          (targetFile.existsSync() && targetFile.lengthSync() > 1024 * 1024 && existingItem?.status == DownloadStatus.completed)) {
        debugPrint('Episode ${episode.title} - ${part.label} is already downloaded.');
        if (existingItem != null) {
          existingItem.status = DownloadStatus.completed;
          existingItem.error = null;
          _items[key] = existingItem;
          await _saveManifest();
          notifyListeners();
        }
        return true;
      }

      if (isDownloading(episode.id, part.label, showId: showId, title: episode.title)) {
        debugPrint('Already downloading: ${episode.id} - ${part.label}');
        return false;
      }

      if (targetFile.existsSync() && !_isValidPartialFile(targetFile)) {
        _deleteFileQuietly(targetFile);
      }
      int existingBytes = targetFile.existsSync() ? targetFile.lengthSync() : 0;

      var downloadItem = existingItem ?? _items[key];
      final epPoster = episode.poster.isNotEmpty ? episode.poster : episode.backdrop;
      if (downloadItem == null) {
        downloadItem = DownloadItem(
          episodeId: episode.id,
          episodeTitle: episode.title,
          showId: showId,
          showName: showName,
          partLabel: part.label,
          partUrl: part.url,
          localFilePath: targetPath,
          poster: epPoster,
          date: episode.date,
          downloadedBytes: existingBytes,
          status: DownloadStatus.downloading,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        _items[key] = downloadItem;
      } else {
        if (epPoster.isNotEmpty) downloadItem.poster = epPoster;
        downloadItem.status = DownloadStatus.downloading;
        downloadItem.downloadedBytes = existingBytes;
        downloadItem.error = null;
        downloadItem.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
        _items[key] = downloadItem;
      }
      final DownloadItem currentItem = downloadItem;
      _queuedKeys.remove(key);
      _activeCancelTokens[key] = cancelToken;
      _ensureNotificationRequestedForDownloads();
      notifyListeners();

      const int maxAttempts = 3;
      Object? lastError;

      for (int attempt = 1; attempt <= maxAttempts; attempt++) {
        if (cancelToken.isCancelled || currentItem.status == DownloadStatus.paused) {
          return false;
        }

        final activeClient = client ?? http.Client();
        _activeClients[key] = activeClient;
        IOSink? sink;

        try {
          // 1. Resolve live direct MP4/HLS stream URL (fresh resolve on retry handles expired CDN tokens)
          String? streamUrl;
          if (part.url.isNotEmpty) {
            try {
              if (part.url.contains('kubb.tv/play/')) {
                streamUrl = await KubbService(client: activeClient).fetchPlayStreamUrl(part.url);
              } else if (part.url.contains('xiaobaotv.tv/movie/play/')) {
                streamUrl = await XiaobaoService(client: activeClient).fetchPlayStreamUrl(part.url);
              } else {
                final res = await activeClient
                    .get(
                      Uri.parse(part.url),
                      headers: {
                        'User-Agent': 'Mozilla/5.0 (Linux; Android 14; sdk_gphone64_x86_64)',
                        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
                      },
                    )
                    .timeout(const Duration(seconds: 8));
                if (res.statusCode == 200) {
                  streamUrl = CatalogParser.parseStreamUrl(res.body);
                }
              }
            } catch (_) {}
          }

          if (streamUrl == null || streamUrl.isEmpty) {
            if (part.streamUrl.isNotEmpty) {
              streamUrl = part.streamUrl;
            } else if (part.fallbackStreamUrl.isNotEmpty) {
              streamUrl = part.fallbackStreamUrl;
            }
          }

          if (streamUrl == null || streamUrl.isEmpty) {
            throw Exception('無法取得下載串流位址');
          }

          final isKubbStream = showId == 'kubb' ||
              part.url.contains('kubb.tv') ||
              streamUrl.contains('kubb.tv');
          final isXiaobaoStream = showId == 'xiaobao' ||
              part.url.contains('xiaobaotv.tv') ||
              streamUrl.contains('xiaobaotv.tv');
          final isDbkkStream = part.url.contains('dbkk.cc') ||
              streamUrl.contains('dbkk.cc');
          final isDubokuStream = isDbkkStream ||
              showId == 'dbku' ||
              part.url.contains('dbku.tv') ||
              streamUrl.contains('dbokutv.com') ||
              streamUrl.contains('dbku.tv');
          final streamHeaders = {
            'Referer': isKubbStream
                ? 'https://www.kubb.tv/'
                : (isXiaobaoStream
                    ? 'https://www.xiaobaotv.tv/'
                    : (isDbkkStream
                        ? 'https://www.dbkk.cc/'
                        : (isDubokuStream ? 'https://www.dbku.tv/' : 'https://srgoideas.com/'))),
            if (isKubbStream) 'Origin': 'https://www.kubb.tv',
            'User-Agent': 'Mozilla/5.0 (Linux; Android 14; sdk_gphone64_x86_64)',
          };

          if (streamUrl.toLowerCase().contains('.m3u8')) {
            if (targetPath.endsWith('.mp4')) {
              targetPath = targetPath.replaceFirst(RegExp(r'\.mp4$'), '.ts');
              targetFile = File(targetPath);
              currentItem.localFilePath = targetPath;
            }
            final hlsOk = await _downloadHlsStream(
              client: activeClient,
              key: key,
              cancelToken: cancelToken,
              playlistUrl: streamUrl,
              headers: streamHeaders,
              targetFile: targetFile,
              currentItem: currentItem,
              maxBytes: maxBytes,
            );
            _activeClients.remove(key);
            if (_activeCancelTokens[key] == cancelToken) {
              _activeCancelTokens.remove(key);
            }
            if (client == null) {
              activeClient.close();
            }
            return hlsOk;
          }

          // Re-check partial file validity before sending Range request
          if (targetFile.existsSync() && !_isValidPartialFile(targetFile)) {
            _deleteFileQuietly(targetFile);
            existingBytes = 0;
            currentItem.downloadedBytes = 0;
          } else {
            existingBytes = targetFile.existsSync() ? targetFile.lengthSync() : 0;
          }

          final request = http.Request('GET', Uri.parse(streamUrl));
          request.headers.addAll(streamHeaders);
          if (existingBytes > 0) {
            request.headers['Range'] = 'bytes=$existingBytes-';
          }

          final streamedResponse = await activeClient.send(request).timeout(const Duration(seconds: 20));

          if (streamedResponse.statusCode == 416) {
            // Partial file exceeds/mismatches remote content length: clear partial and restart cleanly from 0
            await streamedResponse.stream.drain<void>().catchError((_) {});
            _deleteFileQuietly(targetFile);
            existingBytes = 0;
            currentItem.downloadedBytes = 0;
            currentItem.totalBytes = 0;
            throw const _DownloadHttpException(416);
          }

          if (streamedResponse.statusCode != 200 && streamedResponse.statusCode != 206) {
            await streamedResponse.stream.drain<void>().catchError((_) {});
            throw _DownloadHttpException(streamedResponse.statusCode);
          }

          final FileMode writeMode = streamedResponse.statusCode == 206 ? FileMode.append : FileMode.write;
          final int startOffset = streamedResponse.statusCode == 206 ? existingBytes : 0;
          if (streamedResponse.statusCode == 206) {
            currentItem.totalBytes = startOffset + (streamedResponse.contentLength ?? 0);
          } else {
            currentItem.totalBytes = streamedResponse.contentLength ?? 0;
          }

          sink = targetFile.openWrite(mode: writeMode);
          int received = startOffset;
          var lastNotifyTime = DateTime.now();
          int lastNotifyBytes = received;

          late StreamSubscription<List<int>> subscription;
          final completer = Completer<void>();

          subscription = streamedResponse.stream.listen(
            (chunk) {
              sink?.add(chunk);
              received += chunk.length;
              currentItem.downloadedBytes = received;

              final now = DateTime.now();
              final ms = now.difference(lastNotifyTime).inMilliseconds;
              if (ms >= 400 || (received - lastNotifyBytes) > 500 * 1024) {
                if (ms > 0) {
                  currentItem.speedBytesPerSec = (received - lastNotifyBytes) / (ms / 1000.0);
                }
                lastNotifyTime = now;
                lastNotifyBytes = received;
                notifyListeners();
              }

              if (maxBytes != null && received >= maxBytes) {
                subscription.cancel();
                if (!completer.isCompleted) completer.complete();
              }
            },
            onError: (err) {
              if (!completer.isCompleted) completer.completeError(err);
            },
            onDone: () {
              if (!completer.isCompleted) completer.complete();
            },
            cancelOnError: true,
          );

          await completer.future;

          await sink.flush();
          await sink.close();
          sink = null;
          _activeClients.remove(key);
          if (_activeCancelTokens[key] == cancelToken) {
            _activeCancelTokens.remove(key);
          }
          if (client == null) {
            activeClient.close();
          }

          if (cancelToken.isCancelled || !identical(_items[key], currentItem)) {
            return false;
          }

          currentItem.downloadedBytes = received;
          if (currentItem.totalBytes <= 0 || received >= currentItem.totalBytes) {
            currentItem.totalBytes = received;
          }
          currentItem.speedBytesPerSec = 0.0;
          currentItem.error = null;
          currentItem.status = DownloadStatus.completed;
          await _saveManifest();
          notifyListeners();
          return true;
        } catch (e) {
          lastError = e;
          debugPrint('Download attempt $attempt/$maxAttempts failed: $e');
          try {
            await sink?.close();
          } catch (_) {}
          _activeClients.remove(key);
          if (client == null) {
            try {
              activeClient.close();
            } catch (_) {}
          }
          currentItem.speedBytesPerSec = 0.0;

          if (cancelToken.isCancelled || !identical(_items[key], currentItem)) {
            return false;
          }

          if (currentItem.status == DownloadStatus.paused) {
            await _saveManifest();
            notifyListeners();
            return false;
          }

          if (attempt < maxAttempts && _shouldRetryError(e)) {
            if (retryDelay > Duration.zero) {
              await Future.delayed(retryDelay * attempt);
            }
            continue;
          }
          break;
        }
      }

      if (!cancelToken.isCancelled &&
          identical(_items[key], currentItem) &&
          currentItem.status != DownloadStatus.paused &&
          currentItem.status != DownloadStatus.completed) {
        currentItem.status = DownloadStatus.failed;
        currentItem.error = _formatDownloadError(lastError ?? Exception('未知錯誤'));
        currentItem.downloadedBytes = targetFile.existsSync() ? targetFile.lengthSync() : 0;
        await _saveManifest();
        notifyListeners();
      }
      return false;
    } finally {
      if (_activeCancelTokens[key] == cancelToken) {
        _activeCancelTokens.remove(key);
      }
      _inFlightStarts.remove(startLockKey);
    }
  }

  int _deleteDirQuietly(Directory dir) {
    if (!dir.existsSync()) return 0;
    int freed = 0;
    try {
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File) {
          freed += _deleteFileQuietly(entity);
        }
      }
      dir.deleteSync(recursive: true);
    } catch (_) {}
    return freed;
  }

  /// Pure-Dart HLS (.m3u8 -> .ts) downloader with 3-worker segment concurrency
  /// and segment-level resume in `${targetFile.path}.hls_parts`.
  Future<bool> _downloadHlsStream({
    required http.Client client,
    required String key,
    required _DownloadCancelToken cancelToken,
    required String playlistUrl,
    required Map<String, String> headers,
    required File targetFile,
    required DownloadItem currentItem,
    int? maxBytes,
    int segmentConcurrency = 3,
  }) async {
    var mediaUri = Uri.parse(playlistUrl);
    final res = await client.get(mediaUri, headers: headers).timeout(const Duration(seconds: 15));
    if (cancelToken.isCancelled || !identical(_items[key], currentItem)) {
      return false;
    }
    if (res.statusCode != 200) {
      throw _DownloadHttpException(res.statusCode);
    }

    var playlist = DubokuService.parseHlsPlaylist(res.body, mediaUri);
    if (playlist.isMaster && playlist.variants.isNotEmpty) {
      mediaUri = Uri.parse(playlist.variants.first.url);
      final variantRes = await client.get(mediaUri, headers: headers).timeout(const Duration(seconds: 15));
      if (cancelToken.isCancelled || !identical(_items[key], currentItem)) {
        return false;
      }
      if (variantRes.statusCode != 200) {
        throw _DownloadHttpException(variantRes.statusCode);
      }
      playlist = DubokuService.parseHlsPlaylist(variantRes.body, mediaUri);
    }

    if (playlist.hasUnsupportedEncryption) {
      throw Exception('目前不支援加密 HLS 串流下載');
    }
    final segments = playlist.segmentUrls;
    if (segments.isEmpty) {
      throw Exception('找不到可下載的 HLS 影片分段');
    }

    final partsDir = Directory('${targetFile.path}.hls_parts');
    if (!partsDir.existsSync()) {
      partsDir.createSync(recursive: true);
    }

    final totalSegments = segments.length;
    final segmentFiles = List<File>.generate(
      totalSegments,
      (i) => File('${partsDir.path}/seg_${i.toString().padLeft(5, '0')}.ts'),
    );

    // Resume support: count already-valid segments on disk
    int completedSegments = 0;
    int totalReceivedBytes = 0;
    final pendingIndices = <int>[];
    for (int i = 0; i < totalSegments; i++) {
      final f = segmentFiles[i];
      if (f.existsSync() && f.lengthSync() > 0 && _isValidSegmentBytes(f)) {
        completedSegments++;
        totalReceivedBytes += f.lengthSync();
      } else {
        pendingIndices.add(i);
      }
    }

    currentItem.downloadedBytes = totalReceivedBytes;
    if (completedSegments > 0) {
      currentItem.totalBytes = ((totalReceivedBytes / completedSegments) * totalSegments).round();
    }
    notifyListeners();

    int queueCursor = 0;
    Object? workerError;
    var lastNotifyTime = DateTime.now();
    int lastNotifyBytes = totalReceivedBytes;
    bool hitMaxBytes = false;

    Future<void> runWorker() async {
      while (true) {
        if (cancelToken.isCancelled ||
            currentItem.status == DownloadStatus.paused ||
            !identical(_items[key], currentItem) ||
            !_activeClients.containsKey(key) ||
            workerError != null ||
            hitMaxBytes) {
          return;
        }
        if (queueCursor >= pendingIndices.length) return;
        final segIdx = pendingIndices[queueCursor++];
        final segUrl = segments[segIdx];
        final segFile = segmentFiles[segIdx];

        try {
          final segRes = await client
              .get(Uri.parse(segUrl), headers: headers)
              .timeout(const Duration(seconds: 20));
          if (segRes.statusCode != 200) {
            throw _DownloadHttpException(segRes.statusCode);
          }
          if (cancelToken.isCancelled ||
              currentItem.status == DownloadStatus.paused ||
              !identical(_items[key], currentItem) ||
              !_activeClients.containsKey(key)) {
            return;
          }
          final bytes = segRes.bodyBytes;
          await segFile.writeAsBytes(bytes, flush: false);

          completedSegments++;
          totalReceivedBytes += bytes.length;
          currentItem.downloadedBytes = totalReceivedBytes;
          if (completedSegments > 0) {
            currentItem.totalBytes = ((totalReceivedBytes / completedSegments) * totalSegments).round();
          }

          if (maxBytes != null && totalReceivedBytes >= maxBytes) {
            hitMaxBytes = true;
          }

          final now = DateTime.now();
          final ms = now.difference(lastNotifyTime).inMilliseconds;
          if (ms >= 350 || completedSegments == totalSegments) {
            if (ms > 0) {
              currentItem.speedBytesPerSec = (totalReceivedBytes - lastNotifyBytes) / (ms / 1000.0);
            }
            lastNotifyTime = now;
            lastNotifyBytes = totalReceivedBytes;
            notifyListeners();
          }
        } catch (e) {
          workerError ??= e;
          return;
        }
      }
    }

    final workerCount = segmentConcurrency < 1
        ? 1
        : (pendingIndices.length < segmentConcurrency ? pendingIndices.length : segmentConcurrency);
    if (workerCount > 0) {
      await Future.wait(List.generate(workerCount, (_) => runWorker()));
    }

    if (cancelToken.isCancelled || !identical(_items[key], currentItem)) {
      return false;
    }

    if (currentItem.status == DownloadStatus.paused) {
      await _saveManifest();
      notifyListeners();
      return false;
    }

    if (workerError != null) {
      throw workerError!;
    }

    // Concatenate segments into temp file and move to final targetFile
    final tmpFile = File('${targetFile.path}.tmp');
    final sink = tmpFile.openWrite(mode: FileMode.write);
    try {
      for (int i = 0; i < totalSegments; i++) {
        final f = segmentFiles[i];
        if (!f.existsSync()) {
          if (hitMaxBytes) break;
          throw Exception('HLS 分段檔案遺失 ($i)');
        }
        await sink.addStream(f.openRead());
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (cancelToken.isCancelled || !identical(_items[key], currentItem)) {
      _deleteFileQuietly(tmpFile);
      return false;
    }

    if (targetFile.existsSync()) {
      _deleteFileQuietly(targetFile);
    }
    await tmpFile.rename(targetFile.path);
    _deleteDirQuietly(partsDir);

    final finalLen = targetFile.existsSync() ? targetFile.lengthSync() : totalReceivedBytes;
    currentItem.downloadedBytes = finalLen;
    currentItem.totalBytes = finalLen;
    currentItem.speedBytesPerSec = 0.0;
    currentItem.error = null;
    currentItem.status = DownloadStatus.completed;
    await _saveManifest();
    notifyListeners();
    return true;
  }

  bool _isValidSegmentBytes(File file) {
    try {
      final len = file.lengthSync();
      if (len <= 0) return false;
      final raf = file.openSync(mode: FileMode.read);
      try {
        final sample = raf.readSync(len < 32 ? len : 32);
        final head = String.fromCharCodes(sample).trimLeft().toLowerCase();
        if (head.startsWith('<html') || head.startsWith('<!doc') || head.startsWith('<?xml')) {
          return false;
        }
      } finally {
        raf.closeSync();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<int> deleteDownload(String episodeId, String partLabel, {String? showId, String? title}) async {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    final key = _buildKey(episodeId, partLabel);
    _cancelActiveKey(key);
    if (item != null) {
      return await deleteDownloadItems([item]);
    }
    return 0;
  }

  /// Atomically stops/dequeues and deletes all provided [items] (completed, downloading, queued, failed, paused)
  /// along with their files/partials, preventing any worker coroutine from picking up queued items mid-delete.
  Future<int> deleteDownloadItems(List<DownloadItem> items) async {
    if (items.isEmpty) return 0;

    final filePathsToDelete = <String>{};
    final keysToRemove = <String>{};
    final targetItemSet = items.toSet();
    final targetPathSet = items.map((e) => e.localFilePath).where((p) => p.isNotEmpty).toSet();

    for (final entry in _items.entries) {
      final it = entry.value;
      if (targetItemSet.contains(it) ||
          (it.localFilePath.isNotEmpty && targetPathSet.contains(it.localFilePath))) {
        keysToRemove.add(entry.key);
        keysToRemove.add(_buildKey(it.episodeId, it.partLabel));
        _cancelActiveKey(entry.key);
        _cancelActiveKey(_buildKey(it.episodeId, it.partLabel));
        it.status = DownloadStatus.paused;
        it.speedBytesPerSec = 0;
        if (it.localFilePath.isNotEmpty) {
          filePathsToDelete.add(it.localFilePath);
        }
      }
    }

    for (final it in items) {
      final k = _buildKey(it.episodeId, it.partLabel);
      keysToRemove.add(k);
      _cancelActiveKey(k);
      it.status = DownloadStatus.paused;
      it.speedBytesPerSec = 0;
      if (it.localFilePath.isNotEmpty) {
        filePathsToDelete.add(it.localFilePath);
      }
    }

    _items.removeWhere((k, v) =>
        keysToRemove.contains(k) ||
        targetItemSet.contains(v) ||
        (v.localFilePath.isNotEmpty && targetPathSet.contains(v.localFilePath)));

    int freedBytes = 0;
    for (final filePath in filePathsToDelete) {
      freedBytes += _deleteFileQuietly(File(filePath));
      freedBytes += _deleteFileQuietly(File('$filePath.tmp'));
      freedBytes += _deleteDirQuietly(Directory('$filePath.hls_parts'));
    }

    await _saveManifest();
    notifyListeners();
    return freedBytes;
  }

  /// Deletes all parts (completed, downloading, queued, paused, failed, and partial files) for [episode].
  /// Returns the total freed disk bytes.
  Future<int> deleteEpisodeDownloads(CatalogEpisode episode) async {
    final matchingItems = getItemsForEpisode(episode);
    if (matchingItems.isEmpty) return 0;
    return await deleteDownloadItems(matchingItems);
  }

  /// One-click batch download of selected [parts] using a bounded concurrency queue
  /// (default 2 episodes in parallel). Every queued item is registered immediately as
  /// [DownloadStatus.queued] so users can inspect, stop, or delete queued tasks at any time.
  Future<void> startBatchPartsDownload(
    CatalogEpisode episode,
    List<CatalogPart> parts, {
    int concurrency = 2,
    http.Client? client,
  }) async {
    await init();

    final showId = episode.showId.isNotEmpty
        ? episode.showId
        : CatalogParser.detectShowId('${episode.title} ${episode.id}');
    final showName = episode.showName.isNotEmpty
        ? episode.showName
        : CatalogParser.detectShowName('${episode.title} ${episode.id}');

    final queue = parts
        .where((part) =>
            !isDownloaded(episode.id, part.label, showId: showId, title: episode.title) &&
            !isDownloading(episode.id, part.label, showId: showId, title: episode.title) &&
            !isQueued(episode.id, part.label, showId: showId, title: episode.title))
        .toList();
    if (queue.isEmpty) return;

    for (final part in queue) {
      final key = _buildKey(episode.id, part.label);
      final targetPath = _resolveTargetPath(episode, part, showId: showId);
      final targetFile = File(targetPath);
      final existingBytes = targetFile.existsSync() ? targetFile.lengthSync() : 0;

      final existingItem = _findItem(
        episode.id,
        part.label,
        showId: showId,
        localFilePath: targetPath,
        date: episode.date,
        title: episode.title,
      );
      final item = existingItem ??
          DownloadItem(
            episodeId: episode.id,
            episodeTitle: episode.title,
            showId: showId,
            showName: showName,
            partLabel: part.label,
            partUrl: part.url,
            localFilePath: targetPath,
            poster: episode.poster.isNotEmpty ? episode.poster : episode.backdrop,
            date: episode.date,
          );
      if (item.poster.isEmpty) {
        item.poster = episode.poster.isNotEmpty ? episode.poster : episode.backdrop;
      }
      item.status = DownloadStatus.queued;
      item.downloadedBytes = existingBytes;
      item.speedBytesPerSec = 0.0;
      item.error = null;
      item.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
      _items[key] = item;
      _queuedKeys.add(key);
    }

    _ensureNotificationRequestedForDownloads();
    await _saveManifest();
    notifyListeners();

    int cursor = 0;
    final workers = concurrency < 1 ? 1 : (queue.length < concurrency ? queue.length : concurrency);
    Future<void> runWorker() async {
      while (cursor < queue.length) {
        final part = queue[cursor++];
        final key = _buildKey(episode.id, part.label);
        if (!_queuedKeys.remove(key)) {
          continue;
        }
        final item = _findItem(episode.id, part.label, showId: showId, title: episode.title);
        if (item == null || item.status != DownloadStatus.queued) {
          continue;
        }
        await startDownload(episode, part, client: client);
      }
    }

    await Future.wait(List.generate(workers, (_) => runWorker()));
  }

  /// One-click batch download all un-downloaded parts of an episode
  Future<void> startBatchDownload(CatalogEpisode episode) async {
    final concurrency = episode.parts.length > 3 ? 2 : 1;
    await startBatchPartsDownload(episode, episode.parts, concurrency: concurrency);
  }

  /// Purges all downloaded/queued/partial/failed files and clears the manifest.
  /// Returns total freed disk bytes.
  Future<int> deleteAllDownloads() async {
    _queuedKeys.clear();
    final tokens = List<_DownloadCancelToken>.from(_activeCancelTokens.values);
    for (final t in tokens) {
      t.cancel();
    }
    _activeCancelTokens.clear();

    final clients = List<http.Client>.from(_activeClients.values);
    for (final c in clients) {
      try {
        c.close();
      } catch (_) {}
    }
    _activeClients.clear();

    for (final it in _items.values) {
      it.status = DownloadStatus.paused;
      it.speedBytesPerSec = 0;
    }

    int freedBytes = 0;
    final filePaths = _items.values.map((e) => e.localFilePath).where((p) => p.isNotEmpty).toSet();
    for (final path in filePaths) {
      freedBytes += _deleteFileQuietly(File(path));
      freedBytes += _deleteFileQuietly(File('$path.tmp'));
      freedBytes += _deleteDirQuietly(Directory('$path.hls_parts'));
    }

    _items.clear();
    await _saveManifest();
    notifyListeners();
    return freedBytes;
  }

  /// Auto-clean single watched downloaded file to free up storage
  Future<bool> cleanupWatchedDownload(String episodeId, String partLabel, {String? showId, String? title}) async {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    if (item != null && item.status == DownloadStatus.completed) {
      await deleteDownload(episodeId, partLabel, showId: showId, title: title);
      return true;
    }
    return false;
  }

  int get totalDownloadedBytes {
    final seen = <String>{};
    int total = 0;
    for (final item in _items.values) {
      if (item.status == DownloadStatus.completed ||
          item.status == DownloadStatus.downloading ||
          item.status == DownloadStatus.failed ||
          item.status == DownloadStatus.paused) {
        final dedupKey = item.localFilePath.isNotEmpty
            ? item.localFilePath
            : _buildKey(item.episodeId, item.partLabel);
        if (seen.add(dedupKey)) {
          total += item.downloadedBytes;
        }
      }
    }
    return total;
  }

  String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = (bytes > 0) ? (bytes.bitLength - 1) ~/ 10 : 0;
    if (i >= suffixes.length) i = suffixes.length - 1;
    final numVal = bytes / (1 << (i * 10));
    return '${numVal.toStringAsFixed(1)} ${suffixes[i]}';
  }

  String formatSpeed(double bytesPerSec) {
    if (bytesPerSec <= 0) return '0 KB/s';
    if (bytesPerSec < 1024 * 1024) {
      return '${(bytesPerSec / 1024).toStringAsFixed(0)} KB/s';
    }
    return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }
}

class _DownloadHttpException implements Exception {
  final int statusCode;
  const _DownloadHttpException(this.statusCode);

  @override
  String toString() => 'HTTP $statusCode';
}
