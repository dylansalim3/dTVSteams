import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../services/tv_cast_service.dart';
import 'app_tokens.dart';
import 'tv_focus.dart';

Future<void> showSendToTvSheet(
  BuildContext context,
  TvCastPayload payload, {
  TvCastSenderService? senderService,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _SendToTvSheetContent(
      payload: payload,
      senderService: senderService ?? TvCastSenderService(),
    ),
  );
}

class _SendToTvSheetContent extends StatefulWidget {
  final TvCastPayload payload;
  final TvCastSenderService senderService;

  const _SendToTvSheetContent({
    required this.payload,
    required this.senderService,
  });

  @override
  State<_SendToTvSheetContent> createState() => _SendToTvSheetContentState();
}

class _SendToTvSheetContentState extends State<_SendToTvSheetContent> {
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _pairCodeController = TextEditingController();
  List<TvCastTarget> _targets = [];
  bool _isScanning = true;
  bool _isSending = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _initTargets();
  }

  @override
  void dispose() {
    _hostController.dispose();
    _pairCodeController.dispose();
    super.dispose();
  }

  Future<void> _initTargets() async {
    final savedCode = await widget.senderService.loadSavedPairingCode();
    if (mounted && savedCode.isNotEmpty && _pairCodeController.text.isEmpty) {
      setState(() {
        _pairCodeController.text = savedCode;
      });
    }
    final saved = await widget.senderService.loadSavedTargets();
    if (mounted && saved.isNotEmpty) {
      setState(() {
        _targets = saved;
        if (_hostController.text.isEmpty) {
          _hostController.text = saved.first.displayAddress;
        }
      });
    }
    await _scanTvs();
  }

  Future<void> _scanTvs() async {
    setState(() {
      _isScanning = true;
      _statusMessage = null;
      _isError = false;
    });
    final discovered = await widget.senderService.discoverTvs();
    if (!mounted) return;
    final merged = <TvCastTarget>[...discovered];
    final saved = await widget.senderService.loadSavedTargets();
    for (final s in saved) {
      if (!merged.contains(s)) merged.add(s);
    }
    setState(() {
      _targets = merged;
      _isScanning = false;
      if (_hostController.text.isEmpty && merged.isNotEmpty) {
        _hostController.text = merged.first.displayAddress;
      }
    });
  }

  Future<void> _sendToTarget(TvCastTarget target) async {
    setState(() {
      _isSending = true;
      _statusMessage = '正在傳送至 ${target.name} (${target.displayAddress})...';
      _isError = false;
    });
    final err = await widget.senderService.sendToTv(target, widget.payload);
    if (!mounted) return;
    if (err == null) {
      setState(() {
        _isSending = false;
        _isError = false;
        _statusMessage = '已傳送到 ${target.name}！';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已傳送到 ${target.name}：${widget.payload.title.isNotEmpty ? widget.payload.title : widget.payload.id}')),
      );
      Navigator.of(context).pop();
    } else {
      setState(() {
        _isSending = false;
        _isError = true;
        _statusMessage = err;
      });
    }
  }

  Future<void> _sendManual() async {
    final target = TvCastSenderService.parseManualAddress(_hostController.text);
    if (target == null) {
      setState(() {
        _isError = true;
        _statusMessage = '請輸入有效的電視 IP 位址，例如 192.168.1.50';
      });
      return;
    }
    await _sendToTarget(target);
  }

  Future<void> _sendViaPairingCode() async {
    final code = TvCastSenderService.normalizePairingCode(_pairCodeController.text);
    if (code == null) {
      setState(() {
        _isError = true;
        _statusMessage = '請輸入 4 至 8 位電視配對碼（例如 A8K2MP）';
      });
      return;
    }
    setState(() {
      _isSending = true;
      _statusMessage = '正在透過配對碼 $code 推播到電視...';
      _isError = false;
    });
    final err = await widget.senderService.sendViaPairingCode(code, widget.payload);
    if (!mounted) return;
    if (err == null) {
      setState(() {
        _isSending = false;
        _isError = false;
        _statusMessage = '已透過配對碼 $code 推播到電視！';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已透過配對碼 $code 推播：${widget.payload.title.isNotEmpty ? widget.payload.title : widget.payload.id}',
          ),
        ),
      );
      Navigator.of(context).pop();
    } else {
      setState(() {
        _isSending = false;
        _isError = true;
        _statusMessage = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final webUrl = widget.payload.buildWebUrl();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceSecondary,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
          border: Border(top: BorderSide(color: AppColors.borderSubtle)),
        ),
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg + 2, AppSpacing.md, AppSpacing.lg + 2, AppSpacing.xl),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
                    ),
                    child: Icon(Icons.cast_rounded, color: AppColors.accentForeground, size: 20),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('傳送到電視 (Send to TV)', style: AppType.title3Semibold),
                        Text(
                          widget.payload.title.isNotEmpty ? widget.payload.title : widget.payload.id,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: AppColors.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '同一 Wi-Fi 下的電視裝置',
                    style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary),
                  ),
                  TextButton.icon(
                    onPressed: _isScanning ? null : _scanTvs,
                    icon: _isScanning
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
                          )
                        : const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(_isScanning ? '探索中...' : '重新掃描'),
                  ),
                ],
              ),
              if (_targets.isEmpty && !_isScanning)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.surfacePrimary,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(color: AppColors.borderSeparator),
                  ),
                  child: Text(
                    '尚未自動找到電視。請確認電視已開啟 dTVSteams TV 且與手機連至同一 Wi-Fi，或在下方輸入電視畫面顯示的 IP。',
                    style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary, height: 1.4),
                  ),
                )
              else
                ..._targets.map(
                  (t) => Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs + 2),
                    child: TvFocusableButton(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      onPressed: _isSending ? () {} : () => _sendToTarget(t),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm + 2),
                        decoration: BoxDecoration(
                          color: AppColors.surfacePrimary,
                          borderRadius: BorderRadius.circular(AppRadius.control),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.tv_rounded, color: AppColors.accentForeground, size: 22),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(t.name, style: AppType.body2Medium),
                                  Text(
                                    t.displayAddress,
                                    style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: AppColors.accent,
                                borderRadius: BorderRadius.circular(AppRadius.sm),
                              ),
                              child: Text(
                                '傳送',
                                style: AppType.caption1Semibold.copyWith(color: AppColors.onAccent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              Text(
                '電視配對碼推播（推薦 Samsung TV / 瀏覽器）',
                style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('send_to_tv_pair_code_input'),
                      controller: _pairCodeController,
                      style: AppType.body2Medium,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        hintText: '輸入 6 位電視配對碼（例如 A8K2MP）',
                        hintStyle: AppType.caption1Regular.copyWith(color: AppColors.textTertiary),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        filled: true,
                        fillColor: AppColors.surfacePrimary,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.control),
                          borderSide: BorderSide(color: AppColors.borderSubtle),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ElevatedButton(
                    key: const Key('send_to_tv_pair_send_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: AppColors.onAccent,
                      minimumSize: const Size(76, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                    ),
                    onPressed: _isSending ? null : _sendViaPairingCode,
                    child: const Text('推播'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                '手動輸入同 Wi-Fi 電視接收網址或 IP',
                style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('send_to_tv_host_input'),
                      controller: _hostController,
                      style: AppType.body2Medium,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        hintText: '例如 192.168.1.50 或 192.168.1.50:8788',
                        hintStyle: AppType.caption1Regular.copyWith(color: AppColors.textTertiary),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        filled: true,
                        fillColor: AppColors.surfacePrimary,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.control),
                          borderSide: BorderSide(color: AppColors.borderSubtle),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ElevatedButton(
                    key: const Key('send_to_tv_manual_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: AppColors.onAccent,
                      minimumSize: const Size(76, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                    ),
                    onPressed: _isSending ? null : _sendManual,
                    child: const Text('傳送'),
                  ),
                ],
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _statusMessage!,
                  style: AppType.caption1Medium.copyWith(
                    color: _isError ? AppColors.accentForeground : AppColors.success,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      webUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption1Regular.copyWith(color: AppColors.textTertiary),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: webUrl));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已複製影片連結')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 15),
                    label: const Text('複製連結'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showTvCastReceiverDialog(BuildContext context) async {
  final receiver = TvCastReceiverService();
  if (!receiver.isRunning) {
    await receiver.start();
  }
  final url = await receiver.receiverUrl();
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      AppColors.watch(ctx);
      return AlertDialog(
        backgroundColor: AppColors.surfaceSecondary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.modal)),
        title: Row(
          children: [
            Icon(Icons.cast_connected_rounded, color: AppColors.accentForeground, size: 22),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text('接收手機推播 (Send to TV)', style: AppType.title3Semibold)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                receiver.isRunning && url != null
                    ? '🟢 接收服務已啟動，手機可於同一 Wi-Fi 下自動探索或掃描 QR Code 傳送影片連結。'
                    : '⚠ 尚未取得區域網路位址，請確認裝置已連上 Wi-Fi。',
                style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary, height: 1.4),
              ),
              if (url != null) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                  ),
                  child: QrImageView(
                    data: url,
                    version: QrVersions.auto,
                    size: 164,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfacePrimary,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(color: AppColors.borderSeparator),
                  ),
                  child: Text(
                    url,
                    textAlign: TextAlign.center,
                    style: AppType.body2Medium.copyWith(color: AppColors.textPrimary),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (url != null)
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: url));
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text('已複製：$url')),
                );
              },
              child: const Text('複製網址'),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('關閉'),
          ),
        ],
      );
    },
  );
}
