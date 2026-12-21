package me.azadivpn.app.vpn

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.DnsResolver
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import hev.htproxy.TProxyService
import io.flutter.plugin.common.EventChannel
import io.nekohasekai.libbox.BridgeOptions
import io.nekohasekai.libbox.BridgeSession
import io.nekohasekai.libbox.CommandServer
import io.nekohasekai.libbox.CommandServerHandler
import io.nekohasekai.libbox.ConnectionOwner
import io.nekohasekai.libbox.ExchangeContext
import io.nekohasekai.libbox.InterfaceUpdateListener
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.LocalDNSTransport
import io.nekohasekai.libbox.NeighborUpdateListener
import io.nekohasekai.libbox.NetworkInterface
import io.nekohasekai.libbox.NetworkInterfaceIterator
import io.nekohasekai.libbox.Notification
import io.nekohasekai.libbox.OverrideOptions
import io.nekohasekai.libbox.PlatformInterface
import io.nekohasekai.libbox.PlatformUser
import io.nekohasekai.libbox.RoutePrefix
import io.nekohasekai.libbox.SetupOptions
import io.nekohasekai.libbox.ShellSession
import io.nekohasekai.libbox.StringIterator
import io.nekohasekai.libbox.SystemProxyStatus
import io.nekohasekai.libbox.TunOptions
import io.nekohasekai.libbox.WIFIState
import me.azadivpn.app.BuildConfig
import me.azadivpn.app.MainActivity
import me.azadivpn.app.R
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.net.Inet6Address
import java.nio.charset.StandardCharsets
import java.util.Collections
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.max

data class CoreStartPayload(
    val engineKey: String,
    val transportLabel: String,
    val singboxConfigJson: String,
    val hevSocks5Yaml: String,
    val socksPort: Int,
    val mtu: Int,
    val allowIpv6: Boolean,
    val connectTimeoutMs: Int,
    val probeTimeoutMs: Int,
    val aetherProtocol: String = "masque_auto",
    val exitCountryCode: String = "auto",
    val scanMode: String = "turbo",
    val dpiNoise: String = "firewall",
    val tlsFragmentEnabled: Boolean = false,
    val tlsFragmentSize: String = "8-16",
    val tlsFragmentDelay: String = "2-10",
    val echEnabled: Boolean = false,
    val ipPreference: String = "v4",
    val upstreamProxyUrl: String = "",
    val preferredMasqueVariant: String = "quic",
    val forceGatewayRescan: Boolean = false,
    val masqueSni: String = "www.cloudflare.com",
    val enableQuicV2Opener: Boolean = true,
    val enableH2Fallback: Boolean = true,
    val enableNoize: Boolean = true,
    val quickReconnect: Boolean = true,
    val cleanWarpEndpoint: String? = null,
    val splitTunnelingEnabled: Boolean = false,
    val splitTunnelingMode: String = "bypass",
    val splitTunnelingApps: List<String> = emptyList(),
)

data class CoreStartOutcome(
    val engineKey: String,
    val transportLabel: String,
    val latencyMs: Int,
    val usedHevFallback: Boolean,
    val activeVariant: String? = null,
    val clashApiPort: Int = 0,
    val loopbackProxyPort: Int = 0,
)

private data class ServiceStartResult(
    val success: Boolean,
    val usedHevFallback: Boolean = false,
    val latencyMs: Int? = null,
    val clashApiPort: Int = 0,
    val loopbackProxyPort: Int = 0,
    val diagnosticMessage: String? = null,
)

/**
 * Process-wide coordinator between Flutter's `VpnBridgeHandler` and Android's
 * foreground `AzadiVpnService`.
 */
object VpnSessionCoordinator {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pipelineExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "azadi-vpn-pipeline").apply { isDaemon = true }
    }
    private val statusExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "azadi-vpn-status").apply { isDaemon = true }
    }
    private val teardownExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "azadi-vpn-teardown").apply { isDaemon = true }
    }
    private val cancelled = AtomicBoolean(false)
    private val pipelineGeneration = AtomicLong(0L)
    private val statusLock = Any()

    @Volatile
    private var appContext: Context? = null

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var activeService: AzadiVpnService? = null

    @Volatile
    private var coreManager: LocalCoreProcessManager? = null

    @Volatile
    private var pendingServiceStart: CompletableFuture<ServiceStartResult>? = null

    @Volatile
    private var pipelineStarting: Boolean = false

    @Volatile
    private var currentStatus: String = "idle"

    @Volatile
    private var lastEngineKey: String? = null

    @Volatile
    private var lastTransportLabel: String? = null

    @Volatile
    private var lastWarpStage: String? = null

    @Volatile
    private var lastLatencyMs: Int? = null

    @Volatile
    private var lastErrorCode: String? = null

    @Volatile
    private var lastIsReconnecting: Boolean = false

    @Volatile
    private var connectedSinceEpochMs: Long? = null

    @Volatile
    private var activeClashApiPort: Int = 0

    @Volatile
    private var activeLoopbackProxyPort: Int = 0

    @Volatile
    private var totalDownloadBytes: Long = 0L

    @Volatile
    private var totalUploadBytes: Long = 0L

    @Volatile
    private var lastDiagnosticMessage: String? = null

    @Volatile
    private var lastStartPayload: CoreStartPayload? = null

    private const val TILE_PAYLOAD_FILENAME = "quick_tile_last_payload.json"

    fun initContext(context: Context) {
        appContext = context.applicationContext
    }

    fun hasAttachedEventSink(): Boolean = eventSink != null

    fun isPipelineStartingOrConnected(): Boolean {
        synchronized(statusLock) {
            return pipelineStarting || currentStatus == "connected"
        }
    }

    fun getCurrentStatus(): String {
        synchronized(statusLock) {
            if ((currentStatus == "connected" || currentStatus == "connecting") &&
                activeService == null &&
                pendingServiceStart == null &&
                !pipelineStarting
            ) {
                resetStateToIdleLocked()
            }
            return currentStatus
        }
    }

    fun hasPersistedTilePayload(context: Context): Boolean {
        val file = File(context.applicationContext.filesDir, TILE_PAYLOAD_FILENAME)
        return file.isFile && file.length() > 2L
    }

    private fun persistTilePayload(context: Context, payload: CoreStartPayload) {
        try {
            val dir = context.applicationContext.filesDir
            val target = File(dir, TILE_PAYLOAD_FILENAME)
            val tmp = File(dir, "$TILE_PAYLOAD_FILENAME.tmp")
            val json = JSONObject().apply {
                put("engineKey", payload.engineKey)
                put("transportLabel", payload.transportLabel)
                put("singboxConfigJson", payload.singboxConfigJson)
                put("hevSocks5Yaml", payload.hevSocks5Yaml)
                put("socksPort", payload.socksPort)
                put("mtu", payload.mtu)
                put("allowIpv6", payload.allowIpv6)
                put("connectTimeoutMs", payload.connectTimeoutMs)
                put("probeTimeoutMs", payload.probeTimeoutMs)
                put("aetherProtocol", payload.aetherProtocol)
                put("exitCountryCode", payload.exitCountryCode)
                put("scanMode", payload.scanMode)
                put("dpiNoise", payload.dpiNoise)
                put("tlsFragmentEnabled", payload.tlsFragmentEnabled)
                put("tlsFragmentSize", payload.tlsFragmentSize)
                put("tlsFragmentDelay", payload.tlsFragmentDelay)
                put("echEnabled", payload.echEnabled)
                put("ipPreference", payload.ipPreference)
                put("upstreamProxyUrl", payload.upstreamProxyUrl)
                put("preferredMasqueVariant", payload.preferredMasqueVariant)
                put("masqueSni", payload.masqueSni)
                put("enableQuicV2Opener", payload.enableQuicV2Opener)
                put("enableH2Fallback", payload.enableH2Fallback)
                put("enableNoize", payload.enableNoize)
                put("quickReconnect", payload.quickReconnect)
                if (payload.cleanWarpEndpoint != null) {
                    put("cleanWarpEndpoint", payload.cleanWarpEndpoint)
                }
                put("splitTunnelingEnabled", payload.splitTunnelingEnabled)
                put("splitTunnelingMode", payload.splitTunnelingMode)
                put("splitTunnelingApps", JSONArray(payload.splitTunnelingApps))
            }
            tmp.writeText(json.toString(), StandardCharsets.UTF_8)
            if (!tmp.renameTo(target)) {
                target.writeText(json.toString(), StandardCharsets.UTF_8)
                tmp.delete()
            }
        } catch (_: Exception) {
        }
    }

    private fun loadPersistedTilePayload(context: Context): CoreStartPayload? {
        return try {
            val file = File(context.applicationContext.filesDir, TILE_PAYLOAD_FILENAME)
            if (!file.isFile || file.length() <= 2L) return null
            val json = JSONObject(file.readText(StandardCharsets.UTF_8))
            val engineKey = json.optString("engineKey", "").trim()
            val singboxConfigJson = json.optString("singboxConfigJson", "").trim()
            if (engineKey.isEmpty() || singboxConfigJson.isEmpty()) return null
            val appsArr = json.optJSONArray("splitTunnelingApps")
            val apps = ArrayList<String>()
            if (appsArr != null) {
                for (i in 0 until appsArr.length()) {
                    val pkg = appsArr.optString(i, "").trim()
                    if (pkg.isNotEmpty()) apps.add(pkg)
                }
            }
            CoreStartPayload(
                engineKey = engineKey,
                transportLabel = json.optString("transportLabel", engineKey),
                singboxConfigJson = singboxConfigJson,
                hevSocks5Yaml = json.optString("hevSocks5Yaml", ""),
                socksPort = json.optInt("socksPort", 0),
                mtu = json.optInt("mtu", 1280),
                allowIpv6 = json.optBoolean("allowIpv6", false),
                connectTimeoutMs = json.optInt("connectTimeoutMs", 15000),
                probeTimeoutMs = json.optInt("probeTimeoutMs", 7000),
                aetherProtocol = json.optString("aetherProtocol", "masque_auto"),
                exitCountryCode = json.optString("exitCountryCode", "auto"),
                scanMode = json.optString("scanMode", "turbo"),
                dpiNoise = json.optString("dpiNoise", "firewall"),
                tlsFragmentEnabled = json.optBoolean("tlsFragmentEnabled", false),
                tlsFragmentSize = json.optString("tlsFragmentSize", "8-16"),
                tlsFragmentDelay = json.optString("tlsFragmentDelay", "2-10"),
                echEnabled = json.optBoolean("echEnabled", false),
                ipPreference = json.optString("ipPreference", "v4"),
                upstreamProxyUrl = json.optString("upstreamProxyUrl", ""),
                preferredMasqueVariant = json.optString("preferredMasqueVariant", "quic"),
                forceGatewayRescan = false,
                masqueSni = json.optString("masqueSni", "www.cloudflare.com"),
                enableQuicV2Opener = json.optBoolean("enableQuicV2Opener", true),
                enableH2Fallback = json.optBoolean("enableH2Fallback", true),
                enableNoize = json.optBoolean("enableNoize", true),
                quickReconnect = json.optBoolean("quickReconnect", true),
                cleanWarpEndpoint = if (json.has("cleanWarpEndpoint") && !json.isNull("cleanWarpEndpoint")) {
                    json.optString("cleanWarpEndpoint")
                } else {
                    null
                },
                splitTunnelingEnabled = json.optBoolean("splitTunnelingEnabled", false),
                splitTunnelingMode = json.optString("splitTunnelingMode", "bypass"),
                splitTunnelingApps = apps,
            )
        } catch (_: Exception) {
            null
        }
    }

    internal fun notifyQuickSettingsTile(context: Context? = appContext) {
        val ctx = context?.applicationContext ?: appContext ?: return
        AzadiQuickSettingsTileService.requestTileSync(ctx)
    }

    internal fun emitTileConnectRequest() {
        val payload = hashMapOf<String, Any?>(
            "status" to "tile_connect_request",
        )
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    /**
     * Headless single-shot connect launched directly from the Quick Settings
     * Tile while `AzadiVpnService` is already promoted to foreground.
     */
    internal fun startHeadlessFromTile(context: Context) {
        val appCtx = context.applicationContext
        initContext(appCtx)
        pipelineExecutor.execute {
            val payload = lastStartPayload ?: loadPersistedTilePayload(appCtx)
            if (payload == null) {
                activeService?.teardownAndStop(emitIdleEvent = false)
                emitStatusEvent(status = "idle")
                return@execute
            }
            try {
                val outcome = startPipeline(
                    context = appCtx,
                    payload = payload.copy(forceGatewayRescan = false),
                    preserveForegroundService = true,
                )
                emitStatusEvent(
                    status = "connected",
                    engineKey = outcome.engineKey,
                    transportLabel = outcome.transportLabel,
                    latencyMs = outcome.latencyMs,
                    isReconnecting = false,
                )
            } catch (_: Exception) {
                activeService?.teardownAndStop(emitIdleEvent = false)
                emitStatusEvent(status = "idle")
            }
        }
    }

    fun runOnPipelineExecutor(task: () -> Unit) {
        pipelineExecutor.execute(task)
    }

    fun runOnStatusExecutor(task: () -> Unit) {
        statusExecutor.execute(task)
    }

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
        if (sink != null) {
            // Query status snapshot (including loopback Clash API session totals)
            // OFF the Android Main Thread so NetworkOnMainThreadException never
            // zeroes out totalDownloadBytes / totalUploadBytes on cold relaunch.
            statusExecutor.execute {
                if (eventSink !== sink) return@execute
                val snapshot = getStatusSnapshot()
                mainHandler.post {
                    if (eventSink === sink) {
                        sink.success(snapshot)
                    }
                }
            }
        }
    }

    fun clearEventSinkIfMatching(sink: EventChannel.EventSink?) {
        if (sink != null && eventSink === sink) {
            eventSink = null
        }
    }

    fun getStatusSnapshot(): HashMap<String, Any?> {
        val clashPortToQuery: Int
        synchronized(statusLock) {
            if ((currentStatus == "connected" || currentStatus == "connecting") &&
                activeService == null &&
                pendingServiceStart == null &&
                !pipelineStarting
            ) {
                resetStateToIdleLocked()
            }
            clashPortToQuery =
                if (currentStatus == "connected" && activeClashApiPort > 0) {
                    activeClashApiPort
                } else {
                    0
                }
        }
        if (clashPortToQuery > 0) {
            val freshTotals = queryClashConnectionsTotals(clashPortToQuery)
            if (freshTotals != null) {
                synchronized(statusLock) {
                    if (currentStatus == "connected") {
                        if (freshTotals.first > totalDownloadBytes) {
                            totalDownloadBytes = freshTotals.first
                        }
                        if (freshTotals.second > totalUploadBytes) {
                            totalUploadBytes = freshTotals.second
                        }
                    }
                }
            }
        }
        synchronized(statusLock) {
            return buildStatusMapLocked()
        }
    }

    private fun queryClashConnectionsTotals(clashApiPort: Int): Pair<Long, Long>? {
        if (clashApiPort !in 1024..65535) return null
        var conn: java.net.HttpURLConnection? = null
        return try {
            val url = java.net.URL("http://127.0.0.1:$clashApiPort/connections")
            conn = (url.openConnection() as java.net.HttpURLConnection).apply {
                connectTimeout = 300
                readTimeout = 300
                requestMethod = "GET"
            }
            if (conn.responseCode != 200) return null
            val body = conn.inputStream.bufferedReader().use { it.readText() }
            val json = org.json.JSONObject(body)
            val dl = json.optLong("downloadTotal", -1L)
            val ul = json.optLong("uploadTotal", -1L)
            if (dl >= 0L && ul >= 0L) dl to ul else null
        } catch (_: Throwable) {
            null
        } finally {
            conn?.disconnect()
        }
    }

    private fun buildStatusMapLocked(): HashMap<String, Any?> {
        return hashMapOf(
            "status" to currentStatus,
            "engineKey" to lastEngineKey,
            "transportLabel" to lastTransportLabel,
            "warpStage" to lastWarpStage,
            "latencyMs" to lastLatencyMs,
            "errorCode" to lastErrorCode,
            "isReconnecting" to lastIsReconnecting,
            "connectedSinceEpochMs" to connectedSinceEpochMs,
            "clashApiPort" to activeClashApiPort,
            "loopbackProxyPort" to activeLoopbackProxyPort,
            "totalDownloadBytes" to totalDownloadBytes,
            "totalUploadBytes" to totalUploadBytes,
        )
    }

    private fun resetStateToIdleLocked() {
        currentStatus = "idle"
        lastErrorCode = null
        lastWarpStage = null
        lastIsReconnecting = false
        connectedSinceEpochMs = null
        activeClashApiPort = 0
        activeLoopbackProxyPort = 0
        totalDownloadBytes = 0L
        totalUploadBytes = 0L
    }

    fun invalidateAetherCache(context: Context): Int =
        ensureCoreManager(context).invalidateLastConnCache()

    fun hasAetherQuickReconnectCache(context: Context): Boolean =
        ensureCoreManager(context).hasLastConnCache()

    fun isCancelled(): Boolean = cancelled.get()

    fun getLastDiagnosticMessage(): String? = lastDiagnosticMessage

    fun cancelInFlightAsync(context: Context, onComplete: (() -> Unit)? = null) {
        val appCtx = context.applicationContext
        initContext(appCtx)
        // Flip cancellation flags & unblock any awaiting start future immediately
        // without blocking the caller (typically Android's Main/UI thread).
        cancelled.set(true)
        pipelineGeneration.incrementAndGet()
        pipelineStarting = false
        lastStartPayload = null
        HealthProber.cancelActiveProbe()
        pendingServiceStart?.complete(ServiceStartResult(success = false))
        pendingServiceStart = null
        synchronized(statusLock) {
            resetStateToIdleLocked()
        }
        notifyQuickSettingsTile(appCtx)
        teardownExecutor.execute {
            try {
                ensureCoreManager(appCtx).stopActiveProcess()
                activeService?.teardownAndStop(emitIdleEvent = false)
            } finally {
                notifyQuickSettingsTile(appCtx)
                onComplete?.invoke()
            }
        }
    }

    fun cancelInFlight(context: Context) {
        initContext(context)
        cancelled.set(true)
        pipelineGeneration.incrementAndGet()
        pipelineStarting = false
        lastStartPayload = null
        HealthProber.cancelActiveProbe()
        pendingServiceStart?.complete(ServiceStartResult(success = false))
        pendingServiceStart = null
        synchronized(statusLock) {
            resetStateToIdleLocked()
        }
        notifyQuickSettingsTile(context)
        ensureCoreManager(context).stopActiveProcess()
        activeService?.teardownAndStop(emitIdleEvent = false)
    }

    fun startPipeline(
        context: Context,
        payload: CoreStartPayload,
        preserveForegroundService: Boolean = false,
    ): CoreStartOutcome {
        initContext(context)
        val myGen = pipelineGeneration.incrementAndGet()
        cancelled.set(false)
        pipelineStarting = true
        lastDiagnosticMessage = null
        val manager = ensureCoreManager(context)
        fun isStale(): Boolean = cancelled.get() || pipelineGeneration.get() != myGen

        try {
            val keepForeground =
                preserveForegroundService || (activeService?.isTileBootstrapping() == true)
            // Ensure previous tunnel/process state is cleanly released before probing next core.
            if (keepForeground) {
                activeService?.resetTunnelForBootstrap()
            } else {
                activeService?.teardownAndStop(emitIdleEvent = false)
            }
            manager.stopActiveProcess()
            manager.clearLastDiagnostic()

            if (isStale()) {
                synchronized(statusLock) {
                    resetStateToIdleLocked()
                }
                if (keepForeground) {
                    activeService?.teardownAndStop(emitIdleEvent = false)
                }
                notifyQuickSettingsTile(context)
                throw IllegalStateException("CANCELLED")
            }

            val isDirectSingBox = payload.engineKey == "emergency_nodes" ||
                payload.engineKey == "global_reality"

            var activeSocksPort = payload.socksPort
            var activeVariant: String? = null
            var transportDisplay = transportDisplayName(
                payload.engineKey,
                payload.aetherProtocol,
                null,
                payload.singboxConfigJson,
            )

            synchronized(statusLock) {
                currentStatus = "connecting"
                lastEngineKey = payload.engineKey
                lastTransportLabel = transportDisplay
                lastLatencyMs = null
                lastErrorCode = null
                lastIsReconnecting = false
                connectedSinceEpochMs = null
                activeClashApiPort = 0
                activeLoopbackProxyPort = 0
            }
            notifyQuickSettingsTile(context)

            val upstreamLatency: Int? = if (isDirectSingBox) {
                emitStatusEvent(
                    status = "connecting",
                    engineKey = payload.engineKey,
                    transportLabel = transportDisplay,
                )
                null
            } else {
                val result = manager.startCore(
                    options = AetherStartOptions(
                        engineKey = payload.engineKey,
                        preferredSocksPort = payload.socksPort,
                        connectTimeoutMs = payload.connectTimeoutMs,
                        probeTimeoutMs = payload.probeTimeoutMs,
                        aetherProtocol = payload.aetherProtocol,
                        exitCountryCode = payload.exitCountryCode,
                        scanMode = payload.scanMode,
                        dpiNoise = payload.dpiNoise,
                        tlsFragmentEnabled = payload.tlsFragmentEnabled,
                        tlsFragmentSize = payload.tlsFragmentSize,
                        tlsFragmentDelay = payload.tlsFragmentDelay,
                        echEnabled = payload.echEnabled,
                        ipPreference = payload.ipPreference,
                        upstreamProxyUrl = payload.upstreamProxyUrl,
                        preferredMasqueVariant = payload.preferredMasqueVariant,
                        forceGatewayRescan = payload.forceGatewayRescan,
                        masqueSni = payload.masqueSni,
                        enableQuicV2Opener = payload.enableQuicV2Opener,
                        enableH2Fallback = payload.enableH2Fallback,
                        enableNoize = payload.enableNoize,
                        quickReconnect = payload.quickReconnect,
                        cleanWarpEndpoint = payload.cleanWarpEndpoint,
                    ),
                    isCancelled = { isStale() },
                    onStageUpdate = { stageLabel ->
                        if (isStale()) return@startCore
                        transportDisplay = stageLabel
                        emitStatusEvent(
                            status = "connecting",
                            engineKey = payload.engineKey,
                            transportLabel = stageLabel,
                        )
                    },
                    onWarpStageUpdate = { warpStage ->
                        if (isStale()) return@startCore
                        emitStatusEvent(
                            status = "connecting",
                            engineKey = payload.engineKey,
                            transportLabel = transportDisplay,
                            warpStage = warpStage,
                        )
                    },
                    onDiagnosticLog = { diag ->
                        val level = if (diag.startsWith("Trying ")) "info" else "error"
                        if (level == "error") {
                            lastDiagnosticMessage = diag
                        }
                        emitDiagnosticEvent(diag, level = level)
                    },
                ) ?: run {
                    val diag = manager.lastDiagnostic
                    if (diag != null) {
                        lastDiagnosticMessage = diag
                    }
                    synchronized(statusLock) {
                        resetStateToIdleLocked()
                    }
                    notifyQuickSettingsTile(context)
                    if (isStale()) {
                        throw IllegalStateException("CANCELLED")
                    }
                    throw IllegalStateException("PROBE_TIMEOUT")
                }

                activeSocksPort = result.socksPort
                activeVariant = result.activeVariant
                transportDisplay = transportDisplayName(
                    payload.engineKey,
                    payload.aetherProtocol,
                    activeVariant,
                    payload.singboxConfigJson,
                )
                result.latencyMs
            }

            if (isStale()) {
                manager.stopActiveProcess()
                synchronized(statusLock) {
                    resetStateToIdleLocked()
                }
                notifyQuickSettingsTile(context)
                throw IllegalStateException("CANCELLED")
            }

            synchronized(statusLock) {
                lastEngineKey = payload.engineKey
                lastTransportLabel = transportDisplay
                lastLatencyMs = upstreamLatency
            }

            val readyFuture = CompletableFuture<ServiceStartResult>()
            pendingServiceStart = readyFuture

            val intent = Intent(context, AzadiVpnService::class.java).apply {
                action = AzadiVpnService.ACTION_START
                putExtra(AzadiVpnService.EXTRA_ENGINE_KEY, payload.engineKey)
                putExtra(AzadiVpnService.EXTRA_TRANSPORT_LABEL, transportDisplay)
                putExtra(AzadiVpnService.EXTRA_SINGBOX_CONFIG, payload.singboxConfigJson)
                putExtra(AzadiVpnService.EXTRA_HEV_YAML, payload.hevSocks5Yaml)
                putExtra(AzadiVpnService.EXTRA_SOCKS_PORT, activeSocksPort)
                putExtra(AzadiVpnService.EXTRA_MTU, payload.mtu)
                putExtra(AzadiVpnService.EXTRA_ALLOW_IPV6, payload.allowIpv6)
                putExtra(AzadiVpnService.EXTRA_CONNECT_TIMEOUT_MS, payload.connectTimeoutMs)
                putExtra(AzadiVpnService.EXTRA_PROBE_TIMEOUT_MS, payload.probeTimeoutMs)
                putExtra(AzadiVpnService.EXTRA_SPLIT_ENABLED, payload.splitTunnelingEnabled)
                putExtra(AzadiVpnService.EXTRA_SPLIT_MODE, payload.splitTunnelingMode)
                putStringArrayListExtra(
                    AzadiVpnService.EXTRA_SPLIT_APPS,
                    ArrayList(payload.splitTunnelingApps),
                )
            }
            ContextCompat.startForegroundService(context, intent)

            val waitMs = max(14000L, payload.connectTimeoutMs.toLong() + 5000L)
            val serviceResult = try {
                readyFuture.get(waitMs, TimeUnit.MILLISECONDS)
            } catch (_: Exception) {
                ServiceStartResult(
                    success = false,
                    diagnosticMessage = "Android VpnService handshake timed out after ${waitMs}ms",
                )
            } finally {
                if (pendingServiceStart === readyFuture) {
                    pendingServiceStart = null
                }
            }

            if (!serviceResult.success || isStale()) {
                val diag = serviceResult.diagnosticMessage ?: lastDiagnosticMessage
                if (!diag.isNullOrBlank()) {
                    lastDiagnosticMessage = diag
                    emitDiagnosticEvent(diag)
                }
                activeService?.teardownAndStop(emitIdleEvent = false)
                manager.stopActiveProcess()
                synchronized(statusLock) {
                    resetStateToIdleLocked()
                }
                notifyQuickSettingsTile(context)
                throw IllegalStateException(
                    if (isStale()) "CANCELLED"
                    else if (isDirectSingBox) "PROBE_TIMEOUT"
                    else "HANDSHAKE_FAILED",
                )
            }

            val finalLatency = upstreamLatency ?: serviceResult.latencyMs ?: 1
            lastStartPayload = payload
            persistTilePayload(context, payload)
            synchronized(statusLock) {
                currentStatus = "connected"
                lastEngineKey = payload.engineKey
                lastTransportLabel = transportDisplay
                lastLatencyMs = finalLatency
                lastErrorCode = null
                lastIsReconnecting = false
                connectedSinceEpochMs = System.currentTimeMillis()
                activeClashApiPort = serviceResult.clashApiPort
                activeLoopbackProxyPort = serviceResult.loopbackProxyPort
                totalDownloadBytes = 0L
                totalUploadBytes = 0L
            }
            notifyQuickSettingsTile(context)

            return CoreStartOutcome(
                engineKey = payload.engineKey,
                transportLabel = transportDisplay,
                latencyMs = finalLatency,
                usedHevFallback = serviceResult.usedHevFallback,
                activeVariant = activeVariant,
                clashApiPort = serviceResult.clashApiPort,
                loopbackProxyPort = serviceResult.loopbackProxyPort,
            )
        } finally {
            if (pipelineGeneration.get() == myGen) {
                pipelineStarting = false
            }
        }
    }

    fun disconnectAsync(context: Context, onComplete: (() -> Unit)? = null) {
        val appCtx = context.applicationContext
        initContext(appCtx)
        cancelled.set(true)
        pipelineGeneration.incrementAndGet()
        pipelineStarting = false
        lastStartPayload = null
        HealthProber.cancelActiveProbe()
        pendingServiceStart?.complete(ServiceStartResult(success = false))
        pendingServiceStart = null
        synchronized(statusLock) {
            resetStateToIdleLocked()
        }
        notifyQuickSettingsTile(appCtx)
        teardownExecutor.execute {
            try {
                activeService?.teardownAndStop(emitIdleEvent = false)
                    ?: ensureCoreManager(appCtx).stopActiveProcess()
            } finally {
                notifyQuickSettingsTile(appCtx)
                onComplete?.invoke()
            }
        }
    }

    fun disconnect(context: Context) {
        initContext(context)
        cancelled.set(true)
        pipelineGeneration.incrementAndGet()
        pipelineStarting = false
        lastStartPayload = null
        HealthProber.cancelActiveProbe()
        pendingServiceStart?.complete(ServiceStartResult(success = false))
        pendingServiceStart = null
        synchronized(statusLock) {
            resetStateToIdleLocked()
        }
        notifyQuickSettingsTile(context)
        activeService?.teardownAndStop(emitIdleEvent = false)
            ?: ensureCoreManager(context).stopActiveProcess()
    }

    /**
     * Single-shot native reconnect fallback used ONLY when a live network handoff
     * 204 probe fails while the Flutter UI Activity is detached (`eventSink == null`).
     * Never loops when offline.
     */
    internal fun triggerHeadlessHandoffReconnect(context: Context) {
        val appContext = context.applicationContext
        val payload = lastStartPayload ?: return
        if (pipelineStarting || cancelled.get()) return
        pipelineExecutor.execute {
            if (pipelineStarting || cancelled.get() || lastStartPayload == null) {
                return@execute
            }
            emitStatusEvent(
                status = "connecting",
                isReconnecting = true,
            )
            try {
                val outcome = startPipeline(
                    context = appContext,
                    payload = payload.copy(forceGatewayRescan = true),
                )
                emitStatusEvent(
                    status = "connected",
                    engineKey = outcome.engineKey,
                    transportLabel = outcome.transportLabel,
                    latencyMs = outcome.latencyMs,
                    isReconnecting = false,
                )
            } catch (e: Exception) {
                if (!cancelled.get()) {
                    emitStatusEvent(
                        status = "error",
                        errorCode = "NETWORK_HANDOFF_FAILED",
                        isReconnecting = false,
                        diagnosticMessage = lastDiagnosticMessage ?: e.message,
                    )
                }
            }
        }
    }

    internal fun attachService(service: AzadiVpnService) {
        activeService = service
    }

    internal fun detachService(service: AzadiVpnService) {
        if (activeService === service) {
            activeService = null
            val shouldEmitIdle = synchronized(statusLock) {
                if (!pipelineStarting &&
                    pendingServiceStart == null &&
                    (currentStatus == "connected" || currentStatus == "connecting")
                ) {
                    resetStateToIdleLocked()
                    true
                } else {
                    false
                }
            }
            if (shouldEmitIdle) {
                val payload = synchronized(statusLock) { buildStatusMapLocked() }
                mainHandler.post {
                    eventSink?.success(payload)
                }
                notifyQuickSettingsTile(service.applicationContext)
            }
        }
    }

    internal fun completeServiceStart(
        success: Boolean,
        usedHevFallback: Boolean,
        latencyMs: Int? = null,
        clashApiPort: Int = 0,
        loopbackProxyPort: Int = 0,
        diagnosticMessage: String? = null,
    ) {
        pendingServiceStart?.complete(
            ServiceStartResult(
                success = success,
                usedHevFallback = usedHevFallback,
                latencyMs = latencyMs,
                clashApiPort = clashApiPort,
                loopbackProxyPort = loopbackProxyPort,
                diagnosticMessage = diagnosticMessage,
            ),
        )
    }

    internal fun getCoreManager(context: Context): LocalCoreProcessManager =
        ensureCoreManager(context)

    internal fun emitDiagnosticEvent(message: String, level: String = "error") {
        val scrubbed = scrubDiagnosticText(message)
        if (scrubbed.isEmpty()) return
        val payload = hashMapOf<String, Any?>(
            "status" to "diagnostic",
            "diagnosticMessage" to scrubbed,
            "diagnosticLevel" to level,
        )
        mainHandler.post {
            eventSink?.success(payload)
        }
        notifyQuickSettingsTile()
    }

    internal fun emitStatusEvent(
        status: String,
        engineKey: String? = lastEngineKey,
        transportLabel: String? = lastTransportLabel,
        warpStage: String? = lastWarpStage,
        latencyMs: Int? = lastLatencyMs,
        errorCode: String? = null,
        isReconnecting: Boolean = false,
        diagnosticMessage: String? = null,
    ) {
        val payload = synchronized(statusLock) {
            currentStatus = status
            lastEngineKey = engineKey
            lastTransportLabel = transportLabel
            lastWarpStage = warpStage
            lastLatencyMs = latencyMs
            lastErrorCode = errorCode
            lastIsReconnecting = isReconnecting
            when (status) {
                "connected" -> {
                    if (connectedSinceEpochMs == null) {
                        connectedSinceEpochMs = System.currentTimeMillis()
                    }
                    lastErrorCode = null
                    if (engineKey == "aether_masque" || engineKey == "aether_wg") {
                        lastWarpStage = "connected"
                    }
                }
                "idle" -> {
                    lastWarpStage = null
                    connectedSinceEpochMs = null
                    activeClashApiPort = 0
                    activeLoopbackProxyPort = 0
                    totalDownloadBytes = 0L
                    totalUploadBytes = 0L
                }
                "error" -> {
                    if (lastWarpStage != null) {
                        lastWarpStage = "failed"
                    }
                    connectedSinceEpochMs = null
                    activeClashApiPort = 0
                    activeLoopbackProxyPort = 0
                    totalDownloadBytes = 0L
                    totalUploadBytes = 0L
                }
                "connecting" -> {
                    if (!isReconnecting) {
                        connectedSinceEpochMs = null
                        activeClashApiPort = 0
                        activeLoopbackProxyPort = 0
                        totalDownloadBytes = 0L
                        totalUploadBytes = 0L
                    }
                    lastErrorCode = null
                }
            }
            buildStatusMapLocked().apply {
                put("diagnosticMessage", diagnosticMessage?.let(::scrubDiagnosticText))
            }
        }
        mainHandler.post {
            eventSink?.success(payload)
        }
        notifyQuickSettingsTile()
    }

    private fun ensureCoreManager(context: Context): LocalCoreProcessManager {
        val existing = coreManager
        if (existing != null) return existing
        return LocalCoreProcessManager(context.applicationContext).also { coreManager = it }
    }

    private fun isVlessCdnSingBoxConfig(singboxConfigJson: String?): Boolean {
        if (singboxConfigJson.isNullOrBlank()) return false
        return try {
            val root = JSONObject(singboxConfigJson)
            val outbounds = root.optJSONArray("outbounds") ?: return false
            for (i in 0 until outbounds.length()) {
                val ob = outbounds.optJSONObject(i) ?: continue
                if (ob.optString("tag") != "proxy") continue
                if (!ob.optString("type").equals("vless", ignoreCase = true)) return false
                val tls = ob.optJSONObject("tls") ?: return false
                if (!tls.optBoolean("enabled", false)) return false
                val transport = ob.optJSONObject("transport") ?: return false
                val tType = transport.optString("type").lowercase()
                return tType == "ws" || tType == "httpupgrade"
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun transportDisplayName(
        engineKey: String,
        aetherProtocol: String,
        activeVariant: String?,
        singboxConfigJson: String? = null,
    ): String {
        if (engineKey == "global_reality") {
            return if (isVlessCdnSingBoxConfig(singboxConfigJson)) {
                "VLESS + CDN"
            } else {
                "VLESS + Reality"
            }
        }
        if (engineKey == "emergency_nodes") return "Emergency Rescue"
        if (engineKey == "aether_wg" || aetherProtocol == "wireguard") return "Aether WireGuard"
        if (activeVariant == "mim_h2") return "Aether MiM H2"
        return when (aetherProtocol) {
            "gool" -> "Aether Gool"
            "mim" -> "Aether MiM"
            "masque_h3" -> "Aether MASQUE H3"
            "masque_h2" -> "Aether MASQUE H2"
            else -> "Aether MASQUE"
        }
    }
}

/**
 * Android `VpnService` hosting `sing-box` (`libbox.aar`) with `hev-socks5-tunnel`
 * fallback, `foregroundServiceType="specialUse"`, mandatory app self-exclusion
 * (`addDisallowedApplication("me.azadivpn.app")`), per-app Split Tunneling,
 * DNS/IPv6 leak guards, and deterministic TUN cleanup on disconnect or `onRevoke()`.
 */
class AzadiVpnService : VpnService(), PlatformInterface, CommandServerHandler {
    companion object {
        const val ACTION_START = "me.azadivpn.app.action.START_VPN"
        const val ACTION_DISCONNECT = "me.azadivpn.app.action.DISCONNECT_VPN"
        const val ACTION_TILE_CONNECT = "me.azadivpn.app.action.TILE_CONNECT"

        const val EXTRA_ENGINE_KEY = "engineKey"
        const val EXTRA_TRANSPORT_LABEL = "transportLabel"
        const val EXTRA_SINGBOX_CONFIG = "singboxConfigJson"
        const val EXTRA_HEV_YAML = "hevSocks5Yaml"
        const val EXTRA_SOCKS_PORT = "socksPort"
        const val EXTRA_MTU = "mtu"
        const val EXTRA_ALLOW_IPV6 = "allowIpv6"
        const val EXTRA_CONNECT_TIMEOUT_MS = "connectTimeoutMs"
        const val EXTRA_PROBE_TIMEOUT_MS = "probeTimeoutMs"
        const val EXTRA_SPLIT_ENABLED = "splitTunnelingEnabled"
        const val EXTRA_SPLIT_MODE = "splitTunnelingMode"
        const val EXTRA_SPLIT_APPS = "splitTunnelingApps"

        private const val NOTIFICATION_CHANNEL_ID = "azadi_vpn_tunnel"
        private const val NOTIFICATION_ID = 1001
        private const val HANDOFF_DEBOUNCE_MS = 350L
        private const val HANDOFF_PROBE_TIMEOUT_MS = 5000
        private const val HANDOFF_PROBE_PER_ATTEMPT_MS = 2500

        @Volatile
        private var libboxInitialized = false
    }

    private val lifecycleLock = Any()
    private val networkLock = Any()
    private val serviceExecutor = Executors.newSingleThreadExecutor()
    private val handoffExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "azadi-vpn-handoff").apply { isDaemon = true }
    }
    private val dnsExecutor = Executors.newCachedThreadPool()

    private var commandServer: CommandServer? = null
    private var tunInterfacePfd: ParcelFileDescriptor? = null
    private var hevRunning = false
    private val isStopping = AtomicBoolean(false)
    private val tileBootstrapping = AtomicBoolean(false)
    private val tunnelEstablished = AtomicBoolean(false)
    private val handoffSeq = AtomicInteger(0)

    private var activeMtu: Int = 1280
    private var activeAllowIpv6: Boolean = false
    private var activeEngineKey: String = ""
    private var activeTransportLabel: String = "Azadi VPN"
    private var activeSplitTunnelingEnabled: Boolean = false
    private var activeSplitTunnelingMode: String = "bypass"
    private var activeSplitTunnelingApps: List<String> = emptyList()

    @Volatile
    private var activeLoopbackProxyPort: Int = 0

    private val connectivityManager: ConnectivityManager by lazy {
        getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    }

    @Volatile
    private var underlyingNetwork: Network? = null
    private var lastAppliedNetworkHandle: Long? = null
    private var lastAppliedIfaceName: String = ""
    private var lastAppliedIfaceIndex: Int = -1
    private var networkLostPendingRecovery: Boolean = false
    private var interfaceListener: InterfaceUpdateListener? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var networkMonitorThread: HandlerThread? = null
    private var networkMonitorHandler: Handler? = null
    private var pendingHandoffRunnable: Runnable? = null
    private var processWatchdogThread: Thread? = null

    override fun onCreate() {
        super.onCreate()
        VpnSessionCoordinator.initContext(applicationContext)
        VpnSessionCoordinator.attachService(this)
        ensureNotificationChannel()
    }

    internal fun isTileBootstrapping(): Boolean = tileBootstrapping.get()

    internal fun resetTunnelForBootstrap() {
        isStopping.set(false)
        tunnelEstablished.set(false)
        closeLibboxAndTun()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DISCONNECT) {
            tileBootstrapping.set(false)
            VpnSessionCoordinator.disconnectAsync(applicationContext) {
                VpnSessionCoordinator.emitStatusEvent(status = "idle")
            }
            return START_NOT_STICKY
        }

        if (intent?.action == ACTION_TILE_CONNECT) {
            val tunnelAlreadyActive = synchronized(lifecycleLock) {
                (commandServer != null || hevRunning) && !isStopping.get()
            }
            if (tunnelAlreadyActive) {
                return START_NOT_STICKY
            }
            isStopping.set(false)
            tileBootstrapping.set(true)
            val connectingLabel =
                AzadiQuickSettingsTileService.resolveNotificationConnectingLabel(applicationContext)
            promoteForegroundNotification(connectingLabel)
            VpnSessionCoordinator.emitStatusEvent(
                status = "connecting",
                transportLabel = connectingLabel,
            )
            if (VpnSessionCoordinator.hasAttachedEventSink()) {
                VpnSessionCoordinator.emitTileConnectRequest()
                Handler(Looper.getMainLooper()).postDelayed({
                    if (tileBootstrapping.get() &&
                        !isStopping.get() &&
                        !VpnSessionCoordinator.isPipelineStartingOrConnected()
                    ) {
                        if (VpnSessionCoordinator.hasPersistedTilePayload(applicationContext)) {
                            VpnSessionCoordinator.startHeadlessFromTile(applicationContext)
                        } else {
                            teardownAndStop(emitIdleEvent = true)
                        }
                    }
                }, 3000L)
            } else {
                VpnSessionCoordinator.startHeadlessFromTile(applicationContext)
            }
            return START_NOT_STICKY
        }

        val configJson = intent?.getStringExtra(EXTRA_SINGBOX_CONFIG).orEmpty()
        if (intent?.action != ACTION_START || configJson.isBlank()) {
            val tunnelAlreadyActive = synchronized(lifecycleLock) {
                (commandServer != null || hevRunning) && !isStopping.get()
            }
            if (tunnelAlreadyActive) {
                // Keep active foreground tunnel untouched if Android delivers a
                // null/non-start intent during task removal or activity relaunch.
                return START_NOT_STICKY
            }
            VpnSessionCoordinator.completeServiceStart(
                success = false,
                usedHevFallback = false,
                diagnosticMessage = "Empty sing-box config payload",
            )
            stopSelf()
            return START_NOT_STICKY
        }

        tileBootstrapping.set(false)

        activeEngineKey = intent.getStringExtra(EXTRA_ENGINE_KEY).orEmpty()
        activeTransportLabel = intent.getStringExtra(EXTRA_TRANSPORT_LABEL) ?: "Azadi VPN"
        activeMtu = intent.getIntExtra(EXTRA_MTU, 1280).coerceIn(1280, 1400)
        activeAllowIpv6 = intent.getBooleanExtra(EXTRA_ALLOW_IPV6, false)
        activeSplitTunnelingEnabled = intent.getBooleanExtra(EXTRA_SPLIT_ENABLED, false)
        activeSplitTunnelingMode =
            if (intent.getStringExtra(EXTRA_SPLIT_MODE)?.lowercase() == "only") "only" else "bypass"
        activeSplitTunnelingApps =
            intent.getStringArrayListExtra(EXTRA_SPLIT_APPS)?.toList() ?: emptyList()

        val hevYaml = intent.getStringExtra(EXTRA_HEV_YAML).orEmpty()
        val socksPort = intent.getIntExtra(EXTRA_SOCKS_PORT, 0)
        val connectTimeoutMs = intent.getIntExtra(EXTRA_CONNECT_TIMEOUT_MS, 15000)
        val probeTimeoutMs = intent.getIntExtra(EXTRA_PROBE_TIMEOUT_MS, 7000)

        isStopping.set(false)
        promoteForegroundNotification(activeTransportLabel)

        serviceExecutor.execute {
            startTunnelOnWorker(
                configJson = configJson,
                hevYaml = hevYaml,
                socksPort = socksPort,
                connectTimeoutMs = connectTimeoutMs,
                probeTimeoutMs = probeTimeoutMs,
            )
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Intentionally do nothing: keep the active foreground VPN tunnel alive
        // when the user swipes the UI activity away from Android Recents.
    }

    override fun onRevoke() {
        VpnSessionCoordinator.disconnectAsync(applicationContext) {
            VpnSessionCoordinator.emitStatusEvent(status = "idle")
        }
        super.onRevoke()
    }

    override fun onDestroy() {
        // Avoid blocking Android's Main Thread on JNI/process teardown if still active.
        val needsCleanup = !isStopping.get()
        if (needsCleanup) {
            Thread(
                { teardownInternal(emitIdleEvent = false, stopSelfAfter = false) },
                "azadi-vpn-ondestroy",
            ).apply {
                isDaemon = true
                start()
            }
        }
        VpnSessionCoordinator.detachService(this)
        serviceExecutor.shutdownNow()
        handoffExecutor.shutdownNow()
        dnsExecutor.shutdownNow()
        super.onDestroy()
    }

    fun teardownAndStop(emitIdleEvent: Boolean) {
        teardownInternal(emitIdleEvent = emitIdleEvent, stopSelfAfter = true)
    }

    private fun teardownInternal(emitIdleEvent: Boolean, stopSelfAfter: Boolean) {
        tileBootstrapping.set(false)
        if (!isStopping.compareAndSet(false, true)) {
            if (stopSelfAfter) stopSelf()
            return
        }

        tunnelEstablished.set(false)
        activeLoopbackProxyPort = 0
        handoffSeq.incrementAndGet()
        HealthProber.cancelActiveProbe()

        processWatchdogThread?.interrupt()
        processWatchdogThread = null

        unregisterNetworkCallback()

        closeLibboxAndTun()

        VpnSessionCoordinator.getCoreManager(this).stopActiveProcess()

        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
        }

        if (emitIdleEvent) {
            VpnSessionCoordinator.emitStatusEvent(status = "idle")
        }

        if (stopSelfAfter) {
            stopSelf()
        }
    }

    private fun closeLibboxAndTun() {
        val wasHev: Boolean
        val server: CommandServer?
        val pfd: ParcelFileDescriptor?
        synchronized(lifecycleLock) {
            wasHev = hevRunning
            hevRunning = false
            server = commandServer
            commandServer = null
            pfd = tunInterfacePfd
            tunInterfacePfd = null
        }

        if (wasHev) {
            try {
                TProxyService.TProxyStopService()
            } catch (_: Exception) {
            }
        }

        try {
            server?.closeService()
        } catch (_: Exception) {
        }
        try {
            server?.close()
        } catch (_: Exception) {
        }

        try {
            pfd?.close()
        } catch (_: Exception) {
        }
    }

    private fun startTunnelOnWorker(
        configJson: String,
        hevYaml: String,
        socksPort: Int,
        connectTimeoutMs: Int,
        probeTimeoutMs: Int,
    ) {
        tunnelEstablished.set(false)
        if (isStopping.get() || VpnSessionCoordinator.isCancelled()) {
            VpnSessionCoordinator.completeServiceStart(
                success = false,
                usedHevFallback = false,
            )
            return
        }
        val isDirectSingBox = activeEngineKey == "emergency_nodes" ||
            activeEngineKey == "global_reality"

        val excludePorts = if (socksPort > 0) setOf(socksPort) else emptySet()
        val clashApiPort = findAvailableLoopbackPort(18290, exclude = excludePorts)
        val loopbackProxyPort = findAvailableLoopbackPort(
            18192,
            exclude = excludePorts + clashApiPort,
        )
        activeLoopbackProxyPort = loopbackProxyPort

        val patchedConfig = patchSingBoxConfig(
            rawJson = configJson,
            socksPort = if (isDirectSingBox) null else socksPort,
            clashApiPort = clashApiPort,
            loopbackProxyPort = loopbackProxyPort,
        )

        var libboxStarted = false
        try {
            ensureLibboxSetup()
            if (isStopping.get() || VpnSessionCoordinator.isCancelled()) {
                VpnSessionCoordinator.completeServiceStart(
                    success = false,
                    usedHevFallback = false,
                )
                return
            }
            val server = Libbox.newCommandServer(this, this)
            server.start()
            synchronized(lifecycleLock) {
                commandServer = server
            }
            if (isStopping.get() || VpnSessionCoordinator.isCancelled()) {
                closeLibboxAndTun()
                VpnSessionCoordinator.completeServiceStart(
                    success = false,
                    usedHevFallback = false,
                )
                return
            }
            try {
                server.startOrReloadService(patchedConfig, OverrideOptions())
            } catch (t: Throwable) {
                val parseMsg = try {
                    Libbox.parseConfig(patchedConfig)
                    t.message ?: t.javaClass.simpleName
                } catch (pe: Throwable) {
                    "parseConfig: ${pe.message ?: pe.javaClass.simpleName}"
                }
                throw IllegalStateException(parseMsg, t)
            }
            libboxStarted = true
            VpnSessionCoordinator.emitDiagnosticEvent(
                "libbox TUN started (clash=$clashApiPort, loopback=$loopbackProxyPort)",
                level = "info",
            )

            // End-to-end Tunnel-Ready Gate via sing-box's localhost-only mixed inbound.
            val gateTimeoutMs = if (isDirectSingBox) {
                connectTimeoutMs.coerceIn(6000, 20000)
            } else {
                12000
            }
            val verifiedLatency = HealthProber.waitForSocks5Ready(
                host = "127.0.0.1",
                port = loopbackProxyPort,
                timeoutMs = gateTimeoutMs,
                perAttemptTimeoutMs = probeTimeoutMs.coerceIn(6000, 9000),
                isProcessAlive = {
                    !isStopping.get() &&
                        !VpnSessionCoordinator.isCancelled() &&
                        commandServer != null &&
                        (isDirectSingBox || VpnSessionCoordinator.getCoreManager(this).isActiveProcessAlive())
                },
                isCancelled = { VpnSessionCoordinator.isCancelled() || isStopping.get() },
            )

            if (verifiedLatency == null || VpnSessionCoordinator.isCancelled() || isStopping.get()) {
                val diag = if (VpnSessionCoordinator.isCancelled()) {
                    null
                } else {
                    "$activeTransportLabel sing-box end-to-end 204 health gate failed on loopback=$loopbackProxyPort after ${gateTimeoutMs}ms"
                }
                closeLibboxAndTun()
                VpnSessionCoordinator.completeServiceStart(
                    success = false,
                    usedHevFallback = false,
                    diagnosticMessage = diag,
                )
                teardownAndStop(emitIdleEvent = false)
                return
            }

            tunnelEstablished.set(true)
            startCoreWatchdogIfNeeded()
            VpnSessionCoordinator.completeServiceStart(
                success = true,
                usedHevFallback = false,
                latencyMs = verifiedLatency,
                clashApiPort = clashApiPort,
                loopbackProxyPort = loopbackProxyPort,
            )
        } catch (e: Throwable) {
            val diag = scrubDiagnosticText(
                "libbox start failed (${e.javaClass.simpleName}): ${e.message ?: "unknown"}",
            )
            android.util.Log.w("AzadiVpnService", diag)
            closeLibboxAndTun()

            if (!libboxStarted &&
                !isDirectSingBox &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                socksPort > 0 &&
                hevYaml.isNotBlank() &&
                tryStartHevFallback(hevYaml)
            ) {
                activeLoopbackProxyPort = socksPort
                tunnelEstablished.set(true)
                startCoreWatchdogIfNeeded()
                VpnSessionCoordinator.completeServiceStart(
                    success = true,
                    usedHevFallback = true,
                    clashApiPort = 0,
                    loopbackProxyPort = socksPort,
                )
            } else {
                VpnSessionCoordinator.completeServiceStart(
                    success = false,
                    usedHevFallback = false,
                    diagnosticMessage = diag,
                )
                teardownAndStop(emitIdleEvent = false)
            }
        }
    }

    private fun patchSingBoxConfig(
        rawJson: String,
        socksPort: Int?,
        clashApiPort: Int,
        loopbackProxyPort: Int,
    ): String {
        return try {
            val root = JSONObject(rawJson)

            val inbounds = root.optJSONArray("inbounds")
            if (inbounds != null) {
                for (i in 0 until inbounds.length()) {
                    val item = inbounds.optJSONObject(i) ?: continue
                    if (item.optString("tag") == "loopback-in") {
                        item.put("listen_port", loopbackProxyPort)
                    }
                }
            }

            if (socksPort != null && socksPort > 0) {
                val outbounds = root.optJSONArray("outbounds")
                if (outbounds != null) {
                    for (i in 0 until outbounds.length()) {
                        val ob = outbounds.optJSONObject(i) ?: continue
                        if (ob.optString("tag") == "proxy" && ob.optString("type") == "socks") {
                            ob.put("server_port", socksPort)
                        }
                    }
                }
            }

            val experimental = root.optJSONObject("experimental")
            val clashApi = experimental?.optJSONObject("clash_api")
            clashApi?.put("external_controller", "127.0.0.1:$clashApiPort")

            root.toString()
        } catch (_: Exception) {
            rawJson
        }
    }

    private fun tryStartHevFallback(hevYaml: String): Boolean {
        return try {
            val builder = Builder().apply {
                setSession("Azadi VPN")
                setMtu(activeMtu)
                applyPerAppSplitTunneling(this)
                addAddress("172.19.0.1", 30)
                addRoute("0.0.0.0", 0)
                if (activeAllowIpv6) {
                    addAddress("fdfe:dcba:9876::1", 126)
                    addRoute("::", 0)
                }
                addDnsServer("1.1.1.1")
            }
            val pfd = builder.establish() ?: return false
            val yamlFile = File(filesDir, "hev-socks5.yml")
            yamlFile.writeText(hevYaml, StandardCharsets.UTF_8)
            val started = TProxyService.TProxyStartService(yamlFile.absolutePath, pfd.fd)
            if (!started) {
                pfd.close()
                return false
            }
            synchronized(lifecycleLock) {
                tunInterfacePfd = pfd
                hevRunning = true
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun applyPerAppSplitTunneling(builder: Builder) {
        val isOnlyMode = activeSplitTunnelingEnabled &&
            activeSplitTunnelingMode == "only" &&
            activeSplitTunnelingApps.isNotEmpty()

        if (isOnlyMode) {
            var addedAny = false
            for (pkg in activeSplitTunnelingApps) {
                if (pkg.isBlank() || pkg == packageName) continue
                try {
                    builder.addAllowedApplication(pkg)
                    addedAny = true
                } catch (_: PackageManager.NameNotFoundException) {
                }
            }
            if (addedAny) {
                return
            }
        }

        // Mandatory self-exclusion so core upstream sockets never loop into TUN.
        try {
            builder.addDisallowedApplication(packageName)
        } catch (_: PackageManager.NameNotFoundException) {
        }

        if (activeSplitTunnelingEnabled && activeSplitTunnelingMode == "bypass") {
            for (pkg in activeSplitTunnelingApps) {
                if (pkg.isBlank() || pkg == packageName) continue
                try {
                    builder.addDisallowedApplication(pkg)
                } catch (_: PackageManager.NameNotFoundException) {
                }
            }
        }
    }

    private fun startCoreWatchdogIfNeeded() {
        if (activeEngineKey == "emergency_nodes" || activeEngineKey == "global_reality") return
        val coreManager = VpnSessionCoordinator.getCoreManager(this)
        processWatchdogThread = Thread {
            try {
                // Event-driven waitpid via Process.waitFor() (0 wakeups/sec while core stays alive).
                coreManager.waitForActiveProcessExit()
                if (!isStopping.get() && !Thread.currentThread().isInterrupted) {
                    VpnSessionCoordinator.emitStatusEvent(
                        status = "error",
                        errorCode = "CORE_UNAVAILABLE",
                        diagnosticMessage = coreManager.lastDiagnostic
                            ?: "$activeTransportLabel core process exited unexpectedly",
                    )
                    teardownAndStop(emitIdleEvent = false)
                }
            } catch (_: InterruptedException) {
            }
        }.apply {
            name = "azadi-core-watchdog"
            isDaemon = true
            start()
        }
    }

    private fun ensureLibboxSetup() {
        if (libboxInitialized) return
        synchronized(AzadiVpnService::class.java) {
            if (libboxInitialized) return
            val workDir = File(filesDir, "singbox").apply { mkdirs() }
            val tempDir = File(cacheDir, "singbox").apply { mkdirs() }
            val options = SetupOptions().apply {
                basePath = filesDir.absolutePath
                workingPath = workDir.absolutePath
                tempPath = tempDir.absolutePath
                fixAndroidStack = Build.VERSION.SDK_INT <= Build.VERSION_CODES.N_MR1
                logMaxLines = 300L
                debug = BuildConfig.DEBUG
                crashReportSource = "android"
                oomKillerEnabled = true
            }
            Libbox.setup(options)
            libboxInitialized = true
        }
    }

    private fun promoteForegroundNotification(transportLabel: String) {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val disconnectIntent = Intent(this, AzadiVpnService::class.java).apply {
            action = ACTION_DISCONNECT
        }
        val disconnectPending = PendingIntent.getService(
            this,
            1,
            disconnectIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val notification = NotificationCompat.Builder(this, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_azadi_vpn)
            .setColor(0xFF00C2A8.toInt())
            .setContentTitle("Azadi VPN")
            .setContentText("Connected • $transportLabel")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(contentPending)
            .addAction(0, "Disconnect", disconnectPending)
            .build()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                ServiceCompat.startForeground(
                    this,
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Throwable) {
            VpnSessionCoordinator.emitDiagnosticEvent(
                "startForeground failed (${e.javaClass.simpleName}): ${e.message ?: "unknown"}",
            )
            throw e
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(NOTIFICATION_CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            "Azadi VPN Connection",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Displays active encrypted VPN connection status"
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
        }
        manager.createNotificationChannel(channel)
    }

    // ---- CommandServerHandler ----

    override fun connectSSHAgent(): Int = 0

    override fun getSystemProxyStatus(): SystemProxyStatus =
        SystemProxyStatus().apply {
            available = false
            enabled = false
        }

    override fun serviceReload() {}

    override fun serviceStop() {
        teardownAndStop(emitIdleEvent = true)
    }

    override fun setSystemProxyEnabled(enabled: Boolean) {}

    override fun triggerNativeCrash() {}

    override fun writeDebugMessage(message: String?) {
        val text = message?.trim().orEmpty()
        if (text.isNotEmpty()) {
            VpnSessionCoordinator.emitDiagnosticEvent("libbox: $text", level = "debug")
        }
    }

    // ---- PlatformInterface ----

    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true

    override fun autoDetectInterfaceControl(fd: Int) {
        if (!protect(fd)) {
            VpnSessionCoordinator.emitDiagnosticEvent("VpnService.protect failed for fd=$fd")
            throw IllegalStateException("VpnService.protect failed for fd=$fd")
        }
    }

    override fun openTun(options: TunOptions): Int {
        var diagHasIpv4 = false
        var diagHasIpv6 = false
        val diagMtu = options.mtu.takeIf { it > 0 } ?: activeMtu
        val builder = Builder().apply {
            setSession("Azadi VPN")
            setMtu(diagMtu)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                setMetered(false)
            }
            applyPerAppSplitTunneling(this)

            var hasIpv4 = false
            val v4Addrs = options.inet4Address
            while (v4Addrs.hasNext()) {
                val p = v4Addrs.next()
                addAddress(p.address(), p.prefix())
                hasIpv4 = true
            }
            if (hasIpv4) {
                allowFamily(OsConstants.AF_INET)
            }
            diagHasIpv4 = hasIpv4

            var hasIpv6 = false
            try {
                val v6Addrs = options.inet6Address
                while (v6Addrs.hasNext()) {
                    val p = v6Addrs.next()
                    addAddress(p.address(), p.prefix())
                    hasIpv6 = true
                }
                if (hasIpv6) {
                    allowFamily(OsConstants.AF_INET6)
                }
            } catch (e: Exception) {
                hasIpv6 = false
                VpnSessionCoordinator.emitDiagnosticEvent(
                    "openTun IPv6 setup skipped: ${e.message ?: e.javaClass.simpleName}",
                    level = "warn",
                )
            }
            diagHasIpv6 = hasIpv6

            if (options.autoRoute) {
                var addedV4Route = false
                val v4Ranges = options.inet4RouteRange
                while (v4Ranges.hasNext()) {
                    val p = v4Ranges.next()
                    addRoute(p.address(), p.prefix())
                    addedV4Route = true
                }
                if (!addedV4Route && hasIpv4) {
                    addRoute("0.0.0.0", 0)
                }

                if (hasIpv6) {
                    try {
                        var addedV6Route = false
                        val v6Ranges = options.inet6RouteRange
                        while (v6Ranges.hasNext()) {
                            val p = v6Ranges.next()
                            addRoute(p.address(), p.prefix())
                            addedV6Route = true
                        }
                        if (!addedV6Route) {
                            addRoute("::", 0)
                        }
                    } catch (_: Exception) {
                    }
                }
            } else {
                addRoutePrefixIterator(options.inet4RouteAddress) { addr, prefix ->
                    addRoute(addr, prefix)
                }
                if (hasIpv6) {
                    try {
                        addRoutePrefixIterator(options.inet6RouteAddress) { addr, prefix ->
                            addRoute(addr, prefix)
                        }
                    } catch (_: Exception) {
                    }
                }
            }

            val dnsServers = options.dnsServerAddress
            var addedDns = false
            while (dnsServers.hasNext()) {
                val dns = dnsServers.next()
                if (dns.isNotBlank()) {
                    addDnsServer(dns)
                    addedDns = true
                }
            }
            if (!addedDns) {
                addDnsServer("172.19.0.2")
            }
        }

        val pfd = builder.establish()
            ?: throw IllegalStateException("Android VpnService.Builder.establish() returned null")
        VpnSessionCoordinator.emitDiagnosticEvent(
            "openTun established (mtu=$diagMtu, ipv4=$diagHasIpv4, ipv6=$diagHasIpv6, split=$activeSplitTunnelingEnabled:$activeSplitTunnelingMode)",
            level = "info",
        )
        synchronized(lifecycleLock) {
            tunInterfacePfd?.close()
            tunInterfacePfd = pfd
        }
        return pfd.fd
    }

    private inline fun addRoutePrefixIterator(
        iterator: io.nekohasekai.libbox.RoutePrefixIterator,
        add: (String, Int) -> Unit,
    ) {
        while (iterator.hasNext()) {
            val prefix: RoutePrefix = iterator.next()
            add(prefix.address(), prefix.prefix())
        }
    }

    override fun localDNSTransport(): LocalDNSTransport {
        return object : LocalDNSTransport {
            override fun raw(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

            override fun lookup(ctx: ExchangeContext, network: String, domain: String) {
                val targetNet = underlyingNetwork
                if (targetNet == null) {
                    ctx.errnoCode(OsConstants.ENETUNREACH)
                    return
                }
                dnsExecutor.execute {
                    try {
                        val all = targetNet.getAllByName(domain)
                        val filtered = all.mapNotNull { addr ->
                            when (network) {
                                "ip4" -> if (addr is Inet4Address) addr.hostAddress else null
                                "ip6" -> if (addr is Inet6Address) addr.hostAddress else null
                                else -> addr.hostAddress
                            }
                        }
                        if (filtered.isEmpty()) {
                            ctx.errorCode(3) // NXDOMAIN
                        } else {
                            ctx.success(filtered.joinToString("\n"))
                        }
                    } catch (_: Exception) {
                        ctx.errorCode(2) // SERVFAIL
                    }
                }
            }

            override fun exchange(ctx: ExchangeContext, message: ByteArray) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    ctx.errnoCode(OsConstants.EOPNOTSUPP)
                    return
                }
                val targetNet = underlyingNetwork
                if (targetNet == null) {
                    ctx.errnoCode(OsConstants.ENETUNREACH)
                    return
                }
                val cancelSignal = CancellationSignal()
                ctx.onCancel {
                    cancelSignal.cancel()
                }
                DnsResolver.getInstance().rawQuery(
                    targetNet,
                    message,
                    DnsResolver.FLAG_EMPTY,
                    dnsExecutor,
                    cancelSignal,
                    object : DnsResolver.Callback<ByteArray> {
                        override fun onAnswer(answer: ByteArray, rcode: Int) {
                            ctx.rawSuccess(answer)
                        }

                        override fun onError(error: DnsResolver.DnsException) {
                            ctx.errorCode(2)
                        }
                    },
                )
            }
        }
    }

    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        unregisterNetworkCallback()

        val monitorThread = HandlerThread("azadi-net-monitor").apply {
            isDaemon = true
            start()
        }
        val monitorHandler = Handler(monitorThread.looper)

        synchronized(networkLock) {
            interfaceListener = listener
            networkMonitorThread = monitorThread
            networkMonitorHandler = monitorHandler
            lastAppliedNetworkHandle = null
            lastAppliedIfaceName = ""
            lastAppliedIfaceIndex = -1
            networkLostPendingRecovery = false
            pendingHandoffRunnable = null
        }

        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()

        val initialNet = connectivityManager.activeNetwork
        if (initialNet != null) {
            handleNonVpnNetworkUpdate(
                network = initialNet,
                overrideCaps = null,
                overrideLinkProps = null,
            )
        }

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                handleNonVpnNetworkUpdate(
                    network = network,
                    overrideCaps = null,
                    overrideLinkProps = null,
                )
            }

            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities,
            ) {
                handleNonVpnNetworkUpdate(
                    network = network,
                    overrideCaps = networkCapabilities,
                    overrideLinkProps = null,
                )
            }

            override fun onLinkPropertiesChanged(
                network: Network,
                linkProperties: LinkProperties,
            ) {
                handleNonVpnNetworkUpdate(
                    network = network,
                    overrideCaps = null,
                    overrideLinkProps = linkProperties,
                )
            }

            override fun onLost(network: Network) {
                handleNetworkLost(network)
            }
        }

        synchronized(networkLock) {
            networkCallback = callback
        }

        registerBestUnderlyingNetworkCallback(request, callback, monitorHandler)
    }

    private fun registerBestUnderlyingNetworkCallback(
        request: NetworkRequest,
        callback: ConnectivityManager.NetworkCallback,
        handler: Handler,
    ) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                connectivityManager.registerBestMatchingNetworkCallback(request, callback, handler)
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                connectivityManager.registerDefaultNetworkCallback(callback, handler)
                return
            }
        } catch (_: Exception) {
            // Fall back to capability-filtered NetworkCallback on restricted OEM ROMs.
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            connectivityManager.registerNetworkCallback(request, callback, handler)
        } else {
            connectivityManager.registerNetworkCallback(request, callback)
        }
    }

    private fun handleNetworkLost(network: Network) {
        val listenerToNotify: InterfaceUpdateListener?
        val shouldEmitReconnecting: Boolean
        synchronized(networkLock) {
            if (underlyingNetwork?.networkHandle != network.networkHandle) {
                return
            }
            pendingHandoffRunnable?.let { networkMonitorHandler?.removeCallbacks(it) }
            pendingHandoffRunnable = null
            handoffSeq.incrementAndGet()
            underlyingNetwork = null
            lastAppliedIfaceName = ""
            lastAppliedIfaceIndex = -1
            networkLostPendingRecovery = true
            listenerToNotify = interfaceListener
            shouldEmitReconnecting = tunnelEstablished.get() && !isStopping.get()
        }

        HealthProber.cancelActiveProbe()
        // Keep TUN active (zero IP leak) while informing Android no underlying network exists.
        safeSetUnderlyingNetworks(emptyArray())
        listenerToNotify?.updateDefaultInterface("", -1, false, false)

        // Stay cleanly idle/waiting in `connecting` while offline — ZERO polling or reconnect loops.
        if (shouldEmitReconnecting) {
            VpnSessionCoordinator.emitStatusEvent(
                status = "connecting",
                isReconnecting = true,
            )
        }
    }

    private fun handleNonVpnNetworkUpdate(
        network: Network,
        overrideCaps: NetworkCapabilities?,
        overrideLinkProps: LinkProperties?,
    ) {
        if (isStopping.get()) return
        val caps = overrideCaps ?: connectivityManager.getNetworkCapabilities(network) ?: return
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
        ) {
            return
        }

        val linkProps = overrideLinkProps ?: connectivityManager.getLinkProperties(network)
        val ifaceName = linkProps?.interfaceName?.trim().orEmpty()
        val ifaceIndex = resolveInterfaceIndex(ifaceName)
        val isExpensive = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        val isConstrained = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED)
        } else {
            false
        }
        val handle = network.networkHandle

        val shouldTriggerHandoff: Boolean
        val shouldUpdateInterfaceNow: Boolean
        val listenerToNotify: InterfaceUpdateListener?

        synchronized(networkLock) {
            // Remember the candidate network even if LinkProperties/interfaceIndex are not
            // populated yet so subsequent onLinkPropertiesChanged / onCapabilitiesChanged match.
            underlyingNetwork = network

            if (ifaceIndex <= 0) {
                return
            }

            val established = tunnelEstablished.get()
            val networkChanged = lastAppliedNetworkHandle != null && lastAppliedNetworkHandle != handle
            val ifaceChanged = lastAppliedIfaceIndex > 0 && lastAppliedIfaceIndex != ifaceIndex

            shouldTriggerHandoff = established && (
                networkLostPendingRecovery || networkChanged || ifaceChanged
            )
            shouldUpdateInterfaceNow = !shouldTriggerHandoff && (
                lastAppliedNetworkHandle != handle ||
                    lastAppliedIfaceIndex != ifaceIndex ||
                    lastAppliedIfaceName != ifaceName
            )

            lastAppliedNetworkHandle = handle
            lastAppliedIfaceName = ifaceName
            lastAppliedIfaceIndex = ifaceIndex
            if (shouldTriggerHandoff || !established) {
                networkLostPendingRecovery = false
            }
            listenerToNotify = interfaceListener
        }

        safeSetUnderlyingNetworks(arrayOf(network))

        if (shouldTriggerHandoff) {
            scheduleHandoffRecovery(
                network = network,
                ifaceName = ifaceName,
                ifaceIndex = ifaceIndex,
                isExpensive = isExpensive,
                isConstrained = isConstrained,
            )
        } else if (shouldUpdateInterfaceNow) {
            listenerToNotify?.updateDefaultInterface(
                ifaceName,
                ifaceIndex,
                isExpensive,
                isConstrained,
            )
        }
    }

    private fun scheduleHandoffRecovery(
        network: Network,
        ifaceName: String,
        ifaceIndex: Int,
        isExpensive: Boolean,
        isConstrained: Boolean,
    ) {
        if (isStopping.get() || !tunnelEstablished.get()) return
        val seq = handoffSeq.incrementAndGet()
        HealthProber.cancelActiveProbe()

        VpnSessionCoordinator.emitStatusEvent(
            status = "connecting",
            isReconnecting = true,
        )

        val runnable = Runnable {
            if (isStopping.get() || !tunnelEstablished.get() || handoffSeq.get() != seq) {
                return@Runnable
            }
            handoffExecutor.execute {
                executeHandoffRecovery(
                    seq = seq,
                    network = network,
                    ifaceName = ifaceName,
                    ifaceIndex = ifaceIndex,
                    isExpensive = isExpensive,
                    isConstrained = isConstrained,
                )
            }
        }

        val handler: Handler?
        synchronized(networkLock) {
            pendingHandoffRunnable?.let { networkMonitorHandler?.removeCallbacks(it) }
            pendingHandoffRunnable = runnable
            handler = networkMonitorHandler
        }

        if (handler != null) {
            handler.postDelayed(runnable, HANDOFF_DEBOUNCE_MS)
        } else {
            runnable.run()
        }
    }

    private fun executeHandoffRecovery(
        seq: Int,
        network: Network,
        ifaceName: String,
        ifaceIndex: Int,
        isExpensive: Boolean,
        isConstrained: Boolean,
    ) {
        if (isStopping.get() || !tunnelEstablished.get() || handoffSeq.get() != seq) {
            return
        }
        val listener = synchronized(networkLock) {
            if (underlyingNetwork?.networkHandle != network.networkHandle) {
                return
            }
            interfaceListener
        }

        safeSetUnderlyingNetworks(arrayOf(network))
        listener?.updateDefaultInterface(
            ifaceName,
            ifaceIndex,
            isExpensive,
            isConstrained,
        )

        // Invalidate cached WARP gateway on OS network/carrier transition (`docs/08` §3).
        VpnSessionCoordinator.invalidateAetherCache(this)
        try {
            commandServer?.resetNetwork()
        } catch (_: Exception) {
        }

        if (isStopping.get() || !tunnelEstablished.get() || handoffSeq.get() != seq) {
            return
        }

        VpnSessionCoordinator.emitDiagnosticEvent(
            "Network handoff detected (iface=$ifaceName); verifying tunnel...",
            level = "info",
        )

        val probePort = activeLoopbackProxyPort
        val isDirectSingBox = activeEngineKey == "emergency_nodes" ||
            activeEngineKey == "global_reality"

        val probeLatency = if (probePort in 1024..65535) {
            HealthProber.waitForSocks5Ready(
                host = "127.0.0.1",
                port = probePort,
                timeoutMs = HANDOFF_PROBE_TIMEOUT_MS,
                perAttemptTimeoutMs = HANDOFF_PROBE_PER_ATTEMPT_MS,
                tcpGraceExtensionMs = 0,
                isProcessAlive = {
                    !isStopping.get() &&
                        tunnelEstablished.get() &&
                        handoffSeq.get() == seq &&
                        (commandServer != null || hevRunning) &&
                        (isDirectSingBox || VpnSessionCoordinator.getCoreManager(this).isActiveProcessAlive())
                },
                isCancelled = {
                    isStopping.get() ||
                        !tunnelEstablished.get() ||
                        handoffSeq.get() != seq
                },
            )
        } else {
            null
        }

        if (isStopping.get() || !tunnelEstablished.get() || handoffSeq.get() != seq) {
            return
        }

        if (probeLatency != null) {
            VpnSessionCoordinator.emitDiagnosticEvent(
                "Network handoff verified on $ifaceName (${probeLatency}ms)",
                level = "info",
            )
            VpnSessionCoordinator.emitStatusEvent(
                status = "connected",
                latencyMs = probeLatency,
                isReconnecting = false,
            )
            return
        }

        // Only trigger clean reconnect if the new underlying network is still active
        // (never loop when device went offline / Airplane Mode during the probe).
        val stillHasActiveUnderlyingNetwork = synchronized(networkLock) {
            underlyingNetwork?.networkHandle == network.networkHandle &&
                !networkLostPendingRecovery
        }
        if (!stillHasActiveUnderlyingNetwork || isStopping.get() || handoffSeq.get() != seq) {
            return
        }

        VpnSessionCoordinator.emitDiagnosticEvent(
            "Tunnel 204 probe failed after network handoff ($ifaceName); triggering clean reconnect",
            level = "warn",
        )

        if (VpnSessionCoordinator.hasAttachedEventSink()) {
            // Keep TUN intact until Flutter's VpnController executes atomic disconnect + reconnect.
            VpnSessionCoordinator.emitStatusEvent(
                status = "error",
                errorCode = "NETWORK_HANDOFF_FAILED",
                isReconnecting = true,
                diagnosticMessage = "Network handoff probe failed; triggering clean reconnect",
            )
        } else {
            // Headless fallback when Activity was swiped from Recents: single clean restart.
            VpnSessionCoordinator.triggerHeadlessHandoffReconnect(applicationContext)
        }
    }

    private fun resolveInterfaceIndex(ifaceName: String): Int {
        if (ifaceName.isBlank()) return -1
        return try {
            java.net.NetworkInterface.getByName(ifaceName)?.index ?: -1
        } catch (_: Exception) {
            -1
        }
    }

    private fun safeSetUnderlyingNetworks(networks: Array<Network>?) {
        try {
            setUnderlyingNetworks(networks)
        } catch (_: Exception) {
        }
    }

    private fun unregisterNetworkCallback() {
        val cb: ConnectivityManager.NetworkCallback?
        val thread: HandlerThread?
        synchronized(networkLock) {
            handoffSeq.incrementAndGet()
            pendingHandoffRunnable?.let { networkMonitorHandler?.removeCallbacks(it) }
            pendingHandoffRunnable = null
            cb = networkCallback
            networkCallback = null
            interfaceListener = null
            underlyingNetwork = null
            lastAppliedNetworkHandle = null
            lastAppliedIfaceName = ""
            lastAppliedIfaceIndex = -1
            networkLostPendingRecovery = false
            thread = networkMonitorThread
            networkMonitorThread = null
            networkMonitorHandler = null
        }
        if (cb != null) {
            try {
                connectivityManager.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
            }
        }
        try {
            thread?.quitSafely()
        } catch (_: Exception) {
        }
    }

    override fun getInterfaces(): NetworkInterfaceIterator {
        val list = mutableListOf<NetworkInterface>()
        val activeNet = underlyingNetwork ?: connectivityManager.activeNetwork
        val activeLinkProps = activeNet?.let { connectivityManager.getLinkProperties(it) }
        val activeCaps = activeNet?.let { connectivityManager.getNetworkCapabilities(it) }

        val enumeration = java.net.NetworkInterface.getNetworkInterfaces()
        if (enumeration != null) {
            for (sysIf in Collections.list(enumeration)) {
                val addresses = mutableListOf<String>()
                for (ifAddr in sysIf.interfaceAddresses) {
                    val hostAddr = ifAddr.address?.hostAddress?.substringBefore('%') ?: continue
                    addresses.add("$hostAddr/${ifAddr.networkPrefixLength}")
                }
                val isPrimary = activeLinkProps?.interfaceName == sysIf.name
                val netType = if (isPrimary && activeCaps != null) {
                    when {
                        activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ->
                            Libbox.InterfaceTypeWIFI
                        activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ->
                            Libbox.InterfaceTypeCellular
                        activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ->
                            Libbox.InterfaceTypeEthernet
                        else -> Libbox.InterfaceTypeOther
                    }
                } else {
                    Libbox.InterfaceTypeOther
                }
                val dnsList = if (isPrimary && activeLinkProps != null) {
                    activeLinkProps.dnsServers.mapNotNull { it.hostAddress }
                } else {
                    emptyList()
                }
                val gwList = if (isPrimary && activeLinkProps != null) {
                    activeLinkProps.routes.mapNotNull { route ->
                        if (route.isDefaultRoute) route.gateway?.hostAddress else null
                    }
                } else {
                    emptyList()
                }
                var flags = 0
                if (sysIf.isUp) flags = flags or 1
                if (sysIf.isLoopback) flags = flags or 8
                if (sysIf.isPointToPoint) flags = flags or 16
                if (sysIf.supportsMulticast()) flags = flags or 32

                val boxIf = NetworkInterface().apply {
                    index = sysIf.index
                    mtu = sysIf.mtu
                    name = sysIf.name
                    this.addresses = KotlinStringIterator(addresses)
                    this.flags = flags
                    type = netType
                    dnsServer = KotlinStringIterator(dnsList)
                    gateway = KotlinStringIterator(gwList)
                    metered = if (isPrimary && activeCaps != null) {
                        !activeCaps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                    } else {
                        false
                    }
                }
                list.add(boxIf)
            }
        }
        return object : NetworkInterfaceIterator {
            private var cursor = 0
            override fun hasNext(): Boolean = cursor < list.size
            override fun next(): NetworkInterface = list[cursor++]
        }
    }

    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        unregisterNetworkCallback()
    }

    override fun includeAllNetworks(): Boolean = false

    override fun underNetworkExtension(): Boolean = false

    override fun underAppStore(): Boolean = BuildConfig.IS_PLAY_FLAVOR

    override fun clearDNSCache() {}

    override fun readWIFIState(): WIFIState? = null

    override fun registerMyInterface(name: String?) {}

    override fun sendNotification(notification: Notification?) {}

    override fun cancelNotification(identifier: String?, typeID: Int) {}

    override fun startNeighborMonitor(listener: NeighborUpdateListener?) {}

    override fun closeNeighborMonitor(listener: NeighborUpdateListener?) {}

    override fun findConnectionOwner(
        ipProtocol: Int,
        sourceAddress: String?,
        sourcePort: Int,
        destinationAddress: String?,
        destinationPort: Int,
    ): ConnectionOwner = ConnectionOwner()

    override fun usePlatformShell(): Boolean = false

    override fun checkPlatformShell() {
        throw UnsupportedOperationException("Platform shell is unused on Android")
    }

    override fun openShellSession(
        user: PlatformUser?,
        command: String?,
        environ: StringIterator?,
        term: String?,
        rows: Int,
        cols: Int,
    ): ShellSession {
        throw UnsupportedOperationException("Platform shell is unused on Android")
    }

    override fun lookupUser(username: String?): PlatformUser = PlatformUser()

    override fun lookupSFTPServer(): String = ""

    override fun readSystemSSHHostKey(): String = ""

    override fun tailscaleHostname(): String = ""

    override fun usePlatformBridge(): Boolean = false

    override fun createBridge(options: BridgeOptions?): BridgeSession {
        throw UnsupportedOperationException("Platform bridge is unused on Android")
    }
}

private class KotlinStringIterator(private val items: List<String>) : StringIterator {
    private var index = 0
    override fun hasNext(): Boolean = index < items.size
    override fun len(): Int = items.size
    override fun next(): String = items[index++]
}
