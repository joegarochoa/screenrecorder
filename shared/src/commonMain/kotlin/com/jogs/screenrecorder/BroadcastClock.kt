package com.jogs.screenrecorder

/**
 * Pure timestamp-offset logic for streamed recording (Phase 3).
 *
 * Mirrors the Extension's SegmentWriter in Swift (the Broadcast Upload
 * Extension cannot link the Shared framework, so the same algorithm is
 * implemented in both places; keep formulas identical):
 * - While paused, incoming samples are dropped by the caller.
 * - On resume, the paused wall-clock span (in sample PTS terms) is added
 *   to [totalPausedMs]; every later timestamp maps to
 *   `original - totalPausedMs`, keeping output PTS continuous with no
 *   gap and no duplicate timestamps at the resume boundary.
 * - Elapsed (kept) time excludes all pause spans.
 *
 * All timestamps are milliseconds in the source stream's PTS domain.
 */
class BroadcastClock {
    var totalPausedMs: Long = 0L
        private set

    var isPaused: Boolean = false
        private set

    private var pauseStartMs: Long? = null
    private var lastOriginalMs: Long? = null
    private var firstOriginalMs: Long? = null

    /** Record a sample timestamp seen by the stream (kept or dropped). */
    fun onSample(originalMs: Long) {
        if (firstOriginalMs == null) firstOriginalMs = originalMs
        lastOriginalMs = originalMs
    }

    /** Begin excluding samples. No-op if already paused (keeps first boundary). */
    fun pause() {
        if (isPaused) return
        isPaused = true
        pauseStartMs = lastOriginalMs
    }

    /** End exclusion at the current stream position. No-op if not paused. */
    fun resume() {
        if (!isPaused) return
        val start = pauseStartMs
        val last = lastOriginalMs
        if (start != null && last != null && last > start) {
            totalPausedMs += last - start
        }
        isPaused = false
        pauseStartMs = null
    }

    /**
     * Map a source timestamp to output timeline. Callers must drop
     * samples while [isPaused]; for kept samples this is
     * `originalMs - totalPausedMs`.
     */
    fun adjustedMs(originalMs: Long): Long = originalMs - totalPausedMs

    /** Kept (output) elapsed time so far: 0 until a sample is seen. */
    fun elapsedKeptMs(): Long {
        val first = firstOriginalMs ?: return 0L
        val last = lastOriginalMs ?: return 0L
        var paused = totalPausedMs
        if (isPaused) {
            val start = pauseStartMs
            if (start != null && last > start) paused += last - start
        }
        return maxOf(0L, (last - first) - paused)
    }

    fun reset() {
        totalPausedMs = 0L
        isPaused = false
        pauseStartMs = null
        lastOriginalMs = null
        firstOriginalMs = null
    }
}
