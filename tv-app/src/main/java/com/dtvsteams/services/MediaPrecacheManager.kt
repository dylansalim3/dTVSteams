package com.dtvsteams.services

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import java.io.File
import java.util.concurrent.Executors

/**
 * Manages an LRU disk cache (`cacheDir/exo_precache`) for TV ExoPlayer streams so
 * low-RAM TV boxes (1 GB) can pre-cache ahead of playback without exhausting heap.
 * Cached segments are purged whenever playback stops, exits, or advances to the next video.
 */
@OptIn(UnstableApi::class)
object MediaPrecacheManager {
    private const val MAX_DISK_CACHE_BYTES = 120L * 1024L * 1024L
    private val cleanupExecutor = Executors.newSingleThreadExecutor()

    @Volatile
    private var simpleCache: SimpleCache? = null
    private var cacheDirectory: File? = null

    @Synchronized
    fun getOrCreateCache(context: Context): SimpleCache {
        simpleCache?.let { return it }
        val appCtx = context.applicationContext
        val dir = File(appCtx.cacheDir, "exo_precache")
        if (!dir.exists()) dir.mkdirs()
        cacheDirectory = dir
        val cache = SimpleCache(
            dir,
            LeastRecentlyUsedCacheEvictor(MAX_DISK_CACHE_BYTES),
            StandaloneDatabaseProvider(appCtx)
        )
        simpleCache = cache
        return cache
    }

    fun buildCacheDataSourceFactory(
        context: Context,
        upstreamFactory: DataSource.Factory
    ): DataSource.Factory {
        val cache = getOrCreateCache(context)
        return CacheDataSource.Factory()
            .setCache(cache)
            .setUpstreamDataSourceFactory(upstreamFactory)
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
    }

    fun getDiskCacheBytes(context: Context): Long {
        simpleCache?.let { return it.cacheSpace }
        val dir = File(context.applicationContext.cacheDir, "exo_precache")
        if (!dir.exists()) return 0L
        return dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
    }

    @Synchronized
    fun clearDiskCache(context: Context) {
        val cache = simpleCache
        val dir = File(context.applicationContext.cacheDir, "exo_precache")
        if (cache != null) {
            runCatching {
                cache.keys.toList().forEach { key ->
                    runCatching { cache.removeResource(key) }
                }
            }
            return
        }
        if (dir.exists()) {
            runCatching { dir.deleteRecursively() }
        }
    }

    fun clearDiskCacheAsync(context: Context) {
        val appCtx = context.applicationContext
        cleanupExecutor.execute {
            clearDiskCache(appCtx)
        }
    }

    fun computeCachedPercent(
        bufferedPositionMs: Long,
        durationMs: Long,
        fallbackBufferedPercentage: Int
    ): Int {
        if (durationMs > 0L && bufferedPositionMs >= 0L) {
            return ((bufferedPositionMs * 100L) / durationMs).toInt().coerceIn(0, 100)
        }
        return fallbackBufferedPercentage.coerceIn(0, 100)
    }
}
