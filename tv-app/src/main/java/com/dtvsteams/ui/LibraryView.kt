package com.dtvsteams.ui

import android.app.Activity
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
    private lateinit var bodyContainer: LinearLayout

    private val listener: () -> Unit = { activity.runOnUiThread { renderTabAndBody() } }

    init {
        buildLayout()
        FavoritesManager.addListener(listener)
        PlaybackHistoryManager.addListener(listener)
        DownloadManager.addListener(listener)
        renderTabAndBody()
        requestInitialFocus()
    }

    fun requestInitialFocus() {
        root.post {
            if (!bodyContainer.requestFocus()) backBtn.requestFocus()
        }
    }

    fun destroy() {
        FavoritesManager.removeListener(listener)
        PlaybackHistoryManager.removeListener(listener)
        DownloadManager.removeListener(listener)
    }

    fun rebuildTheme() {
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
        root.addView(ScrollView(activity).apply {
            isFocusable = false
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
            addView(bodyContainer)
        })
    }

    private fun renderTabAndBody(focusTabIdx: Int? = null, focusSectionSource: MediaSourceKind? = null) {
        tabRow.removeAllViews()
        var focusTarget: View? = null
        val tabs = listOf(
            "♥ 我的收藏 (${FavoritesManager.count()})",
            "🕒 觀看紀錄 (${PlaybackHistoryManager.latestPerShowGrouped().size})",
            "⬇ 離線下載 (${DownloadManager.completedCount()})"
        )
        tabs.forEachIndexed { idx, label ->
            val btn = UiHelpers.makeFocusableButton(activity, label, selected = idx == currentTab, compact = true) {
                currentTab = idx
                selectedDownloadEpisodeId = null
                renderTabAndBody(focusTabIdx = idx)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginEnd = dp(activity, 8)
                }
            }
            tabRow.addView(btn)
            if (focusTabIdx == idx) focusTarget = btn
        }

        bodyContainer.removeAllViews()
        when (currentTab) {
            0 -> renderFavoritesTab(focusSectionSource)?.let { if (focusTarget == null) focusTarget = it }
            1 -> renderHistoryTab(focusSectionSource)?.let { if (focusTarget == null) focusTarget = it }
            else -> renderDownloadsTab()
        }
        focusTarget?.requestFocus()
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

        val groupedMap = linkedMapOf<String, MutableList<com.dtvsteams.services.TvDownloadItem>>()
        for (item in list) {
            groupedMap.getOrPut(item.episodeId) { mutableListOf() }.add(item)
        }
        val usedMb = DownloadManager.totalDownloadedBytes() / (1024.0 * 1024.0)
        val availGb = DownloadManager.availableStorageBytes() / (1024.0 * 1024.0 * 1024.0)
        val activeCount = DownloadManager.activeCount()
        val pausedCount = list.count { it.status == TvDownloadStatus.PAUSED || it.status == TvDownloadStatus.IDLE }
        val dirPath = DownloadManager.downloadDirPath()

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
            val statusParts = mutableListOf<String>()
            if (activeCount > 0) statusParts.add("$activeCount 下載中")
            if (pausedCount > 0) statusParts.add("$pausedCount 已暫停")
            val statusSuffix = if (statusParts.isEmpty()) "" else " (${statusParts.joinToString(" · ")})"
            addView(TextView(activity).apply {
                text = "%.1f MB • %d 部節目%s   ·   裝置可用 %.1f GB".format(usedMb, groupedMap.size, statusSuffix, availGb)
                textSize = 15f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
                setPadding(0, dp(activity, 2), 0, dp(activity, 4))
            })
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

        if (list.isEmpty()) {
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
        })
        bodyContainer.addView(actionBar)

        bodyContainer.addView(TextView(activity).apply {
            text = "✓ 已下載節目清單 (${groupedMap.size})"
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            setPadding(0, 0, 0, dp(activity, 6))
        })

        val bySource = groupedMap.entries.groupBy { (_, items) ->
            val first = items.first()
            UiHelpers.detectMediaSource(first.showId, first.episodeId, first.showName, first.partUrl)
        }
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
                    col.addView(TextView(activity).apply {
                        text = subLabel
                        textSize = 12f
                        setTextColor(if (showActive > 0) t.accentForeground else t.textSecondary)
                    })
                    row.addView(col)

                    row.addView(UiHelpers.makeFocusableButton(activity, "開啟集數 (${items.size}) ›", selected = true, compact = true) {
                        selectedDownloadEpisodeId = epId
                        renderTabAndBody()
                    }.apply {
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            marginEnd = dp(activity, 6)
                        }
                    })
                    row.addView(UiHelpers.makeSecondaryButton(activity, "🗑 刪除") {
                        Dialogs.showConfirmDialog(
                            activity,
                            "刪除節目離線檔案？",
                            "確定要刪除「$cleanTitle」的全部 ${items.size} 個離線分集嗎？",
                            confirmLabel = "刪除"
                        ) {
                            DownloadManager.deleteByEpisode(epId)
                        }
                    })
                    bodyContainer.addView(row)
                }
            }
        }
    }

    private fun renderDownloadShowEpisodes(
        episodeId: String,
        items: List<com.dtvsteams.services.TvDownloadItem>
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
            renderTabAndBody()
        }.apply {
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
        })
        bodyContainer.addView(headerRow)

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
            val dlMb = item.downloadedBytes / (1024.0 * 1024.0)
            val totMb = item.totalBytes / (1024.0 * 1024.0)
            val speedMb = item.speedBytesPerSec / (1024.0 * 1024.0)
            val statusTxt = when (item.status) {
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
            col.addView(TextView(activity).apply {
                text = statusTxt
                textSize = 12f
                setTextColor(if (item.status == TvDownloadStatus.COMPLETED) t.accentForeground else t.textSecondary)
            })
            if (item.status == TvDownloadStatus.DOWNLOADING || item.status == TvDownloadStatus.PAUSED) {
                col.addView(ProgressBar(activity, null, android.R.attr.progressBarStyleHorizontal).apply {
                    max = 100
                    progress = item.progressPercent
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 4)).apply {
                        topMargin = dp(activity, 5)
                    }
                })
            }
            row.addView(col)

            val fileReady = item.status == TvDownloadStatus.COMPLETED && File(item.localFilePath).exists()
            if (fileReady) {
                row.addView(UiHelpers.makeFocusableButton(activity, "▶ 離線播放", selected = true, compact = true) {
                    onPlayEpisode(fullEpisode, idx)
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginEnd = dp(activity, 6)
                    }
                })
            } else if (item.status == TvDownloadStatus.DOWNLOADING) {
                row.addView(UiHelpers.makeSecondaryButton(activity, "⏸ 暫停") {
                    DownloadManager.pause(item.id)
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginEnd = dp(activity, 6)
                    }
                })
            } else {
                row.addView(UiHelpers.makeFocusableButton(activity, if (item.status == TvDownloadStatus.FAILED) "↻ 重試" else "↻ 繼續下載", compact = true) {
                    DownloadManager.resume(activity, item.id)
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginEnd = dp(activity, 6)
                    }
                })
            }

            row.addView(UiHelpers.makeSecondaryButton(activity, "🗑 刪除") {
                DownloadManager.delete(item.id)
            })
            bodyContainer.addView(row)
        }

        bodyContainer.addView(UiHelpers.makeSecondaryButton(activity, "查看詳情與更多集數") {
            onOpenSourceDetail(fullEpisode)
        }.apply {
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
        })
        if (overridePartIdx != null && src != MediaSourceKind.TV) {
            row.addView(UiHelpers.makeSecondaryButton(activity, "詳情") {
                onOpenSourceDetail(ep)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(activity, 6)
                }
            })
        }
        row.addView(UiHelpers.makeSecondaryButton(activity, trailingBtnText) { onTrailingClick() }.apply {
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
