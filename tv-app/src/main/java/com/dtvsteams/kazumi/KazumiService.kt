package com.dtvsteams.kazumi

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.girigiri.GirigiriService
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap

class KazumiService {
    companion object {
        const val BGM_API_BASE = "https://api.bgm.tv"
        const val BGM_USER_AGENT = "Predidit/Kazumi (https://github.com/Predidit/Kazumi)"
        const val XIFAN_API_BASE = "https://api.xifanacg.com"
        val XIFAN_API_BASES = listOf(
            "https://api.xifanacg.com",
            "https://supa.xifanacg.com",
            "https://api2.xifandm.net",
            "https://rzmsnqblptbceicadbyd.galentwww.cn"
        )
        const val XIFAN_WEB_BASE = "https://next.xifanacg.com"
        const val XIFAN_ANON_KEY = "sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA"

        private val xifanPlayCache = ConcurrentHashMap<String, Pair<String, Long>>()
        private val xifanBaseCooldownUntil = ConcurrentHashMap<String, Long>()
        private val homeCache = ConcurrentHashMap<String, Pair<List<KazumiHomeSection>, Long>>()
        private val detailCache = ConcurrentHashMap<String, Pair<KazumiVodDetail, Long>>()

        private fun orderedXifanBases(): List<String> {
            val now = System.currentTimeMillis()
            val ready = mutableListOf<String>()
            val cooling = mutableListOf<String>()
            for (base in XIFAN_API_BASES) {
                val until = xifanBaseCooldownUntil[base] ?: 0L
                if (until <= now) ready.add(base) else cooling.add(base)
            }
            return ready + cooling
        }

        suspend fun postXifanRpc(fnName: String, bodyJson: String, timeoutSec: Long = 12L): Pair<Int, String> {
            var lastPair = Pair(502, "")
            for (base in orderedXifanBases()) {
                val res = runCatching {
                    HttpClientProvider.postJson(
                        "$base/rest/v1/rpc/$fnName",
                        bodyJson,
                        xifanHeaders(),
                        timeoutSec
                    )
                }.getOrNull() ?: continue
                if (res.first == 429) {
                    xifanBaseCooldownUntil[base] = System.currentTimeMillis() + 60_000L
                    lastPair = res
                    continue
                }
                if (res.first in 200..299) return res
                lastPair = res
            }
            return lastPair
        }

        private val DEFAULT_TAGS = listOf(
            "奇幻", "科幻", "恋爱", "喜剧", "动作", "日常", "校园", "悬疑", "热血", "冒险",
            "治愈", "异世界", "漫画改", "小说改", "原创", "音乐", "运动", "百合"
        )

        fun extractSubjectId(input: String): String {
            val clean = input.trim().removePrefix("kzmi_").trim()
            val match = Regex("/subject/(\\d+)").find(clean)
            if (match != null) return match.groupValues[1]
            if (Regex("^\\d+$").matches(clean)) return clean
            return clean
        }

        fun detailUrl(idOrPath: String): String = "https://bgm.tv/subject/${extractSubjectId(idOrPath)}"

        fun playUrl(playPath: String): String = playPath.trim()

        fun isKazumiPlayUrl(url: String): Boolean {
            val clean = url.trim()
            return clean.startsWith("xifan:") || clean.startsWith("moonci:")
        }

        fun upgradePosterUrl(raw: String): String {
            val v = raw.trim()
            if (v.isEmpty()) return ""
            if (v.startsWith("//")) return "https:$v"
            if (v.startsWith("http://lain.bgm.tv/")) return "https://${v.substring(7)}"
            return v
        }

        fun buildFilterGroups(): List<KazumiFilterGroup> {
            val years = (2010..2026).reversed().map { y -> KazumiFilterOption("$y", "$y") }
            return listOf(
                KazumiFilterGroup(
                    title = "類型",
                    key = "tag",
                    options = listOf(KazumiFilterOption("全部", "")) +
                        DEFAULT_TAGS.map { KazumiFilterOption(it, it) }
                ),
                KazumiFilterGroup(
                    title = "年份",
                    key = "year",
                    options = listOf(KazumiFilterOption("全部", "")) + years
                )
            )
        }

        fun mapBgmSubjectItem(obj: JSONObject): KazumiVodItem? {
            val id = obj.opt("id")?.toString()?.trim().orEmpty()
            if (id.isEmpty()) return null
            val nameCn = obj.optString("name_cn", "").trim()
            val nameRaw = obj.optString("name", "").trim()
            val title = nameCn.ifEmpty { nameRaw }
            if (title.isEmpty()) return null

            val images = obj.optJSONObject("images")
            val posterRaw = listOf("large", "common", "medium", "small")
                .map { images?.optString(it, "")?.trim().orEmpty() }
                .firstOrNull { it.isNotEmpty() }.orEmpty()

            val ratingScore = obj.optJSONObject("rating")?.optDouble("score", 0.0)
                ?: obj.optDouble("score", 0.0)
            val airDate = obj.optString("date", "").ifEmpty { obj.optString("air_date", "") }.trim()
            val yearMatch = Regex("^(\\d{4})").find(airDate)
            val eps = obj.optInt("eps", obj.optInt("total_episodes", 0))
            val status = if (eps > 0) "全${eps}話" else airDate

            return KazumiVodItem(
                id = id,
                title = title,
                detailUrl = detailUrl(id),
                posterUrl = upgradePosterUrl(posterRaw),
                score = if (ratingScore > 0.0) String.format(java.util.Locale.US, "%.1f", ratingScore) else "",
                status = status,
                categoryName = obj.optString("platform", "動畫").ifEmpty { "動畫" },
                year = yearMatch?.groupValues?.get(1).orEmpty(),
                overview = obj.optString("summary", "").replace(Regex("<[^>]+>"), " ").replace(Regex("\\s+"), " ").trim()
            )
        }

        private fun normalizeTitle(raw: String): String =
            raw.lowercase().replace(Regex("[\\s\\u3000·・:：!！?？,，.。'\"“”‘’()（）\\[\\]【】\\-_~～/]+"), "")

        fun titleVariants(subject: JSONObject): List<String> {
            val out = mutableListOf<String>()
            val seen = HashSet<String>()
            for (key in listOf("name_cn", "name")) {
                val clean = subject.optString(key, "").trim()
                if (clean.isNotEmpty() && seen.add(clean)) out.add(clean)
                val stripped = clean
                    .replace(Regex("第[一二三四五六七八九十\\d]+[季部期篇]"), "")
                    .replace(Regex("(?i)\\bSeason\\s*\\d+\\b"), "")
                    .replace(Regex("(?i)\\bPart\\s*\\d+\\b"), "")
                    .trim()
                if (stripped.length >= 2 && seen.add(stripped)) out.add(stripped)
            }
            return out
        }

        fun scoreCandidateTitle(candidate: String, targets: List<String>): Int {
            val candNorm = normalizeTitle(candidate)
            if (candNorm.isEmpty()) return -1
            var best = 0
            for (i in targets.indices) {
                val tNorm = normalizeTitle(targets[i])
                if (tNorm.isEmpty()) continue
                val bonus = if (i == 0) 10 else 0
                if (candNorm == tNorm) {
                    best = maxOf(best, 1000 + bonus)
                } else if (candNorm.contains(tNorm) || tNorm.contains(candNorm)) {
                    val diff = kotlin.math.abs(candNorm.length - tNorm.length)
                    best = maxOf(best, 700 + bonus - minOf(200, diff * 5))
                } else {
                    val tChars = tNorm.toSet()
                    val overlap = tChars.count { candNorm.contains(it) }
                    val ratio = overlap.toDouble() / maxOf(1, tNorm.length)
                    if (ratio >= 0.45) {
                        best = maxOf(best, (ratio * 400).toInt() + bonus)
                    }
                }
            }
            return best
        }

        private fun bgmHeaders(): Map<String, String> = mapOf(
            "User-Agent" to BGM_USER_AGENT,
            "Accept" to "application/json"
        )

        private fun xifanHeaders(): Map<String, String> = mapOf(
            "apikey" to XIFAN_ANON_KEY,
            "Authorization" to "Bearer $XIFAN_ANON_KEY",
            "Content-Type" to "application/json",
            "Accept" to "application/json",
            "Referer" to "$XIFAN_WEB_BASE/",
            "Origin" to XIFAN_WEB_BASE,
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA
        )

        suspend fun resolvePlayStreamUrl(rawPath: String): String? {
            val clean = rawPath.trim()
            if (clean.isEmpty()) return null
            if (clean.startsWith("xifan:")) {
                val parts = clean.split(":")
                val epId = parts.getOrNull(1)?.toLongOrNull() ?: return null
                val srcId = parts.getOrNull(2)?.toLongOrNull() ?: return null
                val cacheKey = "$epId:$srcId"
                val cached = xifanPlayCache[cacheKey]
                if (cached != null && cached.second > System.currentTimeMillis()) {
                    return cached.first
                }
                val body = JSONObject().apply {
                    put("action", "fallback")
                    put("episode_id", epId)
                    put("source_id", srcId)
                }.toString()
                for (base in orderedXifanBases()) {
                    val (code, text) = runCatching {
                        HttpClientProvider.postJson(
                            "$base/functions/v1/issue-web-playback",
                            body,
                            xifanHeaders(),
                            timeoutSec = 10L
                        )
                    }.getOrNull() ?: continue
                    if (code == 429) {
                        val retrySec = runCatching {
                            JSONObject(text).optLong("retry_after", 60L)
                        }.getOrDefault(60L).coerceIn(15L, 180L)
                        xifanBaseCooldownUntil[base] = System.currentTimeMillis() + retrySec * 1000L
                        continue
                    }
                    if (code !in 200..299) continue
                    val url = runCatching { JSONObject(text).optString("url", "").trim() }.getOrDefault("")
                    if (url.isNotEmpty()) {
                        xifanPlayCache[cacheKey] = url to (System.currentTimeMillis() + 600_000L)
                        return url
                    }
                }
                return null
            }
            if (clean.startsWith("http://") || clean.startsWith("https://")) return clean
            return null
        }
    }

    private suspend fun bgmGetJson(path: String): String {
        val (code, body) = HttpClientProvider.getString("$BGM_API_BASE$path", bgmHeaders(), timeoutSec = 12L)
        if (code !in 200..299) throw IllegalStateException("Bangumi HTTP $code")
        return body
    }

    private suspend fun postBgmSearch(
        keyword: String = "",
        sort: String = "heat",
        categoryTag: String = "",
        tag: String = "",
        year: String = "",
        page: Int = 1,
        limit: Int = 24
    ): KazumiPageResult {
        val safePage = maxOf(1, page)
        val offset = (safePage - 1) * limit
        val tags = mutableListOf<String>()
        if (categoryTag.isNotBlank()) tags.add(categoryTag.trim())
        if (tag.isNotBlank() && tag.trim() != categoryTag.trim()) tags.add(tag.trim())

        val filter = JSONObject().apply {
            put("type", JSONArray().put(2))
            if (tags.isNotEmpty()) {
                put("tag", JSONArray(tags))
            }
            val yTrim = year.trim()
            if (Regex("^\\d{4}$").matches(yTrim)) {
                val y = yTrim.toInt()
                put("air_date", JSONArray().put(">=$y-01-01").put("<${y + 1}-01-01"))
            }
        }
        val payload = JSONObject().apply {
            put("keyword", keyword.trim())
            put("sort", sort.ifBlank { "heat" })
            put("filter", filter)
        }.toString()
        val (code, text) = HttpClientProvider.postJson(
            "$BGM_API_BASE/v0/search/subjects?limit=$limit&offset=$offset",
            payload,
            bgmHeaders()
        )
        if (code !in 200..299) throw IllegalStateException("Bangumi Search HTTP $code")
        val obj = JSONObject(text)
        val data = obj.optJSONArray("data") ?: JSONArray()
        val items = buildList {
            for (i in 0 until data.length()) {
                data.optJSONObject(i)?.let { mapBgmSubjectItem(it) }?.let { add(it) }
            }
        }
        val total = obj.optInt("total", items.size)
        val totalPages = maxOf(1, (total + limit - 1) / limit)
        return KazumiPageResult(items = items, currentPage = safePage, totalPages = totalPages)
    }

    suspend fun fetchHome(): List<KazumiHomeSection> = coroutineScope {
        val cachedHome = homeCache["home"]
        if (cachedHome != null && cachedHome.second > System.currentTimeMillis()) {
            return@coroutineScope cachedHome.first
        }
        val calDef = async { runCatching { JSONArray(bgmGetJson("/calendar")) }.getOrNull() }
        val hotDef = async { runCatching { postBgmSearch(sort = "heat", page = 1, limit = 14) }.getOrNull() }
        val topDef = async { runCatching { postBgmSearch(sort = "rank", page = 1, limit = 14) }.getOrNull() }
        val movieDef = async { runCatching { postBgmSearch(sort = "heat", categoryTag = "剧场版", page = 1, limit = 12) }.getOrNull() }

        val sections = mutableListOf<KazumiHomeSection>()
        val cal = calDef.await()
        if (cal != null && cal.length() > 0) {
            val tz = TimeZone.getTimeZone("GMT+8")
            val calDay = Calendar.getInstance(tz).get(Calendar.DAY_OF_WEEK)
            val todayId = if (calDay == Calendar.SUNDAY) 7 else calDay - 1
            var todayObj = cal.optJSONObject(0)
            for (i in 0 until cal.length()) {
                val g = cal.optJSONObject(i)
                if (g?.optJSONObject("weekday")?.optInt("id") == todayId) {
                    todayObj = g
                    break
                }
            }
            if (todayObj != null) {
                val cnDay = todayObj.optJSONObject("weekday")?.optString("cn", "今日").orEmpty().ifEmpty { "今日" }
                val arr = todayObj.optJSONArray("items") ?: JSONArray()
                val todayItems = buildList {
                    for (i in 0 until minOf(14, arr.length())) {
                        arr.optJSONObject(i)?.let { mapBgmSubjectItem(it) }?.let { add(it) }
                    }
                }
                if (todayItems.isNotEmpty()) {
                    sections.add(KazumiHomeSection("今日放送（$cnDay）", "calendar", todayItems))
                }
            }
            val seen = HashSet<String>()
            val weekItems = mutableListOf<KazumiVodItem>()
            for (d in 0 until cal.length()) {
                val arr = cal.optJSONObject(d)?.optJSONArray("items") ?: continue
                for (i in 0 until arr.length()) {
                    val mapped = arr.optJSONObject(i)?.let { mapBgmSubjectItem(it) } ?: continue
                    if (seen.add(mapped.id)) weekItems.add(mapped)
                }
            }
            if (weekItems.isNotEmpty()) {
                sections.add(KazumiHomeSection("本週新番時間表", "calendar", weekItems.take(18)))
            }
        }
        hotDef.await()?.items?.takeIf { it.isNotEmpty() }?.let {
            sections.add(KazumiHomeSection("熱門動畫", "tv", it))
        }
        topDef.await()?.items?.takeIf { it.isNotEmpty() }?.let {
            sections.add(KazumiHomeSection("高分經典排行", "home", it))
        }
        movieDef.await()?.items?.takeIf { it.isNotEmpty() }?.let {
            sections.add(KazumiHomeSection("動畫劇場版", "movie", it))
        }
        if (sections.isNotEmpty()) {
            homeCache["home"] = sections.toList() to (System.currentTimeMillis() + 300_000L)
        }
        sections
    }

    suspend fun fetchCategory(typeId: String, page: Int, filter: KazumiFilterState): KazumiPageResult {
        val tid = typeId.ifBlank { "home" }
        val filterGroups = buildFilterGroups()
        if (tid == "calendar" && !filter.hasActiveFilters) {
            val cal = JSONArray(bgmGetJson("/calendar"))
            val seen = HashSet<String>()
            val items = mutableListOf<KazumiVodItem>()
            for (d in 0 until cal.length()) {
                val arr = cal.optJSONObject(d)?.optJSONArray("items") ?: continue
                for (i in 0 until arr.length()) {
                    val mapped = arr.optJSONObject(i)?.let { mapBgmSubjectItem(it) } ?: continue
                    if (seen.add(mapped.id)) items.add(mapped)
                }
            }
            return KazumiPageResult(items = items, currentPage = 1, totalPages = 1, filterGroups = filterGroups)
        }
        val catTag = when (tid) {
            "tv" -> "TV"
            "movie" -> "剧场版"
            "ova" -> "OVA"
            else -> ""
        }
        val res = postBgmSearch(
            sort = filter.sortBy,
            categoryTag = catTag,
            tag = filter.tag,
            year = filter.year,
            page = page,
            limit = 24
        )
        return res.copy(filterGroups = filterGroups)
    }

    suspend fun search(query: String, page: Int): KazumiPageResult {
        val q = query.trim()
        if (q.isEmpty()) return KazumiPageResult(emptyList(), 1, 1)
        return postBgmSearch(keyword = q, sort = "match", page = page, limit = 24)
    }

    private suspend fun queryGirigiriRule(targets: List<String>): List<KazumiSourceGroup> =
        withTimeoutOrNull(4500L) {
            coroutineScope {
                val kws = targets.take(2)
                if (kws.isEmpty()) return@coroutineScope emptyList()
                val giri = GirigiriService()
                val pages = kws.map { kw ->
                    async { runCatching { giri.search(kw, 1) }.getOrNull() }
                }.awaitAll()
                var bestId = ""
                var bestScore = 0
                for (pageRes in pages) {
                    val items = pageRes?.items ?: continue
                    for (item in items) {
                        val s = scoreCandidateTitle(item.title, targets)
                        if (s > bestScore) {
                            bestScore = s
                            bestId = item.id
                        }
                    }
                }
                if (bestScore < 220 || bestId.isEmpty()) return@coroutineScope emptyList()
                val detail = runCatching { giri.fetchDetail(bestId) }.getOrNull()
                    ?: return@coroutineScope emptyList()
                detail.sourceGroups.mapNotNull { sg ->
                    val eps = sg.episodes
                        .filter { it.playPath.startsWith("http://") || it.playPath.startsWith("https://") }
                        .map { KazumiEpisodeLink(it.label, it.playPath) }
                    if (eps.isEmpty()) null else KazumiSourceGroup("[GiriGiri] ${sg.name}", eps)
                }
            }
        } ?: emptyList()

    private suspend fun queryXifanRule(targets: List<String>): List<KazumiSourceGroup> =
        withTimeoutOrNull(4500L) {
            coroutineScope {
                val kws = targets.take(2)
                if (kws.isEmpty()) return@coroutineScope emptyList()
                val responses = kws.map { kw ->
                    async {
                        val reqBody = JSONObject().apply {
                            put("search_term", kw)
                            put("page_number", 1)
                            put("items_per_page", 8)
                            put("sort_by", "view_count")
                            put("sort_order", "desc")
                        }.toString()
                        postXifanRpc("search_animes", reqBody, 5L)
                    }
                }.awaitAll()
                var bestId = 0L
                var bestScore = 0
                for ((code, body) in responses) {
                    if (code !in 200..299) continue
                    val arr = runCatching { JSONArray(body) }.getOrNull() ?: continue
                    for (i in 0 until arr.length()) {
                        val row = arr.optJSONObject(i) ?: continue
                        val title = row.optString("title", "").ifEmpty { row.optString("title_original", "") }
                        val id = row.optLong("id", 0L)
                        val s = scoreCandidateTitle(title, targets)
                        if (s > bestScore && id > 0L) {
                            bestScore = s
                            bestId = id
                        }
                    }
                }
                if (bestScore < 220 || bestId <= 0L) return@coroutineScope emptyList()
                val (dCode, dText) = postXifanRpc(
                    "get_anime_detail",
                    JSONObject().put("p_id", bestId).toString(),
                    5L
                )
                if (dCode !in 200..299) return@coroutineScope emptyList()
                val detailObj = runCatching { JSONObject(dText) }.getOrNull()
                    ?: return@coroutineScope emptyList()
                val sources = detailObj.optJSONArray("sources") ?: JSONArray()
                val groups = mutableListOf<KazumiSourceGroup>()
                for (sIdx in 0 until sources.length()) {
                    val src = sources.optJSONObject(sIdx) ?: continue
                    val srcId = src.optLong("id", 0L)
                    if (srcId <= 0L) continue
                    val srcName = src.optString("name", "").ifEmpty { src.optString("code", "稀飯") }.trim()
                    val rawEps = src.optJSONArray("episodes") ?: JSONArray()
                    val eps = mutableListOf<KazumiEpisodeLink>()
                    for (eIdx in 0 until rawEps.length()) {
                        val ep = rawEps.optJSONObject(eIdx) ?: continue
                        val epId = ep.optLong("id", 0L)
                        if (epId <= 0L) continue
                        val title = ep.optString("title", "").trim()
                        val epNum = ep.opt("episode_number")?.toString()?.trim().orEmpty()
                        val label = when {
                            title.isNotEmpty() -> title
                            epNum.isNotEmpty() -> "第${epNum}話"
                            else -> "第${eIdx + 1}話"
                        }
                        eps.add(KazumiEpisodeLink(label, "xifan:$epId:$srcId"))
                    }
                    if (eps.isNotEmpty()) {
                        groups.add(KazumiSourceGroup("[稀飯動漫] $srcName", eps))
                    }
                }
                groups
            }
        } ?: emptyList()

    private fun extractInfobox(subj: JSONObject, keys: List<String>): String {
        val arr = subj.optJSONArray("infobox") ?: return ""
        for (i in 0 until arr.length()) {
            val entry = arr.optJSONObject(i) ?: continue
            val k = entry.optString("key", "").trim()
            if (k !in keys) continue
            val v = entry.opt("value")
            if (v is String && v.trim().isNotEmpty()) return v.trim()
            if (v is JSONArray) {
                val list = buildList {
                    for (j in 0 until v.length()) {
                        v.optJSONObject(j)?.optString("v", "")?.trim()?.takeIf { it.isNotEmpty() }?.let { add(it) }
                    }
                }
                if (list.isNotEmpty()) return list.joinToString(" / ")
            }
        }
        return ""
    }

    suspend fun fetchDetail(idOrUrl: String): KazumiVodDetail = coroutineScope {
        val cleanId = extractSubjectId(idOrUrl)
        val cachedDetail = detailCache[cleanId]
        if (cachedDetail != null && cachedDetail.second > System.currentTimeMillis()) {
            return@coroutineScope cachedDetail.first
        }
        val subjDef = async { JSONObject(bgmGetJson("/v0/subjects/$cleanId")) }
        val relDef = async { runCatching { JSONArray(bgmGetJson("/v0/subjects/$cleanId/subjects")) }.getOrNull() }
        val subj = subjDef.await()
        val targets = titleVariants(subj)

        val giriDef = async { queryGirigiriRule(targets) }
        val xifanDef = async { queryXifanRule(targets) }
        val sourceGroups = giriDef.await() + xifanDef.await()

        val mapped = mapBgmSubjectItem(subj)
        val tagsArr = subj.optJSONArray("tags") ?: JSONArray()
        val tags = buildList {
            for (i in 0 until minOf(4, tagsArr.length())) {
                tagsArr.optJSONObject(i)?.optString("name", "")?.trim()?.takeIf { it.isNotEmpty() }?.let { add(it) }
            }
        }.joinToString(" / ")

        val relItems = mutableListOf<KazumiVodItem>()
        val seenRel = HashSet<String>().apply { add(cleanId) }
        val relArr = relDef.await() ?: JSONArray()
        for (i in 0 until relArr.length()) {
            val rel = relArr.optJSONObject(i) ?: continue
            if (rel.optInt("type", 0) != 2) continue
            val item = mapBgmSubjectItem(rel) ?: continue
            if (seenRel.add(item.id)) relItems.add(item)
        }

        val detailOut = KazumiVodDetail(
            id = mapped?.id ?: cleanId,
            title = mapped?.title ?: cleanId,
            posterUrl = mapped?.posterUrl.orEmpty(),
            score = mapped?.score.orEmpty(),
            categoryName = tags.ifEmpty { mapped?.categoryName.orEmpty() },
            year = mapped?.year.orEmpty(),
            updatedAt = subj.optString("date", ""),
            actors = extractInfobox(subj, listOf("别名", "配音", "主演")),
            director = extractInfobox(subj, listOf("导演", "监督", "动画制作")),
            overview = mapped?.overview.orEmpty(),
            sourceGroups = sourceGroups,
            relatedItems = relItems.take(12)
        )
        detailCache[cleanId] = detailOut to (System.currentTimeMillis() + 300_000L)
        detailOut
    }
}
