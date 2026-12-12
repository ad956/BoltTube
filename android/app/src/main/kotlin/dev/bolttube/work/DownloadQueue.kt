package dev.bolttube.work

import android.content.Context
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import dev.bolttube.bridge.JobState
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * Where downloads wait. Each job goes on one of up to three WorkManager
 * chains ("downloads-0" to "downloads-2"), so as many run at once as the user
 * picked. A worker never ends FAILED or CANCELLED in WorkManager's eyes (that
 * would fail or cancel every job queued behind it on its chain); it reports
 * those states in its output instead.
 *
 * Each enqueue is a new run with its own id. Pausing or cancelling a job that
 * is still waiting only forgets its run, so the waiting worker sees it is no
 * longer current and ends at once without touching its chain.
 */
object DownloadQueue {
    const val MAX_SLOTS = 3
    const val DEFAULT_SLOTS = 2

    private const val PREFS = "queue"
    private const val KEY_SLOTS = "slots"
    private const val RUN = "run:"
    private const val STOPPED = "stopped:"
    private const val SAVED = "saved:"

    /** Jobs whose worker is running in this process. */
    val running: MutableSet<String> = ConcurrentHashMap.newKeySet()

    /** One thread, so each enqueue sees the chains as the previous one left them. */
    private val executor = Executors.newSingleThreadExecutor()

    fun slots(context: Context) = clampSlots(prefs(context).getInt(KEY_SLOTS, DEFAULT_SLOTS))

    fun setSlots(context: Context, slots: Int) {
        prefs(context).edit().putInt(KEY_SLOTS, clampSlots(slots)).apply()
    }

    internal fun clampSlots(slots: Int) = slots.coerceIn(1, MAX_SLOTS)

    fun chainName(index: Int) = "downloads-$index"

    /** The chain with the fewest unfinished jobs; the lowest index on a tie. */
    internal fun pickChain(unfinished: List<Int>): Int = unfinished.indices.minByOrNull { unfinished[it] } ?: 0

    /** Makes [runId] the job's current run and appends [request] to the shortest chain. */
    fun enqueue(context: Context, jobId: String, runId: String, request: OneTimeWorkRequest) {
        val app = context.applicationContext
        // Written before returning, so a pause that follows at once finds the run.
        prefs(app).edit().putString(RUN + jobId, runId).remove(STOPPED + jobId).commit()
        executor.execute {
            val wm = WorkManager.getInstance(app)
            val counts = (0 until slots(app)).map { i ->
                runCatching { wm.getWorkInfosForUniqueWork(chainName(i)).get().count { !it.state.isFinished } }.getOrDefault(0)
            }
            wm.enqueueUniqueWork(chainName(pickChain(counts)), ExistingWorkPolicy.APPEND_OR_REPLACE, request).result.get()
        }
    }

    /** True while [runId] is the job's latest enqueue and it was not paused or cancelled since. */
    fun isCurrent(context: Context, jobId: String, runId: String?): Boolean =
        isCurrentRun(runId, prefs(context).getString(RUN + jobId, null))

    /** A worker from before runs had ids always runs. */
    internal fun isCurrentRun(mine: String?, current: String?) = mine == null || mine == current

    fun currentRun(context: Context, jobId: String): String? = prefs(context).getString(RUN + jobId, null)

    /** A job that is not running was paused or cancelled: its waiting worker, if any, will skip. */
    fun stopWaiting(context: Context, jobId: String, state: JobState) {
        prefs(context).edit().remove(RUN + jobId).putInt(STOPPED + jobId, state.raw).commit()
    }

    /**
     * A run ended (done, failed, paused or cancelled): keep that state, so the
     * app reads it even after WorkManager prunes old work. A run that was
     * replaced by a newer enqueue leaves the newer one alone.
     */
    fun finish(context: Context, jobId: String, runId: String?, state: JobState, saved: Saved? = null) {
        val p = prefs(context)
        if (runId != null && p.getString(RUN + jobId, null) != runId) return
        val edit = p.edit().remove(RUN + jobId).putInt(STOPPED + jobId, state.raw)
        if (saved != null) edit.putString(SAVED + jobId, saved.encode()) else edit.remove(SAVED + jobId)
        edit.commit()
    }

    /**
     * Where a finished job's file went. Kept beside its state, so an app that
     * was closed when the job ended still learns the file, not only "done".
     */
    data class Saved(val uri: String, val name: String?, val folder: String?, val size: Long) {
        internal fun encode(): String =
            org.json.JSONObject().put("uri", uri).put("name", name).put("folder", folder).put("size", size).toString()

        companion object {
            internal fun decode(raw: String?): Saved? = raw?.let {
                runCatching {
                    val o = org.json.JSONObject(it)
                    Saved(o.getString("uri"), o.optString("name").ifEmpty { null }, o.optString("folder").ifEmpty { null }, o.optLong("size"))
                }.getOrNull()
            }
        }
    }

    /** The file a job saved, or null when it saved none or ended before this was kept. */
    fun saved(context: Context, jobId: String): Saved? = Saved.decode(prefs(context).getString(SAVED + jobId, null))

    /** Every job with a saved file on record, also those WorkManager has since pruned. */
    fun allSaved(context: Context): Map<String, Saved> =
        prefs(context).all.mapNotNull { (key, value) ->
            if (!key.startsWith(SAVED)) return@mapNotNull null
            Saved.decode(value as? String)?.let { key.removePrefix(SAVED) to it }
        }.toMap()

    /** Jobs enqueued that WorkManager may not list yet (the enqueue runs on a background thread). */
    fun currentJobs(context: Context): Set<String> =
        prefs(context).all.keys.filter { it.startsWith(RUN) }.map { it.removePrefix(RUN) }.toSet()

    /** The state a job ended or was stopped in, or null while it is current. */
    fun stoppedState(context: Context, jobId: String): JobState? {
        val raw = prefs(context).getInt(STOPPED + jobId, -1)
        return if (raw < 0) null else JobState.ofRaw(raw)
    }

    /**
     * Of a job's WorkInfos (one per enqueue), the one for its current run, else
     * the last listed. [runOf] reads an entry's run id.
     */
    internal fun <T> pickInfo(infos: List<T>, current: String?, runOf: (T) -> String?): T? =
        infos.firstOrNull { current != null && runOf(it) == current } ?: infos.lastOrNull()

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
