package com.dtvsteams.catalog

import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.duboku.DubokuService
import org.json.JSONObject
import org.json.JSONTokener
import org.jsoup.Jsoup
import java.net.URI
import java.net.URLDecoder
import java.util.Calendar

object Parser {
    private val DATE_REGEX = Regex("""\d{4}-\d{2}-\d{2}""")
    private val FLEXIBLE_DATE_REGEX = Regex("""(\d{4})[-./]?(\d{2})[-./]?(\d{2})""")
    private val SOURCE_TAG_REGEX = Regex("""<source[^>]+src=['"]([^'"]+)['"]""", RegexOption.IGNORE_CASE)

    private val KNOWN_LOCATIONS = listOf(
        "台北", "新北", "基隆", "桃園", "新竹", "苗栗", "台中", "彰化",
        "南投", "雲林", "嘉義", "台南", "高雄", "屏東", "宜蘭", "花蓮",
        "台東", "澎湖", "金門", "馬祖", "沖繩", "關西", "東京", "北投"
    )

    fun extractDateMillis(dateStr: String?, title: String): Long? {
        val candidates = listOfNotNull(dateStr?.takeIf { it.isNotBlank() }, title)
        for (raw in candidates) {
            val normalized = raw.replace('.', '-').replace('/', '-').trim()
            val m = FLEXIBLE_DATE_REGEX.find(normalized) ?: continue
            val y = m.groupValues[1].toIntOrNull() ?: continue
            val mo = m.groupValues[2].toIntOrNull() ?: continue
            val d = m.groupValues[3].toIntOrNull() ?: continue
            val cal = Calendar.getInstance().apply {
                clear()
                set(y, (mo - 1).coerceIn(0, 11), d.coerceIn(1, 31))
            }
            return cal.timeInMillis
        }
        return null
    }

    fun compareDateDescending(a: CatalogEpisode, b: CatalogEpisode): Int {
        val dateA = extractDateMillis(a.date, a.title)
        val dateB = extractDateMillis(b.date, b.title)
        return when {
            dateA != null && dateB != null -> {
                val cmp = dateB.compareTo(dateA)
                if (cmp != 0) cmp else b.title.compareTo(a.title)
            }
            dateA != null -> -1
            dateB != null -> 1
            else -> b.title.compareTo(a.title)
        }
    }

    fun extractLocation(title: String): String =
        KNOWN_LOCATIONS.firstOrNull { title.contains(it) } ?: "台灣"

    fun categorizeTitle(title: String): String = when {
        title.contains("搶孤") || title.contains("逃殺") || title.contains("奪壘") || title.contains("障礙") -> "action"
        title.contains("搗蛋") || title.contains("罩") || title.contains("兄弟") || title.contains("泥漿") || title.contains("笑") -> "comedy"
        title.contains("十週年") || title.contains("海外") || title.contains("特輯") || title.contains("沖繩") -> "originals"
        else -> "trending"
    }

    fun detectShowId(text: String): String {
        val s = runCatching { URLDecoder.decode(text, "UTF-8") }.getOrDefault(text)
        val lower = s.lowercase()
        return when {
            s.contains("綜藝玩很大") || lower.contains("mr_player") || lower.contains("mr-player") -> "mr_player"
            s.contains("飢餓遊戲") || lower.contains("hunger_games") || lower.contains("hunger-games") -> "hunger_games"
            s.contains("全明星運動會") || lower.contains("all_stars") || lower.contains("all-stars") -> "all_stars"
            s.contains("小明星大跟班") || lower.contains("super_ent") || lower.contains("super-ent") -> "super_ent"
            s.contains("11點熱吵店") || lower.contains("hot_shop") || lower.contains("hot-shop") -> "hot_shop"
            lower.contains("dbku") || s.contains("獨播庫") || lower.contains("dbokutv") -> "dbku"
            lower.contains("kubb") || s.contains("酷播") -> "kubb"
            lower.contains("xbtv") || lower.contains("xiaobao") || s.contains("小寶影院") -> "xiaobao"
            lower.contains("nnvod") || lower.contains("nunuyy") || s.contains("努努影院") -> "nunuyy"
            lower.contains("hrok_") || lower.contains("huarenok") || lower.contains("huavod") || s.contains("華人影院") || s.contains("华人影院") -> "huarenok"
            lower.contains("kkys_") || lower.contains("kkys20") || s.contains("可可影院") || s.contains("可可影視") || s.contains("可可影视") -> "kkys20"
            lower.contains("giri_") || lower.contains("girigiri") || s.contains("ギリギリ") -> "girigiri"
            lower.contains("kzmi_") || lower.contains("kazumi") || lower.contains("bgm.tv") -> "kazumi"
            lower.contains("xfan_") || lower.contains("xifanacg") || s.contains("稀飯") || s.contains("稀饭") -> "xifanacg"
            else -> ""
        }
    }

    fun detectShowName(text: String): String {
        val s = runCatching { URLDecoder.decode(text, "UTF-8") }.getOrDefault(text)
        val lower = s.lowercase()
        return when {
            s.contains("綜藝玩很大") || lower.contains("mr_player") -> "綜藝玩很大"
            s.contains("飢餓遊戲") || lower.contains("hunger_games") -> "飢餓遊戲"
            s.contains("全明星運動會") || lower.contains("all_stars") -> "全明星運動會"
            s.contains("小明星大跟班") || lower.contains("super_ent") -> "小明星大跟班"
            s.contains("11點熱吵店") || lower.contains("hot_shop") -> "11點熱吵店"
            lower.contains("dbku") || s.contains("獨播庫") || lower.contains("dbokutv") -> "獨播庫"
            lower.contains("kubb") || s.contains("酷播") -> "酷播"
            lower.contains("xbtv") || lower.contains("xiaobao") || s.contains("小寶影院") -> "小寶影院"
            lower.contains("nnvod") || lower.contains("nunuyy") || s.contains("努努影院") -> "努努影院"
            lower.contains("hrok_") || lower.contains("huarenok") || lower.contains("huavod") || s.contains("華人影院") || s.contains("华人影院") -> "華人影院"
            lower.contains("kkys_") || lower.contains("kkys20") || s.contains("可可影院") || s.contains("可可影視") || s.contains("可可影视") -> "可可影視"
            lower.contains("giri_") || lower.contains("girigiri") || s.contains("ギリギリ") -> "GiriGiri愛"
            lower.contains("kzmi_") || lower.contains("kazumi") || lower.contains("bgm.tv") -> "Kazumi"
            lower.contains("xfan_") || lower.contains("xifanacg") || s.contains("稀飯") || s.contains("稀饭") -> "稀飯動漫"
            else -> ""
        }
    }

    fun stripShowNameFromTitle(title: String, showName: String = ""): String {
        val trimmed = title.trim()
        val targetShow = showName.trim()
        if (trimmed.isEmpty() || targetShow.isEmpty()) return trimmed

        val escaped = Regex.escape(targetShow)
        val pattern = Regex("""(?:[【《\[「(]\s*)?$escaped(?:\s*[】》\]」)])?(?:\s*[-–—:：|｜/·]\s*|\s+)?""")
        val cleaned = trimmed
            .replace(pattern, " ")
            .replace(Regex("""\s{2,}"""), " ")
            .replaceFirst(Regex("""^[-–—:：|｜/·\s]+"""), "")
            .replaceFirst(Regex("""[-–—:：|｜/·\s]+$"""), "")
            .trim()
        return cleaned.ifEmpty { trimmed }
    }

    fun parseList(
        html: String,
        showId: String? = null,
        defaultShowName: String? = null
    ): List<CatalogEpisode> {
        val doc = Jsoup.parse(html)
        val anchors = doc.select(".entry-title a, ul.lcp_catlist a, article h2 a")
        val result = mutableListOf<CatalogEpisode>()
        val seenUrls = hashSetOf<String>()

        for ((i, a) in anchors.withIndex()) {
            val title = a.text().trim()
            val url = a.attr("href").trim()
            if (title.isEmpty() || url.isEmpty()) continue
            if (!seenUrls.add(url)) continue

            val date = DATE_REGEX.find(title)?.value ?: ""
            val location = extractLocation(title)
            val category = categorizeTitle(title)

            val epShowId = if (!showId.isNullOrEmpty()) showId else detectShowId("$title $url")
            val epShowName = if (!defaultShowName.isNullOrEmpty()) defaultShowName else detectShowName("$title $url $epShowId")

            val baseUrl = if (url.endsWith("/")) url else "$url/"
            val defaultParts = listOf(
                CatalogPart("Part 1", url, "$title (Part 1)", "35分"),
                CatalogPart("Part 2", "${baseUrl}2/", "$title (Part 2)", "35分"),
                CatalogPart("Part 3", "${baseUrl}3/", "$title (Part 3)", "35分")
            )

            val overview = when {
                title.contains("飢餓遊戲") -> "飢餓遊戲全員挑戰飢餓指數與高難度關卡！充飢美食與殘酷淘汰賽全面引爆！"
                title.contains("全明星運動會") -> "紅藍兩隊頂尖對決！挑戰各項體育極限，爭奪榮譽總冠軍！"
                title.contains("小明星大跟班") -> "憲哥與Sandy父女聯手主持！麻辣話題與演藝圈八卦獨家大揭密！"
                title.contains("11點熱吵店") -> "沈玉琳與Melody瘋狂開講！熱門辛辣話題、生活爆笑日常大解密！"
                epShowId == "mr_player" -> "玩很大全員前進${location}展開精采冒險！黃隊與黑隊宿命對決，爆笑遊戲與緊張刺激的命運金球爭奪戰！"
                else -> "${epShowName}精彩節目，歡迎收看！"
            }

            result.add(
                CatalogEpisode(
                    id = url,
                    title = title,
                    date = date,
                    url = url,
                    showId = epShowId,
                    showName = epShowName,
                    overview = overview,
                    match = 99 - (i % 10),
                    rating = "13+",
                    duration = "1小時 45分",
                    category = category,
                    tags = listOf(location, epShowName.ifEmpty { defaultShowName ?: "台灣綜藝" }, "熱門推薦"),
                    top10 = if (i < 5) i + 1 else null,
                    parts = defaultParts
                )
            )
        }
        return result
    }

    fun parseParts(html: String, baseUrl: String): List<CatalogPart> {
        val doc = Jsoup.parse(html, baseUrl)
        val items = doc.select("ul.contentlist li")
        val result = mutableListOf<CatalogPart>()

        for (li in items) {
            val a = li.selectFirst("a")
            if (a != null) {
                val label = a.text().trim()
                val rawHref = a.attr("href").trim()
                val url = if (rawHref.isNotEmpty()) resolveUrl(rawHref, baseUrl) else baseUrl
                result.add(CatalogPart(label = label, url = url, title = label))
            } else {
                val label = li.text().trim()
                if (label.isNotEmpty()) {
                    result.add(CatalogPart(label = label, url = baseUrl, title = label))
                }
            }
        }
        return result
    }

    fun parseVideoUrl(html: String): String? = parseStreamUrl(html)

    fun parseStreamUrl(html: String): String? {
        val doc = Jsoup.parse(html)
        val src = doc.select("#playerdiv video source, video source, video[src]")
            .firstOrNull()
            ?.attr("src")
            ?.trim()
            .orEmpty()
        if (src.isNotEmpty()) {
            return src.replace("&amp;", "&")
        }
        val regexMatch = SOURCE_TAG_REGEX.find(html)
        val rawSrc = regexMatch?.groupValues?.getOrNull(1).orEmpty()
        if (rawSrc.isNotEmpty()) {
            return rawSrc.replace("&amp;", "&")
        }
        return DubokuService.parsePlayStreamUrl(html)
    }

    suspend fun resolveStreamFromHtml(html: String, pageUrl: String): String? {
        parseStreamUrl(html)?.let { return it }
        val page = URI(pageUrl)
        if (page.host?.lowercase() !in setOf("srgoideas.com", "www.srgoideas.com")) return null
        val player = Jsoup.parse(html).selectFirst(".dynamic-stream-player") ?: return null
        val postId = player.attr("data-post-id").toLongOrNull() ?: return null
        val part = player.attr("data-part").toIntOrNull() ?: return null
        val endpoint = page.resolve("/wp-json/stream/v1/player/$postId/$part")
        val (code, body) = HttpClientProvider.getString(
            endpoint.toString(),
            mapOf("Accept" to "application/json", "Referer" to pageUrl),
            timeoutSec = 8L
        )
        if (code != 200) return null
        val markup = JSONObject(body).optString("html")
        val backupLiteral = Regex("""\bconst\s+backupUrl\s*=\s*("(?:[^"\\]|\\.)*")""")
            .find(markup)?.groupValues?.get(1)
        val backup = backupLiteral?.let { runCatching { JSONTokener(it).nextValue() as? String }.getOrNull() }
        if (backup != null && (backup.startsWith("https://") || backup.startsWith("http://"))) {
            return backup.replace("&amp;", "&")
        }
        return parseStreamUrl(markup)
    }

    /** A third-party player (YouTube or Dailymotion) that ExoPlayer cannot play. */
    data class Embed(val provider: String, val videoId: String) {
        val providerName: String get() = if (provider == YOUTUBE) "YouTube" else "Dailymotion"
        val watchUrl: String
            get() = if (provider == YOUTUBE) "https://www.youtube.com/watch?v=$videoId"
            else "https://www.dailymotion.com/video/$videoId"

        companion object {
            const val YOUTUBE = "youtube"
            const val DAILYMOTION = "dailymotion"
        }
    }

    private val dailymotionId = Regex("""dailymotion\.com/(?:embed/video/|video/|player/[^"'\s<>]*?[?&](?:amp;)?video=)([A-Za-z0-9]+)""")
    private val youtubeId = Regex("""(?:youtube(?:-nocookie)?\.com/(?:embed/|watch\?v=)|youtu\.be/)([A-Za-z0-9_-]{11})""")

    /**
     * Finds a YouTube/Dailymotion embed in the page's player area. srgoideas
     * publishes shows such as 全民星攻略 only as YouTube embeds.
     */
    fun parseEmbed(html: String): Embed? {
        val scope = Jsoup.parse(html).selectFirst("#playerdiv")?.outerHtml() ?: html
        dailymotionId.find(scope)?.let { return Embed(Embed.DAILYMOTION, it.groupValues[1]) }
        youtubeId.find(scope)?.let { return Embed(Embed.YOUTUBE, it.groupValues[1]) }
        return null
    }

    private fun resolveUrl(href: String, base: String): String {
        if (href.startsWith("http://") || href.startsWith("https://")) return href
        return runCatching { URI(base).resolve(href).toString() }.getOrDefault(base)
    }
}
