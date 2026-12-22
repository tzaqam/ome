package dev.ome.companion

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

class OmeNotificationListener : NotificationListenerService() {
    private var link: MacLink? = null
    private var volume: PhoneVolume? = null
    private var speaker: SpeakerWatch? = null
    @Volatile private var soundOnPhone = false
    private var packages: PackageWatch? = null

    /** The system can rebind without calling onListenerDisconnected; two links would evict each other on the Mac. */
    override fun onListenerConnected() {
        link?.stop()
        volume?.stop()
        volume = PhoneVolume(this) { link?.send(it) }.also { it.start() }
        speaker?.stop()
        speaker = SpeakerWatch(this) { link?.send(it) }.also { it.start() }
        packages?.stop()
        packages = PackageWatch(this) { link?.send(AppCatalog.message(this)) }.also { it.start() }
        val version = packageManager.getPackageInfo(packageName, 0).longVersionCode
        link = MacLink(
            version, ::sendActive, ::onMessage,
            onMacAnswered = { if (!soundOnPhone) SpeakerMute.engage(this) },
            onMacLost = { SpeakerMute.release(this) },
        ).also { it.start() }
    }

    override fun onListenerDisconnected() {
        link?.stop()
        link = null
        volume?.stop()
        volume = null
        speaker?.stop()
        speaker = null
        packages?.stop()
        packages = null
        SpeakerMute.release(this)
    }

    override fun onDestroy() {
        link?.stop()
        link = null
        volume?.stop()
        volume = null
        speaker?.stop()
        speaker = null
        packages?.stop()
        packages = null
        SpeakerMute.release(this)
        super.onDestroy()
    }

    private fun sendActive() {
        volume?.report()
        speaker?.report()
        val active = try {
            activeNotifications
        } catch (e: Exception) {
            null
        } ?: return
        active.forEach { onNotificationPosted(it) }
        val keys = JSONArray()
        active.filter(::shouldForward).forEach { keys.put(it.key) }
        link?.send(JSONObject().put("type", "sync").put("keys", keys))
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (!shouldForward(sbn)) return
        val extras = sbn.notification.extras
        val text = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT)
            ?: ""
        val notification = JSONObject()
            .put("key", sbn.key)
            .put("package", sbn.packageName)
            .put("app", appLabel(sbn.packageName))
            .put("title", extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: "")
            .put("text", text.toString())
            .put("postTime", sbn.postTime)
        link?.send(JSONObject().put("type", "notificationPosted").put("notification", notification))
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        if (!shouldForward(sbn)) return
        link?.send(JSONObject().put("type", "notificationRemoved").put("key", sbn.key))
    }

    private fun onMessage(message: JSONObject) {
        when (message.optString("type")) {
            "listApps" -> link?.send(AppCatalog.message(this))
            "setVolume" -> volume?.set(message.optInt("level"))
            "playOn" -> {
                soundOnPhone = message.optString("output") == "phone"
                if (soundOnPhone) SpeakerMute.release(this) else SpeakerMute.engage(this)
            }
        }
    }

    /** Ongoing ones (music, downloads, USB debugging) and group summaries would only duplicate or spam. */
    private fun shouldForward(sbn: StatusBarNotification): Boolean =
        !sbn.isOngoing &&
            sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0 &&
            sbn.packageName != packageName

    private fun appLabel(pkg: String): String = try {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
    } catch (e: Exception) {
        pkg
    }
}
