import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../catalog/parser.dart';
import '../duboku/duboku_service.dart';
import '../huarenok/huarenok_service.dart';
import '../kazumi/kazumi_service.dart';
import '../kkys20/kkys20_service.dart';
import '../kubb/kubb_service.dart';
import '../nunuyy/nunuyy_service.dart';
import '../xiaobao/xiaobao_service.dart';
import 'settings_manager.dart';

enum DownloadStatus { idle, queued, downloading, paused, completed, failed }

class _DownloadCancelToken {
  bool isCancelled = false;
  void Function()? _onCancel;

  void setOnCancel(void Function()? cb) {
    _onCancel = cb;
    if (isCancelled && cb != null) {
      final fn = cb;
      _onCancel = null;
      fn();
    }
  }

  void cancel() {
    isCancelled = true;
    final fn = _onCancel;
    _onCancel = null;
    fn?.call();
  }
}

class DownloadItem {
  String episodeId;
  String episodeTitle;
  String showId;
  String showName;
  String partLabel;
  String partUrl;
  String localFilePath;
  String poster;
  String date;
  int totalBytes;
  int downloadedBytes;
  DownloadStatus status;
  String? error;
  bool waitingForNetwork;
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
    this.waitingForNetwork = false,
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
        if (waitingForNetwork) 'waitingForNetwork': true,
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
      partLabel: DownloadManager.normalizePartLabel(json['partLabel'] as String? ?? 'Part 1'),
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
      waitingForNetwork: json['waitingForNetwork'] as bool? ?? false,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class DownloadManager extends ChangeNotifier {
  static final DownloadManager _instance = DownloadManager._internal();
  factory DownloadManager() => _instance;
  DownloadManager._internal() {
    _bgDownloadChannel.setMethodCallHandler(_handleBackgroundChannelCall);
  }

  final Map<String, DownloadItem> _items = {};
  final Map<String, http.Client> _activeClients = {};
  final Map<String, _DownloadCancelToken> _activeCancelTokens = {};
  final Set<String> _queuedKeys = {};
  final Set<String> _inFlightStarts = {};
  String? _downloadDirectoryPath;
  bool _isInitialized = false;
  bool _isResumingNetwork = false;
  Timer? _networkResumeDebounceTimer;

  static const MethodChannel _bgDownloadChannel =
      MethodChannel('com.dtvsteams.dtvsteams/background_download');
  bool _bgServiceActive = false;
  DateTime _lastBgSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _requestedNotifThisSession = false;

  Future<dynamic> _handleBackgroundChannelCall(MethodCall call) async {
    if (call.method == 'onNetworkRestored') {
      _scheduleNetworkAutoResume();
    }
    return null;
  }

  void _scheduleNetworkAutoResume() {
    _networkResumeDebounceTimer?.cancel();
    _networkResumeDebounceTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(handleNetworkRestored());
    });
  }

  Future<bool> isNetworkAvailable() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return true;
    }
    try {
      final ok = await _bgDownloadChannel.invokeMethod<bool>('isNetworkAvailable');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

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
    // Android: foreground service. iOS: UIApplication background task, so a
    // download keeps going for a while after the app is backgrounded.
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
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

  static String normalizePartLabel(String label) {
    final trimmed = label.trim();
    final match = RegExp(r'^Part[\s_]*(\d+)$', caseSensitive: false).firstMatch(trimmed);
    if (match != null) {
      return 'Part ${match.group(1)}';
    }
    return trimmed;
  }

  static int comparePartLabels(String a, String b) {
    final normA = normalizePartLabel(a);
    final normB = normalizePartLabel(b);
    final numA = _extractPartNumber(normA);
    final numB = _extractPartNumber(normB);
    if (numA != null && numB != null && numA != numB) {
      return numA.compareTo(numB);
    }
    if (numA != null && numB == null) return -1;
    if (numA == null && numB != null) return 1;
    return normA.compareTo(normB);
  }

  static int? _extractPartNumber(String label) {
    final partMatch = RegExp(r'^Part\s+(\d+)$', caseSensitive: false).firstMatch(label);
    if (partMatch != null) return int.tryParse(partMatch.group(1)!);
    final zhMatch = RegExp(r'第\s*(\d+)\s*[集話期部]').firstMatch(label);
    if (zhMatch != null) return int.tryParse(zhMatch.group(1)!);
    final tailMatch = RegExp(r'(\d+)$').firstMatch(label);
    if (tailMatch != null) return int.tryParse(tailMatch.group(1)!);
    return null;
  }

  String _itemDedupKey(DownloadItem item) {
    if (item.localFilePath.isNotEmpty) return item.localFilePath;
    return '${canonicalGroupKeyForItem(item)}::${normalizePartLabel(item.partLabel).toLowerCase()}';
  }

  String canonicalEpisodeKey({
    required String episodeId,
    String showId = '',
    String date = '',
    String title = '',
    String localFilePath = '',
  }) {
    final detectedShowId = CatalogParser.detectShowId('$title $episodeId $localFilePath');
    final effectiveShowId = (showId.isNotEmpty && showId != 'play')
        ? showId
        : (detectedShowId.isNotEmpty ? detectedShowId : showId);
    if (_isPortalSource(effectiveShowId, episodeId)) {
      return 'portal::${_normalizeId(episodeId)}';
    }
    var effectiveDate = date.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(effectiveDate)) {
      final m = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch('$title $episodeId $localFilePath');
      if (m != null) effectiveDate = m.group(0)!;
    }
    if (effectiveShowId.isNotEmpty && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(effectiveDate)) {
      return 'tv::$effectiveShowId::$effectiveDate';
    }
    return _normalizeId(episodeId);
  }

  String canonicalGroupKeyForItem(DownloadItem item) {
    return canonicalEpisodeKey(
      episodeId: item.episodeId,
      showId: item.showId,
      date: item.date,
      title: item.episodeTitle,
      localFilePath: item.localFilePath,
    );
  }

  List<DownloadItem> get activeDownloads {
    final seen = <String>{};
    final list = <DownloadItem>[];
    for (final item in _items.values) {
      if (item.status == DownloadStatus.downloading) {
        if (seen.add(_itemDedupKey(item))) {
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
        if (seen.add(_itemDedupKey(item))) {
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
      if (seen.add(_itemDedupKey(item))) {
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
        if (seen.add(_itemDedupKey(item))) {
          list.add(item);
        }
      }
    }
    return list;
  }

  List<DownloadItem> get pausedDownloads {
    final seen = <String>{};
    final list = <DownloadItem>[];
    for (final item in _items.values) {
      if (item.status == DownloadStatus.paused) {
        if (seen.add(_itemDedupKey(item))) {
          list.add(item);
        }
      }
    }
    return list;
  }

  List<DownloadItem> get waitingForNetworkDownloads {
    return pausedDownloads.where((it) => it.waitingForNetwork).toList();
  }

  List<DownloadItem> get failedDownloads {
    final seen = <String>{};
    final list = <DownloadItem>[];
    for (final item in _items.values) {
      if (item.status == DownloadStatus.failed || item.status == DownloadStatus.paused) {
        if (seen.add(_itemDedupKey(item))) {
          list.add(item);
        }
      }
    }
    return list;
  }

  String _buildKey(String episodeId, String partLabel) =>
      '${episodeId}_${normalizePartLabel(partLabel)}';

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
        showId == 'nunuyy' ||
        showId == 'huarenok' ||
        showId == 'kkys20' ||
        showId == 'girigiri' ||
        showId == 'kazumi' ||
        showId == 'xifanacg' ||
        episodeId.startsWith('dbku_') ||
        episodeId.startsWith('kubb_') ||
        episodeId.startsWith('xbtv_') ||
        episodeId.startsWith('nnvod_') ||
        episodeId.startsWith('hrok_') ||
        episodeId.startsWith('kkys_') ||
        episodeId.startsWith('giri_') ||
        episodeId.startsWith('kzmi_') ||
        episodeId.startsWith('xfan_');
  }

  int _statusPriority(DownloadStatus status) => switch (status) {
        DownloadStatus.downloading => 5,
        DownloadStatus.completed => 4,
        DownloadStatus.queued => 3,
        DownloadStatus.paused => 2,
        DownloadStatus.failed => 1,
        DownloadStatus.idle => 0,
      };

  bool _isHigherPriority(DownloadItem candidate, DownloadItem current) {
    final pCand = _statusPriority(candidate.status);
    final pCur = _statusPriority(current.status);
    if (pCand != pCur) return pCand > pCur;
    final candHasHttp = candidate.episodeId.startsWith('http') || candidate.partUrl.isNotEmpty;
    final curHasHttp = current.episodeId.startsWith('http') || current.partUrl.isNotEmpty;
    if (candHasHttp != curHasHttp) return candHasHttp;
    if (candidate.downloadedBytes != current.downloadedBytes) {
      return candidate.downloadedBytes > current.downloadedBytes;
    }
    return candidate.updatedAtMs > current.updatedAtMs;
  }

  void _mergeMetadata(DownloadItem target, DownloadItem source) {
    if (target.poster.isEmpty && source.poster.isNotEmpty) target.poster = source.poster;
    if (target.partUrl.isEmpty && source.partUrl.isNotEmpty) target.partUrl = source.partUrl;
    if (target.showId.isEmpty && source.showId.isNotEmpty) target.showId = source.showId;
    if (target.showName.isEmpty && source.showName.isNotEmpty) target.showName = source.showName;
    if (target.date.isEmpty && source.date.isNotEmpty) target.date = source.date;
    if (!target.episodeId.startsWith('http') && source.episodeId.startsWith('http')) {
      target.episodeId = source.episodeId;
    }
    if (target.episodeTitle.isEmpty && source.episodeTitle.isNotEmpty) {
      target.episodeTitle = source.episodeTitle;
    }
    if (source.updatedAtMs > target.updatedAtMs) {
      target.updatedAtMs = source.updatedAtMs;
    }
  }

  /// Deduplicates `_items` across localFilePath and canonical (episode, part) slots,
  /// keeping the highest-priority item and removing stale alias keys.
  void _deduplicateItems() {
    if (_items.isEmpty) return;

    final bySlot = <String, DownloadItem>{};
    final byPath = <String, DownloadItem>{};

    for (final item in _items.values) {
      item.partLabel = normalizePartLabel(item.partLabel);
      final slotKey = '${canonicalGroupKeyForItem(item)}::${item.partLabel.toLowerCase()}';
      final pathKey = item.localFilePath;

      final existingSlot = bySlot[slotKey];
      final existingPath = pathKey.isNotEmpty ? byPath[pathKey] : null;
      final existing = existingPath ?? existingSlot;

      if (existing == null) {
        bySlot[slotKey] = item;
        if (pathKey.isNotEmpty) byPath[pathKey] = item;
      } else {
        var winner = existing;
        if (!identical(existing, item)) {
          if (_isHigherPriority(item, existing)) {
            _mergeMetadata(item, existing);
            winner = item;
          } else {
            _mergeMetadata(existing, item);
          }
        }
        if (existingSlot != null && !identical(existingSlot, winner)) {
          if (_isHigherPriority(existingSlot, winner)) {
            _mergeMetadata(existingSlot, winner);
            winner = existingSlot;
          } else {
            _mergeMetadata(winner, existingSlot);
          }
        }
        bySlot[slotKey] = winner;
        if (pathKey.isNotEmpty) byPath[pathKey] = winner;
        if (existing.localFilePath.isNotEmpty) byPath[existing.localFilePath] = winner;
        if (existingSlot != null && existingSlot.localFilePath.isNotEmpty) {
          byPath[existingSlot.localFilePath] = winner;
        }
      }
    }

    final uniqueItems = <DownloadItem>{...bySlot.values, ...byPath.values};
    _items.clear();
    for (final item in uniqueItems) {
      _items[_buildKey(item.episodeId, item.partLabel)] = item;
    }
  }

  /// Pure unified matcher to locate a DownloadItem across various ID schemes (URL vs Date_Title).
  DownloadItem? _findItem(
    String episodeId,
    String partLabel, {
    String? showId,
    String? localFilePath,
    String? date,
    String? title,
  }) {
    final normalizedPart = normalizePartLabel(partLabel);
    final directKey = _buildKey(episodeId, normalizedPart);
    if (_items.containsKey(directKey)) {
      return _items[directKey];
    }
    final rawDirectKey = '${episodeId}_$partLabel';
    if (_items.containsKey(rawDirectKey)) {
      return _items[rawDirectKey];
    }

    final normPart = normalizedPart.toLowerCase().replaceAll(' ', '');

    // 1. Exact local file path match (most authoritative on disk)
    if (localFilePath != null && localFilePath.isNotEmpty) {
      for (final item in _items.values) {
        if (item.localFilePath == localFilePath) {
          return item;
        }
      }
    }

    // 2. Normalized episodeId match (URL percent-decode & trailing-slash agnostic)
    final normEpId = _normalizeId(episodeId);
    if (normEpId.isNotEmpty) {
      for (final item in _items.values) {
        if (normalizePartLabel(item.partLabel).toLowerCase().replaceAll(' ', '') != normPart) {
          continue;
        }
        if (_normalizeId(item.episodeId) == normEpId) {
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
    if (epDate == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(epDate)) {
      final match = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch('$episodeId ${title ?? ''}');
      if (match != null) epDate = match.group(0);
    }

    if (epDate != null &&
        RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(epDate) &&
        effectiveShowId.isNotEmpty) {
      for (final item in _items.values) {
        if (normalizePartLabel(item.partLabel).toLowerCase().replaceAll(' ', '') != normPart) {
          continue;
        }

        final itemShowId = item.showId.isNotEmpty
            ? item.showId
            : CatalogParser.detectShowId('${item.episodeTitle} ${item.episodeId} ${item.localFilePath}');
        if (_isPortalSource(itemShowId, item.episodeId)) continue;

        // Strict guard: MUST belong to the SAME show!
        if (itemShowId.isNotEmpty && itemShowId != effectiveShowId) {
          continue;
        }

        if (item.date == epDate ||
            item.episodeId.contains(epDate) ||
            item.episodeTitle.contains(epDate) ||
            item.localFilePath.contains(epDate)) {
          return item;
        }
      }
    }

    return null;
  }

  @visibleForTesting
  void addItemForTesting(DownloadItem item) {
    item.partLabel = normalizePartLabel(item.partLabel);
    _items[_buildKey(item.episodeId, item.partLabel)] = item;
    _deduplicateItems();
    notifyListeners();
  }

  @visibleForTesting
  void clearForTesting() {
    _networkResumeDebounceTimer?.cancel();
    _networkResumeDebounceTimer = null;
    _isResumingNetwork = false;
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

  @visibleForTesting
  void resetInitializedForTesting() {
    _isInitialized = false;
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
            _rebaseStalePath(item, downloadDir.path);
            final dedupKey = _itemDedupKey(item);
            if (!seenPaths.add(dedupKey)) {
              continue;
            }

            final file = item.localFilePath.isNotEmpty ? File(item.localFilePath) : null;
            final exists = file != null && await file.exists();
            final diskBytes = _measureItemBytesOnDisk(item.localFilePath);
            if (item.status == DownloadStatus.queued || item.status == DownloadStatus.downloading) {
              item.status = DownloadStatus.paused;
              item.waitingForNetwork = item.partUrl.isNotEmpty;
              item.error = item.partUrl.isNotEmpty ? '下載中斷，連線恢復後將自動續傳' : null;
              item.downloadedBytes = diskBytes;
              _items[_buildKey(item.episodeId, item.partLabel)] = item;
            } else if (item.status == DownloadStatus.failed || item.status == DownloadStatus.paused) {
              item.downloadedBytes = diskBytes;
              _items[_buildKey(item.episodeId, item.partLabel)] = item;
            } else if (exists) {
              final len = await file.length();
              if (len <= 0) continue;
              if (isHlsPlaylistFile(file)) {
                // An HLS stream whose URL lacked `.m3u8` was saved as its
                // playlist text: it cannot play offline, so offer a re-download.
                item.status = DownloadStatus.failed;
                item.downloadedBytes = 0;
                item.error = '下載內容不完整（僅存到串流清單），請重新下載';
                _items[_buildKey(item.episodeId, item.partLabel)] = item;
                continue;
              }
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
      _deduplicateItems();

      // 3. Immediately persist clean, deduplicated manifest to disk
      await _saveManifest();

      _isInitialized = true;
      notifyListeners();

      if (waitingForNetworkDownloads.isNotEmpty && await isNetworkAvailable()) {
        _scheduleNetworkAutoResume();
      }
    } catch (e) {
      debugPrint('DownloadManager init error: $e');
      _isInitialized = true;
    }
  }

  /// iOS moves the app's data container (new UUID in the path) when the IPA
  /// is reinstalled or updated, so absolute paths saved in the manifest go
  /// stale. When the saved path is gone but a file with the same name sits in
  /// the current download directory, point the item at it.
  void _rebaseStalePath(DownloadItem item, String downloadDirPath) {
    final path = item.localFilePath;
    if (path.isEmpty) return;
    if (File(path).existsSync() || Directory('$path.hls_parts').existsSync()) return;
    final name = path.split(RegExp(r'[/\\]')).last;
    if (name.isEmpty) return;
    final candidate = '$downloadDirPath${Platform.pathSeparator}$name';
    if (candidate == path) return;
    if (File(candidate).existsSync() || Directory('$candidate.hls_parts').existsSync()) {
      item.localFilePath = candidate;
    }
  }

  /// Scans download directory to register any video files on disk
  Future<void> _scanDirectoryForFiles(Directory downloadDir) async {
    try {
      final entities = downloadDir.listSync();
      for (final entity in entities) {
        if (entity is File && (entity.path.endsWith('.mp4') || entity.path.endsWith('.ts'))) {
          // Skip files with in-progress HLS/temp artifacts so partial downloads aren't marked completed
          if (File('${entity.path}.tmp').existsSync() ||
              Directory('${entity.path}.hls_parts').existsSync()) {
            continue;
          }

          final isTs = entity.path.endsWith('.ts');
          final ext = isTs ? '.ts' : '.mp4';
          final fileName = entity.uri.pathSegments.last;
          final fileSize = entity.lengthSync();
          if (fileSize <= 0) continue;

          // Parse pattern: ({showId}_)?{date}_{sanitizedTitle}_{partLabel}.mp4/.ts
          final matchWithShow = RegExp(
                  r'^([a-z][a-z0-9_]*)_([0-9]{4}-[0-9]{2}-[0-9]{2})_(.+)_(Part[\s_]*\d+)\.(?:mp4|ts)$',
                  caseSensitive: false)
              .firstMatch(fileName);
          final matchWithoutShow = RegExp(
                  r'^([0-9]{4}-[0-9]{2}-[0-9]{2})_(.+)_(Part[\s_]*\d+)\.(?:mp4|ts)$',
                  caseSensitive: false)
              .firstMatch(fileName);

          String showId = '';
          String date = '';
          String title = fileName.replaceAll(ext, '');
          String partLabel = 'Part 1';

          if (matchWithShow != null) {
            showId = matchWithShow.group(1) ?? '';
            date = matchWithShow.group(2) ?? '';
            title = (matchWithShow.group(3) ?? '').replaceAll('_', ' ');
            partLabel = normalizePartLabel((matchWithShow.group(4) ?? 'Part 1').replaceAll('_', ' '));
          } else if (matchWithoutShow != null) {
            date = matchWithoutShow.group(1) ?? '';
            title = (matchWithoutShow.group(2) ?? '').replaceAll('_', ' ');
            partLabel = normalizePartLabel((matchWithoutShow.group(3) ?? 'Part 1').replaceAll('_', ' '));
            showId = CatalogParser.detectShowId(title);
          } else if (isTs &&
              (fileName.startsWith('dbku_') ||
                  fileName.startsWith('kubb_') ||
                  fileName.startsWith('xbtv_') ||
                  fileName.startsWith('nunuyy_') ||
                  fileName.startsWith('nnvod_') ||
                  fileName.startsWith('huarenok_') ||
                  fileName.startsWith('hrok_') ||
                  fileName.startsWith('kkys20_') ||
                  fileName.startsWith('kkys_') ||
                    fileName.startsWith('girigiri_') ||
                    fileName.startsWith('giri_') ||
                    fileName.startsWith('kazumi_') ||
                    fileName.startsWith('kzmi_') ||
                    fileName.startsWith('xifanacg_') ||
                    fileName.startsWith('xfan_'))) {
            showId = fileName.startsWith('kubb_')
                ? 'kubb'
                : (fileName.startsWith('xbtv_')
                    ? 'xiaobao'
                    : ((fileName.startsWith('nunuyy_') || fileName.startsWith('nnvod_'))
                        ? 'nunuyy'
                        : ((fileName.startsWith('huarenok_') || fileName.startsWith('hrok_'))
                            ? 'huarenok'
                            : ((fileName.startsWith('kkys20_') || fileName.startsWith('kkys_'))
                                ? 'kkys20'
                                : ((fileName.startsWith('girigiri_') || fileName.startsWith('giri_'))
                                    ? 'girigiri'
                                    : ((fileName.startsWith('kazumi_') || fileName.startsWith('kzmi_'))
                                        ? 'kazumi'
                                        : ((fileName.startsWith('xifanacg_') || fileName.startsWith('xfan_'))
                                            ? 'xifanacg'
                                            : 'dbku')))))));
            final stem = fileName.substring(0, fileName.length - 3);
            final parts = stem.split('_');
            if (parts.length >= 3) {
              date = parts[1];
              partLabel = normalizePartLabel(parts.last);
              title = parts.sublist(2, parts.length - 1).join(' ');
            }
          }

          final showName = CatalogParser.detectShowName('$title $showId');

          // Check if already registered by localFilePath or showId+date+part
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
          final isPlaylist = isHlsPlaylistFile(entity);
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
            status: isPlaylist ? DownloadStatus.failed : DownloadStatus.completed,
            error: isPlaylist ? '下載內容不完整（僅存到串流清單），請重新下載' : null,
          );

          _items[_buildKey(epId, partLabel)] = item;
        }
      }
      _deduplicateItems();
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
            item.status == DownloadStatus.paused ||
            item.status == DownloadStatus.downloading ||
            item.status == DownloadStatus.queued) {
          final dedupKey = _itemDedupKey(item);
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

  /// Measures bytes already downloaded on disk for [localFilePath], including
  /// `.hls_parts` segments when an HLS download is paused or interrupted.
  int _measureItemBytesOnDisk(String localFilePath) {
    if (localFilePath.isEmpty) return 0;
    try {
      final file = File(localFilePath);
      if (file.existsSync()) {
        final len = file.lengthSync();
        if (len > 0) return len;
      }
      final partsDir = Directory('$localFilePath.hls_parts');
      if (partsDir.existsSync()) {
        int sum = 0;
        for (final entity in partsDir.listSync()) {
          if (entity is File) {
            sum += entity.lengthSync();
          }
        }
        return sum;
      }
    } catch (_) {}
    return 0;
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

    if (pendingDownloads.isNotEmpty) {
      await pauseAllDownloads();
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

      // Migrate any partial HLS segment cache alongside the item
      final oldPartsDir = Directory('${oldFile.path}.hls_parts');
      if (await oldPartsDir.exists()) {
        try {
          final newPartsDir = Directory('$newFilePath.hls_parts');
          if (!await newPartsDir.exists()) {
            await newPartsDir.create(recursive: true);
          }
          for (final entity in oldPartsDir.listSync()) {
            if (entity is File) {
              final segName = entity.uri.pathSegments.isNotEmpty
                  ? entity.uri.pathSegments.last
                  : entity.path.split(Platform.pathSeparator).last;
              final destSeg = File('${newPartsDir.path}/$segName');
              if (!await destSeg.exists() || await destSeg.length() != await entity.length()) {
                await entity.copy(destSeg.path);
              }
            }
          }
          _deleteDirQuietly(oldPartsDir);
        } catch (e) {
          debugPrint('Error migrating HLS parts ${oldPartsDir.path}: $e');
        }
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

  bool isPaused(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    return item?.status == DownloadStatus.paused;
  }

  bool isWaitingForNetwork(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    return item?.status == DownloadStatus.paused && (item?.waitingForNetwork ?? false);
  }

  bool isHardFailed(String episodeId, String partLabel, {String? showId, String? title}) {
    final item = _findItem(episodeId, partLabel, showId: showId, title: title);
    return item?.status == DownloadStatus.failed;
  }

  /// Returns all tracked [DownloadItem]s belonging to [episode] (completed, downloading, queued, failed, paused),
  /// deduplicated by file path / normalized part label and ordered cleanly by [episode.parts] / part number.
  List<DownloadItem> getItemsForEpisode(CatalogEpisode episode) {
    final showId = episode.showId.isNotEmpty
        ? episode.showId
        : CatalogParser.detectShowId('${episode.title} ${episode.id}');
    final seenItems = <DownloadItem>{};
    final seenSlots = <String>{};
    final result = <DownloadItem>[];

    void tryAdd(DownloadItem item) {
      if (item.status == DownloadStatus.idle) return;
      final normSlot = normalizePartLabel(item.partLabel).toLowerCase();
      final pathKey = item.localFilePath;
      if (pathKey.isNotEmpty && seenSlots.contains('path::$pathKey')) return;
      if (seenSlots.contains('part::$normSlot')) return;
      if (seenItems.add(item)) {
        if (pathKey.isNotEmpty) seenSlots.add('path::$pathKey');
        seenSlots.add('part::$normSlot');
        result.add(item);
      }
    }

    for (final part in episode.parts) {
      final item = _findItem(
        episode.id,
        part.label,
        showId: showId,
        date: episode.date,
        title: episode.title,
      );
      if (item != null) {
        tryAdd(item);
      }
    }

    final normEpId = _normalizeId(episode.id);
    final isPortalEp = _isPortalSource(showId, episode.id);
    var epDate = episode.date.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(epDate)) {
      final m = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch('${episode.title} ${episode.id}');
      if (m != null) epDate = m.group(0)!;
    }
    final hasCalendarDate = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(epDate);
    final orphans = <DownloadItem>[];
    for (final it in _items.values) {
      if (it.status == DownloadStatus.idle) continue;
      final sameId = _normalizeId(it.episodeId) == normEpId || it.episodeId == episode.id;
      final itShowId = it.showId.isNotEmpty
          ? it.showId
          : CatalogParser.detectShowId('${it.episodeTitle} ${it.episodeId} ${it.localFilePath}');
      var itDate = it.date.trim();
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(itDate)) {
        final m = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch('${it.episodeTitle} ${it.episodeId} ${it.localFilePath}');
        if (m != null) itDate = m.group(0)!;
      }
      final sameShowDate = !isPortalEp &&
          !_isPortalSource(itShowId, it.episodeId) &&
          showId.isNotEmpty &&
          itShowId == showId &&
          hasCalendarDate &&
          itDate == epDate;
      if (sameId || sameShowDate) {
        orphans.add(it);
      }
    }
    orphans.sort((a, b) => comparePartLabels(a.partLabel, b.partLabel));
    for (final it in orphans) {
      tryAdd(it);
    }
    if (episode.parts.isEmpty) {
      result.sort((a, b) => comparePartLabels(a.partLabel, b.partLabel));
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
    final normalizedPart = normalizePartLabel(partLabel);
    final item = _findItem(episodeId, normalizedPart, showId: showId, title: title);
    final key = _buildKey(episodeId, normalizedPart);
    _cancelActiveKey(key);
    if (item != null) {
      final itemKey = _buildKey(item.episodeId, item.partLabel);
      if (itemKey != key) {
        _cancelActiveKey(itemKey);
      }
      if (item.status == DownloadStatus.downloading || item.status == DownloadStatus.queued) {
        item.status = DownloadStatus.paused;
        item.waitingForNetwork = false;
        item.error = null;
        item.speedBytesPerSec = 0;
        unawaited(_saveManifest());
        notifyListeners();
      }
    }
  }

  Future<void> pauseDownload(DownloadItem item) async {
    cancelDownload(
      item.episodeId,
      item.partLabel,
      showId: item.showId,
      title: item.episodeTitle,
    );
    item.waitingForNetwork = false;
    item.error = null;
    if (item.status == DownloadStatus.downloading || item.status == DownloadStatus.queued) {
      item.status = DownloadStatus.paused;
      item.speedBytesPerSec = 0;
    }
    await _saveManifest();
    notifyListeners();
  }

  /// Pauses all active and queued downloads (optionally scoped by [filter])
  /// and persists the manifest once. Returns the number of items paused.
  Future<int> pauseAllDownloads({bool Function(DownloadItem)? filter}) async {
    int pausedCount = 0;
    final seen = <DownloadItem>{};
    for (final entry in _items.entries.toList()) {
      final item = entry.value;
      if (!seen.add(item)) continue;
      if (filter != null && !filter(item)) continue;
      if (item.status == DownloadStatus.downloading || item.status == DownloadStatus.queued) {
        _cancelActiveKey(entry.key);
        _cancelActiveKey(_buildKey(item.episodeId, item.partLabel));
        item.status = DownloadStatus.paused;
        item.waitingForNetwork = false;
        item.error = null;
        item.speedBytesPerSec = 0.0;
        pausedCount++;
      }
    }
    if (pausedCount > 0) {
      await _saveManifest();
      notifyListeners();
    }
    return pausedCount;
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

  /// True when [file] holds an HLS playlist (text) instead of video data.
  static bool isHlsPlaylistFile(File file) {
    try {
      if (!file.existsSync() || file.lengthSync() > 4 * 1024 * 1024) return false;
      final raf = file.openSync(mode: FileMode.read);
      try {
        final head = String.fromCharCodes(raf.readSync(64));
        return head.replaceFirst('\uFEFF', '').trimLeft().startsWith('#EXTM3U');
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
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
            head.startsWith('#extm3u') ||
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

  bool _isNetworkError(Object? err) {
    if (err == null) return false;
    if (err is TimeoutException || err is SocketException || err is HttpException) {
      return true;
    }
    final s = err.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('timeoutexception') ||
        s.contains('handshakeexception') ||
        s.contains('failed host lookup') ||
        s.contains('connection closed') ||
        s.contains('connection reset') ||
        s.contains('network is unreachable');
  }

  void _rekeyItem(DownloadItem item, String newKey) {
    final keysToDrop = <String>[];
    _items.forEach((k, v) {
      if (identical(v, item) && k != newKey) {
        keysToDrop.add(k);
      }
    });
    for (final k in keysToDrop) {
      _items.remove(k);
    }
    _items[newKey] = item;
  }

  String _resolveTargetPath(CatalogEpisode episode, CatalogPart part, {required String showId}) {
    final sanitizedTitle = episode.title
        .replaceAll(RegExp(r'[\\/:*?"<>| ]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final normalizedPart = normalizePartLabel(part.label);
    final sanitizedPart = normalizedPart.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final showPrefix = showId.isNotEmpty ? '${showId}_' : '';
    final isHlsHint = showId == 'dbku' ||
        showId == 'kubb' ||
        showId == 'xiaobao' ||
        showId == 'nunuyy' ||
        showId == 'huarenok' ||
        showId == 'kkys20' ||
        showId == 'girigiri' ||
        part.url.contains('dbku.tv') ||
        part.url.contains('dbkk.cc') ||
        part.url.contains('kubb.tv') ||
        XiaobaoService.isPortalUrl(part.url) ||
        part.url.contains('nunuyy') ||
        part.url.contains('huarenok') ||
        part.url.contains('huavod') ||
        part.url.contains('kkys20') ||
        part.url.contains('girigirilove') ||
        part.url.toLowerCase().contains('.m3u8') ||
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
    final normalizedPartLabel = normalizePartLabel(part.label);
    // Synchronous mutex to prevent race condition from double-tapping or multiple triggers
    final startLockKey = '${episode.date}_${episode.id}_$normalizedPartLabel';
    if (_inFlightStarts.contains(startLockKey)) {
      debugPrint('startDownload already in flight for $startLockKey');
      return false;
    }
    _inFlightStarts.add(startLockKey);

    final key = _buildKey(episode.id, normalizedPartLabel);
    var activeKey = key;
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
        normalizedPartLabel,
        showId: showId,
        localFilePath: targetPath,
        date: episode.date,
        title: episode.title,
      );
      if (existingItem != null &&
          existingItem.localFilePath.isNotEmpty &&
          existingItem.localFilePath != targetPath &&
          File(existingItem.localFilePath).existsSync()) {
        targetPath = existingItem.localFilePath;
        targetFile = File(targetPath);
      }

      if (isDownloaded(episode.id, normalizedPartLabel, showId: showId, title: episode.title) ||
          (existingItem != null && existingItem.status == DownloadStatus.completed && targetFile.existsSync()) ||
          (targetFile.existsSync() && targetFile.lengthSync() > 1024 * 1024 && existingItem?.status == DownloadStatus.completed)) {
        debugPrint('Episode ${episode.title} - $normalizedPartLabel is already downloaded.');
        if (existingItem != null) {
          existingItem.status = DownloadStatus.completed;
          existingItem.waitingForNetwork = false;
          existingItem.error = null;
          if (part.url.isNotEmpty && existingItem.partUrl.isEmpty) {
            existingItem.partUrl = part.url;
          }
          _rekeyItem(existingItem, key);
          await _saveManifest();
          notifyListeners();
        }
        return true;
      }

      if (isDownloading(episode.id, normalizedPartLabel, showId: showId, title: episode.title)) {
        debugPrint('Already downloading: ${episode.id} - $normalizedPartLabel');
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
          partLabel: normalizedPartLabel,
          partUrl: part.url,
          localFilePath: targetPath,
          poster: epPoster,
          date: episode.date,
          downloadedBytes: existingBytes,
          status: DownloadStatus.downloading,
          waitingForNetwork: false,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        _items[key] = downloadItem;
      } else {
        if (!downloadItem.episodeId.startsWith('http') && episode.id.startsWith('http')) {
          downloadItem.episodeId = episode.id;
        }
        if (episode.title.isNotEmpty) downloadItem.episodeTitle = episode.title;
        if (showId.isNotEmpty) downloadItem.showId = showId;
        if (showName.isNotEmpty) downloadItem.showName = showName;
        if (part.url.isNotEmpty) downloadItem.partUrl = part.url;
        if (episode.date.isNotEmpty && downloadItem.date.isEmpty) downloadItem.date = episode.date;
        if (epPoster.isNotEmpty) downloadItem.poster = epPoster;
        downloadItem.partLabel = normalizedPartLabel;
        downloadItem.localFilePath = targetPath;
        downloadItem.status = DownloadStatus.downloading;
        downloadItem.waitingForNetwork = false;
        downloadItem.downloadedBytes = existingBytes;
        downloadItem.error = null;
        downloadItem.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
        _rekeyItem(downloadItem, _buildKey(downloadItem.episodeId, normalizedPartLabel));
      }
      activeKey = _buildKey(downloadItem.episodeId, normalizedPartLabel);
      final DownloadItem currentItem = downloadItem;
      _queuedKeys.remove(key);
      _queuedKeys.remove(activeKey);
      _activeCancelTokens[activeKey] = cancelToken;
      if (key != activeKey) _activeCancelTokens[key] = cancelToken;
      _ensureNotificationRequestedForDownloads();
      await _saveManifest();
      notifyListeners();

      const int maxAttempts = 3;
      Object? lastError;

      for (int attempt = 1; attempt <= maxAttempts; attempt++) {
        if (cancelToken.isCancelled || currentItem.status == DownloadStatus.paused) {
          return false;
        }

        final activeClient = client ?? http.Client();
        _activeClients[activeKey] = activeClient;
        IOSink? sink;

        try {
          // 1. Resolve live direct MP4/HLS stream URL (fresh resolve on retry handles expired CDN tokens)
          String? streamUrl;
          Object? resolveError;
          if (part.url.isNotEmpty) {
            try {
              if (part.url.contains('kubb.tv/play/')) {
                streamUrl = await KubbService(client: activeClient).fetchPlayStreamUrl(part.url);
              } else if (XiaobaoService.isPlayUrl(part.url)) {
                streamUrl = await XiaobaoService(client: activeClient).fetchPlayStreamUrl(part.url);
              } else if (part.url.contains('nunuyy') && part.url.contains('/nnvod/')) {
                streamUrl = await NunuyyService(client: activeClient).fetchPlayStreamUrl(part.url);
              } else if ((part.url.contains('huarenok') || part.url.contains('huavod')) &&
                  part.url.contains('/vodplay/')) {
                streamUrl = await HuarenokService(client: activeClient).fetchPlayStreamUrl(part.url);
              } else if (part.url.contains('kkys20.com') && part.url.contains('/play/')) {
                streamUrl = await Kkys20Service(client: activeClient).resolvePlayableStream(part.url);
              } else if (KazumiService.isKazumiPlayUrl(part.url)) {
                streamUrl = await KazumiService(client: activeClient).resolvePlayStreamUrl(part.url);
              } else if (part.url.toLowerCase().contains('.m3u8') ||
                  part.url.toLowerCase().contains('.mp4') ||
                  part.url.contains('girigirilove')) {
                streamUrl = part.url;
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
                  streamUrl = await CatalogParser.resolveStreamFromHtml(
                    res.body,
                    part.url,
                    client: activeClient,
                  );
                }
              }
            } catch (err) {
              resolveError = err;
            }
          }

          if (streamUrl == null || streamUrl.isEmpty) {
            if (part.streamUrl.isNotEmpty) {
              streamUrl = part.streamUrl;
            } else if (part.fallbackStreamUrl.isNotEmpty) {
              streamUrl = part.fallbackStreamUrl;
            }
          }

          if (streamUrl == null || streamUrl.isEmpty) {
            if (resolveError != null) {
              throw resolveError;
            }
            throw Exception('無法取得下載串流位址');
          }

          final isKubbStream = showId == 'kubb' ||
              part.url.contains('kubb.tv') ||
              streamUrl.contains('kubb.tv');
          final isXiaobaoStream = showId == 'xiaobao' ||
              XiaobaoService.isPortalUrl(part.url) ||
              XiaobaoService.isPortalUrl(streamUrl);
          final isNunuyyStream = showId == 'nunuyy' ||
              part.url.contains('nunuyy') ||
              streamUrl.contains('nunuyy');
          final isHuarenokStream = showId == 'huarenok' ||
              part.url.contains('huarenok') ||
              part.url.contains('huavod') ||
              streamUrl.contains('huavod') ||
              streamUrl.contains('okhuaren');
          final isKkys20Stream = showId == 'kkys20' ||
              part.url.contains('kkys20') ||
              streamUrl.contains('kkys20');
          final isGirigiriStream = showId == 'girigiri' ||
              part.url.contains('girigirilove') ||
              streamUrl.contains('girigirilove');
          final isMoonciStream = part.url.startsWith('moonci:') ||
              streamUrl.contains('moonci.com');
          final isXifanStream = showId == 'xifanacg' ||
              part.url.startsWith('xifan:') ||
              streamUrl.contains('xifanacg') ||
              streamUrl.contains('moedot.net') ||
              streamUrl.contains('xfvod.pro');
          final isMoedotCdn = streamUrl.contains('moedot.net');
          final isDbkkStream = part.url.contains('dbkk.cc') ||
              streamUrl.contains('dbkk.cc');
          final isDubokuStream = isDbkkStream ||
              showId == 'dbku' ||
              part.url.contains('dbku.tv') ||
              streamUrl.contains('dbokutv.com') ||
              streamUrl.contains('dbku.tv');
          final streamReferer = isKubbStream
              ? 'https://www.kubb.tv/'
              : (isXiaobaoStream
                  ? '${XiaobaoService.baseUrl}/'
                  : (isNunuyyStream
                      ? 'https://www.nunuyy5.com/'
                      : (isHuarenokStream
                          ? 'https://huavod.com/'
                          : (isKkys20Stream
                              ? Kkys20Service.detailUrl(
                                  Kkys20Service.extractVodId(part.url),
                                )
                              : (isXifanStream
                                  ? (isMoedotCdn ? '' : 'https://next.xifanacg.com/')
                                  : (isMoonciStream
                                      ? 'https://www.moonci.com/'
                                      : (isGirigiriStream
                                          ? 'https://ani.girigirilove.com/'
                                          : (isDbkkStream
                                              ? 'https://www.dbkk.cc/'
                                              : (isDubokuStream ? 'https://www.dbku.tv/' : 'https://srgoideas.com/')))))))));
          final streamHeaders = {
            if (streamReferer.isNotEmpty) 'Referer': streamReferer,
            if (isKubbStream) 'Origin': 'https://www.kubb.tv',
            if (isKkys20Stream) 'Origin': 'https://www.kkys20.com',
            if (isMoonciStream && !isXifanStream) 'Origin': 'https://www.moonci.com',
            if (isGirigiriStream && !isXifanStream) 'Origin': 'https://ani.girigirilove.com',
            if (isXifanStream && !isMoedotCdn) 'Origin': 'https://next.xifanacg.com',
            'User-Agent': 'Mozilla/5.0 (Linux; Android 14; sdk_gphone64_x86_64)',
          };

          // Some sources serve HLS from URLs without a `.m3u8` suffix; those
          // are detected below (by Content-Type or by the downloaded bytes)
          // and routed here too, so the saved file is real video rather than
          // a playlist that still points at the remote server.
          final resolvedStreamUrl = streamUrl;
          Future<bool> downloadAsHls() async {
            if (targetPath.endsWith('.mp4')) {
              targetPath = targetPath.replaceFirst(RegExp(r'\.mp4$'), '.ts');
              targetFile = File(targetPath);
              currentItem.localFilePath = targetPath;
            }
            final hlsOk = await _downloadHlsStream(
              client: activeClient,
              key: activeKey,
              cancelToken: cancelToken,
              playlistUrl: resolvedStreamUrl,
              headers: streamHeaders,
              targetFile: targetFile,
              currentItem: currentItem,
              maxBytes: maxBytes,
            );
            _activeClients.remove(activeKey);
            if (_activeCancelTokens[activeKey] == cancelToken) {
              _activeCancelTokens.remove(activeKey);
            }
            if (_activeCancelTokens[key] == cancelToken) {
              _activeCancelTokens.remove(key);
            }
            if (client == null) {
              activeClient.close();
            }
            return hlsOk;
          }

          if (streamUrl.toLowerCase().contains('.m3u8')) {
            return await downloadAsHls();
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

          final contentType = (streamedResponse.headers['content-type'] ?? '').toLowerCase();
          if (contentType.contains('mpegurl')) {
            await streamedResponse.stream.drain<void>().catchError((_) {});
            _deleteFileQuietly(targetFile);
            return await downloadAsHls();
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

          // Idle timeout: a socket can stall silently (e.g. after iOS suspends
          // the app) and would otherwise hang the download forever.
          subscription = streamedResponse.stream.timeout(const Duration(seconds: 45)).listen(
            (chunk) {
              if (cancelToken.isCancelled ||
                  currentItem.status == DownloadStatus.paused ||
                  !identical(_items[activeKey], currentItem)) {
                subscription.cancel();
                if (!completer.isCompleted) completer.complete();
                return;
              }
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

          cancelToken.setOnCancel(() {
            unawaited(subscription.cancel());
            if (!completer.isCompleted) completer.complete();
          });

          try {
            await completer.future;
          } finally {
            cancelToken.setOnCancel(null);
          }

          await sink.flush();
          await sink.close();
          sink = null;

          if (!cancelToken.isCancelled &&
              identical(_items[activeKey], currentItem) &&
              isHlsPlaylistFile(targetFile)) {
            _deleteFileQuietly(targetFile);
            return await downloadAsHls();
          }

          _activeClients.remove(activeKey);
          if (_activeCancelTokens[activeKey] == cancelToken) {
            _activeCancelTokens.remove(activeKey);
          }
          if (_activeCancelTokens[key] == cancelToken) {
            _activeCancelTokens.remove(key);
          }
          if (client == null) {
            activeClient.close();
          }

          if (cancelToken.isCancelled || !identical(_items[activeKey], currentItem)) {
            return false;
          }

          currentItem.downloadedBytes = received;
          if (currentItem.totalBytes <= 0 || received >= currentItem.totalBytes) {
            currentItem.totalBytes = received;
          }
          currentItem.speedBytesPerSec = 0.0;
          currentItem.error = null;
          currentItem.waitingForNetwork = false;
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
          _activeClients.remove(activeKey);
          if (client == null) {
            try {
              activeClient.close();
            } catch (_) {}
          }
          currentItem.speedBytesPerSec = 0.0;

          if (cancelToken.isCancelled || !identical(_items[activeKey], currentItem)) {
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
          identical(_items[activeKey], currentItem) &&
          currentItem.status != DownloadStatus.paused &&
          currentItem.status != DownloadStatus.completed) {
        final isNetworkErr = _isNetworkError(lastError);
        if (isNetworkErr) {
          currentItem.status = DownloadStatus.paused;
          currentItem.waitingForNetwork = true;
          currentItem.error = '網路連線中斷，連線恢復後將自動續傳';
        } else {
          currentItem.status = DownloadStatus.failed;
          currentItem.waitingForNetwork = false;
          currentItem.error = _formatDownloadError(lastError ?? Exception('未知錯誤'));
        }
        currentItem.downloadedBytes = _measureItemBytesOnDisk(currentItem.localFilePath);
        await _saveManifest();
        notifyListeners();
      }
      return false;
    } finally {
      if (_activeCancelTokens[activeKey] == cancelToken) {
        _activeCancelTokens.remove(activeKey);
      }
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
    // Segment paths resolve against the URL the playlist was finally served
    // from: kkys20's svip.xgplay20.com redirects to another host whose
    // root-relative `/redirect/...` segments 404 on the original one.
    var fetched = await fetchCompletePlaylist(client, mediaUri, headers);
    var playlistBody = fetched.body;
    mediaUri = fetched.uri;
    if (cancelToken.isCancelled || !identical(_items[key], currentItem)) {
      return false;
    }

    var playlist = DubokuService.parseHlsPlaylist(playlistBody, mediaUri);
    if (playlist.isMaster && playlist.variants.isNotEmpty) {
      mediaUri = Uri.parse(playlist.variants.first.url);
      fetched = await fetchCompletePlaylist(client, mediaUri, headers);
      playlistBody = fetched.body;
      mediaUri = fetched.uri;
      if (cancelToken.isCancelled || !identical(_items[key], currentItem)) {
        return false;
      }
      playlist = DubokuService.parseHlsPlaylist(playlistBody, mediaUri);
    }

    if (!playlistBody.trimLeft().startsWith('#EXTM3U')) {
      throw Exception('無效的 HLS 串流清單');
    }
    if (playlist.hasUnsupportedEncryption) {
      throw Exception('目前不支援加密 HLS 串流下載');
    }
    if (playlistBody.contains('#EXT-X-MAP:') || playlistBody.contains('#EXT-X-BYTERANGE:')) {
      throw Exception('目前不支援此 HLS 分段格式的離線下載');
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
          if (bytes.isEmpty) {
            throw Exception('下載到空白 HLS 分段');
          }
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
    currentItem.waitingForNetwork = false;
    currentItem.status = DownloadStatus.completed;
    await _saveManifest();
    notifyListeners();
    return true;
  }

  /// Fetches an HLS playlist, retrying when the server cuts the body short.
  ///
  /// kkys20's CDN (an ad-insertion proxy) usually closes the chunked response
  /// after ~140 KB, so most requests return only the start of a long VOD
  /// playlist. Downloading that would save a fraction of the episode, so a
  /// truncated body is only accepted once it holds `#EXT-X-ENDLIST`.
  ///
  /// Returns the body and the final URL after redirects.
  @visibleForTesting
  static Future<({String body, Uri uri})> fetchCompletePlaylist(
    http.Client client,
    Uri uri,
    Map<String, String> headers, {
    int maxAttempts = 12,
  }) async {
    Object? lastTruncation;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final request = http.Request('GET', uri)..headers.addAll(headers);
      final res = await client.send(request).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        await res.stream.drain<void>().catchError((_) {});
        throw _DownloadHttpException(res.statusCode);
      }
      final bytes = <int>[];
      Object? truncation;
      try {
        await for (final chunk in res.stream.timeout(const Duration(seconds: 20))) {
          bytes.addAll(chunk);
        }
      } on http.ClientException catch (e) {
        truncation = e;
      } on HttpException catch (e) {
        truncation = e;
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      if (truncation == null || text.contains('#EXT-X-ENDLIST')) {
        final finalUri = res is http.BaseResponseWithUrl ? (res as http.BaseResponseWithUrl).url : uri;
        return (body: text, uri: finalUri);
      }
      lastTruncation = truncation;
      debugPrint('HLS playlist truncated (${bytes.length} bytes, attempt $attempt/$maxAttempts): $truncation');
    }
    throw Exception('HLS 播放清單下載不完整，請稍後重試 ($lastTruncation)');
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
      final normalizedPart = normalizePartLabel(part.label);
      final key = _buildKey(episode.id, normalizedPart);
      var targetPath = _resolveTargetPath(episode, part, showId: showId);

      final existingItem = _findItem(
        episode.id,
        normalizedPart,
        showId: showId,
        localFilePath: targetPath,
        date: episode.date,
        title: episode.title,
      );
      if (existingItem != null &&
          existingItem.localFilePath.isNotEmpty &&
          existingItem.localFilePath != targetPath &&
          (File(existingItem.localFilePath).existsSync() ||
              Directory('${existingItem.localFilePath}.hls_parts').existsSync())) {
        targetPath = existingItem.localFilePath;
      }
      final existingBytes = _measureItemBytesOnDisk(targetPath);

      final item = existingItem ??
          DownloadItem(
            episodeId: episode.id,
            episodeTitle: episode.title,
            showId: showId,
            showName: showName,
            partLabel: normalizedPart,
            partUrl: part.url,
            localFilePath: targetPath,
            poster: episode.poster.isNotEmpty ? episode.poster : episode.backdrop,
            date: episode.date,
          );
      if (!item.episodeId.startsWith('http') && episode.id.startsWith('http')) {
        item.episodeId = episode.id;
      }
      if (episode.title.isNotEmpty) item.episodeTitle = episode.title;
      if (showId.isNotEmpty) item.showId = showId;
      if (showName.isNotEmpty) item.showName = showName;
      if (part.url.isNotEmpty) item.partUrl = part.url;
      if (episode.date.isNotEmpty && item.date.isEmpty) item.date = episode.date;
      if (item.poster.isEmpty) {
        item.poster = episode.poster.isNotEmpty ? episode.poster : episode.backdrop;
      }
      item.partLabel = normalizedPart;
      item.localFilePath = targetPath;
      item.status = DownloadStatus.queued;
      item.waitingForNetwork = false;
      item.downloadedBytes = existingBytes;
      item.speedBytesPerSec = 0.0;
      item.error = null;
      item.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
      _rekeyItem(item, key);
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
        final normalizedPart = normalizePartLabel(part.label);
        final key = _buildKey(episode.id, normalizedPart);
        if (!_queuedKeys.remove(key)) {
          continue;
        }
        final item = _findItem(episode.id, normalizedPart, showId: showId, title: episode.title);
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

  /// Resumes a single paused or failed [DownloadItem].
  Future<bool> resumeDownload(
    DownloadItem item, {
    http.Client? client,
    Duration retryDelay = const Duration(milliseconds: 600),
  }) async {
    if (item.partUrl.isEmpty) return false;
    final ep = CatalogEpisode(
      id: item.episodeId,
      title: item.episodeTitle,
      date: item.date,
      url: item.partUrl,
      showId: item.showId,
      showName: item.showName,
      poster: item.poster,
      backdrop: item.poster,
      parts: [CatalogPart(label: item.partLabel, url: item.partUrl)],
    );
    return startDownload(
      ep,
      ep.parts.first,
      client: client,
      retryDelay: retryDelay,
    );
  }

  /// Resumes paused/failed downloads (either only items waiting for network, or all resumable items).
  Future<int> resumePendingDownloads({
    bool networkOnly = false,
    bool Function(DownloadItem)? filter,
    http.Client? client,
    Duration retryDelay = const Duration(milliseconds: 600),
  }) async {
    await init();
    final candidates = failedDownloads.where((it) {
      if (it.partUrl.isEmpty) return false;
      if (filter != null && !filter(it)) return false;
      if (networkOnly) {
        return it.waitingForNetwork ||
            (it.status == DownloadStatus.failed &&
                (it.error?.contains('網路') == true || it.error?.contains('逾時') == true));
      }
      return it.status == DownloadStatus.paused || it.status == DownloadStatus.failed;
    }).toList();

    if (candidates.isEmpty) return 0;

    candidates.sort((a, b) {
      final cmpKey = canonicalGroupKeyForItem(a).compareTo(canonicalGroupKeyForItem(b));
      if (cmpKey != 0) return cmpKey;
      return comparePartLabels(a.partLabel, b.partLabel);
    });

    for (final it in candidates) {
      final key = _buildKey(it.episodeId, it.partLabel);
      it.status = DownloadStatus.queued;
      it.waitingForNetwork = false;
      it.error = null;
      it.speedBytesPerSec = 0.0;
      it.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
      _rekeyItem(it, key);
      _queuedKeys.add(key);
    }
    _ensureNotificationRequestedForDownloads();
    await _saveManifest();
    notifyListeners();

    int resumed = 0;
    int cursor = 0;
    final concurrency = candidates.length > 1 ? 2 : 1;
    Future<void> runWorker() async {
      while (cursor < candidates.length) {
        final it = candidates[cursor++];
        final key = _buildKey(it.episodeId, it.partLabel);
        if (!_queuedKeys.remove(key)) continue;
        if (it.status != DownloadStatus.queued) continue;
        final ok = await resumeDownload(it, client: client, retryDelay: retryDelay);
        if (ok) resumed++;
      }
    }

    await Future.wait(List.generate(concurrency, (_) => runWorker()));
    return resumed;
  }

  /// Invoked automatically when device connectivity is restored.
  Future<int> handleNetworkRestored({
    http.Client? client,
    Duration retryDelay = const Duration(milliseconds: 600),
  }) async {
    if (_isResumingNetwork) return 0;
    _isResumingNetwork = true;
    try {
      return await resumePendingDownloads(
        networkOnly: true,
        client: client,
        retryDelay: retryDelay,
      );
    } finally {
      _isResumingNetwork = false;
    }
  }

  @visibleForTesting
  Future<int> handleNetworkRestoredForTesting({
    http.Client? client,
    Duration retryDelay = Duration.zero,
  }) =>
      handleNetworkRestored(client: client, retryDelay: retryDelay);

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
        if (seen.add(_itemDedupKey(item))) {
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
