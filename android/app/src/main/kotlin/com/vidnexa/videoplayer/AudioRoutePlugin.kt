package com.vidnexa.videoplayer

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/**
 * The current audio output, for remembering Audio sync per earphone:
 * {kind: bluetooth|ble|wired|usb|speaker, name: productName}. Sent on
 * listen and whenever a device is added or removed. productName comes from
 * the audio framework, so no BLUETOOTH_CONNECT permission is needed.
 */
class AudioRoutePlugin(context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var channel: EventChannel? = EventChannel(messenger, "com.vidnexa.videoplayer/audio_route").apply {
        setStreamHandler(this@AudioRoutePlugin)
    }

    private val callback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>?) = push()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>?) = push()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        try {
            audio?.registerAudioDeviceCallback(callback, main)
        } catch (_: Throwable) {
        }
        push()
    }

    override fun onCancel(arguments: Any?) {
        try {
            audio?.unregisterAudioDeviceCallback(callback)
        } catch (_: Throwable) {
        }
        sink = null
    }

    private fun push() {
        val out = sink ?: return
        out.success(current())
    }

    /** Bluetooth > USB > wired > speaker, as several can be listed at once. */
    private fun current(): Map<String, String> {
        val devices = try {
            audio?.getDevices(AudioManager.GET_DEVICES_OUTPUTS) ?: emptyArray()
        } catch (_: Throwable) {
            emptyArray()
        }
        var best: Pair<Int, AudioDeviceInfo>? = null
        for (d in devices) {
            val rank = when {
                d.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> 4
                Build.VERSION.SDK_INT >= 31 && (d.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    d.type == AudioDeviceInfo.TYPE_BLE_SPEAKER) -> 4
                d.type == AudioDeviceInfo.TYPE_USB_HEADSET || d.type == AudioDeviceInfo.TYPE_USB_DEVICE -> 3
                d.type == AudioDeviceInfo.TYPE_WIRED_HEADSET || d.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> 2
                else -> 0
            }
            if (rank > 0 && (best == null || rank > best.first)) best = rank to d
        }
        val d = best?.second ?: return mapOf("kind" to "speaker", "name" to "")
        val kind = when {
            d.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "bluetooth"
            Build.VERSION.SDK_INT >= 31 && (d.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                d.type == AudioDeviceInfo.TYPE_BLE_SPEAKER) -> "ble"
            d.type == AudioDeviceInfo.TYPE_USB_HEADSET || d.type == AudioDeviceInfo.TYPE_USB_DEVICE -> "usb"
            else -> "wired"
        }
        return mapOf("kind" to kind, "name" to (d.productName?.toString() ?: ""))
    }

    fun dispose() {
        onCancel(null)
        channel?.setStreamHandler(null)
        channel = null
    }
}
