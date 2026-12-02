package com.dtvsteams.services

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.dtvsteams.BuildConfig
import com.dtvsteams.core.HttpClientProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.CopyOnWriteArrayList

data class AppUpdateInfo(
    val latestVersion: String,
    val currentVersion: String,
    val releaseTitle: String,
    val releaseNotes: String,
    val apkDownloadUrl: String,
    val apkSizeBytes: Long,
    val releaseHtmlUrl: String,
    val publishedAt: String,
    val hasUpdate: Boolean
) {
    val formattedSize: String
        get() = if (apkSizeBytes <= 0) "約 6 MB" else "%.1f MB".format(apkSizeBytes / (1024.0 * 1024.0))

    fun toJson(): JSONObject = JSONObject().apply {
        put("latestVersion", latestVersion)
        put("currentVersion", currentVersion)
        put("releaseTitle", releaseTitle)
        put("releaseNotes", releaseNotes)
        put("apkDownloadUrl", apkDownloadUrl)
        put("apkSizeBytes", apkSizeBytes)
        put("releaseHtmlUrl", releaseHtmlUrl)
        put("publishedAt", publishedAt)
        put("hasUpdate", hasUpdate)
    }

    companion object {
        fun fromJson(json: JSONObject): AppUpdateInfo = AppUpdateInfo(
            latestVersion = json.optString("latestVersion", ""),
            currentVersion = json.optString("currentVersion", ""),
            releaseTitle = json.optString("releaseTitle", ""),
            releaseNotes = json.optString("releaseNotes", ""),
            apkDownloadUrl = json.optString("apkDownloadUrl", ""),
            apkSizeBytes = json.optLong("apkSizeBytes", 0L),
            releaseHtmlUrl = json.optString("releaseHtmlUrl", ""),
            publishedAt = json.optString("publishedAt", ""),
            hasUpdate = json.optBoolean("hasUpdate", false)
        )
    }
}

object UpdateManager {
    const val GITHUB_REPO = "dylansalim3/dTVSteams"
    const val LATEST_RELEASE_ENDPOINT = "https://api.github.com/repos/$GITHUB_REPO/releases/latest"

    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    private lateinit var appContext: Context
    @Volatile
    private var initialized = false

    var isChecking: Boolean = false
        private set
    var isDownloading: Boolean = false
        private set
    var downloadProgress: Float = 0f
        private set
    var downloadedBytes: Long = 0L
        private set
    var totalBytes: Long = 0L
        private set
    var downloadedApkPath: String? = null
        private set
    var latestUpdate: AppUpdateInfo? = null
        private set
    var updateAvailable: Boolean = false
        private set
    var errorMessage: String? = null
        private set
    var lastCheckedAtMs: Long = 0L
        private set
    var dismissedVersion: String? = null
        private set

    val currentAppVersion: String get() = BuildConfig.VERSION_NAME
    val currentAppVersionCode: Int get() = BuildConfig.VERSION_CODE
    val isDownloaded: Boolean
        get() = downloadedApkPath?.let { File(it).exists() } == true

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
        appContext = context.applicationContext
        runCatching {
            val cacheFile = File(appContext.filesDir, "update_cache.json")
            if (cacheFile.exists()) {
                val json = JSONObject(cacheFile.readText(Charsets.UTF_8))
                lastCheckedAtMs = json.optLong("lastCheckedAtMs", 0L)
                dismissedVersion = json.optString("dismissedVersion").takeIf { it.isNotEmpty() }
                json.optJSONObject("latestUpdate")?.let { updJson ->
                    val cached = AppUpdateInfo.fromJson(updJson)
                    val newer = isNewerVersion(cached.latestVersion, currentAppVersion)
                    latestUpdate = cached.copy(currentVersion = currentAppVersion, hasUpdate = newer)
                    updateAvailable = newer
                }
            }
            val apkFile = updateApkFile(latestUpdate?.latestVersion)
            if (apkFile.exists()) {
                if (updateAvailable && apkFile.length() > 512 * 1024L) {
                    downloadedApkPath = apkFile.absolutePath
                } else {
                    apkFile.delete()
                    downloadedApkPath = null
                }
            }
        }
        initialized = true
        notifyListeners()
    }

    suspend fun checkForUpdate(manual: Boolean = false): AppUpdateInfo? {
        if (!manual && lastCheckedAtMs > 0 && System.currentTimeMillis() - lastCheckedAtMs < 12L * 3600L * 1000L && latestUpdate != null) {
            return latestUpdate
        }
        isChecking = true
        errorMessage = null
        notifyListeners()

        return try {
            val (code, body) = HttpClientProvider.getString(
                LATEST_RELEASE_ENDPOINT,
                mapOf(
                    "Accept" to "application/vnd.github.v3+json",
                    "User-Agent" to "dTVSteams-TV-App"
                ),
                timeoutSec = 15L
            )
            if (code != 200) {
                errorMessage = "檢查更新失敗 (HTTP $code)"
                return null
            }
            val data = JSONObject(body)
            val rawTag = data.optString("tag_name", "")
            val cleanTag = rawTag.removePrefix("v").removePrefix("V")
            val (apkUrl, apkSize) = selectReleaseApkAsset(data.optJSONArray("assets"), isTv = true)
            val hasUpdate = isNewerVersion(cleanTag, currentAppVersion)
            val info = AppUpdateInfo(
                latestVersion = cleanTag,
                currentVersion = currentAppVersion,
                releaseTitle = data.optString("name", rawTag).ifEmpty { rawTag },
                releaseNotes = data.optString("body", "此版本包含效能優化與問題修正。"),
                apkDownloadUrl = apkUrl,
                apkSizeBytes = apkSize,
                releaseHtmlUrl = data.optString("html_url", "https://github.com/$GITHUB_REPO/releases"),
                publishedAt = data.optString("published_at", ""),
                hasUpdate = hasUpdate
            )
            latestUpdate = info
            updateAvailable = hasUpdate
            lastCheckedAtMs = System.currentTimeMillis()
            val verApk = updateApkFile(cleanTag)
            if (!hasUpdate) {
                downloadedApkPath = null
                if (verApk.exists()) verApk.delete()
            } else {
                downloadedApkPath = if (verApk.exists() && verApk.length() > 512 * 1024L) verApk.absolutePath else null
            }
            persistState()
            info
        } catch (e: Throwable) {
            errorMessage = "網路連線異常，無法連線至更新伺服器: ${e.message}"
            null
        } finally {
            isChecking = false
            notifyListeners()
        }
    }

    suspend fun startDownload(): Boolean = withContext(Dispatchers.IO) {
        val upd = latestUpdate
        if (upd == null || upd.apkDownloadUrl.isEmpty()) {
            errorMessage = "未找到可用的 APK 安裝包下載連結"
            withContext(Dispatchers.Main) { notifyListeners() }
            return@withContext false
        }
        isDownloading = true
        downloadProgress = 0f
        downloadedBytes = 0L
        totalBytes = upd.apkSizeBytes
        errorMessage = null
        withContext(Dispatchers.Main) { notifyListeners() }

        val targetFile = updateApkFile(upd.latestVersion)
        val tempFile = File("${targetFile.absolutePath}.tmp")
        try {
            if (tempFile.exists()) tempFile.delete()
            if (targetFile.exists()) targetFile.delete()
            val req = Request.Builder().url(upd.apkDownloadUrl).header("User-Agent", "dTVSteams-TV-App").build()
            HttpClientProvider.client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) throw IllegalStateException("下載失敗 (HTTP ${resp.code})")
                val len = resp.body?.contentLength() ?: -1L
                if (len > 0) totalBytes = len
                val stream = resp.body?.byteStream() ?: throw IllegalStateException("Empty body")
                FileOutputStream(tempFile).use { out ->
                    val buf = ByteArray(16 * 1024)
                    var lastNotify = 0L
                    while (true) {
                        val r = stream.read(buf)
                        if (r < 0) break
                        out.write(buf, 0, r)
                        downloadedBytes += r
                        if (totalBytes > 0) downloadProgress = (downloadedBytes.toFloat() / totalBytes.toFloat()).coerceIn(0f, 1f)
                        val now = System.currentTimeMillis()
                        if (now - lastNotify >= 250L) {
                            lastNotify = now
                            withContext(Dispatchers.Main) { notifyListeners() }
                        }
                    }
                    out.flush()
                }
            }
            tempFile.renameTo(targetFile)
            downloadedApkPath = targetFile.absolutePath
            downloadProgress = 1f
            isDownloading = false
            withContext(Dispatchers.Main) { notifyListeners() }
            true
        } catch (e: Throwable) {
            errorMessage = "下載過程發生錯誤: ${e.message}"
            isDownloading = false
            tempFile.delete()
            withContext(Dispatchers.Main) { notifyListeners() }
            false
        }
    }

    fun canRequestPackageInstalls(context: Context): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.packageManager.canRequestPackageInstalls() else true

    fun openInstallPermissionSettings(context: Context): Boolean {
        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startActivity(
                    Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                        data = Uri.parse("package:${context.packageName}")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                )
            }
            true
        }.getOrDefault(false)
    }

    fun installApk(context: Context): Boolean {
        val path = downloadedApkPath ?: return false
        val file = File(path)
        if (!file.exists() || file.length() == 0L) {
            errorMessage = "找不到已下載的安裝檔，請重新下載"
            downloadedApkPath = null
            notifyListeners()
            return false
        }
        return try {
            val archiveInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageArchiveInfo(path, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageArchiveInfo(path, 0)
            }
            if (archiveInfo == null) {
                file.delete()
                downloadedApkPath = null
                errorMessage = "下載的安裝檔已損毀或格式無效，請重新下載"
                notifyListeners()
                return false
            }
            file.setReadable(true, false)
            val contentUri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(installIntent)
            true
        } catch (e: Throwable) {
            errorMessage = "啟動安裝程式失敗: ${e.message}"
            notifyListeners()
            false
        }
    }

    fun openBrowserFallback(context: Context): Boolean {
        val url = latestUpdate?.releaseHtmlUrl ?: "https://github.com/$GITHUB_REPO/releases"
        return runCatching {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
            true
        }.getOrDefault(false)
    }

    fun dismissVersion(version: String) {
        dismissedVersion = version
        persistState()
        notifyListeners()
    }

    fun selectReleaseApkAsset(assets: JSONArray?, isTv: Boolean): Pair<String, Long> {
        if (assets == null) return "" to 0L
        data class Asset(val name: String, val url: String, val size: Long)
        val apks = mutableListOf<Asset>()
        for (i in 0 until assets.length()) {
            val obj = assets.optJSONObject(i) ?: continue
            val name = obj.optString("name", "")
            if (!name.lowercase().endsWith(".apk")) continue
            apks.add(Asset(name, obj.optString("browser_download_url", ""), obj.optLong("size", 0L)))
        }
        if (isTv) {
            apks.firstOrNull { it.name == "dTVSteams-tv-release.apk" }?.let { return it.url to it.size }
            apks.firstOrNull { it.name.lowercase().contains("-tv") }?.let { return it.url to it.size }
        }
        apks.firstOrNull { it.name == "dTVSteams-release.apk" }?.let { return it.url to it.size }
        apks.firstOrNull { !it.name.lowercase().contains("-tv") && it.name.lowercase().contains("release") }?.let { return it.url to it.size }
        return apks.firstOrNull()?.let { it.url to it.size } ?: ("" to 0L)
    }

    fun isNewerVersion(latest: String, current: String): Boolean {
        fun clean(v: String) = v.trim().removePrefix("v").removePrefix("V").substringBefore("+").substringBefore("-")
        val lParts = clean(latest).split(".").map { it.toIntOrNull() ?: 0 }
        val cParts = clean(current).split(".").map { it.toIntOrNull() ?: 0 }
        val maxLen = maxOf(lParts.size, cParts.size)
        for (i in 0 until maxLen) {
            val l = lParts.getOrElse(i) { 0 }
            val c = cParts.getOrElse(i) { 0 }
            if (l > c) return true
            if (l < c) return false
        }
        return false
    }

    fun getUpdateCacheBytes(context: Context): Long {
        val dirs = listOfNotNull(context.externalCacheDir, context.cacheDir).distinct()
        return dirs.sumOf { dir ->
            dir.listFiles { _, name ->
                name.startsWith("dTVSteams-update") && (name.endsWith(".apk") || name.endsWith(".tmp"))
            }?.sumOf { it.length() } ?: 0L
        }
    }

    fun clearUpdateCache(context: Context) {
        val dirs = listOfNotNull(context.externalCacheDir, context.cacheDir).distinct()
        dirs.forEach { dir ->
            dir.listFiles { _, name ->
                name.startsWith("dTVSteams-update") && (name.endsWith(".apk") || name.endsWith(".tmp"))
            }?.forEach { it.delete() }
        }
        downloadedApkPath = null
        notifyListeners()
    }

    private fun updateApkFile(version: String?): File {
        val dir = appContext.externalCacheDir ?: appContext.cacheDir
        val safeVer = version.orEmpty().trim().replace(Regex("""[^a-zA-Z0-9._-]"""), "")
        val name = if (safeVer.isNotEmpty()) "dTVSteams-update-$safeVer.apk" else "dTVSteams-update.apk"
        return File(dir, name)
    }

    private fun persistState() {
        runCatching {
            val file = File(appContext.filesDir, "update_cache.json")
            val obj = JSONObject().apply {
                put("lastCheckedAtMs", lastCheckedAtMs)
                put("dismissedVersion", dismissedVersion ?: JSONObject.NULL)
                latestUpdate?.let { put("latestUpdate", it.toJson()) }
            }
            file.writeText(obj.toString(), Charsets.UTF_8)
        }
    }
}
