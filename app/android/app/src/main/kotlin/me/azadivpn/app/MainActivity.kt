package me.azadivpn.app

import android.os.Bundle
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val AUDIO_CHANNEL = "me.azadivpn.app/audio"
    }

    private var soundEffectManager: SoundEffectManager? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        val splashScreen = installSplashScreen()
        // Hand off immediately when Flutter renders frame 1 (no redundant OS hold).
        splashScreen.setKeepOnScreenCondition { false }
        super.onCreate(savedInstanceState)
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
    }

    override fun onDestroy() {
        soundEffectManager?.release()
        soundEffectManager = null
        super.onDestroy()
    }
}
