import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../services/tv_cast_service.dart';
import 'app_tokens.dart';
import 'tv_focus.dart';

Future<void> showCastDeviceSheet(
  BuildContext context, {
  TvCastPayload? currentPayload,
  TvCastSenderService? senderService,
  TvCastSessionManager? sessionManager,
  String? initialError,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _SendToTvSheetContent(
      payload: currentPayload,
      senderService: senderService ?? TvCastSenderService(),
      sessionManager: sessionManager ?? TvCastSessionManager.instance,
      initialError: initialError,
    ),
  );
}

Future<void> showSendToTvSheet(
  BuildContext context,
  TvCastPayload payload, {
  TvCastSenderService? senderService,
  TvCastSessionManager? sessionManager,
}) {
  return showCastDeviceSheet(
    context,
    currentPayload: payload,
    senderService: senderService,
    sessionManager: sessionManager,
  );
}

Future<void> castOrShowSendToTvSheet(
  BuildContext context,
  TvCastPayload payload, {
  TvCastSenderService? senderService,
  TvCastSessionManager? sessionManager,
}) async {
  final session = sessionManager ?? TvCastSessionManager.instance;
  final effectiveSender = senderService ?? TvCastSenderService();
  if (!session.isConnected) {
    return showCastDeviceSheet(
      context,
      currentPayload: payload,
      senderService: effectiveSender,
      sessionManager: session,
    );
  }

  final messenger = ScaffoldMessenger.maybeOf(context);
  final err = await session.castPayload(payload, sender: effectiveSender);
  if (!context.mounted) return;
  if (err == null) {
    final displayTitle = payload.title.isNotEmpty ? payload.title : payload.id;
    messenger?.removeCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('已投放到 ${session.connectedLabel}：$displayTitle'),
        action: SnackBarAction(
          label: '切換裝置',
          onPressed: () {
            if (!context.mounted) return;
            showCastDeviceSheet(
              context,
              currentPayload: payload,
              senderService: effectiveSender,
              sessionManager: session,
            );
          },
        ),
      ),
    );
    return;
  }

  return showCastDeviceSheet(
    context,
    currentPayload: payload,
    senderService: effectiveSender,
    sessionManager: session,
    initialError: err,
  );
}

class _SendToTvSheetContent extends StatefulWidget {
  final TvCastPayload? payload;
  final TvCastSenderService senderService;
  final TvCastSessionManager sessionManager;
  final String? initialError;

  const _SendToTvSheetContent({
    this.payload,
    required this.senderService,
    required this.sessionManager,
    this.initialError,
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
    if (widget.initialError != null && widget.initialError!.isNotEmpty) {
      _statusMessage = widget.initialError;
      _isError = true;
    }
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
    final payload = widget.payload;
    if (payload == null) {
      await widget.sessionManager.connectToTarget(target, sender: widget.senderService);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已連結電視：${target.name}')),
      );
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _isSending = true;
      _statusMessage = '正在傳送至 ${target.name} (${target.displayAddress})...';
      _isError = false;
    });
    final err = await widget.senderService.sendToTv(target, payload);
    if (!mounted) return;
    if (err == null) {
      await widget.sessionManager.connectToTarget(target, sender: widget.senderService);
      widget.sessionManager.recordLastCast(payload);
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _isError = false;
        _statusMessage = '已傳送到 ${target.name}！';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已傳送到 ${target.name}：${payload.title.isNotEmpty ? payload.title : payload.id}')),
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
    final payload = widget.payload;
    if (payload == null) {
      await widget.sessionManager.connectToPairingCode(code, sender: widget.senderService);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已連結電視配對碼 $code，點擊影片即可投放到電視')),
      );
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _isSending = true;
      _statusMessage = '正在透過配對碼 $code 推播到電視...';
      _isError = false;
    });
    final err = await widget.senderService.sendViaPairingCode(code, payload);
    if (!mounted) return;
    if (err == null) {
      await widget.sessionManager.connectToPairingCode(code, sender: widget.senderService);
      widget.sessionManager.recordLastCast(payload);
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _isError = false;
        _statusMessage = '已透過配對碼 $code 推播到電視！';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已透過配對碼 $code 推播：${payload.title.isNotEmpty ? payload.title : payload.id}',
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

  Future<void> _sendRemoteCmd(String command, {int deltaSec = 0}) async {
    final err = await widget.sessionManager.sendRemoteCommand(
      command,
      deltaSec: deltaSec,
      sender: widget.senderService,
    );
    if (!mounted) return;
    setState(() {
      if (err != null) {
        _isError = true;
        _statusMessage = err;
      } else {
        _isError = false;
        _statusMessage = switch (command) {
          'pause' => '已暫停電視播放',
          'play' => '已恢復電視播放',
          'togglePlay' => widget.sessionManager.isRemotePaused ? '已暫停電視播放' : '已恢復電視播放',
          'seekBy' => deltaSec > 0 ? '電視快轉 +$deltaSec秒' : '電視倒轉 $deltaSec秒',
          'stop' => '已停止電視播放',
          _ => '已傳送控制指令',
        };
      }
    });
  }

  Future<void> _castPayloadToCurrentSession() async {
    final payload = widget.payload;
    if (payload == null || !widget.sessionManager.isConnected) return;
    setState(() {
      _isSending = true;
      _statusMessage = '正在投放到 ${widget.sessionManager.connectedLabel}...';
      _isError = false;
    });
    final err = await widget.sessionManager.castPayload(payload, sender: widget.senderService);
    if (!mounted) return;
    if (err == null) {
      setState(() {
        _isSending = false;
        _isError = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已投放到 ${widget.sessionManager.connectedLabel}：${payload.title.isNotEmpty ? payload.title : payload.id}',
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
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom;
    final systemBottomPadding =
        mq.viewPadding.bottom > mq.padding.bottom ? mq.viewPadding.bottom : mq.padding.bottom;
    final maxSheetHeight = (mq.size.height - mq.viewPadding.top) * 0.85;
    final payload = widget.payload;
    final webUrl = payload?.buildWebUrl() ?? 'https://dtvsteams.pages.dev/';
    final session = widget.sessionManager;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceSecondary,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
            border: Border(top: BorderSide(color: AppColors.borderSubtle)),
          ),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg + 2,
            AppSpacing.md,
            AppSpacing.lg + 2,
            systemBottomPadding + AppSpacing.xl,
          ),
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
                    child: Icon(
                      session.isConnected ? Icons.cast_connected_rounded : Icons.cast_rounded,
                      color: AppColors.accentForeground,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          payload != null ? '傳送到電視 (Send to TV)' : '投放到電視 (Cast)',
                          style: AppType.title3Semibold,
                        ),
                        Text(
                          payload != null
                              ? (payload.title.isNotEmpty ? payload.title : payload.id)
                              : (session.isConnected
                                  ? '已連線至 ${session.connectedLabel}'
                                  : '連結電視後可直接點選影片投放播放'),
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
              const SizedBox(height: AppSpacing.xs),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (session.isConnected) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  key: const Key('cast_connected_session_card'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(color: AppColors.accent.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.cast_connected_rounded, color: AppColors.accentForeground, size: 20),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '已連線：${session.connectedLabel}',
                                  style: AppType.body2Medium.copyWith(color: AppColors.textPrimary),
                                ),
                                Text(
                                  session.lastCastPayload != null &&
                                          session.lastCastPayload!.title.isNotEmpty
                                      ? '最近投放：${session.lastCastPayload!.title}'
                                      : session.connectedSubtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            key: const Key('cast_disconnect_btn'),
                            onPressed: () {
                              session.disconnect();
                              setState(() {
                                _statusMessage = '已中斷電視投放連線';
                                _isError = false;
                              });
                            },
                            child: Text(
                              '中斷連線',
                              style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const Key('cast_remote_rewind_btn'),
                              onPressed: _isSending ? null : () => _sendRemoteCmd('seekBy', deltaSec: -10),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                minimumSize: const Size(0, 36),
                              ),
                              child: const Text('-10s'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              key: const Key('cast_remote_play_pause_btn'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.surfaceSecondary,
                                foregroundColor: AppColors.textPrimary,
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(AppRadius.control),
                                ),
                              ),
                              onPressed: _isSending ? null : () => _sendRemoteCmd('togglePlay'),
                              icon: Icon(
                                session.isRemotePaused
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_rounded,
                                size: 18,
                              ),
                              label: Text(session.isRemotePaused ? '播放' : '暫停'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: OutlinedButton(
                              key: const Key('cast_remote_forward_btn'),
                              onPressed: _isSending ? null : () => _sendRemoteCmd('seekBy', deltaSec: 10),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                minimumSize: const Size(0, 36),
                              ),
                              child: const Text('+10s'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            key: const Key('cast_remote_stop_btn'),
                            tooltip: '停止電視播放',
                            onPressed: _isSending ? null : () => _sendRemoteCmd('stop'),
                            icon: Icon(Icons.stop_circle_outlined, color: AppColors.textSecondary, size: 22),
                          ),
                        ],
                      ),
                      if (payload != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            key: const Key('cast_now_to_connected_btn'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accent,
                              foregroundColor: AppColors.onAccent,
                              minimumSize: const Size(0, 40),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppRadius.control),
                              ),
                            ),
                            onPressed: _isSending ? null : _castPayloadToCurrentSession,
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: Text('立即投放到 ${session.connectedLabel}'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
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
                            Icon(
                              t.kind == TvCastTargetKind.dlna
                                  ? Icons.connected_tv_rounded
                                  : Icons.tv_rounded,
                              color: AppColors.accentForeground,
                              size: 22,
                            ),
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
                                payload != null ? '傳送' : '連線',
                                style: AppType.caption1Semibold.copyWith(color: AppColors.onAccent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.xs),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('cast_system_settings_btn'),
                  onPressed: () async {
                    final opened = await TvCastSenderService.openSystemCastSettings();
                    if (!opened && context.mounted) {
                      setState(() {
                        _isError = false;
                        _statusMessage = '請至系統設定 → 已連線裝置 / 無線投影開啟 Chromecast 或螢幕鏡像。';
                      });
                    }
                  },
                  icon: const Icon(Icons.cast_connected_rounded, size: 16),
                  label: const Text('開啟系統無線投放 / Chromecast 設定'),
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
                    child: Text(payload != null ? '推播' : '連線'),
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
                    child: Text(payload != null ? '傳送' : '連線'),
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
              if (payload != null) ...[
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
                    ],
                  ),
                ),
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

/// YouTube-style sticky bottom mini Cast control bar when connected to a TV.
class YouTubeMiniCastBar extends StatelessWidget {
  final TvCastSessionManager? sessionManager;
  final VoidCallback onTap;

  const YouTubeMiniCastBar({
    super.key,
    this.sessionManager,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final session = sessionManager ?? TvCastSessionManager.instance;
    if (!session.isConnected) return const SizedBox.shrink();

    final lastTitle = session.lastCastPayload?.title.trim() ?? '';
    final subtitle = lastTitle.isNotEmpty
        ? '正在投放：$lastTitle'
        : '點選任意影片即可在電視播放';

    return Material(
      color: AppColors.surfaceSecondary,
      child: InkWell(
        key: const Key('youtube_mini_cast_bar'),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.borderSeparator)),
          ),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm + 2,
            AppSpacing.sm,
            (MediaQuery.of(context).viewPadding.bottom > MediaQuery.of(context).padding.bottom
                    ? MediaQuery.of(context).viewPadding.bottom
                    : MediaQuery.of(context).padding.bottom) +
                AppSpacing.sm +
                2,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.cast_connected_rounded,
                  color: AppColors.accentForeground,
                  size: 19,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '已連線至 ${session.connectedLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.body2Medium.copyWith(color: AppColors.textPrimary),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('mini_cast_play_pause_btn'),
                tooltip: session.isRemotePaused ? '在電視繼續播放' : '暫停電視播放',
                onPressed: () => session.sendRemoteCommand('togglePlay'),
                icon: Icon(
                  session.isRemotePaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  color: AppColors.textPrimary,
                  size: 22,
                ),
              ),
              TextButton(
                key: const Key('mini_cast_disconnect_btn'),
                onPressed: () => session.disconnect(),
                child: Text(
                  '中斷',
                  style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
