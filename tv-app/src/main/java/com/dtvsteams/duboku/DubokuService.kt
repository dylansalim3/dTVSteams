package com.dtvsteams.duboku

import android.util.Base64
import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.HttpStatusException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder

class DubokuService {
    companion object {
        const val BASE_URL = "https://www.dbku.tv"
        const val DBKK_BASE_URL = "https://www.dbkk.cc"

        val defaultHeaders: Map<String, String> = mapOf(
            "User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA,
            "Accept" to "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language" to "zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7",
            "Referer" to "$BASE_URL/"
        )

        private fun headersForUrl(url: String): Map<String, String> =
            if (url.contains("dbkk.cc")) defaultHeaders + ("Referer" to "$DBKK_BASE_URL/") else defaultHeaders

        private fun encodeSeg(v: String): String =
            if (v.trim().isEmpty()) "" else URLEncoder.encode(v.trim(), "UTF-8").replace("+", "%20")

        fun categoryUrl(
            typeId: Int,
            page: Int = 1,
            filter: DubokuFilterState = DubokuFilterState()
        ): String {
            val safePage = page.coerceAtLeast(1)
            return "$BASE_URL/vodshow/$typeId-${encodeSeg(filter.area)}-${encodeSeg(filter.sortBy)}-" +
                "${encodeSeg(filter.subClass)}-${encodeSeg(filter.lang)}-${encodeSeg(filter.letter)}---" +
                "$safePage---${encodeSeg(filter.year)}.html"
        }

        fun searchUrl(query: String, page: Int = 1): String {
            val trimmed = query.trim()
            return if (page <= 1) {
                "$BASE_URL/vodsearch/-------------.html?wd=${URLEncoder.encode(trimmed, "UTF-8")}"
            } else {
                "$BASE_URL/vodsearch/${encodeSeg(trimmed)}----------$page---.html"
            }
        }

        fun dbkkHkCategoryUrl(
            page: Int = 1,
            filter: DubokuFilterState = DubokuFilterState()
        ): String {
            val safePage = page.coerceAtLeast(1)
            val country = if (filter.area == "台湾") "tw" else "hk"
            val params = buildList {
                add("country=$country")
                if (filter.subClass.isNotEmpty()) add("cat=${URLEncoder.encode(filter.subClass, "UTF-8")}")
                if (filter.year.isNotEmpty()) add("year=${URLEncoder.encode(filter.year, "UTF-8")}")
                if (safePage > 1) add("page=$safePage")
            }
            return "$DBKK_BASE_URL/vtype/tv.html?${params.joinToString("&")}"
        }

        fun dbkkSearchUrl(query: String): String =
            "$DBKK_BASE_URL/vodsearch?wd=${URLEncoder.encode(query.trim(), "UTF-8")}"

        fun recentUpdatesUrl(): String = "$BASE_URL/label/new.html"

        fun detailUrl(idOrPath: String): String {
            val trimmed = idOrPath.trim()
            if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed
            if (trimmed.startsWith("/detail/")) return "$DBKK_BASE_URL$trimmed"
            if (trimmed.startsWith("/")) return "$BASE_URL$trimmed"
            val cleanId = extractVodId(trimmed)
            if (cleanId.startsWith("cc_")) return "$DBKK_BASE_URL/detail/${cleanId.substring(3)}"
            return "$BASE_URL/voddetail/$cleanId.html"
        }

        fun playUrl(pathOrUrl: String): String {
            val trimmed = pathOrUrl.trim()
            if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed
            if (trimmed.startsWith("/play/") || trimmed.startsWith("/dbkp/")) return "$DBKK_BASE_URL$trimmed"
            if (trimmed.startsWith("/")) return "$BASE_URL$trimmed"
            return "$BASE_URL/vodplay/$trimmed.html"
        }

        fun extractVodId(input: String): String {
            val trimmed = input.trim()
            Regex("""^dbku_(cc_\d+)$""").find(trimmed)?.let { return it.groupValues[1] }
            Regex("""^(cc_\d+)$""").find(trimmed)?.let { return it.groupValues[1] }
            Regex("""^dbku_(\d+)$""").find(trimmed)?.let { return it.groupValues[1] }
            Regex("""/voddetail/(\d+)\.html""").find(trimmed)?.let { return it.groupValues[1] }
            Regex("""/detail/(\d+)""").find(trimmed)?.let { return "cc_${it.groupValues[1]}" }
            Regex("""/vodplay/(\d+)-\d+-\d+\.html""").find(trimmed)?.let { return it.groupValues[1] }
            Regex("""/(?:play|dbkp)/(\d+)[/-]""").find(trimmed)?.let { return "cc_${it.groupValues[1]}" }
            Regex("""^\d+$""").find(trimmed)?.let { return it.value }
            return trimmed
        }

        fun resolveAbsoluteUrl(raw: String, sourceBaseUrl: String = BASE_URL): String {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return ""
            if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed
            if (trimmed.startsWith("//")) return "https:$trimmed"
            if (trimmed.startsWith("/")) return "$sourceBaseUrl$trimmed"
            return "$sourceBaseUrl/$trimmed"
        }

        private fun normalizeTitleKey(title: String): String =
            title.lowercase().replace(Regex("""[\s·・:：\-—_（）()《》【】\[\]]+"""), "")

        private fun isDetailHref(href: String): Boolean =
            href.contains("/voddetail/") || href.contains("/detail/")

        fun parseHomeHtml(html: String): List<DubokuHomeSection> {
            val doc = Jsoup.parse(html)
            val sections = mutableListOf<DubokuHomeSection>()
            for (panel in doc.select(".myui-panel")) {
                val heading = panel.selectFirst(".myui-panel__head h3.title") ?: continue
                val sectionTitle = heading.text().trim()
                if (sectionTitle.isEmpty()) continue
                val moreHref = panel.selectFirst(".myui-panel__head a.more")?.attr("href") ?: ""
                val typeId = Regex("""/vodtype/(\d+)\.html""").find(moreHref)?.groupValues?.get(1)?.toIntOrNull()
                val items = parseVodListNodes(panel.select("ul.myui-vodlist li"))
                if (items.isNotEmpty()) {
                    sections.add(DubokuHomeSection(sectionTitle, typeId, items))
                }
            }
            return sections
        }

        fun parseRecentUpdatesHtml(html: String): List<DubokuHomeSection> {
            val doc = Jsoup.parse(html)
            val sections = mutableListOf<DubokuHomeSection>()
            for (head in doc.select(".myui-panel_hd")) {
                val title = head.selectFirst("h3.title")?.text()?.trim().orEmpty()
                if (title.isEmpty()) continue
                val moreHref = head.selectFirst("a.more")?.attr("href") ?: ""
                val typeId = Regex("""/vodtype/(\d+)\.html""").find(moreHref)?.groupValues?.get(1)?.toIntOrNull()
                val body = head.parent()?.selectFirst(".myui-panel_bd") ?: continue
                val items = mutableListOf<DubokuVodItem>()
                val seenIds = hashSetOf<String>()
                for (li in body.select("ul.myui-vodlist__media li")) {
                    val thumb = li.selectFirst("a.myui-vodlist__thumb")
                    val titleAnchor = li.selectFirst("h4.title a") ?: thumb ?: continue
                    val href = titleAnchor.attr("href").trim()
                    if (href.isEmpty() || !href.contains("/voddetail/")) continue
                    val id = extractVodId(href)
                    if (!seenIds.add(id)) continue
                    val itemTitle = titleAnchor.text().trim().ifEmpty { thumb?.attr("title")?.trim().orEmpty() }
                    if (itemTitle.isEmpty()) continue

                    var actors = ""
                    var categoryName = ""
                    var region = ""
                    for (p in li.select(".detail p")) {
                        val text = p.text().replace(Regex("""\s+"""), " ").trim()
                        if (text.startsWith("主演：")) {
                            actors = text.substring(3).trim()
                        } else if (text.contains("类型：")) {
                            categoryName = Regex("""类型：\s*([^，\s]+)""").find(text)?.groupValues?.get(1)?.trim() ?: ""
                            region = Regex("""地区：\s*(\S+)""").find(text)?.groupValues?.get(1)?.trim() ?: ""
                        }
                    }
                    items.add(
                        DubokuVodItem(
                            id = id,
                            title = itemTitle,
                            detailUrl = resolveAbsoluteUrl(href),
                            posterUrl = extractPoster(thumb),
                            actors = actors,
                            categoryName = categoryName,
                            region = region
                        )
                    )
                }
                if (items.isNotEmpty()) {
                    sections.add(DubokuHomeSection(title, typeId, items))
                }
            }
            return sections
        }

        fun parseCategoryHtml(
            html: String,
            currentPage: Int = 1,
            sourceBaseUrl: String = BASE_URL
        ): DubokuPageResult {
            val doc = Jsoup.parse(html)
            val items = parseVodListNodes(doc.select("ul.myui-vodlist li"), sourceBaseUrl)
            val filterGroups = parseFilterGroups(doc)
            val (cur, total) = parsePagination(doc, currentPage)
            return DubokuPageResult(items, cur, total, filterGroups)
        }

        private fun parseVodListNodes(nodes: List<Element>, sourceBaseUrl: String = BASE_URL): List<DubokuVodItem> {
            val items = mutableListOf<DubokuVodItem>()
            val seenIds = hashSetOf<String>()
            for (li in nodes) {
                val thumb = li.selectFirst("a.myui-vodlist__thumb")
                val titleAnchor = li.selectFirst("h4.title a") ?: thumb ?: continue
                val href = titleAnchor.attr("href").trim().ifEmpty { thumb?.attr("href")?.trim().orEmpty() }
                if (href.isEmpty() || !isDetailHref(href)) continue
                val id = extractVodId(href)
                if (!seenIds.add(id)) continue

                val rawTitle = titleAnchor.attr("title").trim().ifEmpty { titleAnchor.text().trim() }
                if (rawTitle.isEmpty()) continue

                items.add(
                    DubokuVodItem(
                        id = id,
                        title = rawTitle,
                        detailUrl = resolveAbsoluteUrl(href, sourceBaseUrl),
                        posterUrl = extractPoster(thumb, sourceBaseUrl),
                        score = li.selectFirst("span.pic-tag span.tag")?.text()?.trim().orEmpty(),
                        status = li.selectFirst("span.pic-text")?.text()?.trim().orEmpty(),
                        actors = li.selectFirst("p.text")?.text()?.trim().orEmpty()
                    )
                )
            }
            return items
        }

        private fun parseFilterGroups(doc: Document): List<DubokuFilterGroup> {
            val groups = mutableListOf<DubokuFilterGroup>()
            for (ul in doc.select("ul.myui-screen__list")) {
                val anchors = ul.select("li a")
                if (anchors.isEmpty()) continue
                val groupTitle = anchors.first()!!.text().trim()
                val key = when (groupTitle) {
                    "类型" -> "type"
                    "剧情" -> "class"
                    "地区" -> "area"
                    "年份" -> "year"
                    "语言" -> "lang"
                    "字母" -> "letter"
                    "排序" -> "by"
                    else -> continue
                }
                val options = mutableListOf<DubokuFilterOption>()
                for (i in 1 until anchors.size) {
                    val a = anchors[i]
                    val label = a.text().trim()
                    val href = a.attr("href").trim()
                    if (label.isEmpty() || href.isEmpty()) continue
                    if (key != "type" && (label == "全部" || label == "时间")) {
                        options.add(DubokuFilterOption(label, ""))
                    } else {
                        val valStr = extractFilterValueFromHref(href, key) ?: label
                        options.add(DubokuFilterOption(label, valStr))
                    }
                }
                if (options.isNotEmpty()) {
                    groups.add(DubokuFilterGroup(groupTitle, key, options))
                }
            }
            return groups
        }

        private fun extractFilterValueFromHref(href: String, key: String): String? {
            if (href.contains("/vtype/")) {
                val uri = runCatching { URI(href.replace("&amp;", "&")) }.getOrNull() ?: return null
                val query = uri.rawQuery.orEmpty().split("&").mapNotNull {
                    val idx = it.indexOf('=')
                    if (idx > 0) it.substring(0, idx) to runCatching { URLDecoder.decode(it.substring(idx + 1), "UTF-8") }.getOrDefault("") else null
                }.toMap()
                return when (key) {
                    "area" -> when (query["country"]) {
                        "tw" -> "台湾"
                        "hk" -> "香港"
                        else -> query["country"]
                    }
                    "class" -> query["cat"] ?: ""
                    "year" -> query["year"] ?: ""
                    else -> null
                }
            }
            val match = Regex("""/vodshow/([^/]+)\.html""").find(href) ?: return null
            val parts = match.groupValues[1].split("-")
            if (parts.size < 12) return null
            val idx = when (key) {
                "type" -> 0
                "area" -> 1
                "by" -> 2
                "class" -> 3
                "lang" -> 4
                "letter" -> 5
                "year" -> 11
                else -> -1
            }
            if (idx !in parts.indices) return null
            val raw = parts[idx]
            if (raw.isEmpty()) return ""
            return runCatching { URLDecoder.decode(raw, "UTF-8") }.getOrDefault(raw)
        }

        fun parseSearchHtml(
            html: String,
            currentPage: Int = 1,
            sourceBaseUrl: String = BASE_URL
        ): DubokuPageResult {
            val doc = Jsoup.parse(html)
            val items = mutableListOf<DubokuVodItem>()
            val seenIds = hashSetOf<String>()
            for (li in doc.select("ul.myui-vodlist__media li")) {
                val thumb = li.selectFirst("a.myui-vodlist__thumb")
                val titleAnchor = li.selectFirst("h4.title a") ?: thumb ?: continue
                val href = titleAnchor.attr("href").trim().ifEmpty { thumb?.attr("href")?.trim().orEmpty() }
                if (href.isEmpty() || !isDetailHref(href)) continue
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
                            categoryName = Regex("""分类：\s*([^\s地区年份]+)""").find(text)?.groupValues?.get(1)?.trim() ?: ""
                            region = Regex("""地区：\s*([^\s年份]+)""").find(text)?.groupValues?.get(1)?.trim() ?: ""
                            year = Regex("""年份：\s*(\S+)""").find(text)?.groupValues?.get(1)?.trim() ?: ""
                        }
                    }
                }
                items.add(
                    DubokuVodItem(
                        id = id,
                        title = rawTitle,
                        detailUrl = resolveAbsoluteUrl(href, sourceBaseUrl),
                        posterUrl = extractPoster(thumb, sourceBaseUrl),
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
            return DubokuPageResult(items, cur, total)
        }

        fun parseDetailHtml(
            html: String,
            fallbackId: String,
            sourceBaseUrl: String = BASE_URL
        ): DubokuVodDetail {
            val doc = Jsoup.parse(html)
            val detailRoot = doc.selectFirst("div.myui-content__detail")
            val thumbRoot = doc.selectFirst("div.myui-content__thumb")

            val title = detailRoot?.selectFirst("h1.title")?.text()?.trim()
                ?: doc.selectFirst("h1.title")?.text()?.trim()
                ?: "未知影片"

            val thumbImg = thumbRoot?.selectFirst("img")
            val thumbAnchor = thumbRoot?.selectFirst("a.myui-vodlist__thumb")
            val posterUrl = extractPoster(thumbImg, sourceBaseUrl).ifEmpty { extractPoster(thumbAnchor, sourceBaseUrl) }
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
                        region = Regex("""地区：\s*([^\s年份]+)""").find(text)?.groupValues?.get(1)?.trim() ?: region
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

            val tabNames = hashMapOf<String, String>()
            for (a in doc.select(".nav-tabs li a")) {
                val href = a.attr("href").trim()
                if (href.startsWith("#")) tabNames[href.substring(1)] = a.text().trim()
            }

            val sourceGroups = mutableListOf<DubokuSourceGroup>()
            val panes = doc.select(".tab-content .tab-pane")
            if (panes.isNotEmpty()) {
                panes.forEachIndexed { i, pane ->
                    val paneId = pane.id()
                    val groupName = if (paneId.isNotEmpty() && tabNames.containsKey(paneId)) tabNames[paneId]!! else "播放線路 ${i + 1}"
                    val eps = parseEpisodeList(pane.select(".myui-content__list li a"))
                    if (eps.isNotEmpty()) sourceGroups.add(DubokuSourceGroup(groupName, eps))
                }
            } else {
                doc.select("ul.myui-content__list").forEachIndexed { i, list ->
                    val eps = parseEpisodeList(list.select("li a"))
                    if (eps.isNotEmpty()) sourceGroups.add(DubokuSourceGroup("播放線路 ${i + 1}", eps))
                }
            }

            val (relatedTitle, relatedItems) = parseDetailRelatedPanel(doc, fallbackId, sourceBaseUrl)

            return DubokuVodDetail(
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

        private fun parseDetailRelatedPanel(
            doc: Document,
            currentId: String,
            sourceBaseUrl: String
        ): Pair<String, List<DubokuVodItem>> {
            for (box in doc.select(".myui-panel-box, .myui-panel")) {
                val heading = box.selectFirst(".myui-panel__head h3.title")?.text()?.trim().orEmpty()
                if (heading.isEmpty() || heading == "剧情简介" || heading.contains("视频列表") || heading.contains("网站通知")) continue
                val items = mutableListOf<DubokuVodItem>()
                val seen = hashSetOf(currentId)
                for (card in parseVodListNodes(box.select("ul.myui-vodlist li"), sourceBaseUrl)) {
                    if (seen.add(card.id)) items.add(card)
                }
                for (li in box.select("ul.myui-vodlist__media li")) {
                    val thumb = li.selectFirst("a.myui-vodlist__thumb")
                    val titleAnchor = li.selectFirst("h4.title a") ?: thumb
                    val href = titleAnchor?.attr("href")?.trim().orEmpty()
                    if (href.isEmpty() || !isDetailHref(href)) continue
                    val id = extractVodId(href)
                    if (!seen.add(id)) continue
                    val title = thumb?.attr("title")?.trim()?.ifEmpty { titleAnchor?.text()?.trim().orEmpty() }
                        ?: titleAnchor?.text()?.trim().orEmpty()
                    if (title.isEmpty()) continue
                    items.add(
                        DubokuVodItem(
                            id = id,
                            title = title,
                            detailUrl = resolveAbsoluteUrl(href, sourceBaseUrl),
                            posterUrl = extractPoster(thumb, sourceBaseUrl)
                        )
                    )
                }
                for (a in box.select("ul.myui-vodlist__text li a")) {
                    val href = a.attr("href").trim()
                    if (href.isEmpty() || !isDetailHref(href)) continue
                    val id = extractVodId(href)
                    if (!seen.add(id)) continue
                    val attrTitle = a.attr("title").trim()
                    val badgeText = a.selectFirst("span.badge")?.text()?.trim().orEmpty()
                    val rawText = a.text().trim()
                    val cleanTitle = attrTitle.ifEmpty {
                        if (badgeText.isNotEmpty() && rawText.startsWith(badgeText)) rawText.substring(badgeText.length).trim() else rawText
                    }
                    if (cleanTitle.isEmpty()) continue
                    items.add(DubokuVodItem(id = id, title = cleanTitle, detailUrl = resolveAbsoluteUrl(href, sourceBaseUrl)))
                }
                if (items.isNotEmpty()) return heading to items
            }
            return "" to emptyList()
        }

        private fun parseEpisodeList(anchors: List<Element>): List<DubokuEpisodeLink> {
            val episodes = mutableListOf<DubokuEpisodeLink>()
            val seen = hashSetOf<String>()
            var hasDbkkDescOrder = false
            for (a in anchors) {
                val href = a.attr("href").trim()
                val label = a.text().trim()
                if (href.isEmpty() || label.isEmpty()) continue
                val dbkuMatch = Regex("""/vodplay/\d+-(\d+)-(\d+)\.html""").find(href)
                if (dbkuMatch != null && href.contains("/vodplay/")) {
                    if (!seen.add(href)) continue
                    episodes.add(DubokuEpisodeLink(label, href, dbkuMatch.groupValues[1], dbkuMatch.groupValues[2]))
                    continue
                }
                val dbkkMatch = Regex("""/play/(\d+)-([a-zA-Z0-9_]+)""").find(href)
                if (dbkkMatch != null) {
                    val dbkpPath = "/dbkp/${dbkkMatch.groupValues[1]}/${dbkkMatch.groupValues[2]}"
                    if (!seen.add(dbkpPath)) continue
                    hasDbkkDescOrder = true
                    episodes.add(DubokuEpisodeLink(label, dbkpPath, "1", dbkkMatch.groupValues[2]))
                }
            }
            if (hasDbkkDescOrder && episodes.size > 1) {
                val firstNum = Regex("""(\d+)""").find(episodes.first().label)?.groupValues?.get(1)?.toIntOrNull()
                val lastNum = Regex("""(\d+)""").find(episodes.last().label)?.groupValues?.get(1)?.toIntOrNull()
                if (firstNum != null && lastNum != null && firstNum > lastNum) {
                    return episodes.reversed()
                }
            }
            return episodes
        }

        fun parsePlayerData(html: String): DubokuPlayData? {
            val match = Regex("""var\s+player_data\s*=\s*(\{[\s\S]*?\})\s*;?\s*</script>""").find(html)
                ?: Regex("""var\s+player_data\s*=\s*(\{[^\n\r]+\})""").find(html)
                ?: return null
            return try {
                val decoded = JSONObject(match.groupValues[1])
                val encrypt = decoded.opt("encrypt")?.toString()?.toIntOrNull() ?: 0
                DubokuPlayData(
                    url = decoded.optString("url", ""),
                    urlNext = decoded.optString("url_next", ""),
                    from = decoded.optString("from", ""),
                    encrypt = encrypt,
                    trysee = decoded.optInt("trysee", 0),
                    linkNext = decoded.optString("link_next", ""),
                    linkPre = decoded.optString("link_pre", "")
                )
            } catch (_: Throwable) {
                null
            }
        }

        fun extractDbkpPath(html: String): String? {
            val m = Regex("""/dbkp/\{0\}/\{1\}['"]\.replace\(['"]\{0\}['"],\s*['"]([^'"]+)['"]\)\.replace\(['"]\{1\}['"],\s*['"]([^'"]+)['"]\)""").find(html)
            if (m != null) return "/dbkp/${m.groupValues[1]}/${m.groupValues[2]}"
            return Regex("""['"](/dbkp/\d+/[a-zA-Z0-9_]+)['"]""").find(html)?.groupValues?.get(1)
        }

        fun parseDbkpStreams(html: String): List<Pair<String, String>> {
            val doc = Jsoup.parse(html)
            val results = mutableListOf<Pair<String, String>>()
            val seen = hashSetOf<String>()
            for (a in doc.select("a.xpbtn, a[url]")) {
                val rawUrl = a.attr("url").trim()
                if (rawUrl.isEmpty() || (!rawUrl.startsWith("http://") && !rawUrl.startsWith("https://"))) continue
                if (!seen.add(rawUrl)) continue
                val label = a.text().replace(Regex("""\s+"""), " ").trim()
                results.add(label to rawUrl)
            }
            return results
        }

        fun parsePlayStreamUrl(html: String): String? {
            val data = parsePlayerData(html)
            if (data != null && data.url.isNotEmpty()) {
                val decoded = decodePlayerUrl(data.url, data.encrypt)
                if (decoded.isNotEmpty()) return decoded
            }
            val dbkpStreams = parseDbkpStreams(html)
            if (dbkpStreams.isNotEmpty()) {
                dbkpStreams.firstOrNull { (lbl, url) ->
                    (lbl.contains("粤") || lbl.contains("粵")) && url.lowercase().contains(".m3u8")
                }?.let { return it.second }
                dbkpStreams.firstOrNull { (_, url) -> url.lowercase().contains(".m3u8") }?.let { return it.second }
                return dbkpStreams.first().second
            }
            return null
        }

        private fun decodeBase64Bytes(input: String): ByteArray {
            val trimmed = input.trim()
            val androidDecoded: ByteArray? = try {
                Base64.decode(trimmed, Base64.DEFAULT)
            } catch (_: Throwable) {
                null
            }
            return androidDecoded ?: java.util.Base64.getMimeDecoder().decode(trimmed)
        }

        fun decodePlayerUrl(rawUrl: String, encrypt: Int = 0): String {
            if (rawUrl.isEmpty()) return ""
            return try {
                when (encrypt) {
                    1 -> jsUnescape(rawUrl)
                    2 -> {
                        val bytes = decodeBase64Bytes(rawUrl)
                        jsUnescape(String(bytes, Charsets.UTF_8))
                    }
                    else -> rawUrl
                }
            } catch (_: Throwable) {
                ""
            }
        }

        private fun jsUnescape(input: String): String {
            val unicodeFixed = Regex("""%u([0-9a-fA-F]{4})""").replace(input) { m ->
                m.groupValues[1].toInt(16).toChar().toString()
            }
            return try {
                URLDecoder.decode(unicodeFixed.replace("+", "%2B"), "UTF-8")
            } catch (_: Throwable) {
                Regex("""%([0-9a-fA-F]{2})""").replace(unicodeFixed) { m ->
                    m.groupValues[1].toInt(16).toChar().toString()
                }
            }
        }

        fun parseHlsPlaylist(m3u8Content: String, baseUri: URI): HlsPlaylistInfo {
            val variants = mutableListOf<HlsVariant>()
            val segments = mutableListOf<String>()
            var hasUnsupportedEncryption = false
            var pendingBandwidth: Int? = null
            var nextLineIsVariant = false

            for (raw in m3u8Content.lineSequence()) {
                val line = raw.trim()
                if (line.isEmpty()) continue
                if (line.startsWith("#EXT-X-KEY:")) {
                    if (!line.contains("METHOD=NONE")) hasUnsupportedEncryption = true
                    continue
                }
                if (line.startsWith("#EXT-X-STREAM-INF:")) {
                    pendingBandwidth = Regex("""BANDWIDTH=(\d+)""").find(line)?.groupValues?.get(1)?.toIntOrNull() ?: 0
                    nextLineIsVariant = true
                    continue
                }
                if (line.startsWith("#")) continue
                val resolved = baseUri.resolve(line).toString()
                if (nextLineIsVariant) {
                    variants.add(HlsVariant(resolved, pendingBandwidth ?: 0))
                    pendingBandwidth = null
                    nextLineIsVariant = false
                } else {
                    segments.add(resolved)
                }
            }
            variants.sortByDescending { it.bandwidth }
            return HlsPlaylistInfo(
                isMaster = variants.isNotEmpty() && segments.isEmpty(),
                variants = variants,
                segmentUrls = segments,
                hasUnsupportedEncryption = hasUnsupportedEncryption
            )
        }

        private fun extractPoster(el: Element?, sourceBaseUrl: String = BASE_URL): String {
            if (el == null) return ""
            val dataOrig = el.attr("data-original").trim()
            if (dataOrig.isNotEmpty() && !dataOrig.contains("loading")) {
                return resolveAbsoluteUrl(dataOrig, sourceBaseUrl)
            }
            val src = el.attr("src").trim()
            if (src.isNotEmpty() && !src.contains("loading")) {
                return resolveAbsoluteUrl(src, sourceBaseUrl)
            }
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
                    val href = a.attr("href")
                    Regex("""-(\d+)---[^/]*\.html""").find(href)?.groupValues?.get(1)?.toIntOrNull()?.let {
                        if (it > totalPages) totalPages = it
                    }
                    Regex("""[?&]page=(\d+)""").find(href)?.groupValues?.get(1)?.toIntOrNull()?.let {
                        if (it > totalPages) totalPages = it
                    }
                }
            }
            if (totalPages < parsedCurrent) totalPages = parsedCurrent
            return parsedCurrent to totalPages
        }
    }

    suspend fun fetchHome(): List<DubokuHomeSection> {
        val (code, body) = HttpClientProvider.getString("$BASE_URL/", defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Duboku home HTTP $code")
        return parseHomeHtml(body)
    }

    suspend fun fetchRecentUpdates(): List<DubokuHomeSection> {
        val (code, body) = HttpClientProvider.getString(recentUpdatesUrl(), defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Duboku updates HTTP $code")
        return parseRecentUpdatesHtml(body)
    }

    suspend fun fetchCategory(
        typeId: Int,
        page: Int = 1,
        filter: DubokuFilterState = DubokuFilterState()
    ): DubokuPageResult {
        if (typeId == 20) return fetchHkCategory(page, filter)
        val url = categoryUrl(typeId, page, filter)
        val (code, body) = HttpClientProvider.getString(url, defaultHeaders)
        if (code != 200) throw HttpStatusException(code, "Duboku HTTP $code")
        return parseCategoryHtml(body, page)
    }

    private suspend fun fetchHkCategory(page: Int, filter: DubokuFilterState): DubokuPageResult = coroutineScope {
        val dbkkUrl = dbkkHkCategoryUrl(page, filter)
        val dbkuUrl = categoryUrl(20, page, filter)
        val dbkkDeferred = async {
            runCatching {
                val (code, body) = HttpClientProvider.getString(dbkkUrl, headersForUrl(dbkkUrl))
                if (code == 200) parseCategoryHtml(body, page, DBKK_BASE_URL) else null
            }.getOrNull()
        }
        val dbkuDeferred = async {
            if (page == 1) {
                runCatching {
                    val (code, body) = HttpClientProvider.getString(dbkuUrl, defaultHeaders)
                    if (code == 200) parseCategoryHtml(body, page, BASE_URL) else null
                }.getOrNull()
            } else null
        }
        val dbkkRes = dbkkDeferred.await()
        val dbkuRes = dbkuDeferred.await()
        if (dbkkRes == null && dbkuRes == null) throw IllegalStateException("Duboku HK drama fetch failed")
        if (dbkkRes == null) return@coroutineScope dbkuRes!!
        if (dbkuRes == null || page > 1) return@coroutineScope dbkkRes

        val merged = mutableListOf<DubokuVodItem>()
        val seenIds = hashSetOf<String>()
        val seenTitles = hashSetOf<String>()
        for (item in dbkkRes.items + dbkuRes.items) {
            val tKey = normalizeTitleKey(item.title)
            if (!seenIds.add(item.id)) continue
            if (tKey.isNotEmpty() && !seenTitles.add(tKey)) continue
            merged.add(item)
        }
        DubokuPageResult(
            items = merged,
            currentPage = dbkkRes.currentPage,
            totalPages = dbkkRes.totalPages,
            filterGroups = dbkkRes.filterGroups.ifEmpty { dbkuRes.filterGroups }
        )
    }

    suspend fun search(query: String, page: Int = 1): DubokuPageResult = coroutineScope {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return@coroutineScope DubokuPageResult(emptyList(), page, 1)
        val dbkuUrl = searchUrl(trimmed, page)
        val dbkkUrl = dbkkSearchUrl(trimmed)
        var lastError: Throwable? = null

        val dbkuDeferred = async {
            try {
                val (code, body) = HttpClientProvider.getString(dbkuUrl, defaultHeaders)
                if (code == 200) parseSearchHtml(body, page, BASE_URL)
                else {
                    lastError = HttpStatusException(code, "Duboku search HTTP $code")
                    null
                }
            } catch (t: Throwable) {
                lastError = t
                null
            }
        }
        val dbkkDeferred = async {
            if (page == 1) {
                runCatching {
                    val (code, body) = HttpClientProvider.getString(dbkkUrl, headersForUrl(dbkkUrl))
                    if (code == 200) parseSearchHtml(body, page, DBKK_BASE_URL) else null
                }.getOrNull()
            } else null
        }

        val dbkuRes = dbkuDeferred.await()
        val dbkkRes = dbkkDeferred.await()
        if (dbkuRes == null && dbkkRes == null) throw (lastError ?: IllegalStateException("Duboku search failed"))
        if (dbkkRes == null || dbkkRes.items.isEmpty()) return@coroutineScope dbkuRes!!
        if (dbkuRes == null || dbkuRes.items.isEmpty()) return@coroutineScope dbkkRes

        val merged = mutableListOf<DubokuVodItem>()
        val seenIds = hashSetOf<String>()
        val seenTitles = hashSetOf<String>()
        for (item in dbkuRes.items + dbkkRes.items) {
            val tKey = normalizeTitleKey(item.title)
            if (!seenIds.add(item.id)) continue
            if (tKey.isNotEmpty() && !seenTitles.add(tKey)) continue
            merged.add(item)
        }
        DubokuPageResult(
            items = merged,
            currentPage = dbkuRes.currentPage,
            totalPages = maxOf(dbkuRes.totalPages, dbkkRes.totalPages)
        )
    }

    suspend fun fetchDetail(idOrUrl: String): DubokuVodDetail {
        val url = detailUrl(idOrUrl)
        val sourceBase = if (url.contains("dbkk.cc")) DBKK_BASE_URL else BASE_URL
        val (code, body) = HttpClientProvider.getString(url, headersForUrl(url))
        if (code != 200) throw HttpStatusException(code, "Duboku detail HTTP $code")
        return parseDetailHtml(body, extractVodId(idOrUrl), sourceBase)
    }

    suspend fun fetchPlayStreamUrl(playPathOrUrl: String): String? {
        val url = playUrl(playPathOrUrl)
        val (code, body) = HttpClientProvider.getString(url, headersForUrl(url))
        if (code != 200) throw HttpStatusException(code, "Duboku play HTTP $code")
        val direct = parsePlayStreamUrl(body)
        if (!direct.isNullOrEmpty()) return direct
        val dbkpPath = extractDbkpPath(body) ?: return null
        val dbkpUrl = "$DBKK_BASE_URL$dbkpPath"
        val (dbkpCode, dbkpBody) = HttpClientProvider.getString(dbkpUrl, headersForUrl(dbkpUrl))
        if (dbkpCode == 200) return parsePlayStreamUrl(dbkpBody)
        return null
    }
}
