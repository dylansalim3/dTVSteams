import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../catalog/parser.dart';
import '../catalog/show_channel.dart';
import '../duboku/duboku_models.dart';
import '../duboku/duboku_service.dart';
import '../girigiri/girigiri_models.dart';
import '../girigiri/girigiri_service.dart';
import '../huarenok/huarenok_models.dart';
import '../huarenok/huarenok_service.dart';
import '../kazumi/kazumi_models.dart';
import '../kazumi/kazumi_service.dart';
import '../kkys20/kkys20_models.dart';
import '../kkys20/kkys20_service.dart';
import '../kubb/kubb_models.dart';
import '../kubb/kubb_service.dart';
import '../main.dart';
import '../nunuyy/nunuyy_models.dart';
import '../nunuyy/nunuyy_service.dart';
import '../xiaobao/xiaobao_models.dart';
import '../xiaobao/xiaobao_service.dart';
import '../xifanacg/xifanacg_models.dart';
import '../xifanacg/xifanacg_service.dart';
import '../services/download_manager.dart';
import '../services/favorites_manager.dart';
import '../services/playback_history_manager.dart';
import '../services/tv_mode_service.dart';
import 'app_tokens.dart';
import 'delete_selection_sheet.dart';
import 'duboku_screen.dart';
import 'favorites_screen.dart';
import 'girigiri_screen.dart';
import 'history_screen.dart';
import 'huarenok_screen.dart';
import 'kazumi_screen.dart';
import 'kkys20_screen.dart';
import 'kubb_screen.dart';
import 'media_library_row.dart';
import 'nunuyy_screen.dart';
import 'player_screen.dart';
import 'show_channel_icon.dart';
import 'storage_location_sheet.dart';
import 'xiaobao_screen.dart';
import 'xifanacg_screen.dart';

class DownloadsScreen extends StatefulWidget {
  final int initialTabIndex;
  final bool dubokuOnly;
  final DubokuService? dubokuService;
  final bool kubbOnly;
  final KubbService? kubbService;
  final bool xiaobaoOnly;
  final XiaobaoService? xiaobaoService;
  final bool nunuyyOnly;
  final NunuyyService? nunuyyService;
  final bool huarenokOnly;
  final HuarenokService? huarenokService;
  final bool kkys20Only;
  final Kkys20Service? kkys20Service;
  final bool girigiriOnly;
  final GirigiriService? girigiriService;
  final bool kazumiOnly;
  final KazumiService? kazumiService;
  final bool xifanacgOnly;
  final XifanacgService? xifanacgService;

  const DownloadsScreen({
    super.key,
    this.initialTabIndex = 0,
    this.dubokuOnly = false,
    this.dubokuService,
    this.kubbOnly = false,
    this.kubbService,
    this.xiaobaoOnly = false,
    this.xiaobaoService,
    this.nunuyyOnly = false,
    this.nunuyyService,
    this.huarenokOnly = false,
    this.huarenokService,
    this.kkys20Only = false,
    this.kkys20Service,
    this.girigiriOnly = false,
    this.girigiriService,
    this.kazumiOnly = false,
    this.kazumiService,
    this.xifanacgOnly = false,
    this.xifanacgService,
  });

  /// Navigates from any unified library item (Downloads, Bookmarks, History) to its
  /// respective source page (HuarenOK, Nunuyy, Xiaobao, Kubb, Duboku, or Normal TV Show).
  static void openSourceDetailFromEpisode(
    BuildContext context,
    CatalogEpisode ep, {
    DubokuService? dubokuService,
    KubbService? kubbService,
    XiaobaoService? xiaobaoService,
    NunuyyService? nunuyyService,
    HuarenokService? huarenokService,
    Kkys20Service? kkys20Service,
    GirigiriService? girigiriService,
    KazumiService? kazumiService,
    XifanacgService? xifanacgService,
  }) {
    final combinedHint =
        '${ep.showId} ${ep.id} ${ep.url} ${ep.parts.isNotEmpty ? ep.parts.first.url : ""} ${ep.showName}';
    if (ep.showId == 'xifanacg' ||
        ep.id.startsWith('xfan_') ||
        combinedHint.contains('xifanacg')) {
      final animeId = XifanacgService.extractAnimeId(ep.id.startsWith('xfan_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => XifanacgDetailScreen(
            service: xifanacgService,
            item: XifanacgVodItem(
              id: animeId,
              title: ep.title,
              detailUrl: XifanacgService.detailUrl(animeId),
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
            ),
          ),
        ),
      );
      return;
    }
    if (ep.showId == 'kazumi' ||
        ep.id.startsWith('kzmi_') ||
        combinedHint.contains('kazumi') ||
        combinedHint.contains('bgm.tv')) {
      final subjectId = KazumiService.extractSubjectId(ep.id.startsWith('kzmi_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => KazumiDetailScreen(
            service: kazumiService,
            item: KazumiVodItem(
              id: subjectId,
              title: ep.title,
              detailUrl: KazumiService.detailUrl(subjectId),
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
            ),
          ),
        ),
      );
      return;
    }
    if (ep.showId == 'girigiri' ||
        ep.id.startsWith('giri_') ||
        combinedHint.contains('girigiri')) {
      final vodId = GirigiriService.extractVodId(ep.id.startsWith('giri_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => GirigiriDetailScreen(
            service: girigiriService,
            item: GirigiriVodItem(
              id: vodId,
              title: ep.title,
              detailUrl: GirigiriService.detailUrl(vodId),
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
            ),
          ),
        ),
      );
      return;
    }
    if (ep.showId == 'kkys20' ||
        ep.id.startsWith('kkys_') ||
        combinedHint.contains('kkys20') ||
        combinedHint.contains('kekys')) {
      final vodId = Kkys20Service.extractVodId(ep.id.startsWith('kkys_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Kkys20DetailScreen(
            service: kkys20Service,
            item: Kkys20VodItem(
              id: vodId,
              title: ep.title,
              detailUrl: Kkys20Service.detailUrl(vodId),
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
            ),
          ),
        ),
      );
      return;
    }
    if (ep.showId == 'huarenok' ||
        ep.id.startsWith('hrok_') ||
        combinedHint.contains('huarenok') ||
        combinedHint.contains('huavod')) {
      final vodId = HuarenokService.extractVodId(ep.id.startsWith('hrok_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => HuarenokDetailScreen(
            service: huarenokService,
            item: HuarenokVodItem(
              id: vodId,
              title: ep.title,
              detailUrl: HuarenokService.detailUrl(vodId),
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
            ),
          ),
        ),
      );
      return;
    }
    if (ep.showId == 'nunuyy' ||
        ep.id.startsWith('nnvod_') ||
        combinedHint.contains('nunuyy')) {
      final vodId = NunuyyService.extractVodId(ep.id.startsWith('nnvod_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NunuyyDetailScreen(
            service: nunuyyService,
            item: NunuyyVodItem(
              id: vodId,
              title: ep.title,
              detailUrl: NunuyyService.detailUrl(vodId),
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
            ),
          ),
        ),
      );
      return;
    }
    if (ep.showId == 'xiaobao' ||
        ep.id.startsWith('xbtv_') ||
        combinedHint.contains('xiaobaotv.tv') ||
        combinedHint.contains('ibaotv.com')) {
      final vodId = XiaobaoService.extractVodId(ep.id.startsWith('xbtv_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => XiaobaoDetailScreen(
            service: xiaobaoService,
            item: XiaobaoVodItem(
              id: vodId,
              title: ep.title,
              detailUrl: XiaobaoService.detailUrl(vodId),
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
            ),
          ),
        ),
      );
      return;
    }
    if (ep.showId == 'kubb' ||
        ep.id.startsWith('kubb_') ||
        combinedHint.contains('kubb.tv')) {
      final vodKey = KubbService.extractVodKey(ep.id.startsWith('kubb_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => KubbDetailScreen(
            service: kubbService,
            item: KubbVodItem(
              key: vodKey,
              title: ep.title,
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
            ),
          ),
        ),
      );
      return;
    }
    if (ep.showId == 'dbku' ||
        ep.id.startsWith('dbku_') ||
        combinedHint.contains('dbku.tv') ||
        combinedHint.contains('dbkk.cc')) {
      final vodId = DubokuService.extractVodId(ep.id.startsWith('dbku_') ? ep.id : ep.url);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DubokuDetailScreen(
            service: dubokuService,
            item: DubokuVodItem(
              id: vodId,
              title: ep.title,
              posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
              detailUrl: DubokuService.detailUrl(vodId),
            ),
          ),
        ),
      );
      return;
    }
    final detectedShowId = ep.showId.isNotEmpty
        ? ep.showId
        : CatalogParser.detectShowId('${ep.title} ${ep.id}');
    final targetChannelId =
        detectedShowId.isNotEmpty ? detectedShowId : ShowChannels.defaultChannel.id;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HomeScreen(initialChannelId: targetChannelId),
      ),
    );
  }

  /// Navigates from a history [PlaybackRecord] to its respective source page.
  static void openSourceDetailFromRecord(
    BuildContext context,
    PlaybackRecord rec, {
    DubokuService? dubokuService,
    KubbService? kubbService,
    XiaobaoService? xiaobaoService,
    NunuyyService? nunuyyService,
    HuarenokService? huarenokService,
    Kkys20Service? kkys20Service,
    GirigiriService? girigiriService,
    KazumiService? kazumiService,
    XifanacgService? xifanacgService,
  }) {
    if (rec.episode != null) {
      openSourceDetailFromEpisode(
        context,
        rec.episode!,
        dubokuService: dubokuService,
        kubbService: kubbService,
        xiaobaoService: xiaobaoService,
        nunuyyService: nunuyyService,
        huarenokService: huarenokService,
        kkys20Service: kkys20Service,
        girigiriService: girigiriService,
        kazumiService: kazumiService,
        xifanacgService: xifanacgService,
      );
      return;
    }
    if (rec.episodeId.startsWith('xfan_') || rec.showName == '稀飯動漫') {
      final animeId = XifanacgService.extractAnimeId(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => XifanacgDetailScreen(
            service: xifanacgService,
            item: XifanacgVodItem(
              id: animeId,
              title: rec.effectiveTitle,
              detailUrl: XifanacgService.detailUrl(animeId),
              posterUrl: rec.effectiveThumbnail,
            ),
          ),
        ),
      );
      return;
    }
    if (rec.episodeId.startsWith('kzmi_') || rec.showName == 'Kazumi') {
      final subjectId = KazumiService.extractSubjectId(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => KazumiDetailScreen(
            service: kazumiService,
            item: KazumiVodItem(
              id: subjectId,
              title: rec.effectiveTitle,
              detailUrl: KazumiService.detailUrl(subjectId),
              posterUrl: rec.effectiveThumbnail,
            ),
          ),
        ),
      );
      return;
    }
    if (rec.episodeId.startsWith('giri_') || rec.showName == 'GiriGiri愛') {
      final vodId = GirigiriService.extractVodId(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => GirigiriDetailScreen(
            service: girigiriService,
            item: GirigiriVodItem(
              id: vodId,
              title: rec.effectiveTitle,
              detailUrl: GirigiriService.detailUrl(vodId),
              posterUrl: rec.effectiveThumbnail,
            ),
          ),
        ),
      );
      return;
    }
    if (rec.episodeId.startsWith('kkys_') || rec.showName == '可可影視') {
      final vodId = Kkys20Service.extractVodId(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Kkys20DetailScreen(
            service: kkys20Service,
            item: Kkys20VodItem(
              id: vodId,
              title: rec.effectiveTitle,
              detailUrl: Kkys20Service.detailUrl(vodId),
              posterUrl: rec.effectiveThumbnail,
            ),
          ),
        ),
      );
      return;
    }
    if (rec.episodeId.startsWith('hrok_') || rec.showName == '華人影院') {
      final vodId = HuarenokService.extractVodId(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => HuarenokDetailScreen(
            service: huarenokService,
            item: HuarenokVodItem(
              id: vodId,
              title: rec.effectiveTitle,
              detailUrl: HuarenokService.detailUrl(vodId),
              posterUrl: rec.effectiveThumbnail,
            ),
          ),
        ),
      );
      return;
    }
    if (rec.episodeId.startsWith('nnvod_') || rec.showName == '努努影院') {
      final vodId = NunuyyService.extractVodId(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NunuyyDetailScreen(
            service: nunuyyService,
            item: NunuyyVodItem(
              id: vodId,
              title: rec.effectiveTitle,
              detailUrl: NunuyyService.detailUrl(vodId),
              posterUrl: rec.effectiveThumbnail,
            ),
          ),
        ),
      );
      return;
    }
    if (rec.episodeId.startsWith('xbtv_') || rec.showName == '小寶影院') {
      final vodId = XiaobaoService.extractVodId(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => XiaobaoDetailScreen(
            service: xiaobaoService,
            item: XiaobaoVodItem(
              id: vodId,
              title: rec.effectiveTitle,
              detailUrl: XiaobaoService.detailUrl(vodId),
              posterUrl: rec.effectiveThumbnail,
            ),
          ),
        ),
      );
      return;
    }
    if (rec.episodeId.startsWith('kubb_') || rec.showName == '酷播') {
      final vodKey = KubbService.extractVodKey(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => KubbDetailScreen(
            service: kubbService,
            item: KubbVodItem(
              key: vodKey,
              title: rec.effectiveTitle,
              posterUrl: rec.effectiveThumbnail,
            ),
          ),
        ),
      );
      return;
    }
    if (rec.episodeId.startsWith('dbku_') || rec.showName == '獨播庫') {
      final vodId = DubokuService.extractVodId(rec.episodeId);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DubokuDetailScreen(
            service: dubokuService,
            item: DubokuVodItem(
              id: vodId,
              title: rec.effectiveTitle,
              posterUrl: rec.effectiveThumbnail,
              detailUrl: DubokuService.detailUrl(vodId),
            ),
          ),
        ),
      );
      return;
    }
    final detectedShowId =
        CatalogParser.detectShowId('${rec.effectiveTitle} ${rec.episodeId} ${rec.showName}');
    final targetChannelId =
        detectedShowId.isNotEmpty ? detectedShowId : ShowChannels.defaultChannel.id;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HomeScreen(initialChannelId: targetChannelId),
      ),
    );
  }

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> with WidgetsBindingObserver {
  final DownloadManager _manager = DownloadManager();
  final FavoritesManager _favoritesManager = FavoritesManager();
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();
  final Map<MediaSourceKind, bool> _expandedSources = {
    for (final source in MediaSourceKind.values) source: true,
  };
  late int _currentTabIndex;
  bool _batteryOptIgnored = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentTabIndex = widget.initialTabIndex.clamp(0, 2);
    _manager.addListener(_onManagerUpdate);
    _manager.init();
    _favoritesManager.addListener(_onManagerUpdate);
    _favoritesManager.init();
    _historyManager.addListener(_onManagerUpdate);
    _historyManager.init();
    _refreshBatteryPermissionStatus();
    _checkAutoResumePending();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshBatteryPermissionStatus();
      _checkAutoResumePending();
    }
  }

  Future<void> _checkAutoResumePending() async {
    await _manager.init();
    if (_manager.waitingForNetworkDownloads.isNotEmpty &&
        await _manager.isNetworkAvailable()) {
      await _manager.handleNetworkRestored();
    }
  }

  Future<void> _refreshBatteryPermissionStatus() async {
    final ignored = await _manager.isBatteryOptimizationIgnored();
    if (mounted) {
      setState(() => _batteryOptIgnored = ignored);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _manager.removeListener(_onManagerUpdate);
    _favoritesManager.removeListener(_onManagerUpdate);
    _historyManager.removeListener(_onManagerUpdate);
    super.dispose();
  }

  void _onManagerUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _confirmDeleteEpisode(CatalogEpisode ep) async {
    final items = _manager.getItemsForEpisode(ep);
    if (items.isEmpty) {
      await _manager.deleteEpisodeDownloads(ep);
      if (mounted) setState(() {});
      return;
    }
    await showDeleteDownloadsSheet(
      context: context,
      downloadManager: _manager,
      items: items,
      title: '選擇要刪除的集數',
      subtitle: ep.title,
      showEpisodeTitle: false,
    );
  }

  void _openCatalogDetailFromEpisode(CatalogEpisode ep) {
    DownloadsScreen.openSourceDetailFromEpisode(
      context,
      ep,
      dubokuService: widget.dubokuService,
      kubbService: widget.kubbService,
      xiaobaoService: widget.xiaobaoService,
      nunuyyService: widget.nunuyyService,
      huarenokService: widget.huarenokService,
      kkys20Service: widget.kkys20Service,
      girigiriService: widget.girigiriService,
      kazumiService: widget.kazumiService,
      xifanacgService: widget.xifanacgService,
    );
  }

  void _openCatalogDetailFromRecord(PlaybackRecord rec) {
    DownloadsScreen.openSourceDetailFromRecord(
      context,
      rec,
      dubokuService: widget.dubokuService,
      kubbService: widget.kubbService,
      xiaobaoService: widget.xiaobaoService,
      nunuyyService: widget.nunuyyService,
      huarenokService: widget.huarenokService,
      kkys20Service: widget.kkys20Service,
      girigiriService: widget.girigiriService,
      kazumiService: widget.kazumiService,
      xifanacgService: widget.xifanacgService,
    );
  }

  bool _isDubokuDownload(DownloadItem item) =>
      item.showId == 'dbku' || item.episodeId.startsWith('dbku_');

  bool _isKubbDownload(DownloadItem item) =>
      item.showId == 'kubb' || item.episodeId.startsWith('kubb_');

  bool _isXiaobaoDownload(DownloadItem item) =>
      item.showId == 'xiaobao' || item.episodeId.startsWith('xbtv_');

  bool _isNunuyyDownload(DownloadItem item) =>
      item.showId == 'nunuyy' || item.episodeId.startsWith('nnvod_');

  bool _isHuarenokDownload(DownloadItem item) =>
      item.showId == 'huarenok' || item.episodeId.startsWith('hrok_');

  bool _isKkys20Download(DownloadItem item) =>
      item.showId == 'kkys20' || item.episodeId.startsWith('kkys_');

  bool _isGirigiriDownload(DownloadItem item) =>
      item.showId == 'girigiri' || item.episodeId.startsWith('giri_');

  bool _isKazumiDownload(DownloadItem item) =>
      item.showId == 'kazumi' || item.episodeId.startsWith('kzmi_');

  bool _isXifanacgDownload(DownloadItem item) =>
      item.showId == 'xifanacg' || item.episodeId.startsWith('xfan_');

  bool _matchesScope(DownloadItem item) {
    if (widget.xifanacgOnly) return _isXifanacgDownload(item);
    if (widget.kazumiOnly) return _isKazumiDownload(item);
    if (widget.girigiriOnly) return _isGirigiriDownload(item);
    if (widget.kkys20Only) return _isKkys20Download(item);
    if (widget.huarenokOnly) return _isHuarenokDownload(item);
    if (widget.nunuyyOnly) return _isNunuyyDownload(item);
    if (widget.xiaobaoOnly) return _isXiaobaoDownload(item);
    if (widget.kubbOnly) return _isKubbDownload(item);
    if (widget.dubokuOnly) return _isDubokuDownload(item);
    return true;
  }

  List<CatalogEpisode> get downloadedEpisodes {
    final Map<String, List<DownloadItem>> grouped = {};
    final seenItems = <String>{};
    for (final item in [
      ..._manager.activeDownloads,
      ..._manager.completedDownloads,
      ..._manager.queuedDownloads,
      ..._manager.failedDownloads,
    ]) {
      if (!_matchesScope(item)) continue;
      final groupKey = _manager.canonicalGroupKeyForItem(item);
      final partKey = '$groupKey::${DownloadManager.normalizePartLabel(item.partLabel).toLowerCase()}';
      if (!seenItems.add(partKey)) continue;
      grouped.putIfAbsent(groupKey, () => []).add(item);
    }

    final episodes = <CatalogEpisode>[];
    for (final entry in grouped.entries) {
      final items = List<DownloadItem>.from(entry.value)
        ..sort((a, b) => DownloadManager.comparePartLabels(a.partLabel, b.partLabel));
      if (items.isEmpty) continue;
      final primary = items.firstWhere(
        (it) => it.episodeId.startsWith('http'),
        orElse: () => items.first,
      );

      final partsMap = <String, CatalogPart>{};
      for (final it in items) {
        final normLabel = DownloadManager.normalizePartLabel(it.partLabel);
        partsMap[normLabel] = CatalogPart(label: normLabel, url: it.partUrl);
      }

      final parts = partsMap.values.toList();

      final showId = primary.showId.isNotEmpty
          ? primary.showId
          : CatalogParser.detectShowId('${primary.episodeTitle} ${primary.episodeId}');
      final showName = primary.showName.isNotEmpty
          ? primary.showName
          : CatalogParser.detectShowName('${primary.episodeTitle} ${primary.episodeId} $showId');
      var posterUrl = items.map((e) => e.poster).firstWhere((p) => p.isNotEmpty, orElse: () => '');
      if (posterUrl.isEmpty) {
        for (final fav in _favoritesManager.favoriteEpisodes) {
          if (fav.id == primary.episodeId) {
            posterUrl = fav.poster.isNotEmpty ? fav.poster : fav.backdrop;
            break;
          }
        }
      }
      if (posterUrl.isEmpty) {
        for (final rec in _historyManager.allRecordsSorted) {
          if (rec.episodeId == primary.episodeId && rec.effectiveThumbnail.isNotEmpty) {
            posterUrl = rec.effectiveThumbnail;
            break;
          }
        }
      }

      episodes.add(CatalogEpisode(
        id: primary.episodeId,
        title: primary.episodeTitle,
        date: primary.date,
        url: primary.partUrl,
        showId: showId,
        showName: showName,
        overview: '本機離線影片',
        backdrop: posterUrl,
        poster: posterUrl,
        parts: parts,
      ));
    }

    // Sort descending by newest download activity timestamp, then air/catalog date.
    final latestUpdatedByGroup = <String, int>{};
    for (final entry in grouped.entries) {
      var latest = 0;
      for (final item in entry.value) {
        if (item.updatedAtMs > latest) latest = item.updatedAtMs;
      }
      latestUpdatedByGroup[entry.key] = latest;
    }
    episodes.sort((a, b) {
      final keyA = _manager.canonicalEpisodeKey(
        episodeId: a.id,
        showId: a.showId,
        date: a.date,
        title: a.title,
      );
      final keyB = _manager.canonicalEpisodeKey(
        episodeId: b.id,
        showId: b.showId,
        date: b.date,
        title: b.title,
      );
      final ta = latestUpdatedByGroup[keyA] ?? 0;
      final tb = latestUpdatedByGroup[keyB] ?? 0;
      if (ta != tb) return tb.compareTo(ta);
      return CatalogParser.compareDateDescending(a, b);
    });
    return episodes;
  }

  MediaSourceKind _detectEpisodeSource(CatalogEpisode ep) {
    return detectMediaSource(
      showId: ep.showId,
      episodeId: ep.id,
      showName: ep.showName,
      url: ep.url,
    );
  }

  Widget _buildDownloadedEpisodeRow(CatalogEpisode ep, MediaSourceKind source) {
    final showId = ep.showId.isNotEmpty
        ? ep.showId
        : (ShowChannels.findChannelForEpisode(
              showId: ep.showId,
              title: '${ep.title} ${ep.showName}',
              url: ep.id,
            )?.id ??
            '');
    final showName = ep.showName.isNotEmpty
        ? ep.showName
        : ShowChannels.getShowName(showId);
    final displayTitle = (source != MediaSourceKind.tv && showName.isNotEmpty)
        ? CatalogParser.stripShowNameFromTitle(ep.title, showName: showName)
        : ep.title;

    final items = _manager.getItemsForEpisode(ep);
    final itemBytes = items.fold<int>(0, (s, it) => s + it.downloadedBytes);
    final activeCount =
        items.where((it) => it.status == DownloadStatus.downloading).length;
    final queuedCount =
        items.where((it) => it.status == DownloadStatus.queued).length;
    final waitingNetCount = items
        .where((it) => it.status == DownloadStatus.paused && it.waitingForNetwork)
        .length;
    final pausedCount = items
        .where((it) => it.status == DownloadStatus.paused && !it.waitingForNetwork)
        .length;
    final failedCount =
        items.where((it) => it.status == DownloadStatus.failed).length;
    final episodeCount = items.isNotEmpty ? items.length : ep.parts.length;

    final statusSegments = <String>[
      if (activeCount > 0) '$activeCount 下載中',
      if (queuedCount > 0) '$queuedCount 排隊中',
      if (waitingNetCount > 0) '$waitingNetCount 等待網路',
      if (pausedCount > 0) '$pausedCount 已暫停',
      if (failedCount > 0) '$failedCount 失敗',
    ];
    final countLabel = statusSegments.isEmpty
        ? '$episodeCount 集'
        : '$episodeCount 集 (${statusSegments.join(" · ")})';
    final subtitle = itemBytes > 0
        ? '$countLabel | ${_manager.formatBytes(itemBytes)}'
        : countLabel;
    final thumbUrl = ShowChannels.resolveEpisodeThumbnail(
      ep.poster,
      ep.backdrop,
      showId: showId,
      episodeId: ep.id,
      showName: showName,
      title: ep.title,
    );
    final showAsset = ShowChannels.getShowAsset(showId);

    final String? badgeText = activeCount > 0
        ? '下載中 $activeCount'
        : (queuedCount > 0
            ? '排隊中 $queuedCount'
            : (waitingNetCount > 0
                ? '等網路 $waitingNetCount'
                : (pausedCount > 0
                    ? '已暫停 $pausedCount'
                    : (failedCount > 0 ? '失敗 $failedCount' : null))));

    return MediaLibraryRow(
      key: ValueKey('dl_show_${ep.id}'),
      title: displayTitle,
      sourceLabel: null,
      sourceShowId: source == MediaSourceKind.tv && showId.isNotEmpty ? showId : null,
      subtitle: subtitle,
      thumbnailUrl: thumbUrl,
      fallbackAsset: showAsset,
      bottomThumbnailBadge: badgeText,
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: AppColors.textSecondary,
        size: 22,
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DownloadShowEpisodesScreen(
            episode: ep,
            dubokuService: widget.dubokuService,
            kubbService: widget.kubbService,
            xiaobaoService: widget.xiaobaoService,
            nunuyyService: widget.nunuyyService,
            huarenokService: widget.huarenokService,
            kkys20Service: widget.kkys20Service,
            girigiriService: widget.girigiriService,
            kazumiService: widget.kazumiService,
            xifanacgService: widget.xifanacgService,
          ),
        ),
      ),
      onLongPress: () => _confirmDeleteEpisode(ep),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final completedList = _manager.completedDownloads.where(_matchesScope).toList();
    final activeList = _manager.activeDownloads.where(_matchesScope).toList();
    final queuedList = _manager.queuedDownloads.where(_matchesScope).toList();
    final failedList = _manager.failedDownloads.where(_matchesScope).toList();
    final allScopeItems = [...activeList, ...queuedList, ...completedList, ...failedList];
    final totalItemCount = allScopeItems.length;
    final isScoped = widget.dubokuOnly || widget.kubbOnly || widget.xiaobaoOnly || widget.nunuyyOnly || widget.huarenokOnly || widget.kkys20Only || widget.girigiriOnly || widget.kazumiOnly || widget.xifanacgOnly;
    final scopedName = widget.xifanacgOnly
        ? '稀飯動漫'
        : (widget.kazumiOnly
            ? 'Kazumi'
            : (widget.girigiriOnly
                ? 'GiriGiri愛'
                : (widget.kkys20Only
                    ? '可可影視'
                    : (widget.huarenokOnly
                        ? '華人影院'
                        : (widget.nunuyyOnly
                            ? '努努影院'
                            : (widget.xiaobaoOnly
                                ? '小寶影院'
                                : (widget.kubbOnly ? '酷播' : (widget.dubokuOnly ? '獨播庫' : ''))))))));
    final int scopedBytes = isScoped
        ? allScopeItems.fold<int>(0, (sum, item) => sum + item.downloadedBytes)
        : _manager.totalDownloadedBytes;
    final totalSize = _manager.formatBytes(scopedBytes);
    final folderPath = _manager.downloadDirectoryPath;
    final episodes = downloadedEpisodes;
    final String? showScope = widget.xifanacgOnly
        ? 'xifanacg'
        : (widget.kazumiOnly
            ? 'kazumi'
            : (widget.girigiriOnly
                ? 'girigiri'
                : (widget.kkys20Only
                    ? 'kkys20'
                    : (widget.huarenokOnly
                        ? 'huarenok'
                        : (widget.nunuyyOnly
                            ? 'nunuyy'
                            : (widget.xiaobaoOnly
                                ? 'xiaobao'
                                : (widget.kubbOnly ? 'kubb' : (widget.dubokuOnly ? 'dbku' : null))))))));
    final favoritesCount = _favoritesManager.favoriteEpisodes
        .where((ep) => FavoritesBody.matchesShowFilter(ep, showScope))
        .length;
    final historyRecords = _historyManager.latestPerShowGrouped
        .where((r) => HistoryBody.matchesShowFilter(r, showScope))
        .toList();

    final String appBarTitle = isScoped
        ? switch (_currentTabIndex) {
            1 => '$scopedName · 我的收藏',
            2 => '$scopedName · 觀看紀錄',
            _ => '$scopedName · 下載資料夾',
          }
        : switch (_currentTabIndex) {
            1 => '我的收藏 (Favorites)',
            2 => '觀看紀錄',
            _ => '下載資料夾 (Downloads)',
          };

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
            Flexible(
              child: Text(
                appBarTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.title3Semibold,
              ),
            ),
            if (_currentTabIndex == 1 && favoritesCount > 0) ...[
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '$favoritesCount',
                  style: AppType.caption1Semibold.copyWith(
                    color: AppColors.accentForeground,
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ),
            ] else if (_currentTabIndex == 2 && historyRecords.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfacePrimary,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  '${historyRecords.length}',
                  style: AppType.caption1Semibold.copyWith(
                    color: AppColors.textSecondary,
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (_currentTabIndex == 0) ...[
            TvFocusableIconButton(
              icon: Icon(Icons.drive_file_move_outlined, color: AppColors.textSecondary),
              tooltip: '變更下載儲存位置',
              onPressed: () => StorageLocationHelper.showStoragePickerSheet(
                context,
                onStorageChanged: () {
                  if (mounted) setState(() {});
                },
              ),
            ),
            if (totalItemCount > 0)
              TvFocusableIconButton(
                icon: Icon(Icons.delete_sweep, color: AppColors.textSecondary),
                tooltip: '選擇刪除下載項目',
                onPressed: () {
                  showDeleteDownloadsSheet(
                    context: context,
                    downloadManager: _manager,
                    items: allScopeItems,
                    title: isScoped ? '刪除$scopedName下載項目' : '選擇要刪除的下載項目',
                    subtitle: '共 $totalItemCount 個項目 · 釋出 $totalSize',
                    showEpisodeTitle: true,
                  );
                },
              ),
          ] else if (_currentTabIndex == 1 && favoritesCount > 0) ...[
            TvFocusableIconButton(
              icon: Icon(Icons.delete_sweep_outlined, color: AppColors.textSecondary),
              tooltip: isScoped ? '清空$scopedName收藏' : '清空所有收藏',
              onPressed: () => FavoritesBody.confirmClearAll(
                context,
                _favoritesManager,
                showIdFilter: showScope,
              ),
            ),
          ] else if (_currentTabIndex == 2 && historyRecords.isNotEmpty) ...[
            TvFocusableIconButton(
              icon: Icon(Icons.delete_sweep_outlined, color: AppColors.textSecondary),
              tooltip: isScoped ? '清空$scopedName觀看紀錄' : '清空歷史紀錄',
              onPressed: () => HistoryBody.confirmClearAll(
                context,
                _historyManager,
                showIdFilter: showScope,
              ),
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: DeviceProfile.tvOverscanPadding(context),
          child: IndexedStack(
        index: _currentTabIndex,
        children: [
          CustomScrollView(
            slivers: [
          // Storage Summary Card (BoardUI dark secondary surface + hairline border)
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.all(AppSpacing.md),
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: AppColors.borderSeparator),
                boxShadow: AppShadows.card,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.surfacePrimary,
                          borderRadius: BorderRadius.circular(AppRadius.control),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Icon(Icons.storage, color: AppColors.textSecondary, size: 20),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('本機離線空間', style: AppType.caption1Medium),
                            const SizedBox(height: 2),
                            Builder(
                              builder: (context) {
                                final waitingCount = failedList
                                    .where((it) =>
                                        it.status == DownloadStatus.paused &&
                                        it.waitingForNetwork)
                                    .length;
                                final pausedCount = failedList
                                    .where((it) =>
                                        it.status == DownloadStatus.paused &&
                                        !it.waitingForNetwork)
                                    .length;
                                final hardFailedCount = failedList
                                    .where((it) => it.status == DownloadStatus.failed)
                                    .length;
                                final summaryParts = <String>[
                                  if (activeList.isNotEmpty) '${activeList.length} 下載中',
                                  if (queuedList.isNotEmpty) '${queuedList.length} 排隊中',
                                  if (waitingCount > 0) '$waitingCount 等待網路',
                                  if (pausedCount > 0) '$pausedCount 已暫停',
                                  if (hardFailedCount > 0) '$hardFailedCount 失敗',
                                ];
                                final suffix = summaryParts.isNotEmpty
                                    ? ' (${summaryParts.join(" · ")})'
                                    : '';
                                return Text(
                                  '$totalSize • ${episodes.length} 部節目$suffix',
                                  style: AppType.headlineMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: AppType.tabular,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Divider(color: AppColors.borderSeparator, height: 1),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(Icons.folder_open, size: 14, color: AppColors.textTertiary),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Tooltip(
                          message: folderPath,
                          child: Text(
                            folderPath.isNotEmpty ? folderPath : '正在載入儲存路徑...',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.caption2Medium.copyWith(
                              color: AppColors.textSecondary,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (activeList.isNotEmpty || queuedList.isNotEmpty)
                          TvFocusableButton(
                            borderRadius: BorderRadius.circular(AppRadius.control),
                            onPressed: () async {
                              final paused = await _manager.pauseAllDownloads(
                                filter: isScoped ? _matchesScope : null,
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).removeCurrentSnackBar();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('已暫停 $paused 個下載任務')),
                              );
                            },
                            child: ExcludeFocus(
                              child: OutlinedButton.icon(
                                key: const Key('downloads_pause_all_btn'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.textSecondary,
                                  side: BorderSide(color: AppColors.borderDefault),
                                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                                ),
                                onPressed: () async {
                                  final paused = await _manager.pauseAllDownloads(
                                    filter: isScoped ? _matchesScope : null,
                                  );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).removeCurrentSnackBar();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('已暫停 $paused 個下載任務')),
                                  );
                                },
                                icon: const Icon(Icons.pause_rounded, size: 16),
                                label: Text(
                                  '暫停全部 (${activeList.length + queuedList.length})',
                                  style: AppType.caption1Semibold,
                                ),
                              ),
                            ),
                          ),
                        if (failedList.any((it) => it.partUrl.isNotEmpty))
                          TvFocusableButton(
                            borderRadius: BorderRadius.circular(AppRadius.control),
                            onPressed: () async {
                              final resumableCount = failedList.where((it) => it.partUrl.isNotEmpty).length;
                              if (!await _manager.isNetworkAvailable()) {
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).removeCurrentSnackBar();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('目前無網路連線，連線恢復後將自動續傳')),
                                );
                                return;
                              }
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).removeCurrentSnackBar();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('已排入繼續下載 ($resumableCount 個項目)')),
                              );
                              await _manager.resumePendingDownloads(
                                filter: isScoped ? _matchesScope : null,
                              );
                            },
                            child: ExcludeFocus(
                              child: OutlinedButton.icon(
                                key: const Key('downloads_resume_all_btn'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.accentForeground,
                                  side: BorderSide(color: AppColors.accent.withValues(alpha: 0.5)),
                                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                                ),
                                onPressed: () async {
                                  final resumableCount = failedList.where((it) => it.partUrl.isNotEmpty).length;
                                  if (!await _manager.isNetworkAvailable()) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).removeCurrentSnackBar();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('目前無網路連線，連線恢復後將自動續傳')),
                                    );
                                    return;
                                  }
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).removeCurrentSnackBar();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('已排入繼續下載 ($resumableCount 個項目)')),
                                  );
                                  await _manager.resumePendingDownloads(
                                    filter: isScoped ? _matchesScope : null,
                                  );
                                },
                                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                                label: Text(
                                  '繼續全部 (${failedList.where((it) => it.partUrl.isNotEmpty).length})',
                                  style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground),
                                ),
                              ),
                            ),
                          ),
                        if (_manager.isUsingCustomDirectory)
                          TvFocusableButton(
                            borderRadius: BorderRadius.circular(AppRadius.control),
                            onPressed: () => StorageLocationHelper.handleResetStorage(
                              context,
                              onStorageChanged: () {
                                if (mounted) setState(() {});
                              },
                            ),
                            child: ExcludeFocus(
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.textSecondary,
                                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                                ),
                                onPressed: () => StorageLocationHelper.handleResetStorage(
                                  context,
                                  onStorageChanged: () {
                                    if (mounted) setState(() {});
                                  },
                                ),
                                icon: const Icon(Icons.restore, size: 15),
                                label: Text('還原預設', style: AppType.caption1Medium),
                              ),
                            ),
                          ),
                        TvFocusableButton(
                          borderRadius: BorderRadius.circular(AppRadius.control),
                          onPressed: () => StorageLocationHelper.showStoragePickerSheet(
                            context,
                            onStorageChanged: () {
                              if (mounted) setState(() {});
                            },
                          ),
                          child: ExcludeFocus(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: AppColors.onAccent,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                                minimumSize: const Size(0, 44),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                              ),
                              onPressed: () => StorageLocationHelper.showStoragePickerSheet(
                                context,
                                onStorageChanged: () {
                                  if (mounted) setState(() {});
                                },
                              ),
                              icon: const Icon(Icons.drive_file_move_outlined, size: 15),
                              label: Text('變更位置', style: AppType.caption1Semibold.copyWith(color: AppColors.onAccent)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Divider(color: AppColors.borderSeparator, height: 1),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      Icon(
                        _batteryOptIgnored ? Icons.bolt_rounded : Icons.battery_alert_rounded,
                        size: 16,
                        color: _batteryOptIgnored ? AppColors.success : AppColors.warning,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          _batteryOptIgnored
                              ? '背景下載已啟用（電池最佳化已豁免）'
                              : '開啟電池豁免以確保背景與鎖屏持續下載',
                          style: AppType.caption1Medium.copyWith(
                            color: _batteryOptIgnored ? AppColors.success : AppColors.warning,
                          ),
                        ),
                      ),
                      if (!_batteryOptIgnored)
                        TextButton(
                          key: const Key('downloads_battery_exempt_btn'),
                          onPressed: () async {
                            await _manager.requestIgnoreBatteryOptimization();
                            await _refreshBatteryPermissionStatus();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.accentForeground,
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                            minimumSize: const Size(0, 36),
                          ),
                          child: Text('開啟權限', style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Header for Downloaded List
          if (episodes.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_outline, size: 16, color: AppColors.success),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        '已下載節目清單 (${episodes.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Empty State
          if (episodes.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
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
                        child: Icon(Icons.download_for_offline_outlined, size: 28, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        isScoped ? '尚無$scopedName離線影片' : '尚無已下載的離線影片',
                        style: AppType.title3Semibold,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        isScoped
                            ? '在$scopedName影片詳情頁點擊「下載」或長按集數，即可儲存 HLS 影片隨時離線觀看。'
                            : '在首頁或播放器中點擊「下載」按鈕，即可將節目儲存至本機資料夾隨時離線觀看。',
                        textAlign: TextAlign.center,
                        style: AppType.body2Medium.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      TvFocusableButton(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        onPressed: () => Navigator.of(context).pop(),
                        child: ExcludeFocus(
                          child: ElevatedButton.icon(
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
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            // Separate collapsible section for each non-empty source so duplicate titles never mix.
            Builder(
              builder: (context) {
                final groupedBySource = <MediaSourceKind, List<CatalogEpisode>>{
                  for (final source in MediaSourceKind.values) source: <CatalogEpisode>[],
                };
                for (final ep in episodes) {
                  groupedBySource[_detectEpisodeSource(ep)]!.add(ep);
                }
                final activeSources = MediaSourceKind.values
                    .where((source) => groupedBySource[source]!.isNotEmpty)
                    .toList();

                return SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, sectionIndex) {
                      final source = activeSources[sectionIndex];
                      final bucket = groupedBySource[source]!;
                      return MediaSourceSection(
                        source: source,
                        itemCount: bucket.length,
                        expanded: _expandedSources[source] ?? true,
                        onToggle: () => setState(() {
                          _expandedSources[source] = !(_expandedSources[source] ?? true);
                        }),
                        children: [
                          for (final ep in bucket) _buildDownloadedEpisodeRow(ep, source),
                        ],
                      );
                    },
                    childCount: activeSources.length,
                  ),
                );
              },
            ),
          ],

          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
          FavoritesBody(
            showIdFilter: showScope,
            onOpenDetail: _openCatalogDetailFromEpisode,
          ),
          HistoryBody(
            showIdFilter: showScope,
            onOpenDetail: _openCatalogDetailFromRecord,
          ),
        ],
      ),
      ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.borderSubtle, width: 1)),
        ),
        child: BottomNavigationBar(
          currentIndex: _currentTabIndex,
          onTap: (idx) => setState(() => _currentTabIndex = idx),
          backgroundColor: AppColors.surfaceOverlay,
          selectedItemColor: AppColors.accentForeground,
          unselectedItemColor: AppColors.textSecondary,
          selectedFontSize: 12,
          unselectedFontSize: 11,
          type: BottomNavigationBarType.fixed,
          items: [
            const BottomNavigationBarItem(
              icon: Icon(Icons.folder_special_outlined),
              activeIcon: Icon(Icons.folder_special),
              label: '下載',
            ),
            BottomNavigationBarItem(
              icon: const Icon(Icons.favorite_border),
              activeIcon: const Icon(Icons.favorite),
              label: favoritesCount > 0 ? '收藏 ($favoritesCount)' : '收藏',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.history),
              activeIcon: Icon(Icons.history),
              label: '觀看紀錄',
            ),
          ],
        ),
      ),
    ),
    );
  }
}

/// Netflix-style secondary Downloads detail page showing all downloaded/downloading/queued
/// episodes belonging to a single series, with per-episode delete, multi-select edit/delete,
/// and a bottom "View More Episodes" button to jump straight to the online source detail page.
class DownloadShowEpisodesScreen extends StatefulWidget {
  final CatalogEpisode episode;
  final DubokuService? dubokuService;
  final KubbService? kubbService;
  final XiaobaoService? xiaobaoService;
  final NunuyyService? nunuyyService;
  final HuarenokService? huarenokService;
  final Kkys20Service? kkys20Service;
  final GirigiriService? girigiriService;
  final KazumiService? kazumiService;
  final XifanacgService? xifanacgService;

  const DownloadShowEpisodesScreen({
    super.key,
    required this.episode,
    this.dubokuService,
    this.kubbService,
    this.xiaobaoService,
    this.nunuyyService,
    this.huarenokService,
    this.kkys20Service,
    this.girigiriService,
    this.kazumiService,
    this.xifanacgService,
  });

  @override
  State<DownloadShowEpisodesScreen> createState() => _DownloadShowEpisodesScreenState();
}

class _DownloadShowEpisodesScreenState extends State<DownloadShowEpisodesScreen> {
  final DownloadManager _manager = DownloadManager();
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();

  @override
  void initState() {
    super.initState();
    _manager.addListener(_onUpdate);
    _historyManager.addListener(_onUpdate);
  }

  @override
  void dispose() {
    _manager.removeListener(_onUpdate);
    _historyManager.removeListener(_onUpdate);
    super.dispose();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  void _playItem(CatalogEpisode fullEpisode, int partIndex, DownloadItem item) {
    final localFile = item.status == DownloadStatus.completed && item.localFilePath.isNotEmpty
        ? File(item.localFilePath)
        : null;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NativePlayerScreen(
          episode: fullEpisode,
          initialPartIndex: partIndex,
          localFile: localFile,
          offlineOnly: true,
        ),
      ),
    );
  }

  Future<void> _confirmDeleteSingleItem(DownloadItem it) async {
    final isDownloadingOrQueued =
        it.status == DownloadStatus.downloading || it.status == DownloadStatus.queued;
    final isPausedOrFailed =
        it.status == DownloadStatus.paused || it.status == DownloadStatus.failed;
    final actionVerb = isDownloadingOrQueued
        ? '停止並刪除下載'
        : (it.status == DownloadStatus.paused
            ? '刪除暫停下載與暫存'
            : (isPausedOrFailed ? '刪除失敗紀錄與暫存' : '刪除離線檔案'));

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceOverlay,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.modal),
          side: BorderSide(color: AppColors.borderSubtle, width: 1),
        ),
        title: Text(actionVerb, style: AppType.title3Semibold),
        content: Text(
          isDownloadingOrQueued
              ? '確定要停止下載「${it.partLabel}」並刪除已下載的部分檔案與佇列紀錄嗎？'
              : '確定要刪除「${it.partLabel}」的${isPausedOrFailed ? "暫存與下載紀錄" : "離線檔案"}嗎？',
          style: AppType.body2Medium.copyWith(color: AppColors.textSecondary, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.surfaceInteractive,
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.chip)),
            ),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.accentForeground,
              side: BorderSide(color: AppColors.accentForeground),
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.chip)),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isDownloadingOrQueued ? '停止並刪除' : '刪除',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final freedBytes = await _manager.deleteDownloadItems([it]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          freedBytes > 0
              ? '已刪除 ${it.partLabel}（釋出 ${_manager.formatBytes(freedBytes)}）'
              : '已清除 ${it.partLabel} 下載紀錄',
        ),
      ),
    );
  }

  Future<void> _resumeSingleItemWithFeedback(DownloadItem it, bool isFail) async {
    final messenger = ScaffoldMessenger.of(context);
    if (it.partUrl.isEmpty) {
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(content: Text('此項目缺少下載來源網址，請前往詳情頁重新下載')),
      );
      return;
    }
    if (!await _manager.isNetworkAvailable()) {
      if (!mounted) return;
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(content: Text('目前無網路連線，連線恢復後將自動續傳')),
      );
      return;
    }
    if (!mounted) return;
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(isFail ? '已重新開始下載 ${it.partLabel}' : '已繼續下載 ${it.partLabel}'),
      ),
    );
    await _manager.resumeDownload(it);
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final ep = widget.episode;
    final items = _manager.getItemsForEpisode(ep);
    final showId = ep.showId.isNotEmpty
        ? ep.showId
        : CatalogParser.detectShowId('${ep.title} ${ep.id}');
    final showName = ep.showName.isNotEmpty ? ep.showName : ShowChannels.getShowName(showId);
    final displayTitle = showName.isNotEmpty
        ? CatalogParser.stripShowNameFromTitle(ep.title, showName: showName)
        : ep.title;

    final fullParts = items
        .map((it) => CatalogPart(label: it.partLabel, url: it.partUrl))
        .toList();
    final currentEpisode = ep.copyWith(
      parts: fullParts.isNotEmpty ? fullParts : ep.parts,
    );
    final thumbUrl = ShowChannels.resolveEpisodeThumbnail(
      ep.poster,
      ep.backdrop,
      showId: showId,
      episodeId: ep.id,
      showName: showName,
      title: ep.title,
    );
    final showAsset = ShowChannels.getShowAsset(showId);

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
          title: Text(
            displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.title3Semibold,
          ),
          actions: [
            if (items.isNotEmpty)
              IconButton(
                key: const Key('show_downloads_edit_btn'),
                icon: Icon(Icons.edit_outlined, color: AppColors.textSecondary),
                tooltip: '選擇刪除集數',
                onPressed: () => showDeleteDownloadsSheet(
                  context: context,
                  downloadManager: _manager,
                  items: items,
                  title: '選擇要刪除的集數',
                  subtitle: displayTitle,
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('已清空此節目下載', style: AppType.title3Semibold),
                        const SizedBox(height: AppSpacing.lg),
                        ElevatedButton(
                          key: const Key('download_view_more_episodes_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.surfaceSecondary,
                            foregroundColor: AppColors.textPrimary,
                            side: BorderSide(color: AppColors.borderDefault),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xl,
                              vertical: AppSpacing.md,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.control),
                            ),
                          ),
                          onPressed: () => DownloadsScreen.openSourceDetailFromEpisode(
                            context,
                            currentEpisode,
                            dubokuService: widget.dubokuService,
                            kubbService: widget.kubbService,
                            xiaobaoService: widget.xiaobaoService,
                            nunuyyService: widget.nunuyyService,
                            huarenokService: widget.huarenokService,
                            kkys20Service: widget.kkys20Service,
                            girigiriService: widget.girigiriService,
                            kazumiService: widget.kazumiService,
                            xifanacgService: widget.xifanacgService,
                          ),
                          child: const Text('查看詳情與更多集數'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xl),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          if (showAsset != null) ...[
                            ShowChannelIcon(
                              showId: showId,
                              iconAsset: showAsset,
                              showName: showName,
                              size: 18,
                              borderRadius: 4,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              showName.isNotEmpty
                                  ? '$showName • ${items.length} 集'
                                  : '共 ${items.length} 集',
                              style: AppType.headlineMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (int i = 0; i < items.length; i++)
                      Builder(
                        builder: (context) {
                          final it = items[i];
                          final isDone = it.status == DownloadStatus.completed;
                          final isDl = it.status == DownloadStatus.downloading;
                          final isQueued = it.status == DownloadStatus.queued;
                          final isWaitingNet =
                              it.status == DownloadStatus.paused && it.waitingForNetwork;
                          final isPaused =
                              it.status == DownloadStatus.paused && !it.waitingForNetwork;
                          final isFail = it.status == DownloadStatus.failed;
                          final isResumable = isWaitingNet || isPaused || isFail;
                          final rec = _historyManager.getRecord(currentEpisode.id, it.partLabel);
                          final sizeStr = it.downloadedBytes > 0
                              ? _manager.formatBytes(it.downloadedBytes)
                              : '';
                          final totalStr = it.totalBytes > 0 && it.totalBytes >= it.downloadedBytes
                              ? _manager.formatBytes(it.totalBytes)
                              : '';
                          final pct = (it.progress * 100).toInt();

                          final String subtitle;
                          if (isDone) {
                            subtitle = sizeStr.isNotEmpty ? '已下載 | $sizeStr' : '已下載至本機';
                          } else if (isDl) {
                            final speed = it.speedBytesPerSec > 0
                                ? ' • ${_manager.formatSpeed(it.speedBytesPerSec)}'
                                : '';
                            final eta = it.etaString.isNotEmpty ? ' • ${it.etaString}' : '';
                            final sizePart = sizeStr.isNotEmpty
                                ? (totalStr.isNotEmpty ? ' | $sizeStr / $totalStr' : ' | $sizeStr')
                                : '';
                            subtitle = '下載中 $pct%$speed$eta$sizePart';
                          } else if (isQueued) {
                            subtitle = '排隊等待下載中';
                          } else if (isWaitingNet) {
                            final pctPart = pct > 0 ? ' $pct%' : '';
                            final sizePart = sizeStr.isNotEmpty ? ' | $sizeStr' : '';
                            subtitle = '網路中斷 · 連線恢復後將自動續傳$pctPart$sizePart';
                          } else if (isPaused) {
                            final pctPart = pct > 0 ? ' $pct%' : '';
                            final sizePart = sizeStr.isNotEmpty ? ' | $sizeStr' : '';
                            subtitle = '已暫停$pctPart$sizePart · 點擊繼續';
                          } else {
                            final errPart = it.error != null && it.error!.isNotEmpty
                                ? ' · ${it.error}'
                                : '';
                            subtitle = '下載失敗$errPart · 點擊重試';
                          }

                          final double? barProgress = isDone
                              ? rec?.progress
                              : ((isDl || isPaused || isWaitingNet) && it.progress > 0
                                  ? it.progress
                                  : null);

                          final Widget centerOverlay = isDl
                              ? Container(
                                  width: 30,
                                  height: 30,
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.black.withValues(alpha: 0.65),
                                  ),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    value: it.progress > 0 ? it.progress : null,
                                    color: AppColors.accentForeground,
                                  ),
                                )
                              : Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.black.withValues(alpha: 0.65),
                                  ),
                                  child: Icon(
                                    isQueued
                                        ? Icons.schedule_rounded
                                        : (isWaitingNet
                                            ? Icons.wifi_off_rounded
                                            : (isFail
                                                ? Icons.refresh_rounded
                                                : Icons.play_arrow_rounded)),
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                );

                          return MediaLibraryRow(
                            key: ValueKey('dl_part_${it.partLabel}_$i'),
                            title: it.partLabel,
                            sourceShowId: showAsset != null && showId.isNotEmpty ? showId : null,
                            subtitle: subtitle,
                            thumbnailUrl: thumbUrl,
                            fallbackAsset: showAsset,
                            progress: barProgress,
                            centerThumbnailOverlay: centerOverlay,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isDl || isQueued)
                                  IconButton(
                                    key: ValueKey('pause_episode_item_${it.partLabel}'),
                                    icon: Icon(
                                      Icons.pause_circle_outline_rounded,
                                      color: AppColors.textSecondary,
                                      size: 20,
                                    ),
                                    tooltip: '暫停下載',
                                    onPressed: () {
                                      _manager.pauseDownload(it);
                                      ScaffoldMessenger.of(context).removeCurrentSnackBar();
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('已暫停下載 ${it.partLabel}')),
                                      );
                                    },
                                  )
                                else if (isResumable && it.partUrl.isNotEmpty)
                                  IconButton(
                                    key: ValueKey('resume_episode_item_${it.partLabel}'),
                                    icon: Icon(
                                      isFail
                                          ? Icons.refresh_rounded
                                          : Icons.play_circle_outline_rounded,
                                      color: AppColors.accentForeground,
                                      size: 20,
                                    ),
                                    tooltip: isFail ? '重試下載' : '繼續下載',
                                    onPressed: () => _resumeSingleItemWithFeedback(it, isFail),
                                  ),
                                IconButton(
                                  key: ValueKey('delete_episode_item_${it.partLabel}'),
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    color: AppColors.textTertiary,
                                    size: 20,
                                  ),
                                  tooltip: (isDl || isQueued) ? '停止並刪除下載' : '刪除下載檔案',
                                  onPressed: () => _confirmDeleteSingleItem(it),
                                ),
                              ],
                            ),
                            onTap: () {
                              if (isDl || isQueued) {
                                _manager.pauseDownload(it);
                                ScaffoldMessenger.of(context).removeCurrentSnackBar();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('已暫停下載 ${it.partLabel}')),
                                );
                                return;
                              }
                              if (isResumable) {
                                _resumeSingleItemWithFeedback(it, isFail);
                                return;
                              }
                              _playItem(currentEpisode, i, it);
                            },
                          );
                        },
                      ),
                    const SizedBox(height: AppSpacing.xl),
                    Center(
                      child: OutlinedButton(
                        key: const Key('download_view_more_episodes_btn'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: AppColors.surfaceSecondary,
                          foregroundColor: AppColors.textPrimary,
                          side: BorderSide(color: AppColors.borderDefault),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xl,
                            vertical: AppSpacing.md,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.control),
                          ),
                        ),
                        onPressed: () => DownloadsScreen.openSourceDetailFromEpisode(
                          context,
                          currentEpisode,
                          dubokuService: widget.dubokuService,
                          kubbService: widget.kubbService,
                          xiaobaoService: widget.xiaobaoService,
                          nunuyyService: widget.nunuyyService,
                          huarenokService: widget.huarenokService,
                          kkys20Service: widget.kkys20Service,
                          girigiriService: widget.girigiriService,
                          kazumiService: widget.kazumiService,
                          xifanacgService: widget.xifanacgService,
                        ),
                        child: Text(
                          '查看詳情與更多集數',
                          style: AppType.bodyMedium.copyWith(fontWeight: FontWeight.w600),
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
