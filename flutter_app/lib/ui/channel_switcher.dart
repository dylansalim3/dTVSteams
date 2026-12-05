import 'package:flutter/material.dart';
import '../catalog/show_channel.dart';
import 'app_tokens.dart';
import 'episode_card.dart';
import 'show_channel_icon.dart';

/// Shared top-left navbar branding and active channel/portal pill used across
/// TV Shows, Duboku, and Kubb screens for identical navigation ergonomics.
class BrandChannelNavbarLeft extends StatelessWidget {
  final String emoji;
  final String? iconAsset;
  final String label;
  final VoidCallback onSwitcherTap;
  final bool isCompact;
  final bool isMedium;
  final VoidCallback? onBack;

  const BrandChannelNavbarLeft({
    super.key,
    required this.emoji,
    this.iconAsset,
    required this.label,
    required this.onSwitcherTap,
    required this.isCompact,
    required this.isMedium,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return Flexible(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onBack != null) ...[
            TvFocusableIconButton(
              size: isCompact ? 32 : 36,
              tooltip: '返回',
              icon: Icon(Icons.arrow_back_ios_new_rounded, size: 17, color: AppColors.textPrimary),
              onPressed: onBack!,
            ),
            const SizedBox(width: 2),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(AppRadius.badge),
            ),
            child: Text(
              'dTV',
              style: TextStyle(
                color: AppColors.onAccent,
                fontWeight: FontWeight.w800,
                fontSize: 14,
                letterSpacing: 0.6,
              ),
            ),
          ),
          if (!isCompact) ...[
            const SizedBox(width: 6),
            Text(
              'STEAMS',
              style: AppType.body2Medium.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
          ],
          SizedBox(width: isCompact ? 6 : 10),
          Flexible(
            child: TvFocusableButton(
              onPressed: onSwitcherTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.surfacePrimary,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(color: AppColors.borderSubtle),
                  boxShadow: AppShadows.card,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ShowChannelIcon(
                      iconAsset: iconAsset,
                      showName: label,
                      fallbackEmoji: emoji,
                      size: 16,
                      borderRadius: 3,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption1Semibold,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.arrow_drop_down,
                      color: AppColors.textSecondary,
                      size: 16,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared bottom-sheet channel & portal switcher shared between HomeScreen,
/// DubokuScreen, and KubbScreen. [activeId] is either `'duboku'`, `'kubb'`, or
/// a [ShowChannel.id].
Future<void> showUnifiedChannelPicker({
  required BuildContext context,
  required String activeId,
  required ValueChanged<ShowChannel> onSelectShow,
  required VoidCallback onSelectDuboku,
  required VoidCallback onSelectKubb,
  VoidCallback? onSelectXiaobao,
  VoidCallback? onSelectNunuyy,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      AppColors.watch(ctx);
      final bottomInset = MediaQuery.of(ctx).padding.bottom;
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.85,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceSecondary,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
            border: Border(top: BorderSide(color: AppColors.borderSubtle)),
          ),
          child: SafeArea(
            top: true,
            bottom: true,
            minimum: const EdgeInsets.only(top: AppSpacing.sm),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg + 4,
                AppSpacing.sm,
                AppSpacing.lg + 4,
                (bottomInset + AppSpacing.xl) / 2,
              ),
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
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: AppColors.accentSoft,
                                borderRadius: BorderRadius.circular(AppRadius.sm),
                                border: Border.all(
                                  color: AppColors.accent.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Icon(Icons.tv_rounded, color: AppColors.accent, size: 18),
                            ),
                            const SizedBox(width: AppSpacing.md - 2),
                            Flexible(
                              child: Text(
                                '切換節目頻道 (Channels)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.title3Semibold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TvFocusableIconButton(
                        tooltip: '關閉',
                        size: 36,
                        icon: Icon(Icons.close_rounded, color: AppColors.textSecondary, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs + 2),
                  Text(
                    '選擇您想觀賞的綜藝節目或影劇專區，各頻道具備獨立清單與快取',
                    style: AppType.bodyRegular.copyWith(fontSize: 13),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: _PortalChannelCard(
                          key: const Key('duboku_entry_button'),
                          emoji: '🎬',
                          title: '獨播庫',
                          subtitle: 'Duboku · 港劇 / 陸劇',
                          isSelected: activeId == 'duboku',
                          onTap: () {
                            Navigator.pop(ctx);
                            onSelectDuboku();
                          },
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: _PortalChannelCard(
                          key: const Key('kubb_entry_button'),
                          emoji: '🎥',
                          title: '酷播',
                          subtitle: 'Kubb TV · 港劇 / 影劇',
                          isSelected: activeId == 'kubb',
                          onTap: () {
                            Navigator.pop(ctx);
                            onSelectKubb();
                          },
                        ),
                      ),
                    ],
                  ),
                  if (onSelectXiaobao != null || onSelectNunuyy != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        if (onSelectXiaobao != null)
                          Expanded(
                            child: _PortalChannelCard(
                              key: const Key('xiaobao_entry_button'),
                              emoji: '🍿',
                              title: '小寶影院',
                              subtitle: 'Xiaobao TV · 多線路免廣告',
                              isSelected: activeId == 'xiaobao',
                              onTap: () {
                                Navigator.pop(ctx);
                                onSelectXiaobao();
                              },
                            ),
                          ),
                        if (onSelectXiaobao != null && onSelectNunuyy != null)
                          const SizedBox(width: AppSpacing.sm),
                        if (onSelectNunuyy != null)
                          Expanded(
                            child: _PortalChannelCard(
                              key: const Key('nunuyy_entry_button'),
                              emoji: '🎞️',
                              title: '努努影院',
                              subtitle: 'Nunuyy · 電影劇集動漫',
                              isSelected: activeId == 'nunuyy',
                              onTap: () {
                                Navigator.pop(ctx);
                                onSelectNunuyy();
                              },
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: ShowChannels.all.map((ch) {
                          final isSelected = ch.id == activeId;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: TvFocusableButton(
                              key: ValueKey('channel_picker_item_${ch.id}'),
                              autofocus: isSelected,
                              focusScale: 1.0,
                              borderRadius: BorderRadius.circular(AppRadius.control + 2),
                              onPressed: () {
                                Navigator.pop(ctx);
                                onSelectShow(ch);
                              },
                              child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.lg,
                                    vertical: AppSpacing.md,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected ? AppColors.accentSoft : AppColors.surfaceRaised,
                                    borderRadius: BorderRadius.circular(AppRadius.control + 2),
                                    border: Border.all(
                                      color: isSelected ? AppColors.accent : AppColors.borderSubtle,
                                      width: 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 38,
                                        height: 38,
                                        clipBehavior: Clip.antiAlias,
                                        decoration: BoxDecoration(
                                          color: AppColors.surfacePrimary,
                                          borderRadius: BorderRadius.circular(AppRadius.control),
                                          border: Border.all(
                                            color: isSelected
                                                ? AppColors.accent.withValues(alpha: 0.55)
                                                : AppColors.borderSubtle,
                                          ),
                                        ),
                                        child: Image.asset(
                                          ch.iconAsset,
                                          width: 38,
                                          height: 38,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Image.asset(
                                            ShowChannels.defaultThumbAsset,
                                            width: 38,
                                            height: 38,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.md + 2),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    ch.name,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: AppType.headlineMedium.copyWith(
                                                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: AppSpacing.sm),
                                                Flexible(
                                                  child: Text(
                                                    ch.englishName,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: AppType.caption1Regular.copyWith(
                                                      color: AppColors.textSecondary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              ch.tagline,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppType.caption1Regular.copyWith(
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (isSelected)
                                        Icon(Icons.check_circle_rounded, color: AppColors.accent, size: 20),
                                    ],
                                  ),
                                ),
                              ),
                            );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _PortalChannelCard extends StatelessWidget {
  final String emoji;
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  const _PortalChannelCard({
    super.key,
    required this.emoji,
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusableButton(
      autofocus: isSelected,
      focusScale: 1.0,
      borderRadius: BorderRadius.circular(AppRadius.control + 2),
      onPressed: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 2,
        ),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.accentSoft : AppColors.surfaceRaised,
          borderRadius: BorderRadius.circular(AppRadius.control + 2),
          border: Border.all(
            color: isSelected ? AppColors.accent : AppColors.borderSubtle,
            width: 1,
          ),
        ),
        child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.45)),
                ),
                child: Text(emoji, style: const TextStyle(fontSize: 16)),
              ),
              const SizedBox(width: AppSpacing.sm + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.headlineMedium.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption1Regular.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isSelected ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
                color: isSelected ? AppColors.accent : AppColors.textSecondary,
                size: 18,
              ),
            ],
          ),
        ),
    );
  }
}
