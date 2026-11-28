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
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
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
import java.io.File
import java.net.Inet4Address
import java.net.Inet6Address
import java.nio.charset.StandardCharsets
import java.util.Collections
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

data class CoreStartPayload(
    val engineKey: String,
    val transportLabel: String,
    val singboxConfigJson: String,
    val hevSocks5Yaml: String,
    val socksPort: Int,
    val mtu: Int,
    val torBridges: List<String>,
    val connectTimeoutMs: Int,
    val probeTimeoutMs: Int,
    val cleanWarpEndpoint: String? = null,
)

data class CoreStartOutcome(
    val engineKey: String,
    val transportLabel: String,
    val latencyMs: Int,
    val usedHevFallback: Boolean,
)

/**
 * Process-wide coordinator between Flutter's `VpnBridgeHandler` and Android's
 * foreground `AzadiVpnService`.
 */
object VpnSessionCoordinator {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val cancelled = AtomicBoolean(false)

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var activeService: AzadiVpnService? = null

    @Volatile
    private var coreManager: LocalCoreProcessManager? = null

    @Volatile
    private var pendingServiceStart: CompletableFuture<Boolean>? = null

    @Volatile
    private var lastEngineKey: String? = null

    @Volatile
    private var lastTransportLabel: String? = null

    @Volatile
    private var lastLatencyMs: Int? = null

    @Volatile
    private var lastUsedHevFallback: Boolean = false

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun isCancelled(): Boolean = cancelled.get()

    fun cancelInFlight(context: Context) {
        cancelled.set(true)
        ensureCoreManager(context).stopActiveProcess()
        pendingServiceStart?.complete(false)
        pendingServiceStart = null
        activeService?.teardownAndStop(emitIdleEvent = false)
    }

    fun hasPsiphonCredentials(context: Context): Boolean =
        ensureCoreManager(context).hasPsiphonCredentials()

    fun startPipeline(
        context: Context,
        payload: CoreStartPayload,
    ): CoreStartOutcome {
        cancelled.set(false)
        val manager = ensureCoreManager(context)

        // Ensure previous tunnel/process state is cleanly released before probing next core.
        activeService?.teardownAndStop(emitIdleEvent = false)
        manager.stopActiveProcess()

        val measuredLatency = if (payload.engineKey == "emergency_nodes") {
            1
        } else {
            manager.startCore(
                engineKey = payload.engineKey,
                socksPort = payload.socksPort,
                torBridges = payload.torBridges,
                connectTimeoutMs = payload.connectTimeoutMs,
                probeTimeoutMs = payload.probeTimeoutMs,
                cleanWarpEndpoint = payload.cleanWarpEndpoint,
                isCancelled = { cancelled.get() },
                onStageUpdate = { stageLabel ->
                    emitStatusEvent(
                        status = "connecting",
                        engineKey = payload.engineKey,
                        transportLabel = stageLabel,
                    )
                },
            ) ?: if (cancelled.get()) {
                throw IllegalStateException("CANCELLED")
            } else {
                throw IllegalStateException("PROBE_TIMEOUT")
            }
        }

        if (cancelled.get()) {
            manager.stopActiveProcess()
            throw IllegalStateException("CANCELLED")
        }

        lastEngineKey = payload.engineKey
        lastTransportLabel = transportDisplayName(payload.engineKey)
        lastLatencyMs = measuredLatency
        lastUsedHevFallback = false

        val readyFuture = CompletableFuture<Boolean>()
        pendingServiceStart = readyFuture

        val intent = Intent(context, AzadiVpnService::class.java).apply {
            action = AzadiVpnService.ACTION_START
            putExtra(AzadiVpnService.EXTRA_ENGINE_KEY, payload.engineKey)
            putExtra(AzadiVpnService.EXTRA_TRANSPORT_LABEL, lastTransportLabel)
            putExtra(AzadiVpnService.EXTRA_SINGBOX_CONFIG, payload.singboxConfigJson)
            putExtra(AzadiVpnService.EXTRA_HEV_YAML, payload.hevSocks5Yaml)
            putExtra(AzadiVpnService.EXTRA_SOCKS_PORT, payload.socksPort)
            putExtra(AzadiVpnService.EXTRA_MTU, payload.mtu)
        }
        ContextCompat.startForegroundService(context, intent)

        val ok = try {
            readyFuture.get(10, TimeUnit.SECONDS)
        } catch (_: Exception) {
            false
        } finally {
            if (pendingServiceStart === readyFuture) {
                pendingServiceStart = null
            }
        }

        if (!ok || cancelled.get()) {
            activeService?.teardownAndStop(emitIdleEvent = false)
            manager.stopActiveProcess()
            throw IllegalStateException(if (cancelled.get()) "CANCELLED" else "HANDSHAKE_FAILED")
        }

        return CoreStartOutcome(
            engineKey = payload.engineKey,
            transportLabel = lastTransportLabel ?: payload.engineKey,
            latencyMs = measuredLatency,
            usedHevFallback = lastUsedHevFallback,
        )
    }

    fun disconnect(context: Context) {
        cancelled.set(true)
        pendingServiceStart?.complete(false)
        pendingServiceStart = null
        activeService?.teardownAndStop(emitIdleEvent = false)
            ?: ensureCoreManager(context).stopActiveProcess()
    }

    internal fun attachService(service: AzadiVpnService) {
        activeService = service
    }

    internal fun detachService(service: AzadiVpnService) {
        if (activeService === service) {
            activeService = null
        }
    }

    internal fun completeServiceStart(success: Boolean, usedHevFallback: Boolean) {
        lastUsedHevFallback = usedHevFallback
        pendingServiceStart?.complete(success)
    }

    internal fun getCoreManager(context: Context): LocalCoreProcessManager =
        ensureCoreManager(context)

    internal fun emitStatusEvent(
        status: String,
        engineKey: String? = lastEngineKey,
        transportLabel: String? = lastTransportLabel,
        latencyMs: Int? = lastLatencyMs,
        errorCode: String? = null,
        isReconnecting: Boolean = false,
    ) {
        val payload = hashMapOf<String, Any?>(
            "status" to status,
            "engineKey" to engineKey,
            "transportLabel" to transportLabel,
            "latencyMs" to latencyMs,
            "errorCode" to errorCode,
            "isReconnecting" to isReconnecting,
        )
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private fun ensureCoreManager(context: Context): LocalCoreProcessManager {
        val existing = coreManager
        if (existing != null) return existing
        return LocalCoreProcessManager(context.applicationContext).also { coreManager = it }
    }

    private fun transportDisplayName(engineKey: String): String {
        return when (engineKey) {
            "aether_masque" -> "Aether MASQUE"
            "aether_wg" -> "Aether WireGuard"
            "psiphon" -> "Psiphon"
            "tor" -> "Tor (Lyrebird)"
            "emergency_nodes" -> "Emergency Rescue"
            else -> engineKey
        }
    }
}

/**
 * Android `VpnService` hosting `sing-box` (`libbox.aar`) with `hev-socks5-tunnel`
 * fallback, `foregroundServiceType="specialUse"`, mandatory app self-exclusion
 * (`addDisallowedApplication("me.azadivpn.app")`), DNS/IPv6 leak guards, and
 * deterministic TUN cleanup on disconnect or `onRevoke()`.
 */
class AzadiVpnService : VpnService(), PlatformInterface, CommandServerHandler {
    companion object {
        const val ACTION_START = "me.azadivpn.app.action.START_VPN"
        const val ACTION_DISCONNECT = "me.azadivpn.app.action.DISCONNECT_VPN"

        const val EXTRA_ENGINE_KEY = "engineKey"
        const val EXTRA_TRANSPORT_LABEL = "transportLabel"
        const val EXTRA_SINGBOX_CONFIG = "singboxConfigJson"
        const val EXTRA_HEV_YAML = "hevSocks5Yaml"
        const val EXTRA_SOCKS_PORT = "socksPort"
        const val EXTRA_MTU = "mtu"

        private const val NOTIFICATION_CHANNEL_ID = "azadi_vpn_tunnel"
        private const val NOTIFICATION_ID = 1001

        @Volatile
        private var libboxInitialized = false
    }

    private val lifecycleLock = Any()
    private val serviceExecutor = Executors.newSingleThreadExecutor()
    private val dnsExecutor = Executors.newCachedThreadPool()

    private var commandServer: CommandServer? = null
    private var tunInterfacePfd: ParcelFileDescriptor? = null
    private var hevRunning = false
    private var isStopping = AtomicBoolean(false)

    private var activeMtu: Int = 1280
    private var activeEngineKey: String = ""
    private var activeTransportLabel: String = "Azadi VPN"

    private val connectivityManager: ConnectivityManager by lazy {
        getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    }

    @Volatile
    private var underlyingNetwork: Network? = null
    private var interfaceListener: InterfaceUpdateListener? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var processWatchdogThread: Thread? = null

    override fun onCreate() {
        super.onCreate()
        VpnSessionCoordinator.attachService(this)
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DISCONNECT) {
            teardownAndStop(emitIdleEvent = true)
            return START_NOT_STICKY
        }

        val configJson = intent?.getStringExtra(EXTRA_SINGBOX_CONFIG).orEmpty()
        if (configJson.isBlank()) {
            VpnSessionCoordinator.completeServiceStart(success = false, usedHevFallback = false)
            stopSelf()
            return START_NOT_STICKY
        }

        activeEngineKey = intent?.getStringExtra(EXTRA_ENGINE_KEY).orEmpty()
        activeTransportLabel = intent?.getStringExtra(EXTRA_TRANSPORT_LABEL) ?: "Azadi VPN"
        activeMtu = (intent?.getIntExtra(EXTRA_MTU, 1280) ?: 1280).coerceIn(1200, 1500)
        val hevYaml = intent?.getStringExtra(EXTRA_HEV_YAML).orEmpty()
        val socksPort = intent?.getIntExtra(EXTRA_SOCKS_PORT, 0) ?: 0

        isStopping.set(false)
        promoteForegroundNotification(activeTransportLabel)

        serviceExecutor.execute {
            startTunnelOnWorker(
                configJson = configJson,
                hevYaml = hevYaml,
                socksPort = socksPort,
            )
        }
        return START_NOT_STICKY
    }

    override fun onRevoke() {
        teardownAndStop(emitIdleEvent = true)
        super.onRevoke()
    }

    override fun onDestroy() {
        teardownInternal(emitIdleEvent = false, stopSelfAfter = false)
        VpnSessionCoordinator.detachService(this)
        serviceExecutor.shutdownNow()
        dnsExecutor.shutdownNow()
        super.onDestroy()
    }

    fun teardownAndStop(emitIdleEvent: Boolean) {
        teardownInternal(emitIdleEvent = emitIdleEvent, stopSelfAfter = true)
    }

    private fun teardownInternal(emitIdleEvent: Boolean, stopSelfAfter: Boolean) {
        if (!isStopping.compareAndSet(false, true)) {
            if (stopSelfAfter) stopSelf()
            return
        }

        processWatchdogThread?.interrupt()
        processWatchdogThread = null

        unregisterNetworkCallback()

        synchronized(lifecycleLock) {
            if (hevRunning) {
                try {
                    TProxyService.TProxyStopService()
                } catch (_: Exception) {
                }
                hevRunning = false
            }

            try {
                commandServer?.closeService()
            } catch (_: Exception) {
            }
            try {
                commandServer?.close()
            } catch (_: Exception) {
            }
            commandServer = null

            try {
                tunInterfacePfd?.close()
            } catch (_: Exception) {
            }
            tunInterfacePfd = null
        }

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

    private fun startTunnelOnWorker(
        configJson: String,
        hevYaml: String,
        socksPort: Int,
    ) {
        try {
            ensureLibboxSetup()
            val server = synchronized(lifecycleLock) {
                Libbox.newCommandServer(this, this).also {
                    it.start()
                    commandServer = it
                }
            }
            server.startOrReloadService(configJson, OverrideOptions())
            startCoreWatchdogIfNeeded()
            VpnSessionCoordinator.completeServiceStart(success = true, usedHevFallback = false)
        } catch (e: Exception) {
            android.util.Log.w("AzadiVpnService", "libbox start failed: ${e.javaClass.simpleName}")
            // Clean up any partial libbox state before attempting hev-socks5-tunnel fallback.
            synchronized(lifecycleLock) {
                try {
                    commandServer?.closeService()
                } catch (_: Exception) {
                }
                try {
                    commandServer?.close()
                } catch (_: Exception) {
                }
                commandServer = null
                try {
                    tunInterfacePfd?.close()
                } catch (_: Exception) {
                }
                tunInterfacePfd = null
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                socksPort > 0 &&
                hevYaml.isNotBlank() &&
                tryStartHevFallback(hevYaml)
            ) {
                startCoreWatchdogIfNeeded()
                VpnSessionCoordinator.completeServiceStart(success = true, usedHevFallback = true)
            } else {
                VpnSessionCoordinator.completeServiceStart(success = false, usedHevFallback = false)
                teardownAndStop(emitIdleEvent = false)
            }
        }
    }

    private fun tryStartHevFallback(hevYaml: String): Boolean {
        return try {
            val builder = Builder().apply {
                setSession("Azadi VPN")
                setMtu(activeMtu)
                addDisallowedApplication(packageName)
                addAddress("172.19.0.1", 30)
                addRoute("0.0.0.0", 0)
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

    private fun startCoreWatchdogIfNeeded() {
        if (activeEngineKey == "emergency_nodes") return
        val coreManager = VpnSessionCoordinator.getCoreManager(this)
        processWatchdogThread = Thread {
            while (!isStopping.get() && !Thread.currentThread().isInterrupted) {
                if (!coreManager.isActiveProcessAlive()) {
                    if (!isStopping.get()) {
                        VpnSessionCoordinator.emitStatusEvent(
                            status = "error",
                            errorCode = "HANDSHAKE_TIMEOUT",
                        )
                        teardownAndStop(emitIdleEvent = false)
                    }
                    break
                }
                try {
                    Thread.sleep(1000)
                } catch (_: InterruptedException) {
                    break
                }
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
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Azadi VPN")
            .setContentText("Connected • $transportLabel")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(contentPending)
            .addAction(0, "Disconnect", disconnectPending)
            .build()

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

    override fun writeDebugMessage(message: String?) {}

    // ---- PlatformInterface ----

    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true

    override fun autoDetectInterfaceControl(fd: Int) {
        if (!protect(fd)) {
            throw IllegalStateException("VpnService.protect failed for fd=$fd")
        }
    }

    override fun openTun(options: TunOptions): Int {
        val builder = Builder().apply {
            setSession("Azadi VPN")
            val mtu = options.mtu.takeIf { it > 0 } ?: activeMtu
            setMtu(mtu)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                setMetered(false)
            }
            // Mandatory self-exclusion so core upstream sockets never loop into TUN.
            try {
                addDisallowedApplication(packageName)
            } catch (_: PackageManager.NameNotFoundException) {
            }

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

            var hasIpv6 = false
            val v6Addrs = options.inet6Address
            while (v6Addrs.hasNext()) {
                val p = v6Addrs.next()
                addAddress(p.address(), p.prefix())
                hasIpv6 = true
            }
            if (hasIpv6) {
                allowFamily(OsConstants.AF_INET6)
            }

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
                }
            } else {
                addRoutePrefixIterator(options.inet4RouteAddress) { addr, prefix ->
                    addRoute(addr, prefix)
                }
                if (hasIpv6) {
                    addRoutePrefixIterator(options.inet6RouteAddress) { addr, prefix ->
                        addRoute(addr, prefix)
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
        interfaceListener = listener
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()

        val initialNet = connectivityManager.activeNetwork
        if (initialNet != null) {
            updateUnderlyingNetwork(initialNet, notifyReconnect = false)
        }

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                val changed = underlyingNetwork != null && underlyingNetwork != network
                updateUnderlyingNetwork(network, notifyReconnect = changed)
            }

            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities,
            ) {
                if (network == underlyingNetwork) {
                    updateUnderlyingNetwork(network, notifyReconnect = false)
                }
            }

            override fun onLost(network: Network) {
                if (network == underlyingNetwork) {
                    underlyingNetwork = null
                    interfaceListener?.updateDefaultInterface("", -1, false, false)
                    if (!isStopping.get()) {
                        VpnSessionCoordinator.emitStatusEvent(
                            status = "connecting",
                            isReconnecting = true,
                        )
                    }
                }
            }
        }
        networkCallback = callback
        connectivityManager.registerNetworkCallback(request, callback)
    }

    private fun updateUnderlyingNetwork(network: Network, notifyReconnect: Boolean) {
        val caps = connectivityManager.getNetworkCapabilities(network)
        if (caps == null || !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) {
            return
        }
        underlyingNetwork = network
        val linkProps = connectivityManager.getLinkProperties(network)
        val ifaceName = linkProps?.interfaceName ?: ""
        val ifaceIndex = if (ifaceName.isNotBlank()) {
            try {
                java.net.NetworkInterface.getByName(ifaceName)?.index ?: -1
            } catch (_: Exception) {
                -1
            }
        } else {
            -1
        }
        val isExpensive = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        val isConstrained = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED)
        } else {
            false
        }

        if (notifyReconnect && !isStopping.get()) {
            VpnSessionCoordinator.emitStatusEvent(
                status = "connecting",
                isReconnecting = true,
            )
        }
        interfaceListener?.updateDefaultInterface(
            ifaceName,
            ifaceIndex,
            isExpensive,
            isConstrained,
        )
        if (notifyReconnect && !isStopping.get()) {
            try {
                commandServer?.resetNetwork()
            } catch (_: Exception) {
            }
            VpnSessionCoordinator.emitStatusEvent(
                status = "connected",
                isReconnecting = false,
            )
        }
    }

    private fun unregisterNetworkCallback() {
        val cb = networkCallback ?: return
        networkCallback = null
        interfaceListener = null
        try {
            connectivityManager.unregisterNetworkCallback(cb)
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
