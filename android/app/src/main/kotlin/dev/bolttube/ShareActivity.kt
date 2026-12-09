package dev.bolttube

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import dev.bolttube.bridge.EngineApi
import dev.bolttube.bridge.EngineApiImpl

/**
 * The share card: a see-through window over the app a link was shared from.
 * It runs `shareMain` in lib/main.dart on its own engine. Best and Audio queue
 * the download in [dev.bolttube.work.DownloadWorker] and close;
 * Choose hands the link to [MainActivity]'s download sheet.
 */
class ShareActivity : FlutterActivity() {
    private var pendingUrl: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingUrl = MainActivity.sharedUrl(intent)
        super.onCreate(savedInstanceState)
    }

    override fun getDartEntrypointFunctionName(): String = "shareMain"

    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.transparent

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // No JobBus listener here: progress goes to the app's own engine when it runs.
        EngineApi.setUp(messenger, object : EngineApiImpl(applicationContext) {
            override fun takePendingSharedUrl(): String? = pendingUrl.also { pendingUrl = null }
        })
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "openApp" -> {
                    val url = call.arguments as? String
                    startActivity(
                        Intent(this, MainActivity::class.java)
                            .setAction(Intent.ACTION_SEND)
                            .setType("text/plain")
                            .putExtra(Intent.EXTRA_TEXT, url)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    )
                    result.success(null)
                    finish()
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        EngineApi.setUp(flutterEngine.dartExecutor.binaryMessenger, null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun finish() {
        super.finish()
        // Fade out instead of the default slide, so the card simply goes away.
        @Suppress("DEPRECATION")
        overridePendingTransition(0, android.R.anim.fade_out)
    }

    private companion object {
        const val CHANNEL = "app/share"
    }
}
