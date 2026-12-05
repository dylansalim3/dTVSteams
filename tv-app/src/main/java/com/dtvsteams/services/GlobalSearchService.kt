package com.dtvsteams.services

import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.Parser
import com.dtvsteams.catalog.ShowChannels
import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.duboku.DubokuService
import com.dtvsteams.girigiri.GirigiriService
import com.dtvsteams.girigiri.toUnifiedCard
import com.dtvsteams.huarenok.HuarenokService
import com.dtvsteams.kazumi.KazumiService
import com.dtvsteams.kazumi.toUnifiedCard
import com.dtvsteams.kkys20.Kkys20Service
import com.dtvsteams.kkys20.toUnifiedCard
import com.dtvsteams.kubb.KubbService
import com.dtvsteams.nunuyy.NunuyyService
import com.dtvsteams.ui.UnifiedVodCard
import com.dtvsteams.ui.VodPortalType
import com.dtvsteams.xifanacg.XifanacgService
import com.dtvsteams.xifanacg.toUnifiedCard
import com.dtvsteams.xiaobao.XiaobaoService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

enum class GlobalSearchSourceId(
    val id: String,
    val label: String,
    val emoji: String,
    val portalType: VodPortalType?
) {
    DUBOKU("duboku", "獨播庫", "🎬", VodPortalType.DUBOKU),
    KUBB("kubb", "酷播", "🎥", VodPortalType.KUBB),
    XIAOBAO("xiaobao", "小寶影院", "🍿", VodPortalType.XIAOBAO),
    NUNUYY("nunuyy", "努努影院", "🎞️", VodPortalType.NUNUYY),
    HUARENOK("huarenok", "華人影院", "🏮", VodPortalType.HUARENOK),
    KKYS20("kkys20", "可可影視", "🍫", VodPortalType.KKYS20),
    GIRIGIRI("girigiri", "GiriGiri愛", "🌸", VodPortalType.GIRIGIRI),
    KAZUMI("kazumi", "Kazumi", "🍙", VodPortalType.KAZUMI),
    XIFANACG("xifanacg", "稀飯動漫", "🍜", VodPortalType.XIFANACG),
    TV("tv", "台灣綜藝", "📺", null);

    companion object {
        fun fromPortalType(portalType: VodPortalType): GlobalSearchSourceId = when (portalType) {
            VodPortalType.DUBOKU -> DUBOKU
            VodPortalType.KUBB -> KUBB
            VodPortalType.XIAOBAO -> XIAOBAO
            VodPortalType.NUNUYY -> NUNUYY
            VodPortalType.HUARENOK -> HUARENOK
            VodPortalType.KKYS20 -> KKYS20
            VodPortalType.GIRIGIRI -> GIRIGIRI
            VodPortalType.KAZUMI -> KAZUMI
            VodPortalType.XIFANACG -> XIFANACG
        }
    }
}

enum class GlobalSearchStatus { LOADING, DONE, ERROR }

data class GlobalSearchResultItem(
    val source: GlobalSearchSourceId,
    val card: UnifiedVodCard,
    val tvEpisode: CatalogEpisode? = null
)

data class GlobalSearchSourceGroup(
    val source: GlobalSearchSourceId,
    val status: GlobalSearchStatus,
    val items: List<GlobalSearchResultItem> = emptyList()
)

object GlobalSearchService {
    @Volatile
    var testSearchOverride: (suspend (GlobalSearchSourceId, String) -> List<GlobalSearchResultItem>)? = null

    fun buildOrderedOtherSources(activeSource: GlobalSearchSourceId): List<GlobalSearchSourceId> =
        GlobalSearchSourceId.entries.filter { it != activeSource }

    fun createInitialGroups(sources: List<GlobalSearchSourceId>): List<GlobalSearchSourceGroup> =
        sources.map { GlobalSearchSourceGroup(source = it, status = GlobalSearchStatus.LOADING) }

    fun matchTvEpisodes(episodes: List<CatalogEpisode>, query: String): List<GlobalSearchResultItem> {
        val q = query.trim().lowercase()
        if (q.isEmpty()) return emptyList()
        val out = mutableListOf<GlobalSearchResultItem>()
        val seen = hashSetOf<String>()
        for (ep in episodes) {
            if (ep.id.isEmpty() || !seen.add(ep.id)) continue
            val hay = "${ep.title} ${ep.date} ${ep.showName}".lowercase()
            if (!hay.contains(q)) continue
            out += GlobalSearchResultItem(
                source = GlobalSearchSourceId.TV,
                card = UnifiedVodCard(
                    id = ep.id,
                    title = ep.title,
                    detailUrl = ep.url,
                    posterUrl = ep.poster.ifEmpty { ep.backdrop },
                    score = "",
                    status = ep.date.ifEmpty { ep.duration },
                    actors = ep.showName
                ),
                tvEpisode = ep
            )
        }
        return out
    }

    suspend fun searchSource(
        source: GlobalSearchSourceId,
        query: String,
        loadedTvEpisodes: List<CatalogEpisode> = emptyList()
    ): List<GlobalSearchResultItem> {
        val clean = query.trim()
        if (clean.isEmpty()) return emptyList()
        testSearchOverride?.let { handler -> return handler(source, clean) }

        return when (source) {
            GlobalSearchSourceId.DUBOKU -> {
                val r = DubokuService().search(clean, 1)
                r.items.map {
                    GlobalSearchResultItem(
                        source,
                        UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                    )
                }
            }
            GlobalSearchSourceId.KUBB -> {
                val r = KubbService().search(clean, 1)
                r.items.map {
                    GlobalSearchResultItem(
                        source,
                        UnifiedVodCard(it.key, it.title, "", it.posterUrl, it.score, it.status, it.actors)
                    )
                }
            }
            GlobalSearchSourceId.XIAOBAO -> {
                val r = XiaobaoService().search(clean, 1)
                r.items.map {
                    GlobalSearchResultItem(
                        source,
                        UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                    )
                }
            }
            GlobalSearchSourceId.NUNUYY -> {
                val r = NunuyyService().search(clean, 1)
                r.items.map {
                    GlobalSearchResultItem(
                        source,
                        UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                    )
                }
            }
            GlobalSearchSourceId.HUARENOK -> {
                val r = HuarenokService().search(clean, 1)
                r.items.map {
                    GlobalSearchResultItem(
                        source,
                        UnifiedVodCard(it.id, it.title, it.detailUrl, it.posterUrl, it.score, it.status, it.actors)
                    )
                }
            }
            GlobalSearchSourceId.KKYS20 -> {
                val r = Kkys20Service().search(clean, 1)
                r.items.map { GlobalSearchResultItem(source, it.toUnifiedCard()) }
            }
            GlobalSearchSourceId.GIRIGIRI -> {
                val r = GirigiriService().search(clean, 1)
                r.items.map { GlobalSearchResultItem(source, it.toUnifiedCard()) }
            }
            GlobalSearchSourceId.KAZUMI -> {
                val r = KazumiService().search(clean, 1)
                r.items.map { GlobalSearchResultItem(source, it.toUnifiedCard()) }
            }
            GlobalSearchSourceId.XIFANACG -> {
                val r = XifanacgService().search(clean, 1)
                r.items.map { GlobalSearchResultItem(source, it.toUnifiedCard()) }
            }
            GlobalSearchSourceId.TV -> searchTvSource(clean, loadedTvEpisodes)
        }
    }

    private suspend fun searchTvSource(
        query: String,
        loadedTvEpisodes: List<CatalogEpisode>
    ): List<GlobalSearchResultItem> = coroutineScope {
        val collected = mutableListOf<CatalogEpisode>()
        collected.addAll(loadedTvEpisodes)
        val perChannel = ShowChannels.all.map { ch ->
            async(Dispatchers.IO) {
                runCatching {
                    val (code, html) = HttpClientProvider.getString(
                        ch.pageUrl(1),
                        mapOf("User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA),
                        8L
                    )
                    if (code == 200) {
                        val parsed = Parser.parseList(html, showId = ch.id, defaultShowName = ch.name)
                        if (parsed.isNotEmpty()) return@runCatching parsed
                    }
                    ch.fallbackEpisodes
                }.getOrElse { ch.fallbackEpisodes }
            }
        }.awaitAll()
        for (list in perChannel) {
            collected.addAll(list)
        }
        matchTvEpisodes(collected, query)
    }

    suspend fun runAcrossSources(
        query: String,
        sources: List<GlobalSearchSourceId>,
        loadedTvEpisodes: List<CatalogEpisode> = emptyList(),
        isCancelled: () -> Boolean = { false },
        onSourceResolved: (GlobalSearchSourceGroup) -> Unit
    ): List<GlobalSearchSourceGroup> = coroutineScope {
        val clean = query.trim()
        if (clean.isEmpty()) return@coroutineScope emptyList()

        sources.map { source ->
            async(Dispatchers.IO) {
                val group = runCatching {
                    val items = withTimeoutOrNull(12_000L) {
                        searchSource(source, clean, loadedTvEpisodes)
                    }
                    if (items != null) {
                        GlobalSearchSourceGroup(source, GlobalSearchStatus.DONE, items)
                    } else {
                        GlobalSearchSourceGroup(source, GlobalSearchStatus.ERROR)
                    }
                }.getOrElse {
                    GlobalSearchSourceGroup(source, GlobalSearchStatus.ERROR)
                }
                if (!isCancelled()) {
                    onSourceResolved(group)
                }
                group
            }
        }.awaitAll()
    }
}
