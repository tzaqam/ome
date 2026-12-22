package dev.ome.companion

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.AdaptiveIconDrawable
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream

object AppCatalog {
    /** Above the largest size macOS shows (the Dock tile is ~206 px at 128 pt on Retina). */
    private const val ICON_PX = 384
    private const val SMALL_ICON_PX = 192
    private const val MAX_MESSAGE_CHARS = 12 * 1024 * 1024

    fun message(context: Context): JSONObject {
        val full = build(context, ICON_PX)
        val message = JSONObject().put("type", "apps").put("apps", full)
        if (message.toString().length <= MAX_MESSAGE_CHARS) return message
        return JSONObject().put("type", "apps").put("apps", build(context, SMALL_ICON_PX))
    }

    private fun build(context: Context, iconPx: Int): JSONArray {
        val pm = context.packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val apps = JSONArray()
        pm.queryIntentActivities(launcher, 0)
            .map { it.activityInfo }
            .distinctBy { it.packageName }
            .filter { it.packageName != context.packageName }
            .forEach { activity ->
                val info = activity.applicationInfo
                val app = JSONObject()
                    .put("package", info.packageName)
                    .put("name", pm.getApplicationLabel(info).toString())
                    .put("isSystem", info.flags and ApplicationInfo.FLAG_SYSTEM != 0)
                    .put("orientation", activity.screenOrientation)
                icon(context, info, iconPx)?.let { (png, fullBleed) ->
                    app.put("icon", png)
                    app.put("iconFullBleed", fullBleed)
                }
                apps.put(app)
            }
        return apps
    }

    /**
     * Adaptive icons are drawn edge to edge from their layers, skipping the launcher mask (One UI adds its own
     * shape and gray tray), so the Mac can apply the macOS shape. A broken icon only drops that app's icon.
     */
    private fun icon(context: Context, info: ApplicationInfo, px: Int): Pair<String, Boolean>? = try {
        val drawable = context.packageManager.getApplicationIcon(info)
        val bitmap = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val fullBleed = drawable is AdaptiveIconDrawable
        if (drawable is AdaptiveIconDrawable) {
            // Layers are 108dp with a 72dp visible area: draw them 1.5x larger, centered.
            val extra = px / 4
            listOfNotNull(drawable.background, drawable.foreground).forEach { layer ->
                layer.setBounds(-extra, -extra, px + extra, px + extra)
                layer.draw(canvas)
            }
        } else {
            drawable.setBounds(0, 0, px, px)
            drawable.draw(canvas)
        }
        val bytes = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes)
        bitmap.recycle()
        Pair(Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP), fullBleed)
    } catch (e: Exception) {
        null
    }
}
