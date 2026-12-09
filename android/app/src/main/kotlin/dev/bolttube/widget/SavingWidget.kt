package dev.bolttube.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.text.format.DateUtils
import android.text.format.Formatter
import android.view.View
import android.widget.RemoteViews
import dev.bolttube.MainActivity
import dev.bolttube.R
import dev.bolttube.bridge.JobState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlin.math.max

/**
 * The home-screen widget, in the Home card's boarding-pass look: the download
 * saving now (its title, time left in dot numerals beside its still, a dot
 * progress row and Paste link), or the last saved file with Paste link when
 * nothing is saving. [dev.bolttube.work.DownloadWorker] feeds it, so
 * it stays current while the app is closed.
 *
 * test/support/widget_mock.dart draws the same layout for renders.
 */
class SavingWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        render(context, manager, ids)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        render(context, manager, intArrayOf(id))
    }

    companion object {
        private const val PREFS = "saving_widget"
        /** Ids of the jobs saving now; each job's fields are the keys below plus its id. */
        private const val JOBS = "jobs"
        private const val ACTIVE_AT = "at."
        private const val ACTIVE_TITLE = "title."
        private const val ACTIVE_PERCENT = "percent."
        private const val ACTIVE_STATE = "state."
        private const val ACTIVE_ETA = "eta."
        private const val LAST_ID = "last_id"
        private const val LAST_TITLE = "last_title"
        private const val LAST_SIZE = "last_size"
        private const val LAST_AT = "last_at"

        @Volatile private var lastDraw = 0L
        @Volatile private var lastState: JobState? = null

        /**
         * A job moved. Each running job keeps its own row; the widget shows the
         * one that started first, so it never flips between them, and counts
         * the rest. Redraws at most once a second unless a state changed.
         */
        fun onProgress(context: Context, jobId: String, title: String, state: JobState, percent: Double, etaSec: Long?) {
            val p = prefs(context)
            val e = p.edit()
            val jobs = p.getStringSet(JOBS, emptySet())!!
            if (jobId !in jobs) {
                e.putStringSet(JOBS, jobs + jobId)
                e.putLong(ACTIVE_AT + jobId, System.currentTimeMillis())
            }
            e.putString(ACTIVE_TITLE + jobId, title)
                .putFloat(ACTIVE_PERCENT + jobId, percent.toFloat())
                .putInt(ACTIVE_STATE + jobId, state.raw)
                .putLong(ACTIVE_ETA + jobId, etaSec ?: -1)
                .apply()
            val now = System.currentTimeMillis()
            if (state == lastState && now - lastDraw < 1000) return
            lastDraw = now
            lastState = state
            refresh(context)
        }

        fun onSaved(context: Context, jobId: String, title: String, sizeBytes: Long) {
            val p = prefs(context)
            val previous = p.getString(LAST_ID, null)
            // The old last still goes, unless that job is somehow still running.
            if (previous != null && previous != jobId && previous !in p.getStringSet(JOBS, emptySet())!!) stillFile(context, previous).delete()
            p.edit().apply {
                removeJob(p, this, jobId)
                putString(LAST_ID, jobId)
                putString(LAST_TITLE, title)
                putLong(LAST_SIZE, sizeBytes)
                putLong(LAST_AT, System.currentTimeMillis())
            }.apply()
            refresh(context)
        }

        /** Failed, paused for good or cancelled: the widget shows the next job, or the last saved file. */
        fun onStopped(context: Context, jobId: String) {
            val p = prefs(context)
            if (jobId !in p.getStringSet(JOBS, emptySet())!!) return
            p.edit().apply { removeJob(p, this, jobId) }.apply()
            if (p.getString(LAST_ID, null) != jobId) stillFile(context, jobId).delete()
            refresh(context)
        }

        /** The job to show: the earliest started of [jobs], by [startedAt]. */
        internal fun shown(jobs: Collection<String>, startedAt: (String) -> Long): String? = jobs.minByOrNull(startedAt)

        /**
         * Fetches the job's still once, as a small rounded bitmap file, so the
         * widget never loads a full picture. A missing or broken still leaves
         * the space empty.
         */
        suspend fun cacheStill(context: Context, jobId: String, source: String?) = withContext(Dispatchers.IO) {
            if (source.isNullOrBlank()) return@withContext
            val file = stillFile(context, jobId)
            if (file.exists()) return@withContext
            try {
                val bytes = if (source.startsWith("http")) {
                    val c = URL(source).openConnection() as HttpURLConnection
                    c.connectTimeout = 5000
                    c.readTimeout = 5000
                    c.inputStream.use { it.readBytes() }.also { c.disconnect() }
                } else {
                    File(if (source.startsWith("file://")) source.removePrefix("file://") else source).readBytes()
                }
                val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = 2 }) ?: return@withContext
                // 4:3 site stills often carry black bars around a 16:9 picture.
                val raw = trimBars(decoded)
                val density = context.resources.displayMetrics.density
                val w = (71 * density).toInt()
                val h = (40 * density).toInt()
                file.parentFile?.mkdirs()
                file.outputStream().use { rounded(raw, w, h, 6 * density).compress(Bitmap.CompressFormat.PNG, 100, it) }
                raw.recycle()
                refresh(context)
            } catch (_: Exception) {
                // No still: the widget shows the time and title without it.
            }
        }

        private fun stillFile(context: Context, jobId: String) = File(context.cacheDir, "widget/$jobId.png")

        /** The cached still, for the download notification's large icon; null when there is none. */
        fun still(context: Context, jobId: String): Bitmap? =
            stillFile(context, jobId).takeIf { it.exists() }?.let { BitmapFactory.decodeFile(it.path) }

        /** [src] without near-black rows at its top and bottom, or [src] itself when it has none. */
        internal fun trimBars(src: Bitmap): Bitmap {
            fun dark(y: Int): Boolean {
                var sum = 0
                val step = max(1, src.width / 16)
                var n = 0
                var x = 0
                while (x < src.width) {
                    val c = src.getPixel(x, y)
                    sum += ((c shr 16) and 0xFF) + ((c shr 8) and 0xFF) + (c and 0xFF)
                    n++
                    x += step
                }
                return sum / (n * 3) < 18
            }
            var top = 0
            while (top < src.height / 3 && dark(top)) top++
            var bottom = src.height - 1
            while (bottom > src.height * 2 / 3 && dark(bottom)) bottom--
            val h = bottom - top + 1
            if (top == 0 && h == src.height) return src
            return Bitmap.createBitmap(src, 0, top, src.width, h).also { if (it !== src) src.recycle() }
        }

        /** [src] centre-cropped into [w] × [h] with rounded corners (widgets cannot clip). */
        private fun rounded(src: Bitmap, w: Int, h: Int, radius: Float): Bitmap {
            val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val scale = max(w / src.width.toFloat(), h / src.height.toFloat())
            val m = Matrix().apply {
                setScale(scale, scale)
                postTranslate((w - src.width * scale) / 2, (h - src.height * scale) / 2)
            }
            val shader = BitmapShader(src, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(m) }
            Canvas(out).drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), radius, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply { this.shader = shader })
            return out
        }

        private fun removeJob(p: android.content.SharedPreferences, e: android.content.SharedPreferences.Editor, jobId: String) {
            e.putStringSet(JOBS, p.getStringSet(JOBS, emptySet())!! - jobId)
            e.remove(ACTIVE_AT + jobId).remove(ACTIVE_TITLE + jobId).remove(ACTIVE_PERCENT + jobId)
                .remove(ACTIVE_STATE + jobId).remove(ACTIVE_ETA + jobId)
        }

        private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        private fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, SavingWidget::class.java))
            if (ids.isNotEmpty()) render(context, manager, ids)
        }

        private fun render(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val p = prefs(context)
            // The name is always lowercase, even beside the capitals of the tag line.
            val name = context.getString(R.string.app_name)
            val jobs = p.getStringSet(JOBS, emptySet())!!
            val activeId = shown(jobs) { p.getLong(ACTIVE_AT + it, Long.MAX_VALUE) }
            val more = (jobs.size - 1).coerceAtLeast(0)
            val activeTitle = activeId?.let { p.getString(ACTIVE_TITLE + it, null) }
            val state = activeId?.let { JobState.ofRaw(p.getInt(ACTIVE_STATE + it, -1)) }
            val percent = activeId?.let { p.getFloat(ACTIVE_PERCENT + it, 0f) } ?: 0f
            val eta = activeId?.let { p.getLong(ACTIVE_ETA + it, -1) } ?: -1
            val lastId = p.getString(LAST_ID, null)
            val lastTitle = p.getString(LAST_TITLE, null)
            val density = context.resources.displayMetrics.density
            for (id in ids) {
                val views = RemoteViews(context.packageName, R.layout.widget_saving)
                val widthDp = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
                val dotsWidth = ((widthDp - 32) * density).toInt().coerceAtLeast(64)
                val stillOf = { job: String? -> job?.let { stillFile(context, it) }?.takeIf { it.exists() } }
                if (activeId != null && activeTitle != null && state != null) {
                    val paused = state == JobState.PAUSED
                    val running = state == JobState.DOWNLOADING
                    views.setInt(R.id.widget_root, "setBackgroundResource", if (paused) R.drawable.widget_bg_paused else R.drawable.widget_bg_saving)
                    // "BoltTube · SAVING · +2" when more downloads run beside this one.
                    views.setTextViewText(R.id.widget_label, listOfNotNull(name, if (paused) "PAUSED" else "SAVING", if (more > 0) "+$more" else null).joinToString(" · "))
                    views.setTextViewText(R.id.widget_title, activeTitle)
                    // The big figure: time left while it runs, the percent when paused.
                    val figure = when {
                        paused -> "${percent.toInt()}%"
                        running && eta >= 0 -> clock(eta)
                        else -> null
                    }
                    if (figure != null) {
                        views.setImageViewBitmap(R.id.widget_time, digits(figure, (36 * density).toInt(), if (paused) 0xFFFCD34D.toInt() else 0xFFF3F2F6.toInt()))
                        views.setViewVisibility(R.id.widget_time, View.VISIBLE)
                        views.setTextViewText(R.id.widget_sub, if (paused) "PAUSED AT" else "LEFT")
                    } else {
                        views.setViewVisibility(R.id.widget_time, View.GONE)
                        views.setTextViewText(R.id.widget_sub, if (state == JobState.QUEUED || state == JobState.WAITING_NETWORK) "WAITING" else "FINISHING")
                    }
                    // No percent: the dot row already says how far it is.
                    idleRow(views, false)
                    views.setViewVisibility(R.id.widget_dots, View.VISIBLE)
                    views.setImageViewBitmap(R.id.widget_dots, dots(dotsWidth, (10 * density).toInt(), percent / 100f, paused))
                    setStill(views, stillOf(activeId))
                } else if (lastTitle != null) {
                    views.setInt(R.id.widget_root, "setBackgroundResource", R.drawable.widget_bg_done)
                    views.setTextViewText(R.id.widget_label, "$name · ${context.getString(R.string.widget_last).uppercase()}")
                    views.setTextViewText(R.id.widget_title, lastTitle)
                    views.setViewVisibility(R.id.widget_time, View.GONE)
                    val size = p.getLong(LAST_SIZE, 0)
                    // "405 MB · 3 days ago": the header already says LAST SAVED, and
                    // the date is what makes the row worth keeping.
                    val at = p.getLong(LAST_AT, 0)
                    val ago = if (at > 0) DateUtils.getRelativeTimeSpanString(at, System.currentTimeMillis(), DateUtils.DAY_IN_MILLIS).toString() else null
                    views.setTextViewText(
                        R.id.widget_sub,
                        listOfNotNull(if (size > 0) Formatter.formatShortFileSize(context, size).uppercase() else null, ago).joinToString(" · "),
                    )
                    idleRow(views, false)
                    views.setTextColor(R.id.widget_sub, 0xFF8F8C9B.toInt())
                    views.setViewVisibility(R.id.widget_dots, View.GONE)
                    setStill(views, stillOf(lastId))
                } else {
                    views.setInt(R.id.widget_root, "setBackgroundResource", R.drawable.widget_bg)
                    views.setTextViewText(R.id.widget_label, "$name · ${context.getString(R.string.widget_idle).uppercase()}")
                    views.setTextViewText(R.id.widget_title, context.getString(R.string.widget_empty))
                    views.setViewVisibility(R.id.widget_time, View.GONE)
                    // Header, one line, then the unlit dot row beside Paste link:
                    // the empty tray the first save will fill.
                    idleRow(views, true)
                    views.setViewVisibility(R.id.widget_dots, View.GONE)
                    // The rail leaves room for the 16 dp gap and the button.
                    views.setImageViewBitmap(R.id.widget_rail, dots((dotsWidth - (124 * density).toInt()).coerceAtLeast(64), (10 * density).toInt(), 0f, false))
                    setStill(views, null)
                }
                views.setOnClickPendingIntent(R.id.widget_root, activity(context, null, 0))
                views.setOnClickPendingIntent(R.id.widget_paste, activity(context, MainActivity.ACTION_PASTE, 1))
                manager.updateAppWidget(id, views)
            }
        }

        /** Empty: no figure row, and the dot rail shares the last row with Paste link. */
        private fun idleRow(views: RemoteViews, idle: Boolean) {
            views.setViewVisibility(R.id.widget_figure_row, if (idle) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.widget_rail, if (idle) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_push, if (idle) View.GONE else View.VISIBLE)
            if (!idle) views.setTextColor(R.id.widget_sub, 0xFFA6A3B0.toInt())
        }

        private fun setStill(views: RemoteViews, file: File?) {
            val bitmap = file?.let { BitmapFactory.decodeFile(it.path) }
            if (bitmap == null) {
                views.setViewVisibility(R.id.widget_still, View.GONE)
            } else {
                views.setImageViewBitmap(R.id.widget_still, bitmap)
                views.setViewVisibility(R.id.widget_still, View.VISIBLE)
            }
        }

        private fun clock(seconds: Long): String {
            val h = seconds / 3600
            val m = seconds % 3600 / 60
            val s = seconds % 60
            return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
        }

        private fun activity(context: Context, action: String?, code: Int): PendingIntent = PendingIntent.getActivity(
            context,
            code,
            Intent(context, MainActivity::class.java).setAction(action ?: Intent.ACTION_MAIN)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        /** The app's 5 × 7 numerals, the same cells as DotDigits in lib/ui/matrix.dart. */
        private val glyphs = mapOf(
            '0' to listOf("01110", "10001", "10011", "10101", "11001", "10001", "01110"),
            '1' to listOf("00100", "01100", "00100", "00100", "00100", "00100", "01110"),
            '2' to listOf("01110", "10001", "00001", "00010", "00100", "01000", "11111"),
            '3' to listOf("11110", "00001", "00001", "01110", "00001", "00001", "11110"),
            '4' to listOf("00010", "00110", "01010", "10010", "11111", "00010", "00010"),
            '5' to listOf("11111", "10000", "11110", "00001", "00001", "10001", "01110"),
            '6' to listOf("00110", "01000", "10000", "11110", "10001", "10001", "01110"),
            '7' to listOf("11111", "00001", "00010", "00100", "01000", "01000", "01000"),
            '8' to listOf("01110", "10001", "10001", "01110", "10001", "10001", "01110"),
            '9' to listOf("01110", "10001", "10001", "01111", "00001", "00001", "11111"),
            ':' to listOf("0", "0", "1", "0", "1", "0", "0"),
            '%' to listOf("11001", "11010", "00010", "00100", "01000", "01011", "10011"),
        )

        /** [text] in solid rounded-square cells, [height] px tall, one column gap between characters. */
        private fun digits(text: String, height: Int, colour: Int): Bitmap {
            val chars = text.filter { it in glyphs }
            val cell = height / 7f
            val cols = chars.sumOf { glyphs.getValue(it)[0].length + 1 } - 1
            val bitmap = Bitmap.createBitmap(max(1, (cols * cell).toInt() + 1), height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = colour }
            val dot = cell * 0.8f
            val inset = (cell - dot) / 2
            var x0 = 0f
            for (c in chars) {
                val g = glyphs.getValue(c)
                for (y in 0 until 7) {
                    for (x in g[y].indices) {
                        if (g[y][x] != '1') continue
                        val left = x0 + x * cell + inset
                        val top = y * cell + inset
                        canvas.drawRoundRect(RectF(left, top, left + dot, top + dot), dot * 0.28f, dot * 0.28f, paint)
                    }
                }
                x0 += (g[0].length + 1) * cell
            }
            return bitmap
        }

        /** Two rows of square dots, lit left to right in lilac to sky (yellow when paused). */
        private fun dots(width: Int, height: Int, fraction: Float, paused: Boolean): Bitmap {
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val cell = height / 2f
            val cols = max(8, (width / cell).toInt())
            val lit = (fraction.coerceIn(0f, 1f) * cols).toInt()
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            val dot = cell * 0.78f
            for (x in 0 until cols) {
                paint.color = when {
                    x >= lit -> 0xFF2C2A33.toInt()
                    paused -> 0xFFFCD34D.toInt()
                    else -> blend(0xFFC6A8FF.toInt(), 0xFF7CC4FF.toInt(), x / cols.toFloat())
                }
                for (y in 0 until 2) {
                    val left = x * cell + (cell - dot) / 2
                    val top = y * cell + (cell - dot) / 2
                    canvas.drawRoundRect(RectF(left, top, left + dot, top + dot), dot * 0.25f, dot * 0.25f, paint)
                }
            }
            return bitmap
        }

        private fun blend(a: Int, b: Int, t: Float): Int {
            fun ch(shift: Int) = (((a shr shift) and 0xFF) * (1 - t) + ((b shr shift) and 0xFF) * t).toInt()
            return (0xFF shl 24) or (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
        }
    }
}
