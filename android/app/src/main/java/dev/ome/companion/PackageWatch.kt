package dev.ome.companion

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Handler
import android.os.HandlerThread

class PackageWatch(private val context: Context, private val onChange: () -> Unit) {
    private val thread = HandlerThread("ome-packages").also { it.start() }
    private val handler = Handler(thread.looper)
    private val notify = Runnable { onChange() }

    // An update arrives as removed, added and changed in a row; one list for all of them is enough.
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            handler.removeCallbacks(notify)
            handler.postDelayed(notify, SETTLE_MS)
        }
    }

    fun start() {
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED)
            addAction(Intent.ACTION_PACKAGE_REMOVED)
            addAction(Intent.ACTION_PACKAGE_CHANGED)
            addDataScheme("package")
        }
        context.registerReceiver(receiver, filter, null, handler, Context.RECEIVER_NOT_EXPORTED)
    }

    fun stop() {
        try {
            context.unregisterReceiver(receiver)
        } catch (e: IllegalArgumentException) {
        }
        handler.removeCallbacks(notify)
        thread.quitSafely()
    }

    private companion object {
        const val SETTLE_MS = 1_000L
    }
}
