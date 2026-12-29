package com.vyro.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MixPlannerTest {
    private val fade = 12_000L
    private val duration = 200_000L

    private fun plan(
        remainingMs: Long,
        quietForMs: Long = 0L,
        crossfadeMs: Long = fade,
        durationMs: Long = duration,
    ) = MixPlanner.overlapToStart(
        crossfadeMs = crossfadeMs,
        durationMs = durationMs,
        positionMs = durationMs - remainingMs,
        quietForMs = quietForMs,
    )

    @Test
    fun `nothing happens in the middle of a song, even in a quiet passage`() {
        assertNull(plan(remainingMs = 90_000, quietForMs = 5_000))
    }

    @Test
    fun `a fading ending starts the mix early, using the chosen length`() {
        assertEquals(12_000L, plan(remainingMs = 18_000, quietForMs = 900))
    }

    @Test
    fun `a single quiet beat is not an ending`() {
        assertNull(plan(remainingMs = 18_000, quietForMs = 300))
    }

    @Test
    fun `a loud ending gets a short overlap close to the end`() {
        assertNull(plan(remainingMs = 9_000))
        assertEquals(4_000L, plan(remainingMs = 4_000))
    }

    @Test
    fun `the overlap never outlives the song`() {
        assertEquals(2_500L, plan(remainingMs = 2_500, quietForMs = 900))
    }

    @Test
    fun `a short chosen fade is respected`() {
        assertEquals(3_000L, plan(remainingMs = 3_000, crossfadeMs = 3_000))
        assertNull(plan(remainingMs = 5_000, crossfadeMs = 3_000))
    }

    @Test
    fun `disabled, unknown duration and tiny clips never mix`() {
        assertNull(plan(remainingMs = 2_000, crossfadeMs = 0))
        assertNull(plan(remainingMs = 0, durationMs = 0))
        assertNull(plan(remainingMs = 2_000, durationMs = 8_000))
    }

    private fun planWithOutro(remainingMs: Long, outroMs: Long, crossfadeMs: Long = fade) =
        MixPlanner.overlapToStart(
            crossfadeMs = crossfadeMs,
            durationMs = duration,
            positionMs = duration - remainingMs,
            quietForMs = 0L,
            outroStartMs = duration - outroMs,
        )

    @Test
    fun `a known outro starts the mix when it begins`() {
        assertNull(planWithOutro(remainingMs = 10_500, outroMs = 10_000))
        assertEquals(10_000L, planWithOutro(remainingMs = 10_000, outroMs = 10_000))
    }

    @Test
    fun `a very long outro is left early, but not earlier than the chosen fade allows`() {
        assertNull(planWithOutro(remainingMs = 25_000, outroMs = 40_000))
        assertEquals(12_000L, planWithOutro(remainingMs = 20_000, outroMs = 40_000))
        assertNull(planWithOutro(remainingMs = 12_000, outroMs = 40_000, crossfadeMs = 3_000))
        assertEquals(3_000L, planWithOutro(remainingMs = 11_000, outroMs = 40_000, crossfadeMs = 3_000))
    }

    @Test
    fun `a tiny outro still gets the usual short overlap`() {
        assertEquals(4_000L, planWithOutro(remainingMs = 4_000, outroMs = 2_000))
    }

    @Test
    fun `the next song skips a long soft intro but keeps a lead in`() {
        assertEquals(0L, MixPlanner.incomingStartMs(introEndMs = 0, crossfadeMs = fade))
        assertEquals(0L, MixPlanner.incomingStartMs(introEndMs = 4_000, crossfadeMs = fade))
        assertEquals(7_000L, MixPlanner.incomingStartMs(introEndMs = 12_000, crossfadeMs = fade))
        assertEquals(9_000L, MixPlanner.incomingStartMs(introEndMs = 12_000, crossfadeMs = 3_000))
        assertEquals(20_000L, MixPlanner.incomingStartMs(introEndMs = 60_000, crossfadeMs = fade))
    }

    @Test
    fun `both songs keep an audible level through the middle of the mix`() {
        val (out, incoming) = MixPlanner.gains(elapsedMs = 6_000, overlapMs = 12_000)
        assertTrue(out > 0.6f)
        assertTrue(incoming > 0.6f)
        assertEquals(1f to 0f, MixPlanner.gains(elapsedMs = 0, overlapMs = 12_000))
        assertEquals(0f, MixPlanner.gains(12_000, 12_000).first, 0.001f)
        assertEquals(1f, MixPlanner.gains(12_000, 12_000).second, 0.001f)
    }

    @Test
    fun `the level meter counts how long the song has been quiet`() {
        val meter = LevelTracker()
        repeat(300) { meter.add(-12f, 100) }
        assertEquals(0L, meter.quietForMs)
        repeat(9) { meter.add(-30f, 100) }
        assertEquals(900L, meter.quietForMs)
        meter.add(-11f, 100)
        assertEquals(0L, meter.quietForMs)
    }

    @Test
    fun `a soft song is judged against its own loudness`() {
        val meter = LevelTracker()
        repeat(300) { meter.add(-30f, 100) }
        repeat(10) { meter.add(-32f, 100) }
        assertEquals(0L, meter.quietForMs)
    }

    @Test
    fun `with too little audio heard nothing is called quiet`() {
        val meter = LevelTracker()
        repeat(10) { meter.add(-60f, 100) }
        assertEquals(0L, meter.quietForMs)
    }

    @Test
    fun theSecondPlayerOpensOnlyNearTheEnd() {
        assertFalse(MixPlanner.standbyDue(durationMs = 200_000L, positionMs = 48_000L))
        assertTrue(MixPlanner.standbyDue(durationMs = 200_000L, positionMs = 165_000L))
        assertFalse(MixPlanner.standbyDue(durationMs = Long.MIN_VALUE + 1, positionMs = 0L))
    }
}
