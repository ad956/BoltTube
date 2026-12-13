package dev.bolttube.engine

import android.content.Context
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import dev.bolttube.bridge.DownloadSpec
import dev.bolttube.bridge.MediaKind
import dev.bolttube.work.DownloadQueue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

object YtDlpEngine {
    private const val PREFS = "engine"
    private const val LAST_UPDATE = "last_update_check"
    private const val UPDATE_INTERVAL_MS = 24L * 60 * 60 * 1000
    private const val UPDATE_WAIT_MS = 60_000L

    /** The daily update starts only after this long with no link being read. */
    private const val QUIET_MS = 20_000L

    /** Waiting for a quiet moment stops after this; the next launch tries again. */
    private const val QUIET_GIVE_UP_MS = 10L * 60 * 1000

    private val lock = Mutex()
    @Volatile private var ready = false

    /** True while the update replaces yt-dlp: runs wait for it. */
    private val updating = AtomicBoolean(false)

    /** True while an update waits for a quiet moment or runs. */
    private val scheduled = AtomicBoolean(false)

    /** Links being read now, and when the last one was asked for. */
    private val reads = AtomicInteger(0)
    @Volatile private var lastRead = 0L

    /** Unpacks the bundled runtime once and keeps yt-dlp current. Returns the yt-dlp version. */
    suspend fun ensureReady(context: Context): String = withContext(Dispatchers.IO) {
        val app = context.applicationContext
        val first = lock.withLock {
            if (ready) {
                false
            } else {
                // A first start cut short (the app closed while unpacking) can leave a
                // half-written copy behind that fails every later start: unpack once more.
                startOnce({ YoutubeDL.getInstance().init(app) }) {
                    File(packages(app), "python").deleteRecursively()
                    File(File(app.noBackupFilesDir, BASE), "yt-dlp").deleteRecursively()
                    // yt-dlp is unpacked again at the bundled version: let the next update replace it.
                    app.getSharedPreferences(BASE, Context.MODE_PRIVATE).edit()
                        .remove("pythonLibVersion").remove("dlpVersion").remove("dlpVersionName").commit()
                    app.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(LAST_UPDATE).commit()
                }
                startOnce({ FFmpeg.getInstance().init(app) }) {
                    File(packages(app), "ffmpeg").deleteRecursively()
                }
                ready = true
                true
            }
        }
        // The daily update downloads from the network: run it on its own, once the
        // app is quiet, so it never holds up start-up or a link just shared.
        if (first) {
            lastRead = System.currentTimeMillis()
            updateInBackground(app)
        }
        YoutubeDL.getInstance().version(app) ?: ""
    }

    /** youtubedl-android's folder and its saved settings share this name. */
    private const val BASE = "youtubedl-android"

    private fun packages(context: Context) = File(File(context.noBackupFilesDir, BASE), "packages")

    /** Runs [start]; if it fails, runs [clean] and [start] again, then reports the first failure's cause. */
    private fun startOnce(start: () -> Unit, clean: () -> Unit) {
        try {
            start()
        } catch (first: Exception) {
            runCatching(clean)
            try {
                start()
            } catch (again: Exception) {
                throw IllegalStateException(describe(again), again)
            }
        }
    }

    /** An error and its causes on one line: "failed to initialize" alone says nothing. */
    private fun describe(e: Throwable): String =
        generateSequence(e) { it.cause }.mapNotNull { it.message?.trim()?.takeIf(String::isNotEmpty) }
            .distinct().joinToString(": ").ifEmpty { e.javaClass.simpleName }

    private fun updateInBackground(context: Context) {
        if (!due(context) || !scheduled.compareAndSet(false, true)) return
        Thread {
            try {
                val start = System.currentTimeMillis()
                while (System.currentTimeMillis() - start < QUIET_GIVE_UP_MS) {
                    val quiet = reads.get() == 0 && System.currentTimeMillis() - lastRead >= QUIET_MS && !busy()
                    if (quiet) {
                        // Claim the moment, then look once more: a read that started
                        // in between sees the flag and waits, or the update steps back.
                        updating.set(true)
                        if (reads.get() == 0) {
                            try {
                                updateIfDue(context)
                            } finally {
                                updating.set(false)
                            }
                            return@Thread
                        }
                        updating.set(false)
                    }
                    Thread.sleep(2_000)
                }
            } catch (_: InterruptedException) {
            } finally {
                scheduled.set(false)
            }
        }.apply { isDaemon = true }.start()
    }

    /**
     * Counts a link being read, so the daily update waits for a quiet moment,
     * and holds the read while an update is already replacing yt-dlp.
     */
    internal fun <T> reading(block: () -> T): T {
        reads.incrementAndGet()
        try {
            awaitUpdate()
            return block()
        } finally {
            lastRead = System.currentTimeMillis()
            reads.decrementAndGet()
        }
    }

    private fun due(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        return System.currentTimeMillis() - prefs.getLong(LAST_UPDATE, 0) >= UPDATE_INTERVAL_MS
    }

    /**
     * Holds a yt-dlp run while the background update replaces yt-dlp, for at
     * most [UPDATE_WAIT_MS]; a stuck update never blocks a run for longer.
     */
    internal fun awaitUpdate() {
        val until = System.currentTimeMillis() + UPDATE_WAIT_MS
        while (updating.get() && System.currentTimeMillis() < until) Thread.sleep(200)
    }

    /** True while a download runs: yt-dlp must not be replaced under it. */
    fun busy() = DownloadQueue.running.isNotEmpty()

    private fun updateIfDue(context: Context) {
        if (busy()) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        if (now - prefs.getLong(LAST_UPDATE, 0) < UPDATE_INTERVAL_MS) return
        try {
            YoutubeDL.getInstance().updateYoutubeDL(context, YoutubeDL.UpdateChannel.STABLE)
            prefs.edit().putLong(LAST_UPDATE, now).apply()
        } catch (_: Exception) {
            // Offline or rate limited: keep the current version and try again next launch.
        }
    }

    suspend fun fetchInfo(context: Context, url: String): String {
        ensureReady(context)
        return withContext(Dispatchers.IO) {
            reading {
                val request = baseRequest(context, url)
                request.addOption("--dump-single-json")
                request.addOption("--no-playlist")
                YoutubeDL.getInstance().execute(request).out
            }
        }
    }

    /** A playlist's entries as one JSON document, without reading each video's formats. */
    suspend fun fetchPlaylist(context: Context, url: String): String {
        ensureReady(context)
        return withContext(Dispatchers.IO) {
            reading {
                val request = baseRequest(context, url)
                request.addOption("--flat-playlist")
                request.addOption("--dump-single-json")
                request.addOption("--yes-playlist")
                YoutubeDL.getInstance().execute(request).out
            }
        }
    }

    /** Downloads into [workDir] and returns the finished file. Blocks until yt-dlp exits. */
    fun download(
        context: Context,
        spec: DownloadSpec,
        workDir: File,
        processId: String,
        onProgress: (Float, Long, String) -> Unit,
    ): File {
        workDir.mkdirs()
        awaitUpdate()
        // Each download writes its own copy of the cache, so jobs running side by
        // side never write the same files; the shared one is kept fresh by fetchInfo.
        val cache = File(workDir, ".cache")
        if (!cache.exists()) runCatching { sharedCache(context).takeIf { it.exists() }?.copyRecursively(cache, overwrite = true) }
        val request = baseRequest(context, spec.url, cache)
        buildArgs(spec, workDir).forEach { (key, value) ->
            if (value == null) request.addOption(key) else request.addOption(key, value)
        }
        YoutubeDL.getInstance().execute(request, processId, onProgress)
        return workDir.listFiles()
            ?.filter { it.isFile && !it.name.endsWith(".part") && !it.name.endsWith(".ytdl") }
            ?.maxByOrNull { it.length() }
            ?: throw IllegalStateException("yt-dlp finished without an output file")
    }

    private fun sharedCache(context: Context) = File(context.cacheDir, "yt-dlp")

    private fun baseRequest(context: Context, url: String, cache: File = sharedCache(context)) = YoutubeDLRequest(url).apply {
        addOption("--cache-dir", cache.absolutePath)
        // YouTube's challenge solver scripts are fetched from yt-dlp's own repository and cached.
        addOption("--remote-components", "ejs:github")
        addOption("--no-mtime")
    }

    internal fun buildArgs(spec: DownloadSpec, workDir: File): List<Pair<String, String?>> {
        val args = mutableListOf<Pair<String, String?>>(
            "-f" to spec.formatSelector,
            "-o" to File(workDir, "%(title).150B [%(id)s].%(ext)s").absolutePath,
            "--no-playlist" to null,
            "--newline" to null,
            "--embed-metadata" to null,
        )
        val start = spec.clipStart
        val end = spec.clipEnd
        if (start != null || end != null) {
            args += "--download-sections" to "*${start ?: 0}-${end ?: "inf"}"
            args += "--force-keyframes-at-cuts" to null
        }
        // Playlist entries: a pause between requests, so a run of them looks less like a bot.
        if (spec.paced == true) args += "--sleep-requests" to "1.5"
        if (spec.sponsorBlock == true) args += "--sponsorblock-remove" to "sponsor,selfpromo,interaction"
        if (spec.embedThumbnail == true) {
            args += "--embed-thumbnail" to null
            args += "--convert-thumbnails" to "jpg"
        }
        if (spec.subtitles == true && spec.kind == MediaKind.VIDEO) {
            args += "--embed-subs" to null
            // The phone's language first, then English, since many videos only have English.
            val lang = java.util.Locale.getDefault().language
            args += "--sub-langs" to if (lang.isBlank() || lang == "en") "en.*,-live_chat" else "$lang.*,en.*,-live_chat"
        }
        when (spec.kind) {
            MediaKind.VIDEO -> args += "--merge-output-format" to "mp4/mkv"
            MediaKind.AUDIO -> {
                args += "-x" to null
                args += "--audio-format" to (spec.audioFormat ?: "m4a")
                spec.audioBitrate?.let { args += "--audio-quality" to "${it}K" }
            }
            // Photos go through GalleryEngine, never yt-dlp.
            MediaKind.IMAGE -> Unit
        }
        return args
    }
}
