package com.vyro.app

import kotlin.math.log10
import kotlin.math.pow

/** Where a song really starts and where its soft closing begins. */
data class SongEdges(val introEndMs: Long, val outroStartMs: Long?)

/**
 * Reads the loudness envelope of a song (one dB value every [STEP_MS]) to find a
 * soft intro and a soft closing. It hears loudness, not voices: a closing is the
 * stretch that stays clearly softer than usual up to the very end.
 */
object EdgeFinder {
    const val STEP_MS = 100L

    private const val SOFT_DB = 5f
    private const val SILENCE_DB = -55f
    private const val SMOOTH_STEPS = 20
    private const val MIN_EDGE_MS = 2_000L

    /** Level the song plays at most of the time, or null when [sample] is near silent. */
    fun typicalDb(sample: FloatArray): Float? {
        val heard = sample.filter { it > SILENCE_DB }.sorted()
        if (heard.size < sample.size / 10 || heard.isEmpty()) return null
        return heard[(heard.size * 0.7).toInt().coerceAtMost(heard.lastIndex)]
    }

    /** Milliseconds of soft intro at the start of [head]; 0 when there is none. */
    fun introEndMs(head: FloatArray, typicalDb: Float): Long {
        val levels = smoothed(head)
        val first = levels.indexOfFirst { it >= typicalDb - SOFT_DB }
        if (first < 0) return 0L
        val endMs = first * STEP_MS
        return if (endMs >= MIN_EDGE_MS) endMs else 0L
    }

    /** Song position where the soft closing begins, or null when it ends at full level. */
    fun outroStartMs(tail: FloatArray, tailStartMs: Long, typicalDb: Float): Long? {
        val levels = smoothed(tail)
        val start = levels.indexOfLast { it >= typicalDb - SOFT_DB } + 1
        if ((levels.size - start) * STEP_MS < MIN_EDGE_MS) return null
        return tailStartMs + start * STEP_MS
    }

    /** Average power over two seconds, so single drum hits do not count as loud. */
    private fun smoothed(envelope: FloatArray): FloatArray {
        val power = DoubleArray(envelope.size + 1)
        for (i in envelope.indices) {
            power[i + 1] = power[i] + 10.0.pow(envelope[i] / 10.0)
        }
        return FloatArray(envelope.size) { i ->
            val from = maxOf(0, i - SMOOTH_STEPS / 2)
            val to = minOf(envelope.size, i + SMOOTH_STEPS / 2)
            (10 * log10((power[to] - power[from]) / (to - from) + 1e-12)).toFloat()
        }
    }
}
