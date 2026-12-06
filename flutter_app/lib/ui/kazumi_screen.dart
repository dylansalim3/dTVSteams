import 'package:flutter/material.dart';
import '../catalog/parser.dart';
import '../kazumi/kazumi_models.dart';
import '../kazumi/kazumi_service.dart';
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
import 'girigiri_screen.dart';
import 'global_search_widgets.dart';
import 'huarenok_screen.dart';
import 'kkys20_screen.dart';
import 'kubb_screen.dart';
import 'nunuyy_screen.dart';
import 'player_screen.dart';
import 'xiaobao_screen.dart';
import 'xifanacg_screen.dart';
import '../main.dart';

enum _KazumiBrowseMode { home, category, search }

class KazumiScreen extends StatefulWidget {
  final KazumiService? service;
  final String? initialCategorySlug;
  final KazumiFilterState? initialFilter;
  final String? initialSearchQuery;

  const KazumiScreen({
    super.key,
    this.service,
    this.initialCategorySlug,
    this.initialFilter,
    this.initialSearchQuery,
  });

  @override
  State<KazumiScreen> createState() => _KazumiScreenState();
}

class _KazumiScreenState extends State<KazumiScreen> {
  static final List<String> _recentSearches = [];

  late final KazumiService _service;
  final DownloadManager _downloadManager = DownloadManager();
  final UpdateManager _updateManager = UpdateManager();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final GlobalSearchController _globalSearch =
      GlobalSearchController(activeSource: GlobalSearchSourceId.kazumi);

  _KazumiBrowseMode _mode = _KazumiBrowseMode.home;
  KazumiCategory _selectedCategory = KazumiCategories.tv;
  KazumiFilterState _filterState = const KazumiFilterState();
  final Map<String, List<KazumiFilterGroup>> _filterGroupsByCategory = {};

  final Map<String, KazumiPageResult> _pageCache = {};
  List<KazumiHomeSection>? _homeCache;

  List<KazumiHomeSection> _sections = [];
  List<KazumiVodItem> _items = [];
  int _currentPage = 1;
  int _totalPages = 1;
  bool _isLoading = true;
  String? _errorMessage;
  String _activeSearchQuery = '';
  bool _showSearchBar = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? KazumiService();
    _globalSearch.addListener(_onGlobalSearchUpdate);
    _downloadManager.init();
    _updateManager.init();

    final initialQuery = widget.initialSearchQuery?.trim() ?? '';
    final initialSlug = widget.initialCategorySlug?.trim() ?? '';
    if (initialQuery.isNotEmpty) {
      _mode = _KazumiBrowseMode.search;
      _showSearchBar = true;
      _searchController.text = initialQuery;
      _activeSearchQuery = initialQuery;
      _recordRecentSearch(initialQuery);
      _loadSearchPage(1);
      _globalSearch.run(initialQuery);
    } else if (initialSlug.isNotEmpty && initialSlug != 'home') {
      _mode = _KazumiBrowseMode.category;
      _selectedCategory = KazumiCategories.all.firstWhere(
        (c) => c.typeSlug == initialSlug,
        orElse: () => KazumiCategories.tv,
      );
      if (widget.initialFilter != null) {
        _filterState = widget.initialFilter!;
      }
      _loadCategoryPage(1);
    } else {
      _mode = _KazumiBrowseMode.home;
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

  void _recordRecentSearch(String q) {
    final trimmed = q.trim();
    if (trimmed.isEmpty) return;
    _recentSearches.remove(trimmed);
    _recentSearches.insert(0, trimmed);
    if (_recentSearches.length > 10) _recentSearches.removeLast();
  }

  Future<void> _loadHome({bool forceRefresh = false}) async {
    if (!forceRefresh && _homeCache != null && _homeCache!.isNotEmpty) {
      setState(() {
        _mode = _KazumiBrowseMode.home;
        _sections = _homeCache!;
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }
    setState(() {
      _mode = _KazumiBrowseMode.home;
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final secs = await _service.fetchHome();
      if (!mounted) return;
      _homeCache = secs;
      setState(() {
        _sections = secs;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = '載入 Kazumi 首頁失敗 ($e)';
      });
    }
  }

  String _catCacheKey(KazumiCategory cat, int page) =>
      '${cat.id}:${_filterState.sortBy}:${_filterState.tag}:${_filterState.year}:$page';

  Future<void> _loadCategoryPage(int page, {bool forceRefresh = false}) async {
    final key = _catCacheKey(_selectedCategory, page);
    if (!forceRefresh && _pageCache.containsKey(key)) {
      final cached = _pageCache[key]!;
      setState(() {
        _mode = _KazumiBrowseMode.category;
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
      _mode = _KazumiBrowseMode.category;
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await _service.fetchCategory(
        typeId: _selectedCategory.id,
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
        _errorMessage = '載入分類失敗 ($e)';
      });
    }
  }

  Future<void> _loadSearchPage(int page, {bool forceRefresh = false}) async {
    final q = _activeSearchQuery.trim();
    if (q.isEmpty) return;
    setState(() {
      _mode = _KazumiBrowseMode.search;
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await _service.search(q, page: page);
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

  void _selectCategory(KazumiCategory cat) {
    _globalSearch.cancelAndClear();
    if (cat.id == 'home') {
      setState(() {
        _activeSearchQuery = '';
        _filterState = const KazumiFilterState();
      });
      _loadHome();
      return;
    }
    setState(() {
      _selectedCategory = cat;
      _activeSearchQuery = '';
      _filterState = const KazumiFilterState();
    });
    _loadCategoryPage(1);
  }

  void _submitSearch(String raw) {
    final q = raw.trim();
    if (q.isEmpty) {
      _clearSearch();
      return;
    }
    _recordRecentSearch(q);
    FocusScope.of(context).unfocus();
    setState(() => _activeSearchQuery = q);
    _loadSearchPage(1);
    _globalSearch.run(q);
  }

  void _clearSearch() {
    _searchController.clear();
    _globalSearch.cancelAndClear();
    setState(() => _activeSearchQuery = '');
    if (_selectedCategory.id == 'home') {
      _loadHome();
    } else {
      _loadCategoryPage(1);
    }
  }

  Future<void> _refreshCurrent() async {
    if (_mode == _KazumiBrowseMode.home) {
      await _loadHome(forceRefresh: true);
    } else if (_mode == _KazumiBrowseMode.search) {
      await _loadSearchPage(_currentPage, forceRefresh: true);
    } else {
      await _loadCategoryPage(_currentPage, forceRefresh: true);
    }
  }

  Future<void> _showFilterSheet() async {
    final groups = _filterGroupsByCategory[_selectedCategory.id] ?? KazumiService.buildFilterGroups();
    KazumiFilterState draft = _filterState;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surfaceOverlay,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          AppColors.watch(ctx);
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.sm),
                    child: Row(
                      children: [
                        Icon(Icons.tune_rounded, color: AppColors.accentForeground, size: 20),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: Text('${_selectedCategory.label} 篩選條件', style: AppType.title3Semibold)),
                        TextButton(
                          onPressed: () => setSheetState(() => draft = draft.clearFacets()),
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
                        child: const Text('套用篩選'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showChannelPicker() {
    showUnifiedChannelPicker(
      context: context,
      activeId: 'kazumi',
      onSelectShow: (ch) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => HomeScreen(initialChannelId: ch.id)),
          (_) => false,
        );
      },
      onSelectDuboku: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const DubokuScreen())),
      onSelectKubb: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const KubbScreen())),
      onSelectXiaobao: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const XiaobaoScreen())),
      onSelectNunuyy: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const NunuyyScreen())),
      onSelectHuarenok: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HuarenokScreen())),
      onSelectKkys20: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const Kkys20Screen())),
      onSelectGirigiri: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const GirigiriScreen())),
      onSelectKazumi: () {},
      onSelectXifanacg: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const XifanacgScreen())),
    );
  }

  Widget _buildTopBar() {
    final isDrillDown = (widget.initialCategorySlug?.trim().isNotEmpty ?? false) ||
        widget.initialFilter != null ||
        (widget.initialSearchQuery?.trim().isNotEmpty ?? false);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final isCompact = w < 370;
        final isMedium = w < 430;
        final btnSize = isCompact ? 32.0 : (isMedium ? 34.0 : (w < 480 ? 35.0 : 40.0));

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
                emoji: '🍙',
                label: 'Kazumi',
                onSwitcherTap: _showChannelPicker,
                isCompact: isCompact,
                isMedium: isMedium,
                onBack: isDrillDown ? () => Navigator.of(context).pop() : null,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TvFocusableIconButton(
                    key: const Key('kazumi_search_nav_btn'),
                    size: btnSize,
                    tooltip: '搜尋 Kazumi',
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
                            key: const Key('kazumi_downloads_nav_btn'),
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
                                  kazumiOnly: true,
                                  kazumiService: _service,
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
                                  child: Text(
                                    activeCount > 99 ? '99+' : '$activeCount',
                                    style: TextStyle(color: AppColors.onAccent, fontSize: 9, fontWeight: FontWeight.w700),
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
                    builder: (context, _) => TvFocusableIconButton(
                      size: btnSize,
                      tooltip: '設定與更新',
                      icon: Icon(
                        _updateManager.updateAvailable ? Icons.system_update_alt : Icons.settings_outlined,
                        size: 20,
                        color: _updateManager.updateAvailable ? AppColors.accentForeground : AppColors.textSecondary,
                      ),
                      onPressed: () => AboutUpdateDialog.show(context, _updateManager),
                    ),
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
                  key: const Key('kazumi_search_input'),
                  controller: _searchController,
                  style: AppType.body2Medium,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _submitSearch,
                  decoration: InputDecoration(
                    hintText: '搜尋 Kazumi 番劇 / Bangumi 關鍵字...',
                    hintStyle: AppType.body2Medium.copyWith(color: AppColors.textMuted),
                    filled: true,
                    fillColor: AppColors.surfaceSunken,
                    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      borderSide: BorderSide(color: AppColors.borderSubtle),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      borderSide: BorderSide(color: AppColors.borderSubtle),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      borderSide: BorderSide(color: AppColors.accent),
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.close_rounded, color: AppColors.textSecondary, size: 18),
                            onPressed: _clearSearch,
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                  minimumSize: const Size(64, 44),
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
            SizedBox(
              height: 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _recentSearches.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final term = _recentSearches[idx];
                  return ActionChip(
                    label: Text(term, style: AppType.caption1Medium),
                    backgroundColor: AppColors.surfaceSunken,
                    side: BorderSide(color: AppColors.borderSubtle),
                    onPressed: () {
                      _searchController.text = term;
                      _submitSearch(term);
                    },
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryTabs() {
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 6),
        itemCount: KazumiCategories.all.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (_, idx) {
          final cat = KazumiCategories.all[idx];
          final active = (_mode == _KazumiBrowseMode.home && cat.id == 'home') ||
              (_mode == _KazumiBrowseMode.category && _selectedCategory.id == cat.id);
          return TvFocusableButton(
            onPressed: () => _selectCategory(cat),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: active ? AppColors.accent : AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: active ? AppColors.accent : AppColors.borderSubtle),
              ),
              alignment: Alignment.center,
              child: Text(
                cat.label,
                style: (active ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                  color: active ? AppColors.onAccent : AppColors.textSecondary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSortAndFilterRow() {
    if (_mode != _KazumiBrowseMode.category) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: KazumiFilterState.sortOptions.map((opt) {
                  final active = _filterState.sortBy == opt.value;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(opt.label),
                      selected: active,
                      selectedColor: AppColors.accent,
                      backgroundColor: AppColors.surfaceSecondary,
                      labelStyle: (active ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                        color: active ? AppColors.onAccent : AppColors.textSecondary,
                      ),
                      side: BorderSide(color: active ? AppColors.accent : AppColors.borderSubtle),
                      onSelected: (_) {
                        setState(() => _filterState = _filterState.copyWith(sortBy: opt.value));
                        _loadCategoryPage(1);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.tune_rounded, size: 16),
            label: Text(_filterState.hasActiveFilters ? '篩選 (${_filterState.activeFilterCount})' : '篩選'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _filterState.hasActiveFilters ? AppColors.accentForeground : AppColors.textSecondary,
              side: BorderSide(color: _filterState.hasActiveFilters ? AppColors.accent : AppColors.borderSubtle),
            ),
            onPressed: _showFilterSheet,
          ),
        ],
      ),
    );
  }

  void _openDetail(KazumiVodItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => KazumiDetailScreen(service: _service, item: item),
      ),
    );
  }

  Widget _buildHomeBody() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xl),
      itemCount: _sections.length,
      itemBuilder: (context, idx) {
        final sec = _sections[idx];
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Row(
                  children: [
                    Expanded(child: Text(sec.title, style: AppType.headlineMedium)),
                    if (sec.typeId != null)
                      TextButton(
                        onPressed: () {
                          final cat = KazumiCategories.all.firstWhere(
                            (c) => c.id == sec.typeId,
                            orElse: () => KazumiCategories.tv,
                          );
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => KazumiScreen(
                                service: _service,
                                initialCategorySlug: cat.id,
                              ),
                            ),
                          );
                        },
                        child: const Text('查看更多'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              SizedBox(
                height: 224,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  itemCount: sec.items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
                  itemBuilder: (_, i) => SizedBox(
                    width: 126,
                    child: _KazumiPosterCard(item: sec.items[i], onTap: () => _openDetail(sec.items[i])),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGridBody() {
    if (_items.isEmpty) {
      if (_mode == _KazumiBrowseMode.search &&
          _globalSearch.enabled &&
          _globalSearch.activeQuery.isNotEmpty) {
        return GlobalSearchFallbackScrollView(
          controller: _globalSearch,
          emptyOrErrorMessage: '沒有找到「$_activeSearchQuery」相關結果',
          scrollController: _scrollController,
        );
      }
      return Center(
        child: Text(
          _mode == _KazumiBrowseMode.search ? '沒有找到「$_activeSearchQuery」相關結果' : '此分類目前沒有資料',
          style: AppType.body2Medium.copyWith(color: AppColors.textSecondary),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = (constraints.maxWidth / 150).floor().clamp(2, 6);
        return CustomScrollView(
          controller: _scrollController,
          slivers: [
            if (_mode == _KazumiBrowseMode.search)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xs),
                  child: Text('搜尋：$_activeSearchQuery', style: AppType.title3Semibold),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              sliver: SliverGrid(
                delegate: SliverChildBuilderDelegate(
                  (_, i) => _KazumiPosterCard(item: _items[i], onTap: () => _openDetail(_items[i])),
                  childCount: _items.length,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: AppSpacing.md,
                  mainAxisSpacing: AppSpacing.md,
                  childAspectRatio: 0.62,
                ),
              ),
            ),
            if (_totalPages > 1)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: _currentPage > 1
                            ? () => _mode == _KazumiBrowseMode.search
                                ? _loadSearchPage(_currentPage - 1)
                                : _loadCategoryPage(_currentPage - 1)
                            : null,
                        child: const Text('上一頁'),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Text('第 $_currentPage / $_totalPages 頁', style: AppType.body2Medium),
                      const SizedBox(width: AppSpacing.md),
                      OutlinedButton(
                        onPressed: _currentPage < _totalPages
                            ? () => _mode == _KazumiBrowseMode.search
                                ? _loadSearchPage(_currentPage + 1)
                                : _loadCategoryPage(_currentPage + 1)
                            : null,
                        child: const Text('下一頁'),
                      ),
                    ],
                  ),
                ),
              ),
            if (_mode == _KazumiBrowseMode.search &&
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
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            _buildSearchBar(),
            _buildCategoryTabs(),
            _buildSortAndFilterRow(),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _errorMessage != null
                      ? (_mode == _KazumiBrowseMode.search &&
                              _globalSearch.enabled &&
                              _globalSearch.activeQuery.isNotEmpty
                          ? GlobalSearchFallbackScrollView(
                              controller: _globalSearch,
                              emptyOrErrorMessage: _errorMessage!,
                              isError: true,
                              onRetry: _refreshCurrent,
                              scrollController: _scrollController,
                            )
                          : Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_errorMessage!, textAlign: TextAlign.center, style: AppType.body2Medium),
                                  const SizedBox(height: AppSpacing.md),
                                  ElevatedButton(onPressed: _refreshCurrent, child: const Text('重試')),
                                ],
                              ),
                            ))
                      : (_mode == _KazumiBrowseMode.home ? _buildHomeBody() : _buildGridBody()),
            ),
          ],
        ),
      ),
    );
  }
}

class _KazumiPosterCard extends StatelessWidget {
  final KazumiVodItem item;
  final VoidCallback onTap;

  const _KazumiPosterCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TvFocusableButton(
      onPressed: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.control),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(color: AppColors.surfaceSunken),
                  if (item.posterUrl.isNotEmpty)
                    Image.network(
                      item.posterUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Center(
                        child: Icon(Icons.movie_outlined, color: AppColors.textMuted),
                      ),
                    ),
                  if (item.score.isNotEmpty)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          item.score,
                          style: TextStyle(color: AppColors.accentForeground, fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  if (item.status.isNotEmpty)
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          item.status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 10),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.caption1Semibold,
          ),
        ],
      ),
    );
  }
}

class KazumiDetailScreen extends StatefulWidget {
  final KazumiService? service;
  final KazumiVodItem item;

  const KazumiDetailScreen({super.key, this.service, required this.item});

  @override
  State<KazumiDetailScreen> createState() => _KazumiDetailScreenState();
}

class _KazumiDetailScreenState extends State<KazumiDetailScreen> {
  late final KazumiService _service;
  final DownloadManager _downloadManager = DownloadManager();
  final FavoritesManager _favoritesManager = FavoritesManager();
  final PlaybackHistoryManager _historyManager = PlaybackHistoryManager();

  KazumiVodDetail? _detail;
  bool _isLoading = true;
  String? _errorMessage;
  int _selectedGroupIndex = 0;
  bool _reverseOrder = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? KazumiService();
    _downloadManager.addListener(_onUpdate);
    _favoritesManager.addListener(_onUpdate);
    _historyManager.addListener(_onUpdate);
    _downloadManager.init();
    _loadDetail();
  }

  @override
  void dispose() {
    _downloadManager.removeListener(_onUpdate);
    _favoritesManager.removeListener(_onUpdate);
    _historyManager.removeListener(_onUpdate);
    super.dispose();
  }

  void _onUpdate() {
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

  String get _episodeId => 'kzmi_${_detail?.id ?? widget.item.id}';

  CatalogEpisode _buildCatalogEpisode() {
    final detail = _detail!;
    final group = detail.sourceGroups.isNotEmpty
        ? detail.sourceGroups[_selectedGroupIndex.clamp(0, detail.sourceGroups.length - 1)]
        : const KazumiSourceGroup(name: '默認線路', episodes: []);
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
      url: KazumiService.detailUrl(detail.id),
      showId: 'kazumi',
      showName: 'Kazumi',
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

  (int, PlaybackRecord?) _findResumeTarget(KazumiSourceGroup group) {
    PlaybackRecord? latestRec;
    int latestIdx = 0;
    for (var i = 0; i < group.episodes.length; i++) {
      final rec = _historyManager.getRecord(_episodeId, group.episodes[i].label);
      if (rec != null && (latestRec == null || rec.updatedAt.isAfter(latestRec.updatedAt))) {
        latestRec = rec;
        latestIdx = i;
      }
    }
    return (latestIdx, latestRec);
  }

  void _playEpisode(int epIdx) {
    final detail = _detail;
    if (detail == null || detail.sourceGroups.isEmpty) return;
    final group = detail.sourceGroups[_selectedGroupIndex.clamp(0, detail.sourceGroups.length - 1)];
    if (group.episodes.isEmpty) return;
    final relById = <String, KazumiVodItem>{
      for (final rel in detail.relatedItems) 'kzmi_${rel.id}': rel,
    };
    final recs = detail.relatedItems
        .map(
          (rel) => CatalogEpisode(
            id: 'kzmi_${rel.id}',
            title: rel.title,
            date: rel.status,
            url: rel.detailUrl,
            showId: 'kazumi',
            showName: 'Kazumi 動漫',
            poster: rel.posterUrl,
          ),
        )
        .toList();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NativePlayerScreen(
          episode: _buildCatalogEpisode(),
          initialPartIndex: epIdx.clamp(0, group.episodes.length - 1),
          recommendations: recs,
          recommendationsTitle: '相關推薦',
          onRecommendationSelected: (rec) {
            final target = relById[rec.id];
            if (target != null && mounted) {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => KazumiDetailScreen(item: target, service: _service),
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
    final added = await _favoritesManager.toggleFavorite(_buildCatalogEpisode());
    if (!mounted) return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(added ? '已加入「我的收藏」' : '已從「我的收藏」移除')),
    );
  }

  Future<void> _showBatchDownloadSheet() async {
    final detail = _detail;
    if (detail == null || detail.sourceGroups.isEmpty) return;
    final catalogEp = _buildCatalogEpisode();
    final parts = catalogEp.parts;
    final selected = <int>{};
    final rootMessenger = ScaffoldMessenger.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surfaceOverlay,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          AppColors.watch(ctx);
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.78),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.sm),
                    child: Row(
                      children: [
                        Expanded(child: Text('選擇要下載的集數', style: AppType.title3Semibold)),
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              if (selected.length == parts.length) {
                                selected.clear();
                              } else {
                                for (var i = 0; i < parts.length; i++) {
                                  if (!_downloadManager.isDownloaded(catalogEp.id, parts[i].label, showId: 'kazumi', title: catalogEp.title)) {
                                    selected.add(i);
                                  }
                                }
                              }
                            });
                          },
                          child: const Text('全選未下載'),
                        ),
                      ],
                    ),
                  ),
                  Divider(color: AppColors.borderSeparator, height: 1),
                  Flexible(
                    child: ListView.builder(
                      itemCount: parts.length,
                      itemBuilder: (_, idx) {
                        final part = parts[idx];
                        final done = _downloadManager.isDownloaded(catalogEp.id, part.label, showId: 'kazumi', title: catalogEp.title);
                        final active = _downloadManager.isDownloading(catalogEp.id, part.label, showId: 'kazumi', title: catalogEp.title);
                        final queued = _downloadManager.isQueued(catalogEp.id, part.label, showId: 'kazumi', title: catalogEp.title);
                        return CheckboxListTile(
                          value: selected.contains(idx),
                          title: Text(part.label, style: AppType.body2Medium),
                          subtitle: done
                              ? Text('已下載至本機', style: AppType.caption1Medium.copyWith(color: AppColors.success))
                              : (active || queued ? Text(active ? '下載中...' : '排隊中...') : null),
                          onChanged: (done || active || queued)
                              ? null
                              : (v) => setSheetState(() => v == true ? selected.add(idx) : selected.remove(idx)),
                        );
                      },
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
                          minimumSize: const Size(0, 44),
                        ),
                        onPressed: selected.isEmpty
                            ? null
                            : () {
                                final indices = selected.toList()..sort();
                                final targetParts = indices.map((i) => parts[i]).toList();
                                Navigator.of(ctx).pop();
                                _downloadManager.startBatchPartsDownload(catalogEp, targetParts);
                                rootMessenger.showSnackBar(SnackBar(content: Text('已加入 ${targetParts.length} 集下載任務')));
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.watch(context);
    final detail = _detail;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceSecondary,
        title: Text(detail?.title ?? widget.item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (detail != null) ...[
            IconButton(
              icon: Icon(
                _favoritesManager.isFavorite(_episodeId) ? Icons.favorite : Icons.favorite_border,
                color: _favoritesManager.isFavorite(_episodeId) ? Colors.redAccent : AppColors.textSecondary,
              ),
              onPressed: _toggleFavorite,
            ),
            IconButton(
              key: const Key('kazumi_share_btn'),
              icon: Icon(Icons.share_rounded, color: AppColors.textSecondary),
              tooltip: '分享連結',
              onPressed: () => showSharePayloadDialog(
                context,
                TvCastPayload(
                  source: GlobalSearchSourceId.kazumi,
                  id: widget.item.id,
                  title: detail.title,
                  detailUrl: widget.item.detailUrl,
                  posterUrl: widget.item.posterUrl,
                  groupIndex: _selectedGroupIndex,
                ),
              ),
            ),
            IconButton(
              key: const Key('kazumi_send_to_tv_btn'),
              icon: Icon(Icons.cast_rounded, color: AppColors.textSecondary),
              tooltip: '傳送到電視',
              onPressed: () => castOrShowSendToTvSheet(
                context,
                TvCastPayload(
                  source: GlobalSearchSourceId.kazumi,
                  id: widget.item.id,
                  title: detail.title,
                  detailUrl: widget.item.detailUrl,
                  posterUrl: widget.item.posterUrl,
                ),
              ),
            ),
          ],
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null || detail == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_errorMessage ?? '無法載入詳情', style: AppType.body2Medium),
                      const SizedBox(height: AppSpacing.md),
                      ElevatedButton(onPressed: _loadDetail, child: const Text('重試')),
                    ],
                  ),
                )
              : _buildDetailBody(detail),
    );
  }

  Widget _buildDetailBody(KazumiVodDetail detail) {
    final activeGroup = detail.sourceGroups.isNotEmpty
        ? detail.sourceGroups[_selectedGroupIndex.clamp(0, detail.sourceGroups.length - 1)]
        : const KazumiSourceGroup(name: '暫無片源', episodes: []);
    final (resumeIdx, resumeRec) = _findResumeTarget(activeGroup);
    final catalogEp = _buildCatalogEpisode();
    final epEntries = List.generate(activeGroup.episodes.length, (i) => i);
    final displayEntries = _reverseOrder ? epEntries.reversed.toList() : epEntries;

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
                      ? Image.network(detail.posterUrl, fit: BoxFit.cover)
                      : Container(color: AppColors.surfaceSunken),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(detail.title, style: AppType.title2Medium),
                    const SizedBox(height: 6),
                    if (detail.score.isNotEmpty)
                      Text('評分 ${detail.score}', style: AppType.caption1Semibold.copyWith(color: AppColors.accentForeground)),
                    if (detail.category.isNotEmpty)
                      Text(detail.category, style: AppType.caption1Medium.copyWith(color: AppColors.textSecondary)),
                    if (detail.year.isNotEmpty || detail.status.isNotEmpty)
                      Text('${detail.year} ${detail.status}'.trim(), style: AppType.caption1Medium.copyWith(color: AppColors.textMuted)),
                    if (detail.director.isNotEmpty)
                      Text('監督 / 製作：${detail.director}', maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.caption1Medium.copyWith(color: AppColors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(resumeRec != null && activeGroup.episodes.isNotEmpty
                    ? '繼續觀看 (${activeGroup.episodes[resumeIdx].label})'
                    : '立即播放'),
                onPressed: activeGroup.episodes.isEmpty ? null : () => _playEpisode(resumeIdx),
              ),
              OutlinedButton.icon(
                key: const Key('kazumi_batch_download_btn'),
                icon: const Icon(Icons.download_rounded),
                label: const Text('批次下載'),
                onPressed: activeGroup.episodes.isEmpty ? null : _showBatchDownloadSheet,
              ),
              if (_downloadManager.getItemsForEpisode(catalogEp).isNotEmpty)
                OutlinedButton.icon(
                  key: const Key('kazumi_delete_downloads_btn'),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('刪除下載'),
                  onPressed: () => showDeleteDownloadsSheet(
                    context: context,
                    downloadManager: _downloadManager,
                    items: _downloadManager.getItemsForEpisode(catalogEp),
                    title: '選擇要刪除的集數',
                    subtitle: detail.title,
                  ),
                ),
            ],
          ),
          if (detail.blurb.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(detail.blurb, style: AppType.body2Medium.copyWith(color: AppColors.textSecondary)),
          ],
          const SizedBox(height: AppSpacing.lg),
          if (detail.sourceGroups.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
              child: Text('暫未在 KazumiRules 中找到可播放線路，請嘗試搜尋其他名稱或切換來源。', style: AppType.body2Medium),
            )
          else ...[
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: detail.sourceGroups.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final sel = idx == _selectedGroupIndex;
                  return ChoiceChip(
                    label: Text(detail.sourceGroups[idx].name),
                    selected: sel,
                    selectedColor: AppColors.accent,
                    backgroundColor: AppColors.surfaceSecondary,
                    labelStyle: (sel ? AppType.caption1Semibold : AppType.caption1Medium).copyWith(
                      color: sel ? AppColors.onAccent : AppColors.textSecondary,
                    ),
                    onSelected: (_) => setState(() => _selectedGroupIndex = idx),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Text('選集列表 (${activeGroup.episodes.length})', style: AppType.title3Semibold),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.swap_vert_rounded, size: 18),
                  label: Text(_reverseOrder ? '正序' : '倒序'),
                  onPressed: () => setState(() => _reverseOrder = !_reverseOrder),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: displayEntries.map((epIdx) {
                final ep = activeGroup.episodes[epIdx];
                final isDownloaded = _downloadManager.isDownloaded(_episodeId, ep.label, showId: 'kazumi', title: detail.title);
                final isDownloading = _downloadManager.isDownloading(_episodeId, ep.label, showId: 'kazumi', title: detail.title);
                return OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.surfaceSecondary,
                    foregroundColor: isDownloaded ? AppColors.success : AppColors.textPrimary,
                    side: BorderSide(color: isDownloading ? AppColors.accent : AppColors.borderSubtle),
                  ),
                  onPressed: () => _playEpisode(epIdx),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(ep.label),
                      if (isDownloaded) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.check_circle, size: 14),
                      ],
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
          if (detail.relatedItems.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xl),
            Text('相關動畫', style: AppType.title3Semibold),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              height: 210,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: detail.relatedItems.length,
                separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
                itemBuilder: (_, idx) {
                  final rel = detail.relatedItems[idx];
                  return SizedBox(
                    width: 120,
                    child: _KazumiPosterCard(
                      item: rel,
                      onTap: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute(builder: (_) => KazumiDetailScreen(service: _service, item: rel)),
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
}
