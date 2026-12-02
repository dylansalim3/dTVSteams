package com.dtvsteams.services

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PrecacheManagerTest {
    @Test
    fun settingsDefaultAndToggleWork() {
        assertTrue(SettingsManager.precacheEnabled)

        SettingsManager.setPrecacheEnabled(false)
        assertFalse(SettingsManager.precacheEnabled)

        SettingsManager.setPrecacheEnabled(true)
        assertTrue(SettingsManager.precacheEnabled)
    }

    @Test
    fun computeCachedPercentHandlesDurationAndFallback() {
        assertEquals(25, MediaPrecacheManager.computeCachedPercent(25_000L, 100_000L, 0))
        assertEquals(100, MediaPrecacheManager.computeCachedPercent(120_000L, 100_000L, 0))
        assertEquals(0, MediaPrecacheManager.computeCachedPercent(-1L, 100_000L, 0))
        assertEquals(18, MediaPrecacheManager.computeCachedPercent(0L, 0L, 18))
        assertEquals(100, MediaPrecacheManager.computeCachedPercent(0L, -1L, 140))
    }

    @Test
    fun downloadManagerSanitizesFilenamesAndParsesM3u8Segments() {
        val name = DownloadManager.buildSanitizedFilename("綜藝玩很大", "2026-12-01 宜蘭/特輯:測試", "Part 1")
        assertEquals("綜藝玩很大_2026-12-01_宜蘭_特輯_測試_Part_1", name)

        val segs = DownloadManager.parseM3u8Segments(
            "https://cdn.example.com/hls/master.m3u8",
            """
            #EXTM3U
            #EXT-X-TARGETDURATION:6
            #EXTINF:6.0,
            seg_000.ts
            #EXTINF:6.0,
            https://cdn2.example.com/seg_001.ts
            """.trimIndent()
        )
        assertEquals(
            listOf(
                "https://cdn.example.com/hls/seg_000.ts",
                "https://cdn2.example.com/seg_001.ts"
            ),
            segs
        )
    }
}
