package com.dtvsteams.duboku

data class DubokuCategory(
    val id: Int,
    val name: String,
    val englishName: String
)

object DubokuCategories {
    val all: List<DubokuCategory> = listOf(
        DubokuCategory(20, "港劇", "HK Drama"),
        DubokuCategory(3, "綜藝", "Variety"),
        DubokuCategory(2, "連續劇", "Series"),
        DubokuCategory(13, "陸劇", "C-Drama"),
        DubokuCategory(15, "日韓劇", "J/K-Drama"),
        DubokuCategory(14, "台泰劇", "TW/TH"),
        DubokuCategory(1, "電影", "Movies"),
        DubokuCategory(4, "動漫", "Anime"),
        DubokuCategory(21, "短劇", "Shorts")
    )

    val defaultCategory: DubokuCategory = DubokuCategory(3, "綜藝", "Variety")
}

data class DubokuFilterOption(
    val label: String,
    val value: String
)

data class DubokuFilterGroup(
    val title: String,
    val key: String, // type, class, area, year, lang, letter, by
    val options: List<DubokuFilterOption>
)

data class DubokuFilterState(
    val sortBy: String = "", // "" (时间), "人气", "评分"
    val area: String = "",
    val subClass: String = "",
    val year: String = "",
    val lang: String = "",
    val letter: String = ""
) {
    val hasActiveFilters: Boolean
        get() = area.isNotEmpty() ||
            subClass.isNotEmpty() ||
            year.isNotEmpty() ||
            lang.isNotEmpty() ||
            letter.isNotEmpty()

    val cacheSignature: String
        get() = "$sortBy|$area|$subClass|$year|$lang|$letter"
}

data class DubokuVodItem(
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

data class DubokuHomeSection(
    val title: String,
    val typeId: Int? = null,
    val items: List<DubokuVodItem>
)

data class DubokuPageResult(
    val items: List<DubokuVodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<DubokuFilterGroup> = emptyList()
)

data class DubokuEpisodeLink(
    val label: String,
    val playPath: String,
    val sid: String = "1",
    val nid: String = "1"
)

data class DubokuSourceGroup(
    val name: String,
    val episodes: List<DubokuEpisodeLink>
)

data class DubokuVodDetail(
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
    val sourceGroups: List<DubokuSourceGroup> = emptyList(),
    val relatedTitle: String = "",
    val relatedItems: List<DubokuVodItem> = emptyList()
)

data class DubokuPlayData(
    val url: String,
    val urlNext: String = "",
    val from: String = "",
    val encrypt: Int = 0,
    val trysee: Int = 0,
    val linkNext: String = "",
    val linkPre: String = ""
)

data class HlsVariant(
    val url: String,
    val bandwidth: Int
)

data class HlsPlaylistInfo(
    val isMaster: Boolean,
    val variants: List<HlsVariant> = emptyList(),
    val segmentUrls: List<String> = emptyList(),
    val hasUnsupportedEncryption: Boolean = false
)
