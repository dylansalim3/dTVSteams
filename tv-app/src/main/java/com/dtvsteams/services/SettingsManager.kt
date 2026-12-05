package com.dtvsteams.services

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList

enum class DefaultHomePage(val key: String, val label: String, val emoji: String) {
    TV_SHOWS("tv", "綜藝節目", "📺"),
    DUBOKU("duboku", "獨播庫", "🎬"),
    KUBB("kubb", "酷播", "🎥"),
    XIAOBAO("xiaobao", "小寶影院", "🍿"),
    NUNUYY("nunuyy", "努努影院", "🎞️"),
    HUARENOK("huarenok", "華人影院", "🏮"),
    KKYS20("kkys20", "可可影視", "🍫"),
    GIRIGIRI("girigiri", "GiriGiri愛", "🌸"),
    KAZUMI("kazumi", "Kazumi", "🍙"),
    XIFANACG("xifanacg", "稀飯動漫", "🍜");

    companion object {
        fun fromKey(raw: String?): DefaultHomePage =
            entries.firstOrNull { it.key == raw } ?: TV_SHOWS
    }
}

object SettingsManager {
    private val listeners = CopyOnWriteArrayList<() -> Unit>()

    var backgroundPlay: Boolean = true
        private set
    var keepScreenAwake: Boolean = true
        private set
    var autoPlayNext: Boolean = true
        private set
    var precacheEnabled: Boolean = true
        private set
    var globalSearchEnabled: Boolean = true
        private set
    var themeId: String = AppThemes.DEFAULT_THEME_ID
        private set
    var isDarkMode: Boolean = true
        private set
    var defaultHomePage: DefaultHomePage = DefaultHomePage.TV_SHOWS
        private set

    val activeTheme: AppThemePalette
        get() = AppThemes.byId(themeId, isDark = isDarkMode)

    private var settingsFile: File? = null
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
            val file = File(context.filesDir, "app_settings.json")
            settingsFile = file
            if (file.exists()) {
                val json = JSONObject(file.readText(Charsets.UTF_8))
                if (json.has("backgroundPlay")) backgroundPlay = json.optBoolean("backgroundPlay", true)
                if (json.has("keepScreenAwake")) keepScreenAwake = json.optBoolean("keepScreenAwake", true)
                if (json.has("autoPlayNext")) autoPlayNext = json.optBoolean("autoPlayNext", true)
                if (json.has("precacheEnabled")) {
                    precacheEnabled = json.optBoolean("precacheEnabled", true)
                } else if (json.has("precachePercent")) {
                    precacheEnabled = json.optInt("precachePercent", 5) > 0
                }
                if (json.has("globalSearchEnabled")) {
                    globalSearchEnabled = json.optBoolean("globalSearchEnabled", true)
                }
                if (json.has("defaultHomePage")) {
                    defaultHomePage = DefaultHomePage.fromKey(json.optString("defaultHomePage"))
                }
                if (json.has("themeBrightness")) {
                    isDarkMode = json.optString("themeBrightness", "dark") != "light"
                }
                if (json.has("themeId")) {
                    themeId = AppThemes.byId(json.optString("themeId"), isDarkMode).id
                }
            }
        } catch (_: Throwable) {
        } finally {
            initialized = true
        }
    }

    fun setBackgroundPlay(value: Boolean) {
        if (backgroundPlay == value) return
        backgroundPlay = value
        persist()
        notifyListeners()
    }

    fun setKeepScreenAwake(value: Boolean) {
        if (keepScreenAwake == value) return
        keepScreenAwake = value
        persist()
        notifyListeners()
    }

    fun setAutoPlayNext(value: Boolean) {
        if (autoPlayNext == value) return
        autoPlayNext = value
        persist()
        notifyListeners()
    }

    fun setThemeId(id: String) {
        val resolved = AppThemes.byId(id, isDarkMode).id
        if (themeId == resolved) return
        themeId = resolved
        persist()
        notifyListeners()
    }

    fun setDarkMode(dark: Boolean) {
        if (isDarkMode == dark) return
        isDarkMode = dark
        persist()
        notifyListeners()
    }

    fun toggleDarkMode() = setDarkMode(!isDarkMode)

    fun setDefaultHomePage(page: DefaultHomePage) {
        if (defaultHomePage == page) return
        defaultHomePage = page
        persist()
        notifyListeners()
    }

    fun setPrecacheEnabled(enabled: Boolean) {
        if (precacheEnabled == enabled) return
        precacheEnabled = enabled
        persist()
        notifyListeners()
    }

    fun setGlobalSearchEnabled(enabled: Boolean) {
        if (globalSearchEnabled == enabled) return
        globalSearchEnabled = enabled
        persist()
        notifyListeners()
    }

    @Synchronized
    fun resetForTesting(globalSearchEnabled: Boolean = true) {
        this.globalSearchEnabled = globalSearchEnabled
        initialized = true
    }

    private fun persist() {
        val file = settingsFile ?: return
        try {
            val data = JSONObject().apply {
                put("backgroundPlay", backgroundPlay)
                put("keepScreenAwake", keepScreenAwake)
                put("autoPlayNext", autoPlayNext)
                put("precacheEnabled", precacheEnabled)
                put("globalSearchEnabled", globalSearchEnabled)
                put("themeId", themeId)
                put("themeBrightness", if (isDarkMode) "dark" else "light")
                put("defaultHomePage", defaultHomePage.key)
            }
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(data.toString(), Charsets.UTF_8)
            tmp.renameTo(file)
        } catch (_: Throwable) {
        }
    }
}
