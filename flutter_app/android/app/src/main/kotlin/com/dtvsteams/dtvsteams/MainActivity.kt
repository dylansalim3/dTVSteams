package com.dtvsteams.dtvsteams

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.app.UiModeManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.DocumentsContract
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import androidx.annotation.NonNull
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val PIP_CHANNEL = "com.dtvsteams.dtvsteams/pip"
    private val UPDATE_CHANNEL = "com.dtvsteams.dtvsteams/update"
    private val PLAYBACK_CHANNEL = "com.dtvsteams.dtvsteams/playback"
    private val STORAGE_CHANNEL = "com.dtvsteams.dtvsteams/storage"
    private val SHARE_CHANNEL = "com.dtvsteams.dtvsteams/share"
    private val DOWNLOAD_CHANNEL = "com.dtvsteams.dtvsteams/background_download"
    private val DEEPLINK_CHANNEL = "com.dtvsteams.dtvsteams/deeplink"
    private val CAST_CHANNEL = "com.dtvsteams.dtvsteams/cast"
    private val REQUEST_CODE_PICK_DIR = 3001
    private val ACTION_PIP_CONTROL = "com.dtvsteams.dtvsteams.ACTION_PIP_CONTROL"
    private val EXTRA_CONTROL_TYPE = "control_type"
    private val CONTROL_TYPE_PLAY = 1
    private val CONTROL_TYPE_PAUSE = 2
    private val CONTROL_TYPE_REWIND = 3
    private val CONTROL_TYPE_FORWARD = 4

    private var pipChannel: MethodChannel? = null
    private var updateChannel: MethodChannel? = null
    private var playbackChannel: MethodChannel? = null
    private var storageChannel: MethodChannel? = null
    private var shareChannel: MethodChannel? = null
    private var downloadChannel: MethodChannel? = null
    private var deepLinkChannel: MethodChannel? = null
    private var castChannel: MethodChannel? = null
    private var pendingDeepLink: String? = null
    private var pendingDirResult: MethodChannel.Result? = null
    private var autoPipEnabled: Boolean = false
    private var pipIsPlaying: Boolean = false
    private var suppressNextUserLeaveAutoPip: Boolean = false
    private var pipActionReceiver: BroadcastReceiver? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var hasSeenNetworkLoss: Boolean = false

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        autoPipEnabled = false
        pipIsPlaying = false
        updatePipParamsIfNeeded()
        registerPipActionReceiver()
        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PIP_CHANNEL)
        pipChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "isPipSupported" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val hasPip = packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
                        result.success(hasPip)
                    } else {
                        result.success(false)
                    }
                }
                "enterPip" -> {
                    call.argument<Boolean>("isPlaying")?.let { pipIsPlaying = it }
                    val success = enterPipMode()
                    result.success(success)
                }
                "setAutoPip" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    autoPipEnabled = enabled
                    call.argument<Boolean>("isPlaying")?.let { pipIsPlaying = it }
                    updatePipParamsIfNeeded()
                    result.success(true)
                }
                "setPipPlaybackState" -> {
                    val playing = call.argument<Boolean>("isPlaying") ?: false
                    if (pipIsPlaying != playing) {
                        pipIsPlaying = playing
                        updatePipParamsIfNeeded()
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        updateChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL)
        updateChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppVersion" -> {
                    try {
                        val pInfo = packageManager.getPackageInfo(packageName, 0)
                        val vName = pInfo.versionName ?: "1.0.3"
                        val vCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pInfo.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            pInfo.versionCode.toLong()
                        }
                        result.success(mapOf(
                            "versionName" to vName,
                            "versionCode" to vCode
                        ))
                    } catch (e: Exception) {
                        result.success(mapOf(
                            "versionName" to "1.0.11",
                            "versionCode" to 12L
                        ))
                    }
                }
                "canRequestPackageInstalls" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        result.success(packageManager.canRequestPackageInstalls())
                    } else {
                        result.success(true)
                    }
                }
                "openInstallPermissionSettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            suppressNextUserLeaveAutoPip = true
                            startActivity(intent)
                            result.success(true)
                        } else {
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        try {
                            val intent = Intent(Settings.ACTION_SECURITY_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            suppressNextUserLeaveAutoPip = true
                            startActivity(intent)
                            result.success(true)
                        } catch (ex: Exception) {
                            result.error("SETTINGS_ERROR", ex.message, null)
                        }
                    }
                }
                "installApk" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrEmpty()) {
                        result.error("INVALID_PATH", "filePath is null or empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(filePath)
                        if (!file.exists() || file.length() == 0L) {
                            result.error("FILE_NOT_FOUND", "APK file is missing or empty: $filePath", null)
                            return@setMethodCallHandler
                        }

                        // Verify the downloaded file is a valid APK and not a downgrade
                        val archiveInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            packageManager.getPackageArchiveInfo(filePath, PackageManager.PackageInfoFlags.of(0))
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.getPackageArchiveInfo(filePath, 0)
                        }
                        if (archiveInfo == null) {
                            result.error("INVALID_APK", "下載的安裝檔已損毀或格式無效，請重新下載", null)
                            return@setMethodCallHandler
                        }
                        if (archiveInfo.packageName == packageName) {
                            val currentInfo = packageManager.getPackageInfo(packageName, 0)
                            val currentCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                currentInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                currentInfo.versionCode.toLong()
                            }
                            val apkCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                archiveInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                archiveInfo.versionCode.toLong()
                            }
                            if (apkCode < currentCode) {
                                result.error("DOWNGRADE_BLOCKED", "安裝檔版本 ($apkCode) 低於目前安裝版本 ($currentCode)", null)
                                return@setMethodCallHandler
                            }
                        }

                        // Ensure readable permissions for external installer processes
                        file.setReadable(true, false)

                        val contentUri = FileProvider.getUriForFile(
                            this@MainActivity,
                            "$packageName.fileprovider",
                            file
                        )
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(contentUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }

                        // Explicitly grant URI read permissions to all matching installer components
                        val resolveInfos = packageManager.queryIntentActivities(installIntent, PackageManager.MATCH_DEFAULT_ONLY)
                        for (resolveInfo in resolveInfos) {
                            val targetPkg = resolveInfo.activityInfo.packageName
                            grantUriPermission(targetPkg, contentUri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }

                        suppressNextUserLeaveAutoPip = true
                        startActivity(installIntent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_ERROR", e.message, null)
                    }
                }
                "openBrowserUrl" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrEmpty()) {
                        result.error("INVALID_URL", "URL is null or empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        suppressNextUserLeaveAutoPip = true
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("BROWSER_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        playbackChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLAYBACK_CHANNEL)
        BackgroundAudioService.onMediaActionListener = { mediaAction ->
            runOnUiThread {
                playbackChannel?.invokeMethod("onMediaAction", mediaAction)
            }
        }
        playbackChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "setKeepScreenOn" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(true)
                }
                "startBackgroundPlay" -> {
                    if (isAndroidTvDevice()) {
                        BackgroundAudioService.pendingStop = true
                        if (BackgroundAudioService.isRunning && BackgroundAudioService.pendingStarts.get() <= 0) {
                            BackgroundAudioService.pendingStop = false
                            stopService(Intent(this, BackgroundAudioService::class.java))
                        }
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val title = call.argument<String>("title") ?: "dTV 影音播放"
                    val part = call.argument<String>("part") ?: "背景播放中"
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: true
                    try {
                        BackgroundAudioService.pendingStop = false
                        BackgroundAudioService.pendingStarts.incrementAndGet()
                        val serviceIntent = Intent(this, BackgroundAudioService::class.java).apply {
                            action = BackgroundAudioService.ACTION_START
                            putExtra(BackgroundAudioService.EXTRA_TITLE, title)
                            putExtra(BackgroundAudioService.EXTRA_PART, part)
                            putExtra(BackgroundAudioService.EXTRA_IS_PLAYING, isPlaying)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        BackgroundAudioService.pendingStarts.updateAndGet { cur -> if (cur > 0) cur - 1 else 0 }
                        result.error("SERVICE_ERROR", e.message, null)
                    }
                }
                "stopBackgroundPlay" -> {
                    try {
                        BackgroundAudioService.pendingStop = true
                        // Only call stopService immediately once no startForegroundService() is in flight;
                        // otherwise onStartCommand will call startForeground() first and stop itself safely.
                        if (BackgroundAudioService.isRunning && BackgroundAudioService.pendingStarts.get() <= 0) {
                            BackgroundAudioService.pendingStop = false
                            stopService(Intent(this, BackgroundAudioService::class.java))
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SERVICE_ERROR", e.message, null)
                    }
                }
                "setScreenBrightness" -> {
                    val brightness = call.argument<Double>("brightness") ?: -1.0
                    var appliedSystem = false
                    runOnUiThread {
                        if (brightness < 0) {
                            val lp = window.attributes
                            lp.screenBrightness = -1.0f
                            window.attributes = lp
                        } else {
                            val clamped = brightness.toFloat().coerceIn(0.01f, 1.0f)
                            val canWrite = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                                Settings.System.canWrite(this@MainActivity)
                            if (canWrite) {
                                try {
                                    Settings.System.putInt(
                                        contentResolver,
                                        Settings.System.SCREEN_BRIGHTNESS_MODE,
                                        Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL
                                    )
                                    val sysValue = (clamped * 255f).toInt().coerceIn(1, 255)
                                    Settings.System.putInt(
                                        contentResolver,
                                        Settings.System.SCREEN_BRIGHTNESS,
                                        sysValue
                                    )
                                    val lp = window.attributes
                                    lp.screenBrightness = -1.0f
                                    window.attributes = lp
                                    appliedSystem = true
                                } catch (_: Exception) {
                                    val lp = window.attributes
                                    lp.screenBrightness = clamped
                                    window.attributes = lp
                                }
                            } else {
                                val lp = window.attributes
                                lp.screenBrightness = clamped
                                window.attributes = lp
                            }
                        }
                    }
                    result.success(appliedSystem || brightness < 0)
                }
                "getScreenBrightness" -> {
                    val winB = window.attributes.screenBrightness.toDouble()
                    if (winB >= 0.0) {
                        result.success(winB.coerceIn(0.0, 1.0))
                    } else {
                        val sysB = try {
                            val raw = Settings.System.getInt(
                                contentResolver,
                                Settings.System.SCREEN_BRIGHTNESS,
                                128
                            )
                            (raw / 255.0).coerceIn(0.01, 1.0)
                        } catch (_: Exception) {
                            0.5
                        }
                        result.success(sysB)
                    }
                }
                "canWriteSystemSettings" -> {
                    val canWrite = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                        Settings.System.canWrite(this@MainActivity)
                    result.success(canWrite)
                }
                "requestWriteSystemSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                        !Settings.System.canWrite(this@MainActivity)
                    ) {
                        try {
                            val intent = Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            suppressNextUserLeaveAutoPip = true
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    } else {
                        result.success(true)
                    }
                }
                "getSystemVolume" -> {
                    try {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val minVol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            am.getStreamMinVolume(AudioManager.STREAM_MUSIC)
                        } else {
                            0
                        }
                        val curVol = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                        val span = (maxVol - minVol).coerceAtLeast(1)
                        val normalized = ((curVol - minVol).toDouble() / span.toDouble()).coerceIn(0.0, 1.0)
                        result.success(normalized)
                    } catch (_: Exception) {
                        result.success(1.0)
                    }
                }
                "setSystemVolume" -> {
                    val volume = (call.argument<Double>("volume") ?: 1.0).coerceIn(0.0, 1.0)
                    try {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val minVol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            am.getStreamMinVolume(AudioManager.STREAM_MUSIC)
                        } else {
                            0
                        }
                        val span = (maxVol - minVol).coerceAtLeast(1)
                        val target = (minVol + Math.round(volume * span)).toInt().coerceIn(minVol, maxVol)
                        am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "isAndroidTv" -> {
                    result.success(isAndroidTvDevice())
                }
                else -> result.notImplemented()
            }
        }

        storageChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL)
        storageChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasStoragePermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        result.success(Environment.isExternalStorageManager())
                    } else {
                        val granted = checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
                        result.success(granted)
                    }
                }
                "requestStoragePermission" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            suppressNextUserLeaveAutoPip = true
                            startActivity(intent)
                            result.success(true)
                        } else {
                            requestPermissions(arrayOf(
                                android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
                                android.Manifest.permission.READ_EXTERNAL_STORAGE
                            ), 2001)
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        try {
                            val intent = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            suppressNextUserLeaveAutoPip = true
                            startActivity(intent)
                            result.success(true)
                        } catch (ex: Exception) {
                            result.error("PERMISSION_ERROR", ex.message, null)
                        }
                    }
                }
                "getPublicStorageLocations" -> {
                    val locations = mutableMapOf<String, String>()
                    try {
                        val downloads = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                        if (downloads != null) {
                            locations["downloads"] = File(downloads, "dTVSteams").absolutePath
                        }
                    } catch (_: Exception) {}
                    try {
                        val movies = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES)
                        if (movies != null) {
                            locations["movies"] = File(movies, "dTVSteams").absolutePath
                        }
                    } catch (_: Exception) {}
                    try {
                        val extApp = getExternalFilesDir(null)
                        if (extApp != null) {
                            locations["appExternal"] = File(extApp, "Downloads").absolutePath
                        }
                    } catch (_: Exception) {}
                    result.success(locations)
                }
                "pickDirectory" -> {
                    try {
                        pendingDirResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                        }
                        suppressNextUserLeaveAutoPip = true
                        startActivityForResult(intent, REQUEST_CODE_PICK_DIR)
                    } catch (e: Exception) {
                        pendingDirResult = null
                        result.error("PICK_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
        shareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "shareText" -> {
                    val text = call.argument<String>("text")
                    val title = call.argument<String>("title") ?: "分享連結"
                    if (text.isNullOrEmpty()) {
                        result.error("INVALID_TEXT", "text is null or empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                            putExtra(Intent.EXTRA_SUBJECT, title)
                        }
                        val chooser = Intent.createChooser(shareIntent, title).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        suppressNextUserLeaveAutoPip = true
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_ERROR", e.message, null)
                    }
                }
                "shareFile" -> {
                    val filePath = call.argument<String>("filePath")
                    val title = call.argument<String>("title") ?: "分享影片"
                    val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                    if (filePath.isNullOrEmpty()) {
                        result.error("INVALID_PATH", "filePath is null or empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(filePath)
                        if (!file.exists()) {
                            result.error("FILE_NOT_FOUND", "File does not exist: $filePath", null)
                            return@setMethodCallHandler
                        }
                        val contentUri = FileProvider.getUriForFile(
                            this@MainActivity,
                            "$packageName.fileprovider",
                            file
                        )
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = mimeType
                            putExtra(Intent.EXTRA_STREAM, contentUri)
                            putExtra(Intent.EXTRA_SUBJECT, title)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val chooser = Intent.createChooser(shareIntent, title).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        suppressNextUserLeaveAutoPip = true
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_ERROR", e.message, null)
                    }
                }
                "shareFiles" -> {
                    val filePaths = call.argument<List<String>>("filePaths")
                    val title = call.argument<String>("title") ?: "分享影片"
                    val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                    if (filePaths.isNullOrEmpty()) {
                        result.error("INVALID_PATHS", "filePaths is empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uris = ArrayList<Uri>()
                        for (path in filePaths) {
                            val file = File(path)
                            if (file.exists()) {
                                val uri = FileProvider.getUriForFile(
                                    this@MainActivity,
                                    "$packageName.fileprovider",
                                    file
                                )
                                uris.add(uri)
                            }
                        }
                        if (uris.isEmpty()) {
                            result.error("FILES_NOT_FOUND", "None of the files exist", null)
                            return@setMethodCallHandler
                        }
                        val shareIntent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                            type = mimeType
                            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                            putExtra(Intent.EXTRA_SUBJECT, title)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val chooser = Intent.createChooser(shareIntent, title).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        suppressNextUserLeaveAutoPip = true
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        downloadChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DOWNLOAD_CHANNEL)
        downloadChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "startOrUpdateDownloadService" -> {
                    val title = call.argument<String>("title") ?: "dTV 離線下載"
                    val subtitle = call.argument<String>("subtitle") ?: "正在背景下載..."
                    val progress = call.argument<Int>("progress") ?: 0
                    try {
                        BackgroundDownloadService.pendingStop = false
                        BackgroundDownloadService.pendingStarts.incrementAndGet()
                        val serviceIntent = Intent(this, BackgroundDownloadService::class.java).apply {
                            action = BackgroundDownloadService.ACTION_START_OR_UPDATE
                            putExtra(BackgroundDownloadService.EXTRA_TITLE, title)
                            putExtra(BackgroundDownloadService.EXTRA_SUBTITLE, subtitle)
                            putExtra(BackgroundDownloadService.EXTRA_PROGRESS, progress)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        BackgroundDownloadService.pendingStarts.updateAndGet { cur -> if (cur > 0) cur - 1 else 0 }
                        result.error("SERVICE_ERROR", e.message, null)
                    }
                }
                "stopDownloadService" -> {
                    try {
                        BackgroundDownloadService.pendingStop = true
                        if (BackgroundDownloadService.isRunning && BackgroundDownloadService.pendingStarts.get() <= 0) {
                            BackgroundDownloadService.pendingStop = false
                            stopService(Intent(this, BackgroundDownloadService::class.java))
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SERVICE_ERROR", e.message, null)
                    }
                }
                "isIgnoringBatteryOptimizations" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    } else {
                        result.success(true)
                    }
                }
                "requestIgnoreBatteryOptimizations" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                            if (!pm.isIgnoringBatteryOptimizations(packageName)) {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                    data = Uri.parse("package:$packageName")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                suppressNextUserLeaveAutoPip = true
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            try {
                                val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                suppressNextUserLeaveAutoPip = true
                                startActivity(fallback)
                                result.success(true)
                            } catch (ex: Exception) {
                                result.error("BATTERY_ERROR", ex.message, null)
                            }
                        }
                    } else {
                        result.success(true)
                    }
                }
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        val granted = checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                            PackageManager.PERMISSION_GRANTED
                        if (!granted) {
                            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 2002)
                        }
                        result.success(granted)
                    } else {
                        result.success(true)
                    }
                }
                "isNetworkAvailable" -> {
                    result.success(checkIsNetworkAvailable())
                }
                else -> result.notImplemented()
            }
        }
        registerNetworkCallback()

        extractDeepLink(intent)?.let { pendingDeepLink = it }
        deepLinkChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEEPLINK_CHANNEL)
        deepLinkChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    val link = pendingDeepLink
                    pendingDeepLink = null
                    result.success(link)
                }
                else -> result.notImplemented()
            }
        }

        castChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CAST_CHANNEL)
        castChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "openSystemCastSettings" -> {
                    val launched = runCatching {
                        startActivity(Intent(Settings.ACTION_CAST_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        })
                        true
                    }.getOrDefault(false)
                    result.success(launched)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = extractDeepLink(intent) ?: return
        val channel = deepLinkChannel
        if (channel != null) {
            runOnUiThread {
                channel.invokeMethod("onDeepLink", link)
            }
        } else {
            pendingDeepLink = link
        }
    }

    private fun extractDeepLink(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_VIEW) return null
        val uri = intent.data ?: return null
        val scheme = uri.scheme?.lowercase() ?: return null
        if (scheme == "dtvsteams") return uri.toString()
        if ((scheme == "https" || scheme == "http") &&
            uri.host?.equals("dtvsteams.pages.dev", ignoreCase = true) == true
        ) {
            return uri.toString()
        }
        return null
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_CODE_PICK_DIR) {
            val res = pendingDirResult
            pendingDirResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                val uri = data.data
                try {
                    contentResolver.takePersistableUriPermission(
                        uri!!,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    )
                } catch (_: Exception) {}
                val resolvedPath = getPathFromTreeUri(uri)
                res?.success(resolvedPath)
            } else {
                res?.success(null)
            }
        }
    }

    private fun getPathFromTreeUri(uri: Uri?): String? {
        if (uri == null) return null
        try {
            val docId = DocumentsContract.getTreeDocumentId(uri)
            if (docId != null) {
                val parts = docId.split(":")
                val type = parts[0]
                val relativePath = if (parts.size > 1) parts[1] else ""
                if ("primary".equals(type, ignoreCase = true)) {
                    val base = Environment.getExternalStorageDirectory().absolutePath
                    return if (relativePath.isNotEmpty()) "$base/$relativePath" else base
                } else {
                    val externalDirs = getExternalFilesDirs(null)
                    for (f in externalDirs) {
                        if (f != null) {
                            val path = f.absolutePath
                            val index = path.indexOf("/Android/data/")
                            if (index > 0) {
                                val root = path.substring(0, index)
                                if (root.contains(type)) {
                                    return if (relativePath.isNotEmpty()) "$root/$relativePath" else root
                                }
                            }
                        }
                    }
                    return "/storage/$type/$relativePath"
                }
            }
        } catch (_: Exception) {}
        return uri.path
    }

    private fun registerPipActionReceiver() {
        unregisterPipActionReceiver()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                if (intent?.action != ACTION_PIP_CONTROL) return
                val controlType = intent.getIntExtra(EXTRA_CONTROL_TYPE, 0)
                val actionName = when (controlType) {
                    CONTROL_TYPE_PAUSE -> "pause"
                    CONTROL_TYPE_PLAY -> "play"
                    CONTROL_TYPE_REWIND -> "rewind"
                    CONTROL_TYPE_FORWARD -> "forward"
                    else -> "togglePlayPause"
                }
                pipChannel?.invokeMethod("onPipAction", actionName)
            }
        }
        ContextCompat.registerReceiver(
            this,
            receiver,
            IntentFilter(ACTION_PIP_CONTROL),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        pipActionReceiver = receiver
    }

    private fun unregisterPipActionReceiver() {
        try {
            pipActionReceiver?.let { unregisterReceiver(it) }
        } catch (_: Exception) {}
        pipActionReceiver = null
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildRemoteAction(controlType: Int, iconRes: Int, title: String): RemoteAction {
        val intent = Intent(ACTION_PIP_CONTROL).apply {
            setPackage(packageName)
            putExtra(EXTRA_CONTROL_TYPE, controlType)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = PendingIntent.getBroadcast(this, controlType, intent, flags)
        return RemoteAction(
            Icon.createWithResource(this, iconRes),
            title,
            title,
            pendingIntent
        )
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildPipActions(isPlaying: Boolean): List<RemoteAction> {
        val playPauseAction = if (isPlaying) {
            buildRemoteAction(CONTROL_TYPE_PAUSE, android.R.drawable.ic_media_pause, "暫停")
        } else {
            buildRemoteAction(CONTROL_TYPE_PLAY, android.R.drawable.ic_media_play, "播放")
        }
        val maxActions = maxNumPictureInPictureActions
        if (maxActions >= 3) {
            return listOf(
                buildRemoteAction(CONTROL_TYPE_REWIND, android.R.drawable.ic_media_rew, "倒轉 10 秒"),
                playPauseAction,
                buildRemoteAction(CONTROL_TYPE_FORWARD, android.R.drawable.ic_media_ff, "快進 10 秒")
            )
        }
        return listOf(playPauseAction)
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildPipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(16, 9))
            .setActions(buildPipActions(pipIsPlaying))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoPipEnabled)
        }
        return builder.build()
    }

    private fun updatePipParamsIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val shouldUpdate = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Always update on Android 12+ so setAutoEnterEnabled(false) clears any cached auto-PiP state
            true
        } else {
            isInPictureInPictureMode
        }
        if (shouldUpdate) {
            try {
                setPictureInPictureParams(buildPipParams())
            } catch (_: Exception) {}
        }
    }

    private fun enterPipMode(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (isInPictureInPictureMode || isFinishing || isDestroyed) {
                return false
            }
            try {
                val entered = enterPictureInPictureMode(buildPipParams())
                if (entered) {
                    pipChannel?.invokeMethod("onPipModeChanged", true)
                }
                return entered
            } catch (e: Exception) {
                return false
            }
        }
        return false
    }

    override fun onResume() {
        super.onResume()
        suppressNextUserLeaveAutoPip = false
        updatePipParamsIfNeeded()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (suppressNextUserLeaveAutoPip) {
            suppressNextUserLeaveAutoPip = false
            return
        }
        val isScreenInteractive = (getSystemService(Context.POWER_SERVICE) as? PowerManager)?.isInteractive != false
        if (autoPipEnabled &&
            isScreenInteractive &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !isInPictureInPictureMode &&
            !isFinishing &&
            !isDestroyed
        ) {
            enterPipMode()
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration?) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        updatePipParamsIfNeeded()
        pipChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
    }

    private fun checkIsNetworkAvailable(): Boolean {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return true
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val active = cm.activeNetwork ?: return false
                val caps = cm.getNetworkCapabilities(active) ?: return false
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            } else {
                @Suppress("DEPRECATION")
                cm.activeNetworkInfo?.isConnected == true
            }
        } catch (_: Exception) {
            true
        }
    }

    private fun registerNetworkCallback() {
        unregisterNetworkCallback()
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
            hasSeenNetworkLoss = !checkIsNetworkAvailable()
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    if (hasSeenNetworkLoss) {
                        hasSeenNetworkLoss = false
                        runOnUiThread {
                            downloadChannel?.invokeMethod("onNetworkRestored", null)
                        }
                    }
                }

                override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                    val hasInternet = networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    if (hasInternet && hasSeenNetworkLoss) {
                        hasSeenNetworkLoss = false
                        runOnUiThread {
                            downloadChannel?.invokeMethod("onNetworkRestored", null)
                        }
                    }
                }

                override fun onLost(network: Network) {
                    if (!checkIsNetworkAvailable()) {
                        hasSeenNetworkLoss = true
                    }
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                cm.registerDefaultNetworkCallback(cb)
            } else {
                val req = NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .build()
                cm.registerNetworkCallback(req, cb)
            }
            networkCallback = cb
        } catch (_: Exception) {}
    }

    private fun unregisterNetworkCallback() {
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            networkCallback?.let { cm?.unregisterNetworkCallback(it) }
        } catch (_: Exception) {}
        networkCallback = null
    }

    private fun isAndroidTvDevice(): Boolean {
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        val isTvMode = uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
        val hasLeanback = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        val hasTouch = packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
        val isTvFlavor = packageName.endsWith(".tv")
        return isTvFlavor || isTvMode || (hasLeanback && !hasTouch)
    }

    override fun onDestroy() {
        unregisterNetworkCallback()
        unregisterPipActionReceiver()
        BackgroundAudioService.onMediaActionListener = null
        try {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            val serviceIntent = Intent(this, BackgroundAudioService::class.java).apply {
                action = BackgroundAudioService.ACTION_STOP
            }
            startService(serviceIntent)
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
