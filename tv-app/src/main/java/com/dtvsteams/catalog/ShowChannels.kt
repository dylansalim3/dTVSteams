package com.dtvsteams.catalog

import com.dtvsteams.R
import java.net.URLEncoder

data class ShowChannel(
    val id: String,
    val name: String,
    val englishName: String,
    val categorySlug: String,
    val iconEmoji: String,
    val tagline: String,
    val fallbackEpisodes: List<CatalogEpisode> = emptyList()
) {
    val categoryUrl: String
        get() = "https://srgoideas.com/category/variety-show/${encodeSegment(categorySlug)}/"

    fun pageUrl(page: Int): String = if (page <= 1) {
        categoryUrl
    } else {
        "https://srgoideas.com/category/variety-show/${encodeSegment(categorySlug)}/page/$page/"
    }

    private fun encodeSegment(value: String): String {
        return URLEncoder.encode(value, "UTF-8").replace("+", "%20")
    }
}

object ShowChannels {
    val mrPlayer = ShowChannel(
        id = "mr_player",
        name = "綜藝玩很大",
        englishName = "Mr. Player",
        categorySlug = "綜藝玩很大",
        iconEmoji = "🔥",
        tagline = "憲哥領軍・黃黑兩隊命運對決",
        fallbackEpisodes = listOf(
            CatalogEpisode(
                id = "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-08-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/",
                title = "綜藝玩很大 2026-11-08 台北 搗蛋鬼到你家",
                date = "2026-11-08",
                url = "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-08-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/",
                showId = "mr_player",
                showName = "綜藝玩很大",
                overview = "玩很大全員前進台北展開精采冒險！黃隊與黑隊宿命對決，爆笑遊戲與緊張刺激的命運金球爭奪戰！",
                match = 99,
                rating = "13+",
                duration = "1小時 48分",
                category = "trending",
                tags = listOf("台北", "綜藝", "戶外競技", "爆笑舒壓"),
                top10 = 1,
                parts = listOf(
                    CatalogPart("Part 1", "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-08-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/"),
                    CatalogPart("Part 2", "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-08-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/2/"),
                    CatalogPart("Part 3", "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-08-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/3/")
                )
            ),
            CatalogEpisode(
                id = "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-10-31-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/",
                title = "綜藝玩很大 2026-10-31 台北 搗蛋鬼到你家",
                date = "2026-10-31",
                url = "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-10-31-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/",
                showId = "mr_player",
                showName = "綜藝玩很大",
                overview = "黃隊與黑隊宿命對決，萬聖節特別企劃！搗蛋鬼現身引爆全員大混亂！",
                match = 97,
                rating = "13+",
                duration = "1小時 45分",
                category = "comedy",
                tags = listOf("台北", "萬聖節", "爆笑舒壓"),
                top10 = 2,
                parts = listOf(
                    CatalogPart("Part 1", "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-10-31-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/"),
                    CatalogPart("Part 2", "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-10-31-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/2/"),
                    CatalogPart("Part 3", "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-10-31-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/3/")
                )
            )
        )
    )

    val hungerGames = ShowChannel(
        id = "hunger_games",
        name = "飢餓遊戲",
        englishName = "The Hunger Games",
        categorySlug = "飢餓遊戲",
        iconEmoji = "⚡",
        tagline = "飢餓指數對決・爭奪充飢美食與獎金",
        fallbackEpisodes = listOf(
            CatalogEpisode(
                id = "https://srgoideas.com/%e9%a3%a2%e9%a4%93%e9%81%8a%e6%88%b2-2026-11-22-%e9%a3%a2%e9%a4%93%e6%8c%87%e6%95%b8%e7%89%b9%e5%88%a5%e4%bc%81%e5%8a%83/",
                title = "飢餓遊戲 2026-11-22 飢餓指數特別企劃",
                date = "2026-11-22",
                url = "https://srgoideas.com/%e9%a3%a2%e9%a4%93%e9%81%8a%e6%88%b2-2026-11-22-%e9%a3%a2%e9%a4%93%e6%8c%87%e6%95%b8%e7%89%b9%e5%88%a5%e4%bc%81%e5%8a%83/",
                showId = "hunger_games",
                showName = "飢餓遊戲",
                overview = "飢餓遊戲全員挑戰飢餓指數與高難度關卡！充飢美食與殘酷淘汰賽全面引爆！",
                match = 98,
                rating = "13+",
                duration = "1小時 50分",
                category = "action",
                tags = listOf("飢餓遊戲", "競技", "美食爭奪"),
                top10 = 1,
                parts = listOf(
                    CatalogPart("Part 1", "https://srgoideas.com/%e9%a3%a2%e9%a4%93%e9%81%8a%e6%88%b2-2026-11-22-%e9%a3%a2%e9%a4%93%e6%8c%87%e6%95%b8%e7%89%b9%e5%88%a5%e4%bc%81%e5%8a%83/"),
                    CatalogPart("Part 2", "https://srgoideas.com/%e9%a3%a2%e9%a4%93%e9%81%8a%e6%88%b2-2026-11-22-%e9%a3%a2%e9%a4%93%e6%8c%87%e6%95%b8%e7%89%b9%e5%88%a5%e4%bc%81%e5%8a%83/2/"),
                    CatalogPart("Part 3", "https://srgoideas.com/%e9%a3%a2%e9%a4%93%e9%81%8a%e6%88%b2-2026-11-22-%e9%a3%a2%e9%a4%93%e6%8c%87%e6%95%b8%e7%89%b9%e5%88%a5%e4%bc%81%e5%8a%83/3/")
                )
            )
        )
    )

    val allStars = ShowChannel(
        id = "all_stars",
        name = "全明星運動會",
        englishName = "All Star Sports Day",
        categorySlug = "全明星運動會",
        iconEmoji = "🏆",
        tagline = "紅藍巔峰對決・挑戰體育競技極限",
        fallbackEpisodes = listOf(
            CatalogEpisode(
                id = "https://srgoideas.com/%e5%85%a8%e6%98%8e%e6%98%9f%e9%81%8b%e5%8b%95%e6%9c%83-2023-01-08/",
                title = "全明星運動會 2023-01-08 總冠軍賽殊死戰",
                date = "2023-01-08",
                url = "https://srgoideas.com/%e5%85%a8%e6%98%8e%e6%98%9f%e9%81%8b%e5%8b%95%e6%9c%83-2023-01-08/",
                showId = "all_stars",
                showName = "全明星運動會",
                overview = "紅藍兩隊頂尖對決！挑戰各項體育極限，爭奪榮譽總冠軍！",
                match = 99,
                rating = "13+",
                duration = "1小時 55分",
                category = "action",
                tags = listOf("運動", "熱血", "總決賽"),
                top10 = 1,
                parts = listOf(
                    CatalogPart("Part 1", "https://srgoideas.com/%e5%85%a8%e6%98%8e%e6%98%9f%e9%81%8b%e5%8b%95%e6%9c%83-2023-01-08/"),
                    CatalogPart("Part 2", "https://srgoideas.com/%e5%85%a8%e6%98%8e%e6%98%9f%e9%81%8b%e5%8b%95%e6%9c%83-2023-01-08/2/"),
                    CatalogPart("Part 3", "https://srgoideas.com/%e5%85%a8%e6%98%8e%e6%98%9f%e9%81%8b%e5%8b%95%e6%9c%83-2023-01-08/3/")
                )
            )
        )
    )

    val superEnt = ShowChannel(
        id = "super_ent",
        name = "小明星大跟班",
        englishName = "Super Ent.",
        categorySlug = "小明星大跟班",
        iconEmoji = "⭐",
        tagline = "憲哥與Sandy・麻辣爆笑娛樂話題",
        fallbackEpisodes = listOf(
            CatalogEpisode(
                id = "https://srgoideas.com/%e5%b0%8f%e6%98%8e%e6%98%9f%e5%a4%a7%e8%b7%9f%e7%8f%ad-2026-11-20/",
                title = "小明星大跟班 2026-11-20 演藝圈真心話大冒險",
                date = "2026-11-20",
                url = "https://srgoideas.com/%e5%b0%8f%e6%98%8e%e6%98%9f%e5%a4%a7%e8%b7%9f%e7%8f%ad-2026-11-20/",
                showId = "super_ent",
                showName = "小明星大跟班",
                overview = "憲哥與Sandy父女聯手主持！麻辣話題與演藝圈八卦獨家大揭密！",
                match = 95,
                rating = "13+",
                duration = "45分",
                category = "comedy",
                tags = listOf("小明星大跟班", "訪談", "爆笑"),
                parts = listOf(
                    CatalogPart("Part 1", "https://srgoideas.com/%e5%b0%8f%e6%98%8e%e6%98%9f%e5%a4%a7%e8%b7%9f%e7%8f%ad-2026-11-20/"),
                    CatalogPart("Part 2", "https://srgoideas.com/%e5%b0%8f%e6%98%8e%e6%98%9f%e5%a4%a7%e8%b7%9f%e7%8f%ad-2026-11-20/2/")
                )
            )
        )
    )

    val hotShop = ShowChannel(
        id = "hot_shop",
        name = "11點熱吵店",
        englishName = "11 O'Clock Hot Shop",
        categorySlug = "11點熱吵店",
        iconEmoji = "🌶️",
        tagline = "沈玉琳與Melody・生活辛辣話題爆笑開講",
        fallbackEpisodes = listOf(
            CatalogEpisode(
                id = "https://srgoideas.com/11%e9%bb%9e%e7%86%b1%e5%90%b5%e5%ba%97-2026-11-19/",
                title = "11點熱吵店 2026-11-19 荒謬日常大吐槽",
                date = "2026-11-19",
                url = "https://srgoideas.com/11%e9%bb%9e%e7%86%b1%e5%90%b5%e5%ba%97-2026-11-19/",
                showId = "hot_shop",
                showName = "11點熱吵店",
                overview = "沈玉琳與Melody瘋狂開講！熱門辛辣話題、生活爆笑日常大解密！",
                match = 94,
                rating = "13+",
                duration = "45分",
                category = "comedy",
                tags = listOf("11點熱吵店", "沈玉琳", "熱吵話題"),
                parts = listOf(
                    CatalogPart("Part 1", "https://srgoideas.com/11%e9%bb%9e%e7%86%b1%e5%90%b5%e5%ba%97-2026-11-19/"),
                    CatalogPart("Part 2", "https://srgoideas.com/11%e9%bb%9e%e7%86%b1%e5%90%b5%e5%ba%97-2026-11-19/2/")
                )
            )
        )
    )

    val all: List<ShowChannel> = listOf(
        mrPlayer,
        hungerGames,
        allStars,
        superEnt,
        hotShop,
        ShowChannel("entertainment_100", "娛樂百分百", "100% Entertainment", "yu-le-bai-fen-bai", "🎤", "娛樂話題・遊戲與精彩訪談"),
        ShowChannel("variety_gathering", "綜藝大集合", "Variety Gathering", "variety-gathering", "🎉", "走訪各地・熱鬧遊戲大集合"),
        ShowChannel("master_chef", "型男大主廚", "Stylish Chef", "xing-nan-da-zhu-chu", "🍳", "明星下廚・美食料理大挑戰"),
        ShowChannel("variety_new_era", "綜藝新時代", "Variety New Era", "綜藝新時代", "🌟", "體驗各行各業・探索在地故事"),
        ShowChannel("hi_come_in", "嗨! 營業中", "Hi, Come In", "來吧-營業中", "🏠", "攜手經營・迎接挑戰"),
        ShowChannel("guo_guang", "國光幫幫忙", "Guo Guang", "guo-guang-bang-bang-mang", "🎙️", "經典訪談・話題回顧"),
        ShowChannel("queen", "女人我最大", "Queen", "queen", "💄", "時尚美妝・生活新知"),
        ShowChannel("wto_sisters", "WTO姐妹會", "WTO Sister Show", "wto", "🌏", "各國文化・生活趣談"),
        ShowChannel("super_taste", "食尚玩家", "Super Taste", "super-taste", "🍜", "走訪各地・探索美食"),
        ShowChannel("all_star_guide", "全民星攻略", "All Star Guide", "全民星攻略", "🧩", "明星答題・知識挑戰"),
        ShowChannel("dee_girls_talk", "小姐不熙娣", "Dee Girls Talk", "小姐不熙娣", "💬", "小S主持・犀利話題")
    )

    val defaultChannel: ShowChannel get() = mrPlayer

    fun findById(id: String): ShowChannel =
        all.firstOrNull { it.id == id } ?: defaultChannel

    fun getEmoji(showId: String): String = when (showId) {
        "dbku" -> "🎬"
        "kubb" -> "🎥"
        "xiaobao" -> "🍿"
        "nunuyy" -> "🎞️"
        "huarenok" -> "🏮"
        "kkys20" -> "🍫"
        "girigiri" -> "🌸"
        "kazumi" -> "🍙"
        "xifanacg" -> "🍜"
        else -> all.firstOrNull { it.id == showId }?.iconEmoji ?: "📺"
    }

    fun getShowName(showId: String): String = when (showId) {
        "dbku" -> "獨播庫"
        "kubb" -> "酷播"
        "xiaobao" -> "小寶影院"
        "nunuyy" -> "努努影院"
        "huarenok" -> "華人影院"
        "kkys20" -> "可可影視"
        "girigiri" -> "GiriGiri愛"
        "kazumi" -> "Kazumi"
        "xifanacg" -> "稀飯動漫"
        else -> all.firstOrNull { it.id == showId }?.name ?: ""
    }

    fun getDrawableRes(showId: String): Int = when (showId) {
        "mr_player" -> R.drawable.show_mr_player
        "hunger_games" -> R.drawable.show_hunger_games
        "all_stars" -> R.drawable.show_all_stars
        "super_ent" -> R.drawable.show_super_ent
        "hot_shop" -> R.drawable.show_hot_shop
        "entertainment_100" -> R.drawable.show_entertainment_100
        "variety_gathering" -> R.drawable.show_variety_gathering
        "master_chef" -> R.drawable.show_master_chef
        "variety_new_era" -> R.drawable.show_variety_new_era
        "hi_come_in" -> R.drawable.show_hi_come_in
        "guo_guang" -> R.drawable.show_guo_guang
        "queen" -> R.drawable.show_queen
        "wto_sisters" -> R.drawable.show_wto_sisters
        "super_taste" -> R.drawable.show_super_taste
        "all_star_guide" -> R.drawable.show_all_star_guide
        "dee_girls_talk" -> R.drawable.show_dee_girls_talk
        else -> R.drawable.thumb_default
    }

    fun resolveFallbackRes(showId: String, title: String = "", episodeId: String = ""): Int {
        if (showId.isNotEmpty()) {
            val direct = getDrawableRes(showId)
            if (direct != R.drawable.thumb_default) return direct
        }
        val combined = "$title $episodeId".lowercase()
        for (c in all) {
            if (combined.contains(c.name.lowercase()) || combined.contains(c.id.lowercase())) {
                return getDrawableRes(c.id)
            }
        }
        return R.drawable.thumb_default
    }
}
