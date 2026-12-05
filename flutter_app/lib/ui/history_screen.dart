import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../catalog/parser.dart';
import '../catalog/show_channel.dart';
import '../services/playback_history_manager.dart';
import '../services/tv_mode_service.dart';
import 'app_tokens.dart';
import 'downloads_screen.dart';
import 'media_library_row.dart';
import 'tv_focus.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();

  @override
  void initState() {
    super.initState();
    _historyManager.addListener(_onHistoryUpdate);
    _historyManager.init();
  }

  @override
  void dispose() {
    _historyManager.removeListener(_onHistoryUpdate);
    super.dispose();
  }

  void _onHistoryUpdate() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final records = _historyManager.allRecordsSorted;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppSystemUi.normalOverlayStyle,
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
        backgroundColor: AppColors.surfaceSecondary,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(color: AppColors.borderSeparator, height: 1),
        ),
        title: Row(
          children: [
            Icon(Icons.history, color: AppColors.accentForeground, size: 20),
            const SizedBox(width: AppSpacing.sm),
            Text('觀看紀錄', style: AppType.title3Semibold),
            if (records.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfacePrimary,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  '${records.length}',
                  style: AppType.caption1Semibold.copyWith(
                    color: AppColors.textSecondary,
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (records.isNotEmpty)
            TvFocusableIconButton(
              icon: Icon(Icons.delete_sweep_outlined, color: AppColors.textSecondary),
              tooltip: '清空歷史紀錄',
              onPressed: () => HistoryBody.confirmClearAll(context, _historyManager),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: DeviceProfile.tvOverscanPadding(context),
          child: const HistoryBody(),
        ),
      ),
    ),
    );
  }
}

/// Reusable watch-history list body embedded in [HistoryScreen] and [DownloadsScreen].
class HistoryBody extends StatefulWidget {
  final String? showIdFilter;
  final void Function(PlaybackRecord record)? onOpenDetail;

  const HistoryBody({
    super.key,
    this.showIdFilter,
    this.onOpenDetail,
  });

  static bool matchesShowFilter(PlaybackRecord r, String? showIdFilter) {
    if (showIdFilter == null || showIdFilter.isEmpty) return true;
    if (showIdFilter == 'dbku') {
      return r.episodeId.startsWith('dbku_') ||
          r.episode?.showId == 'dbku' ||
          r.showName == '獨播庫';
    }
    if (showIdFilter == 'kubb') {
      return r.episodeId.startsWith('kubb_') ||
          r.episode?.showId == 'kubb' ||
          r.showName == '酷播';
    }
    if (showIdFilter == 'xiaobao') {
      return r.episodeId.startsWith('xbtv_') ||
          r.episode?.showId == 'xiaobao' ||
          r.showName == '小寶影院';
    }
    if (showIdFilter == 'nunuyy') {
      return r.episodeId.startsWith('nnvod_') ||
          r.episode?.showId == 'nunuyy' ||
          r.showName == '努努影院';
    }
    if (showIdFilter == 'kkys20') {
      return r.episodeId.startsWith('kkys_') ||
          r.episode?.showId == 'kkys20' ||
          r.showName == '可可影視';
    }
    if (showIdFilter == 'girigiri') {
      return r.episodeId.startsWith('giri_') ||
          r.episode?.showId == 'girigiri' ||
          r.showName == 'GiriGiri愛';
    }
    if (showIdFilter == 'kazumi') {
      return r.episodeId.startsWith('kzmi_') ||
          r.episode?.showId == 'kazumi' ||
          r.showName == 'Kazumi';
    }
    if (showIdFilter == 'xifanacg') {
      return r.episodeId.startsWith('xfan_') ||
          r.episode?.showId == 'xifanacg' ||
          r.showName == '稀飯動漫';
    }
    if (showIdFilter == 'huarenok') {
      return r.episodeId.startsWith('hrok_') ||
          r.episode?.showId == 'huarenok' ||
          r.showName == '華人影院';
    }
    return r.episode?.showId == showIdFilter;
  }

  static void confirmClearAll(
    BuildContext context,
    PlaybackHistoryManager manager, {
    String? showIdFilter,
  }) {
    final isScopedDuboku = showIdFilter == 'dbku';
    final isScopedKubb = showIdFilter == 'kubb';
    final isScopedXiaobao = showIdFilter == 'xiaobao';
    final isScopedNunuyy = showIdFilter == 'nunuyy';
    final isScopedHuarenok = showIdFilter == 'huarenok';
    final isScopedKkys20 = showIdFilter == 'kkys20';
    final isScopedGirigiri = showIdFilter == 'girigiri';
    final isScopedKazumi = showIdFilter == 'kazumi';
    final isScopedXifanacg = showIdFilter == 'xifanacg';
    final scopedName = isScopedXifanacg
        ? '稀飯動漫'
        : (isScopedKazumi
            ? 'Kazumi'
            : (isScopedGirigiri
                ? 'GiriGiri愛'
                : (isScopedKkys20
                    ? '可可影視'
                    : (isScopedHuarenok
                        ? '華人影院'
                        : (isScopedNunuyy
                            ? '努努影院'
                            : (isScopedXiaobao
                                ? '小寶影院'
                                : (isScopedKubb ? '酷播' : (isScopedDuboku ? '獨播庫' : ''))))))));
    final isScoped = isScopedDuboku || isScopedKubb || isScopedXiaobao || isScopedNunuyy || isScopedHuarenok || isScopedKkys20 || isScopedGirigiri || isScopedKazumi || isScopedXifanacg;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceOverlay,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.modal)),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.accentForeground, size: 24),
            const SizedBox(width: AppSpacing.sm),
            Text(
              isScoped ? '清空$scopedName觀看紀錄？' : '清空所有歷史紀錄？',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
            ),
          ],
        ),
        content: Text(
          isScoped
              ? '確定要清空所有$scopedName的觀看紀錄嗎？不會影響其他電視節目觀看紀錄。'
              : '確定要清空所有的觀看紀錄嗎？此操作將清除所有集數的播放進度與暫存時間戳。',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.surfaceInteractive,
              foregroundColor: AppColors.textPrimary,
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.accentForeground,
              side: BorderSide(color: AppColors.accentForeground),
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              if (showIdFilter != null && showIdFilter.isNotEmpty) {
                final targets = manager.allRecordsSorted
                    .where((r) => matchesShowFilter(r, showIdFilter))
                    .toList();
                for (final r in targets) {
                  await manager.clearRecord(r.episodeId, r.partLabel);
                }
              } else {
                await manager.clearAllHistory();
              }
              if (!context.mounted) return;
              HapticFeedback.lightImpact();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(isScoped ? '已清空獨播庫觀看紀錄' : '已清空所有觀看歷史紀錄'),
                  duration: const Duration(milliseconds: 1500),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            child: const Text('確認清空'),
          ),
        ],
      ),
    );
  }

  @override
  State<HistoryBody> createState() => _HistoryBodyState();
}

class _HistoryBodyState extends State<HistoryBody> {
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();
  final Map<MediaSourceKind, bool> _expandedSources = {
    for (final source in MediaSourceKind.values) source: true,
  };

  @override
  void initState() {
    super.initState();
    _historyManager.addListener(_onHistoryUpdate);
    _historyManager.init();
  }

  @override
  void dispose() {
    _historyManager.removeListener(_onHistoryUpdate);
    super.dispose();
  }

  void _onHistoryUpdate() {
    if (mounted) setState(() {});
  }

  String _formatRelativeDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final recordDate = DateTime(date.year, date.month, date.day);
    final diffDays = today.difference(recordDate).inDays;

    final timeStr = '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

    if (diffDays == 0) {
      return '今天 $timeStr';
    } else if (diffDays == 1) {
      return '昨天 $timeStr';
    } else if (diffDays < 7) {
      return '$diffDays 天前';
    } else {
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    }
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final records = _historyManager.allRecordsSorted
        .where((r) => HistoryBody.matchesShowFilter(r, widget.showIdFilter))
        .toList();
    return records.isEmpty ? _buildEmptyState() : _buildHistoryList(records);
  }

  Widget _buildEmptyState() {
    final isScopedDuboku = widget.showIdFilter == 'dbku';
    final isScopedKubb = widget.showIdFilter == 'kubb';
    final scopedName = isScopedKubb ? '酷播' : (isScopedDuboku ? '獨播庫' : '');
    final isScoped = isScopedDuboku || isScopedKubb;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: AppColors.borderSeparator),
              ),
              child: Icon(
                Icons.history_toggle_off_rounded,
                size: 28,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              isScoped ? '尚無$scopedName觀看紀錄' : '尚無觀看歷史紀錄',
              style: AppType.title3Semibold,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              isScoped
                  ? '您播放過的任何$scopedName影片與集數都會自動記錄在這裡，隨時一鍵續播。'
                  : '您播放過的任何精彩節目與分段都會自動記錄在這裡，隨時隨地一鍵續播。',
              textAlign: TextAlign.center,
              style: AppType.body2Medium.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            TvFocusableButton(
              borderRadius: BorderRadius.circular(AppRadius.control),
              onPressed: () => Navigator.of(context).pop(),
              child: ExcludeFocus(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.onAccent,
                    elevation: 0,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                    ),
                  ),
                  icon: const Icon(Icons.explore_outlined, size: 18),
                  label: Text(
                    isScoped ? '返回瀏覽$scopedName' : '開始探索節目',
                    style: AppType.bodyMedium.copyWith(color: AppColors.onAccent),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryList(List<PlaybackRecord> records) {
    final groupedBySource = <MediaSourceKind, List<PlaybackRecord>>{
      for (final source in MediaSourceKind.values) source: <PlaybackRecord>[],
    };
    for (final rec in records) {
      final source = detectMediaSource(
        showId: rec.episode?.showId ?? '',
        episodeId: rec.episodeId,
        showName: rec.effectiveShowName,
        url: rec.episode?.url ?? '',
      );
      groupedBySource[source]!.add(rec);
    }
    for (final source in MediaSourceKind.values) {
      groupedBySource[source]!.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }

    final activeSources = MediaSourceKind.values
        .where((source) => groupedBySource[source]!.isNotEmpty)
        .toList();

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: activeSources.length,
      itemBuilder: (context, sectionIndex) {
        final source = activeSources[sectionIndex];
        final bucket = groupedBySource[source]!;
        return MediaSourceSection(
          source: source,
          itemCount: bucket.length,
          expanded: _expandedSources[source] ?? true,
          onToggle: () => setState(() {
            _expandedSources[source] = !(_expandedSources[source] ?? true);
          }),
          children: [
            for (final record in bucket) _buildHistoryCard(record, source),
          ],
        );
      },
    );
  }

  Widget _buildHistoryCard(PlaybackRecord record, MediaSourceKind source) {
    final progressPct = (record.progress * 100).toInt();
    final displayTitle = (source != MediaSourceKind.tv && record.effectiveShowName.isNotEmpty)
        ? CatalogParser.stripShowNameFromTitle(
            record.effectiveTitle,
            showName: record.effectiveShowName,
          )
        : record.effectiveTitle;

    void openDetail() {
      if (widget.onOpenDetail != null) {
        widget.onOpenDetail!(record);
      } else {
        DownloadsScreen.openSourceDetailFromRecord(context, record);
      }
    }

    final detectedShowId = CatalogParser.detectShowId(
      '${record.effectiveTitle} ${record.episodeId} ${record.effectiveShowName}',
    );
    final showAsset = ShowChannels.getShowAsset(detectedShowId);
    final resolvedShowName = record.effectiveShowName.isNotEmpty
        ? record.effectiveShowName
        : ShowChannels.getShowName(detectedShowId);

    return Dismissible(
      key: Key('${record.episodeId}_${record.partLabel}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        color: AppColors.accent,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline, color: AppColors.onAccent, size: 24),
            const SizedBox(width: 6),
            Text(
              '刪除',
              style: TextStyle(color: AppColors.onAccent, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
      onDismissed: (_) {
        _historyManager.clearRecord(record.episodeId, record.partLabel);
        HapticFeedback.lightImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已刪除：${record.effectiveTitle} ${record.partLabel}'),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      },
      child: MediaLibraryRow(
        title: displayTitle,
        sourceLabel: null,
        sourceShowId: source == MediaSourceKind.tv && detectedShowId.isNotEmpty
            ? detectedShowId
            : null,
        metaTrailing: _formatRelativeDate(record.updatedAt),
        subtitle:
            '${record.partLabel} | ${record.positionFormatted} / ${record.durationFormatted} ($progressPct%)',
        thumbnailUrl: ShowChannels.resolveEpisodeThumbnail(
          record.effectiveThumbnail,
          '',
          showId: detectedShowId,
          episodeId: record.episodeId,
          showName: resolvedShowName,
          title: record.effectiveTitle,
        ),
        fallbackAsset: showAsset,
        progress: record.progress,
        topLeftBadge: record.isCompleted ? '✓ 已看完' : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(Icons.close, color: AppColors.textTertiary, size: 18),
              tooltip: '刪除紀錄',
              onPressed: () {
                _historyManager.clearRecord(record.episodeId, record.partLabel);
                HapticFeedback.lightImpact();
              },
            ),
            Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary, size: 22),
          ],
        ),
        onTap: openDetail,
      ),
    );
  }
}
