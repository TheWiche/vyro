package com.vyro.app

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Decides when the next song starts over the current one.
 *
 * The chosen fade length is the MAXIMUM overlap: a song that fades away gets the
 * next one as soon as it starts to fade, a song that ends at full volume only
 * gets a short overlap, so its ending is not buried.
 */
object MixPlanner {
    private const val MIN_SONG_MS = 20_000L
    private const val EARLY_MARGIN_MS = 8_000L
    private const val MAX_WINDOW_MS = 20_000L
    private const val QUIET_ENOUGH_MS = 700L
    private const val LOUD_ENDING_OVERLAP_MS = 4_000L
    private const val MIN_FADE_IN_MS = 1_500L
    private const val INTRO_LEAD_IN_MS = 5_000L
    private const val MAX_INTRO_SKIP_MS = 20_000L
    private const val STANDBY_LEAD_MS = 40_000L

    /**
     * Whether it is time to open the second player. Only near the end, so that
     * for the rest of the song there is a single audio output: two of them open
     * can leave the first one silent on some phones.
     */
    fun standbyDue(durationMs: Long, positionMs: Long): Boolean =
        durationMs > 0L && durationMs - positionMs <= STANDBY_LEAD_MS

    /** Overlap to start right now, or null to keep playing the current song alone. */
    fun overlapToStart(
        crossfadeMs: Long,
        durationMs: Long,
        positionMs: Long,
        quietForMs: Long,
        outroStartMs: Long? = null,
    ): Long? {
        if (crossfadeMs <= 0L || durationMs < MIN_SONG_MS) return null
        val remaining = durationMs - positionMs
        if (remaining <= 0L) return null
        if (remaining > min(crossfadeMs + EARLY_MARGIN_MS, MAX_WINDOW_MS)) return null
        val shortOverlap = min(crossfadeMs, LOUD_ENDING_OVERLAP_MS)
        // Analysed ahead of time: leave when the soft closing begins.
        if (outroStartMs != null && outroStartMs >= durationMs / 2) {
            val from = min(outroStartMs, durationMs - shortOverlap)
            return if (positionMs >= from) min(crossfadeMs, remaining) else null
        }
        if (quietForMs >= QUIET_ENOUGH_MS) return min(crossfadeMs, remaining)
        return if (remaining <= shortOverlap) remaining else null
    }

    /**
     * Where the next song begins: a long soft intro is skipped, keeping a few
     * seconds of it to fade in with.
     */
    fun incomingStartMs(introEndMs: Long, crossfadeMs: Long): Long {
        val leadIn = min(crossfadeMs, INTRO_LEAD_IN_MS)
        return (introEndMs - leadIn).coerceIn(0L, MAX_INTRO_SKIP_MS)
    }

    /**
     * Equal-power volumes (outgoing, incoming) at [elapsedMs] of an overlap. The
     * incoming song reaches full volume before the outgoing one is gone.
     */
    fun gains(elapsedMs: Long, overlapMs: Long): Pair<Float, Float> {
        if (overlapMs <= 0L) return 0f to 1f
        val fadeInMs = min(overlapMs, max(MIN_FADE_IN_MS, overlapMs * 6 / 10))
        val outT = (elapsedMs.toDouble() / overlapMs).coerceIn(0.0, 1.0)
        val inT = (elapsedMs.toDouble() / fadeInMs).coerceIn(0.0, 1.0)
        return cos(outT * PI / 2).toFloat() to sin(inT * PI / 2).toFloat()
    }
}

/**
 * Follows the loudness of one song while it plays and reports for how long it
 * has been clearly quieter than usual for that song (an outro fading away).
 * Fed from the audio thread, read from the main thread.
 */
class LevelTracker {
    private val histogram = IntArray(91) // one bin per dB, -90..0
    private var countedWindows = 0
    private var heardMs = 0L

    @Volatile var quietForMs = 0L
        private set

    @Synchronized
    fun add(levelDb: Float, windowMs: Long) {
        heardMs += windowMs
        val level = levelDb.coerceIn(-90f, 0f)
        val typical = typicalDb()
        quietForMs = if (heardMs >= MIN_HEARD_MS && typical != null && level < typical - DROP_DB) {
            quietForMs + windowMs
        } else {
            0L
        }
        // Silence says nothing about how loud the song is.
        if (level > SILENCE_DB) {
            histogram[(level + 90f).toInt()]++
            countedWindows++
        }
    }

    /** Forgets the quiet streak (after a seek); the song's loudness is kept. */
    @Synchronized
    fun interrupt() {
        quietForMs = 0L
    }

    private fun typicalDb(): Float? {
        if (countedWindows == 0) return null
        var remaining = (countedWindows * 0.7).toInt()
        for (bin in histogram.indices) {
            remaining -= histogram[bin]
            if (remaining < 0) return bin - 90f
        }
        return 0f
    }

    private companion object {
        const val MIN_HEARD_MS = 10_000L
        const val DROP_DB = 8f
        const val SILENCE_DB = -55f
    }
}
