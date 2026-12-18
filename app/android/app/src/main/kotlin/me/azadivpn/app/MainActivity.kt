package me.azadivpn.app

import android.content.Intent
import android.media.AudioManager
import android.os.Bundle
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import me.azadivpn.app.vpn.VpnBridgeHandler

class MainActivity : FlutterActivity() {
    companion object {
        private const val AUDIO_CHANNEL = "me.azadivpn.app/audio"
    }

    private var soundEffectManager: SoundEffectManager? = null
    private var vpnBridgeHandler: VpnBridgeHandler? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        val splashScreen = installSplashScreen()
        // Hand off immediately when Flutter renders frame 1 (no redundant OS hold).
        splashScreen.setKeepOnScreenCondition { false }
        super.onCreate(savedInstanceState)
        // Bind hardware volume keys inside the app to the Media stream matching SoundEffectManager.
        volumeControlStream = AudioManager.STREAM_MUSIC
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val manager = SoundEffectManager(applicationContext)
        soundEffectManager = manager

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playEffect" -> {
                        val effectId = call.argument<String>("effectId")
                        if (effectId.isNullOrBlank()) {
                            result.error("INVALID_ARGUMENT", "Missing effectId", null)
                        } else {
                            result.success(manager.play(effectId))
                        }
                    }
                    "isOsAudioAllowed" -> {
                        result.success(manager.isOsAudioAllowed())
                    }
                    else -> result.notImplemented()
                }
            }

        vpnBridgeHandler = VpnBridgeHandler(this).also {
            it.attach(flutterEngine)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (vpnBridgeHandler?.onActivityResult(requestCode, resultCode) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (vpnBridgeHandler?.onRequestPermissionsResult(requestCode, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    fun moveAppTaskToBackground(nonRoot: Boolean = true): Boolean =
        moveTaskToBack(nonRoot)

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // Detach only UI channels; NEVER stop or disconnect AzadiVpnService when
        // the Activity or FlutterEngine is destroyed (e.g., swiped from Recents).
        vpnBridgeHandler?.dispose()
        vpnBridgeHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        vpnBridgeHandler?.dispose()
        vpnBridgeHandler = null
        soundEffectManager?.release()
        soundEffectManager = null
        super.onDestroy()
    }
}
