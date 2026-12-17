package com.vyro.app

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.SystemClock
import android.util.Log
import androidx.media3.common.C
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import java.io.File
import java.nio.ByteOrder
import kotlin.math.log10
import kotlin.math.sqrt

/**
 * Decodes the start, a middle piece and the end of a song ahead of time and
 * hands their loudness to [EdgeFinder]. Blocking: call it off the main thread.
 */
object EdgeAnalyzer {
    private const val MIN_SONG_MS = 45_000L
    // Enough for the longest intro skip and the longest closing that is used.
    private const val EDGE_WINDOW_MS = 25_000L
    private const val MIDDLE_WINDOW_MS = 8_000L
    // Runs beside the song that is playing, which leaves minutes to finish.
    private const val DEADLINE_MS = 150_000L
    private const val TIMEOUT_US = 10_000L

    /** Null when the song is too short or cannot be read. */
    fun analyze(setSource: (MediaExtractor) -> Unit): SongEdges? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            setSource(extractor)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return skipped("no audio track among ${extractor.trackCount}")
            val format = extractor.getTrackFormat(track)
            if (!format.containsKey(MediaFormat.KEY_DURATION)) return skipped("no duration")
            val durationMs = format.getLong(MediaFormat.KEY_DURATION) / 1000L
            if (durationMs < MIN_SONG_MS) return skipped("too short")
            extractor.selectTrack(track)
            val decoder = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec = decoder
            decoder.configure(format, null, null, 0)
            decoder.start()

            val deadline = SystemClock.elapsedRealtime() + DEADLINE_MS
            fun window(fromMs: Long, lengthMs: Long) =
                envelope(extractor, decoder, format, fromMs, lengthMs, deadline)

            val middle = window(durationMs * 45 / 100, MIDDLE_WINDOW_MS)
                ?: return skipped("middle not decoded")
            val typical = EdgeFinder.typicalDb(middle) ?: return skipped("middle is silent")
            val head = window(0L, EDGE_WINDOW_MS) ?: return skipped("start not decoded")
            val tailStart = maxOf(0L, durationMs - EDGE_WINDOW_MS)
            val tail = window(tailStart, durationMs - tailStart)
                ?: return skipped("end not decoded")
            return SongEdges(
                introEndMs = EdgeFinder.introEndMs(head, typical),
                outroStartMs = EdgeFinder.outroStartMs(tail, tailStart, typical),
            )
        } finally {
            try { codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun skipped(reason: String): SongEdges? {
        Log.i("VyroMix", "edges skipped: $reason")
        return null
    }

    /** One dB value every [EdgeFinder.STEP_MS] from [fromMs]; null on time out. */
    private fun envelope(
        extractor: MediaExtractor,
        codec: MediaCodec,
        format: MediaFormat,
        fromMs: Long,
        lengthMs: Long,
        deadline: Long,
    ): FloatArray? {
        val stepUs = EdgeFinder.STEP_MS * 1000L
        val fromUs = fromMs * 1000L
        val toUs = fromUs + lengthMs * 1000L
        val bins = (lengthMs / EdgeFinder.STEP_MS).toInt()
        val sum = DoubleArray(bins)
        val count = IntArray(bins)
        var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)

        codec.flush()
        extractor.seekTo(fromUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var filled = -1
        var finished = false
        while (!finished) {
            if (SystemClock.elapsedRealtime() > deadline) {
                return null
            }
            // Fill every free input buffer before waiting: one buffer at a time
            // costs a round trip to the codec process for each few milliseconds.
            while (!inputDone) {
                val index = codec.dequeueInputBuffer(0L)
                if (index < 0) break
                val buffer = codec.getInputBuffer(index)!!
                val size = extractor.readSampleData(buffer, 0)
                if (size < 0 || extractor.sampleTime > toUs) {
                    codec.queueInputBuffer(index, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    inputDone = true
                } else {
                    codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
                    extractor.advance()
                }
            }
            var index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
            while (index != MediaCodec.INFO_TRY_AGAIN_LATER && !finished) {
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    sampleRate = codec.outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = codec.outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                } else if (index >= 0) {
                    val samples = codec.getOutputBuffer(index)!!.order(ByteOrder.nativeOrder())
                    var i = info.offset
                    var frame = 0L
                    while (i + 1 < info.offset + info.size) {
                        val timeUs = info.presentationTimeUs + frame / channels * 1_000_000L / sampleRate
                        val bin = if (timeUs < fromUs) -1 else ((timeUs - fromUs) / stepUs).toInt()
                        if (bin in 0 until bins) {
                            val sample = samples.getShort(i) / 32768.0
                            sum[bin] += sample * sample
                            count[bin]++
                            filled = maxOf(filled, bin)
                        }
                        frame++
                        i += 2
                    }
                    codec.releaseOutputBuffer(index, false)
                    finished = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                }
                if (!finished) index = codec.dequeueOutputBuffer(info, 0L)
            }
        }
        if (filled < 0) return null
        return FloatArray(filled + 1) {
            val rms = if (count[it] > 0) sqrt(sum[it] / count[it]) else 0.0
            if (rms > 0.0) (20 * log10(rms)).toFloat().coerceAtLeast(-90f) else -90f
        }
    }
}

/**
 * Saves a whole stream to [target] in one sequential read through the player's
 * cache. Jumping around a remote file opens a new connection at every jump,
 * which is far too slow. False when it is longer than a song or cannot be read.
 */
fun copyStreamToFile(factory: DataSource.Factory, uri: Uri, cacheKey: String, target: File): Boolean {
    val source = factory.createDataSource()
    try {
        source.open(DataSpec.Builder().setUri(uri).setKey(cacheKey).build())
        val buffer = ByteArray(64 * 1024)
        var total = 0L
        target.outputStream().use { out ->
            while (true) {
                val read = source.read(buffer, 0, buffer.size)
                if (read == C.RESULT_END_OF_INPUT) break
                total += read
                if (total > MAX_STREAM_BYTES) return false
                out.write(buffer, 0, read)
            }
        }
        return total > 0L
    } finally {
        try { source.close() } catch (_: Exception) {}
    }
}

private const val MAX_STREAM_BYTES = 25L * 1024 * 1024
