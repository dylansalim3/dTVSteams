import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../catalog/parser.dart';
import '../catalog/show_channel.dart';
import '../services/global_search_service.dart';
import '../services/share_service.dart';
import '../services/tv_cast_service.dart';
import 'app_tokens.dart';
import 'send_to_tv_sheet.dart';
import 'show_channel_icon.dart';

/// Unified Share Dialog displaying QR Code, Copy URL, System Share, and optional offline video file transfer.
class ShareDialog extends StatefulWidget {
  final CatalogEpisode episode;
  final int partIndex;
  final String? localFilePath;
  final TvCastPayload? castPayload;

  const ShareDialog({
    super.key,
    required this.episode,
    this.partIndex = 0,
    this.localFilePath,
    this.castPayload,
  });

  @override
  State<ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<ShareDialog> {
  bool _copied = false;
  Timer? _copyTimer;

  @override
  void dispose() {
    _copyTimer?.cancel();
    super.dispose();
  }

  TvCastPayload get effectivePayload =>
      widget.castPayload ??
      TvCastPayload.fromCatalogEpisode(
        widget.episode,
        partIndex: widget.partIndex,
      );

  String get shareUrl => effectivePayload.buildWebUrl();

  String get partLabel {
    if (widget.partIndex < widget.episode.parts.length) {
      return widget.episode.parts[widget.partIndex].label;
    }
    if (widget.castPayload != null &&
        widget.castPayload!.source != GlobalSearchSourceId.tv &&
        widget.partIndex == 0) {
      return '';
    }
    return 'Part ${widget.partIndex + 1}';
  }

  void _copyToClipboard() {
    Clipboard.setData(ClipboardData(text: shareUrl));
    setState(() => _copied = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已複製分享連結到剪貼簿'),
        duration: Duration(seconds: 2),
      ),
    );
    _copyTimer?.cancel();
    _copyTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  void _shareLink() {
    final ep = widget.episode;
    final suffix = partLabel.isNotEmpty ? ' ($partLabel)' : '';
    final shareTitle = '【${ep.title}】$suffix';
    ShareService.shareText('$shareTitle\n$shareUrl', title: shareTitle);
  }

  void _shareLocalFile() {
    if (widget.localFilePath != null && File(widget.localFilePath!).existsSync()) {
      Navigator.of(context).pop();
      final shareTitle = '${widget.episode.title} - $partLabel';
      ShareService.shareVideoFile(widget.localFilePath!, title: shareTitle);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本機影片檔案不存在或已被移動')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final ep = widget.episode;
    final p = effectivePayload;
    final isPortal = p.source != GlobalSearchSourceId.tv;
    final showId = isPortal
        ? p.source.id
        : (ep.showId.isNotEmpty
            ? ep.showId
            : CatalogParser.detectShowId('${ep.title} ${ep.id}'));
    final showName = isPortal
        ? p.source.label
        : (ep.showName.isNotEmpty
            ? ep.showName
            : ShowChannels.getShowName(showId));
    final showEmoji = isPortal ? p.source.emoji : ShowChannels.getEmoji(showId);
    final hasLocalFile = widget.localFilePath != null && File(widget.localFilePath!).existsSync();

    return Dialog(
      backgroundColor: AppColors.surfaceSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.modal),
        side: BorderSide(color: AppColors.borderSeparator, width: 1),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg + 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header Row
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
                    ),
                    child: Icon(Icons.share, color: AppColors.accentForeground, size: 20),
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
                                fallbackEmoji: showEmoji,
                                size: 14,
                                borderRadius: 3,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  partLabel.isNotEmpty ? '$showName · $partLabel' : showName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                        ],
                        Text(
                          ep.title.isNotEmpty ? ep.title : '分享節目影片',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.headlineMedium.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: AppColors.textSecondary, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
                    style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Divider(color: AppColors.borderSeparator, height: 1),
              const SizedBox(height: AppSpacing.lg),

              // QR Code Container
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  boxShadow: AppShadows.dropdown,
                ),
                child: QrImageView(
                  data: shareUrl,
                  version: QrVersions.auto,
                  size: 180,
                  gapless: true,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                ),
              ),
              const SizedBox(height: AppSpacing.md - 2),
              Text(
                '掃描 QR Code 或開啟連結即可在網頁播放；已安裝手機 App 將直接進入 App',
                textAlign: TextAlign.center,
                style: AppType.caption2Medium.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Copy URL Bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md - 2, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.canvas,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(color: AppColors.borderSeparator),
                ),
                child: Row(
                  children: [
                    Icon(Icons.link, size: 16, color: AppColors.textSecondary),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        shareUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption1Regular.copyWith(
                          color: AppColors.textSecondary,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: _copied ? AppColors.success : AppColors.accentForeground,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _copyToClipboard,
                      icon: Icon(_copied ? Icons.check : Icons.copy, size: 14),
                      label: Text(
                        _copied ? '已複製' : '複製',
                        style: AppType.caption1Semibold.copyWith(
                          color: _copied ? AppColors.success : AppColors.accentForeground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Action Buttons Row
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: AppColors.onAccent,
                        elevation: 0,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.control),
                        ),
                      ),
                      onPressed: _shareLink,
                      icon: const Icon(Icons.share, size: 16),
                      label: Text(
                        '分享連結',
                        style: AppType.body2Medium.copyWith(color: AppColors.onAccent),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('share_dialog_send_to_tv_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: BorderSide(color: AppColors.borderDefault),
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.control),
                        ),
                      ),
                      onPressed: () {
                        final payload = effectivePayload;
                        final nav = Navigator.of(context);
                        final hostContext = nav.context;
                        nav.pop();
                        if (hostContext.mounted) {
                          castOrShowSendToTvSheet(hostContext, payload);
                        }
                      },
                      icon: Icon(Icons.cast_rounded, size: 16, color: AppColors.accentForeground),
                      label: Text(
                        '傳送到電視',
                        style: AppType.body2Medium.copyWith(color: AppColors.textPrimary),
                      ),
                    ),
                  ),
                ],
              ),

              // Optional Local Video File Transfer Button
              if (hasLocalFile) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: BorderSide(color: AppColors.borderDefault),
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                      ),
                    ),
                    onPressed: _shareLocalFile,
                    icon: Icon(Icons.video_file_outlined, size: 16, color: AppColors.success),
                    label: Text(
                      '傳送本機離線影片檔 (MP4)',
                      style: AppType.caption1Medium.copyWith(color: AppColors.textPrimary),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Helper function to display the Share Dialog
void showShareDialog(
  BuildContext context,
  CatalogEpisode episode, {
  int partIndex = 0,
  String? localFilePath,
}) {
  showDialog(
    context: context,
    builder: (ctx) => ShareDialog(
      episode: episode,
      partIndex: partIndex,
      localFilePath: localFilePath,
    ),
  );
}

/// Helper function to display the Share Dialog for a VOD portal / cast payload
void showSharePayloadDialog(
  BuildContext context,
  TvCastPayload payload, {
  String? localFilePath,
}) {
  final ep = CatalogEpisode(
    id: payload.id,
    title: payload.title.isNotEmpty ? payload.title : payload.source.label,
    date: '',
    url: payload.detailUrl.isNotEmpty ? payload.detailUrl : payload.id,
    showId: payload.source.id,
    showName: payload.source.label,
    poster: payload.posterUrl,
  );
  showDialog(
    context: context,
    builder: (ctx) => ShareDialog(
      episode: ep,
      partIndex: payload.partIndex,
      localFilePath: localFilePath,
      castPayload: payload,
    ),
  );
}
