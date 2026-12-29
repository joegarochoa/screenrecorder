package com.jogs.screenrecorder

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

enum class RecorderPhase {
    IDLE, COUNTDOWN, RECORDING, PAUSED,
}

/** Recording backend. Phase 1 uses [FakeRecorderEngine] only — no real capture. */
interface RecorderEngine {
    fun startRecording()
    fun pauseRecording()
    fun resumeRecording()
    fun stopRecording()
}

class FakeRecorderEngine : RecorderEngine {
    var startCalls = 0
        private set
    var pauseCalls = 0
        private set
    var resumeCalls = 0
        private set
    var stopCalls = 0
        private set

    override fun startRecording() { startCalls++ }
    override fun pauseRecording() { pauseCalls++ }
    override fun resumeRecording() { resumeCalls++ }
    override fun stopRecording() { stopCalls++ }
}

data class FakeRecording(
    val durationSeconds: Long,
    val sizeBytes: Long,
)

/**
 * Phase 1 state machine (PROJECT.md §3.1–3.4, enable matrix).
 *
 * Invariants enforced here, independent of UI button enabled flags:
 * - Frame starts LOCKED; while unlocked, Start/Pause/Cut are no-ops.
 * - Pause/Resume only in RECORDING/PAUSED; Cut opens only from RECORDING
 *   and auto-pauses (fake preview — real cut is Phase 5).
 * - Countdown (3s) precedes recording; Pause freezes elapsed time;
 *   Resume is instant (no countdown).
 */
class RecorderController(
    private val engine: RecorderEngine = FakeRecorderEngine(),
) {
    var phase by mutableStateOf(RecorderPhase.IDLE)
        private set
    var frameLocked by mutableStateOf(true)
        private set
    var frame by mutableStateOf(CropFrame.DEFAULT)
        private set
    var countdownRemaining by mutableStateOf(0)
        private set
    var elapsedSeconds by mutableStateOf(0L)
        private set
    var showCutPreview by mutableStateOf(false)
        private set
    var recordings by mutableStateOf<List<FakeRecording>>(emptyList())
        private set
    var statusMessage by mutableStateOf("Phase 1 fake engine — no real recording")
        private set

    val isFrameEditing: Boolean get() = !frameLocked
    val canToggleLock: Boolean get() = true
    val canPressStartStop: Boolean get() = frameLocked
    val canPressPauseResume: Boolean
        get() = frameLocked && (phase == RecorderPhase.RECORDING || phase == RecorderPhase.PAUSED)
    val canPressCut: Boolean
        get() = frameLocked && phase == RecorderPhase.RECORDING

    val lockLabel: String get() = if (frameLocked) "Unlock" else "Lock"
    val startStopLabel: String
        get() = when (phase) {
            RecorderPhase.IDLE -> "Start"
            RecorderPhase.COUNTDOWN -> "Cancel"
            RecorderPhase.RECORDING, RecorderPhase.PAUSED -> "Stop"
        }
    val pauseResumeLabel: String
        get() = if (phase == RecorderPhase.PAUSED) "Resume" else "Pause"

    fun toggleLock() {
        frameLocked = !frameLocked
        if (!frameLocked) {
            showCutPreview = false
            statusMessage = "Frame unlocked — drag edges/corners/body to edit"
        } else {
            statusMessage = "Frame locked"
        }
    }

    fun pressStartStop() {
        if (!frameLocked) return
        when (phase) {
            RecorderPhase.IDLE -> {
                phase = RecorderPhase.COUNTDOWN
                countdownRemaining = COUNTDOWN_SECONDS
                showCutPreview = false
                statusMessage = "Starting in $COUNTDOWN_SECONDS…"
            }
            RecorderPhase.COUNTDOWN -> {
                phase = RecorderPhase.IDLE
                countdownRemaining = 0
                statusMessage = "Countdown cancelled"
            }
            RecorderPhase.RECORDING, RecorderPhase.PAUSED -> stopInternal()
        }
    }

    fun pressPauseResume() {
        if (!canPressPauseResume) return
        when (phase) {
            RecorderPhase.RECORDING -> {
                engine.pauseRecording()
                phase = RecorderPhase.PAUSED
                statusMessage = "Paused (fake)"
            }
            RecorderPhase.PAUSED -> {
                engine.resumeRecording()
                phase = RecorderPhase.RECORDING
                statusMessage = "Recording (fake)"
            }
            else -> Unit
        }
    }

    /** Cut (fake in Phase 1): auto-pause + open preview; nothing is cut. */
    fun openCutPreview() {
        if (!canPressCut) return
        engine.pauseRecording()
        phase = RecorderPhase.PAUSED
        showCutPreview = true
        statusMessage = "Cut preview open — nothing cut yet (fake, Phase 5)"
    }

    fun cancelCutPreview() {
        if (!showCutPreview) return
        showCutPreview = false
        statusMessage = "Cut cancelled — nothing deleted"
    }

    /** Fake confirm: closes preview, stays paused, duration unchanged. Real cut is Phase 5. */
    fun confirmCutPreview() {
        if (!showCutPreview) return
        showCutPreview = false
        statusMessage = "Fake cut confirmed — no data changed (Phase 5)"
    }

    /** One-second clock tick driven by the UI timer. Tests call this directly. */
    fun tickOneSecond() {
        when (phase) {
            RecorderPhase.COUNTDOWN -> {
                countdownRemaining--
                if (countdownRemaining > 0) {
                    statusMessage = "Starting in $countdownRemaining…"
                }
                if (countdownRemaining <= 0) {
                    countdownRemaining = 0
                    elapsedSeconds = 0L
                    phase = RecorderPhase.RECORDING
                    engine.startRecording()
                    statusMessage = "Recording (fake)"
                }
            }
            RecorderPhase.RECORDING -> elapsedSeconds++
            RecorderPhase.IDLE, RecorderPhase.PAUSED -> Unit
        }
    }

    private fun stopInternal() {
        engine.stopRecording()
        val recording = FakeRecording(
            durationSeconds = elapsedSeconds,
            sizeBytes = estimateSizeBytes(elapsedSeconds),
        )
        recordings = recordings + recording
        phase = RecorderPhase.IDLE
        countdownRemaining = 0
        elapsedSeconds = 0L
        showCutPreview = false
        statusMessage = "Saved fake recording ${formatElapsed(recording.durationSeconds)}"
    }

    // Frame editing — no-ops while locked.

    fun moveFrameBy(dxPx: Float, dyPx: Float, containerWidthPx: Float, containerHeightPx: Float) {
        if (frameLocked) return
        frame = FrameGeometry.move(frame, dxPx, dyPx, containerWidthPx, containerHeightPx)
    }

    fun resizeFrameBy(handle: FrameHandle, dxPx: Float, dyPx: Float, containerWidthPx: Float, containerHeightPx: Float) {
        if (frameLocked) return
        frame = FrameGeometry.resize(frame, handle, dxPx, dyPx, containerWidthPx, containerHeightPx)
    }

    fun snapFrame(containerWidthPx: Float, containerHeightPx: Float) {
        if (frameLocked) return
        frame = FrameGeometry.snap(frame, containerWidthPx, containerHeightPx)
    }

    fun applyPreset(preset: FramePreset, containerWidthPx: Float, containerHeightPx: Float) {
        if (frameLocked) return
        frame = FrameGeometry.preset(preset, containerWidthPx, containerHeightPx)
    }

    /** Fake preview window: last 30 s (or whole recording) in total elapsed time. */
    fun cutPreviewRange(): Pair<Long, Long> {
        val end = elapsedSeconds
        val start = if (end > CUT_PREVIEW_SECONDS) end - CUT_PREVIEW_SECONDS else 0L
        return start to end
    }

    companion object {
        const val COUNTDOWN_SECONDS = 3
        const val CUT_PREVIEW_SECONDS = 30L

        fun formatElapsed(totalSeconds: Long): String {
            val h = totalSeconds / 3600
            val m = (totalSeconds % 3600) / 60
            val s = totalSeconds % 60
            return "${h.toString().padStart(2, '0')}:${m.toString().padStart(2, '0')}:${s.toString().padStart(2, '0')}"
        }

        private fun estimateSizeBytes(durationSeconds: Long): Long {
            // Fake ~1.5 Mbit/s estimate so the saved list shows plausible sizes in Phase 1.
            return maxOf(durationSeconds * 187_500L, 1_024L)
        }
    }
}
