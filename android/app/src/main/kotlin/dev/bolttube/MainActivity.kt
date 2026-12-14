package dev.bolttube

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import dev.bolttube.bridge.DownloadSpec
import dev.bolttube.bridge.EngineApi
import dev.bolttube.bridge.EngineApiImpl
import dev.bolttube.bridge.EngineEvents
import dev.bolttube.work.JobBus
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * The app. It runs on audio_service's shared engine, which outlives the
 * activity so saved audio keeps playing after the screen is closed; Dart
 * therefore keeps running between activities and must keep getting updates.
 */
class MainActivity : AudioServiceActivity() {
    private var pendingUrl: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingUrl = sharedUrl(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val url = sharedUrl(intent) ?: return
        val sink = events
        if (sink == null) {
            pendingUrl = url
        } else {
            scope.launch { runCatching { sink.onIncomingUrl(url) } }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        bridgeOwner = java.lang.ref.WeakReference(this)
        EngineApi.setUp(messenger, object : EngineApiImpl(applicationContext) {
            override fun enqueue(spec: DownloadSpec): String {
                requestDownloadPermissions()
                return super.enqueue(spec)
            }

            override fun takePendingSharedUrl(): String? {
                dartAsked = true
                return pendingUrl.also { pendingUrl = null }
            }

            override fun requestNotifications() = requestDownloadPermissions()
        })
        val sink = EngineEvents(messenger)
        events = sink
        JobBus.listener = { update -> scope.launch { runCatching { sink.onJobUpdate(update) } } }
        // Dart already ran its start-up on an earlier activity, so it will not
        // ask again: hand a widget's Paste or a shared link straight over.
        val url = pendingUrl
        if (dartAsked && url != null) {
            pendingUrl = null
            scope.launch { runCatching { sink.onIncomingUrl(url) } }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // The engine and its Dart side live on, so JobBus and the events sink
        // stay; only the bridge, which can ask this activity for permissions, goes.
        // The engine is shared: opening the app again (from the widget, a shared
        // link or the launcher) can start a second copy of this screen that sets
        // up its own bridge before the first one closes. Taking the bridge down
        // then left the open app with none, and it said "Engine not ready".
        if (bridgeOwner?.get() === this) {
            bridgeOwner = null
            EngineApi.setUp(flutterEngine.dartExecutor.binaryMessenger, null)
        }
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** Progress notifications need permission on Android 13+, shared storage needs it on 9 and below. */
    private fun requestDownloadPermissions() {
        val wanted = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) add(Manifest.permission.POST_NOTIFICATIONS)
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) add(Manifest.permission.WRITE_EXTERNAL_STORAGE)
        }.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (wanted.isNotEmpty()) requestPermissions(wanted.toTypedArray(), 1)
    }

    companion object {
        /** Sent by the home-screen widget's Paste link button. */
        const val ACTION_PASTE = "dev.bolttube.PASTE"

        /** Handed to Dart in place of a link; matches pasteLinkRequest in lib/bridge/engine.dart. */
        const val PASTE_REQUEST = "app-internal://paste"

        /** Sent by a tap on a "saved" notification, with the job in [EXTRA_JOB]. */
        const val ACTION_SHOW_SAVED = "dev.bolttube.SHOW_SAVED"
        const val EXTRA_JOB = "job"

        /** Handed to Dart with the job id after it; matches savedRequestPrefix in lib/bridge/engine.dart. */
        const val SAVED_REQUEST = "app-internal://saved/"

        /** Lives as long as the shared engine, not one activity. */
        private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        private var events: EngineEvents? = null

        /** The screen whose bridge Dart talks to now; only it may take the bridge down. */
        private var bridgeOwner: java.lang.ref.WeakReference<MainActivity>? = null

        /** True once Dart has run its start-up and taken the first pending link. */
        private var dartAsked = false

        /**
         * The link in a shared text, [PASTE_REQUEST] for the widget's button, or
         * [SAVED_REQUEST] and the job for a tapped "saved" notification.
         */
        fun sharedUrl(intent: Intent?): String? {
            if (intent?.action == ACTION_PASTE) return PASTE_REQUEST
            if (intent?.action == ACTION_SHOW_SAVED) return intent.getStringExtra(EXTRA_JOB)?.let { SAVED_REQUEST + it }
            if (intent?.action != Intent.ACTION_SEND) return null
            val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return null
            return Regex("""https?://\S+""").find(text)?.value
        }
    }
}
