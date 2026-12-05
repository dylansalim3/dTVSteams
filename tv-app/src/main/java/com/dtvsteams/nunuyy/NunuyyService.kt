package com.dtvsteams.nunuyy

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.HttpStatusException
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder

class NunuyyService {
    companion object {
        const val BASE_URL = "https://www.nunuyy5.com"

        val defaultHeaders: Map<String, String> = mapOf(
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA,
            "Accept" to "text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8",
            "Accept-Language" to "zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7",
            "Referer" to "$BASE_URL/"
        )

        private val VALID_SLUGS = setOf("movie", "tv", "show", "anime")

        fun extractVodId(input: String): String {
            val trimmed = input.trim()
            val clean = if (trimmed.startsWith("nnvod_")) {
                trimmed.removePrefix("nnvod_").trim()
            } else {
                trimmed
            }
            Regex("""/vod/(\d+)(?:\.html)?""").find(clean)?.let { return it.groupValues[1] }
            Regex("""(?:/nnvod/)?(\d+)-[a-zA-Z0-9_]+""").find(clean)?.let { return it.groupValues[1] }
            Regex("""(\d+)""").find(clean)?.let { return it.groupValues[1] }
            return clean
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
            "$BASE_URL/vod/${extractVodId(idOrPath)}.html"

        fun playUrl(pathOrUrl: String): String {
            val trimmed = pathOrUrl.trim()
            if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) {
                return trimmed.substringBefore("#")
            }
            val clean = trimmed
                .removePrefix("/")
                .removePrefix("nnvod/")
                .substringBefore("#")
                .trim()
            return "$BASE_URL/nnvod/$clean"
        }

        fun categoryUrl(
            typeSlug: String,
            page: Int = 1,
            filter: NunuyyFilterState = NunuyyFilterState()
        ): String {
            val slug = typeSlug.trim().lowercase().let { if (it in VALID_SLUGS) it else "tv" }
            val safePage = page.coerceAtLeast(1)
            val params = mutableListOf<String>()
            if (filter.genre.trim().isNotEmpty()) {
                params.add("genre=${URLEncoder.encode(filter.genre.trim(), "UTF-8")}")
            }
            if (filter.country.trim().isNotEmpty()) {
                params.add("country=${URLEncoder.encode(filter.country.trim(), "UTF-8")}")
            }
            if (filter.year.trim().isNotEmpty()) {
                params.add("year=${URLEncoder.encode(filter.year.trim(), "UTF-8")}")
            }
            if (filter.sortBy.trim().isNotEmpty()) {
                params.add("ob=${URLEncoder.encode(filter.sortBy.trim(), "UTF-8")}")
            }
            if (safePage > 1) {
                params.add("page=$safePage")
            }
            return if (params.isEmpty()) {
                "$BASE_URL/type-$slug/"
            } else {
                "$BASE_URL/type-$slug/?${params.joinToString("&")}"
            }
        }

        fun searchUrl(query: String, page: Int = 1): String {
            val encoded = URLEncoder.encode(query.trim(), "UTF-8")
            return if (page <= 1) {
                "$BASE_URL/vodsearch?q=$encoded"
            } else {
                "$BASE_URL/vodsearch?q=$encoded&page=$page"
            }
        }

        private fun cleanWs(s: String): String = s.replace(Regex("""\s+"""), " ").trim()

        private val TAB_TO_CAT = mapOf(
            "电影" to ("電影" to "movie"),
            "電影" to ("電影" to "movie"),
            "电视剧" to ("電視劇" to "tv"),
            "電視劇" to ("電視劇" to "tv"),
            "综艺" to ("綜藝" to "show"),
            "綜藝" to ("綜藝" to "show"),
            "动漫" to ("動漫" to "anime"),
            "動漫" to ("動漫" to "anime")
        )

        private val TRAD_HEADINGS = mapOf(
            "正在上映" to "正在熱映",
            "热门电影" to "熱門電影",
            "热门电视剧" to "熱門電視劇",
            "热门综艺" to "熱門綜藝",
            "热门动漫" to "熱門動漫"
        )

        private fun parseCardNodes(liNodes: List<Element>): List<NunuyyVodItem> {
            val items = mutableListOf<NunuyyVodItem>()
            val seenIds = HashSet<String>()
            for (li in liNodes) {
                val anchor = li.selectFirst("""a[href*="/vod/"]""") ?: continue
                val href = anchor.attr("href").trim()
                if (!href.contains("/vod/")) continue
                val id = extractVodId(href)
                if (id.isEmpty() || !seenIds.add(id)) continue

                val img = li.selectFirst("img")
                val h2a = li.selectFirst("h2 a")
                val title = cleanWs(h2a?.text() ?: img?.attr("alt").orEmpty())
                if (title.isEmpty()) continue

                val posterRaw = img?.attr("data-src")?.trim()?.ifEmpty { img.attr("src").trim() }
                    ?: img?.attr("src")?.trim().orEmpty()
                val posterUrl = resolveAbsoluteUrl(posterRaw)
                val status = cleanWs(li.selectFirst("div.note")?.text().orEmpty())
                val score = cleanWs(li.selectFirst("span.rate")?.text().orEmpty())

                var year = ""
                var region = ""
                for (sp in li.select("div.countrie span")) {
                    val t = cleanWs(sp.text())
                    if (t.isEmpty()) continue
                    if (year.isEmpty() && Regex("""^\d{4}$""").matches(t)) {
                        year = t
                    } else if (region.isEmpty()) {
                        region = t
                    }
                }
                val actors = listOf(year, region).filter { it.isNotEmpty() }.joinToString(" · ")
                items.add(
                    NunuyyVodItem(
                        id = id,
                        title = title,
                        detailUrl = detailUrl(id),
                        posterUrl = posterUrl,
                        score = score,
                        status = status,
                        actors = actors
                    )
                )
            }
            return sortItemsNewestFirst(items)
        }

        private fun extractLeadingYear(raw: String): Int? {
            val trimmed = raw.trim()
            if (trimmed.length >= 4 && (trimmed.startsWith("19") || trimmed.startsWith("20"))) {
                return trimmed.substring(0, 4).toIntOrNull()
            }
            return null
        }

        private fun extractItemYear(item: NunuyyVodItem): Int {
            return extractLeadingYear(item.actors) ?: extractLeadingYear(item.id) ?: 0
        }

        fun sortItemsNewestFirst(
            items: List<NunuyyVodItem>,
            currentYear: Int = java.util.Calendar.getInstance().get(java.util.Calendar.YEAR)
        ): List<NunuyyVodItem> {
            if (items.size <= 1) return items
            return items.withIndex()
                .sortedWith(
                    compareByDescending<IndexedValue<NunuyyVodItem>> {
                        val yr = extractItemYear(it.value)
                        when {
                            yr in 1..currentYear -> 2
                            yr > currentYear -> 1
                            else -> 0
                        }
                    }.thenByDescending {
                        val yr = extractItemYear(it.value)
                        when {
                            yr in 1..currentYear -> yr
                            yr > currentYear -> -yr
                            else -> 0
                        }
                    }.thenBy { it.index }
                )
                .map { it.value }
        }

        fun parseHomeHtml(html: String): List<NunuyyHomeSection> {
            val doc = Jsoup.parse(html)
            val sections = mutableListOf<NunuyyHomeSection>()
            val typeRe = Regex("""/type-([a-z0-9]+)/""")

            for (block in doc.select("div.lists")) {
                if (block.hasClass("lists-rank") || block.hasClass("list-like")) continue
                val rawHeading = cleanWs(block.selectFirst("header h3, h3")?.text().orEmpty())
                val heading = TRAD_HEADINGS[rawHeading] ?: rawHeading

                val dts = block.select("header dt, dl dt").map { cleanWs(it.text()) }
                val uls = block.select("div.lists-content ul, ul")

                if (dts.any { TAB_TO_CAT.containsKey(it) } && uls.isNotEmpty()) {
                    for (i in dts.indices) {
                        if (i >= uls.size) break
                        val mapped = TAB_TO_CAT[dts[i]] ?: continue
                        val items = parseCardNodes(uls[i].select("li"))
                        if (items.isNotEmpty()) {
                            val prefix = heading.ifEmpty { "正在熱映" }
                            sections.add(NunuyyHomeSection("$prefix · ${mapped.first}", mapped.second, items))
                        }
                    }
                    continue
                }

                if (uls.isEmpty() || heading.isEmpty()) continue
                val typeHref = block.selectFirst("""a[href*="/type-"]""")?.attr("href").orEmpty()
                val typeSlug = typeRe.find(typeHref)?.groupValues?.get(1)
                val items = parseCardNodes(uls.first()!!.select("li"))
                if (items.isNotEmpty()) {
                    sections.add(NunuyyHomeSection(heading, typeSlug, items))
                }
            }
            return sections
        }

        private fun parseQueryParam(href: String, key: String): String {
            val full = resolveAbsoluteUrl(href)
            val q = runCatching { URI(full).rawQuery }.getOrNull().orEmpty()
            for (part in q.split("&")) {
                val eq = part.indexOf('=')
                if (eq > 0 && part.substring(0, eq) == key) {
                    return runCatching { URLDecoder.decode(part.substring(eq + 1), "UTF-8") }.getOrDefault("")
                }
            }
            return ""
        }

        private fun parseFilterGroups(doc: Document): List<NunuyyFilterGroup> {
            val groups = mutableListOf<NunuyyFilterGroup>()
            for (dl in doc.select("div.lists-content.filter dl")) {
                val rawDt = cleanWs(dl.selectFirst("dt")?.text().orEmpty())
                    .trimEnd(':', '：')
                    .trim()
                val (key, title) = when (rawDt) {
                    "分类", "类型", "類型" -> "genre" to "類型"
                    "地区", "地區" -> "country" to "地區"
                    "年代", "年份" -> "year" to "年份"
                    else -> continue
                }

                val options = mutableListOf(NunuyyFilterOption("全部", ""))
                val seenVals = hashSetOf("")
                for (a in dl.select("dd a, a")) {
                    val label = cleanWs(a.text())
                    if (label.isEmpty()) continue
                    val value = parseQueryParam(a.attr("href"), key)
                    if (seenVals.add(value)) {
                        options.add(NunuyyFilterOption(label, value))
                    }
                }
                if (options.size > 1) {
                    groups.add(NunuyyFilterGroup(title, key, options))
                }
            }
            return groups
        }

        private fun computeTotalPages(html: String, itemCount: Int, currentPage: Int): Int {
            var maxPage = if (itemCount >= 24) currentPage + 1 else currentPage
            for (m in Regex("""[?&]page=(\d+)""").findAll(html)) {
                val n = m.groupValues[1].toIntOrNull()
                if (n != null && n > maxPage) maxPage = n
            }
            return maxPage.coerceAtLeast(currentPage)
        }

        fun parseCategoryHtml(html: String, currentPage: Int = 1): NunuyyPageResult {
            val doc = Jsoup.parse(html)
            val grid = doc.select("div.lists-content").firstOrNull { !it.hasClass("filter") }
            val items = if (grid != null) {
                parseCardNodes(grid.select("ul li, li"))
            } else {
                emptyList()
            }
            val filterGroups = parseFilterGroups(doc)
            val totalPages = computeTotalPages(html, items.size, currentPage)
            return NunuyyPageResult(items, currentPage, totalPages, filterGroups)
        }

        fun parseSearchHtml(html: String, currentPage: Int = 1): NunuyyPageResult {
            val res = parseCategoryHtml(html, currentPage)
            return res.copy(filterGroups = emptyList())
        }

        fun parseDetailHtml(html: String, fallbackId: String): NunuyyVodDetail {
            val cleanId = extractVodId(fallbackId)
            val doc = Jsoup.parse(html)

            var title = ""
            var year = ""
            val h1 = doc.selectFirst("h1.product-title, h1")
            if (h1 != null) {
                val spanTxt = cleanWs(h1.selectFirst("span")?.text().orEmpty())
                year = Regex("""(\d{4})""").find(spanTxt)?.groupValues?.get(1).orEmpty()
                val full = cleanWs(h1.text())
                title = if (spanTxt.isNotEmpty()) cleanWs(full.replace(spanTxt, "")) else full
            }

            val img = doc.selectFirst("img.detail-img, img[src*='/pic']")
            val posterUrl = resolveAbsoluteUrl(
                img?.attr("data-src")?.trim()?.ifEmpty { img.attr("src").trim() }
                    ?: img?.attr("src")?.trim().orEmpty()
            )
            val score = cleanWs(doc.selectFirst("span.rate")?.text().orEmpty())

            var director = ""
            var actors = ""
            var categoryName = ""
            var region = ""
            var overview = ""

            for (ex in doc.select("div.product-excerpt")) {
                val full = cleanWs(ex.text())
                val links = ex.select("a").map { cleanWs(it.text()) }.filter { it.isNotEmpty() }
                when {
                    full.startsWith("导演：") || full.startsWith("導演：") || full.startsWith("导演:") ->
                        director = full.replace(Regex("""^[导導]演[:：]\s*"""), "").trim()
                    full.startsWith("主演：") || full.startsWith("主演:") ->
                        actors = if (links.isNotEmpty()) links.joinToString(", ") else full.replace(Regex("""^主演[:：]\s*"""), "").trim()
                    full.startsWith("类型：") || full.startsWith("類型：") || full.startsWith("类型:") ->
                        categoryName = if (links.isNotEmpty()) links.joinToString(" / ") else full.replace(Regex("""^[类類]型[:：]\s*"""), "").trim()
                    full.startsWith("制片国家/地区：") || full.startsWith("製片國家/地區：") ||
                        full.startsWith("地区：") || full.startsWith("地區：") ->
                        region = full.replace(Regex("""^(?:制片国家/地区|製片國家/地區|地区|地區)[:：]\s*"""), "").trim()
                    full.startsWith("剧情简介：") || full.startsWith("劇情簡介：") || full.startsWith("简介：") ->
                        overview = full.replace(Regex("""^(?:剧情简介|劇情簡介|简介)[:：]\s*"""), "").trim()
                }
            }

            val episodes = mutableListOf<NunuyyEpisodeLink>()
            val seenSlugs = HashSet<String>()
            for (li in doc.select("ul#eps-ul li")) {
                val slug = li.attr("ep_slug").trim()
                if (slug.isEmpty() || slug.equals("other", ignoreCase = true) || !seenSlugs.add(slug)) continue
                val label = cleanWs(li.selectFirst("a")?.text() ?: li.text()).ifEmpty { slug }
                episodes.add(
                    NunuyyEpisodeLink(
                        label = label,
                        playPath = "$cleanId-$slug",
                        sid = "1",
                        nid = slug
                    )
                )
            }

            val sourceGroups = if (episodes.isNotEmpty()) {
                listOf(NunuyySourceGroup("努努雲播", episodes))
            } else {
                emptyList()
            }
            val relatedItems = parseCardNodes(doc.select("div.list-like li"))

            return NunuyyVodDetail(
                id = cleanId,
                title = title,
                posterUrl = posterUrl,
                score = score,
                categoryName = categoryName,
                region = region,
                year = year,
                actors = actors,
                director = director,
                overview = overview,
                sourceGroups = sourceGroups,
                relatedTitle = "猜你喜歡",
                relatedItems = relatedItems
            )
        }

        private fun cdnRank(site: String, url: String): Int {
            val s = site.lowercase()
            val u = url.lowercase()
            if (u.contains("top.1080pzy.co") ||
                u.contains("pptv.qqqrst.com") ||
                u.contains("hd.ijycnd.com") ||
                u.contains("play.jisuzyv.com") ||
                u.contains("suonizy") ||
                s in setOf("sdzy2", "jyzy", "jszy", "snzy")
            ) {
                return 250
            }
            if (s == "lzzy" || u.contains("lzcdn") || u.contains("cdnlz")) return 10
            if (s == "bfzy" || u.contains("fengbao")) return 20
            if (s == "gszy" || u.contains("gsuus")) return 30
            if (s == "ffzy" || u.contains("ffzy") || u.contains("feifei")) return 40
            if (s == "hnzy" || u.contains("bfvvs")) return 50
            if (s == "ikzy" || u.contains("bfikuncdn")) return 60
            if (s == "xlzy" || u.contains("xluuss")) return 70
            if (s == "mdzy" || u.contains("modujx")) return 80
            if (s.startsWith("wjzy")) return 90
            if (s == "ukzy" || s == "yhzy") return 110
            return 100
        }

        fun parsePlayJson(jsonBody: String): String? {
            val root = runCatching { JSONObject(jsonBody) }.getOrNull() ?: return null
            val plays = root.optJSONArray("video_plays") ?: return null
            val candidates = mutableListOf<Triple<Int, Int, String>>()
            for (i in 0 until plays.length()) {
                val obj = plays.optJSONObject(i) ?: continue
                var raw = obj.optString("play_data", "").trim()
                if (raw.isEmpty()) continue
                if (raw.contains("%3A%2F%2F") || raw.contains("%2F")) {
                    raw = runCatching { URLDecoder.decode(raw, "UTF-8") }.getOrDefault(raw)
                }
                val abs = resolveAbsoluteUrl(raw)
                if (abs.startsWith("http://") || abs.startsWith("https://")) {
                    val site = obj.optString("src_site", "")
                    val hlsPenalty = if (abs.contains(".m3u8", ignoreCase = true)) 0 else 150
                    candidates.add(Triple(cdnRank(site, abs) + hlsPenalty, i, abs))
                }
            }
            return candidates
                .minWithOrNull(compareBy<Triple<Int, Int, String>> { it.first }.thenBy { it.second })
                ?.third
        }
    }

    suspend fun fetchHome(): List<NunuyyHomeSection> {
        val (code, body) = HttpClientProvider.getString("$BASE_URL/", defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Nunuyy home HTTP $code")
        return parseHomeHtml(body)
    }

    suspend fun fetchCategory(
        typeSlug: String,
        page: Int = 1,
        filter: NunuyyFilterState = NunuyyFilterState()
    ): NunuyyPageResult {
        val useCurrentYearDefault = filter.year.trim().isEmpty() && filter.sortBy.trim().isEmpty()
        val curYearStr = java.util.Calendar.getInstance().get(java.util.Calendar.YEAR).toString()
        val primaryFilter = if (useCurrentYearDefault) filter.copy(year = curYearStr) else filter
        val (code, body) = HttpClientProvider.getString(categoryUrl(typeSlug, page, primaryFilter), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Nunuyy category HTTP $code")
        var parsed = parseCategoryHtml(body, page)
        if (useCurrentYearDefault && parsed.items.isEmpty()) {
            val (fbCode, fbBody) = HttpClientProvider.getString(categoryUrl(typeSlug, page, filter), defaultHeaders)
            if (fbCode == 200) {
                parsed = parseCategoryHtml(fbBody, page)
            }
        }
        return parsed
    }

    suspend fun search(query: String, page: Int = 1): NunuyyPageResult {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return NunuyyPageResult(emptyList(), page, 1)
        val (code, body) = HttpClientProvider.getString(searchUrl(trimmed, page), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Nunuyy search HTTP $code")
        return parseSearchHtml(body, page)
    }

    suspend fun fetchDetail(idOrUrl: String): NunuyyVodDetail {
        val (code, body) = HttpClientProvider.getString(detailUrl(idOrUrl), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Nunuyy detail HTTP $code")
        return parseDetailHtml(body, extractVodId(idOrUrl))
    }

    suspend fun fetchPlayStreamUrl(playPathOrUrl: String): String? {
        val vodId = extractVodId(playPathOrUrl)
        val referer = if (vodId.isNotEmpty()) detailUrl(vodId) else "$BASE_URL/"
        val headers = defaultHeaders.toMutableMap().apply {
            put("Referer", referer)
            put("Accept", "application/json, text/javascript, */*; q=0.01")
            put("X-Requested-With", "XMLHttpRequest")
        }
        val (code, body) = HttpClientProvider.getString(playUrl(playPathOrUrl), headers)
        if (code != 200) throw HttpStatusException(code, "Nunuyy play HTTP $code")
        return parsePlayJson(body)
    }
}
