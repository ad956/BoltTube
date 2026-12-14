package dev.bolttube.work

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.os.Build
import android.net.Uri
import android.provider.OpenableColumns
import androidx.core.app.NotificationCompat
import dev.bolttube.engine.Converter
import dev.bolttube.engine.Envelope
import dev.bolttube.engine.GalleryEngine
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequest
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.yausername.youtubedl_android.YoutubeDL
import dev.bolttube.MainActivity
import dev.bolttube.R
import dev.bolttube.bridge.DownloadSpec
import dev.bolttube.bridge.JobState
import dev.bolttube.bridge.JobUpdate
import dev.bolttube.bridge.MediaKind
import dev.bolttube.engine.YtDlpEngine
import dev.bolttube.save.MediaStoreSaver
import dev.bolttube.widget.SavingWidget
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.delay

/** The app's state colours (lib/core/tokens.dart Hue), for notifications. */
internal object Hue {
    const val SAVING = 0xFF7CC4FF.toInt() // sky
    const val DONE = 0xFF6FE3B4.toInt() // mint
    const val FAILED = 0xFFFF8C9E.toInt() // pink
    const val PAUSED = 0xFFFFD36E.toInt() // yellow
}

class DownloadWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {

    /**
     * This run's own input. WorkManager hands a finished worker's output to the
     * next one on its chain as input, so the job id is read from this work's own
     * tag, which nothing upstream can change. Before outputs had keys of their
     * own, a post's or playlist's later items read the first item's id here and
     * skipped as "done" without saving anything.
     */
    private val input: Data = Data.Builder()
        .putAll(inputData)
        .apply { jobTag(params.tags)?.let { putString(KEY_JOB, it) } }
        .build()
    private val spec = specFrom(input)
    private val jobId = spec.jobId
    private val notificationId = jobId.hashCode()

    /** The last percent shown, for the paused card. */
    private var lastPercent = 0

    /** The job's still for the notification's large icon, once the widget has cached it. */
    private var still: Bitmap? = null

    override suspend fun getForegroundInfo(): ForegroundInfo = foregroundInfo(preparing())

    private val runId = params.tags.firstOrNull { it.startsWith(RUN_TAG) }?.removePrefix(RUN_TAG) ?: input.getString(KEY_RUN)

    /** When yt-dlp last printed a line, for the stall check. */
    @Volatile private var lastOutput = 0L

    /** Past the download, into joining or converting, where long silences are normal. */
    @Volatile private var joining = false

    /** The stall check ended yt-dlp. */
    @Volatile private var stalled = false

    override suspend fun doWork(): Result {
        val context = applicationContext
        // Paused, cancelled or queued again while this run waited: end quietly,
        // so the chain moves on. The app already heard the new state.
        if (!DownloadQueue.isCurrent(context, jobId, runId)) return skipped()
        DownloadQueue.running.add(jobId)
        // A stop that landed between the check and the add.
        if (!DownloadQueue.isCurrent(context, jobId, runId)) {
            DownloadQueue.running.remove(jobId)
            return skipped()
        }
        updateSummary(context)
        return try {
            work()
        } finally {
            DownloadQueue.running.remove(jobId)
            stopReasons.remove(jobId)
            updateSummary(context)
        }
    }

    private fun skipped() =
        Result.success(result(DownloadQueue.stoppedState(applicationContext, jobId) ?: JobState.CANCELED).build())

    /** Throws when the user paused or cancelled between steps. */
    private fun checkStop() {
        if (stopReasons.containsKey(jobId)) throw InterruptedException("stopped")
    }

    private suspend fun work(): Result {
        val workDir = workDir(applicationContext, jobId)
        // A resumed or retried job replaces its paused or failed card.
        manager().cancel(resultId(jobId))
        setForeground(foregroundInfo(preparing()))
        // The widget shows the still beside the time left; fetched once, off the main thread.
        SavingWidget.cacheStill(applicationContext, jobId, spec.thumbnail)
        still = SavingWidget.still(applicationContext, jobId)
        emit(JobState.QUEUED, 0.0)
        return try {
            YtDlpEngine.ensureReady(applicationContext)
            checkStop()
            var lastEmit = 0L
            var state = JobState.DOWNLOADING
            val source = spec.sourceUri
            var file = if (source != null) {
                withContext(Dispatchers.IO) { copyIn(Uri.parse(source), workDir) }
            } else {
                downloadKillable(workDir) { progress, eta, line ->
                    if (line.startsWith("[Merger]") || line.startsWith("[ExtractAudio]") ||
                        line.startsWith("[FixupM") || line.startsWith("[Metadata]")) {
                        state = JobState.POSTPROCESSING
                    }
                    val now = System.currentTimeMillis()
                    if (now - lastEmit > 300) {
                        lastEmit = now
                        val speed = parseSpeed(line)
                        emit(state, progress.toDouble().coerceIn(0.0, 100.0), eta, speed)
                        notify(
                            if (state == JobState.POSTPROCESSING) finishing() else downloading(progress, eta, speed),
                        )
                    }
                }
            }
            checkStop()
            spec.convertPreset?.let { preset ->
                emit(JobState.POSTPROCESSING, 0.0)
                val input = file
                file = withContext(Dispatchers.IO) {
                    Converter.convert(applicationContext, input, preset, { p ->
                        val now = System.currentTimeMillis()
                        if (now - lastEmit > 300) {
                            lastEmit = now
                            emit(JobState.POSTPROCESSING, p.toDouble())
                            notify(converting(p))
                        }
                    }, { isStopped || stopReasons.containsKey(jobId) })
                }
                input.delete()
            }
            checkStop()
            emit(JobState.SAVING, 100.0)
            notify(saving())
            val size = file.length()
            // Songs get their loudness now, while the file is still a path, for the player's meter.
            if (spec.kind == MediaKind.AUDIO) {
                val f = file
                withContext(Dispatchers.IO) { runCatching { Envelope.compute(applicationContext, f, jobId) } }
            }
            val saved = withContext(Dispatchers.IO) { MediaStoreSaver.save(applicationContext, file, spec.kind) }
            workDir.deleteRecursively()
            JobBus.emit(
                JobUpdate(
                    jobId = jobId,
                    state = JobState.DONE,
                    percent = 100.0,
                    mediaUri = saved.uri.toString(),
                    fileName = saved.name,
                    folder = saved.folder,
                    sizeBytes = size,
                ),
            )
            SavingWidget.onSaved(applicationContext, jobId, spec.title, size)
            notifyResult(
                card(Hue.DONE, applicationContext.getString(R.string.saved_to, saved.folder))
                    // A tap opens the Library on this file; Open plays it elsewhere.
                    .setContentIntent(showSavedIntent())
                    .addAction(0, applicationContext.getString(R.string.action_open), openFileIntent(saved.uri)),
            )
            Result.success(
                ended(JobState.DONE, DownloadQueue.Saved(saved.uri.toString(), saved.name, saved.folder, size))
                    .putString(KEY_URI, saved.uri.toString())
                    .putString(KEY_NAME, saved.name)
                    .putString(KEY_FOLDER, saved.folder)
                    .putLong(KEY_SIZE, size)
                    .build(),
            )
        } catch (e: Exception) {
            val stop = stopReasons.remove(jobId)
            if (stop == null && isStopped) {
                // The system stopped the worker (the network went, or a quota): it
                // runs again by itself, so keep the partial files and say it waits.
                emit(JobState.WAITING_NETWORK, lastPercent.toDouble())
                return Result.retry()
            }
            if (stop == JobState.PAUSED) {
                // Partial files stay so a resume continues where it stopped.
                emit(JobState.PAUSED, 0.0)
                notifyResult(
                    card(Hue.PAUSED, applicationContext.getString(R.string.paused_at, lastPercent))
                        .addAction(0, applicationContext.getString(R.string.action_resume), DownloadActions.resume(applicationContext, jobId, input))
                        .addAction(0, applicationContext.getString(R.string.action_cancel), DownloadActions.cancel(applicationContext, jobId)),
                )
                return Result.success(ended(JobState.PAUSED).build())
            }
            workDir.deleteRecursively()
            if (stop == JobState.CANCELED) {
                emit(JobState.CANCELED, 0.0)
                return Result.success(ended(JobState.CANCELED).build())
            }
            val message = if (stalled) STALLED else e.message ?: e.javaClass.simpleName
            SavingWidget.onStopped(applicationContext, jobId)
            JobBus.emit(JobUpdate(jobId = jobId, state = JobState.FAILED, percent = 0.0, error = message))
            notifyResult(
                card(Hue.FAILED, applicationContext.getString(R.string.couldnt_save, applicationContext.getString(failReason(message))))
                    .addAction(0, applicationContext.getString(R.string.action_retry), DownloadActions.resume(applicationContext, jobId, input)),
            )
            // Success to WorkManager with FAILED inside: a failure would fail every job queued behind it.
            Result.success(ended(JobState.FAILED).putString(KEY_ERROR, message.take(4000)).build())
        }
    }

    /**
     * Runs yt-dlp off the default dispatcher (it blocks for the whole download)
     * and kills its process if this worker is cancelled, so it can't run on.
     */
    private suspend fun downloadKillable(workDir: File, onProgress: (Float, Long, String) -> Unit): File = coroutineScope {
        var done = false
        lastOutput = System.currentTimeMillis()
        // yt-dlp that prints nothing for minutes while downloading has hung (a dead
        // connection it never gives up on): end it, so the jobs behind it move on.
        val stallWatch = if (spec.kind == MediaKind.IMAGE) null else launch {
            while (true) {
                delay(STALL_CHECK_MS)
                if (!joining && System.currentTimeMillis() - lastOutput > STALL_MS) {
                    stalled = true
                    YoutubeDL.getInstance().destroyProcessById(jobId)
                    break
                }
            }
        }
        val watcher = launch {
            try {
                awaitCancellation()
            } finally {
                if (!done) {
                    YoutubeDL.getInstance().destroyProcessById(jobId)
                    GalleryEngine.destroy(jobId)
                }
            }
        }
        try {
            withContext(Dispatchers.IO) {
                if (spec.kind == MediaKind.IMAGE) {
                    // gallery-dl reports no percent: the card shows a moving bar until the file lands.
                    GalleryEngine.download(applicationContext, spec.url, spec.formatSelector.toIntOrNull() ?: 1, workDir, jobId)
                } else {
                    YtDlpEngine.download(applicationContext, spec, workDir, jobId) { progress, eta, line ->
                        lastOutput = System.currentTimeMillis()
                        // Joining and converting print little while ffmpeg works: not a stall.
                        if (line.startsWith("[Merger]") || line.startsWith("[ExtractAudio]") || line.startsWith("[VideoConvertor]") ||
                            line.startsWith("[FixupM") || line.startsWith("[Metadata]") || line.startsWith("[EmbedThumbnail]")) {
                            joining = true
                        }
                        onProgress(progress, eta, line)
                    }
                }
            }
        } finally {
            done = true
            stallWatch?.cancel()
            watcher.cancel()
        }
    }

    /** Copies a saved file into the job folder so ffmpeg can read it by path. */
    private fun copyIn(uri: Uri, workDir: File): File {
        workDir.mkdirs()
        val name = applicationContext.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: "input.mp4"
        val target = File(workDir, name.replace('/', '_'))
        applicationContext.contentResolver.openInputStream(uri)?.use { input ->
            target.outputStream().use { input.copyTo(it) }
        } ?: throw IllegalStateException("The saved file could not be opened")
        return target
    }

    /** The run's last word: kept for the app, then handed to WorkManager. */
    private fun ended(state: JobState, saved: DownloadQueue.Saved? = null): Data.Builder {
        DownloadQueue.finish(applicationContext, jobId, runId, state, saved)
        return result(state)
    }

    private fun result(state: JobState) = Data.Builder().putString(KEY_OUT_JOB, jobId).putInt(KEY_STATE, state.raw)

    private fun emit(state: JobState, percent: Double, eta: Long? = null, speed: Long? = null) {
        if (state == JobState.CANCELED) {
            SavingWidget.onStopped(applicationContext, jobId)
        } else {
            SavingWidget.onProgress(applicationContext, jobId, spec.title, state, percent, eta?.takeIf { it >= 0 })
        }
        JobBus.emit(
            JobUpdate(
                jobId = jobId,
                state = state,
                percent = percent,
                etaSec = eta?.takeIf { it >= 0 },
                speedBps = speed,
            ),
        )
    }

    // The ongoing card: title, one status line, the bar, and its buttons. The
    // colour is the state's: sky while saving, mint done, pink failed, yellow paused.

    private fun ongoing(text: String, percent: Int?, pausable: Boolean, sub: String? = null): Notification {
        val b = base(Hue.SAVING, text)
            .setSubText(sub)
            .setProgress(100, percent ?: 0, percent == null)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setGroup(GROUP)
        if (pausable) b.addAction(0, applicationContext.getString(R.string.action_pause), DownloadActions.pause(applicationContext, jobId))
        b.addAction(0, applicationContext.getString(R.string.action_cancel), DownloadActions.cancel(applicationContext, jobId))
        return b.build()
    }

    private fun preparing() = ongoing(applicationContext.getString(R.string.preparing).trimEnd('.'), null, spec.sourceUri == null)

    private fun downloading(progress: Float, eta: Long?, speed: Long?): Notification {
        val p = progress.toInt().coerceIn(0, 100)
        lastPercent = p
        val left = eta?.takeIf { it > 0 }?.let { applicationContext.getString(R.string.time_left, clock(it)) }
        // At large text the speed moves up beside "now", so the line never wraps or cuts.
        val large = applicationContext.resources.configuration.fontScale >= 1.3f
        val sub = if (large) speed?.takeIf { it > 0 }?.let(::speedText) else null
        return ongoing(statusLine(p, left, if (large) null else speed), p, true, sub)
    }

    /** yt-dlp merging or tagging: no percent to show, and pausing would lose the merge. */
    private fun finishing() = ongoing(applicationContext.getString(R.string.finishing), null, false)

    private fun converting(progress: Float): Notification {
        val p = progress.toInt().coerceIn(0, 100)
        return ongoing(applicationContext.getString(R.string.converting, p), p, false)
    }

    private fun saving() = base(Hue.SAVING, applicationContext.getString(R.string.saving_file))
        .setGroup(GROUP)
        .setProgress(100, 0, true)
        .setOngoing(true)
        .setOnlyAlertOnce(true)
        .setSilent(true)
        .build()

    /** Done, paused or failed: stays after the foreground card goes, and opens the app on tap. */
    private fun card(colour: Int, text: String) = base(colour, text).setAutoCancel(true)

    private fun base(colour: Int, text: String) = NotificationCompat.Builder(applicationContext, CHANNEL_ID)
        .setSmallIcon(R.drawable.ic_stat_bolttube)
        .setColor(colour)
        .setContentTitle(spec.title)
        .setContentText(text)
        // Expanded, the line may wrap, so time left and speed survive large text.
        .setStyle(NotificationCompat.BigTextStyle().bigText(text))
        .setLargeIcon(still)
        .setContentIntent(openAppIntent())

    private fun foregroundInfo(n: Notification): ForegroundInfo {
        ensureChannel(applicationContext)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ForegroundInfo(notificationId, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            ForegroundInfo(notificationId, n)
        }
    }

    private fun notify(n: Notification) {
        manager().notify(notificationId, n)
    }

    private fun notifyResult(b: NotificationCompat.Builder) {
        // A different id, so the result stays after the foreground notification is removed.
        manager().notify(resultId(jobId), b.build())
    }

    /** Open plays the saved file in the app the phone picks for it. */
    private fun openFileIntent(uri: Uri): PendingIntent {
        val type = applicationContext.contentResolver.getType(uri)
        val view = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, type)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        return PendingIntent.getActivity(
            applicationContext,
            ("open$jobId").hashCode(),
            view,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /** Opens the app's Library on this job's file, even if the app was closed. */
    private fun showSavedIntent(): PendingIntent = PendingIntent.getActivity(
        applicationContext,
        ("saved$jobId").hashCode(),
        Intent(applicationContext, MainActivity::class.java)
            .setAction(MainActivity.ACTION_SHOW_SAVED)
            .putExtra(MainActivity.EXTRA_JOB, jobId)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun openAppIntent(): PendingIntent = PendingIntent.getActivity(
        applicationContext,
        0,
        Intent(applicationContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun manager() =
        applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    companion object {
        private const val CHANNEL_ID = "downloads"
        private const val KEY_JOB = "job"
        private const val KEY_URL = "url"
        private const val KEY_TITLE = "title"
        private const val KEY_KIND = "kind"
        private const val KEY_FORMAT = "format"
        private const val KEY_AUDIO_FORMAT = "audio_format"
        private const val KEY_AUDIO_BITRATE = "audio_bitrate"
        private const val KEY_WIFI = "wifi"
        private const val KEY_PRESET = "preset"
        private const val KEY_CLIP_START = "clip_start"
        private const val KEY_CLIP_END = "clip_end"
        private const val KEY_SUBS = "subs"
        private const val KEY_SPONSOR = "sponsor"
        private const val KEY_THUMB = "thumb"
        private const val KEY_SOURCE = "source"
        private const val KEY_STILL = "still"
        private const val KEY_PACED = "paced"
        const val KEY_RUN = "run"
        private const val GROUP = "downloads"
        private const val SUMMARY_ID = 0x5A7E

        // A run's output. These names must never match an input key above:
        // WorkManager merges a finished run's output into the next run's input
        // on the same chain, and a shared name would overwrite that run's own.
        const val KEY_STATE = "out_state"
        const val KEY_URI = "out_uri"
        const val KEY_NAME = "out_name"
        const val KEY_FOLDER = "out_folder"
        const val KEY_SIZE = "out_size"
        const val KEY_ERROR = "out_error"
        private const val KEY_OUT_JOB = "out_job"

        /**
         * The job id among a work's tags: "download", the worker's class name,
         * "run:<id>" and the job id; only the id has no dot or colon.
         */
        fun jobTag(tags: Collection<String>): String? = tags.firstOrNull { it != "download" && '.' !in it && ':' !in it }

        private val stopReasons = ConcurrentHashMap<String, JobState>()
        private val speedPattern = Regex("""at\s+([\d.]+)(K|M|G)?i?B/s""")

        fun workDir(context: Context, jobId: String) = File(context.cacheDir, "jobs/$jobId")

        /** The id of a job's done, paused or failed card; the ongoing card uses the job id's hash. */
        fun resultId(jobId: String) = jobId.hashCode() + 1

        /**
         * Why a download failed, in the app's words: the same patterns, in the
         * same order, as lib/core/errors.dart, so the card and the app agree.
         */
        internal fun failReason(raw: String): Int = failRules.firstOrNull { it.first.containsMatchIn(raw) }?.second ?: R.string.fail_unknown

        private val failRules = listOf(
            Regex("confirm you.re not a bot", RegexOption.IGNORE_CASE) to R.string.fail_bot,
            Regex("""\bDRM\b""") to R.string.fail_drm,
            Regex(
                "private video|video unavailable|has been removed|no longer available|account associated with this video has been terminated",
                RegexOption.IGNORE_CASE,
            ) to R.string.fail_private,
            Regex("instagram.*(login required|rate.?limit|log in)|(login required|rate.?limit).*instagram", RegexOption.IGNORE_CASE) to R.string.fail_login,
            Regex(
                "HTTP Error 403|nsig extraction failed|signature extraction failed|Requested format is not available|n challenge solving failed",
                RegexOption.IGNORE_CASE,
            ) to R.string.fail_site,
            Regex("Unsupported URL", RegexOption.IGNORE_CASE) to R.string.fail_unsupported,
            Regex("No space left|ENOSPC", RegexOption.IGNORE_CASE) to R.string.fail_space,
            Regex(
                "Unable to download webpage|getaddrinfo|Name or service not known|timed out|Connection (reset|refused)|Network is unreachable|No address associated with hostname",
                RegexOption.IGNORE_CASE,
            ) to R.string.fail_network,
        )

        /** "62% · 0:42 left · 3.1 MB/s"; parts yt-dlp has not reported yet are left out. */
        internal fun statusLine(percent: Int, left: String?, speedBps: Long?) =
            listOfNotNull("$percent%", left, speedBps?.takeIf { it > 0 }?.let(::speedText)).joinToString(" · ")

        internal fun speedText(bps: Long): String {
            val kb = bps / 1024.0
            return when {
                // A no-break space keeps the number on the unit's line.
                kb >= 1024 * 1024 -> "%.1f\u00A0GB/s".format(java.util.Locale.US, kb / (1024 * 1024))
                kb >= 1024 -> "%.1f\u00A0MB/s".format(java.util.Locale.US, kb / 1024)
                else -> "${kb.toInt().coerceAtLeast(1)}\u00A0KB/s"
            }
        }

        /** 0:42, 12:05 or 1:02:03, as the app writes time left. */
        internal fun clock(seconds: Long): String {
            val h = seconds / 3600
            val m = seconds % 3600 / 60
            val s = seconds % 60
            return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
        }

        fun enqueue(context: Context, spec: DownloadSpec): String {
            val runId = java.util.UUID.randomUUID().toString()
            val data = Data.Builder()
                .putString(KEY_JOB, spec.jobId)
                .putString(KEY_URL, spec.url)
                .putString(KEY_TITLE, spec.title)
                .putInt(KEY_KIND, spec.kind.raw)
                .putString(KEY_FORMAT, spec.formatSelector)
                .putString(KEY_AUDIO_FORMAT, spec.audioFormat)
                .putLong(KEY_AUDIO_BITRATE, spec.audioBitrate ?: -1L)
                .putBoolean(KEY_WIFI, spec.wifiOnly)
                .putString(KEY_PRESET, spec.convertPreset)
                .putLong(KEY_CLIP_START, spec.clipStart ?: -1L)
                .putLong(KEY_CLIP_END, spec.clipEnd ?: -1L)
                .putBoolean(KEY_SUBS, spec.subtitles == true)
                .putBoolean(KEY_SPONSOR, spec.sponsorBlock == true)
                .putBoolean(KEY_THUMB, spec.embedThumbnail == true)
                .putString(KEY_SOURCE, spec.sourceUri)
                .putString(KEY_STILL, spec.thumbnail)
                .putBoolean(KEY_PACED, spec.paced == true)
                .putString(KEY_RUN, runId)
                .build()
            DownloadQueue.enqueue(context, spec.jobId, runId, spec.wifiOnly, data, ::request)
            JobBus.emit(JobUpdate(jobId = spec.jobId, state = JobState.QUEUED, percent = 0.0))
            return spec.jobId
        }

        /** The WorkManager request for a run, from its input. */
        internal fun request(data: Data): OneTimeWorkRequest {
            val network = if (data.getBoolean(KEY_WIFI, false)) NetworkType.UNMETERED else NetworkType.CONNECTED
            val runId = data.getString(KEY_RUN)
            val jobId = data.getString(KEY_JOB) ?: error("no job id")
            return OneTimeWorkRequestBuilder<DownloadWorker>()
                .setInputData(data)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(network).build())
                // A run the system stopped (the network went) tries again soon, not after
                // WorkManager's default doubling wait, which grows to hours and holds the chain.
                .setBackoffCriteria(BackoffPolicy.LINEAR, RETRY_SECONDS, TimeUnit.SECONDS)
                .addTag("download")
                .addTag(jobId)
                .addTag(RUN_TAG + runId)
                .build()
        }

        private const val RETRY_SECONDS = 15L

        /** No line from yt-dlp for this long, before joining, ends the run. */
        internal const val STALL_MS = 5 * 60_000L
        private const val STALL_CHECK_MS = 30_000L

        /** Reads as a network failure, so the card says to check the connection and retry. */
        internal const val STALLED = "Download stalled: timed out with no data for 5 minutes"

        /** Appends again any run whose append was lost with its process. */
        fun recover(context: Context) = DownloadQueue.recover(
            context,
            hasRun = { wm, runId -> wm.getWorkInfosByTag(RUN_TAG + runId).get().isNotEmpty() },
            build = ::request,
        )

        /** Marks a WorkInfo's run: "run:<id>". */
        const val RUN_TAG = "run:"

        fun stop(context: Context, jobId: String, reason: JobState) {
            if (jobId in DownloadQueue.running) {
                // The worker reports the state itself: yt-dlp is killed now, and
                // setup, convert and save check between steps.
                stopReasons[jobId] = reason
                YoutubeDL.getInstance().destroyProcessById(jobId)
                GalleryEngine.destroy(jobId)
                return
            }
            // Waiting, paused or failed: forget the run, so a waiting worker skips.
            // Its chain is never cancelled, so the jobs behind it keep going.
            DownloadQueue.stopWaiting(context, jobId, reason)
            if (reason == JobState.CANCELED) {
                workDir(context, jobId).deleteRecursively()
                SavingWidget.onStopped(context, jobId)
                (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(resultId(jobId))
            }
            JobBus.emit(JobUpdate(jobId = jobId, state = reason, percent = 0.0))
        }

        /** Two or more downloads: one summary card groups their progress cards. */
        private fun updateSummary(context: Context) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val n = DownloadQueue.running.size
            if (n < 2) {
                manager.cancel(SUMMARY_ID)
                return
            }
            ensureChannel(context)
            val text = context.getString(R.string.downloads_running, n)
            manager.notify(
                SUMMARY_ID,
                NotificationCompat.Builder(context, CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_stat_bolttube)
                    .setColor(Hue.SAVING)
                    .setContentTitle(text)
                    .setGroup(GROUP)
                    .setGroupSummary(true)
                    .setOngoing(true)
                    .setSilent(true)
                    .setOnlyAlertOnce(true)
                    .build(),
            )
        }

        internal fun parseSpeed(line: String): Long? {
            val m = speedPattern.find(line) ?: return null
            val value = m.groupValues[1].toDoubleOrNull() ?: return null
            val scale = when (m.groupValues[2]) {
                "K" -> 1024.0
                "M" -> 1024.0 * 1024
                "G" -> 1024.0 * 1024 * 1024
                else -> 1.0
            }
            return (value * scale).toLong()
        }

        internal fun specFrom(data: Data) = DownloadSpec(
            jobId = data.getString(KEY_JOB)!!,
            url = data.getString(KEY_URL)!!,
            title = data.getString(KEY_TITLE) ?: "",
            kind = MediaKind.ofRaw(data.getInt(KEY_KIND, 0)) ?: MediaKind.VIDEO,
            formatSelector = data.getString(KEY_FORMAT)!!,
            audioFormat = data.getString(KEY_AUDIO_FORMAT),
            audioBitrate = data.getLong(KEY_AUDIO_BITRATE, -1).takeIf { it > 0 },
            wifiOnly = data.getBoolean(KEY_WIFI, false),
            convertPreset = data.getString(KEY_PRESET),
            clipStart = data.getLong(KEY_CLIP_START, -1).takeIf { it >= 0 },
            clipEnd = data.getLong(KEY_CLIP_END, -1).takeIf { it >= 0 },
            subtitles = data.getBoolean(KEY_SUBS, false),
            sponsorBlock = data.getBoolean(KEY_SPONSOR, false),
            embedThumbnail = data.getBoolean(KEY_THUMB, false),
            sourceUri = data.getString(KEY_SOURCE),
            thumbnail = data.getString(KEY_STILL),
            paced = data.getBoolean(KEY_PACED, false),
        )

        private fun ensureChannel(context: Context) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, context.getString(R.string.channel_downloads), NotificationManager.IMPORTANCE_LOW),
            )
        }
    }
}
