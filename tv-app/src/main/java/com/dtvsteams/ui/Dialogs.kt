package com.dtvsteams.ui

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Color
import android.graphics.Typeface
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.Parser
import com.dtvsteams.catalog.ShowChannel
import com.dtvsteams.catalog.ShowChannels
import com.dtvsteams.core.ImageLoader
import com.dtvsteams.services.AppThemes
import com.dtvsteams.services.AppUpdateInfo
import com.dtvsteams.services.DefaultHomePage
import com.dtvsteams.services.DownloadManager
import com.dtvsteams.services.FavoritesManager
import com.dtvsteams.services.MediaPrecacheManager
import com.dtvsteams.services.PlaybackHistoryManager
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.services.ShareHelper
import com.dtvsteams.services.SleepTimerManager
import com.dtvsteams.services.SleepTimerMode
import com.dtvsteams.services.TvDownloadStatus
import com.dtvsteams.services.TvDrawables
import com.dtvsteams.services.UpdateManager
import com.dtvsteams.ui.UiHelpers.dp
import com.dtvsteams.ui.UiHelpers.dpf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

object Dialogs {
    private fun showThemedDialog(
        activity: Activity,
        title: String,
        subtitle: String? = null,
        maxHeightDp: Int = 520,
        contentBuilder: (LinearLayout, AlertDialog) -> Unit
    ): AlertDialog {
        val t = SettingsManager.activeTheme
        val outer = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(activity, 20), dp(activity, 18), dp(activity, 20), dp(activity, 18))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderDefault, dpf(activity, 18f))
        }

        val headerRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val titleCol = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        titleCol.addView(TextView(activity).apply {
            text = title
            textSize = 18f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
        })
        if (!subtitle.isNullOrEmpty()) {
            titleCol.addView(TextView(activity).apply {
                text = subtitle
                textSize = 12f
                setTextColor(t.textSecondary)
                setPadding(0, dp(activity, 2), 0, 0)
            })
        }
        headerRow.addView(titleCol)

        val closeBtn = UiHelpers.makeSecondaryButton(activity, "✕ 關閉") {}
        headerRow.addView(closeBtn)
        outer.addView(headerRow)

        outer.addView(View(activity).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 1)).apply {
                topMargin = dp(activity, 12)
                bottomMargin = dp(activity, 12)
            }
            setBackgroundColor(t.borderSeparator)
        })

        val bodyContainer = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
        }
        val scroll = ScrollView(activity).apply {
            isFocusable = false
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
            addView(bodyContainer)
        }
        outer.addView(scroll)

        val dialog = AlertDialog.Builder(activity)
            .setView(outer)
            .create()
        dialog.window?.setBackgroundDrawableResource(android.R.color.transparent)
        closeBtn.setOnClickListener { dialog.dismiss() }
        contentBuilder(bodyContainer, dialog)
        dialog.show()

        dialog.window?.let { win ->
            val dm = activity.resources.displayMetrics
            val targetW = minOf((dm.widthPixels * 0.72f).toInt(), dp(activity, 740))
            val targetH = minOf((dm.heightPixels * 0.84f).toInt(), dp(activity, maxHeightDp + 120))
            win.setLayout(targetW, WindowManager.LayoutParams.WRAP_CONTENT)
            if (outer.measuredHeight > targetH) {
                win.setLayout(targetW, targetH)
            }
        }
        bodyContainer.post {
            if (!bodyContainer.requestFocus()) closeBtn.requestFocus()
        }
        return dialog
    }

    fun showConfirmDialog(
        activity: Activity,
        title: String,
        message: String,
        confirmLabel: String = "確認",
        onConfirm: () -> Unit
    ) {
        val t = SettingsManager.activeTheme
        showThemedDialog(activity, title, null) { container, dlg ->
            container.addView(TextView(activity).apply {
                text = message
                textSize = 14f
                setTextColor(t.textSecondary)
                setPadding(0, 0, 0, dp(activity, 16))
            })
            val row = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
            val cancelBtn = UiHelpers.makeSecondaryButton(activity, "取消") {
                dlg.dismiss()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            val okBtn = UiHelpers.makeFocusableButton(activity, confirmLabel, selected = true) {
                dlg.dismiss()
                onConfirm()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(activity, 10)
                }
            }
            row.addView(cancelBtn)
            row.addView(okBtn)
            container.addView(row)
        }
    }

    fun showSearchInputDialog(
        activity: Activity,
        title: String,
        hintText: String,
        initialQuery: String,
        recentQueries: List<String>,
        hotTags: List<String> = emptyList(),
        showGlobalSearchToggle: Boolean = false,
        onGlobalSearchToggled: ((Boolean) -> Unit)? = null,
        onSubmit: (String) -> Unit,
        onClearHistory: (() -> Unit)? = null
    ) {
        val t = SettingsManager.activeTheme
        showThemedDialog(activity, title, "輸入關鍵字或直接點選下方標籤") { container, dlg ->
            val inputRow = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(activity, 12), dp(activity, 4), dp(activity, 12), dp(activity, 4))
                background = TvDrawables.focusableSurface(t.surfacePrimary, t.borderDefault, t.accent, t.surfacePrimary, dpf(activity, 12f))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 12)
                }
            }
            val edit = EditText(activity).apply {
                hint = hintText
                setHintTextColor(t.textTertiary)
                setTextColor(t.textPrimary)
                textSize = 15f
                background = null
                maxLines = 1
                imeOptions = EditorInfo.IME_ACTION_SEARCH
                setText(initialQuery)
                setSelection(initialQuery.length)
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                setOnEditorActionListener { _, actionId, event ->
                    if (actionId == EditorInfo.IME_ACTION_SEARCH || event?.keyCode == KeyEvent.KEYCODE_ENTER) {
                        dlg.dismiss()
                        onSubmit(text.toString().trim())
                        true
                    } else false
                }
            }
            val goBtn = UiHelpers.makeFocusableButton(activity, "🔍 搜尋", selected = true, compact = true) {
                dlg.dismiss()
                onSubmit(edit.text.toString().trim())
            }
            val clearBtn = UiHelpers.makeSecondaryButton(activity, "清除") {
                dlg.dismiss()
                onSubmit("")
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(activity, 6)
                }
            }
            inputRow.addView(edit)
            inputRow.addView(goBtn)
            inputRow.addView(clearBtn)
            container.addView(inputRow)

            if (showGlobalSearchToggle) {
                val toggleCard = LinearLayout(activity).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
                    background = TvDrawables.pill(t.surfacePrimary, t.borderSeparator, dpf(activity, 12f))
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 12)
                    }
                }
                val noticeView = TextView(activity).apply {
                    textSize = 11.5f
                    setTextColor(t.textSecondary)
                    setPadding(0, dp(activity, 6), 0, 0)
                }
                lateinit var toggleBtn: TextView
                fun syncToggleUi(enabled: Boolean) {
                    toggleBtn.text = if (enabled) {
                        "🌐 全局搜索（搜尋全部片源）：已開啟"
                    } else {
                        "🌐 全局搜索（搜尋全部片源）：已關閉"
                    }
                    val bg = if (enabled) t.accent else t.surfaceSecondary
                    val fg = if (enabled) t.onAccent else t.textPrimary
                    val border = if (enabled) t.accent else t.borderDefault
                    toggleBtn.setTextColor(TvDrawables.textColorSelector(fg, t.onAccent))
                    toggleBtn.background = TvDrawables.focusableButton(
                        bgColor = bg,
                        borderColor = border,
                        focusBgColor = t.accent,
                        focusBorderColor = Color.WHITE,
                        radiusPx = dpf(activity, 10f)
                    )
                    noticeView.text = if (enabled) {
                        "⏱ 已開啟全局搜索：將同時查詢全部片源，搜尋速度會較單片源慢。"
                    } else {
                        "⏱ 已關閉全局搜索：僅搜尋目前片源，速度較快（開啟全局搜索將同時查詢全部片源，速度會較慢）。"
                    }
                }
                toggleBtn = UiHelpers.makeFocusableButton(activity, "", selected = SettingsManager.globalSearchEnabled, compact = true) {
                    val next = !SettingsManager.globalSearchEnabled
                    SettingsManager.setGlobalSearchEnabled(next)
                    syncToggleUi(next)
                    onGlobalSearchToggled?.invoke(next)
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                }
                syncToggleUi(SettingsManager.globalSearchEnabled)
                toggleCard.addView(toggleBtn)
                toggleCard.addView(noticeView)
                container.addView(toggleCard)
            }

            if (recentQueries.isNotEmpty()) {
                val head = LinearLayout(activity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(0, dp(activity, 4), 0, dp(activity, 6))
                }
                head.addView(TextView(activity).apply {
                    text = "最近搜尋"
                    textSize = 13f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(t.textSecondary)
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                })
                if (onClearHistory != null) {
                    head.addView(UiHelpers.makeSecondaryButton(activity, "清空紀錄") {
                        onClearHistory()
                        dlg.dismiss()
                    })
                }
                container.addView(head)

                val row = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
                for (q in recentQueries) {
                    row.addView(UiHelpers.makeChip(activity, q, q == initialQuery) {
                        dlg.dismiss()
                        onSubmit(q)
                    }.apply {
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            marginEnd = dp(activity, 6)
                        }
                    })
                }
                container.addView(HorizontalScrollView(activity).apply {
                    isHorizontalScrollBarEnabled = false
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 10)
                    }
                    addView(row)
                })
            }

            if (hotTags.isNotEmpty()) {
                container.addView(TextView(activity).apply {
                    text = "熱門標籤"
                    textSize = 13f
                    setTypeface(null, Typeface.BOLD)
                    setTextColor(t.textSecondary)
                    setPadding(0, dp(activity, 4), 0, dp(activity, 6))
                })
                val row = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
                for (tag in hotTags) {
                    row.addView(UiHelpers.makeChip(activity, tag, tag == initialQuery) {
                        dlg.dismiss()
                        onSubmit(tag)
                    }.apply {
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            marginEnd = dp(activity, 6)
                        }
                    })
                }
                container.addView(HorizontalScrollView(activity).apply {
                    isHorizontalScrollBarEnabled = false
                    addView(row)
                })
            }
        }
    }

    fun showEpisodeQuickActionDialog(
        activity: Activity,
        episode: CatalogEpisode,
        onPlayPart: (Int) -> Unit
    ) {
        val t = SettingsManager.activeTheme
        val showName = episode.showName.ifEmpty { ShowChannels.getShowName(episode.showId) }
        val loc = Parser.extractLocation(episode.title)
        val sub = listOf(showName, episode.date, loc).filter { it.isNotEmpty() }.joinToString(" · ")

        showThemedDialog(activity, Parser.stripShowNameFromTitle(episode.title, showName), sub) { container, dlg ->
            if (episode.overview.isNotEmpty()) {
                container.addView(TextView(activity).apply {
                    text = episode.overview
                    textSize = 13f
                    setTextColor(t.textSecondary)
                    setPadding(0, 0, 0, dp(activity, 12))
                })
            }

            val resumeIdx = UiHelpers.resolveSmartResumePartIndex(episode)
            val resumePart = episode.parts.getOrNull(resumeIdx)
            val resumeRec = resumePart?.let { PlaybackHistoryManager.getRecord(episode.id, it.label) }
            val primaryLabel = if (resumeRec != null) {
                "▶ 繼續播放 ${resumePart.label} (${resumeRec.positionFormatted})"
            } else {
                "▶ 立即播放 ${resumePart?.label ?: "Part 1"}"
            }
            container.addView(UiHelpers.makeFocusableButton(activity, primaryLabel, selected = true) {
                dlg.dismiss()
                onPlayPart(resumeIdx)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 10)
                }
            })

            val partRow = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
            }
            val useEqualWeight = episode.parts.size <= 4
            episode.parts.forEachIndexed { idx, part ->
                val rec = PlaybackHistoryManager.getRecord(episode.id, part.label)
                val isDownloaded = DownloadManager.isDownloaded(episode.id, part.label)
                val badge = buildString {
                    if (isDownloaded) append(" ⬇")
                    if (rec?.isCompleted == true) append(" ✓")
                    else if (rec != null) append(" ▶")
                }
                partRow.addView(UiHelpers.makeSecondaryButton(activity, "${part.label}$badge") {
                    dlg.dismiss()
                    onPlayPart(idx)
                }.apply {
                    layoutParams = if (useEqualWeight) {
                        LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                            if (idx > 0) marginStart = dp(activity, 6)
                        }
                    } else {
                        LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            if (idx > 0) marginStart = dp(activity, 6)
                        }
                    }
                })
            }
            if (useEqualWeight) {
                partRow.layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 10)
                }
                container.addView(partRow)
            } else {
                container.addView(HorizontalScrollView(activity).apply {
                    isHorizontalScrollBarEnabled = false
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 10)
                    }
                    addView(partRow)
                })
            }

            val actionRow = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
            val isFav = FavoritesManager.isFavorite(episode.id)
            lateinit var favBtn: TextView
            favBtn = UiHelpers.makeSecondaryButton(activity, if (isFav) "♥ 已收藏" else "♡ 加入收藏") {
                val nowFav = FavoritesManager.toggleFavorite(episode)
                favBtn.text = if (nowFav) "♥ 已收藏" else "♡ 加入收藏"
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            val downloadBtn = UiHelpers.makeSecondaryButton(activity, "⬇ 離線下載") {
                dlg.dismiss()
                showDownloadPickerDialog(activity, episode)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(activity, 8)
                }
            }
            val shareBtn = UiHelpers.makeSecondaryButton(activity, "分享連結") {
                dlg.dismiss()
                showShareDialog(activity, episode, resumeIdx)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(activity, 8)
                }
            }
            actionRow.addView(favBtn)
            actionRow.addView(downloadBtn)
            actionRow.addView(shareBtn)
            container.addView(actionRow)
        }
    }

    fun showDownloadPickerDialog(
        activity: Activity,
        episode: CatalogEpisode
    ) {
        val parts = episode.parts
        if (parts.isEmpty()) {
            Toast.makeText(activity, "尚無可下載的影片分段", Toast.LENGTH_SHORT).show()
            return
        }
        if (parts.size == 1) {
            val part = parts[0]
            if (DownloadManager.isDownloaded(episode.id, part.label)) {
                Toast.makeText(activity, "「${part.label}」已在離線下載清單中", Toast.LENGTH_SHORT).show()
                return
            }
            DownloadManager.enqueueParts(activity, episode, listOf(0))
            Toast.makeText(activity, "已加入背景離線下載：${episode.title}", Toast.LENGTH_SHORT).show()
            return
        }

        val t = SettingsManager.activeTheme
        val selected = mutableSetOf<Int>()
        parts.forEachIndexed { idx, p ->
            if (!DownloadManager.isDownloaded(episode.id, p.label) && !DownloadManager.isDownloading(episode.id, p.label)) {
                selected.add(idx)
            }
        }
        showThemedDialog(activity, "⬇ 離線下載選擇", episode.title) { container, dlg ->
            val checkBtns = mutableMapOf<Int, TextView>()
            fun refreshRow(idx: Int, btn: TextView) {
                val p = parts[idx]
                val item = DownloadManager.getItem(episode.id, p.label)
                val statusHint = when (item?.status) {
                    TvDownloadStatus.COMPLETED -> "✓ 已下載"
                    TvDownloadStatus.DOWNLOADING -> "下載中 ${item.progressPercent}%"
                    TvDownloadStatus.PAUSED -> "已暫停 ${item.progressPercent}%"
                    TvDownloadStatus.FAILED -> "失敗 (可重試)"
                    else -> if (selected.contains(idx)) "☑ 待下載" else "☐ 未選"
                }
                val active = selected.contains(idx)
                btn.text = "${p.label}   ·   $statusHint"
                btn.setTextColor(TvDrawables.textColorSelector(if (active) t.onAccent else t.textPrimary, t.onAccent))
                btn.background = TvDrawables.focusableButton(
                    bgColor = if (active) t.accent else t.surfacePrimary,
                    borderColor = if (active) t.accent else t.borderDefault,
                    focusBgColor = t.accent,
                    focusBorderColor = Color.WHITE,
                    radiusPx = dpf(activity, 10f)
                )
            }

            parts.forEachIndexed { idx, p ->
                val done = DownloadManager.isDownloaded(episode.id, p.label)
                lateinit var btn: TextView
                btn = UiHelpers.makeFocusableButton(activity, p.label, selected = selected.contains(idx), compact = true) {
                    if (done) {
                        Toast.makeText(activity, "「${p.label}」已下載完成，可直接在播放器或媒體庫觀看", Toast.LENGTH_SHORT).show()
                        return@makeFocusableButton
                    }
                    if (!selected.add(idx)) selected.remove(idx)
                    refreshRow(idx, btn)
                }.apply {
                    gravity = Gravity.START or Gravity.CENTER_VERTICAL
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 6)
                    }
                }
                checkBtns[idx] = btn
                refreshRow(idx, btn)
                container.addView(btn)
            }

            val bottomActions = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                setPadding(0, dp(activity, 8), 0, 0)
            }
            val selectAllBtn = UiHelpers.makeSecondaryButton(activity, "全選未下載") {
                parts.forEachIndexed { idx, p ->
                    if (!DownloadManager.isDownloaded(episode.id, p.label)) selected.add(idx)
                }
                checkBtns.forEach { (idx, b) -> refreshRow(idx, b) }
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            val startBtn = UiHelpers.makeFocusableButton(activity, "⬇ 開始下載 (${selected.size})", selected = true) {
                if (selected.isEmpty()) {
                    Toast.makeText(activity, "請先選擇至少一個分段或劇集", Toast.LENGTH_SHORT).show()
                    return@makeFocusableButton
                }
                DownloadManager.enqueueParts(activity, episode, selected.sorted())
                dlg.dismiss()
                Toast.makeText(activity, "已開始背景下載 ${selected.size} 個項目", Toast.LENGTH_SHORT).show()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(activity, 8)
                }
            }
            bottomActions.addView(selectAllBtn)
            bottomActions.addView(startBtn)
            container.addView(bottomActions)
        }
    }

    fun showChannelPicker(
        activity: Activity,
        activeId: String,
        onSelectShow: (ShowChannel) -> Unit,
        onSelectDuboku: () -> Unit,
        onSelectKubb: () -> Unit,
        onSelectXiaobao: () -> Unit,
        onSelectNunuyy: () -> Unit = {},
        onSelectHuarenok: () -> Unit = {},
        onSelectKkys20: () -> Unit = {},
        onSelectGirigiri: () -> Unit = {},
        onSelectKazumi: () -> Unit = {},
        onSelectXifanacg: () -> Unit = {}
    ) {
        val t = SettingsManager.activeTheme
        showThemedDialog(activity, "切換節目頻道 (Channels)", "選擇想觀賞的綜藝節目或影劇專區") { container, dlg ->
            val portals = listOf(
                Triple("🎬 獨播庫", "Duboku · 港劇 / 陸劇", "duboku" to onSelectDuboku),
                Triple("🎥 酷播", "Kubb TV · 港劇 / 影劇", "kubb" to onSelectKubb),
                Triple("🍿 小寶影院", "Xiaobao TV · 港劇 / 影劇", "xiaobao" to onSelectXiaobao),
                Triple("🎞️ 努努影院", "Nunuyy · 電影 / 劇集", "nunuyy" to onSelectNunuyy),
                Triple("🏮 華人影院", "HuarenOK · 4K 電影 / 劇集", "huarenok" to onSelectHuarenok),
                Triple("🍫 可可影視", "Kkys20 · 多線路影劇", "kkys20" to onSelectKkys20),
                Triple("🌸 GiriGiri愛", "GiriGiri · 日番 / 劇場版", "girigiri" to onSelectGirigiri),
                Triple("🍙 Kazumi", "Bangumi · 多源番劇聚合", "kazumi" to onSelectKazumi),
                Triple("🍜 稀飯動漫", "XifanACG · 新番 / 舊番", "xifanacg" to onSelectXifanacg)
            )
            for (chunk in portals.chunked(3)) {
                val portalRow = LinearLayout(activity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 8)
                    }
                }
                chunk.forEachIndexed { idx, (label, sub, pair) ->
                    val isSelected = activeId == pair.first
                    val card = LinearLayout(activity).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
                        background = TvDrawables.focusableButton(
                            bgColor = if (isSelected) t.accent else t.surfacePrimary,
                            borderColor = if (isSelected) t.accent else t.borderDefault,
                            focusBgColor = t.accent,
                            focusBorderColor = Color.WHITE,
                            radiusPx = dpf(activity, 12f)
                        )
                        isFocusable = true
                        isClickable = true
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                            if (idx > 0) marginStart = dp(activity, 8)
                        }
                        addView(TextView(activity).apply {
                            text = label
                            textSize = 15f
                            setTypeface(null, Typeface.BOLD)
                            isDuplicateParentStateEnabled = true
                            setTextColor(TvDrawables.textColorSelector(if (isSelected) t.onAccent else t.textPrimary, t.onAccent))
                        })
                        addView(TextView(activity).apply {
                            text = sub
                            textSize = 11f
                            isDuplicateParentStateEnabled = true
                            setTextColor(TvDrawables.textColorSelector(if (isSelected) t.onAccent else t.textSecondary, t.onAccent))
                        })
                        setOnClickListener {
                            dlg.dismiss()
                            pair.second()
                        }
                    }
                    portalRow.addView(card)
                }
                container.addView(portalRow)
            }

            container.addView(TextView(activity).apply {
                text = "台灣綜藝節目頻道"
                textSize = 13f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textSecondary)
                setPadding(0, dp(activity, 4), 0, dp(activity, 8))
            })

            for (ch in ShowChannels.all) {
                val isSelected = activeId == ch.id
                val row = LinearLayout(activity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(activity, 14), dp(activity, 10), dp(activity, 14), dp(activity, 10))
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 8)
                    }
                    background = TvDrawables.focusableButton(
                        bgColor = if (isSelected) t.accentSoft else t.surfacePrimary,
                        borderColor = if (isSelected) t.accent else t.borderSeparator,
                        focusBgColor = t.accent,
                        focusBorderColor = Color.WHITE,
                        radiusPx = dpf(activity, 12f)
                    )
                    isFocusable = true
                    isClickable = true
                    addView(android.widget.ImageView(activity).apply {
                        setImageResource(ShowChannels.getDrawableRes(ch.id))
                        scaleType = android.widget.ImageView.ScaleType.CENTER_CROP
                        clipToOutline = true
                        layoutParams = LinearLayout.LayoutParams(dp(activity, 34), dp(activity, 34)).apply {
                            marginEnd = dp(activity, 12)
                        }
                    })
                    addView(TextView(activity).apply {
                        text = ch.name
                        textSize = 15f
                        setTypeface(null, Typeface.BOLD)
                        isDuplicateParentStateEnabled = true
                        setTextColor(TvDrawables.textColorSelector(t.textPrimary, t.onAccent))
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                    })
                    addView(TextView(activity).apply {
                        text = if (isSelected) "目前頻道 ✓" else ch.tagline
                        textSize = 12f
                        isDuplicateParentStateEnabled = true
                        setTextColor(TvDrawables.textColorSelector(if (isSelected) t.accentForeground else t.textSecondary, t.onAccent))
                    })
                    setOnClickListener {
                        dlg.dismiss()
                        onSelectShow(ch)
                    }
                }
                container.addView(row)
            }
        }
    }

    fun showNewVersionDialog(
        activity: Activity,
        scope: CoroutineScope,
        update: AppUpdateInfo,
        onOpenFullUpdateSheet: () -> Unit
    ) {
        val t = SettingsManager.activeTheme
        showThemedDialog(
            activity,
            "發現新版本 v${update.latestVersion}",
            "目前版本 v${update.currentVersion} · 檔案大小 ${update.formattedSize}"
        ) { container, dlg ->
            container.addView(TextView(activity).apply {
                text = update.releaseNotes.ifEmpty { "此版本包含效能優化與問題修正。" }
                textSize = 13f
                setTextColor(t.textSecondary)
                setPadding(0, 0, 0, dp(activity, 14))
            })

            val row = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
            row.addView(UiHelpers.makeFocusableButton(activity, "⬇ 立即更新", selected = true) {
                dlg.dismiss()
                onOpenFullUpdateSheet()
                if (!UpdateManager.isDownloading && !UpdateManager.isDownloaded) {
                    scope.launch { UpdateManager.startDownload() }
                }
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            })
            row.addView(UiHelpers.makeSecondaryButton(activity, "忽略此版本") {
                UpdateManager.dismissVersion(update.latestVersion)
                dlg.dismiss()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(activity, 8)
                }
            })
            row.addView(UiHelpers.makeSecondaryButton(activity, "稍後再說") {
                dlg.dismiss()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(activity, 8)
                }
            })
            container.addView(row)
        }
    }

    fun showShareDialog(
        activity: Activity,
        episode: CatalogEpisode,
        partIndex: Int = 0
    ) {
        val t = SettingsManager.activeTheme
        val url = ShareHelper.buildShareUrl(episode, partIndex)
        val partLabel = episode.parts.getOrNull(partIndex)?.label ?: "Part ${partIndex + 1}"
        showThemedDialog(activity, "分享節目影片", "${episode.title} · $partLabel") { container, _ ->
            val qrBmp = ShareHelper.generateQrBitmap(url, dp(activity, 175))
            if (qrBmp != null) {
                container.addView(ImageView(activity).apply {
                    setImageBitmap(qrBmp)
                    layoutParams = LinearLayout.LayoutParams(dp(activity, 175), dp(activity, 175)).apply {
                        gravity = Gravity.CENTER_HORIZONTAL
                        bottomMargin = dp(activity, 12)
                    }
                    setBackgroundColor(Color.WHITE)
                    setPadding(dp(activity, 6), dp(activity, 6), dp(activity, 6), dp(activity, 6))
                })
            }
            container.addView(TextView(activity).apply {
                text = url
                textSize = 12f
                setTextColor(t.textSecondary)
                setPadding(dp(activity, 10), dp(activity, 8), dp(activity, 10), dp(activity, 8))
                background = TvDrawables.pill(t.surfaceSunken, t.borderSeparator, dpf(activity, 10f))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 12)
                }
            })

            val actions = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
            actions.addView(UiHelpers.makeFocusableButton(activity, "複製連結", selected = true) {
                ShareHelper.copyToClipboard(activity, url)
                Toast.makeText(activity, "已複製分享連結到剪貼簿", Toast.LENGTH_SHORT).show()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            })
            actions.addView(UiHelpers.makeSecondaryButton(activity, "系統分享連結") {
                ShareHelper.shareText(activity, "【${episode.title}】($partLabel)\n$url", title = episode.title)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(activity, 8)
                }
            })
            container.addView(actions)
        }
    }

    fun showSleepTimerDialog(activity: Activity, onChanged: (() -> Unit)? = null) {
        showThemedDialog(
            activity,
            "睡眠定時器 (Sleep Timer)",
            if (SleepTimerManager.isActive) "目前倒數：${SleepTimerManager.formattedTime}" else "定時自動暫停並停止背景音訊服務"
        ) { container, dlg ->
            for (mode in SleepTimerMode.entries) {
                val active = SleepTimerManager.mode == mode
                container.addView(UiHelpers.makeFocusableButton(
                    activity,
                    if (active) "${mode.label} ✓" else mode.label,
                    selected = active
                ) {
                    SleepTimerManager.setTimer(mode)
                    onChanged?.invoke()
                    Toast.makeText(activity, "睡眠定時：${mode.label}", Toast.LENGTH_SHORT).show()
                    dlg.dismiss()
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 8)
                    }
                })
            }
            if (SleepTimerManager.isActive && SleepTimerManager.remainingSeconds > 0) {
                container.addView(UiHelpers.makeSecondaryButton(activity, "+ 延長 15 分鐘") {
                    SleepTimerManager.extend15Minutes()
                    onChanged?.invoke()
                    dlg.dismiss()
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                })
            }
        }
    }

    fun showThemePickerDialog(activity: Activity, onThemeChanged: () -> Unit) {
        val t = SettingsManager.activeTheme
        showThemedDialog(activity, "外觀主題 (21 款主題)", "支援深色 / 淺色切換") { container, dlg ->
            container.addView(UiHelpers.makeFocusableButton(
                activity,
                if (SettingsManager.isDarkMode) "目前：深色模式 (切換為淺色)" else "目前：淺色模式 (切換為深色)",
                selected = true
            ) {
                SettingsManager.toggleDarkMode()
                onThemeChanged()
                dlg.dismiss()
                showThemePickerDialog(activity, onThemeChanged)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 12)
                }
            })

            for (pair in AppThemes.pairs) {
                val pal = pair.forDarkMode(SettingsManager.isDarkMode)
                val isSelected = SettingsManager.themeId == pair.id
                val row = LinearLayout(activity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 6)
                    }
                    background = TvDrawables.focusableButton(
                        bgColor = if (isSelected) t.accentSoft else t.surfacePrimary,
                        borderColor = if (isSelected) t.accent else t.borderSeparator,
                        focusBgColor = t.accent,
                        focusBorderColor = Color.WHITE,
                        radiusPx = dpf(activity, 10f)
                    )
                    isFocusable = true
                    isClickable = true

                    addView(View(activity).apply {
                        layoutParams = LinearLayout.LayoutParams(dp(activity, 20), dp(activity, 20)).apply {
                            marginEnd = dp(activity, 10)
                        }
                        background = TvDrawables.pill(pal.accent, pal.borderDefault, dpf(activity, 6f))
                    })
                    addView(TextView(activity).apply {
                        text = "${pair.name} (${pair.source})"
                        textSize = 14f
                        isDuplicateParentStateEnabled = true
                        setTextColor(TvDrawables.textColorSelector(t.textPrimary, t.onAccent))
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                    })
                    if (isSelected) {
                        addView(TextView(activity).apply {
                            text = "使用中 ✓"
                            textSize = 12f
                            setTypeface(null, Typeface.BOLD)
                            isDuplicateParentStateEnabled = true
                            setTextColor(TvDrawables.textColorSelector(t.accentForeground, t.onAccent))
                        })
                    }
                    setOnClickListener {
                        SettingsManager.setThemeId(pair.id)
                        onThemeChanged()
                        dlg.dismiss()
                    }
                }
                container.addView(row)
            }
        }
    }

    fun showTvCastReceiverDialog(
        activity: Activity,
        receiverUrl: String?,
        isRunning: Boolean
    ) {
        val t = SettingsManager.activeTheme
        val displayUrl = receiverUrl ?: "尚未取得區域網路 IP（請確認電視已連上 Wi-Fi 或有線網路）"
        showThemedDialog(
            activity,
            "📲 接收手機推播 (Send to TV)",
            "同一 Wi-Fi 下可使用手機 App 一鍵探索，或用手機瀏覽器掃碼貼上網頁連結"
        ) { container, _ ->
            container.addView(TextView(activity).apply {
                text = if (isRunning && receiverUrl != null) {
                    "🟢 接收服務已就緒 · 等待手機傳送連結"
                } else {
                    "⚠ 尚未偵測到區域網路位址，請確認手機與電視在同一 Wi-Fi"
                }
                textSize = 13f
                setTypeface(null, Typeface.BOLD)
                setTextColor(if (isRunning && receiverUrl != null) t.accentForeground else t.textSecondary)
                setPadding(0, 0, 0, dp(activity, 10))
            })

            if (receiverUrl != null) {
                val qrBmp = ShareHelper.generateQrBitmap(receiverUrl, dp(activity, 180))
                if (qrBmp != null) {
                    container.addView(ImageView(activity).apply {
                        setImageBitmap(qrBmp)
                        layoutParams = LinearLayout.LayoutParams(dp(activity, 180), dp(activity, 180)).apply {
                            gravity = Gravity.CENTER_HORIZONTAL
                            bottomMargin = dp(activity, 12)
                        }
                        setBackgroundColor(Color.WHITE)
                        setPadding(dp(activity, 6), dp(activity, 6), dp(activity, 6), dp(activity, 6))
                    })
                }
            }

            container.addView(TextView(activity).apply {
                text = displayUrl
                textSize = 14f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
                gravity = Gravity.CENTER
                setPadding(dp(activity, 12), dp(activity, 10), dp(activity, 12), dp(activity, 10))
                background = TvDrawables.pill(t.surfaceSunken, t.borderSeparator, dpf(activity, 10f))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 12)
                }
            })

            container.addView(TextView(activity).apply {
                text = "• 手機 App：開啟任意影片詳情或分享頁 → 點選「傳送到電視」，系統會自動探索本機或輸入上方網址。\n" +
                    "• 手機網頁版（dtvsteams.pages.dev）：點選「傳送到電視」複製影片連結後，掃描上方 QR Code 或於瀏覽器開啟上方網址貼上送出。"
                textSize = 12.5f
                setTextColor(t.textSecondary)
                setLineSpacing(dpf(activity, 3f), 1f)
                setPadding(0, 0, 0, dp(activity, 12))
            })

            if (receiverUrl != null) {
                container.addView(UiHelpers.makeFocusableButton(activity, "複製電視接收網址", selected = true) {
                    ShareHelper.copyToClipboard(activity, receiverUrl)
                    Toast.makeText(activity, "已複製：$receiverUrl", Toast.LENGTH_SHORT).show()
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                })
            }
        }
    }

    fun showSettingsAndUpdateDialog(
        activity: Activity,
        scope: CoroutineScope,
        onThemeChanged: () -> Unit,
        onSwitchHomePortal: ((DefaultHomePage) -> Unit)? = null,
        onOpenTvCast: (() -> Unit)? = null
    ) {
        val t = SettingsManager.activeTheme
        showThemedDialog(
            activity,
            "設定與系統更新 (Settings)",
            "dTVSteams TV Native · v${UpdateManager.currentAppVersion} (Build ${UpdateManager.currentAppVersionCode})"
        ) { container, dlg ->
            val statusTxt = TextView(activity).apply {
                textSize = 13f
                setTextColor(t.textSecondary)
                setPadding(0, 0, 0, dp(activity, 8))
            }
            val progressBar = ProgressBar(activity, null, android.R.attr.progressBarStyleHorizontal).apply {
                max = 100
                visibility = View.GONE
            }
            val updateActionRow = LinearLayout(activity).apply { orientation = LinearLayout.HORIZONTAL }
            var lastActionRowState: List<Boolean>? = null

            fun refreshUpdateUi() {
                val u = UpdateManager.latestUpdate
                val nextStatus = when {
                    UpdateManager.isChecking -> "正在檢查 GitHub 最新版本..."
                    UpdateManager.isDownloading -> "正在下載 TV APK：${(UpdateManager.downloadProgress * 100).toInt()}%"
                    UpdateManager.errorMessage != null -> "⚠ ${UpdateManager.errorMessage}"
                    UpdateManager.updateAvailable && u != null -> "發現新版本 v${u.latestVersion} (${u.formattedSize})\n${u.releaseNotes.take(180)}"
                    u != null -> "目前已是最新版本 v${UpdateManager.currentAppVersion}"
                    else -> "點擊檢查 GitHub Releases 是否有新版 TV APK"
                }
                if (statusTxt.text.toString() != nextStatus) {
                    statusTxt.text = nextStatus
                }
                progressBar.visibility = if (UpdateManager.isDownloading) View.VISIBLE else View.GONE
                progressBar.progress = (UpdateManager.downloadProgress * 100).toInt()

                val actionRowState = listOf(
                    UpdateManager.isChecking,
                    UpdateManager.isDownloading,
                    UpdateManager.updateAvailable,
                    UpdateManager.isDownloaded
                )
                if (actionRowState == lastActionRowState) return
                lastActionRowState = actionRowState

                val savedTag = updateActionRow.findFocus()?.tag as? String
                updateActionRow.removeAllViews()
                updateActionRow.addView(UiHelpers.makeSecondaryButton(activity, if (UpdateManager.isChecking) "檢查中..." else "檢查更新") {
                    if (!UpdateManager.isChecking) {
                        scope.launch(Dispatchers.Main) { UpdateManager.checkForUpdate(manual = true) }
                    }
                }.apply { tag = "upd_check" })
                if (UpdateManager.updateAvailable && !UpdateManager.isDownloading) {
                    val label = if (UpdateManager.isDownloaded) "立即安裝更新" else "下載並安裝更新"
                    updateActionRow.addView(UiHelpers.makeFocusableButton(activity, label, selected = true) {
                        if (UpdateManager.isDownloaded) {
                            if (!UpdateManager.canRequestPackageInstalls(activity)) {
                                UpdateManager.openInstallPermissionSettings(activity)
                                Toast.makeText(activity, "請允許安裝未知來源應用程式後再點擊安裝", Toast.LENGTH_LONG).show()
                            } else {
                                UpdateManager.installApk(activity)
                            }
                        } else {
                            scope.launch {
                                val ok = UpdateManager.startDownload()
                                if (ok) {
                                    activity.runOnUiThread {
                                        if (UpdateManager.canRequestPackageInstalls(activity)) {
                                            UpdateManager.installApk(activity)
                                        } else {
                                            UpdateManager.openInstallPermissionSettings(activity)
                                        }
                                    }
                                }
                            }
                        }
                    }.apply {
                        tag = "upd_install"
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            marginStart = dp(activity, 8)
                        }
                    })
                }
                updateActionRow.addView(UiHelpers.makeSecondaryButton(activity, "瀏覽器開啟") {
                    UpdateManager.openBrowserFallback(activity)
                }.apply {
                    tag = "upd_browser"
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        marginStart = dp(activity, 8)
                    }
                })
                if (savedTag != null) {
                    (updateActionRow.findViewWithTag<View>(savedTag) ?: updateActionRow.getChildAt(0))?.requestFocus()
                }
            }

            val updateListener: () -> Unit = { activity.runOnUiThread { refreshUpdateUi() } }
            UpdateManager.addListener(updateListener)
            dlg.setOnDismissListener { UpdateManager.removeListener(updateListener) }

            container.addView(statusTxt)
            container.addView(progressBar)
            container.addView(updateActionRow)
            refreshUpdateUi()

            container.addView(View(activity).apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 1)).apply {
                    topMargin = dp(activity, 14)
                    bottomMargin = dp(activity, 12)
                }
                setBackgroundColor(t.borderSeparator)
            })

            if (onOpenTvCast != null) {
                container.addView(UiHelpers.makeFocusableButton(
                    activity,
                    "📲 接收手機推播 (查看電視網址與 QR Code)"
                ) {
                    dlg.dismiss()
                    onOpenTvCast()
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 8)
                    }
                })
            }

            container.addView(UiHelpers.makeFocusableButton(
                activity,
                "外觀主題：${SettingsManager.activeTheme.name} (${if (SettingsManager.isDarkMode) "深色" else "淺色"})"
            ) {
                dlg.dismiss()
                showThemePickerDialog(activity, onThemeChanged)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 8)
                }
            })

            container.addView(TextView(activity).apply {
                text = "預設啟動首頁"
                textSize = 12f
                setTextColor(t.textSecondary)
                setPadding(0, dp(activity, 4), 0, dp(activity, 6))
            })
            val homeRow = LinearLayout(activity).apply {
                orientation = LinearLayout.HORIZONTAL
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 10)
                }
            }
            DefaultHomePage.entries.forEachIndexed { idx, page ->
                val sel = SettingsManager.defaultHomePage == page
                homeRow.addView(UiHelpers.makeFocusableButton(activity, "${page.emoji} ${page.label}", selected = sel, compact = true) {
                    SettingsManager.setDefaultHomePage(page)
                    onSwitchHomePortal?.invoke(page)
                    dlg.dismiss()
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                        if (idx > 0) marginStart = dp(activity, 6)
                    }
                })
            }
            container.addView(homeRow)

            fun addToggle(title: String, initial: Boolean, onToggle: (Boolean) -> Unit) {
                var state = initial
                lateinit var btn: TextView
                btn = UiHelpers.makeFocusableButton(activity, "$title：${if (state) "開啟 ✓" else "關閉"}", selected = state) {
                    state = !state
                    onToggle(state)
                    btn.text = "$title：${if (state) "開啟 ✓" else "關閉"}"
                    btn.setTextColor(TvDrawables.textColorSelector(if (state) t.onAccent else t.textPrimary, t.onAccent))
                    btn.background = TvDrawables.focusableButton(
                        bgColor = if (state) t.accent else t.surfacePrimary,
                        borderColor = if (state) t.accent else t.borderDefault,
                        focusBgColor = t.accent,
                        focusBorderColor = Color.WHITE,
                        radiusPx = dpf(activity, 10f)
                    )
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(activity, 8)
                    }
                }
                container.addView(btn)
            }

            addToggle("背景播放 (鎖屏繼續播放音訊)", SettingsManager.backgroundPlay) { SettingsManager.setBackgroundPlay(it) }
            addToggle("播放中保持螢幕常亮", SettingsManager.keepScreenAwake) { SettingsManager.setKeepScreenAwake(it) }
            addToggle("自動連續播放下一段 / 下一集", SettingsManager.autoPlayNext) { SettingsManager.setAutoPlayNext(it) }
            addToggle("播放預先快取 (Pre-cache，減少卡頓)", SettingsManager.precacheEnabled) { SettingsManager.setPrecacheEnabled(it) }

            container.addView(UiHelpers.makeSecondaryButton(
                activity,
                if (SleepTimerManager.isActive) "⏰ 睡眠定時器 (${SleepTimerManager.formattedTime})" else "⏰ 睡眠定時器 (關閉)"
            ) {
                dlg.dismiss()
                showSleepTimerDialog(activity)
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(activity, 8)
                }
            })

            fun cacheLabel(): String {
                val totalBytes = ImageLoader.getDiskCacheBytes() +
                    UpdateManager.getUpdateCacheBytes(activity) +
                    MediaPrecacheManager.getDiskCacheBytes(activity)
                val mb = totalBytes / (1024.0 * 1024.0)
                return "🗑 清除快取 (圖片、更新與預快取，目前約 %.1f MB)".format(mb)
            }
            lateinit var clearCacheBtn: TextView
            clearCacheBtn = UiHelpers.makeSecondaryButton(activity, cacheLabel()) {
                ImageLoader.clearDiskCache {
                    UpdateManager.clearUpdateCache(activity)
                    MediaPrecacheManager.clearDiskCache(activity)
                    clearCacheBtn.text = cacheLabel()
                    Toast.makeText(activity, "已清除快取，釋放儲存空間", Toast.LENGTH_SHORT).show()
                }
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
            }
            container.addView(clearCacheBtn)
        }
    }
}
