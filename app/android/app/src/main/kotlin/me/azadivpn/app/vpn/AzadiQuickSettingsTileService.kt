package me.azadivpn.app.vpn

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.core.content.ContextCompat
import me.azadivpn.app.MainActivity
import me.azadivpn.app.R
import java.util.Locale

/**
 * Android Quick Settings Tile (`TileService`) allowing one-tap connect and
 * disconnect directly from the system Quick Settings shade without opening
 * Azadi VPN.
 *
 * Uses `ACTIVE_TILE = true` so SystemUI only wakes the tile when
 * [VpnSessionCoordinator] explicitly pushes a state change via
 * [requestTileSync].
 */
class AzadiQuickSettingsTileService : TileService() {
    companion object {
        private const val PREFS_NAME = "azadi_quick_settings_tile"
        private const val KEY_TILE_ADDED = "tile_added"
        private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
        private const val FLUTTER_LOCALE_KEY = "flutter.appearance.localeCode"
        private const val LAUNCH_PENDING_INTENT_REQUEST_CODE = 4410

        @Volatile
        private var activeTileInstance: AzadiQuickSettingsTileService? = null

        fun isTileAdded(context: Context): Boolean {
            return try {
                context.applicationContext
                    .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getBoolean(KEY_TILE_ADDED, false)
            } catch (_: Exception) {
                false
            }
        }

        fun markTileAdded(context: Context, added: Boolean) {
            try {
                context.applicationContext
                    .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_TILE_ADDED, added)
                    .apply()
            } catch (_: Exception) {
            }
        }

        /**
         * Syncs any live listening tile immediately and asks Android SystemUI
         * to refresh the active tile state. Safe to call from any thread.
         */
        fun requestTileSync(context: Context) {
            val appCtx = context.applicationContext
            try {
                activeTileInstance?.syncTileFromCoordinator()
            } catch (_: Exception) {
            }
            try {
                requestListeningState(
                    appCtx,
                    ComponentName(appCtx, AzadiQuickSettingsTileService::class.java),
                )
            } catch (_: Exception) {
            }
        }

        fun isPersianLocale(context: Context): Boolean {
            return try {
                val savedCode = context.applicationContext
                    .getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
                    .getString(FLUTTER_LOCALE_KEY, "system")
                    ?.trim()
                    ?.lowercase(Locale.ROOT)
                when (savedCode) {
                    "fa" -> true
                    "en" -> false
                    else -> Locale.getDefault().language.equals("fa", ignoreCase = true)
                }
            } catch (_: Exception) {
                Locale.getDefault().language.equals("fa", ignoreCase = true)
            }
        }

        fun resolveLocalizedSubtitle(context: Context, status: String): String {
            val fa = isPersianLocale(context)
            return when (status) {
                "connected" -> if (fa) "متصل" else "Connected"
                "connecting" -> if (fa) "در حال اتصال..." else "Connecting..."
                else -> if (fa) "قطع شده" else "Disconnected"
            }
        }

        fun resolveNotificationConnectingLabel(context: Context): String {
            return if (isPersianLocale(context)) {
                "در حال اتصال..."
            } else {
                "Connecting..."
            }
        }
    }

    override fun onTileAdded() {
        super.onTileAdded()
        VpnSessionCoordinator.initContext(applicationContext)
        markTileAdded(applicationContext, true)
        syncTileFromCoordinator()
    }

    override fun onTileRemoved() {
        super.onTileRemoved()
        markTileAdded(applicationContext, false)
    }

    override fun onStartListening() {
        super.onStartListening()
        VpnSessionCoordinator.initContext(applicationContext)
        markTileAdded(applicationContext, true)
        activeTileInstance = this
        syncTileFromCoordinator()
    }

    override fun onStopListening() {
        if (activeTileInstance === this) {
            activeTileInstance = null
        }
        super.onStopListening()
    }

    override fun onClick() {
        super.onClick()
        VpnSessionCoordinator.initContext(applicationContext)
        if (isLocked) {
            unlockAndRun {
                handleTileTap()
            }
        } else {
            handleTileTap()
        }
    }

    private fun handleTileTap() {
        val appCtx = applicationContext
        val status = VpnSessionCoordinator.getCurrentStatus()

        if (status == "connected") {
            applyTileVisual("idle")
            VpnSessionCoordinator.disconnectAsync(appCtx) {
                VpnSessionCoordinator.emitStatusEvent(status = "idle")
            }
            return
        }

        if (status == "connecting") {
            applyTileVisual("idle")
            VpnSessionCoordinator.cancelInFlightAsync(appCtx) {
                VpnSessionCoordinator.emitStatusEvent(status = "idle")
            }
            return
        }

        // Idle or error: verify OS VPN consent & saved config (or live Flutter session).
        val hasVpnPermission = VpnService.prepare(appCtx) == null
        val canConnectDirectly = hasVpnPermission && (
            VpnSessionCoordinator.hasAttachedEventSink() ||
                VpnSessionCoordinator.hasPersistedTilePayload(appCtx)
            )
        if (!canConnectDirectly) {
            launchMainActivityAndCollapse()
            return
        }

        applyTileVisual("connecting")
        try {
            val startIntent = Intent(appCtx, AzadiVpnService::class.java).apply {
                action = AzadiVpnService.ACTION_TILE_CONNECT
            }
            ContextCompat.startForegroundService(appCtx, startIntent)
        } catch (_: Exception) {
            applyTileVisual("idle")
            launchMainActivityAndCollapse()
        }
    }

    private fun launchMainActivityAndCollapse() {
        val launchIntent = Intent(applicationContext, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP,
            )
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val pendingIntent = PendingIntent.getActivity(
                    this,
                    LAUNCH_PENDING_INTENT_REQUEST_CODE,
                    launchIntent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
                startActivityAndCollapse(pendingIntent)
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(launchIntent)
            }
        } catch (_: Exception) {
            try {
                applicationContext.startActivity(launchIntent)
            } catch (_: Exception) {
            }
        }
    }

    internal fun syncTileFromCoordinator() {
        applyTileVisual(VpnSessionCoordinator.getCurrentStatus())
    }

    private fun applyTileVisual(status: String) {
        val tile = qsTile ?: return
        val subtitle = resolveLocalizedSubtitle(applicationContext, status)
        tile.label = "Azadi VPN"
        tile.icon = Icon.createWithResource(this, R.drawable.ic_stat_azadi_vpn)
        tile.state = when (status) {
            "connected", "connecting" -> Tile.STATE_ACTIVE
            else -> Tile.STATE_INACTIVE
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = subtitle
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            tile.stateDescription = subtitle
        }
        tile.updateTile()
    }
}
