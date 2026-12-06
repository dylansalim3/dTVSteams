package com.dtvsteams.ui

import android.Manifest
import android.app.AlertDialog
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Rational
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast
import androidx.annotation.OptIn
import androidx.annotation.RequiresApi
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.lifecycleScope
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.CatalogPart
import com.dtvsteams.catalog.Parser
import com.dtvsteams.core.HttpClientProvider
import com.dtvsteams.core.ImageLoader
import com.dtvsteams.duboku.DubokuService
import com.dtvsteams.kazumi.KazumiService
import com.dtvsteams.kubb.KubbService
import com.dtvsteams.services.BackgroundAudioService
import com.dtvsteams.services.DownloadManager
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import com.dtvsteams.services.FavoritesManager
import com.dtvsteams.services.MediaPrecacheManager
import com.dtvsteams.services.PlaybackHistoryManager
import com.dtvsteams.services.PlaybackRecord
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.services.SleepTimerManager
import com.dtvsteams.services.TvDownloadStatus
import com.dtvsteams.services.TvDrawables
import com.dtvsteams.huarenok.HuarenokService
import com.dtvsteams.kkys20.Kkys20Service
import com.dtvsteams.nunuyy.NunuyyService
import com.dtvsteams.xiaobao.XiaobaoService
import com.dtvsteams.ui.UiHelpers.dp
import com.dtvsteams.ui.UiHelpers.dpf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

enum class VideoScaleMode(val label: String, val resizeMode: Int) {
    FIT("適應畫面", AspectRatioFrameLayout.RESIZE_MODE_FIT),
    FILL("填滿裁剪", AspectRatioFrameLayout.RESIZE_MODE_ZOOM),
    STRETCH("拉伸全屏", AspectRatioFrameLayout.RESIZE_MODE_FILL)
}

@OptIn(UnstableApi::class)
class PlayerActivity : AppCompatActivity() {
    companion object {
        private const val EXTRA_EPISODE_JSON = "extra_episode_json"
        private const val EXTRA_PART_INDEX = "extra_part_index"
        private const val EXTRA_PLAYLIST_JSON = "extra_playlist_json"
        private const val EXTRA_RECOMMENDATIONS_JSON = "extra_recommendations_json"
        const val EXTRA_RECOMMENDED_EPISODE_JSON = "extra_recommended_episode_json"
        private const val ACTION_TV_PIP_CONTROL = "com.dtvsteams.ACTION_TV_PIP_CONTROL"
        const val ACTION_TV_CAST_CONTROL = "com.dtvsteams.ACTION_TV_CAST_CONTROL"
        const val EXTRA_CAST_COMMAND = "cast_command"
        const val EXTRA_CAST_DELTA_SEC = "cast_delta_sec"
        private const val EXTRA_PIP_CONTROL_TYPE = "pip_control_type"
        private const val PIP_CONTROL_PLAY_PAUSE = 1
        private const val PIP_CONTROL_REWIND = 2
        private const val PIP_CONTROL_FORWARD = 3

        fun createIntent(
            context: Context,
            episode: CatalogEpisode,
            partIndex: Int = 0,
            playlist: List<CatalogEpisode>? = null,
            recommendations: List<CatalogEpisode>? = null
        ): Intent = Intent(context, PlayerActivity::class.java).apply {
            putExtra(EXTRA_EPISODE_JSON, episode.toJson().toString())
            putExtra(EXTRA_PART_INDEX, partIndex)
            if (!playlist.isNullOrEmpty()) {
                val arr = JSONArray().apply { playlist.forEach { put(it.toJson()) } }
                putExtra(EXTRA_PLAYLIST_JSON, arr.toString())
            }
            if (!recommendations.isNullOrEmpty()) {
                val arr = JSONArray().apply { recommendations.forEach { put(it.toJson()) } }
                putExtra(EXTRA_RECOMMENDATIONS_JSON, arr.toString())
            }
        }
    }

    private lateinit var currentEpisode: CatalogEpisode
    private var currentPartIndex: Int = 0
    private var playlist: List<CatalogEpisode> = emptyList()
    private var recommendations: List<CatalogEpisode> = emptyList()

    private var exoPlayer: ExoPlayer? = null
    private lateinit var rootFrame: FrameLayout
    private lateinit var playerView: PlayerView
    private lateinit var osdLayer: LinearLayout
    private lateinit var audioOnlyLayer: LinearLayout
    private lateinit var audioOnlyTitleTxt: TextView
    private lateinit var audioOnlyProgressTxt: TextView
    private lateinit var loadingLayer: LinearLayout
    private lateinit var loadingText: TextView
    private lateinit var errorLayer: LinearLayout
    private lateinit var errorText: TextView
    private lateinit var errorRetryBtn: TextView
    private lateinit var lockBanner: TextView
    private lateinit var skipIntroBtn: TextView
    private lateinit var stallFallbackHud: LinearLayout
    private lateinit var stallResolveBtn: TextView
    private lateinit var autoPlayHud: LinearLayout
    private lateinit var autoPlayNowBtn: TextView
    private lateinit var autoPlayTitle: TextView
    private lateinit var autoPlayCountdownTxt: TextView

    // OSD controls
    private lateinit var titleText: TextView
    private lateinit var partBadgeText: TextView
    private lateinit var favBtn: TextView
    private lateinit var clockText: TextView
    private lateinit var downloadBtn: TextView
    private lateinit var audioBtn: TextView
    private lateinit var timerBtn: TextView
    private lateinit var pipBtn: TextView
    private lateinit var speedBtn: TextView
    private lateinit var scaleBtn: TextView
    private lateinit var playPauseBtn: TextView
    private lateinit var seekBar: SeekBar
    private lateinit var posText: TextView
    private lateinit var durText: TextView
    private lateinit var cachedPctBadge: TextView

    private val mainHandler = Handler(Looper.getMainLooper())
    private var showOsd = false
    private var isScreenLocked = false
    private var isAudioOnlyMode = false
    private var isExiting = false
    private var isDraggingSeek = false
    private var playbackSpeed = 1.0f
    private val availableSpeeds = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f)
    private var scaleMode = VideoScaleMode.FIT

    private var skipIntroWindowActive = false
    private var skipIntroDismissedForPart = false
    private var showAutoPlayHud = false
    private var autoPlayCountdown = 5
    private var autoPlayDismissedForPart = false
    private var isAutoAdvancing = false
    private var pendingResumeApplied = false
    private var bufferingStartMs: Long = 0L
    private var requestedNotifThisSession = false
    private var currentIsLocalPlayback = false
    private var currentCachedPct = 0
    private var pipActionReceiver: BroadcastReceiver? = null

    private val osdHideRunnable = Runnable { if (showOsd && !isScreenLocked) hideOsd() }
    private val skipIntroHideRunnable = Runnable {
        skipIntroWindowActive = false
        skipIntroDismissedForPart = true
        skipIntroBtn.visibility = View.GONE
        if (!showOsd && currentFocus == skipIntroBtn) rootFrame.requestFocus()
    }
    private val autoPlayRunnable = object : Runnable {
        override fun run() {
            if (!showAutoPlayHud || isExiting) return
            if (autoPlayCountdown > 1) {
                autoPlayCountdown--
                autoPlayCountdownTxt.text = "${autoPlayCountdown} 秒後自動播放"
                mainHandler.postDelayed(this, 1000L)
            } else {
                proceedAutoPlayNext()
            }
        }
    }
    private val progressTickRunnable = object : Runnable {
        override fun run() {
            updateProgressUi()
            updateClockText()
            mainHandler.postDelayed(this, 1000L)
        }
    }

    private fun updateClockText() {
        if (!::clockText.isInitialized) return
        val formatted = SimpleDateFormat("h:mm a", Locale.US).format(Date())
        if (clockText.text != formatted) {
            clockText.text = formatted
        }
    }

    private val sleepTimerListener: () -> Unit = { runOnUiThread { updateTimerBadge() } }
    private val favoritesListener: () -> Unit = { runOnUiThread { updateFavoriteButton() } }
    private val downloadsListener: () -> Unit = { runOnUiThread { updateDownloadButton() } }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Free browser thumbnail RAM before ExoPlayer allocates video buffers on 1 GB TV boxes
        ImageLoader.trimForPlayback()

        val epJson = intent.getStringExtra(EXTRA_EPISODE_JSON)
        if (epJson.isNullOrEmpty()) {
            finish()
            return
        }
        currentEpisode = CatalogEpisode.fromJson(JSONObject(epJson))
        currentPartIndex = intent.getIntExtra(EXTRA_PART_INDEX, 0).coerceAtLeast(0)
        intent.getStringExtra(EXTRA_PLAYLIST_JSON)?.let { raw ->
            runCatching {
                val arr = JSONArray(raw)
                playlist = (0 until arr.length()).mapNotNull { arr.optJSONObject(it)?.let { o -> CatalogEpisode.fromJson(o) } }
            }
        }
        intent.getStringExtra(EXTRA_RECOMMENDATIONS_JSON)?.let { raw ->
            runCatching {
                val arr = JSONArray(raw)
                recommendations = (0 until arr.length()).mapNotNull { arr.optJSONObject(it)?.let { o -> CatalogEpisode.fromJson(o) } }
            }
        }

        hideSystemBars()
        applyKeepScreenOn()
        buildUi()
        setContentView(rootFrame)

        SleepTimerManager.addListener(sleepTimerListener)
        SleepTimerManager.onExpired = {
            runOnUiThread {
                exoPlayer?.pause()
                BackgroundAudioService.stop(this)
                Toast.makeText(this, "睡眠定時時間到，已暫停播放", Toast.LENGTH_LONG).show()
            }
        }
        FavoritesManager.addListener(favoritesListener)
        DownloadManager.addListener(downloadsListener)
        registerPipActionReceiver()

        initPlayerForPart(currentPartIndex)
    }

    private fun hideSystemBars() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val ctrl = WindowInsetsControllerCompat(window, window.decorView)
        ctrl.hide(WindowInsetsCompat.Type.systemBars())
        ctrl.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
    }

    private fun applyKeepScreenOn() {
        if (SettingsManager.keepScreenAwake) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    private fun buildUi() {
        val t = SettingsManager.activeTheme
        rootFrame = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            isFocusable = true
            isFocusableInTouchMode = true
        }

        playerView = PlayerView(this).apply {
            useController = false
            resizeMode = scaleMode.resizeMode
            setBackgroundColor(Color.BLACK)
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            setOnClickListener {
                if (isScreenLocked) showLockNotice() else toggleOsd()
            }
        }
        rootFrame.addView(playerView)

        // Audio-Only Radio Mode Overlay
        audioOnlyLayer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(0xFF0A0A0D.toInt())
            visibility = View.GONE
            setPadding(dp(this@PlayerActivity, 32), dp(this@PlayerActivity, 24), dp(this@PlayerActivity, 32), dp(this@PlayerActivity, 24))
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            addView(TextView(this@PlayerActivity).apply {
                text = "🎧 純音訊電台模式 (省電 / 省記憶體)"
                textSize = 18f
                setTypeface(null, Typeface.BOLD)
                setTextColor(t.accentForeground)
                gravity = Gravity.CENTER
            })
            audioOnlyTitleTxt = TextView(this@PlayerActivity).apply {
                text = currentEpisode.title
                textSize = 20f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.WHITE)
                gravity = Gravity.CENTER
                setPadding(0, dp(this@PlayerActivity, 10), 0, dp(this@PlayerActivity, 6))
            }
            addView(audioOnlyTitleTxt)
            audioOnlyProgressTxt = TextView(this@PlayerActivity).apply {
                text = "00:00 / 00:00"
                textSize = 15f
                setTextColor(0xFFD4D4D4.toInt())
                gravity = Gravity.CENTER
                setPadding(0, 0, 0, dp(this@PlayerActivity, 8))
            }
            addView(audioOnlyProgressTxt)
            addView(TextView(this@PlayerActivity).apply {
                text = "按遙控器 OK 鍵恢復畫面 · 上下鍵開啟播放選單 · 左右鍵快進/倒退 10 秒"
                textSize = 13f
                setTextColor(0xFFA3A3A3.toInt())
                gravity = Gravity.CENTER
                setPadding(0, 0, 0, dp(this@PlayerActivity, 16))
            })
            addView(UiHelpers.makeFocusableButton(this@PlayerActivity, "📺 恢復視訊畫面", selected = true) {
                toggleAudioOnlyMode()
            })
        }
        rootFrame.addView(audioOnlyLayer)

        // Loading Layer
        loadingLayer = UiHelpers.makeCenteredLoadingView(
            ctx = this,
            message = "正在解析串流位址...",
            dimBackground = true
        ).apply {
            visibility = View.VISIBLE
        }
        loadingText = loadingLayer.getChildAt(1) as TextView
        rootFrame.addView(loadingLayer)

        // 4s Buffering Stall Recovery HUD
        stallFallbackHud = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(this@PlayerActivity, 16), dp(this@PlayerActivity, 12), dp(this@PlayerActivity, 16), dp(this@PlayerActivity, 12))
            background = TvDrawables.pill(0xE6171717.toInt(), t.warning, dpf(this@PlayerActivity, 14f))
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                topMargin = dp(this@PlayerActivity, 84)
            }
            addView(TextView(this@PlayerActivity).apply {
                text = "⚠ 串流緩衝較慢，可嘗試重新解析或切換分段 (返回鍵關閉)"
                textSize = 13f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.WHITE)
                gravity = Gravity.CENTER
                textAlignment = View.TEXT_ALIGNMENT_CENTER
                setPadding(0, 0, 0, dp(this@PlayerActivity, 8))
            })
            val row = LinearLayout(this@PlayerActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER
            }
            stallResolveBtn = UiHelpers.makeFocusableButton(this@PlayerActivity, "↻ 重新解析串流", selected = true, compact = true) {
                stallFallbackHud.visibility = View.GONE
                initPlayerForPart(currentPartIndex, forceLiveResolve = true)
            }
            row.addView(stallResolveBtn)
            row.addView(UiHelpers.makeSecondaryButton(this@PlayerActivity, "切換分段") {
                stallFallbackHud.visibility = View.GONE
                showPartsOverlay()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(this@PlayerActivity, 8)
                }
            })
            addView(row)
        }
        rootFrame.addView(stallFallbackHud)

        // Error Layer (placed after osdLayer below so errors always sit above OSD)
        errorLayer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(0xDD09090B.toInt())
            setPadding(dp(this@PlayerActivity, 32), dp(this@PlayerActivity, 24), dp(this@PlayerActivity, 32), dp(this@PlayerActivity, 24))
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            errorText = TextView(this@PlayerActivity).apply {
                textSize = 16f
                setTextColor(Color.WHITE)
                gravity = Gravity.CENTER
                setPadding(0, 0, 0, dp(this@PlayerActivity, 16))
            }
            addView(errorText)
            val errBtns = LinearLayout(this@PlayerActivity).apply { orientation = LinearLayout.HORIZONTAL }
            errorRetryBtn = UiHelpers.makeFocusableButton(this@PlayerActivity, "↻ 重試播放", selected = true) {
                initPlayerForPart(currentPartIndex, forceLiveResolve = true)
            }
            errBtns.addView(errorRetryBtn)
            errBtns.addView(UiHelpers.makeSecondaryButton(this@PlayerActivity, "切換分段") {
                showPartsOverlay()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(this@PlayerActivity, 12)
                }
            })
            errBtns.addView(UiHelpers.makeSecondaryButton(this@PlayerActivity, "← 返回") {
                exitPlayer()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(this@PlayerActivity, 12)
                }
            })
            addView(errBtns)
        }

        // Skip Intro Floating Button
        skipIntroBtn = UiHelpers.makeFocusableButton(this, "⏭ 跳過片頭 (+90秒) · 按 OK 跳過", selected = true) {
            skipIntro()
        }.apply {
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM or Gravity.END
                marginEnd = dp(this@PlayerActivity, 28)
                bottomMargin = dp(this@PlayerActivity, 118)
            }
        }
        rootFrame.addView(skipIntroBtn)

        // Auto-Play Next Countdown HUD
        autoPlayHud = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(this@PlayerActivity, 16), dp(this@PlayerActivity, 14), dp(this@PlayerActivity, 16), dp(this@PlayerActivity, 14))
            background = TvDrawables.pill(0xE6171717.toInt(), t.accent, dpf(this@PlayerActivity, 14f))
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(dp(this@PlayerActivity, 300), ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.BOTTOM or Gravity.END
                marginEnd = dp(this@PlayerActivity, 28)
                bottomMargin = dp(this@PlayerActivity, 118)
            }
            autoPlayTitle = TextView(this@PlayerActivity).apply {
                textSize = 14f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.WHITE)
            }
            autoPlayCountdownTxt = TextView(this@PlayerActivity).apply {
                textSize = 12f
                setTextColor(t.accentForeground)
                setPadding(0, dp(this@PlayerActivity, 4), 0, dp(this@PlayerActivity, 10))
            }
            addView(autoPlayTitle)
            addView(autoPlayCountdownTxt)
            val hudRow = LinearLayout(this@PlayerActivity).apply { orientation = LinearLayout.HORIZONTAL }
            autoPlayNowBtn = UiHelpers.makeFocusableButton(this@PlayerActivity, "立即播放", selected = true, compact = true) {
                proceedAutoPlayNext()
            }
            hudRow.addView(autoPlayNowBtn)
            hudRow.addView(UiHelpers.makeSecondaryButton(this@PlayerActivity, "取消") {
                cancelAutoPlayCountdown()
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(this@PlayerActivity, 8)
                }
            })
            addView(hudRow)
        }
        rootFrame.addView(autoPlayHud)

        // Lock Banner
        lockBanner = UiHelpers.makeFocusableButton(this, "🔒 已鎖定螢幕 (點擊解鎖)", selected = true) {
            unlockScreen()
        }.apply {
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                gravity = Gravity.CENTER
            }
        }
        rootFrame.addView(lockBanner)

        // Full OSD Layer (hidden on launch so Skip Intro gets clean 5s focus; Up/Down shows full OSD)
        osdLayer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            setPadding(dp(this@PlayerActivity, 24), dp(this@PlayerActivity, 18), dp(this@PlayerActivity, 24), dp(this@PlayerActivity, 18))
        }

        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(this@PlayerActivity, 12), dp(this@PlayerActivity, 10), dp(this@PlayerActivity, 12), dp(this@PlayerActivity, 10))
            background = TvDrawables.pill(0xCC121212.toInt(), 0x33FFFFFF, dpf(this@PlayerActivity, 14f))
        }
        topBar.addView(UiHelpers.makeSecondaryButton(this, "← 返回") { exitPlayer() })

        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(this@PlayerActivity, 12), 0, dp(this@PlayerActivity, 8), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        titleText = TextView(this).apply {
            text = currentEpisode.title
            textSize = 16f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.WHITE)
            maxLines = 1
        }
        partBadgeText = TextView(this).apply {
            textSize = 12f
            setTextColor(0xFFD4D4D4.toInt())
        }
        titleCol.addView(titleText)
        titleCol.addView(partBadgeText)
        topBar.addView(titleCol)

        favBtn = UiHelpers.makeFocusableButton(this, "♡ 收藏", compact = true) {
            FavoritesManager.toggleFavorite(currentEpisode)
        }
        clockText = TextView(this).apply {
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(0xFFD4D4D4.toInt())
            fontFeatureSettings = "tnum"
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 8)
                marginEnd = dp(this@PlayerActivity, 2)
            }
        }
        updateClockText()
        downloadBtn = UiHelpers.makeFocusableButton(this, "⬇ 下載", compact = true) {
            mainHandler.removeCallbacks(osdHideRunnable)
            Dialogs.showDownloadPickerDialog(this, currentEpisode)
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        audioBtn = UiHelpers.makeFocusableButton(this, "🎧 聽音頻", compact = true) {
            toggleAudioOnlyMode()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        timerBtn = UiHelpers.makeFocusableButton(this, "⏰ 定時", compact = true) {
            mainHandler.removeCallbacks(osdHideRunnable)
            Dialogs.showSleepTimerDialog(this) { updateTimerBadge(); resetOsdTimer() }
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        val shareBtn = UiHelpers.makeFocusableButton(this, "分享", compact = true) {
            mainHandler.removeCallbacks(osdHideRunnable)
            Dialogs.showShareDialog(this, currentEpisode, currentPartIndex)
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        val settingsBtn = UiHelpers.makeFocusableButton(this, "⚙ 設定", compact = true) {
            mainHandler.removeCallbacks(osdHideRunnable)
            Dialogs.showSettingsAndUpdateDialog(this, lifecycleScope, {
                applyKeepScreenOn()
                applyPlayerTheme()
            })
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        val lockBtn = UiHelpers.makeFocusableButton(this, "🔒 鎖定", compact = true) {
            lockScreen()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        val topActionRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        listOf(favBtn, clockText, downloadBtn, audioBtn, timerBtn, shareBtn, settingsBtn, lockBtn).forEach { topActionRow.addView(it) }
        topBar.addView(HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            isFocusable = false
            addView(topActionRow)
        })
        osdLayer.addView(topBar)

        osdLayer.addView(View(this).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
            isClickable = true
            setOnClickListener { hideOsd() }
        })

        // Bottom Controls Bar
        val bottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(this@PlayerActivity, 14), dp(this@PlayerActivity, 12), dp(this@PlayerActivity, 14), dp(this@PlayerActivity, 12))
            background = TvDrawables.pill(0xCC121212.toInt(), 0x33FFFFFF, dpf(this@PlayerActivity, 14f))
        }

        val seekRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        posText = TextView(this).apply { text = "00:00"; textSize = 12f; setTextColor(Color.WHITE) }
        durText = TextView(this).apply { text = "00:00"; textSize = 12f; setTextColor(0xFFA3A3A3.toInt()) }
        cachedPctBadge = TextView(this).apply {
            text = "已快取 0%"
            textSize = 11f
            setTypeface(null, Typeface.BOLD)
            setTextColor(UiHelpers.accentOnDark(t))
            setPadding(dp(this@PlayerActivity, 8), dp(this@PlayerActivity, 2), dp(this@PlayerActivity, 8), dp(this@PlayerActivity, 2))
            background = TvDrawables.pill(0x26FFFFFF, t.borderDefault, dpf(this@PlayerActivity, 8f))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                marginStart = dp(this@PlayerActivity, 8)
            }
        }
        val seekAccent = UiHelpers.accentOnDark(t)
        seekBar = SeekBar(this).apply {
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(this@PlayerActivity, 8)
                marginEnd = dp(this@PlayerActivity, 8)
            }
            max = 1000
            isFocusable = true
            progressTintList = ColorStateList.valueOf(seekAccent)
            thumbTintList = ColorStateList.valueOf(seekAccent)
            secondaryProgressTintList = ColorStateList.valueOf(0x66FFFFFF)
            progressBackgroundTintList = ColorStateList.valueOf(0x33FFFFFF)
            setOnKeyListener { _, keyCode, event ->
                if (event.action == KeyEvent.ACTION_DOWN &&
                    (keyCode == KeyEvent.KEYCODE_DPAD_LEFT || keyCode == KeyEvent.KEYCODE_DPAD_RIGHT)
                ) {
                    val stepSec = if (event.repeatCount > 2) 30 else 10
                    seekRelative(if (keyCode == KeyEvent.KEYCODE_DPAD_RIGHT) stepSec else -stepSec)
                    true
                } else {
                    false
                }
            }
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(sb: SeekBar?, progress: Int, fromUser: Boolean) {
                    if (fromUser) {
                        val dur = exoPlayer?.duration ?: 0L
                        if (dur > 0) posText.text = PlaybackRecord.formatMs((dur * progress) / 1000L)
                    }
                }
                override fun onStartTrackingTouch(sb: SeekBar?) {
                    isDraggingSeek = true
                    mainHandler.removeCallbacks(osdHideRunnable)
                }
                override fun onStopTrackingTouch(sb: SeekBar?) {
                    isDraggingSeek = false
                    val dur = exoPlayer?.duration ?: 0L
                    if (dur > 0 && sb != null) exoPlayer?.seekTo((dur * sb.progress) / 1000L)
                    resetOsdTimer()
                }
            })
        }
        seekRow.addView(posText)
        seekRow.addView(seekBar)
        seekRow.addView(durText)
        seekRow.addView(cachedPctBadge)
        bottomBar.addView(seekRow)

        val ctrlRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(this@PlayerActivity, 8), 0, 0)
        }
        val prevBtn = UiHelpers.makeFocusableButton(this, "⏮ 上一段", compact = true) { switchToPrev() }
        val rewBtn = UiHelpers.makeFocusableButton(this, "↺ -10秒", compact = true) { seekRelative(-10) }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        playPauseBtn = UiHelpers.makeFocusableButton(this, "⏸ 暫停", selected = false, compact = true) { togglePlayPause() }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        val fwdBtn = UiHelpers.makeFocusableButton(this, "+10秒 ↻", compact = true) { seekRelative(10) }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        val nextBtn = UiHelpers.makeFocusableButton(this, "下一段 ⏭", compact = true) { switchToNext() }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        val partsBtn = UiHelpers.makeFocusableButton(this, "選集 / 分段", compact = true) { showPartsOverlay() }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        val recBtn = if (effectiveRecommendations().isNotEmpty()) {
            UiHelpers.makeFocusableButton(this, "✨ 相關推薦", compact = true) { showRecommendationsOverlay() }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    marginStart = dp(this@PlayerActivity, 6)
                }
            }
        } else null
        speedBtn = UiHelpers.makeFocusableButton(this, "1.0x", compact = true) { showSpeedSliderDialog() }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        scaleBtn = UiHelpers.makeFocusableButton(this, scaleMode.label, compact = true) { cycleScaleMode() }.apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }
        pipBtn = UiHelpers.makeFocusableButton(this, "畫中畫", compact = true) { enterPip() }.apply {
            val pipSupported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
            visibility = if (pipSupported) View.VISIBLE else View.GONE
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(this@PlayerActivity, 6)
            }
        }

        listOfNotNull(prevBtn, rewBtn, playPauseBtn, fwdBtn, nextBtn, partsBtn, recBtn, speedBtn, scaleBtn, pipBtn)
            .forEach { ctrlRow.addView(it) }
        bottomBar.addView(HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            isFocusable = false
            addView(ctrlRow)
        })
        osdLayer.addView(bottomBar)
        rootFrame.addView(osdLayer)
        rootFrame.addView(errorLayer)

        updateHeaderUi()
        updateFavoriteButton()
        updateDownloadButton()
        updateTimerBadge()
        rootFrame.post { rootFrame.requestFocus() }
    }

    private fun currentPart(): CatalogPart? =
        currentEpisode.parts.getOrNull(currentPartIndex)

    private fun applyPlayerTheme() {
        val t = SettingsManager.activeTheme
        val accentDark = UiHelpers.accentOnDark(t)
        if (::seekBar.isInitialized) {
            seekBar.progressTintList = ColorStateList.valueOf(accentDark)
            seekBar.thumbTintList = ColorStateList.valueOf(accentDark)
        }
        if (::cachedPctBadge.isInitialized) {
            cachedPctBadge.setTextColor(accentDark)
        }
        if (::loadingLayer.isInitialized && loadingLayer.childCount > 0) {
            val pb = loadingLayer.getChildAt(0) as? ProgressBar
            pb?.indeterminateTintList = ColorStateList.valueOf(accentDark)
        }
        if (::autoPlayHud.isInitialized) {
            autoPlayHud.background = TvDrawables.pill(0xE6171717.toInt(), t.accent, dpf(this, 14f))
        }
        if (::autoPlayCountdownTxt.isInitialized) {
            autoPlayCountdownTxt.setTextColor(t.accentForeground)
        }
    }

    private fun updateHeaderUi() {
        val part = currentPart()
        val label = part?.label ?: "Part ${currentPartIndex + 1}"
        titleText.text = currentEpisode.title
        partBadgeText.text = "$label · 共 ${currentEpisode.parts.size.coerceAtLeast(1)} 段"
        if (::audioOnlyTitleTxt.isInitialized) {
            audioOnlyTitleTxt.text = "${currentEpisode.title} ($label)"
        }
    }

    private fun updateFavoriteButton() {
        val isFav = FavoritesManager.isFavorite(currentEpisode.id)
        favBtn.text = if (isFav) "♥ 已收藏" else "♡ 收藏"
    }

    private fun updateDownloadButton() {
        if (!::downloadBtn.isInitialized) return
        val part = currentPart()
        val label = part?.label.orEmpty()
        val item = if (label.isNotEmpty()) DownloadManager.getItem(currentEpisode.id, label) else null
        val nextText = when (item?.status) {
            TvDownloadStatus.COMPLETED -> "✓ 已離線"
            TvDownloadStatus.DOWNLOADING -> "⬇ ${item.progressPercent}%"
            TvDownloadStatus.PAUSED -> "⬇ 已暫停"
            else -> "⬇ 下載"
        }
        if (downloadBtn.text.toString() != nextText) {
            downloadBtn.text = nextText
        }
    }

    private fun updateTimerBadge() {
        timerBtn.text = if (SleepTimerManager.isActive) "⏰ ${SleepTimerManager.badgeText}" else "⏰ 定時"
    }

    private fun initPlayerForPart(partIndex: Int, forceLiveResolve: Boolean = false) {
        releasePlayerOnly(purgePrecache = true)
        currentPartIndex = partIndex
        pendingResumeApplied = false
        skipIntroDismissedForPart = false
        autoPlayDismissedForPart = false
        showAutoPlayHud = false
        isAutoAdvancing = false
        bufferingStartMs = 0L
        currentIsLocalPlayback = false
        currentCachedPct = 0
        stallFallbackHud.visibility = View.GONE
        autoPlayHud.visibility = View.GONE
        skipIntroBtn.visibility = View.GONE
        errorLayer.visibility = View.GONE
        loadingText.text = "正在解析串流位址..."
        cachedPctBadge.text = if (SettingsManager.precacheEnabled) "已快取 0%" else "預先快取：關閉"
        seekBar.progress = 0
        seekBar.secondaryProgress = 0
        hideOsd()
        loadingLayer.visibility = View.VISIBLE
        updateHeaderUi()
        updateDownloadButton()

        val part = currentPart()
        val localOffline = part?.let { DownloadManager.getLocalFile(currentEpisode.id, it.label) }
        if (localOffline != null) {
            Toast.makeText(this, "正在播放已下載的離線影片", Toast.LENGTH_SHORT).show()
            startExoPlayer(Uri.fromFile(localOffline).toString(), emptyMap())
            return
        }

        lifecycleScope.launch {
            val streamUrl = withContext(Dispatchers.IO) {
                resolvePartStreamUrl(part, forceLiveResolve)
            }
            if (isFinishing || isExiting) return@launch
            if (streamUrl.isNullOrEmpty()) {
                showErrorState("尚未取得可播放之串流連結\n請檢查網路連線、嘗試重試或切換分段")
                return@launch
            }
            val headers = buildStreamHeaders(part, streamUrl)
            startExoPlayer(streamUrl, headers)
        }
    }

    private fun showErrorState(message: String) {
        hideOsd()
        bufferingStartMs = 0L
        stallFallbackHud.visibility = View.GONE
        loadingLayer.visibility = View.GONE
        errorText.text = message
        errorLayer.visibility = View.VISIBLE
        errorRetryBtn.post { errorRetryBtn.requestFocus() }
    }

    private suspend fun resolvePartStreamUrl(part: CatalogPart?, forceLiveResolve: Boolean): String? {
        if (!forceLiveResolve && part != null && part.streamUrl.isNotEmpty()) {
            return part.streamUrl
        }
        val url = part?.url ?: currentEpisode.url
        if (url.isNotEmpty()) {
            runCatching {
                when {
                    url.contains("kubb.tv/play/") -> KubbService().fetchPlayStreamUrl(url)?.let { return it }
                    url.contains("xiaobaotv.tv/movie/play/") -> XiaobaoService().fetchPlayStreamUrl(url)?.let { return it }
                    url.contains("nunuyy") && url.contains("/nnvod/") -> NunuyyService().fetchPlayStreamUrl(url)?.let { return it }
                    (url.contains("huarenok") || url.contains("huavod")) && url.contains("/vodplay/") -> HuarenokService().fetchPlayStreamUrl(url)?.let { return it }
                    // kkys20: the default "4K" line is APP-only (src:"") — auto-advance
                    // to the next line that actually embeds an m3u8.
                    url.contains("kkys20") && url.contains("/play/") -> Kkys20Service().resolvePlayableStream(url)?.let { return it }
                    KazumiService.isKazumiPlayUrl(url) -> KazumiService.resolvePlayStreamUrl(url)?.let { return it }
                    url.lowercase().contains(".m3u8") || url.lowercase().contains(".mp4") || url.contains("girigirilove") -> return url
                    url.contains("dbku.tv") || url.contains("dbkk.cc") || url.contains("/vodplay/") || url.contains("/dbkp/") -> {
                        DubokuService().fetchPlayStreamUrl(url)?.let { return it }
                    }
                    else -> {
                        val (code, body) = HttpClientProvider.getString(
                            url,
                            mapOf("User-Agent" to HttpClientProvider.DEFAULT_MOBILE_UA),
                            timeoutSec = 10L
                        )
                        if (code == 200) Parser.parseStreamUrl(body)?.let { return it }
                    }
                }
            }
        }
        return part?.streamUrl?.ifEmpty { part.fallbackStreamUrl }?.ifEmpty { null }
    }

    private fun buildStreamHeaders(part: CatalogPart?, streamUrl: String): Map<String, String> {
        val partUrl = part?.url.orEmpty()
        val isKubb = partUrl.contains("kubb.tv") || streamUrl.contains("kubb.tv") || currentEpisode.showId == "kubb"
        val isXiaobao = partUrl.contains("xiaobaotv.tv") || streamUrl.contains("xiaobaotv.tv") || currentEpisode.showId == "xiaobao"
        val isNunuyy = partUrl.contains("nunuyy") || streamUrl.contains("nunuyy") || currentEpisode.showId == "nunuyy"
        val isHuarenok = partUrl.contains("huarenok") || partUrl.contains("huavod") || streamUrl.contains("huavod") || streamUrl.contains("okhuaren") || currentEpisode.showId == "huarenok"
        val isKkys20 = partUrl.contains("kkys20") || streamUrl.contains("kkys20") || currentEpisode.showId == "kkys20"
        val isGirigiri = partUrl.contains("girigirilove") || streamUrl.contains("girigirilove") || currentEpisode.showId == "girigiri"
        val isMoonci = partUrl.startsWith("moonci:") || streamUrl.contains("moonci.com")
        val isXifan = currentEpisode.showId == "xifanacg" || partUrl.startsWith("xifan:") || streamUrl.contains("xifanacg") || streamUrl.contains("moedot.net") || streamUrl.contains("xfvod.pro")
        val isMoedotCdn = streamUrl.contains("moedot.net")
        val isDbkk = partUrl.contains("dbkk.cc") || streamUrl.contains("dbkk.cc")
        val isDuboku = isDbkk || streamUrl.contains("dbokutv.com") || streamUrl.contains("dbku.tv") || partUrl.contains("dbku.tv")
        val referer = when {
            isKubb -> "https://www.kubb.tv/"
            isXiaobao -> "https://www.xiaobaotv.tv/"
            isNunuyy -> "https://www.nunuyy5.com/"
            isHuarenok -> "https://huavod.com/"
            isKkys20 -> {
                // kkys20 playback referer must be the vod detail page.
                val kkysId = Kkys20Service.extractVodId(partUrl.ifEmpty { currentEpisode.url })
                if (kkysId.isNotEmpty()) {
                    "https://www.kkys20.com/detail/$kkysId.html"
                } else {
                    "https://www.kkys20.com/"
                }
            }
            isXifan -> if (isMoedotCdn) "" else "https://next.xifanacg.com/"
            isMoonci -> "https://www.moonci.com/"
            isGirigiri -> "https://ani.girigirilove.com/"
            isDbkk -> "https://www.dbkk.cc/"
            isDuboku -> "https://www.dbku.tv/"
            else -> "https://srgoideas.com/"
        }
        return buildMap {
            if (referer.isNotEmpty()) put("Referer", referer)
            if (isKubb) put("Origin", "https://www.kubb.tv")
            if (isKkys20) put("Origin", "https://www.kkys20.com")
            if (isMoonci && !isXifan) put("Origin", "https://www.moonci.com")
            if (isGirigiri && !isXifan) put("Origin", "https://ani.girigirilove.com")
            if (isXifan && !isMoedotCdn) put("Origin", "https://next.xifanacg.com")
            put("User-Agent", HttpClientProvider.DEFAULT_MOBILE_UA)
        }
    }

    private fun startExoPlayer(streamUrl: String, headers: Map<String, String>) {
        releasePlayerOnly(purgePrecache = false)

        val isLocal = streamUrl.startsWith("file://") || streamUrl.startsWith("/")
        val precacheOn = !isLocal && SettingsManager.precacheEnabled
        currentIsLocalPlayback = isLocal
        currentCachedPct = if (isLocal) 100 else 0
        cachedPctBadge.text = if (isLocal || precacheOn) "已快取 ${currentCachedPct}%" else "預先快取：關閉"

        // Low-RAM LoadControl tuned for 1 GB RAM TV boxes (12 MB target RAM buffer; larger horizon when pre-cache is enabled)
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(6_000, if (precacheOn) 120_000 else 15_000, 1_500, 3_000)
            .setTargetBufferBytes(12 * 1024 * 1024)
            .setPrioritizeTimeOverSizeThresholds(false)
            .build()

        val httpFactory = DefaultHttpDataSource.Factory()
            .setUserAgent(headers["User-Agent"] ?: HttpClientProvider.DEFAULT_MOBILE_UA)
            .setDefaultRequestProperties(headers)
            .setAllowCrossProtocolRedirects(true)

        val baseFactory = DefaultDataSource.Factory(this, httpFactory)
        val dataSourceFactory = if (precacheOn) {
            MediaPrecacheManager.buildCacheDataSourceFactory(this, baseFactory)
        } else {
            baseFactory
        }

        val player = ExoPlayer.Builder(this)
            .setLoadControl(loadControl)
            .setMediaSourceFactory(DefaultMediaSourceFactory(this).setDataSourceFactory(dataSourceFactory))
            .build()

        exoPlayer = player
        playerView.player = player
        player.playbackParameters = PlaybackParameters(playbackSpeed)
        player.setMediaItem(MediaItem.fromUri(streamUrl))

        // Non-blocking: start playback immediately and pre-cache ahead in background when enabled.
        player.playWhenReady = true
        loadingText.text = "正在載入串流..."

        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                when (state) {
                    Player.STATE_BUFFERING -> {
                        loadingLayer.visibility = View.VISIBLE
                        if (bufferingStartMs == 0L) {
                            bufferingStartMs = System.currentTimeMillis()
                        }
                    }
                    Player.STATE_READY -> {
                        bufferingStartMs = 0L
                        stallFallbackHud.visibility = View.GONE
                        errorLayer.visibility = View.GONE
                        loadingLayer.visibility = View.GONE
                        applyResumeIfNeeded(player)
                        startSkipIntroTimer()
                        updateProgressUi()
                    }
                    Player.STATE_ENDED -> {
                        bufferingStartMs = 0L
                        stallFallbackHud.visibility = View.GONE
                        persistCurrentPosition(force = true)
                        val isLast = currentPartIndex + 1 >= currentEpisode.parts.size
                        SleepTimerManager.onPartFinished(isLast)
                        if (!isAutoAdvancing && SettingsManager.autoPlayNext) {
                            proceedAutoPlayNext()
                        }
                    }
                    else -> {}
                }
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                playPauseBtn.text = if (isPlaying) "⏸ 暫停" else "▶ 播放"
                if (isPlaying) {
                    bufferingStartMs = 0L
                    stallFallbackHud.visibility = View.GONE
                }
                syncBackgroundAudio(isPlaying)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) updatePipParams()
            }

            override fun onPlayerError(error: PlaybackException) {
                showErrorState("無法播放串流：${error.localizedMessage ?: error.errorCodeName}")
            }
        })

        player.prepare()
        mainHandler.removeCallbacks(progressTickRunnable)
        mainHandler.post(progressTickRunnable)
    }

    private fun applyResumeIfNeeded(player: ExoPlayer) {
        if (pendingResumeApplied) return
        pendingResumeApplied = true
        val part = currentPart() ?: return
        val rec = PlaybackHistoryManager.getRecord(currentEpisode.id, part.label) ?: return
        val dur = player.duration
        if (rec.positionMs > 5000L && (dur <= 0 || rec.positionMs < dur - 8000L)) {
            player.seekTo(rec.positionMs)
        }
    }

    private fun startSkipIntroTimer() {
        if (skipIntroDismissedForPart || isAudioOnlyMode) return
        val pos = exoPlayer?.currentPosition ?: 0L
        if (pos > 30_000L) return
        skipIntroWindowActive = true
        skipIntroBtn.visibility = View.VISIBLE
        if (!showOsd && !isScreenLocked) {
            skipIntroBtn.post { if (skipIntroBtn.visibility == View.VISIBLE && !showOsd) skipIntroBtn.requestFocus() }
        }
        mainHandler.removeCallbacks(skipIntroHideRunnable)
        mainHandler.postDelayed(skipIntroHideRunnable, 5000L)
    }

    private fun skipIntro() {
        mainHandler.removeCallbacks(skipIntroHideRunnable)
        skipIntroWindowActive = false
        skipIntroDismissedForPart = true
        skipIntroBtn.visibility = View.GONE
        if (!showOsd) rootFrame.requestFocus()
        val p = exoPlayer ?: return
        val dur = p.duration
        val target = (p.currentPosition + 90_000L).let { if (dur > 0) it.coerceAtMost(dur - 2000L) else it }
        p.seekTo(target.coerceAtLeast(0L))
    }

    private fun dismissFloatingHudIfAny(): Boolean {
        if (stallFallbackHud.visibility == View.VISIBLE) {
            stallFallbackHud.visibility = View.GONE
            if (!showOsd) rootFrame.requestFocus()
            return true
        }
        if (showAutoPlayHud) {
            cancelAutoPlayCountdown()
            if (!showOsd) rootFrame.requestFocus()
            return true
        }
        if (skipIntroWindowActive || skipIntroBtn.visibility == View.VISIBLE) {
            mainHandler.removeCallbacks(skipIntroHideRunnable)
            skipIntroWindowActive = false
            skipIntroDismissedForPart = true
            skipIntroBtn.visibility = View.GONE
            if (!showOsd) rootFrame.requestFocus()
            return true
        }
        return false
    }

    private fun updateProgressUi() {
        val p = exoPlayer ?: return
        if (p.playbackState == Player.STATE_BUFFERING && p.playWhenReady) {
            if (bufferingStartMs == 0L) bufferingStartMs = System.currentTimeMillis()
            if (System.currentTimeMillis() - bufferingStartMs >= 4000L && stallFallbackHud.visibility != View.VISIBLE) {
                stallFallbackHud.visibility = View.VISIBLE
                if (!showOsd && !isScreenLocked) {
                    stallResolveBtn.post { if (stallFallbackHud.visibility == View.VISIBLE && !showOsd) stallResolveBtn.requestFocus() }
                }
            }
        } else if (p.isPlaying) {
            bufferingStartMs = 0L
            if (stallFallbackHud.visibility == View.VISIBLE) {
                stallFallbackHud.visibility = View.GONE
                if (!showOsd) rootFrame.requestFocus()
            }
        }

        val pos = p.currentPosition.coerceAtLeast(0L)
        val dur = p.duration.coerceAtLeast(0L)
        val bufferedPos = p.bufferedPosition.coerceAtLeast(0L)
        val cachedPct = MediaPrecacheManager.computeCachedPercent(bufferedPos, dur, p.bufferedPercentage)
        currentCachedPct = cachedPct
        cachedPctBadge.text = if (currentIsLocalPlayback || SettingsManager.precacheEnabled) {
            "已快取 ${cachedPct}%"
        } else {
            "預先快取：關閉"
        }

        if (!isDraggingSeek && dur > 0L) {
            seekBar.progress = ((pos * 1000L) / dur).toInt().coerceIn(0, 1000)
            seekBar.secondaryProgress = ((bufferedPos * 1000L) / dur).toInt().coerceIn(0, 1000)
            val posFormatted = PlaybackRecord.formatMs(pos)
            val durFormatted = PlaybackRecord.formatMs(dur)
            posText.text = posFormatted
            durText.text = durFormatted
            if (::audioOnlyProgressTxt.isInitialized) {
                val stateLabel = if (p.isPlaying) "播放中" else "已暫停"
                audioOnlyProgressTxt.text = "$posFormatted / $durFormatted · $stateLabel"
            }

            if (p.isPlaying) persistCurrentPosition(force = false)

            if (SettingsManager.autoPlayNext && !autoPlayDismissedForPart && !showAutoPlayHud && dur > 30_000L && dur - pos <= 10_000L) {
                val hasNext = (currentPartIndex + 1 < currentEpisode.parts.size) || findNextEpisodeInPlaylist() != null
                if (hasNext) startAutoPlayCountdown()
            }
        }
    }

    private fun persistCurrentPosition(force: Boolean) {
        val p = exoPlayer ?: return
        val dur = p.duration
        if (dur <= 0L) return
        val part = currentPart() ?: return
        PlaybackHistoryManager.savePosition(
            episodeId = currentEpisode.id,
            partLabel = part.label,
            partIndex = currentPartIndex,
            positionMs = p.currentPosition,
            durationMs = dur,
            episodeTitle = currentEpisode.title,
            thumbnailUrl = currentEpisode.poster.ifEmpty { currentEpisode.backdrop },
            showName = currentEpisode.showName,
            episode = currentEpisode,
            forcePersist = force
        )
    }

    private fun startAutoPlayCountdown() {
        val nextPart = currentEpisode.parts.getOrNull(currentPartIndex + 1)
        val nextEp = if (nextPart == null) findNextEpisodeInPlaylist() else null
        if (nextPart == null && nextEp == null) return

        showAutoPlayHud = true
        autoPlayCountdown = 5
        autoPlayTitle.text = if (nextPart != null) "即將播放：${nextPart.label}" else "下一集：${nextEp!!.title}"
        autoPlayCountdownTxt.text = "5 秒後自動播放"
        autoPlayHud.visibility = View.VISIBLE
        if (!showOsd && !isScreenLocked) {
            autoPlayNowBtn.post { if (autoPlayHud.visibility == View.VISIBLE && !showOsd) autoPlayNowBtn.requestFocus() }
        }
        mainHandler.removeCallbacks(autoPlayRunnable)
        mainHandler.postDelayed(autoPlayRunnable, 1000L)
    }

    private fun cancelAutoPlayCountdown() {
        mainHandler.removeCallbacks(autoPlayRunnable)
        showAutoPlayHud = false
        autoPlayDismissedForPart = true
        autoPlayHud.visibility = View.GONE
        if (!showOsd) rootFrame.requestFocus()
    }

    private fun proceedAutoPlayNext() {
        mainHandler.removeCallbacks(autoPlayRunnable)
        showAutoPlayHud = false
        autoPlayHud.visibility = View.GONE
        isAutoAdvancing = true
        if (currentPartIndex + 1 < currentEpisode.parts.size) {
            initPlayerForPart(currentPartIndex + 1)
        } else {
            val nextEp = findNextEpisodeInPlaylist()
            if (nextEp != null) {
                currentEpisode = nextEp
                initPlayerForPart(0)
            }
        }
    }

    private fun findNextEpisodeInPlaylist(): CatalogEpisode? {
        val idx = playlist.indexOfFirst { it.id == currentEpisode.id }
        return if (idx >= 0 && idx + 1 < playlist.size) playlist[idx + 1] else null
    }

    private fun findPrevEpisodeInPlaylist(): CatalogEpisode? {
        val idx = playlist.indexOfFirst { it.id == currentEpisode.id }
        return if (idx > 0) playlist[idx - 1] else null
    }

    private fun switchToPrev() {
        if (currentPartIndex > 0) {
            persistCurrentPosition(force = true)
            initPlayerForPart(currentPartIndex - 1)
        } else {
            val prev = findPrevEpisodeInPlaylist()
            if (prev != null) {
                persistCurrentPosition(force = true)
                currentEpisode = prev
                initPlayerForPart(0)
            } else {
                Toast.makeText(this, "已經是第一段", Toast.LENGTH_SHORT).show()
            }
        }
    }

    private fun switchToNext() {
        if (currentPartIndex + 1 < currentEpisode.parts.size) {
            persistCurrentPosition(force = true)
            initPlayerForPart(currentPartIndex + 1)
        } else {
            val next = findNextEpisodeInPlaylist()
            if (next != null) {
                persistCurrentPosition(force = true)
                currentEpisode = next
                initPlayerForPart(0)
            } else {
                Toast.makeText(this, "已經是最後一段", Toast.LENGTH_SHORT).show()
            }
        }
    }

    private fun effectiveRecommendations(): List<CatalogEpisode> {
        val explicit = recommendations.filter { it.id != currentEpisode.id }
        if (explicit.isNotEmpty()) return explicit.take(12)
        return playlist.filter { it.id != currentEpisode.id }.take(12)
    }

    private fun showRecommendationsOverlay() {
        val recs = effectiveRecommendations()
        if (recs.isEmpty()) return
        mainHandler.removeCallbacks(osdHideRunnable)
        val t = SettingsManager.activeTheme
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(this@PlayerActivity, 18), dp(this@PlayerActivity, 16), dp(this@PlayerActivity, 18), dp(this@PlayerActivity, 16))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderDefault, dpf(this@PlayerActivity, 16f))
        }
        container.addView(TextView(this).apply {
            text = "✨ 相關推薦 (${recs.size})"
            textSize = 17f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            setPadding(0, 0, 0, dp(this@PlayerActivity, 10))
        })
        val listCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val dlg = AlertDialog.Builder(this).setView(container).create()
        dlg.window?.setBackgroundDrawableResource(android.R.color.transparent)
        for (rec in recs) {
            val subtitle = listOfNotNull(
                rec.showName.takeIf { it.isNotEmpty() },
                rec.date.takeIf { it.isNotEmpty() }
            ).joinToString(" · ")
            val label = if (subtitle.isNotEmpty()) "${rec.title} ($subtitle)" else rec.title
            listCol.addView(UiHelpers.makeFocusableButton(this, label, selected = false) {
                dlg.dismiss()
                if (rec.parts.isNotEmpty()) {
                    persistCurrentPosition(force = true)
                    currentEpisode = rec
                    initPlayerForPart(0)
                } else {
                    persistCurrentPosition(force = true)
                    setResult(
                        RESULT_OK,
                        Intent().putExtra(EXTRA_RECOMMENDED_EPISODE_JSON, rec.toJson().toString())
                    )
                    finish()
                }
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(this@PlayerActivity, 6)
                }
            })
        }
        container.addView(ScrollView(this).apply {
            isFocusable = false
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
            addView(listCol)
        })
        dlg.setOnDismissListener { resetOsdTimer() }
        dlg.show()
    }

    private fun showPartsOverlay() {
        mainHandler.removeCallbacks(osdHideRunnable)
        val t = SettingsManager.activeTheme
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(this@PlayerActivity, 18), dp(this@PlayerActivity, 16), dp(this@PlayerActivity, 18), dp(this@PlayerActivity, 16))
            background = TvDrawables.pill(t.surfaceSecondary, t.borderDefault, dpf(this@PlayerActivity, 16f))
        }
        container.addView(TextView(this).apply {
            text = "選擇分段 / 集數"
            textSize = 17f
            setTypeface(null, Typeface.BOLD)
            setTextColor(t.textPrimary)
            setPadding(0, 0, 0, dp(this@PlayerActivity, 10))
        })
        val listCol = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val dlg = AlertDialog.Builder(this).setView(container).create()
        dlg.window?.setBackgroundDrawableResource(android.R.color.transparent)

        currentEpisode.parts.forEachIndexed { idx, part ->
            val active = idx == currentPartIndex
            val rec = PlaybackHistoryManager.getRecord(currentEpisode.id, part.label)
            val status = when {
                active -> " · 播放中"
                rec?.isCompleted == true -> " · ✓ 已看完"
                rec != null -> " · ▶ ${rec.positionFormatted}"
                else -> ""
            }
            listCol.addView(UiHelpers.makeFocusableButton(this, "${part.label}$status", selected = active) {
                dlg.dismiss()
                if (idx != currentPartIndex) {
                    persistCurrentPosition(force = true)
                    initPlayerForPart(idx)
                }
            }.apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = dp(this@PlayerActivity, 6)
                }
            })
        }
        if (playlist.size > 1) {
            listCol.addView(TextView(this).apply {
                text = "播放清單劇集 (${playlist.size})"
                textSize = 13f
                setTextColor(t.textSecondary)
                setPadding(0, dp(this@PlayerActivity, 10), 0, dp(this@PlayerActivity, 6))
            })
            playlist.forEach { ep ->
                val active = ep.id == currentEpisode.id
                listCol.addView(UiHelpers.makeFocusableButton(this, "${ep.title} ${if (active) "✓" else ""}", selected = active) {
                    dlg.dismiss()
                    if (!active) {
                        persistCurrentPosition(force = true)
                        currentEpisode = ep
                        initPlayerForPart(0)
                    }
                }.apply {
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = dp(this@PlayerActivity, 6)
                    }
                })
            }
        }
        container.addView(ScrollView(this).apply {
            isFocusable = false
            addView(listCol)
        })
        dlg.setOnDismissListener { resetOsdTimer() }
        dlg.show()
        dlg.window?.let { win ->
            val dm = resources.displayMetrics
            win.setLayout(minOf((dm.widthPixels * 0.68f).toInt(), dp(this, 680)), WindowManager.LayoutParams.WRAP_CONTENT)
        }
    }

    private fun togglePlayPause() {
        val p = exoPlayer ?: return
        if (p.isPlaying) p.pause() else p.play()
        resetOsdTimer()
    }

    private fun seekRelative(seconds: Int) {
        if (isScreenLocked) return
        val p = exoPlayer ?: return
        val dur = p.duration
        val target = (p.currentPosition + seconds * 1000L).let {
            if (dur > 0) it.coerceIn(0L, dur) else it.coerceAtLeast(0L)
        }
        p.seekTo(target)
        Toast.makeText(this, if (seconds > 0) "+${seconds}秒" else "${seconds}秒", Toast.LENGTH_SHORT).show()
        resetOsdTimer()
    }

    private fun applyPlaybackSpeed(speed: Float) {
        val snapped = availableSpeeds.minByOrNull { kotlin.math.abs(it - speed) } ?: 1.0f
        playbackSpeed = snapped
        exoPlayer?.playbackParameters = PlaybackParameters(snapped)
        speedBtn.text = "${snapped}x"
        resetOsdTimer()
    }

    private fun showSpeedSliderDialog() {
        mainHandler.removeCallbacks(osdHideRunnable)
        val initialIdx = availableSpeeds.indexOfFirst { kotlin.math.abs(it - playbackSpeed) < 0.01f }
            .let { if (it < 0) availableSpeeds.indexOf(1.0f) else it }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(this@PlayerActivity, 20), dp(this@PlayerActivity, 16), dp(this@PlayerActivity, 20), dp(this@PlayerActivity, 16))
        }
        val headerLabel = TextView(this).apply {
            text = "播放倍速：${availableSpeeds[initialIdx]}x"
            textSize = 17f
            setTextColor(android.graphics.Color.WHITE)
            setTypeface(null, android.graphics.Typeface.BOLD)
        }
        root.addView(headerLabel)

        val seek = SeekBar(this).apply {
            max = availableSpeeds.size - 1
            progress = initialIdx
        }

        fun updateIdx(newIdx: Int) {
            val clamped = newIdx.coerceIn(0, availableSpeeds.size - 1)
            if (seek.progress != clamped) seek.progress = clamped
            val speed = availableSpeeds[clamped]
            headerLabel.text = "播放倍速：${speed}x"
            applyPlaybackSpeed(speed)
        }

        seek.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(seekBar: SeekBar?, progress: Int, fromUser: Boolean) {
                if (fromUser) updateIdx(progress)
            }
            override fun onStartTrackingTouch(seekBar: SeekBar?) {}
            override fun onStopTrackingTouch(seekBar: SeekBar?) {}
        })

        val sliderRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(this@PlayerActivity, 12), 0, dp(this@PlayerActivity, 8))
        }
        val decBtn = UiHelpers.makeFocusableButton(this, "－", compact = true) {
            updateIdx(seek.progress - 1)
        }
        val incBtn = UiHelpers.makeFocusableButton(this, "＋", compact = true) {
            updateIdx(seek.progress + 1)
        }
        sliderRow.addView(decBtn)
        sliderRow.addView(seek, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = dp(this@PlayerActivity, 8)
            marginEnd = dp(this@PlayerActivity, 8)
        })
        sliderRow.addView(incBtn)
        root.addView(sliderRow)

        val labelsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        availableSpeeds.forEachIndexed { idx, s ->
            val chip = UiHelpers.makeFocusableButton(this, "${s}x", compact = true) {
                updateIdx(idx)
            }
            labelsRow.addView(chip, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        }
        root.addView(labelsRow)

        AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
            .setView(root)
            .setNeutralButton("重設 1.0x") { _, _ ->
                applyPlaybackSpeed(1.0f)
            }
            .setPositiveButton("確定", null)
            .setOnDismissListener { resetOsdTimer() }
            .show()
    }

    private fun cycleScaleMode() {
        val vals = VideoScaleMode.entries
        scaleMode = vals[(scaleMode.ordinal + 1) % vals.size]
        playerView.resizeMode = scaleMode.resizeMode
        scaleBtn.text = scaleMode.label
        Toast.makeText(this, "畫面比例：${scaleMode.label}", Toast.LENGTH_SHORT).show()
        resetOsdTimer()
    }

    private fun toggleAudioOnlyMode() {
        isAudioOnlyMode = !isAudioOnlyMode
        audioOnlyLayer.visibility = if (isAudioOnlyMode) View.VISIBLE else View.GONE
        audioBtn.text = if (isAudioOnlyMode) "📺 恢復畫面" else "🎧 聽音頻"
        if (isAudioOnlyMode) {
            hideOsd()
            syncBackgroundAudio(exoPlayer?.isPlaying == true)
        } else {
            showOsdNow()
        }
    }

    private fun lockScreen() {
        isScreenLocked = true
        hideOsd()
        showLockNotice()
    }

    private fun unlockScreen() {
        isScreenLocked = false
        lockBanner.visibility = View.GONE
        showOsdNow()
    }

    private fun showLockNotice() {
        lockBanner.visibility = View.VISIBLE
        lockBanner.requestFocus()
        mainHandler.postDelayed({ if (isScreenLocked) lockBanner.visibility = View.GONE }, 3000L)
    }

    private fun showOsdNow() {
        if (isScreenLocked) return
        showOsd = true
        osdLayer.visibility = View.VISIBLE
        playPauseBtn.requestFocus()
        resetOsdTimer()
    }

    private fun hideOsd() {
        showOsd = false
        osdLayer.visibility = View.GONE
        rootFrame.requestFocus()
    }

    private fun toggleOsd() {
        if (showOsd) hideOsd() else showOsdNow()
    }

    private fun resetOsdTimer() {
        mainHandler.removeCallbacks(osdHideRunnable)
        if (showOsd && !isScreenLocked) {
            mainHandler.postDelayed(osdHideRunnable, 6000L)
        }
    }

    private fun registerPipActionReceiver() {
        unregisterPipActionReceiver()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                when (intent?.action) {
                    ACTION_TV_PIP_CONTROL -> {
                        when (intent.getIntExtra(EXTRA_PIP_CONTROL_TYPE, 0)) {
                            PIP_CONTROL_REWIND -> seekRelative(-10)
                            PIP_CONTROL_FORWARD -> seekRelative(10)
                            PIP_CONTROL_PLAY_PAUSE -> togglePlayPause()
                        }
                    }
                    ACTION_TV_CAST_CONTROL -> {
                        val command = intent.getStringExtra(EXTRA_CAST_COMMAND).orEmpty()
                        val deltaSec = intent.getIntExtra(EXTRA_CAST_DELTA_SEC, 0)
                        when (command) {
                            "togglePlay" -> togglePlayPause()
                            "play" -> if (exoPlayer?.isPlaying == false) togglePlayPause()
                            "pause" -> if (exoPlayer?.isPlaying == true) togglePlayPause()
                            "seekBy" -> if (deltaSec != 0) seekRelative(deltaSec)
                            "stop" -> finish()
                        }
                    }
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(ACTION_TV_PIP_CONTROL)
            addAction(ACTION_TV_CAST_CONTROL)
        }
        ContextCompat.registerReceiver(
            this,
            receiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        pipActionReceiver = receiver
    }

    private fun unregisterPipActionReceiver() {
        runCatching { pipActionReceiver?.let { unregisterReceiver(it) } }
        pipActionReceiver = null
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildPipRemoteAction(controlType: Int, iconRes: Int, title: String): RemoteAction {
        val intent = Intent(ACTION_TV_PIP_CONTROL).apply {
            setPackage(packageName)
            putExtra(EXTRA_PIP_CONTROL_TYPE, controlType)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = PendingIntent.getBroadcast(this, controlType, intent, flags)
        return RemoteAction(Icon.createWithResource(this, iconRes), title, title, pendingIntent)
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildPipParams(): PictureInPictureParams {
        val isPlaying = exoPlayer?.isPlaying == true
        val playPauseAction = buildPipRemoteAction(
            PIP_CONTROL_PLAY_PAUSE,
            if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            if (isPlaying) "暫停" else "播放"
        )
        val actions = if (maxNumPictureInPictureActions >= 3) {
            listOf(
                buildPipRemoteAction(PIP_CONTROL_REWIND, android.R.drawable.ic_media_rew, "倒轉 10 秒"),
                playPauseAction,
                buildPipRemoteAction(PIP_CONTROL_FORWARD, android.R.drawable.ic_media_ff, "快進 10 秒")
            )
        } else {
            listOf(playPauseAction)
        }
        return PictureInPictureParams.Builder()
            .setAspectRatio(Rational(16, 9))
            .setActions(actions)
            .build()
    }

    private fun enterPip() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
        ) {
            hideOsd()
            enterPictureInPictureMode(buildPipParams())
        }
    }

    private fun updatePipParams() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode) {
            runCatching {
                setPictureInPictureParams(buildPipParams())
            }
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        if (isInPictureInPictureMode) {
            hideOsd()
            skipIntroBtn.visibility = View.GONE
            autoPlayHud.visibility = View.GONE
            stallFallbackHud.visibility = View.GONE
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            exoPlayer?.isPlaying == true &&
            !isAudioOnlyMode &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
        ) {
            enterPip()
        }
    }

    private fun syncBackgroundAudio(isPlaying: Boolean) {
        val partLabel = currentPart()?.label ?: "Part ${currentPartIndex + 1}"
        if (isPlaying && (SettingsManager.backgroundPlay || isAudioOnlyMode)) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !requestedNotifThisSession) {
                requestedNotifThisSession = true
                if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2002)
                }
            }
            BackgroundAudioService.start(this, currentEpisode.title, partLabel)
        } else if (!isPlaying) {
            BackgroundAudioService.stop(this)
        }
    }

    override fun onStop() {
        super.onStop()
        persistCurrentPosition(force = true)
        val inPip = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) isInPictureInPictureMode else false
        if (!inPip && !SettingsManager.backgroundPlay && !isAudioOnlyMode) {
            exoPlayer?.pause()
        }
    }

    private fun isMenuKey(keyCode: Int): Boolean = when (keyCode) {
        KeyEvent.KEYCODE_MENU,
        KeyEvent.KEYCODE_INFO,
        KeyEvent.KEYCODE_SETTINGS,
        KeyEvent.KEYCODE_BUTTON_START,
        KeyEvent.KEYCODE_TV_CONTENTS_MENU -> true
        else -> false
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val keyCode = event.keyCode
        if (isMenuKey(keyCode)) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                if (isScreenLocked) {
                    showLockNotice()
                } else if (errorLayer.visibility != View.VISIBLE) {
                    toggleOsd()
                }
            }
            return true
        }
        if (event.action != KeyEvent.ACTION_DOWN) return super.dispatchKeyEvent(event)

        when (keyCode) {
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> { togglePlayPause(); return true }
            KeyEvent.KEYCODE_MEDIA_PLAY -> { exoPlayer?.play(); return true }
            KeyEvent.KEYCODE_MEDIA_PAUSE -> { exoPlayer?.pause(); return true }
            KeyEvent.KEYCODE_MEDIA_REWIND -> { seekRelative(-10); return true }
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> { seekRelative(10); return true }
            KeyEvent.KEYCODE_1 -> { if (currentEpisode.parts.isNotEmpty()) initPlayerForPart(0); return true }
            KeyEvent.KEYCODE_2 -> { if (currentEpisode.parts.size > 1) initPlayerForPart(1); return true }
            KeyEvent.KEYCODE_3 -> { if (currentEpisode.parts.size > 2) initPlayerForPart(2); return true }
            KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_ESCAPE -> {
                if (isScreenLocked) {
                    unlockScreen()
                    return true
                }
                if (showOsd) {
                    hideOsd()
                    return true
                }
                if (dismissFloatingHudIfAny()) {
                    return true
                }
                if (isAudioOnlyMode) {
                    toggleAudioOnlyMode()
                    return true
                }
                exitPlayer()
                return true
            }
        }

        if (isScreenLocked) {
            showLockNotice()
            return true
        }

        if (errorLayer.visibility == View.VISIBLE) {
            return super.dispatchKeyEvent(event)
        }

        if (showOsd) {
            resetOsdTimer()
            return super.dispatchKeyEvent(event)
        }

        // Let focused floating HUDs handle D-pad navigation & OK presses cleanly
        val focused = currentFocus
        val hudFocused = focused != null && (
            focused == skipIntroBtn ||
                isDescendantOf(focused, autoPlayHud) ||
                isDescendantOf(focused, stallFallbackHud)
            )
        if (hudFocused) {
            if (keyCode == KeyEvent.KEYCODE_DPAD_UP || keyCode == KeyEvent.KEYCODE_DPAD_DOWN) {
                showOsdNow()
                return true
            }
            if (focused == skipIntroBtn &&
                (keyCode == KeyEvent.KEYCODE_DPAD_LEFT || keyCode == KeyEvent.KEYCODE_DPAD_RIGHT)
            ) {
                seekRelative(if (keyCode == KeyEvent.KEYCODE_DPAD_RIGHT) 10 else -10)
                return true
            }
            return super.dispatchKeyEvent(event)
        }

        return when (keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> { seekRelative(-10); true }
            KeyEvent.KEYCODE_DPAD_RIGHT -> { seekRelative(10); true }
            KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN -> { showOsdNow(); true }
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_SPACE -> {
                if (isAudioOnlyMode && keyCode != KeyEvent.KEYCODE_SPACE) {
                    toggleAudioOnlyMode()
                } else {
                    togglePlayPause()
                }
                true
            }
            else -> super.dispatchKeyEvent(event)
        }
    }

    private fun isDescendantOf(child: View, container: View): Boolean {
        var cur: View? = child
        while (cur != null) {
            if (cur == container) return true
            cur = cur.parent as? View
        }
        return false
    }

    private fun exitPlayer() {
        if (isExiting) return
        isExiting = true
        persistCurrentPosition(force = true)
        BackgroundAudioService.stop(this)
        releasePlayerOnly(purgePrecache = true)
        finish()
    }

    private fun releasePlayerOnly(purgePrecache: Boolean = false) {
        mainHandler.removeCallbacks(progressTickRunnable)
        mainHandler.removeCallbacks(osdHideRunnable)
        mainHandler.removeCallbacks(skipIntroHideRunnable)
        mainHandler.removeCallbacks(autoPlayRunnable)
        currentCachedPct = 0
        exoPlayer?.let { p ->
            playerView.player = null
            p.release()
        }
        exoPlayer = null
        if (purgePrecache) {
            MediaPrecacheManager.clearDiskCacheAsync(this)
        }
    }

    override fun onDestroy() {
        unregisterPipActionReceiver()
        SleepTimerManager.removeListener(sleepTimerListener)
        SleepTimerManager.onExpired = null
        FavoritesManager.removeListener(favoritesListener)
        DownloadManager.removeListener(downloadsListener)
        BackgroundAudioService.stop(this)
        releasePlayerOnly(purgePrecache = true)
        super.onDestroy()
    }
}
