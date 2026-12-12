package dev.bolttube.work

import dev.bolttube.bridge.DownloadSpec
import dev.bolttube.bridge.MediaKind
import dev.bolttube.engine.Envelope
import dev.bolttube.engine.YtDlpEngine
import dev.bolttube.widget.SavingWidget
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.File

class DownloadQueueTest {

    @Test
    fun newJobsGoOnTheShortestChain() {
        assertEquals(1, DownloadQueue.pickChain(listOf(2, 0, 1)))
        // A tie goes to the lowest chain, so one slot fills before the next.
        assertEquals(0, DownloadQueue.pickChain(listOf(1, 1)))
        assertEquals(0, DownloadQueue.pickChain(emptyList()))
    }

    @Test
    fun wifiOnlyJobsWaitOnChainsOfTheirOwn() {
        // On mobile data a Wi-Fi-only job must not hold back jobs allowed to run now.
        assertEquals("downloads-0", DownloadQueue.chainName(0))
        assertEquals("downloads-wifi-0", DownloadQueue.chainName(0, wifiOnly = true))
    }

    @Test
    fun aQueuedRunKeepsItsInputUntilItsAppendLands() {
        val bytes = byteArrayOf(1, 2, 3, 0, -1)
        val (wifi, back) = DownloadQueue.decodePending(DownloadQueue.encodePending(true, bytes))!!
        assertTrue(wifi)
        assertArrayEquals(bytes, back)
        assertFalse(DownloadQueue.decodePending(DownloadQueue.encodePending(false, bytes))!!.first)
        assertNull(DownloadQueue.decodePending("garbage"))
        assertNull(DownloadQueue.decodePending(null))
    }

    @Test
    fun aStalledDownloadReadsAsANetworkFailure() {
        assertEquals(dev.bolttube.R.string.fail_network, DownloadWorker.failReason(DownloadWorker.STALLED))
    }

    @Test
    fun slotsStayBetweenOneAndThree() {
        assertEquals(1, DownloadQueue.clampSlots(0))
        assertEquals(2, DownloadQueue.clampSlots(2))
        assertEquals(3, DownloadQueue.clampSlots(8))
        assertEquals(2, DownloadQueue.DEFAULT_SLOTS)
    }

    @Test
    fun aPausedOrRequeuedRunSkipsInsteadOfCancellingItsChain() {
        // Paused while waiting: the run was forgotten, so its worker skips.
        assertFalse(DownloadQueue.isCurrentRun("run-1", null))
        // Resumed: a new run took over; the old worker still on a chain skips.
        assertFalse(DownloadQueue.isCurrentRun("run-1", "run-2"))
        assertTrue(DownloadQueue.isCurrentRun("run-2", "run-2"))
        // Work queued before runs had ids still runs.
        assertTrue(DownloadQueue.isCurrentRun(null, null))
    }

    @Test
    fun listJobsReadsTheCurrentRunOfAResumedJob() {
        val infos = listOf("old" to "PAUSED", "new" to "RUNNING")
        assertEquals("RUNNING", DownloadQueue.pickInfo(infos, "new") { it.first }!!.second)
        assertEquals("RUNNING", DownloadQueue.pickInfo(infos, null) { it.first }!!.second)
        assertNull(DownloadQueue.pickInfo(emptyList<Pair<String, String>>(), "x") { it.first })
    }

    @Test
    fun theWidgetKeepsShowingTheJobThatStartedFirst() {
        val started = mapOf("b" to 20L, "a" to 10L, "c" to 30L)
        assertEquals("a", SavingWidget.shown(started.keys) { started.getValue(it) })
        assertNull(SavingWidget.shown(emptyList()) { 0L })
    }

    @Test
    fun playlistEntriesArePaced() {
        val spec = DownloadSpec(jobId = "j", url = "https://vimeo.com/1", title = "t", kind = MediaKind.VIDEO, formatSelector = "b", wifiOnly = false, paced = true)
        val args = YtDlpEngine.buildArgs(spec, File("w"))
        assertTrue(args.any { it.first == "--sleep-requests" })
        val single = YtDlpEngine.buildArgs(spec.copy(paced = false), File("w"))
        assertFalse(single.any { it.first == "--sleep-requests" })
    }

    @Test
    fun envelopeIsOneRmsPerWindow() {
        // Two windows of 4 samples: silence, then a constant 1000.
        val samples = ShortArray(4) + ShortArray(4) { 1000 }
        val bytes = ByteArray(samples.size * 2)
        samples.forEachIndexed { i, s ->
            bytes[i * 2] = (s.toInt() and 0xFF).toByte()
            bytes[i * 2 + 1] = (s.toInt() shr 8).toByte()
        }
        val rms = Envelope.rms(ByteArrayInputStream(bytes), 4)
        assertEquals(2, rms.size)
        assertEquals(0.0, rms[0], 0.001)
        assertEquals(1000.0, rms[1], 0.001)
        // Negative samples count as loud as positive ones.
        val neg = byteArrayOf(0x18, 0xFC.toByte(), 0x18, 0xFC.toByte()) // -1000, -1000
        assertEquals(1000.0, Envelope.rms(ByteArrayInputStream(neg), 2)[0], 0.001)
    }

    @Test
    fun envelopeLevelsScaleToTheLoudPassages() {
        val levels = Envelope.levels(doubleArrayOf(0.0, 500.0, 1000.0, 4000.0))
        assertEquals(0, levels[0].toInt() and 0xFF)
        assertEquals(255, levels[3].toInt() and 0xFF)
        // The 98th percentile sits at 78 % of the height, leaving room for hits.
        assertEquals(198, levels[2].toInt() and 0xFF)
        assertTrue((levels[1].toInt() and 0xFF) < (levels[2].toInt() and 0xFF))
        assertArrayEquals(ByteArray(0), Envelope.levels(DoubleArray(0)))
    }
}
