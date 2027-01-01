package com.jogs.screenrecorder

data class QualityOption(
    val label: String,
    val width: Int,
    val height: Int,
    val bitrateBps: Int,
    /** Long-edge cap in pixels; [Int.MAX_VALUE] = native/max (no upscale). */
    val maxDimension: Int,
)

/**
 * Quality ladder (new spec Phase 3): Max/native, 1440p, 1080p, 720p,
 * 480p, 360p by long-edge cap; default second-to-max (1440p). The
 * extension applies the cap to the ORIGINAL writer (never upscales).
 */
object QualityLadder {
    val MAX_DIMENSIONS = listOf(Int.MAX_VALUE, 2560, 1920, 1280, 854, 640)
    val LABELS = listOf("Max (native)", "1440p", "1080p", "720p", "480p", "360p")

    /** Fixed ladder index -> long-edge cap published to the extension. */
    fun maxDimensionForIndex(index: Int): Int =
        MAX_DIMENSIONS.getOrElse(index.coerceAtLeast(0)) { Int.MAX_VALUE }

    fun optionsFor(sourceWidth: Int, sourceHeight: Int): List<QualityOption> {
        if (sourceWidth <= 0 || sourceHeight <= 0) return emptyList()
        fun even(v: Int) = maxOf(2, v and 1.inv())
        val longEdge = maxOf(sourceWidth, sourceHeight)
        val options = mutableListOf<QualityOption>()
        options.add(
            QualityOption(
                label = "Native ${sourceWidth}x$sourceHeight",
                width = even(sourceWidth),
                height = even(sourceHeight),
                bitrateBps = bitrateFor(sourceWidth, sourceHeight),
                maxDimension = Int.MAX_VALUE,
            ),
        )
        for ((i, maxDim) in MAX_DIMENSIONS.withIndex()) {
            if (i == 0 || maxDim >= longEdge) continue
            val scale = maxDim.toDouble() / longEdge.toDouble()
            val w = even((sourceWidth * scale).toInt())
            val h = even((sourceHeight * scale).toInt())
            options.add(
                QualityOption(
                    label = "${w}x$h",
                    width = w,
                    height = h,
                    bitrateBps = bitrateFor(w, h),
                    maxDimension = maxDim,
                ),
            )
        }
        return options.distinctBy { it.height }
    }

    fun defaultIndex(options: List<QualityOption>): Int = if (options.size > 1) 1 else 0

    fun bitrateFor(width: Int, height: Int): Int {
        val pixels = maxOf(1L, width.toLong() * height.toLong())
        val scaled = 24_000_000L * pixels / 3_686_400L // 2560x1440 built-in-class reference
        return scaled.coerceIn(1_000_000L, 32_000_000L).toInt()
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
