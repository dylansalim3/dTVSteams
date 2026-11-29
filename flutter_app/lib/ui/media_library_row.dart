import 'package:flutter/material.dart';
import 'app_tokens.dart';

/// The 4 separate media sources supported across the app.
enum MediaSourceKind {
  tv('📺', '電視節目'),
  duboku('🎬', '獨播庫'),
  kubb('🎯', '酷播'),
  xiaobao('🍿', '小寶影院');

  final String emoji;
  final String label;
  const MediaSourceKind(this.emoji, this.label);
}

MediaSourceKind detectMediaSource({
  String showId = '',
  String episodeId = '',
  String showName = '',
  String url = '',
}) {
  final sid = showId.toLowerCase();
  final eid = episodeId.toLowerCase();
  final sname = showName.toLowerCase();
  final lowerUrl = url.toLowerCase();
  if (sid == 'xiaobao' ||
      eid.startsWith('xbtv_') ||
      sname.contains('小寶') ||
      sname.contains('小宝') ||
      lowerUrl.contains('xiaobaotv.tv')) {
    return MediaSourceKind.xiaobao;
  }
  if (sid == 'kubb' ||
      eid.startsWith('kubb_') ||
      sname.contains('酷播') ||
      lowerUrl.contains('kubb.tv')) {
    return MediaSourceKind.kubb;
  }
  if (sid == 'dbku' ||
      eid.startsWith('dbku_') ||
      sname.contains('獨播') ||
      sname.contains('独播') ||
      lowerUrl.contains('dbku.tv') ||
      lowerUrl.contains('dbkk.cc')) {
    return MediaSourceKind.duboku;
  }
  return MediaSourceKind.tv;
}

/// Shared collapsible source section used across Downloads, Bookmarks, and History
/// so items from the 4 sources stay separated even when sharing titles.
class MediaSourceSection extends StatelessWidget {
  final MediaSourceKind source;
  final int itemCount;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  const MediaSourceSection({
    super.key,
    required this.source,
    required this.itemCount,
    required this.expanded,
    required this.onToggle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: AppColors.surfaceSecondary,
          child: InkWell(
            key: Key('source_section_${source.name}'),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: Row(
                children: [
                  Text(source.emoji, style: const TextStyle(fontSize: 16)),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      source.label,
                      style: AppType.headlineMedium.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.surfacePrimary,
                      borderRadius: BorderRadius.circular(AppRadius.badge),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Text(
                      '$itemCount',
                      style: AppType.caption1Semibold.copyWith(
                        color: AppColors.textSecondary,
                        fontFeatures: AppType.tabular,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    color: AppColors.textSecondary,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
        Divider(color: AppColors.borderSeparator, height: 1),
        if (expanded) ...children,
      ],
    );
  }
}

/// Shared Netflix-inspired clean media list row used across Downloads,
/// Downloaded Show Episodes, Bookmarks (Favorites), and Watch History.
class MediaLibraryRow extends StatelessWidget {
  final String title;
  final String? sourceLabel;
  final String? metaTrailing;
  final String subtitle;
  final String thumbnailUrl;
  final double? progress;
  final String? topLeftBadge;
  final String? bottomThumbnailBadge;
  final Color? bottomThumbnailBadgeColor;
  final Widget? centerThumbnailOverlay;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const MediaLibraryRow({
    super.key,
    required this.title,
    required this.subtitle,
    this.sourceLabel,
    this.metaTrailing,
    this.thumbnailUrl = '',
    this.progress,
    this.topLeftBadge,
    this.bottomThumbnailBadge,
    this.bottomThumbnailBadgeColor,
    this.centerThumbnailOverlay,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final hasImage = thumbnailUrl.isNotEmpty;
    final clampedProgress = progress?.clamp(0.0, 1.0);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm + 2,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Left 16:9 thumbnail
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: Container(
                  width: 118,
                  height: 66,
                  color: AppColors.surfaceSecondary,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasImage)
                        Image.network(
                          thumbnailUrl,
                          fit: BoxFit.cover,
                          loadingBuilder: (ctx, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return Container(color: AppColors.surfaceInteractive);
                          },
                          errorBuilder: (_, _, _) => _buildFallbackThumb(),
                        )
                      else
                        _buildFallbackThumb(),
                      if (topLeftBadge != null && topLeftBadge!.isNotEmpty)
                        Positioned(
                          top: 4,
                          left: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.successSurface,
                              borderRadius: BorderRadius.circular(AppRadius.badge),
                              border: Border.all(
                                color: AppColors.success.withValues(alpha: 0.75),
                              ),
                            ),
                            child: Text(
                              topLeftBadge!,
                              style: TextStyle(
                                color: AppColors.success,
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      if (centerThumbnailOverlay != null)
                        Center(child: centerThumbnailOverlay!),
                      if (bottomThumbnailBadge != null && bottomThumbnailBadge!.isNotEmpty)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: clampedProgress != null ? 3 : 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: bottomThumbnailBadgeColor ?? AppColors.accent,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4),
                                ),
                              ),
                              child: Text(
                                bottomThumbnailBadge!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.onAccent,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (clampedProgress != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            height: 3,
                            color: Colors.black54,
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: clampedProgress,
                              child: Container(color: AppColors.accent),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md + 2),
              // Middle title & metadata
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if ((sourceLabel != null && sourceLabel!.isNotEmpty) ||
                        (metaTrailing != null && metaTrailing!.isNotEmpty)) ...[
                      Row(
                        children: [
                          if (sourceLabel != null && sourceLabel!.isNotEmpty)
                            Flexible(
                              child: Text(
                                sourceLabel!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.caption1Semibold.copyWith(
                                  color: AppColors.accentForeground,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          if (metaTrailing != null && metaTrailing!.isNotEmpty) ...[
                            if (sourceLabel != null && sourceLabel!.isNotEmpty)
                              const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                metaTrailing!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.caption2Medium.copyWith(
                                  color: AppColors.textTertiary,
                                  fontFeatures: AppType.tabular,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption1Regular.copyWith(
                          color: AppColors.textSecondary,
                          fontFeatures: AppType.tabular,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.sm),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackThumb() {
    return Center(
      child: Icon(
        Icons.movie_creation_outlined,
        color: AppColors.textTertiary,
        size: 28,
      ),
    );
  }
}
