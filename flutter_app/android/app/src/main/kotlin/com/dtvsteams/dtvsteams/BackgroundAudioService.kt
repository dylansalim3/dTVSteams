package com.dtvsteams.dtvsteams

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import java.util.concurrent.atomic.AtomicInteger

class BackgroundAudioService : Service() {
    companion object {
        const val CHANNEL_ID = "dtv_background_audio"
        const val NOTIFICATION_ID = 8801
        const val ACTION_START = "com.dtvsteams.dtvsteams.START_BACKGROUND_AUDIO"
        const val ACTION_STOP = "com.dtvsteams.dtvsteams.STOP_BACKGROUND_AUDIO"
        const val ACTION_MEDIA_PLAY = "com.dtvsteams.dtvsteams.MEDIA_PLAY"
        const val ACTION_MEDIA_PAUSE = "com.dtvsteams.dtvsteams.MEDIA_PAUSE"
        const val EXTRA_TITLE = "extra_title"
        const val EXTRA_PART = "extra_part"
        const val EXTRA_IS_PLAYING = "extra_is_playing"

        @Volatile
        var isRunning = false
            private set

        @Volatile
        var pendingStop = false

        @Volatile
        var onMediaActionListener: ((String) -> Unit)? = null

        val pendingStarts = AtomicInteger(0)
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var mediaSession: MediaSession? = null
    private var lastTitle: String = "dTV 影音播放"
    private var lastPart: String = "背景播放中"
    private var lastIsPlaying: Boolean = true

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        initMediaSession()
    }

    private fun initMediaSession() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) return
        try {
            mediaSession = MediaSession(this, "dTVSteamsMediaSession").apply {
                @Suppress("DEPRECATION")
                setFlags(
                    MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                        MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
                )
                setCallback(object : MediaSession.Callback() {
                    override fun onPlay() {
                        onMediaActionListener?.invoke("play")
                    }

                    override fun onPause() {
                        onMediaActionListener?.invoke("pause")
                    }
                })
                isActive = true
            }
        } catch (_: Exception) {
            mediaSession = null
        }
    }

    private fun updateMediaSession(title: String, part: String, isPlaying: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) return
        val session = mediaSession ?: return
        try {
            val metadata = MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, part)
                .putString(MediaMetadata.METADATA_KEY_ALBUM, "dTVSteams")
                .build()
            session.setMetadata(metadata)

            val state = if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
            val playbackState = PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or
                        PlaybackState.ACTION_PAUSE or
                        PlaybackState.ACTION_PLAY_PAUSE
                )
                .setState(state, PlaybackState.PLAYBACK_POSITION_UNKNOWN, if (isPlaying) 1.0f else 0.0f)
                .build()
            session.setPlaybackState(playbackState)
            session.isActive = true
        } catch (_: Exception) {}
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == ACTION_MEDIA_PLAY || action == ACTION_MEDIA_PAUSE) {
            val playing = action == ACTION_MEDIA_PLAY
            lastIsPlaying = playing
            startForegroundNotification(lastTitle, lastPart, playing)
            onMediaActionListener?.invoke(if (playing) "play" else "pause")
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra(EXTRA_TITLE) ?: lastTitle
        val part = intent?.getStringExtra(EXTRA_PART) ?: lastPart
        val isPlaying = intent?.getBooleanExtra(EXTRA_IS_PLAYING, true) ?: true
        lastTitle = title
        lastPart = part
        lastIsPlaying = isPlaying

        // Always call startForeground() first to satisfy every queued startForegroundService()
        // promise before stopping, preventing ForegroundServiceDidNotStartInTimeException.
        startForegroundNotification(title, part, isPlaying)

        if (action != ACTION_STOP) {
            pendingStarts.updateAndGet { cur -> if (cur > 0) cur - 1 else 0 }
        }

        if (action == ACTION_STOP || (pendingStop && pendingStarts.get() <= 0)) {
            pendingStop = false
            pendingStarts.set(0)
            stopBackgroundAudio()
            return START_NOT_STICKY
        }

        acquireLocks()
        isRunning = true
        return START_NOT_STICKY
    }

    private fun startForegroundNotification(title: String, part: String, isPlaying: Boolean) {
        updateMediaSession(title, part, isPlaying)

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
            0,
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

        val statusSuffix = if (isPlaying) "正在背景/鎖定螢幕播放音訊" else "已暫停（點擊可繼續播放）"
        builder.setContentTitle(title)
            .setContentText("$part • $statusSuffix")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(pendingIntent)
            .setOngoing(isPlaying)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setVisibility(Notification.VISIBILITY_PUBLIC)
            val toggleActionIntent = Intent(this, BackgroundAudioService::class.java).apply {
                action = if (isPlaying) ACTION_MEDIA_PAUSE else ACTION_MEDIA_PLAY
            }
            val actionPendingIntent = PendingIntent.getService(
                this,
                if (isPlaying) 101 else 102,
                toggleActionIntent,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
            )
            @Suppress("DEPRECATION")
            val toggleAction = Notification.Action.Builder(
                if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (isPlaying) "暫停" else "播放",
                actionPendingIntent
            ).build()
            builder.addAction(toggleAction)
            mediaSession?.sessionToken?.let { token ->
                builder.setStyle(
                    Notification.MediaStyle()
                        .setMediaSession(token)
                        .setShowActionsInCompactView(0)
                )
            }
        }

        val notification = builder.build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun acquireLocks() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dtvsteams:BackgroundAudioWakeLock")
                wakeLock?.setReferenceCounted(false)
            }
            if (wakeLock?.isHeld != true) {
                wakeLock?.acquire(6 * 60 * 60 * 1000L) // 6 hours safety timeout
            }
        } catch (_: Exception) {}

        try {
            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    @Suppress("DEPRECATION")
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wm?.createWifiLock(mode, "dtvsteams:BackgroundAudioWifiLock")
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

    private fun stopBackgroundAudio() {
        releaseLocks()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                mediaSession?.isActive = false
            }
        } catch (_: Exception) {}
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
        stopBackgroundAudio()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                mediaSession?.release()
            }
        } catch (_: Exception) {}
        mediaSession = null
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "背景音訊播放 (Background Playback)",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "鎖定螢幕或切換應用時保持背景音訊持續播放"
                setShowBadge(false)
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }
}
