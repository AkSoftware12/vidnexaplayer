package com.vidnexa.videoplayer

import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Log
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import com.ryanheise.audioservice.AudioServicePlugin
import com.vidnexa.videoplayer.audiofx.AudioEffectsPlugin
import com.vidnexa.videoplayer.widgets.HomeWidgetsPlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Extends [AudioServiceFragmentActivity] (not FlutterActivity) so that
/// audio_service's media session keeps working while this activity is the real
/// launcher entry point — that is what makes the "getVideoPath" MethodChannel
/// reachable. The Fragment variant is required by local_auth: its
/// BiometricPrompt (vault fingerprint unlock) only attaches to a FragmentActivity.
class MainActivity : AudioServiceFragmentActivity() {

    private companion object {
        const val CHANNEL = "open_video_channel"
        const val TAG = "VidnexaMain"
    }

    /// Uri of the media the app was opened with, as a plain string.
    /// We hand the raw `content://` / `file://` uri to Dart — media_kit can open
    /// content uris directly, so there is no need to copy gigabytes into cache.
    private var openedVideoUri: String? = null

    /// The intent's declared mimeType (falls back to a ContentResolver lookup).
    /// Dart uses this to tell audio apart from video — "Open with" for a music
    /// file must land in the mini player on Home, not the full-screen player.
    private var openedMimeType: String? = null

    /// Best-effort display name for the notification / mini player title.
    private var openedDisplayName: String? = null

    /// Guards against replaying the same intent after a configuration change.
    private var consumed = false

    /// So [handleIntent] can push straight to Dart. `getVideoPath` alone only
    /// covers a TRUE cold start — Dart asks for it exactly once, from
    /// `MyApp.initState`. Two other cases need the proactive push instead:
    ///  - Warm start: app already foreground/backgrounded with its Activity
    ///    alive — Android delivers the new intent via `onNewIntent`, and
    ///    nothing would otherwise poll for it again.
    ///  - "Zombie" start: the user swiped the app away from Recents. That
    ///    only tears down the Activity/Task — `AudioServiceFragmentActivity` (via
    ///    `provideFlutterEngine`) keeps the Flutter engine and Dart isolate
    ///    alive in the background so audio playback can continue. A fresh
    ///    `MainActivity` then goes through `onCreate` (not `onNewIntent`),
    ///    but `MyApp.initState()` never runs again on that already-running
    ///    isolate, so polling alone would silently drop the video here too.
    /// Both are covered by always attempting the push, from both lifecycle
    /// callbacks. If Dart hasn't registered a handler yet (a genuine first
    /// cold boot, where this fires before `main()` has even started), the
    /// call is simply a safe no-op and `getVideoPath` polling covers it
    /// instead — `consumed` is deliberately NOT set here, only by
    /// `getVideoPath` itself, so that fallback always stays available.
    private var channel: MethodChannel? = null

    /// Shared AI-Equalizer bridge (android.media.audiofx) used by BOTH the
    /// music player and the video player. Owned by the Activity so every
    /// AudioEffect is released with the engine — leaking them is what produces
    /// "effect creation failed" on the next launch.
    private var audioEffects: AudioEffectsPlugin? = null

    /// Bulk MediaStore size lookup for the gallery's signature pass. See
    /// [MediaSizePlugin] for why the plugin's own file API cannot be used.
    private var mediaSize: MediaSizePlugin? = null

    /// Device-wide file index read straight from MediaStore, which is what
    /// replaced the file browser's folder picker. See [MediaStorePlugin].
    private var mediaStore: MediaStorePlugin? = null
    private var mediaTools: MediaToolsPlugin? = null
    private var kidsLock: KidsLockPlugin? = null
    private var audioRoute: AudioRoutePlugin? = null
    private var intro: IntroPlugin? = null
    private var tv: TvPlugin? = null

    /// Home-screen widgets: their data from Dart, and their taps back to it.
    private var homeWidgets: HomeWidgetsPlugin? = null

    /// Ringtone cutter (cut, save, set as default sound). See [RingtonePlugin].
    private var ringtone: RingtonePlugin? = null

    /// Air Gesture sensors, registered only while a player listens.
    private var airGesture: AirGesturePlugin? = null

    /// Moves the floating video into Android's PiP window when the app is
    /// left. See [PipController].
    private var pip: PipController? = null

    /// Themes: clocks for the 24-hour unlock and the battery-saver state.
    private var themeSystem: ThemeSystemPlugin? = null

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        pip?.onUserLeaveHint()
    }

    override fun onResume() {
        super.onResume()
        pip?.onResume()
    }

    override fun onStop() {
        super.onStop()
        pip?.onStop()
    }

    /// Asks Dart whether the engine may go (see lib/Utils/engine_release.dart).
    private var engineChannel: MethodChannel? = null

    /**
     * Closing the app (swiped from Recents, or Exit) only destroys this
     * Activity: audio_service keeps the Flutter engine cached so music can
     * play on. Without music that left the next open on the old Home screen —
     * no splash, no `main()`. So when the Activity is really finishing (not a
     * rotation) and Dart says no music session exists, the engine is released
     * and the next open is a true cold start.
     */
    override fun onDestroy() {
        val closing = isFinishing && !isChangingConfigurations
        val ask = engineChannel
        super.onDestroy()
        if (!closing || ask == null) return
        ask.invokeMethod("canReleaseEngine", null, object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (result != true) return
                // Posted: never destroy the engine from inside its own reply.
                // disposeFlutterEngine() itself keeps the engine if a new
                // Activity has attached in the meantime.
                android.os.Handler(mainLooper).post {
                    AudioServicePlugin.disposeFlutterEngine()
                }
            }

            override fun error(code: String, message: String?, details: Any?) {}
            override fun notImplemented() {}
        })
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pip?.onPictureInPictureModeChanged(isInPictureInPictureMode)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Cosmetic only (splash hand-over). Some Android TV builds have a
        // broken / missing SplashScreen implementation; never let that kill
        // the launch.
        try {
            holdFirstDrawUntilFlutterFrame()
        } catch (t: Throwable) {
            Log.e(TAG, "holdFirstDrawUntilFlutterFrame failed", t)
        }
        try {
            handleIntent(intent)
        } catch (t: Throwable) {
            Log.e(TAG, "handleIntent failed", t)
        }
    }

    /// Builds one native bridge; a failure is logged and that feature is
    /// simply absent, instead of one plugin taking the whole app down at
    /// startup (seen on Android TV boxes missing phone services/sensors).
    private inline fun <T> safePlugin(name: String, create: () -> T): T? = try {
        create()
    } catch (t: Throwable) {
        Log.e(TAG, "Failed to start $name", t)
        null
    }

    /**
     * Keeps the Android 12+ system splash up until Flutter has drawn.
     *
     * The system removes its splash on this window's first draw. A
     * FlutterActivity delays that draw until Flutter's first frame, but this
     * is a FlutterFragmentActivity (audio_service needs it), which does not:
     * the window drew its plain background first, so the splash faded out to
     * an empty screen and the Flutter splash popped in a moment later — the
     * logo blinked off and on. Holding the draw makes the hand-over direct.
     *
     * Capped at a few seconds so a Flutter frame that never comes can never
     * leave the app stuck behind the splash.
     */
    private fun holdFirstDrawUntilFlutterFrame() {
        val content = findViewById<android.view.View>(android.R.id.content) ?: return
        val renderer = AudioServicePlugin.getFlutterEngine(this).renderer
        var ready = false

        val listener = object : io.flutter.embedding.engine.renderer.FlutterUiDisplayListener {
            override fun onFlutterUiDisplayed() {
                ready = true
                renderer.removeIsDisplayingFlutterUiListener(this)
                content.invalidate()
            }

            override fun onFlutterUiNoLongerDisplayed() {}
        }
        // The safety cap is scheduled before the draw is blocked, so nothing
        // failing in between can leave the window undrawn for good.
        android.os.Handler(mainLooper).postDelayed({
            if (!ready) {
                ready = true
                try {
                    renderer.removeIsDisplayingFlutterUiListener(listener)
                } catch (_: Throwable) {
                }
                content.invalidate()
            }
        }, 4000)

        renderer.addIsDisplayingFlutterUiListener(listener)

        content.viewTreeObserver.addOnPreDrawListener(
            object : android.view.ViewTreeObserver.OnPreDrawListener {
                override fun onPreDraw(): Boolean {
                    if (!ready) return false
                    content.viewTreeObserver.removeOnPreDrawListener(this)
                    return true
                }
            },
        )

        // Even then, Flutter's surface reaches the screen a frame or two after
        // the window's first draw, and the system's default exit fades the
        // splash over that still-empty window. Take the exit over: keep the
        // splash a beat longer, then drop it in one go — the frame below is
        // the same picture, so the swap does not show.
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
            try {
                splashScreen.setOnExitAnimationListener { splashView ->
                    // Posted on the main looper, not on splashView: a View's own
                    // post() only runs once it is attached, and when the splash
                    // view isn't (seen on a relaunch into a new task) the removal
                    // never ran — the system splash stayed over the app for good.
                    android.os.Handler(mainLooper).postDelayed({
                        try {
                            splashView.remove()
                        } catch (t: Throwable) {
                            Log.e(TAG, "splashView.remove failed", t)
                        }
                    }, 250)
                }
            } catch (t: Throwable) {
                Log.e(TAG, "setOnExitAnimationListener failed", t)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // Same guard as onCreate: a misbehaving content provider must not
        // take the app down.
        try {
            handleIntent(intent)
        } catch (t: Throwable) {
            Log.e(TAG, "handleIntent failed", t)
        }
    }

    /// Openable content:// uris expose their real filename via
    /// OpenableColumns.DISPLAY_NAME; file:// uris just use the path segment.
    private fun queryDisplayName(uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment

        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0 && cursor.moveToFirst()) cursor.getString(idx) else null
                }
        } catch (_: Exception) {
            null
        }
    }

    private fun handleIntent(intent: Intent?) {
        Log.d("VidnexaIntent", "handleIntent: action=${intent?.action} data=${intent?.data} type=${intent?.type}")
        // A tap on one of our home-screen widgets (see HomeWidgetsPlugin).
        if (HomeWidgetsPlugin.onIntent(intent)) return
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return

        // Persist read access so the uri stays valid after the sending app dies.
        try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
        } catch (_: SecurityException) {
            // Not a persistable grant (plain file:// or one-shot share) — fine.
        }

        openedVideoUri = uri.toString()
        openedMimeType = intent.type ?: contentResolver.getType(uri)
        openedDisplayName = queryDisplayName(uri)
        consumed = false

        channel?.invokeMethod(
            "newVideoIntent",
            mapOf(
                "uri" to openedVideoUri,
                "mimeType" to openedMimeType,
                "name" to openedDisplayName,
            ),
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        audioEffects = safePlugin("AudioEffectsPlugin") { AudioEffectsPlugin(applicationContext, messenger) }
        mediaSize = safePlugin("MediaSizePlugin") { MediaSizePlugin(applicationContext, messenger) }
        mediaStore = safePlugin("MediaStorePlugin") { MediaStorePlugin(applicationContext, messenger) }
        // Kids Mode screen pinning (startLockTask) needs the Activity.
        kidsLock = safePlugin("KidsLockPlugin") { KidsLockPlugin(this, messenger) }
        // Which earphone is connected, for per-device Audio sync.
        audioRoute = safePlugin("AudioRoutePlugin") { AudioRoutePlugin(applicationContext, messenger) }
        // Skip Intro: audio fingerprints of Series Mode episodes.
        intro = safePlugin("IntroPlugin") { IntroPlugin(applicationContext, messenger) }
        // Android TV: isTv, storage volumes / USB drives.
        tv = safePlugin("TvPlugin") { TvPlugin(applicationContext, messenger) }
        mediaTools = safePlugin("MediaToolsPlugin") { MediaToolsPlugin(applicationContext, messenger) }
        ringtone = safePlugin("RingtonePlugin") { RingtonePlugin(applicationContext, messenger) }
        airGesture = safePlugin("AirGesturePlugin") { AirGesturePlugin(applicationContext, messenger) }
        pip = safePlugin("PipController") { PipController(this, messenger) }
        homeWidgets = safePlugin("HomeWidgetsPlugin") { HomeWidgetsPlugin(applicationContext, messenger) }

        themeSystem = safePlugin("ThemeSystemPlugin") { ThemeSystemPlugin(applicationContext, messenger) }
        engineChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vidnexa/engine")

        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "getVideoPath" -> {
                            // Deliver once; a second call (e.g. after rotation) returns null
                            // so the player is not pushed onto the stack twice.
                            Log.d("VidnexaIntent", "getVideoPath called: consumed=$consumed openedVideoUri=$openedVideoUri")
                            if (consumed || openedVideoUri == null) {
                                result.success(null)
                            } else {
                                consumed = true
                                result.success(
                                    mapOf(
                                        "uri" to openedVideoUri,
                                        "mimeType" to openedMimeType,
                                        "name" to openedDisplayName,
                                    ),
                                )
                            }
                        }
                        else -> result.notImplemented()
                    }
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // Release every AudioEffect BEFORE the engine goes away — native effect
        // handles that outlive the isolate make the next attach fail.
        audioEffects?.dispose()
        audioEffects = null
        mediaSize?.dispose()
        mediaSize = null
        mediaStore?.dispose()
        mediaStore = null
        mediaTools?.dispose()
        mediaTools = null
        kidsLock?.dispose()
        kidsLock = null
        audioRoute?.dispose()
        audioRoute = null
        intro?.dispose()
        intro = null
        tv?.dispose()
        tv = null
        ringtone?.dispose()
        ringtone = null
        airGesture?.dispose()
        airGesture = null
        pip?.dispose()
        pip = null
        themeSystem?.dispose()
        themeSystem = null
        homeWidgets?.dispose()
        homeWidgets = null
        channel?.setMethodCallHandler(null)
        channel = null
        // onDestroy must not ask an engine that is already being torn down.
        engineChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}