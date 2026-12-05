package com.dtvsteams.ui

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.content.ContextCompat
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.CatalogPart
import com.dtvsteams.catalog.Parser
import com.dtvsteams.catalog.ShowChannels
import com.dtvsteams.core.ImageLoader
import com.dtvsteams.services.DownloadManager
import com.dtvsteams.services.FavoritesManager
import com.dtvsteams.services.PlaybackHistoryManager
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.services.TvDownloadItem
import com.dtvsteams.services.TvDownloadStatus
import com.dtvsteams.services.TvDrawables
import com.dtvsteams.ui.UiHelpers.dp
import com.dtvsteams.ui.UiHelpers.dpf
import java.io.File

class LibraryView(
    private val activity: Activity,
    initialTab: Int = 0,
    private val onBack: () -> Unit,
    private val onOpenSourceDetail: (CatalogEpisode) -> Unit,
    private val onPlayEpisode: (CatalogEpisode, Int) -> Unit
) {
    val root = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    private var currentTab = initialTab.coerceIn(0, 2)
    private var selectedDownloadEpisodeId: String? = null
    private val expandedSources = MediaSourceKind.entries.associateWith { true }.toMutableMap()

    private lateinit var backBtn: TextView
    private lateinit var tabRow: LinearLayout
    private lateinit var scrollView: ScrollView
    private lateinit var bodyContainer: LinearLayout

    private val tabButtons = mutableListOf<TextView>()
    private val tabLabelsCache = arrayOfNulls<String>(3)
    private var renderedSelectedTab = -1

    private data class DownloadSummarySignature(
        val isEmpty: Boolean,
        val hasActive: Boolean,
        val expandedState: Map<MediaSourceKind, Boolean>,
        val showKeysBySource: Map<MediaSourceKind, Set<String>>,
        val partCountsByShow: Map<String, Int>
    )

    private class DownloadSummaryBindings(
        val signature: DownloadSummarySignature,
        val summaryText: TextView,
        val showSubLabels: MutableMap<String, TextView> = hashMapOf(),
        val showOpenBtns: MutableMap<String, TextView> = hashMapOf()
    )

    private data class DownloadEpisodeSignature(
        val episodeId: String,
        val rows: List<Triple<String, TvDownloadStatus, Boolean>>
    )

    private class DownloadPartRowBinding(
        val statusText: TextView,
        val progressBar: ProgressBar?
    )

    private class DownloadEpisodeBindings(
        val signature: DownloadEpisodeSignature,
        val partBindings: MutableMap<String, DownloadPartRowBinding> = hashMapOf()
    )

    private var downloadSummaryBindings: DownloadSummaryBindings? = null
    private var downloadEpisodeBindings: DownloadEpisodeBindings? = null

    private val favOrHistoryListener: () -> Unit = {
        activity.runOnUiThread {
            updateTabButtons()
            if (currentTab != 2) {
                renderBodyPreservingFocus()
            }
        }
    }

    private val downloadListener: () -> Unit = {
        activity.runOnUiThread {
            updateTabButtons()
            if (currentTab == 2) {
                updateDownloadsTabInPlaceOrRebuild()
            }
        }
    }

    init {
        buildLayout()
        FavoritesManager.addListener(favOrHistoryListener)
        PlaybackHistoryManager.addListener(favOrHistoryListener)
        DownloadManager.addListener(downloadListener)
        renderTabAndBody()
        requestInitialFocus()
    }

    fun requestInitialFocus() {
        root.post {
            if (!bodyContainer.requestFocus()) backBtn.requestFocus()
        }
    }

    fun destroy() {
        FavoritesManager.removeListener(favOrHistoryListener)
        PlaybackHistoryManager.removeListener(favOrHistoryListener)
        DownloadManager.removeListener(downloadListener)
    }

    fun rebuildTheme() {
        tabButtons.clear()
        tabLabelsCache.fill(null)
        renderedSelectedTab = -1
        downloadSummaryBindings = null
        downloadEpisodeBindings = null
        root.removeAllViews()
        buildLayout()
        renderTabAndBody()
        requestInitialFocus()
    }

    private fun buildLayout() {
        val t = SettingsManager.activeTheme
        root.setBackgroundColor(t.canvas)
        root.setPadding(dp(activity, 24), dp(activity, 14), dp(activity, 24), dp(activity, 12))

        val topBar = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, dp(activity, 10))
        }
        backBtn = UiHelpers.makeSecondaryButton(activity, "← 返回") { onBack() }
        topBar.addView(backBtn)
        topBar.addView(TextView(activity).apply {
            text = "📚 收藏、紀錄與離線下載 (Library)"
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            setPadding(dp(activity, 12), 0, 0, 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        root.addView(topBar)

        tabRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, 0, 0, dp(activity, 10))
        }
        root.addView(tabRow)

        bodyContainer = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        scrollView = ScrollView(activity).apply {
            isFocusable = false
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
            addView(bodyContainer)
        }
        root.addView(scrollView)
    }

    private fun updateTabButtons(focusTabIdx: Int? = null) {
        val t = SettingsManager.activeTheme
        val tabs = listOf(
            "♥ 我的收藏 (${FavoritesManager.count()})",
            "🕒 觀看紀錄 (${PlaybackHistoryManager.latestPerShowGrouped().size})",
            "⬇ 離線下載 (${DownloadManager.completedCount()})"
        )
        if (tabButtons.isEmpty()) {
            tabRow.removeAllViews()
            tabs.forEachIndexed { idx, label ->
                val btn = UiHelpers.makeFocusableButton(activity, label, selected = idx == currentTab, compact = true) {
                    currentTab = idx
                    selectedDownloadEpisodeId = null
                    renderTabAndBody(focusTabIdx = idx)
                }.apply {
                    tag = "tab:$idx"
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginEnd = dp(activity, 8)
                    }
                }
                tabRow.addView(btn)
                tabButtons.add(btn)
                tabLabelsCache[idx] = label
            }
            renderedSelectedTab = currentTab
        } else {
            val selectionChanged = renderedSelectedTab != currentTab
            tabs.forEachIndexed { idx, label ->
                val btn = tabButtons[idx]
                if (tabLabelsCache[idx] != label) {
                    btn.text = label
                    tabLabelsCache[idx] = label
                }
                if (selectionChanged) {
                    val selected = idx == currentTab
                    val bg = if (selected) t.accent else t.surfacePrimary
                    val fg = if (selected) t.onAccent else t.textPrimary
                    val border = if (selected) t.accent else t.borderDefault
                    btn.setTypeface(null, if (selected) Typeface.BOLD else Typeface.NORMAL)
                    btn.setTextColor(TvDrawables.textColorSelector(fg, t.onAccent))
                    btn.background = TvDrawables.focusableButton(
                        bgColor = bg,
                        borderColor = border,
                        focusBgColor = t.accent,
                        focusBorderColor = Color.WHITE,
                        radiusPx = dpf(activity, 10f)
                    )
                }
            }
            renderedSelectedTab = currentTab
        }
        if (focusTabIdx != null && focusTabIdx in tabButtons.indices) {
            tabButtons[focusTabIdx].requestFocus()
        }
    }

    private fun renderTabAndBody(
        focusTabIdx: Int? = null,
        focusSectionSource: MediaSourceKind? = null,
        focusKeyOverride: String? = null
    ) {
        updateTabButtons(focusTabIdx)
        renderBodyPreservingFocus(
            skipFocusRestore = focusTabIdx != null,
            focusSectionSource = focusSectionSource,
            focusKeyOverride = focusKeyOverride
        )
    }

    private fun renderBodyPreservingFocus(
        skipFocusRestore: Boolean = false,
        focusSectionSource: MediaSourceKind? = null,
        focusKeyOverride: String? = null
    ) {
        val focusedInBody = if (!skipFocusRestore && focusSectionSource == null && focusKeyOverride == null) {
            bodyContainer.findFocus()
        } else {
            null
        }
        val savedFocusKey = focusedInBody?.tag as? String
        val savedScrollY = scrollView.scrollY

        // Prevent transient focus jump to top backBtn while replacing body views.
        val prevBackFocusable = backBtn.isFocusable
        backBtn.isFocusable = false
        try {
            downloadSummaryBindings = null
            downloadEpisodeBindings = null
            bodyContainer.removeAllViews()
            var focusTarget: View? = null
            when (currentTab) {
                0 -> renderFavoritesTab(focusSectionSource)?.let { focusTarget = it }
                1 -> renderHistoryTab(focusSectionSource)?.let { focusTarget = it }
                else -> renderDownloadsTab()
            }

            if (skipFocusRestore) {
                return
            }
            val targetKey = focusKeyOverride ?: savedFocusKey
            if (focusTarget == null && targetKey != null) {
                focusTarget = bodyContainer.findViewWithTag(targetKey)
                    ?: if (targetKey == "action:pause_all") bodyContainer.findViewWithTag("action:clear_all") else null
            }
            if (focusTarget == null && (focusedInBody != null || focusKeyOverride != null)) {
                focusTarget = findFirstFocusable(bodyContainer) ?: tabButtons.getOrNull(currentTab)
            }
            if (focusTarget != null) {
                scrollView.scrollTo(0, savedScrollY)
                focusTarget?.requestFocus()
            }
        } finally {
            backBtn.isFocusable = prevBackFocusable
        }
    }

    private fun findFirstFocusable(group: View): View? {
        if (group.visibility == View.VISIBLE && group.isFocusable && group !is ScrollView) {
            return group
        }
        if (group is ViewGroup) {
            for (i in 0 until group.childCount) {
                findFirstFocusable(group.getChildAt(i))?.let { return it }
            }
        }
        return null
    }

    private fun updateDownloadsTabInPlaceOrRebuild() {
        val list = DownloadManager.allItemsSorted()
        val selectedId = selectedDownloadEpisodeId
        if (selectedId != null) {
            val selectedItems = list.filter { it.episodeId == selectedId }.sortedBy { it.partIndex }
            if (selectedItems.isEmpty()) {
                selectedDownloadEpisodeId = null
                renderBodyPreservingFocus()
                return
            }
            val bindings = downloadEpisodeBindings
            val sig = buildEpisodeSignature(selectedId, selectedItems)
            if (bindings != null && bindings.signature == sig) {
                val t = SettingsManager.activeTheme
                for (item in selectedItems) {
                    val rowBinding = bindings.partBindings[item.id] ?: continue
                    val nextTxt = formatPartStatusText(item)
                    if (rowBinding.statusText.text.toString() != nextTxt) {
                        rowBinding.statusText.text = nextTxt
                    }
                    rowBinding.statusText.setTextColor(
                        if (item.status == TvDownloadStatus.COMPLETED) t.accentForeground else t.textSecondary
                    )
                    rowBinding.progressBar?.let { pb ->
                        if (pb.progress != item.progressPercent) pb.progress = item.progressPercent
                    }
                }
                return
            }
            renderBodyPreservingFocus()
            return
        }

        val bindings = downloadSummaryBindings
        val grouped = groupDownloadsByShow(list)
        val bySource = groupShowsBySource(grouped)
        val activeCount = DownloadManager.activeCount()
        val sig = buildSummarySignature(list, activeCount, grouped, bySource)
        if (bindings != null && bindings.signature == sig) {
            val t = SettingsManager.activeTheme
            val nextSummary = formatStorageSummaryLine(list, grouped.size, activeCount)
            if (bindings.summaryText.text.toString() != nextSummary) {
                bindings.summaryText.text = nextSummary
            }
            for ((epId, items) in grouped) {
                val (subLabel, hasActive) = formatShowSubLabel(items)
                bindings.showSubLabels[epId]?.let { tv ->
                    if (tv.text.toString() != subLabel) tv.text = subLabel
                    tv.setTextColor(if (hasActive) t.accentForeground else t.textSecondary)
                }
                val openLabel = "開啟集數 (${items.size}) ›"
                bindings.showOpenBtns[epId]?.let { btn ->
                    if (btn.text.toString() != openLabel) btn.text = openLabel
                }
            }
            return
        }
        renderBodyPreservingFocus()
    }

    private fun applyTvShowIcon(
        textView: TextView,
        showId: String,
        title: String,
        episodeId: String,
        sizeDp: Int = 14
    ) {
        val res = ShowChannels.resolveFallbackRes(showId, title, episodeId)
        if (res == com.dtvsteams.R.drawable.thumb_default) {
            textView.setCompoundDrawablesRelative(null, null, null, null)
            return
        }
        val d = ContextCompat.getDrawable(activity, res)?.mutate()
        if (d != null) {
            val px = dp(activity, sizeDp)
            d.setBounds(0, 0, px, px)
            textView.compoundDrawablePadding = dp(activity, 5)
            textView.setCompoundDrawablesRelative(d, null, null, null)
        }
    }

    private fun resolveDownloadPoster(episodeId: String): String {
        val fromFav = FavoritesManager.favoriteEpisodes().firstOrNull { it.id == episodeId }
        val rawFav = fromFav?.let { it.poster.ifEmpty { it.backdrop } }.orEmpty()
        if (rawFav.isNotEmpty() && !rawFav.contains("image.tmdb.org")) {
            return rawFav
        }
        val fromHist = PlaybackHistoryManager.allRecordsSorted().firstOrNull { it.episodeId == episodeId }
        val rawHist = fromHist?.effectiveThumbnail.orEmpty()
        return if (rawHist.contains("image.tmdb.org")) "" else rawHist
    }

    private fun groupDownloadsByShow(list: List<TvDownloadItem>): Map<String, MutableList<TvDownloadItem>> {
        val groupedMap = linkedMapOf<String, MutableList<TvDownloadItem>>()
        for (item in list) {
            groupedMap.getOrPut(item.episodeId) { mutableListOf() }.add(item)
        }
        return groupedMap
    }

    private fun groupShowsBySource(
        groupedMap: Map<String, List<TvDownloadItem>>
    ): Map<MediaSourceKind, List<Map.Entry<String, List<TvDownloadItem>>>> =
        groupedMap.entries.groupBy { (_, items) ->
            val first = items.first()
            UiHelpers.detectMediaSource(first.showId, first.episodeId, first.showName, first.partUrl)
        }

    private fun buildSummarySignature(
        list: List<TvDownloadItem>,
        activeCount: Int,
        groupedMap: Map<String, List<TvDownloadItem>>,
        bySource: Map<MediaSourceKind, List<Map.Entry<String, List<TvDownloadItem>>>>
    ): DownloadSummarySignature = DownloadSummarySignature(
        isEmpty = list.isEmpty(),
        hasActive = activeCount > 0,
        expandedState = MediaSourceKind.entries.associateWith { expandedSources[it] ?: true },
        showKeysBySource = bySource.mapValues { (_, entries) -> entries.mapTo(hashSetOf()) { it.key } },
        partCountsByShow = groupedMap.mapValues { (_, items) -> items.size }
    )

    private fun buildEpisodeSignature(
        episodeId: String,
        items: List<TvDownloadItem>
    ): DownloadEpisodeSignature = DownloadEpisodeSignature(
        episodeId = episodeId,
        rows = items.map {
            val fileReady = it.status == TvDownloadStatus.COMPLETED && File(it.localFilePath).exists()
            Triple(it.id, it.status, fileReady)
        }
    )

    private fun formatStorageSummaryLine(
        list: List<TvDownloadItem>,
        showCount: Int,
        activeCount: Int
    ): String {
        val usedMb = DownloadManager.totalDownloadedBytes() / (1024.0 * 1024.0)
        val availGb = DownloadManager.availableStorageBytes() / (1024.0 * 1024.0 * 1024.0)
        val pausedCount = list.count { it.status == TvDownloadStatus.PAUSED || it.status == TvDownloadStatus.IDLE }
        val statusParts = mutableListOf<String>()
        if (activeCount > 0) statusParts.add("$activeCount 下載中")
        if (pausedCount > 0) statusParts.add("$pausedCount 已暫停")
        val statusSuffix = if (statusParts.isEmpty()) "" else " (${statusParts.joinToString(" · ")})"
        return "%.1f MB • %d 部節目%s   ·   裝置可用 %.1f GB".format(usedMb, showCount, statusSuffix, availGb)
    }

    private fun formatShowSubLabel(items: List<TvDownloadItem>): Pair<String, Boolean> {
        val totalBytes = items.sumOf {
            if (it.status == TvDownloadStatus.COMPLETED && File(it.localFilePath).exists()) {
                File(it.localFilePath).length().coerceAtLeast(it.downloadedBytes)
            } else {
                it.downloadedBytes
            }
        }
        val showActive = items.count { it.status == TvDownloadStatus.DOWNLOADING }
        val showPaused = items.count { it.status == TvDownloadStatus.PAUSED || it.status == TvDownloadStatus.IDLE }
        val segs = mutableListOf<String>()
        if (showActive > 0) segs.add("$showActive 下載中")
        if (showPaused > 0) segs.add("$showPaused 已暫停")
        val countLabel = if (segs.isEmpty()) "${items.size} 集" else "${items.size} 集 (${segs.joinToString(" · ")})"
        val subLabel = if (totalBytes > 0L) "$countLabel | %.1f MB".format(totalBytes / (1024.0 * 1024.0)) else countLabel
        return subLabel to (showActive > 0)
    }

    private fun formatPartStatusText(item: TvDownloadItem): String {
        val dlMb = item.downloadedBytes / (1024.0 * 1024.0)
        val totMb = item.totalBytes / (1024.0 * 1024.0)
        val speedMb = item.speedBytesPerSec / (1024.0 * 1024.0)
        return when (item.status) {
            TvDownloadStatus.COMPLETED -> "已下載 | %.1f MB".format(dlMb)
            TvDownloadStatus.DOWNLOADING -> if (item.totalBytes > 0) {
                "下載中 ${item.progressPercent}%% | %.1f / %.1f MB · %.1f MB/s".format(dlMb, totMb, speedMb)
            } else {
                "下載中 %.1f MB · %.1f MB/s".format(dlMb, speedMb)
            }
            TvDownloadStatus.PAUSED -> "已暫停 ${item.progressPercent}%% (%.1f MB)".format(dlMb)
            TvDownloadStatus.FAILED -> "下載失敗：${item.error ?: "點擊重試"}"
            TvDownloadStatus.IDLE -> "排隊等待中"
        }
    }

    private fun renderDownloadsTab() {
        val t = SettingsManager.activeTheme
        val list = DownloadManager.allItemsSorted()

        val selectedId = selectedDownloadEpisodeId
        if (selectedId != null) {
            val selectedItems = list.filter { it.episodeId == selectedId }
                .sortedBy { it.partIndex }
            if (selectedItems.isNotEmpty()) {
                renderDownloadShowEpisodes(selectedId, selectedItems)
                return
            }
            selectedDownloadEpisodeId = null
        }

        val groupedMap = groupDownloadsByShow(list)
        val bySource = groupShowsBySource(groupedMap)
        val activeCount = DownloadManager.activeCount()
        val dirPath = DownloadManager.downloadDirPath()
        val signature = buildSummarySignature(list, activeCount, groupedMap, bySource)

        lateinit var summaryTextView: TextView
        // Storage Summary Card (matching Mobile DownloadsScreen storage header)
        bodyContainer.addView(LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(activity, 14), dp(activity, 12), dp(activity, 14), dp(activity, 12))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderSeparator, dpf(activity, 14f))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(activity, 10)
            }
            addView(TextView(activity).apply {
                text = "💾 本機離線空間"
                textSize = 12f
                setTextColor(t.textSecondary)
            })
            summaryTextView = TextView(activity).apply {
                text = formatStorageSummaryLine(list, groupedMap.size, activeCount)
                textSize = 15f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
                setPadding(0, dp(activity, 2), 0, dp(activity, 4))
            }
            addView(summaryTextView)
            if (dirPath.isNotEmpty()) {
                addView(TextView(activity).apply {
                    text = "📁 $dirPath"
                    textSize = 11f
                    setTextColor(t.textSecondary)
                    maxLines = 1
                    ellipsize = TextUtils.TruncateAt.MIDDLE
                })
            }
        })

        val bindings = DownloadSummaryBindings(
            signature = signature,
            summaryText = summaryTextView
        )

        if (list.isEmpty()) {
            downloadSummaryBindings = bindings
            addEmptyState("尚未下載任何離線影片", "在節目選單、詳情頁或播放器中點擊「⬇ 離線下載」即可保存離線觀看")
            return
        }

        val actionBar = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, 0, 0, dp(activity, 10))
        }
        if (activeCount > 0) {
            actionBar.addView(UiHelpers.makeSecondaryButton(activity, "⏸ 全部暫停") {
                DownloadManager.pauseAll()
            }.apply {
                tag = "action:pause_all"
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 8)
                }
            })
        }
        actionBar.addView(UiHelpers.makeSecondaryButton(activity, "🗑 清空全部下載") {
            Dialogs.showConfirmDialog(
                activity,
                "刪除全部離線檔案？",
                "確定要移除所有已下載與進行中的離線任務嗎？此操作無法復原。",
                confirmLabel = "確定清空"
            ) {
                DownloadManager.deleteAll()
            }
        }.apply {
            tag = "action:clear_all"
        })
        bodyContainer.addView(actionBar)

        bodyContainer.addView(TextView(activity).apply {
            text = "✓ 已下載節目清單 (${groupedMap.size})"
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            setPadding(0, 0, 0, dp(activity, 6))
        })

        for (src in MediaSourceKind.entries) {
            val entries = bySource[src] ?: continue
            addCollapsibleSection(src, entries.size) {
                for ((epId, items) in entries) {
                    val first = items.first()
                    val showName = first.showName.ifEmpty { first.showId }
                    val cleanTitle = if (src != MediaSourceKind.TV && showName.isNotEmpty()) {
                        Parser.stripShowNameFromTitle(first.episodeTitle, showName)
                    } else {
                        first.episodeTitle
                    }
                    val (subLabel, hasActive) = formatShowSubLabel(items)

                    val row = LinearLayout(activity).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER_VERTICAL
                        setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
                        background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 12f))
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            bottomMargin = dp(activity, 6)
                        }
                    }
                    val thumb = ImageView(activity).apply {
                        scaleType = ImageView.ScaleType.CENTER_CROP
                        setBackgroundColor(t.surfaceSunken)
                        layoutParams = LinearLayout.LayoutParams(dp(activity, 108), dp(activity, 62))
                    }
                    ImageLoader.load(
                        thumb,
                        resolveDownloadPoster(epId),
                        reqWidth = 200,
                        reqHeight = 120,
                        fallbackRes = ShowChannels.resolveFallbackRes(first.showId, first.episodeTitle, epId)
                    )
                    row.addView(thumb)

                    val col = LinearLayout(activity).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(dp(activity, 12), 0, dp(activity, 8), 0)
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                    }
                    if (src == MediaSourceKind.TV && showName.isNotEmpty()) {
                        col.addView(TextView(activity).apply {
                            text = showName
                            textSize = 11f
                            setTypeface(null, Typeface.BOLD)
                            setTextColor(t.accentForeground)
                            gravity = Gravity.CENTER_VERTICAL
                            applyTvShowIcon(this, first.showId, first.episodeTitle, epId, sizeDp = 13)
                        })
                    }
                    col.addView(TextView(activity).apply {
                        text = cleanTitle
                        textSize = 14f
                        setTypeface(null, Typeface.BOLD)
                        setTextColor(t.textPrimary)
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                    })
                    val subLabelView = TextView(activity).apply {
                        text = subLabel
                        textSize = 12f
                        setTextColor(if (hasActive) t.accentForeground else t.textSecondary)
                    }
                    bindings.showSubLabels[epId] = subLabelView
                    col.addView(subLabelView)
                    row.addView(col)

                    val openBtn = UiHelpers.makeFocusableButton(activity, "開啟集數 (${items.size}) ›", selected = true, compact = true) {
                        selectedDownloadEpisodeId = epId
                        val firstPartKey = items.firstOrNull()?.let { "dl_part_action:${it.id}" } ?: "dl_ep_back"
                        renderTabAndBody(focusKeyOverride = firstPartKey)
                    }.apply {
                        tag = "dl_show_open:$epId"
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            marginEnd = dp(activity, 6)
                        }
                    }
                    bindings.showOpenBtns[epId] = openBtn
                    row.addView(openBtn)
                    row.addView(UiHelpers.makeSecondaryButton(activity, "🗑 刪除") {
                        Dialogs.showConfirmDialog(
                            activity,
                            "刪除節目離線檔案？",
                            "確定要刪除「$cleanTitle」的全部 ${items.size} 個離線分集嗎？",
                            confirmLabel = "刪除"
                        ) {
                            DownloadManager.deleteByEpisode(epId)
                        }
                    }.apply {
                        tag = "dl_show_del:$epId"
                    })
                    bodyContainer.addView(row)
                }
            }
        }
        downloadSummaryBindings = bindings
    }

    private fun renderDownloadShowEpisodes(
        episodeId: String,
        items: List<TvDownloadItem>
    ) {
        val t = SettingsManager.activeTheme
        val first = items.first()
        val src = UiHelpers.detectMediaSource(first.showId, first.episodeId, first.showName, first.partUrl)
        val showName = first.showName.ifEmpty { first.showId }
        val cleanTitle = if (src != MediaSourceKind.TV && showName.isNotEmpty()) {
            Parser.stripShowNameFromTitle(first.episodeTitle, showName)
        } else {
            first.episodeTitle
        }
        val posterUrl = resolveDownloadPoster(episodeId)
        val fullParts = items.map { CatalogPart(label = it.partLabel, url = it.partUrl, streamUrl = it.streamUrl) }
        val fullEpisode = CatalogEpisode(
            id = first.episodeId,
            title = first.episodeTitle,
            date = first.date,
            url = first.partUrl,
            showId = first.showId,
            showName = first.showName,
            poster = posterUrl,
            parts = fullParts
        )

        val headerRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderSeparator, dpf(activity, 12f))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(activity, 10)
            }
        }
        headerRow.addView(UiHelpers.makeSecondaryButton(activity, "← 返回節目清單") {
            selectedDownloadEpisodeId = null
            renderTabAndBody(focusKeyOverride = "dl_show_open:$episodeId")
        }.apply {
            tag = "dl_ep_back"
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginEnd = dp(activity, 10)
            }
        })
        headerRow.addView(LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            addView(TextView(activity).apply {
                text = cleanTitle
                textSize = 15f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            })
            addView(TextView(activity).apply {
                text = if (showName.isNotEmpty()) "$showName · 共 ${items.size} 集" else "共 ${items.size} 集"
                textSize = 12f
                setTextColor(t.textSecondary)
                gravity = Gravity.CENTER_VERTICAL
                if (src == MediaSourceKind.TV) {
                    applyTvShowIcon(this, first.showId, first.episodeTitle, episodeId, sizeDp = 14)
                }
            })
        })
        headerRow.addView(UiHelpers.makeSecondaryButton(activity, "🗑 刪除整部") {
            Dialogs.showConfirmDialog(
                activity,
                "刪除節目離線檔案？",
                "確定要刪除「$cleanTitle」的全部 ${items.size} 個離線分集嗎？",
                confirmLabel = "刪除"
            ) {
                selectedDownloadEpisodeId = null
                DownloadManager.deleteByEpisode(episodeId)
            }
        }.apply {
            tag = "dl_ep_del"
        })
        bodyContainer.addView(headerRow)

        val epBindings = DownloadEpisodeBindings(buildEpisodeSignature(episodeId, items))
        items.forEachIndexed { idx, item ->
            val row = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
                background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 12f))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 6)
                }
            }
            val thumb = ImageView(activity).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                setBackgroundColor(t.surfaceSunken)
                layoutParams = LinearLayout.LayoutParams(dp(activity, 108), dp(activity, 62))
            }
            ImageLoader.load(
                thumb,
                posterUrl,
                reqWidth = 200,
                reqHeight = 120,
                fallbackRes = ShowChannels.resolveFallbackRes(first.showId, first.episodeTitle, episodeId)
            )
            row.addView(thumb)

            val col = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(activity, 12), 0, dp(activity, 8), 0)
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            col.addView(TextView(activity).apply {
                text = item.partLabel
                textSize = 14f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            })
            val statusTxtView = TextView(activity).apply {
                text = formatPartStatusText(item)
                textSize = 12f
                setTextColor(if (item.status == TvDownloadStatus.COMPLETED) t.accentForeground else t.textSecondary)
            }
            col.addView(statusTxtView)
            var progressBar: ProgressBar? = null
            if (item.status == TvDownloadStatus.DOWNLOADING || item.status == TvDownloadStatus.PAUSED) {
                progressBar = ProgressBar(activity, null, android.R.attr.progressBarStyleHorizontal).apply {
                    max = 100
                    progress = item.progressPercent
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 4)).apply {
                        topMargin = dp(activity, 5)
                    }
                }
                col.addView(progressBar)
            }
            epBindings.partBindings[item.id] = DownloadPartRowBinding(statusTxtView, progressBar)
            row.addView(col)

            val fileReady = item.status == TvDownloadStatus.COMPLETED && File(item.localFilePath).exists()
            if (fileReady) {
                row.addView(UiHelpers.makeFocusableButton(activity, "▶ 離線播放", selected = true, compact = true) {
                    onPlayEpisode(fullEpisode, idx)
                }.apply {
                    tag = "dl_part_action:${item.id}"
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginEnd = dp(activity, 6)
                    }
                })
            } else if (item.status == TvDownloadStatus.DOWNLOADING) {
                row.addView(UiHelpers.makeSecondaryButton(activity, "⏸ 暫停") {
                    DownloadManager.pause(item.id)
                }.apply {
                    tag = "dl_part_action:${item.id}"
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginEnd = dp(activity, 6)
                    }
                })
            } else {
                row.addView(UiHelpers.makeFocusableButton(activity, if (item.status == TvDownloadStatus.FAILED) "↻ 重試" else "↻ 繼續下載", compact = true) {
                    DownloadManager.resume(activity, item.id)
                }.apply {
                    tag = "dl_part_action:${item.id}"
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginEnd = dp(activity, 6)
                    }
                })
            }

            row.addView(UiHelpers.makeSecondaryButton(activity, "🗑 刪除") {
                DownloadManager.delete(item.id)
            }.apply {
                tag = "dl_part_del:${item.id}"
            })
            bodyContainer.addView(row)
        }
        downloadEpisodeBindings = epBindings

        bodyContainer.addView(UiHelpers.makeSecondaryButton(activity, "查看詳情與更多集數") {
            onOpenSourceDetail(fullEpisode)
        }.apply {
            tag = "dl_ep_detail"
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(activity, 12)
                gravity = Gravity.CENTER_HORIZONTAL
            }
        })
    }

    private fun renderFavoritesTab(focusSectionSource: MediaSourceKind? = null): View? {
        val favs = FavoritesManager.favoriteEpisodes()
        if (favs.isEmpty()) {
            addEmptyState("尚未收藏任何影片", "在節目卡片、詳情頁或播放頁點擊「收藏」即可加入")
            return null
        }
        bodyContainer.addView(UiHelpers.makeSecondaryButton(activity, "🗑 清空全部收藏") {
            Dialogs.showConfirmDialog(
                activity,
                "清空全部收藏？",
                "確定要刪除所有已收藏的節目與影劇嗎？此操作無法復原。",
                confirmLabel = "確定清空"
            ) {
                FavoritesManager.clearAll()
            }
        }.apply {
            tag = "fav:clear_all"
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(activity, 8)
            }
        })

        var headerFocus: View? = null
        val grouped = favs.groupBy { UiHelpers.detectMediaSource(it.showId, it.id, it.showName, it.url) }
        for (src in MediaSourceKind.entries) {
            val list = grouped[src] ?: continue
            val header = addCollapsibleSection(src, list.size) {
                for (ep in list) {
                    addEpisodeRow(
                        ep = ep,
                        src = src,
                        subtitle = "${ep.showName} · ${ep.date}",
                        trailingBtnText = "取消收藏",
                        onTrailingClick = { FavoritesManager.removeFavorite(ep.id) }
                    )
                }
            }
            if (focusSectionSource == src) headerFocus = header
        }
        return headerFocus
    }

    private fun renderHistoryTab(focusSectionSource: MediaSourceKind? = null): View? {
        val records = PlaybackHistoryManager.allRecordsSorted()
        if (records.isEmpty()) {
            addEmptyState("尚無觀看紀錄", "觀看任何節目或影劇後，進度會自動紀錄在此")
            return null
        }
        bodyContainer.addView(UiHelpers.makeSecondaryButton(activity, "🗑 清空觀看紀錄") {
            Dialogs.showConfirmDialog(
                activity,
                "清空觀看紀錄？",
                "確定要刪除所有觀看進度與紀錄嗎？此操作無法復原。",
                confirmLabel = "確定清空"
            ) {
                PlaybackHistoryManager.clearAllHistory()
            }
        }.apply {
            tag = "hist:clear_all"
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(activity, 8)
            }
        })

        var headerFocus: View? = null
        // One row per show item (merged across parts), different sources kept
        // separate, ordered by latest watch time (newest first) — a flat list,
        // each row badged with its source.
        for (rec in PlaybackHistoryManager.latestPerShowGrouped()) {
            val src = UiHelpers.detectMediaSource(rec.episode?.showId.orEmpty(), rec.episodeId, rec.effectiveShowName, rec.episode?.url.orEmpty())
            val ep = rec.episode ?: CatalogEpisode(
                id = rec.episodeId,
                title = rec.effectiveTitle,
                date = "",
                url = rec.episodeId,
                showName = rec.effectiveShowName,
                poster = rec.effectiveThumbnail
            )
            val pct = (rec.progress * 100).toInt()
            val sub = "${rec.partLabel} · ${rec.positionFormatted} / ${rec.durationFormatted} ($pct%)"
            addEpisodeRow(
                ep = ep,
                src = src,
                subtitle = sub,
                trailingBtnText = "移除",
                overridePartIdx = rec.partIndex,
                onTrailingClick = { PlaybackHistoryManager.clearRecord(rec.episodeId, rec.partLabel) }
            )
            if (focusSectionSource == src && headerFocus == null) {
                headerFocus = bodyContainer.getChildAt(bodyContainer.childCount - 1)
            }
        }
        return headerFocus
    }

    private fun addEpisodeRow(
        ep: CatalogEpisode,
        src: MediaSourceKind,
        subtitle: String,
        trailingBtnText: String,
        overridePartIdx: Int? = null,
        onTrailingClick: () -> Unit
    ) {
        val t = SettingsManager.activeTheme
        val row = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
            background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 12f))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(activity, 6)
            }
        }
        val thumb = ImageView(activity).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            setBackgroundColor(t.surfaceSunken)
            layoutParams = LinearLayout.LayoutParams(dp(activity, 108), dp(activity, 62))
        }
        val epPoster = (ep.poster.ifEmpty { ep.backdrop }).let { if (it.contains("image.tmdb.org")) "" else it }
        ImageLoader.load(
            thumb,
            epPoster,
            reqWidth = 200,
            reqHeight = 120,
            fallbackRes = ShowChannels.resolveFallbackRes(ep.showId, ep.title, ep.id)
        )
        row.addView(thumb)

        val col = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(activity, 12), 0, dp(activity, 8), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        val showLabel = ep.showName.ifEmpty { ShowChannels.getShowName(ep.showId) }
        // Badge showing where the item is from: TV show name, or the portal
        // source label for non-TV sources (so merged rows still indicate source).
        val sourceBadge = if (src == MediaSourceKind.TV) showLabel else showLabel.ifEmpty { src.label }
        if (sourceBadge.isNotEmpty()) {
            col.addView(TextView(activity).apply {
                text = sourceBadge
                textSize = 11f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.accentForeground)
                gravity = Gravity.CENTER_VERTICAL
                applyTvShowIcon(this, ep.showId, ep.title, ep.id, sizeDp = 13)
            })
        }
        col.addView(TextView(activity).apply {
            text = ep.title
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        })
        col.addView(TextView(activity).apply {
            text = subtitle
            textSize = 12f
            setTextColor(t.textSecondary)
        })
        row.addView(col)

        val primaryLabel = when {
            overridePartIdx != null -> "▶ 續播"
            src == MediaSourceKind.TV && ep.parts.isNotEmpty() -> "▶ 選集 / 播放"
            else -> "開啟詳情"
        }
        val keyPrefix = if (overridePartIdx != null) "hist:${ep.id}" else "fav:${ep.id}"
        row.addView(UiHelpers.makeFocusableButton(activity, primaryLabel, selected = true, compact = true) {
            if (overridePartIdx != null && ep.parts.isNotEmpty()) {
                onPlayEpisode(ep, overridePartIdx.coerceIn(0, ep.parts.lastIndex))
            } else if (src == MediaSourceKind.TV && ep.parts.isNotEmpty()) {
                Dialogs.showEpisodeQuickActionDialog(activity, ep) { partIdx ->
                    onPlayEpisode(ep, partIdx)
                }
            } else {
                onOpenSourceDetail(ep)
            }
        }.apply {
            tag = "$keyPrefix:primary"
        })
        if (overridePartIdx != null && src != MediaSourceKind.TV) {
            row.addView(UiHelpers.makeSecondaryButton(activity, "詳情") {
                onOpenSourceDetail(ep)
            }.apply {
                tag = "$keyPrefix:detail"
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(activity, 6)
                }
            })
        }
        row.addView(UiHelpers.makeSecondaryButton(activity, trailingBtnText) { onTrailingClick() }.apply {
            tag = "$keyPrefix:trailing"
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(activity, 6)
            }
        })
        bodyContainer.addView(row)
    }

    private fun addCollapsibleSection(source: MediaSourceKind, count: Int, populate: () -> Unit): View {
        val expanded = expandedSources[source] ?: true
        val header = UiHelpers.makeFocusableButton(
            activity,
            "${source.emoji} ${source.label} ($count)   ${if (expanded) "▾" else "▸"}",
            selected = false
        ) {
            expandedSources[source] = !expanded
            renderTabAndBody(focusSectionSource = source)
        }.apply {
            tag = "section:${source.name}"
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(activity, 6)
                bottomMargin = dp(activity, 6)
            }
        }
        bodyContainer.addView(header)
        if (expanded) populate()
        return header
    }

    private fun addEmptyState(title: String, subtitle: String) {
        val t = SettingsManager.activeTheme
        bodyContainer.addView(LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(activity, 20), dp(activity, 48), dp(activity, 20), dp(activity, 48))
            addView(TextView(activity).apply {
                text = title
                textSize = 17f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
            })
            addView(TextView(activity).apply {
                text = subtitle
                textSize = 13f
                setTextColor(t.textSecondary)
                setPadding(0, dp(activity, 6), 0, 0)
            })
        })
    }
}
