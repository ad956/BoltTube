package dev.bolttube.work

import android.os.Handler
import android.os.Looper
import dev.bolttube.bridge.JobUpdate

/** Hands worker updates to the UI while the app is open. */
object JobBus {
    private val main = Handler(Looper.getMainLooper())
    @Volatile var listener: ((JobUpdate) -> Unit)? = null

    fun emit(update: JobUpdate) {
        main.post { listener?.invoke(update) }
    }
}
