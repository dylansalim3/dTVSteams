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
    fun showChannels_matchAll5VarietyShows() {
        assertEquals(5, ShowChannels.all.size)
        assertEquals("mr_player", ShowChannels.defaultChannel.id)
        assertEquals("🎬", ShowChannels.getEmoji("dbku"))
        assertEquals("🎥", ShowChannels.getEmoji("kubb"))
        assertEquals("🍿", ShowChannels.getEmoji("xiaobao"))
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
        assertTrue(url.contains("/movie/show/202/"))
        assertTrue(url.contains("/by/hits/page/2.html"))

        val playHtml = """
            <script>var player_aaaa={"url":"https://x.example.com/stream.m3u8","encrypt":0};</script>
        """.trimIndent()
        assertEquals("https://x.example.com/stream.m3u8", XiaobaoService.parsePlayStreamUrl(playHtml))
        assertNull(XiaobaoService.parsePlayStreamUrl("<html></html>"))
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
}
