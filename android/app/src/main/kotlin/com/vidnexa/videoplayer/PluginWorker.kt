package com.vidnexa.videoplayer

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * One shared pool for the method-channel plugins' blocking work.
 *
 * Method-channel handlers run on the main thread, so a MediaStore cursor, a
 * thumbnail decode or an MD5 over a 2 GB video inside one froze every frame
 * until it returned — the stutter while scrolling a folder, and on a big
 * enough file an ANR. Each call now runs here and its reply is posted back to
 * the main looper, which is the only thread a `MethodChannel.Result` may be
 * answered on.
 *
 * Four threads: enough that a long hash does not hold up thumbnails for the
 * grid that is scrolling at the same time, few enough that a fast fling
 * cannot start dozens of concurrent decodes.
 */
object PluginWorker {
    private const val TAG = "PluginWorker"

    private val counter = AtomicInteger()
    private val main = Handler(Looper.getMainLooper())

    private val pool: ExecutorService = Executors.newFixedThreadPool(4) { task ->
        Thread(task, "vidnexa-plugin-${counter.incrementAndGet()}").apply {
            // Below the UI thread, so background work never competes with frames.
            priority = Thread.NORM_PRIORITY - 1
            isDaemon = true
        }
    }

    /**
     * Runs [work] off the main thread and answers [result] with its value, or
     * with an error carrying [errorCode] if it throws.
     */
    fun run(result: MethodChannel.Result, errorCode: String, work: () -> Any?) {
        pool.execute {
            val outcome = try {
                Result.success(work())
            } catch (t: Throwable) {
                Log.e(TAG, "$errorCode failed", t)
                Result.failure(t)
            }
            main.post {
                // The engine may have gone away while the work ran; a reply to a
                // detached channel throws, and there is no one left to tell.
                try {
                    outcome.fold(
                        onSuccess = { result.success(it) },
                        onFailure = { result.error(errorCode, it.message, null) },
                    )
                } catch (t: Throwable) {
                    Log.w(TAG, "Dropped reply for $errorCode", t)
                }
            }
        }
    }
}
