import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../catalog/parser.dart';
import '../duboku/duboku_models.dart';
import '../duboku/duboku_service.dart';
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
import 'girigiri_screen.dart';
import 'global_search_widgets.dart';
import 'huarenok_screen.dart';
import 'kazumi_screen.dart';
import 'xifanacg_screen.dart';
import 'kkys20_screen.dart';
import 'kubb_screen.dart';
import 'nunuyy_screen.dart';
import 'player_screen.dart';
import 'xiaobao_screen.dart';
import '../main.dart';

enum _DubokuBrowseMode { home, updates, category, search }

class DubokuScreen extends StatefulWidget {
  final DubokuService? service;
  final int? initialCategoryId;
  final DubokuFilterState? initialFilter;
  final String? initialSearchQuery;

  const DubokuScreen({
    super.key,
    this.service,
    this.initialCategoryId,
    this.initialFilter,
    this.initialSearchQuery,
  });

  @visibleForTesting
  static void clearRecentSearchesForTesting() => _DubokuScreenState._recentSearches.clear();

  @override
  State<DubokuScreen> createState() => _DubokuScreenState();
}

class _DubokuScreenState extends State<DubokuScreen> {
  static final List<String> _recentSearches = [];

  late final DubokuService _service;
  final DownloadManager _downloadManager = DownloadManager();
  final UpdateManager _updateManager = UpdateManager();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final GlobalSearchController _globalSearch =
      GlobalSearchController(activeSource: GlobalSearchSourceId.duboku);

  _DubokuBrowseMode _mode = _DubokuBrowseMode.home;
  DubokuCategory _selectedCategory = DubokuCategories.defaultCategory;
  DubokuFilterState _filterState = const DubokuFilterState();
  List<DubokuFilterGroup> _availableFilterGroups = [];

  final Map<String, DubokuPageResult> _pageCache = {};
  List<DubokuHomeSection>? _homeCache;
  List<DubokuHomeSection>? _updatesCache;

  List<DubokuHomeSection> _sections = [];
  List<DubokuVodItem> _items = [];
  int _currentPage = 1;
  int _totalPages = 1;
  bool _isLoading = true;
  String? _errorMessage;
  String _activeSearchQuery = '';
  bool _showSearchBar = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? DubokuService();
    _globalSearch.addListener(_onGlobalSearchUpdate);
    _downloadManager.init();
    _updateManager.init();
    final initialQuery = widget.initialSearchQuery?.trim() ?? '';
    if (initialQuery.isNotEmpty) {
      _mode = _DubokuBrowseMode.search;
      _showSearchBar = true;
      _searchController.text = initialQuery;
      _activeSearchQuery = initialQuery;
      _recordRecentSearch(initialQuery);
      _loadSearchPage(1);
      _globalSearch.run(initialQuery);
    } else if (widget.initialCategoryId != null) {
      _mode = _DubokuBrowseMode.category;
      _selectedCategory = DubokuCategories.all.firstWhere(
        (c) => c.id == widget.initialCategoryId,
        orElse: () => DubokuCategories.defaultCategory,
      );
      if (widget.initialFilter != null) {
        _filterState = widget.initialFilter!;
      }
      _loadCategoryPage(1);
    } else {
      _loadHome();
    }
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
        _mode = _DubokuBrowseMode.home;
        _sections = _homeCache!;
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _mode = _DubokuBrowseMode.home;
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
        _errorMessage = '無法連線至獨播庫 ($e)';
      });
    }
  }

  Future<void> _loadUpdates({bool forceRefresh = false}) async {
    if (!forceRefresh && _updatesCache != null) {
      setState(() {
        _mode = _DubokuBrowseMode.updates;
        _sections = _updatesCache!;
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _mode = _DubokuBrowseMode.updates;
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final sections = await _service.fetchRecentUpdates();
      if (!mounted) return;
      _updatesCache = sections;
      setState(() {
        _sections = sections;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '無法載入最近更新 ($e)';
      });
    }
  }

  Future<void> _loadCategoryPage(int page, {bool forceRefresh = false}) async {
    final key = _categoryCacheKey(page);
    if (!forceRefresh && _pageCache.containsKey(key)) {
      final cached = _pageCache[key]!;
      setState(() {
        _mode = _DubokuBrowseMode.category;
        _items = cached.items;
        _currentPage = cached.currentPage;
        _totalPages = cached.totalPages;
        if (cached.filterGroups.isNotEmpty) {
          _availableFilterGroups = cached.filterGroups;
        }
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _mode = _DubokuBrowseMode.category;
      _isLoading = true;
      _errorMessage = null;
      _currentPage = page;
    });

    try {
      final result = await _service.fetchCategory(
        _selectedCategory.id,
        page: page,
        filter: _filterState,
      );
      if (!mounted) return;
      _pageCache[key] = result;
      setState(() {
        _items = result.items;
        _currentPage = result.currentPage;
        _totalPages = result.totalPages;
        if (result.filterGroups.isNotEmpty) {
          _availableFilterGroups = result.filterGroups;
        }
        _isLoading = false;
      });
      _scrollToTop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '無法連線至獨播庫 ($e)';
      });
    }
  }

  Future<void> _loadSearchPage(int page, {bool forceRefresh = false}) async {
    final key = _searchCacheKey(page);
    if (!forceRefresh && _pageCache.containsKey(key)) {
      final cached = _pageCache[key]!;
      setState(() {
        _mode = _DubokuBrowseMode.search;
        _items = cached.items;
        _currentPage = cached.currentPage;
        _totalPages = cached.totalPages;
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _mode = _DubokuBrowseMode.search;
      _isLoading = true;
      _errorMessage = null;
      _currentPage = page;
    });

    try {
      final result = await _service.search(_activeSearchQuery, page: page);
      if (!mounted) return;
      _pageCache[key] = result;
      setState(() {
        _items = result.items;
        _currentPage = result.currentPage;
        _totalPages = result.totalPages;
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

  void _selectUpdates() {
    _searchController.clear();
    _activeSearchQuery = '';
    _loadUpdates();
  }

  void _selectCategory(DubokuCategory category) {
    _searchController.clear();
    _globalSearch.cancelAndClear();
    setState(() {
      _selectedCategory = category;
      _activeSearchQuery = '';
      _filterState = const DubokuFilterState();
      _availableFilterGroups = [];
    });
    _loadCategoryPage(1);
  }

  void _selectCategoryById(int typeId) {
    final cat = DubokuCategories.all.firstWhere(
      (c) => c.id == typeId,
      orElse: () => DubokuCategories.defaultCategory,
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
      if (_mode == _DubokuBrowseMode.search) {
        _loadHome();
      }
    }
  }

  Future<void> _refreshCurrent() async {
    switch (_mode) {
      case _DubokuBrowseMode.home:
        await _loadHome(forceRefresh: true);
        break;
      case _DubokuBrowseMode.updates:
        await _loadUpdates(forceRefresh: true);
        break;
      case _DubokuBrowseMode.category:
        await _loadCategoryPage(_currentPage, forceRefresh: true);
        break;
      case _DubokuBrowseMode.search:
        await _loadSearchPage(_currentPage, forceRefresh: true);
        break;
    }
  }

  void _openDetail(DubokuVodItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DubokuDetailScreen(
          item: item,
          service: _service,
        ),
      ),
    );
  }

  void _showFilterSheet() {
    var draft = _filterState;
    var draftCategoryId = _selectedCategory.id;
    final groups = _availableFilterGroups.where((g) => g.key != 'by').toList();
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('目前分類暫無進階篩選條件')),
      );
      return;
    }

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
                  'type' => draftCategoryId.toString(),
                  'class' => draft.subClass,
                  'area' => draft.area,
                  'year' => draft.year,
                  'lang' => draft.lang,
                  'letter' => draft.letter,
                  _ => '',
                };

            void setVal(String key, String value) {
              setSheetState(() {
                if (key == 'type') {
                  draftCategoryId = int.tryParse(value) ?? draftCategoryId;
                } else {
                  draft = switch (key) {
                    'class' => draft.copyWith(subClass: value),
                    'area' => draft.copyWith(area: value),
                    'year' => draft.copyWith(year: value),
                    'lang' => draft.copyWith(lang: value),
                    'letter' => draft.copyWith(letter: value),
                    _ => draft,
                  };
                }
              });
            }

            final draftCategory = DubokuCategories.all.firstWhere(
              (c) => c.id == draftCategoryId,
              orElse: () => _selectedCategory,
            );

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
                            child: Text('${draftCategory.name} · 進階篩選', style: AppType.title3Semibold),
                          ),
                          TextButton(
                            onPressed: () {
                              setSheetState(() {
                                draft = DubokuFilterState(sortBy: draft.sortBy);
                              });
                            },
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
                          children: groups.map((g) {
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
                                        labelStyle: AppType.caption1Semibold.copyWith(
                                          color: isSel ? AppColors.onAccent : AppColors.textSecondary,
                                        ),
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
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.lg),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.onAccent,
                            minimumSize: const Size(double.infinity, 44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            setState(() {
                              _selectedCategory = draftCategory;
                              _filterState = draft;
                            });
                            _loadCategoryPage(1);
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

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: DeviceProfile.tvOverscanPadding(context),
          child: Column(
            children: [
              _buildTopBar(),
              if (_showSearchBar) _buildSearchBar(),
              _buildNavStrip(),
              if (_mode == _DubokuBrowseMode.category) _buildSortAndFilterBar(),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  void _openDubokuLibrary(int initialTabIndex) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DownloadsScreen(
          initialTabIndex: initialTabIndex,
          dubokuService: _service,
        ),
      ),
    );
  }

  void _showChannelPicker() {
    showUnifiedChannelPicker(
      context: context,
      activeId: 'duboku',
      onSelectShow: (ch) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => HomeScreen(initialChannelId: ch.id)),
          (_) => false,
        );
      },
      onSelectDuboku: () {},
      onSelectKubb: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const KubbScreen()),
        );
      },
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
                emoji: '🎬',
                label: '獨播庫',
                onSwitcherTap: _showChannelPicker,
                isCompact: isCompact,
                isMedium: isMedium,
                onBack: isDrillDown ? () => Navigator.of(context).pop() : null,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TvFocusableIconButton(
                    key: const Key('duboku_search_nav_btn'),
                    size: btnConstraints.minWidth,
                    tooltip: '搜尋獨播庫',
                    icon: Icon(
                      _showSearchBar ? Icons.search_off_rounded : Icons.search_rounded,
                      size: 20,
                      color: _showSearchBar || _activeSearchQuery.isNotEmpty
                          ? AppColors.accentForeground
                          : AppColors.textSecondary,
                    ),
                    onPressed: () => setState(() => _showSearchBar = !_showSearchBar),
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
                            key: const Key('duboku_downloads_nav_btn'),
                            size: btnConstraints.minWidth,
                            tooltip: '下載庫',
                            icon: Icon(
                              Icons.folder_special,
                              size: 20,
                              color: (activeCount > 0 || downloadedCount > 0)
                                  ? AppColors.accentForeground
                                  : AppColors.textSecondary,
                            ),
                            onPressed: () => _openDubokuLibrary(0),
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
                        key: const Key('duboku_settings_nav_btn'),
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
                      hintText: '搜尋獨播庫片名、演員...',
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
              isSelected: _mode == _DubokuBrowseMode.home,
              onTap: _selectHome,
            ),
            buildChip(
              label: '最近更新',
              icon: Icons.new_releases_rounded,
              isSelected: _mode == _DubokuBrowseMode.updates,
              onTap: _selectUpdates,
            ),
            ...DubokuCategories.all.map(
              (cat) => buildChip(
                label: cat.name,
                icon: cat.icon,
                isSelected: _mode == _DubokuBrowseMode.category && _selectedCategory.id == cat.id,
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
      ('最新', ''),
      ('人氣', '人气'),
      ('評分', '评分'),
    ];

    final activeTags = <(String, VoidCallback)>[
      if (_filterState.subClass.isNotEmpty)
        (_filterState.subClass, () => setState(() => _filterState = _filterState.copyWith(subClass: ''))),
      if (_filterState.area.isNotEmpty)
        (_filterState.area, () => setState(() => _filterState = _filterState.copyWith(area: ''))),
      if (_filterState.year.isNotEmpty)
        (_filterState.year, () => setState(() => _filterState = _filterState.copyWith(year: ''))),
      if (_filterState.lang.isNotEmpty)
        (_filterState.lang, () => setState(() => _filterState = _filterState.copyWith(lang: ''))),
      if (_filterState.letter.isNotEmpty)
        ('字母:${_filterState.letter}', () => setState(() => _filterState = _filterState.copyWith(letter: ''))),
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
          OutlinedButton.icon(
            onPressed: _showFilterSheet,
            style: OutlinedButton.styleFrom(
              foregroundColor: _filterState.hasActiveFilters ? AppColors.accentForeground : AppColors.textPrimary,
              side: BorderSide(
                color: _filterState.hasActiveFilters ? AppColors.accent : AppColors.borderSubtle,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 32),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.badge)),
            ),
            icon: const Icon(Icons.tune_rounded, size: 15),
            label: Text(
              activeTags.isEmpty ? '篩選' : '篩選 (${activeTags.length})',
              style: AppType.caption1Semibold,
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
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.accent),
            const SizedBox(height: AppSpacing.md),
            Text('載入獨播庫節目中...', style: AppType.body2Medium.copyWith(color: AppColors.textSecondary)),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      if (_mode == _DubokuBrowseMode.search &&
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
        child: Container(
          margin: const EdgeInsets.all(AppSpacing.xl),
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: BoxDecoration(
            color: AppColors.surfaceSecondary,
            borderRadius: BorderRadius.circular(AppRadius.modal),
            border: Border.all(color: AppColors.borderSeparator),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 36, color: AppColors.textSecondary),
              const SizedBox(height: AppSpacing.md),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: AppType.body2Medium.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                onPressed: _refreshCurrent,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重新載入'),
              ),
            ],
          ),
        ),
      );
    }

    if (_mode == _DubokuBrowseMode.home || _mode == _DubokuBrowseMode.updates) {
      return _buildSectionsFeed();
    }

    if (_items.isEmpty) {
      if (_mode == _DubokuBrowseMode.search &&
          _globalSearch.enabled &&
          _globalSearch.activeQuery.isNotEmpty) {
        return GlobalSearchFallbackScrollView(
          controller: _globalSearch,
          emptyOrErrorMessage: '找不到相關影片',
          scrollController: _scrollController,
        );
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.movie_filter_outlined, size: 40, color: AppColors.textTertiary),
            const SizedBox(height: AppSpacing.md),
            Text('找不到相關影片', style: AppType.bodyMedium.copyWith(color: AppColors.textSecondary)),
            if (_activeSearchQuery.isNotEmpty || _filterState.hasActiveFilters) ...[
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                onPressed: () {
                  if (_activeSearchQuery.isNotEmpty) {
                    _clearSearch();
                  } else {
                    setState(() => _filterState = const DubokuFilterState());
                    _loadCategoryPage(1);
                  }
                },
                child: Text(_activeSearchQuery.isNotEmpty ? '返回精選首頁' : '清除篩選條件'),
              ),
            ],
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final crossAxisCount = width >= 760 ? 4 : (width >= 480 ? 3 : 2);

        return RefreshIndicator(
          color: AppColors.accent,
          onRefresh: _refreshCurrent,
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.md),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: AppSpacing.md,
                    mainAxisSpacing: AppSpacing.md,
                    childAspectRatio: 0.58,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _DubokuVodCard(
                      item: _items[index],
                      onTap: () => _openDetail(_items[index]),
                    ),
                    childCount: _items.length,
                  ),
                ),
              ),
              if (_mode == _DubokuBrowseMode.search &&
                  _globalSearch.enabled &&
                  _globalSearch.activeQuery.isNotEmpty)
                SliverToBoxAdapter(
                  child: GlobalSearchResultsSection(
                    query: _globalSearch.activeQuery,
                    groups: _globalSearch.groups,
                    onDisableGlobalSearch: () => _globalSearch.toggleEnabled(false),
                  ),
                ),
              if (_totalPages > 1 || _currentPage > 1)
                SliverToBoxAdapter(
                  child: _buildPaginationBar(),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSectionsFeed() {
    if (_sections.isEmpty) {
      return Center(
        child: Text('暫無資料', style: AppType.body2Medium.copyWith(color: AppColors.textSecondary)),
      );
    }

    return RefreshIndicator(
      color: AppColors.accent,
      onRefresh: _refreshCurrent,
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        itemCount: _sections.length,
        itemBuilder: (context, sectionIdx) {
          final section = _sections[sectionIdx];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(section.title, style: AppType.title3Semibold),
                    ),
                    if (section.typeId != null)
                      TextButton(
                        onPressed: () => _selectCategoryById(section.typeId!),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.accentForeground,
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                          minimumSize: const Size(0, 32),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('更多', style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground)),
                            const SizedBox(width: 2),
                            Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.accentForeground),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 226,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  itemCount: section.items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
                  itemBuilder: (context, itemIdx) {
                    return SizedBox(
                      width: 132,
                      child: _DubokuVodCard(
                        item: section.items[itemIdx],
                        onTap: () => _openDetail(section.items[itemIdx]),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showPageJumpDialog(void Function(int target) goPage) async {
    final target = await showDialog<int>(
      context: context,
      builder: (_) => _DubokuPageJumpDialog(
        currentPage: _currentPage,
        totalPages: _totalPages,
      ),
    );
    if (target != null && target != _currentPage) {
      goPage(target);
    }
  }

  Widget _buildPaginationBar() {
    void goPage(int target) {
      if (_mode == _DubokuBrowseMode.search) {
        _loadSearchPage(target);
      } else {
        _loadCategoryPage(target);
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
            onPressed: _currentPage > 1 ? () => goPage(_currentPage - 1) : () {},
            child: ExcludeFocus(
              child: OutlinedButton.icon(
                onPressed: _currentPage > 1 ? () => goPage(_currentPage - 1) : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: BorderSide(color: AppColors.borderDefault),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('上一頁'),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          TvFocusableButton(
            key: const Key('duboku_page_indicator'),
            enabled: _totalPages > 1,
            borderRadius: BorderRadius.circular(AppRadius.control),
            onPressed: _totalPages > 1 ? () => _showPageJumpDialog(goPage) : () {},
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$_currentPage / $_totalPages',
                    style: AppType.caption1Semibold.copyWith(fontFeatures: AppType.tabular),
                  ),
                  if (_totalPages > 1) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.unfold_more_rounded, size: 14, color: AppColors.textTertiary),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          TvFocusableButton(
            enabled: _currentPage < _totalPages,
            borderRadius: BorderRadius.circular(AppRadius.control),
            onPressed: _currentPage < _totalPages ? () => goPage(_currentPage + 1) : () {},
            child: ExcludeFocus(
              child: OutlinedButton.icon(
                onPressed: _currentPage < _totalPages ? () => goPage(_currentPage + 1) : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: BorderSide(color: AppColors.borderDefault),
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

class _DubokuVodCard extends StatelessWidget {
  final DubokuVodItem item;
  final VoidCallback onTap;

  const _DubokuVodCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TvFocusableButton(
      focusScale: 1.03,
      borderRadius: BorderRadius.circular(AppRadius.card),
      onPressed: onTap,
      child: Material(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.card),
        clipBehavior: Clip.antiAlias,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.borderSeparator),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.posterUrl.isNotEmpty)
                      Image.network(
                        item.posterUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _posterPlaceholder(),
                      )
                    else
                      _posterPlaceholder(),
                    if (item.score.isNotEmpty)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                          ),
                          child: Text(
                            item.score,
                            style: const TextStyle(
                              color: Colors.amber,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    if (item.status.isNotEmpty)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.body2Medium.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (item.actors.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.actors,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption1Regular.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _posterPlaceholder() {
    return Image.asset(
      'assets/media/thumb_default.png',
      fit: BoxFit.cover,
    );
  }
}

class DubokuDetailScreen extends StatefulWidget {
  final DubokuVodItem item;
  final DubokuService? service;

  const DubokuDetailScreen({
    super.key,
    required this.item,
    this.service,
  });

  @override
  State<DubokuDetailScreen> createState() => _DubokuDetailScreenState();
}

class _DubokuDetailScreenState extends State<DubokuDetailScreen> {
  late final DubokuService _service;
  final DownloadManager _downloadManager = DownloadManager();
  final FavoritesManager _favoritesManager = FavoritesManager();
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();

  DubokuVodDetail? _detail;
  bool _isLoading = true;
  String? _errorMessage;
  int _selectedGroupIndex = 0;
  bool _reverseEpisodeOrder = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? DubokuService();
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
      final target = widget.item.detailUrl.isNotEmpty
          ? widget.item.detailUrl
          : widget.item.id;
      final detail = await _service.fetchDetail(target);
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

  String get _episodeId => 'dbku_${_detail?.id ?? widget.item.id}';

  CatalogEpisode _buildCatalogEpisode() {
    final detail = _detail!;
    final group = detail.sourceGroups.isNotEmpty
        ? detail.sourceGroups[_selectedGroupIndex.clamp(0, detail.sourceGroups.length - 1)]
        : const DubokuSourceGroup(name: '', episodes: []);
    final parts = group.episodes
        .map(
          (ep) => CatalogPart(
            label: ep.label,
            url: DubokuService.playUrl(ep.playPath),
            title: '${detail.title} - ${ep.label}',
            duration: '',
          ),
        )
        .toList();

    return CatalogEpisode(
      id: _episodeId,
      title: detail.title,
      date: detail.year,
      url: DubokuService.detailUrl(detail.id),
      showId: 'dbku',
      showName: '獨播庫',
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

  (int, PlaybackRecord?) _findResumeTarget(DubokuSourceGroup group) {
    PlaybackRecord? latestRec;
    int latestIdx = 0;
    for (var i = 0; i < group.episodes.length; i++) {
      final ep = group.episodes[i];
      final rec = _historyManager.getRecord(_episodeId, ep.label);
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
    if (detail == null || detail.sourceGroups.isEmpty) return;
    final group = detail.sourceGroups[_selectedGroupIndex.clamp(0, detail.sourceGroups.length - 1)];
    if (group.episodes.isEmpty) return;

    final safeIndex = episodeIndex.clamp(0, group.episodes.length - 1);
    final catalogEpisode = _buildCatalogEpisode();
    final relById = <String, DubokuVodItem>{
      for (final rel in detail.relatedItems) 'dbku_${rel.id}': rel,
    };
    final recs = detail.relatedItems
        .map(
          (rel) => CatalogEpisode(
            id: 'dbku_${rel.id}',
            title: rel.title,
            date: rel.status,
            url: rel.detailUrl,
            showId: 'duboku',
            showName: '獨播庫',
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
                  builder: (_) => DubokuDetailScreen(item: target, service: _service),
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

  int? _resolveCategoryId(String categoryName) {
    final name = categoryName.trim();
    if (name.isEmpty) return null;
    if (name.contains('港')) return 20;
    if (name.contains('陆') || name.contains('陸') || name.contains('国产')) return 13;
    if (name.contains('日') || name.contains('韩') || name.contains('韓')) return 15;
    if (name.contains('台') || name.contains('泰')) return 14;
    if (name.contains('短')) return 21;
    if (name.contains('综') || name.contains('綜')) return 3;
    if (name.contains('影')) return 1;
    if (name.contains('漫')) return 4;
    if (name.contains('连续') || name.contains('連續') || name.contains('剧') || name.contains('劇')) return 2;
    return null;
  }

  void _browseFiltered({int? categoryId, DubokuFilterState? filter}) {
    final targetCat = categoryId ??
        _resolveCategoryId(_detail?.categoryName ?? '') ??
        DubokuCategories.defaultCategory.id;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DubokuScreen(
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
        builder: (_) => DubokuScreen(
          service: _service,
          initialSearchQuery: trimmed,
        ),
      ),
    );
  }

  Future<void> _handleEpisodeLongPress(int idx, CatalogEpisode catalogEp, DubokuEpisodeLink ep) async {
    final isDown = _downloadManager.isDownloaded(catalogEp.id, ep.label,
        showId: 'dbku', title: catalogEp.title);
    final isDl = _downloadManager.isDownloading(catalogEp.id, ep.label,
        showId: 'dbku', title: catalogEp.title);
    final isQueued = _downloadManager.isQueued(catalogEp.id, ep.label,
        showId: 'dbku', title: catalogEp.title);

    if (isDl || isQueued) {
      final item = _downloadManager.getItem(catalogEp.id, ep.label,
          showId: 'dbku', title: catalogEp.title);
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
                      title: Text('暫停下載 ${ep.label}', style: AppType.bodyMedium),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await _downloadManager.pauseDownload(item);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).removeCurrentSnackBar();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('已暫停下載 ${ep.label}')),
                        );
                      },
                    ),
                  ListTile(
                    leading: Icon(Icons.delete_outline_rounded, color: AppColors.warning),
                    title: Text('停止並刪除 ${ep.label}', style: AppType.bodyMedium.copyWith(color: AppColors.warning)),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final freed = await _downloadManager.deleteDownload(catalogEp.id, ep.label,
                          showId: 'dbku', title: catalogEp.title);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).removeCurrentSnackBar();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            freed > 0
                                ? '已停止並刪除 ${ep.label}（釋出 ${_downloadManager.formatBytes(freed)}）'
                                : '已停止並刪除 ${ep.label}',
                          ),
                          duration: const Duration(seconds: 5),
                          persist: false,
                          action: SnackBarAction(
                            label: '下載庫',
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => DownloadsScreen(dubokuService: _service),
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
                    title: Text('離線播放 ${ep.label}', style: AppType.bodyMedium),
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
                      await _downloadManager.deleteDownload(catalogEp.id, ep.label,
                          showId: 'dbku', title: catalogEp.title);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已刪除 ${ep.label} 離線檔案')),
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

    _downloadManager.startDownload(catalogEp, catalogEp.parts[idx]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已開始下載 ${ep.label}')),
    );
  }

  void _showBatchDownloadSheet() {
    final detail = _detail;
    if (detail == null || detail.sourceGroups.isEmpty) return;
    final catalogEpisode = _buildCatalogEpisode();
    final parts = catalogEpisode.parts;
    if (parts.isEmpty) return;

    final selectedLabels = <String>{
      for (final p in parts)
        if (!_downloadManager.isDownloaded(catalogEpisode.id, p.label,
                showId: 'dbku', title: catalogEpisode.title) &&
            !_downloadManager.isActiveOrQueued(catalogEpisode.id, p.label,
                showId: 'dbku', title: catalogEpisode.title))
          p.label,
    };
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
                    .where((p) => _downloadManager.isDownloaded(catalogEpisode.id, p.label,
                        showId: 'dbku', title: catalogEpisode.title))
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
                              Icon(Icons.download_for_offline_rounded, color: AppColors.accentForeground, size: 22),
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
                                    final selectable = parts
                                        .where((p) =>
                                            !_downloadManager.isDownloaded(catalogEpisode.id, p.label,
                                                showId: 'dbku', title: catalogEpisode.title) &&
                                            !_downloadManager.isActiveOrQueued(catalogEpisode.id, p.label,
                                                showId: 'dbku', title: catalogEpisode.title))
                                        .map((p) => p.label)
                                        .toSet();
                                    if (selectedLabels.length == selectable.length) {
                                      selectedLabels.clear();
                                    } else {
                                      selectedLabels
                                        ..clear()
                                        ..addAll(selectable);
                                    }
                                  });
                                },
                                child: Text(
                                  selectedLabels.isEmpty ? '全選未下載' : '取消全選',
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
                                        selectedLabels.clear();
                                        for (final p in parts.take(10)) {
                                          if (!_downloadManager.isDownloaded(catalogEpisode.id, p.label,
                                                  showId: 'dbku', title: catalogEpisode.title) &&
                                              !_downloadManager.isActiveOrQueued(catalogEpisode.id, p.label,
                                                  showId: 'dbku', title: catalogEpisode.title)) {
                                            selectedLabels.add(p.label);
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
                                        selectedLabels.clear();
                                        final start = parts.length > 10 ? parts.length - 10 : 0;
                                        for (final p in parts.skip(start)) {
                                          if (!_downloadManager.isDownloaded(catalogEpisode.id, p.label,
                                                  showId: 'dbku', title: catalogEpisode.title) &&
                                              !_downloadManager.isActiveOrQueued(catalogEpisode.id, p.label,
                                                  showId: 'dbku', title: catalogEpisode.title)) {
                                            selectedLabels.add(p.label);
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
                                        builder: (_) => _DubokuEpisodeRangeDialog(maxEpisode: parts.length),
                                      );
                                      if (range != null) {
                                        setSheetState(() {
                                          selectedLabels.clear();
                                          for (var i = range.$1 - 1; i <= range.$2 - 1; i++) {
                                            final p = parts[i];
                                            if (!_downloadManager.isDownloaded(catalogEpisode.id, p.label,
                                                    showId: 'dbku', title: catalogEpisode.title) &&
                                                !_downloadManager.isActiveOrQueued(catalogEpisode.id, p.label,
                                                    showId: 'dbku', title: catalogEpisode.title)) {
                                              selectedLabels.add(p.label);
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
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                            itemCount: parts.length,
                            itemBuilder: (_, idx) {
                              final p = parts[idx];
                              final isDone = _downloadManager.isDownloaded(catalogEpisode.id, p.label,
                                  showId: 'dbku', title: catalogEpisode.title);
                              final isDl = _downloadManager.isDownloading(catalogEpisode.id, p.label,
                                  showId: 'dbku', title: catalogEpisode.title);
                              final isQueued = !isDone &&
                                  !isDl &&
                                  _downloadManager.isQueued(catalogEpisode.id, p.label,
                                      showId: 'dbku', title: catalogEpisode.title);
                              final isFail = !isDone &&
                                  !isDl &&
                                  !isQueued &&
                                  _downloadManager.isFailed(catalogEpisode.id, p.label,
                                      showId: 'dbku', title: catalogEpisode.title);
                              final item = _downloadManager.getItem(catalogEpisode.id, p.label,
                                  showId: 'dbku', title: catalogEpisode.title);
                              final isSelected = selectedLabels.contains(p.label);

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Material(
                                  color: AppColors.surfaceSecondary,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(AppRadius.control),
                                    side: BorderSide(
                                      color: isDone
                                          ? AppColors.success.withValues(alpha: 0.45)
                                          : (isSelected ? AppColors.accent : AppColors.borderSubtle),
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: ListTile(
                                    dense: true,
                                    onTap: (isDone || isDl || isQueued)
                                        ? null
                                        : () {
                                            setSheetState(() {
                                              if (isSelected) {
                                                selectedLabels.remove(p.label);
                                              } else {
                                                selectedLabels.add(p.label);
                                              }
                                            });
                                          },
                                    leading: isDone
                                        ? Icon(Icons.check_circle_rounded, color: AppColors.success)
                                        : (isDl
                                            ? SizedBox(
                                                width: 20,
                                                height: 20,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  value: (item != null && item.progress > 0) ? item.progress : null,
                                                  color: AppColors.accent,
                                                ),
                                              )
                                            : (isQueued
                                                ? Icon(Icons.schedule_rounded, color: AppColors.warning, size: 20)
                                                : Checkbox(
                                                    value: isSelected,
                                                    activeColor: AppColors.accent,
                                                    onChanged: (v) {
                                                      setSheetState(() {
                                                        if (v == true) {
                                                          selectedLabels.add(p.label);
                                                        } else {
                                                          selectedLabels.remove(p.label);
                                                        }
                                                      });
                                                    },
                                                  ))),
                                    title: Text(p.label, style: AppType.body2Medium),
                                    subtitle: isDone && item != null
                                        ? Text(
                                            '已下載 • ${_downloadManager.formatBytes(item.downloadedBytes)}',
                                            style: AppType.caption1Regular.copyWith(color: AppColors.success),
                                          )
                                        : (isDl && item != null
                                            ? Text(
                                                '下載中 ${item.progressPercentage} • ${_downloadManager.formatBytes(item.downloadedBytes)}',
                                                style: AppType.caption1Regular.copyWith(color: AppColors.accentForeground),
                                              )
                                            : (isQueued
                                                ? Text(
                                                    '排隊等待中 · 將自動接續下載',
                                                    style: AppType.caption1Regular.copyWith(color: AppColors.warning),
                                                  )
                                                : (isFail
                                                    ? Text(
                                                        item?.status == DownloadStatus.paused
                                                            ? ((item?.waitingForNetwork ?? false)
                                                                ? '等待網路自動續傳'
                                                                : '已暫停 · 勾選可繼續')
                                                            : (item?.error ?? '下載失敗，勾選可重試'),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: AppType.caption1Regular.copyWith(color: AppColors.warning),
                                                      )
                                                    : null))),
                                    trailing: (isDl || isQueued || isDone || isFail)
                                        ? IconButton(
                                            icon: Icon(Icons.delete_outline, color: AppColors.textTertiary, size: 18),
                                            tooltip: (isDl || isQueued) ? '停止並刪除' : '刪除',
                                            onPressed: () => confirmAndDeleteSingleDownload(
                                              context: sheetCtx,
                                              messenger: rootMessenger,
                                              downloadManager: _downloadManager,
                                              episodeId: catalogEpisode.id,
                                              partLabel: p.label,
                                              showId: 'dbku',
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
                          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.lg),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: selectedLabels.isEmpty
                                  ? null
                                  : () {
                                      final chosen = parts.where((p) => selectedLabels.contains(p.label)).toList();
                                      Navigator.of(ctx).pop();
                                      _downloadManager.startBatchPartsDownload(
                                        catalogEpisode,
                                        chosen,
                                        concurrency: 2,
                                      );
                                      rootMessenger.removeCurrentSnackBar();
                                      rootMessenger.showSnackBar(
                                        SnackBar(
                                          content: Text('已排入下載佇列（${chosen.length} 集）'),
                                          duration: const Duration(seconds: 5),
                                          persist: false,
                                          action: SnackBarAction(
                                            label: '查看進度',
                                            onPressed: () => rootNavigator.push(
                                              MaterialPageRoute(
                                                builder: (_) => DownloadsScreen(
                                                  dubokuService: _service,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: AppColors.onAccent,
                                minimumSize: const Size(double.infinity, 46),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                              ),
                              icon: const Icon(Icons.download_rounded),
                              label: Text(
                                '下載所選 (${selectedLabels.length} 集)',
                                style: AppType.bodyMedium.copyWith(color: AppColors.onAccent),
                              ),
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
    final title = detail?.title ?? widget.item.title;
    final poster = (detail?.posterUrl.isNotEmpty == true) ? detail!.posterUrl : widget.item.posterUrl;
    final score = (detail?.score.isNotEmpty == true) ? detail!.score : widget.item.score;
    final isFav = _favoritesManager.isFavorite(_episodeId);

    final activeGroup = (detail != null && detail.sourceGroups.isNotEmpty)
        ? detail.sourceGroups[_selectedGroupIndex.clamp(0, detail.sourceGroups.length - 1)]
        : null;
    final resumeInfo = activeGroup != null ? _findResumeTarget(activeGroup) : (0, null);
    final resumeIndex = resumeInfo.$1;
    final resumeRecord = resumeInfo.$2;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surfaceSecondary,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.headlineMedium,
        ),
        actions: [
          if (detail != null) ...[
            IconButton(
              icon: Icon(
                isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: isFav ? AppColors.accentForeground : AppColors.textSecondary,
              ),
              tooltip: isFav ? '取消收藏' : '加入收藏',
              onPressed: _toggleFavorite,
            ),
            IconButton(
              key: const Key('duboku_share_btn'),
              icon: Icon(Icons.share_rounded, color: AppColors.textSecondary),
              tooltip: '分享連結',
              onPressed: () => showSharePayloadDialog(
                context,
                TvCastPayload(
                  source: GlobalSearchSourceId.duboku,
                  id: widget.item.id,
                  title: detail.title,
                  detailUrl: widget.item.detailUrl,
                  posterUrl: poster,
                  groupIndex: _selectedGroupIndex,
                ),
              ),
            ),
            IconButton(
              key: const Key('duboku_send_to_tv_btn'),
              icon: Icon(Icons.cast_rounded, color: AppColors.textSecondary),
              tooltip: '傳送到電視',
              onPressed: () => castOrShowSendToTvSheet(
                context,
                TvCastPayload(
                  source: GlobalSearchSourceId.duboku,
                  id: widget.item.id,
                  title: detail.title,
                  detailUrl: widget.item.detailUrl,
                  posterUrl: poster,
                ),
              ),
            ),
            if (detail.sourceGroups.isNotEmpty)
              IconButton(
                key: const Key('duboku_batch_download_btn'),
                icon: Icon(Icons.download_for_offline_outlined, color: AppColors.textSecondary),
                tooltip: '批次下載',
                onPressed: _showBatchDownloadSheet,
              ),
          ],
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.accent))
          : _errorMessage != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_errorMessage!, style: AppType.body2Medium.copyWith(color: AppColors.textSecondary)),
                      const SizedBox(height: AppSpacing.md),
                      ElevatedButton(
                        onPressed: _loadDetail,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: AppColors.onAccent,
                        ),
                        child: const Text('重試'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadius.card),
                            child: SizedBox(
                              width: 112,
                              height: 162,
                              child: poster.isNotEmpty
                                  ? Image.network(
                                      poster,
                                      fit: BoxFit.cover,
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
                                Text(title, style: AppType.title3Semibold),
                                const SizedBox(height: AppSpacing.sm),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    if (score.isNotEmpty) _metaChip('★ $score', highlight: true),
                                    if (detail != null && detail.categoryName.isNotEmpty)
                                      _metaChip(
                                        detail.categoryName,
                                        onTap: () => _browseFiltered(
                                          categoryId: _resolveCategoryId(detail.categoryName),
                                        ),
                                      ),
                                    if (detail != null && detail.region.isNotEmpty)
                                      _metaChip(
                                        detail.region,
                                        onTap: () => _browseFiltered(
                                          filter: DubokuFilterState(area: detail.region),
                                        ),
                                      ),
                                    if (detail != null && detail.year.isNotEmpty)
                                      _metaChip(
                                        detail.year,
                                        onTap: () => _browseFiltered(
                                          filter: DubokuFilterState(year: detail.year),
                                        ),
                                      ),
                                  ],
                                ),
                                if (detail != null && detail.actors.isNotEmpty) ...[
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    spacing: 4,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '主演：',
                                        style: AppType.caption1Regular.copyWith(color: AppColors.textSecondary),
                                      ),
                                      ...detail.actors
                                          .split(RegExp(r'[,，/、]+'))
                                          .map((e) => e.trim())
                                          .where((e) => e.isNotEmpty)
                                          .take(6)
                                          .map(
                                            (actor) => InkWell(
                                              borderRadius: BorderRadius.circular(AppRadius.xs),
                                              onTap: () => _searchTerm(actor),
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: AppColors.surfaceSecondary,
                                                  borderRadius: BorderRadius.circular(AppRadius.xs),
                                                ),
                                                child: Text(
                                                  actor,
                                                  style: AppType.caption1Regular.copyWith(
                                                    color: AppColors.accentForeground,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                    ],
                                  ),
                                ],
                                if (detail != null && detail.director.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  InkWell(
                                    onTap: () => _searchTerm(
                                      detail.director.split(RegExp(r'[,，/、]+')).first.trim(),
                                    ),
                                    child: Text(
                                      '導演：${detail.director}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.caption1Regular.copyWith(color: AppColors.accentForeground),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      if (activeGroup != null && activeGroup.episodes.isNotEmpty)
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _playEpisode(resumeRecord != null ? resumeIndex : 0),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.accent,
                                  foregroundColor: AppColors.onAccent,
                                  minimumSize: const Size(0, 46),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(AppRadius.control),
                                  ),
                                ),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: Text(
                                  resumeRecord != null
                                      ? '繼續播放 (${activeGroup.episodes[resumeIndex].label} · ${resumeRecord.positionFormatted})'
                                      : '立即播放 (${activeGroup.episodes.first.label})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.bodyMedium.copyWith(color: AppColors.onAccent),
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            OutlinedButton.icon(
                              onPressed: _showBatchDownloadSheet,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.textPrimary,
                                side: BorderSide(color: AppColors.borderDefault),
                                minimumSize: const Size(0, 46),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(AppRadius.control),
                                ),
                              ),
                              icon: const Icon(Icons.download_rounded, size: 18),
                              label: Text('下載', style: AppType.body2Medium),
                            ),
                            if (_downloadManager.getItemsForEpisode(_buildCatalogEpisode()).isNotEmpty) ...[
                              const SizedBox(width: AppSpacing.xs),
                              OutlinedButton(
                                key: const Key('duboku_delete_downloads_btn'),
                                onPressed: () {
                                  final ep = _buildCatalogEpisode();
                                  showDeleteDownloadsSheet(
                                    context: context,
                                    downloadManager: _downloadManager,
                                    items: _downloadManager.getItemsForEpisode(ep),
                                    title: '選擇要刪除的集數',
                                    subtitle: detail?.title ?? '',
                                  );
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.warning,
                                  side: BorderSide(color: AppColors.borderDefault),
                                  minimumSize: const Size(46, 46),
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(AppRadius.control),
                                  ),
                                ),
                                child: const Icon(Icons.delete_outline_rounded, size: 19),
                              ),
                            ],
                          ],
                        ),
                      if (detail != null && detail.overview.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        Text('劇情簡介', style: AppType.headlineMedium),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          detail.overview,
                          style: AppType.bodyRegular.copyWith(
                            color: AppColors.textSecondary,
                            height: 1.5,
                          ),
                        ),
                      ],
                      if (detail != null && detail.sourceGroups.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xl),
                        if (detail.sourceGroups.length > 1)
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.md),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: List.generate(detail.sourceGroups.length, (idx) {
                                  final selected = idx == _selectedGroupIndex;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: ChoiceChip(
                                      label: Text(detail.sourceGroups[idx].name),
                                      selected: selected,
                                      selectedColor: AppColors.accent,
                                      labelStyle: AppType.caption1Semibold.copyWith(
                                        color: selected ? AppColors.onAccent : AppColors.textSecondary,
                                      ),
                                      onSelected: (_) => setState(() => _selectedGroupIndex = idx),
                                    ),
                                  );
                                }),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '選集播放 (${activeGroup!.episodes.length} 集)',
                                style: AppType.headlineMedium,
                              ),
                            ),
                            if (activeGroup.episodes.length > 1)
                              TextButton.icon(
                                key: const Key('duboku_episode_sort_btn'),
                                onPressed: () => setState(() => _reverseEpisodeOrder = !_reverseEpisodeOrder),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.textSecondary,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  minimumSize: const Size(0, 30),
                                ),
                                icon: const Icon(Icons.swap_vert_rounded, size: 16),
                                label: Text(
                                  _reverseEpisodeOrder ? '倒序' : '正序',
                                  style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary),
                                ),
                              ),
                            Text(
                              '長按管理下載',
                              style: AppType.caption1Regular.copyWith(color: AppColors.textTertiary),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: List.generate(
                            activeGroup.episodes.length,
                            (displayPos) {
                              final idx = _reverseEpisodeOrder
                                  ? activeGroup.episodes.length - 1 - displayPos
                                  : displayPos;
                              final ep = activeGroup.episodes[idx];
                              final isDown = _downloadManager.isDownloaded(_episodeId, ep.label,
                                  showId: 'dbku', title: detail.title);
                              final isDl = _downloadManager.isDownloading(_episodeId, ep.label,
                                  showId: 'dbku', title: detail.title);
                              final isQueued = _downloadManager.isQueued(_episodeId, ep.label,
                                  showId: 'dbku', title: detail.title);
                              final dlItem = _downloadManager.getItem(_episodeId, ep.label,
                                  showId: 'dbku', title: detail.title);
                              final isLastWatched = resumeRecord != null && idx == resumeIndex;

                              return GestureDetector(
                                onLongPress: () => _handleEpisodeLongPress(idx, _buildCatalogEpisode(), ep),
                                child: OutlinedButton(
                                  onPressed: () => _playEpisode(idx),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: isLastWatched
                                        ? AppColors.accentForeground
                                        : AppColors.textPrimary,
                                    backgroundColor: isDown
                                        ? AppColors.successSurface
                                        : (isLastWatched
                                            ? AppColors.accentSoft
                                            : AppColors.surfaceSecondary),
                                    side: BorderSide(
                                      color: isDown
                                          ? AppColors.success.withValues(alpha: 0.65)
                                          : (isLastWatched ? AppColors.accent : AppColors.borderSubtle),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(AppRadius.control),
                                    ),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isDown) ...[
                                        Icon(Icons.download_done_rounded, size: 14, color: AppColors.success),
                                        const SizedBox(width: 4),
                                      ] else if (isDl && dlItem != null) ...[
                                        SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 1.8,
                                            color: AppColors.accent,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                      ] else if (isQueued) ...[
                                        Icon(Icons.schedule_rounded, size: 13, color: AppColors.warning),
                                        const SizedBox(width: 4),
                                      ] else if (isLastWatched) ...[
                                        Icon(Icons.play_circle_outline_rounded, size: 14, color: AppColors.accentForeground),
                                        const SizedBox(width: 4),
                                      ],
                                      Text(
                                        isDl && dlItem != null
                                            ? '${ep.label} ${(dlItem.progress * 100).toInt()}%'
                                            : ep.label,
                                        style: AppType.body2Medium.copyWith(
                                          color: isDown
                                              ? AppColors.success
                                              : (isLastWatched
                                                  ? AppColors.accentForeground
                                                  : AppColors.textPrimary),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      if (detail != null && detail.relatedItems.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xl),
                        Text(
                          detail.relatedTitle.isNotEmpty ? detail.relatedTitle : '同類熱播',
                          style: AppType.headlineMedium,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        ...List.generate(detail.relatedItems.length, (rIdx) {
                          final rel = detail.relatedItems[rIdx];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Material(
                              color: AppColors.surfaceSecondary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppRadius.control),
                                side: BorderSide(color: AppColors.borderSubtle),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                dense: true,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => DubokuDetailScreen(item: rel, service: _service),
                                  ),
                                ),
                                leading: rel.posterUrl.isNotEmpty
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(AppRadius.xs),
                                        child: Image.network(
                                          rel.posterUrl,
                                          width: 34,
                                          height: 46,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Image.asset(
                                            'assets/media/thumb_default.png',
                                            width: 34,
                                            height: 46,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      )
                                    : CircleAvatar(
                                        radius: 13,
                                        backgroundColor: rIdx < 3 ? AppColors.accent : AppColors.surfaceSunken,
                                        child: Text(
                                          '${rIdx + 1}',
                                          style: AppType.caption1Semibold.copyWith(
                                            color: rIdx < 3 ? AppColors.onAccent : AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                title: Text(
                                  rel.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.body2Medium,
                                ),
                                trailing: Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textTertiary),
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _metaChip(String label, {bool highlight = false, VoidCallback? onTap}) {
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        label,
        style: AppType.caption1Semibold.copyWith(
          color: highlight ? AppColors.accentForeground : AppColors.textSecondary,
        ),
      ),
    );

    return Material(
      color: highlight ? AppColors.accentSoft : AppColors.surfaceSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.badge),
        side: BorderSide(
          color: highlight ? AppColors.accent.withValues(alpha: 0.4) : AppColors.borderSubtle,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap != null ? InkWell(onTap: onTap, child: child) : child,
    );
  }
}

class _DubokuPageJumpDialog extends StatefulWidget {
  final int currentPage;
  final int totalPages;

  const _DubokuPageJumpDialog({
    required this.currentPage,
    required this.totalPages,
  });

  @override
  State<_DubokuPageJumpDialog> createState() => _DubokuPageJumpDialogState();
}

class _DubokuPageJumpDialogState extends State<_DubokuPageJumpDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.currentPage}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit([String? raw]) {
    final parsed = int.tryParse((raw ?? _controller.text).trim());
    if (parsed != null) {
      Navigator.of(context).pop(parsed.clamp(1, widget.totalPages));
    }
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return AlertDialog(
      backgroundColor: AppColors.surfaceOverlay,
      title: Text('跳轉頁數 (1 - ${widget.totalPages})', style: AppType.title3Semibold),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          hintText: '輸入頁碼',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
        ),
        onSubmitted: _submit,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: AppType.body2Medium.copyWith(color: AppColors.textSecondary)),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: AppColors.onAccent,
          ),
          child: const Text('跳轉'),
        ),
      ],
    );
  }
}

class _DubokuEpisodeRangeDialog extends StatefulWidget {
  final int maxEpisode;

  const _DubokuEpisodeRangeDialog({required this.maxEpisode});

  @override
  State<_DubokuEpisodeRangeDialog> createState() => _DubokuEpisodeRangeDialogState();
}

class _DubokuEpisodeRangeDialogState extends State<_DubokuEpisodeRangeDialog> {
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
          child: const Text('取消'),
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
