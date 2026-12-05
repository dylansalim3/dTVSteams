import 'package:flutter/material.dart';
import '../catalog/show_channel.dart';
import '../services/global_search_service.dart';
import 'app_tokens.dart';
import 'duboku_screen.dart';
import 'girigiri_screen.dart';
import 'huarenok_screen.dart';
import 'kazumi_screen.dart';
import 'kkys20_screen.dart';
import 'kubb_screen.dart';
import 'nunuyy_screen.dart';
import 'player_screen.dart';
import 'tv_focus.dart';
import 'xiaobao_screen.dart';
import 'xifanacg_screen.dart';

void openGlobalSearchResult(
  BuildContext context,
  GlobalSearchResultItem item,
) {
  switch (item.source) {
    case GlobalSearchSourceId.duboku:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DubokuDetailScreen(item: toDubokuVodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.kubb:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => KubbDetailScreen(item: toKubbVodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.xiaobao:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => XiaobaoDetailScreen(item: toXiaobaoVodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.nunuyy:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NunuyyDetailScreen(item: toNunuyyVodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.huarenok:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => HuarenokDetailScreen(item: toHuarenokVodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.kkys20:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Kkys20DetailScreen(item: toKkys20VodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.girigiri:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => GirigiriDetailScreen(item: toGirigiriVodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.kazumi:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => KazumiDetailScreen(item: toKazumiVodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.xifanacg:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => XifanacgDetailScreen(item: toXifanacgVodItem(item)),
        ),
      );
      break;
    case GlobalSearchSourceId.tv:
      final ep = item.tvEpisode;
      if (ep != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => NativePlayerScreen(
              episode: ep,
              initialPartIndex: 0,
              playlist: [ep],
            ),
          ),
        );
      }
      break;
  }
}

class GlobalSearchSwitchRow extends StatelessWidget {
  final bool enabled;
  final ValueChanged<bool> onToggle;

  const GlobalSearchSwitchRow({
    super.key,
    required this.enabled,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: AppColors.surfacePrimary,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: AppColors.borderSeparator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.public_rounded,
                size: 17,
                color: enabled ? AppColors.accentForeground : AppColors.textTertiary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '全局搜索（搜尋全部片源）',
                  style: AppType.caption1Semibold.copyWith(color: AppColors.textPrimary),
                ),
              ),
              Semantics(
                label: '切換全局搜索',
                toggled: enabled,
                child: TvFocusableButton(
                  key: const Key('global_search_switch'),
                  focusScale: 1.04,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  onPressed: () => onToggle(!enabled),
                  child: ExcludeFocus(
                    child: SizedBox(
                      height: 28,
                      child: Switch.adaptive(
                        value: enabled,
                        activeTrackColor: AppColors.accent,
                        activeThumbColor: AppColors.onAccent,
                        onChanged: onToggle,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1.5),
                child: Icon(
                  Icons.schedule_rounded,
                  size: 13,
                  color: AppColors.textTertiary,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  enabled
                      ? '已開啟全局搜索：將同時查詢全部片源，搜尋速度會較單片源慢。'
                      : '已關閉全局搜索：僅搜尋目前片源，速度較快（開啟全局搜索將同時查詢全部片源，速度會較慢）。',
                  style: AppType.caption1Regular.copyWith(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class GlobalSearchResultsSection extends StatelessWidget {
  final String query;
  final List<GlobalSearchSourceGroup> groups;
  final ValueChanged<GlobalSearchResultItem>? onSelectItem;
  final VoidCallback? onDisableGlobalSearch;

  const GlobalSearchResultsSection({
    super.key,
    required this.query,
    required this.groups,
    this.onSelectItem,
    this.onDisableGlobalSearch,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    if (groups.isEmpty) return const SizedBox.shrink();

    final pendingCount =
        groups.where((g) => g.status == GlobalSearchSourceStatus.loading).length;
    final doneCount = groups.length - pendingCount;
    final groupsWithItems = groups.where((g) => g.items.isNotEmpty).toList();
    final totalMatches =
        groupsWithItems.fold<int>(0, (acc, g) => acc + g.items.length);

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md - 2),
            decoration: BoxDecoration(
              color: AppColors.surfaceSecondary,
              borderRadius: BorderRadius.circular(AppRadius.control + 2),
              border: Border.all(color: AppColors.borderSeparator),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.public_rounded, size: 18, color: AppColors.accentForeground),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        '全局搜索「$query」($totalMatches)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.body2Medium.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (onDisableGlobalSearch != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      TvFocusableButton(
                        key: const Key('global_search_disable_btn'),
                        focusScale: 1.03,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        onPressed: onDisableGlobalSearch!,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.surfacePrimary,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            border: Border.all(color: AppColors.borderDefault),
                          ),
                          child: Text(
                            '切回單片源搜尋',
                            style: AppType.caption1Medium.copyWith(color: AppColors.textSecondary),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                if (pendingCount > 0)
                  Row(
                    children: [
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '正在搜尋全部片源（$doneCount/${groups.length}，速度較慢請稍候）',
                          style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary),
                        ),
                      ),
                    ],
                  )
                else
                  Text(
                    '已完成全部 ${groups.length} 個片源搜尋（速度較單片源慢）',
                    style: AppType.caption1Regular.copyWith(color: AppColors.textTertiary),
                  ),
              ],
            ),
          ),
          if (groupsWithItems.isEmpty && pendingCount == 0) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: AppSpacing.xl),
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.control + 2),
                border: Border.all(color: AppColors.borderSeparator),
              ),
              child: Text(
                '其他片源找不到符合「$query」的影片',
                textAlign: TextAlign.center,
                style: AppType.body2Medium.copyWith(color: AppColors.textSecondary),
              ),
            ),
          ],
          for (final grp in groupsWithItems) ...[
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Text(grp.source.emoji, style: const TextStyle(fontSize: 15)),
                const SizedBox(width: 6),
                Text(
                  grp.source.label,
                  style: AppType.bodyMedium.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.surfacePrimary,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Text(
                    '${grp.items.length}',
                    style: AppType.caption1Semibold.copyWith(
                      color: AppColors.textSecondary,
                      fontFeatures: AppType.tabular,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final cols = w >= 920 ? 5 : (w >= 640 ? 3 : 2);
                final visibleItems = grp.items.take(12).toList(growable: false);
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: visibleItems.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: AppSpacing.md,
                    mainAxisSpacing: AppSpacing.md,
                    childAspectRatio: 0.58,
                  ),
                  itemBuilder: (context, index) {
                    final item = visibleItems[index];
                    return _GlobalSearchPosterCard(
                      item: item,
                      onTap: () {
                        if (onSelectItem != null) {
                          onSelectItem!(item);
                        } else {
                          openGlobalSearchResult(context, item);
                        }
                      },
                    );
                  },
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _GlobalSearchPosterCard extends StatelessWidget {
  final GlobalSearchResultItem item;
  final VoidCallback onTap;

  const _GlobalSearchPosterCard({
    required this.item,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusableButton(
      focusScale: 1.03,
      borderRadius: BorderRadius.circular(AppRadius.control),
      onPressed: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceSecondary,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: AppColors.borderSeparator),
        ),
        padding: const EdgeInsets.all(6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.posterUrl.isNotEmpty)
                      Image.network(
                        item.posterUrl,
                        fit: BoxFit.cover,
                        headers: item.source.imageHeaders,
                        errorBuilder: (_, _, _) => _fallbackPoster(),
                      )
                    else
                      _fallbackPoster(),
                    if (item.score.isNotEmpty)
                      Positioned(
                        top: 5,
                        right: 5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSecondary.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                            border: Border.all(color: AppColors.borderSeparator),
                          ),
                          child: Text(
                            item.score,
                            style: AppType.caption1Semibold.copyWith(
                              fontSize: 10,
                              color: AppColors.accentForeground,
                              fontFeatures: AppType.tabular,
                            ),
                          ),
                        ),
                      ),
                    if (item.status.isNotEmpty)
                      Positioned(
                        bottom: 5,
                        left: 5,
                        right: 5,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSecondary.withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(AppRadius.xs),
                              border: Border.all(color: AppColors.borderSeparator),
                            ),
                            child: Text(
                              item.status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.caption1Medium.copyWith(
                                fontSize: 10,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.caption1Semibold.copyWith(color: AppColors.textPrimary),
            ),
            if (item.actors.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                item.actors,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.caption1Regular.copyWith(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _fallbackPoster() {
    return Image.asset(
      ShowChannels.defaultThumbAsset,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Container(
        color: AppColors.surfacePrimary,
        alignment: Alignment.center,
        child: Icon(Icons.movie_outlined, color: AppColors.textTertiary, size: 28),
      ),
    );
  }
}

class GlobalSearchFallbackScrollView extends StatelessWidget {
  final GlobalSearchController controller;
  final String emptyOrErrorMessage;
  final bool isError;
  final VoidCallback? onRetry;
  final ScrollController? scrollController;

  const GlobalSearchFallbackScrollView({
    super.key,
    required this.controller,
    required this.emptyOrErrorMessage,
    this.isError = false,
    this.onRetry,
    this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final showLocalCard = isError || !controller.hasPendingOrItems;
    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showLocalCard)
            Container(
              margin: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.modal),
                border: Border.all(color: AppColors.borderSeparator),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isError ? Icons.cloud_off_rounded : Icons.movie_filter_outlined,
                    size: 32,
                    color: AppColors.textTertiary,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    emptyOrErrorMessage,
                    textAlign: TextAlign.center,
                    style: AppType.body2Medium.copyWith(color: AppColors.textSecondary),
                  ),
                  if (isError && onRetry != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('重試目前片源'),
                    ),
                  ],
                ],
              ),
            ),
          GlobalSearchResultsSection(
            query: controller.activeQuery,
            groups: controller.groups,
            onDisableGlobalSearch: () => controller.toggleEnabled(false),
          ),
        ],
      ),
    );
  }
}
