package dev.bolttube.bridge

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.os.StatFs
import android.provider.Settings
import androidx.work.WorkInfo
import androidx.work.WorkManager
import com.yausername.youtubedl_android.YoutubeDL
import dev.bolttube.R
import dev.bolttube.engine.Envelope
import dev.bolttube.engine.GalleryEngine
import dev.bolttube.engine.YtDlpEngine
import dev.bolttube.work.DownloadQueue
import dev.bolttube.work.DownloadWorker
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Bridge methods that need no activity. [MainActivity] adds the ones that do. */
open class EngineApiImpl(private val context: Context) : EngineApi {

    override suspend fun init(): String = wrap { YtDlpEngine.ensureReady(context) }

    override suspend fun fetchInfo(url: String): String = wrap { YtDlpEngine.fetchInfo(context, url) }

    override suspend fun fetchPlaylist(url: String): String = wrap { YtDlpEngine.fetchPlaylist(context, url) }

    override suspend fun fetchGallery(url: String): String = wrap { GalleryEngine.fetch(context, url) }

    override fun enqueue(spec: DownloadSpec): String = DownloadWorker.enqueue(context, spec)

    override fun setParallel(slots: Long) = DownloadQueue.setSlots(context, slots.toInt())

    override suspend fun loudness(jobId: String, uri: String): ByteArray? = withContext(Dispatchers.IO) {
        runCatching { Envelope.forSaved(context, jobId, uri) }.getOrNull()
    }

    override fun pause(jobId: String) = DownloadWorker.stop(context, jobId, JobState.PAUSED)

    override fun cancel(jobId: String) = DownloadWorker.stop(context, jobId, JobState.CANCELED)

    override suspend fun listJobs(): List<JobUpdate> = withContext(Dispatchers.IO) {
        // A download queued just before the app's process died never reached a chain: queue it again.
        DownloadWorker.recover(context)
        // Tags are "download", the worker class name, "run:<id>" and the job id;
        // only the id has no dot or colon. A resumed job has one WorkInfo per run.
        val byJob = WorkManager.getInstance(context).getWorkInfosByTag("download").get()
            .groupBy { info -> DownloadWorker.jobTag(info.tags) }
        // Just enqueued: the chain append may not have landed yet, so it is queued, not lost.
        val fresh = (DownloadQueue.currentJobs(context) - byJob.keys.filterNotNull().toSet())
            .map { JobUpdate(jobId = it, state = JobState.QUEUED, percent = 0.0) }
        // Finished long enough ago that WorkManager pruned it: its file is still on record.
        val pruned = DownloadQueue.allSaved(context)
            .filterKeys { it !in byJob.keys }
            .map { (jobId, saved) -> doneUpdate(jobId, saved) }
        fresh + pruned + byJob.mapNotNull { (jobId, infos) ->
            if (jobId == null) return@mapNotNull null
            // Ended, or paused or cancelled while it waited (its worker skipped): say so.
            // A finished job also says where its file went, or the app would keep a
            // "done" row with no file and offer to download it again.
            DownloadQueue.stoppedState(context, jobId)?.let { stopped ->
                if (stopped == JobState.DONE) {
                    val saved = DownloadQueue.saved(context, jobId)
                        ?: savedFrom(infos.lastOrNull { it.state == WorkInfo.State.SUCCEEDED }?.outputData)
                    if (saved != null) return@mapNotNull doneUpdate(jobId, saved)
                } else {
                    return@mapNotNull JobUpdate(jobId = jobId, state = stopped, percent = 0.0)
                }
            }
            val current = DownloadQueue.currentRun(context, jobId)
            val runOf = { i: WorkInfo -> i.tags.firstOrNull { it.startsWith(DownloadWorker.RUN_TAG) }?.removePrefix(DownloadWorker.RUN_TAG) }
            // Resumed, and the new run's append has not landed yet: the old run's result is stale.
            if (current != null && infos.none { runOf(it) == current }) {
                return@mapNotNull JobUpdate(jobId = jobId, state = JobState.QUEUED, percent = 0.0)
            }
            val info = DownloadQueue.pickInfo(infos, current, runOf) ?: return@mapNotNull null
            val out = info.outputData
            val saved = savedFrom(out)
            val state = when (info.state) {
                WorkInfo.State.ENQUEUED, WorkInfo.State.BLOCKED -> JobState.QUEUED
                WorkInfo.State.RUNNING -> JobState.DOWNLOADING
                WorkInfo.State.CANCELLED -> JobState.CANCELED
                WorkInfo.State.FAILED -> JobState.FAILED
                WorkInfo.State.SUCCEEDED -> JobState.ofRaw(outInt(out, DownloadWorker.KEY_STATE, "state", -1)) ?: JobState.FAILED
            }
            // Done means a saved file. A run that says done with none (it skipped,
            // or an older build passed it another job's result) saved nothing:
            // the row offers a retry instead of a file that was never there.
            if (state == JobState.DONE && saved == null) {
                return@mapNotNull JobUpdate(jobId = jobId, state = JobState.FAILED, percent = 0.0, error = NO_FILE)
            }
            JobUpdate(
                jobId = jobId,
                state = state,
                percent = if (state == JobState.DONE) 100.0 else 0.0,
                error = outString(out, DownloadWorker.KEY_ERROR, "error"),
                mediaUri = saved?.uri,
                fileName = saved?.name,
                folder = saved?.folder,
                sizeBytes = saved?.size?.takeIf { it > 0 },
            )
        }
    }

    // A build before outputs had keys of their own wrote "state", "uri" and so on.
    private fun outString(out: androidx.work.Data, key: String, legacy: String) = out.getString(key) ?: out.getString(legacy)

    private fun outInt(out: androidx.work.Data, key: String, legacy: String, missing: Int) =
        if (out.keyValueMap.containsKey(key)) out.getInt(key, missing) else out.getInt(legacy, missing)

    private fun outLong(out: androidx.work.Data, key: String, legacy: String) =
        if (out.keyValueMap.containsKey(key)) out.getLong(key, 0) else out.getLong(legacy, 0)

    private fun savedFrom(out: androidx.work.Data?): DownloadQueue.Saved? {
        if (out == null) return null
        val uri = outString(out, DownloadWorker.KEY_URI, "uri") ?: return null
        return DownloadQueue.Saved(uri, outString(out, DownloadWorker.KEY_NAME, "name"), outString(out, DownloadWorker.KEY_FOLDER, "folder"), outLong(out, DownloadWorker.KEY_SIZE, "size"))
    }

    private fun doneUpdate(jobId: String, saved: DownloadQueue.Saved) = JobUpdate(
        jobId = jobId,
        state = JobState.DONE,
        percent = 100.0,
        mediaUri = saved.uri,
        fileName = saved.name,
        folder = saved.folder,
        sizeBytes = saved.size.takeIf { it > 0 },
    )

    override suspend fun updateEngine(): String = wrap {
        // Replacing yt-dlp under a running download would break it.
        if (YtDlpEngine.busy()) throw FlutterError("busy", context.getString(R.string.update_busy), null)
        YtDlpEngine.ensureReady(context)
        withContext(Dispatchers.IO) {
            YoutubeDL.getInstance().updateYoutubeDL(context, YoutubeDL.UpdateChannel.STABLE)
            YoutubeDL.getInstance().version(context) ?: ""
        }
    }

    override fun takePendingSharedUrl(): String? = null

    override fun requestNotifications() {}

    override fun openFile(uri: String) {
        val parsed = Uri.parse(uri)
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(parsed, context.contentResolver.getType(parsed))
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    override fun shareFiles(uris: List<String>) {
        val parsed = ArrayList(uris.map(Uri::parse))
        val type = parsed.mapNotNull { context.contentResolver.getType(it) }.distinct()
            .singleOrNull() ?: "*/*"
        val send = if (parsed.size == 1) {
            Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, parsed[0])
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, parsed)
        }.setType(type).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        context.startActivity(
            Intent.createChooser(send, context.getString(R.string.share_files))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }

    override fun deleteFile(uri: String): Boolean = try {
        context.contentResolver.delete(Uri.parse(uri), null, null) > 0
    } catch (_: Exception) {
        false
    }

    override fun fileExists(uri: String): Boolean = try {
        context.contentResolver.openFileDescriptor(Uri.parse(uri), "r")?.use { true } ?: false
    } catch (_: Exception) {
        false
    }

    override fun storageBytes(): List<Long> {
        @Suppress("DEPRECATION")
        val stat = StatFs(Environment.getExternalStorageDirectory().absolutePath)
        return listOf(stat.availableBytes, stat.totalBytes)
    }

    override fun openStorageSettings() {
        context.startActivity(
            Intent(Settings.ACTION_INTERNAL_STORAGE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }

    /** Passes yt-dlp's error text to Dart, where it is mapped to a readable message. */
    private suspend fun <T> wrap(block: suspend () -> T): T = try {
        block()
    } catch (e: FlutterError) {
        throw e
    } catch (e: Exception) {
        throw FlutterError("engine", e.message ?: e.javaClass.simpleName, null)
    }

    private companion object {
        /** Matches noFileError in lib/data/models.dart. */
        const val NO_FILE = "The download ended without saving a file"
    }
}
