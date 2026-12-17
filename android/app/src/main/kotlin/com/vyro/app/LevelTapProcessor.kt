package com.vyro.app

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import java.nio.ByteBuffer
import kotlin.math.log10
import kotlin.math.sqrt

/**
 * Passes the audio through untouched and reports its loudness every 100 ms to a
 * [LevelTracker], so the engine can tell when a song is fading away.
 */
class LevelTapProcessor(private val tracker: LevelTracker) : BaseAudioProcessor() {
    private var sum = 0.0
    private var samples = 0

    override fun onConfigure(
        inputAudioFormat: AudioProcessor.AudioFormat,
    ): AudioProcessor.AudioFormat =
        if (inputAudioFormat.encoding == C.ENCODING_PCM_16BIT) {
            inputAudioFormat
        } else {
            AudioProcessor.AudioFormat.NOT_SET
        }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val start = inputBuffer.position()
        val end = inputBuffer.limit()
        // The sink starts with an empty block, and copying it onto the equally
        // empty output buffer throws.
        if (end <= start) return
        val window = maxOf(1, inputAudioFormat.sampleRate * inputAudioFormat.channelCount / 10)
        var i = start
        while (i + 1 < end) {
            val sample = inputBuffer.getShort(i) / 32768.0
            sum += sample * sample
            if (++samples >= window) {
                val rms = sqrt(sum / samples)
                tracker.add(if (rms > 0.0) (20 * log10(rms)).toFloat() else -90f, 100L)
                sum = 0.0
                samples = 0
            }
            i += 2
        }
        val output = replaceOutputBuffer(end - start)
        output.put(inputBuffer)
        output.flip()
    }

    override fun onFlush() {
        sum = 0.0
        samples = 0
        tracker.interrupt()
    }
}
