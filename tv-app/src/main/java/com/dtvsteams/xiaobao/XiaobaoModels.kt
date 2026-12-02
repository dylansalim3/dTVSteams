package com.dtvsteams.xiaobao

data class XiaobaoCategory(
    val typeId: Int,
    val name: String,
    val englishName: String
)

object XiaobaoCategories {
    val all: List<XiaobaoCategory> = listOf(
        XiaobaoCategory(202, "港劇", "HK Drama"),
        XiaobaoCategory(2, "電視劇", "Drama"),
        XiaobaoCategory(1, "電影", "Movies"),
        XiaobaoCategory(3, "綜藝", "Variety"),
        XiaobaoCategory(4, "動漫", "Anime"),
        XiaobaoCategory(5, "短劇", "Shorts")
    )

    val defaultCategory: XiaobaoCategory = all.first()
}

data class XiaobaoFilterOption(
    val label: String,
    val value: String
)

data class XiaobaoFilterGroup(
    val title: String,
    val key: String, // type, area, year, letter, by
    val options: List<XiaobaoFilterOption>
)

data class XiaobaoFilterState(
    val sortBy: Int = 0, // 0: time, 1: hits, 2: score
    val subType: String = "",
    val area: String = "",
    val year: String = "",
    val letter: String = ""
) {
    val bySlug: String
        get() = when (sortBy) {
            1 -> "hits"
            2 -> "score"
            else -> "time"
        }

    val hasActiveFilters: Boolean
        get() = subType.isNotEmpty() || area.isNotEmpty() || year.isNotEmpty() || letter.isNotEmpty()

    val cacheSignature: String
        get() = "$sortBy|$subType|$area|$year|$letter"
}

data class XiaobaoVodItem(
    val id: String,
    val title: String,
    val detailUrl: String,
    val posterUrl: String = "",
    val score: String = "",
    val status: String = "",
    val actors: String = "",
    val director: String = "",
    val categoryName: String = "",
    val region: String = "",
    val year: String = "",
    val overview: String = ""
)

data class XiaobaoHomeSection(
    val title: String,
    val typeId: Int? = null,
    val items: List<XiaobaoVodItem>
)

data class XiaobaoPageResult(
    val items: List<XiaobaoVodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<XiaobaoFilterGroup> = emptyList()
)

data class XiaobaoEpisodeLink(
    val label: String,
    val playPath: String,
    val sid: String = "1",
    val nid: String = "1"
)

data class XiaobaoSourceGroup(
    val name: String,
    val episodes: List<XiaobaoEpisodeLink>
)

data class XiaobaoVodDetail(
    val id: String,
    val title: String,
    val posterUrl: String = "",
    val score: String = "",
    val categoryName: String = "",
    val region: String = "",
    val year: String = "",
    val updatedAt: String = "",
    val actors: String = "",
    val director: String = "",
    val overview: String = "",
    val sourceGroups: List<XiaobaoSourceGroup> = emptyList(),
    val relatedTitle: String = "",
    val relatedItems: List<XiaobaoVodItem> = emptyList()
)
