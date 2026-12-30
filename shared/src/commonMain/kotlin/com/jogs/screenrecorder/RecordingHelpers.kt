package com.jogs.screenrecorder

data class QualityOption(
    val label: String,
    val width: Int,
    val height: Int,
    val bitrateBps: Int,
)

/**
 * Phase 7 quality ladder helpers (pure, shared).
 * Options are capped at the source (frame) size; the default selection
 * is the second-highest option ("second-to-max"), per PROJECT.md Phase 7.
 */
object QualityLadder {
    private val tierHeights = listOf(1080, 720, 480)

    fun optionsFor(sourceWidth: Int, sourceHeight: Int): List<QualityOption> {
        if (sourceWidth <= 0 || sourceHeight <= 0) return emptyList()
        fun even(v: Int) = maxOf(2, v and 1.inv())
        val options = mutableListOf<QualityOption>()
        // Native (max) first.
        options.add(
            QualityOption(
                label = "Native ${sourceWidth}x$sourceHeight",
                width = even(sourceWidth),
                height = even(sourceHeight),
                bitrateBps = bitrateFor(sourceWidth, sourceHeight),
            ),
        )
        for (h in tierHeights) {
            if (h < sourceHeight) {
                val w = even(sourceWidth * h / sourceHeight)
                options.add(QualityOption("${w}x$h", w, h, bitrateFor(w, h)))
            }
        }
        return options.distinctBy { it.height }
    }

    fun defaultIndex(options: List<QualityOption>): Int = if (options.size > 1) 1 else 0

    fun bitrateFor(width: Int, height: Int): Int {
        val pixels = maxOf(1L, width.toLong() * height.toLong())
        val scaled = 8_000_000L * pixels / 2_073_600L // 1080p reference
        return scaled.coerceIn(1_000_000L, 16_000_000L).toInt()
    }
}

object RecordingHelpers {
    fun estimateStorageBytes(durationSec: Long, bitrateBps: Int): Long =
        durationSec.coerceAtLeast(0) * bitrateBps.coerceAtLeast(0) / 8

    /** Filename tokens: {index} (zero-padded 4), {seconds}, {elapsed} HH:MM:SS. */
    fun filenameFor(template: String, index: Int, durationSec: Long): String {
        val safe = template.ifBlank { "screenrecorder-{index}-{seconds}s" }
        return safe
            .replace("{index}", index.toString().padStart(4, '0'))
            .replace("{seconds}", durationSec.toString())
            .replace("{elapsed}", RecorderController.formatElapsed(durationSec))
    }

    /** Quick trim of a saved (fake) recording to [fromSec, toSec] kept range. */
    fun trim(recording: FakeRecording, fromSec: Long, toSec: Long): FakeRecording {
        val from = fromSec.coerceIn(0, recording.durationSeconds)
        val to = toSec.coerceIn(from, recording.durationSeconds)
        val kept = to - from
        val size = if (recording.durationSeconds > 0) {
            maxOf(1_024L, recording.sizeBytes * kept / recording.durationSeconds)
        } else {
            1_024L
        }
        return FakeRecording(durationSeconds = kept, sizeBytes = size)
    }
}
