package dev.ome.companion

import android.content.Context
import android.media.AudioManager
import android.os.Build

/**
 * While the Mac plays the phone's audio, the phone speaker is muted: One UI keeps playing through the speaker
 * even though scrcpy's REMOTE_SUBMIX capture is meant to redirect it. The original volume is persisted until it
 * is restored, so a crash in between never turns the muted level into the remembered one.
 * From Android 13 the capture comes after the music volume (muting silenced the Mac too) and the speaker already
 * stays quiet, so there the volume is left alone and any level saved by an older version is given back.
 */
object SpeakerMute {
    private const val PREFS = "speaker"
    private const val KEY = "musicVolumeBeforeMute"

    fun engage(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return release(context)
        val audio = context.getSystemService(AudioManager::class.java) ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.contains(KEY)) {
            prefs.edit().putInt(KEY, audio.getStreamVolume(AudioManager.STREAM_MUSIC)).commit()
        }
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, 0, 0)
    }

    fun release(context: Context) {
        val audio = context.getSystemService(AudioManager::class.java) ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.contains(KEY)) return
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, prefs.getInt(KEY, 0), 0)
        prefs.edit().remove(KEY).commit()
    }
}
