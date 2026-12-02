package com.dtvsteams.services

import android.content.Context
import org.json.JSONArray
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList

object SearchHistoryManager {
    const val MAX_HISTORY_COUNT = 10
    val defaultHotTags = listOf("憲哥", "KID", "澎湖", "飢餓遊戲", "金鐘", "日本", "週年", "黃隊")

    private val history = mutableListOf<String>()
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
            val file = File(context.filesDir, "search_history.json")
            storageFile = file
            if (file.exists()) {
                val raw = file.readText(Charsets.UTF_8).trim()
                if (raw.isNotEmpty()) {
                    val arr = JSONArray(raw)
                    history.clear()
                    for (i in 0 until arr.length()) {
                        arr.optString(i).takeIf { it.isNotEmpty() }?.let { history.add(it) }
                    }
                }
            }
        } catch (_: Throwable) {
        } finally {
            initialized = true
        }
    }

    @Synchronized
    fun getHistory(): List<String> = history.toList()

    @Synchronized
    fun addQuery(query: String) {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return
        history.remove(trimmed)
        history.add(0, trimmed)
        if (history.size > MAX_HISTORY_COUNT) {
            history.subList(MAX_HISTORY_COUNT, history.size).clear()
        }
        persist()
        notifyListeners()
    }

    @Synchronized
    fun removeQuery(query: String) {
        if (history.remove(query)) {
            persist()
            notifyListeners()
        }
    }

    @Synchronized
    fun clearHistory() {
        if (history.isNotEmpty()) {
            history.clear()
            persist()
            notifyListeners()
        }
    }

    private fun persist() {
        val file = storageFile ?: return
        try {
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(JSONArray(history).toString(), Charsets.UTF_8)
            tmp.renameTo(file)
        } catch (_: Throwable) {
        }
    }
}
