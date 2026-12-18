package com.dtvsteams.services

import android.content.Context
import android.os.StatFs
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.CatalogPart
import com.dtvsteams.catalog.Parser
import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.duboku.DubokuService
import com.dtvsteams.huarenok.HuarenokService
import com.dtvsteams.kazumi.KazumiService
import com.dtvsteams.kkys20.Kkys20Service
import com.dtvsteams.kubb.KubbService
import com.dtvsteams.nunuyy.NunuyyService
import com.dtvsteams.xiaobao.XiaobaoService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.URI
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.ConcurrentHashMap

enum class TvDownloadStatus(val key: String) {
    IDLE("idle"),
    DOWNLOADING("downloading"),
    PAUSED("paused"),
    COMPLETED("completed"),
    FAILED("failed");

    companion object {
        fun fromKey(raw: String?): TvDownloadStatus =
            entries.firstOrNull { it.key.equals(raw, ignoreCase = true) } ?: IDLE
    }
}

data class TvDownloadItem(
    val id: String,
    val episodeId: String,
    val episodeTitle: String,
    val showId: String,
    val showName: String,
    val partIndex: Int,
    val partLabel: String,
    val partUrl: String,
    val streamUrl: String,
    val localFilePath: String,
    val date: String = "",
    val totalBytes: Long = 0L,
    val downloadedBytes: Long = 0L,
    val status: TvDownloadStatus = TvDownloadStatus.IDLE,
    val error: String? = null,
    val speedBytesPerSec: Long = 0L,
    val updatedAt: Long = System.currentTimeMillis()
) {
    val progressFraction: Float
        get() = when {
            status == TvDownloadStatus.COMPLETED -> 1f
            totalBytes > 0L -> (downloadedBytes.toFloat() / totalBytes.toFloat()).coerceIn(0f, 1f)
            else -> 0f
        }

    val progressPercent: Int
        get() = (progressFraction * 100f).toInt().coerceIn(0, 100)
}

object DownloadManager {
    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    private val items = ConcurrentHashMap<String, TvDownloadItem>()
    private val activeJobs = ConcurrentHashMap<String, Job>()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private var metaFile: File? = null
    private var downloadsDir: File? = null
    @Volatile
    private var initialized = false

    fun itemId(episodeId: String, partIndex: Int): String = "$episodeId::$partIndex"

    fun addListener(listener: () -> Unit) {
        listeners.addIfAbsent(listener)
    }

    fun removeListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    private fun notifyListeners() {
        listeners.forEach { runCatching { it() } }
    }

    @Synchronized
    fun init(context: Context) {
        if (initialized) return
        val appCtx = context.applicationContext
        val dir = appCtx.getExternalFilesDir("downloads") ?: File(appCtx.filesDir, "downloads")
        if (!dir.exists()) dir.mkdirs()
        downloadsDir = dir

        val file = File(appCtx.filesDir, "downloads.json")
        metaFile = file
        if (file.exists()) {
            runCatching {
                val arr = JSONArray(file.readText(Charsets.UTF_8))
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val rawStatus = TvDownloadStatus.fromKey(obj.optString("status"))
                    val normalizedStatus = if (rawStatus == TvDownloadStatus.DOWNLOADING) {
                        TvDownloadStatus.PAUSED
                    } else {
                        rawStatus
                    }
                    val item = TvDownloadItem(
                        id = obj.optString("id"),
                        episodeId = obj.optString("episodeId"),
                        episodeTitle = obj.optString("episodeTitle"),
                        showId = obj.optString("showId"),
                        showName = obj.optString("showName"),
                        partIndex = obj.optInt("partIndex", 0),
                        partLabel = obj.optString("partLabel"),
                        partUrl = obj.optString("partUrl"),
                        streamUrl = obj.optString("streamUrl"),
                        localFilePath = obj.optString("localFilePath"),
                        date = obj.optString("date"),
                        totalBytes = obj.optLong("totalBytes", 0L),
                        downloadedBytes = obj.optLong("downloadedBytes", 0L),
                        status = normalizedStatus,
                        error = obj.optString("error").ifEmpty { null },
                        speedBytesPerSec = 0L,
                        updatedAt = obj.optLong("updatedAt", System.currentTimeMillis())
                    )
                    if (item.id.isNotEmpty()) {
                        items[item.id] = item
                    }
                }
            }
        }
        initialized = true
    }

    fun allItemsSorted(): List<TvDownloadItem> =
        items.values.sortedByDescending { it.updatedAt }

    fun completedCount(): Int =
        items.values.count { it.status == TvDownloadStatus.COMPLETED && File(it.localFilePath).exists() }

    fun activeCount(): Int =
        items.values.count { it.status == TvDownloadStatus.DOWNLOADING }

    fun totalDownloadedBytes(): Long =
        items.values.sumOf {
            val f = File(it.localFilePath)
            if (f.exists()) f.length() else it.downloadedBytes.coerceAtLeast(0L)
        }

    fun availableStorageBytes(): Long {
        val dir = downloadsDir ?: return 0L
        return runCatching {
            val stat = StatFs(dir.absolutePath)
            stat.availableBlocksLong * stat.blockSizeLong
        }.getOrDefault(0L)
    }

    fun downloadDirPath(): String = downloadsDir?.absolutePath.orEmpty()

    fun deleteByEpisode(episodeId: String) {
        val targetIds = items.values.filter { it.episodeId == episodeId }.map { it.id }
        targetIds.forEach { delete(it) }
    }

    fun getItem(episodeId: String, partLabel: String): TvDownloadItem? =
        items.values.firstOrNull { it.episodeId == episodeId && it.partLabel == partLabel }

    fun getItemByIndex(episodeId: String, partIndex: Int): TvDownloadItem? =
        items[itemId(episodeId, partIndex)]

    fun isDownloaded(episodeId: String, partLabel: String): Boolean {
        val item = getItem(episodeId, partLabel) ?: return false
        return item.status == TvDownloadStatus.COMPLETED && item.localFilePath.isNotEmpty() && File(item.localFilePath).exists()
    }

    fun isDownloading(episodeId: String, partLabel: String): Boolean =
        getItem(episodeId, partLabel)?.status == TvDownloadStatus.DOWNLOADING

    fun getLocalFile(episodeId: String, partLabel: String): File? {
        val item = getItem(episodeId, partLabel) ?: return null
        if (item.status != TvDownloadStatus.COMPLETED || item.localFilePath.isEmpty()) return null
        val file = File(item.localFilePath)
        return if (file.exists() && file.length() > 0L) file else null
    }

    fun enqueueParts(context: Context, episode: CatalogEpisode, partIndices: List<Int>) {
        init(context)
        val dir = downloadsDir ?: return
        val uniqueIndices = partIndices.distinct().filter { it in episode.parts.indices }
        if (uniqueIndices.isEmpty()) return

        for (idx in uniqueIndices) {
            val part = episode.parts[idx]
            val id = itemId(episode.id, idx)
            val existing = items[id]
            if (existing?.status == TvDownloadStatus.COMPLETED && File(existing.localFilePath).exists()) {
                continue
            }
            if (existing?.status == TvDownloadStatus.DOWNLOADING) {
                continue
            }
            val baseName = buildSanitizedFilename(
                showName = episode.showName.ifEmpty { episode.showId },
                episodeTitle = episode.title,
                partLabel = part.label
            )
            val ext = if (part.streamUrl.lowercase().contains(".m3u8")) "ts" else "mp4"
            val targetPath = existing?.localFilePath?.takeIf { it.isNotEmpty() }
                ?: File(dir, "$baseName.$ext").absolutePath

            val newItem = TvDownloadItem(
                id = id,
                episodeId = episode.id,
                episodeTitle = episode.title,
                showId = episode.showId,
                showName = episode.showName,
                partIndex = idx,
                partLabel = part.label,
                partUrl = part.url,
                streamUrl = part.streamUrl,
                localFilePath = targetPath,
                date = episode.date,
                totalBytes = existing?.totalBytes ?: 0L,
                downloadedBytes = existing?.downloadedBytes ?: 0L,
                status = TvDownloadStatus.DOWNLOADING,
                error = null,
                speedBytesPerSec = 0L,
                updatedAt = System.currentTimeMillis()
            )
            items[id] = newItem
            startDownloadJob(newItem, part)
        }
        persist()
        notifyListeners()
    }

    fun pause(id: String) {
        activeJobs.remove(id)?.cancel()
        val cur = items[id] ?: return
        if (cur.status == TvDownloadStatus.DOWNLOADING) {
            items[id] = cur.copy(
                status = TvDownloadStatus.PAUSED,
                speedBytesPerSec = 0L,
                updatedAt = System.currentTimeMillis()
            )
            persist()
            notifyListeners()
        }
    }

    fun resume(context: Context, id: String) {
        init(context)
        val cur = items[id] ?: return
        if (cur.status == TvDownloadStatus.COMPLETED || cur.status == TvDownloadStatus.DOWNLOADING) return
        val updated = cur.copy(
            status = TvDownloadStatus.DOWNLOADING,
            error = null,
            speedBytesPerSec = 0L,
            updatedAt = System.currentTimeMillis()
        )
        items[id] = updated
        persist()
        notifyListeners()
        startDownloadJob(updated, CatalogPart(label = cur.partLabel, url = cur.partUrl, streamUrl = cur.streamUrl))
    }

    fun delete(id: String) {
        activeJobs.remove(id)?.cancel()
        val removed = items.remove(id)
        if (removed != null && removed.localFilePath.isNotEmpty()) {
            runCatching { File(removed.localFilePath).delete() }
            runCatching { File("${removed.localFilePath}.part").delete() }
        }
        persist()
        notifyListeners()
    }

    fun pauseAll() {
        activeJobs.keys.toList().forEach { id ->
            activeJobs.remove(id)?.cancel()
        }
        var changed = false
        items.keys.toList().forEach { id ->
            val cur = items[id]
            if (cur != null && cur.status == TvDownloadStatus.DOWNLOADING) {
                items[id] = cur.copy(
                    status = TvDownloadStatus.PAUSED,
                    speedBytesPerSec = 0L,
                    updatedAt = System.currentTimeMillis()
                )
                changed = true
            }
        }
        if (changed) {
            persist()
            notifyListeners()
        }
    }

    fun deleteAll() {
        activeJobs.keys.toList().forEach { id -> activeJobs.remove(id)?.cancel() }
        items.values.toList().forEach { item ->
            if (item.localFilePath.isNotEmpty()) {
                runCatching { File(item.localFilePath).delete() }
                runCatching { File("${item.localFilePath}.part").delete() }
            }
        }
        items.clear()
        persist()
        notifyListeners()
    }

    private fun startDownloadJob(item: TvDownloadItem, part: CatalogPart) {
        activeJobs.remove(item.id)?.cancel()
        val job = scope.launch {
            try {
                val resolvedUrl = resolveDownloadUrl(item, part)
                if (resolvedUrl.isNullOrEmpty()) {
                    markFailed(item.id, "無法解析串流位址")
                    return@launch
                }
                val headers = buildHeaders(part.url, resolvedUrl, item.showId)
                val isHls = resolvedUrl.lowercase().contains(".m3u8")

                val currentPath = items[item.id]?.localFilePath ?: item.localFilePath
                val finalPath = if (isHls && !currentPath.endsWith(".ts")) {
                    currentPath.removeSuffix(".mp4") + ".ts"
                } else {
                    currentPath
                }
                updateItem(item.id) {
                    it.copy(streamUrl = resolvedUrl, localFilePath = finalPath)
                }

                if (isHls) {
                    downloadHlsToFile(item.id, resolvedUrl, headers, File(finalPath))
                } else {
                    downloadDirectToFile(item.id, resolvedUrl, headers, File(finalPath))
                }
            } catch (_: kotlinx.coroutines.CancellationException) {
                // Paused or deleted cleanly
            } catch (t: Throwable) {
                markFailed(item.id, t.localizedMessage ?: "下載失敗")
            } finally {
                activeJobs.remove(item.id)
            }
        }
        activeJobs[item.id] = job
    }

    private suspend fun resolveDownloadUrl(item: TvDownloadItem, part: CatalogPart): String? {
        if (part.streamUrl.isNotEmpty()) return part.streamUrl
        if (item.streamUrl.isNotEmpty()) return item.streamUrl
        val url = part.url.ifEmpty { item.partUrl }
        if (url.isEmpty()) return null
        return runCatching {
            when {
                url.contains("kubb.tv/play/") -> KubbService().fetchPlayStreamUrl(url)
                XiaobaoService.isPlayUrl(url) -> XiaobaoService().fetchPlayStreamUrl(url)
                url.contains("nunuyy") && url.contains("/nnvod/") -> NunuyyService().fetchPlayStreamUrl(url)
                (url.contains("huarenok") || url.contains("huavod")) && url.contains("/vodplay/") -> HuarenokService().fetchPlayStreamUrl(url)
                url.contains("kkys20") && url.contains("/play/") -> Kkys20Service().resolvePlayableStream(url)
                KazumiService.isKazumiPlayUrl(url) -> KazumiService.resolvePlayStreamUrl(url)
                url.lowercase().contains(".m3u8") || url.lowercase().contains(".mp4") || url.contains("girigirilove") -> url
                url.contains("dbku.tv") || url.contains("dbkk.cc") || url.contains("/vodplay/") || url.contains("/dbkp/") ->
                    DubokuService().fetchPlayStreamUrl(url)
                else -> {
                    val (code, body) = HttpClientProvider.getString(
                        url,
                        mapOf("User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA),
                        timeoutSec = 10L
                    )
                    if (code == 200) Parser.resolveStreamFromHtml(body, url) else null
                }
            }
        }.getOrNull()
    }

    private fun downloadDirectToFile(
        id: String,
        streamUrl: String,
        headers: Map<String, String>,
        destFile: File
    ) {
        destFile.parentFile?.mkdirs()
        val tempFile = File("${destFile.absolutePath}.part")
        val existingBytes = if (tempFile.exists()) tempFile.length() else 0L

        val reqBuilder = Request.Builder().url(streamUrl)
        headers.forEach { (k, v) -> reqBuilder.header(k, v) }
        if (existingBytes > 0L) {
            reqBuilder.header("Range", "bytes=$existingBytes-")
        }

        HttpClientProvider.client.newCall(reqBuilder.build()).execute().use { resp ->
            if (!resp.isSuccessful && resp.code != 206) {
                if (resp.code == 416 && existingBytes > 0L) {
                    tempFile.delete()
                }
                throw IllegalStateException("HTTP ${resp.code}")
            }
            val body = resp.body ?: throw IllegalStateException("Empty body")
            val isAppend = resp.code == 206 && existingBytes > 0L
            val contentLen = body.contentLength().coerceAtLeast(0L)
            val totalBytes = if (isAppend && contentLen > 0L) existingBytes + contentLen else contentLen
            var downloaded = if (isAppend) existingBytes else 0L

            updateItem(id) {
                it.copy(totalBytes = totalBytes, downloadedBytes = downloaded)
            }
            notifyListeners()

            val buffer = ByteArray(64 * 1024)
            var lastNotifyMs = System.currentTimeMillis()
            var windowBytes = 0L

            FileOutputStream(tempFile, isAppend).use { out ->
                body.byteStream().use { input ->
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        out.write(buffer, 0, read)
                        downloaded += read
                        windowBytes += read

                        val now = System.currentTimeMillis()
                        val elapsed = now - lastNotifyMs
                        if (elapsed >= 500L) {
                            val speed = (windowBytes * 1000L) / elapsed.coerceAtLeast(1L)
                            updateItem(id) {
                                it.copy(
                                    totalBytes = maxOf(it.totalBytes, downloaded),
                                    downloadedBytes = downloaded,
                                    speedBytesPerSec = speed,
                                    updatedAt = now
                                )
                            }
                            notifyListeners()
                            lastNotifyMs = now
                            windowBytes = 0L
                        }
                    }
                }
            }

            if (destFile.exists()) destFile.delete()
            if (!tempFile.renameTo(destFile)) {
                tempFile.copyTo(destFile, overwrite = true)
                tempFile.delete()
            }

            val finalSize = destFile.length().coerceAtLeast(downloaded)
            updateItem(id) {
                it.copy(
                    status = TvDownloadStatus.COMPLETED,
                    totalBytes = finalSize,
                    downloadedBytes = finalSize,
                    speedBytesPerSec = 0L,
                    error = null,
                    updatedAt = System.currentTimeMillis()
                )
            }
            persist()
            notifyListeners()
        }
    }

    private fun downloadHlsToFile(
        id: String,
        playlistUrl: String,
        headers: Map<String, String>,
        destFile: File
    ) {
        destFile.parentFile?.mkdirs()
        val tempFile = File("${destFile.absolutePath}.part")
        if (tempFile.exists()) tempFile.delete()

        val (mediaUrl, segmentUrls) = resolveHlsSegments(playlistUrl, headers)
        if (segmentUrls.isEmpty()) {
            throw IllegalStateException("HLS 清單沒有可下載分段")
        }

        val totalSegments = segmentUrls.size
        var totalDownloadedBytes = 0L
        var lastNotifyMs = System.currentTimeMillis()
        var windowBytes = 0L
        val buffer = ByteArray(64 * 1024)

        FileOutputStream(tempFile, false).use { out ->
            segmentUrls.forEachIndexed { idx, segUrl ->
                val segHeaders = buildHeaders(mediaUrl, segUrl, items[id]?.showId.orEmpty())
                val req = Request.Builder().url(segUrl).apply {
                    segHeaders.forEach { (k, v) -> header(k, v) }
                }.build()
                HttpClientProvider.client.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) throw IllegalStateException("Segment ${idx + 1} HTTP ${resp.code}")
                    val body = resp.body ?: return@use
                    body.byteStream().use { input ->
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            out.write(buffer, 0, read)
                            totalDownloadedBytes += read
                            windowBytes += read
                        }
                    }
                }

                val now = System.currentTimeMillis()
                val elapsed = now - lastNotifyMs
                if (elapsed >= 450L || idx == totalSegments - 1) {
                    val speed = (windowBytes * 1000L) / elapsed.coerceAtLeast(1L)
                    val estTotal = if (idx + 1 > 0) {
                        (totalDownloadedBytes * totalSegments) / (idx + 1)
                    } else {
                        totalDownloadedBytes
                    }
                    updateItem(id) {
                        it.copy(
                            totalBytes = maxOf(estTotal, totalDownloadedBytes),
                            downloadedBytes = totalDownloadedBytes,
                            speedBytesPerSec = speed,
                            updatedAt = now
                        )
                    }
                    notifyListeners()
                    lastNotifyMs = now
                    windowBytes = 0L
                }
            }
        }

        if (destFile.exists()) destFile.delete()
        if (!tempFile.renameTo(destFile)) {
            tempFile.copyTo(destFile, overwrite = true)
            tempFile.delete()
        }

        val finalSize = destFile.length().coerceAtLeast(totalDownloadedBytes)
        updateItem(id) {
            it.copy(
                status = TvDownloadStatus.COMPLETED,
                totalBytes = finalSize,
                downloadedBytes = finalSize,
                speedBytesPerSec = 0L,
                error = null,
                updatedAt = System.currentTimeMillis()
            )
        }
        persist()
        notifyListeners()
    }

    private fun resolveHlsSegments(playlistUrl: String, headers: Map<String, String>): Pair<String, List<String>> {
        val text = fetchTextSync(playlistUrl, headers)
        val lines = text.lines().map { it.trim() }.filter { it.isNotEmpty() }
        val isMaster = lines.any { it.startsWith("#EXT-X-STREAM-INF") }
        if (isMaster) {
            var bestUrl: String? = null
            var bestBw = -1L
            for (i in lines.indices) {
                val line = lines[i]
                if (line.startsWith("#EXT-X-STREAM-INF")) {
                    val bwMatch = Regex("BANDWIDTH=(\\d+)").find(line)
                    val bw = bwMatch?.groupValues?.getOrNull(1)?.toLongOrNull() ?: 0L
                    val nextUri = lines.drop(i + 1).firstOrNull { !it.startsWith("#") }
                    if (nextUri != null && bw >= bestBw) {
                        bestBw = bw
                        bestUrl = resolveRelativeUrl(playlistUrl, nextUri)
                    }
                }
            }
            if (bestUrl != null) {
                val subText = fetchTextSync(bestUrl, headers)
                return bestUrl to parseM3u8Segments(bestUrl, subText)
            }
        }
        return playlistUrl to parseM3u8Segments(playlistUrl, text)
    }

    private fun fetchTextSync(url: String, headers: Map<String, String>): String {
        val req = Request.Builder().url(url).apply {
            headers.forEach { (k, v) -> header(k, v) }
        }.build()
        HttpClientProvider.client.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) throw IllegalStateException("HTTP ${resp.code}")
            return resp.body?.string().orEmpty()
        }
    }

    fun parseM3u8Segments(baseUrl: String, m3u8Body: String): List<String> =
        m3u8Body.lines()
            .map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("#") }
            .map { resolveRelativeUrl(baseUrl, it) }

    fun resolveRelativeUrl(baseUrl: String, relative: String): String =
        runCatching { URI(baseUrl).resolve(relative).toString() }.getOrDefault(relative)

    fun buildSanitizedFilename(showName: String, episodeTitle: String, partLabel: String): String {
        val clean = { s: String ->
            s.trim()
                .replace(Regex("[\\\\/:*?\"<>|\\s]+"), "_")
                .trim('_')
                .take(40)
        }
        return listOf(clean(showName), clean(episodeTitle), clean(partLabel))
            .filter { it.isNotEmpty() }
            .joinToString("_")
            .ifEmpty { "dtv_video_${System.currentTimeMillis()}" }
    }

    internal fun buildHeaders(partUrl: String, streamUrl: String, showId: String): Map<String, String> {
        val isKubb = partUrl.contains("kubb.tv") || streamUrl.contains("kubb.tv") || showId == "kubb"
        val isXiaobao = XiaobaoService.isPortalUrl(partUrl) || XiaobaoService.isPortalUrl(streamUrl) || showId == "xiaobao"
        val isNunuyy = partUrl.contains("nunuyy") || streamUrl.contains("nunuyy") || showId == "nunuyy"
        val isHuarenok = partUrl.contains("huarenok") || partUrl.contains("huavod") || streamUrl.contains("huavod") || streamUrl.contains("okhuaren") || showId == "huarenok"
        val isKkys20 = partUrl.contains("kkys20") || streamUrl.contains("kkys20") || showId == "kkys20"
        val isGirigiri = partUrl.contains("girigirilove") || streamUrl.contains("girigirilove") || showId == "girigiri"
        val isMoonci = partUrl.startsWith("moonci:") || streamUrl.contains("moonci.com")
        val isXifan = showId == "xifanacg" || partUrl.startsWith("xifan:") || streamUrl.contains("xifanacg") || streamUrl.contains("moedot.net") || streamUrl.contains("xfvod.pro")
        val isMoedotCdn = streamUrl.contains("moedot.net")
        val isDbkk = partUrl.contains("dbkk.cc") || streamUrl.contains("dbkk.cc")
        val isDuboku = isDbkk || streamUrl.contains("dbokutv.com") || streamUrl.contains("dbku.tv") || partUrl.contains("dbku.tv")
        val referer = when {
            isKubb -> "https://www.kubb.tv/"
            isXiaobao -> "${XiaobaoService.BASE_URL}/"
            isNunuyy -> "https://www.nunuyy5.com/"
            isHuarenok -> "https://huavod.com/"
            isKkys20 -> {
                // kkys20 requires the detail page as referer.
                val kkysId = Kkys20Service.extractVodId(partUrl.ifEmpty { streamUrl })
                if (kkysId.isNotEmpty()) {
                    "https://www.kkys20.com/detail/$kkysId.html"
                } else {
                    "https://www.kkys20.com/"
                }
            }
            isXifan -> if (isMoedotCdn) "" else "https://next.xifanacg.com/"
            isMoonci -> "https://www.moonci.com/"
            isGirigiri -> "https://ani.girigirilove.com/"
            isDbkk -> "https://www.dbkk.cc/"
            isDuboku -> "https://www.dbku.tv/"
            else -> "https://srgoideas.com/"
        }
        return buildMap {
            if (referer.isNotEmpty()) put("Referer", referer)
            if (isKubb) put("Origin", "https://www.kubb.tv")
            if (isKkys20) put("Origin", "https://www.kkys20.com")
            if (isMoonci && !isXifan) put("Origin", "https://www.moonci.com")
            if (isGirigiri && !isXifan) put("Origin", "https://ani.girigirilove.com")
            if (isXifan && !isMoedotCdn) put("Origin", "https://next.xifanacg.com")
            put("User-Agent", HttpClientProvider.DEFAULT_MOBILE_UA)
        }
    }

    private fun updateItem(id: String, transform: (TvDownloadItem) -> TvDownloadItem) {
        val cur = items[id] ?: return
        items[id] = transform(cur)
    }

    private fun markFailed(id: String, message: String) {
        updateItem(id) {
            it.copy(
                status = TvDownloadStatus.FAILED,
                error = message,
                speedBytesPerSec = 0L,
                updatedAt = System.currentTimeMillis()
            )
        }
        persist()
        notifyListeners()
    }

    @Synchronized
    private fun persist() {
        val file = metaFile ?: return
        runCatching {
            val arr = JSONArray()
            items.values.forEach { item ->
                arr.put(JSONObject().apply {
                    put("id", item.id)
                    put("episodeId", item.episodeId)
                    put("episodeTitle", item.episodeTitle)
                    put("showId", item.showId)
                    put("showName", item.showName)
                    put("partIndex", item.partIndex)
                    put("partLabel", item.partLabel)
                    put("partUrl", item.partUrl)
                    put("streamUrl", item.streamUrl)
                    put("localFilePath", item.localFilePath)
                    put("date", item.date)
                    put("totalBytes", item.totalBytes)
                    put("downloadedBytes", item.downloadedBytes)
                    put("status", item.status.key)
                    put("error", item.error ?: "")
                    put("updatedAt", item.updatedAt)
                })
            }
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(arr.toString(), Charsets.UTF_8)
            tmp.renameTo(file)
        }
    }
}
