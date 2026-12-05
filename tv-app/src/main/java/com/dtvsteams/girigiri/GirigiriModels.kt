package com.dtvsteams.girigiri

import com.dtvsteams.ui.UnifiedEpisodeLink
import com.dtvsteams.ui.UnifiedFilterGroup
import com.dtvsteams.ui.UnifiedFilterOption
import com.dtvsteams.ui.UnifiedSourceGroup
import com.dtvsteams.ui.UnifiedVodCard
import com.dtvsteams.ui.UnifiedVodDetail

/**
 * GiriGiri愛 (https://ani.girigirilove.com/) data models.
 *
 * showId            -> "girigiri"
 * episode-id prefix -> "giri_"
 */
data class GirigiriCategory(val typeId: String, val name: String)

object GirigiriCategories {
    val all: List<GirigiriCategory> = listOf(
        GirigiriCategory("home", "精選"),
        GirigiriCategory("2", "日番"),
        GirigiriCategory("3", "美番"),
        GirigiriCategory("21", "劇場版"),
        GirigiriCategory("20", "真人番劇"),
        GirigiriCategory("24", "BD副音軌"),
        GirigiriCategory("26", "演唱會及其他")
    )

    fun nameForId(id: String): String =
        all.firstOrNull { it.typeId == id && it.typeId != "home" }?.name.orEmpty()
}

data class GirigiriFilterOption(val label: String, val value: String)

data class GirigiriFilterGroup(
    val title: String,
    val key: String,
    val options: List<GirigiriFilterOption>
) {
    fun toUnified(): UnifiedFilterGroup =
        UnifiedFilterGroup(title, key, options.map { UnifiedFilterOption(it.label, it.value) })
}

data class GirigiriFilterState(
    val vodClass: String = "",
    val area: String = "",
    val year: String = "",
    val version: String = "",
    val state: String = "",
    val lang: String = "",
    val sortBy: String = ""
) {
    val hasActiveFilters: Boolean
        get() = vodClass.isNotEmpty() || area.isNotEmpty() || year.isNotEmpty() ||
            version.isNotEmpty() || state.isNotEmpty() || lang.isNotEmpty()

    val cacheSignature: String
        get() = "c=$vodClass:a=$area:y=$year:v=$version:s=$state:l=$lang:by=$sortBy"

    fun valueForKey(key: String): String = when (key) {
        "class" -> vodClass
        "area" -> area
        "year" -> year
        "version" -> version
        "state" -> state
        "lang" -> lang
        else -> ""
    }

    fun copyWithKey(key: String, value: String): GirigiriFilterState = when (key) {
        "class" -> copy(vodClass = value)
        "area" -> copy(area = value)
        "year" -> copy(year = value)
        "version" -> copy(version = value)
        "state" -> copy(state = value)
        "lang" -> copy(lang = value)
        else -> this
    }
}

data class GirigiriVodItem(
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
    val overview: String = ""
) {
    val vodKey: String
        get() = "giri_$id"
}

data class GirigiriHomeSection(
    val title: String,
    val typeId: String?,
    val items: List<GirigiriVodItem>
)

data class GirigiriPageResult(
    val items: List<GirigiriVodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<GirigiriFilterGroup> = emptyList()
)

data class GirigiriEpisodeLink(
    val label: String,
    val playPath: String
)

data class GirigiriSourceGroup(
    val name: String,
    val episodes: List<GirigiriEpisodeLink>
)

data class GirigiriVodDetail(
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
    val sourceGroups: List<GirigiriSourceGroup> = emptyList(),
    val relatedTitle: String = "",
    val relatedItems: List<GirigiriVodItem> = emptyList()
)

fun GirigiriVodItem.toUnifiedCard(): UnifiedVodCard = UnifiedVodCard(
    id = id,
    title = title,
    detailUrl = detailUrl,
    posterUrl = posterUrl,
    score = score,
    status = status,
    actors = actors
)

fun GirigiriVodDetail.toUnified(): UnifiedVodDetail = UnifiedVodDetail(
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
