package com.vidnexa.videoplayer

import android.app.UiModeManager
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.storage.StorageManager
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Android TV support: "is this a TV", the storage volumes (TV storage and
 * every USB drive), their video folders from MediaStore, and pendrive
 * mounted / removed events. Nothing here is used on a phone.
 */
class TvPlugin(private val context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private companion object {
        /** Volume token used below API 29: `path:` + the drive's mount root. */
        const val LEGACY_PREFIX = "path:"
    }

    private val library = TvLibrary(context)

    private var methods: MethodChannel? = MethodChannel(messenger, "com.vidnexa.videoplayer/tv").apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "isTv" -> result.success(try { isTv() } catch (_: Throwable) { false })
                "volumes" -> PluginWorker.run(result, "volumes_failed") { volumes() }
                "folders" -> PluginWorker.run(result, "folders_failed") { folders(call.argument<String>("volume")!!) }
                "videos" -> PluginWorker.run(result, "videos_failed") {
                    videos(call.argument<String>("volume")!!, call.argument<String>("bucket"))
                }
                // MediaStore + a walk of every USB drive, merged. See TvLibrary.
                "library" -> PluginWorker.run(result, "library_failed") { library.library() }
                "thumb" -> PluginWorker.run(result, "thumb_failed") {
                    library.thumbnail(
                        uri = call.argument<String>("uri") ?: "",
                        path = call.argument<String>("path") ?: "",
                        audio = call.argument<Boolean>("audio") ?: false,
                        width = call.argument<Int>("width") ?: 480,
                        height = call.argument<Int>("height") ?: 270,
                    )
                }
                else -> result.notImplemented()
            }
        }
    }
    private var events: EventChannel? = EventChannel(messenger, "com.vidnexa.videoplayer/tv/storage").apply {
        setStreamHandler(this@TvPlugin)
    }
    private var receiver: BroadcastReceiver? = null

    private fun isTv(): Boolean {
        val ui = context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        if (ui?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) return true
        return try {
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * [{volume, name, removable}] — volume is the MediaStore volume name (API
     * 29+), or `path:<mount root>` below that.
     *
     * Before Android 10 MediaStore has a single "external" volume for every
     * drive: names like `external_primary` or a drive's uuid are rejected,
     * which left the TV storage screen empty on Android 9 boxes. There each
     * drive is told apart by its mount root and the `_data` path prefix.
     */
    private fun volumes(): List<Map<String, Any?>> {
        val sm = context.getSystemService(Context.STORAGE_SERVICE) as? StorageManager
            ?: return emptyList()
        if (Build.VERSION.SDK_INT < 29) return legacyVolumes(sm)
        return sm.storageVolumes.mapNotNull { v ->
            if (v.state != android.os.Environment.MEDIA_MOUNTED) return@mapNotNull null
            val name = if (Build.VERSION.SDK_INT >= 30) v.mediaStoreVolumeName
            else if (v.isPrimary) MediaStore.VOLUME_EXTERNAL_PRIMARY else v.uuid?.lowercase()
            mapOf(
                "volume" to name,
                "name" to v.getDescription(context),
                "removable" to v.isRemovable,
                "count" to (name?.let { countVideos(it) } ?: 0),
            )
        }
    }

    /** API 24–28: one entry per mounted drive, found from its app-files dir. */
    private fun legacyVolumes(sm: StorageManager): List<Map<String, Any?>> {
        val seen = HashSet<String>()
        return context.getExternalFilesDirs(null).filterNotNull().mapNotNull { dir ->
            val root = dir.absolutePath.substringBefore("/Android/", "")
            if (root.isEmpty() || !seen.add(root)) return@mapNotNull null
            val v = try {
                sm.getStorageVolume(java.io.File(root))
            } catch (_: Throwable) {
                null
            } ?: return@mapNotNull null
            if (v.state != android.os.Environment.MEDIA_MOUNTED) return@mapNotNull null
            val name = "$LEGACY_PREFIX$root"
            mapOf(
                "volume" to name,
                "name" to v.getDescription(context),
                "removable" to v.isRemovable,
                "count" to countVideos(name),
            )
        }
    }

    /** Collection uri plus the selection that keeps rows on [volume]. */
    private class Target(val uri: android.net.Uri, val selection: String?, val args: Array<String>?)

    private fun target(volume: String, bucket: String? = null): Target {
        val clauses = ArrayList<String>()
        val args = ArrayList<String>()
        val uri = if (volume.startsWith(LEGACY_PREFIX)) {
            @Suppress("DEPRECATION")
            clauses.add("${MediaStore.Video.Media.DATA} LIKE ?")
            args.add(volume.removePrefix(LEGACY_PREFIX).trimEnd('/') + "/%")
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Video.Media.getContentUri(volume)
        }
        if (bucket != null) {
            clauses.add("${MediaStore.Video.Media.BUCKET_ID} = ?")
            args.add(bucket)
        }
        return Target(
            uri,
            if (clauses.isEmpty()) null else clauses.joinToString(" AND "),
            if (args.isEmpty()) null else args.toTypedArray(),
        )
    }

    /**
     * Counted from the very query the folder list uses, so a drive card can
     * never say "0 videos" while opening it lists some (seen on a Mi TV).
     * Failures are logged instead of silently becoming 0.
     */
    private fun countVideos(volume: String): Int = try {
        folders(volume).sumOf { (it["count"] as? Int) ?: 0 }
    } catch (t: Throwable) {
        android.util.Log.w("TvPlugin", "countVideos($volume) failed", t)
        0
    }

    /** [{bucket, name, count}] of folders holding videos on [volume]. */
    private fun folders(volume: String): List<Map<String, Any?>> {
        val out = LinkedHashMap<String, MutableMap<String, Any?>>()
        val t = target(volume)
        context.contentResolver.query(
            t.uri,
            arrayOf(MediaStore.Video.Media.BUCKET_ID, MediaStore.Video.Media.BUCKET_DISPLAY_NAME),
            t.selection, t.args, "${MediaStore.Video.Media.BUCKET_DISPLAY_NAME} ASC",
        )?.use { c ->
            while (c.moveToNext()) {
                val id = c.getString(0) ?: continue
                val m = out.getOrPut(id) { mutableMapOf("bucket" to id, "name" to (c.getString(1) ?: "—"), "count" to 0) }
                m["count"] = (m["count"] as Int) + 1
            }
        }
        return out.values.toList()
    }

    /** [{id, title, uri, durationMs}] on [volume], in [bucket] if given. */
    private fun videos(volume: String, bucket: String?): List<Map<String, Any?>> {
        val list = ArrayList<Map<String, Any?>>()
        val t = target(volume, bucket)
        val uri = t.uri
        context.contentResolver.query(
            uri,
            arrayOf(MediaStore.Video.Media._ID, MediaStore.Video.Media.DISPLAY_NAME, MediaStore.Video.Media.DURATION),
            t.selection,
            t.args,
            "${MediaStore.Video.Media.DATE_ADDED} DESC",
        )?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                list.add(
                    mapOf(
                        "id" to id.toString(),
                        "title" to (c.getString(1) ?: ""),
                        "uri" to ContentUris.withAppendedId(uri, id).toString(),
                        "durationMs" to c.getLong(2),
                    ),
                )
            }
        }
        return list
    }

    // Pendrive in / out: {event: "mounted"|"removed"}. Dart then re-reads
    // the volumes for names and counts.
    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
        // A second listen without a cancel would otherwise leak the first.
        onCancel(null)
        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                val ev = if (i.action == Intent.ACTION_MEDIA_MOUNTED) "mounted" else "removed"
                sink?.success(mapOf("event" to ev))
            }
        }
        val f = IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED)
            addAction(Intent.ACTION_MEDIA_EJECT)
            addAction(Intent.ACTION_MEDIA_REMOVED)
            addAction(Intent.ACTION_MEDIA_UNMOUNTED)
            addDataScheme("file")
        }
        receiver = r
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(r, f, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(r, f)
        }
    }

    override fun onCancel(arguments: Any?) {
        receiver?.let { try { context.unregisterReceiver(it) } catch (_: Throwable) {} }
        receiver = null
    }

    fun dispose() {
        onCancel(null)
        methods?.setMethodCallHandler(null)
        methods = null
        events?.setStreamHandler(null)
        events = null
    }
}
