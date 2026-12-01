package com.dtvsteams.dtvsteams

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import java.util.concurrent.atomic.AtomicInteger

class BackgroundDownloadService : Service() {
    companion object {
        const val CHANNEL_ID = "dtv_background_download"
        const val NOTIFICATION_ID = 8802
        const val ACTION_START_OR_UPDATE = "com.dtvsteams.dtvsteams.START_BACKGROUND_DOWNLOAD"
        const val ACTION_STOP = "com.dtvsteams.dtvsteams.STOP_BACKGROUND_DOWNLOAD"
        const val EXTRA_TITLE = "extra_title"
        const val EXTRA_SUBTITLE = "extra_subtitle"
        const val EXTRA_PROGRESS = "extra_progress"

        @Volatile
        var isRunning = false
            private set

        @Volatile
        var pendingStop = false

        val pendingStarts = AtomicInteger(0)
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "dTV 離線下載"
        val subtitle = intent?.getStringExtra(EXTRA_SUBTITLE) ?: "正在背景下載..."
        val progress = intent?.getIntExtra(EXTRA_PROGRESS, 0) ?: 0

        startForegroundNotification(title, subtitle, progress)

        if (intent?.action != ACTION_STOP) {
            pendingStarts.updateAndGet { cur -> if (cur > 0) cur - 1 else 0 }
        }

        if (intent?.action == ACTION_STOP || (pendingStop && pendingStarts.get() <= 0)) {
            pendingStop = false
            pendingStarts.set(0)
            stopBackgroundDownload()
            return START_NOT_STICKY
        }

        acquireLocks()
        isRunning = true
        return START_NOT_STICKY
    }

    private fun startForegroundNotification(title: String, subtitle: String, progress: Int) {
        val baseIntent = packageManager.getLaunchIntentForPackage(packageName)
            ?: (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                packageManager.getLeanbackLaunchIntentForPackage(packageName)
            } else {
                null
            })
            ?: Intent(this, MainActivity::class.java)
        val launchIntent = baseIntent.apply {
            this.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            1,
            launchIntent,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val clampedProgress = progress.coerceIn(0, 100)
        builder.setContentTitle(title)
            .setContentText(subtitle)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, clampedProgress, clampedProgress <= 0)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setVisibility(Notification.VISIBILITY_PUBLIC)
        }

        val notification = builder.build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun acquireLocks() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dtvsteams:BackgroundDownloadWakeLock")
                wakeLock?.setReferenceCounted(false)
            }
            if (wakeLock?.isHeld != true) {
                wakeLock?.acquire(6 * 60 * 60 * 1000L) // 6 hours max per continuous queue
            }
        } catch (_: Exception) {}

        try {
            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                @Suppress("DEPRECATION")
                val lockMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wm.createWifiLock(lockMode, "dtvsteams:BackgroundDownloadWifiLock")
                wifiLock?.setReferenceCounted(false)
            }
            if (wifiLock?.isHeld != true) {
                wifiLock?.acquire()
            }
        } catch (_: Exception) {}
    }

    private fun releaseLocks() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {}
        try {
            if (wifiLock?.isHeld == true) {
                wifiLock?.release()
            }
        } catch (_: Exception) {}
    }

    private fun stopBackgroundDownload() {
        releaseLocks()
        isRunning = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onDestroy() {
        stopBackgroundDownload()
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "背景影片下載 (Background Downloads)",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "於背景或鎖定螢幕時顯示影片離線下載進度"
                setShowBadge(false)
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }
}
