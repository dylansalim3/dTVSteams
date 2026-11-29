import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../catalog/parser.dart';
import '../services/favorites_manager.dart';
import 'app_tokens.dart';
import 'episode_card.dart';
import 'player_screen.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  final FavoritesManager _favoritesManager = FavoritesManager();

  @override
  void initState() {
    super.initState();
    _favoritesManager.addListener(_onFavoritesUpdate);
    _favoritesManager.init();
  }

  @override
  void dispose() {
    _favoritesManager.removeListener(_onFavoritesUpdate);
    super.dispose();
  }

  void _onFavoritesUpdate() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final favorites = _favoritesManager.favoriteEpisodes;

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
            Icon(Icons.favorite, color: AppColors.accentForeground, size: 20),
            const SizedBox(width: AppSpacing.sm),
            Text('我的收藏 (Favorites)', style: AppType.title3Semibold),
            if (favorites.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '${favorites.length}',
                  style: AppType.caption1Semibold.copyWith(
                    color: AppColors.accentForeground,
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (favorites.isNotEmpty)
            IconButton(
              icon: Icon(Icons.delete_sweep_outlined, color: AppColors.textSecondary),
              tooltip: '清空所有收藏',
              onPressed: () => FavoritesBody.confirmClearAll(context, _favoritesManager),
            ),
        ],
      ),
      body: const SafeArea(
        top: false,
        child: FavoritesBody(),
      ),
    ),
    );
  }
}

/// Reusable favorites list body embedded in [FavoritesScreen] and [DownloadsScreen].
class FavoritesBody extends StatefulWidget {
  final String? showIdFilter;
  final void Function(CatalogEpisode ep)? onOpenDetail;

  const FavoritesBody({
    super.key,
    this.showIdFilter,
    this.onOpenDetail,
  });

  static bool matchesShowFilter(CatalogEpisode ep, String? showIdFilter) {
    if (showIdFilter == null || showIdFilter.isEmpty) return true;
    if (showIdFilter == 'dbku') {
      return ep.showId == 'dbku' || ep.id.startsWith('dbku_');
    }
    if (showIdFilter == 'kubb') {
      return ep.showId == 'kubb' || ep.id.startsWith('kubb_');
    }
    if (showIdFilter == 'xiaobao') {
      return ep.showId == 'xiaobao' || ep.id.startsWith('xbtv_');
    }
    return ep.showId == showIdFilter;
  }

  static void confirmClearAll(
    BuildContext context,
    FavoritesManager manager, {
    String? showIdFilter,
  }) {
    final isScopedDuboku = showIdFilter == 'dbku';
    final isScopedKubb = showIdFilter == 'kubb';
    final isScopedXiaobao = showIdFilter == 'xiaobao';
    final scopedName = isScopedXiaobao
        ? '小寶影院'
        : (isScopedKubb ? '酷播' : (isScopedDuboku ? '獨播庫' : ''));
    final isScoped = isScopedDuboku || isScopedKubb || isScopedXiaobao;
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
              isScoped ? '清空$scopedName收藏？' : '清空所有收藏？',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
            ),
          ],
        ),
        content: Text(
          isScoped
              ? '確定要清空所有$scopedName收藏的影片嗎？不會影響其他電視節目收藏。'
              : '確定要清空所有收藏的節目嗎？此操作將移除全部收藏項目。',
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
                final targets = manager.favoriteEpisodes
                    .where((ep) => matchesShowFilter(ep, showIdFilter))
                    .map((ep) => ep.id)
                    .toList();
                for (final id in targets) {
                  await manager.removeFavorite(id);
                }
              } else {
                await manager.clearAll();
              }
              if (!context.mounted) return;
              HapticFeedback.lightImpact();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(isScoped ? '已清空獨播庫收藏' : '已清空所有收藏'),
                  duration: const Duration(milliseconds: 1500),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            child: const Text('清空收藏'),
          ),
        ],
      ),
    );
  }

  @override
  State<FavoritesBody> createState() => _FavoritesBodyState();
}

class _FavoritesBodyState extends State<FavoritesBody> {
  final FavoritesManager _favoritesManager = FavoritesManager();

  @override
  void initState() {
    super.initState();
    _favoritesManager.addListener(_onFavoritesUpdate);
    _favoritesManager.init();
  }

  @override
  void dispose() {
    _favoritesManager.removeListener(_onFavoritesUpdate);
    super.dispose();
  }

  void _onFavoritesUpdate() {
    if (mounted) setState(() {});
  }

  void _playEpisode(CatalogEpisode ep, int partIndex) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NativePlayerScreen(
          episode: ep,
          initialPartIndex: partIndex,
          playlist: _favoritesManager.favoriteEpisodes,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final favorites = _favoritesManager.favoriteEpisodes
        .where((ep) => FavoritesBody.matchesShowFilter(ep, widget.showIdFilter))
        .toList();
    final isScopedDuboku = widget.showIdFilter == 'dbku';
    final isScopedKubb = widget.showIdFilter == 'kubb';
    final scopedName = isScopedKubb ? '酷播' : (isScopedDuboku ? '獨播庫' : '');
    final isScoped = isScopedDuboku || isScopedKubb;
    if (favorites.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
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
                  Icons.favorite_border,
                  size: 28,
                  color: AppColors.accentForeground,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                isScoped ? '尚未加入$scopedName收藏' : '尚未加入任何收藏',
                style: AppType.title3Semibold,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                isScoped
                    ? '在$scopedName影片詳情頁或播放器點擊收藏按鈕，即可快速整理喜愛的劇集！'
                    : '在首頁或播放器點擊收藏按鈕，即可集中整理喜愛的集數！',
                textAlign: TextAlign.center,
                style: AppType.body2Medium.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                icon: const Icon(Icons.explore_outlined, size: 18),
                label: Text(
                  isScoped ? '返回瀏覽$scopedName' : '瀏覽節目清單',
                  style: AppType.bodyMedium.copyWith(color: AppColors.onAccent),
                ),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: favorites.length,
      itemBuilder: (context, index) {
        final ep = favorites[index];
        final hasCatalogDetail = ep.showId == 'dbku' ||
            ep.id.startsWith('dbku_') ||
            ep.showId == 'kubb' ||
            ep.id.startsWith('kubb_') ||
            ep.showId == 'xiaobao' ||
            ep.id.startsWith('xbtv_');
        return YouTubeEpisodeCard(
          key: ValueKey('fav_${ep.id}'),
          episode: ep,
          onPlayTapped: () => _playEpisode(ep, 0),
          onPartTapped: (partIdx) => _playEpisode(ep, partIdx),
          onDetailTapped: (hasCatalogDetail && widget.onOpenDetail != null) ? () => widget.onOpenDetail!(ep) : null,
        );
      },
    );
  }
}
