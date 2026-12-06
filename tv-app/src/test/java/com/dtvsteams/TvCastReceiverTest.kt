package com.dtvsteams

import com.dtvsteams.services.GlobalSearchSourceId
import com.dtvsteams.services.TvCastControlCommand
import com.dtvsteams.services.TvCastParser
import com.dtvsteams.services.TvCastPayload
import com.dtvsteams.services.TvCastReceiver
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

class TvCastReceiverTest {
    private var receiver: TvCastReceiver? = null

    @After
    fun tearDown() {
        receiver?.stop()
        receiver = null
    }

    @Test
    fun parseCastLink_handlesAllPortalDetailRoutes() {
        val portals = listOf(
            GlobalSearchSourceId.DUBOKU,
            GlobalSearchSourceId.KUBB,
            GlobalSearchSourceId.XIAOBAO,
            GlobalSearchSourceId.NUNUYY,
            GlobalSearchSourceId.HUARENOK,
            GlobalSearchSourceId.KKYS20,
            GlobalSearchSourceId.GIRIGIRI,
            GlobalSearchSourceId.KAZUMI,
            GlobalSearchSourceId.XIFANACG
        )
        for (portal in portals) {
            val payload = TvCastParser.parseCastLink(
                "https://dtvsteams.pages.dev/${portal.id}/v/test-id-99?part=2",
                titleOverride = "測試影片"
            )
            assertNotNull("Expected payload for ${portal.id}", payload)
            assertEquals(portal, payload?.source)
            assertEquals("test-id-99", payload?.id)
            assertEquals("測試影片", payload?.title)
        }
    }

    @Test
    fun parseCastLink_handlesTvWatchAndDirectUrls() {
        val tvPayload = TvCastParser.parseCastLink(
            "https://dtvsteams.pages.dev/shows/mr_player/watch?ep=https%3A%2F%2Fsrgoideas.com%2Fmr-player-2026%2F&part=3",
            titleOverride = "綜藝玩很大"
        )
        assertNotNull(tvPayload)
        assertEquals(GlobalSearchSourceId.TV, tvPayload?.source)
        assertEquals("mr_player", tvPayload?.showId)
        assertEquals("https://srgoideas.com/mr-player-2026/", tvPayload?.id)
        assertEquals(2, tvPayload?.partIndex)

        val directDuboku = TvCastParser.parseCastLink("https://www.dbku.tv/voddetail/12345.html")
        assertNotNull(directDuboku)
        assertEquals(GlobalSearchSourceId.DUBOKU, directDuboku?.source)
        assertEquals("12345", directDuboku?.id)

        assertNull(TvCastParser.parseCastLink(""))
    }

    @Test
    fun parseCastJson_parsesStructuredAndFallbackLinkPayloads() {
        val structured = TvCastParser.parseCastJson(
            """{"source":"kubb","id":"k888","title":"慶餘年","posterUrl":"https://img/p.jpg","partIndex":1}"""
        )
        assertNotNull(structured)
        assertEquals(GlobalSearchSourceId.KUBB, structured?.source)
        assertEquals("k888", structured?.id)
        assertEquals("慶餘年", structured?.title)
        assertEquals("https://img/p.jpg", structured?.posterUrl)
        assertEquals(1, structured?.partIndex)

        val linkOnly = TvCastParser.parseCastJson(
            """{"link":"https://dtvsteams.pages.dev/nunuyy/v/4567","title":"玫瑰的故事"}"""
        )
        assertNotNull(linkOnly)
        assertEquals(GlobalSearchSourceId.NUNUYY, linkOnly?.source)
        assertEquals("4567", linkOnly?.id)
        assertEquals("玫瑰的故事", linkOnly?.title)
    }

    @Test
    fun liveHttpServer_respondsToPingHomeAndCast() {
        val received = AtomicReference<TvCastPayload?>()
        val latch = CountDownLatch(1)
        val srv = TvCastReceiver(
            deviceNameProvider = { "Test Android TV" },
            onCastReceived = { payload ->
                received.set(payload)
                latch.countDown()
            }
        )
        receiver = srv
        srv.start(preferredHttpPort = 0, discoveryPort = 0)
        assertTrue(srv.isRunning)
        assertTrue(srv.port > 0)

        // 1. GET /ping
        val pingConn = (URL("http://127.0.0.1:${srv.port}/ping").openConnection() as HttpURLConnection).apply {
            connectTimeout = 2000
            readTimeout = 2000
        }
        assertEquals(200, pingConn.responseCode)
        val pingBody = pingConn.inputStream.bufferedReader().use { it.readText() }
        assertTrue(pingBody.contains(""""ok":true"""))
        assertTrue(pingBody.contains("dtvsteams-tv"))
        assertTrue(pingBody.contains("Test Android TV"))

        // 2. GET /?link=...
        val homeConn = (URL(
            "http://127.0.0.1:${srv.port}/?link=https%3A%2F%2Fdtvsteams.pages.dev%2Fduboku%2Fv%2F777"
        ).openConnection() as HttpURLConnection).apply {
            connectTimeout = 2000
            readTimeout = 2000
        }
        assertEquals(200, homeConn.responseCode)
        val homeHtml = homeConn.inputStream.bufferedReader().use { it.readText() }
        assertTrue(homeHtml.contains("傳送到電視開播"))
        assertTrue(homeHtml.contains("""id="link""""))
        assertTrue(homeHtml.contains("/cast"))

        // 3. POST /cast
        val castConn = (URL("http://127.0.0.1:${srv.port}/cast").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 2000
            readTimeout = 2000
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
        }
        castConn.outputStream.use { os ->
            os.write("""{"source":"duboku","id":"777","title":"繁花"}""".toByteArray(Charsets.UTF_8))
        }
        assertEquals(200, castConn.responseCode)
        val castBody = castConn.inputStream.bufferedReader().use { it.readText() }
        assertTrue(castBody.contains(""""ok":true"""))

        assertTrue(latch.await(3, TimeUnit.SECONDS))
        val captured = received.get()
        assertNotNull(captured)
        assertEquals(GlobalSearchSourceId.DUBOKU, captured?.source)
        assertEquals("777", captured?.id)
        assertEquals("繁花", captured?.title)
    }

    @Test
    fun liveHttpServer_handlesRemotePlaybackControlCommands() {
        val capturedCmd = AtomicReference<TvCastControlCommand?>()
        val latch = CountDownLatch(1)
        val srv = TvCastReceiver(
            deviceNameProvider = { "Test Android TV" },
            onCastReceived = {},
            onControlReceived = { cmd ->
                capturedCmd.set(cmd)
                latch.countDown()
            }
        )
        receiver = srv
        srv.start(preferredHttpPort = 0, discoveryPort = 0)

        val ctrlConn = (URL("http://127.0.0.1:${srv.port}/cast").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 2000
            readTimeout = 2000
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
        }
        ctrlConn.outputStream.use { os ->
            os.write("""{"type":"control","command":"seekBy","deltaSec":10}""".toByteArray(Charsets.UTF_8))
        }
        assertEquals(200, ctrlConn.responseCode)
        val body = ctrlConn.inputStream.bufferedReader().use { it.readText() }
        assertTrue(body.contains(""""type":"control""""))
        assertTrue(latch.await(3, TimeUnit.SECONDS))
        assertEquals("seekBy", capturedCmd.get()?.command)
        assertEquals(10, capturedCmd.get()?.deltaSec)
    }
}
