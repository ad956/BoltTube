package dev.bolttube.engine

import android.content.Context
import android.net.Uri
import java.io.File
import java.io.InputStream
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * A song's loudness over time, for the player's dot meter: one byte (0-255)
 * per 1/30 s. ffmpeg decodes the file once to 8 kHz mono; nothing listens to
 * the speaker, so the app needs no microphone permission.
 */
object Envelope {
    const val PER_SECOND = 30
    private const val RATE = 8000

    fun file(context: Context, jobId: String) = File(context.filesDir, "envelopes/${jobId.replace('/', '_')}.env")

    /** Decodes [input] and keeps its envelope under [jobId]. Returns null when ffmpeg can't read it. */
    fun compute(context: Context, input: File, jobId: String): ByteArray? {
        val command = listOf(
            Converter.ffmpeg(context).absolutePath, "-hide_banner", "-loglevel", "error", "-nostdin",
            "-i", input.absolutePath, "-vn", "-ac", "1", "-ar", "$RATE", "-f", "s16le", "-",
        )
        val process = ProcessBuilder(command)
            .redirectError(ProcessBuilder.Redirect.to(File(context.cacheDir, "envelope.log")))
            .apply { environment().putAll(Converter.env(context)) }
            .start()
        val windows = process.inputStream.use { rms(it, RATE / PER_SECOND) }
        if (process.waitFor() != 0 || windows.isEmpty()) return null
        val out = levels(windows)
        val target = file(context, jobId)
        target.parentFile?.mkdirs()
        target.writeBytes(out)
        return out
    }

    /** The kept envelope, or one made now from the saved file at [uri] (songs saved before envelopes). */
    fun forSaved(context: Context, jobId: String, uri: String): ByteArray? {
        file(context, jobId).takeIf { it.exists() }?.let { return it.readBytes() }
        val temp = File(context.cacheDir, "envelope-${jobId.hashCode()}")
        return try {
            context.contentResolver.openInputStream(Uri.parse(uri))?.use { s -> temp.outputStream().use { s.copyTo(it) } } ?: return null
            compute(context, temp, jobId)
        } finally {
            temp.delete()
        }
    }

    /** Root mean square of each [window] samples of 16-bit little-endian mono PCM. */
    internal fun rms(input: InputStream, window: Int): DoubleArray {
        val out = ArrayList<Double>()
        val bytes = input.buffered(1 shl 16)
        var sum = 0.0
        var n = 0
        while (true) {
            val lo = bytes.read()
            val hi = bytes.read()
            if (lo < 0 || hi < 0) break
            val s = ((hi shl 8) or lo).toShort().toDouble()
            sum += s * s
            n++
            if (n == window) {
                out += sqrt(sum / n)
                sum = 0.0
                n = 0
            }
        }
        if (n > window / 2) out += sqrt(sum / n)
        return out.toDoubleArray()
    }

    /**
     * Windows scaled to bytes against the song's own loud passages (the 98th
     * percentile, so one spike doesn't flatten the rest), with a gentle curve
     * so quiet verses still move.
     */
    internal fun levels(rms: DoubleArray): ByteArray {
        if (rms.isEmpty()) return ByteArray(0)
        val sorted = rms.sorted()
        val ref = sorted[((sorted.size - 1) * 0.98).toInt()].coerceAtLeast(1.0)
        return ByteArray(rms.size) { i -> ((rms[i] / ref).coerceIn(0.0, 1.0).pow(0.7) * 255).toInt().toByte() }
    }
}
