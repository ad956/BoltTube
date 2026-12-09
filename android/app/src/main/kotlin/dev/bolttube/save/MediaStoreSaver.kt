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
            ?: if (kind == MediaKind.VIDEO) "video/mp4" else "audio/mp4"

    fun folderFor(kind: MediaKind): String =
        (if (kind == MediaKind.VIDEO) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_MUSIC) +
            "/" + APP_FOLDER

    /** Copies [file] into the shared Movies or Music collection and deletes the original. */
    suspend fun save(context: Context, file: File, kind: MediaKind): SavedFile {
        val folder = folderFor(kind)
        val saved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            insert(context, file, kind, folder)
        } else {
            copyLegacy(context, file, kind, folder)
        }
        file.delete()
        return saved
    }

    private fun insert(context: Context, file: File, kind: MediaKind, folder: String): SavedFile {
        val resolver = context.contentResolver
        val collection = if (kind == MediaKind.VIDEO) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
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
        return SavedFile(uri, file.name, folder)
    }

    private suspend fun copyLegacy(context: Context, file: File, kind: MediaKind, folder: String): SavedFile {
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStorageDirectory(), folder).apply { mkdirs() }
        val target = File(dir, file.name)
        file.copyTo(target, overwrite = true)
        val scanned = suspendCoroutine { cont ->
            MediaScannerConnection.scanFile(context, arrayOf(target.absolutePath), arrayOf(mimeType(target, kind))) { _, uri ->
                cont.resume(uri)
            }
        }
        return SavedFile(scanned ?: Uri.fromFile(target), target.name, folder)
    }
}
