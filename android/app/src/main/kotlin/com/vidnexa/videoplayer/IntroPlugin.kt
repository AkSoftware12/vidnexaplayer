package com.vidnexa.videoplayer

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.BatteryManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.cos

/**
 * Skip Intro's audio fingerprints. Decodes the first minutes of a video's
 * sound with MediaExtractor + MediaCodec, mixes to mono, brings it down to
 * 8 kHz, and for every 100 ms frame makes a 32-bit value from the energy
 * of 17 log-spaced bands (Goertzel): bit i says whether band i got louder
 * than band i+1 (16 bits) and whether it got louder than in the frame
 * before (16 bits) — the idea of Chromaprint, small enough to write here.
 * Matching happens in Dart. Runs on PluginWorker's background thread.
 */
class IntroPlugin(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        private const val RATE = 8000
        private const val FRAME = RATE / 10 // 100 ms
        private val BANDS = DoubleArray(17) { i -> 120.0 * Math.pow(3000.0 / 120.0, i / 16.0) }
    }

    private var channel: MethodChannel? = MethodChannel(messenger, "com.vidnexa.videoplayer/intro").apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "fingerprint" -> PluginWorker.run(result, "fingerprint_failed") {
                    fingerprint(call.argument<String>("path")!!, call.argument<Int>("seconds") ?: 300)
                }
                "battery" -> result.success(battery())
                else -> result.notImplemented()
            }
        }
    }

    /** {level: 0..100, charging: Boolean} — no permission needed. */
    private fun battery(): Map<String, Any> {
        val i: Intent? = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val status = i?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL
        return mapOf("level" to if (level < 0) 100 else level * 100 / scale, "charging" to charging)
    }

    private fun fingerprint(path: String, seconds: Int): IntArray {
        val pcm = decodeMono8k(path, seconds)
        val frames = pcm.size / FRAME
        val out = IntArray(frames)
        var prev = DoubleArray(BANDS.size)
        val e = DoubleArray(BANDS.size)
        for (f in 0 until frames) {
            val off = f * FRAME
            for (b in BANDS.indices) e[b] = goertzel(pcm, off, FRAME, BANDS[b])
            var v = 0
            for (b in 0 until 16) {
                if (e[b] > e[b + 1]) v = v or (1 shl b)
                if (e[b] > prev[b]) v = v or (1 shl (16 + b))
            }
            out[f] = v
            prev = e.copyOf()
        }
        return out
    }

    private fun goertzel(x: FloatArray, off: Int, n: Int, freq: Double): Double {
        val k = 2.0 * cos(2.0 * PI * freq / RATE)
        var s1 = 0.0
        var s2 = 0.0
        for (i in off until off + n) {
            val s = x[i] + k * s1 - s2
            s2 = s1
            s1 = s
        }
        return s1 * s1 + s2 * s2 - k * s1 * s2
    }

    /** First [seconds] of the first audio track as mono 8 kHz floats. */
    private fun decodeMono8k(path: String, seconds: Int): FloatArray {
        val ex = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            ex.setDataSource(path)
            var track = -1
            for (i in 0 until ex.trackCount) {
                if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    track = i
                    break
                }
            }
            if (track < 0) return FloatArray(0)
            ex.selectTrack(track)
            val fmt = ex.getTrackFormat(track)
            var rate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var ch = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            val c = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
            codec = c
            c.configure(fmt, null, null, 0)
            c.start()

            val limitUs = seconds * 1_000_000L
            val out = FloatArray(seconds * RATE + RATE)
            var n = 0
            // Box-filter decimation: average the input samples that fall
            // into each 1/8000 s slot.
            var acc = 0.0
            var accN = 0
            var slot = 0.0
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var done = false
            while (!done) {
                if (!inputDone) {
                    val ii = c.dequeueInputBuffer(10_000)
                    if (ii >= 0) {
                        val buf = c.getInputBuffer(ii)!!
                        val size = ex.readSampleData(buf, 0)
                        if (size < 0 || ex.sampleTime > limitUs) {
                            c.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            c.queueInputBuffer(ii, 0, size, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }
                val oi = c.dequeueOutputBuffer(info, 10_000)
                when {
                    oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val f = c.outputFormat
                        rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        ch = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                    oi >= 0 -> {
                        val buf = c.getOutputBuffer(oi)!!.order(ByteOrder.nativeOrder()).asShortBuffer()
                        val step = RATE.toDouble() / rate
                        while (buf.remaining() >= ch && n < out.size) {
                            var s = 0
                            for (k in 0 until ch) s += buf.get().toInt()
                            acc += s.toDouble() / ch / 32768.0
                            accN++
                            slot += step
                            if (slot >= 1.0) {
                                out[n++] = (acc / accN).toFloat()
                                acc = 0.0
                                accN = 0
                                slot -= 1.0
                            }
                        }
                        c.releaseOutputBuffer(oi, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0 || n >= out.size) done = true
                    }
                }
            }
            return out.copyOf(n)
        } finally {
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            codec?.release()
            ex.release()
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
