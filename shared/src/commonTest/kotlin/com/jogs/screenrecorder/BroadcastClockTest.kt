package com.jogs.screenrecorder

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class BroadcastClockTest {

    /** Feed one sample; returns its adjusted timestamp as the writer would. */
    private fun BroadcastClock.sample(t: Long): Long {
        onSample(t)
        return adjustedMs(t)
    }

    @Test
    fun noPauseAdjustedEqualsOriginal() {
        val clock = BroadcastClock()
        assertEquals(1_000L, clock.sample(1_000L))
        assertEquals(2_000L, clock.sample(2_000L))
        assertEquals(0L, clock.totalPausedMs)
        assertEquals(1_000L, clock.elapsedKeptMs())
    }

    @Test
    fun pauseExcludesSpanAndResumeShiftsTimestamps() {
        val clock = BroadcastClock()
        clock.sample(0L)
        clock.sample(10_000L)
        clock.pause()
        // Samples during pause are dropped by the caller; clock still tracks stream position.
        clock.onSample(13_000L)
        clock.onSample(15_000L)
        clock.resume()
        // First kept sample after resume continues the output timeline at 10s + frame step.
        assertEquals(10_033L, clock.sample(15_033L))
        assertEquals(5_000L, clock.totalPausedMs)
        assertEquals(10_033L, clock.elapsedKeptMs())
    }

    @Test
    fun multiplePausesAccumulate() {
        val clock = BroadcastClock()
        clock.sample(0L)
        clock.pause() // boundary at 0 (last seen)
        clock.onSample(2_000L)
        clock.resume() // +2000
        clock.sample(3_000L)
        clock.pause() // boundary at 3000
        clock.onSample(4_500L)
        clock.resume() // +1500 => 3500 total
        assertEquals(1_500L, clock.sample(5_000L))
        assertEquals(3_500L, clock.totalPausedMs)
        assertEquals(1_500L, clock.elapsedKeptMs())
    }

    @Test
    fun pauseWhilePausedKeepsFirstBoundary() {
        val clock = BroadcastClock()
        clock.sample(1_000L)
        clock.pause()
        clock.onSample(2_000L)
        clock.pause() // no-op, boundary stays 1000
        clock.onSample(3_000L)
        clock.resume()
        assertEquals(2_000L, clock.totalPausedMs)
    }

    @Test
    fun resumeWhileRunningIsNoOp() {
        val clock = BroadcastClock()
        clock.sample(500L)
        clock.resume()
        assertFalse(clock.isPaused)
        assertEquals(0L, clock.totalPausedMs)
        assertEquals(700L, clock.sample(700L))
    }

    @Test
    fun elapsedFreezesDuringPause() {
        val clock = BroadcastClock()
        clock.sample(0L)
        clock.sample(4_000L)
        clock.pause()
        clock.onSample(9_000L) // stream keeps advancing while paused
        assertEquals(4_000L, clock.elapsedKeptMs())
        assertTrue(clock.isPaused)
    }

    @Test
    fun resetClearsAllState() {
        val clock = BroadcastClock()
        clock.sample(0L)
        clock.pause()
        clock.onSample(5_000L)
        clock.resume()
        clock.reset()
        assertEquals(0L, clock.totalPausedMs)
        assertFalse(clock.isPaused)
        assertEquals(0L, clock.elapsedKeptMs())
        assertEquals(42L, clock.sample(42L))
    }
}
