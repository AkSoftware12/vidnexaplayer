package com.vidnexa.videoplayer

import android.app.Activity
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Kids Mode's optional screen pinning: Android's own lock-task mode. On a
 * normal (non-managed) phone this is "screen pinning": the system shows its
 * own confirmation, and the parent unpins with Back + Overview (and their
 * screen lock). No permission is needed.
 */
class KidsLockPlugin(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.vidnexa.videoplayer/kids_lock").apply {
        setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> { activity.startLockTask(); result.success(true) }
                    "stop" -> { activity.stopLockTask(); result.success(true) }
                    else -> result.notImplemented()
                }
            } catch (t: Throwable) {
                // stopLockTask when not pinned throws on some versions.
                Log.w("KidsLock", "lock task ${call.method} failed", t)
                result.success(false)
            }
        }
    }

    fun dispose() = channel.setMethodCallHandler(null)
}
