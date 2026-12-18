package com.vidnexa.videoplayer

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.media.ExifInterface
import android.net.Uri
import android.text.TextPaint
import android.text.TextUtils
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.MatrixTransformation
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.effect.RgbMatrix
import androidx.media3.effect.TextureOverlay
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import com.google.common.collect.ImmutableList
import java.io.File
import java.io.FileOutputStream
import kotlin.math.max
import kotlin.math.min

/**
 * "Photo → Status video" (Gallery → Tools): 2–20 photos and an optional song
 * become one 720×1280 (9:16) MP4 of at most 30 s, made by the same Media3
 * Transformer as the Compressor / Splitter (see MediaToolsPlugin.slideshow).
 *
 * Every photo is first drawn into its own 720×1280 frame — the photo whole,
 * on a blurred, darkened copy of itself — so any shape of photo fills the
 * portrait frame, EXIF rotation is applied and no huge camera image ever
 * reaches the GPU. Transformer then shows each frame for the chosen time
 * with the chosen motion (Zoom / Fade / Slide), the line of text on top,
 * and the song (looped if it is shorter) underneath.
 */
internal object StatusVideoMaker {
    const val WIDTH = 720
    const val HEIGHT = 1280

    class Job(
        val frames: List<File>,
        val perPhotoUs: Long,
        val effect: String,
        val text: Bitmap?,
        val audio: Uri?,
        val audioStartMs: Long,
        val workDir: File,
    )

    /** Draws the frames. Runs off the main thread; [cancelled] is polled. */
    fun prepare(context: Context, args: Map<*, *>, cancelled: () -> Boolean): Job? {
        val photos = (args["photos"] as? List<*>)?.filterIsInstance<String>().orEmpty()
        if (photos.size < 2) throw IllegalArgumentException("need at least 2 photos")
        val perPhotoMs = (args["perPhotoMs"] as? Number)?.toLong() ?: 3000L
        val effect = args["effect"] as? String ?: "zoom"
        val text = (args["text"] as? String)?.trim().orEmpty()
        val audio = (args["audio"] as? String)?.takeIf { it.isNotEmpty() }
        val audioStartMs = (args["audioStartMs"] as? Number)?.toLong() ?: 0L

        val dir = File(context.cacheDir, "status_video_frames")
        dir.deleteRecursively()
        dir.mkdirs()
        val frames = ArrayList<File>(photos.size)
        for ((i, path) in photos.withIndex()) {
            if (cancelled()) return null
            val frame = drawFrame(path) ?: continue
            val f = File(dir, "frame_$i.jpg")
            FileOutputStream(f).use { frame.compress(Bitmap.CompressFormat.JPEG, 90, it) }
            frame.recycle()
            frames.add(f)
        }
        if (frames.size < 2) throw IllegalStateException("photos could not be read")
        return Job(
            frames = frames,
            perPhotoUs = perPhotoMs.coerceIn(500L, 30_000L) * 1000L,
            effect = effect,
            text = if (text.isEmpty()) null else drawText(text),
            audio = audio?.let { if (it.startsWith("content://") || it.startsWith("file://")) Uri.parse(it) else Uri.fromFile(File(it)) },
            audioStartMs = audioStartMs.coerceAtLeast(0L),
            workDir = dir,
        )
    }

    /** One 720×1280 frame: the photo fitted whole over a blurred fill of itself. */
    private fun drawFrame(path: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= WIDTH && bounds.outHeight / (sample * 2) >= WIDTH) sample *= 2
        val raw = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: return null

        val rotation = try {
            when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        } catch (_: Throwable) {
            0f
        }
        val photo = if (rotation != 0f) {
            val m = Matrix().apply { postRotate(rotation) }
            Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true).also { if (it !== raw) raw.recycle() }
        } else {
            raw
        }

        val out = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawColor(Color.BLACK)

        // Blurred fill: shrink hard, then stretch back up (cover).
        val tiny = Bitmap.createScaledBitmap(photo, 27, 48, true)
        val cover = max(WIDTH.toFloat() / tiny.width, HEIGHT.toFloat() / tiny.height)
        val cw = tiny.width * cover
        val ch = tiny.height * cover
        canvas.drawBitmap(tiny, null, RectF((WIDTH - cw) / 2f, (HEIGHT - ch) / 2f, (WIDTH + cw) / 2f, (HEIGHT + ch) / 2f), paint)
        tiny.recycle()
        canvas.drawColor(0x73000000)

        // The photo itself, whole (contain).
        val fit = min(WIDTH.toFloat() / photo.width, HEIGHT.toFloat() / photo.height)
        val w = photo.width * fit
        val h = photo.height * fit
        canvas.drawBitmap(photo, null, RectF((WIDTH - w) / 2f, (HEIGHT - h) / 2f, (WIDTH + w) / 2f, (HEIGHT + h) / 2f), paint)
        photo.recycle()
        return out
    }

    /** The text line as a full-frame transparent overlay, near the top. */
    private fun drawText(text: String): Bitmap {
        val out = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
            setShadowLayer(10f, 0f, 3f, 0xB3000000.toInt())
        }
        val maxWidth = WIDTH - 2 * 48f
        var size = 52f
        paint.textSize = size
        while (paint.measureText(text) > maxWidth && size > 32f) {
            size -= 2f
            paint.textSize = size
        }
        val line = TextUtils.ellipsize(text, paint, maxWidth, TextUtils.TruncateAt.END).toString()
        canvas.drawText(line, WIDTH / 2f, HEIGHT * 0.13f, paint)
        return out
    }

    fun composition(job: Job): Composition {
        val items = job.frames.mapIndexed { i, frame ->
            val startUs = i * job.perPhotoUs
            val effects = ArrayList<Effect>()
            when (job.effect) {
                "fade" -> effects.add(FadeEffect(startUs, job.perPhotoUs))
                "slide" -> effects.add(SlideEffect(startUs, job.perPhotoUs))
                else -> effects.add(ZoomEffect(startUs, job.perPhotoUs, zoomIn = i % 2 == 0))
            }
            // After the motion, so the text itself stays still.
            job.text?.let {
                effects.add(OverlayEffect(ImmutableList.of<TextureOverlay>(BitmapOverlay.createStaticBitmapOverlay(it))))
            }
            val media = MediaItem.Builder()
                .setUri(Uri.fromFile(frame))
                .setMimeType(MimeTypes.IMAGE_JPEG)
                .build()
            EditedMediaItem.Builder(media)
                .setDurationUs(job.perPhotoUs)
                .setFrameRate(30)
                .setEffects(Effects(emptyList(), effects))
                .build()
        }
        val sequences = ArrayList<EditedMediaItemSequence>()
        sequences.add(EditedMediaItemSequence(items))
        job.audio?.let { uri ->
            val clip = MediaItem.ClippingConfiguration.Builder()
                .setStartPositionMs(job.audioStartMs)
                .build()
            val song = MediaItem.Builder().setUri(uri).setClippingConfiguration(clip).build()
            // Looping: a song shorter than the slideshow starts again; the
            // sequence ends with the photos either way.
            sequences.add(
                EditedMediaItemSequence(
                    listOf(EditedMediaItem.Builder(song).setRemoveVideo(true).build()),
                    /* isLooping= */ true,
                ),
            )
        }
        return Composition.Builder(sequences)
            .setEffects(
                Effects(
                    emptyList(),
                    listOf(Presentation.createForWidthAndHeight(WIDTH, HEIGHT, Presentation.LAYOUT_SCALE_TO_FIT)),
                ),
            )
            .build()
    }

    /**
     * Time inside this photo. Transformer hands effects the composition's
     * time (photo i starts at i × length); a photo-relative time is handled
     * too, so the motion is right either way.
     */
    private fun localUs(t: Long, startUs: Long, durUs: Long): Long =
        (if (t >= startUs) t - startUs else t).coerceIn(0L, durUs)

    /** Slow push in (or out, every second photo). */
    private class ZoomEffect(
        private val startUs: Long,
        private val durUs: Long,
        private val zoomIn: Boolean,
    ) : MatrixTransformation {
        override fun getMatrix(presentationTimeUs: Long): Matrix {
            val p = StatusVideoMaker.localUs(presentationTimeUs, startUs, durUs).toFloat() / durUs
            val s = if (zoomIn) 1f + 0.12f * p else 1.12f - 0.12f * p
            return Matrix().apply { setScale(s, s) }
        }
    }

    /** Each photo slides in from the right over its first ~0.45 s. */
    private class SlideEffect(
        private val startUs: Long,
        private val durUs: Long,
    ) : MatrixTransformation {
        override fun getMatrix(presentationTimeUs: Long): Matrix {
            val p = (StatusVideoMaker.localUs(presentationTimeUs, startUs, durUs) / 450_000f).coerceIn(0f, 1f)
            val eased = 1f - (1f - p) * (1f - p) * (1f - p)
            // Normalised device coordinates: the frame is 2 units wide.
            return Matrix().apply { setTranslate(2f * (1f - eased), 0f) }
        }
    }

    /** Each photo fades in from black and out to black (~0.4 s each). */
    private class FadeEffect(
        private val startUs: Long,
        private val durUs: Long,
    ) : RgbMatrix {
        override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
            val local = StatusVideoMaker.localUs(presentationTimeUs, startUs, durUs).toFloat()
            val edge = min(400_000f, durUs / 3f)
            val k = min(1f, min(local / edge, (durUs - local) / edge)).coerceIn(0f, 1f)
            return floatArrayOf(
                k, 0f, 0f, 0f,
                0f, k, 0f, 0f,
                0f, 0f, k, 0f,
                0f, 0f, 0f, 1f,
            )
        }
    }
}
