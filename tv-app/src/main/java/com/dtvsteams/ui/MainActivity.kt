package com.dtvsteams.ui

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.lifecycle.lifecycleScope
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.ShowChannels
import com.dtvsteams.services.DefaultHomePage
import com.dtvsteams.services.GlobalSearchResultItem
import com.dtvsteams.services.GlobalSearchSourceId
import com.dtvsteams.services.SettingsManager
import com.dtvsteams.services.TvCastPayload
import com.dtvsteams.services.TvCastReceiver
import com.dtvsteams.services.UpdateManager
import kotlinx.coroutines.launch
import org.json.JSONObject

class MainActivity : AppCompatActivity() {
    private sealed interface ScreenEntry {
        data class TvShows(val view: TvShowsView) : ScreenEntry
        data class VodPortal(val view: VodPortalView) : ScreenEntry
        data class VodDetail(val view: VodDetailView) : ScreenEntry
        data class Library(val view: LibraryView) : ScreenEntry
    }

    private lateinit var rootContainer: FrameLayout
    private val backStack = mutableListOf<ScreenEntry>()
    private var lastRootBackPressMs = 0L
    private var tvCastReceiver: TvCastReceiver? = null

    private val playerLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        if (result.resultCode == Activity.RESULT_OK) {
            val raw = result.data?.getStringExtra(PlayerActivity.EXTRA_RECOMMENDED_EPISODE_JSON)
            if (!raw.isNullOrEmpty()) {
                runCatching { CatalogEpisode.fromJson(JSONObject(raw)) }
                    .getOrNull()
                    ?.let { openSourceDetailFromEpisode(it) }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        rootContainer = FrameLayout(this).apply {
            layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            setBackgroundColor(SettingsManager.activeTheme.canvas)
        }
        setContentView(rootContainer)

        openDefaultHome(SettingsManager.defaultHomePage)

        tvCastReceiver = TvCastReceiver(
            onCastReceived = { payload ->
                runOnUiThread { handleIncomingTvCast(payload) }
            },
            onControlReceived = { cmd ->
                runOnUiThread {
                    sendBroadcast(Intent(PlayerActivity.ACTION_TV_CAST_CONTROL).apply {
                        setPackage(packageName)
                        putExtra(PlayerActivity.EXTRA_CAST_COMMAND, cmd.command)
                        putExtra(PlayerActivity.EXTRA_CAST_DELTA_SEC, cmd.deltaSec)
                    })
                }
            }
        ).also { it.start() }

        // Silent startup update check (enforces 12h cooldown)
        lifecycleScope.launch {
            val info = UpdateManager.checkForUpdate(manual = false)
            if (info != null && info.hasUpdate && UpdateManager.dismissedVersion != info.latestVersion && !isFinishing) {
                Dialogs.showNewVersionDialog(this@MainActivity, lifecycleScope, info) {
                    openSettingsDialog()
                }
            }
        }
    }

    private fun openDefaultHome(page: DefaultHomePage) {
        when (page) {
            DefaultHomePage.TV_SHOWS -> pushRoot(createTvShowsEntry(ShowChannels.defaultChannel.id))
            DefaultHomePage.DUBOKU -> pushRoot(createPortalEntry(VodPortalType.DUBOKU))
            DefaultHomePage.KUBB -> pushRoot(createPortalEntry(VodPortalType.KUBB))
            DefaultHomePage.XIAOBAO -> pushRoot(createPortalEntry(VodPortalType.XIAOBAO))
            DefaultHomePage.NUNUYY -> pushRoot(createPortalEntry(VodPortalType.NUNUYY))
            DefaultHomePage.HUARENOK -> pushRoot(createPortalEntry(VodPortalType.HUARENOK))
            DefaultHomePage.KKYS20 -> pushRoot(createPortalEntry(VodPortalType.KKYS20))
            DefaultHomePage.GIRIGIRI -> pushRoot(createPortalEntry(VodPortalType.GIRIGIRI))
            DefaultHomePage.KAZUMI -> pushRoot(createPortalEntry(VodPortalType.KAZUMI))
            DefaultHomePage.XIFANACG -> pushRoot(createPortalEntry(VodPortalType.XIFANACG))
        }
    }

    private fun pushRoot(entry: ScreenEntry) {
        clearStack()
        pushScreen(entry)
    }

    private fun pushScreen(entry: ScreenEntry) {
        backStack.add(entry)
        renderTopScreen()
    }

    private fun popScreen(): Boolean {
        if (backStack.size <= 1) return false
        val removed = backStack.removeAt(backStack.lastIndex)
        destroyEntry(removed)
        renderTopScreen()
        return true
    }

    private fun clearStack() {
        backStack.forEach { destroyEntry(it) }
        backStack.clear()
    }

    private fun destroyEntry(entry: ScreenEntry) {
        when (entry) {
            is ScreenEntry.TvShows -> entry.view.destroy()
            is ScreenEntry.VodPortal -> entry.view.destroy()
            is ScreenEntry.VodDetail -> entry.view.destroy()
            is ScreenEntry.Library -> entry.view.destroy()
        }
    }

    private fun renderTopScreen() {
        rootContainer.removeAllViews()
        rootContainer.setBackgroundColor(SettingsManager.activeTheme.canvas)
        val top = backStack.lastOrNull() ?: return
        when (top) {
            is ScreenEntry.TvShows -> {
                rootContainer.addView(top.view.root)
                top.view.requestInitialFocus()
            }
            is ScreenEntry.VodPortal -> {
                rootContainer.addView(top.view.root)
                top.view.requestInitialFocus()
            }
            is ScreenEntry.VodDetail -> {
                rootContainer.addView(top.view.root)
                top.view.requestInitialFocus()
            }
            is ScreenEntry.Library -> {
                rootContainer.addView(top.view.root)
                top.view.requestInitialFocus()
            }
        }
    }

    private fun rebuildAllThemes() {
        rootContainer.setBackgroundColor(SettingsManager.activeTheme.canvas)
        for (entry in backStack) {
            when (entry) {
                is ScreenEntry.TvShows -> entry.view.rebuildTheme()
                is ScreenEntry.VodPortal -> entry.view.rebuildTheme()
                is ScreenEntry.VodDetail -> entry.view.rebuildTheme()
                is ScreenEntry.Library -> entry.view.rebuildTheme()
            }
        }
    }

    private fun openChannelPicker(activeId: String) {
        Dialogs.showChannelPicker(
            activity = this,
            activeId = activeId,
            onSelectShow = { ch ->
                val cur = backStack.lastOrNull()
                if (cur is ScreenEntry.TvShows) {
                    cur.view.selectChannel(ch)
                } else {
                    pushRoot(createTvShowsEntry(ch.id))
                }
            },
            onSelectDuboku = { pushRoot(createPortalEntry(VodPortalType.DUBOKU)) },
            onSelectKubb = { pushRoot(createPortalEntry(VodPortalType.KUBB)) },
            onSelectXiaobao = { pushRoot(createPortalEntry(VodPortalType.XIAOBAO)) },
            onSelectNunuyy = { pushRoot(createPortalEntry(VodPortalType.NUNUYY)) },
            onSelectHuarenok = { pushRoot(createPortalEntry(VodPortalType.HUARENOK)) },
            onSelectKkys20 = { pushRoot(createPortalEntry(VodPortalType.KKYS20)) },
            onSelectGirigiri = { pushRoot(createPortalEntry(VodPortalType.GIRIGIRI)) },
            onSelectKazumi = { pushRoot(createPortalEntry(VodPortalType.KAZUMI)) },
            onSelectXifanacg = { pushRoot(createPortalEntry(VodPortalType.XIFANACG)) }
        )
    }

    private fun openTvCastDialog() {
        val receiver = tvCastReceiver
        Dialogs.showTvCastReceiverDialog(
            activity = this,
            receiverUrl = receiver?.receiverUrl(),
            isRunning = receiver?.isRunning == true
        )
    }

    private fun handleIncomingTvCast(payload: TvCastPayload) {
        if (isFinishing || isDestroyed) return
        val label = payload.title.ifEmpty { payload.id }
        Toast.makeText(this, "📲 收到手機推播：$label", Toast.LENGTH_SHORT).show()
        if (payload.source == GlobalSearchSourceId.TV) {
            val ep = payload.toCatalogEpisode()
            startActivity(PlayerActivity.createIntent(this, ep, payload.partIndex, playlist = listOf(ep)))
            return
        }
        val portal = payload.source.portalType ?: return
        pushScreen(createVodDetailEntry(portal, payload.toVodCard()))
    }

    private fun openSettingsDialog() {
        Dialogs.showSettingsAndUpdateDialog(
            activity = this,
            scope = lifecycleScope,
            onThemeChanged = { rebuildAllThemes() },
            onSwitchHomePortal = { page -> openDefaultHome(page) },
            onOpenTvCast = { openTvCastDialog() }
        )
    }

    private fun createTvShowsEntry(channelId: String): ScreenEntry.TvShows {
        val view = TvShowsView(
            activity = this,
            scope = lifecycleScope,
            initialChannelId = channelId,
            onSwitchChannelPicker = { openChannelPicker(it) },
            onOpenLibrary = { pushScreen(createLibraryEntry(0)) },
            onOpenSettings = { openSettingsDialog() },
            onPlayEpisode = { ep, partIdx, playlist ->
                startActivity(PlayerActivity.createIntent(this, ep, partIdx, playlist = playlist))
            },
            onOpenGlobalResult = { item -> openGlobalSearchResult(item) },
            onOpenTvCast = { openTvCastDialog() }
        )
        return ScreenEntry.TvShows(view)
    }

    private fun createPortalEntry(portalType: VodPortalType): ScreenEntry.VodPortal {
        val view = VodPortalView(
            activity = this,
            scope = lifecycleScope,
            portalType = portalType,
            onSwitchChannelPicker = { openChannelPicker(it) },
            onOpenLibrary = { pushScreen(createLibraryEntry(0)) },
            onOpenSettings = { openSettingsDialog() },
            onOpenDetail = { card ->
                pushScreen(createVodDetailEntry(portalType, card))
            },
            onOpenGlobalResult = { item -> openGlobalSearchResult(item) },
            onOpenTvCast = { openTvCastDialog() }
        )
        return ScreenEntry.VodPortal(view)
    }

    private fun openGlobalSearchResult(item: GlobalSearchResultItem) {
        if (item.source == GlobalSearchSourceId.TV) {
            val ep = item.tvEpisode ?: return
            startActivity(PlayerActivity.createIntent(this, ep, 0, playlist = listOf(ep)))
            return
        }
        val portal = item.source.portalType ?: return
        pushScreen(createVodDetailEntry(portal, item.card))
    }

    private fun createVodDetailEntry(portalType: VodPortalType, card: UnifiedVodCard): ScreenEntry.VodDetail {
        val view = VodDetailView(
            activity = this,
            scope = lifecycleScope,
            portalType = portalType,
            card = card,
            onBack = { popScreen() },
            onOpenRelated = { rel -> pushScreen(createVodDetailEntry(portalType, rel)) },
            onPlayEpisode = { ep, partIdx, recs ->
                playerLauncher.launch(
                    PlayerActivity.createIntent(this, ep, partIdx, recommendations = recs)
                )
            }
        )
        return ScreenEntry.VodDetail(view)
    }

    private fun createLibraryEntry(initialTab: Int): ScreenEntry.Library {
        val view = LibraryView(
            activity = this,
            initialTab = initialTab,
            onBack = { popScreen() },
            onOpenSourceDetail = { ep -> openSourceDetailFromEpisode(ep) },
            onPlayEpisode = { ep, partIdx ->
                startActivity(PlayerActivity.createIntent(this, ep, partIdx))
            }
        )
        return ScreenEntry.Library(view)
    }

    private fun openSourceDetailFromEpisode(ep: CatalogEpisode) {
        UiHelpers.openSourceFromEpisode(
            ep = ep,
            onOpenTvChannel = { channelId -> pushRoot(createTvShowsEntry(channelId)) },
            onOpenDubokuDetail = { d ->
                pushScreen(createVodDetailEntry(VodPortalType.DUBOKU, UnifiedVodCard(d.id, d.title, d.detailUrl, d.posterUrl)))
            },
            onOpenKubbDetail = { k ->
                pushScreen(createVodDetailEntry(VodPortalType.KUBB, UnifiedVodCard(k.key, k.title, "", k.posterUrl)))
            },
            onOpenXiaobaoDetail = { x ->
                pushScreen(createVodDetailEntry(VodPortalType.XIAOBAO, UnifiedVodCard(x.id, x.title, x.detailUrl, x.posterUrl)))
            },
            onOpenNunuyyDetail = { n ->
                pushScreen(createVodDetailEntry(VodPortalType.NUNUYY, UnifiedVodCard(n.id, n.title, n.detailUrl, n.posterUrl)))
            },
            onOpenHuarenokDetail = { h ->
                pushScreen(createVodDetailEntry(VodPortalType.HUARENOK, UnifiedVodCard(h.id, h.title, h.detailUrl, h.posterUrl)))
            },
            onOpenKkys20Detail = { k ->
                pushScreen(createVodDetailEntry(VodPortalType.KKYS20, UnifiedVodCard(k.id, k.title, k.detailUrl, k.posterUrl)))
            },
            onOpenGirigiriDetail = { g ->
                pushScreen(createVodDetailEntry(VodPortalType.GIRIGIRI, UnifiedVodCard(g.id, g.title, g.detailUrl, g.posterUrl)))
            },
            onOpenKazumiDetail = { k ->
                pushScreen(createVodDetailEntry(VodPortalType.KAZUMI, UnifiedVodCard(k.id, k.title, k.detailUrl, k.posterUrl)))
            },
            onOpenXifanacgDetail = { x ->
                pushScreen(createVodDetailEntry(VodPortalType.XIFANACG, UnifiedVodCard(x.id, x.title, x.detailUrl, x.posterUrl)))
            }
        )
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN &&
            (event.keyCode == KeyEvent.KEYCODE_BACK || event.keyCode == KeyEvent.KEYCODE_ESCAPE)
        ) {
            if (popScreen()) {
                lastRootBackPressMs = 0L
                return true
            }
            val now = System.currentTimeMillis()
            if (now - lastRootBackPressMs > 2000L) {
                lastRootBackPressMs = now
                Toast.makeText(this, "再按一次返回鍵離開 dTVSteams", Toast.LENGTH_SHORT).show()
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onDestroy() {
        tvCastReceiver?.stop()
        tvCastReceiver = null
        clearStack()
        super.onDestroy()
    }
}
