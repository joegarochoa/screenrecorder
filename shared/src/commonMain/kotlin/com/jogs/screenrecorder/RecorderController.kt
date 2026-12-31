package com.jogs.screenrecorder

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

enum class RecorderPhase {
    IDLE, COUNTDOWN, RECORDING, PAUSED,
}

/** Recording source: system broadcast vs on-device in-app content (Phase 10). */
enum class RecordingSource(val label: String) {
    BROADCAST("Broadcast (ReplayKit)"),
    IN_APP("In-App Content"),
}

/** Recording backend. Phase 1 uses [FakeRecorderEngine] only — no real capture. */
interface RecorderEngine {
    fun startRecording()
    fun pauseRecording()
    fun resumeRecording()
    fun stopRecording()
}

class FakeRecorderEngine : RecorderEngine {
    /** Unfinished segments a later launch can recover (Phase 7 skeleton). */
    var unfinishedRecordings: List<FakeRecording> = emptyList()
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
    /** Original content seconds incl. excluded ranges (kept = elapsed). */
    var originalSeconds by mutableStateOf(0L)
        private set
    var excludedRanges by mutableStateOf<List<CutRange>>(emptyList())
        private set
    var cutInSec by mutableStateOf<Long?>(null)
        private set
    var cutOutSec by mutableStateOf<Long?>(null)
        private set
    var showCutPreview by mutableStateOf(false)
        private set
    var recordings by mutableStateOf<List<FakeRecording>>(emptyList())
        private set
    var statusMessage by mutableStateOf("Phase 1 fake engine — no real recording")
        private set
    var watermark by mutableStateOf(WatermarkSettings())
        private set

    // Phase 7 helper state (idle/paused-editable where noted).
    var selectedQualityIndex by mutableStateOf(1)
        private set
    var micEnabled by mutableStateOf(false)
        private set
    var appAudioEnabled by mutableStateOf(false)
        private set
    var touchIndicatorEnabled by mutableStateOf(false)
        private set
    var gridGuidesEnabled by mutableStateOf(false)
        private set
    var autoSaveEnabled by mutableStateOf(true)
        private set
    var countdownOptionSec by mutableStateOf(3)
        private set
    var filenameTemplate by mutableStateOf("screenrecorder-{index}-{seconds}s")
        private set
    var recordingSource by mutableStateOf(RecordingSource.BROADCAST)
        private set

    val canChangeQuality: Boolean
        get() = phase == RecorderPhase.IDLE || phase == RecorderPhase.PAUSED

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
            cutInSec = null
            cutOutSec = null
            statusMessage = "Frame unlocked — drag edges/corners/body to edit"
        } else {
            statusMessage = "Frame locked"
        }
    }

    fun pressStartStop() {
        if (!frameLocked) return
        when (phase) {
            RecorderPhase.IDLE -> {
                if (countdownOptionSec <= 0) {
                    beginRecording()
                } else {
                    phase = RecorderPhase.COUNTDOWN
                    countdownRemaining = countdownOptionSec
                    showCutPreview = false
                    statusMessage = "Starting in $countdownOptionSec…"
                }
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

    /** Cut (Phase 5): auto-pause + open preview of the last 30 content
     * seconds in original-timeline coordinates. Nothing is cut yet. */
    fun openCutPreview() {
        if (!canPressCut) return
        engine.pauseRecording()
        phase = RecorderPhase.PAUSED
        showCutPreview = true
        val (start, end) = cutPreviewRange()
        cutInSec = start
        cutOutSec = end
        statusMessage = "Cut preview open — nothing cut yet"
    }

    fun cancelCutPreview() {
        if (!showCutPreview) return
        showCutPreview = false
        cutInSec = null
        cutOutSec = null
        statusMessage = "Cut cancelled — nothing deleted"
    }

    fun setCutIn(sec: Long) {
        if (!showCutPreview) return
        val (start, end) = cutPreviewRange()
        val out = cutOutSec ?: end
        cutInSec = sec.coerceIn(start, maxOf(start, out - 1))
    }

    /** Legacy OUT setter retained for API compatibility; truncate semantics use IN only. */
    fun setCutOut(sec: Long) {
        if (!showCutPreview) return
        val (start, end) = cutPreviewRange()
        val inn = cutInSec ?: start
        cutOutSec = sec.coerceIn(minOf(end, inn + 1), end)
    }

    /** Owner-confirmed Phase 5 semantics (2026-12-31): cut truncates from
     * the selected scene start (IN) through the end of the recording. */
    fun keptDurationAfterTruncate(): Long {
        val inn = cutInSec ?: return elapsedSeconds
        return CutEditList.keptDurationSec(originalSeconds, excludedRanges + CutRange(inn, originalSeconds))
    }

    val canConfirmCut: Boolean
        get() = showCutPreview && cutInSec != null && cutOutSec != null && cutOutSec!! > cutInSec!!

    /** Kept duration if the current selection were confirmed now (truncate semantics). */
    fun keptDurationAfterCut(): Long = keptDurationAfterTruncate()

    /** Confirm truncate: exclude IN..end-of-recording (as of now), stay
     * paused. Resuming afterwards appends new material after the cut. */
    fun confirmCutPreview() {
        if (!canConfirmCut) return
        val range = CutRange(cutInSec!!, originalSeconds)
        excludedRanges = CutEditList.normalize(excludedRanges + range, originalSeconds)
        elapsedSeconds = CutEditList.keptDurationSec(originalSeconds, excludedRanges)
        showCutPreview = false
        cutInSec = null
        cutOutSec = null
        statusMessage = "Truncated at ${RecorderController.formatElapsed(range.startSec)} — removed ${RecorderController.formatElapsed(range.durationSec)} to end"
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
                    beginRecording()
                }
            }
            RecorderPhase.RECORDING -> {
                originalSeconds++
                elapsedSeconds++
            }
            RecorderPhase.IDLE, RecorderPhase.PAUSED -> Unit
        }
    }

    private fun beginRecording() {
        elapsedSeconds = 0L
        originalSeconds = 0L
        excludedRanges = emptyList()
        cutInSec = null
        cutOutSec = null
        showCutPreview = false
        phase = RecorderPhase.RECORDING
        engine.startRecording()
        statusMessage = "Recording (fake)"
    }

    // Phase 7 helpers.

    fun selectQuality(index: Int, optionCount: Int) {
        if (!canChangeQuality || optionCount <= 0) return
        selectedQualityIndex = index.coerceIn(0, optionCount - 1)
    }

    fun setMic(enabled: Boolean) { micEnabled = enabled }
    fun setAppAudio(enabled: Boolean) { appAudioEnabled = enabled }
    fun setTouchIndicator(enabled: Boolean) { touchIndicatorEnabled = enabled }
    fun setGridGuides(enabled: Boolean) { gridGuidesEnabled = enabled }
    fun setAutoSave(enabled: Boolean) { autoSaveEnabled = enabled }

    /** Phase 10: switch recording source; only while idle. */
    fun cycleRecordingSource() {
        if (phase != RecorderPhase.IDLE) return
        recordingSource = if (recordingSource == RecordingSource.BROADCAST) {
            RecordingSource.IN_APP
        } else {
            RecordingSource.BROADCAST
        }
        statusMessage = "Source: ${recordingSource.label}"
    }

    fun cycleCountdownOption() {
        if (phase != RecorderPhase.IDLE) return
        countdownOptionSec = when (countdownOptionSec) {
            0 -> 3
            3 -> 5
            else -> 0
        }
        statusMessage = "Countdown option: ${countdownOptionSec}s"
    }

    fun updateFilenameTemplate(template: String) {
        if (phase != RecorderPhase.IDLE) return
        filenameTemplate = template
    }

    fun filenameForRecording(index: Int, durationSec: Long): String =
        RecordingHelpers.filenameFor(filenameTemplate, index, durationSec)

    fun onInterruption() {
        if (phase == RecorderPhase.RECORDING) {
            pressPauseResume()
            statusMessage = "Paused by interruption (fake)"
        }
    }

    fun onRotationChanged() {
        if (phase == RecorderPhase.RECORDING) {
            pressPauseResume()
            statusMessage = "Paused by rotation (fake)"
        }
    }

    /** Append fake unfinished segments recovered by the engine (Phase 7 skeleton). */
    fun recoverUnfinishedSegments() {
        val recovered = (engine as? FakeRecorderEngine)?.unfinishedRecordings.orEmpty()
        if (recovered.isNotEmpty()) {
            recordings = recordings + recovered
            statusMessage = "Recovered ${recovered.size} unfinished recording(s)"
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
        originalSeconds = 0L
        excludedRanges = emptyList()
        cutInSec = null
        cutOutSec = null
        showCutPreview = false
        statusMessage = "Saved fake recording ${formatElapsed(recording.durationSeconds)}"
    }

    // Watermark (Phase 6 skeleton; editable any time, applied per-frame in extension).

    fun setWatermarkEnabled(enabled: Boolean) {
        watermark = watermark.copy(enabled = enabled).sanitized()
    }

    fun setWatermarkText(text: String) {
        watermark = watermark.copy(text = text).sanitized()
    }

    fun setWatermarkAnchor(anchor: WatermarkAnchor) {
        watermark = watermark.copy(anchor = anchor, xPercent = null, yPercent = null).sanitized()
    }

    fun setWatermarkPosition(xPercent: Float, yPercent: Float) {
        watermark = watermark.copy(xPercent = xPercent, yPercent = yPercent).sanitized()
    }

    fun setWatermarkSizeAndOpacity(sizePercent: Float, opacity: Float) {
        watermark = watermark.copy(sizePercent = sizePercent, opacity = opacity).sanitized()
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

    /** Preview window: last 30 content seconds in original-timeline coordinates. */
    fun cutPreviewRange(): Pair<Long, Long> {
        val end = originalSeconds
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
