import 'package:flutter/material.dart';
import '../catalog/show_channel.dart';
import 'app_tokens.dart';
import 'show_channel_icon.dart';

/// The 5 separate media sources supported across the app.
enum MediaSourceKind {
  tv('📺', '電視節目'),
  duboku('🎬', '獨播庫'),
  kubb('🎯', '酷播'),
  xiaobao('🍿', '小寶影院'),
  nunuyy('🎞️', '努努影院'),
  huarenok('🏮', '華人影院'),
  kkys20('🍫', '可可影視'),
  girigiri('🌸', 'GiriGiri愛'),
  kazumi('🍙', 'Kazumi'),
  xifanacg('🍜', '稀飯動漫');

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
  if (sid == 'xifanacg' ||
      eid.startsWith('xfan_') ||
      sname.contains('稀飯') ||
      sname.contains('稀饭') ||
      lowerUrl.contains('xifanacg')) {
    return MediaSourceKind.xifanacg;
  }
  if (sid == 'kazumi' ||
      eid.startsWith('kzmi_') ||
      sname.contains('kazumi') ||
      lowerUrl.contains('bgm.tv')) {
    return MediaSourceKind.kazumi;
  }
  if (sid == 'girigiri' ||
      eid.startsWith('giri_') ||
      sname.contains('girigiri') ||
      sname.contains('ギリギリ') ||
      lowerUrl.contains('girigirilove')) {
    return MediaSourceKind.girigiri;
  }
  if (sid == 'kkys20' ||
      eid.startsWith('kkys_') ||
      sname.contains('可可') ||
      lowerUrl.contains('kkys20') ||
      lowerUrl.contains('kekys')) {
    return MediaSourceKind.kkys20;
  }
  if (sid == 'huarenok' ||
      eid.startsWith('hrok_') ||
      sname.contains('華人') ||
      sname.contains('华人') ||
      lowerUrl.contains('huarenok') ||
      lowerUrl.contains('huavod') ||
      lowerUrl.contains('okhuaren')) {
    return MediaSourceKind.huarenok;
  }
  if (sid == 'nunuyy' ||
      eid.startsWith('nnvod_') ||
      sname.contains('努努') ||
      lowerUrl.contains('nunuyy')) {
    return MediaSourceKind.nunuyy;
  }
  if (sid == 'xiaobao' ||
      eid.startsWith('xbtv_') ||
      sname.contains('小寶') ||
      sname.contains('小宝') ||
      lowerUrl.contains('xiaobaotv.tv') ||
      lowerUrl.contains('ibaotv.com')) {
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
class MediaSourceSection extends StatefulWidget {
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
  State<MediaSourceSection> createState() => _MediaSourceSectionState();
}

class _MediaSourceSectionState extends State<MediaSourceSection> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final source = widget.source;
    final expanded = widget.expanded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: AppColors.surfaceSecondary,
          child: InkWell(
            key: Key('source_section_${source.name}'),
            onTap: widget.onToggle,
            onFocusChange: (focused) {
              setState(() => _isFocused = focused);
              if (focused && Scrollable.maybeOf(context) != null) {
                Scrollable.ensureVisible(
                  context,
                  alignment: 0.3,
                  duration: const Duration(milliseconds: 140),
                );
              }
            },
            child: AnimatedContainer(
              duration: AppDurations.focus,
              decoration: BoxDecoration(
                border: _isFocused
                    ? Border.all(color: AppColors.accent, width: 2)
                    : null,
              ),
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
                      '${widget.itemCount}',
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
        if (expanded) ...widget.children,
      ],
    );
  }
}

/// Shared Netflix-inspired clean media list row used across Downloads,
/// Downloaded Show Episodes, Bookmarks (Favorites), and Watch History.
class MediaLibraryRow extends StatefulWidget {
  final String title;
  final String? sourceLabel;
  final String? sourceShowId;
  final String? metaTrailing;
  final String subtitle;
  final String thumbnailUrl;
  final String? fallbackAsset;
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
    this.sourceShowId,
    this.metaTrailing,
    this.thumbnailUrl = '',
    this.fallbackAsset,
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
  State<MediaLibraryRow> createState() => _MediaLibraryRowState();
}

class _MediaLibraryRowState extends State<MediaLibraryRow> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final thumbSrc = widget.thumbnailUrl.trim();
    final isNetworkImage =
        (thumbSrc.startsWith('http://') || thumbSrc.startsWith('https://')) &&
            !thumbSrc.contains('image.tmdb.org');
    final isAssetImage = thumbSrc.startsWith('assets/');
    final clampedProgress = widget.progress?.clamp(0.0, 1.0);
    final bottomThumbnailBadge = widget.bottomThumbnailBadge;
    final topLeftBadge = widget.topLeftBadge;
    final sourceLabel = widget.sourceLabel;
    final metaTrailing = widget.metaTrailing;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onFocusChange: (focused) {
          setState(() => _isFocused = focused);
          if (focused && Scrollable.maybeOf(context) != null) {
            Scrollable.ensureVisible(
              context,
              alignment: 0.35,
              duration: const Duration(milliseconds: 140),
            );
          }
        },
        child: AnimatedContainer(
          duration: AppDurations.focus,
          decoration: _isFocused
              ? BoxDecoration(
                  color: AppColors.accentSoft.withValues(alpha: 0.35),
                  border: Border.all(color: AppColors.accent, width: 2),
                )
              : null,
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
                      if (isNetworkImage)
                        Image.network(
                          thumbSrc,
                          fit: BoxFit.cover,
                          loadingBuilder: (ctx, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            // Show the show artwork while the poster loads, so a
                            // slow or offline network never leaves a blank tile.
                            return _buildFallbackThumb();
                          },
                          errorBuilder: (_, _, _) => _buildFallbackThumb(),
                        )
                      else if (isAssetImage)
                        Image.asset(
                          thumbSrc,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _buildFallbackThumb(),
                        )
                      else
                        _buildFallbackThumb(),
                      if (topLeftBadge != null && topLeftBadge.isNotEmpty)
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
                              topLeftBadge,
                              style: TextStyle(
                                color: AppColors.success,
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      if (isNetworkImage &&
                          widget.sourceShowId != null &&
                          widget.sourceShowId!.isNotEmpty &&
                          (topLeftBadge == null || topLeftBadge.isEmpty))
                        Positioned(
                          top: 4,
                          left: 4,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                                width: 0.75,
                              ),
                              boxShadow: AppShadows.card,
                            ),
                            child: ShowChannelIcon(
                              showId: widget.sourceShowId!,
                              size: 18,
                              borderRadius: 3.5,
                            ),
                          ),
                        ),
                      if (widget.centerThumbnailOverlay != null)
                        Center(child: widget.centerThumbnailOverlay!),
                      if (bottomThumbnailBadge != null && bottomThumbnailBadge.isNotEmpty)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: clampedProgress != null ? 3 : 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: widget.bottomThumbnailBadgeColor ?? AppColors.accent,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4),
                                ),
                              ),
                              child: Text(
                                bottomThumbnailBadge,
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
                    if ((sourceLabel != null && sourceLabel.isNotEmpty) ||
                        (metaTrailing != null && metaTrailing.isNotEmpty)) ...[
                      Row(
                        children: [
                          if (sourceLabel != null && sourceLabel.isNotEmpty) ...[
                            if (widget.sourceShowId != null && widget.sourceShowId!.isNotEmpty) ...[
                              ShowChannelIcon(
                                showId: widget.sourceShowId!,
                                showName: sourceLabel,
                                size: 13,
                                borderRadius: 3,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                sourceLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.caption1Semibold.copyWith(
                                  color: AppColors.accentForeground,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                          if (metaTrailing != null && metaTrailing.isNotEmpty) ...[
                            if (sourceLabel != null && sourceLabel.isNotEmpty)
                              const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                metaTrailing,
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
                      widget.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    if (widget.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        widget.subtitle,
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
              if (widget.trailing != null) ...[
                const SizedBox(width: AppSpacing.sm),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackThumb() {
    final fallback = widget.fallbackAsset?.trim();
    if (fallback != null && fallback.isNotEmpty && fallback != ShowChannels.defaultThumbAsset) {
      return Image.asset(
        fallback,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Image.asset(
          ShowChannels.defaultThumbAsset,
          fit: BoxFit.cover,
        ),
      );
    }
    return Image.asset(
      ShowChannels.defaultThumbAsset,
      fit: BoxFit.cover,
    );
  }
}
