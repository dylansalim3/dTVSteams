package com.dtvsteams.ui

import android.app.Activity
import android.graphics.Typeface
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.CatalogPart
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
            "🕒 觀看紀錄 (${PlaybackHistoryManager.allRecordsSorted().size})",
            "⬇ 離線下載 (${DownloadManager.completedCount()})"
        )
        tabs.forEachIndexed { idx, label ->
            val btn = UiHelpers.makeFocusableButton(activity, label, selected = idx == currentTab, compact = true) {
                currentTab = idx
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

    private fun renderDownloadsTab() {
        val t = SettingsManager.activeTheme
        val list = DownloadManager.allItemsSorted()
        val usedMb = DownloadManager.totalDownloadedBytes() / (1024.0 * 1024.0)
        val availGb = DownloadManager.availableStorageBytes() / (1024.0 * 1024.0 * 1024.0)

        bodyContainer.addView(TextView(activity).apply {
            text = "已下載：%.1f MB   ·   裝置可用空間：%.1f GB".format(usedMb, availGb)
            textSize = 12f
            setTextColor(t.textSecondary)
            setPadding(0, 0, 0, dp(activity, 8))
        })

        if (list.isEmpty()) {
            addEmptyState("尚未下載任何離線影片", "在節目選單、詳情頁或播放器中點擊「⬇ 離線下載」即可保存離線觀看")
            return
        }

        val actionBar = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, 0, 0, dp(activity, 10))
        }
        if (DownloadManager.activeCount() > 0) {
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

        for (item in list) {
            val row = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
                background = TvDrawables.focusableSurface(t.surfaceSecondary, t.borderSeparator, t.accent, t.surfacePrimary, dpf(activity, 12f))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 6)
                }
            }

            val col = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginEnd = dp(activity, 10)
                }
            }
            col.addView(TextView(activity).apply {
                text = "${item.episodeTitle} · ${item.partLabel}"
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
                TvDownloadStatus.COMPLETED -> "✓ 已下載 · %.1f MB".format(dlMb)
                TvDownloadStatus.DOWNLOADING -> if (item.totalBytes > 0) {
                    "下載中 ${item.progressPercent}% (%.1f / %.1f MB · %.1f MB/s)".format(dlMb, totMb, speedMb)
                } else {
                    "下載中 %.1f MB · %.1f MB/s".format(dlMb, speedMb)
                }
                TvDownloadStatus.PAUSED -> "已暫停 ${item.progressPercent}% (%.1f MB)".format(dlMb)
                TvDownloadStatus.FAILED -> "失敗：${item.error ?: "請重試"}"
                TvDownloadStatus.IDLE -> "等待中..."
            }
            col.addView(TextView(activity).apply {
                text = statusTxt
                textSize = 12f
                setTextColor(if (item.status == TvDownloadStatus.COMPLETED) t.accentForeground else t.textSecondary)
            })
            row.addView(col)

            val fileReady = item.status == TvDownloadStatus.COMPLETED && File(item.localFilePath).exists()
            if (fileReady) {
                row.addView(UiHelpers.makeFocusableButton(activity, "▶ 離線播放", selected = true, compact = true) {
                    val offlineEp = CatalogEpisode(
                        id = item.episodeId,
                        title = item.episodeTitle,
                        date = item.date,
                        url = item.partUrl,
                        showId = item.showId,
                        showName = item.showName,
                        parts = listOf(CatalogPart(label = item.partLabel, url = item.partUrl, streamUrl = item.streamUrl))
                    )
                    onPlayEpisode(offlineEp, 0)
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
                row.addView(UiHelpers.makeFocusableButton(activity, "↻ 繼續下載", compact = true) {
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
        val grouped = records.groupBy {
            UiHelpers.detectMediaSource(it.episode?.showId.orEmpty(), it.episodeId, it.effectiveShowName, it.episode?.url.orEmpty())
        }
        for (src in MediaSourceKind.entries) {
            val list = grouped[src] ?: continue
            val header = addCollapsibleSection(src, list.size) {
                for (rec in list) {
                    val ep = rec.episode ?: CatalogEpisode(
                        id = rec.episodeId,
                        title = rec.effectiveTitle,
                        date = "",
                        url = rec.episodeId,
                        showName = rec.effectiveShowName,
                        poster = rec.effectiveThumbnail
                    )
                    val pct = (rec.progress * 100).toInt()
                    val sub = "${rec.effectiveShowName} · ${rec.partLabel} · ${rec.positionFormatted} / ${rec.durationFormatted} ($pct%)"
                    addEpisodeRow(
                        ep = ep,
                        src = src,
                        subtitle = sub,
                        trailingBtnText = "移除",
                        overridePartIdx = rec.partIndex,
                        onTrailingClick = { PlaybackHistoryManager.clearRecord(rec.episodeId, rec.partLabel) }
                    )
                }
            }
            if (focusSectionSource == src) headerFocus = header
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
        ImageLoader.load(thumb, ep.poster.ifEmpty { ep.backdrop }, reqWidth = 200, reqHeight = 120)
        row.addView(thumb)

        val col = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(activity, 12), 0, dp(activity, 8), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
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
