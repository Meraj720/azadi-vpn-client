package me.azadivpn.app.vpn

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Handles `me.azadivpn.app/vpn` and `me.azadivpn.app/vpn_status` Flutter channels,
 * `VpnService.prepare()` consent handoff, Android 13+ notification permissions,
 * Smart Route `.srs` rule unpacking, and OS VPN settings shortcuts.
 */
class VpnBridgeHandler(private val activity: Activity) {
    companion object {
        const val VPN_CHANNEL = "me.azadivpn.app/vpn"
        const val VPN_STATUS_CHANNEL = "me.azadivpn.app/vpn_status"

        private const val REQUEST_CODE_VPN_PREPARE = 4401
        private const val REQUEST_CODE_POST_NOTIFICATIONS = 4402
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val workerExecutor = Executors.newSingleThreadExecutor()

    private var pendingVpnPermissionResult: MethodChannel.Result? = null
    private var pendingNotificationResult: MethodChannel.Result? = null

    fun attach(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VPN_CHANNEL)
            .setMethodCallHandler { call, result ->
                onMethodCall(call, result)
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, VPN_STATUS_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    VpnSessionCoordinator.setEventSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    VpnSessionCoordinator.setEventSink(null)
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
        pendingVpnPermissionResult = null
        pendingNotificationResult = null
        VpnSessionCoordinator.setEventSink(null)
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

            "hasPsiphonCredentials" -> {
                result.success(
                    VpnSessionCoordinator.hasPsiphonCredentials(activity.applicationContext),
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
                val torBridges = call.argument<List<String>>("torBridges") ?: emptyList()
                val connectTimeoutMs = call.argument<Int>("connectTimeoutMs") ?: 15000
                val probeTimeoutMs = call.argument<Int>("probeTimeoutMs") ?: 7000
                val cleanWarpEndpoint = call.argument<String>("cleanWarpEndpoint")

                if (engineKey.isBlank() || singboxJson.isBlank()) {
                    result.error("INVALID_ARGUMENT", "Missing engineKey or singboxConfigJson", null)
                    return
                }

                workerExecutor.execute {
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
                                torBridges = torBridges,
                                connectTimeoutMs = connectTimeoutMs,
                                probeTimeoutMs = probeTimeoutMs,
                                cleanWarpEndpoint = cleanWarpEndpoint,
                            ),
                        )
                        mainHandler.post {
                            result.success(
                                hashMapOf<String, Any?>(
                                    "engineKey" to outcome.engineKey,
                                    "transportLabel" to outcome.transportLabel,
                                    "latencyMs" to outcome.latencyMs,
                                    "usedHevFallback" to outcome.usedHevFallback,
                                ),
                            )
                        }
                    } catch (e: Exception) {
                        val code = when (e.message) {
                            "CANCELLED" -> "CANCELLED"
                            "PROBE_TIMEOUT" -> "PROBE_TIMEOUT"
                            else -> "HANDSHAKE_FAILED"
                        }
                        mainHandler.post {
                            result.error(code, e.message ?: "VPN connection failed", null)
                        }
                    }
                }
            }

            "cancelConnecting" -> {
                VpnSessionCoordinator.cancelInFlight(activity.applicationContext)
                result.success(null)
            }

            "disconnect" -> {
                VpnSessionCoordinator.disconnect(activity.applicationContext)
                result.success(null)
            }

            else -> result.notImplemented()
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
