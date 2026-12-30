package com.jogs.screenrecorder

/** Excluded range in original recording seconds: [startSec, endSec). */
data class CutRange(val startSec: Long, val endSecExclusive: Long) {
    val durationSec: Long get() = endSecExclusive - startSec
}

/**
 * Pure edit-decision-list logic for Cut (Phase 5).
 * Mirrors no native code (extension only reports preview status; the
 * shared planner owns ranges). Final export (Phase 5 device work)
 * skips these ranges with continuous timestamps.
 */
object CutEditList {

    /** Clamp to [0, maxSec], drop empties, sort, merge overlapping/adjacent. */
    fun normalize(ranges: List<CutRange>, maxSec: Long): List<CutRange> {
        if (maxSec <= 0) return emptyList()
        val clamped = ranges
            .map { CutRange(it.startSec.coerceIn(0, maxSec), it.endSecExclusive.coerceIn(0, maxSec)) }
            .filter { it.endSecExclusive > it.startSec }
            .sortedBy { it.startSec }
        val merged = mutableListOf<CutRange>()
        for (r in clamped) {
            val last = merged.lastOrNull()
            if (last != null && r.startSec <= last.endSecExclusive) {
                merged[merged.lastIndex] = CutRange(last.startSec, maxOf(last.endSecExclusive, r.endSecExclusive))
            } else {
                merged.add(r)
            }
        }
        return merged
    }

    fun totalExcludedSec(ranges: List<CutRange>, maxSec: Long): Long =
        normalize(ranges, maxSec).sumOf { it.durationSec }

    fun keptDurationSec(originalSec: Long, ranges: List<CutRange>): Long =
        maxOf(0L, originalSec - totalExcludedSec(ranges, originalSec))

    /** Complement ranges that are kept, within [0, originalSec]. */
    fun keptRanges(originalSec: Long, ranges: List<CutRange>): List<CutRange> {
        val normalized = normalize(ranges, originalSec)
        val kept = mutableListOf<CutRange>()
        var cursor = 0L
        for (r in normalized) {
            if (r.startSec > cursor) kept.add(CutRange(cursor, r.startSec))
            cursor = maxOf(cursor, r.endSecExclusive)
        }
        if (cursor < originalSec) kept.add(CutRange(cursor, originalSec))
        return kept
    }
}
