package com.dtvsteams.kkys20

import com.dtvsteams.ui.UnifiedEpisodeLink
import com.dtvsteams.ui.UnifiedSourceGroup
import com.dtvsteams.ui.UnifiedVodCard
import com.dtvsteams.ui.UnifiedVodDetail

/**
 * 可可影視 (kkys20) data models — mirrors the Huarenok models 1:1.
 *
 * showId            -> "kkys20"
 * episode-id prefix -> "kkys_"
 */
data class Kkys20Category(val typeId: String, val name: String)

object Kkys20Categories {
    /** "home" is the special id that maps to "/" (首頁). */
    val all: List<Kkys20Category> = listOf(
        Kkys20Category("home", "首頁"),
        Kkys20Category("1", "電影"),
        Kkys20Category("2", "連續劇"),
        Kkys20Category("3", "動漫"),
        Kkys20Category("4", "綜藝紀錄"),
        Kkys20Category("6", "短劇"),
        Kkys20Category("new", "今日更新")
    )
}

data class Kkys20FilterOption(val label: String, val value: String)

data class Kkys20FilterGroup(
    val title: String,
    val key: String,
    val options: List<Kkys20FilterOption>
)

data class Kkys20FilterState(
    val vodClass: String = "",
    val area: String = "",
    val lang: String = "",
    val year: String = "",
    val sortBy: String = "" // "" = 最熱(預設3), "2" = 最新, "4" = 評分, "1" = 綜合
) {
    val hasActiveFilters: Boolean
        get() = vodClass.isNotEmpty() || area.isNotEmpty() || lang.isNotEmpty() || year.isNotEmpty()

    val cacheSignature: String
        get() = "$vodClass|$area|$lang|$year|$sortBy"

    fun valueForKey(key: String): String = when (key) {
        "class", "genre" -> vodClass
        "area", "country" -> area
        "lang", "language" -> lang
        "year" -> year
        else -> ""
    }

    fun copyWithKey(key: String, value: String): Kkys20FilterState = when (key) {
        "class", "genre" -> copy(vodClass = value)
        "area", "country" -> copy(area = value)
        "lang", "language" -> copy(lang = value)
        "year" -> copy(year = value)
        else -> this
    }
}

data class Kkys20VodItem(
    val id: String,
    val title: String,
    val detailUrl: String,
    val posterUrl: String,
    val score: String = "",
    val status: String = "",
    val actors: String = "",
    val director: String = "",
    val categoryName: String = "",
    val region: String = "",
    val year: String = "",
    val overview: String = "",
    val remarks: String = ""
) {
    /** Catalog id used by Favorites/History/Library, e.g. "kkys_337538". */
    val vodKey: String
        get() = "kkys_$id"
}

data class Kkys20HomeSection(
    val title: String,
    val typeId: String?,
    val items: List<Kkys20VodItem>
)

data class Kkys20PageResult(
    val items: List<Kkys20VodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<Kkys20FilterGroup> = emptyList()
)

data class Kkys20EpisodeLink(
    val label: String,
    val playPath: String,
    val vodId: String = ""
)

data class Kkys20SourceGroup(
    val name: String,
    val subtitle: String = "",
    val episodes: List<Kkys20EpisodeLink>
)

data class Kkys20VodDetail(
    val id: String,
    val title: String,
    val posterUrl: String,
    val score: String = "",
    val categoryName: String = "",
    val region: String = "",
    val year: String = "",
    val updatedAt: String = "",
    val actors: String = "",
    val director: String = "",
    val overview: String = "",
    val status: String = "",
    val sourceGroups: List<Kkys20SourceGroup> = emptyList(),
    val relatedTitle: String = "",
    val relatedItems: List<Kkys20VodItem> = emptyList()
)

// ---------------------------------------------------------------------------
// Unified conversions (same shape the other portals expose)
// ---------------------------------------------------------------------------

fun Kkys20VodItem.toUnifiedCard(): UnifiedVodCard = UnifiedVodCard(
    // The portal view adds the "kkys_" idPrefix itself when building the catalog
    // episode (mirrors Huarenok), so cards keep the raw numeric id.
    id = id,
    title = title,
    detailUrl = detailUrl,
    posterUrl = posterUrl,
    score = score,
    status = status,
    actors = actors
)

fun Kkys20VodDetail.toUnified(): UnifiedVodDetail = UnifiedVodDetail(
    id = id,
    title = title,
    posterUrl = posterUrl,
    score = score,
    categoryName = categoryName,
    region = region,
    year = year,
    updatedAt = updatedAt,
    actors = actors,
    director = director,
    overview = overview,
    sourceGroups = sourceGroups.map { g ->
        UnifiedSourceGroup(g.name, g.episodes.map { UnifiedEpisodeLink(it.label, it.playPath) })
    },
    relatedTitle = relatedTitle,
    relatedItems = relatedItems.map { it.toUnifiedCard() }
)
