import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../catalog/parser.dart';
import '../girigiri/girigiri_models.dart';
import '../girigiri/girigiri_service.dart';
import '../services/download_manager.dart';
import '../services/favorites_manager.dart';
import '../services/global_search_service.dart';
import '../services/tv_cast_service.dart';
import 'send_to_tv_sheet.dart';
import 'share_dialog.dart';
import '../services/playback_history_manager.dart';
import '../services/update_manager.dart';
import 'about_update_dialog.dart';
import 'app_tokens.dart';
import 'channel_switcher.dart';
import 'delete_selection_sheet.dart';
import 'downloads_screen.dart';
import 'duboku_screen.dart';
import 'global_search_widgets.dart';
import 'huarenok_screen.dart';
import 'kazumi_screen.dart';
import 'kkys20_screen.dart';
import 'xifanacg_screen.dart';
import 'kubb_screen.dart';
import 'nunuyy_screen.dart';
import 'player_screen.dart';
import 'xiaobao_screen.dart';
import '../main.dart';

enum _GirigiriBrowseMode { home, category, search }

class GirigiriScreen extends StatefulWidget {
  final GirigiriService? service;
  final String? initialCategorySlug;
  final GirigiriFilterState? initialFilter;
  final String? initialSearchQuery;

  const GirigiriScreen({
    super.key,
    this.service,
    this.initialCategorySlug,
    this.initialFilter,
    this.initialSearchQuery,
  });

  @visibleForTesting
  static void clearRecentSearchesForTesting() =>
      _GirigiriScreenState._recentSearches.clear();

  @override
  State<GirigiriScreen> createState() => _GirigiriScreenState();
}

class _GirigiriScreenState extends State<GirigiriScreen> {
  static final List<String> _recentSearches = [];

  late final GirigiriService _service;
  final DownloadManager _downloadManager = DownloadManager();
  final UpdateManager _updateManager = UpdateManager();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final GlobalSearchController _globalSearch =
      GlobalSearchController(activeSource: GlobalSearchSourceId.girigiri);

  _GirigiriBrowseMode _mode = _GirigiriBrowseMode.home;
  GirigiriCategory _selectedCategory = GirigiriCategories.jpAnime;
  GirigiriFilterState _filterState = const GirigiriFilterState();
  final Map<String, List<GirigiriFilterGroup>> _filterGroupsByCategory = {};

  final Map<String, GirigiriPageResult> _pageCache = {};
  List<GirigiriHomeSection>? _homeCache;

  List<GirigiriHomeSection> _sections = [];
  List<GirigiriVodItem> _items = [];
  int _currentPage = 1;
  int _totalPages = 1;
  bool _isLoading = true;
  String? _errorMessage;
  String _activeSearchQuery = '';
  bool _showSearchBar = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? GirigiriService();
    _globalSearch.addListener(_onGlobalSearchUpdate);
    _downloadManager.init();
    _updateManager.init();

    final initialQuery = widget.initialSearchQuery?.trim() ?? '';
    final initialSlug = widget.initialCategorySlug?.trim() ?? '';
    if (initialQuery.isNotEmpty) {
      _mode = _GirigiriBrowseMode.search;
      _showSearchBar = true;
      _searchController.text = initialQuery;
      _activeSearchQuery = initialQuery;
      _recordRecentSearch(initialQuery);
      _loadSearchPage(1);
      _globalSearch.run(initialQuery);
    } else if (initialSlug.isNotEmpty && initialSlug != 'home') {
      _mode = _GirigiriBrowseMode.category;
      _selectedCategory = GirigiriCategories.all.firstWhere(
        (c) => c.typeSlug == initialSlug,
        orElse: () => GirigiriCategories.jpAnime,
      );
      if (widget.initialFilter != null) {
        _filterState = widget.initialFilter!;
      }
      _loadCategoryPage(1);
    } else {
      _loadHome();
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

  void _recordRecentSearch(String query) {
    final clean = query.trim();
    if (clean.isEmpty) return;
    _recentSearches.remove(clean);
    _recentSearches.insert(0, clean);
    if (_recentSearches.length > 8) {
      _recentSearches.removeRange(8, _recentSearches.length);
    }
  }

  Future<void> _loadHome({bool forceRefresh = false}) async {
    if (!forceRefresh && _homeCache != null) {
      setState(() {
        _mode = _GirigiriBrowseMode.home;
        _sections = _homeCache!;
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _mode = _GirigiriBrowseMode.home;
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final sections = await _service.fetchHome();
      _homeCache = sections;
      if (!mounted) return;
      setState(() {
        _sections = sections;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '載入 GiriGiri愛 精選失敗 ($e)';
      });
    }
  }

  String _categoryCacheKey(int page) =>
      '${_selectedCategory.id}:p$page:c=${_filterState.vodClass}:a=${_filterState.area}:y=${_filterState.year}:v=${_filterState.version}:s=${_filterState.state}:l=${_filterState.lang}:by=${_filterState.sortBy}';

  Future<void> _loadCategoryPage(int page, {bool forceRefresh = false}) async {
    final key = _categoryCacheKey(page);
    if (!forceRefresh && _pageCache.containsKey(key)) {
      final cached = _pageCache[key]!;
      setState(() {
        _mode = _GirigiriBrowseMode.category;
        _items = cached.items;
        _currentPage = cached.currentPage;
        _totalPages = cached.totalPages;
        if (cached.filterGroups.isNotEmpty) {
          _filterGroupsByCategory[_selectedCategory.id] = cached.filterGroups;
        }
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _mode = _GirigiriBrowseMode.category;
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await _service.fetchCategory(
        typeId: _selectedCategory.id,
        page: page,
        filter: _filterState,
      );
      _pageCache[key] = result;
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _currentPage = result.currentPage;
        _totalPages = result.totalPages;
        if (result.filterGroups.isNotEmpty) {
          _filterGroupsByCategory[_selectedCategory.id] = result.filterGroups;
        }
        _isLoading = false;
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '載入${_selectedCategory.label}失敗 ($e)';
      });
    }
  }

  Future<void> _loadSearchPage(int page, {bool forceRefresh = false}) async {
    final q = _activeSearchQuery.trim();
    if (q.isEmpty) return;

    final key = 'search:$q:p$page';
    if (!forceRefresh && _pageCache.containsKey(key)) {
      final cached = _pageCache[key]!;
      setState(() {
        _mode = _GirigiriBrowseMode.search;
        _items = cached.items;
        _currentPage = cached.currentPage;
        _totalPages = cached.totalPages;
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _mode = _GirigiriBrowseMode.search;
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await _service.search(q, page: page);
      _pageCache[key] = result;
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _currentPage = result.currentPage;
        _totalPages = result.totalPages;
        _isLoading = false;
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '搜尋失敗 ($e)';
      });
    }
  }

  Future<void> _refreshCurrent() async {
    if (_mode == _GirigiriBrowseMode.home) {
      await _loadHome(forceRefresh: true);
    } else if (_mode == _GirigiriBrowseMode.search) {
      await _loadSearchPage(_currentPage, forceRefresh: true);
    } else {
      await _loadCategoryPage(_currentPage, forceRefresh: true);
    }
  }

  void _selectCategory(GirigiriCategory cat) {
    if (cat.id == 'home') {
      _loadHome();
      return;
    }
    _globalSearch.cancelAndClear();
    setState(() {
      _selectedCategory = cat;
      _filterState = const GirigiriFilterState();
    });
    _loadCategoryPage(1);
  }

  void _submitSearch(String raw) {
    final q = raw.trim();
    if (q.isEmpty) return;
    _recordRecentSearch(q);
    FocusScope.of(context).unfocus();
    setState(() {
      _activeSearchQuery = q;
    });
    _loadSearchPage(1);
    _globalSearch.run(q);
  }

  void _clearSearch() {
    _searchController.clear();
    _globalSearch.cancelAndClear();
    setState(() {
      _activeSearchQuery = '';
      _showSearchBar = false;
    });
    _loadHome();
  }

  Future<void> _showFilterSheet() async {
    final groups = _filterGroupsByCategory[_selectedCategory.id] ??
        GirigiriService.buildFilterGroups();
    GirigiriFilterState draft = _filterState;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surfaceOverlay,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            AppColors.watch(ctx);
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.82,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.sm),
                      child: Row(
                        children: [
                          Icon(Icons.tune_rounded, color: AppColors.accentForeground, size: 20),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text('${_selectedCategory.label} 篩選條件', style: AppType.title3Semibold),
                          ),
                          TextButton(
                            onPressed: () {
                              setSheetState(() => draft = draft.clearFacets());
                            },
                            child: const Text('重置'),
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
                            final selectedVal = draft.valueForKey(g.key);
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
                                        onSelected: (_) => setSheetState(
                                          () => draft = draft.copyWithKey(g.key, opt.value),
                                        ),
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
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.md),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.onAccent,
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            setState(() => _filterState = draft);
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

  Future<void> _showPageJumpDialog() async {
    final target = await showDialog<int>(
      context: context,
      builder: (_) => _GirigiriPageJumpDialog(
        currentPage: _currentPage,
        totalPages: _totalPages,
      ),
    );
    if (target == null || target == _currentPage) return;
    if (_mode == _GirigiriBrowseMode.category) {
      _loadCategoryPage(target);
    } else if (_mode == _GirigiriBrowseMode.search) {
      _loadSearchPage(target);
    }
  }

  void _showChannelPicker() {
    showUnifiedChannelPicker(
      context: context,
      activeId: 'girigiri',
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
      onSelectGirigiri: () {},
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
    final isDrillDown = (widget.initialCategorySlug?.trim().isNotEmpty ?? false) ||
        widget.initialFilter != null ||
        (widget.initialSearchQuery?.trim().isNotEmpty ?? false);

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth;
        final isCompact = screenWidth < 370;
        final isMedium = screenWidth < 430;
        final btnSize = isCompact ? 32.0 : (isMedium ? 34.0 : (screenWidth < 480 ? 35.0 : 40.0));

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? AppSpacing.sm : (isMedium ? AppSpacing.md : AppSpacing.lg),
            vertical: AppSpacing.md - 2,
          ),
          decoration: BoxDecoration(
            color: AppColors.surfaceSecondary,
            border: Border(bottom: BorderSide(color: AppColors.borderSeparator)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              BrandChannelNavbarLeft(
                emoji: '🌸',
                label: 'GiriGiri愛',
                onSwitcherTap: _showChannelPicker,
                isCompact: isCompact,
                isMedium: isMedium,
                onBack: isDrillDown ? () => Navigator.of(context).pop() : null,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TvFocusableIconButton(
                    key: const Key('girigiri_search_nav_btn'),
                    size: btnSize,
                    tooltip: '搜尋 GiriGiri愛',
                    icon: Icon(
                      _showSearchBar ? Icons.search_off_rounded : Icons.search_rounded,
                      size: 20,
                      color: _showSearchBar ? AppColors.accentForeground : AppColors.textSecondary,
                    ),
                    onPressed: () {
                      setState(() {
                        _showSearchBar = !_showSearchBar;
                        if (!_showSearchBar && _activeSearchQuery.isNotEmpty) {
                          _clearSearch();
                        }
                      });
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
                            key: const Key('girigiri_downloads_nav_btn'),
                            size: btnSize,
                            tooltip: '下載管理 / 我的收藏 / 觀看紀錄',
                            icon: Icon(
                              Icons.folder_outlined,
                              size: 20,
                              color: (activeCount > 0 || downloadedCount > 0)
                                  ? AppColors.accentForeground
                                  : AppColors.textSecondary,
                            ),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => DownloadsScreen(
                                  girigiriOnly: true,
                                  girigiriService: _service,
                                ),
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
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: AppType.tabular,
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
                  TvFocusableIconButton(
                    size: btnSize,
                    tooltip: '重新整理',
                    icon: Icon(Icons.refresh_rounded, size: 20, color: AppColors.textSecondary),
                    onPressed: _refreshCurrent,
                  ),
                  const SizedBox(width: 4),
                  ListenableBuilder(
                    listenable: _updateManager,
                    builder: (context, _) {
                      return TvFocusableIconButton(
                        size: btnSize,
                        tooltip: '設定與更新',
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

  Widget _buildSearchBar() {
    if (!_showSearchBar) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceSecondary,
        border: Border(bottom: BorderSide(color: AppColors.borderSeparator)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('girigiri_search_input'),
                  controller: _searchController,
                  style: AppType.body2Medium,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _submitSearch,
                  decoration: InputDecoration(
                    hintText: '搜尋 GiriGiri愛 番劇名稱...',
                    hintStyle: AppType.body2Medium.copyWith(color: AppColors.textTertiary),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    filled: true,
                    fillColor: AppColors.surfacePrimary,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      borderSide: BorderSide(color: AppColors.borderSubtle),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      borderSide: BorderSide(color: AppColors.borderSubtle),
                    ),
                    suffixIcon: _searchController.text.isNotEmpty || _activeSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.close_rounded, size: 18, color: AppColors.textSecondary),
                            onPressed: _clearSearch,
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                  minimumSize: const Size(64, 40),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                ),
                onPressed: () => _submitSearch(_searchController.text),
                child: const Text('搜尋'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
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
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _recentSearches.map((q) {
                return ActionChip(
                  label: Text(q, style: AppType.caption1Medium),
                  backgroundColor: AppColors.surfacePrimary,
                  side: BorderSide(color: AppColors.borderSubtle),
                  onPressed: () {
                    _searchController.text = q;
                    _submitSearch(q);
                  },
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNavStrip() {
    IconData iconFor(String id) => switch (id) {
          'home' => Icons.home_rounded,
          '2' => Icons.animation_rounded,
          '3' => Icons.movie_filter_outlined,
          '21' => Icons.movie_outlined,
          '20' => Icons.live_tv_rounded,
          '24' => Icons.headphones_outlined,
          '26' => Icons.music_note_outlined,
          _ => Icons.video_library_outlined,
        };

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Row(
          children: GirigiriCategories.all.map((cat) {
            final isSelected = _mode == _GirigiriBrowseMode.home
                ? cat.id == 'home'
                : (_mode == _GirigiriBrowseMode.category && _selectedCategory.id == cat.id);
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TvFocusableButton(
                focusScale: 1.04,
                borderRadius: BorderRadius.circular(AppRadius.badge),
                onPressed: () => _selectCategory(cat),
                child: ExcludeFocus(
                  child: FilterChip(
                    avatar: Icon(
                      iconFor(cat.id),
                      size: 15,
                      color: isSelected ? AppColors.onAccent : AppColors.textSecondary,
                    ),
                    label: Text(
                      cat.label,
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
                    onSelected: (_) => _selectCategory(cat),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildSortAndFilterBar() {
    if (_mode != _GirigiriBrowseMode.category) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: GirigiriFilterState.sortOptions.map((opt) {
                  final isSel = _filterState.sortBy == opt.value;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(opt.label),
                      selected: isSel,
                      selectedColor: AppColors.accent,
                      backgroundColor: AppColors.surfaceSecondary,
                      labelStyle: (isSel ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                        color: isSel ? AppColors.onAccent : AppColors.textSecondary,
                      ),
                      side: BorderSide(color: isSel ? AppColors.accent : AppColors.borderSubtle),
                      onSelected: (_) {
                        if (_filterState.sortBy == opt.value) return;
                        setState(() => _filterState = _filterState.copyWith(sortBy: opt.value));
                        _loadCategoryPage(1);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: _filterState.hasActiveFilters ? AppColors.accentForeground : AppColors.textSecondary,
              side: BorderSide(
                color: _filterState.hasActiveFilters ? AppColors.accent : AppColors.borderDefault,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.badge)),
            ),
            icon: const Icon(Icons.tune_rounded, size: 16),
            label: Text(
              _filterState.hasActiveFilters
                  ? '篩選 (${_filterState.activeFilterCount})'
                  : '篩選',
              style: AppType.caption1Semibold,
            ),
            onPressed: _showFilterSheet,
          ),
        ],
      ),
    );
  }

  void _openDetail(GirigiriVodItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GirigiriDetailScreen(item: item, service: _service),
      ),
    );
  }

  Widget _buildHomeSection(GirigiriHomeSection section) {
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
                TextButton.icon(
                  onPressed: () {
                    final cat = GirigiriCategories.all.firstWhere(
                      (c) => c.id == section.typeId,
                      orElse: () => GirigiriCategories.jpAnime,
                    );
                    _selectCategory(cat);
                  },
                  icon: Text('查看更多', style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground)),
                  label: Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.accentForeground),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 215,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            itemCount: section.items.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
            itemBuilder: (_, idx) {
              final item = section.items[idx];
              return SizedBox(
                width: 122,
                child: _GirigiriPosterCard(
                  item: item,
                  onTap: () => _openDetail(item),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPaginationBar() {
    if (_mode == _GirigiriBrowseMode.home || _totalPages <= 1 && _currentPage <= 1) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: _currentPage > 1
                ? () {
                    if (_mode == _GirigiriBrowseMode.category) {
                      _loadCategoryPage(_currentPage - 1);
                    } else {
                      _loadSearchPage(_currentPage - 1);
                    }
                  }
                : null,
            icon: const Icon(Icons.chevron_left_rounded, size: 18),
            label: const Text('上一頁'),
          ),
          const SizedBox(width: AppSpacing.md),
          InkWell(
            onTap: _showPageJumpDialog,
            borderRadius: BorderRadius.circular(AppRadius.badge),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.badge),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Text(
                '$_currentPage / $_totalPages',
                style: AppType.caption1Semibold.copyWith(fontFeatures: AppType.tabular),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: _currentPage < _totalPages
                ? () {
                    if (_mode == _GirigiriBrowseMode.category) {
                      _loadCategoryPage(_currentPage + 1);
                    } else {
                      _loadSearchPage(_currentPage + 1);
                    }
                  }
                : null,
            icon: const Icon(Icons.chevron_right_rounded, size: 18),
            label: const Text('下一頁'),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      if (_mode == _GirigiriBrowseMode.search &&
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
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 42, color: AppColors.textTertiary),
              const SizedBox(height: AppSpacing.md),
              Text(_errorMessage!, textAlign: TextAlign.center, style: AppType.body2Medium),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                ),
                onPressed: _refreshCurrent,
                child: const Text('重試'),
              ),
            ],
          ),
        ),
      );
    }

    if (_mode == _GirigiriBrowseMode.home) {
      if (_sections.isEmpty) {
        return const Center(child: Text('暫無精選內容'));
      }
      return RefreshIndicator(
        onRefresh: _refreshCurrent,
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          itemCount: _sections.length,
          itemBuilder: (_, idx) => _buildHomeSection(_sections[idx]),
        ),
      );
    }

    if (_items.isEmpty) {
      if (_mode == _GirigiriBrowseMode.search &&
          _globalSearch.enabled &&
          _globalSearch.activeQuery.isNotEmpty) {
        return GlobalSearchFallbackScrollView(
          controller: _globalSearch,
          emptyOrErrorMessage: '找不到符合的番劇',
          scrollController: _scrollController,
        );
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.movie_filter_outlined, size: 42, color: AppColors.textTertiary),
            const SizedBox(height: AppSpacing.sm),
            Text(
              _mode == _GirigiriBrowseMode.search ? '找不到符合的番劇' : '此篩選條件下暫無番劇',
              style: AppType.body2Medium.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refreshCurrent,
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          if (_mode == _GirigiriBrowseMode.search)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
                child: Text(
                  '「$_activeSearchQuery」搜尋結果',
                  style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 155,
                childAspectRatio: 0.56,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = _items[index];
                  return _GirigiriPosterCard(
                    item: item,
                    onTap: () => _openDetail(item),
                  );
                },
                childCount: _items.length,
              ),
            ),
          ),
          SliverToBoxAdapter(child: _buildPaginationBar()),
          if (_mode == _GirigiriBrowseMode.search &&
              _globalSearch.enabled &&
              _globalSearch.activeQuery.isNotEmpty)
            SliverToBoxAdapter(
              child: GlobalSearchResultsSection(
                query: _globalSearch.activeQuery,
                groups: _globalSearch.groups,
                onDisableGlobalSearch: () => _globalSearch.toggleEnabled(false),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return Scaffold(
      backgroundColor: AppColors.surfacePrimary,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            _buildSearchBar(),
            if (_mode != _GirigiriBrowseMode.search) _buildNavStrip(),
            _buildSortAndFilterBar(),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }
}

class _GirigiriPosterCard extends StatelessWidget {
  final GirigiriVodItem item;
  final VoidCallback onTap;

  const _GirigiriPosterCard({required this.item, required this.onTap});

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
                          'Referer': 'https://ani.girigirilove.com/',
                          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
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
    return Container(
      color: AppColors.surfaceSecondary,
      alignment: Alignment.center,
      child: Icon(Icons.movie_outlined, color: AppColors.textTertiary, size: 28),
    );
  }
}

class GirigiriDetailScreen extends StatefulWidget {
  final GirigiriVodItem item;
  final GirigiriService? service;

  const GirigiriDetailScreen({
    super.key,
    required this.item,
    this.service,
  });

  @override
  State<GirigiriDetailScreen> createState() => _GirigiriDetailScreenState();
}

class _GirigiriDetailScreenState extends State<GirigiriDetailScreen> {
  late final GirigiriService _service;
  final DownloadManager _downloadManager = DownloadManager();
  final FavoritesManager _favoritesManager = FavoritesManager();
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();

  GirigiriVodDetail? _detail;
  bool _isLoading = true;
  String? _errorMessage;
  int _selectedGroupIndex = 0;
  bool _reverseEpisodeOrder = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? GirigiriService();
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
      final detail = await _service.fetchDetail(widget.item.id);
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

  String get _episodeId => 'giri_${_detail?.id ?? widget.item.id}';

  CatalogEpisode _buildCatalogEpisode() {
    final detail = _detail!;
    final group = detail.sourceGroups.isNotEmpty
        ? detail.sourceGroups[_selectedGroupIndex.clamp(0, detail.sourceGroups.length - 1)]
        : const GirigiriSourceGroup(name: '默認線路', episodes: []);
    final parts = group.episodes
        .map(
          (ep) => CatalogPart(
            label: ep.label,
            url: ep.playPath,
            streamUrl: ep.playPath.startsWith('http') ? ep.playPath : '',
            title: '${detail.title} - ${ep.label}',
            duration: '',
          ),
        )
        .toList();

    return CatalogEpisode(
      id: _episodeId,
      title: detail.title,
      date: detail.year,
      url: GirigiriService.detailUrl(detail.id),
      showId: 'girigiri',
      showName: 'GiriGiri愛',
      overview: detail.blurb,
      backdrop: detail.posterUrl,
      poster: detail.posterUrl,
      duration: '',
      category: detail.category,
      tags: [
        if (detail.category.isNotEmpty) detail.category,
        if (detail.region.isNotEmpty) detail.region,
        if (detail.year.isNotEmpty) detail.year,
      ],
      parts: parts,
    );
  }

  (int, PlaybackRecord?) _findResumeTarget(GirigiriSourceGroup group) {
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
    final relById = <String, GirigiriVodItem>{
      for (final rel in detail.relatedItems) 'giri_${rel.id}': rel,
    };
    final recs = detail.relatedItems
        .map(
          (rel) => CatalogEpisode(
            id: 'giri_${rel.id}',
            title: rel.title,
            date: rel.status,
            url: rel.detailUrl,
            showId: 'girigiri',
            showName: 'GiriGiri愛',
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
                  builder: (_) => GirigiriDetailScreen(item: target, service: _service),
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

  Future<void> _handleEpisodeLongPress(
    int idx,
    CatalogEpisode catalogEp,
    GirigiriEpisodeLink ep,
  ) async {
    final isDown = _downloadManager.isDownloaded(
      catalogEp.id,
      ep.label,
      showId: 'girigiri',
      title: catalogEp.title,
    );
    final isDl = _downloadManager.isDownloading(
      catalogEp.id,
      ep.label,
      showId: 'girigiri',
      title: catalogEp.title,
    );
    final isQueued = _downloadManager.isQueued(
      catalogEp.id,
      ep.label,
      showId: 'girigiri',
      title: catalogEp.title,
    );

    if (isDl || isQueued) {
      final item = _downloadManager.getItem(
        catalogEp.id,
        ep.label,
        showId: 'girigiri',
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
                      title: Text('暫停下載 ${ep.label}', style: AppType.bodyMedium),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await _downloadManager.pauseDownload(item);
                      },
                    ),
                  ListTile(
                    leading: Icon(Icons.delete_outline_rounded, color: AppColors.warning),
                    title: Text('停止並刪除 ${ep.label}', style: AppType.bodyMedium.copyWith(color: AppColors.warning)),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await _downloadManager.deleteDownload(
                        catalogEp.id,
                        ep.label,
                        showId: 'girigiri',
                        title: catalogEp.title,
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
              child: ListTile(
                leading: Icon(Icons.delete_outline_rounded, color: AppColors.warning),
                title: Text('刪除本機檔案 ${ep.label}', style: AppType.bodyMedium.copyWith(color: AppColors.warning)),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _downloadManager.deleteDownload(
                    catalogEp.id,
                    ep.label,
                    showId: 'girigiri',
                    title: catalogEp.title,
                  );
                },
              ),
            ),
          );
        },
      );
      return;
    }

    if (idx < catalogEp.parts.length) {
      _downloadManager.startBatchPartsDownload(catalogEp, [catalogEp.parts[idx]]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已加入下載：${ep.label}'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: '下載庫',
            textColor: AppColors.accentForeground,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DownloadsScreen(
                  girigiriOnly: true,
                  girigiriService: _service,
                ),
              ),
            ),
          ),
        ),
      );
    }
  }

  void _openBatchDownloadSheet() {
    final detail = _detail;
    if (detail == null || detail.sourceGroups.isEmpty) return;
    final catalogEpisode = _buildCatalogEpisode();
    final parts = catalogEpisode.parts;
    if (parts.isEmpty) return;

    final rootMessenger = ScaffoldMessenger.of(context);
    final selected = <int>{};

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surfaceOverlay,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            AppColors.watch(ctx);
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.78,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.sm),
                      child: Row(
                        children: [
                          Icon(Icons.download_rounded, color: AppColors.accentForeground, size: 20),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text('選擇下載集數 (${selected.length}/${parts.length})', style: AppType.title3Semibold),
                          ),
                          TextButton(
                            onPressed: () {
                              setSheetState(() {
                                if (selected.length == parts.length) {
                                  selected.clear();
                                } else {
                                  for (var i = 0; i < parts.length; i++) {
                                    selected.add(i);
                                  }
                                }
                              });
                            },
                            child: Text(selected.length == parts.length ? '全不選' : '全選'),
                          ),
                        ],
                      ),
                    ),
                    Divider(color: AppColors.borderSeparator, height: 1),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: parts.length,
                        itemBuilder: (_, idx) {
                          final part = parts[idx];
                          final done = _downloadManager.isDownloaded(catalogEpisode.id, part.label, showId: 'girigiri', title: catalogEpisode.title);
                          final active = _downloadManager.isDownloading(catalogEpisode.id, part.label, showId: 'girigiri', title: catalogEpisode.title);
                          final queued = _downloadManager.isQueued(catalogEpisode.id, part.label, showId: 'girigiri', title: catalogEpisode.title);
                          final isChecked = selected.contains(idx);
                          return CheckboxListTile(
                            value: isChecked,
                            title: Text(part.label, style: AppType.body2Medium),
                            subtitle: done
                                ? Text('已下載至本機', style: AppType.caption1Medium.copyWith(color: AppColors.success))
                                : (active || queued
                                    ? Text(active ? '下載中...' : '排隊中...', style: AppType.caption1Medium.copyWith(color: AppColors.accentForeground))
                                    : null),
                            onChanged: (done || active || queued)
                                ? null
                                : (val) {
                                    setSheetState(() {
                                      if (val == true) {
                                        selected.add(idx);
                                      } else {
                                        selected.remove(idx);
                                      }
                                    });
                                  },
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.md),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.onAccent,
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
                          ),
                          onPressed: selected.isEmpty
                              ? null
                              : () {
                                  final sorted = selected.toList()..sort();
                                  final targetParts = sorted.map((i) => parts[i]).toList();
                                  Navigator.of(ctx).pop();
                                  _downloadManager.startBatchPartsDownload(catalogEpisode, targetParts);
                                  rootMessenger.removeCurrentSnackBar();
                                  rootMessenger.showSnackBar(
                                    SnackBar(content: Text('已加入 ${targetParts.length} 集下載任務')),
                                  );
                                },
                          child: Text('開始下載 (${selected.length})'),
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

  Widget _buildDetailBody(GirigiriVodDetail detail) {
    final isFav = _favoritesManager.isFavorite(_episodeId);
    final groups = detail.sourceGroups;
    final activeGroup = groups.isNotEmpty
        ? groups[_selectedGroupIndex.clamp(0, groups.length - 1)]
        : const GirigiriSourceGroup(name: '默認線路', episodes: []);
    final (resumeIdx, resumeRec) = _findResumeTarget(activeGroup);
    final catalogEpisode = _buildCatalogEpisode();

    final displayIndices = List<int>.generate(activeGroup.episodes.length, (i) => i);
    if (_reverseEpisodeOrder) {
      displayIndices.replaceRange(0, displayIndices.length, displayIndices.reversed.toList());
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
                  width: 112,
                  height: 158,
                  child: detail.posterUrl.isNotEmpty
                      ? Image.network(
                          detail.posterUrl,
                          fit: BoxFit.cover,
                          headers: const {
                            'Referer': 'https://ani.girigirilove.com/',
                            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
                          },
                          errorBuilder: (_, _, _) => Container(
                            color: AppColors.surfaceSecondary,
                            alignment: Alignment.center,
                            child: Icon(Icons.movie_outlined, color: AppColors.textTertiary),
                          ),
                        )
                      : Container(
                          color: AppColors.surfaceSecondary,
                          alignment: Alignment.center,
                          child: Icon(Icons.movie_outlined, color: AppColors.textTertiary),
                        ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(detail.title, style: AppType.title2Medium),
                        ),
                        IconButton(
                          icon: Icon(
                            isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            color: isFav ? const Color(0xFFE53935) : AppColors.textSecondary,
                          ),
                          onPressed: _toggleFavorite,
                        ),
                        IconButton(
                          key: const Key('girigiri_share_btn'),
                          icon: Icon(Icons.share_rounded, color: AppColors.textSecondary),
                          tooltip: '分享連結',
                          onPressed: () => showSharePayloadDialog(
                            context,
                            TvCastPayload(
                              source: GlobalSearchSourceId.girigiri,
                              id: widget.item.id,
                              title: detail.title,
                              detailUrl: widget.item.detailUrl,
                              posterUrl: widget.item.posterUrl,
                              groupIndex: _selectedGroupIndex,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('girigiri_send_to_tv_btn'),
                          icon: Icon(Icons.cast_rounded, color: AppColors.textSecondary),
                          tooltip: '傳送到電視',
                          onPressed: () => castOrShowSendToTvSheet(
                            context,
                            TvCastPayload(
                              source: GlobalSearchSourceId.girigiri,
                              id: widget.item.id,
                              title: detail.title,
                              detailUrl: widget.item.detailUrl,
                              posterUrl: widget.item.posterUrl,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (detail.score.isNotEmpty) _metaChip('★ ${detail.score}', accent: true),
                        if (detail.year.isNotEmpty) _metaChip(detail.year),
                        if (detail.region.isNotEmpty) _metaChip(detail.region),
                        if (detail.category.isNotEmpty) _metaChip(detail.category),
                        if (detail.status.isNotEmpty) _metaChip(detail.status),
                      ],
                    ),
                    if (detail.director.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        '導演：${detail.director}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption1Medium.copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                    if (detail.actors.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        '聲優：${detail.actors}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption1Medium.copyWith(color: AppColors.textSecondary),
                      ),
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
                        ? '續播 ${activeGroup.episodes[resumeIdx].label}'
                        : (activeGroup.episodes.isNotEmpty ? '立即播放 ${activeGroup.episodes.first.label}' : '立即播放'),
                    style: AppType.bodyMedium.copyWith(color: AppColors.onAccent),
                  ),
                  onPressed: activeGroup.episodes.isEmpty ? null : () => _playEpisode(resumeIdx),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              OutlinedButton.icon(
                key: const Key('girigiri_batch_download_btn'),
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
                  key: const Key('girigiri_delete_downloads_btn'),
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
          if (detail.blurb.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('劇情簡介', style: AppType.headlineMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              detail.blurb,
              style: AppType.body2Medium.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w400,
                height: 1.5,
              ),
            ),
          ],
          if (groups.length > 1) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('播放線路', style: AppType.headlineMedium),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(groups.length, (idx) {
                final g = groups[idx];
                final isSel = idx == _selectedGroupIndex;
                return ChoiceChip(
                  label: Text('${g.name} (${g.episodes.length})'),
                  selected: isSel,
                  selectedColor: AppColors.accent,
                  backgroundColor: AppColors.surfaceSecondary,
                  labelStyle: (isSel ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                    color: isSel ? AppColors.onAccent : AppColors.textSecondary,
                  ),
                  side: BorderSide(color: isSel ? AppColors.accent : AppColors.borderSubtle),
                  onSelected: (_) => setState(() => _selectedGroupIndex = idx),
                );
              }),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: Text(
                  '選集 (${activeGroup.episodes.length})',
                  style: AppType.headlineMedium,
                ),
              ),
              if (activeGroup.episodes.length > 1)
                TextButton.icon(
                  onPressed: () => setState(() => _reverseEpisodeOrder = !_reverseEpisodeOrder),
                  icon: Icon(Icons.swap_vert_rounded, size: 16, color: AppColors.textSecondary),
                  label: Text(
                    _reverseEpisodeOrder ? '倒序' : '正序',
                    style: AppType.caption1Semibold.copyWith(color: AppColors.textSecondary),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (activeGroup.episodes.isEmpty)
            Text('暫無可播放集數', style: AppType.body2Medium.copyWith(color: AppColors.textTertiary))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: displayIndices.map((epIdx) {
                final ep = activeGroup.episodes[epIdx];
                final isResume = resumeRec != null && epIdx == resumeIdx;
                final isDownloaded = _downloadManager.isDownloaded(
                  _episodeId,
                  ep.label,
                  showId: 'girigiri',
                  title: detail.title,
                );
                final isDownloading = _downloadManager.isDownloading(
                  _episodeId,
                  ep.label,
                  showId: 'girigiri',
                  title: detail.title,
                );
                final isQueued = _downloadManager.isQueued(
                  _episodeId,
                  ep.label,
                  showId: 'girigiri',
                  title: detail.title,
                );

                return TvFocusableButton(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  onPressed: () => _playEpisode(epIdx),
                  onLongPress: () => _handleEpisodeLongPress(epIdx, catalogEpisode, ep),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: isResume ? AppColors.accent.withValues(alpha: 0.16) : AppColors.surfaceSecondary,
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      border: Border.all(
                        color: isResume
                            ? AppColors.accent
                            : (isDownloaded ? AppColors.success : AppColors.borderSubtle),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ep.label,
                          style: AppType.caption1Semibold.copyWith(
                            color: isResume ? AppColors.accentForeground : AppColors.textPrimary,
                          ),
                        ),
                        if (isDownloaded) ...[
                          const SizedBox(width: 5),
                          Icon(Icons.download_done_rounded, size: 14, color: AppColors.success),
                        ] else if (isDownloading || isQueued) ...[
                          const SizedBox(width: 5),
                          Icon(Icons.downloading_rounded, size: 14, color: AppColors.accentForeground),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          if (detail.relatedItems.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xl),
            Text('相關推薦', style: AppType.headlineMedium),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              height: 205,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: detail.relatedItems.length,
                separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
                itemBuilder: (_, idx) {
                  final rel = detail.relatedItems[idx];
                  return SizedBox(
                    width: 118,
                    child: _GirigiriPosterCard(
                      item: rel,
                      onTap: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute(
                          builder: (_) => GirigiriDetailScreen(item: rel, service: _service),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metaChip(String label, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent ? AppColors.accent.withValues(alpha: 0.16) : AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(AppRadius.badge),
        border: Border.all(color: accent ? AppColors.accent : AppColors.borderSubtle),
      ),
      child: Text(
        label,
        style: AppType.caption1Semibold.copyWith(
          color: accent ? AppColors.accentForeground : AppColors.textSecondary,
          fontSize: 11,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return Scaffold(
      backgroundColor: AppColors.surfacePrimary,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceSecondary,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text(_detail?.title ?? widget.item.title, style: AppType.headlineMedium),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadDetail,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : (_errorMessage != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_errorMessage!, style: AppType.body2Medium),
                      const SizedBox(height: AppSpacing.md),
                      ElevatedButton(onPressed: _loadDetail, child: const Text('重試')),
                    ],
                  ),
                )
              : (_detail == null ? const SizedBox.shrink() : _buildDetailBody(_detail!))),
    );
  }
}

class _GirigiriPageJumpDialog extends StatefulWidget {
  final int currentPage;
  final int totalPages;

  const _GirigiriPageJumpDialog({required this.currentPage, required this.totalPages});

  @override
  State<_GirigiriPageJumpDialog> createState() => _GirigiriPageJumpDialogState();
}

class _GirigiriPageJumpDialogState extends State<_GirigiriPageJumpDialog> {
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

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('跳轉頁碼'),
      content: TextField(
        controller: _controller,
        keyboardType: TextInputType.number,
        autofocus: true,
        decoration: InputDecoration(
          hintText: '輸入 1 - ${widget.totalPages}',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () {
            final parsed = int.tryParse(_controller.text.trim());
            if (parsed != null) {
              Navigator.of(context).pop(parsed.clamp(1, widget.totalPages));
            }
          },
          child: const Text('前往'),
        ),
      ],
    );
  }
}
