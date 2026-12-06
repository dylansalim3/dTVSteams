import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../catalog/parser.dart';
import '../catalog/show_channel.dart';
import '../services/download_manager.dart';
import '../services/favorites_manager.dart';
import '../services/playback_history_manager.dart';
import '../services/tv_cast_service.dart';
import 'app_tokens.dart';
import 'downloads_screen.dart';
import 'player_screen.dart';
import 'send_to_tv_sheet.dart';
import 'share_dialog.dart';
import 'show_channel_icon.dart';
import 'tv_focus.dart';

export 'tv_episode_grid_card.dart';
export 'tv_focus.dart';

/// Segmented Single-Border Circular Progress Download Icon (3-piece pie border)
/// Slice 1 (Top-Right): Part 1
/// Slice 2 (Bottom):    Part 2
/// Slice 3 (Top-Left):  Part 3
class TripleCircleDownloadButton extends StatelessWidget {
  final CatalogEpisode episode;
  final DownloadManager downloadManager;
  final VoidCallback onTap;

  const TripleCircleDownloadButton({
    super.key,
    required this.episode,
    required this.downloadManager,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final parts = episode.parts;
    final totalParts = parts.isNotEmpty ? parts.length : 3;

    final progresses = <double>[];
    final isDownloadingList = <bool>[];
    final isDownloadedList = <bool>[];
    final isFailedList = <bool>[];
    bool anyHardFailed = false;
    bool anyWaitingNet = false;
    bool anyPaused = false;

    for (int i = 0; i < totalParts; i++) {
      if (i < parts.length) {
        final p = parts[i];
        final isDown = downloadManager.isDownloaded(episode.id, p.label,
            showId: episode.showId, title: episode.title);
        final isDl = downloadManager.isActiveOrQueued(episode.id, p.label,
            showId: episode.showId, title: episode.title);
        final isFail = !isDown &&
            !isDl &&
            downloadManager.isFailed(episode.id, p.label,
                showId: episode.showId, title: episode.title);
        final item = downloadManager.getItem(episode.id, p.label,
            showId: episode.showId, title: episode.title);
        if (isFail) {
          if (item?.status == DownloadStatus.paused && (item?.waitingForNetwork ?? false)) {
            anyWaitingNet = true;
          } else if (item?.status == DownloadStatus.paused) {
            anyPaused = true;
          } else {
            anyHardFailed = true;
          }
        }

        isDownloadedList.add(isDown);
        isDownloadingList.add(isDl);
        isFailedList.add(isFail);
        progresses.add(isDown ? 1.0 : ((isDl || isFail) && item != null ? item.progress : 0.0));
      } else {
        isDownloadedList.add(false);
        isDownloadingList.add(false);
        isFailedList.add(false);
        progresses.add(0.0);
      }
    }

    final allDownloaded = isDownloadedList.isNotEmpty && isDownloadedList.every((d) => d);
    final anyDownloading = isDownloadingList.any((d) => d);
    final anyFailed = isFailedList.any((f) => f);

    final String tooltipMsg = allDownloaded
        ? '已下載全部分段 (點擊管理)'
        : (anyDownloading
            ? '分段下載中 (點擊查看)'
            : (anyHardFailed
                ? '部分分段下載失敗 (點擊重試)'
                : (anyWaitingNet
                    ? '等待網路恢復後自動續傳'
                    : (anyPaused ? '部分分段已暫停 (點擊繼續)' : '下載此集分段'))));

    return TvFocusableButton(
      borderRadius: BorderRadius.circular(AppCardTokens.actionHitSize / 2),
      onPressed: onTap,
      child: Tooltip(
        message: tooltipMsg,
        child: SizedBox(
          width: AppCardTokens.actionHitSize,
          height: AppCardTokens.actionHitSize,
          child: Center(
            child: Container(
              width: AppCardTokens.actionVisualSize,
              height: AppCardTokens.actionVisualSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.actionCircleBg,
                shape: BoxShape.circle,
              ),
              child: CustomPaint(
                size: const Size(30, 30),
                painter: TripleRingPainter(
                  progresses: progresses,
                  isDownloading: isDownloadingList,
                  isDownloaded: isDownloadedList,
                  isFailed: isFailedList,
                  allDownloaded: allDownloaded,
                  anyDownloading: anyDownloading,
                  anyFailed: anyFailed,
                  themeId: AppColors.activeTheme.id,
                  brightness: AppColors.brightness,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Custom painter for single circular border segmented into 3 pie pieces
class TripleRingPainter extends CustomPainter {
  final List<double> progresses;
  final List<bool> isDownloading;
  final List<bool> isDownloaded;
  final List<bool> isFailed;
  final bool allDownloaded;
  final bool anyDownloading;
  final bool anyFailed;
  final String themeId;
  final Brightness brightness;

  TripleRingPainter({
    required this.progresses,
    required this.isDownloading,
    required this.isDownloaded,
    required this.isFailed,
    required this.allDownloaded,
    required this.anyDownloading,
    required this.anyFailed,
    this.themeId = '',
    this.brightness = Brightness.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 2.4;
    final radius = (size.width - strokeWidth) / 2;

    const totalParts = 3;
    const totalAnglePerPart = (2 * math.pi) / totalParts;
    // Gap angle between each pie slice (~9 degrees)
    const gapAngle = 0.16;
    const arcLength = totalAnglePerPart - gapAngle;

    // Start angle centered around top (-90 degrees)
    const baseStart = -math.pi / 2;

    for (int i = 0; i < totalParts; i++) {
      final partStart = baseStart + (i * totalAnglePerPart) + (gapAngle / 2);
      final isDown = i < isDownloaded.length && isDownloaded[i];
      final isDl = i < isDownloading.length && isDownloading[i];
      final isFail = i < isFailed.length && isFailed[i];
      final progress = i < progresses.length ? progresses[i] : 0.0;

      // 1. Background arc track for this pie piece
      final bgPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = strokeWidth
        ..color = isDown
            ? AppColors.success.withValues(alpha: 0.25)
            : (isDl
                ? AppColors.accent.withValues(alpha: 0.25)
                : (isFail
                    ? AppColors.warning.withValues(alpha: 0.35)
                    : AppColors.textTertiary.withValues(alpha: 0.28)));

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        partStart,
        arcLength,
        false,
        bgPaint,
      );

      // 2. Completed / Downloading / Failed arc for this pie piece
      if (isDown) {
        final fgPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = strokeWidth
          ..color = AppColors.success;

        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          partStart,
          arcLength,
          false,
          fgPaint,
        );
      } else if ((isDl || isFail) && progress > 0.0) {
        final fgPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = strokeWidth
          ..color = isFail ? AppColors.warning : AppColors.accent;

        final fillSweep = math.max(arcLength * 0.12, arcLength * progress);
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          partStart,
          fillSweep,
          false,
          fgPaint,
        );
      } else if (isFail) {
        final fgPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = strokeWidth
          ..color = AppColors.warning;

        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          partStart,
          arcLength * 0.28,
          false,
          fgPaint,
        );
      }
    }

    // 3. Center Icon
    if (allDownloaded) {
      // Completed Checkmark
      final p1 = Offset(center.dx - 3.5, center.dy);
      final p2 = Offset(center.dx - 1.0, center.dy + 3.2);
      final p3 = Offset(center.dx + 4.2, center.dy - 3.2);
      final checkPaint = Paint()
        ..color = AppColors.success
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.8;
      canvas.drawLine(p1, p2, checkPaint);
      canvas.drawLine(p2, p3, checkPaint);
    } else if (anyFailed && !anyDownloading) {
      // Warning Exclamation Icon
      final warnPaint = Paint()
        ..color = AppColors.warning
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(center.dx, center.dy - 4.0),
        Offset(center.dx, center.dy + 1.0),
        warnPaint,
      );
      canvas.drawCircle(
        Offset(center.dx, center.dy + 3.8),
        1.1,
        Paint()..color = AppColors.warning,
      );
    } else {
      // Crisp Download Arrow & Tray
      final arrowColor = anyDownloading ? AppColors.accent : AppColors.textSecondary;
      final arrowPaint = Paint()
        ..color = arrowColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.6;

      // Vertical stem
      canvas.drawLine(
        Offset(center.dx, center.dy - 3.6),
        Offset(center.dx, center.dy + 1.2),
        arrowPaint,
      );

      // Arrow head V
      final headPath = Path();
      headPath.moveTo(center.dx - 2.6, center.dy - 0.4);
      headPath.lineTo(center.dx, center.dy + 2.0);
      headPath.lineTo(center.dx + 2.6, center.dy - 0.4);
      canvas.drawPath(headPath, arrowPaint);

      // Bottom tray line
      canvas.drawLine(
        Offset(center.dx - 3.6, center.dy + 4.4),
        Offset(center.dx + 3.6, center.dy + 4.4),
        arrowPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant TripleRingPainter oldDelegate) {
    return themeId != oldDelegate.themeId ||
        brightness != oldDelegate.brightness ||
        allDownloaded != oldDelegate.allDownloaded ||
        anyDownloading != oldDelegate.anyDownloading ||
        anyFailed != oldDelegate.anyFailed ||
        !listEquals(progresses, oldDelegate.progresses) ||
        !listEquals(isDownloading, oldDelegate.isDownloading) ||
        !listEquals(isDownloaded, oldDelegate.isDownloaded) ||
        !listEquals(isFailed, oldDelegate.isFailed);
  }
}

void _startPartDownloadWithFeedback({
  required ScaffoldMessengerState messenger,
  required NavigatorState navigator,
  required DownloadManager downloadManager,
  required CatalogEpisode episode,
  required CatalogPart part,
  required String showId,
}) {
  messenger.removeCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        '已開始下載 ${episode.title} - ${part.label}',
        style: TextStyle(color: AppColors.onAccent),
      ),
      backgroundColor: AppColors.accent,
      action: SnackBarAction(
        label: '查看進度',
        textColor: AppColors.onAccent,
        onPressed: () => navigator.push(
          MaterialPageRoute(builder: (_) => const DownloadsScreen()),
        ),
      ),
    ),
  );

  downloadManager.startDownload(episode, part).then((ok) {
    if (!ok && messenger.mounted) {
      final failedItem = downloadManager.getItem(
        episode.id,
        part.label,
        showId: showId,
        title: episode.title,
      );
      if (failedItem?.status == DownloadStatus.failed) {
        messenger.removeCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              '下載失敗 (${part.label})：${failedItem?.error ?? "請檢查網路後重試"}',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            backgroundColor: AppColors.warningSurface,
            duration: const Duration(seconds: 5),
            action: SnackBarAction(
              label: '重試',
              textColor: AppColors.warning,
              onPressed: () => _startPartDownloadWithFeedback(
                messenger: messenger,
                navigator: navigator,
                downloadManager: downloadManager,
                episode: episode,
                part: part,
                showId: showId,
              ),
            ),
          ),
        );
      } else if (failedItem?.status == DownloadStatus.paused &&
          (failedItem?.waitingForNetwork ?? false)) {
        messenger.removeCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              '網路中斷 (${part.label})，連線恢復後將自動續傳',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            backgroundColor: AppColors.warningSurface,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  });
}

Future<void> _confirmDeletePart({
  required BuildContext dialogContext,
  required ScaffoldMessengerState messenger,
  required DownloadManager downloadManager,
  required CatalogEpisode episode,
  required CatalogPart part,
  required String showId,
  required bool isDownloading,
  required bool isFailed,
  bool isPaused = false,
  required VoidCallback onDeleted,
}) async {
  final actionVerb = isDownloading
      ? '停止並刪除下載'
      : (isPaused
          ? '刪除暫停下載與暫存'
          : (isFailed ? '刪除失敗紀錄與暫存' : '刪除離線檔案'));
  final confirmed = await showDialog<bool>(
    context: dialogContext,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surfaceOverlay,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.modal),
        side: BorderSide(color: AppColors.borderSubtle, width: 1),
      ),
      title: Text(actionVerb, style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
      content: Text(
        isDownloading
            ? '確定要停止下載「${episode.title} - ${part.label}」並刪除已下載的部分檔案與佇列紀錄嗎？'
            : '確定要刪除「${episode.title} - ${part.label}」的${isPaused ? "暫停下載紀錄與暫存檔" : (isFailed ? "失敗下載紀錄與暫存檔" : "離線檔案")}嗎？',
        style: TextStyle(color: AppColors.textSecondary, height: 1.4),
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
          child: Text(isDownloading ? '停止並刪除' : '刪除', style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );

  if (confirmed != true) return;
  final freedBytes = await downloadManager.deleteDownload(
    episode.id,
    part.label,
    showId: showId,
    title: episode.title,
  );
  onDeleted();
  if (messenger.mounted) {
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          freedBytes > 0
              ? '已刪除 ${part.label}（釋出 ${downloadManager.formatBytes(freedBytes)}）'
              : '已清除 ${part.label} 下載紀錄',
        ),
      ),
    );
  }
}

/// Download Part Selection Modal Sheet
void showDownloadSelectionSheet(
  BuildContext context,
  CatalogEpisode episode,
  DownloadManager downloadManager,
) {
  final rootMessenger = ScaffoldMessenger.of(context);
  final rootNavigator = Navigator.of(context);

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surfaceOverlay,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
    ),
    builder: (ctx) {
      return ListenableBuilder(
        listenable: downloadManager,
        builder: (sheetContext, _) {
          AppColors.watch(sheetContext);
          final showId = episode.showId.isNotEmpty
              ? episode.showId
              : CatalogParser.detectShowId('${episode.title} ${episode.id}');
          final showName = episode.showName.isNotEmpty
              ? episode.showName
              : ShowChannels.getShowName(showId);

          final parts = episode.parts;
          final downloadedCount = parts
              .where((p) => downloadManager.isDownloaded(episode.id, p.label,
                  showId: showId, title: episode.title))
              .length;
          final remainingDownloadableCount = parts
              .where((p) =>
                  !downloadManager.isDownloaded(episode.id, p.label,
                      showId: showId, title: episode.title) &&
                  !downloadManager.isActiveOrQueued(episode.id, p.label,
                      showId: showId, title: episode.title))
              .length;
          final allDone = parts.isNotEmpty && downloadedCount == parts.length;
          final bottomInset = MediaQuery.of(sheetContext).padding.bottom;

          return SafeArea(
            top: true,
            bottom: true,
            minimum: const EdgeInsets.only(top: AppSpacing.sm),
            child: Padding(
              padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, (bottomInset + AppSpacing.lg) / 2),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: AppSpacing.md),
                        decoration: BoxDecoration(
                          color: AppColors.borderDefault,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft,
                            borderRadius: BorderRadius.circular(AppRadius.control),
                            border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
                          ),
                          child: Icon(Icons.download_for_offline, color: AppColors.accentForeground, size: 20),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (showName.isNotEmpty) ...[
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ShowChannelIcon(
                                      showId: showId,
                                      showName: showName,
                                      size: 14,
                                      borderRadius: 3,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        showName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                              ],
                              Text('下載分段管理', style: AppType.title3Semibold),
                              const SizedBox(height: 2),
                              Text(
                                allDone
                                    ? '已下載全部分段 (${parts.length}/${parts.length}) • 可離線觀看'
                                    : '已下載 $downloadedCount/${parts.length} 個分段 • 點擊選擇分段下載',
                                style: AppType.caption1Medium.copyWith(
                                  color: allDone ? AppColors.success : AppColors.textSecondary,
                                  fontFeatures: AppType.tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close, color: AppColors.textSecondary, size: 20),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Divider(color: AppColors.borderSeparator, height: 1),
                    const SizedBox(height: AppSpacing.md),

                    // One-tap Batch Download All Parts Button
                    if (remainingDownloadableCount > 0) ...[
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.onAccent,
                            elevation: 0,
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                          ),
                          icon: const Icon(Icons.download_for_offline, size: 18),
                          label: Text(
                            '一鍵下載全集 (剩餘 $remainingDownloadableCount 個未下載分段)',
                            style: AppType.body2Medium.copyWith(
                              color: AppColors.onAccent,
                              fontWeight: FontWeight.w600,
                              fontFeatures: AppType.tabular,
                            ),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            downloadManager.startBatchDownload(episode);
                            rootMessenger.removeCurrentSnackBar();
                            rootMessenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  '已開始批量下載「${episode.title}」所有分段',
                                  style: TextStyle(color: AppColors.onAccent),
                                ),
                                backgroundColor: AppColors.accent,
                                action: SnackBarAction(
                                  label: '查看進度',
                                  textColor: AppColors.onAccent,
                                  onPressed: () => rootNavigator.push(
                                    MaterialPageRoute(builder: (_) => const DownloadsScreen()),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],

                    // List of Parts with Downloaded vs Downloading vs Failed vs Idle Standoff
                    for (int i = 0; i < parts.length; i++) ...[
                      Builder(
                        builder: (partContext) {
                          final p = parts[i];
                          final isDown = downloadManager.isDownloaded(episode.id, p.label,
                              showId: showId, title: episode.title);
                          final isDl = downloadManager.isDownloading(episode.id, p.label,
                              showId: showId, title: episode.title);
                          final isQueued = !isDown &&
                              !isDl &&
                              downloadManager.isQueued(episode.id, p.label,
                                  showId: showId, title: episode.title);
                          final isFail = !isDown &&
                              !isDl &&
                              !isQueued &&
                              downloadManager.isFailed(episode.id, p.label,
                                  showId: showId, title: episode.title);
                          final item = downloadManager.getItem(episode.id, p.label,
                              showId: showId, title: episode.title);
                          final isWaitingNet =
                              isFail && item?.status == DownloadStatus.paused && (item?.waitingForNetwork ?? false);
                          final isPaused =
                              isFail && item?.status == DownloadStatus.paused && !(item?.waitingForNetwork ?? false);
                          final isHardFail = isFail && !isWaitingNet && !isPaused;
                          final sizeStr = item != null && item.downloadedBytes > 0
                              ? downloadManager.formatBytes(item.downloadedBytes)
                              : '';
                          final speedStr = item != null && item.speedBytesPerSec > 0
                              ? ' • ${downloadManager.formatSpeed(item.speedBytesPerSec)}'
                              : '';

                          return Container(
                            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: isDown
                                  ? AppColors.successSurface
                                  : (isDl
                                      ? AppColors.dangerSurface
                                      : (isFail ? AppColors.warningSurface : AppColors.surfaceInteractive)),
                              borderRadius: BorderRadius.circular(AppRadius.card),
                              border: Border.all(
                                color: isDown
                                    ? AppColors.success
                                    : (isDl
                                        ? AppColors.accent
                                        : (isFail ? AppColors.warning : AppColors.borderSubtle)),
                                width: (isDown || isFail) ? 1.4 : 1.0,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Row 1: Part Label & Status Badge
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isDown
                                            ? AppColors.success
                                            : (isFail ? AppColors.warning : AppColors.accent),
                                        borderRadius: BorderRadius.circular(AppRadius.badge),
                                      ),
                                      child: Text(
                                        p.label,
                                        style: TextStyle(
                                          color: isDown
                                              ? AppColors.onSuccess
                                              : (isFail ? AppColors.onWarning : AppColors.onAccent),
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),

                                    // Status Badge
                                    if (isDown)
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Icon(Icons.check_circle, size: 14, color: AppColors.success),
                                            const SizedBox(width: AppSpacing.xs),
                                            Flexible(
                                              child: Text(
                                                '已下載完成 ${sizeStr.isNotEmpty ? "($sizeStr)" : ""}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: AppColors.success,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  fontFeatures: const [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else if (isDl)
                                      Expanded(
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                '下載中 ${item != null ? item.progressPercentage : ""}$speedStr',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: AppColors.accent,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  fontFeatures: const [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else if (isQueued)
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Icon(Icons.schedule_rounded, size: 14, color: AppColors.warning),
                                            const SizedBox(width: AppSpacing.xs),
                                            Flexible(
                                              child: Text(
                                                '排隊等待中...',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: AppColors.warning,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else if (isFail)
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Icon(
                                              isWaitingNet
                                                  ? Icons.wifi_off_rounded
                                                  : (isPaused ? Icons.pause_circle_outline : Icons.error_outline),
                                              size: 14,
                                              color: AppColors.warning,
                                            ),
                                            const SizedBox(width: AppSpacing.xs),
                                            Flexible(
                                              child: Text(
                                                isWaitingNet
                                                    ? '等待網路恢復後自動續傳 ${sizeStr.isNotEmpty ? "($sizeStr)" : ""}'
                                                    : (isPaused
                                                        ? '已暫停 ${sizeStr.isNotEmpty ? "($sizeStr)" : ""}'
                                                        : '下載失敗 ${sizeStr.isNotEmpty ? "(已暫存 $sizeStr)" : ""}'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: AppColors.warning,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  fontFeatures: const [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else
                                      Expanded(
                                        child: Text(
                                          '未下載 (支援離線播放)',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),

                                    // Action for Already Downloaded / Active / Failed
                                    if (isDown) ...[
                                      IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                                        style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                                        icon: Icon(Icons.play_circle_fill, color: AppColors.success, size: 24),
                                        tooltip: '播放本機離線檔案',
                                        onPressed: () {
                                          Navigator.of(ctx).pop();
                                          final localFile = downloadManager.getLocalFile(
                                              episode.id, p.label,
                                              showId: showId, title: episode.title);
                                          if (localFile != null) {
                                            rootNavigator.push(
                                              MaterialPageRoute(
                                                builder: (_) => NativePlayerScreen(
                                                  episode: episode,
                                                  initialPartIndex: i,
                                                  localFile: localFile,
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                      ),
                                      IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                                        style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                                        icon: Icon(Icons.delete_outline, color: AppColors.textTertiary, size: 19),
                                        tooltip: '刪除下載檔案',
                                        onPressed: () => _confirmDeletePart(
                                          dialogContext: sheetContext,
                                          messenger: rootMessenger,
                                          downloadManager: downloadManager,
                                          episode: episode,
                                          part: p,
                                          showId: showId,
                                          isDownloading: false,
                                          isFailed: false,
                                          onDeleted: () {},
                                        ),
                                      ),
                                      ] else if (isDl || isQueued || isFail) ...[
                                        if ((isDl || isQueued) && item != null)
                                          IconButton(
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                                            style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                                            icon: Icon(Icons.pause_circle_outline, color: AppColors.textSecondary, size: 20),
                                            tooltip: '暫停下載',
                                            onPressed: () => downloadManager.pauseDownload(item),
                                          ),
                                        IconButton(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                                          style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                                          icon: Icon(Icons.delete_outline, color: AppColors.textTertiary, size: 19),
                                          tooltip: (isDl || isQueued)
                                              ? '停止並刪除下載'
                                              : ((isPaused || isWaitingNet) ? '刪除暫停下載檔案' : '刪除失敗下載檔案'),
                                          onPressed: () => _confirmDeletePart(
                                            dialogContext: sheetContext,
                                            messenger: rootMessenger,
                                            downloadManager: downloadManager,
                                            episode: episode,
                                            part: p,
                                            showId: showId,
                                            isDownloading: isDl || isQueued,
                                            isFailed: isHardFail,
                                            isPaused: isPaused || isWaitingNet,
                                            onDeleted: () {},
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),

                                  if (isHardFail && item?.error != null && item!.error!.isNotEmpty) ...[
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      item.error!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 11,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],

                                  // Row 2: Retry / Resume / Download Action
                                  if (!isDown && !isDl && !isQueued) ...[
                                    const SizedBox(height: AppSpacing.sm),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: isFail ? AppColors.warning : AppColors.accent,
                                          foregroundColor: isFail ? AppColors.onWarning : AppColors.onAccent,
                                          minimumSize: const Size(0, 44),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.chip)),
                                        ),
                                        icon: Icon(
                                          isWaitingNet || isPaused
                                              ? Icons.play_arrow_rounded
                                              : (isHardFail ? Icons.refresh : Icons.download),
                                          size: 16,
                                        ),
                                        label: Text(
                                          isWaitingNet || isPaused
                                              ? '繼續下載 (${p.label})'
                                              : (isHardFail ? '重試下載 (${p.label})' : '下載全集'),
                                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                        ),
                                      onPressed: () {
                                        Navigator.of(ctx).pop();
                                        _startPartDownloadWithFeedback(
                                          messenger: rootMessenger,
                                          navigator: rootNavigator,
                                          downloadManager: downloadManager,
                                          episode: episode,
                                          part: p,
                                          showId: showId,
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ],

                    const SizedBox(height: 4),

                    // Bottom Link to Downloads Screen
                    Center(
                      child: TextButton.icon(
                        icon: Icon(Icons.folder_special, size: 16, color: AppColors.textSecondary),
                        label: Text('前往下載資料夾 (Downloads)', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          rootNavigator.push(
                            MaterialPageRoute(builder: (_) => const DownloadsScreen()),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// Unified YouTube-Style Episode Card
/// Used identically on both the Home Page feed and the Downloads Library
class YouTubeEpisodeCard extends StatelessWidget {
  final CatalogEpisode episode;
  final VoidCallback onPlayTapped;
  final Function(int) onPartTapped;
  final VoidCallback? onDeleteTapped;
  final VoidCallback? onDetailTapped;
  final bool isDownloadView;

  const YouTubeEpisodeCard({
    super.key,
    required this.episode,
    required this.onPlayTapped,
    required this.onPartTapped,
    this.onDeleteTapped,
    this.onDetailTapped,
    this.isDownloadView = false,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final location = CatalogParser.extractLocation(episode.title);
    final showId = episode.showId.isNotEmpty
        ? episode.showId
        : CatalogParser.detectShowId('${episode.title} ${episode.id}');
    final showName = episode.showName.isNotEmpty
        ? episode.showName
        : ShowChannels.getShowName(showId);
    final displayTitle = showName.isNotEmpty
        ? CatalogParser.stripShowNameFromTitle(episode.title, showName: showName)
        : episode.title;

    final downloadManager = DownloadManager();
    final historyManager = PlaybackHistoryManager();
    final downloadedParts = episode.parts
        .where((p) => downloadManager.isDownloaded(episode.id, p.label,
            showId: showId, title: episode.title))
        .length;
    final hardFailedParts = episode.parts
        .where((p) => downloadManager.isHardFailed(episode.id, p.label,
            showId: showId, title: episode.title))
        .length;
    final waitingNetParts = episode.parts
        .where((p) => downloadManager.isWaitingForNetwork(episode.id, p.label,
            showId: showId, title: episode.title))
        .length;
    final pausedParts = episode.parts
        .where((p) =>
            downloadManager.isPaused(episode.id, p.label,
                showId: showId, title: episode.title) &&
            !downloadManager.isWaitingForNetwork(episode.id, p.label,
                showId: showId, title: episode.title))
        .length;
    final failedParts = hardFailedParts + waitingNetParts + pausedParts;
    final isEpDone = historyManager.isEpisodeCompleted(episode.id, episode.parts.length);
    final epProgress = historyManager.getEpisodeProgress(episode.id, episode.parts.length);

    // Compute total downloaded bytes for this episode if in download view
    int totalDownloadedBytes = 0;
    for (final p in episode.parts) {
      final item = downloadManager.getItem(episode.id, p.label,
          showId: showId, title: episode.title);
      if (item != null && item.downloadedBytes > 0) {
        totalDownloadedBytes += item.downloadedBytes;
      }
    }

    final cardTapHandler = onDetailTapped ?? onPlayTapped;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs + 1),
      decoration: BoxDecoration(
        color: AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: downloadedParts > 0
              ? AppColors.success.withValues(alpha: 0.4)
              : (failedParts > 0
                  ? AppColors.warning.withValues(alpha: 0.5)
                  : AppColors.borderSeparator),
        ),
        boxShadow: AppShadows.card,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onDetailTapped,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
          child: LayoutBuilder(
            builder: (context, cardConstraints) {
              final playButton = Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: TvFocusableButton(
                      borderRadius: BorderRadius.circular(AppCardTokens.actionHitSize / 2),
                      onPressed: cardTapHandler,
                      child: Tooltip(
                        message: onDetailTapped != null ? '查看節目詳情' : '播放節目',
                        child: SizedBox(
                          width: AppCardTokens.actionHitSize,
                          height: AppCardTokens.actionHitSize,
                          child: Center(
                            child: Container(
                              width: AppCardTokens.actionVisualSize,
                              height: AppCardTokens.actionVisualSize,
                              decoration: BoxDecoration(
                                color: downloadedParts > 0
                                    ? AppColors.success.withValues(alpha: 0.15)
                                    : AppColors.accent.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: downloadedParts > 0
                                      ? AppColors.success.withValues(alpha: 0.5)
                                      : AppColors.accent.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Icon(
                                onDetailTapped != null ? Icons.movie_outlined : Icons.play_arrow,
                                color: downloadedParts > 0 ? AppColors.success : AppColors.accent,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );

            final titleSection = TvFocusableButton(
                    onPressed: onDetailTapped ?? onPlayTapped,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Tooltip(
                          message: episode.title,
                          child: Text(
                            displayTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                              height: 1.25,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              episode.date,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                                fontWeight: FontWeight.w500,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            if (showName.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppColors.accent.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(AppRadius.badge),
                                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ShowChannelIcon(
                                      showId: showId,
                                      showName: showName,
                                      size: 13,
                                      borderRadius: 2.5,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      showName,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (location.isNotEmpty) ...[
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.location_on_outlined, size: 12, color: AppColors.accent),
                                  const SizedBox(width: 2),
                                  Text(
                                    location,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.accent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (isEpDone) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppColors.success.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(AppRadius.badge),
                                  border: Border.all(color: AppColors.success.withValues(alpha: 0.5)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.check, size: 10, color: AppColors.success),
                                    const SizedBox(width: 2),
                                    Flexible(
                                      child: Text(
                                        '已看完',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: AppColors.success,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (downloadedParts > 0) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppColors.success.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(AppRadius.badge),
                                  border: Border.all(color: AppColors.success.withValues(alpha: 0.6)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.check_circle, size: 10, color: AppColors.success),
                                    const SizedBox(width: 3),
                                    Flexible(
                                      child: Text(
                                        isDownloadView && totalDownloadedBytes > 0
                                            ? '已儲存 ${downloadManager.formatBytes(totalDownloadedBytes)}'
                                            : '已載 $downloadedParts/${episode.parts.length}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: AppColors.success,
                                          fontWeight: FontWeight.bold,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (hardFailedParts > 0) ...[
                              GestureDetector(
                                onTap: () => showDownloadSelectionSheet(context, episode, downloadManager),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: AppColors.warningSurface,
                                    borderRadius: BorderRadius.circular(AppRadius.badge),
                                    border: Border.all(color: AppColors.warning.withValues(alpha: 0.7)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.error_outline, size: 10, color: AppColors.warning),
                                      const SizedBox(width: 3),
                                      Flexible(
                                        child: Text(
                                          '下載失敗 $hardFailedParts • 點擊重試',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: AppColors.warning,
                                            fontWeight: FontWeight.bold,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            if (waitingNetParts > 0 || pausedParts > 0) ...[
                              GestureDetector(
                                onTap: () => showDownloadSelectionSheet(context, episode, downloadManager),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: AppColors.warningSurface,
                                    borderRadius: BorderRadius.circular(AppRadius.badge),
                                    border: Border.all(color: AppColors.warning.withValues(alpha: 0.7)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        waitingNetParts > 0
                                            ? Icons.wifi_off_rounded
                                            : Icons.pause_circle_outline,
                                        size: 10,
                                        color: AppColors.warning,
                                      ),
                                      const SizedBox(width: 3),
                                      Flexible(
                                        child: Text(
                                          waitingNetParts > 0
                                              ? '等待網路 $waitingNetParts'
                                              : '已暫停 $pausedParts • 點擊繼續',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: AppColors.warning,
                                            fontWeight: FontWeight.bold,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                );

            final actionWidgets = <Widget>[
              ListenableBuilder(
                listenable: FavoritesManager(),
                builder: (context, _) {
                  final favManager = FavoritesManager();
                  final isFav = favManager.isFavorite(episode.id);
                  return _buildCardActionButton(
                    icon: isFav ? Icons.favorite : Icons.favorite_border,
                    color: isFav ? AppColors.accent : AppColors.textSecondary,
                    tooltip: isFav ? '已收藏 (點擊取消)' : '加入收藏',
                    animateIconSwap: true,
                    onPressed: () async {
                      final added = await favManager.toggleFavorite(episode);
                      HapticFeedback.lightImpact();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).removeCurrentSnackBar();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(added ? '已加入收藏清單' : '已從收藏清單移除'),
                            duration: const Duration(milliseconds: 1200),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                  );
                },
              ),
              if (onDetailTapped != null)
                _buildCardActionButton(
                  icon: Icons.info_outline_rounded,
                  color: AppColors.accentForeground,
                  tooltip: '查看詳情與全集',
                  onPressed: onDetailTapped!,
                ),
              if (isDownloadView && onDeleteTapped != null)
                _buildCardActionButton(
                  icon: Icons.delete_outline,
                  color: AppColors.textTertiary,
                  tooltip: '刪除此集離線檔案',
                  onPressed: onDeleteTapped!,
                ),
              TripleCircleDownloadButton(
                episode: episode,
                downloadManager: downloadManager,
                onTap: () => showDownloadSelectionSheet(context, episode, downloadManager),
              ),
              _buildCardActionButton(
                icon: Icons.share_rounded,
                color: AppColors.textSecondary,
                tooltip: '分享連結',
                onPressed: () => showShareDialog(context, episode),
              ),
              _buildCardActionButton(
                icon: Icons.cast_rounded,
                color: AppColors.textSecondary,
                tooltip: '傳送到電視',
                onPressed: () => showSendToTvSheet(
                  context,
                  TvCastPayload.fromCatalogEpisode(episode),
                ),
              ),
            ];

            final useStackedActions = cardConstraints.maxWidth < 330 && actionWidgets.length >= 4;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (useStackedActions) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      playButton,
                      Expanded(child: titleSection),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 2,
                      runSpacing: 2,
                      children: actionWidgets,
                    ),
                  ),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      playButton,
                      Expanded(child: titleSection),
                      const SizedBox(width: AppSpacing.xs),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: actionWidgets,
                      ),
                    ],
                  ),

            // Bottom: Chapter / Part Quick Selectors (Part 1, Part 2, Part 3)
            if (episode.parts.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: List.generate(episode.parts.length, (idx) {
                  final p = episode.parts[idx];
                  final isPartDown = downloadManager.isDownloaded(episode.id, p.label,
                      showId: showId, title: episode.title);
                  final isPartDownloading = downloadManager.isDownloading(episode.id, p.label,
                      showId: showId, title: episode.title);
                  final isPartQueued = !isPartDown &&
                      !isPartDownloading &&
                      downloadManager.isQueued(episode.id, p.label,
                          showId: showId, title: episode.title);
                  final isPartFailed = !isPartDown &&
                      !isPartDownloading &&
                      !isPartQueued &&
                      downloadManager.isFailed(episode.id, p.label,
                          showId: showId, title: episode.title);
                  final item = downloadManager.getItem(episode.id, p.label,
                      showId: showId, title: episode.title);
                  final isPartWaitingNet = isPartFailed &&
                      item?.status == DownloadStatus.paused &&
                      (item?.waitingForNetwork ?? false);
                  final isPartPaused = isPartFailed &&
                      item?.status == DownloadStatus.paused &&
                      !(item?.waitingForNetwork ?? false);
                  final isPartHardFailed = isPartFailed && !isPartWaitingNet && !isPartPaused;
                  final partRec = historyManager.getRecord(episode.id, p.label);
                  final isPartWatched = partRec != null && partRec.isCompleted;
                  final inProgressWatched = partRec != null && !partRec.isCompleted && partRec.progress > 0.05;

                  String chipLabel = p.label;
                  if (isPartDown) {
                    chipLabel = '${p.label} (已下載)';
                  } else if (isPartDownloading && item != null) {
                    chipLabel = '${p.label} ${(item.progress * 100).toInt()}%';
                  } else if (isPartQueued) {
                    chipLabel = '${p.label} (排隊中)';
                  } else if (isPartFailed) {
                    if (item?.status == DownloadStatus.paused && (item?.waitingForNetwork ?? false)) {
                      chipLabel = '${p.label} (等網路)';
                    } else if (item?.status == DownloadStatus.paused) {
                      chipLabel = '${p.label} (已暫停)';
                    } else {
                      chipLabel = '${p.label} (失敗)';
                    }
                  } else if (isPartWatched) {
                    chipLabel = '${p.label} ✓';
                  } else if (inProgressWatched) {
                    chipLabel = '${p.label} (${(partRec.progress * 100).toInt()}%)';
                  }

                  return GestureDetector(
                    onLongPress: () => showDownloadSelectionSheet(context, episode, downloadManager),
                    child: TvFocusableButton(
                      onPressed: isPartFailed && isDownloadView
                          ? () => showDownloadSelectionSheet(context, episode, downloadManager)
                          : () => onPartTapped(idx),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isPartDown
                              ? AppColors.successSurface
                              : (isPartDownloading
                                  ? AppColors.dangerSurface
                                  : (isPartFailed
                                      ? AppColors.warningSurface
                                      : (isPartWatched ? AppColors.successMutedSurface : AppColors.surfacePrimary))),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          border: Border.all(
                            color: isPartDown
                                ? AppColors.success.withValues(alpha: 0.75)
                                : (isPartDownloading
                                    ? AppColors.accent
                                    : (isPartFailed
                                        ? AppColors.warning
                                        : (isPartWatched ? AppColors.success.withValues(alpha: 0.5) : AppColors.borderSubtle))),
                            width: (isPartDown || isPartFailed) ? 1.2 : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isPartDownloading)
                              SizedBox(
                                width: 10,
                                height: 10,
                                child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.accent),
                              )
                            else
                              Icon(
                                isPartDown
                                    ? Icons.check_circle
                                    : (isPartWaitingNet
                                        ? Icons.wifi_off_rounded
                                        : (isPartPaused
                                            ? Icons.pause_circle_outline
                                            : (isPartHardFailed
                                                ? Icons.error_outline
                                                : (isPartWatched ? Icons.check : Icons.play_arrow)))),
                                size: 12,
                                color: isPartDown
                                    ? AppColors.success
                                    : (isPartFailed
                                        ? AppColors.warning
                                        : (isPartWatched ? AppColors.success : AppColors.accent)),
                              ),
                            const SizedBox(width: 4),
                            Text(
                              chipLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                fontFeatures: const [FontFeature.tabularFigures()],
                                color: isPartDown
                                    ? AppColors.success
                                    : (isPartFailed
                                        ? AppColors.warning
                                        : (isPartWatched ? AppColors.success : AppColors.textPrimary)),
                              ),
                            ),
                            if (isDownloadView && (isPartDown || isPartDownloading || isPartQueued || isPartFailed)) ...[
                              const SizedBox(width: 4),
                              Tooltip(
                                message: (isPartDownloading || isPartQueued)
                                    ? '停止並刪除 ${p.label}'
                                    : '刪除 ${p.label} 離線檔案',
                                child: InkWell(
                                  key: ValueKey('delete_part_${p.label}'),
                                  borderRadius: BorderRadius.circular(AppRadius.pill),
                                  onTap: () => _confirmDeletePart(
                                    dialogContext: context,
                                    messenger: ScaffoldMessenger.of(context),
                                    downloadManager: downloadManager,
                                    episode: episode,
                                    part: p,
                                    showId: showId,
                                    isDownloading: isPartDownloading || isPartQueued,
                                    isFailed: isPartHardFailed,
                                    isPaused: isPartPaused || isPartWaitingNet,
                                    onDeleted: () {},
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 13,
                                      color: isPartDown
                                          ? AppColors.success
                                          : (isPartFailed ? AppColors.warning : AppColors.textSecondary),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],

            // Watch History Overall Progress Bar (YouTube/Netflix style)
            if (epProgress > 0.02) ...[
              const SizedBox(height: AppSpacing.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: epProgress,
                  minHeight: 2.5,
                  color: AppColors.accent,
                  backgroundColor: AppColors.borderSubtle,
                ),
              ),
            ],
          ],
        );
          },
        ),
      ),
        ),
      ),
    );
  }

  Widget _buildCardActionButton({
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback onPressed,
    bool animateIconSwap = false,
  }) {
    final iconWidget = Icon(
      icon,
      key: animateIconSwap ? ValueKey(icon) : null,
      color: color,
      size: AppCardTokens.actionIconSize,
    );

    return TvFocusableIconButton(
      tooltip: tooltip,
      size: AppCardTokens.actionHitSize,
      decoration: BoxDecoration(
        color: AppColors.actionCircleBg,
        shape: BoxShape.circle,
      ),
      icon: Container(
        width: AppCardTokens.actionVisualSize,
        height: AppCardTokens.actionVisualSize,
        alignment: Alignment.center,
        child: animateIconSwap
            ? AnimatedSwitcher(
                duration: AppDurations.fast,
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeOut,
                child: iconWidget,
              )
            : iconWidget,
      ),
      onPressed: onPressed,
    );
  }
}
