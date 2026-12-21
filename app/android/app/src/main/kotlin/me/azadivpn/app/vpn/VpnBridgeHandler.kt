package me.azadivpn.app.vpn

import android.Manifest
import android.app.Activity
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Icon
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import me.azadivpn.app.R
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Handles `me.azadivpn.app/vpn` and `me.azadivpn.app/vpn_status` Flutter channels,
 * `VpnService.prepare()` consent handoff, Android 13+ notification permissions,
 * Smart Route `.srs` rule unpacking, cached `Dispatchers.IO` app/icon loading
 * for Split Tunneling, and OS VPN settings shortcuts.
 */
class VpnBridgeHandler(private val activity: Activity) {
    companion object {
        const val VPN_CHANNEL = "me.azadivpn.app/vpn"
        const val VPN_STATUS_CHANNEL = "me.azadivpn.app/vpn_status"

        private const val REQUEST_CODE_VPN_PREPARE = 4401
        private const val REQUEST_CODE_POST_NOTIFICATIONS = 4402
        private const val ICON_SIZE_PX = 48

        @Volatile
        private var cachedInstalledApps: List<Map<String, Any>>? = null

        private val iconPngCache = ConcurrentHashMap<String, ByteArray>()
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val workerExecutor = Executors.newSingleThreadExecutor()
    private val ioScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val disposed = AtomicBoolean(false)

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var attachedEventSink: EventChannel.EventSink? = null

    private var pendingVpnPermissionResult: MethodChannel.Result? = null
    private var pendingNotificationResult: MethodChannel.Result? = null

    fun attach(flutterEngine: FlutterEngine) {
        VpnSessionCoordinator.initContext(activity.applicationContext)
        val mChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VPN_CHANNEL)
        methodChannel = mChannel
        mChannel.setMethodCallHandler { call, result ->
            onMethodCall(call, result)
        }

        val eChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, VPN_STATUS_CHANNEL)
        eventChannel = eChannel
        eChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                if (disposed.get()) return
                attachedEventSink = events
                VpnSessionCoordinator.setEventSink(events)
            }

            override fun onCancel(arguments: Any?) {
                val sink = attachedEventSink
                attachedEventSink = null
                VpnSessionCoordinator.clearEventSinkIfMatching(sink)
            }
        })
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST_CODE_VPN_PREPARE) return false
        val pending = pendingVpnPermissionResult
        pendingVpnPermissionResult = null
        pending?.success(resultCode == Activity.RESULT_OK)
        return true
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_CODE_POST_NOTIFICATIONS) return false
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        val pending = pendingNotificationResult
        pendingNotificationResult = null
        pending?.success(granted)
        return true
    }

    fun dispose() {
        if (!disposed.compareAndSet(false, true)) return
        pendingVpnPermissionResult = null
        pendingNotificationResult = null
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        val sink = attachedEventSink
        attachedEventSink = null
        // Clear only this Activity's sink so overlapping Activity recreation
        // never wipes a newly attached FlutterEngine's EventSink, and NEVER
        // stop/disconnect AzadiVpnService.
        VpnSessionCoordinator.clearEventSinkIfMatching(sink)
        ioScope.cancel()
        workerExecutor.shutdownNow()
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getAndroidSdkInt" -> result.success(Build.VERSION.SDK_INT)

            "hasVpnPermission" -> {
                result.success(VpnService.prepare(activity.applicationContext) == null)
            }

            "requestVpnPermission" -> {
                val prepareIntent = VpnService.prepare(activity.applicationContext)
                if (prepareIntent == null) {
                    result.success(true)
                    return
                }
                if (pendingVpnPermissionResult != null) {
                    result.error("ALREADY_REQUESTING", "VPN permission prompt already active", null)
                    return
                }
                pendingVpnPermissionResult = result
                activity.startActivityForResult(prepareIntent, REQUEST_CODE_VPN_PREPARE)
            }

            "requestPostNotifications" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                    result.success(true)
                    return
                }
                val granted = ContextCompat.checkSelfPermission(
                    activity,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    result.success(true)
                    return
                }
                if (pendingNotificationResult != null) {
                    result.success(false)
                    return
                }
                pendingNotificationResult = result
                ActivityCompat.requestPermissions(
                    activity,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    REQUEST_CODE_POST_NOTIFICATIONS,
                )
            }

            "getBuildFlavorInfo" -> {
                result.success(
                    hashMapOf<String, Any?>(
                        "isPlayFlavor" to me.azadivpn.app.BuildConfig.IS_PLAY_FLAVOR,
                        "flavor" to me.azadivpn.app.BuildConfig.FLAVOR,
                    ),
                )
            }

            "openAndroidVpnSettings" -> {
                val settingsIntent = Intent(Settings.ACTION_VPN_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(settingsIntent)
                result.success(null)
            }

            "getQuickSettingsTileStatus" -> {
                val appCtx = activity.applicationContext
                result.success(
                    hashMapOf<String, Any?>(
                        "supported" to true,
                        "canRequestAdd" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU),
                        "isAdded" to AzadiQuickSettingsTileService.isTileAdded(appCtx),
                    ),
                )
            }

            "requestAddQuickSettingsTile" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                    result.success("manual_required")
                    return
                }
                val appCtx = activity.applicationContext
                val statusBarManager = activity.getSystemService(StatusBarManager::class.java)
                if (statusBarManager == null) {
                    result.success("manual_required")
                    return
                }
                val replied = AtomicBoolean(false)
                try {
                    statusBarManager.requestAddTileService(
                        ComponentName(appCtx, AzadiQuickSettingsTileService::class.java),
                        "Azadi VPN",
                        Icon.createWithResource(appCtx, R.drawable.ic_stat_azadi_vpn),
                        activity.mainExecutor,
                    ) { resultCode ->
                        if (!replied.compareAndSet(false, true) || disposed.get()) {
                            return@requestAddTileService
                        }
                        val status = when (resultCode) {
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED -> {
                                AzadiQuickSettingsTileService.markTileAdded(appCtx, true)
                                "added"
                            }
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED -> {
                                AzadiQuickSettingsTileService.markTileAdded(appCtx, true)
                                "already_added"
                            }
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED -> "declined"
                            else -> "error"
                        }
                        result.success(status)
                    }
                } catch (_: Exception) {
                    if (replied.compareAndSet(false, true) && !disposed.get()) {
                        result.success("error")
                    }
                }
            }

            "getInstalledApps" -> {
                val forceRefresh = call.argument<Boolean>("forceRefresh") ?: false
                if (!forceRefresh) {
                    val cached = cachedInstalledApps
                    if (cached != null) {
                        result.success(cached)
                        return
                    }
                }
                ioScope.launch {
                    try {
                        val apps = queryLaunchableApps()
                        cachedInstalledApps = apps
                        withContext(Dispatchers.Main) {
                            result.success(apps)
                        }
                    } catch (e: Exception) {
                        withContext(Dispatchers.Main) {
                            result.error("INSTALLED_APPS_FAILED", e.message ?: "Failed to query installed apps", null)
                        }
                    }
                }
            }

            "getAppIcon" -> {
                val pkg = call.argument<String>("packageName")?.trim().orEmpty()
                if (pkg.isEmpty()) {
                    result.success(null)
                    return
                }
                iconPngCache[pkg]?.let { cached ->
                    result.success(cached)
                    return
                }
                ioScope.launch {
                    val png = loadOrRenderAppIconPng(pkg)
                    withContext(Dispatchers.Main) {
                        result.success(png)
                    }
                }
            }

            "getAppIcons" -> {
                val packages = call.argument<List<String>>("packageNames") ?: emptyList()
                if (packages.isEmpty()) {
                    result.success(emptyMap<String, ByteArray>())
                    return
                }
                ioScope.launch {
                    val out = HashMap<String, ByteArray>(packages.size)
                    for (rawPkg in packages) {
                        val pkg = rawPkg.trim()
                        if (pkg.isEmpty()) continue
                        val bytes = loadOrRenderAppIconPng(pkg)
                        if (bytes != null && bytes.isNotEmpty()) {
                            out[pkg] = bytes
                        }
                    }
                    withContext(Dispatchers.Main) {
                        result.success(out)
                    }
                }
            }

            "prepareRuleSets" -> {
                workerExecutor.execute {
                    try {
                        val unpacked = unpackRuleSets()
                        mainHandler.post { result.success(unpacked) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("RULESET_PREP_FAILED", e.message ?: "Rule-set unpack error", null)
                        }
                    }
                }
            }

            "connectCore" -> {
                val engineKey = call.argument<String>("engineKey").orEmpty()
                val singboxJson = call.argument<String>("singboxConfigJson").orEmpty()
                val hevYaml = call.argument<String>("hevSocks5Yaml").orEmpty()
                val socksPort = call.argument<Int>("socksPort") ?: 0
                val mtu = call.argument<Int>("mtu") ?: 1280
                val allowIpv6 = call.argument<Boolean>("allowIpv6") ?: false
                val connectTimeoutMs = call.argument<Int>("connectTimeoutMs") ?: 15000
                val probeTimeoutMs = call.argument<Int>("probeTimeoutMs") ?: 7000
                val aetherProtocol = call.argument<String>("aetherProtocol") ?: "masque_auto"
                val exitCountryCode = call.argument<String>("exitCountryCode") ?: "auto"
                val scanMode = call.argument<String>("scanMode") ?: "turbo"
                val dpiNoise = call.argument<String>("dpiNoise") ?: "firewall"
                val tlsFragmentEnabled = call.argument<Boolean>("tlsFragmentEnabled") ?: false
                val tlsFragmentSize = call.argument<String>("tlsFragmentSize") ?: "8-16"
                val tlsFragmentDelay = call.argument<String>("tlsFragmentDelay") ?: "2-10"
                val echEnabled = call.argument<Boolean>("echEnabled") ?: false
                val ipPreference = call.argument<String>("ipPreference") ?: "v4"
                val upstreamProxyUrl = call.argument<String>("upstreamProxyUrl") ?: ""
                val preferredMasqueVariant = call.argument<String>("preferredMasqueVariant") ?: "quic"
                val forceGatewayRescan = call.argument<Boolean>("forceGatewayRescan") ?: false
                val masqueSni = call.argument<String>("masqueSni") ?: "www.cloudflare.com"
                val enableQuicV2Opener = call.argument<Boolean>("enableQuicV2Opener") ?: true
                val enableH2Fallback = call.argument<Boolean>("enableH2Fallback") ?: true
                val enableNoize = call.argument<Boolean>("enableNoize") ?: true
                val quickReconnect = call.argument<Boolean>("quickReconnect") ?: true
                val cleanWarpEndpoint = call.argument<String>("cleanWarpEndpoint")
                val splitTunnelingEnabled = call.argument<Boolean>("splitTunnelingEnabled") ?: false
                val splitTunnelingMode = call.argument<String>("splitTunnelingMode") ?: "bypass"
                val splitTunnelingApps = call.argument<List<String>>("splitTunnelingApps") ?: emptyList()

                if (engineKey.isBlank() || singboxJson.isBlank()) {
                    result.error("INVALID_ARGUMENT", "Missing engineKey or singboxConfigJson", null)
                    return
                }

                // Run startPipeline on the process-scoped coordinator executor so
                // destroying MainActivity (e.g., Recents swipe) never interrupts
                // an active/finishing VPN startup and tears down AzadiVpnService.
                VpnSessionCoordinator.runOnPipelineExecutor {
                    try {
                        val outcome = VpnSessionCoordinator.startPipeline(
                            context = activity.applicationContext,
                            payload = CoreStartPayload(
                                engineKey = engineKey,
                                transportLabel = engineKey,
                                singboxConfigJson = singboxJson,
                                hevSocks5Yaml = hevYaml,
                                socksPort = socksPort,
                                mtu = mtu,
                                allowIpv6 = allowIpv6,
                                connectTimeoutMs = connectTimeoutMs,
                                probeTimeoutMs = probeTimeoutMs,
                                aetherProtocol = aetherProtocol,
                                exitCountryCode = exitCountryCode,
                                scanMode = scanMode,
                                dpiNoise = dpiNoise,
                                tlsFragmentEnabled = tlsFragmentEnabled,
                                tlsFragmentSize = tlsFragmentSize,
                                tlsFragmentDelay = tlsFragmentDelay,
                                echEnabled = echEnabled,
                                ipPreference = ipPreference,
                                upstreamProxyUrl = upstreamProxyUrl,
                                preferredMasqueVariant = preferredMasqueVariant,
                                forceGatewayRescan = forceGatewayRescan,
                                masqueSni = masqueSni,
                                enableQuicV2Opener = enableQuicV2Opener,
                                enableH2Fallback = enableH2Fallback,
                                enableNoize = enableNoize,
                                quickReconnect = quickReconnect,
                                cleanWarpEndpoint = cleanWarpEndpoint,
                                splitTunnelingEnabled = splitTunnelingEnabled,
                                splitTunnelingMode = splitTunnelingMode,
                                splitTunnelingApps = splitTunnelingApps,
                            ),
                        )
                        mainHandler.post {
                            if (disposed.get()) return@post
                            result.success(
                                hashMapOf<String, Any?>(
                                    "engineKey" to outcome.engineKey,
                                    "transportLabel" to outcome.transportLabel,
                                    "latencyMs" to outcome.latencyMs,
                                    "usedHevFallback" to outcome.usedHevFallback,
                                    "activeVariant" to outcome.activeVariant,
                                    "clashApiPort" to outcome.clashApiPort,
                                    "loopbackProxyPort" to outcome.loopbackProxyPort,
                                ),
                            )
                        }
                    } catch (e: Exception) {
                        val code = when (e.message) {
                            "CANCELLED" -> "CANCELLED"
                            "PROBE_TIMEOUT" -> "PROBE_TIMEOUT"
                            else -> "HANDSHAKE_FAILED"
                        }
                        val diag = VpnSessionCoordinator.getLastDiagnosticMessage()
                        mainHandler.post {
                            if (disposed.get()) return@post
                            result.error(code, e.message ?: "VPN connection failed", diag)
                        }
                    }
                }
            }

            "invalidateAetherCache" -> {
                val appCtx = activity.applicationContext
                ioScope.launch {
                    val deleted = VpnSessionCoordinator.invalidateAetherCache(appCtx)
                    withContext(Dispatchers.Main) {
                        if (!disposed.get()) {
                            result.success(deleted)
                        }
                    }
                }
            }

            "hasAetherQuickReconnectCache" -> {
                val appCtx = activity.applicationContext
                ioScope.launch {
                    val hasCache = VpnSessionCoordinator.hasAetherQuickReconnectCache(appCtx)
                    withContext(Dispatchers.Main) {
                        if (!disposed.get()) {
                            result.success(hasCache)
                        }
                    }
                }
            }

            "cancelConnecting" -> {
                val appCtx = activity.applicationContext
                VpnSessionCoordinator.cancelInFlightAsync(appCtx) {
                    mainHandler.post {
                        if (!disposed.get()) {
                            result.success(null)
                        }
                    }
                }
            }

            "disconnect" -> {
                val appCtx = activity.applicationContext
                VpnSessionCoordinator.disconnectAsync(appCtx) {
                    mainHandler.post {
                        if (!disposed.get()) {
                            result.success(null)
                        }
                    }
                }
            }

            "getVpnStatus" -> {
                VpnSessionCoordinator.runOnStatusExecutor {
                    val snapshot = VpnSessionCoordinator.getStatusSnapshot()
                    mainHandler.post {
                        if (!disposed.get()) {
                            result.success(snapshot)
                        }
                    }
                }
            }

            "moveTaskToBack" -> {
                val nonRoot = call.argument<Boolean>("nonRoot") ?: true
                val moved = (activity as? me.azadivpn.app.MainActivity)
                    ?.moveAppTaskToBackground(nonRoot)
                    ?: activity.moveTaskToBack(nonRoot)
                result.success(moved)
            }

            else -> result.notImplemented()
        }
    }

    private fun queryLaunchableApps(): List<Map<String, Any>> {
        val pm = activity.applicationContext.packageManager
        val selfPkg = activity.applicationContext.packageName
        val launcherIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(
                launcherIntent,
                PackageManager.ResolveInfoFlags.of(0L),
            )
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(launcherIntent, 0)
        }

        val seen = HashMap<String, Map<String, Any>>(resolveInfos.size)
        for (ri in resolveInfos) {
            val appInfo = ri.activityInfo?.applicationInfo ?: continue
            val pkg = appInfo.packageName ?: continue
            if (pkg.isBlank() || pkg == selfPkg || seen.containsKey(pkg)) continue

            val nonLocalized = appInfo.nonLocalizedLabel?.toString()?.trim()
            val label = if (!nonLocalized.isNullOrEmpty()) {
                nonLocalized
            } else {
                try {
                    ri.loadLabel(pm).toString().trim().ifEmpty { pkg }
                } catch (_: Exception) {
                    pkg
                }
            }

            val isSystem = (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            seen[pkg] = hashMapOf(
                "packageName" to pkg,
                "appName" to label,
                "isSystemApp" to isSystem,
            )
        }

        return seen.values.sortedWith(
            compareBy<Map<String, Any>>(
                { it["isSystemApp"] as Boolean },
                { (it["appName"] as String).lowercase() },
            ),
        )
    }

    private fun loadOrRenderAppIconPng(packageName: String): ByteArray? {
        iconPngCache[packageName]?.let { return it }
        return try {
            val pm = activity.applicationContext.packageManager
            val drawable = pm.getApplicationIcon(packageName)
            val bitmap = if (drawable is BitmapDrawable &&
                drawable.bitmap != null &&
                drawable.bitmap.width == ICON_SIZE_PX &&
                drawable.bitmap.height == ICON_SIZE_PX
            ) {
                drawable.bitmap
            } else {
                val bmp = Bitmap.createBitmap(ICON_SIZE_PX, ICON_SIZE_PX, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bmp)
                drawable.setBounds(0, 0, ICON_SIZE_PX, ICON_SIZE_PX)
                drawable.draw(canvas)
                bmp
            }
            val stream = ByteArrayOutputStream(2048)
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
            val bytes = stream.toByteArray()
            if (bytes.isNotEmpty()) {
                iconPngCache[packageName] = bytes
                bytes
            } else {
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun unpackRuleSets(): Map<String, String> {
        val rulesDir = File(activity.applicationContext.filesDir, "rules").apply { mkdirs() }
        val geoipDest = copyAssetIfNeeded("rules/geoip-ir.srs", File(rulesDir, "geoip-ir.srs"))
        val geositeDest = copyAssetIfNeeded("rules/geosite-ir.srs", File(rulesDir, "geosite-ir.srs"))
        return mapOf(
            "geoipIrPath" to geoipDest.absolutePath,
            "geositeIrPath" to geositeDest.absolutePath,
            "dataDir" to activity.applicationContext.filesDir.absolutePath,
        )
    }

    private fun copyAssetIfNeeded(assetPath: String, destFile: File): File {
        val expectedLength = try {
            activity.assets.openFd(assetPath).use { it.length }
        } catch (_: Exception) {
            -1L
        }
        if (destFile.exists() && expectedLength > 0 && destFile.length() == expectedLength) {
            return destFile
        }
        activity.assets.open(assetPath).use { input ->
            destFile.outputStream().use { output ->
                input.copyTo(output)
            }
        }
        return destFile
    }
}
