package com.dtvsteams.kazumi

import com.dtvsteams.ui.UnifiedEpisodeLink
import com.dtvsteams.ui.UnifiedFilterGroup
import com.dtvsteams.ui.UnifiedFilterOption
import com.dtvsteams.ui.UnifiedSourceGroup
import com.dtvsteams.ui.UnifiedVodCard
import com.dtvsteams.ui.UnifiedVodDetail

data class KazumiCategory(val typeId: String, val name: String)

object KazumiCategories {
    val home = KazumiCategory("home", "精選")
    val calendar = KazumiCategory("calendar", "新番時間表")
    val tv = KazumiCategory("tv", "TV 動畫")
    val movie = KazumiCategory("movie", "劇場版")
    val ova = KazumiCategory("ova", "OVA")

    val all: List<KazumiCategory> = listOf(home, calendar, tv, movie, ova)
}

data class KazumiFilterOption(val label: String, val value: String)

data class KazumiFilterGroup(
    val title: String,
    val key: String,
    val options: List<KazumiFilterOption>
) {
    fun toUnified(): UnifiedFilterGroup = UnifiedFilterGroup(
        title = title,
        key = key,
        options = options.map { UnifiedFilterOption(it.label, it.value) }
    )
}

data class KazumiFilterState(
    val tag: String = "",
    val year: String = "",
    val sortBy: String = "heat"
) {
    val hasActiveFilters: Boolean
        get() = tag.isNotEmpty() || year.isNotEmpty()

    val cacheSignature: String
        get() = "$sortBy|$tag|$year"

    fun valueForKey(key: String): String = when (key) {
        "tag" -> tag
        "year" -> year
        else -> ""
    }

    fun copyWithKey(key: String, value: String): KazumiFilterState = when (key) {
        "tag" -> copy(tag = value)
        "year" -> copy(year = value)
        else -> this
    }
}

data class KazumiVodItem(
    val id: String,
    val title: String,
    val detailUrl: String,
    val posterUrl: String,
    val score: String = "",
    val status: String = "",
    val categoryName: String = "",
    val region: String = "日本",
    val year: String = "",
    val overview: String = ""
) {
    val vodKey: String
        get() = "kzmi_$id"
}

data class KazumiHomeSection(
    val title: String,
    val typeId: String?,
    val items: List<KazumiVodItem>
)

data class KazumiPageResult(
    val items: List<KazumiVodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<KazumiFilterGroup> = emptyList()
)

data class KazumiEpisodeLink(val label: String, val playPath: String)

data class KazumiSourceGroup(val name: String, val episodes: List<KazumiEpisodeLink>)

data class KazumiVodDetail(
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
    val sourceGroups: List<KazumiSourceGroup> = emptyList(),
    val relatedTitle: String = "相關動畫",
    val relatedItems: List<KazumiVodItem> = emptyList()
)

fun KazumiVodItem.toUnifiedCard(): UnifiedVodCard = UnifiedVodCard(
    id = id,
    title = title,
    detailUrl = detailUrl,
    posterUrl = posterUrl,
    score = score,
    status = status,
    actors = ""
)

fun KazumiVodDetail.toUnified(): UnifiedVodDetail = UnifiedVodDetail(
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
