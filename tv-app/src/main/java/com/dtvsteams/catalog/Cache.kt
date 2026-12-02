package com.dtvsteams.catalog

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

object Cache {
    data class CachedCatalog(
        val updatedAt: String,
        val episodes: List<CatalogEpisode>,
        val error: String? = null
    )

    private const val LEGACY_CACHE_FILE = "catalog_cache.json"

    fun shouldRefresh(updatedAt: String, ttlMs: Long, nowMs: Long = System.currentTimeMillis()): Boolean {
        if (updatedAt.isBlank()) return true
        val parsedMs = parseIsoTimestamp(updatedAt) ?: return true
        return (nowMs - parsedMs) > ttlMs
    }

    private fun parseIsoTimestamp(iso: String): Long? {
        val patterns = listOf(
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'"
        )
        for (p in patterns) {
            runCatching {
                val sdf = SimpleDateFormat(p, Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }
                return sdf.parse(iso)?.time
            }
        }
        return null
    }

    private fun nowIsoString(): String {
        val sdf = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        return sdf.format(Date())
    }

    private fun cacheFileFor(context: Context, channelId: String): File {
        val safeId = channelId.replace(Regex("""[^a-zA-Z0-9_-]"""), "_")
        return File(context.filesDir, "catalog_cache_$safeId.json")
    }

    fun loadCache(context: Context, channelId: String = ShowChannels.defaultChannel.id): CachedCatalog {
        val file = cacheFileFor(context, channelId)
        val target = if (file.exists()) {
            file
        } else if (channelId == ShowChannels.defaultChannel.id) {
            File(context.filesDir, LEGACY_CACHE_FILE)
        } else {
            file
        }

        if (!target.exists()) {
            return if (channelId == ShowChannels.defaultChannel.id) {
                loadBundledAsset(context)
            } else {
                CachedCatalog(updatedAt = "", episodes = emptyList())
            }
        }

        return try {
            val json = JSONObject(target.readText(Charsets.UTF_8))
            val arr = json.optJSONArray("episodes") ?: JSONArray()
            val list = buildList {
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { add(CatalogEpisode.fromJson(it)) }
                }
            }
            CachedCatalog(
                updatedAt = json.optString("updatedAt", ""),
                episodes = list,
                error = json.optString("error").takeIf { it.isNotEmpty() }
            )
        } catch (e: Exception) {
            CachedCatalog(updatedAt = "", episodes = emptyList(), error = e.message)
        }
    }

    fun saveCache(
        context: Context,
        episodes: List<CatalogEpisode>,
        channelId: String = ShowChannels.defaultChannel.id
    ) {
        saveCache(
            context,
            CachedCatalog(updatedAt = nowIsoString(), episodes = episodes),
            channelId
        )
    }

    fun saveCache(
        context: Context,
        catalog: CachedCatalog,
        channelId: String = ShowChannels.defaultChannel.id
    ) {
        try {
            val file = cacheFileFor(context, channelId)
            val obj = JSONObject().apply {
                put("updatedAt", catalog.updatedAt.ifEmpty { nowIsoString() })
                put("episodes", JSONArray().apply { catalog.episodes.forEach { put(it.toJson()) } })
                if (catalog.error != null) put("error", catalog.error)
            }
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(obj.toString(), Charsets.UTF_8)
            tmp.renameTo(file)
        } catch (_: Exception) {
        }
    }

    private fun loadBundledAsset(context: Context): CachedCatalog {
        return try {
            val raw = context.assets.open("catalog.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
            val json = JSONObject(raw)
            val arr = json.optJSONArray("episodes") ?: JSONArray()
            val list = buildList {
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { add(CatalogEpisode.fromJson(it)) }
                }
            }
            CachedCatalog(updatedAt = json.optString("updatedAt", ""), episodes = list)
        } catch (_: Exception) {
            CachedCatalog(updatedAt = "", episodes = emptyList())
        }
    }
}
