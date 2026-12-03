import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../catalog/parser.dart';
import '../catalog/show_channel.dart';
import '../services/download_manager.dart';
import '../services/favorites_manager.dart';
import '../services/playback_history_manager.dart';
import 'app_tokens.dart';
import 'episode_card.dart';
import 'show_channel_icon.dart';

/// Picture-first 16:9 card used for TV Shows on Android TV boxes and wide
/// tablet/iPad screens, while phones keep the 1-column [YouTubeEpisodeCard].
class TvPictureEpisodeCard extends StatelessWidget {
  final CatalogEpisode episode;
  final VoidCallback onPlayTapped;
  final ValueChanged<int> onPartTapped;
  final VoidCallback? onDetailTapped;

  const TvPictureEpisodeCard({
    super.key,
    required this.episode,
    required this.onPlayTapped,
    required this.onPartTapped,
    this.onDetailTapped,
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
    final showEmoji = ShowChannels.getEmoji(showId);
    final displayTitle = showName.isNotEmpty
        ? CatalogParser.stripShowNameFromTitle(episode.title, showName: showName)
        : episode.title;

    final downloadManager = DownloadManager();
    final historyManager = PlaybackHistoryManager();
    final downloadedParts = episode.parts
        .where((p) => downloadManager.isDownloaded(
              episode.id,
              p.label,
              showId: showId,
              title: episode.title,
            ))
        .length;
    final failedParts = episode.parts
        .where((p) => downloadManager.isFailed(
              episode.id,
              p.label,
              showId: showId,
              title: episode.title,
            ))
        .length;
    final isEpDone = historyManager.isEpisodeCompleted(episode.id, episode.parts.length);
    final epProgress = historyManager.getEpisodeProgress(episode.id, episode.parts.length);
    final primaryAction = onDetailTapped ?? onPlayTapped;

    final rawPoster = episode.poster.isNotEmpty ? episode.poster : episode.backdrop;
    final hasNetworkPoster = rawPoster.startsWith('http://') || rawPoster.startsWith('https://');

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: downloadedParts > 0
              ? AppColors.success.withValues(alpha: 0.45)
              : (failedParts > 0
                  ? AppColors.warning.withValues(alpha: 0.55)
                  : AppColors.borderSeparator),
        ),
        boxShadow: AppShadows.card,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 16:9 Picture-first Focusable Artwork Header
          TvFocusableButton(
            focusScale: 1.02,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
            onPressed: primaryAction,
            onLongPress: () => showDownloadSelectionSheet(context, episode, downloadManager),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasNetworkPoster)
                    Image.network(
                      rawPoster,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _ShowArtworkBackdrop(
                        showId: showId,
                        showEmoji: showEmoji,
                        showName: showName,
                        date: episode.date,
                        location: location,
                      ),
                    )
                  else
                    _ShowArtworkBackdrop(
                      showId: showId,
                      showEmoji: showEmoji,
                      showName: showName,
                      date: episode.date,
                      location: location,
                    ),
                  // Subtle vignette scrim for badge readability
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.35),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.72),
                        ],
                      ),
                    ),
                  ),
                  // Top-left Show Pill
                  if (showName.isNotEmpty)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(AppRadius.badge),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ShowChannelIcon(
                              showId: showId,
                              showName: showName,
                              fallbackEmoji: showEmoji,
                              size: 13,
                              borderRadius: 2.5,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              showName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Top-right Watched / Offline Badges
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isEpDone)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.successSurface,
                              borderRadius: BorderRadius.circular(AppRadius.badge),
                              border: Border.all(color: AppColors.success.withValues(alpha: 0.75)),
                            ),
                            child: Text(
                              '✓ 已看完',
                              style: TextStyle(
                                color: AppColors.success,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        if (downloadedParts > 0) ...[
                          if (isEpDone) const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.successSurface,
                              borderRadius: BorderRadius.circular(AppRadius.badge),
                              border: Border.all(color: AppColors.success.withValues(alpha: 0.75)),
                            ),
                            child: Text(
                              '已載 $downloadedParts/${episode.parts.length}',
                              style: TextStyle(
                                color: AppColors.success,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                fontFeatures: AppType.tabular,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // Center Play Ring
                  Center(
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.9),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: AppColors.onAccent,
                        size: 26,
                      ),
                    ),
                  ),
                  // Bottom-right Date Badge
                  if (episode.date.isNotEmpty)
                    Positioned(
                      bottom: epProgress > 0.02 ? 8 : 6,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(AppRadius.badge),
                        ),
                        child: Text(
                          episode.date,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppType.tabular,
                          ),
                        ),
                      ),
                    ),
                  // Bottom Resume Progress Bar
                  if (epProgress > 0.02)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: epProgress,
                        minHeight: 3,
                        color: AppColors.accent,
                        backgroundColor: Colors.black54,
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Metadata & Compact Action Strip
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm + 2,
                AppSpacing.sm,
                AppSpacing.sm + 2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.body2Medium.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                                height: 1.25,
                              ),
                            ),
                            if (location.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.location_on_outlined, size: 12, color: AppColors.accent),
                                  const SizedBox(width: 2),
                                  Flexible(
                                    child: Text(
                                      location,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.accentForeground,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      ListenableBuilder(
                        listenable: FavoritesManager(),
                        builder: (context, _) {
                          final favManager = FavoritesManager();
                          final isFav = favManager.isFavorite(episode.id);
                          return TvFocusableButton(
                            focusScale: 1.08,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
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
                            child: Tooltip(
                              message: isFav ? '已收藏 (點擊取消)' : '加入收藏',
                              child: Container(
                                width: 34,
                                height: 34,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.actionCircleBg,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  isFav ? Icons.favorite : Icons.favorite_border,
                                  color: isFav ? AppColors.accent : AppColors.textSecondary,
                                  size: 17,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 4),
                      TripleCircleDownloadButton(
                        episode: episode,
                        downloadManager: downloadManager,
                        onTap: () => showDownloadSelectionSheet(context, episode, downloadManager),
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (episode.parts.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: List.generate(episode.parts.length, (idx) {
                        final p = episode.parts[idx];
                        final isPartDown = downloadManager.isDownloaded(
                          episode.id,
                          p.label,
                          showId: showId,
                          title: episode.title,
                        );
                        final partRec = historyManager.getRecord(episode.id, p.label);
                        final isPartWatched = partRec != null && partRec.isCompleted;
                        return TvFocusableButton(
                          focusScale: 1.05,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          onPressed: () => onPartTapped(idx),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: isPartDown
                                  ? AppColors.successSurface
                                  : (isPartWatched
                                      ? AppColors.successMutedSurface
                                      : AppColors.surfacePrimary),
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              border: Border.all(
                                color: isPartDown || isPartWatched
                                    ? AppColors.success.withValues(alpha: 0.65)
                                    : AppColors.borderSubtle,
                              ),
                            ),
                            child: Text(
                              isPartDown
                                  ? '${p.label} ✓'
                                  : (isPartWatched ? '${p.label} · 已看' : p.label),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppType.tabular,
                                color: (isPartDown || isPartWatched)
                                    ? AppColors.success
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShowArtworkBackdrop extends StatelessWidget {
  final String showId;
  final String showEmoji;
  final String showName;
  final String date;
  final String location;

  const _ShowArtworkBackdrop({
    this.showId = '',
    required this.showEmoji,
    required this.showName,
    required this.date,
    required this.location,
  });

  @override
  Widget build(BuildContext context) {
    final assetPath = ShowChannels.getShowAsset(showId) ?? ShowChannels.defaultThumbAsset;
    return Container(
      color: AppColors.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            assetPath,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Image.asset(
              ShowChannels.defaultThumbAsset,
              fit: BoxFit.cover,
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.12),
                  Colors.black.withValues(alpha: 0.72),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (location.isNotEmpty)
                  Text(
                    location,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.title2Medium.copyWith(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontWeight: FontWeight.w800,
                    ),
                  )
                else if (showName.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ShowChannelIcon(
                        showId: showId,
                        showName: showName,
                        fallbackEmoji: showEmoji,
                        size: 16,
                        borderRadius: 3,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          showName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.title3Semibold.copyWith(
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
