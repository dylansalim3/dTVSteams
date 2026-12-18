package com.dtvsteams.ui

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Color
import android.graphics.Typeface
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.CatalogPart
import com.dtvsteams.core.ImageLoader
import com.dtvsteams.duboku.DubokuCategories
import com.dtvsteams.duboku.DubokuFilterState
import com.dtvsteams.duboku.DubokuService
import com.dtvsteams.duboku.DubokuVodDetail
import com.dtvsteams.kubb.KubbCategories
import com.dtvsteams.kubb.KubbFilterState
import com.dtvsteams.kubb.KubbService
import com.dtvsteams.kubb.KubbVodDetail
import com.dtvsteams.services.DownloadManager
import com.dtvsteams.services.FavoritesManager
import com.dtvsteams.services.GlobalSearchResultItem
import com.dtvsteams.services.GlobalSearchService
import com.dtvsteams.services.GlobalSearchSourceGroup
import com.dtvsteams.services.GlobalSearchSourceId
import com.dtvsteams.services.GlobalSearchStatus
import com.dtvsteams.services.PlaybackHistoryManager
import com.dtvsteams.services.SearchHistoryManager
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.services.TvDrawables
import com.dtvsteams.services.UpdateManager
import com.dtvsteams.xiaobao.XiaobaoCategories
import com.dtvsteams.xiaobao.XiaobaoFilterState
import com.dtvsteams.xiaobao.XiaobaoService
import com.dtvsteams.xiaobao.XiaobaoVodDetail
import com.dtvsteams.nunuyy.NunuyyCategories
import com.dtvsteams.nunuyy.NunuyyFilterState
import com.dtvsteams.nunuyy.NunuyyService
import com.dtvsteams.nunuyy.NunuyyVodDetail
import com.dtvsteams.huarenok.HuarenokCategories
import com.dtvsteams.huarenok.HuarenokFilterState
import com.dtvsteams.huarenok.HuarenokService
import com.dtvsteams.huarenok.HuarenokVodDetail
import com.dtvsteams.girigiri.GirigiriCategories
import com.dtvsteams.girigiri.GirigiriFilterState
import com.dtvsteams.girigiri.GirigiriService
import com.dtvsteams.girigiri.toUnified
import com.dtvsteams.girigiri.toUnifiedCard
import com.dtvsteams.kazumi.KazumiCategories
import com.dtvsteams.kazumi.KazumiFilterState
import com.dtvsteams.kazumi.KazumiService
import com.dtvsteams.kazumi.toUnified
import com.dtvsteams.kazumi.toUnifiedCard
import com.dtvsteams.xifanacg.XifanacgCategories
import com.dtvsteams.xifanacg.XifanacgFilterState
import com.dtvsteams.xifanacg.XifanacgService
import com.dtvsteams.xifanacg.toUnified
import com.dtvsteams.xifanacg.toUnifiedCard
import com.dtvsteams.kkys20.Kkys20Categories
import com.dtvsteams.kkys20.Kkys20FilterState
import com.dtvsteams.kkys20.Kkys20Service
import com.dtvsteams.kkys20.toUnified
import com.dtvsteams.kkys20.toUnifiedCard
import com.dtvsteams.ui.UiHelpers.dp
import com.dtvsteams.ui.UiHelpers.dpf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

enum class VodPortalType(val id: String, val title: String, val emoji: String, val idPrefix: String) {
    DUBOKU("duboku", "獨播庫", "🎬", "dbku_"),
    KUBB("kubb", "酷播", "🎥", "kubb_"),
    XIAOBAO("xiaobao", "小寶影院", "🍿", "xbtv_"),
    NUNUYY("nunuyy", "努努影院", "🎞️", "nnvod_"),
    HUARENOK("huarenok", "華人影院", "🏮", "hrok_"),
    KKYS20("kkys20", "可可影視", "🍫", "kkys_"),
    GIRIGIRI("girigiri", "GiriGiri愛", "🌸", "giri_"),
    KAZUMI("kazumi", "Kazumi", "🍙", "kzmi_"),
    XIFANACG("xifanacg", "稀飯動漫", "🍜", "xfan_")
}

data class UnifiedVodCard(
    val id: String,
    val title: String,
    val detailUrl: String,
    val posterUrl: String = "",
    val score: String = "",
    val status: String = "",
    val actors: String = ""
)

data class UnifiedHomeSection(
    val title: String,
    val categoryKey: String?,
    val items: List<UnifiedVodCard>
)

data class UnifiedFilterOption(val label: String, val value: String)
data class UnifiedFilterGroup(val title: String, val key: String, val options: List<UnifiedFilterOption>)

data class UnifiedEpisodeLink(val label: String, val playPath: String)
data class UnifiedSourceGroup(val name: String, val episodes: List<UnifiedEpisodeLink>)

data class UnifiedVodDetail(
    val id: String,
    val title: String,
    val posterUrl: String = "",
    val score: String = "",
    val categoryName: String = "",
    val region: String = "",
    val year: String = "",
    val updatedAt: String = "",
    val actors: String = "",
    val director: String = "",
    val overview: String = "",
    val sourceGroups: List<UnifiedSourceGroup> = emptyList(),
    val relatedTitle: String = "",
    val relatedItems: List<UnifiedVodCard> = emptyList()
)

private enum class BrowseMode { HOME, RECENT, CATEGORY, SEARCH }

private data class CachedPagePayload(
    val items: List<UnifiedVodCard>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<UnifiedFilterGroup>
)

class VodPortalView(
    private val activity: Activity,
    private val scope: CoroutineScope,
    val portalType: VodPortalType,
    private val onSwitchChannelPicker: (String) -> Unit,
    private val onOpenLibrary: () -> Unit,
    private val onOpenSettings: () -> Unit,
    private val onOpenDetail: (UnifiedVodCard) -> Unit,
    private val onOpenGlobalResult: (GlobalSearchResultItem) -> Unit = {},
    private val onOpenTvCast: (() -> Unit)? = null
) {
    val root = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    private val dubokuService = DubokuService()
    private val kubbService = KubbService()
    private val xiaobaoService = XiaobaoService()
    private val nunuyyService = NunuyyService()
    private val huarenokService = HuarenokService()
    private val kkys20Service = Kkys20Service()
    private val girigiriService = GirigiriService()
    private val kazumiService = KazumiService()
    private val xifanacgService = XifanacgService()

    private var mode = BrowseMode.HOME
    private var selectedCatIndex = 0
    private var currentPage = 1
    private var totalPages = 1
    private var searchQuery = ""
    private var isLoading = false

    private var dubokuFilter = DubokuFilterState()
    private var kubbFilter = KubbFilterState()
    private var xiaobaoFilter = XiaobaoFilterState()
    private var nunuyyFilter = NunuyyFilterState()
    private var huarenokFilter = HuarenokFilterState()
    private var kkys20Filter = Kkys20FilterState()
    private var girigiriFilter = GirigiriFilterState()
    private var kazumiFilter = KazumiFilterState()
    private var xifanacgFilter = XifanacgFilterState()
    private var availableFilterGroups: List<UnifiedFilterGroup> = emptyList()

    private var lastFocusedVodId: String? = null
    private var lastErrorMessage: String? = null
    private var homeCache: List<UnifiedHomeSection>? = null
    private var updatesCache: List<UnifiedHomeSection>? = null
    // Bounded 6-entry LRU cache to protect 1 GB TV box RAM while keeping tab switches snappy
    private val pageCache = object : LinkedHashMap<String, CachedPagePayload>(8, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, CachedPagePayload>?): Boolean = size > 6
    }

    private var homeSections: List<UnifiedHomeSection> = emptyList()
    private var gridItems: List<UnifiedVodCard> = emptyList()
    private var globalSearchGroups: List<GlobalSearchSourceGroup> = emptyList()
    private var globalSearchGeneration = 0
    private var globalSearchJob: Job? = null

    private lateinit var switchBtn: TextView
    private lateinit var searchToggleBtn: TextView
    private lateinit var libraryBtn: TextView
    private lateinit var settingsBtn: TextView
    private lateinit var navRow: LinearLayout
    private lateinit var filterStrip: LinearLayout
    private lateinit var activeFilterChipsRow: LinearLayout
    private lateinit var contentFrame: FrameLayout
    private lateinit var homeScroll: ScrollView
    private lateinit var homeContainer: LinearLayout
    private lateinit var searchScroll: ScrollView
    private lateinit var searchScrollContainer: LinearLayout
    private lateinit var globalSearchSection: GlobalSearchSectionView
    private lateinit var gridRecycler: RecyclerView
    private lateinit var loadingView: LinearLayout
    private lateinit var emptyOrErrorView: LinearLayout
    private lateinit var emptyOrErrorText: TextView
    private lateinit var emptyRetryBtn: TextView
    private lateinit var emptyHomeBtn: TextView
    private lateinit var paginationBar: LinearLayout

    private val gridAdapter = VodGridAdapter()
    private val stateListener: () -> Unit = { activity.runOnUiThread { updateBadges() } }

    init {
        buildLayout()
        FavoritesManager.addListener(stateListener)
        SearchHistoryManager.addListener(stateListener)
        UpdateManager.addListener(stateListener)
        if (portalType == VodPortalType.KUBB) {
            scope.launch {
                val groups = withContext(Dispatchers.IO) {
                    runCatching { kubbService.fetchFilterConditions() }.getOrDefault(emptyList())
                }
                availableFilterGroups = groups.map { g ->
                    UnifiedFilterGroup(g.title, g.key, g.options.map { UnifiedFilterOption(it.label, it.value) })
                }
            }
        }
        loadHome()
        requestInitialFocus()
    }

    fun requestInitialFocus() {
        root.post {
            if (emptyOrErrorView.visibility == View.VISIBLE) {
                emptyRetryBtn.requestFocus()
                return@post
            }
            if (searchScroll.visibility == View.VISIBLE) {
                if (!searchScroll.requestFocus()) {
                    switchBtn.requestFocus()
                }
                return@post
            }
            if (mode == BrowseMode.HOME || mode == BrowseMode.RECENT) {
                val focusedTarget = lastFocusedVodId?.let { id -> findHomeCardById(id) }
                if (focusedTarget != null) {
                    focusedTarget.requestFocus()
                } else if (!homeContainer.requestFocus()) {
                    switchBtn.requestFocus()
                }
            } else {
                val targetIdx = lastFocusedVodId?.let { gridAdapter.indexOfId(it) } ?: -1
                if (targetIdx >= 0) {
                    gridRecycler.scrollToPosition(targetIdx)
                    gridRecycler.post {
                        gridRecycler.findViewHolderForAdapterPosition(targetIdx)?.itemView?.requestFocus()
                            ?: gridRecycler.getChildAt(0)?.requestFocus()
                            ?: switchBtn.requestFocus()
                    }
                } else if (gridRecycler.childCount > 0) {
                    gridRecycler.getChildAt(0)?.requestFocus()
                } else {
                    switchBtn.requestFocus()
                }
            }
        }
    }

    private fun findHomeCardById(id: String): View? {
        for (i in 0 until homeContainer.childCount) {
            val rv = homeContainer.getChildAt(i) as? RecyclerView ?: continue
            val adapter = rv.adapter as? VodRowAdapter ?: continue
            val idx = adapter.indexOfId(id)
            if (idx >= 0) {
                rv.scrollToPosition(idx)
                return rv.findViewHolderForAdapterPosition(idx)?.itemView
            }
        }
        return null
    }

    fun destroy() {
        globalSearchGeneration++
        globalSearchJob?.cancel()
        FavoritesManager.removeListener(stateListener)
        SearchHistoryManager.removeListener(stateListener)
        UpdateManager.removeListener(stateListener)
    }

    private fun cancelGlobalSearch() {
        globalSearchGeneration++
        globalSearchJob?.cancel()
        globalSearchJob = null
        globalSearchGroups = emptyList()
        if (::globalSearchSection.isInitialized) {
            globalSearchSection.clear()
        }
    }

    private fun runGlobalSearch(query: String) {
        val clean = query.trim()
        cancelGlobalSearch()
        if (clean.isEmpty() || !SettingsManager.globalSearchEnabled) {
            renderBody()
            return
        }
        val token = ++globalSearchGeneration
        val active = GlobalSearchSourceId.fromPortalType(portalType)
        val otherSources = GlobalSearchService.buildOrderedOtherSources(active)
        globalSearchGroups = GlobalSearchService.createInitialGroups(otherSources)
        globalSearchSection.update(clean, globalSearchGroups)
        renderBody()
        globalSearchJob = scope.launch {
            GlobalSearchService.runAcrossSources(
                query = clean,
                sources = otherSources,
                isCancelled = { token != globalSearchGeneration || !SettingsManager.globalSearchEnabled },
                onSourceResolved = { resolved ->
                    activity.runOnUiThread {
                        if (token != globalSearchGeneration || !SettingsManager.globalSearchEnabled) return@runOnUiThread
                        globalSearchGroups = globalSearchGroups.map {
                            if (it.source == resolved.source) resolved else it
                        }
                        globalSearchSection.update(clean, globalSearchGroups)
                    }
                }
            )
        }
    }

    fun rebuildTheme() {
        root.removeAllViews()
        buildLayout()
        renderNavStrip()
        renderFilterStrip()
        renderBody()
        requestInitialFocus()
    }

    private fun buildLayout() {
        val t = SettingsManager.activeTheme
        root.setBackgroundColor(t.canvas)
        root.setPadding(dp(activity, 24), dp(activity, 14), dp(activity, 24), dp(activity, 12))

        val navbar = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(activity, 14), dp(activity, 10), dp(activity, 14), dp(activity, 10))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderSeparator, dpf(activity, 14f))
        }
        navbar.addView(TextView(activity).apply {
            text = "dTV STEAMS"
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.onAccent)
            setPadding(dp(activity, 10), dp(activity, 5), dp(activity, 10), dp(activity, 5))
            background = TvDrawables.pill(t.accent, radiusPx = dpf(activity, 8f))
        })
        switchBtn = UiHelpers.makeFocusableButton(activity, "${portalType.emoji} ${portalType.title} ▾", compact = true) {
            onSwitchChannelPicker(portalType.id)
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 10)
            }
        }
        navbar.addView(switchBtn)
        navbar.addView(View(activity).apply { layoutParams = LinearLayout.LayoutParams(0, 1, 1f) })

        searchToggleBtn = UiHelpers.makeSecondaryButton(
            activity,
            if (searchQuery.isEmpty()) "🔍 搜尋" else "🔍 $searchQuery ×"
        ) {
            openSearchDialog()
        }.apply {
            maxWidth = dp(activity, 180)
        }
        val refreshBtn = UiHelpers.makeSecondaryButton(activity, "↻ 重新整理") { reloadActiveMode(forceRefresh = true) }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 6)
            }
        }
        libraryBtn = UiHelpers.makeSecondaryButton(activity, "📚 收藏與下載") { onOpenLibrary() }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 6)
            }
        }
        settingsBtn = UiHelpers.makeSecondaryButton(activity, "⚙ 設定") { onOpenSettings() }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 6)
            }
        }
        navbar.addView(searchToggleBtn)
        navbar.addView(refreshBtn)
        if (onOpenTvCast != null) {
            navbar.addView(UiHelpers.makeSecondaryButton(activity, "📲 投送") {
                onOpenTvCast.invoke()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(activity, 6)
                }
            })
        }
        navbar.addView(libraryBtn)
        navbar.addView(settingsBtn)
        root.addView(navbar)

        // Nav Strip (Home, Recent, Categories)
        navRow = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
        root.addView(HorizontalScrollView(activity).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(activity, 10)
            }
            addView(navRow)
        })

        // Sort & Filter Strip
        filterStrip = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(activity, 6)
            }
        }
        root.addView(filterStrip)

        activeFilterChipsRow = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
        root.addView(HorizontalScrollView(activity).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(activity, 4)
                bottomMargin = dp(activity, 6)
            }
            addView(activeFilterChipsRow)
        })

        // Body
        contentFrame = FrameLayout(activity).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        homeContainer = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        homeScroll = ScrollView(activity).apply {
            visibility = View.GONE
            addView(homeContainer)
        }
        searchScrollContainer = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, 0, 0, dp(activity, 12))
        }
        globalSearchSection = GlobalSearchSectionView(
            activity = activity,
            onSelectItem = onOpenGlobalResult,
            onDisableGlobalSearch = {
                SettingsManager.setGlobalSearchEnabled(false)
                cancelGlobalSearch()
                renderBody(scrollToTop = true, focusFirstGridItem = true)
            }
        )
        searchScroll = ScrollView(activity).apply {
            visibility = View.GONE
            addView(searchScrollContainer)
        }
        val cols = if (activity.resources.displayMetrics.widthPixels >= dp(activity, 1080)) 5 else 4
        gridRecycler = RecyclerView(activity).apply {
            layoutManager = GridLayoutManager(activity, cols)
            adapter = gridAdapter
            clipToPadding = false
            setPadding(dp(activity, 4), dp(activity, 4), dp(activity, 4), dp(activity, 8))
        }
        loadingView = UiHelpers.makeCenteredLoadingView(activity, "正在載入影視內容...")
        emptyOrErrorView = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            emptyOrErrorText = TextView(activity).apply {
                textSize = 15f
                setTextColor(t.textSecondary)
                gravity = Gravity.CENTER
                setPadding(dp(activity, 24), 0, dp(activity, 24), dp(activity, 12))
            }
            addView(emptyOrErrorText)
            val row = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER }
            emptyRetryBtn = UiHelpers.makeFocusableButton(activity, "↻ 重新載入", selected = true) {
                reloadActiveMode(forceRefresh = true)
            }
            emptyHomeBtn = UiHelpers.makeSecondaryButton(activity, "🏠 返回首頁精選") {
                searchQuery = ""
                updateBadges()
                loadHome(focusTabKey = "home")
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(activity, 10)
                }
            }
            row.addView(emptyRetryBtn)
            row.addView(emptyHomeBtn)
            addView(row)
        }
        contentFrame.addView(homeScroll)
        contentFrame.addView(searchScroll)
        contentFrame.addView(gridRecycler)
        contentFrame.addView(emptyOrErrorView)
        contentFrame.addView(loadingView)
        root.addView(contentFrame)

        paginationBar = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, dp(activity, 6), 0, 0)
        }
        root.addView(paginationBar)

        updateBadges()
        renderNavStrip()
        renderFilterStrip()
    }

    private fun openSearchDialog() {
        Dialogs.showSearchInputDialog(
            activity = activity,
            title = "搜尋 ${portalType.title}",
            hintText = "輸入劇名、演員或關鍵字...",
            initialQuery = searchQuery,
            recentQueries = SearchHistoryManager.getHistory(),
            hotTags = listOf("港劇", "TVB", "綜藝", "喜劇", "懸疑", "動漫", "電影"),
            showGlobalSearchToggle = true,
            onGlobalSearchToggled = { enabled ->
                if (!enabled) {
                    cancelGlobalSearch()
                    if (mode == BrowseMode.SEARCH) renderBody()
                } else if (mode == BrowseMode.SEARCH && searchQuery.isNotEmpty()) {
                    runGlobalSearch(searchQuery)
                }
            },
            onSubmit = { query ->
                if (query.isEmpty()) {
                    searchQuery = ""
                    cancelGlobalSearch()
                    updateBadges()
                    if (mode == BrowseMode.SEARCH) loadHome(focusTabKey = "home")
                } else {
                    performSearch(query, 1, focusFirstItem = true)
                }
            },
            onClearHistory = { SearchHistoryManager.clearHistory() }
        )
    }

    private fun updateBadges() {
        searchToggleBtn.text = if (searchQuery.isEmpty()) "🔍 搜尋" else "🔍 $searchQuery ×"
        val favCount = FavoritesManager.count()
        libraryBtn.text = if (favCount > 0) "♥ 收藏與紀錄 ($favCount)" else "♥ 收藏與紀錄"
        settingsBtn.text = if (UpdateManager.updateAvailable) "⚙ 新版本!" else "⚙ 設定"
    }

    private fun categoryNames(): List<String> = when (portalType) {
        VodPortalType.DUBOKU -> DubokuCategories.all.map { it.name }
        VodPortalType.KUBB -> KubbCategories.all.map { it.name }
        VodPortalType.XIAOBAO -> XiaobaoCategories.all.map { it.name }
        VodPortalType.NUNUYY -> NunuyyCategories.all.map { it.name }
        VodPortalType.HUARENOK -> HuarenokCategories.all.map { it.name }
        VodPortalType.KKYS20 -> Kkys20Categories.all.map { it.name }
        VodPortalType.GIRIGIRI -> GirigiriCategories.all.map { it.name }
        VodPortalType.KAZUMI -> KazumiCategories.all.map { it.name }
        VodPortalType.XIFANACG -> XifanacgCategories.all.map { it.name }
    }

    private fun renderNavStrip(focusKey: String? = null) {
        navRow.removeAllViews()
        var focusTarget: View? = null
        fun addTab(key: String, label: String, selected: Boolean, onClick: () -> Unit) {
            val chip = UiHelpers.makeChip(activity, label, selected, onClick).apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 6)
                }
            }
            navRow.addView(chip)
            if (focusKey == key) focusTarget = chip
        }
        addTab("home", "🏠 首頁精選", mode == BrowseMode.HOME) { loadHome(focusTabKey = "home") }
        if (portalType != VodPortalType.KUBB && portalType != VodPortalType.NUNUYY && portalType != VodPortalType.HUARENOK && portalType != VodPortalType.KKYS20 && portalType != VodPortalType.GIRIGIRI && portalType != VodPortalType.KAZUMI && portalType != VodPortalType.XIFANACG) {
            addTab("recent", "🆕 最近更新", mode == BrowseMode.RECENT) { loadRecentUpdates(focusTabKey = "recent") }
        }
        categoryNames().forEachIndexed { idx, name ->
            val tabKey = "cat:$idx"
            addTab(tabKey, name, mode == BrowseMode.CATEGORY && selectedCatIndex == idx) {
                selectedCatIndex = idx
                resetFilters()
                loadCategory(1, focusTabKey = tabKey)
            }
        }
        focusTarget?.requestFocus()
    }

    private fun resetFilters() {
        dubokuFilter = DubokuFilterState()
        kubbFilter = KubbFilterState()
        xiaobaoFilter = XiaobaoFilterState()
        nunuyyFilter = NunuyyFilterState()
        huarenokFilter = HuarenokFilterState()
        kkys20Filter = Kkys20FilterState()
        girigiriFilter = GirigiriFilterState()
        kazumiFilter = KazumiFilterState()
        xifanacgFilter = XifanacgFilterState()
        if (portalType != VodPortalType.KUBB) availableFilterGroups = emptyList()
    }

    private fun renderFilterStrip(focusKey: String? = null) {
        filterStrip.removeAllViews()
        activeFilterChipsRow.removeAllViews()
        if (mode != BrowseMode.CATEGORY) {
            filterStrip.visibility = View.GONE
            activeFilterChipsRow.visibility = View.GONE
            return
        }
        filterStrip.visibility = View.VISIBLE

        val sortOptions = when (portalType) {
            VodPortalType.DUBOKU -> listOf("最新" to "", "人氣" to "人气", "評分" to "评分")
            VodPortalType.KUBB -> listOf("最新" to "0", "人氣" to "1", "評分" to "2")
            VodPortalType.XIAOBAO -> listOf("最新" to "0", "人氣" to "1", "評分" to "2")
            VodPortalType.NUNUYY -> listOf("最新" to "", "人氣" to "click", "評分" to "rating")
            VodPortalType.HUARENOK -> listOf("最新" to "time", "最熱" to "hits", "評分" to "score")
            VodPortalType.KKYS20 -> listOf("最熱" to "", "最新" to "2", "評分" to "4", "綜合" to "1")
            VodPortalType.GIRIGIRI -> listOf("最新" to "", "最熱" to "hits", "評分" to "score")
            VodPortalType.KAZUMI -> listOf("最熱" to "heat", "評分" to "rank", "最新" to "match")
            VodPortalType.XIFANACG -> listOf("最新" to "updated_at", "最熱" to "view_count", "評分" to "bangumi_score", "首播" to "release_date")
        }
        val activeSortVal = when (portalType) {
            VodPortalType.DUBOKU -> dubokuFilter.sortBy
            VodPortalType.KUBB -> kubbFilter.sortBy.toString()
            VodPortalType.XIAOBAO -> xiaobaoFilter.sortBy.toString()
            VodPortalType.NUNUYY -> nunuyyFilter.sortBy
            VodPortalType.HUARENOK -> huarenokFilter.sortBy
            VodPortalType.KKYS20 -> kkys20Filter.sortBy
            VodPortalType.GIRIGIRI -> girigiriFilter.sortBy
            VodPortalType.KAZUMI -> kazumiFilter.sortBy
            VodPortalType.XIFANACG -> xifanacgFilter.sortBy
        }
        var focusTarget: View? = null
        for ((lbl, valStr) in sortOptions) {
            val key = "sort:$valStr"
            val chip = UiHelpers.makeChip(activity, lbl, activeSortVal == valStr) {
                when (portalType) {
                    VodPortalType.DUBOKU -> dubokuFilter = dubokuFilter.copy(sortBy = valStr)
                    VodPortalType.KUBB -> kubbFilter = kubbFilter.copy(sortBy = valStr.toIntOrNull() ?: 0)
                    VodPortalType.XIAOBAO -> xiaobaoFilter = xiaobaoFilter.copy(sortBy = valStr.toIntOrNull() ?: 0)
                    VodPortalType.NUNUYY -> nunuyyFilter = nunuyyFilter.copy(sortBy = valStr)
                    VodPortalType.HUARENOK -> huarenokFilter = huarenokFilter.copy(sortBy = valStr)
                    VodPortalType.KKYS20 -> kkys20Filter = kkys20Filter.copy(sortBy = valStr)
                    VodPortalType.GIRIGIRI -> girigiriFilter = girigiriFilter.copy(sortBy = valStr)
                    VodPortalType.KAZUMI -> kazumiFilter = kazumiFilter.copy(sortBy = valStr)
                    VodPortalType.XIFANACG -> xifanacgFilter = xifanacgFilter.copy(sortBy = valStr)
                }
                loadCategory(1, focusFilterKey = key)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 6)
                }
            }
            filterStrip.addView(chip)
            if (focusKey == key) focusTarget = chip
        }

        val hasActive = when (portalType) {
            VodPortalType.DUBOKU -> dubokuFilter.hasActiveFilters
            VodPortalType.KUBB -> kubbFilter.hasActiveFilters
            VodPortalType.XIAOBAO -> xiaobaoFilter.hasActiveFilters
            VodPortalType.NUNUYY -> nunuyyFilter.hasActiveFilters
            VodPortalType.HUARENOK -> huarenokFilter.hasActiveFilters
            VodPortalType.KKYS20 -> kkys20Filter.hasActiveFilters
            VodPortalType.GIRIGIRI -> girigiriFilter.hasActiveFilters
            VodPortalType.KAZUMI -> kazumiFilter.hasActiveFilters
            VodPortalType.XIFANACG -> xifanacgFilter.hasActiveFilters
        }
        val advBtn = UiHelpers.makeFocusableButton(
            activity,
            if (hasActive) "🎛 進階篩選 (已套用)" else "🎛 進階篩選",
            selected = hasActive,
            compact = true
        ) {
            showFilterDialog()
        }
        filterStrip.addView(advBtn)

        // Active Removable Filter Chips
        val chips = mutableListOf<Pair<String, () -> Unit>>()
        when (portalType) {
            VodPortalType.DUBOKU -> {
                if (dubokuFilter.subClass.isNotEmpty()) chips.add("劇情:${dubokuFilter.subClass}" to { dubokuFilter = dubokuFilter.copy(subClass = ""); loadCategory(1, focusFilterKey = "adv") })
                if (dubokuFilter.area.isNotEmpty()) chips.add("地區:${dubokuFilter.area}" to { dubokuFilter = dubokuFilter.copy(area = ""); loadCategory(1, focusFilterKey = "adv") })
                if (dubokuFilter.year.isNotEmpty()) chips.add("年份:${dubokuFilter.year}" to { dubokuFilter = dubokuFilter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
                if (dubokuFilter.lang.isNotEmpty()) chips.add("語言:${dubokuFilter.lang}" to { dubokuFilter = dubokuFilter.copy(lang = ""); loadCategory(1, focusFilterKey = "adv") })
                if (dubokuFilter.letter.isNotEmpty()) chips.add("字母:${dubokuFilter.letter}" to { dubokuFilter = dubokuFilter.copy(letter = ""); loadCategory(1, focusFilterKey = "adv") })
            }
            VodPortalType.KUBB -> {
                if (kubbFilter.region.isNotEmpty()) chips.add("地區:${kubbFilter.region}" to { kubbFilter = kubbFilter.copy(region = ""); loadCategory(1, focusFilterKey = "adv") })
                if (kubbFilter.language.isNotEmpty()) chips.add("語言:${kubbFilter.language}" to { kubbFilter = kubbFilter.copy(language = ""); loadCategory(1, focusFilterKey = "adv") })
                if (kubbFilter.year.isNotEmpty()) chips.add("年份:${kubbFilter.year}" to { kubbFilter = kubbFilter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
            }
            VodPortalType.XIAOBAO -> {
                if (xiaobaoFilter.subType.isNotEmpty()) chips.add("類型:${xiaobaoFilter.subType}" to { xiaobaoFilter = xiaobaoFilter.copy(subType = ""); loadCategory(1, focusFilterKey = "adv") })
                if (xiaobaoFilter.area.isNotEmpty()) chips.add("地區:${xiaobaoFilter.area}" to { xiaobaoFilter = xiaobaoFilter.copy(area = ""); loadCategory(1, focusFilterKey = "adv") })
                if (xiaobaoFilter.year.isNotEmpty()) chips.add("年份:${xiaobaoFilter.year}" to { xiaobaoFilter = xiaobaoFilter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
                if (xiaobaoFilter.letter.isNotEmpty()) chips.add("字母:${xiaobaoFilter.letter}" to { xiaobaoFilter = xiaobaoFilter.copy(letter = ""); loadCategory(1, focusFilterKey = "adv") })
            }
            VodPortalType.NUNUYY -> {
                if (nunuyyFilter.genre.isNotEmpty()) chips.add("類型:${nunuyyFilter.genre}" to { nunuyyFilter = nunuyyFilter.copy(genre = ""); loadCategory(1, focusFilterKey = "adv") })
                if (nunuyyFilter.country.isNotEmpty()) chips.add("地區:${nunuyyFilter.country}" to { nunuyyFilter = nunuyyFilter.copy(country = ""); loadCategory(1, focusFilterKey = "adv") })
                if (nunuyyFilter.year.isNotEmpty()) chips.add("年份:${nunuyyFilter.year}" to { nunuyyFilter = nunuyyFilter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
            }
            VodPortalType.HUARENOK -> {
                if (huarenokFilter.subtype.isNotEmpty()) chips.add("類型:${huarenokFilter.subtype}" to { huarenokFilter = huarenokFilter.copy(subtype = ""); loadCategory(1, focusFilterKey = "adv") })
                if (huarenokFilter.area.isNotEmpty()) chips.add("地區:${huarenokFilter.area}" to { huarenokFilter = huarenokFilter.copy(area = ""); loadCategory(1, focusFilterKey = "adv") })
                if (huarenokFilter.year.isNotEmpty()) chips.add("年份:${huarenokFilter.year}" to { huarenokFilter = huarenokFilter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
                if (huarenokFilter.lang.isNotEmpty()) chips.add("語言:${huarenokFilter.lang}" to { huarenokFilter = huarenokFilter.copy(lang = ""); loadCategory(1, focusFilterKey = "adv") })
            }
            VodPortalType.KKYS20 -> {
                if (kkys20Filter.vodClass.isNotEmpty()) chips.add("類型:${kkys20Filter.vodClass}" to { kkys20Filter = kkys20Filter.copy(vodClass = ""); loadCategory(1, focusFilterKey = "adv") })
                if (kkys20Filter.area.isNotEmpty()) chips.add("地區:${kkys20Filter.area}" to { kkys20Filter = kkys20Filter.copy(area = ""); loadCategory(1, focusFilterKey = "adv") })
                if (kkys20Filter.lang.isNotEmpty()) chips.add("語言:${kkys20Filter.lang}" to { kkys20Filter = kkys20Filter.copy(lang = ""); loadCategory(1, focusFilterKey = "adv") })
                if (kkys20Filter.year.isNotEmpty()) chips.add("年份:${kkys20Filter.year}" to { kkys20Filter = kkys20Filter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
            }
            VodPortalType.GIRIGIRI -> {
                if (girigiriFilter.vodClass.isNotEmpty()) chips.add("類型:${girigiriFilter.vodClass}" to { girigiriFilter = girigiriFilter.copy(vodClass = ""); loadCategory(1, focusFilterKey = "adv") })
                if (girigiriFilter.area.isNotEmpty()) chips.add("季度:${girigiriFilter.area}" to { girigiriFilter = girigiriFilter.copy(area = ""); loadCategory(1, focusFilterKey = "adv") })
                if (girigiriFilter.year.isNotEmpty()) chips.add("年份:${girigiriFilter.year}" to { girigiriFilter = girigiriFilter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
                if (girigiriFilter.version.isNotEmpty()) chips.add("版本:${girigiriFilter.version}" to { girigiriFilter = girigiriFilter.copy(version = ""); loadCategory(1, focusFilterKey = "adv") })
                if (girigiriFilter.state.isNotEmpty()) chips.add("改編:${girigiriFilter.state}" to { girigiriFilter = girigiriFilter.copy(state = ""); loadCategory(1, focusFilterKey = "adv") })
                if (girigiriFilter.lang.isNotEmpty()) chips.add("語言:${girigiriFilter.lang}" to { girigiriFilter = girigiriFilter.copy(lang = ""); loadCategory(1, focusFilterKey = "adv") })
            }
            VodPortalType.KAZUMI -> {
                if (kazumiFilter.tag.isNotEmpty()) chips.add("類型:${kazumiFilter.tag}" to { kazumiFilter = kazumiFilter.copy(tag = ""); loadCategory(1, focusFilterKey = "adv") })
                if (kazumiFilter.year.isNotEmpty()) chips.add("年份:${kazumiFilter.year}" to { kazumiFilter = kazumiFilter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
            }
            VodPortalType.XIFANACG -> {
                if (xifanacgFilter.tag.isNotEmpty()) chips.add("標籤:${xifanacgFilter.tag}" to { xifanacgFilter = xifanacgFilter.copy(tag = ""); loadCategory(1, focusFilterKey = "adv") })
                if (xifanacgFilter.format.isNotEmpty()) chips.add("形式:${xifanacgFilter.format}" to { xifanacgFilter = xifanacgFilter.copy(format = ""); loadCategory(1, focusFilterKey = "adv") })
                if (xifanacgFilter.year.isNotEmpty()) chips.add("年份:${xifanacgFilter.year}" to { xifanacgFilter = xifanacgFilter.copy(year = ""); loadCategory(1, focusFilterKey = "adv") })
            }
        }
        activeFilterChipsRow.visibility = if (chips.isNotEmpty()) View.VISIBLE else View.GONE
        for ((lbl, onRemove) in chips) {
            activeFilterChipsRow.addView(UiHelpers.makeChip(activity, "$lbl ×", selected = true, onClick = onRemove).apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 6)
                }
            })
        }
        if (chips.size > 1) {
            activeFilterChipsRow.addView(UiHelpers.makeSecondaryButton(activity, "清除全部") {
                resetFilters()
                loadCategory(1, focusFilterKey = "adv")
            })
        }
        if (focusKey == "adv") focusTarget = advBtn
        focusTarget?.requestFocus()
    }

    private fun showFilterDialog() {
        val t = SettingsManager.activeTheme
        val groups = availableFilterGroups.filter { it.key != "by" }
        if (groups.isEmpty()) {
            Toast.makeText(activity, "目前分類無進階篩選項目", Toast.LENGTH_SHORT).show()
            return
        }
        val container = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(activity, 20), dp(activity, 18), dp(activity, 20), dp(activity, 18))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderDefault, dpf(activity, 16f))
        }
        val inner = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        val dlg = AlertDialog.Builder(activity).setView(container).create()
        dlg.window?.setBackgroundDrawableResource(android.R.color.transparent)

        container.addView(TextView(activity).apply {
            text = "進階篩選 (${portalType.title})"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            setPadding(0, 0, 0, dp(activity, 10))
        })

        fun currentVal(key: String): String = when (portalType) {
            VodPortalType.DUBOKU -> when (key) {
                "area" -> dubokuFilter.area; "class" -> dubokuFilter.subClass; "year" -> dubokuFilter.year
                "lang" -> dubokuFilter.lang; "letter" -> dubokuFilter.letter; else -> ""
            }
            VodPortalType.KUBB -> when (key) {
                "region" -> kubbFilter.region; "language" -> kubbFilter.language; "year" -> kubbFilter.year; else -> ""
            }
            VodPortalType.XIAOBAO -> when (key) {
                "type" -> xiaobaoFilter.subType; "area" -> xiaobaoFilter.area; "year" -> xiaobaoFilter.year
                "letter" -> xiaobaoFilter.letter; else -> ""
            }
            VodPortalType.NUNUYY -> when (key) {
                "genre" -> nunuyyFilter.genre; "country" -> nunuyyFilter.country; "year" -> nunuyyFilter.year; else -> ""
            }
            VodPortalType.HUARENOK -> when (key) {
                "subtype" -> huarenokFilter.subtype; "area" -> huarenokFilter.area
                "year" -> huarenokFilter.year; "lang" -> huarenokFilter.lang; else -> ""
            }
            VodPortalType.KKYS20 -> kkys20Filter.valueForKey(key)
            VodPortalType.GIRIGIRI -> girigiriFilter.valueForKey(key)
            VodPortalType.KAZUMI -> kazumiFilter.valueForKey(key)
            VodPortalType.XIFANACG -> xifanacgFilter.valueForKey(key)
        }

        fun setVal(key: String, v: String) {
            when (portalType) {
                VodPortalType.DUBOKU -> dubokuFilter = when (key) {
                    "area" -> dubokuFilter.copy(area = v); "class" -> dubokuFilter.copy(subClass = v)
                    "year" -> dubokuFilter.copy(year = v); "lang" -> dubokuFilter.copy(lang = v)
                    "letter" -> dubokuFilter.copy(letter = v); else -> dubokuFilter
                }
                VodPortalType.KUBB -> kubbFilter = when (key) {
                    "region" -> kubbFilter.copy(region = v); "language" -> kubbFilter.copy(language = v)
                    "year" -> kubbFilter.copy(year = v); else -> kubbFilter
                }
                VodPortalType.XIAOBAO -> xiaobaoFilter = when (key) {
                    "type" -> xiaobaoFilter.copy(subType = v); "area" -> xiaobaoFilter.copy(area = v)
                    "year" -> xiaobaoFilter.copy(year = v); "letter" -> xiaobaoFilter.copy(letter = v)
                    else -> xiaobaoFilter
                }
                VodPortalType.NUNUYY -> nunuyyFilter = when (key) {
                    "genre" -> nunuyyFilter.copy(genre = v); "country" -> nunuyyFilter.copy(country = v)
                    "year" -> nunuyyFilter.copy(year = v); else -> nunuyyFilter
                }
                VodPortalType.HUARENOK -> huarenokFilter = when (key) {
                    "subtype" -> huarenokFilter.copy(subtype = v); "area" -> huarenokFilter.copy(area = v)
                    "year" -> huarenokFilter.copy(year = v); "lang" -> huarenokFilter.copy(lang = v)
                    else -> huarenokFilter
                }
                VodPortalType.KKYS20 -> kkys20Filter = kkys20Filter.copyWithKey(key, v)
                VodPortalType.GIRIGIRI -> girigiriFilter = girigiriFilter.copyWithKey(key, v)
                VodPortalType.KAZUMI -> kazumiFilter = kazumiFilter.copyWithKey(key, v)
                VodPortalType.XIFANACG -> xifanacgFilter = xifanacgFilter.copyWithKey(key, v)
            }
        }

        fun rebuildFilterBody(focusOption: Pair<String, String>? = null) {
            inner.removeAllViews()
            var focusTarget: View? = null
            for (grp in groups) {
                inner.addView(TextView(activity).apply {
                    text = grp.title
                    textSize = 13f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(t.textSecondary)
                    setPadding(0, dp(activity, 8), 0, dp(activity, 4))
                })
                val row = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
                val active = currentVal(grp.key)
                for (opt in grp.options) {
                    val chip = UiHelpers.makeChip(activity, opt.label, active == opt.value) {
                        setVal(grp.key, opt.value)
                        rebuildFilterBody(grp.key to opt.value)
                    }.apply {
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            marginEnd = dp(activity, 6)
                        }
                    }
                    row.addView(chip)
                    if (focusOption == (grp.key to opt.value)) focusTarget = chip
                }
                inner.addView(HorizontalScrollView(activity).apply {
                    isHorizontalScrollBarEnabled = false
                    addView(row)
                })
            }
            focusTarget?.requestFocus()
        }

        rebuildFilterBody()
        container.addView(ScrollView(activity).apply {
            isFocusable = false
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 300))
            addView(inner)
        })

        val btnRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(activity, 12), 0, 0)
        }
        btnRow.addView(UiHelpers.makeSecondaryButton(activity, "清除篩選") {
            resetFilters()
            dlg.dismiss()
            loadCategory(1)
        })
        btnRow.addView(UiHelpers.makeFocusableButton(activity, "套用篩選", selected = true) {
            dlg.dismiss()
            loadCategory(1)
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 10)
            }
        })
        container.addView(btnRow)
        dlg.show()
        dlg.window?.let { win ->
            val dm = activity.resources.displayMetrics
            win.setLayout(minOf((dm.widthPixels * 0.72f).toInt(), dp(activity, 740)), WindowManager.LayoutParams.WRAP_CONTENT)
        }
    }

    private fun reloadActiveMode(forceRefresh: Boolean = false) {
        when (mode) {
            BrowseMode.HOME -> loadHome(forceRefresh)
            BrowseMode.RECENT -> loadRecentUpdates(forceRefresh)
            BrowseMode.CATEGORY -> loadCategory(currentPage, forceRefresh)
            BrowseMode.SEARCH -> performSearch(searchQuery, currentPage, forceRefresh)
        }
    }

    private fun jumpToCategoryKey(catKey: String?) {
        if (catKey.isNullOrEmpty()) return
        val idx = when (portalType) {
            VodPortalType.DUBOKU -> DubokuCategories.all.indexOfFirst { it.id.toString() == catKey }
            VodPortalType.KUBB -> KubbCategories.all.indexOfFirst { it.id == catKey }
            VodPortalType.XIAOBAO -> XiaobaoCategories.all.indexOfFirst { it.typeId.toString() == catKey }
            VodPortalType.NUNUYY -> NunuyyCategories.all.indexOfFirst { it.typeSlug == catKey }
            VodPortalType.HUARENOK -> HuarenokCategories.all.indexOfFirst { it.typeId == catKey }
            VodPortalType.KKYS20 -> Kkys20Categories.all.indexOfFirst { it.typeId == catKey }
            VodPortalType.GIRIGIRI -> GirigiriCategories.all.indexOfFirst { it.typeId == catKey }
            VodPortalType.KAZUMI -> KazumiCategories.all.indexOfFirst { it.typeId == catKey }
            VodPortalType.XIFANACG -> XifanacgCategories.all.indexOfFirst { it.typeId == catKey }
        }
        if (idx >= 0) {
            selectedCatIndex = idx
            resetFilters()
            loadCategory(1, focusFirstItem = true)
        }
    }

    private fun loadHome(forceRefresh: Boolean = false, focusTabKey: String? = null) {
        mode = BrowseMode.HOME
        cancelGlobalSearch()
        lastErrorMessage = null
        renderNavStrip(focusTabKey)
        renderFilterStrip()
        val cached = homeCache
        if (!forceRefresh && cached != null) {
            homeSections = cached
            renderBody()
            return
        }
        emptyOrErrorView.visibility = View.GONE
        loadingView.visibility = View.VISIBLE
        scope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    when (portalType) {
                        VodPortalType.DUBOKU -> dubokuService.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.typeId?.toString(), s.items.map {
                                UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                            })
                        }
                        VodPortalType.KUBB -> kubbService.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.categoryId, s.items.map {
                                UnifiedVodCard(it.key, it.title, "", it.posterUrl, it.score, it.status, it.actors)
                            })
                        }
                        VodPortalType.XIAOBAO -> xiaobaoService.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.typeId?.toString(), s.items.map {
                                UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                            })
                        }
                        VodPortalType.NUNUYY -> nunuyyService.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.typeSlug, s.items.map {
                                UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                            })
                        }
                        VodPortalType.HUARENOK -> huarenokService.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.typeId, s.items.map {
                                UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                            })
                        }
                        VodPortalType.KKYS20 -> kkys20Service.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.typeId, s.items.map { it.toUnifiedCard() })
                        }
                        VodPortalType.GIRIGIRI -> girigiriService.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.typeId, s.items.map { it.toUnifiedCard() })
                        }
                        VodPortalType.KAZUMI -> kazumiService.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.typeId, s.items.map { it.toUnifiedCard() })
                        }
                        VodPortalType.XIFANACG -> xifanacgService.fetchHome().map { s ->
                            UnifiedHomeSection(s.title, s.typeId, s.items.map { it.toUnifiedCard() })
                        }
                    }
                }
            }
            loadingView.visibility = View.GONE
            val sections = res.getOrNull()
            if (sections != null && sections.isNotEmpty()) {
                lastErrorMessage = null
                homeCache = sections
                homeSections = sections
            } else {
                homeSections = emptyList()
                lastErrorMessage = if (res.isFailure) "無法連線至 ${portalType.title}，請檢查網路後重試" else "${portalType.title} 暫無首頁內容"
            }
            renderBody()
        }
    }

    private fun loadRecentUpdates(forceRefresh: Boolean = false, focusTabKey: String? = null) {
        mode = BrowseMode.RECENT
        cancelGlobalSearch()
        lastErrorMessage = null
        renderNavStrip(focusTabKey)
        renderFilterStrip()
        val cached = updatesCache
        if (!forceRefresh && cached != null) {
            homeSections = cached
            renderBody()
            return
        }
        emptyOrErrorView.visibility = View.GONE
        loadingView.visibility = View.VISIBLE
        scope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    when (portalType) {
                        VodPortalType.DUBOKU -> dubokuService.fetchRecentUpdates().map { s ->
                            UnifiedHomeSection(s.title, s.typeId?.toString(), s.items.map {
                                UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                            })
                        }
                        VodPortalType.XIAOBAO -> xiaobaoService.fetchRecentUpdates().map { s ->
                            UnifiedHomeSection(s.title, s.typeId?.toString(), s.items.map {
                                UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                            })
                        }
                        VodPortalType.KUBB, VodPortalType.NUNUYY, VodPortalType.HUARENOK, VodPortalType.KKYS20, VodPortalType.GIRIGIRI, VodPortalType.KAZUMI, VodPortalType.XIFANACG -> emptyList()
                    }
                }
            }
            loadingView.visibility = View.GONE
            val sections = res.getOrNull()
            if (sections != null && sections.isNotEmpty()) {
                lastErrorMessage = null
                updatesCache = sections
                homeSections = sections
            } else {
                homeSections = emptyList()
                lastErrorMessage = if (res.isFailure) "無法載入最近更新，請檢查網路後重試" else "暫無最近更新內容"
            }
            renderBody()
        }
    }

    private fun categoryCacheKey(page: Int): String = when (portalType) {
        VodPortalType.DUBOKU -> "dbku:${DubokuCategories.all[selectedCatIndex].id}:${dubokuFilter.cacheSignature}:$page"
        VodPortalType.KUBB -> "kubb:${KubbCategories.all[selectedCatIndex].id}:${kubbFilter.cacheSignature}:$page"
        VodPortalType.XIAOBAO -> "xbtv:${XiaobaoCategories.all[selectedCatIndex].typeId}:${xiaobaoFilter.cacheSignature}:$page"
        VodPortalType.NUNUYY -> "nnvod:${NunuyyCategories.all[selectedCatIndex].typeSlug}:${nunuyyFilter.cacheSignature}:$page"
        VodPortalType.HUARENOK -> "hrok:${HuarenokCategories.all[selectedCatIndex].typeId}:${huarenokFilter.cacheSignature}:$page"
        VodPortalType.KKYS20 -> "kkys:${Kkys20Categories.all[selectedCatIndex].typeId}:${kkys20Filter.cacheSignature}:$page"
        VodPortalType.GIRIGIRI -> "giri:${GirigiriCategories.all[selectedCatIndex].typeId}:${girigiriFilter.cacheSignature}:$page"
        VodPortalType.KAZUMI -> "kzmi:${KazumiCategories.all[selectedCatIndex].typeId}:${kazumiFilter.cacheSignature}:$page"
        VodPortalType.XIFANACG -> "xfan:${XifanacgCategories.all[selectedCatIndex].typeId}:${xifanacgFilter.cacheSignature}:$page"
    }

    private fun loadCategory(
        page: Int,
        forceRefresh: Boolean = false,
        focusTabKey: String? = null,
        focusFilterKey: String? = null,
        focusFirstItem: Boolean = false
    ) {
        mode = BrowseMode.CATEGORY
        cancelGlobalSearch()
        currentPage = page
        lastErrorMessage = null
        renderNavStrip(focusTabKey)
        renderFilterStrip(focusFilterKey)
        val key = categoryCacheKey(page)
        val cached = pageCache[key]
        if (!forceRefresh && cached != null) {
            gridItems = cached.items
            currentPage = cached.currentPage
            totalPages = cached.totalPages
            if (cached.filterGroups.isNotEmpty()) availableFilterGroups = cached.filterGroups
            renderBody(scrollToTop = focusFirstItem, focusFirstGridItem = focusFirstItem)
            return
        }

        emptyOrErrorView.visibility = View.GONE
        loadingView.visibility = View.VISIBLE
        scope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    when (portalType) {
                        VodPortalType.DUBOKU -> {
                            val cat = DubokuCategories.all[selectedCatIndex]
                            val r = dubokuService.fetchCategory(cat.id, page, dubokuFilter)
                            val fg = r.filterGroups.map { g ->
                                UnifiedFilterGroup(g.title, g.key, g.options.map { UnifiedFilterOption(it.label, it.value) })
                            }
                            CachedPagePayload(
                                r.items.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) },
                                r.currentPage,
                                r.totalPages,
                                fg
                            )
                        }
                        VodPortalType.KUBB -> {
                            val cat = KubbCategories.all[selectedCatIndex]
                            val r = kubbService.fetchCategory(cat, page, kubbFilter)
                            CachedPagePayload(
                                r.items.map { UnifiedVodCard(it.key, it.title, "", it.posterUrl, it.score, it.status, it.actors) },
                                r.currentPage,
                                r.totalPages,
                                availableFilterGroups
                            )
                        }
                        VodPortalType.XIAOBAO -> {
                            val cat = XiaobaoCategories.all[selectedCatIndex]
                            val r = xiaobaoService.fetchCategory(cat.typeId, page, xiaobaoFilter)
                            val fg = r.filterGroups.map { g ->
                                UnifiedFilterGroup(g.title, g.key, g.options.map { UnifiedFilterOption(it.label, it.value) })
                            }
                            CachedPagePayload(
                                r.items.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) },
                                r.currentPage,
                                r.totalPages,
                                fg
                            )
                        }
                        VodPortalType.NUNUYY -> {
                            val cat = NunuyyCategories.all[selectedCatIndex]
                            val r = nunuyyService.fetchCategory(cat.typeSlug, page, nunuyyFilter)
                            val fg = r.filterGroups.map { g ->
                                UnifiedFilterGroup(g.title, g.key, g.options.map { UnifiedFilterOption(it.label, it.value) })
                            }
                            CachedPagePayload(
                                r.items.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) },
                                r.currentPage,
                                r.totalPages,
                                fg
                            )
                        }
                        VodPortalType.HUARENOK -> {
                            val cat = HuarenokCategories.all[selectedCatIndex]
                            val r = huarenokService.fetchCategory(cat.typeId, page, huarenokFilter)
                            val fg = r.filterGroups.map { g ->
                                UnifiedFilterGroup(g.title, g.key, g.options.map { UnifiedFilterOption(it.label, it.value) })
                            }
                            CachedPagePayload(
                                r.items.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) },
                                r.currentPage,
                                r.totalPages,
                                fg
                            )
                        }
                        VodPortalType.KKYS20 -> {
                            val cat = Kkys20Categories.all[selectedCatIndex]
                            val r = kkys20Service.fetchCategory(cat.typeId, page, kkys20Filter)
                            val fg = r.filterGroups.map { g ->
                                UnifiedFilterGroup(g.title, g.key, g.options.map { UnifiedFilterOption(it.label, it.value) })
                            }
                            CachedPagePayload(
                                r.items.map { it.toUnifiedCard() },
                                r.currentPage,
                                r.totalPages,
                                fg
                            )
                        }
                        VodPortalType.GIRIGIRI -> {
                            val cat = GirigiriCategories.all[selectedCatIndex]
                            val r = girigiriService.fetchCategory(cat.typeId, page, girigiriFilter)
                            CachedPagePayload(
                                r.items.map { it.toUnifiedCard() },
                                r.currentPage,
                                r.totalPages,
                                r.filterGroups.map { it.toUnified() }
                            )
                        }
                        VodPortalType.KAZUMI -> {
                            val cat = KazumiCategories.all[selectedCatIndex]
                            val r = kazumiService.fetchCategory(cat.typeId, page, kazumiFilter)
                            CachedPagePayload(
                                r.items.map { it.toUnifiedCard() },
                                r.currentPage,
                                r.totalPages,
                                r.filterGroups.map { it.toUnified() }
                            )
                        }
                        VodPortalType.XIFANACG -> {
                            val cat = XifanacgCategories.all[selectedCatIndex]
                            val r = xifanacgService.fetchCategory(cat.typeId, page, xifanacgFilter)
                            CachedPagePayload(
                                r.items.map { it.toUnifiedCard() },
                                r.currentPage,
                                r.totalPages,
                                r.filterGroups.map { it.toUnified() }
                            )
                        }
                    }
                }
            }
            loadingView.visibility = View.GONE
            val payload = res.getOrNull()
            if (payload != null) {
                pageCache[key] = payload
                gridItems = payload.items
                currentPage = payload.currentPage
                totalPages = payload.totalPages
                if (payload.filterGroups.isNotEmpty()) availableFilterGroups = payload.filterGroups
                lastErrorMessage = if (payload.items.isEmpty()) "此篩選條件目前沒有符合的影片" else null
                renderBody(scrollToTop = true, focusFirstGridItem = focusFirstItem)
            } else {
                gridItems = emptyList()
                lastErrorMessage = "載入分類失敗，請檢查網路後重試"
                renderBody()
            }
        }
    }

    private fun performSearch(query: String, page: Int, forceRefresh: Boolean = false, focusFirstItem: Boolean = false) {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return
        searchQuery = trimmed
        SearchHistoryManager.addQuery(trimmed)
        updateBadges()

        mode = BrowseMode.SEARCH
        currentPage = page
        lastErrorMessage = null
        renderNavStrip()
        renderFilterStrip()
        if (SettingsManager.globalSearchEnabled) {
            if (page == 1 || globalSearchGroups.isEmpty() || forceRefresh) {
                runGlobalSearch(trimmed)
            }
        } else {
            cancelGlobalSearch()
        }
        val key = "search:${portalType.id}:$trimmed:$page"
        val cached = pageCache[key]
        if (!forceRefresh && cached != null) {
            gridItems = cached.items
            currentPage = cached.currentPage
            totalPages = cached.totalPages
            renderBody(scrollToTop = true, focusFirstGridItem = focusFirstItem)
            return
        }

        emptyOrErrorView.visibility = View.GONE
        if (!SettingsManager.globalSearchEnabled) {
            loadingView.visibility = View.VISIBLE
        } else {
            loadingView.visibility = View.GONE
            gridItems = emptyList()
            renderBody(scrollToTop = true)
        }
        scope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    when (portalType) {
                        VodPortalType.DUBOKU -> {
                            val r = dubokuService.search(trimmed, page)
                            CachedPagePayload(r.items.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) }, r.currentPage, r.totalPages, emptyList())
                        }
                        VodPortalType.KUBB -> {
                            val r = kubbService.search(trimmed, page)
                            CachedPagePayload(r.items.map { UnifiedVodCard(it.key, it.title, "", it.posterUrl, it.score, it.status, it.actors) }, r.currentPage, r.totalPages, emptyList())
                        }
                        VodPortalType.XIAOBAO -> {
                            val r = xiaobaoService.search(trimmed, page)
                            CachedPagePayload(r.items.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) }, r.currentPage, r.totalPages, emptyList())
                        }
                        VodPortalType.NUNUYY -> {
                            val r = nunuyyService.search(trimmed, page)
                            CachedPagePayload(r.items.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) }, r.currentPage, r.totalPages, emptyList())
                        }
                        VodPortalType.HUARENOK -> {
                            val r = huarenokService.search(trimmed, page)
                            CachedPagePayload(r.items.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) }, r.currentPage, r.totalPages, emptyList())
                        }
                        VodPortalType.KKYS20 -> {
                            val r = kkys20Service.search(trimmed, page)
                            CachedPagePayload(r.items.map { it.toUnifiedCard() }, r.currentPage, r.totalPages, emptyList())
                        }
                        VodPortalType.GIRIGIRI -> {
                            val r = girigiriService.search(trimmed, page)
                            CachedPagePayload(r.items.map { it.toUnifiedCard() }, r.currentPage, r.totalPages, emptyList())
                        }
                        VodPortalType.KAZUMI -> {
                            val r = kazumiService.search(trimmed, page)
                            CachedPagePayload(r.items.map { it.toUnifiedCard() }, r.currentPage, r.totalPages, emptyList())
                        }
                        VodPortalType.XIFANACG -> {
                            val r = xifanacgService.search(trimmed, page)
                            CachedPagePayload(r.items.map { it.toUnifiedCard() }, r.currentPage, r.totalPages, emptyList())
                        }
                    }
                }
            }
            loadingView.visibility = View.GONE
            val payload = res.getOrNull()
            if (payload != null) {
                pageCache[key] = payload
                gridItems = payload.items
                currentPage = payload.currentPage
                totalPages = payload.totalPages
                lastErrorMessage = if (payload.items.isEmpty()) "找不到與「$trimmed」相關的影片" else null
                renderBody(scrollToTop = true, focusFirstGridItem = focusFirstItem)
            } else {
                gridItems = emptyList()
                lastErrorMessage = "搜尋失敗，請檢查網路後重試"
                renderBody()
            }
        }
    }

    private fun renderBody(scrollToTop: Boolean = false, focusFirstGridItem: Boolean = false) {
        val t = SettingsManager.activeTheme
        if (mode == BrowseMode.HOME || mode == BrowseMode.RECENT) {
            searchScroll.visibility = View.GONE
            gridRecycler.visibility = View.GONE
            paginationBar.visibility = View.GONE
            if (homeSections.isEmpty()) {
                homeScroll.visibility = View.GONE
                emptyOrErrorText.text = lastErrorMessage ?: "暫無內容"
                emptyHomeBtn.visibility = if (mode == BrowseMode.HOME) View.GONE else View.VISIBLE
                emptyOrErrorView.visibility = View.VISIBLE
                emptyRetryBtn.post { emptyRetryBtn.requestFocus() }
                return
            }
            emptyOrErrorView.visibility = View.GONE
            homeScroll.visibility = View.VISIBLE
            homeContainer.removeAllViews()
            for (sec in homeSections) {
                val headRow = LinearLayout(activity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(0, dp(activity, 10), 0, dp(activity, 6))
                }
                headRow.addView(TextView(activity).apply {
                    text = sec.title
                    textSize = 16f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(t.textPrimary)
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                })
                if (!sec.categoryKey.isNullOrEmpty()) {
                    headRow.addView(UiHelpers.makeSecondaryButton(activity, "查看更多 ›") {
                        jumpToCategoryKey(sec.categoryKey)
                    })
                }
                homeContainer.addView(headRow)

                val rowRecycler = RecyclerView(activity).apply {
                    layoutManager = LinearLayoutManager(activity, LinearLayoutManager.HORIZONTAL, false)
                    adapter = VodRowAdapter(sec.items)
                    clipToPadding = false
                    setPadding(dp(activity, 4), dp(activity, 2), dp(activity, 4), dp(activity, 2))
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 218))
                }
                homeContainer.addView(rowRecycler)
            }
        } else if (mode == BrowseMode.SEARCH && SettingsManager.globalSearchEnabled && searchQuery.isNotEmpty()) {
            homeScroll.visibility = View.GONE
            gridRecycler.visibility = View.GONE
            emptyOrErrorView.visibility = View.GONE
            searchScroll.visibility = View.VISIBLE
            searchScrollContainer.removeAllViews()

            if (gridItems.isNotEmpty()) {
                searchScrollContainer.addView(TextView(activity).apply {
                    text = "${portalType.emoji} ${portalType.title} 搜尋結果 (${gridItems.size})"
                    textSize = 16f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(t.textPrimary)
                    setPadding(0, dp(activity, 10), 0, dp(activity, 6))
                })
                val currentRowRecycler = RecyclerView(activity).apply {
                    layoutManager = LinearLayoutManager(activity, LinearLayoutManager.HORIZONTAL, false)
                    adapter = VodRowAdapter(gridItems)
                    clipToPadding = false
                    setPadding(dp(activity, 4), dp(activity, 2), dp(activity, 4), dp(activity, 2))
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 218))
                }
                searchScrollContainer.addView(currentRowRecycler)
                if (focusFirstGridItem) {
                    currentRowRecycler.post {
                        currentRowRecycler.findViewHolderForAdapterPosition(0)?.itemView?.requestFocus()
                    }
                }
                paginationBar.visibility = if (totalPages > 1) View.VISIBLE else View.GONE
                if (totalPages > 1) renderPagination()
            } else {
                paginationBar.visibility = View.GONE
                val hasGlobalPendingOrItems = globalSearchGroups.any {
                    it.status == GlobalSearchStatus.LOADING || it.items.isNotEmpty()
                }
                if (lastErrorMessage != null || !hasGlobalPendingOrItems) {
                    searchScrollContainer.addView(TextView(activity).apply {
                        text = lastErrorMessage ?: "找不到與「$searchQuery」相關的影片"
                        textSize = 14f
                        setTextColor(t.textSecondary)
                        gravity = Gravity.CENTER
                        setPadding(dp(activity, 16), dp(activity, 16), dp(activity, 16), dp(activity, 16))
                        background = TvDrawables.pill(t.surfaceSecondary, t.borderSeparator, dpf(activity, 12f))
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            topMargin = dp(activity, 8)
                        }
                    })
                }
            }

            (globalSearchSection.root.parent as? ViewGroup)?.removeView(globalSearchSection.root)
            searchScrollContainer.addView(globalSearchSection.root)
            globalSearchSection.update(searchQuery, globalSearchGroups, forceRebuildRows = true)
            if (scrollToTop) {
                searchScroll.scrollTo(0, 0)
            }
        } else {
            homeScroll.visibility = View.GONE
            searchScroll.visibility = View.GONE
            if (gridItems.isEmpty()) {
                gridRecycler.visibility = View.GONE
                paginationBar.visibility = View.GONE
                emptyOrErrorText.text = lastErrorMessage ?: "暫無符合條件的影片"
                emptyHomeBtn.visibility = View.VISIBLE
                emptyOrErrorView.visibility = View.VISIBLE
                emptyRetryBtn.post { emptyRetryBtn.requestFocus() }
                return
            }
            emptyOrErrorView.visibility = View.GONE
            gridRecycler.visibility = View.VISIBLE
            paginationBar.visibility = View.VISIBLE
            gridAdapter.submit(gridItems)
            if (scrollToTop) {
                gridRecycler.scrollToPosition(0)
            }
            if (focusFirstGridItem) {
                gridRecycler.post {
                    gridRecycler.findViewHolderForAdapterPosition(0)?.itemView?.requestFocus()
                }
            }
            renderPagination()
        }
    }

    private fun renderPagination() {
        paginationBar.removeAllViews()
        val effTotal = totalPages.coerceAtLeast(1)
        val start = (currentPage - 2).coerceIn(1, (effTotal - 4).coerceAtLeast(1))
        val end = (start + 4).coerceAtMost(effTotal)

        if (currentPage > 1) {
            paginationBar.addView(UiHelpers.makeSecondaryButton(activity, "‹ 上一頁") {
                if (mode == BrowseMode.SEARCH) {
                    performSearch(searchQuery, currentPage - 1, focusFirstItem = true)
                } else {
                    loadCategory(currentPage - 1, focusFirstItem = true)
                }
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 6)
                }
            })
        }
        for (p in start..end) {
            paginationBar.addView(UiHelpers.makeFocusableButton(activity, "$p", selected = p == currentPage, compact = true) {
                if (p != currentPage) {
                    if (mode == BrowseMode.SEARCH) {
                        performSearch(searchQuery, p, focusFirstItem = true)
                    } else {
                        loadCategory(p, focusFirstItem = true)
                    }
                }
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 6)
                }
            })
        }
        if (currentPage < effTotal) {
            paginationBar.addView(UiHelpers.makeSecondaryButton(activity, "下一頁 ›") {
                if (mode == BrowseMode.SEARCH) {
                    performSearch(searchQuery, currentPage + 1, focusFirstItem = true)
                } else {
                    loadCategory(currentPage + 1, focusFirstItem = true)
                }
            })
        }
    }

    private fun createVodCardView(horizontal: Boolean): Triple<LinearLayout, ImageView, Pair<TextView, TextView>> {
        val t = SettingsManager.activeTheme
        val card = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(activity, 8), dp(activity, 8), dp(activity, 8), dp(activity, 8))
            background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 12f))
            isFocusable = true
            isFocusableInTouchMode = false
            isClickable = true
            layoutParams = if (horizontal) {
                RecyclerView.LayoutParams(dp(activity, 140), ViewGroup.LayoutParams.MATCH_PARENT).apply {
                    marginEnd = dp(activity, 10)
                }
            } else {
                RecyclerView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    setMargins(dp(activity, 5), dp(activity, 5), dp(activity, 5), dp(activity, 5))
                }
            }
        }
        UiHelpers.attachFocusScale(card, 1.03f)
        val poster = ImageView(activity).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            setBackgroundColor(t.surfaceSunken)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, if (horizontal) 140 else 155))
        }
        val title = TextView(activity).apply {
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setPadding(0, dp(activity, 5), 0, dp(activity, 2))
        }
        val sub = TextView(activity).apply {
            textSize = 11f
            setTextColor(t.accentForeground)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        card.addView(poster)
        card.addView(title)
        card.addView(sub)
        return Triple(card, poster, title to sub)
    }

    private inner class VodGridAdapter : RecyclerView.Adapter<VodGridAdapter.VH>() {
        private var list: List<UnifiedVodCard> = emptyList()
        fun submit(items: List<UnifiedVodCard>) {
            list = items
            notifyDataSetChanged()
        }
        fun indexOfId(id: String): Int = list.indexOfFirst { it.id == id }
        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            val (c, img, texts) = createVodCardView(false)
            return VH(c, img, texts.first, texts.second)
        }
        override fun getItemCount(): Int = list.size
        override fun onBindViewHolder(holder: VH, position: Int) {
            val item = list[position]
            val t = SettingsManager.activeTheme
            holder.card.background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 12f))
            holder.title.setTextColor(t.textPrimary)
            holder.sub.setTextColor(t.accentForeground)
            UiHelpers.attachFocusScale(holder.card, 1.03f) { hasFocus ->
                if (hasFocus) lastFocusedVodId = item.id
            }
            holder.title.text = item.title
            holder.sub.text = listOf(item.status, item.score).filter { it.isNotEmpty() }.joinToString(" · ").ifEmpty { portalType.title }
            ImageLoader.load(holder.poster, item.posterUrl, reqWidth = 240, reqHeight = 320)
            holder.card.setOnClickListener {
                lastFocusedVodId = item.id
                onOpenDetail(item)
            }
        }
        inner class VH(val card: LinearLayout, val poster: ImageView, val title: TextView, val sub: TextView) : RecyclerView.ViewHolder(card)
    }

    private inner class VodRowAdapter(private val items: List<UnifiedVodCard>) : RecyclerView.Adapter<VodRowAdapter.VH>() {
        fun indexOfId(id: String): Int = items.indexOfFirst { it.id == id }
        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            val (c, img, texts) = createVodCardView(true)
            return VH(c, img, texts.first, texts.second)
        }
        override fun getItemCount(): Int = items.size
        override fun onBindViewHolder(holder: VH, position: Int) {
            val item = items[position]
            val t = SettingsManager.activeTheme
            holder.card.background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 12f))
            holder.title.setTextColor(t.textPrimary)
            holder.sub.setTextColor(t.accentForeground)
            UiHelpers.attachFocusScale(holder.card, 1.03f) { hasFocus ->
                if (hasFocus) lastFocusedVodId = item.id
            }
            holder.title.text = item.title
            holder.sub.text = item.status.ifEmpty { item.score }.ifEmpty { portalType.title }
            ImageLoader.load(holder.poster, item.posterUrl, reqWidth = 220, reqHeight = 300)
            holder.card.setOnClickListener {
                lastFocusedVodId = item.id
                onOpenDetail(item)
            }
        }
        inner class VH(val card: LinearLayout, val poster: ImageView, val title: TextView, val sub: TextView) : RecyclerView.ViewHolder(card)
    }
}

class VodDetailView(
    private val activity: Activity,
    private val scope: CoroutineScope,
    private val portalType: VodPortalType,
    private val card: UnifiedVodCard,
    private val onBack: () -> Unit,
    private val onOpenRelated: (UnifiedVodCard) -> Unit,
    private val onPlayEpisode: (CatalogEpisode, Int, List<CatalogEpisode>) -> Unit
) {
    val root = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    private var detail: UnifiedVodDetail? = null
    private var selectedGroupIdx = 0
    private var isReversedOrder = false
    private var isOverviewExpanded = false
    private var lastDetailError = false

    private lateinit var loadingView: LinearLayout
    private lateinit var detailBackBtn: TextView
    private lateinit var scrollContent: LinearLayout
    private lateinit var playPrimaryBtn: TextView
    private lateinit var favBtn: TextView
    private lateinit var sourceTabRow: LinearLayout
    private lateinit var episodeSortRow: LinearLayout
    private lateinit var episodeGrid: LinearLayout

    private var lastDownloadedPartLabels: Set<String>? = null
    private val episodePartButtons = mutableMapOf<Int, TextView>()
    private val favHistoryListener: () -> Unit = { activity.runOnUiThread { refreshEpisodesAndFav() } }
    private val downloadListener: () -> Unit = { activity.runOnUiThread { onDownloadsChanged() } }

    init {
        buildSkeleton()
        FavoritesManager.addListener(favHistoryListener)
        PlaybackHistoryManager.addListener(favHistoryListener)
        DownloadManager.addListener(downloadListener)
        loadDetail()
    }

    fun requestInitialFocus() {
        root.post {
            if (::playPrimaryBtn.isInitialized) {
                playPrimaryBtn.requestFocus()
            }
        }
    }

    fun destroy() {
        FavoritesManager.removeListener(favHistoryListener)
        PlaybackHistoryManager.removeListener(favHistoryListener)
        DownloadManager.removeListener(downloadListener)
    }

    fun rebuildTheme() {
        root.removeAllViews()
        buildSkeleton()
        detail?.let { renderDetail(it) }
    }

    private fun buildSkeleton() {
        val t = SettingsManager.activeTheme
        root.setBackgroundColor(t.canvas)
        root.setPadding(dp(activity, 24), dp(activity, 14), dp(activity, 24), dp(activity, 12))

        val topBar = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, dp(activity, 10))
        }
        detailBackBtn = UiHelpers.makeSecondaryButton(activity, "← 返回") { onBack() }
        topBar.addView(detailBackBtn)
        topBar.addView(TextView(activity).apply {
            text = "${portalType.emoji} ${card.title}"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setPadding(dp(activity, 12), 0, dp(activity, 12), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        root.addView(topBar)

        val frame = FrameLayout(activity).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        scrollContent = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        loadingView = UiHelpers.makeCenteredLoadingView(activity, "正在載入影片詳情...")
        frame.addView(ScrollView(activity).apply {
            isFocusable = false
            addView(scrollContent)
        })
        frame.addView(loadingView)
        root.addView(frame)
    }

    private fun loadDetail() {
        lastDetailError = false
        lastDownloadedPartLabels = null
        loadingView.visibility = View.VISIBLE
        scrollContent.removeAllViews()
        scope.launch {
            val loaded = withContext(Dispatchers.IO) {
                runCatching {
                    when (portalType) {
                        VodPortalType.DUBOKU -> DubokuService().fetchDetail(card.detailUrl.ifEmpty { card.id }).toUnified()
                        VodPortalType.KUBB -> KubbService().fetchDetail(card.id).toUnified()
                        VodPortalType.XIAOBAO -> XiaobaoService().fetchDetail(card.detailUrl.ifEmpty { card.id }).toUnified()
                        VodPortalType.NUNUYY -> NunuyyService().fetchDetail(card.detailUrl.ifEmpty { card.id }).toUnified()
                        VodPortalType.HUARENOK -> HuarenokService().fetchDetail(card.detailUrl.ifEmpty { card.id }).toUnified()
                        VodPortalType.KKYS20 -> Kkys20Service().fetchDetail(card.detailUrl.ifEmpty { card.id }).toUnified()
                        VodPortalType.GIRIGIRI -> GirigiriService().fetchDetail(card.detailUrl.ifEmpty { card.id }).toUnified()
                        VodPortalType.KAZUMI -> KazumiService().fetchDetail(card.detailUrl.ifEmpty { card.id }).toUnified()
                        VodPortalType.XIFANACG -> XifanacgService().fetchDetail(card.detailUrl.ifEmpty { card.id }).toUnified()
                    }
                }.getOrNull()
            }
            loadingView.visibility = View.GONE
            if (loaded == null) {
                lastDetailError = true
                renderDetailError()
                return@launch
            }
            detail = loaded
            if (portalType == VodPortalType.KKYS20 && loaded.sourceGroups.isNotEmpty()) {
                val preferredLine = Regex("""^[蓝藍]光\s*1$""")
                val preferredIdx = loaded.sourceGroups.indexOfFirst { preferredLine.matches(it.name.trim()) }
                selectedGroupIdx = if (preferredIdx >= 0) {
                    preferredIdx
                } else {
                    loaded.sourceGroups.indexOfFirst { group ->
                        val hint = group.name.lowercase()
                        !hint.contains("4k") && !hint.contains("app")
                    }.coerceAtLeast(0)
                }
            }
            renderDetail(loaded)
        }
    }

    private fun renderDetailError() {
        val t = SettingsManager.activeTheme
        scrollContent.removeAllViews()
        val box = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(activity, 24), dp(activity, 64), dp(activity, 24), dp(activity, 64))
        }
        box.addView(TextView(activity).apply {
            text = "載入「${card.title}」詳情失敗，請檢查網路連線"
            textSize = 16f
            setTextColor(t.textSecondary)
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(activity, 14))
        })
        val retryBtn = UiHelpers.makeFocusableButton(activity, "↻ 重新載入", selected = true) {
            loadDetail()
        }
        box.addView(retryBtn)
        scrollContent.addView(box)
        retryBtn.post { retryBtn.requestFocus() }
    }

    private fun buildCatalogEpisode(d: UnifiedVodDetail, groupIdx: Int): CatalogEpisode {
        val grp = d.sourceGroups.getOrNull(groupIdx)
        val parts = grp?.episodes?.map { ep ->
            val fullUrl = when (portalType) {
                VodPortalType.DUBOKU -> DubokuService.playUrl(ep.playPath)
                VodPortalType.KUBB -> KubbService.playUrl(ep.playPath)
                VodPortalType.XIAOBAO -> XiaobaoService.playUrl(ep.playPath)
                VodPortalType.NUNUYY -> NunuyyService.playUrl(ep.playPath)
                VodPortalType.HUARENOK -> HuarenokService.playUrl(ep.playPath)
                VodPortalType.KKYS20 -> Kkys20Service.playUrl(ep.playPath)
                VodPortalType.GIRIGIRI -> GirigiriService.playUrl(ep.playPath)
                VodPortalType.KAZUMI -> KazumiService.playUrl(ep.playPath)
                VodPortalType.XIFANACG -> XifanacgService.playUrl(ep.playPath)
            }
            CatalogPart(
                label = ep.label,
                url = fullUrl,
                streamUrl = if ((portalType == VodPortalType.GIRIGIRI || portalType == VodPortalType.KAZUMI) && fullUrl.startsWith("http")) fullUrl else "",
                title = "${d.title} - ${ep.label}"
            )
        } ?: emptyList()

        val showId = when (portalType) {
            VodPortalType.DUBOKU -> "dbku"
            VodPortalType.KUBB -> "kubb"
            VodPortalType.XIAOBAO -> "xiaobao"
            VodPortalType.NUNUYY -> "nunuyy"
            VodPortalType.HUARENOK -> "huarenok"
            VodPortalType.KKYS20 -> "kkys20"
            VodPortalType.GIRIGIRI -> "girigiri"
            VodPortalType.KAZUMI -> "kazumi"
            VodPortalType.XIFANACG -> "xifanacg"
        }
        return CatalogEpisode(
            id = "${portalType.idPrefix}${d.id}",
            title = d.title,
            date = d.year,
            url = card.detailUrl.ifEmpty { d.id },
            showId = showId,
            showName = portalType.title,
            overview = d.overview,
            poster = d.posterUrl.ifEmpty { card.posterUrl },
            parts = parts
        )
    }

    private fun renderDetail(d: UnifiedVodDetail) {
        val t = SettingsManager.activeTheme
        scrollContent.removeAllViews()

        val headerRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, 0, 0, dp(activity, 14))
        }
        val posterImg = ImageView(activity).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            setBackgroundColor(t.surfaceSunken)
            layoutParams = LinearLayout.LayoutParams(dp(activity, 140), dp(activity, 196))
        }
        ImageLoader.load(posterImg, d.posterUrl.ifEmpty { card.posterUrl }, reqWidth = 280, reqHeight = 390)
        headerRow.addView(posterImg)

        val metaCol = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(activity, 16), 0, 0, 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        metaCol.addView(TextView(activity).apply {
            text = d.title
            textSize = 22f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
        })
        val infoLine = listOf(d.score.takeIf { it.isNotEmpty() }?.let { "★ $it" }, d.categoryName, d.region, d.year, d.updatedAt)
            .filterNotNull()
            .filter { it.isNotEmpty() }
            .joinToString(" · ")
        if (infoLine.isNotEmpty()) {
            metaCol.addView(TextView(activity).apply {
                text = infoLine
                textSize = 13f
                setTextColor(t.accentForeground)
                setPadding(0, dp(activity, 4), 0, dp(activity, 4))
            })
        }
        if (d.director.isNotEmpty()) {
            metaCol.addView(TextView(activity).apply {
                text = "導演：${d.director}"
                textSize = 12f
                setTextColor(t.textSecondary)
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            })
        }
        if (d.actors.isNotEmpty()) {
            metaCol.addView(TextView(activity).apply {
                text = "主演：${d.actors}"
                textSize = 12f
                setTextColor(t.textSecondary)
                maxLines = 2
            })
        }
        if (d.overview.isNotEmpty()) {
            val overviewTxt = TextView(activity).apply {
                text = d.overview
                textSize = 13f
                setTextColor(t.textSecondary)
                maxLines = if (isOverviewExpanded) Int.MAX_VALUE else 3
                ellipsize = TextUtils.TruncateAt.END
                setPadding(0, dp(activity, 6), 0, dp(activity, 6))
            }
            metaCol.addView(overviewTxt)
            if (d.overview.length > 75) {
                lateinit var toggleOverviewBtn: TextView
                toggleOverviewBtn = UiHelpers.makeSecondaryButton(
                    activity,
                    if (isOverviewExpanded) "收合簡介 ▴" else "展開完整簡介 ▾"
                ) {
                    isOverviewExpanded = !isOverviewExpanded
                    overviewTxt.maxLines = if (isOverviewExpanded) Int.MAX_VALUE else 3
                    overviewTxt.ellipsize = if (isOverviewExpanded) null else TextUtils.TruncateAt.END
                    toggleOverviewBtn.text = if (isOverviewExpanded) "收合簡介 ▴" else "展開完整簡介 ▾"
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 8)
                    }
                }
                metaCol.addView(toggleOverviewBtn)
            }
        }

        val ctaRow = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
        val epModel = buildCatalogEpisode(d, selectedGroupIdx)
        val recModels = buildRecommendationEpisodes(d)
        playPrimaryBtn = UiHelpers.makeFocusableButton(activity, "▶ 立即播放 / 續播", selected = true) {
            if (epModel.parts.isEmpty()) {
                Toast.makeText(activity, "暫無可播放劇集", Toast.LENGTH_SHORT).show()
            } else {
                onPlayEpisode(epModel, UiHelpers.resolveSmartResumePartIndex(epModel), recModels)
            }
        }
        favBtn = UiHelpers.makeSecondaryButton(activity, if (FavoritesManager.isFavorite(epModel.id)) "♥ 已收藏" else "♡ 收藏") {
            FavoritesManager.toggleFavorite(buildCatalogEpisode(d, selectedGroupIdx))
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 8)
            }
        }
        val downloadBtn = UiHelpers.makeSecondaryButton(activity, "⬇ 離線下載") {
            Dialogs.showDownloadPickerDialog(activity, buildCatalogEpisode(d, selectedGroupIdx))
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 8)
            }
        }
        val shareBtn = UiHelpers.makeSecondaryButton(activity, "分享") {
            Dialogs.showShareDialog(activity, buildCatalogEpisode(d, selectedGroupIdx), 0)
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 8)
            }
        }
        ctaRow.addView(playPrimaryBtn)
        ctaRow.addView(favBtn)
        ctaRow.addView(downloadBtn)
        ctaRow.addView(shareBtn)
        metaCol.addView(ctaRow)
        headerRow.addView(metaCol)
        scrollContent.addView(headerRow)

        sourceTabRow = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
        scrollContent.addView(HorizontalScrollView(activity).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(activity, 10)
            }
            addView(sourceTabRow)
        })

        episodeSortRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(activity, 8)
            }
        }
        scrollContent.addView(episodeSortRow)

        episodeGrid = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        scrollContent.addView(episodeGrid)
        refreshEpisodesAndFav()

        if (d.relatedItems.isNotEmpty()) {
            scrollContent.addView(TextView(activity).apply {
                text = d.relatedTitle.ifEmpty { "相關推薦" }
                textSize = 16f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
                setPadding(0, dp(activity, 16), 0, dp(activity, 8))
            })
            val relRow = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
            for (rel in d.relatedItems.take(12)) {
                val itemCard = LinearLayout(activity).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(dp(activity, 8), dp(activity, 8), dp(activity, 8), dp(activity, 8))
                    background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 10f))
                    isFocusable = true
                    isClickable = true
                    layoutParams = LinearLayout.LayoutParams(dp(activity, 125), ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginEnd = dp(activity, 8)
                    }
                    val img = ImageView(activity).apply {
                        scaleType = ImageView.ScaleType.CENTER_CROP
                        setBackgroundColor(t.surfaceSunken)
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 140))
                    }
                    ImageLoader.load(img, rel.posterUrl, reqWidth = 200, reqHeight = 280)
                    addView(img)
                    addView(TextView(activity).apply {
                        text = rel.title
                        textSize = 12f
                        setTextColor(t.textPrimary)
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                        setPadding(0, dp(activity, 4), 0, 0)
                    })
                    setOnClickListener { onOpenRelated(rel) }
                }
                UiHelpers.attachFocusScale(itemCard, 1.03f)
                relRow.addView(itemCard)
            }
            scrollContent.addView(HorizontalScrollView(activity).apply {
                isHorizontalScrollBarEnabled = false
                addView(relRow)
            })
        }

        playPrimaryBtn.post { playPrimaryBtn.requestFocus() }
    }

    private fun onDownloadsChanged() {
        val d = detail ?: return
        val epModel = buildCatalogEpisode(d, selectedGroupIdx)
        val downloaded = epModel.parts
            .filter { DownloadManager.isDownloaded(epModel.id, it.label) }
            .mapTo(hashSetOf()) { it.label }
        if (downloaded == lastDownloadedPartLabels) return
        lastDownloadedPartLabels = downloaded
        if (episodePartButtons.size == epModel.parts.size && epModel.parts.isNotEmpty()) {
            epModel.parts.forEachIndexed { realIdx, part ->
                val btn = episodePartButtons[realIdx] ?: return@forEachIndexed
                val rec = PlaybackHistoryManager.getRecord(epModel.id, part.label)
                val suffix = buildString {
                    if (downloaded.contains(part.label)) append(" ⬇")
                    if (rec?.isCompleted == true) append(" ✓")
                    else if (rec != null) append(" ▶")
                }
                val nextLabel = "${part.label}$suffix"
                if (btn.text.toString() != nextLabel) {
                    btn.text = nextLabel
                }
            }
            return
        }
        refreshEpisodesAndFav()
    }

    private fun refreshEpisodesAndFav(focusSourceGroupIdx: Int? = null, focusSortButton: Boolean = false) {
        val d = detail ?: return
        val epModel = buildCatalogEpisode(d, selectedGroupIdx)
        if (::favBtn.isInitialized) {
            val nextFavText = if (FavoritesManager.isFavorite(epModel.id)) "♥ 已收藏" else "♡ 收藏"
            if (favBtn.text.toString() != nextFavText) {
                favBtn.text = nextFavText
            }
        }

        val savedFocusTag = if (focusSourceGroupIdx == null && !focusSortButton && ::scrollContent.isInitialized) {
            (scrollContent.findFocus()?.tag as? String)?.takeIf { it.startsWith("vod_detail_") }
        } else {
            null
        }
        val prevBackFocusable = if (::detailBackBtn.isInitialized) detailBackBtn.isFocusable else false
        if (::detailBackBtn.isInitialized && (savedFocusTag != null || focusSourceGroupIdx != null || focusSortButton)) {
            detailBackBtn.isFocusable = false
        }
        try {
            if (::sourceTabRow.isInitialized) {
                sourceTabRow.removeAllViews()
                var focusTarget: View? = null
                d.sourceGroups.forEachIndexed { idx, grp ->
                    val chip = UiHelpers.makeChip(activity, "${grp.name} (${grp.episodes.size})", idx == selectedGroupIdx) {
                        selectedGroupIdx = idx
                        refreshEpisodesAndFav(focusSourceGroupIdx = idx)
                    }.apply {
                        tag = "vod_detail_src:$idx"
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            marginEnd = dp(activity, 6)
                        }
                    }
                    sourceTabRow.addView(chip)
                    if (focusSourceGroupIdx == idx) focusTarget = chip
                }
                focusTarget?.requestFocus()
            }

            if (::episodeSortRow.isInitialized) {
                val t = SettingsManager.activeTheme
                episodeSortRow.removeAllViews()
                episodeSortRow.addView(TextView(activity).apply {
                    text = "劇集列表 (${epModel.parts.size})"
                    textSize = 14f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(t.textPrimary)
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                })
                if (epModel.parts.size > 1) {
                    val sortBtn = UiHelpers.makeSecondaryButton(
                        activity,
                        if (isReversedOrder) "↓ 倒序 (最新集數在前)" else "↑ 正序 (第 1 集在前)"
                    ) {
                        isReversedOrder = !isReversedOrder
                        refreshEpisodesAndFav(focusSortButton = true)
                    }.apply {
                        tag = "vod_detail_sort"
                    }
                    episodeSortRow.addView(sortBtn)
                    if (focusSortButton) sortBtn.requestFocus()
                }
            }

            val downloadedSet = hashSetOf<String>()
            episodePartButtons.clear()
            if (::episodeGrid.isInitialized) {
                episodeGrid.removeAllViews()
                val parts = epModel.parts
                val perRow = 5
                var row: LinearLayout? = null
                val displayIndices = if (isReversedOrder) parts.indices.reversed().toList() else parts.indices.toList()
                displayIndices.forEachIndexed { posInGrid, realIdx ->
                    if (posInGrid % perRow == 0) {
                        row = LinearLayout(activity).apply {
                            orientation = LinearLayout.HORIZONTAL
                            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                                bottomMargin = dp(activity, 6)
                            }
                        }
                        episodeGrid.addView(row)
                    }
                    val part = parts[realIdx]
                    val rec = PlaybackHistoryManager.getRecord(epModel.id, part.label)
                    val isDl = DownloadManager.isDownloaded(epModel.id, part.label)
                    if (isDl) downloadedSet.add(part.label)
                    val suffix = buildString {
                        if (isDl) append(" ⬇")
                        if (rec?.isCompleted == true) append(" ✓")
                        else if (rec != null) append(" ▶")
                    }
                    val recModels = buildRecommendationEpisodes(d)
                    val btn = UiHelpers.makeFocusableButton(activity, "${part.label}$suffix", selected = rec != null, compact = true) {
                        onPlayEpisode(epModel, realIdx, recModels)
                    }.apply {
                        tag = "vod_detail_part:$realIdx"
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                            if (posInGrid % perRow > 0) marginStart = dp(activity, 6)
                        }
                    }
                    episodePartButtons[realIdx] = btn
                    row?.addView(btn)
                }
            } else {
                epModel.parts.forEach { part ->
                    if (DownloadManager.isDownloaded(epModel.id, part.label)) {
                        downloadedSet.add(part.label)
                    }
                }
            }
            lastDownloadedPartLabels = downloadedSet

            if (savedFocusTag != null && ::scrollContent.isInitialized) {
                scrollContent.findViewWithTag<View>(savedFocusTag)?.requestFocus()
            }
        } finally {
            if (::detailBackBtn.isInitialized) {
                detailBackBtn.isFocusable = prevBackFocusable
            }
        }
    }

    private fun buildRecommendationEpisodes(d: UnifiedVodDetail): List<CatalogEpisode> =
        d.relatedItems.take(12).map { rel ->
            val prefixedId = when {
                rel.id.startsWith(portalType.idPrefix) -> rel.id
                portalType == VodPortalType.KUBB && rel.id.startsWith("vod_") -> rel.id
                else -> "${portalType.idPrefix}${rel.id}"
            }
            CatalogEpisode(
                id = prefixedId,
                title = rel.title,
                date = rel.status,
                url = rel.detailUrl,
                showId = portalType.id,
                showName = portalType.title,
                poster = rel.posterUrl
            )
        }

    private fun DubokuVodDetail.toUnified() = UnifiedVodDetail(
        id = id, title = title, posterUrl = posterUrl, score = score, categoryName = categoryName,
        region = region, year = year, updatedAt = updatedAt, actors = actors, director = director,
        overview = overview,
        sourceGroups = sourceGroups.map { g -> UnifiedSourceGroup(g.name, g.episodes.map { UnifiedEpisodeLink(it.label, it.playPath) }) },
        relatedTitle = relatedTitle,
        relatedItems = relatedItems.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) }
    )

    private fun KubbVodDetail.toUnified() = UnifiedVodDetail(
        id = key, title = title, posterUrl = posterUrl, score = score, categoryName = categoryName,
        region = region, year = year, updatedAt = updatedAt, actors = actors, director = director,
        overview = overview,
        sourceGroups = languageGroups.map { g -> UnifiedSourceGroup(g.name, g.episodes.map { UnifiedEpisodeLink(it.name, it.key) }) },
        relatedTitle = if (relatedItems.isNotEmpty()) "猜你喜歡" else "",
        relatedItems = relatedItems.map { UnifiedVodCard(it.key, it.title, "", it.posterUrl, it.score, it.status, it.actors) }
    )

    private fun XiaobaoVodDetail.toUnified() = UnifiedVodDetail(
        id = id, title = title, posterUrl = posterUrl, score = score, categoryName = categoryName,
        region = region, year = year, updatedAt = updatedAt, actors = actors, director = director,
        overview = overview,
        sourceGroups = sourceGroups.map { g -> UnifiedSourceGroup(g.name, g.episodes.map { UnifiedEpisodeLink(it.label, it.playPath) }) },
        relatedTitle = relatedTitle,
        relatedItems = relatedItems.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) }
    )

    private fun NunuyyVodDetail.toUnified() = UnifiedVodDetail(
        id = id, title = title, posterUrl = posterUrl, score = score, categoryName = categoryName,
        region = region, year = year, updatedAt = updatedAt, actors = actors, director = director,
        overview = overview,
        sourceGroups = sourceGroups.map { g -> UnifiedSourceGroup(g.name, g.episodes.map { UnifiedEpisodeLink(it.label, it.playPath) }) },
        relatedTitle = relatedTitle,
        relatedItems = relatedItems.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) }
    )

    private fun HuarenokVodDetail.toUnified() = UnifiedVodDetail(
        id = id, title = title, posterUrl = posterUrl, score = score, categoryName = categoryName,
        region = region, year = year, updatedAt = updatedAt, actors = actors, director = director,
        overview = overview,
        sourceGroups = sourceGroups.map { g -> UnifiedSourceGroup(g.name, g.episodes.map { UnifiedEpisodeLink(it.label, it.playPath) }) },
        relatedTitle = relatedTitle,
        relatedItems = relatedItems.map { UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors) }
    )
}
