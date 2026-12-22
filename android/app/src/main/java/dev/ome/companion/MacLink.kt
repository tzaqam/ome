package dev.ome.companion

import android.util.Log
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.Executors

class MacLink(
    private val appVersion: Long,
    private val onConnected: () -> Unit,
    private val onMessage: (JSONObject) -> Unit,
    private val onMacAnswered: () -> Unit,
    private val onMacLost: () -> Unit,
) {
    private val writer = Executors.newSingleThreadExecutor()
    @Volatile private var running = false
    @Volatile private var socket: Socket? = null
    @Volatile private var out: OutputStreamWriter? = null
    @Volatile private var macAnswered = false
    private var thread: Thread? = null

    fun start() {
        if (running) return
        running = true
        thread = Thread({ loop() }, "ome-link").also { it.start() }
    }

    fun stop() {
        running = false
        closeSocket()
        thread?.interrupt()
        writer.shutdown()
    }

    fun send(message: JSONObject) {
        try {
            writer.execute { write(message) }
        } catch (e: java.util.concurrent.RejectedExecutionException) {
            // Link already stopped (listener rebound); the new link resends what is active.
        }
    }

    private fun write(message: JSONObject) {
        val stream = out ?: return
        try {
            stream.write(message.toString())
            stream.write("\n")
            stream.flush()
        } catch (e: Exception) {
            closeSocket()
        }
    }

    private fun loop() {
        while (running) {
            try {
                val s = Socket()
                s.connect(InetSocketAddress("127.0.0.1", PORT), 2000)
                s.tcpNoDelay = true
                socket = s
                out = OutputStreamWriter(s.getOutputStream(), Charsets.UTF_8)
                send(JSONObject().put("type", "hello").put("version", PROTOCOL_VERSION).put("appVersion", appVersion))
                onConnected()
                val reader = BufferedReader(InputStreamReader(s.getInputStream(), Charsets.UTF_8))
                // adbd accepts and closes right away when the Mac agent is not running; only a line read back
                // proves the Mac is really there.
                var answered = false
                while (running) {
                    val line = reader.readLine() ?: break
                    if (!answered) {
                        answered = true
                        macAnswered = true
                        onMacAnswered()
                    }
                    try {
                        onMessage(JSONObject(line))
                    } catch (e: Exception) {
                        Log.w(TAG, "bad line", e)
                    }
                }
            } catch (e: Exception) {
            }
            closeSocket()
            if (macAnswered) {
                macAnswered = false
                onMacLost()
            }
            if (!running) break
            try {
                Thread.sleep(RETRY_MS)
            } catch (e: InterruptedException) {
                break
            }
        }
    }

    private fun closeSocket() {
        out = null
        try {
            socket?.close()
        } catch (e: Exception) {
        }
        socket = null
    }

    companion object {
        const val PORT = 27199
        const val PROTOCOL_VERSION = 1
        const val RETRY_MS = 2000L
        const val TAG = "OmeLink"
    }
}
