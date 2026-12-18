package com.vidnexa.videoplayer.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.util.Log
import android.view.KeyEvent
import android.view.View
import android.widget.RemoteViews
import com.vidnexa.videoplayer.MainActivity
import com.vidnexa.videoplayer.R
import org.json.JSONObject
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

private const val TAG = "VxWidgets"

// ------------------------------------------------------------------ providers
// The three widgets in the system's widget list. None of them updates on a
// timer (updatePeriodMillis = 0): they are redrawn when the system asks
// (placed, resized, reboot) and when the app reports a change.

class MusicWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetRender.refreshMusic(context)
    }
}

class ContinueWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetRender.refreshContinue(context)
    }

    /** Resized (2×2 ↔ 4×2): the thumbnail is cut to the new shape. */
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        WidgetRender.refreshContinue(context)
    }
}

class ShortcutsWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetRender.refreshShortcuts(context)
    }
}

/**
 * ⏮ ⏯ ⏭ on the Music widget. While a track is loaded the key goes to
 * audio_service's own MediaButtonReceiver — the same path a headset button
 * takes — so playback changes without the app opening. With nothing loaded
 * (the process was restarted) there is nothing to play: the widget falls
 * back to its idle look and the app opens on Music instead.
 */
class WidgetActionReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_MEDIA = "com.vidnexa.videoplayer.action.WIDGET_MEDIA"
        const val EXTRA_KEY = "vx_widget_key"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_MEDIA) return
        val key = intent.getIntExtra(EXTRA_KEY, 0)
        if (key == 0) return
        if (HomeWidgetsPlugin.musicLive) {
            val button = Intent(Intent.ACTION_MEDIA_BUTTON)
                .setClassName(context, "com.ryanheise.audioservice.MediaButtonReceiver")
                .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, key))
            try {
                context.sendBroadcast(button)
            } catch (t: Throwable) {
                Log.w(TAG, "media key not delivered", t)
            }
            return
        }
        WidgetRender.refreshMusic(context)
        try {
            context.startActivity(WidgetRender.openIntent(context, WidgetRender.TARGET_MUSIC, null))
        } catch (t: Throwable) {
            Log.w(TAG, "could not open the app", t)
        }
    }
}

// ---------------------------------------------------------------------- store

/** Colours the widgets draw with (all opaque except [track]). */
internal data class WidgetPalette(
    val bg: Int,
    val tile: Int,
    val text: Int,
    val text2: Int,
    val accent: Int,
    val onAccent: Int,
    val track: Int,
)

/** What the widgets show, as last reported by the app. */
internal object WidgetStore {
    private const val PREFS = "vx_home_widgets"
    private val themeKeys = listOf("background", "card", "text", "textSecondary", "accent", "onAccent")

    fun prefs(c: Context): SharedPreferences = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun saveTheme(c: Context, map: Map<*, *>?) {
        val e = prefs(c).edit()
        if (map == null) {
            e.putBoolean("t_set", false)
        } else {
            for (k in themeKeys) {
                val v = (map[k] as? Number)?.toLong() ?: continue
                e.putInt("t_$k", v.toInt())
            }
            e.putBoolean("t_set", true)
        }
        e.apply()
    }

    fun saveStrings(c: Context, map: Map<*, *>?) {
        val o = JSONObject()
        map?.forEach { (k, v) -> if (k is String && v is String) o.put(k, v) }
        prefs(c).edit().putString("strings", o.toString()).apply()
    }

    fun saveMusic(c: Context, map: Map<*, *>?) {
        prefs(c).edit()
            .putString("m_title", map?.get("title") as? String)
            .putString("m_artist", map?.get("artist") as? String)
            .putString("m_art", map?.get("art") as? String)
            .putBoolean("m_playing", map?.get("playing") == true)
            .putLong("m_pos", (map?.get("posMs") as? Number)?.toLong() ?: 0L)
            .putLong("m_dur", (map?.get("durMs") as? Number)?.toLong() ?: 0L)
            .apply()
    }

    fun saveContinue(c: Context, map: Map<*, *>?) {
        prefs(c).edit()
            .putString("c_id", map?.get("id") as? String)
            .putString("c_title", map?.get("title") as? String)
            .putString("c_thumb", map?.get("thumb") as? String)
            .putString("c_left", map?.get("left") as? String)
            .putFloat("c_prog", ((map?.get("progress") as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f))
            .apply()
    }

    /** The app theme's colours, or null before the app ever reported one. */
    fun palette(c: Context): WidgetPalette? {
        val p = prefs(c)
        if (!p.getBoolean("t_set", false)) return null
        val bg = opaque(p.getInt("t_background", 0xFFFFFFFF.toInt()))
        val text = p.getInt("t_text", 0xFF14112B.toInt())
        val text2 = p.getInt("t_textSecondary", text)
        return WidgetPalette(
            bg = bg,
            tile = over(p.getInt("t_card", bg), bg),
            text = text,
            text2 = text2,
            accent = p.getInt("t_accent", 0xFF4F14D0.toInt()),
            onAccent = p.getInt("t_onAccent", 0xFFFFFFFF.toInt()),
            track = (text2 and 0x00FFFFFF) or 0x40000000,
        )
    }

    /** The built-in light / dark colours (res/values[-night]/vxw_colors.xml). */
    fun resPalette(c: Context): WidgetPalette = WidgetPalette(
        bg = c.getColor(R.color.vxw_bg),
        tile = c.getColor(R.color.vxw_tile),
        text = c.getColor(R.color.vxw_text),
        text2 = c.getColor(R.color.vxw_text2),
        accent = c.getColor(R.color.vxw_accent),
        onAccent = c.getColor(R.color.vxw_on_accent),
        track = c.getColor(R.color.vxw_track),
    )

    /** Strings in the app's language (sent by Dart), else the system's. */
    fun texts(c: Context): (String, Int) -> String {
        val o = try {
            prefs(c).getString("strings", null)?.let { JSONObject(it) }
        } catch (_: Throwable) {
            null
        }
        return { key, res ->
            val v = o?.optString(key, "") ?: ""
            if (v.isNotEmpty()) v else c.getString(res)
        }
    }

    private fun opaque(color: Int): Int = color or 0xFF000000.toInt()

    /** [top] (maybe translucent, like a theme's card) composited onto [bottom]. */
    private fun over(top: Int, bottom: Int): Int {
        val a = ((top ushr 24) and 0xFF) / 255f
        fun ch(shift: Int): Int {
            val t = (top ushr shift) and 0xFF
            val b = (bottom ushr shift) and 0xFF
            return (t * a + b * (1 - a)).roundToInt().coerceIn(0, 255)
        }
        return (0xFF shl 24) or (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
    }
}

// -------------------------------------------------------------------- bitmaps

internal object WidgetBitmaps {
    /** Decodes [path] at roughly [maxEdge] px (never the full photo). */
    fun decodeFile(path: String?, maxEdge: Int): Bitmap? {
        if (path.isNullOrEmpty() || !File(path).exists()) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= maxEdge && bounds.outHeight / (sample * 2) >= maxEdge) {
                sample *= 2
            }
            BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (t: Throwable) {
            Log.w(TAG, "decode failed", t)
            null
        }
    }

    /** [src] centre-cropped to [w]×[h] with rounded corners. */
    fun cropRounded(src: Bitmap, w: Int, h: Int, radius: Float): Bitmap {
        val out = Bitmap.createBitmap(max(w, 2), max(h, 2), Bitmap.Config.ARGB_8888)
        val scale = max(out.width.toFloat() / src.width, out.height.toFloat() / src.height)
        val m = Matrix().apply {
            setScale(scale, scale)
            postTranslate((out.width - src.width * scale) / 2f, (out.height - src.height * scale) / 2f)
        }
        val shader = BitmapShader(src, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(m) }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply { this.shader = shader }
        Canvas(out).drawRoundRect(RectF(0f, 0f, out.width.toFloat(), out.height.toFloat()), radius, radius, paint)
        return out
    }

    /** The thin progress line: [track] with [fraction] of it in [fill]. */
    fun line(w: Int, h: Int, fraction: Float, track: Int, fill: Int): Bitmap {
        val out = Bitmap.createBitmap(max(w, 4), max(h, 2), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val r = out.height / 2f
        paint.color = track
        canvas.drawRoundRect(RectF(0f, 0f, out.width.toFloat(), out.height.toFloat()), r, r, paint)
        if (fraction > 0f) {
            paint.color = fill
            val end = max(out.height.toFloat(), out.width * fraction.coerceIn(0f, 1f))
            canvas.drawRoundRect(RectF(0f, 0f, end, out.height.toFloat()), r, r, paint)
        }
        return out
    }
}

// --------------------------------------------------------------------- render

internal object WidgetRender {
    const val TARGET_MUSIC = "music"
    const val TARGET_VIDEOS = "videos"
    const val TARGET_VAULT = "vault"
    const val TARGET_CLEANUP = "cleanup"
    const val TARGET_CONTINUE = "continue"

    fun refreshAll(c: Context) {
        refreshMusic(c)
        refreshContinue(c)
        refreshShortcuts(c)
    }

    private fun placed(c: Context, cls: Class<*>): Pair<AppWidgetManager, IntArray>? {
        return try {
            val m = AppWidgetManager.getInstance(c) ?: return null
            val ids = m.getAppWidgetIds(ComponentName(c, cls))
            if (ids == null || ids.isEmpty()) null else Pair(m, ids)
        } catch (t: Throwable) {
            Log.w(TAG, "no widget service", t)
            null
        }
    }

    fun refreshMusic(c: Context) {
        val (m, ids) = placed(c, MusicWidgetProvider::class.java) ?: return
        try {
            m.updateAppWidget(ids, music(c))
        } catch (t: Throwable) {
            Log.w(TAG, "music widget update failed", t)
        }
    }

    fun refreshContinue(c: Context) {
        val (m, ids) = placed(c, ContinueWidgetProvider::class.java) ?: return
        for (id in ids) {
            try {
                m.updateAppWidget(id, continueViews(c, m, id))
            } catch (t: Throwable) {
                Log.w(TAG, "continue widget update failed", t)
            }
        }
    }

    fun refreshShortcuts(c: Context) {
        val (m, ids) = placed(c, ShortcutsWidgetProvider::class.java) ?: return
        try {
            m.updateAppWidget(ids, shortcuts(c))
        } catch (t: Throwable) {
            Log.w(TAG, "shortcuts widget update failed", t)
        }
    }

    // ----------------------------------------------------------------- music

    private fun music(c: Context): RemoteViews {
        val rv = RemoteViews(c.packageName, R.layout.vxw_music)
        val t = WidgetStore.texts(c)
        val p = WidgetStore.prefs(c)
        val theme = WidgetStore.palette(c)
        val colors = theme ?: WidgetStore.resPalette(c)
        val d = c.resources.displayMetrics.density
        val title = p.getString("m_title", null)
        val live = HomeWidgetsPlugin.musicLive && !title.isNullOrEmpty()

        rv.setTextViewText(R.id.vxw_label, t("music_label", R.string.vxw_music_label))
        if (live) {
            rv.setTextViewText(R.id.vxw_title, title)
            rv.setTextViewText(R.id.vxw_artist, p.getString("m_artist", "") ?: "")
        } else {
            rv.setTextViewText(R.id.vxw_title, t("music_idle", R.string.vxw_music_idle))
            rv.setTextViewText(R.id.vxw_artist, t("music_idle_sub", R.string.vxw_music_idle_sub))
        }

        val art = if (live) WidgetBitmaps.decodeFile(p.getString("m_art", null), (96 * d).toInt()) else null
        if (art != null) {
            val side = (52 * d).toInt()
            rv.setImageViewBitmap(R.id.vxw_art, WidgetBitmaps.cropRounded(art, side, side, 12 * d))
            rv.setViewVisibility(R.id.vxw_art, View.VISIBLE)
        } else {
            rv.setViewVisibility(R.id.vxw_art, View.GONE)
        }

        val dur = p.getLong("m_dur", 0L)
        val pos = p.getLong("m_pos", 0L)
        val fraction = if (live && dur > 0) (pos.toFloat() / dur).coerceIn(0f, 1f) else 0f
        rv.setImageViewBitmap(
            R.id.vxw_progress,
            WidgetBitmaps.line((260 * d).toInt(), (3 * d).roundToInt(), fraction, colors.track, colors.accent),
        )

        val playing = live && p.getBoolean("m_playing", false)
        rv.setImageViewResource(R.id.vxw_play_icon, if (playing) R.drawable.vxw_ic_pause else R.drawable.vxw_ic_play)
        rv.setContentDescription(
            R.id.vxw_play,
            if (playing) t("pause", R.string.vxw_pause) else t("play", R.string.vxw_play),
        )
        rv.setContentDescription(R.id.vxw_prev, t("previous", R.string.vxw_previous))
        rv.setContentDescription(R.id.vxw_next, t("next", R.string.vxw_next))

        if (theme != null) {
            rv.setInt(R.id.vxw_bg, "setColorFilter", theme.bg)
            rv.setInt(R.id.vxw_art_bg, "setColorFilter", theme.tile)
            rv.setInt(R.id.vxw_art_note, "setColorFilter", theme.accent)
            rv.setTextColor(R.id.vxw_label, theme.text2)
            rv.setTextColor(R.id.vxw_title, theme.text)
            rv.setTextColor(R.id.vxw_artist, theme.text2)
            rv.setInt(R.id.vxw_prev_icon, "setColorFilter", theme.text)
            rv.setInt(R.id.vxw_next_icon, "setColorFilter", theme.text)
            rv.setInt(R.id.vxw_play_bg, "setColorFilter", theme.accent)
            rv.setInt(R.id.vxw_play_icon, "setColorFilter", theme.onAccent)
        }

        rv.setOnClickPendingIntent(R.id.vxw_body, open(c, TARGET_MUSIC, null, 7101))
        rv.setOnClickPendingIntent(R.id.vxw_prev, media(c, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
        rv.setOnClickPendingIntent(R.id.vxw_play, media(c, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
        rv.setOnClickPendingIntent(R.id.vxw_next, media(c, KeyEvent.KEYCODE_MEDIA_NEXT))
        return rv
    }

    // -------------------------------------------------------------- continue

    private fun continueViews(c: Context, m: AppWidgetManager, widgetId: Int): RemoteViews {
        val rv = RemoteViews(c.packageName, R.layout.vxw_continue)
        val t = WidgetStore.texts(c)
        val p = WidgetStore.prefs(c)
        val theme = WidgetStore.palette(c)
        val colors = theme ?: WidgetStore.resPalette(c)
        val d = c.resources.displayMetrics.density
        val videoId = p.getString("c_id", null)

        if (theme != null) rv.setInt(R.id.vxw_bg, "setColorFilter", theme.bg)

        if (videoId.isNullOrEmpty()) {
            rv.setViewVisibility(R.id.vxw_thumb, View.GONE)
            rv.setViewVisibility(R.id.vxw_scrim, View.GONE)
            rv.setViewVisibility(R.id.vxw_content, View.GONE)
            rv.setViewVisibility(R.id.vxw_empty, View.VISIBLE)
            rv.setTextViewText(R.id.vxw_empty_text, t("open_videos", R.string.vxw_open_videos))
            rv.setTextViewText(R.id.vxw_empty_sub, t("no_unfinished", R.string.vxw_no_unfinished))
            rv.setInt(R.id.vxw_empty_icon, "setColorFilter", colors.accent)
            if (theme != null) {
                rv.setTextColor(R.id.vxw_empty_text, theme.text)
                rv.setTextColor(R.id.vxw_empty_sub, theme.text2)
            }
            rv.setOnClickPendingIntent(R.id.vxw_root, open(c, TARGET_VIDEOS, null, 7201))
            return rv
        }

        rv.setViewVisibility(R.id.vxw_empty, View.GONE)
        rv.setViewVisibility(R.id.vxw_content, View.VISIBLE)
        rv.setViewVisibility(R.id.vxw_scrim, View.VISIBLE)

        // The widget's own size, so the picture is cut to its shape (2×2 or
        // 4×2) before the corners are rounded.
        val opts = try {
            m.getAppWidgetOptions(widgetId)
        } catch (_: Throwable) {
            null
        }
        val wDp = opts?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)?.takeIf { it > 0 } ?: 150
        val hDp = opts?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)?.takeIf { it > 0 } ?: 150
        var w = (wDp * d).toInt()
        var h = (hDp * d).toInt()
        val cap = 720f / max(w, h)
        if (cap < 1f) {
            w = (w * cap).toInt()
            h = (h * cap).toInt()
        }

        val thumb = WidgetBitmaps.decodeFile(p.getString("c_thumb", null), 480)
        if (thumb != null) {
            rv.setImageViewBitmap(R.id.vxw_thumb, WidgetBitmaps.cropRounded(thumb, w, h, 20 * d))
            rv.setViewVisibility(R.id.vxw_thumb, View.VISIBLE)
        } else {
            rv.setViewVisibility(R.id.vxw_thumb, View.GONE)
        }

        rv.setTextViewText(R.id.vxw_label, t("continue", R.string.vxw_continue_label))
        rv.setTextViewText(R.id.vxw_title, p.getString("c_title", "") ?: "")
        rv.setTextViewText(R.id.vxw_left, p.getString("c_left", "") ?: "")
        rv.setImageViewBitmap(
            R.id.vxw_progress,
            WidgetBitmaps.line(
                max(w - (24 * d).toInt(), 8),
                (3 * d).roundToInt(),
                p.getFloat("c_prog", 0f),
                0x55FFFFFF,
                colors.accent,
            ),
        )
        rv.setContentDescription(R.id.vxw_play, t("play", R.string.vxw_play))
        if (theme != null) {
            rv.setInt(R.id.vxw_play_bg, "setColorFilter", theme.accent)
            rv.setInt(R.id.vxw_play_icon, "setColorFilter", theme.onAccent)
        }
        val tap = open(c, TARGET_CONTINUE, videoId, 7202)
        rv.setOnClickPendingIntent(R.id.vxw_root, tap)
        rv.setOnClickPendingIntent(R.id.vxw_play, tap)
        return rv
    }

    // ------------------------------------------------------------- shortcuts

    private class Shortcut(
        val cell: Int, val tile: Int, val icon: Int, val label: Int,
        val color: Int, val target: String, val key: String, val res: Int, val request: Int,
    )

    private fun shortcuts(c: Context): RemoteViews {
        val rv = RemoteViews(c.packageName, R.layout.vxw_shortcuts)
        val t = WidgetStore.texts(c)
        val theme = WidgetStore.palette(c)
        if (theme != null) rv.setInt(R.id.vxw_bg, "setColorFilter", theme.bg)
        // The same colours as the app's own Media squares.
        val list = listOf(
            Shortcut(R.id.vxw_sc_videos, R.id.vxw_sc_videos_tile, R.id.vxw_sc_videos_icon, R.id.vxw_sc_videos_label,
                0xFFEA580C.toInt(), TARGET_VIDEOS, "videos", R.string.vxw_sc_videos, 7301),
            Shortcut(R.id.vxw_sc_music, R.id.vxw_sc_music_tile, R.id.vxw_sc_music_icon, R.id.vxw_sc_music_label,
                0xFFDB2777.toInt(), TARGET_MUSIC, "music", R.string.vxw_sc_music, 7302),
            Shortcut(R.id.vxw_sc_vault, R.id.vxw_sc_vault_tile, R.id.vxw_sc_vault_icon, R.id.vxw_sc_vault_label,
                0xFF16A34A.toInt(), TARGET_VAULT, "vault", R.string.vxw_sc_vault, 7303),
            Shortcut(R.id.vxw_sc_clean, R.id.vxw_sc_clean_tile, R.id.vxw_sc_clean_icon, R.id.vxw_sc_clean_label,
                0xFF7C3AED.toInt(), TARGET_CLEANUP, "cleanup", R.string.vxw_sc_cleanup, 7304),
        )
        for (s in list) {
            rv.setInt(s.tile, "setColorFilter", s.color)
            rv.setInt(s.icon, "setColorFilter", s.color)
            rv.setTextViewText(s.label, t(s.key, s.res))
            if (theme != null) rv.setTextColor(s.label, theme.text)
            rv.setOnClickPendingIntent(s.cell, open(c, s.target, null, s.request))
        }
        return rv
    }

    // --------------------------------------------------------------- intents

    fun openIntent(c: Context, target: String, videoId: String?): Intent {
        val i = Intent(c, MainActivity::class.java)
            .setAction(HomeWidgetsPlugin.ACTION_OPEN)
            .putExtra(HomeWidgetsPlugin.EXTRA_TARGET, target)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (videoId != null) i.putExtra(HomeWidgetsPlugin.EXTRA_VIDEO_ID, videoId)
        return i
    }

    private fun open(c: Context, target: String, videoId: String?, request: Int): PendingIntent =
        PendingIntent.getActivity(
            c,
            request,
            openIntent(c, target, videoId),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun media(c: Context, keyCode: Int): PendingIntent {
        val i = Intent(c, WidgetActionReceiver::class.java)
            .setAction(WidgetActionReceiver.ACTION_MEDIA)
            .putExtra(WidgetActionReceiver.EXTRA_KEY, keyCode)
        return PendingIntent.getBroadcast(
            c,
            7400 + keyCode,
            i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
