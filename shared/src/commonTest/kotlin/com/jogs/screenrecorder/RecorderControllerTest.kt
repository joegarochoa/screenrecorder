package com.jogs.screenrecorder

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class RecorderControllerTest {

    private fun assertFloatEquals(expected: Float, actual: Float) {
        assertTrue(abs(expected - actual) < 0.001f, "expected $expected but was $actual")
    }

    private fun recordingController(engine: FakeRecorderEngine = FakeRecorderEngine()): RecorderController {
        val c = RecorderController(engine)
        c.pressStartStop()
        repeat(RecorderController.COUNTDOWN_SECONDS) { c.tickOneSecond() }
        return c
    }

    // --- Defaults and enable matrix ---

    @Test
    fun initialStateIsLockedIdleWithOnlyStartEnabled() {
        val c = RecorderController()
        assertEquals(RecorderPhase.IDLE, c.phase)
        assertTrue(c.frameLocked)
        assertEquals("Unlock", c.lockLabel)
        assertEquals("Start", c.startStopLabel)
        assertTrue(c.canToggleLock)
        assertTrue(c.canPressStartStop)
        assertFalse(c.canPressPauseResume)
        assertFalse(c.canPressCut)
    }

    @Test
    fun unlockingDisablesStartPauseAndCut() {
        val engine = FakeRecorderEngine()
        val c = recordingController(engine)
        c.toggleLock()
        assertEquals("Lock", c.lockLabel)
        assertFalse(c.canPressStartStop)
        assertFalse(c.canPressPauseResume)
        assertFalse(c.canPressCut)
        // Guarded no-ops even if invoked programmatically.
        c.pressPauseResume()
        assertEquals(RecorderPhase.RECORDING, c.phase)
        assertEquals(0, engine.pauseCalls)
        c.pressStartStop()
        assertEquals(RecorderPhase.RECORDING, c.phase)
        c.toggleLock()
        assertTrue(c.canPressPauseResume)
        assertFalse(c.canPressCut) // still recording: cut needs Pause/Stop first
    }

    // --- Countdown / start / cancel ---

    @Test
    fun countdownRunsThreeSecondsThenRecordingStartsEngine() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.pressStartStop()
        assertEquals(RecorderPhase.COUNTDOWN, c.phase)
        assertEquals(3, c.countdownRemaining)
        assertEquals("Cancel", c.startStopLabel)
        c.tickOneSecond()
        c.tickOneSecond()
        assertEquals(RecorderPhase.COUNTDOWN, c.phase)
        assertEquals(0, engine.startCalls)
        c.tickOneSecond()
        assertEquals(RecorderPhase.RECORDING, c.phase)
        assertEquals(1, engine.startCalls)
        assertEquals(0L, c.elapsedSeconds)
    }

    @Test
    fun countdownCanBeCancelledWithoutStartingEngine() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.pressStartStop()
        c.tickOneSecond()
        c.pressStartStop()
        assertEquals(RecorderPhase.IDLE, c.phase)
        assertEquals(0, engine.startCalls)
    }

    // --- Recording / pause / resume / stop ---

    @Test
    fun elapsedAdvancesOnlyWhileRecording() {
        val c = recordingController()
        repeat(3) { c.tickOneSecond() }
        assertEquals(3L, c.elapsedSeconds)
        c.pressPauseResume()
        assertEquals(RecorderPhase.PAUSED, c.phase)
        assertEquals("Resume", c.pauseResumeLabel)
        repeat(3) { c.tickOneSecond() }
        assertEquals(3L, c.elapsedSeconds, "pause freezes timer")
    }

    @Test
    fun resumeIsInstantWithoutCountdown() {
        val c = recordingController()
        c.tickOneSecond()
        c.pressPauseResume()
        c.pressPauseResume()
        assertEquals(RecorderPhase.RECORDING, c.phase)
        assertEquals(1L, c.elapsedSeconds)
    }

    @Test
    fun pauseInIdleIsNoOp() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.pressPauseResume()
        assertEquals(RecorderPhase.IDLE, c.phase)
        assertEquals(0, engine.pauseCalls)
    }

    @Test
    fun stopFromPausedSavesFakeRecordingAndResets() {
        val engine = FakeRecorderEngine()
        val c = recordingController(engine)
        repeat(5) { c.tickOneSecond() }
        c.pressPauseResume()
        c.pressStartStop()
        assertEquals(RecorderPhase.IDLE, c.phase)
        assertEquals(1, engine.stopCalls)
        assertEquals(1, c.recordings.size)
        assertEquals(5L, c.recordings[0].durationSeconds)
        assertTrue(c.recordings[0].sizeBytes > 0)
        assertEquals(0L, c.elapsedSeconds)
    }

    @Test
    fun resumeCountdownDelaysResumeUntilTicksComplete() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.setResumeCountdownOption(3)
        c.pressStartStop()
        repeat(3) { c.tickOneSecond() }
        repeat(2) { c.tickOneSecond() }
        c.pressPauseResume()
        assertEquals(RecorderPhase.PAUSED, c.phase)
        c.pressPauseResume()
        assertEquals(RecorderPhase.COUNTDOWN, c.phase)
        assertTrue(c.countdownForResume)
        assertEquals(0, engine.resumeCalls)
        repeat(3) { c.tickOneSecond() }
        assertEquals(RecorderPhase.RECORDING, c.phase)
        assertEquals(1, engine.resumeCalls)
        assertEquals(2L, c.elapsedSeconds)
    }

    @Test
    fun resumeCountdownCancelReturnsToPaused() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.setResumeCountdownOption(5)
        c.pressStartStop()
        repeat(3) { c.tickOneSecond() }
        c.pressPauseResume()
        c.pressPauseResume()
        assertEquals(RecorderPhase.COUNTDOWN, c.phase)
        c.tickOneSecond()
        c.pressStartStop() // cancel resume countdown
        assertEquals(RecorderPhase.PAUSED, c.phase)
        assertFalse(c.countdownForResume)
        assertEquals(0, engine.resumeCalls)
    }

    @Test
    fun cutTrimStartRemovesBeginningOnly() {
        val c = recordingController()
        repeat(45) { c.tickOneSecond() }
        c.pressPauseResume() // pause first: enables cut
        c.openCutPreview(CutMode.TRIM_START)
        assertEquals(0L to 30L, c.cutPreviewRange())
        c.setCutIn(12)
        assertEquals(33L, c.keptDurationAfterCut())
        c.confirmCutPreview()
        assertEquals(33L, c.elapsedSeconds)
        assertEquals(listOf(CutRange(0, 12)), c.excludedRanges)
        assertEquals(RecorderPhase.PAUSED, c.phase)
    }

    // --- Cut (fake preview in Phase 1) ---

    @Test
    fun cutOpensOnlyAfterPauseOrStop() {
        val c = recordingController()
        repeat(45) { c.tickOneSecond() }
        c.openCutPreview() // still recording: disabled, no-op
        assertFalse(c.showCutPreview)
        assertEquals(RecorderPhase.RECORDING, c.phase)
        c.pressPauseResume()
        c.openCutPreview()
        assertEquals(RecorderPhase.PAUSED, c.phase)
        assertTrue(c.showCutPreview)
        assertEquals(15L to 45L, c.cutPreviewRange())
        // Nothing cut on open:
        assertEquals(45L, c.elapsedSeconds)
        assertTrue(c.recordings.isEmpty())
        c.cancelCutPreview()
        assertFalse(c.showCutPreview)
        assertEquals(RecorderPhase.PAUSED, c.phase)
        assertEquals(45L, c.elapsedSeconds)
    }

    @Test
    fun cutConfirmTruncatesFromInToEndAndStaysPaused() {
        val c = recordingController()
        repeat(10) { c.tickOneSecond() }
        c.pressPauseResume()
        c.openCutPreview() // default IN=0, OUT=10 (whole preview)
        c.setCutIn(3)
        assertEquals(3L, c.keptDurationAfterCut())
        c.confirmCutPreview()
        assertFalse(c.showCutPreview)
        assertEquals(RecorderPhase.PAUSED, c.phase)
        assertEquals(3L, c.elapsedSeconds)
        assertEquals(listOf(CutRange(3, 10)), c.excludedRanges)
    }

    @Test
    fun cutTruncateExample45To32Plus10Equals42() {
        val c = recordingController()
        repeat(45) { c.tickOneSecond() }
        c.pressPauseResume()
        c.openCutPreview()
        assertEquals(15L to 45L, c.cutPreviewRange())
        c.setCutIn(32) // unwanted scene starts at 32s: remove 32..end
        c.confirmCutPreview()
        assertEquals(32L, c.elapsedSeconds)
        c.pressPauseResume() // resume appends new material after the cut
        repeat(10) { c.tickOneSecond() }
        assertEquals(42L, c.elapsedSeconds)
        assertEquals(55L, c.originalSeconds)
        c.pressStartStop() // stop saves kept duration
        assertEquals(42L, c.recordings.single().durationSeconds)
    }

    @Test
    fun cutHandlesCannotCross() {
        val c = recordingController()
        repeat(20) { c.tickOneSecond() }
        c.pressPauseResume()
        c.openCutPreview()
        c.setCutIn(18)
        c.setCutOut(5) // clamped to IN+1
        assertEquals(19L, c.cutOutSec)
        c.setCutIn(100) // clamped to OUT-1
        assertEquals(18L, c.cutInSec)
    }

    @Test
    fun cutDisabledOnFreshAppAndWhileRecording() {
        val c = RecorderController()
        assertFalse(c.canPressCut) // fresh app, no previous recording
        c.openCutPreview()
        assertFalse(c.showCutPreview)
        val rec = recordingController()
        repeat(5) { rec.tickOneSecond() }
        assertFalse(rec.canPressCut) // recording: pause/stop first
        rec.openCutPreview()
        assertFalse(rec.showCutPreview)
        rec.pressPauseResume()
        assertTrue(rec.canPressCut) // pause trigger enables cut
        rec.openCutPreview()
        assertTrue(rec.showCutPreview)
    }

    @Test
    fun cutAfterStopTrimsSavedRecording() {
        val c = recordingController()
        repeat(45) { c.tickOneSecond() }
        c.pressPauseResume()
        c.pressStartStop() // stop from paused saves 45s
        assertEquals(RecorderPhase.IDLE, c.phase)
        assertEquals(45L, c.recordings.single().durationSeconds)
        assertTrue(c.canPressCut) // stop trigger enables cut in Idle
        c.openCutPreview()
        c.setCutIn(32)
        c.confirmCutPreview()
        assertEquals(32L, c.elapsedSeconds)
        assertEquals(32L, c.recordings.single().durationSeconds)
    }

    // --- Frame editing guards + geometry ---

    @Test
    fun frameEditsAreNoOpsWhileLocked() {
        val c = RecorderController()
        val before = c.frame
        c.moveFrameBy(100f, 100f, 1000f, 1000f)
        c.resizeFrameBy(FrameHandle.RIGHT, 100f, 0f, 1000f, 1000f)
        c.applyPreset(FramePreset.FULL, 1000f, 1000f)
        c.snapFrame(1000f, 1000f)
        assertEquals(before, c.frame)
    }

    @Test
    fun formatElapsed() {
        assertEquals("00:00:00", RecorderController.formatElapsed(0))
        assertEquals("01:01:01", RecorderController.formatElapsed(3661))
        assertEquals("00:00:45", RecorderController.formatElapsed(45))
    }

    @Test
    fun moveClampsToScreen() {
        val moved = FrameGeometry.move(CropFrame.DEFAULT, 10_000f, -10_000f, 1000f, 1000f)
        assertFloatEquals(0.2f, moved.x) // 1 - width(0.8)
        assertFloatEquals(0f, moved.y)
    }

    @Test
    fun resizeRightAndLeftRespectMinimumSize() {
        val shrunk = FrameGeometry.resize(CropFrame.DEFAULT, FrameHandle.RIGHT, -10_000f, 0f, 1000f, 1000f)
        assertFloatEquals(160f / 1000f, shrunk.width)
        val grown = FrameGeometry.resize(CropFrame.DEFAULT, FrameHandle.LEFT, -50f, 0f, 1000f, 1000f)
        assertFloatEquals(0.05f, grown.x)
        assertFloatEquals(0.85f, grown.width)
    }

    @Test
    fun resizeCornerMovesBothAxes() {
        val resized = FrameGeometry.resize(CropFrame.DEFAULT, FrameHandle.BOTTOM_RIGHT, 100f, 100f, 1000f, 1000f)
        assertFloatEquals(0.9f, resized.width)
        assertFloatEquals(0.7f, resized.height)
        assertFloatEquals(0.1f, resized.x)
        assertFloatEquals(0.2f, resized.y)
    }

    @Test
    fun snapAttractsToEdgesWithin12Px() {
        val nearLeft = FrameGeometry.snap(CropFrame(0.005f, 0.5f, 0.5f, 0.4f), 1000f, 1000f)
        assertFloatEquals(0f, nearLeft.x)
        val nearRight = FrameGeometry.snap(CropFrame(0.5f, 0.5f, 0.49f, 0.4f), 1000f, 1000f)
        assertFloatEquals(0.51f, nearRight.x)
    }

    @Test
    fun presetsFitAndCenter() {
        val full = FrameGeometry.preset(FramePreset.FULL, 1000f, 1000f)
        assertEquals(CropFrame(0f, 0f, 1f, 1f), full)
        val wide = FrameGeometry.preset(FramePreset.RATIO_16_9, 1000f, 1000f)
        assertFloatEquals(1f, wide.width)
        assertFloatEquals(0.5625f, wide.height)
        assertFloatEquals(0f, wide.x)
        assertFloatEquals(0.21875f, wide.y)
        val tall = FrameGeometry.preset(FramePreset.RATIO_9_16, 1000f, 1000f)
        assertFloatEquals(0.5625f, tall.width)
        assertFloatEquals(1f, tall.height)
    }

    @Test
    fun sizeAndAspectLabels() {
        val frame = FrameGeometry.preset(FramePreset.RATIO_16_9, 1600f, 1600f)
        val (w, h) = FrameGeometry.sizePx(frame, 1600f, 1600f)
        assertEquals(1600, w)
        assertEquals(900, h)
        assertEquals("16:9", FrameGeometry.aspectLabel(frame, 1600f, 1600f))
    }

    // --- Source-aware routing + broadcast status reconciliation ---

    @Test
    fun startRoutesSelectedSourceAndFrameToEngine() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        assertEquals(RecordingSource.BROADCAST, c.recordingSource)
        c.pressStartStop()
        repeat(RecorderController.COUNTDOWN_SECONDS) { c.tickOneSecond() }
        assertEquals(1, engine.startCalls)
        assertEquals(RecordingSource.BROADCAST, engine.lastSource)
        assertEquals(CropFrame.DEFAULT, engine.lastFrame)
        assertEquals(CropFrame.DEFAULT, engine.lastCropFrame)
        c.pressStartStop() // stop
        c.cycleRecordingSource()
        assertEquals(RecordingSource.SCREEN_CAPTURE, c.recordingSource)
        c.setCountdownOption(0)
        c.pressStartStop()
        assertEquals(RecordingSource.SCREEN_CAPTURE, engine.lastSource)
    }

    @Test
    fun frameEditsPublishCropToEngine() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.toggleLock()
        c.moveFrameBy(100f, 50f, 1000f, 1000f)
        assertEquals(c.frame, engine.lastCropFrame)
        c.applyPreset(FramePreset.FULL, 1000f, 1000f)
        assertEquals(c.frame, engine.lastCropFrame)
    }

    @Test
    fun broadcastStatusReconcilesPauseResumeFinish() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.setCountdownOption(0)
        c.pressStartStop()
        assertEquals(RecorderPhase.RECORDING, c.phase)
        c.handleBroadcastStatus("paused")
        assertEquals(RecorderPhase.PAUSED, c.phase)
        assertEquals(0, engine.pauseCalls) // echo only, no re-notify
        c.handleBroadcastStatus("resumed")
        assertEquals(RecorderPhase.RECORDING, c.phase)
        c.handleBroadcastStatus("finished")
        assertEquals(RecorderPhase.IDLE, c.phase)
        assertEquals(1, c.recordings.size)
        assertEquals(0, engine.stopCalls) // broadcast already over
        assertTrue(c.hasTriggeredStopOrPause)
    }

    @Test
    fun manualBroadcastStartIsAdoptedWhileIdle() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.handleBroadcastStatus("started")
        assertEquals(RecorderPhase.RECORDING, c.phase)
        assertEquals(0, engine.startCalls) // picker-started, not engine-started
    }
}
