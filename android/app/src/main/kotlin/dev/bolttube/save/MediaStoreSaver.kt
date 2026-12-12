package dev.bolttube.save

import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import dev.bolttube.bridge.MediaKind
import java.io.File
import kotlin.coroutines.resume
import kotlin.coroutines.suspendCoroutine

data class SavedFile(val uri: Uri, val name: String, val folder: String)

object MediaStoreSaver {
    private const val APP_FOLDER = "BoltTube"

    fun mimeType(file: File, kind: MediaKind): String =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase())
            ?: when (kind) {
                MediaKind.VIDEO -> "video/mp4"
                MediaKind.AUDIO -> "audio/mp4"
                MediaKind.IMAGE -> "image/jpeg"
            }

    /**
     * Where a file belongs. A post's file can be a video or a song as well as a
     * photo, so for [MediaKind.IMAGE] the file's own type decides.
     */
    fun collectionKind(file: File, kind: MediaKind): MediaKind {
        if (kind != MediaKind.IMAGE) return kind
        val mime = mimeType(file, kind)
        return when {
            mime.startsWith("video/") -> MediaKind.VIDEO
            mime.startsWith("audio/") -> MediaKind.AUDIO
            else -> MediaKind.IMAGE
        }
    }

    fun folderFor(kind: MediaKind): String =
        when (kind) {
            MediaKind.VIDEO -> Environment.DIRECTORY_MOVIES
            MediaKind.AUDIO -> Environment.DIRECTORY_MUSIC
            MediaKind.IMAGE -> Environment.DIRECTORY_PICTURES
        } + "/" + APP_FOLDER

    /** Copies [file] into the shared Movies, Music or Pictures collection and deletes the original. */
    suspend fun save(context: Context, file: File, kind: MediaKind): SavedFile {
        val target = collectionKind(file, kind)
        val folder = folderFor(target)
        val saved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            insert(context, file, target, folder)
        } else {
            copyLegacy(context, file, target, folder)
        }
        file.delete()
        return saved
    }

    private fun insert(context: Context, file: File, kind: MediaKind, folder: String): SavedFile {
        val resolver = context.contentResolver
        val collection = when (kind) {
            MediaKind.VIDEO -> MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            MediaKind.AUDIO -> MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            MediaKind.IMAGE -> MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType(file, kind))
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values)
            ?: throw IllegalStateException("Could not create a file in $folder")
        try {
            resolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        // A second copy of the same video gets "(1)" added by the phone; keep the name it really has.
        val name = runCatching {
            resolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        }.getOrNull() ?: file.name
        return SavedFile(uri, name, folder)
    }

    private suspend fun copyLegacy(context: Context, file: File, kind: MediaKind, folder: String): SavedFile {
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStorageDirectory(), folder).apply { mkdirs() }
        // Never over an earlier download of the same video: that file still has its own row.
        var target = File(dir, file.name)
        var n = 1
        val dot = if (file.extension.isEmpty()) "" else ".${file.extension}"
        while (target.exists()) target = File(dir, "${file.nameWithoutExtension} (${n++})$dot")
        file.copyTo(target)
        val scanned = suspendCoroutine { cont ->
            MediaScannerConnection.scanFile(context, arrayOf(target.absolutePath), arrayOf(mimeType(target, kind))) { _, uri ->
                cont.resume(uri)
            }
        }
        return SavedFile(scanned ?: Uri.fromFile(target), target.name, folder)
    }
}
