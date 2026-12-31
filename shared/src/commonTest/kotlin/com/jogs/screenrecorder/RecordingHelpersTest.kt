package com.jogs.screenrecorder

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class RecordingHelpersTest {

    @Test
    fun ladderCapsAtSourceAndDefaultsToSecond() {
        val options = QualityLadder.optionsFor(1920, 1080)
        assertEquals(listOf("Native 1920x1080", "1280x720", "852x480"), options.map { it.label })
        assertEquals(1, QualityLadder.defaultIndex(options))
    }

    @Test
    fun ladderForSmallSourceOnlyNative() {
        val options = QualityLadder.optionsFor(640, 480)
        assertEquals(1, options.size)
        assertEquals(0, QualityLadder.defaultIndex(options))
    }

    @Test
    fun qualityLockedWhileRecordingEditableWhilePaused() {
        val c = RecorderController()
        c.selectQuality(0, 3)
        assertEquals(0, c.selectedQualityIndex)
        c.pressStartStop()
        repeat(3) { c.tickOneSecond() }
        c.selectQuality(2, 3) // recording: ignored
        assertEquals(0, c.selectedQualityIndex)
        c.pressPauseResume()
        c.selectQuality(2, 3) // paused: allowed
        assertEquals(2, c.selectedQualityIndex)
    }

    @Test
    fun countdownOptionZeroStartsImmediately() {
        val engine = FakeRecorderEngine()
        val c = RecorderController(engine)
        c.cycleCountdownOption() // 3 -> 5
        c.cycleCountdownOption() // 5 -> 0
        assertEquals(0, c.countdownOptionSec)
        c.pressStartStop()
        assertEquals(RecorderPhase.RECORDING, c.phase)
        assertEquals(1, engine.startCalls)
    }

    @Test
    fun interruptionAndRotationPauseRecording() {
        val c = RecorderController()
        c.pressStartStop()
        repeat(3) { c.tickOneSecond() }
        c.onInterruption()
        assertEquals(RecorderPhase.PAUSED, c.phase)
        c.pressPauseResume()
        c.onRotationChanged()
        assertEquals(RecorderPhase.PAUSED, c.phase)
    }

    @Test
    fun recoveryAppendsUnfinishedSegments() {
        val engine = FakeRecorderEngine().apply {
            unfinishedRecordings = listOf(FakeRecording(12, 2_000_000))
        }
        val c = RecorderController(engine)
        c.recoverUnfinishedSegments()
        assertEquals(1, c.recordings.size)
        assertEquals(12L, c.recordings[0].durationSeconds)
    }

    @Test
    fun filenameTokensAndTrimAndEstimate() {
        assertEquals(
            "screenrecorder-0007-42s",
            RecordingHelpers.filenameFor("screenrecorder-{index}-{seconds}s", 7, 42),
        )
        val trimmed = RecordingHelpers.trim(FakeRecording(100, 1_000_000), 10, 60)
        assertEquals(50L, trimmed.durationSeconds)
        assertEquals(500_000L, trimmed.sizeBytes)
        assertEquals(1_000_000L, RecordingHelpers.estimateStorageBytes(8, 1_000_000))
    }

    @Test
    fun recordingSourceCyclesOnlyWhileIdle() {
        val c = RecorderController()
        assertEquals(RecordingSource.BROADCAST, c.recordingSource)
        c.cycleRecordingSource()
        assertEquals(RecordingSource.SCREEN_CAPTURE, c.recordingSource)
        c.cycleRecordingSource()
        assertEquals(RecordingSource.IN_APP, c.recordingSource)
        c.pressStartStop()
        repeat(3) { c.tickOneSecond() } // recording (fake)
        c.cycleRecordingSource() // ignored while recording
        assertEquals(RecordingSource.IN_APP, c.recordingSource)
        c.pressStartStop()
        c.cycleRecordingSource()
        assertEquals(RecordingSource.BROADCAST, c.recordingSource)
    }

    @Test
    fun audioAndTogglesDefaultOffExceptAutosave() {
        val c = RecorderController()
        assertFalse(c.micEnabled)
        assertFalse(c.appAudioEnabled)
        assertFalse(c.touchIndicatorEnabled)
        assertFalse(c.gridGuidesEnabled)
        assertTrue(c.autoSaveEnabled)
    }
}
