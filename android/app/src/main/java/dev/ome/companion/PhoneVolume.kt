package dev.ome.companion

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.os.Build
import org.json.JSONObject

/**
 * Reports the music volume to the Mac and applies the Mac's slider. Only from Android 13, where that volume also
 * sets how loud the Mac plays the phone; before that the Mac's audio does not depend on it (see [SpeakerMute]).
 */
class PhoneVolume(private val context: Context, private val send: (JSONObject) -> Unit) {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val enabled = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && audio != null

    // The volume broadcast is not part of the public API, but it is the only notification of volume changes that
    // reaches an app in the background.
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.getIntExtra(EXTRA_STREAM_TYPE, -1) == AudioManager.STREAM_MUSIC) report()
        }
    }

    fun start() {
        if (!enabled) return
        context.registerReceiver(receiver, IntentFilter(VOLUME_CHANGED), Context.RECEIVER_NOT_EXPORTED)
    }

    fun stop() {
        if (!enabled) return
        try {
            context.unregisterReceiver(receiver)
        } catch (e: IllegalArgumentException) {
        }
    }

    fun report() {
        if (!enabled) return
        val audio = audio ?: return
        send(
            JSONObject().put("type", "volume")
                .put("level", audio.getStreamVolume(AudioManager.STREAM_MUSIC))
                .put("max", audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)),
        )
    }

    fun set(level: Int) {
        if (!enabled) return
        val audio = audio ?: return
        val clamped = level.coerceIn(0, audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC))
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, clamped, 0)
    }

    private companion object {
        const val VOLUME_CHANGED = "android.media.VOLUME_CHANGED_ACTION"
        const val EXTRA_STREAM_TYPE = "android.media.EXTRA_VOLUME_STREAM_TYPE"
    }
}
