package com.vidnexa.videoplayer.widgets

import android.content.Context
import android.content.Intent
import com.vidnexa.videoplayer.PluginWorker
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Dart <-> home-screen widgets (Music, Continue, Shortcuts).
 *
 * Dart pushes what the widgets show (theme colours, the playing track, the
 * last unfinished video, strings in the app's language); this side stores it
 * and redraws the widgets. Nothing here polls or runs on a timer: a widget is
 * redrawn only when Dart reports a change.
 *
 * The other direction: a tap on a widget opens [com.vidnexa.videoplayer.MainActivity]
 * with [ACTION_OPEN]. MainActivity hands that intent to [onIntent], which
 * parks it in [pending] and pokes Dart; Dart claims it with "takeLaunch" once
 * Home is on screen (a cold start polls for it the same way).
 */
class HomeWidgetsPlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    companion object {
        const val CHANNEL = "com.vidnexa.videoplayer/home_widgets"
        const val ACTION_OPEN = "com.vidnexa.videoplayer.action.WIDGET_OPEN"
        const val EXTRA_TARGET = "vx_widget_target"
        const val EXTRA_VIDEO_ID = "vx_widget_video_id"

        /**
         * True while this process has a track loaded in audio_service (Dart
         * says so with every music update). Deliberately in memory only: after
         * the process dies nothing is loaded any more, and a fresh process
         * starts with false, so the Music widget never offers a play button
         * that would have nothing to play.
         */
        @Volatile
        var musicLive: Boolean = false

        private var pending: Map<String, Any?>? = null
        private var instance: HomeWidgetsPlugin? = null

        /**
         * Called by MainActivity for every intent. Returns true when the
         * intent came from one of our widgets (it is then handled here and
         * must not reach the "Open with" code).
         */
        fun onIntent(intent: Intent?): Boolean {
            if (intent?.action != ACTION_OPEN) return false
            // Re-opened from Recents after the process died: Android hands
            // back the original intent, which must not replay the tap.
            if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return true
            val target = intent.getStringExtra(EXTRA_TARGET) ?: return true
            pending = mapOf(
                "target" to target,
                "id" to intent.getStringExtra(EXTRA_VIDEO_ID),
            )
            instance?.poke()
            return true
        }
    }

    private var channel: MethodChannel? = MethodChannel(messenger, CHANNEL).apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "takeLaunch" -> {
                    val p = pending
                    pending = null
                    result.success(p)
                }
                "setTheme" -> {
                    val map = call.arguments as? Map<*, *>
                    PluginWorker.run(result, "widget_theme_failed") {
                        WidgetStore.saveTheme(context, map)
                        WidgetRender.refreshAll(context)
                        null
                    }
                }
                "setStrings" -> {
                    val map = call.arguments as? Map<*, *>
                    PluginWorker.run(result, "widget_strings_failed") {
                        WidgetStore.saveStrings(context, map)
                        WidgetRender.refreshAll(context)
                        null
                    }
                }
                "setMusic" -> {
                    val map = call.arguments as? Map<*, *>
                    musicLive = map?.get("live") == true
                    PluginWorker.run(result, "widget_music_failed") {
                        WidgetStore.saveMusic(context, map)
                        WidgetRender.refreshMusic(context)
                        null
                    }
                }
                "setContinue" -> {
                    val map = call.arguments as? Map<*, *>
                    PluginWorker.run(result, "widget_continue_failed") {
                        WidgetStore.saveContinue(context, map)
                        WidgetRender.refreshContinue(context)
                        null
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    init {
        instance = this
        // A tap that arrived while no engine was attached (the Activity was
        // re-created on a running engine): tell Dart now. On a true cold
        // start Dart is not listening yet and claims it after the splash.
        if (pending != null) poke()
    }

    private fun poke() {
        try {
            channel?.invokeMethod("launch", null)
        } catch (_: Throwable) {
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
        if (instance === this) instance = null
    }
}
