package io.github.ccch1mneyyy.dsh_app.speech

import android.os.Handler
import android.os.Looper
import android.test.AndroidTestCase
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

@Suppress("DEPRECATION")
class PcmStreamPlaybackTest : AndroidTestCase(), PcmStream.Listener {
    private val events = LinkedBlockingQueue<String>()
    private val stream = PcmStream("reading", 24000, false, Handler(Looper.getMainLooper()), this)

    override fun onStart(stream: PcmStream) { events.add("start") }
    override fun onDone(stream: PcmStream) { events.add("done") }
    override fun onStopped(stream: PcmStream) { events.add("stopped") }
    override fun onError(stream: PcmStream, reason: String) { events.add("error: $reason") }
    override fun onLevel(stream: PcmStream, value: Double) { events.add("level") }

    fun testSplitSampleStartsAndDrainsBeforeDone() {
        assertTrue(stream.open())
        try {
            // Neither byte alone is a playable PCM16 sample.
            assertTrue(stream.write(byteArrayOf(0)) >= 0)
            assertTrue(stream.write(byteArrayOf(0)) >= 0)
            stream.end()
            assertEquals(-1L, stream.write(byteArrayOf(0, 0)))
            assertEquals("start", events.poll(5, TimeUnit.SECONDS))
            assertEquals("done", events.poll(5, TimeUnit.SECONDS))
        } finally {
            stream.stop()
        }
    }

    fun testStopRetiresAnIdleStreamWithoutStartingPlayback() {
        assertTrue(stream.open())
        stream.stop()
        assertEquals(-1L, stream.waiting())
        assertEquals(-1L, stream.write(byteArrayOf(0, 0)))
        assertEquals("stopped", events.poll(5, TimeUnit.SECONDS))
    }
}
