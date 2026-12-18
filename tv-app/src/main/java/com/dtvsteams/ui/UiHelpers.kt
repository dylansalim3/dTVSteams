package com.dtvsteams.ui

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.Parser
import com.dtvsteams.catalog.ShowChannels
import com.dtvsteams.duboku.DubokuService
import com.dtvsteams.duboku.DubokuVodItem
import com.dtvsteams.girigiri.GirigiriService
import com.dtvsteams.girigiri.GirigiriVodItem
import com.dtvsteams.huarenok.HuarenokService
import com.dtvsteams.huarenok.HuarenokVodItem
import com.dtvsteams.kazumi.KazumiService
import com.dtvsteams.kazumi.KazumiVodItem
import com.dtvsteams.kkys20.Kkys20Service
import com.dtvsteams.kkys20.Kkys20VodItem
import com.dtvsteams.kubb.KubbService
import com.dtvsteams.kubb.KubbVodItem
import com.dtvsteams.nunuyy.NunuyyService
import com.dtvsteams.nunuyy.NunuyyVodItem
import com.dtvsteams.services.AppThemePalette
import com.dtvsteams.services.AppThemes
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.services.TvDrawables
import com.dtvsteams.xiaobao.XiaobaoService
import com.dtvsteams.xiaobao.XiaobaoVodItem
import com.dtvsteams.xifanacg.XifanacgService
import com.dtvsteams.xifanacg.XifanacgVodItem
import com.dtvsteams.services.PlaybackHistoryManager
import com.dtvsteams.services.PlaybackRecord

enum class MediaSourceKind(val emoji: String, val label: String) {
    TV("📺", "電視節目"),
    DUBOKU("🎬", "獨播庫"),
    KUBB("🎯", "酷播"),
    XIAOBAO("🍿", "小寶影院"),
    NUNUYY("🎞️", "努努影院"),
    HUARENOK("🏮", "華人影院"),
    KKYS20("🍫", "可可影視"),
    GIRIGIRI("🌸", "GiriGiri愛"),
    KAZUMI("🍙", "Kazumi"),
    XIFANACG("🍜", "稀飯動漫")
}

object UiHelpers {
    fun dp(ctx: Context, value: Int): Int =
        (value * ctx.resources.displayMetrics.density + 0.5f).toInt()

    fun dpf(ctx: Context, value: Float): Float =
        value * ctx.resources.displayMetrics.density

    val theme: AppThemePalette
        get() = SettingsManager.activeTheme

    fun accentOnDark(t: AppThemePalette = theme): Int {
        if (AppThemePalette.contrastRatio(t.accent, 0xFF141414.toInt()) >= 3.5) {
            return t.accent
        }
        val darkFg = AppThemes.byId(SettingsManager.themeId, isDark = true).accentForeground
        return if (AppThemePalette.contrastRatio(darkFg, 0xFF141414.toInt()) >= 3.5) {
            darkFg
        } else {
            t.accentForeground
        }
    }

    fun makeFocusableButton(
        ctx: Context,
        text: String,
        selected: Boolean = false,
        compact: Boolean = false,
        onClick: () -> Unit
    ): TextView {
        val t = theme
        val bg = if (selected) t.accent else t.surfacePrimary
        val fg = if (selected) t.onAccent else t.textPrimary
        val border = if (selected) t.accent else t.borderDefault
        val padH = dp(ctx, if (compact) 10 else 14)
        val padV = dp(ctx, if (compact) 6 else 9)

        return TextView(ctx).apply {
            this.text = text
            textSize = if (compact) 13f else 14f
            setTypeface(null, if (selected) Typeface.BOLD else Typeface.NORMAL)
            setTextColor(TvDrawables.textColorSelector(fg, t.onAccent))
            gravity = Gravity.CENTER
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setPadding(padH, padV, padH, padV)
            background = TvDrawables.focusableButton(
                bgColor = bg,
                borderColor = border,
                focusBgColor = t.accent,
                focusBorderColor = Color.WHITE,
                radiusPx = dpf(ctx, 10f)
            )
            isFocusable = true
            isFocusableInTouchMode = false
            isClickable = true
            setOnClickListener { onClick() }
        }
    }

    fun makeSecondaryButton(
        ctx: Context,
        text: String,
        onClick: () -> Unit
    ): TextView {
        val t = theme
        return TextView(ctx).apply {
            this.text = text
            textSize = 13f
            setTextColor(TvDrawables.textColorSelector(t.textPrimary, t.onAccent))
            gravity = Gravity.CENTER
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setPadding(dp(ctx, 12), dp(ctx, 7), dp(ctx, 12), dp(ctx, 7))
            background = TvDrawables.focusableButton(
                bgColor = t.surfaceSecondary,
                borderColor = t.borderDefault,
                focusBgColor = t.accent,
                focusBorderColor = Color.WHITE,
                radiusPx = dpf(ctx, 10f)
            )
            isFocusable = true
            isFocusableInTouchMode = false
            isClickable = true
            setOnClickListener { onClick() }
        }
    }

    fun makeChip(
        ctx: Context,
        text: String,
        selected: Boolean,
        onClick: () -> Unit
    ): TextView {
        val t = theme
        val bg = if (selected) t.accent else t.surfaceSecondary
        val fg = if (selected) t.onAccent else t.textSecondary
        return TextView(ctx).apply {
            this.text = text
            textSize = 13f
            setTypeface(null, if (selected) Typeface.BOLD else Typeface.NORMAL)
            setTextColor(TvDrawables.textColorSelector(fg, t.onAccent))
            gravity = Gravity.CENTER
            maxLines = 1
            setPadding(dp(ctx, 12), dp(ctx, 6), dp(ctx, 12), dp(ctx, 6))
            background = TvDrawables.focusableButton(
                bgColor = bg,
                borderColor = if (selected) t.accent else t.borderSeparator,
                focusBgColor = t.accent,
                focusBorderColor = Color.WHITE,
                radiusPx = dpf(ctx, 999f)
            )
            isFocusable = true
            isFocusableInTouchMode = false
            isClickable = true
            setOnClickListener { onClick() }
        }
    }

    /**
     * Attaches a smooth subtle scale lift on D-pad focus (matching flutter_app TvFocusableButton)
     * without heavy shadow layers.
     */
    fun attachFocusScale(view: View, scale: Float = 1.03f, onFocusExtra: ((Boolean) -> Unit)? = null) {
        view.setOnFocusChangeListener { v, hasFocus ->
            val target = if (hasFocus) scale else 1.0f
            v.animate().scaleX(target).scaleY(target).setDuration(110).start()
            onFocusExtra?.invoke(hasFocus)
        }
    }

    /**
     * Picks the best part index to resume playback from, advancing past completed parts
     * so users continue with the next uncompleted part/episode (1:1 parity with flutter_app).
     */
    fun resolveSmartResumePartIndex(
        episode: CatalogEpisode,
        recordLookup: (String, String) -> PlaybackRecord? = PlaybackHistoryManager::getRecord
    ): Int {
        val parts = episode.parts
        if (parts.isEmpty()) return 0
        var targetIdx = 0
        for (i in parts.indices) {
            val rec = recordLookup(episode.id, parts[i].label) ?: continue
            if (!rec.isCompleted && rec.positionMs > 5000L) {
                return i
            }
            if (rec.isCompleted && i + 1 < parts.size) {
                targetIdx = i + 1
            }
        }
        return targetIdx
    }

    fun detectMediaSource(
        showId: String = "",
        episodeId: String = "",
        showName: String = "",
        url: String = ""
    ): MediaSourceKind {
        val sid = showId.lowercase()
        val eid = episodeId.lowercase()
        val sname = showName.lowercase()
        val lowerUrl = url.lowercase()
        return when {
            sid == "xifanacg" || eid.startsWith("xfan_") || sname.contains("稀飯") || sname.contains("稀饭") || lowerUrl.contains("xifanacg") ->
                MediaSourceKind.XIFANACG
            sid == "kazumi" || eid.startsWith("kzmi_") || sname.contains("kazumi") || lowerUrl.contains("bgm.tv") ->
                MediaSourceKind.KAZUMI
            sid == "girigiri" || eid.startsWith("giri_") || sname.contains("girigiri") || sname.contains("ギリギリ") || lowerUrl.contains("girigirilove") ->
                MediaSourceKind.GIRIGIRI
            sid == "kkys20" || eid.startsWith("kkys_") || sname.contains("可可") || lowerUrl.contains("kkys20") ->
                MediaSourceKind.KKYS20
            sid == "huarenok" || eid.startsWith("hrok_") || sname.contains("華人") || sname.contains("华人") || lowerUrl.contains("huarenok") || lowerUrl.contains("huavod") ->
                MediaSourceKind.HUARENOK
            sid == "nunuyy" || eid.startsWith("nnvod_") || sname.contains("努努") || lowerUrl.contains("nunuyy") ->
                MediaSourceKind.NUNUYY
            sid == "xiaobao" || eid.startsWith("xbtv_") || sname.contains("小寶") || sname.contains("小宝") || (lowerUrl.contains("xiaobaotv.tv") || lowerUrl.contains("ibaotv.com")) ->
                MediaSourceKind.XIAOBAO
            sid == "kubb" || eid.startsWith("kubb_") || sname.contains("酷播") || lowerUrl.contains("kubb.tv") ->
                MediaSourceKind.KUBB
            sid == "dbku" || eid.startsWith("dbku_") || sname.contains("獨播") || sname.contains("独播") || lowerUrl.contains("dbku.tv") || lowerUrl.contains("dbkk.cc") ->
                MediaSourceKind.DUBOKU
            else -> MediaSourceKind.TV
        }
    }

    fun openSourceFromEpisode(
        ep: CatalogEpisode,
        onOpenTvChannel: (String) -> Unit,
        onOpenDubokuDetail: (DubokuVodItem) -> Unit,
        onOpenKubbDetail: (KubbVodItem) -> Unit,
        onOpenXiaobaoDetail: (XiaobaoVodItem) -> Unit,
        onOpenNunuyyDetail: (NunuyyVodItem) -> Unit = {},
        onOpenHuarenokDetail: (HuarenokVodItem) -> Unit = {},
        onOpenKkys20Detail: (Kkys20VodItem) -> Unit = {},
        onOpenGirigiriDetail: (GirigiriVodItem) -> Unit = {},
        onOpenKazumiDetail: (KazumiVodItem) -> Unit = {},
        onOpenXifanacgDetail: (XifanacgVodItem) -> Unit = {}
    ) {
        val combinedHint = "${ep.showId} ${ep.id} ${ep.url} ${ep.parts.firstOrNull()?.url.orEmpty()} ${ep.showName}"
        when {
            ep.showId == "xifanacg" || ep.id.startsWith("xfan_") || combinedHint.contains("xifanacg") -> {
                val animeId = XifanacgService.extractAnimeId(if (ep.id.startsWith("xfan_")) ep.id else ep.url)
                onOpenXifanacgDetail(
                    XifanacgVodItem(
                        id = animeId,
                        title = ep.title,
                        detailUrl = XifanacgService.detailUrl(animeId),
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            ep.showId == "kazumi" || ep.id.startsWith("kzmi_") || combinedHint.contains("kazumi") || combinedHint.contains("bgm.tv") -> {
                val subjectId = KazumiService.extractSubjectId(if (ep.id.startsWith("kzmi_")) ep.id else ep.url)
                onOpenKazumiDetail(
                    KazumiVodItem(
                        id = subjectId,
                        title = ep.title,
                        detailUrl = KazumiService.detailUrl(subjectId),
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            ep.showId == "girigiri" || ep.id.startsWith("giri_") || combinedHint.contains("girigiri") -> {
                val vodId = GirigiriService.extractVodId(if (ep.id.startsWith("giri_")) ep.id else ep.url)
                onOpenGirigiriDetail(
                    GirigiriVodItem(
                        id = vodId,
                        title = ep.title,
                        detailUrl = GirigiriService.detailUrl(vodId),
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            ep.showId == "kkys20" || ep.id.startsWith("kkys_") || combinedHint.contains("kkys20") || combinedHint.contains("kkys_") -> {
                val vodId = Kkys20Service.extractVodId(if (ep.id.startsWith("kkys_")) ep.id else ep.url)
                onOpenKkys20Detail(
                    Kkys20VodItem(
                        id = vodId,
                        title = ep.title,
                        detailUrl = Kkys20Service.detailUrl(vodId),
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            ep.showId == "huarenok" || ep.id.startsWith("hrok_") || combinedHint.contains("huarenok") || combinedHint.contains("huavod") -> {
                val vodId = HuarenokService.extractVodId(if (ep.id.startsWith("hrok_")) ep.id else ep.url)
                onOpenHuarenokDetail(
                    HuarenokVodItem(
                        id = vodId,
                        title = ep.title,
                        detailUrl = HuarenokService.detailUrl(vodId),
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            ep.showId == "nunuyy" || ep.id.startsWith("nnvod_") || combinedHint.contains("nunuyy") -> {
                val vodId = NunuyyService.extractVodId(if (ep.id.startsWith("nnvod_")) ep.id else ep.url)
                onOpenNunuyyDetail(
                    NunuyyVodItem(
                        id = vodId,
                        title = ep.title,
                        detailUrl = NunuyyService.detailUrl(vodId),
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            ep.showId == "xiaobao" || ep.id.startsWith("xbtv_") || (combinedHint.contains("xiaobaotv.tv") || combinedHint.contains("ibaotv.com")) -> {
                val vodId = XiaobaoService.extractVodId(if (ep.id.startsWith("xbtv_")) ep.id else ep.url)
                onOpenXiaobaoDetail(
                    XiaobaoVodItem(
                        id = vodId,
                        title = ep.title,
                        detailUrl = XiaobaoService.detailUrl(vodId),
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            ep.showId == "kubb" || ep.id.startsWith("kubb_") || combinedHint.contains("kubb.tv") -> {
                val vodKey = KubbService.extractVodKey(if (ep.id.startsWith("kubb_")) ep.id else ep.url)
                onOpenKubbDetail(
                    KubbVodItem(
                        key = vodKey,
                        title = ep.title,
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            ep.showId == "dbku" || ep.id.startsWith("dbku_") || combinedHint.contains("dbku.tv") || combinedHint.contains("dbkk.cc") -> {
                val vodId = DubokuService.extractVodId(if (ep.id.startsWith("dbku_")) ep.id else ep.url)
                onOpenDubokuDetail(
                    DubokuVodItem(
                        id = vodId,
                        title = ep.title,
                        detailUrl = DubokuService.detailUrl(vodId),
                        posterUrl = ep.poster.ifEmpty { ep.backdrop }
                    )
                )
            }
            else -> {
                val detected = ep.showId.ifEmpty { Parser.detectShowId("${ep.title} ${ep.id}") }
                onOpenTvChannel(detected.ifEmpty { ShowChannels.defaultChannel.id })
            }
        }
    }

    fun makeCenteredLoadingView(
        ctx: Context,
        message: String = "正在載入中...",
        dimBackground: Boolean = false
    ): LinearLayout {
        val t = theme
        val textColor = if (dimBackground) Color.WHITE else t.textSecondary
        return LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            if (dimBackground) {
                setBackgroundColor(0x99000000.toInt())
            }
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            ).apply {
                gravity = Gravity.CENTER
            }
            addView(ProgressBar(ctx).apply {
                indeterminateTintList = ColorStateList.valueOf(
                    if (dimBackground) accentOnDark(t) else t.accentForeground
                )
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                ).apply {
                    gravity = Gravity.CENTER_HORIZONTAL
                }
            })
            addView(TextView(ctx).apply {
                text = message
                textSize = 15f
                setTextColor(textColor)
                gravity = Gravity.CENTER
                textAlignment = View.TEXT_ALIGNMENT_CENTER
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                ).apply {
                    gravity = Gravity.CENTER_HORIZONTAL
                    topMargin = dp(ctx, 10)
                }
            })
        }
    }
}
