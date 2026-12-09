package dev.bolttube.engine

import android.content.Context
import java.io.File

/** Re-encodes a file for a social platform with the bundled ffmpeg. */
object Converter {

    /** Output frame, length cap (seconds) and size cap (bytes) for each preset id. */
    data class Preset(val width: Int?, val height: Int?, val maxSeconds: Int?, val maxBytes: Long?, val maxSide: Int = 1920)

    val presets = mapOf(
        "ig_reels" to Preset(1080, 1920, null, null),
        "ig_story" to Preset(1080, 1920, 60, null),
        "ig_feed" to Preset(1080, 1350, null, null),
        "wa_status" to Preset(null, null, 90, null, maxSide = 1280),
        "wa_chat" to Preset(null, null, null, 60L * 1024 * 1024, maxSide = 1280),
        "mp4" to Preset(null, null, null, null, maxSide = 1920),
    )

    private val timePattern = Regex("""time=(\d+):(\d+):(\d+(?:\.\d+)?)""")
    private val durationPattern = Regex("""Duration: (\d+):(\d+):(\d+(?:\.\d+)?)""")

    internal fun ffmpeg(context: Context) = File(context.applicationInfo.nativeLibraryDir, "libffmpeg.so")

    internal fun env(context: Context): Map<String, String> {
        val packages = File(File(context.noBackupFilesDir, "youtubedl-android"), "packages")
        val libs = listOf("python", "ffmpeg", "aria2c").joinToString(":") { File(packages, "$it/usr/lib").absolutePath }
        return mapOf("LD_LIBRARY_PATH" to libs, "TMPDIR" to context.cacheDir.absolutePath)
    }

    /** ffmpeg arguments after `-i input`. Video filter fills a fixed frame with a blurred copy of itself. */
    internal fun args(presetId: String, durationSec: Double?, encoder: String): List<String> {
        val p = presets[presetId] ?: throw IllegalArgumentException("Unknown preset $presetId")
        val out = mutableListOf<String>()
        if (p.width != null && p.height != null) {
            val w = p.width
            val h = p.height
            out += listOf(
                "-filter_complex",
                "[0:v]split=2[bg][fg];" +
                    "[bg]scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,boxblur=24:2,eq=brightness=-0.08[b];" +
                    "[fg]scale=$w:$h:force_original_aspect_ratio=decrease[f];" +
                    "[b][f]overlay=(W-w)/2:(H-h)/2,fps=30,format=yuv420p,setsar=1[v]",
                "-map", "[v]", "-map", "0:a?",
            )
        } else {
            val s = p.maxSide
            out += listOf(
                "-vf",
                "scale='if(gt(iw,ih),min($s,iw),-2)':'if(gt(iw,ih),-2,min($s,ih))',scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p",
                "-map", "0:v:0", "-map", "0:a?",
            )
        }
        p.maxSeconds?.let { out += listOf("-t", it.toString()) }
        out += listOf("-c:v", encoder)
        if (encoder == "libx264") out += listOf("-preset", "veryfast", "-profile:v", "high")
        val seconds = listOfNotNull(durationSec, p.maxSeconds?.toDouble()).minOrNull()
        if (p.maxBytes != null && seconds != null && seconds > 0) {
            // Leave room for audio and the container.
            val kbps = ((p.maxBytes * 8 * 0.92 / seconds) / 1000 - 128).toLong().coerceAtLeast(300)
            out += listOf("-b:v", "${kbps}k", "-maxrate", "${kbps}k", "-bufsize", "${kbps * 2}k")
        } else if (encoder == "libx264") {
            out += listOf("-crf", "21")
        } else {
            out += listOf("-b:v", "6M")
        }
        out += listOf("-c:a", "aac", "-b:a", "128k", "-ar", "44100", "-movflags", "+faststart", "-y")
        return out
    }

    /** Converts [input] into a new MP4 next to it. Blocks until ffmpeg exits. */
    fun convert(
        context: Context,
        input: File,
        presetId: String,
        onProgress: (Float) -> Unit,
        isStopped: () -> Boolean,
    ): File {
        val output = File(input.parentFile, input.nameWithoutExtension.take(120) + " (${label(presetId)}).mp4")
        var lastError = ""
        for (encoder in listOf("libx264", "h264_mediacodec", "mpeg4")) {
            val result = run(context, input, output, presetId, encoder, onProgress, isStopped)
            if (result == null) return output
            lastError = result
            if (!result.contains("Unknown encoder") && !result.contains("Error while opening encoder")) break
        }
        output.delete()
        throw IllegalStateException(lastError.ifBlank { "ffmpeg could not convert this file" })
    }

    private fun run(
        context: Context,
        input: File,
        output: File,
        presetId: String,
        encoder: String,
        onProgress: (Float) -> Unit,
        isStopped: () -> Boolean,
    ): String? {
        var duration: Double? = null
        val cap = presets[presetId]?.maxSeconds?.toDouble()
        val command = listOf(ffmpeg(context).absolutePath, "-hide_banner", "-i", input.absolutePath) +
            args(presetId, probeDuration(context, input), encoder) + output.absolutePath
        val process = ProcessBuilder(command).redirectErrorStream(true).apply { environment().putAll(env(context)) }.start()
        val tail = ArrayDeque<String>()
        process.inputStream.bufferedReader().useLines { lines ->
            for (raw in lines) {
                if (isStopped()) {
                    process.destroy()
                    break
                }
                // ffmpeg separates progress updates with carriage returns.
                for (line in raw.split('\r')) {
                    durationPattern.find(line)?.let { if (duration == null) duration = seconds(it) }
                    timePattern.find(line)?.let { t ->
                        val total = listOfNotNull(duration, cap).minOrNull()
                        if (total != null && total > 0) onProgress((seconds(t) / total * 100).toFloat().coerceIn(0f, 100f))
                    }
                    tail.addLast(line)
                    if (tail.size > 12) tail.removeFirst()
                }
            }
        }
        val code = process.waitFor()
        if (isStopped()) throw InterruptedException("canceled")
        return if (code == 0 && output.length() > 0) null else tail.joinToString("\n")
    }

    private fun probeDuration(context: Context, input: File): Double? = try {
        val process = ProcessBuilder(ffmpeg(context).absolutePath, "-hide_banner", "-i", input.absolutePath)
            .redirectErrorStream(true).apply { environment().putAll(env(context)) }.start()
        val text = process.inputStream.bufferedReader().readText()
        process.waitFor()
        durationPattern.find(text)?.let(::seconds)
    } catch (_: Exception) {
        null
    }

    private fun seconds(m: MatchResult): Double =
        m.groupValues[1].toDouble() * 3600 + m.groupValues[2].toDouble() * 60 + m.groupValues[3].toDouble()

    fun label(presetId: String) = when (presetId) {
        "ig_reels" -> "Reels"
        "ig_story" -> "Story"
        "ig_feed" -> "Feed"
        "wa_status" -> "Status"
        "wa_chat" -> "WhatsApp"
        else -> "MP4"
    }
}
