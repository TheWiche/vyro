package com.vyro.app

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LevelTapProcessorTest {
    private fun processor(tracker: LevelTracker) = LevelTapProcessor(tracker).apply {
        configure(AudioProcessor.AudioFormat(48_000, 2, C.ENCODING_PCM_16BIT))
        flush()
    }

    private fun pcm(samples: Int, value: Short): ByteBuffer {
        val buffer = ByteBuffer.allocateDirect(samples * 2).order(ByteOrder.nativeOrder())
        repeat(samples) { buffer.putShort(value) }
        buffer.flip()
        return buffer
    }

    @Test
    fun `an empty block at the very start is accepted`() {
        val tap = processor(LevelTracker())
        tap.queueInput(AudioProcessor.EMPTY_BUFFER)
        assertEquals(0, tap.output.remaining())
    }

    @Test
    fun `audio comes out exactly as it went in`() {
        val tap = processor(LevelTracker())
        val input = pcm(960, 1234)
        tap.queueInput(input)
        val output = tap.output
        assertEquals(1920, output.remaining())
        assertEquals(1234.toShort(), output.getShort(0))
        assertEquals(0, input.remaining())
    }

    @Test
    fun `it reports when the level falls`() {
        val tracker = LevelTracker()
        val tap = processor(tracker)
        repeat(150) { tap.queueInput(pcm(9_600, 16_000)); tap.output }
        repeat(10) { tap.queueInput(pcm(9_600, 1_000)); tap.output }
        assertTrue(tracker.quietForMs >= 900L)
    }
}
