package com.vyro.app

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Decodes the audio of a media file and saves it as a real MP3. */
internal object AudioToMp3 {
    private const val TIMEOUT_US = 10_000L

    /** Rounds without any progress before giving up (about 20 seconds). */
    private const val MAX_IDLE_ROUNDS = 1000

    fun convert(inputPath: String, outputPath: String): Boolean {
        val output = File(outputPath)
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var writer: Mp3FileWriter? = null
        var done = false
        try {
            extractor.setDataSource(inputPath)
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val candidate = extractor.getTrackFormat(i)
                if (candidate.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    extractor.selectTrack(i)
                    format = candidate
                    break
                }
            }
            val input = format ?: return false
            val codec = MediaCodec.createDecoderByType(input.getString(MediaFormat.KEY_MIME)!!)
            decoder = codec
            codec.configure(input, null, null, 0)
            codec.start()
            output.parentFile?.mkdirs()

            val info = MediaCodec.BufferInfo()
            var inputEnded = false
            var sampleRate = 0
            var channels = 0
            var floats = false
            var pcm = ShortArray(0)
            var idle = 0

            while (true) {
                var progressed = false
                if (!inputEnded) {
                    val index = codec.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        val buffer = codec.getInputBuffer(index)!!
                        val size = extractor.readSampleData(buffer, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputEnded = true
                        } else {
                            codec.queueInputBuffer(index, 0, size, maxOf(0L, extractor.sampleTime), 0)
                            extractor.advance()
                        }
                        progressed = true
                    }
                }

                val index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
                if (index >= 0) {
                    progressed = true
                    if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        val decoded = codec.outputFormat
                        val rate = decoded.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        val count = decoded.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        if (writer == null) {
                            sampleRate = rate
                            channels = count
                            floats = decoded.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                                decoded.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                            writer = Mp3FileWriter(output, rate, minOf(count, 2))
                        } else if (rate != sampleRate || count != channels) {
                            throw IOException("Audio format changed midway")
                        }
                        val buffer = codec.getOutputBuffer(index)!!
                        buffer.position(info.offset)
                        buffer.limit(info.offset + info.size)
                        val frames = info.size / (channels * if (floats) 4 else 2)
                        val kept = minOf(channels, 2)
                        if (pcm.size < frames * kept) pcm = ShortArray(frames * kept)
                        readFrames(buffer.order(ByteOrder.nativeOrder()), frames, channels, floats, pcm)
                        writer!!.write(pcm, frames)
                    }
                    val ended = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                    codec.releaseOutputBuffer(index, false)
                    if (ended) break
                } else if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    progressed = true
                }

                idle = if (progressed) 0 else idle + 1
                if (idle > MAX_IDLE_ROUNDS) throw IOException("Decoder stopped responding")
            }

            val mp3 = writer ?: return false
            mp3.finish()
            done = true
            return true
        } catch (_: Exception) {
            return false
        } catch (_: UnsatisfiedLinkError) {
            return false
        } finally {
            runCatching { writer?.close() }
            runCatching { decoder?.stop() }
            runCatching { decoder?.release() }
            runCatching { extractor.release() }
            // Never leave half a song behind.
            if (!done) output.delete()
        }
    }

    /** Copies [frames] into [out], keeping the front left and right channels. */
    private fun readFrames(
        buffer: ByteBuffer,
        frames: Int,
        channels: Int,
        floats: Boolean,
        out: ShortArray,
    ) {
        val kept = minOf(channels, 2)
        val start = buffer.position()
        val width = if (floats) 4 else 2
        for (frame in 0 until frames) {
            for (channel in 0 until kept) {
                val at = start + (frame * channels + channel) * width
                out[frame * kept + channel] = if (floats) {
                    (buffer.getFloat(at) * 32767f).coerceIn(-32768f, 32767f).toInt().toShort()
                } else {
                    buffer.getShort(at)
                }
            }
        }
    }
}
