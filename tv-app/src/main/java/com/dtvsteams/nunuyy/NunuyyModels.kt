package com.dtvsteams.nunuyy

data class NunuyyCategory(val typeSlug: String, val name: String)

object NunuyyCategories {
    val all: List<NunuyyCategory> = listOf(
        NunuyyCategory("tv", "電視劇"),
        NunuyyCategory("movie", "電影"),
        NunuyyCategory("show", "綜藝"),
        NunuyyCategory("anime", "動漫")
    )
}

data class NunuyyFilterOption(val label: String, val value: String)

data class NunuyyFilterGroup(
    val title: String,
    val key: String,
    val options: List<NunuyyFilterOption>
)

data class NunuyyFilterState(
    val genre: String = "",
    val country: String = "",
    val year: String = "",
    val sortBy: String = "" // "", "click", "rating"
) {
    val hasActiveFilters: Boolean
        get() = genre.isNotEmpty() || country.isNotEmpty() || year.isNotEmpty()

    val cacheSignature: String
        get() = "$genre|$country|$year|$sortBy"
}

data class NunuyyVodItem(
    val id: String,
    val title: String,
    val detailUrl: String,
    val posterUrl: String,
    val score: String = "",
    val status: String = "",
    val actors: String = ""
)

data class NunuyyHomeSection(
    val title: String,
    val typeSlug: String?,
    val items: List<NunuyyVodItem>
)

data class NunuyyPageResult(
    val items: List<NunuyyVodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<NunuyyFilterGroup> = emptyList()
)

data class NunuyyEpisodeLink(
    val label: String,
    val playPath: String,
    val sid: String = "1",
    val nid: String = ""
)

data class NunuyySourceGroup(
    val name: String,
    val episodes: List<NunuyyEpisodeLink>
)

data class NunuyyVodDetail(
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
    val sourceGroups: List<NunuyySourceGroup> = emptyList(),
    val relatedTitle: String = "",
    val relatedItems: List<NunuyyVodItem> = emptyList()
)
