package com.vidnexa.videoplayer

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.ThumbnailUtils
import android.net.Uri
import android.os.Build
import android.os.storage.StorageManager
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * The TV's one media library: every video and song the TV can play, from
 * MediaStore AND from a walk of each mounted USB / removable drive.
 *
 * Why the walk: a TV has almost no internal storage, so a pendrive is the
 * main source — but many TV builds never index USB drives into MediaStore
 * (or only partly, or long after mounting). Everything built only on
 * MediaStore then showed "0 videos" and empty rows while the files were
 * right there. Both sources are merged and de-duplicated by absolute path;
 * a MediaStore row wins (it has the duration and a content uri).
 *
 * Runs on PluginWorker's background threads; nothing here touches the UI.
 */
class TvLibrary(private val context: Context) {
    private companion object {
        const val TAG = "TvLibrary"
        const val MAX_DEPTH = 8
        const val MAX_FILES = 20000

        val VIDEO_EXT = setOf(
            "mp4", "mkv", "avi", "mov", "m4v", "webm", "3gp", "ts", "m2ts", "mts",
            "flv", "wmv", "mpg", "mpeg", "vob", "ogv", "rmvb",
        )
        val AUDIO_EXT = setOf(
            "mp3", "m4a", "aac", "flac", "wav", "ogg", "opus", "wma", "amr", "mka",
        )

        /** Photos on a drive (TV Photos); MediaStore photos come from the Gallery code. */
        val IMAGE_EXT = setOf("jpg", "jpeg", "png", "webp", "gif", "bmp", "heic", "heif")
        val SKIP_DIRS = setOf(
            "android", "lost.dir", "system volume information", "\$recycle.bin",
            "found.000", ".thumbnails",
        )
    }

    /** One mounted drive: its root folder, label, and whether it is removable. */
    data class Root(val path: String, val label: String, val removable: Boolean)

    /** Every mounted volume's root folder. */
    fun roots(): List<Root> {
        val sm = context.getSystemService(Context.STORAGE_SERVICE) as? StorageManager
            ?: return emptyList()
        val out = LinkedHashMap<String, Root>()

        // API 30+: the volume says where it is mounted.
        if (Build.VERSION.SDK_INT >= 30) {
            for (v in sm.storageVolumes) {
                if (v.state != android.os.Environment.MEDIA_MOUNTED) continue
                val dir = v.directory?.absolutePath ?: continue
                out[dir] = Root(dir, v.getDescription(context), v.isRemovable)
            }
        }
        // Every API: the app's own folder on each mounted drive gives the
        // drive's root ("/storage/ABCD-1234/Android/data/…").
        try {
            for (dir in context.getExternalFilesDirs(null)) {
                if (dir == null) continue
                val root = dir.absolutePath.substringBefore("/Android/", "")
                if (root.isEmpty() || out.containsKey(root)) continue
                val v = try {
                    sm.getStorageVolume(File(root))
                } catch (_: Throwable) {
                    null
                } ?: continue
                if (v.state != android.os.Environment.MEDIA_MOUNTED) continue
                out[root] = Root(root, v.getDescription(context), v.isRemovable)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "getExternalFilesDirs failed", t)
        }
        return out.values.toList()
    }

    /**
     * [{id, path, uri, title, durationMs, size, modified, audio, artist,
     *   root, dir, dirPath, fromStore}] for every playable file.
     */
    fun library(): Map<String, Any?> {
        val roots = roots()
        val byPath = LinkedHashMap<String, Map<String, Any?>>()

        queryStore(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, audio = false, roots, byPath)
        queryStore(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, audio = true, roots, byPath)

        var walked = 0
        for (r in roots) {
            if (!r.removable) continue // internal storage is MediaStore-indexed
            walked += walk(File(r.path), 0, r, byPath, MAX_FILES - walked)
            if (walked >= MAX_FILES) break
        }

        return mapOf(
            "roots" to roots.map {
                mapOf("path" to it.path, "label" to it.label, "removable" to it.removable)
            },
            "items" to byPath.values.toList(),
        )
    }

    private fun rootOf(path: String, roots: List<Root>): Root? =
        roots.filter { path.startsWith(it.path.trimEnd('/') + "/") }.maxByOrNull { it.path.length }

    @Suppress("DEPRECATION")
    private fun queryStore(
        collection: Uri,
        audio: Boolean,
        roots: List<Root>,
        out: MutableMap<String, Map<String, Any?>>,
    ) {
        val projection = mutableListOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DATA,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.SIZE,
            MediaStore.MediaColumns.DATE_MODIFIED,
            "duration",
        )
        if (audio) {
            projection.add(MediaStore.Audio.Media.ARTIST)
            projection.add(MediaStore.Audio.Media.ALBUM)
        }
        val selection = if (audio) "${MediaStore.Audio.Media.IS_MUSIC} != 0" else null
        try {
            context.contentResolver.query(collection, projection.toTypedArray(), selection, null, null)
                ?.use { c ->
                    val idCol = c.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                    val dataCol = c.getColumnIndexOrThrow(MediaStore.MediaColumns.DATA)
                    val nameCol = c.getColumnIndexOrThrow(MediaStore.MediaColumns.DISPLAY_NAME)
                    val sizeCol = c.getColumnIndexOrThrow(MediaStore.MediaColumns.SIZE)
                    val dateCol = c.getColumnIndexOrThrow(MediaStore.MediaColumns.DATE_MODIFIED)
                    val durCol = c.getColumnIndex("duration")
                    val artistCol = if (audio) c.getColumnIndex(MediaStore.Audio.Media.ARTIST) else -1
                    val albumCol = if (audio) c.getColumnIndex(MediaStore.Audio.Media.ALBUM) else -1
                    while (c.moveToNext()) {
                        val path = c.getString(dataCol) ?: continue
                        if (out.containsKey(path)) continue
                        val id = c.getLong(idCol)
                        val file = File(path)
                        out[path] = item(
                            id = id.toString(),
                            path = path,
                            uri = ContentUris.withAppendedId(collection, id).toString(),
                            title = c.getString(nameCol) ?: file.name,
                            durationMs = if (durCol >= 0) c.getLong(durCol) else 0L,
                            size = c.getLong(sizeCol),
                            modified = c.getLong(dateCol) * 1000L,
                            audio = audio,
                            artist = if (artistCol >= 0) c.getString(artistCol) else null,
                            album = if (albumCol >= 0) c.getString(albumCol) else null,
                            root = rootOf(path, roots),
                            fromStore = true,
                        )
                    }
                }
        } catch (t: Throwable) {
            Log.w(TAG, "MediaStore query failed for $collection", t)
        }
    }

    /** Returns how many new files were added. */
    private fun walk(
        dir: File,
        depth: Int,
        root: Root,
        out: MutableMap<String, Map<String, Any?>>,
        budget: Int,
    ): Int {
        if (budget <= 0 || depth > MAX_DEPTH) return 0
        val children = try {
            dir.listFiles()
        } catch (_: Throwable) {
            null
        } ?: return 0
        var added = 0
        for (f in children) {
            if (added >= budget) break
            val name = f.name
            if (name.startsWith(".")) continue
            if (f.isDirectory) {
                if (name.lowercase() in SKIP_DIRS) continue
                added += walk(f, depth + 1, root, out, budget - added)
                continue
            }
            val ext = name.substringAfterLast('.', "").lowercase()
            val audio = ext in AUDIO_EXT
            val image = ext in IMAGE_EXT
            if (!audio && !image && ext !in VIDEO_EXT) continue
            val path = f.absolutePath
            if (out.containsKey(path)) continue
            out[path] = item(
                id = "file:$path",
                path = path,
                uri = path,
                title = name,
                durationMs = 0L,
                size = f.length(),
                modified = f.lastModified(),
                audio = audio,
                artist = null,
                root = root,
                fromStore = false,
                image = image,
            )
            added++
        }
        return added
    }

    private fun item(
        id: String,
        path: String,
        uri: String,
        title: String,
        durationMs: Long,
        size: Long,
        modified: Long,
        audio: Boolean,
        artist: String?,
        root: Root?,
        fromStore: Boolean,
        album: String? = null,
        image: Boolean = false,
    ): Map<String, Any?> {
        val parent = File(path).parentFile
        return mapOf(
            "id" to id,
            "path" to path,
            "uri" to uri,
            "title" to title,
            "durationMs" to durationMs,
            "size" to size,
            "modified" to modified,
            "audio" to audio,
            "artist" to artist,
            "root" to root?.path,
            "dir" to (parent?.name ?: ""),
            "dirPath" to (parent?.absolutePath ?: ""),
            "fromStore" to fromStore,
            "album" to album,
            "image" to image,
        )
    }

    /**
     * A JPEG preview, or null. MediaStore items use the system's ready-made
     * thumbnail; USB files are decoded from a frame (video) or the embedded
     * cover (audio).
     */
    @Suppress("DEPRECATION")
    fun thumbnail(uri: String, path: String, audio: Boolean, width: Int, height: Int): ByteArray? {
        var bmp: Bitmap? = null
        try {
            if (uri.startsWith("content://") && Build.VERSION.SDK_INT >= 29) {
                bmp = try {
                    context.contentResolver.loadThumbnail(Uri.parse(uri), Size(width, height), null)
                } catch (_: Throwable) {
                    null
                }
            }
            if (bmp == null && audio) {
                val r = MediaMetadataRetriever()
                try {
                    r.setDataSource(path)
                    r.embeddedPicture?.let {
                        bmp = android.graphics.BitmapFactory.decodeByteArray(it, 0, it.size)
                    }
                } finally {
                    try { r.release() } catch (_: Throwable) {}
                }
            } else if (bmp == null) {
                bmp = ThumbnailUtils.createVideoThumbnail(path, MediaStore.Video.Thumbnails.MINI_KIND)
                if (bmp == null) {
                    val r = MediaMetadataRetriever()
                    try {
                        r.setDataSource(path)
                        bmp = r.getFrameAtTime(10_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                            ?: r.getFrameAtTime()
                    } finally {
                        try { r.release() } catch (_: Throwable) {}
                    }
                }
            }
            val b = bmp ?: return null
            val scaled = if (b.width > width * 2 || b.height > height * 2) {
                Bitmap.createScaledBitmap(b, width, (width.toFloat() * b.height / b.width).toInt().coerceAtLeast(1), true)
            } else {
                b
            }
            return ByteArrayOutputStream().use { out ->
                scaled.compress(Bitmap.CompressFormat.JPEG, 80, out)
                if (scaled !== b) scaled.recycle()
                b.recycle()
                out.toByteArray()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "thumbnail failed for $path", t)
            return null
        }
    }
}
