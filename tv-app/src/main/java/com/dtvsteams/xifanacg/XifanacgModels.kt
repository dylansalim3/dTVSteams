package com.dtvsteams.xifanacg

import com.dtvsteams.ui.UnifiedEpisodeLink
import com.dtvsteams.ui.UnifiedFilterGroup
import com.dtvsteams.ui.UnifiedFilterOption
import com.dtvsteams.ui.UnifiedSourceGroup
import com.dtvsteams.ui.UnifiedVodCard
import com.dtvsteams.ui.UnifiedVodDetail

data class XifanacgCategory(val typeId: String, val name: String)

object XifanacgCategories {
    val home = XifanacgCategory("home", "精選")
    val ongoing = XifanacgCategory("1", "連載新番")
    val finished = XifanacgCategory("2", "完結舊番")
    val movie = XifanacgCategory("3", "劇場版")
    val usAnime = XifanacgCategory("4", "美漫")

    val all: List<XifanacgCategory> = listOf(home, ongoing, finished, movie, usAnime)
}

data class XifanacgFilterOption(val label: String, val value: String)

data class XifanacgFilterGroup(
    val title: String,
    val key: String,
    val options: List<XifanacgFilterOption>
) {
    fun toUnified(): UnifiedFilterGroup = UnifiedFilterGroup(
        title = title,
        key = key,
        options = options.map { UnifiedFilterOption(it.label, it.value) }
    )
}

data class XifanacgFilterState(
    val tag: String = "",
    val format: String = "",
    val year: String = "",
    val sortBy: String = "updated_at"
) {
    val hasActiveFilters: Boolean
        get() = tag.isNotEmpty() || format.isNotEmpty() || year.isNotEmpty()

    val cacheSignature: String
        get() = "$sortBy|$tag|$format|$year"

    fun valueForKey(key: String): String = when (key) {
        "tag" -> tag
        "format" -> format
        "year" -> year
        else -> ""
    }

    fun copyWithKey(key: String, value: String): XifanacgFilterState = when (key) {
        "tag" -> copy(tag = value)
        "format" -> copy(format = value)
        "year" -> copy(year = value)
        else -> this
    }
}

data class XifanacgVodItem(
    val id: String,
    val title: String,
    val detailUrl: String,
    val posterUrl: String,
    val score: String = "",
    val status: String = "",
    val actors: String = "",
    val director: String = "",
    val categoryName: String = "",
    val region: String = "日本",
    val year: String = "",
    val overview: String = ""
) {
    val vodKey: String
        get() = "xfan_$id"
}

data class XifanacgHomeSection(
    val title: String,
    val typeId: String?,
    val items: List<XifanacgVodItem>
)

data class XifanacgPageResult(
    val items: List<XifanacgVodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<XifanacgFilterGroup> = emptyList()
)

data class XifanacgEpisodeLink(val label: String, val playPath: String)

data class XifanacgSourceGroup(val name: String, val episodes: List<XifanacgEpisodeLink>)

data class XifanacgVodDetail(
    val id: String,
    val title: String,
    val posterUrl: String,
    val score: String = "",
    val categoryName: String = "",
    val region: String = "日本",
    val year: String = "",
    val updatedAt: String = "",
    val actors: String = "",
    val director: String = "",
    val overview: String = "",
    val sourceGroups: List<XifanacgSourceGroup> = emptyList(),
    val relatedTitle: String = "系列與相關推薦",
    val relatedItems: List<XifanacgVodItem> = emptyList()
)

fun XifanacgVodItem.toUnifiedCard(): UnifiedVodCard = UnifiedVodCard(
    id = id,
    title = title,
    detailUrl = detailUrl,
    posterUrl = posterUrl,
    score = score,
    status = status,
    actors = actors
)

fun XifanacgVodDetail.toUnified(): UnifiedVodDetail = UnifiedVodDetail(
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
        UnifiedSourceGroup(
            name = g.name,
            episodes = g.episodes.map { UnifiedEpisodeLink(it.label, it.playPath) }
        )
    },
    relatedTitle = relatedTitle,
    relatedItems = relatedItems.map { it.toUnifiedCard() }
)
