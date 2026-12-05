package com.dtvsteams.girigiri

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.HttpStatusException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * GiriGiri愛 (https://ani.girigirilove.com/) JSON API client and parser.
 */
class GirigiriService {
    companion object {
        const val WEB_BASE_URL = "https://ani.girigirilove.com"
        const val API_BASE_URL = "https://m3u8.girigirilove.com/api.php"
        const val IMG_BASE_URL = "https://jpg.girigirilove.com"

        val defaultHeaders: Map<String, String> = mapOf(
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA,
            "Accept" to "application/json, text/plain, */*",
            "Accept-Language" to "zh-CN,zh;q=0.9,en;q=0.8",
            "Referer" to "$WEB_BASE_URL/",
            "Origin" to WEB_BASE_URL
        )

        private val DEFAULT_CLASSES = listOf(
            "喜剧", "爱情", "恐怖", "动作", "科幻", "剧情", "战争", "奇幻",
            "冒险", "悬疑", "校园", "后宫", "热血", "运动", "职场", "百合",
            "乙女", "机甲", "日常", "魔法少女", "异世界", "爱抖露", "音乐", "萌"
        )
        private val DEFAULT_AREAS = listOf("十月", "一月", "七月", "四月")
        private val DEFAULT_YEARS = listOf(
            "2026", "2025", "2024", "2023", "2022", "2021", "2020", "2019",
            "2018", "2017", "2016", "2015", "2014", "2013", "2012", "2011",
            "2010", "2009", "2008", "2007", "2006", "2005", "2004", "2003",
            "2002", "2001", "2000至90年代"
        )
        private val DEFAULT_VERSIONS = listOf("TV番", "泡面番", "OVA")
        private val DEFAULT_STATES = listOf("小说改", "漫画改", "游戏改", "原创")
        private val DEFAULT_LANGS = listOf("日语", "国语")

        @Volatile
        private var cachedFilterGroups: List<GirigiriFilterGroup>? = null

        fun extractVodId(input: String): String {
            val clean = input.trim().removePrefix("giri_").trim()
            Regex("""/(?:detail|play|video)/(\d+)""").find(clean)?.let { return it.groupValues[1] }
            Regex("""^(\d+)-\d+-\d+$""").find(clean)?.let { return it.groupValues[1] }
            if (clean.isNotEmpty() && clean.all { it.isDigit() }) return clean
            return clean
        }

        fun detailUrl(idOrPath: String): String =
            "$WEB_BASE_URL/detail/${extractVodId(idOrPath)}"

        fun playUrl(playPathOrUrl: String): String = playPathOrUrl.trim()

        fun decodeHtmlEntities(input: String): String {
            if (input.isEmpty()) return ""
            var out = input
                .replace("&amp;", "&")
                .replace("&lt;", "<")
                .replace("&gt;", ">")
                .replace("&quot;", "\"")
                .replace("&#39;", "'")
                .replace("&apos;", "'")
                .replace("&nbsp;", " ")
            out = Regex("""&#(\d+);""").replace(out) { m ->
                val code = m.groupValues[1].toIntOrNull()
                if (code != null && code > 0 && code <= 0x10FFFF) {
                    String(Character.toChars(code))
                } else ""
            }
            out = Regex("""&#x([0-9a-fA-F]+);""").replace(out) { m ->
                val code = m.groupValues[1].toIntOrNull(16)
                if (code != null && code > 0 && code <= 0x10FFFF) {
                    String(Character.toChars(code))
                } else ""
            }
            return out
        }

        fun cleanText(raw: String?): String {
            if (raw.isNullOrEmpty()) return ""
            val stripped = raw.replace(Regex("""<[^>]+>"""), " ")
            return decodeHtmlEntities(stripped).replace(Regex("""\s+"""), " ").trim()
        }

        fun normalizeImageUrl(raw: String?): String {
            val s = decodeHtmlEntities(raw.orEmpty().trim())
            if (s.isEmpty() || s.startsWith("data:") || s.startsWith("javascript:")) return ""
            val netPrefix = Regex("""^https?://jpg\.girigirilove\.net/""", RegexOption.IGNORE_CASE)
            if (netPrefix.containsMatchIn(s)) {
                return s.replaceFirst(Regex("""^https?://jpg\.girigirilove\.net""", RegexOption.IGNORE_CASE), IMG_BASE_URL)
            }
            if (s.startsWith("https://") || s.startsWith("http://")) return s
            if (s.startsWith("//")) return "https:$s"
            if (s.startsWith("/")) return "$IMG_BASE_URL$s"
            return "$IMG_BASE_URL/${s.removePrefix("./")}"
        }

        private fun formatScore(raw: String?): String {
            val s = raw.orEmpty().trim()
            return if (s.isEmpty() || s == "0" || s == "0.0") "" else s
        }

        private fun formatVodTime(rawTime: Any?): String {
            val ts = rawTime?.toString()?.trim()?.toLongOrNull()
            if (ts != null && ts > 1_000_000_000L) {
                val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }
                return fmt.format(Date(ts * 1000L))
            }
            return rawTime?.toString()?.trim().orEmpty()
        }

        fun mapVodRow(row: JSONObject, fallbackCategory: String = ""): GirigiriVodItem? {
            val id = row.opt("vod_id")?.toString()?.trim().orEmpty()
            if (id.isEmpty()) return null
            val title = cleanText(row.optString("vod_name", ""))
            if (title.isEmpty()) return null

            val typeId = row.opt("type_id")?.toString()?.trim().orEmpty()
            val typeName = cleanText(row.optString("type_name", ""))
            val mappedCat = GirigiriCategories.nameForId(typeId)
            val categoryName = when {
                typeName.isNotEmpty() -> typeName
                mappedCat.isNotEmpty() -> mappedCat
                else -> fallbackCategory
            }
            val pic = row.optString("vod_pic", "").ifEmpty { row.optString("vod_pic_thumb", "") }
            val remarks = cleanText(row.optString("vod_remarks", ""))

            return GirigiriVodItem(
                id = id,
                title = title,
                detailUrl = detailUrl(id),
                posterUrl = normalizeImageUrl(pic),
                score = formatScore(row.opt("vod_score")?.toString()),
                status = remarks,
                actors = cleanText(row.optString("vod_actor", "")),
                director = cleanText(row.optString("vod_director", "")),
                categoryName = categoryName,
                region = cleanText(row.optString("vod_area", "")),
                year = cleanText(row.optString("vod_year", "")),
                overview = cleanText(row.optString("vod_blurb", ""))
            )
        }

        fun parseListJson(
            jsonText: String,
            page: Int = 1,
            limit: Int = 24,
            fallbackCategory: String = "",
            filterGroups: List<GirigiriFilterGroup> = emptyList()
        ): GirigiriPageResult {
            val root = JSONObject(jsonText)
            val info = root.optJSONObject("info") ?: JSONObject()
            val rows = info.optJSONArray("rows") ?: JSONArray()
            val items = mutableListOf<GirigiriVodItem>()
            val seen = HashSet<String>()

            for (i in 0 until rows.length()) {
                val obj = rows.optJSONObject(i) ?: continue
                val mapped = mapVodRow(obj, fallbackCategory) ?: continue
                if (seen.add(mapped.id)) items.add(mapped)
            }

            val total = info.optLong("total", 0L).coerceAtLeast(0L)
            val safePage = page.coerceAtLeast(1)
            val safeLimit = limit.coerceAtLeast(1).toLong()
            val totalPages = if (total > 0L) {
                ((total + safeLimit - 1L) / safeLimit).toInt().coerceAtLeast(1)
            } else if (items.size >= safeLimit.toInt()) {
                safePage + 1
            } else {
                safePage
            }

            return GirigiriPageResult(
                items = items,
                currentPage = safePage,
                totalPages = totalPages,
                filterGroups = filterGroups
            )
        }

        fun parsePlaySources(
            vodId: String,
            vodPlayFrom: String,
            vodPlayUrl: String
        ): List<GirigiriSourceGroup> {
            val fromParts = vodPlayFrom.split("$$$")
            val urlParts = vodPlayUrl.split("$$$")
            val maxLen = maxOf(fromParts.size, urlParts.size)
            val groups = mutableListOf<GirigiriSourceGroup>()

            for (gIdx in 0 until maxLen) {
                val rawName = fromParts.getOrNull(gIdx)?.trim().orEmpty()
                val rawUrls = urlParts.getOrNull(gIdx)?.trim().orEmpty()
                if (rawUrls.isEmpty()) continue

                val episodes = mutableListOf<GirigiriEpisodeLink>()
                val tokens = rawUrls.split("#")
                for (epIdx in tokens.indices) {
                    val token = tokens[epIdx].trim()
                    if (token.isEmpty()) continue
                    val dIdx = token.indexOf('$')
                    val label: String
                    val streamUrl: String
                    if (dIdx >= 0) {
                        label = cleanText(token.substring(0, dIdx)).ifEmpty { "第${episodes.size + 1}集" }
                        streamUrl = token.substring(dIdx + 1).trim()
                    } else {
                        label = "第${episodes.size + 1}集"
                        streamUrl = token
                    }
                    if (streamUrl.isEmpty()) continue
                    val playPath = if (streamUrl.startsWith("http://") || streamUrl.startsWith("https://")) {
                        streamUrl
                    } else {
                        "$vodId-$gIdx-$epIdx"
                    }
                    episodes.add(GirigiriEpisodeLink(label = label, playPath = playPath))
                }

                if (episodes.isNotEmpty()) {
                    groups.add(
                        GirigiriSourceGroup(
                            name = rawName.ifEmpty { "線路 ${groups.size + 1}" },
                            episodes = episodes
                        )
                    )
                }
            }
            return groups
        }

        fun parseDetailJson(jsonText: String, fallbackId: String = ""): GirigiriVodDetail {
            val root = JSONObject(jsonText)
            val info = root.optJSONObject("info") ?: JSONObject()
            val id = info.opt("vod_id")?.toString()?.trim().orEmpty().ifEmpty { extractVodId(fallbackId) }
            val typeId = info.opt("type_id")?.toString()?.trim().orEmpty()
            val typeName = cleanText(info.optString("type_name", ""))
            val categoryName = typeName.ifEmpty { GirigiriCategories.nameForId(typeId) }
            val pic = info.optString("vod_pic", "").ifEmpty { info.optString("vod_pic_thumb", "") }
            val overviewHtml = cleanText(info.optString("vod_content", ""))
            val overviewBlurb = cleanText(info.optString("vod_blurb", ""))
            val remarks = cleanText(info.optString("vod_remarks", ""))
            val updatedAt = remarks.ifEmpty { formatVodTime(info.opt("vod_time")) }

            return GirigiriVodDetail(
                id = id,
                title = cleanText(info.optString("vod_name", "")),
                posterUrl = normalizeImageUrl(pic),
                score = formatScore(info.opt("vod_score")?.toString()),
                categoryName = categoryName,
                region = cleanText(info.optString("vod_area", "")),
                year = cleanText(info.optString("vod_year", "")),
                updatedAt = updatedAt,
                actors = cleanText(info.optString("vod_actor", "")),
                director = cleanText(info.optString("vod_director", "")),
                overview = overviewHtml.ifEmpty { overviewBlurb },
                sourceGroups = parsePlaySources(
                    id,
                    info.optString("vod_play_from", ""),
                    info.optString("vod_play_url", "")
                )
            )
        }

        fun buildFilterGroups(
            classes: List<String> = DEFAULT_CLASSES,
            areas: List<String> = DEFAULT_AREAS,
            years: List<String> = DEFAULT_YEARS,
            versions: List<String> = DEFAULT_VERSIONS,
            states: List<String> = DEFAULT_STATES,
            langs: List<String> = DEFAULT_LANGS
        ): List<GirigiriFilterGroup> {
            fun toOpts(vals: List<String>) = listOf(GirigiriFilterOption("全部", "")) +
                vals.map { GirigiriFilterOption(it, it) }
            return listOf(
                GirigiriFilterGroup("類型", "class", toOpts(classes)),
                GirigiriFilterGroup("季度", "area", toOpts(areas)),
                GirigiriFilterGroup("年份", "year", toOpts(years)),
                GirigiriFilterGroup("版本", "version", toOpts(versions)),
                GirigiriFilterGroup("改編", "state", toOpts(states)),
                GirigiriFilterGroup("語言", "lang", toOpts(langs))
            )
        }
    }

    private suspend fun fetchJsonText(path: String): String {
        val url = "$API_BASE_URL${if (path.startsWith("/")) path else "/$path"}"
        val (statusCode, body) = HttpClientProvider.getString(url, defaultHeaders)
        if (statusCode < 200 || statusCode >= 300) {
            throw HttpStatusException(statusCode, "GiriGiri HTTP $statusCode")
        }
        val root = JSONObject(body)
        val code = root.optInt("code", 0)
        if (code != 1 && code != 200) {
            throw HttpStatusException(502, root.optString("msg", "GiriGiri API error"))
        }
        return body
    }

    private suspend fun fetchFilterGroups(): List<GirigiriFilterGroup> {
        cachedFilterGroups?.let { return it }
        return try {
            coroutineScope {
                val cDef = async { runCatching { fetchJsonText("/Vod/get_class?type_id_1=0") }.getOrNull() }
                val aDef = async { runCatching { fetchJsonText("/Vod/get_area?type_id_1=0") }.getOrNull() }
                val yDef = async { runCatching { fetchJsonText("/Vod/get_year?type_id_1=0") }.getOrNull() }
                val tDef = async { runCatching { fetchJsonText("/Vod/getAllTagOption") }.getOrNull() }

                fun extractArr(jsonStr: String?, key: String, reverse: Boolean = false): List<String> {
                    if (jsonStr == null) return emptyList()
                    val arr = JSONObject(jsonStr).optJSONObject("info")?.optJSONArray(key) ?: return emptyList()
                    val list = (0 until arr.length()).mapNotNull { i ->
                        arr.optString(i, "").trim().takeIf { it.isNotEmpty() }
                    }
                    return if (reverse) list.reversed() else list
                }

                val c = extractArr(cDef.await(), "rows")
                val a = extractArr(aDef.await(), "rows")
                val y = extractArr(yDef.await(), "rows", reverse = true)
                val tJson = tDef.await()
                val v = extractArr(tJson, "vod_version")
                val s = extractArr(tJson, "vod_state")
                val l = extractArr(tJson, "vod_lang")

                buildFilterGroups(
                    classes = c.ifEmpty { DEFAULT_CLASSES },
                    areas = a.ifEmpty { DEFAULT_AREAS },
                    years = y.ifEmpty { DEFAULT_YEARS },
                    versions = v.ifEmpty { DEFAULT_VERSIONS },
                    states = s.ifEmpty { DEFAULT_STATES },
                    langs = l.ifEmpty { DEFAULT_LANGS }
                ).also { cachedFilterGroups = it }
            }
        } catch (_: Exception) {
            buildFilterGroups()
        }
    }

    suspend fun fetchHome(): List<GirigiriHomeSection> = coroutineScope {
        val rJp = async { runCatching { fetchJsonText("/Vod/get_list?type_id=2&offset=0&limit=12") }.getOrNull() }
        val rHot = async { runCatching { fetchJsonText("/Vod/get_list?type_id=2&offset=0&limit=12&orderby=hits") }.getOrNull() }
        val rMov = async { runCatching { fetchJsonText("/Vod/get_list?type_id=21&offset=0&limit=12") }.getOrNull() }
        val rUs = async { runCatching { fetchJsonText("/Vod/get_list?type_id=3&offset=0&limit=12") }.getOrNull() }
        val rLive = async { runCatching { fetchJsonText("/Vod/get_list?type_id=20&offset=0&limit=12") }.getOrNull() }

        val specs = listOf(
            Triple("日番更新", "2", rJp.await()),
            Triple("熱門日番", "2", rHot.await()),
            Triple("劇場版", "21", rMov.await()),
            Triple("美番精選", "3", rUs.await()),
            Triple("真人番劇", "20", rLive.await())
        )
        val sections = specs.mapNotNull { (title, typeId, json) ->
            if (json == null) return@mapNotNull null
            val items = parseListJson(json, 1, 12, GirigiriCategories.nameForId(typeId)).items
            if (items.isNotEmpty()) GirigiriHomeSection(title, typeId, items) else null
        }.toMutableList()
        if (sections.isEmpty()) {
            val fallbackJson = fetchJsonText("/Vod/get_list?offset=0&limit=24")
            val items = parseListJson(fallbackJson, 1, 24, "日番").items
            if (items.isNotEmpty()) {
                sections.add(GirigiriHomeSection("精選動畫", "2", items))
            }
        }
        sections
    }

    suspend fun fetchCategory(
        typeId: String,
        page: Int = 1,
        filter: GirigiriFilterState = GirigiriFilterState()
    ): GirigiriPageResult = coroutineScope {
        val effType = if (typeId.trim().isEmpty() || typeId.trim() == "home") "2" else typeId.trim()
        val safePage = page.coerceAtLeast(1)
        val limit = 24
        val offset = (safePage - 1) * limit
        val params = buildList {
            add("type_id=${URLEncoder.encode(effType, "UTF-8")}")
            add("offset=$offset")
            add("limit=$limit")
            if (filter.sortBy.isNotEmpty()) add("orderby=${URLEncoder.encode(filter.sortBy, "UTF-8")}")
            if (filter.vodClass.isNotEmpty()) add("vod_class=${URLEncoder.encode(filter.vodClass, "UTF-8")}")
            if (filter.area.isNotEmpty()) add("vod_area=${URLEncoder.encode(filter.area, "UTF-8")}")
            if (filter.year.isNotEmpty()) add("vod_year=${URLEncoder.encode(filter.year, "UTF-8")}")
            if (filter.version.isNotEmpty()) add("vod_version=${URLEncoder.encode(filter.version, "UTF-8")}")
            if (filter.state.isNotEmpty()) add("vod_state=${URLEncoder.encode(filter.state, "UTF-8")}")
            if (filter.lang.isNotEmpty()) add("vod_lang=${URLEncoder.encode(filter.lang, "UTF-8")}")
        }.joinToString("&")

        val listDef = async { fetchJsonText("/Vod/get_list?$params") }
        val filterDef = async { fetchFilterGroups() }

        parseListJson(
            listDef.await(),
            page = safePage,
            limit = limit,
            fallbackCategory = GirigiriCategories.nameForId(effType),
            filterGroups = filterDef.await()
        )
    }

    suspend fun search(query: String, page: Int = 1): GirigiriPageResult {
        val q = query.trim()
        val safePage = page.coerceAtLeast(1)
        if (q.isEmpty()) return GirigiriPageResult(emptyList(), safePage, 1)
        val limit = 24
        val offset = (safePage - 1) * limit
        val json = fetchJsonText(
            "/Vod/get_list?vod_name=${URLEncoder.encode(q, "UTF-8")}&offset=$offset&limit=$limit"
        )
        return parseListJson(json, page = safePage, limit = limit)
    }

    suspend fun fetchDetail(idOrUrl: String): GirigiriVodDetail {
        val vodId = extractVodId(idOrUrl)
        if (vodId.isEmpty()) throw IllegalArgumentException("缺少影片 ID")
        val json = fetchJsonText("/Vod/get_detail?vod_id=${URLEncoder.encode(vodId, "UTF-8")}")
        val detail = parseDetailJson(json, fallbackId = vodId)
        val info = runCatching { JSONObject(json).optJSONObject("info") }.getOrNull()
        val rawTypeId = info?.optString("type_id")?.trim().orEmpty()
        val recTypeId = if (rawTypeId.isNotEmpty() && rawTypeId != "0") rawTypeId else "2"
        val related = runCatching {
            val relJson = fetchJsonText(
                "/Vod/get_list?type_id=${URLEncoder.encode(recTypeId, "UTF-8")}&offset=0&limit=13&orderby=hits"
            )
            parseListJson(relJson, page = 1, limit = 13, fallbackCategory = detail.categoryName)
                .items
                .filter { it.id != vodId }
                .take(12)
        }.getOrDefault(emptyList())
        return if (related.isNotEmpty()) {
            detail.copy(relatedTitle = "相關推薦", relatedItems = related)
        } else {
            detail
        }
    }
}
