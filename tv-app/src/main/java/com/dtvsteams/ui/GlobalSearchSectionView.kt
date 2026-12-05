package com.dtvsteams.ui

import android.app.Activity
import android.graphics.Typeface
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.dtvsteams.core.ImageLoader
import com.dtvsteams.services.GlobalSearchResultItem
import com.dtvsteams.services.GlobalSearchSourceGroup
import com.dtvsteams.services.GlobalSearchSourceId
import com.dtvsteams.services.GlobalSearchStatus
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.services.TvDrawables
import com.dtvsteams.ui.UiHelpers.dp
import com.dtvsteams.ui.UiHelpers.dpf

class GlobalSearchSectionView(
    private val activity: Activity,
    private val onSelectItem: (GlobalSearchResultItem) -> Unit,
    private val onDisableGlobalSearch: () -> Unit
) {
    val root = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT
        )
    }

    private var currentQuery: String = ""
    private var currentGroups: List<GlobalSearchSourceGroup> = emptyList()

    private lateinit var bannerCard: LinearLayout
    private lateinit var titleText: TextView
    private lateinit var statusText: TextView
    private lateinit var disableBtn: TextView
    private lateinit var emptyBanner: TextView
    private lateinit var rowsContainer: LinearLayout
    private val renderedSourceIds = hashSetOf<GlobalSearchSourceId>()

    init {
        buildShell()
    }

    fun rebuildTheme() {
        val savedQuery = currentQuery
        val savedGroups = currentGroups
        root.removeAllViews()
        renderedSourceIds.clear()
        buildShell()
        update(savedQuery, savedGroups, forceRebuildRows = true)
    }

    fun clear() {
        currentQuery = ""
        currentGroups = emptyList()
        renderedSourceIds.clear()
        rowsContainer.removeAllViews()
        emptyBanner.visibility = View.GONE
        root.visibility = View.GONE
    }

    private fun buildShell() {
        val t = SettingsManager.activeTheme
        bannerCard = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(activity, 14), dp(activity, 10), dp(activity, 14), dp(activity, 10))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderSeparator, dpf(activity, 12f))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(activity, 10)
            }
        }
        val textCol = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        titleText = TextView(activity).apply {
            textSize = 15f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
        }
        statusText = TextView(activity).apply {
            textSize = 12f
            setTextColor(t.textSecondary)
            setPadding(0, dp(activity, 2), 0, 0)
        }
        textCol.addView(titleText)
        textCol.addView(statusText)
        bannerCard.addView(textCol)

        disableBtn = UiHelpers.makeSecondaryButton(activity, "切回單片源搜尋") {
            onDisableGlobalSearch()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                marginStart = dp(activity, 10)
            }
        }
        bannerCard.addView(disableBtn)
        root.addView(bannerCard)

        emptyBanner = TextView(activity).apply {
            textSize = 14f
            setTextColor(t.textSecondary)
            gravity = Gravity.CENTER
            setPadding(dp(activity, 16), dp(activity, 18), dp(activity, 16), dp(activity, 18))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderSeparator, dpf(activity, 12f))
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(activity, 10)
            }
        }
        root.addView(emptyBanner)

        rowsContainer = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }
        root.addView(rowsContainer)
    }

    fun update(
        query: String,
        groups: List<GlobalSearchSourceGroup>,
        forceRebuildRows: Boolean = false
    ) {
        val queryChanged = query != currentQuery
        currentQuery = query
        currentGroups = groups

        if (query.isBlank() || groups.isEmpty()) {
            root.visibility = View.GONE
            renderedSourceIds.clear()
            rowsContainer.removeAllViews()
            emptyBanner.visibility = View.GONE
            return
        }

        root.visibility = View.VISIBLE
        if (queryChanged || forceRebuildRows) {
            renderedSourceIds.clear()
            rowsContainer.removeAllViews()
        }

        val pendingCount = groups.count { it.status == GlobalSearchStatus.LOADING }
        val doneCount = groups.size - pendingCount
        val groupsWithItems = groups.filter { it.items.isNotEmpty() }
        val totalMatches = groupsWithItems.sumOf { it.items.size }

        titleText.text = "🌐 全局搜索「$query」($totalMatches)"
        statusText.text = if (pendingCount > 0) {
            "正在搜尋全部片源（$doneCount/${groups.size}，速度較慢請稍候）"
        } else {
            "已完成全部 ${groups.size} 個片源搜尋（速度較單片源慢）"
        }

        if (groupsWithItems.isEmpty() && pendingCount == 0) {
            emptyBanner.text = "其他片源找不到符合「$query」的影片"
            emptyBanner.visibility = View.VISIBLE
        } else {
            emptyBanner.visibility = View.GONE
        }

        val t = SettingsManager.activeTheme
        for (grp in groupsWithItems) {
            if (renderedSourceIds.contains(grp.source)) continue
            renderedSourceIds.add(grp.source)

            val head = TextView(activity).apply {
                text = "${grp.source.emoji} ${grp.source.label} (${grp.items.size})"
                textSize = 15f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.textPrimary)
                setPadding(0, dp(activity, 12), 0, dp(activity, 6))
            }
            rowsContainer.addView(head)

            val visibleItems = grp.items.take(12)
            val rowRecycler = RecyclerView(activity).apply {
                layoutManager = LinearLayoutManager(activity, LinearLayoutManager.HORIZONTAL, false)
                adapter = GlobalResultRowAdapter(visibleItems)
                clipToPadding = false
                setPadding(dp(activity, 4), dp(activity, 2), dp(activity, 4), dp(activity, 2))
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    dp(activity, 218)
                )
            }
            rowsContainer.addView(rowRecycler)
        }
    }

    private inner class GlobalResultRowAdapter(
        private val items: List<GlobalSearchResultItem>
    ) : RecyclerView.Adapter<GlobalResultRowAdapter.VH>() {

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            val t = SettingsManager.activeTheme
            val card = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(activity, 8), dp(activity, 8), dp(activity, 8), dp(activity, 8))
                background = TvDrawables.focusableSurface(
                    t.surfaceSecondary,
                    t.borderSeparator,
                    t.accent,
                    t.surfacePrimary,
                    dpf(activity, 12f)
                )
                isFocusable = true
                isFocusableInTouchMode = false
                isClickable = true
                layoutParams = RecyclerView.LayoutParams(
                    dp(activity, 140),
                    ViewGroup.LayoutParams.MATCH_PARENT
                ).apply {
                    marginEnd = dp(activity, 10)
                }
            }
            val poster = ImageView(activity).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                setBackgroundColor(t.surfaceSunken)
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    dp(activity, 140)
                )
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
            return VH(card, poster, title, sub)
        }

        override fun getItemCount(): Int = items.size

        override fun onBindViewHolder(holder: VH, position: Int) {
            val item = items[position]
            val t = SettingsManager.activeTheme
            holder.card.background = TvDrawables.focusableSurface(
                t.surfaceSecondary,
                t.borderSeparator,
                t.accent,
                t.surfacePrimary,
                dpf(activity, 12f)
            )
            holder.title.setTextColor(t.textPrimary)
            holder.sub.setTextColor(t.accentForeground)
            UiHelpers.attachFocusScale(holder.card, 1.03f)
            holder.title.text = item.card.title
            holder.sub.text = listOf(item.card.status, item.card.score)
                .filter { it.isNotEmpty() }
                .joinToString(" · ")
                .ifEmpty { item.source.label }
            ImageLoader.load(holder.poster, item.card.posterUrl, reqWidth = 220, reqHeight = 300)
            holder.card.setOnClickListener { onSelectItem(item) }
        }

        inner class VH(
            val card: LinearLayout,
            val poster: ImageView,
            val title: TextView,
            val sub: TextView
        ) : RecyclerView.ViewHolder(card)
    }
}
