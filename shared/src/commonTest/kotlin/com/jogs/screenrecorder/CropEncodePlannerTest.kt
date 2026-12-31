package com.jogs.screenrecorder

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class CropEncodePlannerTest {

    @Test
    fun fullFrameKeepsSourceSizeFlooredToEven() {
        val size = CropEncodePlanner.encodedSize(1921, 1081, CropFrame(0f, 0f, 1f, 1f))
        assertEquals(1920, size.width)
        assertEquals(1080, size.height)
    }

    @Test
    fun halfFrameHalvesBothDimensions() {
        val half = CropFrame(0.25f, 0.25f, 0.5f, 0.5f)
        val size = CropEncodePlanner.encodedSize(1920, 1080, half)
        assertEquals(960, size.width)
        assertEquals(540, size.height)
    }

    @Test
    fun tinyCropClampsToMinimumEvenSize() {
        val tiny = CropFrame(0f, 0f, 0.0001f, 0.0001f)
        val size = CropEncodePlanner.encodedSize(1920, 1080, tiny)
        assertEquals(2, size.width)
        assertEquals(2, size.height)
    }

    @Test
    fun originClampsInsideSource() {
        val frame = CropFrame(0.9f, 0.9f, 0.5f, 0.5f)
        val (x, y) = CropEncodePlanner.cropOriginPx(1920, 1080, frame)
        assertTrue(x in 0..960, "x=$x")
        assertTrue(y in 0..540, "y=$y")
    }

    @Test
    fun bitrateScalesWithCroppedArea() {
        val full = CropEncodePlanner.estimatedBitrateBps(1920, 1080, CropFrame(0f, 0f, 1f, 1f))
        val half = CropEncodePlanner.estimatedBitrateBps(1920, 1080, CropFrame(0.25f, 0.25f, 0.5f, 0.5f))
        assertEquals(CropEncodePlanner.FULL_FRAME_BITRATE_BPS, full)
        assertEquals(24_000_000, full) // built-in-class reference bitrate
        assertEquals(6_000_000, half)
    }
}
