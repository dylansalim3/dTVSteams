package com.dtvsteams.kubb

data class KubbCategory(
    val id: String,
    val cid: String,
    val name: String,
    val englishName: String,
    val region: String = ""
)

object KubbCategories {
    val all: List<KubbCategory> = listOf(
        KubbCategory("hk_drama", "0,1,4", "港劇", "HK Drama", "香港"),
        KubbCategory("drama", "0,1,4", "電視劇", "Drama"),
        KubbCategory("movie", "0,1,3", "電影", "Movies"),
        KubbCategory("variety", "0,1,5", "綜藝", "Variety"),
        KubbCategory("anime", "0,1,6", "動漫", "Anime"),
        KubbCategory("short", "0,1,8", "短劇", "Shorts"),
        KubbCategory("documentary", "0,1,7", "紀錄片", "Docs")
    )

    val defaultCategory: KubbCategory = all.first()
}

data class KubbFilterOption(
    val label: String,
    val value: String
)

data class KubbFilterGroup(
    val title: String,
    val key: String, // region, language, year
    val options: List<KubbFilterOption>
)

data class KubbFilterState(
    val sortBy: Int = 0, // 0: 最新, 1: 人氣, 2: 評分
    val region: String = "",
    val language: String = "",
    val year: String = ""
) {
    val hasActiveFilters: Boolean
        get() = region.isNotEmpty() || language.isNotEmpty() || year.isNotEmpty()

    val cacheSignature: String
        get() = "$sortBy|$region|$language|$year"
}

data class KubbVodItem(
    val key: String,
    val title: String,
    val posterUrl: String = "",
    val score: String = "",
    val status: String = "",
    val actors: String = "",
    val director: String = "",
    val categoryName: String = "",
    val region: String = "",
    val year: String = "",
    val lang: String = "",
    val cid: String = "",
    val overview: String = ""
)

data class KubbHomeSection(
    val title: String,
    val categoryId: String,
    val items: List<KubbVodItem>
)

data class KubbPageResult(
    val items: List<KubbVodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val totalCount: Int
)

data class KubbEpisodeLink(
    val key: String,
    val name: String,
    val updateDate: String = ""
)

data class KubbLanguageGroup(
    val name: String,
    val videoKey: String,
    val episodes: List<KubbEpisodeLink>
)

data class KubbVodDetail(
    val id: Int,
    val key: String,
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
    val cid: String = "",
    val lang: String = "",
    val languageGroups: List<KubbLanguageGroup> = emptyList(),
    val relatedItems: List<KubbVodItem> = emptyList()
)
