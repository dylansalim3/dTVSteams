package com.dtvsteams.huarenok

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.HttpStatusException
import kotlinx.coroutines.delay
import okhttp3.FormBody
import okhttp3.Request
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import java.net.URLDecoder
import java.net.URLEncoder

class HuarenokService {
    companion object {
        const val BASE_URL = "https://huarenok.com"
        const val PLAYER_BASE_URL = "https://huavod.com"
        private val FALLBACK_BASES = listOf(BASE_URL, PLAYER_BASE_URL)

        val defaultHeaders: Map<String, String> = mapOf(
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA,
            "Accept" to "text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8",
            "Accept-Language" to "zh-CN,zh;q=0.9,en;q=0.8",
            "Referer" to "$BASE_URL/"
        )

        fun extractVodId(input: String): String {
            val trimmed = input.trim().removePrefix("hrok_").trim()
            Regex("""(?:voddetail/|vodplay/)?(\d+)""").find(trimmed)?.let { return it.groupValues[1] }
            return trimmed
        }

        fun normalizeEpisodePath(input: String): String {
            val trimmed = input.trim()
            Regex("""(\d+-\d+-\d+)""").find(trimmed)?.let { return it.groupValues[1] }
            return trimmed.removePrefix("/").removeSuffix(".html")
        }

        fun resolveAbsoluteUrl(raw: String): String {
            val s = raw.trim()
            if (s.isEmpty() || s.startsWith("data:") || s.startsWith("javascript:")) return ""
            if (s.startsWith("https://") || s.startsWith("http://")) return s
            if (s.startsWith("//")) return "https:$s"
            if (s.startsWith("/")) return "$BASE_URL$s"
            return "$BASE_URL/${s.removePrefix("./")}"
        }

        fun detailUrl(idOrPath: String): String =
            "$BASE_URL/voddetail/${extractVodId(idOrPath)}.html"

        fun playUrl(pathOrUrl: String): String {
            val ep = normalizeEpisodePath(pathOrUrl)
            return "$BASE_URL/vodplay/$ep.html"
        }

        fun categoryUrl(
            typeId: String,
            page: Int = 1,
            filter: HuarenokFilterState = HuarenokFilterState()
        ): String {
            val effId = when {
                filter.subtype.trim().isNotEmpty() -> filter.subtype.trim()
                typeId.trim().isNotEmpty() && typeId.trim() != "home" -> typeId.trim()
                else -> "1"
            }
            val segs = mutableListOf("/vodshow", effId)
            if (filter.area.trim().isNotEmpty()) {
                segs.add("area")
                segs.add(URLEncoder.encode(filter.area.trim(), "UTF-8").replace("+", "%20"))
            }
            if (filter.year.trim().isNotEmpty()) {
                segs.add("year")
                segs.add(URLEncoder.encode(filter.year.trim(), "UTF-8").replace("+", "%20"))
            }
            if (filter.lang.trim().isNotEmpty()) {
                segs.add("lang")
                segs.add(URLEncoder.encode(filter.lang.trim(), "UTF-8").replace("+", "%20"))
            }
            if (filter.sortBy.trim().isNotEmpty() && filter.sortBy.trim() != "time") {
                segs.add("by")
                segs.add(URLEncoder.encode(filter.sortBy.trim(), "UTF-8").replace("+", "%20"))
            }
            if (page > 1) {
                segs.add("page")
                segs.add(page.toString())
            }
            return "$BASE_URL${segs.joinToString("/")}.html"
        }

        private fun cleanText(raw: String): String = raw.replace(Regex("""\s+"""), " ").trim()

        private fun parseCards(fragmentHtml: String): List<HuarenokVodItem> {
            val doc = Jsoup.parseBodyFragment(fragmentHtml)
            val boxes = doc.select("div.public-list-box")
            val items = mutableListOf<HuarenokVodItem>()
            val seen = HashSet<String>()
            val idRe = Regex("""/voddetail/(\d+)\.html""")

            for (box in boxes) {
                val expA = box.selectFirst("a.public-list-exp")
                val titleA = box.selectFirst("a.time-title")
                val href = expA?.attr("href").orEmpty().ifEmpty { titleA?.attr("href").orEmpty() }
                val id = idRe.find(href)?.groupValues?.get(1) ?: continue
                if (!seen.add(id)) continue

                val title = cleanText(
                    titleA?.attr("title").orEmpty()
                        .ifEmpty { titleA?.text().orEmpty() }
                        .ifEmpty { expA?.attr("title").orEmpty() }
                )
                if (title.isEmpty()) continue

                val img = box.selectFirst("img")
                val posterRaw = img?.attr("data-src").orEmpty().ifEmpty { img?.attr("src").orEmpty() }
                val posterUrl = if (posterRaw.startsWith("data:")) "" else resolveAbsoluteUrl(posterRaw)

                val prb = cleanText(box.selectFirst("span.public-list-prb")?.text().orEmpty())
                val tag = cleanText(box.selectFirst("span.public-prt")?.text().orEmpty())
                val actors = cleanText(box.selectFirst("div.public-list-subtitle")?.text().orEmpty())
                val status = prb.ifEmpty { tag }

                items.add(
                    HuarenokVodItem(
                        id = id,
                        title = title,
                        detailUrl = detailUrl(id),
                        posterUrl = posterUrl,
                        status = status,
                        actors = actors
                    )
                )
            }
            return items
        }

        fun parseHomeHtml(html: String): List<HuarenokHomeSection> {
            val h2Re = Regex("""<h2[^>]*>([\s\S]*?)</h2>""", RegexOption.IGNORE_CASE)
            val tagRe = Regex("""<[^>]+>""")
            val matches = h2Re.findAll(html).toList()
            val sections = mutableListOf<HuarenokHomeSection>()
            val seenTitles = HashSet<String>()
            val skip = setOf("友情链接", "搜索", "播放记录")

            for (i in matches.indices) {
                val m = matches[i]
                val title = cleanText(m.groupValues[1].replace(tagRe, " "))
                if (title.isEmpty() || skip.contains(title) || !seenTitles.add(title)) continue

                val start = m.range.last + 1
                val end = if (i + 1 < matches.size) matches[i + 1].range.first else html.length
                val items = parseCards(html.substring(start, end))
                if (items.isEmpty()) continue

                val typeId = when {
                    title.contains("电视") || title.contains("剧集") -> "2"
                    title.contains("综艺") -> "3"
                    title.contains("动漫") -> "4"
                    title.contains("短剧") -> "5"
                    title.contains("纪录") -> "42"
                    else -> "1"
                }
                sections.add(HuarenokHomeSection(title, typeId, items.take(18)))
            }
            return sections
        }

        private fun parsePageTip(html: String, fallbackPage: Int): Pair<Int, Int> {
            val m = Regex("""当前\s*(\d+)\s*/\s*(\d+)\s*页""").find(html)
            if (m != null) {
                val cur = (m.groupValues[1].toIntOrNull() ?: fallbackPage).coerceAtLeast(1)
                val total = (m.groupValues[2].toIntOrNull() ?: cur).coerceAtLeast(cur)
                return cur to total
            }
            val safe = fallbackPage.coerceAtLeast(1)
            return safe to safe
        }

        private fun parseFilterGroups(doc: Document): List<HuarenokFilterGroup> {
            val casc = doc.selectFirst("div.ec-casc-list") ?: return emptyList()
            val subRe = Regex("""/vodshow/(\d+)\.html""")
            val areaRe = Regex("""/area/([^/.]+)\.html""")
            val yearRe = Regex("""/year/([^/.]+)\.html""")
            val langRe = Regex("""/lang/([^/.]+)\.html""")

            val groups = mutableListOf<HuarenokFilterGroup>()
            for (row in casc.select("div.nav-swiper")) {
                val label = cleanText(row.selectFirst("div.filter-text")?.text().orEmpty())
                if (label.isEmpty() || label == "频道") continue
                val (key, title) = when (label) {
                    "分类" -> "subtype" to "類型"
                    "地区" -> "area" to "地區"
                    "年份" -> "year" to "年份"
                    "语言" -> "lang" to "語言"
                    else -> continue
                }

                val options = mutableListOf(HuarenokFilterOption("全部", ""))
                val seen = HashSet<String>()
                for (a in row.select("a")) {
                    val optLabel = cleanText(a.text())
                    val href = a.attr("href")
                    if (optLabel.isEmpty() || optLabel == "全部" || href.startsWith("javascript:")) continue
                    val valStr = when (key) {
                        "subtype" -> subRe.find(href)?.groupValues?.get(1).orEmpty()
                        "area" -> areaRe.find(href)?.groupValues?.get(1)?.let {
                            runCatching { URLDecoder.decode(it, "UTF-8") }.getOrDefault(optLabel)
                        } ?: optLabel
                        "year" -> yearRe.find(href)?.groupValues?.get(1) ?: optLabel
                        "lang" -> langRe.find(href)?.groupValues?.get(1)?.let {
                            runCatching { URLDecoder.decode(it, "UTF-8") }.getOrDefault(optLabel)
                        } ?: optLabel
                        else -> ""
                    }
                    if (valStr.isNotEmpty() && seen.add(valStr)) {
                        options.add(HuarenokFilterOption(optLabel, valStr))
                    }
                }
                if (options.size > 1) {
                    groups.add(HuarenokFilterGroup(title, key, options))
                }
            }
            return groups
        }

        fun parseCategoryHtml(html: String, currentPage: Int = 1): HuarenokPageResult {
            val doc = Jsoup.parse(html)
            val items = parseCards(html)
            val filterGroups = parseFilterGroups(doc)
            val (cur, total) = parsePageTip(html, currentPage)
            return HuarenokPageResult(items, cur, total, filterGroups)
        }

        fun parseSearchHtml(html: String, currentPage: Int = 1): HuarenokPageResult {
            val doc = Jsoup.parse(html)
            val idRe = Regex("""/voddetail/(\d+)\.html""")
            val items = mutableListOf<HuarenokVodItem>()
            val seen = HashSet<String>()

            for (box in doc.select("div.search-box")) {
                var id = ""
                for (a in box.select("a")) {
                    val m = idRe.find(a.attr("href"))
                    if (m != null) {
                        id = m.groupValues[1]
                        break
                    }
                }
                if (id.isEmpty() || !seen.add(id)) continue

                val title = cleanText(box.selectFirst("div.thumb-txt a")?.text().orEmpty())
                if (title.isEmpty()) continue

                val img = box.selectFirst("img")
                val posterRaw = img?.attr("data-src").orEmpty().ifEmpty { img?.attr("src").orEmpty() }
                val posterUrl = if (posterRaw.startsWith("data:")) "" else resolveAbsoluteUrl(posterRaw)
                val status = cleanText(box.selectFirst("span.public-list-prb")?.text().orEmpty())
                val extra = cleanText(box.selectFirst("div.thumb-else")?.text().orEmpty())

                items.add(
                    HuarenokVodItem(
                        id = id,
                        title = title,
                        detailUrl = detailUrl(id),
                        posterUrl = posterUrl,
                        status = status.ifEmpty { extra },
                        actors = extra
                    )
                )
            }

            val (cur, total) = parsePageTip(html, currentPage)
            return HuarenokPageResult(items, cur, total)
        }

        fun parseDetailHtml(html: String, fallbackId: String): HuarenokVodDetail {
            val cleanId = extractVodId(fallbackId)
            val doc = Jsoup.parse(html)

            val title = cleanText(doc.selectFirst("h1.slide-info-title")?.text().orEmpty())
                .ifEmpty { "影片 $cleanId" }

            val img = doc.selectFirst("div.detail-pic img")
            val posterRaw = img?.attr("data-src").orEmpty().ifEmpty { img?.attr("src").orEmpty() }
            val posterUrl = if (posterRaw.startsWith("data:")) "" else resolveAbsoluteUrl(posterRaw)

            val score = Regex("""<title>[\s\S]*?豆瓣\s*(\d+(?:\.\d+)?)""", RegexOption.IGNORE_CASE)
                .find(html)?.groupValues?.get(1).orEmpty()
            val year = Regex("""/vodsearch/year/([^".]+)\.html""").find(html)?.groupValues?.get(1).orEmpty()
            val region = Regex("""/vodsearch/area/([^".]+)\.html""").find(html)?.groupValues?.get(1)?.let {
                runCatching { URLDecoder.decode(it, "UTF-8") }.getOrDefault("")
            }.orEmpty()
            val categoryName = doc.select("a[href*='/class/']")
                .map { cleanText(it.text()) }
                .filter { it.isNotEmpty() }
                .joinToString(" / ")

            var director = ""
            var actors = ""
            var updatedAt = ""
            for (div in doc.select("div.slide-info")) {
                val label = cleanText(div.selectFirst("strong")?.text().orEmpty())
                when {
                    label.contains("导演") -> {
                        val vals = div.select("a").map { cleanText(it.text()) }.filter { it.isNotEmpty() }
                        if (vals.isNotEmpty()) director = vals.joinToString(", ")
                    }
                    label.contains("演员") -> {
                        val vals = div.select("a").map { cleanText(it.text()) }.filter { it.isNotEmpty() }
                        if (vals.isNotEmpty()) actors = vals.joinToString(", ")
                    }
                    label.contains("备注") && updatedAt.isEmpty() -> {
                        updatedAt = cleanText(div.text().replaceFirst(label, ""))
                    }
                }
            }

            val overview = cleanText(doc.selectFirst("#height_limit")?.text().orEmpty())
            val tabLabels = doc.select("div.anthology-tab a.swiper-slide")
                .map { cleanText(it.text()) }
                .filter { it.isNotEmpty() }

            val epRe = Regex("""/vodplay/([^/.]+)\.html""")
            val sourceGroups = mutableListOf<HuarenokSourceGroup>()
            doc.select("ul.anthology-list-play").forEachIndexed { idx, ul ->
                val episodes = mutableListOf<HuarenokEpisodeLink>()
                val seenEp = HashSet<String>()
                for (a in ul.select("a")) {
                    val playPath = epRe.find(a.attr("href"))?.groupValues?.get(1) ?: continue
                    if (!seenEp.add(playPath)) continue
                    val label = cleanText(a.text()).ifEmpty { "第${episodes.size + 1}集" }
                    val parts = playPath.split("-")
                    episodes.add(
                        HuarenokEpisodeLink(
                            label = label,
                            playPath = playPath,
                            sid = parts.getOrElse(1) { "1" },
                            nid = parts.getOrElse(2) { "1" }
                        )
                    )
                }
                if (episodes.isNotEmpty()) {
                    sourceGroups.add(
                        HuarenokSourceGroup(
                            name = tabLabels.getOrNull(idx) ?: "線路 ${idx + 1}",
                            episodes = episodes
                        )
                    )
                }
            }

            val relIdx = html.indexOf("相关影片")
            val relatedItems = if (relIdx >= 0) {
                parseCards(html.substring(relIdx, (relIdx + 45000).coerceAtMost(html.length)))
                    .filter { it.id != cleanId }
                    .take(16)
            } else {
                emptyList()
            }

            return HuarenokVodDetail(
                id = cleanId,
                title = title,
                posterUrl = posterUrl,
                score = score,
                categoryName = categoryName,
                region = region,
                year = year,
                updatedAt = updatedAt,
                actors = actors,
                director = director,
                overview = overview,
                sourceGroups = sourceGroups,
                relatedTitle = if (relatedItems.isEmpty()) "" else "相關影片",
                relatedItems = relatedItems
            )
        }

        fun extractPlayerConfig(html: String, episodePath: String): HuarenokPlayerConfig {
            val ep = normalizeEpisodePath(episodePath)
            val epParts = ep.split("-")
            val vid = epParts.getOrElse(0) { "" }
            val currentNid = epParts.getOrElse(2) { "1" }

            val cfgMatch = Regex("""ConFig\s*=\s*(\{[\s\S]*?\})\s*,\s*box\s*=""").find(html)
                ?: throw IllegalStateException("Unable to locate Huarenok ConFig block")
            val json = JSONObject(cfgMatch.groupValues[1])
            val inlineUrl = json.optString("url", "").trim()
            val mt = json.optString("mt", "").trim()
            val adMs = json.optLong("ad_duration_ms", 0L)

            val lines = mutableListOf<Triple<String, String, String>>()
            val urlArr = json.optJSONObject("MesData")
                ?.optJSONObject("episodeList")
                ?.optJSONArray("url")
            if (urlArr != null && vid.isNotEmpty()) {
                for (i in 0 until urlArr.length()) {
                    val src = urlArr.optJSONObject(i) ?: continue
                    val sid = src.opt("sid")?.toString()?.trim().orEmpty()
                    val from = src.optString("from", "線路 ${lines.size + 1}").trim()
                    val eps = src.optJSONArray("url")
                    var targetNid = currentNid
                    if (eps != null && eps.length() > 0) {
                        var found: String? = null
                        for (j in 0 until eps.length()) {
                            val epObj = eps.optJSONObject(j) ?: continue
                            val nidStr = epObj.opt("nid")?.toString().orEmpty()
                            if (nidStr == currentNid) {
                                found = nidStr
                                break
                            }
                        }
                        targetNid = found ?: eps.optJSONObject(0)?.opt("nid")?.toString() ?: currentNid
                    }
                    if (sid.isNotEmpty()) {
                        lines.add(Triple("sid_$sid", from, "$vid-$sid-$targetNid"))
                    }
                }
            }

            return HuarenokPlayerConfig(inlineUrl, mt, adMs, lines)
        }
    }

    private suspend fun fetchHtmlWithFallback(pathOrUrl: String, referer: String? = null): String {
        val urls = if (pathOrUrl.startsWith("http://") || pathOrUrl.startsWith("https://")) {
            listOf(pathOrUrl)
        } else {
            val clean = if (pathOrUrl.startsWith("/")) pathOrUrl else "/$pathOrUrl"
            FALLBACK_BASES.map { "$it$clean" }
        }
        val hdrs = if (referer != null) defaultHeaders + ("Referer" to referer) else defaultHeaders
        var lastCode = 0
        var lastErr: Throwable? = null
        for (url in urls) {
            try {
                val (code, body) = HttpClientProvider.getString(url, hdrs, timeoutSec = 15L)
                if (code == 200) return body
                lastCode = code
            } catch (t: Throwable) {
                lastErr = t
            }
        }
        if (lastCode != 0) throw HttpStatusException(lastCode, "HuarenOK HTTP $lastCode")
        throw lastErr ?: IllegalStateException("HuarenOK fetch failed")
    }

    suspend fun fetchHome(): List<HuarenokHomeSection> {
        var lastErr: Throwable? = null
        for (base in FALLBACK_BASES) {
            try {
                val body = fetchHtmlWithFallback("$base/", referer = "$base/")
                val secs = parseHomeHtml(body)
                if (secs.isNotEmpty()) return secs
            } catch (t: Throwable) {
                lastErr = t
            }
        }
        val fallback = mutableListOf<HuarenokHomeSection>()
        for ((title, tid) in listOf("最新電影" to "1", "最新劇集" to "2")) {
            val page = runCatching { fetchCategory(tid, 1) }.getOrNull()
            if (page != null && page.items.isNotEmpty()) {
                fallback.add(HuarenokHomeSection(title, tid, page.items.take(18)))
            }
        }
        if (fallback.isNotEmpty()) return fallback
        if (lastErr != null) throw lastErr
        return emptyList()
    }

    suspend fun fetchCategory(
        typeId: String,
        page: Int = 1,
        filter: HuarenokFilterState = HuarenokFilterState()
    ): HuarenokPageResult {
        val url = categoryUrl(typeId, page, filter)
        val body = fetchHtmlWithFallback(url)
        return parseCategoryHtml(body, page)
    }

    suspend fun search(query: String, page: Int = 1): HuarenokPageResult {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return HuarenokPageResult(emptyList(), page, 1)
        val url = "$BASE_URL/vodsearch.html?wd=${URLEncoder.encode(trimmed, "UTF-8")}&page=$page"
        val body = fetchHtmlWithFallback(url)
        return parseSearchHtml(body, page)
    }

    suspend fun fetchDetail(idOrUrl: String): HuarenokVodDetail {
        val id = extractVodId(idOrUrl)
        val body = fetchHtmlWithFallback("/voddetail/$id.html")
        return parseDetailHtml(body, id)
    }

    suspend fun fetchPlayStreamUrl(pathOrUrl: String): String? {
        val ep = normalizeEpisodePath(pathOrUrl)
        if (!Regex("""^\d+-\d+-\d+$""").matches(ep)) return null
        val ecUrl = "$PLAYER_BASE_URL/Player/ec?episode=${URLEncoder.encode(ep, "UTF-8")}"
        val html = fetchHtmlWithFallback(ecUrl, referer = "$PLAYER_BASE_URL/vodplay/$ep.html")
        val cfg = extractPlayerConfig(html, ep)
        if (cfg.inlineUrl.isNotEmpty()) return cfg.inlineUrl
        if (cfg.mt.isEmpty()) return null

        // The player enforces a hard minimum token age (verified: fails at 19.5s,
        // succeeds at 20.0s for a 22s ad). Cap at the server minimum and retry
        // briefly on "too early" to absorb clock skew.
        val rawWaitMs = if (cfg.adDurationMs > 1800L) cfg.adDurationMs - 1800L else 0L
        val waitMs = if (rawWaitMs > 20_000L) 20_000L else rawWaitMs
        if (waitMs > 0L) {
            delay(waitMs)
        }

        val formBody = FormBody.Builder()
            .add("token", cfg.mt)
            .build()
        val req = Request.Builder()
            .url("$PLAYER_BASE_URL/Player/resolveUrl")
            .header("User-Agent", HttpClientProvider.DEFAULT_MOBILE_UA)
            .header("Referer", ecUrl)
            .header("Accept", "application/json, text/plain, */*")
            .post(formBody)
            .build()

        repeat(4) { attempt ->
            if (attempt > 0) delay(700)
            HttpClientProvider.client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return null
                val raw = resp.body?.string().orEmpty()
                val obj = JSONObject(raw)
                val url = obj.optJSONObject("data")?.optString("url", "")?.trim().orEmpty()
                if (url.isNotEmpty()) return url
                if (!obj.optString("msg", "").contains("early")) return null
            }
        }
        return null
    }
}
