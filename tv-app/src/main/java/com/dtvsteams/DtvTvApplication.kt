package com.dtvsteams

import android.app.Application
import com.dtvsteams.core.ImageLoader
import com.dtvsteams.services.DownloadManager
import com.dtvsteams.services.FavoritesManager
import com.dtvsteams.services.MediaPrecacheManager
import com.dtvsteams.services.PlaybackHistoryManager
import com.dtvsteams.services.SearchHistoryManager
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.services.UpdateManager

class DtvTvApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        ImageLoader.init(this)
        SettingsManager.init(this)
        // Purge any ephemeral stream pre-cache leftover if the app process was previously killed.
        MediaPrecacheManager.clearDiskCacheAsync(this)
        DownloadManager.init(this)
        FavoritesManager.init(this)
        PlaybackHistoryManager.init(this)
        SearchHistoryManager.init(this)
        UpdateManager.init(this)
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        ImageLoader.trimMemory(level)
    }

    override fun onLowMemory() {
        super.onLowMemory()
        ImageLoader.trimForPlayback()
    }
}
