package com.vyro.app

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.SystemClock
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.sqrt

/**
 * Decodes a local audio file to PCM and reduces it to a per-bucket amplitude
 * envelope (0..1) used by the VYRO waveform. Blocking: call from a background
 * thread only. Never throws; returns null when the file cannot be decoded.
 *
 * Short tracks are decoded sequentially. Long tracks (> [SPARSE_THRESHOLD_US])
 * are sampled: for each bucket the extractor seeks to the bucket start and
 * only a short slice is decoded, keeping the cost bounded.
 */
object VyroWaveformDecoder {
    private const val SPARSE_THRESHOLD_US = 10L * 60L * 1_000_000L
    private const val SLICE_US = 350_000L
    private const val TIME_BUDGET_MS = 60_000L
    private const val TIMEOUT_US = 10_000L

    private class Acc(val buckets: Int) {
        val peak = DoubleArray(buckets)
        val sumSq = DoubleArray(buckets)
        val count = LongArray(buckets)

        fun add(bucket: Int, v: Double) {
            if (bucket < 0 || bucket >= buckets) return
            if (v > peak[bucket]) peak[bucket] = v
            sumSq[bucket] += v * v
            count[bucket]++
        }
    }

    fun compute(context: Context, path: String, buckets: Int): List<Double>? {
        val n = buckets.coerceIn(8, 1024)
        var extractor: MediaExtractor? = null
        var decoder: MediaCodec? = null
        try {
            extractor = MediaExtractor()
            if (path.startsWith("content://") || path.startsWith("file://")) {
                extractor.setDataSource(context, Uri.parse(path), null)
            } else {
                extractor.setDataSource(path)
            }

            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                if (f.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    trackIndex = i
                    format = f
                    break
                }
            }
            if (trackIndex < 0 || format == null) return null
            extractor.selectTrack(trackIndex)

            var durationUs =
                if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0L
            if (durationUs <= 0L) durationUs = durationFromRetriever(context, path)
            if (durationUs <= 0L) return null

            val mime = format.getString(MediaFormat.KEY_MIME) ?: return null
            decoder = MediaCodec.createDecoderByType(mime)
            decoder.configure(format, null, null, 0)
            decoder.start()

            val acc = Acc(n)
            val deadline = SystemClock.elapsedRealtime() + TIME_BUDGET_MS
            val state = DecodeState(format)
            if (durationUs > SPARSE_THRESHOLD_US) {
                for (b in 0 until n) {
                    if (SystemClock.elapsedRealtime() > deadline) return null
                    val startUs = durationUs * b / n
                    extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                    decoder.flush()
                    decodeRange(extractor, decoder, state, acc, durationUs, startUs, startUs + SLICE_US, deadline)
                }
            } else {
                decodeRange(extractor, decoder, state, acc, durationUs, 0L, Long.MAX_VALUE, deadline)
            }
            return finish(acc)
        } catch (_: Throwable) {
            return null
        } finally {
            try {
                decoder?.stop()
            } catch (_: Throwable) {
            }
            try {
                decoder?.release()
            } catch (_: Throwable) {
            }
            try {
                extractor?.release()
            } catch (_: Throwable) {
            }
        }
    }

    private class DecodeState(format: MediaFormat) {
        var channels: Int = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) else 2
        var sampleRate: Int = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) format.getInteger(MediaFormat.KEY_SAMPLE_RATE) else 44100
        var pcmEncoding: Int = 2 // ENCODING_PCM_16BIT

        fun readOutputFormat(f: MediaFormat) {
            if (f.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) channels = max(1, f.getInteger(MediaFormat.KEY_CHANNEL_COUNT))
            if (f.containsKey(MediaFormat.KEY_SAMPLE_RATE)) sampleRate = max(8000, f.getInteger(MediaFormat.KEY_SAMPLE_RATE))
            pcmEncoding = if (f.containsKey("pcm-encoding")) f.getInteger("pcm-encoding") else 2
        }
    }

    private fun decodeRange(
        extractor: MediaExtractor,
        decoder: MediaCodec,
        st: DecodeState,
        acc: Acc,
        durationUs: Long,
        fromUs: Long,
        untilUs: Long,
        deadline: Long,
    ) {
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var outputDone = false
        var guard = 0
        while (!outputDone) {
            if (SystemClock.elapsedRealtime() > deadline || Thread.currentThread().isInterrupted) {
                throw IllegalStateException("waveform decode budget exceeded")
            }
            if (!inputDone) {
                val inIdx = decoder.dequeueInputBuffer(TIMEOUT_US)
                if (inIdx >= 0) {
                    val buf = decoder.getInputBuffer(inIdx)
                    val size = if (buf != null) extractor.readSampleData(buf, 0) else -1
                    if (size < 0) {
                        decoder.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        val t = extractor.sampleTime
                        decoder.queueInputBuffer(inIdx, 0, size, max(0L, t), 0)
                        // false at end of stream: the next dequeue submits EOS.
                        extractor.advance()
                    }
                }
            }
            val outIdx = decoder.dequeueOutputBuffer(info, TIMEOUT_US)
            when {
                outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> st.readOutputFormat(decoder.outputFormat)
                outIdx >= 0 -> {
                    val out = decoder.getOutputBuffer(outIdx)
                    if (out != null && info.size > 0) {
                        out.position(info.offset)
                        out.limit(info.offset + info.size)
                        val ptsUs = info.presentationTimeUs
                        accumulate(out, st, acc, durationUs, ptsUs, fromUs, untilUs)
                    }
                    val eos = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                    decoder.releaseOutputBuffer(outIdx, false)
                    if (eos || info.presentationTimeUs >= untilUs) outputDone = true
                }
                outIdx == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    // Guard against a decoder that never produces output.
                    if (inputDone && ++guard > 500) outputDone = true
                }
            }
        }
    }

    private fun accumulate(
        out: java.nio.ByteBuffer,
        st: DecodeState,
        acc: Acc,
        durationUs: Long,
        ptsUs: Long,
        fromUs: Long,
        untilUs: Long,
    ) {
        out.order(ByteOrder.nativeOrder())
        val channels = max(1, st.channels)
        val isFloat = st.pcmEncoding == 4
        val bytesPerSample = if (isFloat) 4 else 2
        val frames = out.remaining() / (bytesPerSample * channels)
        if (frames <= 0) return
        val usPerFrame = 1_000_000.0 / st.sampleRate
        val bucketsPerUs = acc.buckets.toDouble() / durationUs.toDouble()
        val shorts = if (!isFloat) out.asShortBuffer() else null
        val floats = if (isFloat) out.asFloatBuffer() else null
        // Skip frames: ~11 kHz of analysis is plenty for a 200-bar envelope.
        val stride = max(1, st.sampleRate / 11025)
        var f = 0
        while (f < frames) {
            val t = ptsUs + (f * usPerFrame).toLong()
            if (t < fromUs) {
                f += stride
                continue
            }
            if (t >= untilUs) break
            var framePeak = 0.0
            for (c in 0 until channels) {
                val idx = f * channels + c
                val v = if (isFloat) abs(floats!!.get(idx).toDouble()) else abs(shorts!!.get(idx).toDouble()) / 32768.0
                if (v > framePeak) framePeak = v
            }
            acc.add((t * bucketsPerUs).toInt(), framePeak)
            f += stride
        }
    }

    private fun finish(acc: Acc): List<Double>? {
        val n = acc.buckets
        val out = DoubleArray(n)
        val filled = BooleanArray(n)
        var any = false
        for (i in 0 until n) {
            if (acc.count[i] > 0) {
                val rms = sqrt(acc.sumSq[i] / acc.count[i])
                out[i] = (0.6 * acc.peak[i] + 0.4 * rms).coerceIn(0.0, 1.0)
                filled[i] = true
                any = true
            }
        }
        if (!any) return null
        // Buckets that received no samples copy the nearest known neighbour.
        var last = -1
        for (i in 0 until n) {
            if (filled[i]) last = i else if (last >= 0) out[i] = out[last]
        }
        val first = firstFilled(filled)
        for (i in 0 until first) out[i] = out[first]
        return out.toList()
    }

    private fun firstFilled(filled: BooleanArray): Int {
        for (i in filled.indices) if (filled[i]) return i
        return filled.size
    }

    private fun durationFromRetriever(context: Context, path: String): Long {
        val r = MediaMetadataRetriever()
        return try {
            if (path.startsWith("content://") || path.startsWith("file://")) {
                r.setDataSource(context, Uri.parse(path))
            } else {
                r.setDataSource(path)
            }
            (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L) * 1000L
        } catch (_: Throwable) {
            0L
        } finally {
            try {
                r.release()
            } catch (_: Throwable) {
            }
        }
    }
}
