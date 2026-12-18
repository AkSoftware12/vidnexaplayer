package com.vidnexa.videoplayer

import android.content.Context
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Themes feature helpers, no permissions needed:
 *  - "clock": elapsedRealtime (not changed by the user's clock), the boot
 *    count (to notice a reboot) and the wall clock — so a 24-hour theme
 *    unlock cannot be stretched by setting the phone's time back.
 *  - "powerSave": battery saver on/off, to pause theme background effects.
 */
class ThemeSystemPlugin(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        const val CHANNEL = "com.vidnexa.videoplayer/theme_system"
    }

    private var channel: MethodChannel? = MethodChannel(messenger, CHANNEL).apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "clock" -> result.success(
                    mapOf(
                        "elapsed" to SystemClock.elapsedRealtime(),
                        "boot" to bootCount(),
                        "wall" to System.currentTimeMillis(),
                    ),
                )
                "powerSave" -> result.success(powerSave())
                else -> result.notImplemented()
            }
        }
    }

    /** Settings.Global.BOOT_COUNT is API 24+ (= minSdk); -1 if unreadable. */
    private fun bootCount(): Int = try {
        Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT)
    } catch (_: Throwable) {
        -1
    }

    private fun powerSave(): Boolean = try {
        (context.getSystemService(Context.POWER_SERVICE) as? PowerManager)?.isPowerSaveMode == true
    } catch (_: Throwable) {
        false
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
