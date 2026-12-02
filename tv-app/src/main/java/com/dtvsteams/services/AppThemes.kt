package com.dtvsteams.services

import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

data class AppThemePalette(
    val id: String,
    val name: String,
    val source: String,
    val isDark: Boolean,
    val canvas: Int,
    val surfaceSecondary: Int,
    val surfacePrimary: Int,
    val surfaceRaised: Int,
    val surfaceSunken: Int,
    val accent: Int,
    val onAccent: Int,
    val textPrimary: Int,
    val textSecondary: Int,
    val textTertiary: Int,
    val borderSeparator: Int,
    val borderDefault: Int
) {
    val accentSoft: Int
        get() = withAlpha(accent, 41) // ~0.16

    val accentForeground: Int by lazy {
        fun passes(c: Int): Boolean =
            contrastRatio(c, canvas) >= 4.5 &&
                contrastRatio(c, surfaceSecondary) >= 4.5 &&
                contrastRatio(c, surfaceRaised) >= 4.5
        if (passes(accent)) return@lazy accent
        for (i in 1..20) {
            val candidate = lerpColor(accent, textPrimary, i / 20f)
            if (passes(candidate)) return@lazy candidate
        }
        textPrimary
    }

    val success: Int get() = 0xFF22C55E.toInt()
    val warning: Int get() = 0xFFF59E0B.toInt()
    val error: Int get() = 0xFFEF4444.toInt()

    companion object {
        fun withAlpha(color: Int, alpha: Int): Int =
            Color.argb(alpha.coerceIn(0, 255), Color.red(color), Color.green(color), Color.blue(color))

        fun lerpColor(a: Int, b: Int, t: Float): Int {
            val f = t.coerceIn(0f, 1f)
            val r = (Color.red(a) + (Color.red(b) - Color.red(a)) * f).toInt()
            val g = (Color.green(a) + (Color.green(b) - Color.green(a)) * f).toInt()
            val bl = (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * f).toInt()
            return Color.rgb(r, g, bl)
        }

        private fun relLuminance(c: Int): Double {
            fun lin(v: Int): Double {
                val d = v / 255.0
                return if (d <= 0.03928) d / 12.92 else ((d + 0.055) / 1.055).pow(2.4)
            }
            return 0.2126 * lin(Color.red(c)) + 0.7152 * lin(Color.green(c)) + 0.0722 * lin(Color.blue(c))
        }

        fun contrastRatio(a: Int, b: Int): Double {
            val la = relLuminance(a)
            val lb = relLuminance(b)
            return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
        }
    }
}

data class AppThemePair(
    val light: AppThemePalette,
    val dark: AppThemePalette
) {
    val id: String get() = dark.id
    val name: String get() = dark.name
    val source: String get() = dark.source
    fun forDarkMode(isDark: Boolean): AppThemePalette = if (isDark) dark else light
}

object AppThemes {
    const val DEFAULT_THEME_ID = "boardui"

    private fun p(
        id: String, name: String, source: String, isDark: Boolean,
        canvas: Long, sec: Long, pri: Long, raised: Long, sunken: Long,
        accent: Long, onAccent: Long, tp: Long, ts: Long, tt: Long, bSep: Long, bDef: Long
    ) = AppThemePalette(
        id, name, source, isDark,
        canvas.toInt(), sec.toInt(), pri.toInt(), raised.toInt(), sunken.toInt(),
        accent.toInt(), onAccent.toInt(), tp.toInt(), ts.toInt(), tt.toInt(), bSep.toInt(), bDef.toInt()
    )

    val darkThemes: List<AppThemePalette> = listOf(
        p("boardui", "BoardUI Crimson (預設)", "BoardUI", true, 0xFF121212, 0xFF171717, 0xFF262626, 0xFF1B1B1B, 0xFF0E0E0E, 0xFFE50914, 0xFFFFFFFF, 0xFFFAFAFA, 0xFFA3A3A3, 0xFF737373, 0xFF262626, 0xFF404040),
        p("vercel", "Vercel", "21st.dev", true, 0xFF000000, 0xFF090909, 0xFF1D1D1D, 0xFF121212, 0xFF000000, 0xFFFFFFFF, 0xFF000000, 0xFFFFFFFF, 0xFFA4A4A4, 0xFF828282, 0xFF242424, 0xFF474747),
        p("claude", "Claude", "21st.dev", true, 0xFF262624, 0xFF2E2E2B, 0xFF1B1B19, 0xFF252523, 0xFF191917, 0xFFD97757, 0xFF0A0A0A, 0xFFC3C0B6, 0xFFB7B5A9, 0xFF99978D, 0xFF3E3E38, 0xFF53534C),
        p("supabase", "Supabase", "21st.dev", true, 0xFF121212, 0xFF171717, 0xFF1F1F1F, 0xFF1B1B1B, 0xFF0C0C0C, 0xFF006239, 0xFFDDE8E3, 0xFFE2E8F0, 0xFFA2A2A2, 0xFF838383, 0xFF292929, 0xFF474849),
        p("catppuccin", "Catppuccin", "21st.dev", true, 0xFF181825, 0xFF1E1E2E, 0xFF292C3C, 0xFF232434, 0xFF101018, 0xFFCBA6F7, 0xFF1E1E2E, 0xFFCDD6F4, 0xFFA6ADC8, 0xFF888EA6, 0xFF313244, 0xFF4A4C60),
        p("solar-dusk", "Solar Dusk", "21st.dev", true, 0xFF1C1917, 0xFF292524, 0xFF201D1A, 0xFF252120, 0xFF12100F, 0xFFF97316, 0xFF0A0A0A, 0xFFF5F5F4, 0xFFA8A29E, 0xFF8C8783, 0xFF44403C, 0xFF605D59),
        p("lime-frost", "Lime Frost", "21st.dev", true, 0xFF020617, 0xFF0F172A, 0xFF1E293B, 0xFF161F32, 0xFF01040F, 0xFFAFF33E, 0xFF000000, 0xFFF8FAFC, 0xFF94A3B8, 0xFF778499, 0xFF1E293B, 0xFF414A5A),
        p("ocean-breeze", "Ocean Breeze", "21st.dev", true, 0xFF0F172A, 0xFF1E293B, 0xFF19212E, 0xFF1C2535, 0xFF0A0F1B, 0xFF34D399, 0xFF0F172A, 0xFFD1D5DB, 0xFFA9ADB5, 0xFF8A909A, 0xFF4B5563, 0xFF606976),
        p("doom-64", "Doom 64", "21st.dev", true, 0xFF1A1A1A, 0xFF2A2A2A, 0xFF252525, 0xFF282828, 0xFF111111, 0xFFE53935, 0xFF0A0A0A, 0xFFE0E0E0, 0xFFA0A0A0, 0xFF868686, 0xFF4A4A4A, 0xFF626262),
        p("modern-minimal", "Modern Minimal", "21st.dev", true, 0xFF171717, 0xFF262626, 0xFF1F1F1F, 0xFF232323, 0xFF0F0F0F, 0xFF3B82F6, 0xFF0A0A0A, 0xFFE5E5E5, 0xFFA3A3A3, 0xFF888888, 0xFF404040, 0xFF5A5A5A),
        p("zen-linen", "Zen Linen", "21st.dev", true, 0xFF141414, 0xFF1C1C1C, 0xFF2A2A2A, 0xFF222222, 0xFF0D0D0D, 0xFFD1CFC0, 0xFF363636, 0xFFE8E3DA, 0xFFBEBAB3, 0xFF9A9792, 0xFF2C2C2C, 0xFF4A4948),
        p("claude-amber", "Claude Amber", "21st.dev", true, 0xFF262624, 0xFF2C2C2B, 0xFF1B1B19, 0xFF242423, 0xFF191917, 0xFFD97757, 0xFF141413, 0xFFF1F1EF, 0xFFB7B5A9, 0xFF98978D, 0xFF3E3E38, 0xFF5B5B55),
        p("sage-garden", "Sage Garden", "21st.dev", true, 0xFF0A0A0A, 0xFF121212, 0xFF1A1A1A, 0xFF161616, 0xFF070707, 0xFF7C9082, 0xFF000000, 0xFFF5F5F5, 0xFFA0A0A0, 0xFF818181, 0xFF2A2A2A, 0xFF4A4A4A),
        p("elegant-luxury", "Elegant Luxury", "21st.dev", true, 0xFF1C1917, 0xFF292524, 0xFF1F1C1A, 0xFF252120, 0xFF12100F, 0xFFB91C1C, 0xFFFAF7F5, 0xFFF5F5F4, 0xFFD6D3D1, 0xFFB0ADAB, 0xFF44403C, 0xFF605D59),
        p("twitter", "Twitter", "21st.dev", true, 0xFF000000, 0xFF17181C, 0xFF181818, 0xFF17181A, 0xFF000000, 0xFF1C9CF0, 0xFF0A0A0A, 0xFFE7E9EA, 0xFFB9BBBC, 0xFF959799, 0xFF242628, 0xFF434547),
        p("vintage-paper", "Vintage Paper", "21st.dev", true, 0xFF2D2621, 0xFF3A322C, 0xFF312B26, 0xFF362F29, 0xFF1D1915, 0xFFC0A080, 0xFF2D2621, 0xFFECE5D8, 0xFFC5BCAC, 0xFFA69E90, 0xFF4A4039, 0xFF645A52),
        p("graphite-mono", "Graphite Mono", "21st.dev", true, 0xFF171717, 0xFF0E0E0E, 0xFF262626, 0xFF191919, 0xFF0F0F0F, 0xFFE5E5E5, 0xFF171717, 0xFFFAFAFA, 0xFFA1A1A1, 0xFF818181, 0xFF262626, 0xFF484848),
        p("amber-slate", "Amber Slate", "21st.dev", true, 0xFF1A1A1A, 0xFF202020, 0xFF2A2A2A, 0xFF252525, 0xFF111111, 0xFFDF6035, 0xFF0A0A0A, 0xFFE5E5E5, 0xFFBCBCBC, 0xFF9A9A9A, 0xFF353535, 0xFF515151),
        p("azure-mono", "Azure Mono", "21st.dev", true, 0xFF000000, 0xFF0F0F0F, 0xFF181818, 0xFF131313, 0xFF000000, 0xFF2B65FF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFCCCCCC, 0xFFA2A2A2, 0xFF26272E, 0xFF494A4F),
        p("t3-chat", "T3 Chat", "21st.dev", true, 0xFF221D27, 0xFF2C2632, 0xFF28222D, 0xFF2A2430, 0xFF161319, 0xFFA3004C, 0xFFEFC0D8, 0xFFD2C4DE, 0xFFC2B6CF, 0xFFA196AC, 0xFF3B3237, 0xFF534952),
        p("indigo-mono", "Indigo Mono", "21st.dev", true, 0xFF000000, 0xFF181818, 0xFF1D1D1D, 0xFF1A1A1A, 0xFF000000, 0xFF3F5EC2, 0xFFEFF6FF, 0xFFFFFFFF, 0xFFA4A4A4, 0xFF858585, 0xFF242424, 0xFF474747)
    )

    val lightThemes: List<AppThemePalette> = listOf(
        p("boardui", "BoardUI Crimson (預設)", "BoardUI", false, 0xFFFFFFFF, 0xFFF7F7F7, 0xFFEBEBEB, 0xFFFFFFFF, 0xFFE5E5E5, 0xFFE50914, 0xFFFFFFFF, 0xFF0A0A0A, 0xFF525252, 0xFF737373, 0xFFEBEBEB, 0xFFD4D4D4),
        p("vercel", "Vercel", "21st.dev", false, 0xFFFCFCFC, 0xFFF5F5F5, 0xFFEBEBEB, 0xFFFFFFFF, 0xFFE4E4E4, 0xFF000000, 0xFFFFFFFF, 0xFF000000, 0xFF525252, 0xFF6B6B6B, 0xFFE4E4E4, 0xFFCCCCCC),
        p("claude", "Claude", "21st.dev", false, 0xFFFAF9F5, 0xFFF2EFE6, 0xFFE9E6DC, 0xFFFFFFFF, 0xFFE2DED2, 0xFFC96442, 0xFF0A0A0A, 0xFF3D3929, 0xFF5E5D57, 0xFF73726C, 0xFFDAD9D4, 0xFFB4B2A7),
        p("supabase", "Supabase", "21st.dev", false, 0xFFFCFCFC, 0xFFF4F4F4, 0xFFEDEDED, 0xFFFFFFFF, 0xFFE4E4E4, 0xFF72E3AD, 0xFF1E2723, 0xFF171717, 0xFF4A4A4A, 0xFF6B6B6B, 0xFFDFDFDF, 0xFFC7C7C7),
        p("catppuccin", "Catppuccin", "21st.dev", false, 0xFFEFF1F5, 0xFFE6E9EF, 0xFFDCE0E8, 0xFFFFFFFF, 0xFFCCD0DA, 0xFF8839EF, 0xFFFFFFFF, 0xFF4C4F69, 0xFF51546E, 0xFF6C6F85, 0xFFBCC0CC, 0xFFACB0BE),
        p("solar-dusk", "Solar Dusk", "21st.dev", false, 0xFFFDFBF7, 0xFFF8F4EE, 0xFFF1E9DA, 0xFFFFFFFF, 0xFFE7DEC8, 0xFFB45309, 0xFFFFFFFF, 0xFF4A3B33, 0xFF5C5652, 0xFF78716C, 0xFFE4D9BC, 0xFFCBBFA0),
        p("lime-frost", "Lime Frost", "21st.dev", false, 0xFFFBFCF8, 0xFFF1F5F9, 0xFFE6ECF2, 0xFFFFFFFF, 0xFFDCE3EC, 0xFFAFF33E, 0xFF000000, 0xFF0F172A, 0xFF475569, 0xFF64748B, 0xFFE2E8F0, 0xFFCBD5E1),
        p("ocean-breeze", "Ocean Breeze", "21st.dev", false, 0xFFF0F8FF, 0xFFE6F2FC, 0xFFDCECF8, 0xFFFFFFFF, 0xFFD0E3F3, 0xFF22C55E, 0xFF0A0A0A, 0xFF1F2937, 0xFF4B5563, 0xFF6B7280, 0xFFD1DFEC, 0xFFB8CCE0),
        p("doom-64", "Doom 64", "21st.dev", false, 0xFFE6E6E6, 0xFFDCDCDC, 0xFFD0D0D0, 0xFFF0F0F0, 0xFFC4C4C4, 0xFFB71C1C, 0xFFFFFFFF, 0xFF1F1F1F, 0xFF3D3D3D, 0xFF555555, 0xFFB0B0B0, 0xFF8F8F8F),
        p("modern-minimal", "Modern Minimal", "21st.dev", false, 0xFFFFFFFF, 0xFFF9FAFB, 0xFFF1F3F5, 0xFFFFFFFF, 0xFFE5E7EB, 0xFF2563EB, 0xFFFFFFFF, 0xFF1F2937, 0xFF4B5563, 0xFF6B7280, 0xFFE5E7EB, 0xFFD1D5DB),
        p("zen-linen", "Zen Linen", "21st.dev", false, 0xFFEFECE4, 0xFFE6E1D5, 0xFFDCD6C6, 0xFFF7F4EC, 0xFFCFC8B8, 0xFF2E2E2E, 0xFFF4EFE4, 0xFF1E1E1E, 0xFF4A463F, 0xFF5E5A52, 0xFFD2CBBB, 0xFFB8B09E),
        p("claude-amber", "Claude Amber", "21st.dev", false, 0xFFFAF9F5, 0xFFF3F1EA, 0xFFE9E6DC, 0xFFFFFFFF, 0xFFE1DDD1, 0xFFC96442, 0xFF0A0A0A, 0xFF3D3929, 0xFF595853, 0xFF6E6D68, 0xFFDAD9D4, 0xFFB4B2A7),
        p("sage-garden", "Sage Garden", "21st.dev", false, 0xFFF8F7F4, 0xFFEFECE6, 0xFFE5E2D9, 0xFFFFFFFF, 0xFFDBD7CC, 0xFF7C9082, 0xFF0A0A0A, 0xFF1A1F2E, 0xFF4B525E, 0xFF6B7280, 0xFFE2DFD7, 0xFFC9C5BA),
        p("elegant-luxury", "Elegant Luxury", "21st.dev", false, 0xFFFAF7F5, 0xFFF3ECE8, 0xFFEAE1DC, 0xFFFFFFFF, 0xFFE0D4CD, 0xFF9B2C2C, 0xFFFFFFFF, 0xFF1A1A1A, 0xFF57534E, 0xFF78716C, 0xFFE9DDD2, 0xFFD6C5B6),
        p("twitter", "Twitter", "21st.dev", false, 0xFFFFFFFF, 0xFFF7F8F8, 0xFFEBEEF0, 0xFFFFFFFF, 0xFFE1E5E8, 0xFF1E9DF1, 0xFF0A0A0A, 0xFF0F1419, 0xFF4A5560, 0xFF68737E, 0xFFE1EAEF, 0xFFC9D6DE),
        p("vintage-paper", "Vintage Paper", "21st.dev", false, 0xFFF5F1E6, 0xFFEDE6D8, 0xFFE3DAC8, 0xFFFFFCF5, 0xFFD9CEB8, 0xFFA67C52, 0xFF0A0A0A, 0xFF4A3F35, 0xFF5C4E40, 0xFF7D6B56, 0xFFDBD0BA, 0xFFC2B397),
        p("graphite-mono", "Graphite Mono", "21st.dev", false, 0xFFFFFFFF, 0xFFF5F5F5, 0xFFEAEAEA, 0xFFFDFDFD, 0xFFE0E0E0, 0xFF171717, 0xFFFAFAFA, 0xFF0A0A0A, 0xFF525252, 0xFF737373, 0xFFE5E5E5, 0xFFCCCCCC),
        p("amber-slate", "Amber Slate", "21st.dev", false, 0xFFF5F6F7, 0xFFECEEF0, 0xFFE2E5E8, 0xFFFFFFFF, 0xFFD6DAE0, 0xFFDF6035, 0xFF0A0A0A, 0xFF1F242B, 0xFF4B525C, 0xFF6B7280, 0xFFD5D9DF, 0xFFBAC0C9),
        p("azure-mono", "Azure Mono", "21st.dev", false, 0xFFFCFCFC, 0xFFF3F5F8, 0xFFE8ECF2, 0xFFFFFFFF, 0xFFDCE2EC, 0xFF2E67FF, 0xFFFFFFFF, 0xFF0E142B, 0xFF3D4663, 0xFF5B6480, 0xFFE2E5EB, 0xFFC6CBD6),
        p("t3-chat", "T3 Chat", "21st.dev", false, 0xFFFAF5FA, 0xFFF4E9F3, 0xFFEEDBF0, 0xFFFFFFFF, 0xFFE6CBE7, 0xFFA84370, 0xFFFFFFFF, 0xFF501854, 0xFF6A2B6F, 0xFF834588, 0xFFEBC4EB, 0xFFD6A3D8),
        p("indigo-mono", "Indigo Mono", "21st.dev", false, 0xFFFAFAFA, 0xFFF3F3F5, 0xFFE8E9EE, 0xFFFFFFFF, 0xFFDCDDE4, 0xFF3F5EC2, 0xFFEFF6FF, 0xFF0F172A, 0xFF475569, 0xFF64748B, 0xFFE4E4E7, 0xFFCBD0DA)
    )

    val pairs: List<AppThemePair> = darkThemes.indices.map { i ->
        AppThemePair(light = lightThemes[i], dark = darkThemes[i])
    }

    fun pairById(id: String?): AppThemePair =
        pairs.firstOrNull { it.id == id } ?: pairs.first()

    fun byId(id: String?, isDark: Boolean = true): AppThemePalette =
        pairById(id).forDarkMode(isDark)
}

/**
 * Lightweight View styling helpers using D-pad focus StateListDrawables so TV
 * navigation always shows a crisp high-contrast accent ring with zero extra XML drawables.
 */
object TvDrawables {
    fun focusableSurface(
        bgColor: Int,
        borderColor: Int,
        focusBorderColor: Int,
        focusBgColor: Int = bgColor,
        radiusPx: Float = 24f,
        strokePx: Int = 2,
        focusStrokePx: Int = 5
    ): StateListDrawable {
        val focused = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = radiusPx
            setColor(focusBgColor)
            setStroke(focusStrokePx, focusBorderColor)
        }
        val normal = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = radiusPx
            setColor(bgColor)
            setStroke(strokePx, borderColor)
        }
        return StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_focused), focused)
            addState(intArrayOf(android.R.attr.state_selected), focused)
            addState(intArrayOf(android.R.attr.state_pressed), focused)
            addState(intArrayOf(), normal)
        }
    }

    fun focusableButton(
        bgColor: Int,
        borderColor: Int,
        focusBgColor: Int,
        focusBorderColor: Int,
        radiusPx: Float = 18f
    ): StateListDrawable = focusableSurface(
        bgColor = bgColor,
        borderColor = borderColor,
        focusBorderColor = focusBorderColor,
        focusBgColor = focusBgColor,
        radiusPx = radiusPx,
        strokePx = 2,
        focusStrokePx = 5
    )

    fun textColorSelector(normalColor: Int, focusedColor: Int): ColorStateList = ColorStateList(
        arrayOf(
            intArrayOf(android.R.attr.state_focused),
            intArrayOf(android.R.attr.state_pressed),
            intArrayOf()
        ),
        intArrayOf(focusedColor, focusedColor, normalColor)
    )

    fun pill(bgColor: Int, borderColor: Int = Color.TRANSPARENT, radiusPx: Float = 999f): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = radiusPx
            setColor(bgColor)
            if (borderColor != Color.TRANSPARENT) setStroke(2, borderColor)
        }
}
