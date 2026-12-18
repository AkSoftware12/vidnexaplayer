package com.vidnexa.videoplayer

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.VideoEncoderSettings
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream

/**
 * The 4K player's "Save & Share" tools: video frames (clip timeline, GIF),
 * clip / audio export, media info, and saving audio to Music/Vidnexa.
 *
 * Export runs on Media3 Transformer, Android's own media-editing library
 * (hardware encoders, no bundled FFmpeg). Its version is pinned to the
 * media3 1.4.1 just_audio already uses: a newer Transformer would pull the
 * whole media3 graph forward and break just_audio's ExoPlayer calls at
 * runtime.
 *
 * Android has no MP3 encoder, so "audio" exports are AAC in an .m4a file.
 */
class MediaToolsPlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    companion object {
        const val CHANNEL = "com.vidnexa.videoplayer/media_tools"
        private const val TAG = "MediaTools"
    }

    private val main = Handler(Looper.getMainLooper())
    private var transformer: Transformer? = null
    private var progressPoll: Runnable? = null

    private var channel: MethodChannel? = MethodChannel(messenger, CHANNEL).apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "frames" -> PluginWorker.run(result, "frames_failed") {
                    frames(
                        call.argument<String>("path")!!,
                        (call.argument<Number>("startMs") ?: 0).toLong(),
                        (call.argument<Number>("endMs") ?: 0).toLong(),
                        call.argument<Int>("count") ?: 8,
                        call.argument<Int>("width") ?: 160,
                        call.argument<Boolean>("exact") ?: false,
                    )
                }
                "mediaInfo" -> PluginWorker.run(result, "media_info_failed") {
                    mediaInfo(call.argument<String>("path")!!)
                }
                "export" -> export(call.arguments as Map<*, *>, result)
                "slideshow" -> slideshow(call.arguments as Map<*, *>, result)
                "shareVideo" -> result.success(shareVideo(call.argument<String>("uri") ?: ""))
                "cancel" -> {
                    cancel()
                    result.success(null)
                }
                "saveAudio" -> PluginWorker.run(result, "save_audio_failed") {
                    saveAudio(
                        call.argument<String>("path")!!,
                        call.argument<String>("name")!!,
                    )
                }
                "saveVideo" -> PluginWorker.run(result, "save_video_failed") {
                    saveVideo(
                        call.argument<String>("path")!!,
                        call.argument<String>("dir")!!,
                        call.argument<String>("name")!!,
                    )
                }
                "saveImage" -> PluginWorker.run(result, "save_image_failed") {
                    saveImage(
                        call.argument<String>("path")!!,
                        call.argument<String>("dir")!!,
                        call.argument<String>("name")!!,
                    )
                }
                "setLiveWallpaper" -> result.success(setLiveWallpaper())
                "openFolder" -> {
                    result.success(openFolder(call.argument<String>("dir")!!))
                }
                else -> result.notImplemented()
            }
        }
    }

    // ---------------------------------------------------------------- frames

    /** [count] JPEG frames spread over startMs..endMs, [width] px wide. */
    private fun frames(
        path: String,
        startMs: Long,
        endMs: Long,
        count: Int,
        width: Int,
        exact: Boolean,
    ): List<ByteArray> {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            val duration = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
            val end = if (endMs <= 0 || endMs > duration) duration else endMs
            val start = startMs.coerceIn(0L, end)
            val n = count.coerceIn(1, 300)
            val step = if (n == 1) 0L else (end - start) / (n - 1).coerceAtLeast(1)
            // Exact frames for a GIF; the nearest keyframe is plenty (and much
            // faster) for a timeline strip.
            val option = if (exact) MediaMetadataRetriever.OPTION_CLOSEST
            else MediaMetadataRetriever.OPTION_CLOSEST_SYNC

            val out = ArrayList<ByteArray>(n)
            for (i in 0 until n) {
                val us = (start + step * i) * 1000
                val bmp = frameAt(r, us, option, width) ?: continue
                val bos = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.JPEG, 82, bos)
                bmp.recycle()
                out.add(bos.toByteArray())
            }
            return out
        } finally {
            r.release()
        }
    }

    private fun frameAt(r: MediaMetadataRetriever, us: Long, option: Int, width: Int): Bitmap? {
        val vw = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
        val vh = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
        val rot = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
        val (w0, h0) = if (rot == 90 || rot == 270) vh to vw else vw to vh
        val w = width.coerceAtLeast(16)
        val h = if (w0 > 0 && h0 > 0) (w.toLong() * h0 / w0).toInt().coerceAtLeast(16) else w * 9 / 16
        return if (Build.VERSION.SDK_INT >= 27) {
            r.getScaledFrameAtTime(us, option, w, h)
        } else {
            val full = r.getFrameAtTime(us, option) ?: return null
            val scaled = Bitmap.createScaledBitmap(full, w, h, true)
            if (scaled !== full) full.recycle()
            scaled
        }
    }

    // ------------------------------------------------------------ media info

    private fun mediaInfo(path: String): Map<String, Any?> {
        val info = HashMap<String, Any?>()
        val file = File(path)
        info["size"] = if (file.exists()) file.length() else null

        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            info["durationMs"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
            info["bitrate"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toLongOrNull()
            info["rotation"] = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()
            if (Build.VERSION.SDK_INT >= 28) {
                val frames = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT)?.toLongOrNull()
                val dur = info["durationMs"] as Long?
                if (frames != null && dur != null && dur > 0) info["fpsFromFrames"] = frames * 1000.0 / dur
            }
        } catch (t: Throwable) {
            Log.w(TAG, "retriever failed", t)
        } finally {
            r.release()
        }

        val ex = MediaExtractor()
        try {
            ex.setDataSource(path)
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/") && !info.containsKey("videoMime")) {
                    info["videoMime"] = mime
                    info["width"] = f.intOrNull(MediaFormat.KEY_WIDTH)
                    info["height"] = f.intOrNull(MediaFormat.KEY_HEIGHT)
                    info["fps"] = f.numberOrNull(MediaFormat.KEY_FRAME_RATE)
                    info["videoBitrate"] = f.intOrNull(MediaFormat.KEY_BIT_RATE)
                    info["colorTransfer"] = f.intOrNull(MediaFormat.KEY_COLOR_TRANSFER)
                } else if (mime.startsWith("audio/") && !info.containsKey("audioMime")) {
                    info["audioMime"] = mime
                    info["sampleRate"] = f.intOrNull(MediaFormat.KEY_SAMPLE_RATE)
                    info["channels"] = f.intOrNull(MediaFormat.KEY_CHANNEL_COUNT)
                    info["audioBitrate"] = f.intOrNull(MediaFormat.KEY_BIT_RATE)
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "extractor failed", t)
        } finally {
            ex.release()
        }
        return info
    }

    private fun MediaFormat.intOrNull(key: String): Int? =
        try { if (containsKey(key)) getInteger(key) else null } catch (_: Throwable) { null }

    /** Frame rate is stored as an int on some files and a float on others. */
    private fun MediaFormat.numberOrNull(key: String): Double? {
        if (!containsKey(key)) return null
        return try { getInteger(key).toDouble() } catch (_: Throwable) {
            try { getFloat(key).toDouble() } catch (_: Throwable) { null }
        }
    }

    // ---------------------------------------------------------------- export

    /**
     * Clip or audio export. Arguments: path, out, startMs, endMs, height
     * (null = keep), removeAudio, removeVideo. Progress (0..100) is sent back
     * as "progress" calls; the reply comes when the file is written.
     */
    private fun export(args: Map<*, *>, result: MethodChannel.Result) {
        if (transformer != null || preparing) {
            result.error("busy", "An export is already running", null)
            return
        }
        try {
            val path = args["path"] as String
            val out = args["out"] as String
            val startMs = (args["startMs"] as Number?)?.toLong() ?: 0L
            val endMs = (args["endMs"] as Number?)?.toLong()
            val height = (args["height"] as Number?)?.toInt()
            val removeAudio = args["removeAudio"] as Boolean? ?: false
            val removeVideo = args["removeVideo"] as Boolean? ?: false
            // Status Splitter / Compressor: cap the short side (portrait
            // videos stay portrait) and ask the encoder for a bitrate.
            val shortSide = (args["shortSide"] as Number?)?.toInt()
            val videoBitrate = (args["videoBitrate"] as Number?)?.toInt()

            File(out).parentFile?.mkdirs()
            File(out).delete()

            val clipping = MediaItem.ClippingConfiguration.Builder()
                .setStartPositionMs(startMs)
                .apply { if (endMs != null && endMs > startMs) setEndPositionMs(endMs) }
                .build()
            val item = MediaItem.Builder()
                .setUri(Uri.fromFile(File(path)))
                .setClippingConfiguration(clipping)
                .build()

            val fit = if (!removeVideo && shortSide != null) fitShortSide(path, shortSide) else null
            val videoEffects = when {
                removeVideo -> emptyList()
                fit != null -> listOf(
                    Presentation.createForWidthAndHeight(fit.first, fit.second, Presentation.LAYOUT_SCALE_TO_FIT)
                )
                height != null -> listOf(Presentation.createForHeight(height))
                else -> emptyList()
            }
            val edited = EditedMediaItem.Builder(item)
                .setRemoveAudio(removeAudio)
                .setRemoveVideo(removeVideo)
                .setEffects(Effects(emptyList(), videoEffects))
                .build()

            val t = Transformer.Builder(context)
                .apply {
                    if (removeVideo) setAudioMimeType(MimeTypes.AUDIO_AAC)
                    else setVideoMimeType(MimeTypes.VIDEO_H264)
                    if (!removeAudio) setAudioMimeType(MimeTypes.AUDIO_AAC)
                    if (!removeVideo && videoBitrate != null && videoBitrate > 0) {
                        setEncoderFactory(
                            DefaultEncoderFactory.Builder(context)
                                .setRequestedVideoEncoderSettings(
                                    VideoEncoderSettings.Builder()
                                        .setBitrate(videoBitrate)
                                        // Hardware encoders overshoot a VBR target
                                        // on small videos; CBR keeps the size close
                                        // to the estimate. (Unsupported → fallback.)
                                        .setBitrateMode(android.media.MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR)
                                        .build()
                                )
                                .build()
                        )
                    }
                }
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        finish()
                        result.success(out)
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException,
                    ) {
                        Log.e(TAG, "export failed", exportException)
                        finish()
                        File(out).delete()
                        result.error("export_failed", exportException.message, null)
                    }
                })
                .build()
            transformer = t
            t.start(edited, out)
            pollProgress(t)
        } catch (t: Throwable) {
            Log.e(TAG, "export setup failed", t)
            finish()
            result.error("export_failed", t.message, null)
        }
    }

    /**
     * Display size (rotation applied) scaled so the short side is at most
     * [maxShort]; null when the video is already that small. Even numbers,
     * as H.264 encoders need.
     */
    private fun fitShortSide(path: String, maxShort: Int): Pair<Int, Int>? {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            val vw = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: return null
            val vh = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: return null
            val rot = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val (w, h) = if (rot == 90 || rot == 270) vh to vw else vw to vh
            val short = minOf(w, h)
            if (short <= 0 || short <= maxShort) return null
            val scale = maxShort.toDouble() / short
            fun even(x: Double) = (Math.round(x / 2.0) * 2).toInt().coerceAtLeast(2)
            return even(w * scale) to even(h * scale)
        } catch (t: Throwable) {
            Log.w(TAG, "fitShortSide failed", t)
            return null
        } finally {
            r.release()
        }
    }

    private fun pollProgress(t: Transformer) {
        val holder = ProgressHolder()
        val poll = object : Runnable {
            override fun run() {
                if (transformer !== t) return
                if (t.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                    channel?.invokeMethod("progress", holder.progress)
                }
                main.postDelayed(this, 300)
            }
        }
        progressPoll = poll
        main.postDelayed(poll, 300)
    }

    private fun finish() {
        progressPoll?.let { main.removeCallbacks(it) }
        progressPoll = null
        transformer = null
    }

    private fun cancel() {
        prepareCancelled = true
        transformer?.cancel()
        finish()
        // Transformer.cancel() calls no listener: answer the waiting
        // slideshow call here so Dart is not left waiting.
        slideshowJob?.workDir?.deleteRecursively()
        slideshowJob = null
        val pending = slideshowResult
        slideshowResult = null
        try {
            pending?.error("cancelled", "Cancelled", null)
        } catch (_: Throwable) {
        }
    }

    // ------------------------------------------------------------- slideshow

    /** StatusVideoMaker is drawing the frames (before Transformer starts). */
    private var preparing = false

    @Volatile
    private var prepareCancelled = false
    private var slideshowJob: StatusVideoMaker.Job? = null
    private var slideshowResult: MethodChannel.Result? = null

    /**
     * Photo → Status video. Arguments: photos (paths), perPhotoMs, effect
     * (zoom / fade / slide), text, audio (path or content uri), audioStartMs,
     * out, videoBitrate. Same "progress" calls, cancel and one-job-at-a-time
     * rule as [export].
     */
    private fun slideshow(args: Map<*, *>, result: MethodChannel.Result) {
        if (transformer != null || preparing) {
            result.error("busy", "An export is already running", null)
            return
        }
        val out = args["out"] as? String
        if (out == null) {
            result.error("export_failed", "No output path", null)
            return
        }
        val bitrate = (args["videoBitrate"] as Number?)?.toInt()
        preparing = true
        prepareCancelled = false
        Thread({
            val job = try {
                StatusVideoMaker.prepare(context, args) { prepareCancelled }
            } catch (t: Throwable) {
                Log.e(TAG, "slideshow prepare failed", t)
                null
            }
            main.post {
                preparing = false
                if (job == null || prepareCancelled) {
                    job?.workDir?.deleteRecursively()
                    try {
                        result.error(if (prepareCancelled) "cancelled" else "export_failed", "Not made", null)
                    } catch (_: Throwable) {
                    }
                    return@post
                }
                startSlideshow(job, out, bitrate, result)
            }
        }, "vidnexa-status-video").start()
    }

    private fun startSlideshow(job: StatusVideoMaker.Job, out: String, bitrate: Int?, result: MethodChannel.Result) {
        try {
            File(out).parentFile?.mkdirs()
            File(out).delete()
            val t = Transformer.Builder(context)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .apply {
                    if (bitrate != null && bitrate > 0) {
                        setEncoderFactory(
                            DefaultEncoderFactory.Builder(context)
                                .setRequestedVideoEncoderSettings(
                                    VideoEncoderSettings.Builder().setBitrate(bitrate).build()
                                )
                                .build()
                        )
                    }
                }
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        finish()
                        job.workDir.deleteRecursively()
                        slideshowJob = null
                        val pending = slideshowResult ?: return
                        slideshowResult = null
                        pending.success(out)
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException,
                    ) {
                        Log.e(TAG, "slideshow failed", exportException)
                        finish()
                        job.workDir.deleteRecursively()
                        slideshowJob = null
                        File(out).delete()
                        val pending = slideshowResult ?: return
                        slideshowResult = null
                        pending.error("export_failed", exportException.message, null)
                    }
                })
                .build()
            transformer = t
            slideshowJob = job
            slideshowResult = result
            t.start(StatusVideoMaker.composition(job), out)
            pollProgress(t)
        } catch (t: Throwable) {
            Log.e(TAG, "slideshow setup failed", t)
            finish()
            job.workDir.deleteRecursively()
            slideshowJob = null
            slideshowResult = null
            result.error("export_failed", t.message, null)
        }
    }

    /**
     * Sends a saved video ([uri], a MediaStore content uri) straight to
     * WhatsApp, else WhatsApp Business. False when neither is installed or
     * the uri is a plain file (Android 9 and older), so Dart can fall back
     * to the share sheet.
     */
    private fun shareVideo(uri: String): Boolean {
        val u = Uri.parse(uri)
        if (u.scheme != "content") return false
        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            val i = android.content.Intent(android.content.Intent.ACTION_SEND)
                .setType("video/mp4")
                .putExtra(android.content.Intent.EXTRA_STREAM, u)
                .setPackage(pkg)
                .addFlags(
                    android.content.Intent.FLAG_ACTIVITY_NEW_TASK or
                        android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION
                )
            try {
                context.startActivity(i)
                return true
            } catch (_: Throwable) {
            }
        }
        return false
    }

    // ------------------------------------------------------------ save audio

    /** Copies [path] into Music/Vidnexa as [name]; returns where it went. */
    private fun saveAudio(path: String, name: String): String {
        val src = File(path)
        if (Build.VERSION.SDK_INT >= 29) {
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, name)
                put(MediaStore.Audio.Media.MIME_TYPE, "audio/mp4")
                put(MediaStore.Audio.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MUSIC}/Vidnexa")
                put(MediaStore.Audio.Media.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore insert failed")
            resolver.openOutputStream(uri)!!.use { o -> FileInputStream(src).use { it.copyTo(o) } }
            values.clear()
            values.put(MediaStore.Audio.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "${Environment.DIRECTORY_MUSIC}/Vidnexa/$name"
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC), "Vidnexa")
        dir.mkdirs()
        val dest = File(dir, name)
        src.copyTo(dest, overwrite = true)
        MediaScannerConnection.scanFile(context, arrayOf(dest.absolutePath), arrayOf("audio/mp4"), null)
        return dest.absolutePath
    }

    // ------------------------------------------------------------ save video

    /**
     * Copies [path] into Movies/[dir] (e.g. "Vidnexa/Status/My video") as
     * [name]. Returns the MediaStore id (for playing it in the app), the
     * content uri and a readable location.
     */
    private fun saveVideo(path: String, dir: String, name: String): Map<String, Any?> {
        val src = File(path)
        val rel = "${Environment.DIRECTORY_MOVIES}/$dir"
        if (Build.VERSION.SDK_INT >= 29) {
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, name)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, rel)
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore insert failed")
            try {
                resolver.openOutputStream(uri)!!.use { o -> FileInputStream(src).use { it.copyTo(o) } }
            } catch (t: Throwable) {
                resolver.delete(uri, null, null) // no half-written video left behind
                throw t
            }
            values.clear()
            values.put(MediaStore.Video.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return mapOf("id" to uri.lastPathSegment, "uri" to uri.toString(), "where" to "$rel/$name")
        }
        @Suppress("DEPRECATION")
        val folder = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES), dir)
        folder.mkdirs()
        val dest = File(folder, name)
        src.copyTo(dest, overwrite = true)
        MediaScannerConnection.scanFile(context, arrayOf(dest.absolutePath), arrayOf("video/mp4"), null)
        return mapOf("id" to null, "uri" to Uri.fromFile(dest).toString(), "where" to dest.absolutePath)
    }

    /** Copies a PNG at [path] into Pictures/[dir] as [name]. */
    private fun saveImage(path: String, dir: String, name: String): String {
        val src = File(path)
        val rel = "${Environment.DIRECTORY_PICTURES}/$dir"
        if (Build.VERSION.SDK_INT >= 29) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, rel)
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore insert failed")
            resolver.openOutputStream(uri)!!.use { o -> FileInputStream(src).use { it.copyTo(o) } }
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "$rel/$name"
        }
        @Suppress("DEPRECATION")
        val folder = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), dir)
        folder.mkdirs()
        val dest = File(folder, name)
        src.copyTo(dest, overwrite = true)
        MediaScannerConnection.scanFile(context, arrayOf(dest.absolutePath), arrayOf("image/png"), null)
        return dest.absolutePath
    }

    /**
     * Opens Movies/[dir] in the system Files app. Not every phone's file
     * manager accepts a folder link, so this returns false when none did.
     */
    private fun openFolder(dir: String): Boolean {
        val docId = "primary:${Environment.DIRECTORY_MOVIES}/$dir"
        val uri = android.provider.DocumentsContract.buildDocumentUri(
            "com.android.externalstorage.documents", docId,
        )
        val intents = listOf(
            android.content.Intent(android.content.Intent.ACTION_VIEW)
                .setDataAndType(uri, android.provider.DocumentsContract.Document.MIME_TYPE_DIR),
            android.content.Intent(android.content.Intent.ACTION_VIEW)
                .setDataAndType(uri, "resource/folder"),
        )
        for (i in intents) {
            i.addFlags(
                android.content.Intent.FLAG_ACTIVITY_NEW_TASK or
                    android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
            try {
                context.startActivity(i)
                return true
            } catch (_: Throwable) {
            }
        }
        return false
    }

    /**
     * Opens Android's preview of our VideoWallpaperService, where the user
     * confirms (and, on phones that offer it, picks home / lock screen).
     * Falls back to the general live wallpaper list. False when neither exists.
     */
    private fun setLiveWallpaper(): Boolean {
        val component = android.content.ComponentName(context, VideoWallpaperService::class.java)
        val intents = listOf(
            android.content.Intent(android.app.WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER)
                .putExtra(android.app.WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT, component),
            android.content.Intent(android.app.WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER),
        )
        for (i in intents) {
            i.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(i)
                return true
            } catch (_: Throwable) {
            }
        }
        return false
    }

    fun dispose() {
        cancel()
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
