package com.vidnexa.videoplayer

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Reads the device's file index straight out of MediaStore.
 *
 * ## Why this replaced the folder picker
 *
 * The file browser used to be built on the Storage Access Framework: the user
 * picked a folder, and everything — browsing, categories, the analyzer — ran
 * inside that grant. It worked, but it cost a folder pick before anything could
 * be shown, and every directory listed was a separate binder round trip, so a
 * "what is in this tree" question took seconds and had to be capped.
 *
 * MediaStore already holds that index, maintained by the system. One cursor
 * answers the same questions over the whole device in milliseconds, with no
 * picker and no `MANAGE_EXTERNAL_STORAGE` — the `READ_MEDIA_*` permissions the
 * app already declares are enough.
 *
 * What that buys, and what it costs, is in [query]'s notes.
 */
class MediaStorePlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    companion object {
        const val CHANNEL = "com.vidnexa.videoplayer/media_store"
        private const val TAG = "MediaStore"

        /**
         * Extensions per category.
         *
         * Matched on the display name rather than the MIME column on purpose:
         * a large share of real files on a phone are indexed as
         * `application/octet-stream` (anything a downloader wrote without
         * sniffing the content), and for those the extension is the only usable
         * signal. Verified on-device — the WhatsApp document folder is full of
         * exactly that.
         */
        private val DOCUMENT_EXT = listOf(
            "pdf", "doc", "docx", "odt", "rtf", "txt", "md", "log",
            "xls", "xlsx", "csv", "ods", "ppt", "pptx", "odp", "epub",
        )
        private val ARCHIVE_EXT = listOf("zip", "rar", "7z", "tar", "gz")
        private val APK_EXT = listOf("apk", "apks", "xapk")

        /**
         * RELATIVE_PATH only exists from Android 10; asking for it on 7–9
         * failed every query and left the file manager empty. There the
         * absolute `_data` path is read instead and cut down to the same
         * "Download/Sub/" shape by [relativePath].
         */
        private val HAS_RELATIVE_PATH = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

        @Suppress("DEPRECATION")
        private val PATH_COLUMN: String =
            if (HAS_RELATIVE_PATH) MediaStore.Files.FileColumns.RELATIVE_PATH
            else MediaStore.Files.FileColumns.DATA

        /** `/storage/emulated/0/` or `/storage/XXXX-XXXX/` (or `/sdcard/`). */
        private val STORAGE_ROOT = Regex("^(/storage/emulated/\\d+/|/storage/[^/]+/|/sdcard/|/mnt/[^/]+/)")

        /** One sample of [partialHashes]: start, middle and end each read this much. */
        private const val SAMPLE_BYTES = 64 * 1024

        /**
         * By name: the Video and Audio tables have had a "duration" column on
         * every API level the app supports, while the MediaColumns constant
         * for it only arrived in API 29.
         */
        private const val DURATION_COLUMN = "duration"
    }

    /**
     * The folder in RELATIVE_PATH form ("Download/Sub/"). API 29+ already
     * returns that; below it [raw] is the absolute file path.
     */
    private fun relativePath(raw: String?): String {
        if (raw == null) return ""
        if (HAS_RELATIVE_PATH) return raw
        val dir = raw.substringBeforeLast('/', "")
        if (dir.isEmpty()) return ""
        val withSlash = "$dir/"
        val root = STORAGE_ROOT.find(withSlash)?.value ?: return withSlash.trimStart('/')
        return withSlash.removePrefix(root)
    }

    private var channel: MethodChannel? = MethodChannel(messenger, CHANNEL).apply {
        setMethodCallHandler { call, result ->
            // Everything but "open" touches the disk or a cursor, so it runs on
            // [PluginWorker]; inline, a folder scroll or a duplicate scan froze
            // the UI thread for as long as the I/O took.
            fun background(work: () -> Any?) =
                PluginWorker.run(result, "mediastore_failed", work)

            when (call.method) {
                "query" -> {
                    val kind = call.argument<String>("kind") ?: "all"
                    val limit = call.argument<Int>("limit") ?: 0
                    val volume = call.argument<String>("volume")
                    background { query(kind = kind, limit = limit, volume = volume) }
                }

                "folders" -> {
                    val volume = call.argument<String>("volume")
                    background { folders(volume) }
                }

                "volumes" -> background { removableVolumes() }

                "saveToShared" -> {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    background { saveToShared(path = path, name = name) }
                }

                "hashes" -> {
                    val uris = call.argument<List<String>>("uris") ?: emptyList()
                    background { hashes(uris) }
                }

                // Duplicate finder: durations first, then sampled hashes.
                "durations" -> background { durations() }

                "partialHashes" -> {
                    val uris = call.argument<List<String>>("uris") ?: emptyList()
                    background { partialHashes(uris) }
                }

                // Starts an activity, so it stays on the main thread; it does
                // no I/O beyond a type lookup.
                "open" -> try {
                    result.success(
                        openExternally(
                            uri = call.argument<String>("uri"),
                            mime = call.argument<String>("mime"),
                        ),
                    )
                } catch (t: Throwable) {
                    Log.e(TAG, "open failed", t)
                    result.error("mediastore_failed", t.message, null)
                }

                "thumbnail" -> {
                    val uri = call.argument<String>("uri")
                    val size = call.argument<Int>("size") ?: 256
                    background { thumbnail(uri = uri, size = size) }
                }

                "copyToCache" -> {
                    val uri = call.argument<String>("uri")
                    val name = call.argument<String>("name")
                    background {
                        try {
                            copyToCache(uri, name)
                        } catch (t: Throwable) {
                            Log.w(TAG, "copyToCache failed", t)
                            null
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    /**
     * Rows for [kind], newest first.
     *
     * ### What is visible
     *
     * Images, video and audio come back for the whole device, because the
     * `READ_MEDIA_*` permissions cover other apps' media.
     *
     * Non-media — documents, archives, apks — is the interesting case. Scoped
     * storage does **not** hand an app other apps' non-media files, so what
     * comes back here is what this app may legitimately read. That is less than
     * a root-explorer would show and is the deliberate trade for not asking for
     * All-files access, which Play reviews separately and routinely refuses to
     * media players.
     *
     * [limit] of 0 means no limit.
     */
    private fun query(kind: String, limit: Int, volume: String?): List<Map<String, Any?>> {
        val uri = filesUri(volume)

        val projection = arrayOf(
            MediaStore.Files.FileColumns._ID,
            MediaStore.Files.FileColumns.DISPLAY_NAME,
            MediaStore.Files.FileColumns.SIZE,
            MediaStore.Files.FileColumns.DATE_MODIFIED,
            MediaStore.Files.FileColumns.MIME_TYPE,
            PATH_COLUMN,
            MediaStore.Files.FileColumns.MEDIA_TYPE,
        )

        val (selection, args) = selectionFor(kind)
        val rows = ArrayList<Map<String, Any?>>(if (limit > 0) limit else 256)

        runQuery(uri, projection, selection, args, limit)?.use { c ->
            val idCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns._ID)
            val nameCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns.DISPLAY_NAME)
            val sizeCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns.SIZE)
            val dateCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns.DATE_MODIFIED)
            val mimeCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns.MIME_TYPE)
            val pathCol = c.getColumnIndexOrThrow(PATH_COLUMN)
            val typeCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns.MEDIA_TYPE)

            while (c.moveToNext()) {
                val name = c.getString(nameCol) ?: continue
                val id = c.getLong(idCol)

                rows.add(
                    mapOf(
                        "id" to id,
                        "name" to name,
                        "size" to c.getLong(sizeCol),
                        // Seconds in the column, milliseconds everywhere in Dart.
                        "modified" to c.getLong(dateCol) * 1000L,
                        "mime" to c.getString(mimeCol),
                        "path" to relativePath(c.getString(pathCol)),
                        "mediaType" to c.getInt(typeCol),
                        "uri" to ContentUris.withAppendedId(uri, id).toString(),
                    ),
                )
            }
        }

        return rows
    }

    /**
     * Every folder that holds at least one visible file, with its file count
     * and total bytes.
     *
     * Aggregated here rather than in Dart so a device with 20 000 indexed files
     * sends back a few hundred folder rows instead of all 20 000 — the whole
     * point of the rewrite was that the folder screen opens immediately.
     */
    private fun folders(volume: String?): List<Map<String, Any?>> {
        val uri = filesUri(volume)
        val projection = arrayOf(
            PATH_COLUMN,
            MediaStore.Files.FileColumns.SIZE,
            MediaStore.Files.FileColumns.DATE_MODIFIED,
        )

        class Bucket {
            var count = 0
            var bytes = 0L
            var newest = 0L
        }

        val buckets = HashMap<String, Bucket>()

        runQuery(uri, projection, "${MediaStore.Files.FileColumns.SIZE} > 0", null, 0)?.use { c ->
            val pathCol = c.getColumnIndexOrThrow(PATH_COLUMN)
            val sizeCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns.SIZE)
            val dateCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns.DATE_MODIFIED)

            while (c.moveToNext()) {
                val path = relativePath(c.getString(pathCol) ?: continue)
                if (path.isEmpty()) continue

                val bucket = buckets.getOrPut(path) { Bucket() }
                bucket.count++
                bucket.bytes += c.getLong(sizeCol)
                val modified = c.getLong(dateCol) * 1000L
                if (modified > bucket.newest) bucket.newest = modified
            }
        }

        return buckets.entries
            .sortedByDescending { it.value.bytes }
            .map { (path, bucket) ->
                mapOf(
                    "path" to path,
                    "count" to bucket.count,
                    "bytes" to bucket.bytes,
                    "modified" to bucket.newest,
                )
            }
    }

    /**
     * MD5 per uri, for the duplicate finder. Uris that cannot be read are
     * simply absent from the result.
     *
     * Streamed in 64 KB blocks rather than read whole. The Dart side could do
     * this too, but only by pulling every candidate file across the method
     * channel into the heap first — on a set of 4K videos that is the
     * out-of-memory kill, and it would copy gigabytes to compute 16 bytes.
     *
     * MD5 and not SHA-256 because this compares files that already have
     * identical sizes; the threat model is accidental duplicates, not an
     * adversary constructing a collision.
     */
    private fun hashes(uris: List<String>): Map<String, String> {
        val out = HashMap<String, String>(uris.size)
        val buffer = ByteArray(64 * 1024)

        for (uri in uris) {
            try {
                val digest = java.security.MessageDigest.getInstance("MD5")
                context.contentResolver.openInputStream(android.net.Uri.parse(uri))
                    ?.use { stream ->
                        while (true) {
                            val read = stream.read(buffer)
                            if (read <= 0) break
                            digest.update(buffer, 0, read)
                        }
                    } ?: continue

                out[uri] = digest.digest().joinToString("") { "%02x".format(it) }
            } catch (t: Throwable) {
                Log.w(TAG, "Could not hash $uri", t)
            }
        }
        return out
    }

    /**
     * MediaStore id (as a string) -> duration in ms for every video and audio
     * file, in one cursor per table. The duplicate finder splits same-size
     * files by duration before it reads a single byte of them. Files and the
     * Video/Audio tables share one `_id` space, so these ids match the
     * duplicate finder's [query] rows.
     */
    private fun durations(): Map<String, Long> {
        val out = HashMap<String, Long>()
        val tables = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            listOf(
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL),
                MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL),
            )
        } else {
            listOf(
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            )
        }
        for (table in tables) {
            try {
                context.contentResolver.query(
                    table,
                    arrayOf(android.provider.BaseColumns._ID, DURATION_COLUMN),
                    null,
                    null,
                    null,
                )?.use { c ->
                    val idCol = c.getColumnIndexOrThrow(android.provider.BaseColumns._ID)
                    val durCol = c.getColumnIndexOrThrow(DURATION_COLUMN)
                    while (c.moveToNext()) {
                        val ms = c.getLong(durCol)
                        if (ms > 0L) out[c.getLong(idCol).toString()] = ms
                    }
                }
            } catch (t: Throwable) {
                // A missing duration only means that file is compared on size
                // and samples alone.
                Log.w(TAG, "durations query failed for $table", t)
            }
        }
        return out
    }

    /**
     * A fingerprint per uri for the duplicate finder, from the file's length
     * and three [SAMPLE_BYTES] samples — start, middle and end — read with
     * positional reads. A 4 GB video costs 192 KB of I/O instead of 4 GB.
     * Files up to three samples long are read whole. Uris that cannot be
     * read are simply absent from the result.
     *
     * Only ever compared between files that already have the same size (and
     * the same duration where MediaStore knows one), so three samples are
     * plenty to tell accidental copies apart from different files.
     */
    private fun partialHashes(uris: List<String>): Map<String, String> {
        val out = HashMap<String, String>(uris.size)
        val buffer = java.nio.ByteBuffer.allocate(SAMPLE_BYTES)

        for (uri in uris) {
            try {
                val pfd = context.contentResolver
                    .openFileDescriptor(android.net.Uri.parse(uri), "r") ?: continue
                // The stream owns the descriptor: closing it closes [pfd].
                val hex = android.os.ParcelFileDescriptor.AutoCloseInputStream(pfd).use { input ->
                    val channel = input.channel
                    val size = channel.size()
                    val digest = java.security.MessageDigest.getInstance("MD5")
                    digest.update(java.nio.ByteBuffer.allocate(8).putLong(size).array())

                    val sample = SAMPLE_BYTES.toLong()
                    val starts: List<Long> = if (size <= 3L * sample) {
                        (0L until size step sample).toList()
                    } else {
                        listOf(0L, size / 2 - sample / 2, size - sample)
                    }
                    for (start in starts) {
                        val length = minOf(sample, size - start).toInt()
                        buffer.clear()
                        buffer.limit(length)
                        var position = start
                        while (buffer.hasRemaining()) {
                            val read = channel.read(buffer, position)
                            if (read <= 0) break
                            position += read
                        }
                        buffer.flip()
                        digest.update(buffer)
                    }
                    digest.digest().joinToString("") { "%02x".format(it) }
                }
                out[uri] = hex
            } catch (t: Throwable) {
                Log.w(TAG, "Could not sample $uri", t)
            }
        }
        return out
    }

    /**
     * Hands a file to whichever installed app claims its type.
     *
     * The uri is a `content://` one from MediaStore, so the read grant has to
     * travel with the intent — the receiving app has no permission of its own
     * to the user's storage. Returns false rather than throwing when nothing on
     * the device can open the type, which is a normal outcome for, say, a `.db`
     * backup.
     */
    /**
     * Copies a `content://` file into the app's cache and returns its path,
     * for the in-app PDF viewer — Android's PdfRenderer needs a seekable file
     * descriptor, and MediaStore only hands out uris.
     *
     * One fixed folder that is emptied first, so at most one copy is ever kept
     * and the cache cannot grow with every document opened.
     */
    private fun copyToCache(uri: String?, name: String?): String? {
        if (uri.isNullOrEmpty()) return null
        // One sub-folder per copy, so two documents opened close together
        // can't delete each other's file. Copies older than ten minutes are
        // dropped, which keeps the cache from growing.
        val base = java.io.File(context.cacheDir, "doc_view")
        val cutoff = System.currentTimeMillis() - 10 * 60 * 1000L
        base.listFiles()?.forEach { old ->
            if (old.lastModified() < cutoff) old.deleteRecursively()
        }
        val dir = java.io.File(base, "${System.nanoTime()}")
        dir.mkdirs()

        val safeName = (name ?: "document")
            .replace(Regex("[^A-Za-z0-9._-]"), "_")
            .ifEmpty { "document" }
        val target = java.io.File(dir, safeName)
        val input = context.contentResolver.openInputStream(android.net.Uri.parse(uri))
            ?: return null
        input.use { source ->
            target.outputStream().use { sink -> source.copyTo(sink) }
        }
        return target.absolutePath
    }

    private fun openExternally(uri: String?, mime: String?): Boolean {
        if (uri.isNullOrEmpty()) return false

        val parsed = android.net.Uri.parse(uri)
        val type = if (mime.isNullOrEmpty()) {
            context.contentResolver.getType(parsed) ?: "*/*"
        } else {
            mime
        }

        val intent = android.content.Intent(android.content.Intent.ACTION_VIEW).apply {
            setDataAndType(parsed, type)
            addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
            // Started from an application context, which has no task of its own.
            addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
        }

        return try {
            context.startActivity(intent)
            true
        } catch (t: Throwable) {
            Log.w(TAG, "Nothing could open $type", t)
            false
        }
    }

    /**
     * A square JPEG preview for one item, or null when there isn't one.
     *
     * `loadThumbnail` is the only API that reads the thumbnail the system
     * already generated instead of decoding the full image or seeking the
     * video — the difference between a grid that scrolls and one that stutters.
     * It arrived in API 29; below that this returns null and the UI falls back
     * to the file-type icon rather than paying to decode originals.
     */
    private fun thumbnail(uri: String?, size: Int): ByteArray? {
        if (uri.isNullOrEmpty()) return null
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null

        return try {
            val bitmap = context.contentResolver.loadThumbnail(
                android.net.Uri.parse(uri),
                android.util.Size(size, size),
                null,
            )
            java.io.ByteArrayOutputStream().use { out ->
                bitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, out)
                bitmap.recycle()
                out.toByteArray()
            }
        } catch (t: Throwable) {
            // Perfectly normal: a document has no thumbnail, and a file can go
            // away between the listing and the scroll that reaches it.
            null
        }
    }

    /**
     * The Files collection to read: every volume when [volume] is null, or just
     * that one (an SD card, say) when it names a MediaStore volume.
     */
    private fun filesUri(volume: String?): android.net.Uri =
        MediaStore.Files.getContentUri(volume ?: MediaStore.VOLUME_EXTERNAL)

    /**
     * Mounted removable volumes — SD cards and USB drives — with their size.
     *
     * Empty when there are none, which is what lets the Storage locations
     * section disappear on a phone without a card instead of showing a row
     * that leads nowhere. API 30+ only: that is where a volume reports both
     * its MediaStore name and its directory (for the size); below it this
     * returns nothing rather than guessing either.
     */
    private fun removableVolumes(): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()

        val manager = context.getSystemService(Context.STORAGE_SERVICE)
            as? android.os.storage.StorageManager ?: return emptyList()

        return manager.storageVolumes
            .filter { it.isRemovable && it.state == android.os.Environment.MEDIA_MOUNTED }
            .mapNotNull { volume ->
                val name = volume.mediaStoreVolumeName ?: return@mapNotNull null
                val dir = volume.directory
                val stat = try {
                    dir?.let { android.os.StatFs(it.path) }
                } catch (t: Throwable) {
                    null
                }
                mapOf(
                    "volume" to name,
                    "label" to volume.getDescription(context),
                    "total" to (stat?.totalBytes ?: 0L),
                    "free" to (stat?.availableBytes ?: 0L),
                )
            }
    }

    /**
     * Copies an app-private file out to shared storage — Music/Vidnexa/ for
     * audio, Download/Vidnexa/ for anything else — and returns where it went
     * (`Download/Vidnexa/`), or null on failure.
     *
     * Used by the vault to unhide documents and audio without a "save as"
     * picker, the way photos and videos already go straight back into the
     * gallery. From Android 10 an app may add its own files to these
     * collections with no permission at all; below that it needs the legacy
     * WRITE_EXTERNAL_STORAGE grant, and a failure there returns null so the
     * caller can fall back to asking the user where to save.
     */
    private fun saveToShared(path: String?, name: String?): String? {
        if (path.isNullOrEmpty() || name.isNullOrEmpty()) return null
        val src = java.io.File(path)
        if (!src.exists()) return null

        val mime = java.net.URLConnection.guessContentTypeFromName(name)
            ?: android.webkit.MimeTypeMap.getSingleton()
                .getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
            ?: "application/octet-stream"
        val isAudio = mime.startsWith("audio/")
        val folder = if (isAudio) "Music/Vidnexa/" else "Download/Vidnexa/"

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val collection = if (isAudio) {
                    MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                } else {
                    MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                }
                val values = android.content.ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val resolver = context.contentResolver
                val uri = resolver.insert(collection, values) ?: return null
                try {
                    resolver.openOutputStream(uri)?.use { out ->
                        src.inputStream().use { it.copyTo(out) }
                    } ?: throw java.io.IOException("no output stream")
                    values.clear()
                    values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                } catch (t: Throwable) {
                    resolver.delete(uri, null, null)
                    throw t
                }
            } else {
                @Suppress("DEPRECATION")
                val base = android.os.Environment.getExternalStoragePublicDirectory(
                    if (isAudio) android.os.Environment.DIRECTORY_MUSIC
                    else android.os.Environment.DIRECTORY_DOWNLOADS,
                )
                val dir = java.io.File(base, "Vidnexa").apply { mkdirs() }
                var dest = java.io.File(dir, name)
                var i = 1
                while (dest.exists()) {
                    dest = java.io.File(
                        dir,
                        "${name.substringBeforeLast('.')}_$i.${name.substringAfterLast('.', "")}",
                    )
                    i++
                }
                src.copyTo(dest)
                android.media.MediaScannerConnection.scanFile(
                    context, arrayOf(dest.path), arrayOf(mime), null,
                )
            }
            folder
        } catch (t: Throwable) {
            Log.w(TAG, "saveToShared failed for $name", t)
            null
        }
    }

    private fun selectionFor(kind: String): Pair<String?, Array<String>?> {
        val typeCol = MediaStore.Files.FileColumns.MEDIA_TYPE
        val nameCol = MediaStore.Files.FileColumns.DISPLAY_NAME
        val sizeGuard = "${MediaStore.Files.FileColumns.SIZE} > 0"

        fun byExtension(extensions: List<String>): Pair<String, Array<String>> {
            val clause = extensions.joinToString(" OR ") { "$nameCol LIKE ?" }
            return "$sizeGuard AND ($clause)" to extensions.map { "%.$it" }.toTypedArray()
        }

        return when (kind) {
            "video" -> "$typeCol = ${MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO}" to null
            "image" -> "$typeCol = ${MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE}" to null
            "audio" -> "$typeCol = ${MediaStore.Files.FileColumns.MEDIA_TYPE_AUDIO}" to null
            "document" -> byExtension(DOCUMENT_EXT)
            "archive" -> byExtension(ARCHIVE_EXT)
            "apk" -> byExtension(APK_EXT)
            "download" ->
                if (HAS_RELATIVE_PATH) {
                    "$sizeGuard AND ${MediaStore.Files.FileColumns.RELATIVE_PATH} LIKE ?" to
                        arrayOf("Download%")
                } else {
                    "$sizeGuard AND $PATH_COLUMN LIKE ?" to arrayOf("%/Download/%")
                }
            // "all" and anything unrecognised: every indexed file with content.
            else -> sizeGuard to null
        }
    }

    /**
     * `LIMIT` has to be applied two different ways.
     *
     * From API 30 the resolver takes it as a query argument, which is what
     * actually stops SQLite materialising the rest of the rows. Below that the
     * only route is appending it to the sort order — an old trick that works on
     * the framework provider but is not contractual, so a failure there falls
     * back to an unlimited query rather than returning nothing.
     */
    private fun runQuery(
        uri: android.net.Uri,
        projection: Array<String>,
        selection: String?,
        args: Array<String>?,
        limit: Int,
    ): Cursor? {
        val resolver: ContentResolver = context.contentResolver
        val dateDesc = "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val extras = Bundle().apply {
                selection?.let { putString(ContentResolver.QUERY_ARG_SQL_SELECTION, it) }
                args?.let { putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, it) }
                putString(ContentResolver.QUERY_ARG_SQL_SORT_ORDER, dateDesc)
                if (limit > 0) putInt(ContentResolver.QUERY_ARG_LIMIT, limit)
            }
            return resolver.query(uri, projection, extras, null)
        }

        val sort = if (limit > 0) "$dateDesc LIMIT $limit" else dateDesc
        return try {
            resolver.query(uri, projection, selection, args, sort)
        } catch (t: Throwable) {
            Log.w(TAG, "LIMIT in sort order rejected; retrying unlimited", t)
            resolver.query(uri, projection, selection, args, dateDesc)
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
