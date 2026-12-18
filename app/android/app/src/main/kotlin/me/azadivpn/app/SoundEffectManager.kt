package me.azadivpn.app

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool

/**
 * Plays Azadi VPN's 6 harmonic sound effects using Android SoundPool routed
 * strictly to the Media stream (`USAGE_MEDIA` / `STREAM_MUSIC`) without
 * requesting audio focus (`AUDIOFOCUS_NONE`) so user music/podcasts continue
 * uninterrupted and Media volume is always respected.
 */
class SoundEffectManager(context: Context) {
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val notificationManager =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private val loadedSampleIds = mutableSetOf<Int>()
    private var pendingSampleId: Int? = null

    private val soundPool: SoundPool = SoundPool.Builder()
        .setMaxStreams(4)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        )
        .build()

    private val soundIds: Map<String, Int> = mapOf(
        "splash" to soundPool.load(context, R.raw.azadi_splash, 1),
        "connected" to soundPool.load(context, R.raw.azadi_connected, 1),
        "disconnected" to soundPool.load(context, R.raw.azadi_disconnected, 1),
        "error" to soundPool.load(context, R.raw.azadi_error, 1),
        "notification" to soundPool.load(context, R.raw.azadi_notification, 1),
        "tap" to soundPool.load(context, R.raw.azadi_tap, 1),
    )

    init {
        soundPool.setOnLoadCompleteListener { pool, sampleId, status ->
            if (status == 0) {
                loadedSampleIds.add(sampleId)
                if (pendingSampleId == sampleId) {
                    pendingSampleId = null
                    if (shouldPlayUnderOsAudioPolicy()) {
                        pool.play(sampleId, 1.0f, 1.0f, 1, 0, 1.0f)
                    }
                }
            }
        }
    }

    fun play(effectId: String): Boolean {
        if (!shouldPlayUnderOsAudioPolicy()) {
            return false
        }
        val sampleId = soundIds[effectId] ?: return false
        if (loadedSampleIds.contains(sampleId)) {
            soundPool.play(sampleId, 1.0f, 1.0f, 1, 0, 1.0f)
        } else {
            // Handle cold-start race (e.g., splash chime immediately after launch).
            pendingSampleId = sampleId
        }
        return true
    }

    fun isOsAudioAllowed(): Boolean = shouldPlayUnderOsAudioPolicy()

    private fun shouldPlayUnderOsAudioPolicy(): Boolean {
        if (audioManager.isStreamMute(AudioManager.STREAM_MUSIC) ||
            audioManager.getStreamVolume(AudioManager.STREAM_MUSIC) <= 0
        ) {
            return false
        }
        if (audioManager.ringerMode != AudioManager.RINGER_MODE_NORMAL) {
            return false
        }
        val filter = notificationManager.currentInterruptionFilter
        if (filter != NotificationManager.INTERRUPTION_FILTER_ALL) {
            return false
        }
        return true
    }

    fun release() {
        soundPool.release()
    }
}
