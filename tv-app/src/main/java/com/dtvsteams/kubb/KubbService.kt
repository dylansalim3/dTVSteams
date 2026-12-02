package com.dtvsteams.kubb

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.HttpStatusException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLDecoder
import java.net.URLEncoder
import java.security.MessageDigest
import kotlin.math.ceil

class KubbService(
    private var publicKey: String? = null,
    private var privateKey: String? = null
) {
    companion object {
        const val WEB_BASE_URL = "https://www.kubb.tv"
        const val API_M10_BASE_URL = "https://m10.kubb.tv"
        const val RANK_BASE_URL = "https://rankv21.kubb.tv"

        val defaultHeaders: Map<String, String> = mapOf(
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA,
            "Accept" to "application/json, text/plain, */*",
            "Accept-Language" to "zh-CN,zh;q=0.9,en;q=0.8",
            "Referer" to "$WEB_BASE_URL/",
            "Origin" to WEB_BASE_URL
        )

        fun playUrl(episodeKey: String): String =
            "$WEB_BASE_URL/play/${extractVodKey(episodeKey)}"

        fun extractVodKey(input: String): String {
            val trimmed = input.trim()
            if (trimmed.startsWith("kubb_")) return trimmed.substring(5)
            Regex("""/play/([a-zA-Z0-9_-]+)""").find(trimmed)?.let { return it.groupValues[1] }
            return trimmed
        }

        fun md5Hex(input: String): String {
            val digest = MessageDigest.getInstance("MD5").digest(input.toByteArray(Charsets.UTF_8))
            return digest.joinToString("") { "%02x".format(it) }
        }

        private fun decodeQueryForSignature(rawQuery: String): String {
            if (rawQuery.isEmpty()) return ""
            return rawQuery.split("&").joinToString("&") { part ->
                val eqIdx = part.indexOf('=')
                if (eqIdx < 0) part
                else {
                    val k = part.substring(0, eqIdx)
                    val rawVal = part.substring(eqIdx + 1)
                    val dec = runCatching {
                        URLDecoder.decode(rawVal.replace("+", "%20"), "UTF-8")
                    }.getOrDefault(rawVal.replace("+", " "))
                    "$k=$dec"
                }
            }
        }

        fun parseHomeJson(rawJson: String): List<KubbHomeSection> {
            val decoded = JSONObject(rawJson)
            val infoList = decoded.optJSONObject("data")?.optJSONArray("info") ?: return emptyList()
            if (infoList.length() == 0) return emptyList()
            val info = infoList.optJSONObject(0) ?: return emptyList()

            val sectionSpecs = listOf(
                Triple("tvList", "熱門電視劇", "drama"),
                Triple("filmList", "熱門電影", "movie"),
                Triple("varietyList", "熱門綜藝", "variety"),
                Triple("animeList", "熱門動漫", "anime"),
                Triple("shortDramaList", "熱門短劇", "short"),
                Triple("shortList", "熱門短劇", "short"),
                Triple("documentaryList", "紀錄片精選", "documentary")
            )
            val sections = mutableListOf<KubbHomeSection>()
            val seenCategories = hashSetOf<String>()
            for ((field, title, catId) in sectionSpecs) {
                val arr = info.optJSONArray(field) ?: continue
                if (arr.length() == 0) continue
                if (!seenCategories.add("$title|$catId")) continue
                val items = parseItemArray(arr)
                if (items.isNotEmpty()) {
                    sections.add(KubbHomeSection(title, catId, items))
                }
            }
            return sections
        }

        fun parseCategoryJson(rawJson: String, currentPage: Int = 1): KubbPageResult {
            val decoded = JSONObject(rawJson)
            val infoList = decoded.optJSONObject("data")?.optJSONArray("info")
            val info = infoList?.optJSONObject(0)
                ?: return KubbPageResult(emptyList(), currentPage, currentPage, 0)
            val totalCount = info.optInt("recordcount", 0)
            val items = parseItemArray(info.optJSONArray("result"))
            val totalPages = if (totalCount > 0) ceil(totalCount / 36.0).toInt() else currentPage
            return KubbPageResult(
                items = items,
                currentPage = currentPage,
                totalPages = maxOf(totalPages, currentPage),
                totalCount = totalCount
            )
        }

        fun parseFilterConditionsJson(rawJson: String): List<KubbFilterGroup> {
            val decoded = JSONObject(rawJson)
            val info = decoded.optJSONObject("data")?.optJSONArray("info")?.optJSONObject(0) ?: return emptyList()
            val conds = info.optJSONObject("conditions") ?: return emptyList()

            fun parseOpts(key: String): List<KubbFilterOption> {
                val raw = conds.optJSONArray(key) ?: return emptyList()
                val opts = mutableListOf(KubbFilterOption("全部", ""))
                for (i in 0 until raw.length()) {
                    val entry = raw.optJSONObject(i) ?: continue
                    val title = entry.optString("title", "").trim()
                    val link = entry.optString("link", "").trim()
                    if (title.isEmpty() || link.isEmpty() || title == "全部") continue
                    opts.add(KubbFilterOption(title, link))
                }
                return opts
            }

            val groups = mutableListOf<KubbFilterGroup>()
            parseOpts("region").takeIf { it.size > 1 }?.let { groups.add(KubbFilterGroup("地區", "region", it)) }
            parseOpts("language").takeIf { it.size > 1 }?.let { groups.add(KubbFilterGroup("語言", "language", it)) }
            parseOpts("year").takeIf { it.size > 1 }?.let { groups.add(KubbFilterGroup("年份", "year", it)) }
            return groups
        }

        private fun parseItemArray(arr: JSONArray?): List<KubbVodItem> {
            if (arr == null) return emptyList()
            val out = mutableListOf<KubbVodItem>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val item = parseVodItemMap(obj)
                if (item.key.isNotEmpty() && item.title.isNotEmpty()) out.add(item)
            }
            return out
        }

        fun parseVodItemMap(m: JSONObject): KubbVodItem {
            val rawKey = m.optString("key", "").trim()
            val key = rawKey.ifEmpty { m.optString("contxt", "").trim() }
            val rawImage = m.optString("image", "").trim()
            val image = rawImage.ifEmpty { m.optString("imgPath", "").trim() }
            val rawScore = m.optString("score", "").trim()
            val score = if (rawScore.isEmpty() || rawScore == "暂无评分") m.optString("rating", "") else rawScore
            val rawOverview = m.optString("contxt", "").trim()
            val overview = if (rawOverview == key) "" else rawOverview

            return KubbVodItem(
                key = key,
                title = m.optString("title", "").trim(),
                posterUrl = image,
                score = score,
                status = m.optString("lastName", "").trim(),
                actors = m.optString("starring", "").trim(),
                director = m.optString("directed", "").trim(),
                categoryName = m.optString("cid", "").trim().ifEmpty { m.optString("atypeName", "").trim() },
                region = m.optString("regional", "").trim(),
                year = m.optString("year", ""),
                lang = m.optString("lang", "").trim(),
                cid = m.optString("videoClassID", "").ifEmpty { m.optString("cidMapper", "") },
                overview = overview
            )
        }

        private fun isAdMediaEntry(entry: JSONObject): Boolean {
            if (entry.optString("link", "").trim().isNotEmpty()) return true
            val result = entry.optString("result", "").trim()
            if (result.contains("/vod/anon-")) return true
            val isHls = entry.optBoolean("isHls", false) || result.contains(".m3u8")
            val duration = entry.optInt("duration", 0)
            val bitrate = entry.optInt("bitrate", 0)
            return !isHls && duration > 0 && bitrate == 0
        }

        fun selectStreamUrlFromPlayInfo(info: JSONObject): String? {
            var nonHlsFallback: String? = null

            fun pickClean(entries: List<JSONObject>): String? {
                for (entry in entries) {
                    if (isAdMediaEntry(entry)) continue
                    val candidate = entry.optString("result", "").trim()
                    if (candidate.isEmpty()) continue
                    if (entry.optBoolean("isHls", false) || candidate.contains(".m3u8")) {
                        return candidate
                    }
                    if (nonHlsFallback == null) nonHlsFallback = candidate
                }
                return null
            }

            info.optJSONArray("clarity")?.let { arr ->
                val list = (0 until arr.length()).mapNotNull { arr.optJSONObject(it)?.optJSONObject("path") }
                pickClean(list)?.let { return it }
            }
            info.optJSONArray("flvPathList")?.let { arr ->
                val list = (0 until arr.length()).mapNotNull { arr.optJSONObject(it) }
                pickClean(list)?.let { return it }
            }
            return nonHlsFallback
        }
    }

    private suspend fun ensureSigningKeys(forceRefresh: Boolean = false) {
        if (!forceRefresh && !publicKey.isNullOrEmpty() && !privateKey.isNullOrEmpty()) return
        val (code, body) = HttpClientProvider.getString(
            "$WEB_BASE_URL/",
            mapOf(
                "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA,
                "Accept" to "text/html,application/xhtml+xml"
            )
        )
        if (code != 200) throw HttpStatusException(code, "Kubb config HTTP $code")
        val match = Regex(""""pConfig"\s*:\s*(\{[^}]+\})""").find(body)
            ?: throw IllegalStateException("Missing Kubb pConfig signing keys")
        val decoded = JSONObject(match.groupValues[1])
        val pub = decoded.optString("publicKey", "")
        val rawPriv = decoded.opt("privateKey")
        val priv = when (rawPriv) {
            is JSONArray -> if (rawPriv.length() > 0) rawPriv.optString(0, "") else ""
            else -> rawPriv?.toString().orEmpty()
        }
        if (pub.isEmpty() || priv.isEmpty()) throw IllegalStateException("Empty Kubb signing keys")
        publicKey = pub
        privateKey = priv
    }

    fun signUrl(url: String): String {
        val pub = publicKey.orEmpty()
        val priv = privateKey.orEmpty()
        if (pub.isEmpty() || priv.isEmpty()) return url
        val qIdx = url.indexOf('?')
        val rawQuery = if (qIdx >= 0) url.substring(qIdx + 1) else ""
        if (rawQuery.contains("pub=") && rawQuery.contains("vv=")) return url
        val decodedQuery = decodeQueryForSignature(rawQuery)
        val vv = md5Hex("$pub&${decodedQuery.lowercase()}&$priv")
        val sep = if (rawQuery.isNotEmpty()) "&" else "?"
        return "$url${sep}vv=$vv&pub=${URLEncoder.encode(pub, "UTF-8")}"
    }

    private fun signFormBody(params: Map<String, String>): String {
        val pub = publicKey.orEmpty()
        val priv = privateKey.orEmpty()
        val decodedParts = params.entries.joinToString("&") { "${it.key}=${it.value}" }
        val encodedParts = params.entries.joinToString("&") {
            "${URLEncoder.encode(it.key, "UTF-8")}=${URLEncoder.encode(it.value, "UTF-8")}"
        }
        val vv = md5Hex("$pub&${decodedParts.lowercase()}&$priv")
        return "$encodedParts&vv=$vv&pub=${URLEncoder.encode(pub, "UTF-8")}"
    }

    private suspend fun getSignedJson(url: String): JSONObject {
        ensureSigningKeys()
        for (attempt in 0..1) {
            val signed = signUrl(url)
            val (code, bodyText) = HttpClientProvider.getString(signed, defaultHeaders)
            if (code != 200) throw HttpStatusException(code, "Kubb HTTP $code")
            val body = JSONObject(bodyText)
            val errCode = body.optJSONObject("data")?.optInt("code", 0) ?: 0
            if (errCode == 1 && attempt == 0) {
                ensureSigningKeys(forceRefresh = true)
                continue
            }
            return body
        }
        throw IllegalStateException("Kubb signed GET failed")
    }

    private suspend fun postSignedForm(url: String, params: Map<String, String>): JSONObject {
        ensureSigningKeys()
        for (attempt in 0..1) {
            val formBody = signFormBody(params)
            val (code, bodyText) = HttpClientProvider.postForm(url, formBody, defaultHeaders)
            if (code != 200) throw HttpStatusException(code, "Kubb POST HTTP $code")
            val body = JSONObject(bodyText)
            val data = body.optJSONObject("data")
            val errCode = data?.optInt("code", 0) ?: 0
            if (errCode == 1 && attempt == 0 && (data?.optString("msg", "")?.contains("签名") == true)) {
                ensureSigningKeys(forceRefresh = true)
                continue
            }
            return body
        }
        throw IllegalStateException("Kubb signed POST failed")
    }

    suspend fun fetchHome(): List<KubbHomeSection> {
        val url = "$API_M10_BASE_URL/v3/home/getAllVideo?cinema=1&set=1&size=13&isTopic=1&v=1&cacheable=1"
        val (code, body) = HttpClientProvider.getString(url, defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Kubb home HTTP $code")
        return parseHomeJson(body)
    }

    suspend fun fetchCategory(
        category: KubbCategory,
        page: Int = 1,
        filter: KubbFilterState = KubbFilterState()
    ): KubbPageResult {
        val effectiveRegion = filter.region.ifEmpty { category.region }
        val params = buildList {
            add("cinema=1")
            add("page=${page.coerceAtLeast(1)}")
            add("size=36")
            add("orderby=${filter.sortBy}")
            add("desc=1")
            add("cid=${URLEncoder.encode(category.cid, "UTF-8")}")
            if (effectiveRegion.isNotEmpty()) add("region=${URLEncoder.encode(effectiveRegion, "UTF-8")}")
            if (filter.language.isNotEmpty()) add("language=${URLEncoder.encode(filter.language, "UTF-8")}")
            if (filter.year.isNotEmpty()) add("year=${URLEncoder.encode(filter.year, "UTF-8")}")
            add("isserial=-1")
            add("isIndex=-1")
            add("isfree=-1")
            add("isVertical=-1")
            add("v=1")
        }
        val url = "$API_M10_BASE_URL/api/list/Search?${params.joinToString("&")}"
        val (code, body) = HttpClientProvider.getString(url, defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Kubb category HTTP $code")
        return parseCategoryJson(body, page)
    }

    suspend fun fetchFilterConditions(): List<KubbFilterGroup> {
        val url = "$API_M10_BASE_URL/v3/list/GetSearchCondition?version=1&v=1&cacheable=1"
        val (code, body) = HttpClientProvider.getString(url, defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Kubb conditions HTTP $code")
        return parseFilterConditionsJson(body)
    }

    suspend fun search(query: String, page: Int = 1): KubbPageResult {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return KubbPageResult(emptyList(), page, 1, 0)
        val safePage = page.coerceAtLeast(1)
        val url = "$RANK_BASE_URL/v3/list/briefsearch?cinema=1&orderby=4&page=$safePage&size=36&desc=1&v=1"
        val jsonObj = postSignedForm(url, mapOf("tags" to trimmed))
        val info = jsonObj.optJSONObject("data")?.optJSONArray("info")?.optJSONObject(0)
            ?: return KubbPageResult(emptyList(), safePage, safePage, 0)
        val totalCount = info.optInt("recordcount", 0)
        val items = parseItemArray(info.optJSONArray("result"))
        val totalPages = if (totalCount > 0) ceil(totalCount / 36.0).toInt() else safePage
        return KubbPageResult(items, safePage, maxOf(totalPages, safePage), totalCount)
    }

    suspend fun fetchDetail(videoKey: String): KubbVodDetail = coroutineScope {
        val cleanKey = extractVodKey(videoKey)
        val detailUrl =
            "$API_M10_BASE_URL/v3/video/detail?cinema=1&device=1&player=CkPlayer&tech=HLS&country=HU&lang=cns&v=1&id=$cleanKey"
        val detailJson = getSignedJson(detailUrl)
        val info = detailJson.optJSONObject("data")?.optJSONArray("info")?.optJSONObject(0)
            ?: throw IllegalStateException("Kubb detail not found ($cleanKey)")

        val cid = info.optString("cid", "0,1,4").ifEmpty { "0,1,4" }
        val title = info.optString("title", "未知影片").trim().ifEmpty { "未知影片" }
        val primaryLang = info.optString("lang", "").trim().ifEmpty {
            info.optString("language", "").trim().ifEmpty { "預設線路" }
        }

        val langTargets = mutableListOf((primaryLang.ifEmpty { "預設" }) to cleanKey)
        info.optJSONArray("languageList")?.let { arr ->
            for (i in 0 until arr.length()) {
                val entry = arr.optJSONObject(i) ?: continue
                val altTitle = entry.optString("title", "").trim()
                val altKey = entry.optString("link", "").trim()
                if (altKey.isNotEmpty() && altKey != cleanKey) {
                    langTargets.add((altTitle.ifEmpty { "其他語言" }) to altKey)
                }
            }
        }

        val groupFutures = langTargets.map { (lbl, key) ->
            async {
                runCatching {
                    val plUrl =
                        "$API_M10_BASE_URL/v3/video/languagesplaylist?cinema=1&vid=$key&lsk=1&taxis=0&cid=${URLEncoder.encode(cid, "UTF-8")}&v=1"
                    val plJson = getSignedJson(plUrl)
                    val plObj = plJson.optJSONObject("data")?.optJSONArray("info")?.optJSONObject(0)
                    val eps = mutableListOf<KubbEpisodeLink>()
                    plObj?.optJSONArray("playList")?.let { rawList ->
                        for (i in 0 until rawList.length()) {
                            val ep = rawList.optJSONObject(i) ?: continue
                            val epKey = ep.optString("key", "").trim()
                            val epName = ep.optString("name", "").trim()
                            if (epKey.isNotEmpty() && epName.isNotEmpty()) {
                                eps.add(KubbEpisodeLink(epKey, epName, ep.optString("updateDate", "")))
                            }
                        }
                    }
                    if (eps.isEmpty()) eps.add(KubbEpisodeLink(key, "正片"))
                    KubbLanguageGroup(lbl, key, eps)
                }.getOrNull()
            }
        }

        val relatedDeferred = async {
            runCatching {
                val vidId = info.optInt("id", 0)
                val relUrl =
                    "$RANK_BASE_URL/api/home/getRelativeVideo?cinema=1&cid=${URLEncoder.encode(cid, "UTF-8")}&title=${URLEncoder.encode(title, "UTF-8")}&size=10&set=1&id=$vidId&v=1"
                val relJson = getSignedJson(relUrl)
                parseItemArray(relJson.optJSONObject("data")?.optJSONArray("info"))
                    .filter { it.key.isNotEmpty() && it.key != cleanKey }
            }.getOrDefault(emptyList())
        }

        val groups = groupFutures.awaitAll().filterNotNull().toMutableList()
        if (groups.isEmpty()) {
            groups.add(KubbLanguageGroup(primaryLang, cleanKey, listOf(KubbEpisodeLink(cleanKey, "正片"))))
        }
        val relatedItems = relatedDeferred.await()

        fun joinArr(arr: JSONArray?): String {
            if (arr == null) return ""
            return (0 until arr.length()).mapNotNull { arr.optString(it).takeIf { s -> s.isNotEmpty() } }.joinToString(", ")
        }

        KubbVodDetail(
            id = info.optInt("id", 0),
            key = cleanKey,
            title = title,
            posterUrl = info.optString("imgPath", ""),
            score = info.optString("score", ""),
            categoryName = info.optString("channel", ""),
            region = info.optString("regional", ""),
            year = info.optString("post_Year", ""),
            updatedAt = info.optString("add_date", ""),
            actors = joinArr(info.optJSONArray("stars")),
            director = joinArr(info.optJSONArray("directors")),
            overview = info.optString("contxt", ""),
            cid = cid,
            lang = primaryLang,
            languageGroups = groups,
            relatedItems = relatedItems
        )
    }

    suspend fun fetchPlayStreamUrl(episodeKeyOrUrl: String): String? {
        val epKey = extractVodKey(episodeKeyOrUrl)
        if (epKey.isEmpty()) return null
        for (aFlag in listOf("0", "1")) {
            val url =
                "$API_M10_BASE_URL/v3/video/play?cinema=1&id=$epKey&lang=cns&usersign=1&region=GL.&device=1&a=$aFlag&isMasterSupport=1&v=1"
            val jsonMap = getSignedJson(url)
            val info = jsonMap.optJSONObject("data")?.optJSONArray("info")?.optJSONObject(0) ?: continue
            val rawStream = selectStreamUrlFromPlayInfo(info)
            if (!rawStream.isNullOrEmpty()) {
                ensureSigningKeys()
                return signUrl(rawStream)
            }
        }
        return null
    }
}
