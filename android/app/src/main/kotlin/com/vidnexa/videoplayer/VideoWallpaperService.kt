package com.vidnexa.videoplayer

import android.media.MediaPlayer
import android.service.wallpaper.WallpaperService
import android.util.Log
import android.view.SurfaceHolder
import java.io.File

/**
 * "Video Live Wallpaper": loops files/wallpaper/current.mp4 (made by the
 * app, no sound) on the wallpaper surface with Android's own MediaPlayer.
 * Center-cropped to fill the screen. Paused the moment the wallpaper is not
 * visible (an app on top, screen off), so it costs nothing in the
 * background.
 */
class VideoWallpaperService : WallpaperService() {
    override fun onCreateEngine(): Engine = VideoEngine()

    private inner class VideoEngine : Engine() {
        private var player: MediaPlayer? = null
        private var loadedStamp = 0L

        private val file get() = File(filesDir, "wallpaper/current.mp4")

        override fun onSurfaceCreated(holder: SurfaceHolder) {
            super.onSurfaceCreated(holder)
            start(holder)
        }

        private fun start(holder: SurfaceHolder) {
            release()
            val f = file
            if (!f.exists()) return
            try {
                loadedStamp = f.lastModified()
                player = MediaPlayer().apply {
                    setSurface(holder.surface)
                    setDataSource(f.absolutePath)
                    isLooping = true
                    setVolume(0f, 0f)
                    setOnPreparedListener {
                        // Fill the screen; the edges that don't fit are cut.
                        it.setVideoScalingMode(MediaPlayer.VIDEO_SCALING_MODE_SCALE_TO_FIT_WITH_CROPPING)
                        if (isVisible) it.start()
                    }
                    prepareAsync()
                }
            } catch (t: Throwable) {
                Log.w("VideoWallpaper", "start failed", t)
                release()
            }
        }

        override fun onVisibilityChanged(visible: Boolean) {
            super.onVisibilityChanged(visible)
            val p = player
            if (visible) {
                // A new clip was set while we were hidden: load it.
                if (file.lastModified() != loadedStamp) {
                    surfaceHolder?.let { start(it) }
                    return
                }
                try {
                    p?.start()
                } catch (_: Throwable) {
                }
            } else {
                try {
                    if (p?.isPlaying == true) p.pause()
                } catch (_: Throwable) {
                }
            }
        }

        override fun onSurfaceDestroyed(holder: SurfaceHolder) {
            release()
            super.onSurfaceDestroyed(holder)
        }

        override fun onDestroy() {
            release()
            super.onDestroy()
        }

        private fun release() {
            try {
                player?.release()
            } catch (_: Throwable) {
            }
            player = null
        }
    }
}
