package com.dtvsteams.services

import android.content.Context
import com.dtvsteams.catalog.CatalogEpisode
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList

data class FavoriteRecord(
    val episode: CatalogEpisode,
    val addedAtMs: Long
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("episode", episode.toJson())
        put("addedAtMs", addedAtMs)
    }

    companion object {
        fun fromJson(json: JSONObject): FavoriteRecord? {
            val epObj = json.optJSONObject("episode") ?: return null
            return FavoriteRecord(
                episode = CatalogEpisode.fromJson(epObj),
                addedAtMs = json.optLong("addedAtMs", System.currentTimeMillis())
            )
        }
    }
}

object FavoritesManager {
    private val favorites = linkedMapOf<String, FavoriteRecord>()
    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    private var storageFile: File? = null
    @Volatile
    private var initialized = false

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
        try {
            val file = File(context.filesDir, "favorites.json")
            storageFile = file
            if (file.exists()) {
                val raw = file.readText(Charsets.UTF_8).trim()
                if (raw.isNotEmpty()) {
                    val arr = JSONArray(raw)
                    favorites.clear()
                    for (i in 0 until arr.length()) {
                        val rec = arr.optJSONObject(i)?.let { FavoriteRecord.fromJson(it) } ?: continue
                        favorites[rec.episode.id] = rec
                    }
                }
            }
        } catch (_: Throwable) {
        } finally {
            initialized = true
        }
    }

    @Synchronized
    fun favoriteEpisodes(): List<CatalogEpisode> =
        favorites.values.map { it.episode }.reversed()

    @Synchronized
    fun count(): Int = favorites.size

    @Synchronized
    fun isFavorite(episodeId: String): Boolean = favorites.containsKey(episodeId)

    @Synchronized
    fun toggleFavorite(episode: CatalogEpisode): Boolean {
        return if (isFavorite(episode.id)) {
            removeFavorite(episode.id)
            false
        } else {
            addFavorite(episode)
            true
        }
    }

    @Synchronized
    fun addFavorite(episode: CatalogEpisode) {
        favorites[episode.id] = FavoriteRecord(episode, System.currentTimeMillis())
        persist()
        notifyListeners()
    }

    @Synchronized
    fun removeFavorite(episodeId: String) {
        if (favorites.remove(episodeId) != null) {
            persist()
            notifyListeners()
        }
    }

    @Synchronized
    fun clearAll() {
        favorites.clear()
        persist()
        notifyListeners()
    }

    private fun persist() {
        val file = storageFile ?: return
        try {
            val arr = JSONArray()
            favorites.values.forEach { arr.put(it.toJson()) }
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(arr.toString(), Charsets.UTF_8)
            tmp.renameTo(file)
        } catch (_: Throwable) {
        }
    }
}
