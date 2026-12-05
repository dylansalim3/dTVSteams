package com.dtvsteams.services

import android.content.Context
import com.dtvsteams.catalog.CatalogEpisode
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList

data class PlaybackRecord(
    val episodeId: String,
    val partLabel: String,
    val partIndex: Int = 0,
    val positionMs: Long,
    val durationMs: Long,
    val updatedAtMs: Long,
    val episodeTitle: String = "",
    val thumbnailUrl: String = "",
    val showName: String = "",
    val episode: CatalogEpisode? = null
) {
    val effectiveTitle: String
        get() = episodeTitle.ifEmpty { episode?.title?.ifEmpty { episodeId } ?: episodeId }

    val effectiveThumbnail: String
        get() = thumbnailUrl.ifEmpty { episode?.poster?.ifEmpty { episode.backdrop } ?: "" }

    val effectiveShowName: String
        get() = showName.ifEmpty { episode?.showName?.ifEmpty { "精彩節目" } ?: "精彩節目" }

    val progress: Float
        get() = if (durationMs > 0) (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f) else 0f

    val isCompleted: Boolean
        get() = progress >= 0.90f

    val positionFormatted: String get() = formatMs(positionMs)
    val durationFormatted: String get() = formatMs(durationMs)

    fun toJson(): JSONObject = JSONObject().apply {
        put("episodeId", episodeId)
        put("partLabel", partLabel)
        put("partIndex", partIndex)
        put("positionMs", positionMs)
        put("durationMs", durationMs)
        put("updatedAtMs", updatedAtMs)
        put("episodeTitle", episodeTitle)
        put("thumbnailUrl", thumbnailUrl)
        put("showName", showName)
        if (episode != null) put("episode", episode.toJson())
    }

    companion object {
        fun formatMs(ms: Long): String {
            if (ms <= 0L) return "00:00"
            val totalSec = ms / 1000L
            val minutes = totalSec / 60L
            val seconds = totalSec % 60L
            val hours = minutes / 60L
            return if (hours > 0) {
                val remMin = minutes % 60L
                "%02d:%02d:%02d".format(hours, remMin, seconds)
            } else {
                "%02d:%02d".format(minutes, seconds)
            }
        }

        fun fromJson(json: JSONObject): PlaybackRecord = PlaybackRecord(
            episodeId = json.optString("episodeId", ""),
            partLabel = json.optString("partLabel", "Part 1"),
            partIndex = json.optInt("partIndex", 0),
            positionMs = json.optLong("positionMs", 0L),
            durationMs = json.optLong("durationMs", 0L),
            updatedAtMs = json.optLong("updatedAtMs", System.currentTimeMillis()),
            episodeTitle = json.optString("episodeTitle", ""),
            thumbnailUrl = json.optString("thumbnailUrl", ""),
            showName = json.optString("showName", ""),
            episode = json.optJSONObject("episode")?.let { CatalogEpisode.fromJson(it) }
        )
    }
}

object PlaybackHistoryManager {
    private val records = linkedMapOf<String, PlaybackRecord>()
    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    private var storageFile: File? = null
    @Volatile
    private var initialized = false
    private var lastSavedAtMs = 0L

    fun addListener(listener: () -> Unit) {
        listeners.addIfAbsent(listener)
    }

    fun removeListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    private fun notifyListeners() {
        listeners.forEach { runCatching { it() } }
    }

    private fun buildKey(episodeId: String, partLabel: String): String =
        "${episodeId.trim()}_${partLabel.lowercase().replace(" ", "")}"

    @Synchronized
    fun init(context: Context) {
        if (initialized) return
        try {
            val file = File(context.filesDir, "playback_history.json")
            storageFile = file
            if (file.exists()) {
                val raw = file.readText(Charsets.UTF_8).trim()
                if (raw.isNotEmpty()) {
                    val arr = JSONArray(raw)
                    records.clear()
                    for (i in 0 until arr.length()) {
                        val obj = arr.optJSONObject(i) ?: continue
                        val rec = PlaybackRecord.fromJson(obj)
                        records[buildKey(rec.episodeId, rec.partLabel)] = rec
                    }
                }
            }
        } catch (_: Throwable) {
        } finally {
            initialized = true
        }
    }

    @Synchronized
    fun allRecordsSorted(): List<PlaybackRecord> =
        records.values.sortedByDescending { it.updatedAtMs }

    @Synchronized
    fun recentEpisodeRecords(): List<PlaybackRecord> {
        val map = linkedMapOf<String, PlaybackRecord>()
        for (rec in allRecordsSorted()) {
            if (!map.containsKey(rec.episodeId)) map[rec.episodeId] = rec
        }
        return map.values.toList()
    }

    /**
     * One record per show item (merged across watched parts), keeping different
     * sources separate, ordered by latest watch time (newest first).
     */
    @Synchronized
    fun latestPerShowGrouped(): List<PlaybackRecord> {
        val seen = HashSet<String>()
        val result = mutableListOf<PlaybackRecord>()
        for (rec in allRecordsSorted()) {
            if (seen.add(rec.episodeId)) result.add(rec)
        }
        return result
    }

    @Synchronized
    fun getRecord(episodeId: String, partLabel: String): PlaybackRecord? {
        val key = buildKey(episodeId, partLabel)
        records[key]?.let { return it }
        val normPart = partLabel.lowercase().replace(" ", "")
        val date = Regex("""\d{4}-\d{2}-\d{2}""").find(episodeId)?.value ?: return null
        return records.values.firstOrNull {
            it.partLabel.lowercase().replace(" ", "") == normPart && it.episodeId.contains(date)
        }
    }

    @Synchronized
    fun getEpisodeProgress(episodeId: String, totalParts: Int): Float {
        if (totalParts <= 0) return 0f
        var sum = 0f
        for (i in 1..totalParts) {
            getRecord(episodeId, "Part $i")?.let { sum += it.progress }
        }
        return (sum / totalParts).coerceIn(0f, 1f)
    }

    @Synchronized
    fun isEpisodeCompleted(episodeId: String, totalParts: Int): Boolean {
        if (totalParts <= 0) return false
        for (i in 1..totalParts) {
            val rec = getRecord(episodeId, "Part $i") ?: return false
            if (!rec.isCompleted) return false
        }
        return true
    }

    @Synchronized
    fun savePosition(
        episodeId: String,
        partLabel: String,
        partIndex: Int,
        positionMs: Long,
        durationMs: Long,
        episodeTitle: String = "",
        thumbnailUrl: String = "",
        showName: String = "",
        episode: CatalogEpisode? = null,
        forcePersist: Boolean = false
    ) {
        if (episodeId.isEmpty() || durationMs <= 0L) return
        val now = System.currentTimeMillis()
        val rec = PlaybackRecord(
            episodeId = episodeId,
            partLabel = partLabel,
            partIndex = partIndex,
            positionMs = positionMs,
            durationMs = durationMs,
            updatedAtMs = now,
            episodeTitle = episodeTitle,
            thumbnailUrl = thumbnailUrl,
            showName = showName,
            episode = episode
        )
        records[buildKey(episodeId, partLabel)] = rec
        notifyListeners()
        if (forcePersist || now - lastSavedAtMs >= 5000L) {
            lastSavedAtMs = now
            persist()
        }
    }

    @Synchronized
    fun clearRecord(episodeId: String, partLabel: String) {
        records.remove(buildKey(episodeId, partLabel))
        persist()
        notifyListeners()
    }

    @Synchronized
    fun removeEpisodeRecords(episodeId: String) {
        val it = records.entries.iterator()
        while (it.hasNext()) {
            if (it.next().value.episodeId == episodeId) it.remove()
        }
        persist()
        notifyListeners()
    }

    @Synchronized
    fun clearAllHistory() {
        records.clear()
        persist()
        notifyListeners()
    }

    private fun persist() {
        val file = storageFile ?: return
        try {
            val arr = JSONArray()
            records.values.forEach { arr.put(it.toJson()) }
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(arr.toString(), Charsets.UTF_8)
            tmp.renameTo(file)
        } catch (_: Throwable) {
        }
    }
}
