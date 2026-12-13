package dev.bolttube.engine

import android.content.Context
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/**
 * Photos and mixed posts (an Instagram carousel, a post of pictures) that
 * yt-dlp does not save. gallery-dl, bundled as a zip of pure Python in
 * assets/gallery-dl.zip, runs on the same Python that yt-dlp uses, as its own
 * process.
 *
 * Instagram posts go to assets/post-reader.py instead: gallery-dl's Instagram
 * reader needs a signed-in account, while yt-dlp's reads a public post without
 * one. The script prints the same messages, so the rest of the app is unchanged.
 */
object GalleryEngine {
    private const val ASSET = "gallery-dl.zip"
    private const val READER = "post-reader.py"
    private const val INFO_TIMEOUT_S = 90L

    private val processes = ConcurrentHashMap<String, Process>()

    /** Posts that [READER] reads in place of gallery-dl. */
    fun usesReader(url: String): Boolean {
        val host = runCatching { Uri.parse(url.trim()).host }.getOrNull()?.lowercase() ?: return false
        return host == "instagram.com" || host.endsWith(".instagram.com")
    }

    /** An asset, copied out of the APK once per install or update. */
    @Synchronized
    private fun asset(context: Context, name: String): File {
        val dir = File(context.noBackupFilesDir, "gallery-dl")
        val stamp = context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime
        val target = File(dir, "$stamp-$name")
        if (!target.exists()) {
            dir.mkdirs()
            // Copies from an earlier install or update.
            dir.listFiles()?.filter { !it.name.startsWith("$stamp-") }?.forEach { it.delete() }
            val part = File(dir, "$stamp-$name.part")
            context.assets.open(name).use { input -> part.outputStream().use { input.copyTo(it) } }
            part.renameTo(target)
        }
        return target
    }

    /** yt-dlp as youtubedl-android unpacked and keeps it updated: a zip Python can import from. */
    private fun ytDlp(context: Context) = File(File(File(context.noBackupFilesDir, "youtubedl-android"), "yt-dlp"), "yt-dlp")

    /**
     * The command and environment for one run, as youtubedl-android runs yt-dlp:
     * [READER] for an Instagram [url], gallery-dl for any other.
     */
    private fun process(context: Context, url: String, args: List<String>): ProcessBuilder {
        val python = File(context.applicationInfo.nativeLibraryDir, "libpython.so")
        val home = File(File(File(context.noBackupFilesDir, "youtubedl-android"), "packages"), "python/usr")
        val certs = File(home, "etc/tls/cert.pem").absolutePath
        val reader = usesReader(url)
        val command = if (reader) {
            listOf(python.absolutePath, asset(context, READER).absolutePath) + args
        } else {
            listOf(python.absolutePath, "-m", "gallery_dl", "--config-ignore") + args
        }
        return ProcessBuilder(command).apply {
            environment().apply {
                putAll(Converter.env(context))
                this["PYTHONHOME"] = home.absolutePath
                this["HOME"] = home.absolutePath
                this["PYTHONPATH"] = (if (reader) ytDlp(context) else asset(context, ASSET)).absolutePath
                this["BOLT_CACHE"] = File(context.cacheDir, "yt-dlp").absolutePath
                this["PYTHONDONTWRITEBYTECODE"] = "1"
                this["PYTHONIOENCODING"] = "utf-8"
                this["SSL_CERT_FILE"] = certs
                this["REQUESTS_CA_BUNDLE"] = certs
            }
        }
    }

    /**
     * What a post holds, as gallery-dl's `--dump-json` messages: a JSON list
     * where `[3, url, metadata]` is one file. Throws with gallery-dl's last
     * error line when it finds nothing.
     */
    suspend fun fetch(context: Context, url: String): String {
        YtDlpEngine.ensureReady(context)
        // Counts as a link being read: the daily update waits, and the reader,
        // which runs yt-dlp's own code, never starts while an update replaces it.
        return withContext(Dispatchers.IO) { YtDlpEngine.reading { read(context, url) } }
    }

    private fun read(context: Context, url: String): String {
        return run {
            val reader = usesReader(url)
            val args = if (reader) listOf("info", url) else listOf("--dump-json", "--", url)
            val p = process(context, url, args).start()
            val err = StringBuilder()
            val errReader = Thread { p.errorStream.bufferedReader().forEachLine { err.appendLine(it) } }.apply { start() }
            // A site that never answers must not hold the sheet open: stop the run after a while.
            var timedOut = false
            val watchdog = Thread {
                try {
                    if (!p.waitFor(INFO_TIMEOUT_S, TimeUnit.SECONDS)) {
                        timedOut = true
                        p.destroy()
                    }
                } catch (_: InterruptedException) {}
            }.apply { isDaemon = true; start() }
            val out = p.inputStream.bufferedReader().readText()
            p.waitFor()
            watchdog.interrupt()
            errReader.join(1000)
            if (timedOut) throw IllegalStateException("ERROR: gallery-dl timed out")
            if (p.exitValue() != 0 || !out.trimStart().startsWith("[")) {
                throw IllegalStateException(lastError(err.toString(), out))
            }
            out
        }
    }

    /**
     * Saves file number [index] (from 1) of the post at [url] into [workDir] and
     * returns it. Blocks until gallery-dl exits; [destroy] stops it.
     */
    fun download(context: Context, url: String, index: Int, workDir: File, processId: String): File {
        workDir.mkdirs()
        val reader = usesReader(url)
        if (reader) YtDlpEngine.awaitUpdate()
        val args = if (reader) {
            listOf("save", url, index.toString(), workDir.absolutePath)
        } else {
            listOf("--no-mtime", "--range", index.toString(), "-D", workDir.absolutePath, "--", url)
        }
        val p = process(context, url, args).redirectErrorStream(true).start()
        processes[processId] = p
        val log = StringBuilder()
        try {
            p.inputStream.bufferedReader().forEachLine { if (log.length < 16_000) log.appendLine(it) }
            val code = p.waitFor()
            val file = workDir.listFiles()
                ?.filter { it.isFile && !it.name.endsWith(".part") && !it.name.startsWith(".") }
                ?.maxByOrNull { it.length() }
            if (file == null || file.length() == 0L) {
                throw IllegalStateException(if (code != 0) lastError(log.toString(), "") else "ERROR: gallery-dl finished without a file")
            }
            return file
        } finally {
            processes.remove(processId)
        }
    }

    fun destroy(processId: String): Boolean {
        val p = processes.remove(processId) ?: return false
        p.destroy()
        return true
    }

    /** gallery-dl's last error line, in the shape the app's error rules read. */
    internal fun lastError(stderr: String, stdout: String): String {
        val lines = (stderr + "\n" + stdout).lines().map { it.trim() }.filter { it.isNotEmpty() }
        val line = lines.lastOrNull { it.contains("error", ignoreCase = true) } ?: lines.lastOrNull() ?: "gallery-dl found nothing"
        return if (line.startsWith("ERROR")) line else "ERROR: $line"
    }
}
