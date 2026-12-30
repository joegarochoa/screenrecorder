package com.jogs.screenrecorder

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class WatermarkTest {

    @Test
    fun bottomRightAnchorPutsBoxAtBottomRightCorner() {
        val rect = WatermarkGeometry.rect(1000, 1000, WatermarkSettings(enabled = true, sizePercent = 20f))
        assertEquals(200, rect.width)
        assertEquals(50, rect.height) // 4:1 banner
        assertEquals(800, rect.x)
        assertEquals(950, rect.y)
    }

    @Test
    fun topLeftAnchorPutsBoxAtOrigin() {
        val rect = WatermarkGeometry.rect(
            1000, 1000,
            WatermarkSettings(enabled = true, anchor = WatermarkAnchor.TOP_LEFT, sizePercent = 20f),
        )
        assertEquals(0, rect.x)
        assertEquals(0, rect.y)
    }

    @Test
    fun customPositionIsTopLeftPercentClampedInside() {
        val rect = WatermarkGeometry.rect(
            1000, 500,
            WatermarkSettings(enabled = true, xPercent = 90f, yPercent = 80f, sizePercent = 20f),
        )
        assertTrue(rect.x + rect.width <= 1000)
        assertTrue(rect.y + rect.height <= 500)
        val origin = WatermarkGeometry.rect(
            1000, 500,
            WatermarkSettings(enabled = true, xPercent = 23f, yPercent = 71f, sizePercent = 20f),
        )
        assertEquals(230, origin.x)
        assertEquals(355, origin.y)
    }

    @Test
    fun settingsSanitizeRanges() {
        val s = WatermarkSettings(text = "  ", sizePercent = 500f, opacity = 2f, xPercent = -10f).sanitized()
        assertEquals("Watermark", s.text)
        assertEquals(100f, s.sizePercent)
        assertEquals(1f, s.opacity)
        assertEquals(0f, s.xPercent)
    }

    @Test
    fun controllerWatermarkMutators() {
        val c = RecorderController()
        assertTrue(!c.watermark.enabled)
        c.setWatermarkEnabled(true)
        c.setWatermarkText("Hello")
        c.setWatermarkAnchor(WatermarkAnchor.CENTER)
        c.setWatermarkPosition(23f, 71f)
        assertEquals("Hello", c.watermark.text)
        assertEquals(23f, c.watermark.xPercent)
        // Anchor change clears custom position.
        c.setWatermarkAnchor(WatermarkAnchor.TOP_LEFT)
        assertEquals(null, c.watermark.xPercent)
        assertEquals(WatermarkAnchor.TOP_LEFT, c.watermark.anchor)
    }
}
