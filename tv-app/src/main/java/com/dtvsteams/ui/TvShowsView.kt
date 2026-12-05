package com.dtvsteams.ui

import android.app.Activity
import android.graphics.Typeface
import android.text.TextUtils
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.ContextCompat
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.dtvsteams.catalog.Cache
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.Parser
import com.dtvsteams.catalog.ShowChannel
import com.dtvsteams.catalog.ShowChannels
import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.ImageLoader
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
import com.dtvsteams.ui.UiHelpers.dp
import com.dtvsteams.ui.UiHelpers.dpf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class TvShowsView(
    private val activity: Activity,
    private val scope: CoroutineScope,
    initialChannelId: String = ShowChannels.defaultChannel.id,
    private val onSwitchChannelPicker: (String) -> Unit,
    private val onOpenLibrary: () -> Unit,
    private val onOpenSettings: () -> Unit,
    private val onPlayEpisode: (CatalogEpisode, Int, List<CatalogEpisode>) -> Unit,
    private val onOpenGlobalResult: (GlobalSearchResultItem) -> Unit = {},
    private val onOpenTvCast: (() -> Unit)? = null
) {
    val root = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    private var currentChannel: ShowChannel = ShowChannels.findById(initialChannelId)
    private val pageCache = hashMapOf<String, MutableMap<Int, List<CatalogEpisode>>>()
    private var allEpisodes: List<CatalogEpisode> = emptyList()
    private var currentPage = 1
    private var searchQuery = ""
    private var selectedYear = "全部"
    private var isSortAscending = false
    private var isLoadingPage = false
    private var focusedEpisodeId: String? = null
    private var globalSearchGroups: List<GlobalSearchSourceGroup> = emptyList()
    private var globalSearchGeneration = 0
    private var globalSearchJob: Job? = null

    private val yearOptions = listOf("全部", "2026", "2025", "2024", "2023", "2022", "經典懷舊")

    private lateinit var channelSwitchBtn: TextView
    private lateinit var searchTriggerBtn: TextView
    private lateinit var libraryBtn: TextView
    private lateinit var settingsBtn: TextView
    private lateinit var refreshBtn: TextView
    private lateinit var yearRow: LinearLayout
    private lateinit var sortBtn: TextView
    private lateinit var statusText: TextView
    private lateinit var recycler: RecyclerView
    private lateinit var searchScroll: ScrollView
    private lateinit var searchScrollContainer: LinearLayout
    private lateinit var globalSearchSection: GlobalSearchSectionView
    private lateinit var loadingView: LinearLayout
    private lateinit var emptyView: LinearLayout
    private lateinit var paginationBar: LinearLayout

    private val adapter = EpisodeAdapter()
    private var lastDownloadSnapshot: Pair<Int, Set<String>>? = null
    private val stateListener: () -> Unit = { activity.runOnUiThread { refreshBadgesAndGrid() } }
    private val downloadListener: () -> Unit = { activity.runOnUiThread { onDownloadsChanged() } }

    init {
        buildLayout()
        FavoritesManager.addListener(stateListener)
        PlaybackHistoryManager.addListener(stateListener)
        SearchHistoryManager.addListener(stateListener)
        UpdateManager.addListener(stateListener)
        DownloadManager.addListener(downloadListener)
        loadInitialChannel(currentChannel)
        requestInitialFocus()
    }

    fun requestInitialFocus() {
        root.post {
            if (searchScroll.visibility == View.VISIBLE) {
                if (!searchScroll.requestFocus()) {
                    channelSwitchBtn.requestFocus()
                }
                return@post
            }
            val targetIdx = focusedEpisodeId?.let { id -> adapter.indexOfEpisode(id) } ?: -1
            if (targetIdx >= 0) {
                recycler.scrollToPosition(targetIdx)
                recycler.post {
                    val vh = recycler.findViewHolderForAdapterPosition(targetIdx)
                    if (vh != null) {
                        vh.itemView.requestFocus()
                    } else if (recycler.childCount > 0) {
                        recycler.getChildAt(0)?.requestFocus()
                    } else {
                        channelSwitchBtn.requestFocus()
                    }
                }
            } else if (recycler.childCount > 0) {
                recycler.getChildAt(0)?.requestFocus()
            } else {
                channelSwitchBtn.requestFocus()
            }
        }
    }

    fun destroy() {
        globalSearchGeneration++
        globalSearchJob?.cancel()
        FavoritesManager.removeListener(stateListener)
        PlaybackHistoryManager.removeListener(stateListener)
        SearchHistoryManager.removeListener(stateListener)
        UpdateManager.removeListener(stateListener)
        DownloadManager.removeListener(downloadListener)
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
            renderGridAndPagination()
            return
        }
        val token = ++globalSearchGeneration
        val otherSources = GlobalSearchService.buildOrderedOtherSources(GlobalSearchSourceId.TV)
        globalSearchGroups = GlobalSearchService.createInitialGroups(otherSources)
        globalSearchSection.update(clean, globalSearchGroups)
        renderGridAndPagination(scrollToTop = true)
        globalSearchJob = scope.launch {
            GlobalSearchService.runAcrossSources(
                query = clean,
                sources = otherSources,
                loadedTvEpisodes = allEpisodes,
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

    fun selectChannel(channel: ShowChannel) {
        if (currentChannel.id == channel.id) return
        cancelGlobalSearch()
        searchQuery = ""
        currentChannel = channel
        currentPage = 1
        loadInitialChannel(channel)
    }

    fun rebuildTheme() {
        root.removeAllViews()
        buildLayout()
        renderFilters()
        renderGridAndPagination()
        requestInitialFocus()
    }

    private fun buildLayout() {
        val t = SettingsManager.activeTheme
        root.setBackgroundColor(t.canvas)
        root.setPadding(dp(activity, 24), dp(activity, 14), dp(activity, 24), dp(activity, 12))

        // Top Navbar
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

        channelSwitchBtn = UiHelpers.makeFocusableButton(
            activity,
            "${currentChannel.name} ▾",
            compact = true
        ) {
            onSwitchChannelPicker(currentChannel.id)
        }.apply {
            compoundDrawablePadding = dp(activity, 6)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 10)
            }
        }
        navbar.addView(channelSwitchBtn)

        navbar.addView(View(activity).apply {
            layoutParams = LinearLayout.LayoutParams(0, 1, 1f)
        })

        // Focusable Search Button (opens Search dialog only when clicked — never traps D-pad with soft keyboard)
        searchTriggerBtn = UiHelpers.makeSecondaryButton(
            activity,
            if (searchQuery.isEmpty()) "🔍 搜尋" else "🔍 $searchQuery ×"
        ) {
            openSearchDialog()
        }.apply {
            maxWidth = dp(activity, 180)
        }
        refreshBtn = UiHelpers.makeSecondaryButton(activity, "↻ 重新整理") {
            refreshCurrentChannel()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 6)
            }
        }
        libraryBtn = UiHelpers.makeSecondaryButton(activity, "♥ 收藏與紀錄") {
            onOpenLibrary()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 6)
            }
        }
        settingsBtn = UiHelpers.makeSecondaryButton(activity, "⚙ 設定") {
            onOpenSettings()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 6)
            }
        }
        navbar.addView(searchTriggerBtn)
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

        // Year Chips + Sort Row
        val filterStrip = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(activity, 10)
                bottomMargin = dp(activity, 6)
            }
        }
        yearRow = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
        filterStrip.addView(HorizontalScrollView(activity).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            addView(yearRow)
        })
        sortBtn = UiHelpers.makeFocusableButton(activity, if (isSortAscending) "↑ 舊到新" else "↓ 新到舊", compact = true) {
            isSortAscending = !isSortAscending
            sortBtn.text = if (isSortAscending) "↑ 舊到新" else "↓ 新到舊"
            renderGridAndPagination()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 8)
            }
        }
        filterStrip.addView(sortBtn)
        root.addView(filterStrip)

        statusText = TextView(activity).apply {
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            setPadding(0, dp(activity, 2), 0, dp(activity, 6))
        }
        root.addView(statusText)

        // Content Frame
        val contentFrame = FrameLayout(activity).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        val cols = if (activity.resources.displayMetrics.widthPixels >= dp(activity, 1080)) 3 else 2
        recycler = RecyclerView(activity).apply {
            layoutManager = GridLayoutManager(activity, cols)
            adapter = this@TvShowsView.adapter
            clipToPadding = false
            setPadding(dp(activity, 4), dp(activity, 4), dp(activity, 4), dp(activity, 8))
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        loadingView = UiHelpers.makeCenteredLoadingView(activity, "正在載入節目清單...")
        emptyView = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            addView(TextView(activity).apply {
                text = "無符合篩選條件之集數"
                textSize = 16f
                setTextColor(t.textSecondary)
                setPadding(0, 0, 0, dp(activity, 10))
            })
            addView(UiHelpers.makeFocusableButton(activity, "重設篩選條件", selected = true) {
                selectedYear = "全部"
                searchQuery = ""
                updateTopBadges()
                renderFilters()
                renderGridAndPagination(scrollToTop = true, focusFirstItem = true)
            })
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
                renderGridAndPagination(scrollToTop = true, focusFirstItem = true)
            }
        )
        searchScroll = ScrollView(activity).apply {
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            addView(searchScrollContainer)
        }
        contentFrame.addView(recycler)
        contentFrame.addView(searchScroll)
        contentFrame.addView(loadingView)
        contentFrame.addView(emptyView)
        root.addView(contentFrame)

        paginationBar = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, dp(activity, 6), 0, 0)
        }
        root.addView(paginationBar)

        renderFilters()
        updateTopBadges()
    }

    private fun openSearchDialog() {
        Dialogs.showSearchInputDialog(
            activity = activity,
            title = "搜尋 ${currentChannel.name}",
            hintText = "輸入集數名稱、日期 (如 2026-11-08) 或地點...",
            initialQuery = searchQuery,
            recentQueries = SearchHistoryManager.getHistory(),
            hotTags = SearchHistoryManager.defaultHotTags,
            showGlobalSearchToggle = true,
            onGlobalSearchToggled = { enabled ->
                if (!enabled) {
                    cancelGlobalSearch()
                    renderGridAndPagination()
                } else if (searchQuery.isNotEmpty()) {
                    runGlobalSearch(searchQuery)
                }
            },
            onSubmit = { query ->
                searchQuery = query
                if (query.isNotEmpty()) SearchHistoryManager.addQuery(query)
                currentPage = 1
                updateTopBadges()
                if (query.isNotEmpty() && SettingsManager.globalSearchEnabled) {
                    runGlobalSearch(query)
                } else {
                    cancelGlobalSearch()
                    renderGridAndPagination()
                }
            },
            onClearHistory = { SearchHistoryManager.clearHistory() }
        )
    }

    private fun renderFilters(focusYear: String? = null) {
        yearRow.removeAllViews()
        var focusTarget: View? = null
        for (yr in yearOptions) {
            val chip = UiHelpers.makeChip(activity, yr, selected = selectedYear == yr) {
                selectedYear = yr
                currentPage = 1
                renderFilters(focusYear = yr)
                renderGridAndPagination(scrollToTop = true)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 6)
                }
            }
            yearRow.addView(chip)
            if (focusYear == yr) focusTarget = chip
        }
        focusTarget?.requestFocus()
    }

    private fun updateTopBadges() {
        val nextChannelLabel = "${currentChannel.name} ▾"
        if (channelSwitchBtn.text.toString() != nextChannelLabel) {
            channelSwitchBtn.text = nextChannelLabel
        }
        val iconDrawable = ContextCompat.getDrawable(activity, ShowChannels.getDrawableRes(currentChannel.id))?.mutate()
        if (iconDrawable != null) {
            val iconSize = dp(activity, 18)
            iconDrawable.setBounds(0, 0, iconSize, iconSize)
            channelSwitchBtn.setCompoundDrawablesRelative(iconDrawable, null, null, null)
        }
        val nextSearchLabel = if (searchQuery.isEmpty()) "🔍 搜尋" else "🔍 $searchQuery ×"
        if (searchTriggerBtn.text.toString() != nextSearchLabel) {
            searchTriggerBtn.text = nextSearchLabel
        }
        val favCount = FavoritesManager.count()
        val dlCount = DownloadManager.completedCount() + DownloadManager.activeCount()
        val nextLibraryLabel = when {
            dlCount > 0 && favCount > 0 -> "📚 媒體庫 ($favCount/$dlCount)"
            dlCount > 0 -> "⬇ 收藏與下載 ($dlCount)"
            favCount > 0 -> "♥ 收藏與下載 ($favCount)"
            else -> "📚 收藏與下載"
        }
        if (libraryBtn.text.toString() != nextLibraryLabel) {
            libraryBtn.text = nextLibraryLabel
        }
        val nextSettingsLabel = if (UpdateManager.updateAvailable) "⚙ 新版本!" else "⚙ 設定"
        if (settingsBtn.text.toString() != nextSettingsLabel) {
            settingsBtn.text = nextSettingsLabel
        }
    }

    private fun loadInitialChannel(channel: ShowChannel) {
        updateTopBadges()
        val cached = Cache.loadCache(activity, channel.id)
        val initial = if (cached.episodes.isNotEmpty()) cached.episodes else channel.fallbackEpisodes
        val sorted = initial.sortedWith { a, b -> Parser.compareDateDescending(a, b) }
        allEpisodes = sorted
        pageCache.getOrPut(channel.id) { hashMapOf() }[1] = sorted
        renderGridAndPagination()
        refreshCurrentChannel(silent = true)
    }

    private fun refreshCurrentChannel(silent: Boolean = false) {
        if (isLoadingPage) return
        goToPage(1, forceRefresh = true, silent = silent)
    }

    private fun goToPage(page: Int, forceRefresh: Boolean = false, silent: Boolean = false) {
        val ch = currentChannel
        val cachedMap = pageCache.getOrPut(ch.id) { hashMapOf() }
        if (!forceRefresh && cachedMap.containsKey(page)) {
            currentPage = page
            allEpisodes = cachedMap[page]!!
            renderGridAndPagination(scrollToTop = !silent, focusFirstItem = !silent)
            return
        }
        isLoadingPage = true
        if (allEpisodes.isEmpty()) loadingView.visibility = View.VISIBLE
        refreshBtn.text = "載入中..."

        scope.launch {
            val fetched = withContext(Dispatchers.IO) {
                runCatching {
                    val (code, html) = HttpClientProvider.getString(
                        ch.pageUrl(page),
                        mapOf("User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA),
                        12L
                    )
                    if (code != 200) return@runCatching null
                    val eps = Parser.parseList(html, showId = ch.id, defaultShowName = ch.name)
                    eps.sortedWith { a, b -> Parser.compareDateDescending(a, b) }
                }.getOrNull()
            }
            isLoadingPage = false
            loadingView.visibility = View.GONE
            refreshBtn.text = "↻ 重新整理"
            if (fetched != null && fetched.isNotEmpty()) {
                if (cachedMap.size >= 6) cachedMap.clear()
                cachedMap[page] = fetched
                if (currentChannel.id == ch.id) {
                    currentPage = page
                    allEpisodes = fetched
                    if (page == 1) Cache.saveCache(activity, fetched, ch.id)
                    renderGridAndPagination(scrollToTop = !silent, focusFirstItem = !silent)
                    if (!silent) Toast.makeText(activity, "已更新 ${ch.name} 第 $page 頁", Toast.LENGTH_SHORT).show()
                }
            } else if (!silent) {
                Toast.makeText(activity, "更新失敗，顯示快取內容", Toast.LENGTH_SHORT).show()
            }
        }
    }

    private fun displayEpisodes(): List<CatalogEpisode> {
        val q = searchQuery.lowercase()
        val filtered = allEpisodes.filter { ep ->
            val matchQ = q.isEmpty() || ep.title.lowercase().contains(q) || ep.date.contains(q)
            val matchYear = when (selectedYear) {
                "全部" -> true
                "經典懷舊" -> {
                    val y = ep.date.take(4).toIntOrNull()
                    y != null && y <= 2021
                }
                else -> ep.date.startsWith(selectedYear)
            }
            matchQ && matchYear
        }.toMutableList()
        filtered.sortWith { a, b ->
            val cmp = Parser.compareDateDescending(a, b)
            if (isSortAscending) -cmp else cmp
        }
        return filtered
    }

    private fun currentDownloadSnapshot(): Pair<Int, Set<String>> {
        val dlCount = DownloadManager.completedCount() + DownloadManager.activeCount()
        val completedIds = allEpisodes
            .filter { ep -> ep.parts.any { DownloadManager.isDownloaded(ep.id, it.label) } }
            .mapTo(hashSetOf()) { it.id }
        return dlCount to completedIds
    }

    private fun onDownloadsChanged() {
        val snap = currentDownloadSnapshot()
        val prev = lastDownloadSnapshot
        if (snap == prev) return
        lastDownloadSnapshot = snap
        if (prev == null || snap.first != prev.first) {
            updateTopBadges()
        }
        if (prev == null) {
            adapter.notifyDataSetChanged()
        } else if (snap.second != prev.second) {
            val changedIds = (snap.second - prev.second) + (prev.second - snap.second)
            for (epId in changedIds) {
                val idx = adapter.indexOfEpisode(epId)
                if (idx >= 0) {
                    adapter.notifyItemChanged(idx, EPISODE_PAYLOAD_BADGE)
                }
            }
        }
    }

    private fun refreshBadgesAndGrid() {
        lastDownloadSnapshot = currentDownloadSnapshot()
        updateTopBadges()
        adapter.notifyDataSetChanged()
    }

    private fun renderGridAndPagination(scrollToTop: Boolean = false, focusFirstItem: Boolean = false) {
        lastDownloadSnapshot = currentDownloadSnapshot()
        val list = displayEpisodes()
        val searchSuffix = if (searchQuery.isNotEmpty()) " · 搜尋「$searchQuery」" else ""
        statusText.text = "最新劇集與節目 (${list.size} 集) · 第 $currentPage 頁$searchSuffix"
        adapter.submit(list)

        if (searchQuery.isNotEmpty() && SettingsManager.globalSearchEnabled) {
            val t = SettingsManager.activeTheme
            recycler.visibility = View.GONE
            emptyView.visibility = View.GONE
            paginationBar.visibility = View.GONE
            searchScroll.visibility = View.VISIBLE
            searchScrollContainer.removeAllViews()

            if (list.isNotEmpty()) {
                searchScrollContainer.addView(TextView(activity).apply {
                    text = "📺 ${currentChannel.name} 搜尋結果 (${list.size} 集)"
                    textSize = 15f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(t.textPrimary)
                    setPadding(0, dp(activity, 8), 0, dp(activity, 6))
                })
                val tvRowAdapter = EpisodeAdapter(horizontal = true)
                tvRowAdapter.submit(list)
                val rowRecycler = RecyclerView(activity).apply {
                    layoutManager = LinearLayoutManager(activity, LinearLayoutManager.HORIZONTAL, false)
                    adapter = tvRowAdapter
                    clipToPadding = false
                    setPadding(dp(activity, 4), dp(activity, 2), dp(activity, 4), dp(activity, 2))
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 248))
                }
                searchScrollContainer.addView(rowRecycler)
                if (focusFirstItem) {
                    rowRecycler.post {
                        rowRecycler.findViewHolderForAdapterPosition(0)?.itemView?.requestFocus()
                    }
                }
            } else {
                val hasGlobalPendingOrItems = globalSearchGroups.any {
                    it.status == GlobalSearchStatus.LOADING || it.items.isNotEmpty()
                }
                if (!hasGlobalPendingOrItems) {
                    searchScrollContainer.addView(TextView(activity).apply {
                        text = "本台無符合「$searchQuery」之集數"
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
            return
        }

        searchScroll.visibility = View.GONE
        paginationBar.visibility = View.VISIBLE
        emptyView.visibility = if (list.isEmpty() && !isLoadingPage) View.VISIBLE else View.GONE
        recycler.visibility = if (list.isEmpty()) View.GONE else View.VISIBLE
        if (scrollToTop && list.isNotEmpty()) {
            recycler.scrollToPosition(0)
        }
        if (focusFirstItem && list.isNotEmpty()) {
            recycler.post {
                recycler.findViewHolderForAdapterPosition(0)?.itemView?.requestFocus()
            }
        }
        renderPaginationBar()
    }

    private fun renderPaginationBar() {
        paginationBar.removeAllViews()
        val total = maxOf(currentPage + 4, 10)
        val start = (currentPage - 2).coerceIn(1, (total - 4).coerceAtLeast(1))
        val end = (start + 4).coerceAtMost(total)

        if (currentPage > 1) {
            paginationBar.addView(UiHelpers.makeSecondaryButton(activity, "‹ 上一頁") {
                goToPage(currentPage - 1)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 6)
                }
            })
        }
        for (p in start..end) {
            paginationBar.addView(UiHelpers.makeFocusableButton(activity, "$p", selected = p == currentPage, compact = true) {
                if (p != currentPage) goToPage(p)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 6)
                }
            })
        }
        paginationBar.addView(UiHelpers.makeSecondaryButton(activity, "下一頁 ›") {
            goToPage(currentPage + 1)
        })
    }

    private inner class EpisodeAdapter(
        private val horizontal: Boolean = false
    ) : RecyclerView.Adapter<EpisodeAdapter.VH>() {
        private var items: List<CatalogEpisode> = emptyList()
        private val stableIds = HashMap<String, Long>()
        private var nextStableId = 1L

        init {
            setHasStableIds(true)
        }

        override fun getItemId(position: Int): Long {
            val key = items[position].id
            return stableIds.getOrPut(key) { nextStableId++ }
        }

        fun submit(list: List<CatalogEpisode>) {
            items = list
            notifyDataSetChanged()
        }

        fun indexOfEpisode(episodeId: String): Int = items.indexOfFirst { it.id == episodeId }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            val t = SettingsManager.activeTheme
            // Single focus stop per card for clean TV D-pad grid navigation
            val card = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
                background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 14f))
                isFocusable = true
                isFocusableInTouchMode = false
                isClickable = true
                layoutParams = if (horizontal) {
                    RecyclerView.LayoutParams(dp(activity, 260), ViewGroup.LayoutParams.MATCH_PARENT).apply {
                        marginEnd = dp(activity, 10)
                    }
                } else {
                    RecyclerView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        setMargins(dp(activity, 6), dp(activity, 6), dp(activity, 6), dp(activity, 6))
                    }
                }
            }
            UiHelpers.attachFocusScale(card, 1.025f)

            val thumb = ImageView(activity).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                setBackgroundColor(t.surfaceSunken)
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 115))
            }
            val progressTrack = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                weightSum = 1f
                setBackgroundColor(t.surfaceSunken)
                visibility = View.GONE
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 3))
            }
            val progressFill = View(activity).apply {
                setBackgroundColor(t.accent)
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 0f)
            }
            val progressRemain = View(activity).apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f)
            }
            progressTrack.addView(progressFill)
            progressTrack.addView(progressRemain)

            val metaTxt = TextView(activity).apply {
                textSize = 11f
                setTextColor(t.accentForeground)
                setPadding(0, dp(activity, 6), 0, dp(activity, 2))
            }
            val titleTxt = TextView(activity).apply {
                textSize = 14f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
                maxLines = 2
                ellipsize = TextUtils.TruncateAt.END
            }
            val statusTxt = TextView(activity).apply {
                textSize = 11f
                setTextColor(t.textSecondary)
                setPadding(0, dp(activity, 4), 0, 0)
            }
            card.addView(thumb)
            card.addView(progressTrack)
            card.addView(metaTxt)
            card.addView(titleTxt)
            card.addView(statusTxt)
            return VH(card, thumb, progressTrack, progressFill, progressRemain, metaTxt, titleTxt, statusTxt)
        }

        override fun getItemCount(): Int = items.size

        override fun onBindViewHolder(holder: VH, position: Int, payloads: MutableList<Any>) {
            if (payloads.contains(EPISODE_PAYLOAD_BADGE)) {
                val ep = items[position]
                bindStatusText(holder, ep, PlaybackHistoryManager.getEpisodeProgress(ep.id, ep.parts.size.coerceAtLeast(1)))
                return
            }
            super.onBindViewHolder(holder, position, payloads)
        }

        private fun bindStatusText(holder: VH, ep: CatalogEpisode, prog: Float) {
            val isFav = FavoritesManager.isFavorite(ep.id)
            val hasOffline = ep.parts.any { DownloadManager.isDownloaded(ep.id, it.label) }
            val statusParts = buildList {
                add("共 ${ep.parts.size} 分段")
                if (hasOffline) add("⬇ 已離線")
                if (prog >= 0.9f) add("✓ 已看完") else if (prog > 0f) add("已看 ${(prog * 100).toInt()}%")
                if (isFav) add("♥ 已收藏")
                add("按 OK 選集/播放")
            }
            val nextText = statusParts.joinToString(" · ")
            if (holder.statusTxt.text.toString() != nextText) {
                holder.statusTxt.text = nextText
            }
        }

        override fun onBindViewHolder(holder: VH, position: Int) {
            val ep = items[position]
            val t = SettingsManager.activeTheme
            holder.card.background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 14f))
            holder.metaTxt.setTextColor(t.accentForeground)
            holder.titleTxt.setTextColor(t.textPrimary)
            holder.statusTxt.setTextColor(t.textSecondary)
            UiHelpers.attachFocusScale(holder.card, 1.025f) { hasFocus ->
                if (hasFocus) focusedEpisodeId = ep.id
            }

            val fallbackShowRes = ShowChannels.getDrawableRes(ep.showId.ifEmpty { currentChannel.id })
            val posterUrl = ep.poster.ifEmpty { ep.backdrop }
            holder.thumb.visibility = View.VISIBLE
            if (posterUrl.isNotEmpty()) {
                ImageLoader.load(
                    holder.thumb,
                    posterUrl,
                    reqWidth = 360,
                    reqHeight = 200,
                    fallbackRes = fallbackShowRes
                )
            } else {
                holder.thumb.setImageResource(fallbackShowRes)
            }

            val loc = Parser.extractLocation(ep.title)
            val showName = ep.showName.ifEmpty { currentChannel.name }
            holder.metaTxt.text = "$showName · ${ep.date} · $loc"
            val smallIcon = ContextCompat.getDrawable(activity, fallbackShowRes)?.mutate()
            if (smallIcon != null) {
                val iconPx = dp(activity, 14)
                smallIcon.setBounds(0, 0, iconPx, iconPx)
                holder.metaTxt.compoundDrawablePadding = dp(activity, 5)
                holder.metaTxt.setCompoundDrawablesRelative(smallIcon, null, null, null)
            } else {
                holder.metaTxt.setCompoundDrawablesRelative(null, null, null, null)
            }
            holder.titleTxt.text = Parser.stripShowNameFromTitle(ep.title, showName)

            val prog = PlaybackHistoryManager.getEpisodeProgress(ep.id, ep.parts.size.coerceAtLeast(1))
            if (prog > 0f) {
                val clamped = prog.coerceIn(0.02f, 1f)
                holder.progressTrack.visibility = View.VISIBLE
                holder.progressTrack.setBackgroundColor(t.surfaceSunken)
                holder.progressFill.setBackgroundColor(if (prog >= 0.9f) t.success else t.accent)
                (holder.progressFill.layoutParams as LinearLayout.LayoutParams).weight = clamped
                (holder.progressRemain.layoutParams as LinearLayout.LayoutParams).weight = (1f - clamped).coerceAtLeast(0f)
                holder.progressTrack.requestLayout()
            } else {
                holder.progressTrack.visibility = View.GONE
            }
            bindStatusText(holder, ep, prog)

            holder.card.setOnClickListener {
                Dialogs.showEpisodeQuickActionDialog(activity, ep) { partIdx ->
                    onPlayEpisode(ep, partIdx, items)
                }
            }
            holder.card.setOnLongClickListener {
                Dialogs.showEpisodeQuickActionDialog(activity, ep) { partIdx ->
                    onPlayEpisode(ep, partIdx, items)
                }
                true
            }
            holder.card.setOnKeyListener { _, keyCode, event ->
                if (event.action == KeyEvent.ACTION_DOWN &&
                    (keyCode == KeyEvent.KEYCODE_MENU || keyCode == KeyEvent.KEYCODE_INFO)
                ) {
                    Dialogs.showEpisodeQuickActionDialog(activity, ep) { partIdx ->
                        onPlayEpisode(ep, partIdx, items)
                    }
                    true
                } else false
            }
        }

        inner class VH(
            val card: LinearLayout,
            val thumb: ImageView,
            val progressTrack: LinearLayout,
            val progressFill: View,
            val progressRemain: View,
            val metaTxt: TextView,
            val titleTxt: TextView,
            val statusTxt: TextView
        ) : RecyclerView.ViewHolder(card)
    }
}

private const val EPISODE_PAYLOAD_BADGE = "badge"
