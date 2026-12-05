package com.dtvsteams.kkys20

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.HttpStatusException
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import java.net.URLDecoder
import java.net.URLEncoder

/**
 * 可可影視 (kkys20) service — 1:1 port of the verified web implementation in
 * `functions/api/kkys20.js`.
 *
 * Site traits:
 *  - Home:     GET /                              -> .section-box.fs-margin-section > a.v-item
 *  - Category: GET /channel/{id}.html, /channel/{id}-{page}.html, /label/new.html
 *  - Search:   GET /search?k=..&t=<token>         (token scraped from /channel/1.html)
 *  - Detail:   GET /detail/{id}.html              -> ~19 source lines + episode lists
 *  - Play:     GET /play/{playPath}.html          -> `const playSource = { src: "…m3u8" }`
 *              (the default 4K line is APP-only and embeds src:"" — no stream)
 */
class Kkys20Service {
    companion object {
        const val BASE_URL = "https://www.kkys20.com"

        /**
         * Posters use `data-original="/vod1/..."` which the site rewrites
         * client-side against a resource CDN (resourceDomainChecker.js). The
         * origin 403s relative/hotlinked fetches, so resolve `/vod1/` against it.
         */
        const val RESOURCE_BASE_URL = "https://vres.jzxjlj.com"

        val defaultHeaders: Map<String, String> = mapOf(
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA,
            "Accept" to "text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8",
            "Accept-Language" to "zh-TW,zh;q=0.9,en;q=0.8",
            "Referer" to "$BASE_URL/"
        )

        // ------------------------------------------------------------------
        // id / url helpers
        // ------------------------------------------------------------------

        /** `kkys_337538` -> `337538`; also accepts detail/play urls. */
        fun extractVodId(input: String): String {
            val clean = input.trim().removePrefix("kkys_").trim()
            Regex("""/detail/(\d+)\.html""").find(clean)?.let { return it.groupValues[1] }
            Regex("""/play/(\d+)-""").find(clean)?.let { return it.groupValues[1] }
            Regex("""(\d+)""").find(clean)?.let { return it.groupValues[1] }
            return clean
        }

        /** JS `absolutizeUrl`: rejects data:/javascript: and logo placeholders. */
        fun resolveAbsoluteUrl(raw: String): String {
            val s = raw.trim()
            if (s.isEmpty() || s.startsWith("data:") || s.startsWith("javascript:")) return ""
            if (s.contains("logo_placeholder")) return ""
            if (s.startsWith("https://") || s.startsWith("http://")) {
                // Absolute /vod1/ posters on the site origin are hotlink-blocked.
                val kVod1 = Regex("^https?://(?:www\\.)?kkys20\\.com(?=/vod1/)", RegexOption.IGNORE_CASE)
                return s.replace(kVod1, RESOURCE_BASE_URL)
            }
            if (s.startsWith("//")) return "https:$s"
            // Posters (`/vod1/...`) live on the resource CDN, not the site origin.
            if (s.startsWith("/vod1/") || s.startsWith("vod1/")) {
                return "$RESOURCE_BASE_URL/${s.removePrefix("/")}"
            }
            if (s.startsWith("/")) return "$BASE_URL$s"
            return "$BASE_URL/${s.removePrefix("./").removePrefix("/")}"
        }

        fun detailUrl(idOrPath: String): String =
            "$BASE_URL/detail/${extractVodId(idOrPath)}.html"

        /** JS `normalizePlayPath` — `337538-4-2118510` (or a full /play/ url). */
        fun normalizePlayPath(raw: String, vodId: String = ""): String {
            var p = raw.trim()
            p = p.replace(Regex("""^https?://[^/]+"""), "")
            p = p.replace(Regex("""^/?play/"""), "")
            p = p.replace(Regex("""\.html$"""), "")
            p = p.removePrefix("kkys_")
            if (p.isNotEmpty() && p.contains("-")) return p
            if (vodId.isNotEmpty()) return vodId
            return p
        }

        fun playUrl(pathOrUrl: String): String {
            val vodId = extractVodId(pathOrUrl)
            val p = normalizePlayPath(pathOrUrl, vodId)
            return "$BASE_URL/play/$p.html"
        }

        /** JS `buildKkys20CategoryPath`. */
        fun categoryPath(
            catId: String,
            page: Int = 1,
            filter: Kkys20FilterState = Kkys20FilterState()
        ): String {
            val id = catId.trim()
            if (id.isEmpty() || id == "home") return "/"
            val p = page.coerceAtLeast(1)
            if (id == "new") {
                return if (p <= 1) "/label/new.html" else "/new/$p.html"
            }
            val sort = when (filter.sortBy.trim()) {
                "hits" -> "3"
                "time" -> "2"
                "score" -> "4"
                else -> filter.sortBy.trim()
            }
            fun enc(v: String): String =
                if (v.trim().isEmpty()) "" else URLEncoder.encode(v.trim(), "UTF-8").replace("+", "%20")
            return "/show/${enc(id)}-${enc(filter.vodClass)}-${enc(filter.area)}-${enc(filter.lang)}-${enc(filter.year)}-${enc(sort)}-$p.html"
        }

        fun categoryUrl(
            typeId: String,
            page: Int = 1,
            filter: Kkys20FilterState = Kkys20FilterState()
        ): String = "$BASE_URL${categoryPath(typeId, page, filter)}"

        fun searchUrl(query: String, page: Int = 1, token: String = ""): String {
            val sb = StringBuilder("$BASE_URL/search?k=")
            sb.append(URLEncoder.encode(query.trim(), "UTF-8"))
            if (page > 1) sb.append("&page=").append(page)
            if (token.isNotEmpty()) sb.append("&t=").append(URLEncoder.encode(token, "UTF-8"))
            return sb.toString()
        }

        // ------------------------------------------------------------------
        // parsing helpers
        // ------------------------------------------------------------------

        private fun cleanText(raw: String): String =
            Jsoup.parse(raw).text().replace(Regex("""\s+"""), " ").trim()

        private fun cleanNodeText(el: Element?): String =
            el?.text()?.replace(Regex("""\s+"""), " ")?.trim().orEmpty()

        private val DETAIL_ID_RE = Regex("""/detail/(\d+)\.html""")

        private fun vodItemFromCard(card: Element): Kkys20VodItem? {
            val href = card.attr("href")
            val id = DETAIL_ID_RE.find(href)?.groupValues?.get(1) ?: return null
            if (id.isEmpty()) return null

            // Poster: first data-original that is not a placeholder.
            val posterRaw = card.select("[data-original]")
                .map { it.attr("data-original") }
                .firstOrNull { it.isNotBlank() && !it.contains("logo_placeholder") }
                .orEmpty()
            val posterUrl = resolveAbsoluteUrl(posterRaw)

            val score = cleanNodeText(card.selectFirst("div.v-item-top-left span"))
            val status = cleanNodeText(card.selectFirst("div.v-item-bottom span"))

            // Title: first visible .v-item-title, else first usable alt text.
            var title = ""
            for (td in card.select("div.v-item-title")) {
                val style = td.attr("style")
                val head = td.outerHtml().substringBefore(">")
                if (style.replace(" ", "").contains("display:none") ||
                    head.replace(" ", "").contains("display:none")
                ) {
                    continue
                }
                val t = cleanNodeText(td)
                if (t.isNotEmpty()) {
                    title = t
                    break
                }
            }
            if (title.isEmpty()) {
                title = card.select("[alt]")
                    .map { it.attr("alt").replace(Regex("""\s+"""), " ").trim() }
                    .firstOrNull { it.isNotEmpty() && !it.contains("可可影视") && !it.contains("可可影視") }
                    .orEmpty()
            }
            if (title.isEmpty()) return null

            return Kkys20VodItem(
                id = id,
                title = title,
                detailUrl = "$BASE_URL/detail/$id.html",
                posterUrl = posterUrl,
                score = score,
                status = status,
                remarks = status
            )
        }

        private fun parseVItemCards(fragmentHtml: String): List<Kkys20VodItem> =
            parseVItemCards(Jsoup.parse(fragmentHtml))

        private fun parseVItemCards(scope: Element): List<Kkys20VodItem> {
            val items = mutableListOf<Kkys20VodItem>()
            val seen = HashSet<String>()
            for (card in scope.select("a.v-item")) {
                val item = vodItemFromCard(card) ?: continue
                if (!seen.add(item.id)) continue
                items.add(item)
            }
            return items
        }

        private fun computeTotalPages(itemCount: Int, page: Int, doc: org.jsoup.nodes.Document? = null): Int {
            if (doc?.selectFirst("a.page-item-next, .page-item-next") != null) {
                return page + 1
            }
            if (itemCount <= 0) return page
            return if (itemCount >= 40) page + 1 else page
        }

        private fun sectionTypeId(title: String): String? = when {
            title.contains("短劇") || title.contains("短剧") -> "6"
            title.contains("動漫") || title.contains("动漫") -> "3"
            title.contains("連續劇") || title.contains("连续剧") || title.contains("電視劇") ||
                title.contains("电视剧") || title.contains("剧") || title.contains("劇") -> "2"
            title.contains("綜藝") || title.contains("综艺") ||
                title.contains("紀錄") || title.contains("纪录") -> "4"
            title.contains("電影") || title.contains("电影") -> "1"
            else -> null
        }

        // ------------------------------------------------------------------
        // home
        // ------------------------------------------------------------------

        fun parseHomeHtml(html: String): List<Kkys20HomeSection> {
            val doc = Jsoup.parse(html)
            val sections = mutableListOf<Kkys20HomeSection>()
            for (box in doc.select("div.section-box.fs-margin-section")) {
                val title = cleanNodeText(box.selectFirst("div.section-header-title"))
                if (title.isEmpty()) continue
                val items = parseVItemCards(box)
                if (items.isEmpty()) continue
                sections.add(Kkys20HomeSection(title, sectionTypeId(title), items))
            }
            return sections
        }

        // ------------------------------------------------------------------
        // category / search
        // ------------------------------------------------------------------

        fun parseFilterGroups(html: String): List<Kkys20FilterGroup> =
            parseFilterGroups(Jsoup.parse(html))

        fun parseFilterGroups(doc: org.jsoup.nodes.Document): List<Kkys20FilterGroup> {
            val groups = mutableListOf<Kkys20FilterGroup>()
            for (row in doc.select("div.filter-box div.filter-row")) {
                val rawTitle = cleanNodeText(row.selectFirst("div.filter-row-side"))
                    .replace(":", "")
                    .replace("：", "")
                    .trim()
                val (key, title, slot) = when (rawTitle) {
                    "类型", "類型" -> Triple("class", "類型", 1)
                    "地区", "地區" -> Triple("area", "地區", 2)
                    "语言", "語言" -> Triple("lang", "語言", 3)
                    "年份" -> Triple("year", "年份", 4)
                    else -> Triple("", "", -1)
                }
                if (slot < 0) continue
                val options = mutableListOf<Kkys20FilterOption>()
                val seen = HashSet<String>()
                for (a in row.select("div.filter-row-main a")) {
                    val rawLabel = cleanNodeText(a)
                    if (rawLabel.isEmpty()) continue
                    val href = a.attr("href").trim()
                    var value = ""
                    if (href.isNotEmpty()) {
                        val slug = href
                            .replace(Regex("^https?://[^/]+", RegexOption.IGNORE_CASE), "")
                            .removePrefix("/")
                            .removePrefix("show/")
                            .removeSuffix(".html")
                        val parts = slug.split("-")
                        if (parts.size >= 7) {
                            val rawSeg = parts[slot]
                            value = runCatching {
                                URLDecoder.decode(rawSeg.replace("+", "%2B"), "UTF-8")
                            }.getOrDefault(rawSeg).trim()
                        }
                    }
                    val label = if (value.isEmpty() && rawLabel in setOf("类型", "類型", "地区", "地區", "语言", "語言", "年份")) {
                        "全部"
                    } else {
                        rawLabel
                    }
                    if (!seen.add(value)) continue
                    options.add(Kkys20FilterOption(label, value))
                }
                if (options.isNotEmpty()) {
                    groups.add(Kkys20FilterGroup(title, key, options))
                }
            }
            return groups
        }

        fun parseCategoryHtml(html: String, currentPage: Int = 1): Kkys20PageResult {
            val doc = Jsoup.parse(html)
            val items = parseVItemCards(doc)
            return Kkys20PageResult(
                items = items,
                currentPage = currentPage,
                totalPages = computeTotalPages(items.size, currentPage, doc),
                filterGroups = parseFilterGroups(doc)
            )
        }

        fun parseSearchHtml(html: String, currentPage: Int = 1): Kkys20PageResult {
            val doc = Jsoup.parse(html)
            val items = mutableListOf<Kkys20VodItem>()
            val seen = HashSet<String>()
            for (card in doc.select("a.search-result-item")) {
                val href = card.attr("href")
                val id = DETAIL_ID_RE.find(href)?.groupValues?.get(1) ?: continue
                if (id.isEmpty() || !seen.add(id)) continue

                val title = cleanNodeText(card.selectFirst("div.title"))
                if (title.isEmpty()) continue

                val posterRaw = card.select("[data-original]")
                    .map { it.attr("data-original") }
                    .firstOrNull { it.isNotBlank() && !it.contains("logo_placeholder") }
                    .orEmpty()
                val headerDiv = card.selectFirst("div.search-result-item-header")
                val category = cleanNodeText(headerDiv?.selectFirst("div"))
                val score = Regex("""豆瓣[:：]?\s*[\d.]+分""").find(card.text())
                    ?.value?.trim().orEmpty()

                items.add(
                    Kkys20VodItem(
                        id = id,
                        title = title,
                        detailUrl = "$BASE_URL/detail/$id.html",
                        posterUrl = resolveAbsoluteUrl(posterRaw),
                        score = score,
                        categoryName = category,
                        remarks = category
                    )
                )
            }
            return Kkys20PageResult(
                items = items,
                currentPage = currentPage,
                totalPages = computeTotalPages(items.size, currentPage),
                filterGroups = emptyList()
            )
        }

        /** JS `extractKkys20SearchToken` — <input name="t" value="…">. */
        fun extractSearchToken(html: String): String =
            Regex("""name="t"\s+value="([^"]+)"""").find(html)?.groupValues?.get(1).orEmpty()

        // ------------------------------------------------------------------
        // detail
        // ------------------------------------------------------------------

        fun parseDetailHtml(html: String, fallbackId: String): Kkys20VodDetail {
            val cleanId = extractVodId(fallbackId)
            val doc = Jsoup.parse(html)

            // Title: .detail-title mixes obfuscated-domain <strong>s with the real
            // title — prefer a strong containing CJK and not looking like a domain.
            var title = ""
            val titleBox = doc.selectFirst("div.detail-title")
            if (titleBox != null) {
                val strongs = titleBox.select("strong").map { cleanNodeText(it) }
                title = strongs.firstOrNull {
                    it.isNotEmpty() &&
                        Regex("""[\u4e00-\u9fff]""").containsMatchIn(it) &&
                        !Regex("""kys|kkys|\.com""", RegexOption.IGNORE_CASE).containsMatchIn(it)
                }.orEmpty()
                if (title.isEmpty()) {
                    title = strongs.firstOrNull {
                        it.isNotEmpty() &&
                            !Regex("""kys|kkys|\.com""", RegexOption.IGNORE_CASE).containsMatchIn(it)
                    }.orEmpty()
                }
            }
            if (title.isEmpty()) {
                val rawTitle = doc.title()
                title = cleanText(rawTitle.substringBefore("-")).ifEmpty { "影片 $cleanId" }
            }

            val posterImg = doc.selectFirst("div.detail-pic img[data-original]")
                ?: doc.selectFirst("div.detail-pic img")
            val posterRaw = posterImg?.attr("data-original").orEmpty()
                .ifEmpty { posterImg?.attr("src").orEmpty() }
            val posterUrl = resolveAbsoluteUrl(posterRaw)

            val tags = doc.select("a.detail-tags-item, .detail-tags-item")
                .map { cleanNodeText(it) }
                .filter { it.isNotEmpty() }
            val year = tags.firstOrNull { Regex("""^(?:19|20)\d{2}$""").matches(it) }.orEmpty()
            val region = tags.firstOrNull {
                it != year && !Regex("""^(?:19|20)\d{2}$""").matches(it)
            }.orEmpty()

            val overview = cleanNodeText(doc.selectFirst("div.detail-desc"))

            val info = LinkedHashMap<String, String>()
            for (row in doc.select("div.detail-info-row")) {
                val key = cleanNodeText(row.selectFirst("div.detail-info-row-side"))
                    .replace(":", "")
                    .replace("：", "")
                if (key.isEmpty() || info.containsKey(key)) continue
                info[key] = cleanNodeText(row.selectFirst("div.detail-info-row-main"))
            }
            val director = info["导演"] ?: info["導演"].orEmpty()
            val actors = info["演员"] ?: info["演員"].orEmpty()
            val category = info["类型"] ?: info["類型"].orEmpty()
            val status = info["备注"] ?: info["備註"].orEmpty()

            // Source tabs and episode lists are two parallel arrays; zip by index.
            val sources = doc.select("a.source-item").map { a ->
                val label = cleanNodeText(a.selectFirst(".source-item-label"))
                val sublabel = cleanNodeText(a.selectFirst(".source-item-sublabel"))
                label to sublabel
            }
            val playHrefRe = Regex("""/play/([^"]+?)\.html""")
            val lists = doc.select("div.episode-list")
                .map { block ->
                    block.select("a.episode-item, a[href*='/play/']").mapNotNull { a ->
                        val path = playHrefRe.find(a.attr("href"))?.groupValues?.get(1) ?: return@mapNotNull null
                        val label = cleanNodeText(a.selectFirst("span"))
                            .ifEmpty { cleanNodeText(a) }
                        Kkys20EpisodeLink(label = label, playPath = path, vodId = extractVodId(path))
                    }
                }
                .filter { it.isNotEmpty() }

            val sourceGroups = mutableListOf<Kkys20SourceGroup>()
            val n = minOf(sources.size, lists.size)
            for (i in 0 until n) {
                val (label, sublabel) = sources[i]
                sourceGroups.add(
                    Kkys20SourceGroup(
                        name = label.ifEmpty { "線路 ${i + 1}" },
                        subtitle = sublabel,
                        episodes = lists[i]
                    )
                )
            }

            var relatedItems = emptyList<Kkys20VodItem>()
            for (box in doc.select("div.section-box")) {
                val secTitle = cleanNodeText(box.selectFirst("div.section-header-title"))
                if (!(secTitle.contains("推荐") ||
                        secTitle.contains("推薦") ||
                        secTitle.contains("相关") ||
                        secTitle.contains("相關") ||
                        secTitle.contains("猜你"))
                ) {
                    continue
                }
                val candidates = parseVItemCards(box)
                    .filter { it.id != cleanId }
                    .take(12)
                if (candidates.isNotEmpty()) {
                    relatedItems = candidates
                    break
                }
            }

            return Kkys20VodDetail(
                id = cleanId,
                title = title,
                posterUrl = posterUrl,
                score = "",
                categoryName = category,
                region = region,
                year = year,
                updatedAt = "",
                actors = actors,
                director = director,
                overview = overview,
                status = status,
                sourceGroups = sourceGroups,
                relatedTitle = if (relatedItems.isNotEmpty()) "好片推薦" else "",
                relatedItems = relatedItems
            )
        }

        // ------------------------------------------------------------------
        // play
        // ------------------------------------------------------------------

        /**
         * Extracts the direct stream url embedded in a /play/ page.
         * Returns "" when the line is APP-only (`src: ""`).
         */
        fun parsePlayStreamUrl(html: String): String {
            val m = Regex("""const playSource\s*=\s*\{\s*src:\s*"([^"]*)"""").find(html)
                ?: return ""
            val raw = Jsoup.parse(m.groupValues[1]).text().trim()
            if (raw.isEmpty()) return ""
            return resolveAbsoluteUrl(raw)
        }

        /** The default 4K line is APP-only, so this signals "switch line". */
        fun isAppOnlyPlayHtml(html: String): Boolean = parsePlayStreamUrl(html).isEmpty()
    }

    // ----------------------------------------------------------------------
    // network
    // ----------------------------------------------------------------------

    private suspend fun fetchHtml(url: String, referer: String = "$BASE_URL/"): String {
        val headers = defaultHeaders + ("Referer" to referer)
        val (code, body) = HttpClientProvider.getString(url, headers, timeoutSec = 15L)
        if (code != 200) throw HttpStatusException(code, "Kkys20 HTTP $code")
        return body
    }

    suspend fun fetchHome(): List<Kkys20HomeSection> {
        var lastErr: Throwable? = null
        try {
            val body = fetchHtml("$BASE_URL/")
            val secs = parseHomeHtml(body)
            if (secs.isNotEmpty()) return secs
        } catch (t: Throwable) {
            lastErr = t
        }
        val fallback = mutableListOf<Kkys20HomeSection>()
        for ((title, tid) in listOf("今日更新" to "new", "近期熱門電影" to "1", "近期熱門劇集" to "2")) {
            val page = runCatching { fetchCategory(tid, 1) }.getOrNull()
            if (page != null && page.items.isNotEmpty()) {
                fallback.add(Kkys20HomeSection(title, tid, page.items.take(18)))
            }
        }
        if (fallback.isNotEmpty()) return fallback
        if (lastErr != null) throw lastErr
        return emptyList()
    }

    suspend fun fetchCategory(
        typeId: String,
        page: Int = 1,
        filter: Kkys20FilterState = Kkys20FilterState()
    ): Kkys20PageResult {
        val body = fetchHtml(categoryUrl(typeId, page, filter))
        return parseCategoryHtml(body, page)
    }

    suspend fun search(query: String, page: Int = 1): Kkys20PageResult {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return Kkys20PageResult(emptyList(), page, 1)
        // Search requires the per-session `t` token; scrape it from a listing page.
        val tokenPage = fetchHtml("$BASE_URL/channel/1.html")
        val token = extractSearchToken(tokenPage)
        val body = fetchHtml(searchUrl(trimmed, page, token))
        return parseSearchHtml(body, page)
    }

    suspend fun fetchDetail(idOrUrl: String): Kkys20VodDetail {
        val id = extractVodId(idOrUrl)
        val body = fetchHtml(detailUrl(id))
        return parseDetailHtml(body, id)
    }

    /** Returns null when the line is APP-only (no embedded stream). */
    suspend fun fetchPlayStreamUrl(playPathOrUrl: String): String? {
        val vodId = extractVodId(playPathOrUrl)
        val referer = if (vodId.isNotEmpty()) detailUrl(vodId) else "$BASE_URL/"
        val body = fetchHtml(playUrl(playPathOrUrl), referer)
        return parsePlayStreamUrl(body).ifEmpty { null }
    }

    /**
     * Resolves a directly playable stream. When the requested line is APP-only
     * (the default "4K" line embeds `src: ""`) this immediately walks the other
     * source lines of the same vod and returns the first real m3u8, so playback
     * never stalls on an empty source.
     */
    suspend fun resolvePlayableStream(playPathOrUrl: String, maxExtraAttempts: Int = 4): String? {
        val direct = runCatching { fetchPlayStreamUrl(playPathOrUrl) }.getOrNull()
        if (!direct.isNullOrEmpty()) return direct

        val vodId = extractVodId(playPathOrUrl)
        if (vodId.isEmpty()) return null
        val detail = runCatching { fetchDetail(vodId) }.getOrNull() ?: return null
        if (detail.sourceGroups.isEmpty()) return null

        val wanted = normalizePlayPath(playPathOrUrl, vodId)
        var wantedIdx = 0
        for (g in detail.sourceGroups) {
            for ((i, ep) in g.episodes.withIndex()) {
                if (ep.playPath == wanted) {
                    wantedIdx = i
                    break
                }
            }
        }

        var attempts = 0
        for (g in detail.sourceGroups) {
            val candidates = if (wantedIdx > 0) listOf(wantedIdx, 0) else listOf(0)
            for (idx in candidates.distinct()) {
                val ep = g.episodes.getOrNull(idx) ?: continue
                if (ep.playPath == wanted) continue
                if (attempts >= maxExtraAttempts) return null
                attempts++
                val s = runCatching { fetchPlayStreamUrl(ep.playPath) }.getOrNull()
                if (!s.isNullOrEmpty()) return s
            }
        }
        return null
    }
}
