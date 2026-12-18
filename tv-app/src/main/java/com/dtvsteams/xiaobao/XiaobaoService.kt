package com.dtvsteams.xiaobao

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.HttpStatusException
import com.dtvsteams.duboku.DubokuService
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder

class XiaobaoService {
    companion object {
        const val BASE_URL = "https://ibaotv.com"
        private const val LEGACY_BASE_URL = "https://www.xiaobaotv.tv"
        private const val VOD_URL = "$BASE_URL/index.php/vod"
        private val currentDetail = Regex("""/vod/detail/id/(\d+)\.html""")
        private val legacyDetail = Regex("""/movie/detail/(\d+)\.html""")
        private val currentPlay = Regex("""/vod/play/id/(\d+)/sid/(\d+)/nid/(\d+)\.html""")
        private val legacyPlay = Regex("""/movie/play/(\d+)-(\d+)-(\d+)\.html""")
        private val currentType = Regex("""/vod/(?:type|show)/(?:[^/]+/)*?id/(\d+)""")
        private val legacyType = Regex("""/movie/(?:type|show)/(\d+)""")

        val defaultHeaders: Map<String, String> = mapOf(
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA,
            "Accept" to "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language" to "zh-CN,zh;q=0.9,en-US;q=0.8,en;q=0.7",
            "Referer" to "$BASE_URL/"
        )

        private fun encodeSeg(v: String): String = URLEncoder.encode(v.trim(), "UTF-8").replace("+", "%20")

        fun categoryUrl(
            typeId: Int,
            page: Int = 1,
            filter: XiaobaoFilterState = XiaobaoFilterState()
        ): String {
            val safePage = page.coerceAtLeast(1)
            val effectiveId = filter.subType.trim().ifEmpty { typeId.toString() }
            val categoryId = if (effectiveId == "202") "34" else effectiveId
            val segments = mutableListOf("$VOD_URL/show/id/$categoryId")
            if (filter.area.trim().isNotEmpty()) segments.add("area/${encodeSeg(filter.area)}")
            if (filter.year.trim().isNotEmpty()) segments.add("year/${encodeSeg(filter.year)}")
            if (filter.letter.trim().isNotEmpty()) segments.add("letter/${encodeSeg(filter.letter)}")
            if (filter.bySlug != "time") segments.add("by/${filter.bySlug}")
            if (safePage > 1) segments.add("page/$safePage")
            return "${segments.joinToString("/")}.html"
        }

        fun searchUrl(query: String, page: Int = 1): String {
            val trimmed = query.trim()
            return if (page <= 1) {
                "$VOD_URL/search.html?wd=${URLEncoder.encode(trimmed, "UTF-8")}"
            } else {
                "$VOD_URL/search/page/$page/wd/${encodeSeg(trimmed)}.html"
            }
        }

        fun recentUpdatesUrl(): String = "$BASE_URL/index.php/label/new.html"

        fun detailUrl(idOrPath: String): String {
            val trimmed = idOrPath.trim()
            if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed
            if (legacyDetail.containsMatchIn(trimmed)) return "$LEGACY_BASE_URL$trimmed"
            if (trimmed.startsWith("/")) return "$BASE_URL$trimmed"
            val id = extractVodId(trimmed)
            val currentId = Regex("""^ibao_(\d+)$""").matchEntire(id)?.groupValues?.get(1)
            if (currentId != null) return "$VOD_URL/detail/id/$currentId.html"
            return "$LEGACY_BASE_URL/movie/detail/$id.html"
        }

        fun playUrl(pathOrUrl: String): String {
            val trimmed = pathOrUrl.trim()
            if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed
            if (legacyPlay.containsMatchIn(trimmed)) return "$LEGACY_BASE_URL$trimmed"
            if (trimmed.startsWith("/")) return "$BASE_URL$trimmed"
            return "$LEGACY_BASE_URL/movie/play/$trimmed.html"
        }

        fun extractVodId(input: String): String {
            val trimmed = input.trim()
            val current = currentDetail.find(trimmed) ?: currentPlay.find(trimmed)
            // The catalogs assign different numeric IDs to titles.
            if (current != null) return "ibao_${current.groupValues[1]}"
            val legacy = legacyDetail.find(trimmed) ?: legacyPlay.find(trimmed)
            return legacy?.groupValues?.get(1) ?: trimmed.removePrefix("xbtv_")
        }

        fun isPortalUrl(url: String): Boolean =
            when (runCatching { URI(url).host?.lowercase() }.getOrNull()) {
                "ibaotv.com", "www.ibaotv.com", "xiaobaotv.tv", "www.xiaobaotv.tv" -> true
                else -> false
            }

        fun isPlayUrl(url: String): Boolean =
            isPortalUrl(url) && (currentPlay.containsMatchIn(url) || legacyPlay.containsMatchIn(url))

        private fun isDetailPath(href: String): Boolean =
            currentDetail.containsMatchIn(href) || legacyDetail.containsMatchIn(href)

        private fun extractTypeId(href: String): String? =
            (currentType.find(href) ?: legacyType.find(href))?.groupValues?.get(1)

        fun resolveAbsoluteUrl(raw: String): String {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return ""
            if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed
            if (trimmed.startsWith("//")) return "https:$trimmed"
            if (trimmed.startsWith("/")) return "$BASE_URL$trimmed"
            return "$BASE_URL/$trimmed"
        }

        fun parseHomeHtml(html: String): List<XiaobaoHomeSection> {
            val doc = Jsoup.parse(html)
            val sections = mutableListOf<XiaobaoHomeSection>()
            for (panel in doc.select(".myui-panel")) {
                val heading = panel.selectFirst(".myui-panel__head h3.title") ?: continue
                val sectionTitle = heading.text().replace(Regex("""\s+"""), " ").trim()
                if (sectionTitle.isEmpty() || sectionTitle == "友情链接") continue
                val moreHref = panel.selectFirst(".myui-panel__head a.more")?.attr("href") ?: ""
                val typeId = extractTypeId(moreHref)?.toIntOrNull()
                val items = parseVodListNodes(panel.select("ul.myui-vodlist li"))
                if (items.isNotEmpty()) sections.add(XiaobaoHomeSection(sectionTitle, typeId, items))
            }
            return sections
        }

        fun parseRecentUpdatesHtml(html: String): List<XiaobaoHomeSection> {
            val doc = Jsoup.parse(html)
            val sections = mutableListOf<XiaobaoHomeSection>()
            for (head in doc.select(".myui-panel_hd")) {
                val title = head.selectFirst("h3.title")?.text()?.replace(Regex("""\s+"""), " ")?.trim().orEmpty()
                if (title.isEmpty()) continue
                val moreHref = head.selectFirst("a.more")?.attr("href") ?: ""
                val typeId = extractTypeId(moreHref)?.toIntOrNull()
                val body = head.parent()?.selectFirst(".myui-panel_bd") ?: continue

                val items = mutableListOf<XiaobaoVodItem>()
                val seenIds = hashSetOf<String>()
                for (li in body.select("ul.myui-vodlist__media li")) {
                    val thumb = li.selectFirst("a.myui-vodlist__thumb")
                    val titleAnchor = li.selectFirst("h4.title a") ?: thumb ?: continue
                    val href = titleAnchor.attr("href").trim().ifEmpty { thumb?.attr("href")?.trim().orEmpty() }
                    if (!isDetailPath(href)) continue
                    val id = extractVodId(href)
                    if (!seenIds.add(id)) continue
                    val itemTitle = titleAnchor.text().trim().ifEmpty { thumb?.attr("title")?.trim().orEmpty() }
                    if (itemTitle.isEmpty()) continue

                    var actors = ""
                    var categoryName = ""
                    var region = ""
                    for (p in li.select(".detail p, p")) {
                        val text = p.text().replace(Regex("""\s+"""), " ").trim()
                        if (text.startsWith("主演：")) {
                            actors = text.substring(3).trim()
                        } else if (text.contains("类型：") || text.contains("分类：")) {
                            categoryName = Regex("""(?:类型|分类)：\s*([^，\s]+)""").find(text)?.groupValues?.get(1)?.trim() ?: categoryName
                            region = Regex("""地区：\s*(\S+)""").find(text)?.groupValues?.get(1)?.trim() ?: region
                        }
                    }
                    items.add(
                        XiaobaoVodItem(
                            id = id,
                            title = itemTitle,
                            detailUrl = detailUrl(href),
                            posterUrl = extractPoster(thumb),
                            score = li.selectFirst("span.pic-tag span.tag")?.text()?.trim().orEmpty(),
                            status = li.selectFirst("span.pic-text")?.text()?.trim().orEmpty(),
                            actors = actors,
                            categoryName = categoryName,
                            region = region
                        )
                    )
                }
                if (items.isNotEmpty()) sections.add(XiaobaoHomeSection(title, typeId, items))
            }
            return sections
        }

        fun parseCategoryHtml(html: String, currentPage: Int = 1): XiaobaoPageResult {
            val doc = Jsoup.parse(html)
            val items = parseVodListNodes(doc.select("ul.myui-vodlist li"))
            val filterGroups = parseFilterGroups(doc)
            val (cur, total) = parsePagination(doc, currentPage)
            return XiaobaoPageResult(items, cur, total, filterGroups)
        }

        private fun parseVodListNodes(nodes: List<Element>): List<XiaobaoVodItem> {
            val items = mutableListOf<XiaobaoVodItem>()
            val seenIds = hashSetOf<String>()
            for (li in nodes) {
                val thumb = li.selectFirst("a.myui-vodlist__thumb")
                val titleAnchor = li.selectFirst("h4.title a") ?: thumb ?: continue
                val href = titleAnchor.attr("href").trim().ifEmpty { thumb?.attr("href")?.trim().orEmpty() }
                if (!isDetailPath(href)) continue
                val id = extractVodId(href)
                if (!seenIds.add(id)) continue
                val rawTitle = titleAnchor.attr("title").trim().ifEmpty { titleAnchor.text().trim() }
                if (rawTitle.isEmpty()) continue
                val rawActors = li.selectFirst("p.text")?.text()?.replace(Regex("""\s+"""), " ")?.trim().orEmpty()
                val actors = if (rawActors.startsWith("主演：")) rawActors.substring(3).trim() else rawActors
                items.add(
                    XiaobaoVodItem(
                        id = id,
                        title = rawTitle,
                        detailUrl = detailUrl(href),
                        posterUrl = extractPoster(thumb),
                        score = li.selectFirst("span.pic-tag span.tag")?.text()?.trim().orEmpty(),
                        status = li.selectFirst("span.pic-text")?.text()?.trim().orEmpty(),
                        actors = actors
                    )
                )
            }
            return items
        }

        private fun parseFilterGroups(doc: Document): List<XiaobaoFilterGroup> {
            val groups = mutableListOf<XiaobaoFilterGroup>()
            for (ul in doc.select("ul.myui-screen__list")) {
                val anchors = ul.select("li a")
                if (anchors.size < 2) continue
                val groupTitle = anchors.first()!!.text().trim()
                val key = when (groupTitle) {
                    "类型" -> "type"
                    "地区" -> "area"
                    "年份" -> "year"
                    "字母" -> "letter"
                    "排序" -> "by"
                    else -> continue
                }
                val options = mutableListOf<XiaobaoFilterOption>()
                for (i in 1 until anchors.size) {
                    val a = anchors[i]
                    val label = a.text().trim()
                    val href = a.attr("href").trim()
                    if (label.isEmpty() || href.isEmpty()) continue
                    if (label == "全部" || label == "时间") {
                        options.add(XiaobaoFilterOption(label, ""))
                    } else {
                        val valStr = extractFilterValueFromHref(href, key) ?: label
                        options.add(XiaobaoFilterOption(label, valStr))
                    }
                }
                if (options.isNotEmpty()) groups.add(XiaobaoFilterGroup(groupTitle, key, options))
            }
            return groups
        }

        private fun extractFilterValueFromHref(href: String, key: String): String? {
            if (key == "type") {
                return extractTypeId(href)
            }
            val raw = Regex("""/$key/([^/]+?)(?:/|\.html)""").find(href)?.groupValues?.get(1) ?: return null
            return runCatching { URLDecoder.decode(raw, "UTF-8") }.getOrDefault(raw)
        }

        fun parseSearchHtml(html: String, currentPage: Int = 1): XiaobaoPageResult {
            val doc = Jsoup.parse(html)
            val items = mutableListOf<XiaobaoVodItem>()
            val seenIds = hashSetOf<String>()
            for (li in doc.select("ul.myui-vodlist__media li")) {
                val thumb = li.selectFirst("a.myui-vodlist__thumb")
                val titleAnchor = li.selectFirst("h4.title a") ?: thumb ?: continue
                val href = titleAnchor.attr("href").trim().ifEmpty { thumb?.attr("href")?.trim().orEmpty() }
                if (!isDetailPath(href)) continue
                val id = extractVodId(href)
                if (!seenIds.add(id)) continue
                val rawTitle = titleAnchor.text().trim().ifEmpty { thumb?.attr("title")?.trim().orEmpty() }
                if (rawTitle.isEmpty()) continue

                var director = ""
                var actors = ""
                var categoryName = ""
                var region = ""
                var year = ""
                var overview = ""
                for (p in li.select("div.detail p")) {
                    val text = p.text().replace(Regex("""\s+"""), " ").trim()
                    when {
                        text.startsWith("导演：") -> director = text.substring(3).trim()
                        text.startsWith("主演：") -> actors = text.substring(3).trim()
                        text.startsWith("简介：") -> overview = text.substring(3).replace(Regex("""详情\s*>?\s*$"""), "").trim()
                        text.contains("分类：") -> {
                            categoryName = Regex("""分类：\s*([^\s地区年份]+)""").find(text)?.groupValues?.get(1)?.trim() ?: categoryName
                            region = Regex("""地区：\s*([^\s年份]+)""").find(text)?.groupValues?.get(1)?.trim() ?: region
                            year = Regex("""年份：\s*(\S+)""").find(text)?.groupValues?.get(1)?.trim() ?: year
                        }
                    }
                }
                items.add(
                    XiaobaoVodItem(
                        id = id,
                        title = rawTitle,
                        detailUrl = detailUrl(href),
                        posterUrl = extractPoster(thumb),
                        score = li.selectFirst("span.tag")?.text()?.trim().orEmpty(),
                        status = li.selectFirst("span.pic-text")?.text()?.trim().orEmpty(),
                        actors = actors,
                        director = director,
                        categoryName = categoryName,
                        region = region,
                        year = year,
                        overview = overview
                    )
                )
            }
            val (cur, total) = parsePagination(doc, currentPage)
            return XiaobaoPageResult(items, cur, total)
        }

        fun parseDetailHtml(html: String, fallbackId: String): XiaobaoVodDetail {
            val doc = Jsoup.parse(html)
            val detailRoot = doc.selectFirst("div.myui-content__detail")
            val thumbRoot = doc.selectFirst("div.myui-content__thumb")

            val title = detailRoot?.selectFirst("h1.title")?.text()?.trim()
                ?: doc.selectFirst("h1.title")?.text()?.trim()
                ?: "未知影片"

            val thumbImg = thumbRoot?.selectFirst("img")
            val thumbAnchor = thumbRoot?.selectFirst("a.myui-vodlist__thumb")
            val posterUrl = extractPoster(thumbImg).ifEmpty { extractPoster(thumbAnchor) }
            val score = detailRoot?.selectFirst("span.branch")?.text()?.trim().orEmpty()

            var categoryName = ""
            var region = ""
            var year = ""
            var updatedAt = ""
            var actors = ""
            var director = ""
            var shortOverview = ""

            detailRoot?.select("p.data")?.forEach { p ->
                val text = p.text().replace(Regex("""\s+"""), " ").trim()
                when {
                    text.contains("分类：") -> {
                        categoryName = Regex("""分类：\s*([^\s地区年份]+)""").find(text)?.groupValues?.get(1)?.trim() ?: categoryName
                        region = Regex("""地区：\s*(.+?)(?=\s+年份：|$)""").find(text)?.groupValues?.get(1)?.trim() ?: region
                        year = Regex("""年份：\s*(\S+)""").find(text)?.groupValues?.get(1)?.trim() ?: year
                    }
                    text.startsWith("更新：") -> updatedAt = text.substring(3).trim()
                    text.startsWith("主演：") -> actors = text.substring(3).trim()
                    text.startsWith("导演：") -> director = text.substring(3).trim()
                    text.startsWith("简介：") -> shortOverview = text.substring(3).replace(Regex("""详情\s*>?\s*$"""), "").trim()
                }
            }
            val fullDesc = doc.selectFirst("#desc .data")?.text()?.trim()
                ?: doc.selectFirst("#desc .sketch")?.text()?.trim()
                ?: shortOverview

            val sourceGroups = mutableListOf<XiaobaoSourceGroup>()
            val seenPlaySets = hashSetOf<String>()
            for (panel in doc.select(".myui-panel, .myui-panel-box")) {
                val lists = panel.select("ul.myui-content__list")
                if (lists.isEmpty()) continue
                val heading = panel.selectFirst(".myui-panel__head h3.title")?.text()?.replace(Regex("""\s+"""), " ")?.trim().orEmpty()
                for (list in lists) {
                    val eps = parseEpisodeList(list.select("li a"))
                    if (eps.isEmpty()) continue
                    val sig = eps.joinToString(",") { it.playPath }
                    if (!seenPlaySets.add(sig)) continue
                    sourceGroups.add(XiaobaoSourceGroup(heading.ifEmpty { "播放線路 ${sourceGroups.size + 1}" }, eps))
                }
            }
            if (sourceGroups.isEmpty()) {
                doc.select("ul.myui-content__list").forEach { list ->
                    val eps = parseEpisodeList(list.select("li a"))
                    if (eps.isNotEmpty()) sourceGroups.add(XiaobaoSourceGroup("播放線路 ${sourceGroups.size + 1}", eps))
                }
            }

            val (relatedTitle, relatedItems) = parseDetailRelatedPanel(doc, fallbackId)

            return XiaobaoVodDetail(
                id = fallbackId,
                title = title,
                posterUrl = posterUrl,
                score = score,
                categoryName = categoryName,
                region = region,
                year = year,
                updatedAt = updatedAt,
                actors = actors,
                director = director,
                overview = fullDesc.ifEmpty { shortOverview },
                sourceGroups = sourceGroups,
                relatedTitle = relatedTitle,
                relatedItems = relatedItems
            )
        }

        private fun parseEpisodeList(anchors: List<Element>): List<XiaobaoEpisodeLink> {
            val episodes = mutableListOf<XiaobaoEpisodeLink>()
            val seen = hashSetOf<String>()
            for (a in anchors) {
                val href = a.attr("href").trim()
                val label = a.text().trim()
                if (href.isEmpty() || label.isEmpty()) continue
                val m = currentPlay.find(href) ?: legacyPlay.find(href)
                if (m != null && seen.add(href)) {
                    episodes.add(XiaobaoEpisodeLink(label, href, m.groupValues[2], m.groupValues[3]))
                }
            }
            return episodes
        }

        private fun parseDetailRelatedPanel(doc: Document, currentId: String): Pair<String, List<XiaobaoVodItem>> {
            for (box in doc.select(".myui-panel-box, .myui-panel")) {
                val heading = box.selectFirst(".myui-panel__head h3.title")?.text()?.replace(Regex("""\s+"""), " ")?.trim().orEmpty()
                if (heading.isEmpty() || heading == "剧情简介" || heading == "影片评论" || box.selectFirst("ul.myui-content__list") != null) continue
                val items = mutableListOf<XiaobaoVodItem>()
                val seen = hashSetOf(currentId)
                for (card in parseVodListNodes(box.select("ul.myui-vodlist li, ul.myui-vodlist__bd li"))) {
                    if (seen.add(card.id)) items.add(card)
                }
                if (items.isNotEmpty()) return heading to items
            }
            return "" to emptyList()
        }

        fun parsePlayStreamUrl(html: String): String? {
            val match = Regex("""var\s+player_(?:aaaa|data)\s*=\s*(\{[\s\S]*?\})\s*;?\s*</script>""").find(html)
                ?: Regex("""var\s+player_(?:aaaa|data)\s*=\s*(\{[^\n\r]+\})""").find(html)
                ?: return null
            return try {
                val decoded = JSONObject(match.groupValues[1])
                val rawUrl = decoded.optString("url", "")
                if (rawUrl.isEmpty()) return null
                val encrypt = decoded.opt("encrypt")?.toString()?.toIntOrNull() ?: 0
                DubokuService.decodePlayerUrl(rawUrl, encrypt).ifEmpty { null }
            } catch (_: Throwable) {
                null
            }
        }

        private fun extractPoster(el: Element?): String {
            if (el == null) return ""
            val dataOrig = el.attr("data-original").trim()
            if (dataOrig.isNotEmpty() && !dataOrig.contains("loading")) return resolveAbsoluteUrl(dataOrig)
            val src = el.attr("src").trim()
            if (src.isNotEmpty() && !src.contains("loading")) return resolveAbsoluteUrl(src)
            return ""
        }

        private fun parsePagination(doc: Document, currentPage: Int): Pair<Int, Int> {
            var parsedCurrent = currentPage
            var totalPages = currentPage
            val mobileInd = doc.selectFirst("ul.myui-page li.visible-xs a")?.text()?.trim().orEmpty()
            val slashMatch = Regex("""^(\d+)\s*/\s*(\d+)$""").find(mobileInd)
            if (slashMatch != null) {
                parsedCurrent = slashMatch.groupValues[1].toIntOrNull() ?: parsedCurrent
                totalPages = slashMatch.groupValues[2].toIntOrNull() ?: totalPages
            } else {
                for (a in doc.select("ul.myui-page li a")) {
                    Regex("""/page/(\d+)""").find(a.attr("href"))?.groupValues?.get(1)?.toIntOrNull()?.let {
                        if (it > totalPages) totalPages = it
                    }
                }
            }
            if (totalPages < parsedCurrent) totalPages = parsedCurrent
            return parsedCurrent to totalPages
        }
    }

    suspend fun fetchHome(): List<XiaobaoHomeSection> {
        val (code, body) = HttpClientProvider.getString("$BASE_URL/", defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Xiaobao home HTTP $code")
        return parseHomeHtml(body)
    }

    suspend fun fetchRecentUpdates(): List<XiaobaoHomeSection> {
        val (code, body) = HttpClientProvider.getString(recentUpdatesUrl(), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Xiaobao updates HTTP $code")
        return parseRecentUpdatesHtml(body)
    }

    suspend fun fetchCategory(
        typeId: Int,
        page: Int = 1,
        filter: XiaobaoFilterState = XiaobaoFilterState()
    ): XiaobaoPageResult {
        val (code, body) = HttpClientProvider.getString(categoryUrl(typeId, page, filter), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Xiaobao HTTP $code")
        return parseCategoryHtml(body, page)
    }

    suspend fun search(query: String, page: Int = 1): XiaobaoPageResult {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return XiaobaoPageResult(emptyList(), page, 1)
        val (code, body) = HttpClientProvider.getString(searchUrl(trimmed, page), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Xiaobao search HTTP $code")
        return parseSearchHtml(body, page)
    }

    suspend fun fetchDetail(idOrUrl: String): XiaobaoVodDetail {
        val (code, body) = HttpClientProvider.getString(detailUrl(idOrUrl), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Xiaobao detail HTTP $code")
        return parseDetailHtml(body, extractVodId(idOrUrl))
    }

    suspend fun fetchPlayStreamUrl(playPathOrUrl: String): String? {
        val (code, body) = HttpClientProvider.getString(playUrl(playPathOrUrl), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Xiaobao play HTTP $code")
        return parsePlayStreamUrl(body)
    }
}
