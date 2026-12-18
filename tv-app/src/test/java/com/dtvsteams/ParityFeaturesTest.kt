package com.dtvsteams

import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.CatalogPart
import com.dtvsteams.catalog.Parser
import com.dtvsteams.catalog.ShowChannels
import com.dtvsteams.duboku.DubokuFilterState
import com.dtvsteams.duboku.DubokuService
import com.dtvsteams.kubb.KubbService
import com.dtvsteams.services.AppThemes
import com.dtvsteams.services.PlaybackRecord
import com.dtvsteams.services.UpdateManager
import com.dtvsteams.ui.UiHelpers
import com.dtvsteams.xiaobao.XiaobaoFilterState
import com.dtvsteams.xiaobao.XiaobaoService
import com.dtvsteams.huarenok.HuarenokFilterState
import com.dtvsteams.huarenok.HuarenokService
import com.dtvsteams.kkys20.Kkys20Service
import com.dtvsteams.kkys20.Kkys20VodItem
import com.dtvsteams.nunuyy.NunuyyFilterState
import com.dtvsteams.nunuyy.NunuyyService
import com.dtvsteams.ui.MediaSourceKind
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.URI

class ParityFeaturesTest {
    @Test
    fun showChannels_includeExistingAndExpandedVarietyShows() {
        assertTrue(ShowChannels.all.map { it.id }.containsAll(listOf("mr_player", "hunger_games", "queen", "super_taste", "hi_come_in")))
        assertEquals("mr_player", ShowChannels.defaultChannel.id)
        assertEquals("🎬", ShowChannels.getEmoji("dbku"))
        assertEquals("🎥", ShowChannels.getEmoji("kubb"))
        assertEquals("🍿", ShowChannels.getEmoji("xiaobao"))
        assertEquals("🎞️", ShowChannels.getEmoji("nunuyy"))
    }

    @Test
    fun parser_stripAndSortWorkCorrectly() {
        val cleaned = Parser.stripShowNameFromTitle("【綜藝玩很大】2026-11-08 台北", showName = "綜藝玩很大")
        assertEquals("2026-11-08 台北", cleaned)

        val older = CatalogEpisode(id = "1", title = "ep1", date = "2026-01-01", url = "u1")
        val newer = CatalogEpisode(id = "2", title = "ep2", date = "2026-11-08", url = "u2")
        assertTrue(Parser.compareDateDescending(newer, older) < 0)
    }

    @Test
    fun duboku_parsesCategoryDetailAndStream() {
        val url = DubokuService.categoryUrl(3, page = 2, filter = DubokuFilterState(sortBy = "人气", year = "2026"))
        assertTrue(url.contains("/vodshow/3--%E4%BA%BA%E6%B0%94----2---2026.html") || url.contains("2---2026.html"))

        val html = """
            <ul class="myui-vodlist">
              <li>
                <a class="myui-vodlist__thumb" href="/voddetail/12345.html" title="新聞女王" data-original="/upload/1.jpg"></a>
                <h4 class="title"><a href="/voddetail/12345.html">新聞女王</a></h4>
                <span class="pic-tag"><span class="tag">9.1</span></span>
                <span class="pic-text">全26集</span>
              </li>
            </ul>
        """.trimIndent()
        val page = DubokuService.parseCategoryHtml(html, currentPage = 1)
        assertEquals(1, page.items.size)
        assertEquals("12345", page.items[0].id)
        assertEquals("https://www.dbku.tv/upload/1.jpg", page.items[0].posterUrl)

        val playHtml = """
            <script>var player_data={"url":"https%3A%2F%2Fcdn.example.com%2Fv.m3u8","encrypt":1};</script>
        """.trimIndent()
        assertEquals("https://cdn.example.com/v.m3u8", DubokuService.parsePlayStreamUrl(playHtml))

        val m3u8 = """
            #EXTM3U
            #EXT-X-STREAM-INF:BANDWIDTH=1200000
            720p/index.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=2400000
            1080p/index.m3u8
        """.trimIndent()
        val parsed = DubokuService.parseHlsPlaylist(m3u8, URI("https://cdn.example.com/master.m3u8"))
        assertTrue(parsed.isMaster)
        assertEquals("https://cdn.example.com/1080p/index.m3u8", parsed.variants.first().url)
    }

    @Test
    fun kubb_signingAndAdFilteringWork() {
        val svc = KubbService(publicKey = "pub123", privateKey = "priv456")
        val signed = svc.signUrl("https://m10.kubb.tv/v3/video/play?id=abc&lang=cns")
        assertTrue(signed.contains("vv="))
        assertTrue(signed.contains("pub=pub123"))

        val info = JSONObject().apply {
            put("flvPathList", JSONArray().apply {
                put(JSONObject().apply {
                    put("link", "https://ad.example.com")
                    put("result", "https://cdn.kubb.tv/vod/anon-bumper.mp4")
                    put("isHls", false)
                    put("duration", 15)
                })
                put(JSONObject().apply {
                    put("link", "")
                    put("result", "https://cdn.kubb.tv/film/main.m3u8")
                    put("isHls", true)
                })
            })
        }
        assertEquals("https://cdn.kubb.tv/film/main.m3u8", KubbService.selectStreamUrlFromPlayInfo(info))
    }

    @Test
    fun xiaobao_urlsAndPlayerDataParseCorrectly() {
        val url = XiaobaoService.categoryUrl(202, page = 2, filter = XiaobaoFilterState(sortBy = 1, area = "香港"))
        assertTrue(url.startsWith("https://ibaotv.com/index.php/vod/show/id/34/"))
        assertTrue(url.contains("/by/hits/page/2.html"))
        val playPath = "/index.php/vod/play/id/84755/sid/1/nid/2.html"
        assertEquals("ibao_84755", XiaobaoService.extractVodId(playPath))
        assertTrue(XiaobaoService.isPlayUrl(XiaobaoService.playUrl(playPath)))

        val playHtml = """
            <script>var player_aaaa={"url":"https://x.example.com/stream.m3u8","encrypt":0};</script>
        """.trimIndent()
        assertEquals("https://x.example.com/stream.m3u8", XiaobaoService.parsePlayStreamUrl(playHtml))
        assertNull(XiaobaoService.parsePlayStreamUrl("<html></html>"))
    }

    @Test
    fun nunuyy_urlsParsersAndMediaDetectionWorkCorrectly() {
        assertEquals("202620131", NunuyyService.extractVodId("nnvod_202620131"))
        assertEquals("202620131", NunuyyService.extractVodId("https://www.nunuyy5.com/vod/202620131.html"))
        assertEquals(MediaSourceKind.NUNUYY, UiHelpers.detectMediaSource(episodeId = "nnvod_202620131"))

        val catUrl = NunuyyService.categoryUrl("tv", page = 2, filter = NunuyyFilterState(genre = "ju-qing", country = "cn", year = "2026", sortBy = "click"))
        assertTrue(catUrl.startsWith("https://www.nunuyy5.com/type-tv/?"))
        assertTrue(catUrl.contains("genre=ju-qing"))
        assertTrue(catUrl.contains("ob=click"))
        assertTrue(catUrl.contains("page=2"))

        val detailHtml = """
            <h1 class="product-title">不夜港 <span>(2026)</span></h1>
            <img src="/pic/202620131.jpg" class="detail-img" />
            <div class="product-excerpt">导演：<span><a>张敖</a></span></div>
            <div class="product-excerpt">主演：<span><a>阳兵卓</a> <a>田轩宁</a></span></div>
            <ul id="eps-ul">
              <li ep_slug="other"><a>其他版本</a></li>
              <li ep_slug="ep1"><a>第01集</a></li>
            </ul>
        """.trimIndent()
        val detail = NunuyyService.parseDetailHtml(detailHtml, "202620131")
        assertEquals("不夜港", detail.title)
        assertEquals("2026", detail.year)
        assertEquals(1, detail.sourceGroups[0].episodes.size)
        assertEquals("202620131-ep1", detail.sourceGroups[0].episodes[0].playPath)

        val playJson = """{"video_plays":[{"play_data":"https://pptv.qqqrst.com/bad/index.m3u8","src_site":"sdzy2"},{"play_data":"https%3A%2F%2Fv.fengbao14.com%2Fvideo%2Findex.m3u8","src_site":"bfzy"}]}"""
        assertEquals("https://v.fengbao14.com/video/index.m3u8", NunuyyService.parsePlayJson(playJson))

        val mixedYearHtml = """
            <div class="lists-content">
              <ul>
                <li><a href="/vod/203073913.html"><div class="countrie"><span>2030</span></div></a><h2><a>执行外传</a></h2></li>
                <li><a href="/vod/200713126.html"><div class="countrie"><span>2007</span></div></a><h2><a>大明王朝</a></h2></li>
                <li><a href="/vod/202620546.html"><div class="countrie"><span>2026</span></div></a><h2><a>太平年</a></h2></li>
                <li><a href="/vod/202627840.html"><div class="countrie"><span>2026</span></div></a><h2><a>生命树</a></h2></li>
                <li><a href="/vod/201957352.html"><div class="countrie"><span>2019</span></div></a><h2><a>摩登家庭</a></h2></li>
              </ul>
            </div>
        """.trimIndent()
        val sortedCat = NunuyyService.parseCategoryHtml(mixedYearHtml, 1)
        assertEquals(
            listOf("202620546", "202627840", "201957352", "200713126", "203073913"),
            sortedCat.items.map { it.id }
        )
    }

    @Test
    fun huarenok_urlsParsersAndMediaDetectionWorkCorrectly() {
        assertEquals("205646", HuarenokService.extractVodId("hrok_205646"))
        assertEquals("205646", HuarenokService.extractVodId("https://huarenok.com/voddetail/205646.html"))
        assertEquals("205646-3-1", HuarenokService.normalizeEpisodePath("/vodplay/205646-3-1.html"))
        assertEquals("🏮", ShowChannels.getEmoji("huarenok"))
        assertEquals(MediaSourceKind.HUARENOK, UiHelpers.detectMediaSource(episodeId = "hrok_205646"))

        val catUrl = HuarenokService.categoryUrl(
            "2",
            page = 2,
            filter = HuarenokFilterState(subtype = "14", area = "大陆", year = "2026", lang = "国语", sortBy = "hits")
        )
        assertEquals(
            "https://huarenok.com/vodshow/14/area/%E5%A4%A7%E9%99%86/year/2026/lang/%E5%9B%BD%E8%AF%AD/by/hits/page/2.html",
            catUrl
        )

        val detailHtml = """
            <html><head><title>此刻的生活_豆瓣6.3-华人OK影院</title></head><body>
            <div class="detail-pic"><img data-src="https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg" /></div>
            <h1 class="slide-info-title">此刻的生活</h1>
            <div class="slide-info"><a href="/vodsearch/year/2026.html">2026</a><a href="/vodsearch/area/%E5%A4%A7%E9%99%86.html">大陆</a><a href="/vodshow/14/class/%E9%83%BD%E5%B8%82.html">都市</a></div>
            <div class="slide-info"><strong>导演 :</strong><a>胡坤</a></div>
            <div class="slide-info"><strong>演员 :</strong><a>唐嫣</a><a>俞飞鸿</a></div>
            <div id="height_limit">测试剧情</div>
            <div class="anthology-tab"><a class="swiper-slide">官方📱</a></div>
            <ul class="anthology-list-play"><li><a href="/vodplay/205646-1-1.html">01</a></li></ul>
            <h2 class="this-name">相关影片</h2>
            <div class="public-list-box"><div class="public-list-div"><a class="public-list-exp" href="/voddetail/204755.html" title="今天是太阳雨"><img src="https://static.huarenlivewebsite.top/piccdn/olo/tv/204755_image.jpg" /></a></div><div class="public-list-button"><a class="time-title" href="/voddetail/204755.html" title="今天是太阳雨">今天是太阳雨</a></div></div>
            </body></html>
        """.trimIndent()
        val detail = HuarenokService.parseDetailHtml(detailHtml, "hrok_205646")
        assertEquals("205646", detail.id)
        assertEquals("6.3", detail.score)
        assertEquals("2026", detail.year)
        assertEquals("205646-1-1", detail.sourceGroups[0].episodes[0].playPath)
        assertEquals("204755", detail.relatedItems[0].id)

        val ecHtml = """
            <script>let ConFig={"MesData":{"episodeList":{"url":[{"from":"高性能","sid":1,"url":[{"nid":1}]},{"from":"超清4K[限免]","sid":3,"url":[{"nid":1}]}]}},"mt":"tok99","ad_duration_ms":22000,"url":""},box=${'$'}("#player");</script>
        """.trimIndent()
        val cfg = HuarenokService.extractPlayerConfig(ecHtml, "205646-1-1")
        assertEquals("tok99", cfg.mt)
        assertEquals(22000L, cfg.adDurationMs)
        assertEquals(2, cfg.lines.size)
        assertEquals("205646-3-1", cfg.lines[1].third)
    }

    @Test
    fun kkys20_urlsParsersAndMediaDetectionWorkCorrectly() {
        // vod id extraction (`kkys_` prefix + urls)
        assertEquals("337538", Kkys20Service.extractVodId("kkys_337538"))
        assertEquals("337538", Kkys20Service.extractVodId("https://www.kkys20.com/detail/337538.html"))
        assertEquals("337538", Kkys20Service.extractVodId("https://www.kkys20.com/play/337538-4-2118510.html"))
        assertEquals("337538-4-2118510", Kkys20Service.normalizePlayPath("/play/337538-4-2118510.html"))
        assertEquals(
            "https://www.kkys20.com/play/337538-4-2118510.html",
            Kkys20Service.playUrl("337538-4-2118510")
        )
        assertEquals("https://www.kkys20.com/detail/337538.html", Kkys20Service.detailUrl("kkys_337538"))
        assertEquals("kkys_337538", Kkys20VodItem("337538", "t", "", "").vodKey)

        // category urls: home / show filter page / label new
        assertEquals("https://www.kkys20.com/show/2------1.html", Kkys20Service.categoryUrl("2", 1))
        assertEquals("https://www.kkys20.com/show/2------3.html", Kkys20Service.categoryUrl("2", 3))
        assertEquals(
            "https://www.kkys20.com/show/1-%E5%89%A7%E6%83%85-%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86-%E5%9B%BD%E8%AF%AD-2025-4-2.html",
            Kkys20Service.categoryUrl(
                "1",
                2,
                com.dtvsteams.kkys20.Kkys20FilterState(
                    vodClass = "剧情",
                    area = "中国大陆",
                    lang = "国语",
                    year = "2025",
                    sortBy = "4"
                )
            )
        )
        assertEquals("https://www.kkys20.com/label/new.html", Kkys20Service.categoryUrl("new", 1))
        assertEquals("https://www.kkys20.com/new/2.html", Kkys20Service.categoryUrl("new", 2))
        assertEquals("https://www.kkys20.com/", Kkys20Service.categoryUrl("home", 1))

        val showFilterHtml = """
            <div class="filter-box fs-margin-section">
              <div class="filter-row">
                <div class="filter-row-side"><strong>类型:</strong></div>
                <div class="filter-row-main">
                  <a href="/show/1-----3-1.html" class="filter-item filter-item-active">类型</a>
                  <a href="/show/1-%E5%89%A7%E6%83%85----3-1.html" class="filter-item ">剧情</a>
                </div>
              </div>
              <div class="filter-row">
                <div class="filter-row-side"><strong>地区:</strong></div>
                <div class="filter-row-main">
                  <a href="/show/1-----3-1.html" class="filter-item filter-item-active">全部</a>
                  <a href="/show/1--%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86---3-1.html" class="filter-item ">大陆</a>
                </div>
              </div>
            </div>
            <a href="/detail/337538.html" class="v-item"><div class="v-item-title">泥面人</div></a>
            <div class="pagenation-box fs-margin-section"><a href="/show/1-----3-2.html" class="page-item-next">下一页</a></div>
        """.trimIndent()
        val parsedShow = Kkys20Service.parseCategoryHtml(showFilterHtml, 1)
        assertEquals(2, parsedShow.totalPages)
        assertEquals(listOf("class", "area"), parsedShow.filterGroups.map { it.key })
        assertEquals("全部", parsedShow.filterGroups[0].options[0].label)
        assertEquals("剧情", parsedShow.filterGroups[0].options[1].value)
        assertEquals("大陆", parsedShow.filterGroups[1].options[1].label)
        assertEquals("中国大陆", parsedShow.filterGroups[1].options[1].value)

        // search token scrape + search url
        val listingHtml = """<form><input type="hidden" name="t" value="tok-abc123"/></form>"""
        assertEquals("tok-abc123", Kkys20Service.extractSearchToken(listingHtml))
        assertEquals(
            "https://www.kkys20.com/search?k=%E7%B9%81%E8%8A%B1&t=tok-abc123",
            Kkys20Service.searchUrl("繁花", 1, "tok-abc123")
        )

        // emoji / media source detection
        assertEquals("🍫", ShowChannels.getEmoji("kkys20"))
        assertEquals("可可影視", ShowChannels.getShowName("kkys20"))
        assertEquals(MediaSourceKind.KKYS20, UiHelpers.detectMediaSource(episodeId = "kkys_337538"))
        assertEquals(MediaSourceKind.KKYS20, UiHelpers.detectMediaSource(showId = "kkys20"))
        assertEquals(MediaSourceKind.KKYS20, UiHelpers.detectMediaSource(url = "https://www.kkys20.com/play/337538-4-1.html"))

        val detailHtml = """
            <html><head><title>繁花 第一季 - 可可影视</title></head><body>
            <div class="detail-title"><strong>kkys.example.com</strong><strong>繁花 第一季</strong></div>
            <div class="detail-pic"><img data-original="https://img.kkys20.com/upload/337538.jpg" /></div>
            <a class="detail-tags-item" href="/search?year=2023">2023</a>
            <a class="detail-tags-item" href="/search?area=1">大陆</a>
            <div class="detail-desc">测试剧情简介</div>
            <div class="detail-info-row">
              <div class="detail-info-row-side">导演</div><div class="detail-info-row-main">王家卫</div>
            </div>
            <div class="detail-info-row">
              <div class="detail-info-row-side">演员</div><div class="detail-info-row-main">胡歌</div>
            </div>
            <div class="source-tabs">
              <a href="#" class="source-item source-item-active"><span class="source-item-label">4K</span><span class="source-item-sublabel">APP</span></a>
              <a href="#" class="source-item"><span class="source-item-label">FF线路</span></a>
            </div>
            <div class="episode-list">
              <a href="/play/337538-1-1.html" class="episode-item"><span>第01集</span></a>
              <a href="/play/337538-1-2.html" class="episode-item"><span>第02集</span></a>
            </div>
            <div class="episode-list">
              <a href="/play/337538-4-2118510.html" class="episode-item"><span>第01集</span></a>
            </div>
            <div class="section-box fs-margin-section">
              <div class="section-header-title">好片推荐</div>
              <a href="/detail/337538.html" class="v-item"><div class="v-item-title">繁花 第一季</div></a>
              <a href="/detail/4954.html" class="v-item"><div class="v-item-title">可可推薦影劇</div></a>
            </div>
            </body></html>
        """.trimIndent()
        val detail = Kkys20Service.parseDetailHtml(detailHtml, "kkys_337538")
        assertEquals("337538", detail.id)
        assertEquals("繁花 第一季", detail.title)
        assertEquals("https://img.kkys20.com/upload/337538.jpg", detail.posterUrl)
        assertEquals("2023", detail.year)
        assertEquals("大陆", detail.region)
        assertEquals("王家卫", detail.director)
        assertEquals("胡歌", detail.actors)
        assertEquals("测试剧情简介", detail.overview)
        // 2 source lines zipped with 2 episode-list blocks
        assertEquals(2, detail.sourceGroups.size)
        assertEquals("4K", detail.sourceGroups[0].name)
        assertEquals("APP", detail.sourceGroups[0].subtitle)
        assertEquals(2, detail.sourceGroups[0].episodes.size)
        assertEquals("337538-1-1", detail.sourceGroups[0].episodes[0].playPath)
        assertEquals("FF线路", detail.sourceGroups[1].name)
        assertEquals("337538-4-2118510", detail.sourceGroups[1].episodes[0].playPath)
        assertEquals("好片推薦", detail.relatedTitle)
        assertEquals(listOf("4954"), detail.relatedItems.map { it.id })

        // play page: direct m3u8
        val playHtml = """
            <script>const playSource = { src: "https://cdn.kkys20.com/hls/337538/index.m3u8", type: "hls" };</script>
        """.trimIndent()
        assertEquals("https://cdn.kkys20.com/hls/337538/index.m3u8", Kkys20Service.parsePlayStreamUrl(playHtml))

        // play page: APP-only 4K line -> empty (UI must advance to the next line)
        val appOnlyHtml = """<script>const playSource = { src: "", type: "hls" };</script>"""
        assertEquals("", Kkys20Service.parsePlayStreamUrl(appOnlyHtml))
        assertTrue(Kkys20Service.isAppOnlyPlayHtml(appOnlyHtml))

        // category page: no pagination widget -> itemCount >= 40 implies "more pages"
        val fortyCards = (1..40).joinToString("") { i ->
            """<a href="/detail/${1000 + i}.html" class="v-item"><div class="v-item-title">劇集$i</div></a>"""
        }
        val catPage = Kkys20Service.parseCategoryHtml(fortyCards, 3)
        assertEquals(40, catPage.items.size)
        assertEquals(3, catPage.currentPage)
        assertEquals(4, catPage.totalPages)
        assertEquals(9, Kkys20Service.parseCategoryHtml("<html></html>", 9).totalPages)

        // home: .section-box.fs-margin-section sections with a.v-item cards
        val homeHtml = """
            <div class="section-box fs-margin-section">
              <div class="section-header-title">熱門電影</div>
              <a href="/detail/337538.html" class="v-item">
                <div class="v-item-top-left"><span>9.2</span></div>
                <img data-original="https://img.kkys20.com/a.jpg" alt="繁花"/>
                <div class="v-item-bottom"><span>HD</span></div>
                <div class="v-item-title">繁花 第一季</div>
              </a>
              <a href="/detail/337538.html" class="v-item"><div class="v-item-title">重複卡片</div></a>
            </div>
            <div class="section-box fs-margin-section">
              <div class="section-header-title">熱門連續劇</div>
              <a href="/detail/400001.html" class="v-item">
                <div class="v-item-title" style="display: none">隱藏標題</div>
                <div class="v-item-title">新聞女王</div>
              </a>
            </div>
        """.trimIndent()
        val home = Kkys20Service.parseHomeHtml(homeHtml)
        assertEquals(2, home.size)
        assertEquals("熱門電影", home[0].title)
        assertEquals("1", home[0].typeId)
        assertEquals(1, home[0].items.size) // duplicate id de-duplicated
        assertEquals("繁花 第一季", home[0].items[0].title)
        assertEquals("9.2", home[0].items[0].score)
        assertEquals("HD", home[0].items[0].status)
        assertEquals("https://img.kkys20.com/a.jpg", home[0].items[0].posterUrl)
        assertEquals("2", home[1].typeId)
        assertEquals("新聞女王", home[1].items[0].title)

        // search: a.search-result-item cards (different markup)
        val searchHtml = """
            <a href="/detail/337538.html" class="search-result-item">
              <div class="search-result-item-header"><div>電視劇</div></div>
              <img data-original="https://img.kkys20.com/a.jpg"/>
              <div class="title">繁花 第一季</div>
              <div class="sub">豆瓣 8.7分</div>
            </a>
        """.trimIndent()
        val search = Kkys20Service.parseSearchHtml(searchHtml, 1)
        assertEquals(1, search.items.size)
        assertEquals("繁花 第一季", search.items[0].title)
        assertEquals("電視劇", search.items[0].categoryName)
        assertEquals("豆瓣 8.7分", search.items[0].score)
    }

    @Test
    fun girigiri_parsesIdsImagesListDetailAndPlaySources() {
        assertEquals("27117", com.dtvsteams.girigiri.GirigiriService.extractVodId("giri_27117"))
        assertEquals("27117", com.dtvsteams.girigiri.GirigiriService.extractVodId("https://ani.girigirilove.com/detail/27117"))
        assertEquals("27117", com.dtvsteams.girigiri.GirigiriService.extractVodId("27117-0-2"))

        assertEquals(
            "https://jpg.girigirilove.com/upload/vod/20260702-1/cover.webp",
            com.dtvsteams.girigiri.GirigiriService.normalizeImageUrl("upload/vod/20260702-1/cover.webp")
        )
        assertEquals(
            "https://jpg.girigirilove.com/upload/a.webp",
            com.dtvsteams.girigiri.GirigiriService.normalizeImageUrl("https://jpg.girigirilove.net/upload/a.webp")
        )

        val listJson = """
            {
              "code": 1,
              "info": {
                "total": 48,
                "rows": [
                  {
                    "vod_id": 27117,
                    "vod_name": "我家的弟弟们 &amp; 日常",
                    "vod_pic": "upload/vod/20260702-1/cover.webp",
                    "vod_score": "9.0",
                    "vod_remarks": "更新至22集",
                    "vod_actor": "大空直美",
                    "vod_area": "七月",
                    "vod_year": "2026"
                  }
                ]
              }
            }
        """.trimIndent()
        val page = com.dtvsteams.girigiri.GirigiriService.parseListJson(listJson, page = 1, limit = 24, fallbackCategory = "日番")
        assertEquals(2, page.totalPages)
        assertEquals(1, page.items.size)
        assertEquals("27117", page.items[0].id)
        assertEquals("giri_27117", page.items[0].vodKey)
        assertEquals("我家的弟弟们 & 日常", page.items[0].title)
        assertEquals("日番", page.items[0].categoryName)

        val detailJson = """
            {
              "code": 1,
              "info": {
                "vod_id": 26861,
                "type_id": 21,
                "vod_name": "鬼灭之刃：无限城篇",
                "vod_pic": "upload/vod/2025/cover.webp",
                "vod_score": "9.5",
                "vod_area": "七月",
                "vod_year": "2025",
                "vod_remarks": "1080P",
                "vod_content": "<p>鬼殺隊决战无限城。</p>",
                "vod_play_from": "chs${'$'}${'$'}${'$'}DB",
                "vod_play_url": "第01集${'$'}https://akua.girigirilove.com/chs/01/playlist.m3u8#第02集${'$'}https://akua.girigirilove.com/chs/02/playlist.m3u8${'$'}${'$'}${'$'}1080P${'$'}https://akua.girigirilove.com/db/01/playlist.m3u8"
              }
            }
        """.trimIndent()
        val detail = com.dtvsteams.girigiri.GirigiriService.parseDetailJson(detailJson, "giri_26861")
        assertEquals("26861", detail.id)
        assertEquals("劇場版", detail.categoryName)
        assertEquals("鬼殺隊决战无限城。", detail.overview)
        assertEquals(2, detail.sourceGroups.size)
        assertEquals("chs", detail.sourceGroups[0].name)
        assertEquals(2, detail.sourceGroups[0].episodes.size)
        assertEquals("https://akua.girigirilove.com/chs/01/playlist.m3u8", detail.sourceGroups[0].episodes[0].playPath)

        assertEquals("girigiri", com.dtvsteams.catalog.Parser.detectShowId("giri_27117"))
        assertEquals("GiriGiri愛", com.dtvsteams.catalog.ShowChannels.getShowName("girigiri"))
        assertEquals("🌸", com.dtvsteams.catalog.ShowChannels.getEmoji("girigiri"))
    }

    @Test
    fun kazumi_mapsBgmItemsScoresTitlesAndCatalogIds() {
        assertEquals("400602", com.dtvsteams.kazumi.KazumiService.extractSubjectId("kzmi_400602"))
        assertEquals("400602", com.dtvsteams.kazumi.KazumiService.extractSubjectId("https://bgm.tv/subject/400602"))
        assertEquals(
            "https://lain.bgm.tv/pic/cover/l/400602.jpg",
            com.dtvsteams.kazumi.KazumiService.upgradePosterUrl("http://lain.bgm.tv/pic/cover/l/400602.jpg")
        )
        val subj = JSONObject().apply {
            put("id", 400602)
            put("name", "葬送のフリーレン")
            put("name_cn", "葬送的芙莉莲")
            put("date", "2023-09-29")
            put("eps", 28)
            put("platform", "TV")
            put("summary", "<p>魔法冒險。</p>")
            put("rating", JSONObject().put("score", 8.6))
            put("images", JSONObject().put("large", "http://lain.bgm.tv/pic/cover/l/400602.jpg"))
        }
        val mapped = com.dtvsteams.kazumi.KazumiService.mapBgmSubjectItem(subj)
        assertNotNull(mapped)
        assertEquals("kzmi_400602", mapped!!.vodKey)
        assertEquals("8.6", mapped.score)
        assertEquals("全28話", mapped.status)

        val variants = com.dtvsteams.kazumi.KazumiService.titleVariants(subj)
        assertTrue(com.dtvsteams.kazumi.KazumiService.scoreCandidateTitle("葬送的芙莉莲", variants) >= 1000)
        assertTrue(com.dtvsteams.kazumi.KazumiService.scoreCandidateTitle("無關影片", variants) < 220)
        assertEquals("kazumi", com.dtvsteams.catalog.Parser.detectShowId("kzmi_400602"))
        assertEquals("Kazumi", com.dtvsteams.catalog.ShowChannels.getShowName("kazumi"))
        assertEquals("🍙", com.dtvsteams.catalog.ShowChannels.getEmoji("kazumi"))
    }

    @Test
    fun xifanacg_mapsAnimeRowsExtractsIdsAndDetectsCatalogMetadata() {
        assertEquals("3252", com.dtvsteams.xifanacg.XifanacgService.extractAnimeId("xfan_3252"))
        assertEquals("3252", com.dtvsteams.xifanacg.XifanacgService.extractAnimeId("https://next.xifanacg.com/anime/3252"))
        assertEquals("xifan:47463:4", com.dtvsteams.xifanacg.XifanacgService.playUrl("47463:4"))

        val row = JSONObject().apply {
            put("id", 3252)
            put("title", "葬送的芙莉莲 第二季")
            put("cover_url", "https://cdn.example.com/3252.jpg")
            put("bangumi_score", 8.7)
            put("is_finished", false)
            put("current_episodes", 10)
            put("total_episodes", 12)
            put("release_year", 2026)
            put("actors", JSONArray().put("种崎敦美").put("市之濑加那"))
            put("anime_type", JSONObject().put("id", 1).put("name", "连载新番"))
            put("description", "魔王倒下之後的旅程。")
        }
        val mapped = com.dtvsteams.xifanacg.XifanacgService.mapAnimeRow(row)
        assertNotNull(mapped)
        assertEquals("xfan_3252", mapped!!.vodKey)
        assertEquals("8.7", mapped.score)
        assertEquals("更新至第10話", mapped.status)
        assertEquals("连载新番", mapped.categoryName)
        assertEquals("种崎敦美 / 市之濑加那", mapped.actors)

        assertEquals("xifanacg", com.dtvsteams.catalog.Parser.detectShowId("xfan_3252"))
        assertEquals("稀飯動漫", com.dtvsteams.catalog.ShowChannels.getShowName("xifanacg"))
        assertEquals("🍜", com.dtvsteams.catalog.ShowChannels.getEmoji("xifanacg"))
    }

    @Test
    fun themes_all21PairsPresentWithContrast() {
        assertEquals(21, AppThemes.pairs.size)
        val defaultDark = AppThemes.byId("boardui", isDark = true)
        assertEquals("boardui", defaultDark.id)
        assertNotNull(defaultDark.accentForeground)
    }

    @Test
    fun updateManager_versionCompareAndTvAssetPick() {
        assertTrue(UpdateManager.isNewerVersion("1.16.0", "1.15.0"))
        assertFalse(UpdateManager.isNewerVersion("1.15.0", "1.15.0"))

        val assets = JSONArray().apply {
            put(JSONObject().apply {
                put("name", "dTVSteams-release.apk")
                put("browser_download_url", "https://example.com/mobile.apk")
                put("size", 50_000_000L)
            })
            put(JSONObject().apply {
                put("name", "dTVSteams-tv-release.apk")
                put("browser_download_url", "https://example.com/tv.apk")
                put("size", 6_000_000L)
            })
        }
        val (url, size) = UpdateManager.selectReleaseApkAsset(assets, isTv = true)
        assertEquals("https://example.com/tv.apk", url)
        assertEquals(6_000_000L, size)
    }

    @Test
    fun playbackRecord_formatsDuration() {
        assertEquals("01:05", PlaybackRecord.formatMs(65_000L))
        assertEquals("01:02:03", PlaybackRecord.formatMs(3_723_000L))
    }

    @Test
    fun smartResume_advancesPastCompletedPartsAndFindsInProgress() {
        val ep = CatalogEpisode(
            id = "ep_smart",
            title = "Test Show",
            date = "2026-12-02",
            url = "https://example.com/ep",
            parts = listOf(
                CatalogPart("Part 1", "u1", "Part 1"),
                CatalogPart("Part 2", "u2", "Part 2"),
                CatalogPart("Part 3", "u3", "Part 3")
            )
        )
        val records = mapOf(
            "Part 1" to PlaybackRecord("ep_smart", "Part 1", 0, 1_900_000L, 2_000_000L, 1_000L, episodeTitle = "Test Show"),
            "Part 2" to PlaybackRecord("ep_smart", "Part 2", 1, 120_000L, 2_000_000L, 2_000L, episodeTitle = "Test Show")
        )
        assertEquals(1, UiHelpers.resolveSmartResumePartIndex(ep) { _, label -> records[label] })

        val onlyCompletedPart1 = mapOf(
            "Part 1" to PlaybackRecord("ep_smart", "Part 1", 0, 1_950_000L, 2_000_000L, 1_000L, episodeTitle = "Test Show")
        )
        assertEquals(1, UiHelpers.resolveSmartResumePartIndex(ep) { _, label -> onlyCompletedPart1[label] })
    }

    @Test
    fun duboku_dbkkPlayUrlAndDbkpExtraction() {
        assertEquals("https://www.dbkk.cc/play/123-1-1", DubokuService.playUrl("/play/123-1-1"))
        val iframeHtml = """<script>var u = '/dbkp/999/hk_01';</script>"""
        assertEquals("/dbkp/999/hk_01", DubokuService.extractDbkpPath(iframeHtml))
    }

    @Test
    fun downloadManager_buildHeadersCoversKkys20AndMoonci() {
        val kkHeaders = com.dtvsteams.services.DownloadManager.buildHeaders(
            partUrl = "https://www.kkys20.com/play/317638-2-1.html",
            streamUrl = "https://cdn.kkys20.test/index.m3u8",
            showId = "kkys20"
        )
        assertEquals("https://www.kkys20.com/detail/317638.html", kkHeaders["Referer"])
        assertEquals("https://www.kkys20.com", kkHeaders["Origin"])

        val moonciHeaders = com.dtvsteams.services.DownloadManager.buildHeaders(
            partUrl = "moonci:/vodplay/123-1-1.html",
            streamUrl = "https://cdn.example.com/anime/ep1.m3u8",
            showId = "kazumi"
        )
        assertEquals("https://www.moonci.com/", moonciHeaders["Referer"])
        assertEquals("https://www.moonci.com", moonciHeaders["Origin"])
    }

    @Test
    fun kazumi_fallbackIdsAndDetailUrlsWorkCorrectly() {
        assertEquals("giri_27204", com.dtvsteams.kazumi.KazumiService.extractSubjectId("kzmi_giri_27204"))
        assertEquals("xifan_3476", com.dtvsteams.kazumi.KazumiService.extractSubjectId("kzmi_xifan_3476"))
        assertEquals(
            "https://ani.girigirilove.com/detail/27204",
            com.dtvsteams.kazumi.KazumiService.detailUrl("giri_27204")
        )
        assertEquals(
            "https://next.xifanacg.com/anime/3476",
            com.dtvsteams.kazumi.KazumiService.detailUrl("xifan_3476")
        )
    }

    @Test
    fun tvApp_disablesAndRemovesBackgroundPlayService() {
        val manifest = java.io.File("src/main/AndroidManifest.xml").let {
            if (it.exists()) it else java.io.File("tv-app/src/main/AndroidManifest.xml")
        }.readText(Charsets.UTF_8)
        assertFalse(manifest.contains("BackgroundAudioService"))
        assertFalse(manifest.contains("FOREGROUND_SERVICE_MEDIA_PLAYBACK"))

        val hasBackgroundAudioClass = runCatching {
            Class.forName("com.dtvsteams.services.BackgroundAudioService")
        }.isSuccess
        assertFalse(hasBackgroundAudioClass)

        val settingsHasBackgroundPlay = com.dtvsteams.services.SettingsManager::class.java
            .declaredFields
            .any { it.name == "backgroundPlay" }
        assertFalse(settingsHasBackgroundPlay)
    }

    @Test
    fun xifanacg_sortSourcesPrioritizesFastLinesAheadOfMoedot() {
        val raw = org.json.JSONArray("""
            [
              {"id": 4, "code": "xfxf1", "name": "稀饭新番主线-1"},
              {"id": 1, "code": "AL", "name": "稀饭新番主线-2"},
              {"id": 2, "code": "CS", "name": "稀饭备用-1"}
            ]
        """.trimIndent())
        val sorted = com.dtvsteams.xifanacg.XifanacgService.sortSources(raw)
        assertEquals(listOf("AL", "CS", "xfxf1"), sorted.map { it.optString("code") })
    }

    @Test
    fun duboku_decodePlayerUrlHandlesBase64AndUnescape() {
        val rawUrl = "https://vid.dbokutv.com/20261211/test/chunklist.m3u8?a=1&b=2"
        val encoded = java.util.Base64.getEncoder().encodeToString(
            rawUrl.toByteArray(Charsets.UTF_8)
        )
        assertEquals(rawUrl, DubokuService.decodePlayerUrl(encoded, encrypt = 2))
        assertEquals(rawUrl, DubokuService.decodePlayerUrl(rawUrl, encrypt = 0))
    }
}
