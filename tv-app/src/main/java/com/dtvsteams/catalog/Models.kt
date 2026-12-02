package com.dtvsteams.catalog

import org.json.JSONArray
import org.json.JSONObject

data class CatalogPart(
    val label: String,
    val url: String,
    val title: String = "",
    val duration: String = "35分",
    val streamUrl: String = "",
    val fallbackStreamUrl: String = ""
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("label", label)
        put("url", url)
        put("title", title)
        put("duration", duration)
        put("streamUrl", streamUrl)
        put("fallbackStreamUrl", fallbackStreamUrl)
    }

    companion object {
        fun fromJson(json: JSONObject): CatalogPart = CatalogPart(
            label = json.optString("label", "Part 1"),
            url = json.optString("url", ""),
            title = json.optString("title", ""),
            duration = json.optString("duration", "35分"),
            streamUrl = json.optString("streamUrl", ""),
            fallbackStreamUrl = json.optString("fallbackStreamUrl", "")
        )
    }
}

data class CatalogEpisode(
    val id: String,
    val title: String,
    val date: String,
    val url: String,
    val showId: String = "",
    val showName: String = "",
    val overview: String = "",
    val backdrop: String = "",
    val poster: String = "",
    val match: Int = 98,
    val rating: String = "13+",
    val duration: String = "45分",
    val category: String = "trending",
    val tags: List<String> = listOf("綜藝", "熱門推薦"),
    val top10: Int? = null,
    val parts: List<CatalogPart> = emptyList()
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("title", title)
        put("date", date)
        put("url", url)
        put("showId", showId)
        put("showName", showName)
        put("overview", overview)
        put("backdrop", backdrop)
        put("poster", poster)
        put("match", match)
        put("rating", rating)
        put("duration", duration)
        put("category", category)
        put("tags", JSONArray(tags))
        if (top10 != null) put("top10", top10) else put("top10", JSONObject.NULL)
        put("parts", JSONArray().apply { parts.forEach { put(it.toJson()) } })
    }

    companion object {
        fun fromJson(json: JSONObject): CatalogEpisode {
            val title = json.optString("title", "Untitled")
            val url = json.optString("url", "")
            val id = json.optString("id", "")
            var sId = json.optString("showId", "")
            var sName = json.optString("showName", "")
            if (sId.isEmpty()) sId = Parser.detectShowId("$title $url $id")
            if (sName.isEmpty()) sName = Parser.detectShowName("$title $url $id")

            val tagsArr = json.optJSONArray("tags")
            val tagsList = mutableListOf<String>()
            if (tagsArr != null) {
                for (i in 0 until tagsArr.length()) {
                    tagsArr.optString(i).takeIf { it.isNotEmpty() }?.let { tagsList.add(it) }
                }
            }

            val partsArr = json.optJSONArray("parts")
            val partsList = mutableListOf<CatalogPart>()
            if (partsArr != null) {
                for (i in 0 until partsArr.length()) {
                    partsArr.optJSONObject(i)?.let { partsList.add(CatalogPart.fromJson(it)) }
                }
            }

            val top10Val = if (json.has("top10") && !json.isNull("top10")) json.optInt("top10") else null

            return CatalogEpisode(
                id = id,
                title = title,
                date = json.optString("date", ""),
                url = url,
                showId = sId,
                showName = sName,
                overview = json.optString("overview", ""),
                backdrop = json.optString("backdrop", ""),
                poster = json.optString("poster", ""),
                match = json.optInt("match", 95),
                rating = json.optString("rating", "13+"),
                duration = json.optString("duration", "45分"),
                category = json.optString("category", "trending"),
                tags = tagsList,
                top10 = top10Val,
                parts = partsList
            )
        }
    }
}

typealias Episode = CatalogEpisode
typealias Part = CatalogPart
