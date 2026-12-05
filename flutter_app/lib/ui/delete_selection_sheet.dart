import 'package:flutter/material.dart';
import '../services/download_manager.dart';
import 'app_tokens.dart';

String _deleteItemKey(DownloadItem item) => '${item.episodeId}::${item.partLabel}';

/// Shows a bottom sheet listing all deletable items (completed, downloading, queued, paused, failed)
/// so the user can choose specific episodes/parts to stop and delete in one atomic operation.
/// Returns freed disk bytes if items were deleted, or `null` if dismissed.
Future<int?> showDeleteDownloadsSheet({
  required BuildContext context,
  required DownloadManager downloadManager,
  required List<DownloadItem> items,
  String title = '選擇要刪除的集數',
  String? subtitle,
  bool showEpisodeTitle = false,
}) async {
  final rootMessenger = ScaffoldMessenger.maybeOf(context);
  final seen = <String>{};
  final initialItems = <DownloadItem>[];
  for (final it in items) {
    final k = _deleteItemKey(it);
    if (seen.add(k)) {
      initialItems.add(it);
    }
  }
  if (initialItems.isEmpty) return 0;

  final selectedKeys = <String>{for (final it in initialItems) _deleteItemKey(it)};

  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surfaceOverlay,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return ListenableBuilder(
            listenable: downloadManager,
            builder: (_, _) {
              AppColors.watch(sheetCtx);

              final currentItems = <DownloadItem>[];
              for (final orig in initialItems) {
                final live = downloadManager.getItem(
                  orig.episodeId,
                  orig.partLabel,
                  showId: orig.showId,
                  title: orig.episodeTitle,
                );
                if (live != null && live.status != DownloadStatus.idle) {
                  currentItems.add(live);
                }
              }

              final currentKeySet = currentItems.map(_deleteItemKey).toSet();
              selectedKeys.removeWhere((k) => !currentKeySet.contains(k));

              final activeCount =
                  currentItems.where((e) => e.status == DownloadStatus.downloading).length;
              final queuedCount =
                  currentItems.where((e) => e.status == DownloadStatus.queued).length;
              final pausedCount =
                  currentItems.where((e) => e.status == DownloadStatus.paused).length;
              final hardFailedCount =
                  currentItems.where((e) => e.status == DownloadStatus.failed).length;
              final completedCount =
                  currentItems.where((e) => e.status == DownloadStatus.completed).length;

              final selectedItems = currentItems
                  .where((e) => selectedKeys.contains(_deleteItemKey(e)))
                  .toList();
              final hasActiveOrQueuedSelected = selectedItems.any(
                (e) =>
                    e.status == DownloadStatus.downloading ||
                    e.status == DownloadStatus.queued,
              );

              final statusParts = <String>[
                if (activeCount > 0) '$activeCount 下載中',
                if (queuedCount > 0) '$queuedCount 排隊中',
                if (pausedCount > 0) '$pausedCount 已暫停',
                if (hardFailedCount > 0) '$hardFailedCount 失敗',
                if (completedCount > 0) '$completedCount 已下載',
              ];
              final statusSummary = statusParts.isNotEmpty
                  ? '${subtitle != null && subtitle.isNotEmpty ? "$subtitle • " : ""}${statusParts.join(" · ")}'
                  : (subtitle ?? '共 ${currentItems.length} 個項目');

              final allSelected =
                  currentItems.isNotEmpty && selectedKeys.length == currentItems.length;

              return SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(sheetCtx).size.height * 0.78,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.md,
                          AppSpacing.sm,
                          AppSpacing.sm,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_sweep_rounded,
                              size: 22,
                              color: AppColors.accentForeground,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(title, style: AppType.title3Semibold),
                                  Text(
                                    statusSummary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppType.caption1Medium.copyWith(
                                      color: AppColors.textSecondary,
                                      fontFeatures: AppType.tabular,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              key: const Key('delete_sheet_toggle_all'),
                              onPressed: currentItems.isEmpty
                                  ? null
                                  : () {
                                      setSheetState(() {
                                        if (allSelected) {
                                          selectedKeys.clear();
                                        } else {
                                          selectedKeys
                                            ..clear()
                                            ..addAll(currentKeySet);
                                        }
                                      });
                                    },
                              child: Text(
                                allSelected ? '取消全選' : '全選',
                                style: AppType.caption1Semibold.copyWith(
                                  color: AppColors.accentForeground,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(Icons.close_rounded, color: AppColors.textSecondary),
                              onPressed: () => Navigator.of(ctx).pop(),
                            ),
                          ],
                        ),
                      ),
                      Divider(color: AppColors.borderSeparator, height: 1),
                      if (currentItems.length > 1 &&
                          (activeCount + queuedCount) > 0 &&
                          completedCount > 0)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.sm,
                            AppSpacing.lg,
                            0,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  ActionChip(
                                    label: Text(
                                      '僅選下載/排隊中 (${activeCount + queuedCount})',
                                      style: AppType.caption1Semibold,
                                    ),
                                    backgroundColor: AppColors.surfaceSecondary,
                                    side: BorderSide(color: AppColors.borderSubtle),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      setSheetState(() {
                                        selectedKeys
                                          ..clear()
                                          ..addAll(
                                            currentItems
                                                .where((e) =>
                                                    e.status == DownloadStatus.downloading ||
                                                    e.status == DownloadStatus.queued)
                                                .map(_deleteItemKey),
                                          );
                                      });
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  ActionChip(
                                    label: Text(
                                      '僅選已下載 ($completedCount)',
                                      style: AppType.caption1Semibold,
                                    ),
                                    backgroundColor: AppColors.surfaceSecondary,
                                    side: BorderSide(color: AppColors.borderSubtle),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      setSheetState(() {
                                        selectedKeys
                                          ..clear()
                                          ..addAll(
                                            currentItems
                                                .where((e) =>
                                                    e.status == DownloadStatus.completed)
                                                .map(_deleteItemKey),
                                          );
                                      });
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (currentItems.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.xl),
                          child: Text(
                            '目前沒有可刪除的下載項目',
                            style: AppType.body2Medium.copyWith(color: AppColors.textSecondary),
                          ),
                        )
                      else
                        Flexible(
                          child: ListView.builder(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.lg,
                              vertical: AppSpacing.sm,
                            ),
                            itemCount: currentItems.length,
                            itemBuilder: (context, idx) {
                              final it = currentItems[idx];
                              final k = _deleteItemKey(it);
                              final checked = selectedKeys.contains(k);
                              final isDownloading = it.status == DownloadStatus.downloading;
                              final isQueued = it.status == DownloadStatus.queued;
                              final isCompleted = it.status == DownloadStatus.completed;
                              final isFailed = it.status == DownloadStatus.failed ||
                                  it.status == DownloadStatus.paused;

                              final sizeLabel = it.downloadedBytes > 0
                                  ? ' • ${downloadManager.formatBytes(it.downloadedBytes)}'
                                  : '';
                              final String statusText;
                              final Color statusColor;
                              if (isDownloading) {
                                final pct = (it.progress * 100).toInt();
                                statusText = '下載中 $pct%$sizeLabel';
                                statusColor = AppColors.accentForeground;
                              } else if (isQueued) {
                                statusText = '排隊等待中 · 將停止並從佇列刪除';
                                statusColor = AppColors.warning;
                              } else if (isCompleted) {
                                statusText = '已下載至本機$sizeLabel';
                                statusColor = AppColors.success;
                              } else {
                                final prefix = it.status == DownloadStatus.paused
                                    ? (it.waitingForNetwork ? '等待網路續傳' : '已暫停')
                                    : '下載失敗';
                                statusText = '$prefix$sizeLabel';
                                statusColor = AppColors.warning;
                              }

                              final rowTitle = showEpisodeTitle &&
                                      it.episodeTitle.isNotEmpty &&
                                      it.episodeTitle != it.partLabel
                                  ? '${it.episodeTitle} · ${it.partLabel}'
                                  : it.partLabel;

                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Material(
                                    color: AppColors.surfaceSecondary,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(AppRadius.control),
                                      side: BorderSide(
                                        color: checked
                                            ? AppColors.accent
                                            : AppColors.borderSubtle,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: ListTile(
                                      dense: true,
                                      focusColor: AppColors.accent.withValues(alpha: 0.28),
                                      onFocusChange: (focused) {
                                        if (focused && Scrollable.maybeOf(context) != null) {
                                          Scrollable.ensureVisible(
                                            context,
                                            alignment: 0.35,
                                            duration: const Duration(milliseconds: 140),
                                          );
                                        }
                                      },
                                      onTap: () {
                                      setSheetState(() {
                                        if (checked) {
                                          selectedKeys.remove(k);
                                        } else {
                                          selectedKeys.add(k);
                                        }
                                      });
                                    },
                                    leading: Checkbox(
                                      value: checked,
                                      activeColor: AppColors.accent,
                                      onChanged: (val) {
                                        setSheetState(() {
                                          if (val == true) {
                                            selectedKeys.add(k);
                                          } else {
                                            selectedKeys.remove(k);
                                          }
                                        });
                                      },
                                    ),
                                    title: Text(
                                      rowTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.bodyMedium,
                                    ),
                                    subtitle: Text(
                                      statusText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.caption1Regular.copyWith(
                                        color: statusColor,
                                        fontFeatures: AppType.tabular,
                                      ),
                                    ),
                                    trailing: isDownloading
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              value: it.progress > 0 ? it.progress : null,
                                              color: AppColors.accent,
                                            ),
                                          )
                                        : (isQueued
                                            ? Icon(
                                                Icons.schedule_rounded,
                                                color: AppColors.warning,
                                                size: 18,
                                              )
                                            : (isCompleted
                                                ? Icon(
                                                    Icons.check_circle_rounded,
                                                    color: AppColors.success,
                                                    size: 18,
                                                  )
                                                : (isFailed
                                                    ? Icon(
                                                        it.status == DownloadStatus.paused
                                                            ? (it.waitingForNetwork
                                                                ? Icons.wifi_off_rounded
                                                                : Icons.pause_circle_outline_rounded)
                                                            : Icons.error_outline_rounded,
                                                        color: AppColors.warning,
                                                        size: 18,
                                                      )
                                                    : null))),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            key: const Key('delete_sheet_confirm_btn'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accent,
                              foregroundColor: AppColors.onAccent,
                              minimumSize: const Size(0, 46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppRadius.control),
                              ),
                            ),
                            icon: const Icon(Icons.delete_outline_rounded, size: 18),
                            label: Text(
                              selectedItems.isEmpty
                                  ? '請選擇要刪除的集數'
                                  : (hasActiveOrQueuedSelected
                                      ? '停止並刪除所選 (${selectedItems.length} 集)'
                                      : '刪除所選 (${selectedItems.length} 集)'),
                              style: AppType.bodyMedium.copyWith(color: AppColors.onAccent),
                            ),
                            onPressed: selectedItems.isEmpty
                                ? null
                                : () async {
                                    final count = selectedItems.length;
                                    final hadPending = hasActiveOrQueuedSelected;
                                    final freed = await downloadManager
                                        .deleteDownloadItems(selectedItems);
                                    if (ctx.mounted) {
                                      Navigator.of(ctx).pop(freed);
                                    }
                                    if (rootMessenger != null && rootMessenger.mounted) {
                                      rootMessenger.removeCurrentSnackBar();
                                      rootMessenger.showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            freed > 0
                                                ? '${hadPending ? "已停止並刪除" : "已刪除"} $count 個項目（釋出 ${downloadManager.formatBytes(freed)}）'
                                                : '${hadPending ? "已停止並移除" : "已清除"} $count 個下載項目',
                                          ),
                                        ),
                                      );
                                    }
                                  },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    },
  );
}

/// Shows a confirmation dialog before deleting or stopping a single download item
/// and displays a SnackBar reporting freed storage bytes.
Future<bool> confirmAndDeleteSingleDownload({
  required BuildContext context,
  required DownloadManager downloadManager,
  required String episodeId,
  required String partLabel,
  required String showId,
  required String episodeTitle,
  ScaffoldMessengerState? messenger,
}) async {
  final rootMessenger = messenger ?? ScaffoldMessenger.maybeOf(context);
  final item = downloadManager.getItem(
    episodeId,
    partLabel,
    showId: showId,
    title: episodeTitle,
  );
  final isDownloadingOrQueued = item?.status == DownloadStatus.downloading ||
      item?.status == DownloadStatus.queued;
  final isPaused = item?.status == DownloadStatus.paused;
  final isFailed = item?.status == DownloadStatus.failed;
  final actionVerb = isDownloadingOrQueued
      ? '停止並刪除下載'
      : (isPaused
          ? '刪除暫停下載與暫存'
          : (isFailed ? '刪除失敗紀錄與暫存' : '刪除離線檔案'));

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surfaceOverlay,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.modal),
        side: BorderSide(color: AppColors.borderSubtle, width: 1),
      ),
      title: Text(actionVerb, style: AppType.title3Semibold),
      content: Text(
        isDownloadingOrQueued
            ? '確定要停止下載「$partLabel」並刪除已下載的部分檔案與佇列紀錄嗎？'
            : '確定要刪除「$partLabel」的${(isPaused || isFailed) ? "暫存與下載紀錄" : "離線檔案"}嗎？',
        style: AppType.body2Medium.copyWith(color: AppColors.textSecondary, height: 1.4),
      ),
      actions: [
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.surfaceInteractive,
            foregroundColor: AppColors.textPrimary,
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.chip)),
          ),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.accentForeground,
            side: BorderSide(color: AppColors.accentForeground),
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.chip)),
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(
            isDownloadingOrQueued ? '停止並刪除' : '刪除',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );

  if (confirmed != true) return false;
  final freedBytes = await downloadManager.deleteDownload(
    episodeId,
    partLabel,
    showId: showId,
    title: episodeTitle,
  );
  if (rootMessenger != null && rootMessenger.mounted) {
    rootMessenger.removeCurrentSnackBar();
    rootMessenger.showSnackBar(
      SnackBar(
        content: Text(
          freedBytes > 0
              ? '已刪除 $partLabel（釋出 ${downloadManager.formatBytes(freedBytes)}）'
              : '已清除 $partLabel 下載紀錄',
        ),
      ),
    );
  }
  return true;
}
