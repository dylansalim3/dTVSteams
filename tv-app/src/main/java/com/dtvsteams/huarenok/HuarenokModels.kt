package com.dtvsteams.huarenok

data class HuarenokCategory(val typeId: String, val name: String)

object HuarenokCategories {
    val all: List<HuarenokCategory> = listOf(
        HuarenokCategory("1", "電影"),
        HuarenokCategory("2", "電視劇"),
        HuarenokCategory("3", "綜藝"),
        HuarenokCategory("4", "動漫"),
        HuarenokCategory("5", "短劇"),
        HuarenokCategory("42", "紀錄片")
    )
}

data class HuarenokFilterOption(val label: String, val value: String)

data class HuarenokFilterGroup(
    val title: String,
    val key: String,
    val options: List<HuarenokFilterOption>
)

data class HuarenokFilterState(
    val subtype: String = "",
    val area: String = "",
    val year: String = "",
    val lang: String = "",
    val sortBy: String = "time" // "time", "hits", "score"
) {
    val hasActiveFilters: Boolean
        get() = subtype.isNotEmpty() || area.isNotEmpty() || year.isNotEmpty() || lang.isNotEmpty()

    val cacheSignature: String
        get() = "$subtype|$area|$year|$lang|$sortBy"
}

data class HuarenokVodItem(
    val id: String,
    val title: String,
    val detailUrl: String,
    val posterUrl: String,
    val score: String = "",
    val status: String = "",
    val actors: String = ""
)

data class HuarenokHomeSection(
    val title: String,
    val typeId: String?,
    val items: List<HuarenokVodItem>
)

data class HuarenokPageResult(
    val items: List<HuarenokVodItem>,
    val currentPage: Int,
    val totalPages: Int,
    val filterGroups: List<HuarenokFilterGroup> = emptyList()
)

data class HuarenokEpisodeLink(
    val label: String,
    val playPath: String,
    val sid: String = "1",
    val nid: String = ""
)

data class HuarenokSourceGroup(
    val name: String,
    val episodes: List<HuarenokEpisodeLink>
)

data class HuarenokVodDetail(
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
    val sourceGroups: List<HuarenokSourceGroup> = emptyList(),
    val relatedTitle: String = "",
    val relatedItems: List<HuarenokVodItem> = emptyList()
)

data class HuarenokPlayerConfig(
    val inlineUrl: String,
    val mt: String,
    val adDurationMs: Long,
    val lines: List<Triple<String, String, String>> // (site, label, playPath)
)
