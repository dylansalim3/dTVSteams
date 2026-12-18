package com.dtvsteams.core

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import android.widget.ImageView
import com.dtvsteams.xiaobao.XiaobaoService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.Request
import java.io.File
import java.lang.ref.WeakReference
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap

/**
 * Ultra-lightweight image loader tuned for 1 GB RAM / 8 GB storage TV boxes:
 * - Decodes downsampled RGB_565 bitmaps (50% less RAM than ARGB_8888)
 * - Caps in-memory LruCache at 10 MB
 * - Caps disk cache at 20 MB with automatic pruning
 */
object ImageLoader {
    private const val MAX_DISK_CACHE_BYTES = 20L * 1024L * 1024L
    private const val TAG_KEY = 0x7f0a0001

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val inFlight = ConcurrentHashMap<String, Job>()

    private val maxMemBytes: Int = run {
        val maxAppMem = Runtime.getRuntime().maxMemory().coerceAtMost(256L * 1024L * 1024L)
        (maxAppMem / 12L).toInt().coerceIn(4 * 1024 * 1024, 10 * 1024 * 1024)
    }

    private val memoryCache = object : LruCache<String, Bitmap>(maxMemBytes) {
        override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount
    }

    @Volatile
    private var diskCacheDir: File? = null

    fun init(context: Context) {
        if (diskCacheDir == null) {
            val dir = File(context.cacheDir, "img_cache")
            if (!dir.exists()) dir.mkdirs()
            diskCacheDir = dir
        }
    }

    fun trimForPlayback() {
        memoryCache.evictAll()
    }

    fun trimMemory(level: Int) {
        if (level >= 40) {
            memoryCache.evictAll()
        } else {
            memoryCache.trimToSize(maxMemBytes / 2)
        }
    }

    fun getDiskCacheBytes(): Long {
        val dir = diskCacheDir ?: return 0L
        return dir.listFiles()?.sumOf { it.length() } ?: 0L
    }

    fun clearDiskCache(onDone: (() -> Unit)? = null) {
        memoryCache.evictAll()
        val dir = diskCacheDir
        if (dir == null) {
            onDone?.invoke()
            return
        }
        scope.launch {
            dir.listFiles()?.forEach { it.delete() }
            if (onDone != null) {
                withContext(Dispatchers.Main) { onDone() }
            }
        }
    }

    fun load(
        imageView: ImageView,
        url: String?,
        reqWidth: Int = 360,
        reqHeight: Int = 220,
        referer: String? = null,
        fallbackRes: Int = com.dtvsteams.R.drawable.thumb_default,
        onResult: ((Boolean) -> Unit)? = null
    ) {
        val cleanUrl = url?.trim().orEmpty()
        imageView.setTag(TAG_KEY, cleanUrl)
        if (cleanUrl.isEmpty() || (!cleanUrl.startsWith("http://") && !cleanUrl.startsWith("https://"))) {
            imageView.setImageResource(fallbackRes)
            onResult?.invoke(false)
            return
        }

        val cacheKey = "${cleanUrl}_${reqWidth}x$reqHeight"
        val cached = memoryCache.get(cacheKey)
        if (cached != null && !cached.isRecycled) {
            imageView.setImageBitmap(cached)
            onResult?.invoke(true)
            return
        }

        imageView.setImageResource(fallbackRes)
        val viewRef = WeakReference(imageView)
        val ctx = imageView.context.applicationContext
        init(ctx)

        scope.launch {
            val bmp = fetchAndDecode(cleanUrl, cacheKey, reqWidth, reqHeight, referer)
            withContext(Dispatchers.Main) {
                val target = viewRef.get() ?: return@withContext
                if (target.getTag(TAG_KEY) == cleanUrl) {
                    if (bmp != null && !bmp.isRecycled) {
                        target.setImageBitmap(bmp)
                        onResult?.invoke(true)
                    } else {
                        target.setImageResource(fallbackRes)
                        onResult?.invoke(false)
                    }
                }
            }
        }
    }

    private suspend fun fetchAndDecode(
        url: String,
        cacheKey: String,
        reqWidth: Int,
        reqHeight: Int,
        referer: String?
    ): Bitmap? = withContext(Dispatchers.IO) {
        memoryCache.get(cacheKey)?.let { if (!it.isRecycled) return@withContext it }
        val file = diskFileFor(url)
        try {
            if (file != null && file.exists() && file.length() > 64) {
                file.setLastModified(System.currentTimeMillis())
                decodeSampledFile(file, reqWidth, reqHeight)?.let { bmp ->
                    memoryCache.put(cacheKey, bmp)
                    return@withContext bmp
                }
                file.delete()
            }

            val reqBuilder = Request.Builder()
                .url(url)
                .header("User-Agent", HttpClientProvider.DEFAULT_MOBILE_UA)
            val effReferer = referer ?: when {
                url.contains("dbkk.cc") -> "https://www.dbkk.cc/"
                url.contains("dbku") || url.contains("dbokutv") -> "https://www.dbku.tv/"
                url.contains("kubb") -> "https://www.kubb.tv/"
                XiaobaoService.isPortalUrl(url) -> "${XiaobaoService.BASE_URL}/"
                url.contains("nunuyy") -> "https://www.nunuyy5.com/"
                url.contains("huarenok") || url.contains("huavod") -> "https://huarenok.com/"
                url.contains("kkys20") -> "https://www.kkys20.com/"
                url.contains("girigirilove") -> "https://ani.girigirilove.com/"
                url.contains("bgm.tv") -> "https://bgm.tv/"
                url.contains("xifanacg") || url.contains("moedot") -> "https://next.xifanacg.com/"
                else -> null
            }
            if (!effReferer.isNullOrEmpty()) {
                reqBuilder.header("Referer", effReferer)
            }

            val bytes = HttpClientProvider.client.newCall(reqBuilder.build()).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext null
                resp.body?.bytes()
            } ?: return@withContext null

            if (bytes.size < 64) return@withContext null
            if (file != null) {
                runCatching {
                    file.writeBytes(bytes)
                    pruneDiskCacheIfNeeded()
                }
            }
            decodeSampledBytes(bytes, reqWidth, reqHeight)?.also { bmp ->
                memoryCache.put(cacheKey, bmp)
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun diskFileFor(url: String): File? {
        val dir = diskCacheDir ?: return null
        val digest = MessageDigest.getInstance("MD5").digest(url.toByteArray(Charsets.UTF_8))
        val name = digest.joinToString("") { "%02x".format(it) }
        return File(dir, name)
    }

    private fun pruneDiskCacheIfNeeded() {
        val dir = diskCacheDir ?: return
        val files = dir.listFiles() ?: return
        var total = files.sumOf { it.length() }
        if (total <= MAX_DISK_CACHE_BYTES) return
        val sorted = files.sortedBy { it.lastModified() }
        for (f in sorted) {
            if (total <= MAX_DISK_CACHE_BYTES * 3 / 4) break
            val len = f.length()
            if (f.delete()) total -= len
        }
    }

    private fun decodeSampledFile(file: File, reqWidth: Int, reqHeight: Int): Bitmap? {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, opts)
        if (opts.outWidth <= 0 || opts.outHeight <= 0) return null
        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = calculateInSampleSize(opts.outWidth, opts.outHeight, reqWidth, reqHeight)
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        return BitmapFactory.decodeFile(file.absolutePath, decodeOpts)
    }

    private fun decodeSampledBytes(bytes: ByteArray, reqWidth: Int, reqHeight: Int): Bitmap? {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        if (opts.outWidth <= 0 || opts.outHeight <= 0) return null
        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = calculateInSampleSize(opts.outWidth, opts.outHeight, reqWidth, reqHeight)
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOpts)
    }

    private fun calculateInSampleSize(width: Int, height: Int, reqWidth: Int, reqHeight: Int): Int {
        var inSampleSize = 1
        if (height > reqHeight || width > reqWidth) {
            val halfHeight = height / 2
            val halfWidth = width / 2
            while (halfHeight / inSampleSize >= reqHeight && halfWidth / inSampleSize >= reqWidth) {
                inSampleSize *= 2
            }
        }
        return inSampleSize.coerceAtLeast(1)
    }
}
