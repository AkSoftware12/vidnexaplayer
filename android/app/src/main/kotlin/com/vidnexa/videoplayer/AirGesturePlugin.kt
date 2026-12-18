package com.vidnexa.videoplayer

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Air Gesture's sensors: the proximity sensor by the earpiece (a hand waved
 * over it) and the accelerometer (the phone laid face down).
 *
 * Sensors are registered only while Dart listens — that is, while the user
 * has Air Gesture on AND a player is open in the foreground — so there is no
 * background sensor use at all. Events are plain maps:
 *  - {type: "proximity", near: Boolean}
 *  - {type: "flip", faceDown: Boolean}
 * Turning those into "wave", "double wave", "hold" happens in Dart.
 */
class AirGesturePlugin(
    context: Context,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler, SensorEventListener {
    companion object {
        const val METHODS = "com.vidnexa.videoplayer/air_gesture"
        const val EVENTS = "com.vidnexa.videoplayer/air_gesture/events"
        const val MOTION = "com.vidnexa.videoplayer/air_gesture/motion"

        /** Gravity along -z beyond this, held for [FLIP_HOLD_MS], = face down. */
        private const val FACE_DOWN_Z = -7.5f
        private const val FACE_UP_Z = -3.0f
        private const val FLIP_HOLD_MS = 500L
    }

    // Null on some Android TV boxes, which have no sensor service at all;
    // then Air Gesture simply reports no sensors instead of killing startup.
    private val sensors: SensorManager? = try {
        context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    } catch (_: Throwable) {
        null
    }
    private val proximity: Sensor? = try {
        sensors?.getDefaultSensor(Sensor.TYPE_PROXIMITY)
    } catch (_: Throwable) {
        null
    }
    private val accelerometer: Sensor? = try {
        sensors?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    } catch (_: Throwable) {
        null
    }

    private var sink: EventChannel.EventSink? = null
    private var lastNear: Boolean? = null
    private var faceDown = false
    private var faceDownSince = 0L

    private var methods: MethodChannel? = MethodChannel(messenger, METHODS).apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "capabilities" -> result.success(
                    mapOf(
                        "proximity" to (proximity != null),
                        "accelerometer" to (accelerometer != null),
                    ),
                )
                else -> result.notImplemented()
            }
        }
    }

    private var events: EventChannel? = EventChannel(messenger, EVENTS).apply {
        setStreamHandler(this@AirGesturePlugin)
    }

    /**
     * Sleep Detect reuses this accelerometer: while a video plays it gets,
     * about once a second, the biggest change in acceleration (m/s²) since
     * the last report. SENSOR_DELAY_NORMAL, registered only while listened.
     */
    private val motion = object : EventChannel.StreamHandler, SensorEventListener {
        private var out: EventChannel.EventSink? = null
        private var last: FloatArray? = null
        private var peak = 0f
        private var sentAt = 0L

        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            out = events
            last = null
            peak = 0f
            sentAt = SystemClock.elapsedRealtime()
            accelerometer?.let { sensors?.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
        }

        override fun onCancel(arguments: Any?) {
            sensors?.unregisterListener(this)
            out = null
        }

        override fun onSensorChanged(event: SensorEvent) {
            val sink = out ?: return
            val v = event.values
            last?.let { p ->
                val dx = v[0] - p[0]
                val dy = v[1] - p[1]
                val dz = v[2] - p[2]
                val d = kotlin.math.sqrt(dx * dx + dy * dy + dz * dz)
                if (d > peak) peak = d
            }
            last = floatArrayOf(v[0], v[1], v[2])
            val now = SystemClock.elapsedRealtime()
            if (now - sentAt >= 1000) {
                sink.success(peak.toDouble())
                peak = 0f
                sentAt = now
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private var motionEvents: EventChannel? = EventChannel(messenger, MOTION).apply {
        setStreamHandler(motion)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        lastNear = null
        faceDown = false
        faceDownSince = 0L
        proximity?.let { sensors?.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
        accelerometer?.let { sensors?.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
    }

    override fun onCancel(arguments: Any?) {
        sensors?.unregisterListener(this)
        sink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        val out = sink ?: return
        when (event.sensor.type) {
            Sensor.TYPE_PROXIMITY -> {
                // Most sensors are binary (0 or maximumRange); a few report
                // centimetres. Anything under ~5 cm counts as covered.
                val max = event.sensor.maximumRange
                val near = event.values[0] < minOf(max, 5f)
                if (near != lastNear) {
                    lastNear = near
                    out.success(mapOf("type" to "proximity", "near" to near))
                }
            }
            Sensor.TYPE_ACCELEROMETER -> {
                val z = event.values[2]
                val now = SystemClock.elapsedRealtime()
                if (!faceDown) {
                    if (z < FACE_DOWN_Z) {
                        if (faceDownSince == 0L) faceDownSince = now
                        if (now - faceDownSince >= FLIP_HOLD_MS) {
                            faceDown = true
                            out.success(mapOf("type" to "flip", "faceDown" to true))
                        }
                    } else {
                        faceDownSince = 0L
                    }
                } else if (z > FACE_UP_Z) {
                    faceDown = false
                    faceDownSince = 0L
                    out.success(mapOf("type" to "flip", "faceDown" to false))
                }
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    fun dispose() {
        sensors?.unregisterListener(this)
        sensors?.unregisterListener(motion)
        motionEvents?.setStreamHandler(null)
        motionEvents = null
        sink = null
        events?.setStreamHandler(null)
        events = null
        methods?.setMethodCallHandler(null)
        methods = null
    }
}
