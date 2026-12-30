package com.jogs.screenrecorder

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class CutEditListTest {

    @Test
    fun normalizeClampsSortsAndMerges() {
        val messy = listOf(
            CutRange(30, 40),
            CutRange(10, 20),
            CutRange(18, 25), // overlaps previous
            CutRange(-5, 5), // clamps to 0
            CutRange(90, 200), // clamps to max
        )
        assertEquals(
            listOf(CutRange(0, 5), CutRange(10, 25), CutRange(30, 40), CutRange(90, 100)),
            CutEditList.normalize(messy, 100),
        )
    }

    @Test
    fun normalizeMergesAdjacent() {
        assertEquals(
            listOf(CutRange(10, 30)),
            CutEditList.normalize(listOf(CutRange(10, 20), CutRange(20, 30)), 100),
        )
    }

    @Test
    fun totalAndKeptDuration() {
        val ranges = listOf(CutRange(10, 16))
        assertEquals(6L, CutEditList.totalExcludedSec(ranges, 45))
        assertEquals(39L, CutEditList.keptDurationSec(45, ranges))
    }

    @Test
    fun keptRangesAreComplement() {
        val kept = CutEditList.keptRanges(45, listOf(CutRange(10, 16), CutRange(30, 45)))
        assertEquals(listOf(CutRange(0, 10), CutRange(16, 30)), kept)
    }

    @Test
    fun emptyWhenNothingRecorded() {
        assertTrue(CutEditList.normalize(listOf(CutRange(0, 10)), 0).isEmpty())
        assertEquals(0L, CutEditList.keptDurationSec(0, listOf(CutRange(0, 10))))
    }
}
