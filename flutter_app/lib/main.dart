import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'catalog/parser.dart';
import 'catalog/show_channel.dart';
import 'services/deep_link_service.dart';
import 'services/download_manager.dart';
import 'services/favorites_manager.dart';
import 'services/global_search_service.dart';
import 'services/pip_manager.dart';
import 'services/playback_history_manager.dart';
import 'services/settings_manager.dart';
import 'services/tv_cast_service.dart';
import 'services/tv_mode_service.dart';
import 'services/update_manager.dart';
import 'ui/about_update_dialog.dart';
import 'ui/app_tokens.dart';
import 'ui/channel_switcher.dart';
import 'ui/downloads_screen.dart';
import 'ui/duboku_screen.dart';
import 'ui/episode_card.dart';
import 'ui/favorites_screen.dart';
import 'ui/girigiri_screen.dart';
import 'ui/global_search_widgets.dart';
import 'ui/history_screen.dart';
import 'ui/huarenok_screen.dart';
import 'ui/kazumi_screen.dart';
import 'ui/kkys20_screen.dart';
import 'ui/kubb_screen.dart';
import 'ui/nunuyy_screen.dart';
import 'ui/player_screen.dart';
import 'ui/send_to_tv_sheet.dart';
import 'ui/xiaobao_screen.dart';
import 'ui/xifanacg_screen.dart';

export 'ui/episode_card.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

void _handleIncomingFlutterTvCast(TvCastPayload payload) {
  final ctx = appNavigatorKey.currentContext;
  if (ctx == null) return;
  final label = payload.title.isNotEmpty ? payload.title : payload.id;
  ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
    SnackBar(content: Text('📲 收到手機推播：$label')),
  );
  if (payload.source == GlobalSearchSourceId.tv) {
    final ep = payload.toCatalogEpisode();
    Navigator.of(ctx).push(
      MaterialPageRoute(
        builder: (_) => NativePlayerScreen(
          episode: ep,
          initialPartIndex: payload.partIndex,
          playlist: [ep],
        ),
      ),
    );
    return;
  }
  openGlobalSearchResult(ctx, payload.toGlobalSearchItem());
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([
    SettingsManager().init(),
    DeviceProfile().init(),
  ]);
  AppSystemUi.restoreNormalChrome();
  runApp(const DTVSteamsApp());
}

class DTVSteamsApp extends StatelessWidget {
  const DTVSteamsApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = SettingsManager();
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        AppColors.setThemeById(settings.themeId, brightness: settings.themeBrightness);
        return AppThemeScope(
          notifier: settings,
          child: MaterialApp(
            navigatorKey: appNavigatorKey,
            title: 'dTVSteams',
            debugShowCheckedModeBanner: false,
            navigatorObservers: [appRouteObserver],
            theme: ThemeData(
              brightness: AppColors.brightness,
              scaffoldBackgroundColor: AppColors.canvas,
              canvasColor: AppColors.canvas,
              cardColor: AppColors.cardBg,
              primaryColor: AppColors.accent,
              focusColor: AppColors.accent.withValues(alpha: 0.24),
              hoverColor: AppColors.accent.withValues(alpha: 0.10),
              dividerColor: AppColors.borderSeparator,
              snackBarTheme: SnackBarThemeData(
                backgroundColor: AppColors.brightness == Brightness.dark
                    ? AppPrimitives.neutral800
                    : AppPrimitives.neutral900,
                contentTextStyle: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                actionTextColor: AppColors.accentForeground,
              ),
              colorScheme: ColorScheme(
                brightness: AppColors.brightness,
                primary: AppColors.accent,
                onPrimary: AppColors.onAccent,
                secondary: AppColors.accent,
                onSecondary: AppColors.onAccent,
                error: AppPrimitives.red500,
                onError: Colors.white,
                surface: AppColors.surfaceSecondary,
                onSurface: AppColors.textPrimary,
                inverseSurface: AppColors.brightness == Brightness.dark
                    ? AppPrimitives.neutral800
                    : AppPrimitives.neutral900,
                onInverseSurface: Colors.white,
              ),
            ),
            home: const HomeScreen(),
          ),
        );
      },
    );
  }
}

class HomeScreen extends StatefulWidget {
  final bool autoRefresh;
  final List<CatalogEpisode>? initialEpisodes;
  final String? initialChannelId;
  final GlobalSearchService? globalSearchService;
  const HomeScreen({
    super.key,
    this.autoRefresh = true,
    this.initialEpisodes,
    this.initialChannelId,
    this.globalSearchService,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  ShowChannel currentChannel = ShowChannels.defaultChannel;
  List<CatalogEpisode> allEpisodes = [];
  final Map<String, Map<int, List<CatalogEpisode>>> _channelPageCache = {};
  Map<int, List<CatalogEpisode>> get _pageCache =>
      _channelPageCache.putIfAbsent(currentChannel.id, () => {});

  bool isLoading = true;
  bool isRefreshing = false;
  bool isLoadingPage = false;
  bool _appliedDefaultHomePage = false;
  bool _hasHandledDeepLink = false;
  int currentPage = 1;
  CatalogEpisode? selectedEpisode;

  // Search & Filter state
  String searchQuery = '';
  String selectedYear = '全部';
  bool isSortAscending = false;
  bool _isSearchPanelOpen = false;
  static const List<String> yearOptions = ['全部', '2026', '2025', '2024', '2023', '2022', '經典懷舊'];
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late final GlobalSearchController _globalSearch;
  final ScrollController _scrollController = ScrollController();
  final DownloadManager _downloadManager = DownloadManager();
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();
  final UpdateManager _updateManager = UpdateManager();
  final FavoritesManager _favoritesManager = FavoritesManager();
  final DeviceProfile _deviceProfile = DeviceProfile();

  @override
  void initState() {
    super.initState();
    _globalSearch = GlobalSearchController(
      activeSource: GlobalSearchSourceId.tv,
      service: widget.globalSearchService,
    );
    _globalSearch.addListener(_onDownloadUpdate);
    _searchFocusNode.addListener(_onSearchFocusChanged);
    if (widget.initialChannelId != null) {
      currentChannel = ShowChannels.all.firstWhere(
        (c) => c.id == widget.initialChannelId,
        orElse: () => ShowChannels.defaultChannel,
      );
    }
    _deviceProfile.addListener(_onDownloadUpdate);
    _deviceProfile.init().then((_) {
      if (_deviceProfile.isTvDevice) {
        final receiver = TvCastReceiverService();
        receiver.setOnCastReceived(_handleIncomingFlutterTvCast);
        receiver.start();
      }
    });
    TvCastReceiverService().setOnCastReceived(_handleIncomingFlutterTvCast);
    _downloadManager.addListener(_onDownloadUpdate);
    _downloadManager.init();
    _historyManager.addListener(_onDownloadUpdate);
    _historyManager.init();
    _updateManager.addListener(_onDownloadUpdate);
    _updateManager.init();
    _favoritesManager.addListener(_onDownloadUpdate);
    _favoritesManager.init();
    DeepLinkService().init(_handleIncomingDeepLink);
    _initStartupHomePage();
    _loadCatalog();
    _checkRemoteUpdate();
  }

  Future<void> _initStartupHomePage() async {
    if (!SettingsManager().isInitialized) {
      await SettingsManager().init();
    }
    if (!mounted ||
        _appliedDefaultHomePage ||
        _hasHandledDeepLink ||
        widget.initialEpisodes != null ||
        widget.initialChannelId != null) {
      return;
    }
    final target = SettingsManager().defaultHomePage;
    if (target == DefaultHomePage.tvShows) return;
    _appliedDefaultHomePage = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
      final Widget screen = switch (target) {
        DefaultHomePage.duboku => const DubokuScreen(),
        DefaultHomePage.kubb => const KubbScreen(),
        DefaultHomePage.xiaobao => const XiaobaoScreen(),
        DefaultHomePage.nunuyy => const NunuyyScreen(),
        DefaultHomePage.huarenok => const HuarenokScreen(),
        DefaultHomePage.kkys20 => const Kkys20Screen(),
        DefaultHomePage.girigiri => const GirigiriScreen(),
        DefaultHomePage.kazumi => const KazumiScreen(),
        DefaultHomePage.xifanacg => const XifanacgScreen(),
        DefaultHomePage.tvShows => const SizedBox.shrink(),
      };
      Navigator.of(context).push(
        PageRouteBuilder<void>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (_, _, _) => screen,
        ),
      );
    });
  }

  Future<void> _checkRemoteUpdate() async {
    // Ensure native version and cache are initialized before checking remote updates
    await _updateManager.init();
    // Silent check on startup with 12h cooldown
    final update = await _updateManager.checkForUpdate();
    if (mounted && update != null && update.hasUpdate) {
      if (_updateManager.dismissedVersion != update.latestVersion) {
        AboutUpdateDialog.showUpdatePrompt(context, _updateManager);
      }
    }
  }

  void _onDownloadUpdate() {
    if (mounted) setState(() {});
  }

  void _onSearchFocusChanged() {
    if (_searchFocusNode.hasFocus && !_isSearchPanelOpen && mounted) {
      setState(() => _isSearchPanelOpen = true);
    }
  }

  void _submitGlobalSearch(String raw) {
    final trimmed = raw.trim();
    FocusScope.of(context).unfocus();
    setState(() {
      searchQuery = trimmed;
      currentPage = 1;
      _isSearchPanelOpen = false;
    });
    if (trimmed.isEmpty) {
      _globalSearch.cancelAndClear();
      return;
    }
    _globalSearch.run(trimmed);
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _globalSearch.removeListener(_onDownloadUpdate);
    _globalSearch.dispose();
    _deviceProfile.removeListener(_onDownloadUpdate);
    _downloadManager.removeListener(_onDownloadUpdate);
    _historyManager.removeListener(_onDownloadUpdate);
    _updateManager.removeListener(_onDownloadUpdate);
    _favoritesManager.removeListener(_onDownloadUpdate);
    DeepLinkService().dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    if (widget.initialEpisodes != null && widget.initialEpisodes!.isNotEmpty) {
      final sortedInitial = List<CatalogEpisode>.from(widget.initialEpisodes!)
        ..sort(CatalogParser.compareDateDescending);
      setState(() {
        allEpisodes = sortedInitial;
        _pageCache[1] = allEpisodes;
        selectedEpisode = allEpisodes.first;
        isLoading = false;
      });
      return;
    }
    try {
      if (currentChannel.id == ShowChannels.defaultChannel.id) {
        final jsonStr = await rootBundle.loadString('assets/catalog.json');
        final data = json.decode(jsonStr) as Map<String, dynamic>;
        final eps = (data['episodes'] as List<dynamic>)
            .map((e) {
              final ep = CatalogEpisode.fromJson(e as Map<String, dynamic>);
              return ep.copyWith(
                showId: ep.showId.isNotEmpty ? ep.showId : ShowChannels.defaultChannel.id,
                showName: ep.showName.isNotEmpty ? ep.showName : ShowChannels.defaultChannel.name,
              );
            })
            .toList();
        eps.sort(CatalogParser.compareDateDescending);
        setState(() {
          allEpisodes = eps;
          _pageCache[1] = eps;
          selectedEpisode = eps.isNotEmpty ? eps.first : null;
          isLoading = false;
        });
        if (widget.autoRefresh) {
          _refreshCatalogInBackground();
        }
        return;
      }
    } catch (_) {}

    final fallback = List<CatalogEpisode>.from(
      currentChannel.fallbackEpisodes.isNotEmpty
          ? currentChannel.fallbackEpisodes
          : ShowChannels.defaultChannel.fallbackEpisodes,
    )..sort(CatalogParser.compareDateDescending);
    setState(() {
      allEpisodes = fallback;
      _pageCache[1] = fallback;
      selectedEpisode = fallback.isNotEmpty ? fallback.first : null;
      isLoading = false;
    });
    if (widget.autoRefresh) {
      _refreshCatalogInBackground();
    }
  }

  Future<void> _refreshCatalogInBackground() async {
    await refreshCatalog(silent: true);
  }

  Future<void> refreshCatalog({bool silent = false}) async {
    if (isRefreshing) return;
    if (!silent) {
      setState(() => isRefreshing = true);
    }
    try {
      final res = await http
          .get(
            Uri.parse(currentChannel.categoryUrl),
            headers: const {
              'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
              'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final parsed = CatalogParser.parseList(
          res.body,
          showId: currentChannel.id,
          defaultShowName: currentChannel.name,
        );
        if (parsed.isNotEmpty && mounted) {
          final existingUrls = allEpisodes.map((e) => e.url).toSet();
          final newEps = parsed.where((p) => !existingUrls.contains(p.url)).toList();
          final combined = (newEps.isNotEmpty ? [...newEps, ...allEpisodes] : parsed)
            ..sort(CatalogParser.compareDateDescending);
          setState(() {
            allEpisodes = combined;
            _pageCache[1] = allEpisodes;
            currentPage = 1;
          });
        }
      }
    } catch (_) {
      // Offline / network failure: keep cached items cleanly
    } finally {
      if (mounted) {
        setState(() => isRefreshing = false);
      }
    }
  }

  void _switchChannel(ShowChannel newChannel) {
    if (newChannel.id == currentChannel.id) return;
    _globalSearch.cancelAndClear();
    setState(() {
      currentChannel = newChannel;
      currentPage = 1;
      searchQuery = '';
      _isSearchPanelOpen = false;
      _searchController.clear();

      final cached = _channelPageCache[newChannel.id]?[1];
      if (cached != null && cached.isNotEmpty) {
        allEpisodes = List<CatalogEpisode>.from(cached)..sort(CatalogParser.compareDateDescending);
      } else if (newChannel.fallbackEpisodes.isNotEmpty) {
        allEpisodes = List<CatalogEpisode>.from(newChannel.fallbackEpisodes)..sort(CatalogParser.compareDateDescending);
        _pageCache[1] = allEpisodes;
      } else {
        allEpisodes = [];
      }
      selectedEpisode = allEpisodes.isNotEmpty ? allEpisodes.first : null;
    });

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }

    if (widget.autoRefresh) {
      refreshCatalog(silent: true);
    }
  }

  void _showChannelPicker() {
    showUnifiedChannelPicker(
      context: context,
      activeId: currentChannel.id,
      onSelectShow: _switchChannel,
      onSelectDuboku: _openDuboku,
      onSelectKubb: _openKubb,
      onSelectXiaobao: _openXiaobao,
      onSelectNunuyy: _openNunuyy,
      onSelectHuarenok: _openHuarenok,
      onSelectKkys20: _openKkys20,
      onSelectGirigiri: _openGirigiri,
      onSelectKazumi: _openKazumi,
      onSelectXifanacg: _openXifanacg,
    );
  }

  Future<void> goToPage(int page) async {
    if (page < 1 || page == currentPage || isLoadingPage) return;

    if (searchQuery.isNotEmpty) {
      setState(() {
        currentPage = page;
      });
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
      return;
    }

    if (_pageCache.containsKey(page) && _pageCache[page]!.isNotEmpty) {
      setState(() {
        currentPage = page;
      });
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
      return;
    }

    setState(() {
      isLoadingPage = true;
      currentPage = page;
    });
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }

    try {
      final url = currentChannel.pageUrl(page);
      final res = await http.get(
        Uri.parse(url),
        headers: const {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
          'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        },
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final parsed = CatalogParser.parseList(
          res.body,
          showId: currentChannel.id,
          defaultShowName: currentChannel.name,
        );
        if (parsed.isNotEmpty && mounted) {
          parsed.sort(CatalogParser.compareDateDescending);
          _pageCache[page] = parsed;
          setState(() {});
        }
      }
    } catch (_) {
      // Offline / network failure: keep existing state cleanly
    } finally {
      if (mounted) {
        setState(() {
          isLoadingPage = false;
        });
      }
    }
  }

  Future<void> loadMoreEpisodes() => goToPage(currentPage + 1);

  void _pushLocalPlayer(CatalogEpisode ep, int targetPartIndex) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NativePlayerScreen(
          episode: ep,
          initialPartIndex: targetPartIndex,
          playlist: displayEpisodes,
        ),
      ),
    );
  }

  void _openPlayer(CatalogEpisode ep, int partIndex) {
    int targetPartIndex = partIndex;
    if (partIndex == 0 && ep.parts.length > 1) {
      for (int i = 0; i < ep.parts.length; i++) {
        final rec = _historyManager.getRecord(ep.id, ep.parts[i].label);
        if (rec != null && !rec.isCompleted && rec.positionMs > 5000) {
          targetPartIndex = i;
          break;
        } else if (rec != null && rec.isCompleted && i + 1 < ep.parts.length) {
          targetPartIndex = i + 1;
        }
      }
    }

    final castSession = TvCastSessionManager.instance;
    if (!DeviceProfile().isTvDevice && castSession.isConnected) {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        useSafeArea: true,
        builder: (sheetCtx) {
          AppColors.watch(sheetCtx);
          final label = ep.parts.length > targetPartIndex
              ? '${ep.title} (${ep.parts[targetPartIndex].label})'
              : ep.title;
          return Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceSecondary,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
              border: Border(top: BorderSide(color: AppColors.borderSubtle)),
            ),
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              (MediaQuery.of(sheetCtx).viewPadding.bottom > MediaQuery.of(sheetCtx).padding.bottom
                      ? MediaQuery.of(sheetCtx).viewPadding.bottom
                      : MediaQuery.of(sheetCtx).padding.bottom) +
                  AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.body2Medium.copyWith(color: AppColors.textPrimary),
                ),
                const SizedBox(height: AppSpacing.md),
                ListTile(
                  key: const Key('cast_prompt_play_on_tv'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.cast_connected_rounded, color: AppColors.accentForeground),
                  title: Text('在「${castSession.connectedLabel}」上播放', style: AppType.body2Medium),
                  subtitle: Text('立即投放到已連線的電視', style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary)),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    castOrShowSendToTvSheet(
                      context,
                      TvCastPayload.fromCatalogEpisode(ep, partIndex: targetPartIndex),
                    );
                  },
                ),
                ListTile(
                  key: const Key('cast_prompt_play_locally'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.play_circle_outline_rounded, color: AppColors.textPrimary),
                  title: Text('在手機播放', style: AppType.body2Medium),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _pushLocalPlayer(ep, targetPartIndex);
                  },
                ),
              ],
            ),
          );
        },
      );
      return;
    }

    _pushLocalPlayer(ep, targetPartIndex);
  }

  void _handleIncomingDeepLink(String rawUrl) {
    final route = DeepLinkRoute.parseUrl(rawUrl);
    if (route == null || !mounted) return;
    _hasHandledDeepLink = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigateToDeepLink(route);
    });
  }

  Future<void> _navigateToDeepLink(DeepLinkRoute route) async {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);

    switch (route.kind) {
      case DeepLinkKind.tvChannel:
        final ch = ShowChannels.all.firstWhere(
          (c) => c.id == route.channelId,
          orElse: () => ShowChannels.defaultChannel,
        );
        _switchChannel(ch);
        final q = route.searchQuery?.trim() ?? '';
        if (q.isNotEmpty) {
          _searchController.text = q;
          _submitGlobalSearch(q);
        }
        break;
      case DeepLinkKind.portal:
        final src = route.portalSource;
        if (src == null) return;
        final q = route.searchQuery;
        final Widget screen = switch (src) {
          GlobalSearchSourceId.duboku => DubokuScreen(initialSearchQuery: q),
          GlobalSearchSourceId.kubb => KubbScreen(initialSearchQuery: q),
          GlobalSearchSourceId.xiaobao => XiaobaoScreen(initialSearchQuery: q),
          GlobalSearchSourceId.nunuyy => NunuyyScreen(initialSearchQuery: q),
          GlobalSearchSourceId.huarenok => HuarenokScreen(initialSearchQuery: q),
          GlobalSearchSourceId.kkys20 => Kkys20Screen(initialSearchQuery: q),
          GlobalSearchSourceId.girigiri => GirigiriScreen(initialSearchQuery: q),
          GlobalSearchSourceId.kazumi => KazumiScreen(initialSearchQuery: q),
          GlobalSearchSourceId.xifanacg => XifanacgScreen(initialSearchQuery: q),
          GlobalSearchSourceId.tv => const SizedBox.shrink(),
        };
        if (src != GlobalSearchSourceId.tv) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => screen),
          );
        }
        break;
      case DeepLinkKind.library:
        final tab = route.libraryTab ?? 'favorites';
        final Widget screen = switch (tab) {
          'downloads' => const DownloadsScreen(),
          'history' => const HistoryScreen(),
          _ => const FavoritesScreen(),
        };
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => screen),
        );
        break;
      case DeepLinkKind.payload:
        final payload = route.payload;
        if (payload == null) return;
        if (payload.source != GlobalSearchSourceId.tv) {
          openGlobalSearchResult(context, payload.toGlobalSearchItem());
          return;
        }
        final resolvedEp = await _resolveTvEpisodeForDeepLink(payload);
        if (!mounted) return;
        final safePart = resolvedEp.parts.isEmpty
            ? 0
            : payload.partIndex.clamp(0, resolvedEp.parts.length - 1);
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => NativePlayerScreen(
              episode: resolvedEp,
              initialPartIndex: safePart,
              playlist: [resolvedEp],
            ),
          ),
        );
        break;
    }
  }

  Future<CatalogEpisode> _resolveTvEpisodeForDeepLink(TvCastPayload payload) async {
    final targetId = payload.id.trim();
    final targetUrl = payload.url.trim().isNotEmpty ? payload.url.trim() : targetId;

    CatalogEpisode? matchIn(Iterable<CatalogEpisode> eps) {
      for (final ep in eps) {
        if (ep.id == targetId || ep.url == targetUrl || ep.id == targetUrl) {
          return ep;
        }
      }
      return null;
    }

    final fromLive = matchIn(allEpisodes);
    if (fromLive != null) return fromLive;

    for (final pages in _channelPageCache.values) {
      for (final pageEps in pages.values) {
        final found = matchIn(pageEps);
        if (found != null) return found;
      }
    }

    for (final ch in ShowChannels.all) {
      final found = matchIn(ch.fallbackEpisodes);
      if (found != null) return found;
    }

    try {
      final jsonStr = await rootBundle.loadString('assets/catalog.json');
      final data = json.decode(jsonStr) as Map<String, dynamic>;
      final eps = (data['episodes'] as List<dynamic>)
          .map((e) => CatalogEpisode.fromJson(e as Map<String, dynamic>));
      final found = matchIn(eps);
      if (found != null) return found;
    } catch (_) {}

    if (targetUrl.startsWith('http://') || targetUrl.startsWith('https://')) {
      try {
        final res = await http.get(
          Uri.parse(targetUrl),
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
          },
        ).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final parsedParts = CatalogParser.parseParts(res.body, targetUrl);
          final doc = html_parser.parse(res.body);
          final h1Title = doc.querySelector('h1')?.text.trim() ?? '';
          final docTitle = doc.querySelector('title')?.text.trim() ?? '';
          final resolvedTitle = h1Title.isNotEmpty
              ? h1Title
              : docTitle.replaceAll(RegExp(r'\s*[-|–].*$'), '').trim();
          final fallback = payload.toCatalogEpisode();
          return fallback.copyWith(
            title: resolvedTitle.isNotEmpty ? resolvedTitle : fallback.title,
            parts: parsedParts.isNotEmpty ? parsedParts : fallback.parts,
          );
        }
      } catch (_) {}
    }

    return payload.toCatalogEpisode();
  }

  void _openDownloads() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const DownloadsScreen(),
      ),
    );
  }

  void _openDuboku() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const DubokuScreen(),
      ),
    );
  }

  void _openKubb() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const KubbScreen(),
      ),
    );
  }

  void _openXiaobao() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const XiaobaoScreen(),
      ),
    );
  }

  void _openNunuyy() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const NunuyyScreen(),
      ),
    );
  }

  void _openHuarenok() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const HuarenokScreen(),
      ),
    );
  }

  void _openKkys20() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const Kkys20Screen(),
      ),
    );
  }

  void _openGirigiri() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const GirigiriScreen(),
      ),
    );
  }

  void _openKazumi() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const KazumiScreen(),
      ),
    );
  }

  void _openXifanacg() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const XifanacgScreen(),
      ),
    );
  }

  bool _matchesYear(CatalogEpisode ep, String year) {
    if (year == '全部') return true;
    if (year == '經典懷舊') {
      final date = ep.date.trim();
      if (date.length >= 4) {
        final y = int.tryParse(date.substring(0, 4));
        if (y != null && y <= 2021) return true;
      }
      final match = RegExp(r'(20\d\d)').firstMatch(ep.title);
      if (match != null) {
        final y = int.tryParse(match.group(1)!);
        if (y != null && y <= 2021) return true;
      }
      return false;
    }
    return ep.date.startsWith(year) || ep.title.contains(year);
  }

  int _compareEpisodes(CatalogEpisode a, CatalogEpisode b) {
    final res = CatalogParser.compareDateDescending(a, b);
    return isSortAscending ? -res : res;
  }

  List<CatalogEpisode> get filteredEpisodes {
    if (searchQuery.isEmpty && selectedYear == '全部') return allEpisodes;
    final q = searchQuery.toLowerCase();
    return allEpisodes.where((ep) {
      final matchSearch = searchQuery.isEmpty ||
          ep.title.toLowerCase().contains(q) ||
          ep.date.toLowerCase().contains(q) ||
          ep.overview.toLowerCase().contains(q) ||
          ep.tags.any((t) => t.toLowerCase().contains(q));
      final matchYear = _matchesYear(ep, selectedYear);
      return matchSearch && matchYear;
    }).toList();
  }

  List<CatalogEpisode> get displayEpisodes {
    final isFiltering = searchQuery.isNotEmpty || selectedYear != '全部';

    if (isFiltering) {
      final q = searchQuery.toLowerCase();
      final allKnown = <String, CatalogEpisode>{};
      for (final eps in _pageCache.values) {
        for (final ep in eps) {
          allKnown[ep.url] = ep;
        }
      }
      for (final ep in allEpisodes) {
        allKnown[ep.url] = ep;
      }
      final matched = allKnown.values.where((ep) {
        final matchSearch = searchQuery.isEmpty ||
            ep.title.toLowerCase().contains(q) ||
            ep.date.toLowerCase().contains(q) ||
            ep.overview.toLowerCase().contains(q) ||
            ep.tags.any((t) => t.toLowerCase().contains(q));
        final matchYear = _matchesYear(ep, selectedYear);
        return matchSearch && matchYear;
      }).toList();

      matched.sort(_compareEpisodes);

      const pageSize = 10;
      final startIndex = (currentPage - 1) * pageSize;
      if (startIndex >= matched.length) {
        return matched.isEmpty ? [] : matched.take(pageSize).toList();
      }
      return matched.skip(startIndex).take(pageSize).toList();
    }

    final paged = _pageCache[currentPage] ?? (currentPage == 1 ? allEpisodes : []);
    final sorted = List<CatalogEpisode>.from(paged)..sort(_compareEpisodes);
    return sorted;
  }

  int get totalPages {
    final isFiltering = searchQuery.isNotEmpty || selectedYear != '全部';
    if (isFiltering) {
      final q = searchQuery.toLowerCase();
      final allKnown = <String, CatalogEpisode>{};
      for (final eps in _pageCache.values) {
        for (final ep in eps) {
          allKnown[ep.url] = ep;
        }
      }
      for (final ep in allEpisodes) {
        allKnown[ep.url] = ep;
      }
      final matchCount = allKnown.values.where((ep) {
        final matchSearch = searchQuery.isEmpty ||
            ep.title.toLowerCase().contains(q) ||
            ep.date.toLowerCase().contains(q) ||
            ep.overview.toLowerCase().contains(q) ||
            ep.tags.any((t) => t.toLowerCase().contains(q));
        final matchYear = _matchesYear(ep, selectedYear);
        return matchSearch && matchYear;
      }).length;
      return (matchCount / 10).ceil().clamp(1, 99);
    }
    return (currentPage + 4).clamp(10, 99);
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    if (isLoading) {
      return Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: AppColors.accent),
        ),
      );
    }

    final currentDisplayEpisodes = displayEpisodes;
    final downloadedCount = _downloadManager.completedDownloads.length;
    final activeCount = _downloadManager.pendingDownloads.length;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppSystemUi.normalOverlayStyle,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: DeviceProfile.tvOverscanPadding(context),
            child: RefreshIndicator(
              color: AppColors.accent,
              onRefresh: () => refreshCatalog(),
              child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
            // Top App Bar (BoardUI dark secondary surface + hairline bottom separator)
            SliverToBoxAdapter(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final screenWidth = constraints.maxWidth;
                  final isCompact = screenWidth < 370;
                  final isMedium = screenWidth < 430;
                  final btnConstraints = BoxConstraints(
                    minWidth: isCompact ? 32 : (isMedium ? 34 : (screenWidth < 480 ? 35 : 40)),
                    minHeight: isCompact ? 32 : (isMedium ? 34 : (screenWidth < 480 ? 35 : 40)),
                  );

                  return Container(
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSecondary,
                      border: Border(
                        bottom: BorderSide(color: AppColors.borderSeparator),
                      ),
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: isCompact ? 8.0 : (isMedium ? 12.0 : 16.0),
                      vertical: 10.0,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Left Section: Brand Logo + Channel Switcher
                        BrandChannelNavbarLeft(
                          emoji: currentChannel.iconEmoji,
                          iconAsset: currentChannel.iconAsset,
                          label: currentChannel.name,
                          onSwitcherTap: _showChannelPicker,
                          isCompact: isCompact,
                          isMedium: isMedium,
                        ),

                        // Action Buttons: Cast (YouTube-style), Downloads (Library), Settings
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!DeviceProfile().isTvDevice) ...[
                              ListenableBuilder(
                                listenable: TvCastSessionManager.instance,
                                builder: (context, _) {
                                  final castSession = TvCastSessionManager.instance;
                                  final isConnected = castSession.isConnected;
                                  return TvFocusableIconButton(
                                    key: const Key('header_cast_button'),
                                    size: btnConstraints.minWidth,
                                    tooltip: isConnected
                                        ? '已連線至 ${castSession.connectedLabel}'
                                        : '投放到電視',
                                    icon: Icon(
                                      isConnected
                                          ? Icons.cast_connected_rounded
                                          : Icons.cast_rounded,
                                      size: 20,
                                      color: isConnected
                                          ? AppColors.accentForeground
                                          : AppColors.textSecondary,
                                    ),
                                    onPressed: () => showCastDeviceSheet(context),
                                  );
                                },
                              ),
                              const SizedBox(width: 4),
                            ],
                            TvFocusableIconButton(
                              size: btnConstraints.minWidth,
                              tooltip: '下載庫',
                              icon: Icon(
                                Icons.folder_special,
                                size: 20,
                                color: (activeCount > 0 || downloadedCount > 0)
                                    ? AppColors.accentForeground
                                    : AppColors.textSecondary,
                              ),
                              onPressed: _openDownloads,
                            ),
                            const SizedBox(width: 4),
                            TvFocusableIconButton(
                              size: btnConstraints.minWidth,
                              tooltip: '設定與關於',
                              icon: Icon(
                                _updateManager.updateAvailable
                                    ? Icons.system_update_alt
                                    : Icons.settings_outlined,
                                size: 20,
                                color: _updateManager.updateAvailable
                                    ? AppColors.accentForeground
                                    : AppColors.textSecondary,
                              ),
                              onPressed: () => AboutUpdateDialog.show(context, _updateManager),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),

            // BoardUI SearchField (10px radius-2lg + hairline border)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSecondary,
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        border: Border.all(color: AppColors.borderDefault.withValues(alpha: 0.7)),
                        boxShadow: AppShadows.card,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, size: 19, color: AppColors.textSecondary),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: TvFocusableSearchField(
                              controller: _searchController,
                              focusNode: _searchFocusNode,
                              textInputAction: TextInputAction.search,
                              style: AppType.bodyRegular.copyWith(color: AppColors.textPrimary),
                              decoration: InputDecoration(
                                hintText: '搜尋集數、日期 (如 2026-11-08) 或地點 (台北、宜蘭)...',
                                hintStyle: AppType.body2Medium.copyWith(
                                  color: AppColors.textTertiary,
                                  fontWeight: FontWeight.w400,
                                ),
                                border: InputBorder.none,
                                isDense: true,
                              ),
                              onChanged: (val) {
                                final trimmed = val.trim();
                                setState(() {
                                  searchQuery = trimmed;
                                  currentPage = 1;
                                });
                                if (trimmed.isEmpty) {
                                  _globalSearch.cancelAndClear();
                                }
                              },
                              onSubmitted: _submitGlobalSearch,
                            ),
                          ),
                          if (searchQuery.isNotEmpty)
                            TvFocusableButton(
                              borderRadius: BorderRadius.circular(AppRadius.pill),
                              onPressed: () {
                                _searchController.clear();
                                _globalSearch.cancelAndClear();
                                setState(() {
                                  searchQuery = '';
                                  currentPage = 1;
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: AppColors.surfacePrimary,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.close, size: 14, color: AppColors.textSecondary),
                              ),
                            ),
                          TvFocusableButton(
                            key: const Key('home_search_submit_btn'),
                            focusScale: 1.04,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            onPressed: () => _submitGlobalSearch(_searchController.text),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 6),
                              child: Text(
                                '搜尋',
                                style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_isSearchPanelOpen) ...[
                      const SizedBox(height: AppSpacing.xs + 2),
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm + 2),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSecondary,
                          borderRadius: BorderRadius.circular(AppRadius.control + 2),
                          border: Border.all(color: AppColors.borderDefault),
                          boxShadow: AppShadows.card,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GlobalSearchSwitchRow(
                              enabled: _globalSearch.enabled,
                              onToggle: (next) {
                                _globalSearch.toggleEnabled(
                                  next,
                                  fallbackQuery: _searchController.text,
                                );
                              },
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TvFocusableButton(
                                borderRadius: BorderRadius.circular(AppRadius.sm),
                                onPressed: () {
                                  FocusScope.of(context).unfocus();
                                  setState(() => _isSearchPanelOpen = false);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  child: Text(
                                    '收合搜尋設定',
                                    style: AppType.caption1Medium.copyWith(color: AppColors.textSecondary),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Year Filter Chips & Sort Order Switcher (BoardUI Chip & Secondary Button styling)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs + 2, AppSpacing.lg, AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: yearOptions.map((year) {
                            final isSelected = selectedYear == year;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6.0),
                              child: TvFocusableButton(
                                focusScale: 1.04,
                                borderRadius: BorderRadius.circular(AppRadius.badge),
                                onPressed: () {
                                  setState(() {
                                    selectedYear = year;
                                    currentPage = 1;
                                  });
                                },
                                child: ExcludeFocus(
                                  child: FilterChip(
                                    label: Text(
                                      year,
                                      style: (isSelected ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                                        fontFeatures: AppType.tabular,
                                        color: isSelected ? AppColors.onAccent : AppColors.textSecondary,
                                      ),
                                    ),
                                    selected: isSelected,
                                    selectedColor: AppColors.accent,
                                    backgroundColor: AppColors.surfaceSecondary,
                                    checkmarkColor: AppColors.onAccent,
                                    showCheckmark: false,
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(AppRadius.badge),
                                      side: BorderSide(
                                        color: isSelected ? AppColors.accent : AppColors.borderSubtle,
                                      ),
                                    ),
                                    onSelected: (val) {
                                      setState(() {
                                        selectedYear = year;
                                        currentPage = 1;
                                      });
                                    },
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    TvFocusableButton(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      onPressed: () {
                        setState(() {
                          isSortAscending = !isSortAscending;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: isSortAscending ? AppColors.accent : AppColors.surfaceSecondary,
                          borderRadius: BorderRadius.circular(AppRadius.control),
                          border: Border.all(
                            color: isSortAscending ? AppColors.accent : AppColors.borderSubtle,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isSortAscending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                              size: 14,
                              color: isSortAscending ? AppColors.onAccent : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isSortAscending ? '舊到新' : '新到舊',
                              style: AppType.caption1Semibold.copyWith(
                                color: isSortAscending ? AppColors.onAccent : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.sm)),

            // Section Status Strip
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '最新劇集與節目 (Episodes)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.title3Semibold,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.surfacePrimary,
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                      ),
                      child: Text(
                        '(${currentDisplayEpisodes.length} 集)',
                        style: AppType.caption1Semibold.copyWith(
                          color: AppColors.textSecondary,
                          fontFeatures: AppType.tabular,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.sm)),

            // 1-by-1 Vertical Feed
            if (isLoadingPage && currentDisplayEpisodes.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: AppColors.accent),
                      const SizedBox(height: AppSpacing.lg),
                      Text('載入最新集數中...', style: AppType.bodyRegular),
                    ],
                  ),
                ),
              )
            else if (currentDisplayEpisodes.isEmpty) ...[
              if (_globalSearch.activeQuery.isNotEmpty && _globalSearch.enabled) ...[
                if (!_globalSearch.hasPendingOrItems)
                  SliverToBoxAdapter(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xl,
                        vertical: AppSpacing.xl,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSecondary,
                        borderRadius: BorderRadius.circular(AppRadius.modal),
                        border: Border.all(color: AppColors.borderSeparator),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.movie_filter_outlined,
                            color: AppColors.textSecondary,
                            size: 24,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text('無符合篩選條件之集數', style: AppType.bodyMedium),
                        ],
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: GlobalSearchResultsSection(
                    query: _globalSearch.activeQuery,
                    groups: _globalSearch.groups,
                    onDisableGlobalSearch: () => _globalSearch.toggleEnabled(false),
                  ),
                ),
                SliverToBoxAdapter(
                  child: GooglePaginationBar(
                    currentPage: currentPage,
                    totalPages: totalPages,
                    isLoading: isLoadingPage,
                    onPageSelected: goToPage,
                  ),
                ),
              ] else
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Spacer(),
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xl,
                          vertical: AppSpacing.xl,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSecondary,
                          borderRadius: BorderRadius.circular(AppRadius.modal),
                          border: Border.all(color: AppColors.borderSeparator),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.surfacePrimary,
                                borderRadius: BorderRadius.circular(AppRadius.control),
                              ),
                              child: Icon(
                                Icons.movie_filter_outlined,
                                color: AppColors.textSecondary,
                                size: 22,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text('無符合篩選條件之集數', style: AppType.bodyMedium),
                            if (searchQuery.isNotEmpty || selectedYear != '全部') ...[
                              const SizedBox(height: AppSpacing.md),
                              TvFocusableButton(
                                borderRadius: BorderRadius.circular(AppRadius.control),
                                onPressed: () {
                                  _searchController.clear();
                                  _globalSearch.cancelAndClear();
                                  setState(() {
                                    searchQuery = '';
                                    selectedYear = '全部';
                                    currentPage = 1;
                                  });
                                },
                                child: ExcludeFocus(
                                  child: OutlinedButton(
                                    onPressed: () {
                                      _searchController.clear();
                                      _globalSearch.cancelAndClear();
                                      setState(() {
                                        searchQuery = '';
                                        selectedYear = '全部';
                                        currentPage = 1;
                                      });
                                    },
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.textPrimary,
                                      side: BorderSide(color: AppColors.borderDefault),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(AppRadius.control),
                                      ),
                                    ),
                                    child: Text('重設篩選條件', style: AppType.body2Medium),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Spacer(),
                      GooglePaginationBar(
                        currentPage: currentPage,
                        totalPages: totalPages,
                        isLoading: isLoadingPage,
                        onPageSelected: goToPage,
                      ),
                    ],
                  ),
                ),
              )
            ] else if (DeviceProfile.isWideOrTv(context)) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.xs,
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: DeviceProfile.gridColumns(
                      MediaQuery.sizeOf(context).width,
                      isTv: _deviceProfile.isTvDevice,
                    ),
                    crossAxisSpacing: AppSpacing.md,
                    mainAxisSpacing: AppSpacing.md,
                    childAspectRatio: 0.98,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, idx) {
                      final ep = currentDisplayEpisodes[idx];
                      return TvPictureEpisodeCard(
                        episode: ep,
                        onPlayTapped: () => _openPlayer(ep, 0),
                        onPartTapped: (partIdx) => _openPlayer(ep, partIdx),
                      );
                    },
                    childCount: currentDisplayEpisodes.length,
                  ),
                ),
              ),
              if (_globalSearch.activeQuery.isNotEmpty && _globalSearch.enabled)
                SliverToBoxAdapter(
                  child: GlobalSearchResultsSection(
                    query: _globalSearch.activeQuery,
                    groups: _globalSearch.groups,
                    onDisableGlobalSearch: () => _globalSearch.toggleEnabled(false),
                  ),
                ),
              SliverToBoxAdapter(
                child: GooglePaginationBar(
                  currentPage: currentPage,
                  totalPages: totalPages,
                  isLoading: isLoadingPage,
                  onPageSelected: goToPage,
                ),
              ),
            ] else ...[
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, idx) {
                    final ep = currentDisplayEpisodes[idx];
                    return YouTubeEpisodeCard(
                      episode: ep,
                      onPlayTapped: () => _openPlayer(ep, 0),
                      onPartTapped: (partIdx) => _openPlayer(ep, partIdx),
                    );
                  },
                  childCount: currentDisplayEpisodes.length,
                ),
              ),
              if (_globalSearch.activeQuery.isNotEmpty && _globalSearch.enabled)
                SliverToBoxAdapter(
                  child: GlobalSearchResultsSection(
                    query: _globalSearch.activeQuery,
                    groups: _globalSearch.groups,
                    onDisableGlobalSearch: () => _globalSearch.toggleEnabled(false),
                  ),
                ),
              SliverToBoxAdapter(
                child: GooglePaginationBar(
                  currentPage: currentPage,
                  totalPages: totalPages,
                  isLoading: isLoadingPage,
                  onPageSelected: goToPage,
                ),
              ),
            ],
          ],
        ),
      ),
      ),
      ),
        bottomNavigationBar: DeviceProfile().isTvDevice
            ? null
            : ListenableBuilder(
                listenable: TvCastSessionManager.instance,
                builder: (context, _) => YouTubeMiniCastBar(
                  onTap: () => showCastDeviceSheet(context),
                ),
              ),
    ),
    );
  }
}



/// Full-Width Numbered Pagination Bar
/// [< 上一頁] [1] [2] [3] [4] [5] [下一頁 >]
class GooglePaginationBar extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final bool isLoading;
  final Function(int) onPageSelected;

  const GooglePaginationBar({
    super.key,
    required this.currentPage,
    required this.totalPages,
    required this.isLoading,
    required this.onPageSelected,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final effectiveTotal = totalPages < 1 ? 1 : totalPages;
    const windowSize = 5;
    // Sliding 5-page window centered on current page
    int startPage = (currentPage - 2).clamp(1, effectiveTotal > 4 ? effectiveTotal - 4 : 1);
    int endPage = (startPage + windowSize - 1).clamp(1, effectiveTotal);

    final pages = <int>[];
    for (int i = startPage; i <= endPage; i++) {
      pages.add(i);
    }
    if (pages.isEmpty) pages.add(1);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 16.0),
      child: Row(
        children: [
          // Previous Page Button
          Expanded(
            flex: 3,
            child: TvFocusableButton(
              key: const Key('page_btn_prev'),
              onPressed: (currentPage > 1 && !isLoading)
                  ? () => onPageSelected(currentPage - 1)
                  : () {},
              child: Container(
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: currentPage > 1 ? AppColors.surfaceSecondary : AppColors.surfaceSunken,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: currentPage > 1 ? AppColors.borderDefault : AppColors.borderSeparator,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_ios_new,
                      size: 11,
                      color: currentPage > 1 ? AppColors.textPrimary : AppColors.textTertiary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '上一頁',
                      style: AppType.caption1Semibold.copyWith(
                        color: currentPage > 1 ? AppColors.textPrimary : AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Numbered Page Buttons [1] [2] [3] [4] [5]
          for (final p in pages) ...[
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: TvFocusableButton(
                  key: Key('page_btn_$p'),
                  onPressed: (p != currentPage && !isLoading)
                      ? () => onPageSelected(p)
                      : () {},
                  child: Container(
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p == currentPage ? AppColors.accent : AppColors.surfaceSecondary,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: Border.all(
                        color: p == currentPage ? AppColors.accent : AppColors.borderSubtle,
                      ),
                    ),
                    child: (isLoading && p == currentPage)
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.onAccent,
                            ),
                          )
                        : Text(
                            '$p',
                            style: AppType.bodyMedium.copyWith(
                              fontFeatures: AppType.tabular,
                              fontWeight: p == currentPage ? FontWeight.w700 : FontWeight.w500,
                              color: p == currentPage ? AppColors.onAccent : AppColors.textSecondary,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),

          // Next Page Button
          Expanded(
            flex: 3,
            child: TvFocusableButton(
              key: const Key('page_btn_next'),
              onPressed: (currentPage < effectiveTotal && !isLoading)
                  ? () => onPageSelected(currentPage + 1)
                  : () {},
              child: Container(
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: currentPage < effectiveTotal
                      ? AppColors.surfaceSecondary
                      : AppColors.surfaceSunken,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: currentPage < effectiveTotal
                        ? AppColors.borderDefault
                        : AppColors.borderSeparator,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '下一頁',
                      style: AppType.caption1Semibold.copyWith(
                        color: currentPage < effectiveTotal
                            ? AppColors.textPrimary
                            : AppColors.textTertiary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_ios,
                      size: 11,
                      color: currentPage < effectiveTotal
                          ? AppColors.textPrimary
                          : AppColors.textTertiary,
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
