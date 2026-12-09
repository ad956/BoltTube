package dev.bolttube.work

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.work.Data
import dev.bolttube.bridge.JobState

/** The download notification's buttons: Pause, Resume, Cancel and Retry. */
class DownloadActions : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val jobId = intent.getStringExtra(EXTRA_JOB) ?: return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        when (intent.action) {
            ACTION_PAUSE -> DownloadWorker.stop(context, jobId, JobState.PAUSED)
            ACTION_CANCEL -> {
                DownloadWorker.stop(context, jobId, JobState.CANCELED)
                // A paused job has no worker left to clear its card.
                manager.cancel(DownloadWorker.resultId(jobId))
            }
            ACTION_RESUME -> {
                val bytes = intent.getByteArrayExtra(EXTRA_SPEC) ?: return
                manager.cancel(DownloadWorker.resultId(jobId))
                DownloadWorker.enqueue(context, DownloadWorker.specFrom(Data.fromByteArray(bytes)))
            }
        }
    }

    companion object {
        private const val ACTION_PAUSE = "dev.bolttube.download.PAUSE"
        private const val ACTION_CANCEL = "dev.bolttube.download.CANCEL"
        private const val ACTION_RESUME = "dev.bolttube.download.RESUME"
        private const val EXTRA_JOB = "job"
        private const val EXTRA_SPEC = "spec"

        fun pause(context: Context, jobId: String) = intent(context, ACTION_PAUSE, jobId, null)

        fun cancel(context: Context, jobId: String) = intent(context, ACTION_CANCEL, jobId, null)

        /** Resume and Retry both queue the same job again; partial files are kept for a resume. */
        fun resume(context: Context, jobId: String, spec: Data) = intent(context, ACTION_RESUME, jobId, spec.toByteArray())

        private fun intent(context: Context, action: String, jobId: String, spec: ByteArray?): PendingIntent {
            val i = Intent(context, DownloadActions::class.java).setAction(action).putExtra(EXTRA_JOB, jobId)
            if (spec != null) i.putExtra(EXTRA_SPEC, spec)
            // One request code per job and button, so jobs never share a PendingIntent.
            return PendingIntent.getBroadcast(
                context,
                (action + jobId).hashCode(),
                i,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }
    }
}
