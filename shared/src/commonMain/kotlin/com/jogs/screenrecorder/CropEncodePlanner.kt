package com.jogs.screenrecorder

/**
 * Pure encoder geometry for crop-before-encode (Phase 4).
 *
 * Mirrors the Swift CropPlanner in the Broadcast Upload Extension
 * (extension cannot link Shared): normalized crop -> even-dimension
 * encoder size, area-scaled bitrate estimate for benchmarks.
 */
object CropEncodePlanner {

    data class EncodedSize(val width: Int, val height: Int)

    /** Even-floored cropped size clamped >= 2 and inside the source. */
    fun encodedSize(sourceWidth: Int, sourceHeight: Int, frame: CropFrame): EncodedSize {
        require(sourceWidth > 0 && sourceHeight > 0) { "source dimensions must be positive" }
        val w = maxOf(2, ((sourceWidth * frame.width).toInt()) and 1.inv())
        val h = maxOf(2, ((sourceHeight * frame.height).toInt()) and 1.inv())
        return EncodedSize(width = minOf(w, sourceWidth), height = minOf(h, sourceHeight))
    }

    /** Origin offset of the crop in source pixels (top-left origin header space). */
    fun cropOriginPx(sourceWidth: Int, sourceHeight: Int, frame: CropFrame): Pair<Int, Int> {
        val size = encodedSize(sourceWidth, sourceHeight, frame)
        val x = (sourceWidth * frame.x).toInt().coerceIn(0, maxOf(0, sourceWidth - size.width))
        val y = (sourceHeight * frame.y).toInt().coerceIn(0, maxOf(0, sourceHeight - size.height))
        return x to y
    }

    /** Full-frame reference bitrate scaled by cropped area share (5%..100%). */
    fun estimatedBitrateBps(sourceWidth: Int, sourceHeight: Int, frame: CropFrame): Int {
        val fullArea = maxOf(1, sourceWidth * sourceHeight).toDouble()
        val cropArea = fullArea * frame.width.toDouble() * frame.height.toDouble()
        val scale = (cropArea / fullArea).coerceIn(0.05, 1.0)
        return (FULL_FRAME_BITRATE_BPS * scale).toInt()
    }

    // Built-in-recorder-class density (owner requirement 2027-01-01):
    // at native crop resolution this keeps bits-per-pixel comparable
    // to Apple's screen recording; file size grows accordingly.
    const val FULL_FRAME_BITRATE_BPS = 24_000_000
}
