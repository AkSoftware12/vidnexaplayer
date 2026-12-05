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
    private var methods: MethodChannel? = MethodChannel(messenger, "com.vidnexa.videoplayer/tv").apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "isTv" -> result.success(isTv())
                "volumes" -> PluginWorker.run(result, "volumes_failed") { volumes() }
                "folders" -> PluginWorker.run(result, "folders_failed") { folders(call.argument<String>("volume")!!) }
                "videos" -> PluginWorker.run(result, "videos_failed") {
                    videos(call.argument<String>("volume")!!, call.argument<String>("bucket"))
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
        val ui = context.getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        return ui.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }

    /** [{volume, name, removable}] — volume is the MediaStore volume name. */
    private fun volumes(): List<Map<String, Any?>> {
        val sm = context.getSystemService(Context.STORAGE_SERVICE) as StorageManager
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

    private fun videoUri(volume: String) = MediaStore.Video.Media.getContentUri(volume)

    private fun countVideos(volume: String): Int = try {
        context.contentResolver.query(videoUri(volume), arrayOf(MediaStore.Video.Media._ID), null, null, null)
            ?.use { it.count } ?: 0
    } catch (_: Throwable) {
        0
    }

    /** [{bucket, name, count}] of folders holding videos on [volume]. */
    private fun folders(volume: String): List<Map<String, Any?>> {
        val out = LinkedHashMap<String, MutableMap<String, Any?>>()
        context.contentResolver.query(
            videoUri(volume),
            arrayOf(MediaStore.Video.Media.BUCKET_ID, MediaStore.Video.Media.BUCKET_DISPLAY_NAME),
            null, null, "${MediaStore.Video.Media.BUCKET_DISPLAY_NAME} ASC",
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
        val uri = videoUri(volume)
        context.contentResolver.query(
            uri,
            arrayOf(MediaStore.Video.Media._ID, MediaStore.Video.Media.DISPLAY_NAME, MediaStore.Video.Media.DURATION),
            if (bucket != null) "${MediaStore.Video.Media.BUCKET_ID} = ?" else null,
            if (bucket != null) arrayOf(bucket) else null,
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
