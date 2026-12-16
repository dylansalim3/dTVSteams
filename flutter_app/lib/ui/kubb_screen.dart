import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../catalog/parser.dart';
import '../kubb/kubb_models.dart';
import '../kubb/kubb_service.dart';
import '../services/download_manager.dart';
import '../services/favorites_manager.dart';
import '../services/global_search_service.dart';
import '../services/tv_cast_service.dart';
import 'send_to_tv_sheet.dart';
import 'share_dialog.dart';
import '../services/playback_history_manager.dart';
import '../services/tv_mode_service.dart';
import '../services/update_manager.dart';
import 'about_update_dialog.dart';
import 'app_tokens.dart';
import 'channel_switcher.dart';
import 'delete_selection_sheet.dart';
import 'downloads_screen.dart';
import 'duboku_screen.dart';
import 'girigiri_screen.dart';
import 'global_search_widgets.dart';
import 'huarenok_screen.dart';
import 'kazumi_screen.dart';
import 'xifanacg_screen.dart';
import 'kkys20_screen.dart';
import 'nunuyy_screen.dart';
import 'player_screen.dart';
import 'xiaobao_screen.dart';
import '../main.dart';

enum _KubbBrowseMode { home, category, search }

class KubbScreen extends StatefulWidget {
  final KubbService? service;
  final String? initialCategoryId;
  final KubbFilterState? initialFilter;
  final String? initialSearchQuery;

  const KubbScreen({
    super.key,
    this.service,
    this.initialCategoryId,
    this.initialFilter,
    this.initialSearchQuery,
  });

  @visibleForTesting
  static void clearRecentSearchesForTesting() =>
      _KubbScreenState._recentSearches.clear();

  @override
  State<KubbScreen> createState() => _KubbScreenState();
}

class _KubbScreenState extends State<KubbScreen> {
  static final List<String> _recentSearches = [];

  late final KubbService _service;
  final DownloadManager _downloadManager = DownloadManager();
  final UpdateManager _updateManager = UpdateManager();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final GlobalSearchController _globalSearch =
      GlobalSearchController(activeSource: GlobalSearchSourceId.kubb);

  _KubbBrowseMode _mode = _KubbBrowseMode.home;
  KubbCategory _selectedCategory = KubbCategories.defaultCategory;
  KubbFilterState _filterState = const KubbFilterState();
  List<KubbFilterGroup> _availableFilterGroups = [];

  final Map<String, KubbPageResult> _pageCache = {};
  List<KubbHomeSection>? _homeCache;

  List<KubbHomeSection> _sections = [];
  List<KubbVodItem> _items = [];
  int _currentPage = 1;
  int _totalPages = 1;
  bool _isLoading = true;
  String? _errorMessage;
  String _activeSearchQuery = '';
  bool _showSearchBar = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? KubbService();
    _globalSearch.addListener(_onGlobalSearchUpdate);
    _downloadManager.init();
    _updateManager.init();
    _loadFilterConditions();

    final initialQuery = widget.initialSearchQuery?.trim() ?? '';
    if (initialQuery.isNotEmpty) {
      _mode = _KubbBrowseMode.search;
      _showSearchBar = true;
      _searchController.text = initialQuery;
      _activeSearchQuery = initialQuery;
      _recordRecentSearch(initialQuery);
      _loadSearchPage(1);
      _globalSearch.run(initialQuery);
    } else if (widget.initialCategoryId != null) {
      _mode = _KubbBrowseMode.category;
      _selectedCategory = KubbCategories.all.firstWhere(
        (c) => c.id == widget.initialCategoryId,
        orElse: () => KubbCategories.defaultCategory,
      );
      if (widget.initialFilter != null) {
        _filterState = widget.initialFilter!;
      }
      _loadCategoryPage(1);
    } else {
      _loadHome();
    }
  }

  Future<void> _loadFilterConditions() async {
    try {
      final groups = await _service.fetchFilterConditions();
      if (mounted && groups.isNotEmpty) {
        setState(() => _availableFilterGroups = groups);
      }
    } catch (_) {}
  }

  void _recordRecentSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _recentSearches.remove(trimmed);
    _recentSearches.insert(0, trimmed);
    if (_recentSearches.length > 8) {
      _recentSearches.removeRange(8, _recentSearches.length);
    }
  }

  void _onGlobalSearchUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _globalSearch.removeListener(_onGlobalSearchUpdate);
    _globalSearch.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String _categoryCacheKey(int page) =>
      'cat:${_selectedCategory.id}:${_filterState.cacheSignature}:$page';

  String _searchCacheKey(int page) => 'search:$_activeSearchQuery:$page';

  Future<void> _loadHome({bool forceRefresh = false}) async {
    if (!forceRefresh && _homeCache != null) {
      setState(() {
        _mode = _KubbBrowseMode.home;
        _sections = _homeCache!;
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }
    setState(() {
      _mode = _KubbBrowseMode.home;
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final sections = await _service.fetchHome();
      if (!mounted) return;
      _homeCache = sections;
      setState(() {
        _sections = sections;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '無法連線至酷播 ($e)';
      });
    }
  }

  Future<void> _loadCategoryPage(int page, {bool forceRefresh = false}) async {
    final key = _categoryCacheKey(page);
    if (!forceRefresh && _pageCache.containsKey(key)) {
      final cached = _pageCache[key]!;
      setState(() {
        _mode = _KubbBrowseMode.category;
        _items = cached.items;
        _currentPage = cached.currentPage;
        _totalPages = cached.totalPages;
        _isLoading = false;
        _errorMessage = null;
      });
      _scrollToTop();
      return;
    }

    setState(() {
      _mode = _KubbBrowseMode.category;
      _isLoading = true;
      _errorMessage = null;
      _currentPage = page;
    });

    try {
      final res = await _service.fetchCategory(
        _selectedCategory,
        page: page,
        filter: _filterState,
      );
      if (!mounted) return;
      _pageCache[key] = res;
      setState(() {
        _items = res.items;
        _currentPage = res.currentPage;
        _totalPages = res.totalPages;
        _isLoading = false;
      });
      _scrollToTop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '載入分類失敗 ($e)';
      });
    }
  }

  Future<void> _loadSearchPage(int page, {bool forceRefresh = false}) async {
    if (_activeSearchQuery.trim().isEmpty) return;
    final key = _searchCacheKey(page);
    if (!forceRefresh && _pageCache.containsKey(key)) {
      final cached = _pageCache[key]!;
      setState(() {
        _mode = _KubbBrowseMode.search;
        _items = cached.items;
        _currentPage = cached.currentPage;
        _totalPages = cached.totalPages;
        _isLoading = false;
        _errorMessage = null;
      });
      _scrollToTop();
      return;
    }

    setState(() {
      _mode = _KubbBrowseMode.search;
      _isLoading = true;
      _errorMessage = null;
      _currentPage = page;
    });

    try {
      final res = await _service.search(_activeSearchQuery, page: page);
      if (!mounted) return;
      _pageCache[key] = res;
      setState(() {
        _items = res.items;
        _currentPage = res.currentPage;
        _totalPages = res.totalPages;
        _isLoading = false;
      });
      _scrollToTop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '搜尋失敗 ($e)';
      });
    }
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  void _selectHome() {
    _searchController.clear();
    _activeSearchQuery = '';
    _loadHome();
  }

  void _selectCategory(KubbCategory category) {
    _searchController.clear();
    _globalSearch.cancelAndClear();
    setState(() {
      _selectedCategory = category;
      _activeSearchQuery = '';
      _filterState = const KubbFilterState();
    });
    _loadCategoryPage(1);
  }

  void _selectCategoryById(String id) {
    final cat = KubbCategories.all.firstWhere(
      (c) => c.id == id,
      orElse: () => KubbCategories.defaultCategory,
    );
    _selectCategory(cat);
  }

  void _submitSearch(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      _clearSearch();
      return;
    }
    _recordRecentSearch(trimmed);
    setState(() {
      _searchController.text = trimmed;
      _activeSearchQuery = trimmed;
    });
    _loadSearchPage(1, forceRefresh: true);
    _globalSearch.run(trimmed);
  }

  void _clearSearch() {
    _searchController.clear();
    _globalSearch.cancelAndClear();
    if (_activeSearchQuery.isNotEmpty) {
      setState(() => _activeSearchQuery = '');
      if (_mode == _KubbBrowseMode.search) {
        _loadHome();
      }
    }
  }

  Future<void> _refreshCurrent() async {
    switch (_mode) {
      case _KubbBrowseMode.home:
        await _loadHome(forceRefresh: true);
        break;
      case _KubbBrowseMode.category:
        await _loadCategoryPage(_currentPage, forceRefresh: true);
        break;
      case _KubbBrowseMode.search:
        await _loadSearchPage(_currentPage, forceRefresh: true);
        break;
    }
  }

  void _openDetail(KubbVodItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => KubbDetailScreen(
          item: item,
          service: _service,
        ),
      ),
    );
  }

  Future<void> _showFilterSheet() async {
    if (_availableFilterGroups.isEmpty) {
      await _loadFilterConditions();
    }
    if (!mounted) return;
    if (_availableFilterGroups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('目前暫無進階篩選條件')),
      );
      return;
    }

    var draft = _filterState;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surfaceOverlay,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            AppColors.watch(sheetCtx);

            String currentVal(String key) => switch (key) {
                  'region' => draft.region.isNotEmpty ? draft.region : _selectedCategory.region,
                  'language' => draft.language,
                  'year' => draft.year,
                  _ => '',
                };

            void setVal(String key, String value) {
              setSheetState(() {
                draft = switch (key) {
                  'region' => draft.copyWith(region: value),
                  'language' => draft.copyWith(language: value),
                  'year' => draft.copyWith(year: value),
                  _ => draft,
                };
              });
            }

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(sheetCtx).size.height * 0.78,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.sm),
                      child: Row(
                        children: [
                          Icon(Icons.tune_rounded, size: 20, color: AppColors.accentForeground),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text('${_selectedCategory.name} · 進階篩選', style: AppType.title3Semibold),
                          ),
                          TextButton(
                            onPressed: () => setSheetState(() {
                              draft = KubbFilterState(sortBy: draft.sortBy);
                            }),
                            child: Text('重設', style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary)),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: AppColors.textSecondary),
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ),
                    Divider(color: AppColors.borderSeparator, height: 1),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _availableFilterGroups.map((g) {
                            final selectedVal = currentVal(g.key);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(g.title, style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary)),
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: g.options.map((opt) {
                                      final isSel = selectedVal == opt.value;
                                      return ChoiceChip(
                                        label: Text(opt.label),
                                        selected: isSel,
                                        selectedColor: AppColors.accent,
                                        backgroundColor: AppColors.surfaceSecondary,
                                        labelStyle: (isSel ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                                          color: isSel ? AppColors.onAccent : AppColors.textSecondary,
                                        ),
                                        side: BorderSide(color: isSel ? AppColors.accent : AppColors.borderSubtle),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.badge)),
                                        onSelected: (_) => setVal(g.key, opt.value),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.onAccent,
                            minimumSize: const Size(0, 46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            setState(() => _filterState = draft);
                            _loadCategoryPage(1, forceRefresh: true);
                          },
                          child: Text('套用篩選', style: AppType.bodyMedium.copyWith(color: AppColors.onAccent)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showPageJumpDialog() async {
    final target = await showDialog<int>(
      context: context,
      builder: (_) => _KubbPageJumpDialog(
        currentPage: _currentPage,
        totalPages: _totalPages,
      ),
    );
    if (target == null || target == _currentPage) return;
    if (_mode == _KubbBrowseMode.category) {
      _loadCategoryPage(target);
    } else if (_mode == _KubbBrowseMode.search) {
      _loadSearchPage(target);
    }
  }

  void _showChannelPicker() {
    showUnifiedChannelPicker(
      context: context,
      activeId: 'kubb',
      onSelectShow: (ch) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => HomeScreen(initialChannelId: ch.id)),
          (_) => false,
        );
      },
      onSelectDuboku: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const DubokuScreen()),
        );
      },
      onSelectKubb: () {},
      onSelectXiaobao: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const XiaobaoScreen()),
        );
      },
      onSelectNunuyy: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const NunuyyScreen()),
        );
      },
      onSelectHuarenok: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HuarenokScreen()),
        );
      },
      onSelectKkys20: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const Kkys20Screen()),
        );
      },
      onSelectGirigiri: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const GirigiriScreen()),
        );
      },
      onSelectKazumi: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const KazumiScreen()),
        );
      },
      onSelectXifanacg: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const XifanacgScreen()),
        );
      },
    );
  }

  Widget _buildTopBar() {
    final isDrillDown = widget.initialCategoryId != null ||
        widget.initialFilter != null ||
        (widget.initialSearchQuery?.trim().isNotEmpty ?? false);

    return LayoutBuilder(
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
            border: Border(bottom: BorderSide(color: AppColors.borderSeparator)),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 8.0 : (isMedium ? 12.0 : 16.0),
            vertical: 10.0,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              BrandChannelNavbarLeft(
                emoji: '🎥',
                label: '酷播',
                onSwitcherTap: _showChannelPicker,
                isCompact: isCompact,
                isMedium: isMedium,
                onBack: isDrillDown ? () => Navigator.of(context).pop() : null,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TvFocusableIconButton(
                    key: const Key('kubb_search_nav_btn'),
                    size: btnConstraints.minWidth,
                    tooltip: '搜尋酷播',
                    icon: Icon(
                      _showSearchBar ? Icons.search_off_rounded : Icons.search_rounded,
                      size: 20,
                      color: (_showSearchBar || _activeSearchQuery.isNotEmpty)
                          ? AppColors.accentForeground
                          : AppColors.textSecondary,
                    ),
                    onPressed: () {
                      setState(() => _showSearchBar = !_showSearchBar);
                      if (!_showSearchBar && _mode == _KubbBrowseMode.search) {
                        _clearSearch();
                      }
                    },
                  ),
                  const SizedBox(width: 4),
                  ListenableBuilder(
                    listenable: _downloadManager,
                    builder: (context, _) {
                      final activeCount = _downloadManager.pendingDownloads.length;
                      final downloadedCount = _downloadManager.completedDownloads.length;
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          TvFocusableIconButton(
                            key: const Key('kubb_downloads_nav_btn'),
                            size: btnConstraints.minWidth,
                            tooltip: '酷播媒體庫（下載 / 收藏 / 紀錄）',
                            icon: Icon(
                              Icons.folder_special,
                              size: 20,
                              color: (activeCount > 0 || downloadedCount > 0)
                                  ? AppColors.accentForeground
                                  : AppColors.textSecondary,
                            ),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => DownloadsScreen(kubbService: _service),
                              ),
                            ),
                          ),
                          if (activeCount > 0)
                            Positioned(
                              top: 2,
                              right: 2,
                              child: IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: AppColors.accent,
                                    borderRadius: BorderRadius.circular(AppRadius.pill),
                                  ),
                                  constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                                  alignment: Alignment.center,
                                  child: Text(
                                    activeCount > 99 ? '99+' : '$activeCount',
                                    style: TextStyle(
                                      color: AppColors.onAccent,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                  ListenableBuilder(
                    listenable: _updateManager,
                    builder: (context, _) {
                      return TvFocusableIconButton(
                        key: const Key('kubb_settings_nav_btn'),
                        size: btnConstraints.minWidth,
                        tooltip: '設定與關於',
                        icon: Icon(
                          _updateManager.updateAvailable ? Icons.system_update_alt : Icons.settings_outlined,
                          size: 20,
                          color: _updateManager.updateAvailable ? AppColors.accentForeground : AppColors.textSecondary,
                        ),
                        onPressed: () => AboutUpdateDialog.show(context, _updateManager),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppSystemUi.normalOverlayStyle,
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(
          child: Padding(
            padding: DeviceProfile.tvOverscanPadding(context),
            child: Column(
              children: [
                _buildTopBar(),
                if (_showSearchBar) _buildSearchBar(),
                _buildNavStrip(),
                if (_mode == _KubbBrowseMode.category) _buildSortAndFilterBar(),
                Expanded(child: _buildBody()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xs),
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
                Icon(Icons.search_rounded, size: 18, color: AppColors.textSecondary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: TvFocusableSearchField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    style: AppType.bodyRegular.copyWith(color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      hintText: '搜尋酷播片名、演員...',
                      hintStyle: AppType.body2Medium.copyWith(
                        color: AppColors.textTertiary,
                        fontWeight: FontWeight.w400,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    onSubmitted: _submitSearch,
                  ),
                ),
                if (_searchController.text.isNotEmpty || _activeSearchQuery.isNotEmpty)
                  TvFocusableIconButton(
                    size: 32,
                    tooltip: '清除搜尋',
                    icon: Icon(Icons.close_rounded, size: 16, color: AppColors.textSecondary),
                    onPressed: _clearSearch,
                  ),
                TvFocusableButton(
                  focusScale: 1.04,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  onPressed: () => _submitSearch(_searchController.text),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 6),
                    child: Text('搜尋', style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          GlobalSearchSwitchRow(
            enabled: _globalSearch.enabled,
            onToggle: (next) => _globalSearch.toggleEnabled(
              next,
              fallbackQuery: _activeSearchQuery.isNotEmpty
                  ? _activeSearchQuery
                  : _searchController.text,
            ),
          ),
          if (_recentSearches.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            SizedBox(
              height: 30,
              child: Row(
                children: [
                  Text('最近：', style: AppType.caption1Regular.copyWith(color: AppColors.textTertiary)),
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _recentSearches.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (context, idx) {
                        final term = _recentSearches[idx];
                        return ActionChip(
                          label: Text(term, style: AppType.caption1Medium.copyWith(color: AppColors.textSecondary)),
                          backgroundColor: AppColors.surfaceSecondary,
                          side: BorderSide(color: AppColors.borderSubtle),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _submitSearch(term),
                        );
                      },
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    icon: Icon(Icons.delete_sweep_outlined, size: 16, color: AppColors.textTertiary),
                    tooltip: '清除搜尋紀錄',
                    onPressed: () => setState(() => _recentSearches.clear()),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNavStrip() {
    Widget buildChip({
      required String label,
      required IconData icon,
      required bool isSelected,
      required VoidCallback onTap,
    }) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: TvFocusableButton(
          focusScale: 1.04,
          borderRadius: BorderRadius.circular(AppRadius.badge),
          onPressed: onTap,
          child: ExcludeFocus(
            child: FilterChip(
              avatar: Icon(
                icon,
                size: 15,
                color: isSelected ? AppColors.onAccent : AppColors.textSecondary,
              ),
              label: Text(
                label,
                style: (isSelected ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                  color: isSelected ? AppColors.onAccent : AppColors.textSecondary,
                ),
              ),
              selected: isSelected,
              selectedColor: AppColors.accent,
              backgroundColor: AppColors.surfaceSecondary,
              showCheckmark: false,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.badge),
                side: BorderSide(color: isSelected ? AppColors.accent : AppColors.borderSubtle),
              ),
              onSelected: (_) => onTap(),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Row(
          children: [
            buildChip(
              label: '精選',
              icon: Icons.home_rounded,
              isSelected: _mode == _KubbBrowseMode.home,
              onTap: _selectHome,
            ),
            ...KubbCategories.all.map(
              (cat) => buildChip(
                label: cat.name,
                icon: cat.icon,
                isSelected: _mode == _KubbBrowseMode.category && _selectedCategory.id == cat.id,
                onTap: () => _selectCategory(cat),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSortAndFilterBar() {
    const sorts = [
      ('最新', 0),
      ('人氣', 1),
      ('評分', 2),
    ];

    final activeTags = <(String, VoidCallback)>[
      if (_filterState.region.isNotEmpty)
        (_filterState.region, () => setState(() => _filterState = _filterState.copyWith(region: ''))),
      if (_filterState.language.isNotEmpty)
        (_filterState.language, () => setState(() => _filterState = _filterState.copyWith(language: ''))),
      if (_filterState.year.isNotEmpty)
        (_filterState.year, () => setState(() => _filterState = _filterState.copyWith(year: ''))),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ...sorts.map((pair) {
                    final isSelected = _filterState.sortBy == pair.$2;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.badge),
                        onTap: () {
                          if (_filterState.sortBy == pair.$2) return;
                          setState(() => _filterState = _filterState.copyWith(sortBy: pair.$2));
                          _loadCategoryPage(1);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: isSelected ? AppColors.accentSoft : AppColors.surfaceSecondary,
                            borderRadius: BorderRadius.circular(AppRadius.badge),
                            border: Border.all(
                              color: isSelected ? AppColors.accent : AppColors.borderSubtle,
                            ),
                          ),
                          child: Text(
                            pair.$1,
                            style: AppType.caption1Semibold.copyWith(
                              color: isSelected ? AppColors.accentForeground : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                  ...activeTags.map((tag) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        label: Text(tag.$1, style: AppType.caption1Semibold),
                        deleteIcon: const Icon(Icons.close, size: 14),
                        onDeleted: () {
                          tag.$2();
                          _loadCategoryPage(1);
                        },
                        visualDensity: VisualDensity.compact,
                        backgroundColor: AppColors.surfacePrimary,
                        side: BorderSide(color: AppColors.borderDefault),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.control),
            onTap: _showFilterSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _filterState.hasActiveFilters ? AppColors.accent : AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(
                  color: _filterState.hasActiveFilters ? AppColors.accent : AppColors.borderSubtle,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.tune_rounded,
                    size: 14,
                    color: _filterState.hasActiveFilters ? AppColors.onAccent : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '篩選',
                    style: AppType.caption1Semibold.copyWith(
                      color: _filterState.hasActiveFilters ? AppColors.onAccent : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: AppColors.accent),
            const SizedBox(height: AppSpacing.md),
            Text('載入酷播片庫中...', style: AppType.body2Medium.copyWith(color: AppColors.textSecondary)),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      if (_mode == _KubbBrowseMode.search &&
          _globalSearch.enabled &&
          _globalSearch.activeQuery.isNotEmpty) {
        return GlobalSearchFallbackScrollView(
          controller: _globalSearch,
          emptyOrErrorMessage: _errorMessage!,
          isError: true,
          onRetry: _refreshCurrent,
          scrollController: _scrollController,
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.cloud_off_rounded, size: 48, color: AppColors.textTertiary),
              const SizedBox(height: AppSpacing.md),
              Text(_errorMessage!, textAlign: TextAlign.center, style: AppType.bodyRegular.copyWith(color: AppColors.textSecondary)),
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重試'),
                onPressed: _refreshCurrent,
              ),
            ],
          ),
        ),
      );
    }

    if (_mode == _KubbBrowseMode.home) {
      if (_sections.isEmpty) {
        return Center(child: Text('暫無片單內容', style: AppType.bodyRegular.copyWith(color: AppColors.textSecondary)));
      }
      return RefreshIndicator(
        color: AppColors.accent,
        onRefresh: _refreshCurrent,
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          itemCount: _sections.length,
          itemBuilder: (context, idx) => _buildHomeSection(_sections[idx]),
        ),
      );
    }

    if (_items.isEmpty) {
      if (_mode == _KubbBrowseMode.search &&
          _globalSearch.enabled &&
          _globalSearch.activeQuery.isNotEmpty) {
        return GlobalSearchFallbackScrollView(
          controller: _globalSearch,
          emptyOrErrorMessage: '找不到符合條件的影片',
          scrollController: _scrollController,
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.movie_filter_outlined, size: 48, color: AppColors.textTertiary),
              const SizedBox(height: AppSpacing.md),
              Text('找不到符合條件的影片', style: AppType.title3Semibold),
              const SizedBox(height: AppSpacing.xs),
              Text(
                _mode == _KubbBrowseMode.search ? '請嘗試其他片名或演員關鍵字' : '請嘗試調整或清除篩選條件',
                style: AppType.bodyRegular.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.accent,
      onRefresh: _refreshCurrent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final crossAxisCount = width >= 900 ? 5 : (width >= 600 ? 4 : 3);
          return CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.md),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    mainAxisSpacing: AppSpacing.md,
                    crossAxisSpacing: AppSpacing.sm + 2,
                    childAspectRatio: 0.56,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _KubbPosterCard(
                      item: _items[index],
                      onTap: () => _openDetail(_items[index]),
                    ),
                    childCount: _items.length,
                  ),
                ),
              ),
              if (_mode == _KubbBrowseMode.search &&
                  _globalSearch.enabled &&
                  _globalSearch.activeQuery.isNotEmpty)
                SliverToBoxAdapter(
                  child: GlobalSearchResultsSection(
                    query: _globalSearch.activeQuery,
                    groups: _globalSearch.groups,
                    onDisableGlobalSearch: () => _globalSearch.toggleEnabled(false),
                  ),
                ),
              SliverToBoxAdapter(child: _buildPaginationBar()),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHomeSection(KubbHomeSection section) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(section.title, style: AppType.title3Semibold),
              TextButton.icon(
                onPressed: () => _selectCategoryById(section.categoryId),
                iconAlignment: IconAlignment.end,
                icon: Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textSecondary),
                label: Text('更多', style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary)),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 214,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            itemCount: section.items.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm + 2),
            itemBuilder: (context, idx) => SizedBox(
              width: 118,
              child: _KubbPosterCard(
                item: section.items[idx],
                onTap: () => _openDetail(section.items[idx]),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPaginationBar() {
    void goTo(int page) {
      if (_mode == _KubbBrowseMode.category) {
        _loadCategoryPage(page);
      } else if (_mode == _KubbBrowseMode.search) {
        _loadSearchPage(page);
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TvFocusableButton(
            enabled: _currentPage > 1,
            borderRadius: BorderRadius.circular(AppRadius.control),
            onPressed: _currentPage > 1 ? () => goTo(_currentPage - 1) : () {},
            child: ExcludeFocus(
              child: OutlinedButton.icon(
                onPressed: _currentPage > 1 ? () => goTo(_currentPage - 1) : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: BorderSide(color: _currentPage > 1 ? AppColors.borderDefault : AppColors.borderSeparator),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('上一頁'),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          TvFocusableButton(
            key: const Key('kubb_page_indicator'),
            enabled: _totalPages > 1,
            borderRadius: BorderRadius.circular(AppRadius.control),
            onPressed: _totalPages > 1 ? _showPageJumpDialog : () {},
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$_currentPage / $_totalPages',
                    style: AppType.caption1Semibold.copyWith(fontFeatures: AppType.tabular),
                  ),
                  if (_totalPages > 1) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.unfold_more_rounded, size: 14, color: AppColors.textSecondary),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          TvFocusableButton(
            enabled: _currentPage < _totalPages,
            borderRadius: BorderRadius.circular(AppRadius.control),
            onPressed: _currentPage < _totalPages ? () => goTo(_currentPage + 1) : () {},
            child: ExcludeFocus(
              child: OutlinedButton.icon(
                onPressed: _currentPage < _totalPages ? () => goTo(_currentPage + 1) : null,
                iconAlignment: IconAlignment.end,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: BorderSide(color: _currentPage < _totalPages ? AppColors.borderDefault : AppColors.borderSeparator),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                label: const Text('下一頁'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KubbPosterCard extends StatelessWidget {
  final KubbVodItem item;
  final VoidCallback onTap;

  const _KubbPosterCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TvFocusableButton(
      focusScale: 1.03,
      borderRadius: BorderRadius.circular(AppRadius.control),
      onPressed: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.control),
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.surfaceSecondary,
                  border: Border.all(color: AppColors.borderSubtle),
                  borderRadius: BorderRadius.circular(AppRadius.control),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.posterUrl.isNotEmpty)
                      Image.network(
                        item.posterUrl,
                        fit: BoxFit.cover,
                        headers: const {
                          'Referer': 'https://www.kubb.tv/',
                          'User-Agent': 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36',
                        },
                        errorBuilder: (_, _, _) => _placeholder(),
                      )
                    else
                      _placeholder(),
                    if (item.score.isNotEmpty)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(AppRadius.badge),
                          ),
                          child: Text(
                            item.score,
                            style: AppType.caption1Semibold.copyWith(
                              color: const Color(0xFFFFC107),
                              fontSize: 10,
                              fontFeatures: AppType.tabular,
                            ),
                          ),
                        ),
                      ),
                    if (item.status.isNotEmpty)
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.85),
                              ],
                            ),
                          ),
                          child: Text(
                            item.status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.caption1Semibold.copyWith(fontSize: 12, height: 1.25),
          ),
        ],
      ),
    );
  }

  Widget _placeholder() {
    return Image.asset(
      'assets/media/thumb_default.png',
      fit: BoxFit.cover,
    );
  }
}

class KubbDetailScreen extends StatefulWidget {
  final KubbVodItem item;
  final KubbService? service;

  const KubbDetailScreen({
    super.key,
    required this.item,
    this.service,
  });

  @override
  State<KubbDetailScreen> createState() => _KubbDetailScreenState();
}

class _KubbDetailScreenState extends State<KubbDetailScreen> {
  late final KubbService _service;
  final DownloadManager _downloadManager = DownloadManager();
  final FavoritesManager _favoritesManager = FavoritesManager();
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();

  KubbVodDetail? _detail;
  bool _isLoading = true;
  String? _errorMessage;
  int _selectedGroupIndex = 0;
  bool _reverseEpisodeOrder = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? KubbService();
    _downloadManager.addListener(_onManagerUpdate);
    _downloadManager.init();
    _favoritesManager.addListener(_onManagerUpdate);
    _favoritesManager.init();
    _historyManager.addListener(_onManagerUpdate);
    _historyManager.init();
    _loadDetail();
  }

  @override
  void dispose() {
    _downloadManager.removeListener(_onManagerUpdate);
    _favoritesManager.removeListener(_onManagerUpdate);
    _historyManager.removeListener(_onManagerUpdate);
    super.dispose();
  }

  void _onManagerUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final detail = await _service.fetchDetail(widget.item.key);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _isLoading = false;
        _selectedGroupIndex = 0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '載入詳情失敗 ($e)';
      });
    }
  }

  String get _episodeId => 'kubb_${_detail?.key ?? widget.item.key}';

  CatalogEpisode _buildCatalogEpisode() {
    final detail = _detail!;
    final group = detail.languageGroups.isNotEmpty
        ? detail.languageGroups[_selectedGroupIndex.clamp(0, detail.languageGroups.length - 1)]
        : const KubbLanguageGroup(name: '', videoKey: '', episodes: []);
    final parts = group.episodes
        .map(
          (ep) => CatalogPart(
            label: ep.name,
            url: KubbService.playUrl(ep.key),
            title: '${detail.title} - ${ep.name}',
            duration: '',
          ),
        )
        .toList();

    return CatalogEpisode(
      id: _episodeId,
      title: detail.title,
      date: detail.year,
      url: KubbService.playUrl(detail.key),
      showId: 'kubb',
      showName: '酷播',
      overview: detail.overview,
      backdrop: detail.posterUrl,
      poster: detail.posterUrl,
      duration: '',
      category: detail.categoryName,
      tags: [
        if (detail.categoryName.isNotEmpty) detail.categoryName,
        if (detail.region.isNotEmpty) detail.region,
        if (detail.year.isNotEmpty) detail.year,
      ],
      parts: parts,
    );
  }

  (int, PlaybackRecord?) _findResumeTarget(KubbLanguageGroup group) {
    PlaybackRecord? latestRec;
    int latestIdx = 0;
    for (var i = 0; i < group.episodes.length; i++) {
      final ep = group.episodes[i];
      final rec = _historyManager.getRecord(_episodeId, ep.name);
      if (rec != null) {
        if (latestRec == null || rec.updatedAt.isAfter(latestRec.updatedAt)) {
          latestRec = rec;
          latestIdx = i;
        }
      }
    }
    return (latestIdx, latestRec);
  }

  void _playEpisode(int episodeIndex) {
    final detail = _detail;
    if (detail == null || detail.languageGroups.isEmpty) return;
    final group = detail.languageGroups[_selectedGroupIndex.clamp(0, detail.languageGroups.length - 1)];
    if (group.episodes.isEmpty) return;

    final safeIndex = episodeIndex.clamp(0, group.episodes.length - 1);
    final catalogEpisode = _buildCatalogEpisode();
    final relById = <String, KubbVodItem>{
      for (final rel in detail.relatedItems) rel.key: rel,
    };
    final recs = detail.relatedItems
        .map(
          (rel) => CatalogEpisode(
            id: rel.key,
            title: rel.title,
            date: rel.status,
            url: '',
            showId: 'kubb',
            showName: '酷播影視',
            poster: rel.posterUrl,
          ),
        )
        .toList();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NativePlayerScreen(
          episode: catalogEpisode,
          initialPartIndex: safeIndex,
          recommendations: recs,
          recommendationsTitle: '相關推薦',
          onRecommendationSelected: (rec) {
            final target = relById[rec.id];
            if (target != null && mounted) {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => KubbDetailScreen(item: target, service: _service),
                ),
              );
            }
          },
        ),
      ),
    );
  }

  Future<void> _toggleFavorite() async {
    if (_detail == null) return;
    final catalogEpisode = _buildCatalogEpisode();
    final isNowFav = await _favoritesManager.toggleFavorite(catalogEpisode);
    if (!mounted) return;
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(isNowFav ? '已加入「我的收藏」' : '已從「我的收藏」移除'),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String? _resolveCategoryId(String categoryName) {
    final lower = categoryName.toLowerCase().trim();
    if (lower.isEmpty) return null;
    if (lower.contains('港')) return 'hk_drama';
    if (lower.contains('短劇') || lower.contains('短剧')) return 'short';
    if (lower.contains('綜藝') || lower.contains('综艺')) return 'variety';
    if (lower.contains('動漫') || lower.contains('动漫')) return 'anime';
    if (lower.contains('紀錄') || lower.contains('纪录')) return 'documentary';
    if (lower.contains('電視劇') || lower.contains('连续剧') || lower.contains('剧')) return 'drama';
    if (lower.contains('電影') || lower.contains('电影') || lower.contains('片')) return 'movie';
    return null;
  }

  void _browseFiltered({String? categoryId, KubbFilterState? filter}) {
    final targetCat = categoryId ??
        _resolveCategoryId(_detail?.categoryName ?? '') ??
        KubbCategories.defaultCategory.id;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => KubbScreen(
          service: _service,
          initialCategoryId: targetCat,
          initialFilter: filter,
        ),
      ),
    );
  }

  void _searchTerm(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => KubbScreen(
          service: _service,
          initialSearchQuery: trimmed,
        ),
      ),
    );
  }

  Future<void> _handleEpisodeLongPress(
    int idx,
    CatalogEpisode catalogEp,
    KubbEpisodeLink ep,
  ) async {
    final isDown = _downloadManager.isDownloaded(
      catalogEp.id,
      ep.name,
      showId: 'kubb',
      title: catalogEp.title,
    );
    final isDl = _downloadManager.isDownloading(
      catalogEp.id,
      ep.name,
      showId: 'kubb',
      title: catalogEp.title,
    );
    final isQueued = _downloadManager.isQueued(
      catalogEp.id,
      ep.name,
      showId: 'kubb',
      title: catalogEp.title,
    );

    if (isDl || isQueued) {
      final item = _downloadManager.getItem(
        catalogEp.id,
        ep.name,
        showId: 'kubb',
        title: catalogEp.title,
      );
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        backgroundColor: AppColors.surfaceOverlay,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
        ),
        builder: (ctx) {
          AppColors.watch(ctx);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item != null)
                    ListTile(
                      leading: Icon(Icons.pause_circle_outline_rounded, color: AppColors.accentForeground),
                      title: Text('暫停下載 ${ep.name}', style: AppType.bodyMedium),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await _downloadManager.pauseDownload(item);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).removeCurrentSnackBar();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('已暫停下載 ${ep.name}')),
                        );
                      },
                    ),
                  ListTile(
                    leading: Icon(Icons.delete_outline_rounded, color: AppColors.warning),
                    title: Text('停止並刪除 ${ep.name}', style: AppType.bodyMedium.copyWith(color: AppColors.warning)),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final freed = await _downloadManager.deleteDownload(
                        catalogEp.id,
                        ep.name,
                        showId: 'kubb',
                        title: catalogEp.title,
                      );
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).removeCurrentSnackBar();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            freed > 0
                                ? '已停止並刪除 ${ep.name}（釋出 ${_downloadManager.formatBytes(freed)}）'
                                : '已停止並刪除 ${ep.name}',
                          ),
                          duration: const Duration(seconds: 5),
                          persist: false,
                          action: SnackBarAction(
                            label: '下載庫',
                            textColor: AppColors.accentForeground,
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => DownloadsScreen(kubbService: _service),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
      return;
    }

    if (isDown) {
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        backgroundColor: AppColors.surfaceOverlay,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
        ),
        builder: (ctx) {
          AppColors.watch(ctx);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: Icon(Icons.play_arrow_rounded, color: AppColors.accentForeground),
                    title: Text('離線播放 ${ep.name}', style: AppType.bodyMedium),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _playEpisode(idx);
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.delete_outline_rounded, color: AppColors.warning),
                    title: Text('刪除離線檔案', style: AppType.bodyMedium.copyWith(color: AppColors.warning)),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await _downloadManager.deleteDownload(
                        catalogEp.id,
                        ep.name,
                        showId: 'kubb',
                        title: catalogEp.title,
                      );
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已刪除 ${ep.name} 離線檔案')),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
      return;
    }

    if (idx < catalogEp.parts.length) {
      _downloadManager.startDownload(catalogEp, catalogEp.parts[idx]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已開始下載 ${ep.name}')),
      );
    }
  }

  void _openBatchDownloadSheet() {
    final detail = _detail;
    if (detail == null || detail.languageGroups.isEmpty) return;
    final catalogEpisode = _buildCatalogEpisode();
    final parts = catalogEpisode.parts;
    if (parts.isEmpty) return;

    final selectedIndices = <int>{};
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i];
      if (!_downloadManager.isDownloaded(catalogEpisode.id, p.label,
              showId: 'kubb', title: catalogEpisode.title) &&
          !_downloadManager.isActiveOrQueued(catalogEpisode.id, p.label,
              showId: 'kubb', title: catalogEpisode.title)) {
        selectedIndices.add(i);
      }
    }
    final rootMessenger = ScaffoldMessenger.of(context);
    final rootNavigator = Navigator.of(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surfaceOverlay,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return ListenableBuilder(
              listenable: _downloadManager,
              builder: (_, _) {
                AppColors.watch(sheetCtx);
                final downloadedCount = parts
                    .where((p) => _downloadManager.isDownloaded(
                          catalogEpisode.id,
                          p.label,
                          showId: 'kubb',
                          title: catalogEpisode.title,
                        ))
                    .length;

                return SafeArea(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(sheetCtx).size.height * 0.78,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.sm),
                          child: Row(
                            children: [
                              Icon(Icons.download_for_offline_rounded, size: 22, color: AppColors.accentForeground),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('選擇下載集數', style: AppType.title3Semibold),
                                    Text(
                                      '已下載 $downloadedCount/${parts.length} 集 • 支援 HLS 離線儲存',
                                      style: AppType.caption1Medium.copyWith(color: AppColors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  setSheetState(() {
                                    final selectable = <int>{
                                      for (var i = 0; i < parts.length; i++)
                                        if (!_downloadManager.isDownloaded(
                                                catalogEpisode.id, parts[i].label,
                                                showId: 'kubb', title: catalogEpisode.title) &&
                                            !_downloadManager.isActiveOrQueued(
                                                catalogEpisode.id, parts[i].label,
                                                showId: 'kubb', title: catalogEpisode.title))
                                          i,
                                    };
                                    if (selectedIndices.length == selectable.length) {
                                      selectedIndices.clear();
                                    } else {
                                      selectedIndices
                                        ..clear()
                                        ..addAll(selectable);
                                    }
                                  });
                                },
                                child: Text(
                                  selectedIndices.isEmpty ? '全選未下載' : '取消全選',
                                  style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground),
                                ),
                              ),
                              IconButton(
                                icon: Icon(Icons.close_rounded, color: AppColors.textSecondary),
                                onPressed: () => Navigator.of(ctx).pop(),
                              ),
                            ],
                          ),
                        ),
                        Divider(color: AppColors.borderSeparator, height: 1),
                        if (parts.length > 2)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  ActionChip(
                                    label: Text('前 10 集', style: AppType.caption1Semibold),
                                    backgroundColor: AppColors.surfaceSecondary,
                                    side: BorderSide(color: AppColors.borderSubtle),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      setSheetState(() {
                                        selectedIndices.clear();
                                        for (var i = 0; i < parts.length && i < 10; i++) {
                                          if (!_downloadManager.isDownloaded(
                                                  catalogEpisode.id, parts[i].label,
                                                  showId: 'kubb', title: catalogEpisode.title) &&
                                              !_downloadManager.isActiveOrQueued(
                                                  catalogEpisode.id, parts[i].label,
                                                  showId: 'kubb', title: catalogEpisode.title)) {
                                            selectedIndices.add(i);
                                          }
                                        }
                                      });
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  ActionChip(
                                    label: Text('後 10 集', style: AppType.caption1Semibold),
                                    backgroundColor: AppColors.surfaceSecondary,
                                    side: BorderSide(color: AppColors.borderSubtle),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      setSheetState(() {
                                        selectedIndices.clear();
                                        final start = parts.length > 10 ? parts.length - 10 : 0;
                                        for (var i = start; i < parts.length; i++) {
                                          if (!_downloadManager.isDownloaded(
                                                  catalogEpisode.id, parts[i].label,
                                                  showId: 'kubb', title: catalogEpisode.title) &&
                                              !_downloadManager.isActiveOrQueued(
                                                  catalogEpisode.id, parts[i].label,
                                                  showId: 'kubb', title: catalogEpisode.title)) {
                                            selectedIndices.add(i);
                                          }
                                        }
                                      });
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  ActionChip(
                                    label: Text('區間選擇', style: AppType.caption1Semibold),
                                    backgroundColor: AppColors.surfaceSecondary,
                                    side: BorderSide(color: AppColors.borderSubtle),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () async {
                                      final range = await showDialog<(int, int)>(
                                        context: sheetCtx,
                                        builder: (_) => _KubbEpisodeRangeDialog(maxEpisode: parts.length),
                                      );
                                      if (range != null) {
                                        setSheetState(() {
                                          selectedIndices.clear();
                                          for (var i = range.$1 - 1; i <= range.$2 - 1; i++) {
                                            if (!_downloadManager.isDownloaded(
                                                    catalogEpisode.id, parts[i].label,
                                                    showId: 'kubb', title: catalogEpisode.title) &&
                                                !_downloadManager.isActiveOrQueued(
                                                    catalogEpisode.id, parts[i].label,
                                                    showId: 'kubb', title: catalogEpisode.title)) {
                                              selectedIndices.add(i);
                                            }
                                          }
                                        });
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Flexible(
                          child: ListView.builder(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                            itemCount: parts.length,
                            itemBuilder: (context, idx) {
                              final part = parts[idx];
                              final done = _downloadManager.isDownloaded(
                                catalogEpisode.id,
                                part.label,
                                showId: 'kubb',
                                title: catalogEpisode.title,
                              );
                              final active = _downloadManager.isDownloading(
                                catalogEpisode.id,
                                part.label,
                                showId: 'kubb',
                                title: catalogEpisode.title,
                              );
                              final queued = !done &&
                                  !active &&
                                  _downloadManager.isQueued(
                                    catalogEpisode.id,
                                    part.label,
                                    showId: 'kubb',
                                    title: catalogEpisode.title,
                                  );
                              final failed = !done &&
                                  !active &&
                                  !queued &&
                                  _downloadManager.isFailed(
                                    catalogEpisode.id,
                                    part.label,
                                    showId: 'kubb',
                                    title: catalogEpisode.title,
                                  );
                              final dlItem = _downloadManager.getItem(
                                catalogEpisode.id,
                                part.label,
                                showId: 'kubb',
                                title: catalogEpisode.title,
                              );
                              final checked = selectedIndices.contains(idx);
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Material(
                                  color: AppColors.surfaceSecondary,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(AppRadius.control),
                                    side: BorderSide(
                                      color: done
                                          ? AppColors.success.withValues(alpha: 0.45)
                                          : (checked ? AppColors.accent : AppColors.borderSubtle),
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: ListTile(
                                    dense: true,
                                    onTap: (done || active || queued)
                                        ? null
                                        : () {
                                            setSheetState(() {
                                              if (checked) {
                                                selectedIndices.remove(idx);
                                              } else {
                                                selectedIndices.add(idx);
                                              }
                                            });
                                          },
                                    leading: done
                                        ? Icon(Icons.check_circle_rounded, color: AppColors.success)
                                        : (active
                                            ? SizedBox(
                                                width: 20,
                                                height: 20,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  value: (dlItem != null && dlItem.progress > 0) ? dlItem.progress : null,
                                                  color: AppColors.accent,
                                                ),
                                              )
                                            : (queued
                                                ? Icon(Icons.schedule_rounded, color: AppColors.warning, size: 20)
                                                : Checkbox(
                                                    value: checked,
                                                    activeColor: AppColors.accent,
                                                    onChanged: (val) {
                                                      setSheetState(() {
                                                        if (val == true) {
                                                          selectedIndices.add(idx);
                                                        } else {
                                                          selectedIndices.remove(idx);
                                                        }
                                                      });
                                                    },
                                                  ))),
                                    title: Text(part.label, style: AppType.bodyMedium),
                                    subtitle: Text(
                                      done
                                          ? '已下載至本機${dlItem != null && dlItem.downloadedBytes > 0 ? " • ${_downloadManager.formatBytes(dlItem.downloadedBytes)}" : ""}'
                                          : (active
                                              ? (dlItem != null
                                                  ? '下載中 ${dlItem.progressPercentage} • ${_downloadManager.formatBytes(dlItem.downloadedBytes)}'
                                                  : '下載中...')
                                              : (queued
                                                  ? '排隊等待中 · 將自動接續下載'
                                                  : (failed
                                                      ? (dlItem?.status == DownloadStatus.paused
                                                          ? ((dlItem?.waitingForNetwork ?? false)
                                                              ? '等待網路自動續傳'
                                                              : '已暫停 · 勾選可繼續')
                                                          : '上次下載失敗 · 勾選可重試')
                                                      : 'HLS 串流下載 (.ts)'))),
                                      style: AppType.caption1Regular.copyWith(
                                        color: done
                                            ? AppColors.success
                                            : (active
                                                ? AppColors.accentForeground
                                                : ((failed || queued) ? AppColors.warning : AppColors.textSecondary)),
                                      ),
                                    ),
                                    trailing: (active || queued || done || failed)
                                        ? IconButton(
                                            icon: Icon(Icons.delete_outline, color: AppColors.textTertiary, size: 18),
                                            tooltip: (active || queued) ? '停止並刪除' : '刪除',
                                            onPressed: () => confirmAndDeleteSingleDownload(
                                              context: sheetCtx,
                                              messenger: rootMessenger,
                                              downloadManager: _downloadManager,
                                              episodeId: catalogEpisode.id,
                                              partLabel: part.label,
                                              showId: 'kubb',
                                              episodeTitle: catalogEpisode.title,
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: AppColors.onAccent,
                                minimumSize: const Size(0, 46),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                              ),
                              icon: const Icon(Icons.download_rounded, size: 18),
                              label: Text(
                                selectedIndices.isEmpty
                                    ? '請選擇集數'
                                    : '下載所選 (${selectedIndices.length} 集)',
                                style: AppType.bodyMedium.copyWith(color: AppColors.onAccent),
                              ),
                              onPressed: selectedIndices.isEmpty
                                  ? null
                                  : () {
                                      final pickedParts = selectedIndices.toList()..sort();
                                      final targetParts = pickedParts.map((i) => parts[i]).toList();
                                      Navigator.of(ctx).pop();
                                      _downloadManager.startBatchPartsDownload(catalogEpisode, targetParts);
                                      rootMessenger.removeCurrentSnackBar();
                                      rootMessenger.showSnackBar(
                                        SnackBar(
                                          content: Text('已排入 ${targetParts.length} 集下載任務'),
                                          duration: const Duration(seconds: 5),
                                          persist: false,
                                          action: SnackBarAction(
                                            label: '查看進度',
                                            textColor: AppColors.accentForeground,
                                            onPressed: () => rootNavigator.push(
                                              MaterialPageRoute(
                                                builder: (_) => DownloadsScreen(kubbService: _service),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final detail = _detail;
    final isFav = _favoritesManager.isFavorite(_episodeId);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppSystemUi.normalOverlayStyle,
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          backgroundColor: AppColors.surfaceSecondary,
          elevation: 0,
          scrolledUnderElevation: 0,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(color: AppColors.borderSeparator, height: 1),
          ),
          leading: IconButton(
            icon: Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            detail?.title ?? widget.item.title,
            style: AppType.title3Semibold,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              icon: Icon(
                isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: isFav ? AppColors.accentForeground : AppColors.textSecondary,
              ),
              tooltip: isFav ? '移除收藏' : '加入收藏',
              onPressed: detail == null ? null : _toggleFavorite,
            ),
            IconButton(
              key: const Key('kubb_share_btn'),
              icon: Icon(Icons.share_rounded, color: AppColors.textSecondary),
              tooltip: '分享連結',
              onPressed: () => showSharePayloadDialog(
                context,
                TvCastPayload(
                  source: GlobalSearchSourceId.kubb,
                  id: widget.item.key,
                  title: detail?.title ?? widget.item.title,
                  posterUrl: widget.item.posterUrl,
                  groupIndex: _selectedGroupIndex,
                ),
              ),
            ),
            IconButton(
              key: const Key('kubb_send_to_tv_btn'),
              icon: Icon(Icons.cast_rounded, color: AppColors.textSecondary),
              tooltip: '傳送到電視',
              onPressed: () => castOrShowSendToTvSheet(
                context,
                TvCastPayload(
                  source: GlobalSearchSourceId.kubb,
                  id: widget.item.key,
                  title: detail?.title ?? widget.item.title,
                  posterUrl: widget.item.posterUrl,
                ),
              ),
            ),
            IconButton(
              icon: Icon(Icons.folder_special, color: AppColors.textSecondary),
              tooltip: '酷播下載庫',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DownloadsScreen(kubbService: _service),
                ),
              ),
            ),
          ],
        ),
        body: _isLoading
            ? Center(child: CircularProgressIndicator(color: AppColors.accent))
            : (_errorMessage != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.error_outline_rounded, size: 44, color: AppColors.textTertiary),
                          const SizedBox(height: AppSpacing.md),
                          Text(_errorMessage!, textAlign: TextAlign.center, style: AppType.bodyRegular),
                          const SizedBox(height: AppSpacing.lg),
                          ElevatedButton(
                            onPressed: _loadDetail,
                            child: const Text('重新載入'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _buildDetailBody(detail!)),
      ),
    );
  }

  Widget _buildDetailBody(KubbVodDetail detail) {
    final groups = detail.languageGroups;
    final activeGroup = groups.isNotEmpty
        ? groups[_selectedGroupIndex.clamp(0, groups.length - 1)]
        : const KubbLanguageGroup(name: '', videoKey: '', episodes: []);
    final catalogEpisode = _buildCatalogEpisode();
    final (resumeIdx, resumeRec) = _findResumeTarget(activeGroup);

    final orderedIndices = List<int>.generate(activeGroup.episodes.length, (i) => i);
    if (_reverseEpisodeOrder) {
      orderedIndices.setAll(0, orderedIndices.reversed.toList());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.control),
                child: SizedBox(
                  width: 116,
                  height: 168,
                  child: detail.posterUrl.isNotEmpty
                      ? Image.network(
                          detail.posterUrl,
                          fit: BoxFit.cover,
                          headers: const {
                            'Referer': 'https://www.kubb.tv/',
                            'User-Agent': 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36',
                          },
                          errorBuilder: (_, _, _) => Image.asset(
                            'assets/media/thumb_default.png',
                            fit: BoxFit.cover,
                          ),
                        )
                      : Image.asset(
                          'assets/media/thumb_default.png',
                          fit: BoxFit.cover,
                        ),
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(detail.title, style: AppType.title2Medium),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (detail.score.isNotEmpty) _metaChip('⭐ ${detail.score}', accent: true),
                        if (detail.categoryName.isNotEmpty)
                          _metaChip(
                            detail.categoryName,
                            onTap: () => _browseFiltered(
                              categoryId: _resolveCategoryId(detail.categoryName),
                            ),
                          ),
                        if (detail.region.isNotEmpty)
                          _metaChip(
                            detail.region,
                            onTap: () => _browseFiltered(
                              filter: KubbFilterState(region: detail.region),
                            ),
                          ),
                        if (detail.year.isNotEmpty)
                          _metaChip(
                            detail.year,
                            onTap: () => _browseFiltered(
                              filter: KubbFilterState(year: detail.year),
                            ),
                          ),
                        if (detail.lang.isNotEmpty)
                          _metaChip(
                            detail.lang,
                            onTap: () => _browseFiltered(
                              filter: KubbFilterState(language: detail.lang),
                            ),
                          ),
                      ],
                    ),
                    if (detail.actors.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      _buildClickableCreditRow('主演：', detail.actors),
                    ],
                    if (detail.director.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      _buildClickableCreditRow('導演：', detail.director),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.onAccent,
                    minimumSize: const Size(0, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 22),
                  label: Text(
                    resumeRec != null
                        ? '續播 ${activeGroup.episodes[resumeIdx].name}'
                        : (activeGroup.episodes.isNotEmpty ? '立即播放 ${activeGroup.episodes.first.name}' : '立即播放'),
                    style: AppType.bodyMedium.copyWith(color: AppColors.onAccent),
                  ),
                  onPressed: activeGroup.episodes.isEmpty ? null : () => _playEpisode(resumeIdx),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              OutlinedButton.icon(
                key: const Key('kubb_batch_download_btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: BorderSide(color: AppColors.borderDefault),
                  minimumSize: const Size(0, 46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('下載'),
                onPressed: activeGroup.episodes.isEmpty ? null : _openBatchDownloadSheet,
              ),
              if (_downloadManager.getItemsForEpisode(catalogEpisode).isNotEmpty) ...[
                const SizedBox(width: AppSpacing.xs),
                OutlinedButton(
                  key: const Key('kubb_delete_downloads_btn'),
                  onPressed: () => showDeleteDownloadsSheet(
                    context: context,
                    downloadManager: _downloadManager,
                    items: _downloadManager.getItemsForEpisode(catalogEpisode),
                    title: '選擇要刪除的集數',
                    subtitle: detail.title,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.warning,
                    side: BorderSide(color: AppColors.borderDefault),
                    minimumSize: const Size(46, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                  ),
                  child: const Icon(Icons.delete_outline_rounded, size: 19),
                ),
              ],
            ],
          ),
          if (detail.overview.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('劇情簡介', style: AppType.headlineMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              detail.overview,
              style: AppType.body2Medium.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w400,
                height: 1.5,
              ),
            ),
          ],
          if (groups.length > 1) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('語言 / 播放線路', style: AppType.headlineMedium),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(groups.length, (i) {
                final selected = i == _selectedGroupIndex;
                return ChoiceChip(
                  label: Text(groups[i].name),
                  selected: selected,
                  selectedColor: AppColors.accent,
                  backgroundColor: AppColors.surfaceSecondary,
                  labelStyle: (selected ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                    color: selected ? AppColors.onAccent : AppColors.textSecondary,
                  ),
                  side: BorderSide(color: selected ? AppColors.accent : AppColors.borderSubtle),
                  onSelected: (_) => setState(() => _selectedGroupIndex = i),
                );
              }),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('選集播放 (${activeGroup.episodes.length})', style: AppType.headlineMedium),
              TextButton.icon(
                key: const Key('kubb_episode_sort_btn'),
                onPressed: () => setState(() => _reverseEpisodeOrder = !_reverseEpisodeOrder),
                icon: Icon(
                  _reverseEpisodeOrder ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                label: Text(
                  _reverseEpisodeOrder ? '倒序' : '正序',
                  style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 120,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.3,
            ),
            itemCount: orderedIndices.length,
            itemBuilder: (context, gridIdx) {
              final epIdx = orderedIndices[gridIdx];
              final ep = activeGroup.episodes[epIdx];
              final isResume = resumeRec != null && epIdx == resumeIdx;
              final isDownloaded = _downloadManager.isDownloaded(
                _episodeId,
                ep.name,
                showId: 'kubb',
                title: detail.title,
              );
              final isDownloading = _downloadManager.isDownloading(
                _episodeId,
                ep.name,
                showId: 'kubb',
                title: detail.title,
              );
              final isQueued = !isDownloaded &&
                  !isDownloading &&
                  _downloadManager.isQueued(
                    _episodeId,
                    ep.name,
                    showId: 'kubb',
                    title: detail.title,
                  );
              return InkWell(
                borderRadius: BorderRadius.circular(AppRadius.control),
                onTap: () => _playEpisode(epIdx),
                onLongPress: () => _handleEpisodeLongPress(epIdx, catalogEpisode, ep),
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: isResume ? AppColors.accentSoft : AppColors.surfaceSecondary,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(
                      color: isDownloaded
                          ? AppColors.success.withValues(alpha: 0.5)
                          : (isResume ? AppColors.accent : AppColors.borderSubtle),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          ep.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.caption1Semibold.copyWith(
                            color: isResume ? AppColors.accentForeground : AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (isDownloaded) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.download_done_rounded, size: 13, color: AppColors.success),
                      ] else if (isDownloading) ...[
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 11,
                          height: 11,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: AppColors.accentForeground,
                          ),
                        ),
                      ] else if (isQueued) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.schedule_rounded, size: 12, color: AppColors.warning),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          if (detail.relatedItems.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xl),
            Text('相關推薦', style: AppType.headlineMedium),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              height: 204,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: detail.relatedItems.length,
                separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm + 2),
                itemBuilder: (context, idx) => SizedBox(
                  width: 112,
                  child: _KubbPosterCard(
                    item: detail.relatedItems[idx],
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => KubbDetailScreen(
                          item: detail.relatedItems[idx],
                          service: _service,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }

  Widget _metaChip(String label, {bool accent = false, VoidCallback? onTap}) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent ? AppColors.accentSoft : AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(AppRadius.badge),
        border: Border.all(color: accent ? AppColors.accent : AppColors.borderSubtle),
      ),
      child: Text(
        label,
        style: AppType.caption1Semibold.copyWith(
          fontSize: 11,
          color: accent ? AppColors.accentForeground : AppColors.textSecondary,
        ),
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.badge),
      onTap: onTap,
      child: child,
    );
  }

  Widget _buildClickableCreditRow(String prefix, String rawNames) {
    final names = rawNames
        .split(RegExp(r'[,，、/]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (names.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 4,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          prefix,
          style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary),
        ),
        ...List.generate(names.length, (i) {
          final name = names[i];
          return InkWell(
            borderRadius: BorderRadius.circular(AppRadius.badge),
            onTap: () => _searchTerm(name),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              child: Text(
                i < names.length - 1 ? '$name,' : name,
                style: AppType.caption1Medium.copyWith(
                  color: AppColors.accentForeground,
                  decoration: TextDecoration.underline,
                  decorationColor: AppColors.accentForeground.withValues(alpha: 0.45),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _KubbPageJumpDialog extends StatefulWidget {
  final int currentPage;
  final int totalPages;

  const _KubbPageJumpDialog({
    required this.currentPage,
    required this.totalPages,
  });

  @override
  State<_KubbPageJumpDialog> createState() => _KubbPageJumpDialogState();
}

class _KubbPageJumpDialogState extends State<_KubbPageJumpDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentPage.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed != null && parsed >= 1) {
      Navigator.of(context).pop(parsed.clamp(1, widget.totalPages));
    }
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return AlertDialog(
      backgroundColor: AppColors.surfaceOverlay,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.modal)),
      title: Text('跳轉頁碼 (1–${widget.totalPages})', style: AppType.title3Semibold),
      content: TextField(
        controller: _controller,
        keyboardType: TextInputType.number,
        autofocus: true,
        style: AppType.bodyRegular.copyWith(color: AppColors.textPrimary),
        decoration: InputDecoration(
          hintText: '輸入頁碼',
          hintStyle: AppType.body2Medium.copyWith(color: AppColors.textTertiary),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: AppColors.textSecondary)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: AppColors.onAccent,
          ),
          onPressed: _submit,
          child: const Text('前往'),
        ),
      ],
    );
  }
}

class _KubbEpisodeRangeDialog extends StatefulWidget {
  final int maxEpisode;

  const _KubbEpisodeRangeDialog({required this.maxEpisode});

  @override
  State<_KubbEpisodeRangeDialog> createState() => _KubbEpisodeRangeDialogState();
}

class _KubbEpisodeRangeDialogState extends State<_KubbEpisodeRangeDialog> {
  late final TextEditingController _startCtrl;
  late final TextEditingController _endCtrl;

  @override
  void initState() {
    super.initState();
    _startCtrl = TextEditingController(text: '1');
    _endCtrl = TextEditingController(text: '${widget.maxEpisode}');
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    _endCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return AlertDialog(
      backgroundColor: AppColors.surfaceOverlay,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.modal)),
      title: Text('自訂下載集數區間 (1 - ${widget.maxEpisode})', style: AppType.headlineMedium),
      content: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _startCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: '開始集數'),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text('—'),
          ),
          Expanded(
            child: TextField(
              controller: _endCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: '結束集數'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: AppColors.textSecondary)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: AppColors.onAccent,
          ),
          onPressed: () {
            final s = int.tryParse(_startCtrl.text.trim()) ?? 1;
            final e = int.tryParse(_endCtrl.text.trim()) ?? widget.maxEpisode;
            final low = s.clamp(1, widget.maxEpisode);
            final high = e.clamp(1, widget.maxEpisode);
            Navigator.of(context).pop((low <= high ? low : high, low <= high ? high : low));
          },
          child: const Text('套用'),
        ),
      ],
    );
  }
}
