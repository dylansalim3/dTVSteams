import 'package:flutter/material.dart';
import '../catalog/show_channel.dart';

/// Shared compact rounded show artwork badge replacing emoji show indicators
/// across navbars, episode cards, grids, downloads, favorites, history & share sheets.
class ShowChannelIcon extends StatelessWidget {
  final String showId;
  final String? iconAsset;
  final String showName;
  final String? fallbackEmoji;
  final double size;
  final double borderRadius;

  const ShowChannelIcon({
    super.key,
    this.showId = '',
    this.iconAsset,
    this.showName = '',
    this.fallbackEmoji,
    this.size = 14,
    this.borderRadius = 3,
  });

  @override
  Widget build(BuildContext context) {
    final direct = iconAsset?.trim();
    final matched = (direct != null && direct.isNotEmpty)
        ? direct
        : (ShowChannels.getShowAsset(showId) ??
            ShowChannels.findChannelForEpisode(
              showId: showId,
              title: showName,
            )?.iconAsset);

    if (matched != null && matched.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Image.asset(
          matched,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Image.asset(
            ShowChannels.defaultThumbAsset,
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
      );
    }

    final emoji = fallbackEmoji ?? ShowChannels.getEmoji(showId);
    return Text(
      emoji,
      style: TextStyle(fontSize: size * 0.85, height: 1.0),
    );
  }
}
