package com.vyro.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EdgeFinderTest {
    /** [seconds] of audio at [db], one value every 100 ms. */
    private fun part(seconds: Int, db: Float) = FloatArray(seconds * 10) { db }

    private val body = -12f
    private val soft = -19f

    @Test
    fun `a soft instrumental closing is an outro`() {
        val tail = part(20, body) + part(10, soft)
        val start = EdgeFinder.outroStartMs(tail, tailStartMs = 150_000, typicalDb = body)!!
        assertEquals(170_000.0, start.toDouble(), 1_500.0)
    }

    @Test
    fun `drum hits inside a soft closing do not end it`() {
        // A beat every second: loud for 100 ms, soft the rest.
        val beat = FloatArray(100) { if (it % 10 == 0) -12f else -22f }
        val tail = part(20, body) + beat
        val start = EdgeFinder.outroStartMs(tail, tailStartMs = 0, typicalDb = body)!!
        assertEquals(20_000.0, start.toDouble(), 1_500.0)
    }

    @Test
    fun `a song that ends at full level has no outro`() {
        assertNull(EdgeFinder.outroStartMs(part(30, body), 0, body))
    }

    @Test
    fun `a quiet bridge followed by a last chorus is not the outro`() {
        val tail = part(8, body) + part(8, soft) + part(14, body)
        assertNull(EdgeFinder.outroStartMs(tail, 0, body))
    }

    @Test
    fun `a soft intro ends where the song comes in`() {
        val head = part(9, soft) + part(20, body)
        assertEquals(9_000.0, EdgeFinder.introEndMs(head, body).toDouble(), 1_500.0)
    }

    @Test
    fun `a song that starts at full level has no intro to skip`() {
        assertEquals(0L, EdgeFinder.introEndMs(part(30, body), body))
    }

    @Test
    fun `nothing is skipped when the start never reaches the usual level`() {
        assertEquals(0L, EdgeFinder.introEndMs(part(30, -30f), body))
    }

    @Test
    fun `the usual level of a song ignores its silences`() {
        val sample = part(10, body) + part(10, -90f)
        assertEquals(body, EdgeFinder.typicalDb(sample)!!, 1f)
        assertNull(EdgeFinder.typicalDb(part(5, -90f)))
    }
}
