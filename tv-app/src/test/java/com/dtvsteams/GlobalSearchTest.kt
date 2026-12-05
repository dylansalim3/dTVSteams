package com.dtvsteams

import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.services.GlobalSearchResultItem
import com.dtvsteams.services.GlobalSearchService
import com.dtvsteams.services.GlobalSearchSourceId
import com.dtvsteams.services.GlobalSearchStatus
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.ui.UnifiedVodCard
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class GlobalSearchTest {
    @Before
    fun setUp() {
        SettingsManager.resetForTesting(globalSearchEnabled = true)
        GlobalSearchService.testSearchOverride = null
    }

    @After
    fun tearDown() {
        GlobalSearchService.testSearchOverride = null
    }

    @Test
    fun settingsManager_globalSearchDefaultsTrueAndToggles() {
        assertTrue(SettingsManager.globalSearchEnabled)
        SettingsManager.setGlobalSearchEnabled(false)
        assertFalse(SettingsManager.globalSearchEnabled)
        SettingsManager.setGlobalSearchEnabled(true)
        assertTrue(SettingsManager.globalSearchEnabled)
    }

    @Test
    fun buildOrderedOtherSources_excludesActiveAndCoversAllTenSources() {
        for (source in GlobalSearchSourceId.entries) {
            val others = GlobalSearchService.buildOrderedOtherSources(source)
            assertFalse(others.contains(source))
            assertEquals(GlobalSearchSourceId.entries.size - 1, others.size)
        }
    }

    @Test
    fun matchTvEpisodes_matchesTitleDateShowNameAndDeduplicates() {
        val eps = listOf(
            CatalogEpisode(
                id = "ep-1",
                title = "綜藝玩很大 2026-11-08 台北站",
                date = "2026-11-08",
                url = "https://example.com/1",
                showName = "綜藝玩很大"
            ),
            CatalogEpisode(
                id = "ep-1",
                title = "Duplicate ID",
                date = "2026-11-08",
                url = "https://example.com/1",
                showName = "綜藝玩很大"
            ),
            CatalogEpisode(
                id = "ep-2",
                title = "飢餓遊戲 澎湖特輯",
                date = "2026-10-01",
                url = "https://example.com/2",
                showName = "飢餓遊戲"
            )
        )
        val byLocation = GlobalSearchService.matchTvEpisodes(eps, "台北")
        assertEquals(1, byLocation.size)
        assertEquals("ep-1", byLocation[0].card.id)
        assertEquals(GlobalSearchSourceId.TV, byLocation[0].source)

        val byShow = GlobalSearchService.matchTvEpisodes(eps, "飢餓遊戲")
        assertEquals(1, byShow.size)
        assertEquals("ep-2", byShow[0].card.id)
    }

    @Test
    fun runAcrossSources_resolvesConcurrentlyAndIsolatesErrors() = runBlocking {
        GlobalSearchService.testSearchOverride = { source, query ->
            when (source) {
                GlobalSearchSourceId.KUBB -> throw RuntimeException("Simulated error")
                GlobalSearchSourceId.GIRIGIRI -> listOf(
                    GlobalSearchResultItem(
                        source = source,
                        card = UnifiedVodCard(
                            id = "giri-1",
                            title = "Giri全局測試動畫 ($query)",
                            detailUrl = "https://example.com/giri-1",
                            score = "9.4",
                            status = "全12話"
                        )
                    )
                )
                else -> emptyList()
            }
        }

        val resolved = mutableListOf<GlobalSearchSourceId>()
        val groups = GlobalSearchService.runAcrossSources(
            query = "測試",
            sources = GlobalSearchService.buildOrderedOtherSources(GlobalSearchSourceId.DUBOKU),
            onSourceResolved = { grp ->
                synchronized(resolved) { resolved.add(grp.source) }
            }
        )

        assertEquals(GlobalSearchSourceId.entries.size - 1, groups.size)
        assertEquals(groups.size, resolved.size)

        val kubb = groups.first { it.source == GlobalSearchSourceId.KUBB }
        assertEquals(GlobalSearchStatus.ERROR, kubb.status)

        val giri = groups.first { it.source == GlobalSearchSourceId.GIRIGIRI }
        assertEquals(GlobalSearchStatus.DONE, giri.status)
        assertEquals("Giri全局測試動畫 (測試)", giri.items.single().card.title)
    }
}
