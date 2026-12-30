package com.jogs.screenrecorder

enum class WatermarkAnchor(val label: String, val xFraction: Float, val yFraction: Float) {
    TOP_LEFT("Top-Left", 0f, 0f),
    TOP_CENTER("Top-Center", 0.5f, 0f),
    TOP_RIGHT("Top-Right", 1f, 0f),
    CENTER_LEFT("Center-Left", 0f, 0.5f),
    CENTER("Center", 0.5f, 0.5f),
    CENTER_RIGHT("Center-Right", 1f, 0.5f),
    BOTTOM_LEFT("Bottom-Left", 0f, 1f),
    BOTTOM_CENTER("Bottom-Center", 0.5f, 1f),
    BOTTOM_RIGHT("Bottom-Right", 1f, 1f),
}

/**
 * Watermark settings (Phase 6). Position is either an [anchor] preset or
 * explicit custom [xPercent]/[yPercent] (top-left, 0..100) when both set.
 * Persistence across launches is deferred (in-memory skeleton, like the
 * Phase 1 frame); platform persistence arrives with device work (2B).
 */
data class WatermarkSettings(
    val enabled: Boolean = false,
    val text: String = "Watermark",
    val anchor: WatermarkAnchor = WatermarkAnchor.BOTTOM_RIGHT,
    val xPercent: Float? = null,
    val yPercent: Float? = null,
    val sizePercent: Float = 20f,
    val opacity: Float = 0.8f,
) {
    fun sanitized(): WatermarkSettings = copy(
        text = text.trim().ifEmpty { "Watermark" },
        xPercent = xPercent?.coerceIn(0f, 100f),
        yPercent = yPercent?.coerceIn(0f, 100f),
        sizePercent = sizePercent.coerceIn(5f, 100f),
        opacity = opacity.coerceIn(0f, 1f),
    )
}

data class PixelRect(val x: Int, val y: Int, val width: Int, val height: Int)

object WatermarkGeometry {
    /** Watermark banner box (4:1) inside a container, clamped fully inside. */
    fun rect(containerWidthPx: Int, containerHeightPx: Int, settings: WatermarkSettings): PixelRect {
        val s = settings.sanitized()
        val w = maxOf(1, (containerWidthPx * s.sizePercent / 100f).toInt())
        val h = maxOf(1, w / 4)
        val fx = s.xPercent?.let { it / 100f } ?: s.anchor.xFraction
        val fy = s.yPercent?.let { it / 100f } ?: s.anchor.yFraction
        // Anchor fractions describe the box edge point (0=start edge, 1=end edge).
        var x = (fx * containerWidthPx - fx * w).toInt()
        var y = (fy * containerHeightPx - fy * h).toInt()
        if (s.xPercent != null) x = (fx * containerWidthPx).toInt()
        if (s.yPercent != null) y = (fy * containerHeightPx).toInt()
        return PixelRect(
            x = x.coerceIn(0, maxOf(0, containerWidthPx - w)),
            y = y.coerceIn(0, maxOf(0, containerHeightPx - h)),
            width = minOf(w, containerWidthPx),
            height = minOf(h, containerHeightPx),
        )
    }
}
