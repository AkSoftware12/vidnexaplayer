package com.vidnexa.videoplayer

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.AudioFormat as PlatformAudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaScannerConnection
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.roundToInt

/**
 * The ringtone cutter: a waveform to drag the handles over, the cut itself
 * (fade in / out and a volume change, on Media3 Transformer like the clip
 * tool), saving into Music/Vidnexa/Ringtones, and setting the saved file as
 * the ringtone, notification sound or alarm.
 *
 * Setting a default sound needs "Modify system settings" (WRITE_SETTINGS), a
 * special access the user grants on a system screen — asked for only when
 * one of those three buttons is tapped. Saving never needs it.
 */
class RingtonePlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    companion object {
        const val CHANNEL = "com.vidnexa.videoplayer/ringtone"
        private const val TAG = "Ringtone"
        private const val FOLDER = "Vidnexa/Ringtones"
    }

    private var transformer: Transformer? = null

    private var channel: MethodChannel? = MethodChannel(messenger, CHANNEL).apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "waveform" -> PluginWorker.run(result, "waveform_failed") {
                    waveform(
                        call.argument<String>("path")!!,
                        call.argument<Int>("buckets") ?: 400,
                    )
                }
                "cut" -> cut(call.arguments as Map<*, *>, result)
                "save" -> PluginWorker.run(result, "save_failed") {
                    save(call.argument<String>("path")!!, call.argument<String>("name")!!)
                }
                "canWriteSettings" -> result.success(canWriteSettings())
                "requestWriteSettings" -> {
                    // Many Android TV builds have no "Modify system settings"
                    // screen; false lets Dart tell the user instead of failing.
                    val opened = try {
                        requestWriteSettings()
                        true
                    } catch (t: Throwable) {
                        Log.w(TAG, "No write-settings screen", t)
                        false
                    }
                    result.success(opened)
                }
                "setAs" -> {
                    try {
                        result.success(
                            setAs(call.argument<String>("uri")!!, call.argument<String>("kind")!!),
                        )
                    } catch (t: Throwable) {
                        Log.e(TAG, "setAs failed", t)
                        result.error("set_failed", t.message, null)
                    }
                }
                "exists" -> result.success(exists(call.argument<String>("uri")!!))
                else -> result.notImplemented()
            }
        }
    }

    // -------------------------------------------------------------- waveform

    /**
     * Peak level (0..1) of [buckets] equal slices of the file's first audio
     * track, plus its length. Short files (songs) are decoded whole; a long
     * one (a film) is sampled with a seek per slice, which stays quick at the
     * cost of some detail nobody can see at this width anyway.
     */
    private fun waveform(path: String, buckets: Int): Map<String, Any> {
        val n = buckets.coerceIn(50, 2000)
        val peaks = DoubleArray(n)
        val ex = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            ex.setDataSource(path)
            var track = -1
            var format: MediaFormat? = null
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                if (f.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    track = i
                    format = f
                    break
                }
            }
            if (track < 0 || format == null) throw IllegalStateException("no_audio")
            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION)
            } else 0L
            if (durationUs <= 0L) throw IllegalStateException("no_duration")

            ex.selectTrack(track)
            val mime = format.getString(MediaFormat.KEY_MIME)!!
            val c = MediaCodec.createDecoderByType(mime)
            codec = c
            c.configure(format, null, null, 0)
            c.start()

            val usPerBucket = (durationUs / n).coerceAtLeast(1L)
            val sampled = durationUs > 20L * 60 * 1_000_000 // > 20 min
            if (sampled) {
                for (b in 0 until n) {
                    ex.seekTo(b * usPerBucket, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                    c.flush()
                    decode(c, ex, maxOutputs = 2) { buf, isFloat, _ ->
                        peaks[b] = maxOf(peaks[b], peakOf(buf, isFloat))
                    }
                }
            } else {
                decode(c, ex, maxOutputs = Int.MAX_VALUE) { buf, isFloat, timeUs ->
                    val b = (timeUs / usPerBucket).toInt().coerceIn(0, n - 1)
                    peaks[b] = maxOf(peaks[b], peakOf(buf, isFloat))
                }
            }

            val max = peaks.maxOrNull() ?: 0.0
            if (max > 0) for (i in peaks.indices) peaks[i] = peaks[i] / max
            return mapOf("durationMs" to durationUs / 1000, "peaks" to peaks)
        } finally {
            try { codec?.stop() } catch (_: Throwable) {}
            try { codec?.release() } catch (_: Throwable) {}
            ex.release()
        }
    }

    /** Feeds [ex] into [c] until end of stream or [maxOutputs] PCM buffers. */
    private fun decode(
        c: MediaCodec,
        ex: MediaExtractor,
        maxOutputs: Int,
        onPcm: (ByteBuffer, Boolean, Long) -> Unit,
    ) {
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var outputs = 0
        var idle = 0
        var isFloat = false
        while (outputs < maxOutputs && idle < 200) {
            if (!inputDone) {
                val inIndex = c.dequeueInputBuffer(5_000)
                if (inIndex >= 0) {
                    val inBuf = c.getInputBuffer(inIndex)!!
                    val size = ex.readSampleData(inBuf, 0)
                    if (size < 0) {
                        c.queueInputBuffer(inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        c.queueInputBuffer(inIndex, 0, size, ex.sampleTime, 0)
                        ex.advance()
                    }
                }
            }
            val outIndex = c.dequeueOutputBuffer(info, 5_000)
            when {
                outIndex >= 0 -> {
                    idle = 0
                    val out = c.getOutputBuffer(outIndex)
                    if (out != null && info.size > 0) {
                        out.position(info.offset)
                        out.limit(info.offset + info.size)
                        onPcm(out.slice().order(ByteOrder.nativeOrder()), isFloat, info.presentationTimeUs)
                        outputs++
                    }
                    c.releaseOutputBuffer(outIndex, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
                outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    val f = c.outputFormat
                    isFloat = Build.VERSION.SDK_INT >= 24 &&
                        f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        f.getInteger(MediaFormat.KEY_PCM_ENCODING) == PlatformAudioFormat.ENCODING_PCM_FLOAT
                }
                else -> idle++
            }
        }
    }

    /**
     * Loudness (RMS) of one PCM buffer, reading every 4th sample. RMS rather
     * than peak: modern masters hit the ceiling almost everywhere, so peaks
     * draw a flat wall, while RMS still shows verses, drops and pauses.
     */
    private fun peakOf(buf: ByteBuffer, isFloat: Boolean): Double {
        var sum = 0.0
        var n = 0
        if (isFloat) {
            val fb = buf.asFloatBuffer()
            var i = 0
            while (i < fb.limit()) {
                val v = fb.get(i).toDouble()
                sum += v * v
                n++
                i += 4
            }
        } else {
            val sb = buf.asShortBuffer()
            var i = 0
            while (i < sb.limit()) {
                val v = sb.get(i) / 32768.0
                sum += v * v
                n++
                i += 4
            }
        }
        return if (n == 0) 0.0 else kotlin.math.sqrt(sum / n)
    }

    // ------------------------------------------------------------------- cut

    /**
     * Writes startMs..endMs of `path` to `out` as AAC (.m4a), with
     * fadeInMs / fadeOutMs and gainDb applied. Android has no MP3 encoder.
     */
    private fun cut(args: Map<*, *>, result: MethodChannel.Result) {
        if (transformer != null) {
            result.error("busy", "A cut is already running", null)
            return
        }
        try {
            val path = args["path"] as String
            val out = args["out"] as String
            val startMs = (args["startMs"] as Number).toLong()
            val endMs = (args["endMs"] as Number).toLong()
            val fadeInMs = (args["fadeInMs"] as Number?)?.toLong() ?: 0L
            val fadeOutMs = (args["fadeOutMs"] as Number?)?.toLong() ?: 0L
            val gainDb = (args["gainDb"] as Number?)?.toDouble() ?: 0.0
            if (endMs <= startMs) throw IllegalArgumentException("empty_range")

            File(out).parentFile?.mkdirs()
            File(out).delete()

            val item = MediaItem.Builder()
                .setUri(Uri.fromFile(File(path)))
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(startMs)
                        .setEndPositionMs(endMs)
                        .build(),
                )
                .build()

            val processors = mutableListOf<AudioProcessor>()
            if (fadeInMs > 0 || fadeOutMs > 0 || gainDb != 0.0) {
                processors.add(
                    FadeGainProcessor(
                        gain = 10.0.pow(gainDb / 20.0).toFloat(),
                        fadeInUs = fadeInMs * 1000,
                        fadeOutUs = fadeOutMs * 1000,
                        totalUs = (endMs - startMs) * 1000,
                    ),
                )
            }
            val edited = EditedMediaItem.Builder(item)
                .setRemoveVideo(true)
                .setEffects(Effects(processors, emptyList()))
                .build()

            val t = Transformer.Builder(context)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        transformer = null
                        result.success(out)
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException,
                    ) {
                        Log.e(TAG, "cut failed", exportException)
                        transformer = null
                        File(out).delete()
                        result.error("cut_failed", exportException.message, null)
                    }
                })
                .build()
            transformer = t
            t.start(edited, out)
        } catch (t: Throwable) {
            Log.e(TAG, "cut setup failed", t)
            transformer = null
            result.error("cut_failed", t.message, null)
        }
    }

    /** Volume change plus linear fade in / out over a clip of [totalUs]. */
    private class FadeGainProcessor(
        private val gain: Float,
        private val fadeInUs: Long,
        private val fadeOutUs: Long,
        private val totalUs: Long,
    ) : BaseAudioProcessor() {
        private var frames = 0L

        override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
            if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) {
                throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
            }
            return inputAudioFormat
        }

        override fun queueInput(inputBuffer: ByteBuffer) {
            val remaining = inputBuffer.remaining()
            if (remaining == 0) return
            val format = inputAudioFormat
            val channels = format.channelCount.coerceAtLeast(1)
            val rate = format.sampleRate.coerceAtLeast(1)
            val out = replaceOutputBuffer(remaining)
            while (inputBuffer.remaining() >= 2 * channels) {
                val tUs = frames * 1_000_000L / rate
                var g = gain
                if (fadeInUs > 0 && tUs < fadeInUs) g *= tUs.toFloat() / fadeInUs
                val left = totalUs - tUs
                if (fadeOutUs > 0 && left < fadeOutUs) g *= left.coerceAtLeast(0L).toFloat() / fadeOutUs
                for (ch in 0 until channels) {
                    val v = (inputBuffer.short * g).roundToInt().coerceIn(-32768, 32767)
                    out.putShort(v.toShort())
                }
                frames++
            }
            // An odd trailing byte (never expected) is passed through as is.
            while (inputBuffer.hasRemaining()) out.put(inputBuffer.get())
            out.flip()
        }

        override fun onFlush() {
            frames = 0
        }

        override fun onReset() {
            frames = 0
        }
    }

    // ------------------------------------------------------------------ save

    /**
     * Copies [path] into Music/Vidnexa/Ringtones as [name], marked as a
     * ringtone, notification and alarm sound so the system pickers list it
     * too. Returns {uri, path}.
     */
    private fun save(path: String, name: String): Map<String, String> {
        val src = File(path)
        val relative = "${Environment.DIRECTORY_MUSIC}/$FOLDER"
        if (Build.VERSION.SDK_INT >= 29) {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, name)
                put(MediaStore.Audio.Media.TITLE, name.substringBeforeLast('.'))
                put(MediaStore.Audio.Media.MIME_TYPE, "audio/mp4")
                put(MediaStore.Audio.Media.RELATIVE_PATH, relative)
                put(MediaStore.Audio.Media.IS_RINGTONE, 1)
                put(MediaStore.Audio.Media.IS_NOTIFICATION, 1)
                put(MediaStore.Audio.Media.IS_ALARM, 1)
                put(MediaStore.Audio.Media.IS_MUSIC, 0)
                put(MediaStore.Audio.Media.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore insert failed")
            resolver.openOutputStream(uri)!!.use { o -> FileInputStream(src).use { it.copyTo(o) } }
            values.clear()
            values.put(MediaStore.Audio.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            // MediaStore renames a duplicate ("x (1).m4a"); read back the real one.
            var realPath = "${Environment.getExternalStorageDirectory().absolutePath}/$relative/$name"
            var realName = name
            try {
                @Suppress("DEPRECATION")
                resolver.query(
                    uri,
                    arrayOf(MediaStore.MediaColumns.DATA, MediaStore.MediaColumns.DISPLAY_NAME),
                    null, null, null,
                )?.use { c ->
                    if (c.moveToFirst()) {
                        c.getString(0)?.let { realPath = it }
                        c.getString(1)?.let { realName = it }
                    }
                }
            } catch (t: Throwable) {
                Log.w(TAG, "path read-back failed", t)
            }
            return mapOf("uri" to uri.toString(), "path" to realPath, "name" to realName)
        }

        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC), FOLDER)
        dir.mkdirs()
        val dest = File(dir, name)
        src.copyTo(dest, overwrite = true)
        var scanned: Uri? = null
        val latch = CountDownLatch(1)
        MediaScannerConnection.scanFile(context, arrayOf(dest.absolutePath), arrayOf("audio/mp4")) { _, uri ->
            scanned = uri
            latch.countDown()
        }
        latch.await(10, TimeUnit.SECONDS)
        val uri = scanned ?: throw IllegalStateException("scan failed")
        try {
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.IS_RINGTONE, 1)
                put(MediaStore.Audio.Media.IS_NOTIFICATION, 1)
                put(MediaStore.Audio.Media.IS_ALARM, 1)
                put(MediaStore.Audio.Media.IS_MUSIC, 0)
            }
            context.contentResolver.update(uri, values, null, null)
        } catch (t: Throwable) {
            Log.w(TAG, "flag update failed", t)
        }
        return mapOf("uri" to uri.toString(), "path" to dest.absolutePath, "name" to name)
    }

    /** Whether a saved ringtone is still there (the user may have deleted it). */
    private fun exists(uri: String): Boolean = try {
        context.contentResolver.query(Uri.parse(uri), arrayOf(MediaStore.MediaColumns._ID), null, null, null)
            ?.use { it.moveToFirst() } ?: false
    } catch (_: Throwable) {
        false
    }

    // ------------------------------------------------------- default sounds

    private fun canWriteSettings(): Boolean =
        Build.VERSION.SDK_INT < 23 || Settings.System.canWrite(context)

    /** Opens the system "Modify system settings" screen for this app. */
    private fun requestWriteSettings() {
        val intent = Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS)
            .setData(Uri.parse("package:${context.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    /** kind: ringtone | notification | alarm. False when access is missing. */
    private fun setAs(uri: String, kind: String): Boolean {
        if (!canWriteSettings()) return false
        val type = when (kind) {
            "notification" -> RingtoneManager.TYPE_NOTIFICATION
            "alarm" -> RingtoneManager.TYPE_ALARM
            else -> RingtoneManager.TYPE_RINGTONE
        }
        RingtoneManager.setActualDefaultRingtoneUri(context, type, Uri.parse(uri))
        return true
    }

    fun dispose() {
        try { transformer?.cancel() } catch (_: Throwable) {}
        transformer = null
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
