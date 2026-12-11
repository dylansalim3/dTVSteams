package com.dtvsteams.xifanacg

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.kazumi.KazumiService
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

class XifanacgService {
    companion object {
        const val WEB_BASE = KazumiService.XIFAN_WEB_BASE
        const val API_BASE = KazumiService.XIFAN_API_BASE
        const val ANON_KEY = KazumiService.XIFAN_ANON_KEY

        private val DEFAULT_TAGS = listOf(
            "奇幻", "科幻", "恋爱", "喜剧", "动作", "日常", "校园", "悬疑", "热血", "冒险",
            "治愈", "异世界", "漫画改", "轻小说改", "原创", "百合", "催泪"
        )

        fun extractAnimeId(input: String): String {
            val clean = input.trim().removePrefix("xfan_").trim()
            val match = Regex("/anime/(\\d+)").find(clean)
            if (match != null) return match.groupValues[1]
            return clean
        }

        fun detailUrl(idOrPath: String): String = "$WEB_BASE/anime/${extractAnimeId(idOrPath)}"

        fun playUrl(playPath: String): String = "xifan:${playPath.trim().removePrefix("xifan:")}"

        fun sortSources(rawSources: JSONArray?): List<JSONObject> {
            if (rawSources == null) return emptyList()
            return (0 until rawSources.length())
                .mapNotNull { rawSources.optJSONObject(it) }
                .sortedBy { src ->
                    val code = src.optString("code", "").trim().lowercase()
                    val n = src.optString("name", "").trim()
                    when {
                        code == "al" || code == "xfy2" || n.contains("主线-2") || n.contains("旧番主线") -> 0
                        code == "cs" || n.contains("备用") -> 1
                        code == "xfxf1" || n.contains("新番主线-1") -> 3
                        else -> 2
                    }
                }
        }

        fun buildFilterGroups(): List<XifanacgFilterGroup> {
            val years = (2010..2026).reversed().map { y -> XifanacgFilterOption("$y", "$y") }
            return listOf(
                XifanacgFilterGroup(
                    title = "標籤",
                    key = "tag",
                    options = listOf(XifanacgFilterOption("全部", "")) +
                        DEFAULT_TAGS.map { XifanacgFilterOption(it, it) }
                ),
                XifanacgFilterGroup(
                    title = "形式",
                    key = "format",
                    options = listOf(
                        XifanacgFilterOption("全部", ""),
                        XifanacgFilterOption("TV", "tv"),
                        XifanacgFilterOption("劇場版", "movie"),
                        XifanacgFilterOption("OVA", "ova"),
                        XifanacgFilterOption("其他", "other")
                    )
                ),
                XifanacgFilterGroup(
                    title = "年份",
                    key = "year",
                    options = listOf(XifanacgFilterOption("全部", "")) + years
                )
            )
        }

        fun mapAnimeRow(row: JSONObject, fallbackCat: String = ""): XifanacgVodItem? {
            val id = row.opt("id")?.toString()?.trim().orEmpty()
            if (id.isEmpty()) return null
            val title = row.optString("title", "").ifEmpty { row.optString("title_original", "") }.trim()
            if (title.isEmpty()) return null
            val scoreVal = row.optDouble("bangumi_score", 0.0)
            val curEp = row.optInt("current_episodes", 0)
            val totalEp = row.optInt("total_episodes", 0)
            val isFinished = row.optBoolean("is_finished", false)
            val status = when {
                isFinished && totalEp > 0 -> "全${totalEp}話"
                isFinished -> "已完結"
                curEp > 0 -> "更新至第${curEp}話"
                totalEp > 0 -> "共${totalEp}話"
                else -> ""
            }
            val typeName = row.optJSONObject("anime_type")?.optString("name", "")?.trim().orEmpty()
            val catName = when {
                typeName.isNotEmpty() -> typeName
                fallbackCat.isNotEmpty() -> fallbackCat
                else -> row.optString("format", "").uppercase(Locale.US)
            }
            val actorsArr = row.optJSONArray("actors")
            val actors = if (actorsArr != null) {
                buildList {
                    for (i in 0 until actorsArr.length()) {
                        actorsArr.optString(i, "").trim().takeIf { it.isNotEmpty() }?.let { add(it) }
                    }
                }.joinToString(" / ")
            } else {
                row.optString("actors", "").trim()
            }
            val yr = row.opt("release_year")?.toString()?.trim().orEmpty()
            return XifanacgVodItem(
                id = id,
                title = title,
                detailUrl = detailUrl(id),
                posterUrl = row.optString("cover_url", "").trim(),
                score = if (scoreVal > 0.0) String.format(Locale.US, "%.1f", scoreVal) else "",
                status = status,
                actors = actors,
                director = row.optString("director", "").trim(),
                categoryName = catName,
                year = if (yr == "null") "" else yr,
                overview = row.optString("description", "").trim()
            )
        }

        private fun headers(): Map<String, String> = mapOf(
            "apikey" to ANON_KEY,
            "Authorization" to "Bearer $ANON_KEY",
            "Content-Type" to "application/json",
            "Accept" to "application/json",
            "Referer" to "$WEB_BASE/",
            "Origin" to WEB_BASE,
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA
        )
    }

    private suspend fun rpcPost(fnName: String, body: JSONObject): String {
        val (code, text) = KazumiService.postXifanRpc(fnName, body.toString(), timeoutSec = 12L)
        if (code !in 200..299) throw IllegalStateException("XifanACG HTTP $code")
        return text
    }

    suspend fun fetchHome(): List<XifanacgHomeSection> = coroutineScope {
        val specs = listOf(
            Triple("連載新番", "1", JSONObject().put("filter_type_id", 1).put("sort_by", "updated_at")),
            Triple("熱門排行榜", "2", JSONObject().put("sort_by", "view_count")),
            Triple("劇場版", "3", JSONObject().put("filter_type_id", 3).put("sort_by", "updated_at")),
            Triple("高分完結舊番", "2", JSONObject().put("filter_type_id", 2).put("sort_by", "bangumi_score")),
            Triple("美漫精選", "4", JSONObject().put("filter_type_id", 4).put("sort_by", "updated_at"))
        )
        val deferred = specs.map { (title, tid, extra) ->
            title to Pair(tid, async {
                runCatching {
                    extra.put("page_number", 1).put("items_per_page", 12).put("sort_order", "desc")
                    JSONArray(rpcPost("search_animes", extra))
                }.getOrNull()
            })
        }
        buildList {
            for ((title, pair) in deferred) {
                val (tid, job) = pair
                val arr = job.await() ?: continue
                val items = buildList {
                    for (i in 0 until arr.length()) {
                        arr.optJSONObject(i)?.let { mapAnimeRow(it, title) }?.let { add(it) }
                    }
                }
                if (items.isNotEmpty()) add(XifanacgHomeSection(title, tid, items))
            }
        }
    }

    suspend fun fetchCategory(typeId: String, page: Int, filter: XifanacgFilterState): XifanacgPageResult {
        val safePage = maxOf(1, page)
        val limit = 24
        val body = JSONObject().apply {
            put("page_number", safePage)
            put("items_per_page", limit)
            put("sort_by", filter.sortBy.ifBlank { "updated_at" })
            put("sort_order", "desc")
            typeId.trim().toIntOrNull()?.takeIf { it > 0 }?.let { put("filter_type_id", it) }
            if (filter.tag.isNotBlank()) put("filter_meta_tags", JSONArray().put(filter.tag))
            if (filter.format.isNotBlank()) put("filter_format", filter.format)
            filter.year.trim().toIntOrNull()?.let { put("filter_release_year", it) }
        }
        val arr = JSONArray(rpcPost("search_animes", body))
        val items = buildList {
            for (i in 0 until arr.length()) {
                arr.optJSONObject(i)?.let { mapAnimeRow(it) }?.let { add(it) }
            }
        }
        val totalCount = if (arr.length() > 0) arr.optJSONObject(0)?.optInt("total_count", items.size) ?: items.size else items.size
        val totalPages = maxOf(1, (totalCount + limit - 1) / limit)
        return XifanacgPageResult(items, safePage, totalPages, buildFilterGroups())
    }

    suspend fun search(query: String, page: Int): XifanacgPageResult {
        val q = query.trim()
        if (q.isEmpty()) return XifanacgPageResult(emptyList(), 1, 1)
        val safePage = maxOf(1, page)
        val limit = 24
        val body = JSONObject().apply {
            put("search_term", q)
            put("page_number", safePage)
            put("items_per_page", limit)
            put("sort_by", "view_count")
            put("sort_order", "desc")
        }
        val arr = JSONArray(rpcPost("search_animes", body))
        val items = buildList {
            for (i in 0 until arr.length()) {
                arr.optJSONObject(i)?.let { mapAnimeRow(it) }?.let { add(it) }
            }
        }
        val totalCount = if (arr.length() > 0) arr.optJSONObject(0)?.optInt("total_count", items.size) ?: items.size else items.size
        val totalPages = maxOf(1, (totalCount + limit - 1) / limit)
        return XifanacgPageResult(items, safePage, totalPages)
    }

    suspend fun fetchDetail(idOrUrl: String): XifanacgVodDetail {
        val cleanId = extractAnimeId(idOrUrl)
        val pid = cleanId.toLongOrNull() ?: throw IllegalArgumentException("無效的稀飯動漫 ID")
        val data = JSONObject(rpcPost("get_anime_detail", JSONObject().put("p_id", pid)))
        val anime = data.optJSONObject("anime") ?: throw IllegalStateException("找不到該動畫詳情")
        val mapped = mapAnimeRow(anime) ?: throw IllegalStateException("詳情解析失敗")
        val tagsArr = anime.optJSONArray("meta_tags") ?: JSONArray()
        val tags = buildList {
            for (i in 0 until minOf(5, tagsArr.length())) {
                tagsArr.optString(i, "").trim().takeIf { it.isNotEmpty() }?.let { add(it) }
            }
        }.joinToString(" / ")

        val sortedSources = sortSources(data.optJSONArray("sources"))
        val groups = mutableListOf<XifanacgSourceGroup>()
        for (src in sortedSources) {
            val srcId = src.optLong("id", 0L)
            if (srcId <= 0L) continue
            val name = src.optString("name", "").ifEmpty { src.optString("code", "線路 ${groups.size + 1}") }.trim()
            val epsArr = src.optJSONArray("episodes") ?: JSONArray()
            val eps = mutableListOf<XifanacgEpisodeLink>()
            for (eIdx in 0 until epsArr.length()) {
                val ep = epsArr.optJSONObject(eIdx) ?: continue
                val epId = ep.optLong("id", 0L)
                if (epId <= 0L) continue
                val t = ep.optString("title", "").trim()
                val num = ep.opt("episode_number")?.toString()?.trim().orEmpty()
                val label = when {
                    t.isNotEmpty() -> t
                    num.isNotEmpty() && num != "null" -> "第${num}話"
                    else -> "第${eIdx + 1}話"
                }
                eps.add(XifanacgEpisodeLink(label, "$epId:$srcId"))
            }
            if (eps.isNotEmpty()) groups.add(XifanacgSourceGroup(name, eps))
        }

        val relItems = mutableListOf<XifanacgVodItem>()
        val seen = HashSet<String>().apply { add(cleanId) }
        for (k in listOf("series_seasons", "related")) {
            val relArr = data.optJSONArray(k) ?: continue
            for (i in 0 until relArr.length()) {
                val item = relArr.optJSONObject(i)?.let { mapAnimeRow(it) } ?: continue
                if (seen.add(item.id)) relItems.add(item)
            }
        }

        return XifanacgVodDetail(
            id = cleanId,
            title = mapped.title,
            posterUrl = mapped.posterUrl,
            score = mapped.score,
            categoryName = tags.ifEmpty { mapped.categoryName },
            year = mapped.year,
            updatedAt = anime.optString("release_date", ""),
            actors = mapped.actors,
            director = mapped.director,
            overview = mapped.overview,
            sourceGroups = groups,
            relatedItems = relItems.take(12)
        )
    }
}
