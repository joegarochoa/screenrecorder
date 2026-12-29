package com.jogs.screenrecorder

import kotlin.math.roundToInt

/**
 * Crop rectangle in normalized screen coordinates (0..1).
 * Only this region is kept in the final video (PROJECT.md §3.1).
 */
data class CropFrame(
    val x: Float,
    val y: Float,
    val width: Float,
    val height: Float,
) {
    companion object {
        val DEFAULT = CropFrame(x = 0.1f, y = 0.2f, width = 0.8f, height = 0.6f)
    }
}

enum class FrameHandle {
    MOVE,
    LEFT, RIGHT, TOP, BOTTOM,
    TOP_LEFT, TOP_RIGHT, BOTTOM_LEFT, BOTTOM_RIGHT,
}

enum class FramePreset(val label: String) {
    FULL("Full"),
    RATIO_16_9("16:9"),
    RATIO_9_16("9:16"),
    RATIO_1_1("1:1"),
    RATIO_4_3("4:3"),
}

object FrameGeometry {
    const val MIN_WIDTH_PX = 160f
    const val MIN_HEIGHT_PX = 90f
    const val SNAP_PX = 12f

    fun clamp(frame: CropFrame, containerWidthPx: Float, containerHeightPx: Float): CropFrame {
        if (containerWidthPx <= 0f || containerHeightPx <= 0f) {
            val w = frame.width.coerceIn(0f, 1f)
            val h = frame.height.coerceIn(0f, 1f)
            return CropFrame(
                x = frame.x.coerceIn(0f, 1f - w),
                y = frame.y.coerceIn(0f, 1f - h),
                width = w,
                height = h,
            )
        }
        val minW = (MIN_WIDTH_PX / containerWidthPx).coerceAtMost(1f)
        val minH = (MIN_HEIGHT_PX / containerHeightPx).coerceAtMost(1f)
        val w = frame.width.coerceIn(minW, 1f)
        val h = frame.height.coerceIn(minH, 1f)
        return CropFrame(
            x = frame.x.coerceIn(0f, 1f - w),
            y = frame.y.coerceIn(0f, 1f - h),
            width = w,
            height = h,
        )
    }

    fun move(
        frame: CropFrame,
        dxPx: Float,
        dyPx: Float,
        containerWidthPx: Float,
        containerHeightPx: Float,
    ): CropFrame {
        if (containerWidthPx <= 0f || containerHeightPx <= 0f) return frame
        return clamp(
            frame.copy(
                x = frame.x + dxPx / containerWidthPx,
                y = frame.y + dyPx / containerHeightPx,
            ),
            containerWidthPx,
            containerHeightPx,
        )
    }

    fun resize(
        frame: CropFrame,
        handle: FrameHandle,
        dxPx: Float,
        dyPx: Float,
        containerWidthPx: Float,
        containerHeightPx: Float,
    ): CropFrame {
        if (containerWidthPx <= 0f || containerHeightPx <= 0f) return frame
        if (handle == FrameHandle.MOVE) return move(frame, dxPx, dyPx, containerWidthPx, containerHeightPx)

        var left = frame.x * containerWidthPx
        var right = left + frame.width * containerWidthPx
        var top = frame.y * containerHeightPx
        var bottom = top + frame.height * containerHeightPx

        when (handle) {
            FrameHandle.RIGHT, FrameHandle.TOP_RIGHT, FrameHandle.BOTTOM_RIGHT ->
                right = (right + dxPx).coerceIn(left + MIN_WIDTH_PX, containerWidthPx)
            else -> Unit
        }
        when (handle) {
            FrameHandle.LEFT, FrameHandle.TOP_LEFT, FrameHandle.BOTTOM_LEFT ->
                left = (left + dxPx).coerceIn(0f, right - MIN_WIDTH_PX)
            else -> Unit
        }
        when (handle) {
            FrameHandle.BOTTOM, FrameHandle.BOTTOM_LEFT, FrameHandle.BOTTOM_RIGHT ->
                bottom = (bottom + dyPx).coerceIn(top + MIN_HEIGHT_PX, containerHeightPx)
            else -> Unit
        }
        when (handle) {
            FrameHandle.TOP, FrameHandle.TOP_LEFT, FrameHandle.TOP_RIGHT ->
                top = (top + dyPx).coerceIn(0f, bottom - MIN_HEIGHT_PX)
            else -> Unit
        }

        return clamp(
            CropFrame(
                x = left / containerWidthPx,
                y = top / containerHeightPx,
                width = (right - left) / containerWidthPx,
                height = (bottom - top) / containerHeightPx,
            ),
            containerWidthPx,
            containerHeightPx,
        )
    }

    fun snap(frame: CropFrame, containerWidthPx: Float, containerHeightPx: Float): CropFrame {
        if (containerWidthPx <= 0f || containerHeightPx <= 0f) return frame
        var xPx = frame.x * containerWidthPx
        var yPx = frame.y * containerHeightPx
        val wPx = frame.width * containerWidthPx
        val hPx = frame.height * containerHeightPx

        if (xPx < SNAP_PX) xPx = 0f
        else if (containerWidthPx - (xPx + wPx) < SNAP_PX) xPx = containerWidthPx - wPx
        if (yPx < SNAP_PX) yPx = 0f
        else if (containerHeightPx - (yPx + hPx) < SNAP_PX) yPx = containerHeightPx - hPx

        return clamp(
            frame.copy(x = xPx / containerWidthPx, y = yPx / containerHeightPx),
            containerWidthPx,
            containerHeightPx,
        )
    }

    fun preset(preset: FramePreset, containerWidthPx: Float, containerHeightPx: Float): CropFrame {
        if (preset == FramePreset.FULL || containerWidthPx <= 0f || containerHeightPx <= 0f) {
            return CropFrame(0f, 0f, 1f, 1f)
        }
        val ratio = when (preset) {
            FramePreset.RATIO_16_9 -> 16f / 9f
            FramePreset.RATIO_9_16 -> 9f / 16f
            FramePreset.RATIO_1_1 -> 1f
            FramePreset.RATIO_4_3 -> 4f / 3f
            FramePreset.FULL -> 1f
        }
        val containerRatio = containerWidthPx / containerHeightPx
        val widthPx: Float
        val heightPx: Float
        if (containerRatio > ratio) {
            heightPx = containerHeightPx
            widthPx = heightPx * ratio
        } else {
            widthPx = containerWidthPx
            heightPx = widthPx / ratio
        }
        val w = widthPx / containerWidthPx
        val h = heightPx / containerHeightPx
        return CropFrame(x = (1f - w) / 2f, y = (1f - h) / 2f, width = w, height = h)
    }

    fun sizePx(frame: CropFrame, containerWidthPx: Float, containerHeightPx: Float): Pair<Int, Int> =
        (frame.width * containerWidthPx).roundToInt() to (frame.height * containerHeightPx).roundToInt()

    fun aspectLabel(frame: CropFrame, containerWidthPx: Float, containerHeightPx: Float): String {
        val (w, h) = sizePx(frame, containerWidthPx, containerHeightPx)
        if (w <= 0 || h <= 0) return "-"
        val ratio = w.toFloat() / h.toFloat()
        val known = listOf(
            16f / 9f to "16:9",
            9f / 16f to "9:16",
            1f to "1:1",
            4f / 3f to "4:3",
            3f / 2f to "3:2",
        )
        for ((knownRatio, label) in known) {
            if (kotlin.math.abs(ratio - knownRatio) < 0.02f) return label
        }
        val rounded = (ratio * 100).roundToInt() / 100f
        return "$rounded:1"
    }
}
