package com.dtvsteams

import com.dtvsteams.kubb.KubbService
import kotlinx.coroutines.runBlocking
import org.junit.Assume
import java.net.HttpURLConnection
import java.net.URL
import org.junit.Test

class KubbLiveProbeTest {
    @Test
    fun probeLiveKubbFlow() = runBlocking {
        val svc = KubbService()
        val sections = runCatching { svc.fetchHome() }.getOrElse { err ->
            println("Skipping live Kubb CI probe (home unavailable): ${err.message}")
            Assume.assumeTrue("Live Kubb endpoint unreachable from runner", false)
            return@runBlocking
        }
        println("HOME sections: ${sections.size}")
        for (sec in sections.take(4)) {
            val card = sec.items.firstOrNull() ?: continue
            val detail = svc.fetchDetail(card.key)
            val ep = detail.languageGroups.firstOrNull()?.episodes?.firstOrNull() ?: continue
            val streamUrl = svc.fetchPlayStreamUrl(KubbService.playUrl(ep.key))
            println("[${sec.categoryId}] ${card.key} -> ep=${ep.key} stream=$streamUrl")
            if (streamUrl != null && (streamUrl.startsWith("http://") || streamUrl.startsWith("https://"))) {
                val baseUrl = URL(streamUrl)
                val conn = (baseUrl.openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = true
                    setRequestProperty("Referer", "https://www.kubb.tv/")
                    setRequestProperty("Origin", "https://www.kubb.tv")
                    setRequestProperty("User-Agent", com.dtvsteams.core.HttpClientProvider.DEFAULT_MOBILE_UA)
                }
                val code = conn.responseCode
                val body = conn.inputStream.bufferedReader().readText()
                val segs = body.lines().filter { it.isNotBlank() && !it.startsWith("#") }.take(5)
                println("  m3u8 HTTP=$code len=${body.length} firstLines=${body.lines().take(5).joinToString(" | ")}")
                for (seg in segs) {
                    val segUrl = URL(baseUrl, seg)
                    val sc = (segUrl.openConnection() as HttpURLConnection).apply {
                        instanceFollowRedirects = true
                        setRequestProperty("Referer", "https://www.kubb.tv/")
                        setRequestProperty("Origin", "https://www.kubb.tv")
                        setRequestProperty("User-Agent", com.dtvsteams.core.HttpClientProvider.DEFAULT_MOBILE_UA)
                    }
                    println("  seg ${segUrl.host} -> HTTP ${sc.responseCode} ctype=${sc.contentType} len=${sc.contentLengthLong}")
                    sc.disconnect()
                }
                conn.disconnect()
            }
        }
    }
}
