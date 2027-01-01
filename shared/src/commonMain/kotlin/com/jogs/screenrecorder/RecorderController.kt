package com.jogs.screenrecorder

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

enum class RecorderPhase {
    IDLE, COUNTDOWN, RECORDING, PAUSED,
}

/** Cut direction (owner spec 2026-12-31): truncate-to-end or trim-start. */
enum class CutMode {
    TRIM_END,
    TRIM_START,
}

/**
 * Recording source (owner device finding 2026-12-31): BROADCAST is the
 * default and the only mode that captures the whole device screen plus
 * speaker/game audio (ReplayKit extension, cropped to [CropFrame]).
 * SCREEN_CAPTURE (RPScreenRecorder) and IN_APP capture only inside this
 * app; they remain selectable debug/skeleton modes.
 */
enum class RecordingSource(val label: String) {
    BROADCAST("Broadcast — Whole Screen + Speaker"),
    SCREEN_CAPTURE("This App Only"),
    IN_APP("In-App Content"),
}

/** Recording backend. The engine routes by [RecordingSource]: iOS posts
 * source-specific bridge notifications (broadcast start goes through the
 * system picker — iOS forbids silently starting a broadcast). */
interface RecorderEngine {
    fun startRecording(source: RecordingSource, frame: CropFrame)
    fun pauseRecording()
    fun resumeRecording()
    fun stopRecording()

    /** Publish the defined crop frame to the backend (default: ignore). */
    fun setCrop(frame: CropFrame) {}

    /** Publish the quality long-edge cap (default: ignore). */
    fun setQuality(maxDimension: Int) {}

    /** Publish watermark settings (default: ignore). */
    fun setWatermark(settings: WatermarkSettings) {}

    /** Toggle the platform mic listener (default: ignore). */
    fun toggleVoiceListening() {}

    /** Publish custom voice phrases to the platform listener (default: ignore). */
    fun setVoicePhrases(settings: VoiceCommandSettings) {}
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
    var cropCalls = 0
        private set
    var lastSource: RecordingSource? = null
        private set
    var lastFrame: CropFrame? = null
        private set
    var lastCropFrame: CropFrame? = null
        private set
    var lastQualityMaxDimension: Int? = null
        private set
    var lastWatermark: WatermarkSettings? = null
        private set

    override fun startRecording(source: RecordingSource, frame: CropFrame) {
        startCalls++
        lastSource = source
        lastFrame = frame
    }
    override fun pauseRecording() { pauseCalls++ }
    override fun resumeRecording() { resumeCalls++ }
    override fun stopRecording() { stopCalls++ }
    override fun setCrop(frame: CropFrame) {
        cropCalls++
        lastCropFrame = frame
    }
    override fun setQuality(maxDimension: Int) { lastQualityMaxDimension = maxDimension }
    override fun setWatermark(settings: WatermarkSettings) { lastWatermark = settings }
    var voiceToggleCalls = 0
        private set
    var lastVoicePhrases: VoiceCommandSettings? = null
        private set
    override fun toggleVoiceListening() { voiceToggleCalls++ }
    override fun setVoicePhrases(settings: VoiceCommandSettings) { lastVoicePhrases = settings }
}

data class FakeRecording(
    val durationSeconds: Long,
    val sizeBytes: Long,
)

/** Platform recording engine factory (actuals in androidMain/iosMain). */
expect fun platformRecorderEngine(): RecorderEngine

/**
 * Registers the platform voice/command bridge (iOS: NSNotificationCenter
 * observers posting com.jogs.screenrecorder.command.* into this handler).
 * Android actual is a no-op (voice listener is iOS-only for now).
 * Registration lives for the process lifetime (app-scoped controller).
 */
expect fun registerVoiceCommandBridge(handler: (VoiceCommand) -> Unit)

/**
 * Registers the native broadcast-status bridge (iOS: the Broadcast
 * Upload Extension echoes started/paused/resumed/finished over Darwin
 * notifications; Swift reposts them locally). Used to reconcile shared
 * state when the broadcast actually starts (picker-confirmed) or ends
 * outside a button press. Android actual is a no-op.
 */
expect fun registerBroadcastStatusBridge(handler: (String) -> Unit)

/** Previously persisted defined frame (App Group on iOS), if any. */
expect fun loadPersistedFrame(): CropFrame?

/**
 * Native broadcast-session bridge (iOS: Swift polls the App Group
 * session flag and posts changes). Gates Broadcast Record so the UI
 * never fakes a recording without a live session.
 */
expect fun registerBroadcastSessionBridge(handler: (Boolean) -> Unit)

/**
 * Native voice-listener state bridge (iOS: Swift posts listening flag +
 * status text). Drives the Helpers voice button label.
 */
expect fun registerVoiceStateBridge(handler: (Boolean, String) -> Unit)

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
    private val engine: RecorderEngine = platformRecorderEngine(),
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
    var cutMode by mutableStateOf(CutMode.TRIM_END)
        private set
    var countdownForResume by mutableStateOf(false)
        private set
    var showCutPreview by mutableStateOf(false)
        private set
    var recordings by mutableStateOf<List<FakeRecording>>(emptyList())
        private set
    var statusMessage by mutableStateOf("Ready")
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
    var resumeCountdownOptionSec by mutableStateOf(0)
        private set
    var filenameTemplate by mutableStateOf("screenrecorder-{index}-{seconds}s")
        private set
    var recordingSource by mutableStateOf(RecordingSource.BROADCAST)
        private set
    var voiceSettings by mutableStateOf(VoiceCommandSettings())
        private set
    var voiceListenActive by mutableStateOf(false)
        private set
    var voiceStatus by mutableStateOf("Voice idle")
        private set
    /** False only when native reports no live broadcast session. */
    var broadcastSessionActive by mutableStateOf(true)
        private set

    fun setVoiceListening(enabled: Boolean) {
        voiceSettings = voiceSettings.copy(enabled = enabled)
    }

    fun setVoicePhrase(command: VoiceCommand, phrase: String) {
        if (phase == RecorderPhase.RECORDING) return
        val updated = when (command) {
            VoiceCommand.START -> voiceSettings.copy(startPhrase = phrase)
            VoiceCommand.STOP -> voiceSettings.copy(stopPhrase = phrase)
            VoiceCommand.PAUSE -> voiceSettings.copy(pausePhrase = phrase)
            VoiceCommand.RESUME -> voiceSettings.copy(resumePhrase = phrase)
        }
        voiceSettings = updated
        engine.setVoicePhrases(updated)
    }

    /** Helpers voice toggle: forwards to the platform mic listener. */
    fun toggleVoiceListening() {
        engine.toggleVoiceListening()
    }

    init {
        registerVoiceCommandBridge { command -> onVoiceCommand(command) }
        registerBroadcastStatusBridge { event -> handleBroadcastStatus(event) }
        registerVoiceStateBridge { listening, status ->
            voiceListenActive = listening
            voiceStatus = status
        }
        registerBroadcastSessionBridge { active ->
            broadcastSessionActive = active
        }
        // Restore the previously defined frame (spec Phase 2), then
        // publish frame/quality/watermark defaults to the App Group so
        // the extension always has current settings, even for manual
        // picker session starts.
        loadPersistedFrame()?.let { frame = it }
        engine.setCrop(frame)
        engine.setQuality(QualityLadder.maxDimensionForIndex(selectedQualityIndex))
        engine.setWatermark(watermark)
    }

    /**
     * Reconcile shared state with the extension's broadcast lifecycle.
     * "started" confirms a picker-started broadcast (or adopts a manual
     * picker start made while idle); "finished" finalizes without
     * re-notifying the engine (the broadcast is already over).
     */
    fun handleBroadcastStatus(event: String) {
        when (event) {
            "started" -> {
                if (recordingSource != RecordingSource.BROADCAST) return
                when (phase) {
                    RecorderPhase.IDLE, RecorderPhase.COUNTDOWN -> {
                        resetTimelineForRecording()
                        phase = RecorderPhase.RECORDING
                        countdownRemaining = 0
                        countdownForResume = false
                        statusMessage = "Broadcast recording — whole screen + speaker audio, cropped to frame"
                    }
                    RecorderPhase.RECORDING ->
                        statusMessage = "Broadcast recording — whole screen + speaker audio, cropped to frame"
                    RecorderPhase.PAUSED -> Unit
                }
            }
            "paused" -> if (phase == RecorderPhase.RECORDING) {
                phase = RecorderPhase.PAUSED
                hasTriggeredStopOrPause = true
                statusMessage = "Broadcast paused — video and speaker audio excluded"
            }
            "resumed" -> if (phase == RecorderPhase.PAUSED) {
                phase = RecorderPhase.RECORDING
                statusMessage = "Broadcast recording"
            }
            "finished" -> if (phase == RecorderPhase.RECORDING ||
                phase == RecorderPhase.PAUSED || phase == RecorderPhase.COUNTDOWN
            ) {
                stopInternal(notifyEngine = false)
            }
        }
    }

    /** Route a recognized transcript (from the mic listener) to the state machine. */
    fun onVoiceTranscript(transcript: String): VoiceCommand? {
        val command = VoiceCommandMatcher.match(transcript, voiceSettings) ?: return null
        onVoiceCommand(command)
        return command
    }

    /** Single entry point for external commands (voice + Swift command buttons). */
    fun onVoiceCommand(command: VoiceCommand) {
        when (command) {
            VoiceCommand.START -> when (phase) {
                RecorderPhase.IDLE -> pressStartStop()
                RecorderPhase.PAUSED -> pressPauseResume() // ●Rec / voice "start" also resumes a paused segment
                else -> Unit
            }
            VoiceCommand.STOP -> if (phase != RecorderPhase.IDLE) pressStartStop()
            VoiceCommand.PAUSE -> if (phase == RecorderPhase.RECORDING) pressPauseResume()
            VoiceCommand.RESUME -> if (phase == RecorderPhase.PAUSED) pressPauseResume()
        }
        statusMessage = "Voice: $command"
    }

    val canChangeQuality: Boolean
        get() = phase == RecorderPhase.IDLE || phase == RecorderPhase.PAUSED

    val isFrameEditing: Boolean get() = !frameLocked
    val canToggleLock: Boolean get() = true
    val canPressStartStop: Boolean get() = frameLocked
    val canPressPauseResume: Boolean
        get() = frameLocked && (phase == RecorderPhase.RECORDING || phase == RecorderPhase.PAUSED)
    /** Set once Pause or Stop has been triggered after a start in this
     * app session. Gates Cut (owner rule 2026-12-31): fresh app = no cut. */
    var hasTriggeredStopOrPause by mutableStateOf(false)
        private set

    /**
     * Cut is available only when not actively recording and only after
     * a pause/stop trigger in this session (there is a previous
     * recording to cut). While recording it stays disabled — pause or
     * stop first, then cut.
     */
    val canPressCut: Boolean
        get() = frameLocked && hasTriggeredStopOrPause &&
            (phase == RecorderPhase.PAUSED || phase == RecorderPhase.IDLE) &&
            (recordings.isNotEmpty() || originalSeconds > 0)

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
            engine.setCrop(frame)
            statusMessage = "Frame locked"
        }
    }

    fun pressStartStop() {
        if (!frameLocked) return
        when (phase) {
            RecorderPhase.IDLE -> {
                if (recordingSource == RecordingSource.BROADCAST && !broadcastSessionActive) {
                    statusMessage = "No broadcast session — tap the round broadcast button and confirm first"
                    return
                }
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
                countdownRemaining = 0
                if (countdownForResume) {
                    countdownForResume = false
                    phase = RecorderPhase.PAUSED
                    statusMessage = "Resume countdown cancelled — still paused"
                } else {
                    phase = RecorderPhase.IDLE
                    statusMessage = "Countdown cancelled"
                }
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
                hasTriggeredStopOrPause = true
                statusMessage = "Paused"
            }
            RecorderPhase.PAUSED -> {
                if (resumeCountdownOptionSec > 0) {
                    countdownForResume = true
                    phase = RecorderPhase.COUNTDOWN
                    countdownRemaining = resumeCountdownOptionSec
                    statusMessage = "Resuming in $resumeCountdownOptionSec…"
                } else {
                    engine.resumeRecording()
                    phase = RecorderPhase.RECORDING
                    statusMessage = "Recording"
                }
            }
            else -> Unit
        }
    }

    /** Cut (Phase 5): auto-pause + open preview (last 30s for TRIM_END,
     * first 30s for TRIM_START) in original-timeline coordinates. */
    fun openCutPreview(mode: CutMode = cutMode) {
        if (!canPressCut) return
        cutMode = mode
        // Already paused or stopped (Cut is gated on that) — nothing to pause.
        showCutPreview = true
        val (start, end) = cutPreviewRange()
        cutInSec = if (mode == CutMode.TRIM_END) start else end
        cutOutSec = end
        statusMessage = "Cut preview open — nothing cut yet"
    }

    fun selectCutMode(mode: CutMode) {
        if (!showCutPreview) return
        cutMode = mode
        val (start, end) = cutPreviewRange()
        cutInSec = if (mode == CutMode.TRIM_END) start else end
        cutOutSec = end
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

    /** Range that confirming now would exclude, per current cut mode. */
    fun pendingCutRange(): CutRange? {
        val inn = cutInSec ?: return null
        return if (cutMode == CutMode.TRIM_END) {
            CutRange(inn, originalSeconds)
        } else {
            CutRange(0, inn)
        }
    }

    fun keptDurationAfterTruncate(): Long {
        val range = pendingCutRange() ?: return elapsedSeconds
        return CutEditList.keptDurationSec(originalSeconds, excludedRanges + range)
    }

    val canConfirmCut: Boolean
        get() {
            if (!showCutPreview) return false
            val inn = cutInSec ?: return false
            return if (cutMode == CutMode.TRIM_END) inn < originalSeconds else inn > 0
        }

    /** Kept duration if the current selection were confirmed now (truncate semantics). */
    fun keptDurationAfterCut(): Long = keptDurationAfterTruncate()

    /** Confirm cut in the active direction, stay paused. Afterwards,
     * resuming appends new material after the kept timeline. */
    fun confirmCutPreview() {
        if (!canConfirmCut) return
        val range = pendingCutRange() ?: return
        excludedRanges = CutEditList.normalize(excludedRanges + range, originalSeconds)
        elapsedSeconds = CutEditList.keptDurationSec(originalSeconds, excludedRanges)
        if (phase == RecorderPhase.IDLE && recordings.isNotEmpty()) {
            // Post-stop cut: shrink the saved entry to the trimmed duration.
            recordings = recordings.dropLast(1) +
                FakeRecording(elapsedSeconds, estimateSizeBytes(elapsedSeconds))
        }
        showCutPreview = false
        cutInSec = null
        cutOutSec = null
        statusMessage = if (cutMode == CutMode.TRIM_END) {
            "Truncated at ${RecorderController.formatElapsed(range.startSec)} — removed ${RecorderController.formatElapsed(range.durationSec)} to end"
        } else {
            "Removed first ${RecorderController.formatElapsed(range.endSecExclusive)} — kept from ${RecorderController.formatElapsed(range.endSecExclusive)} onwards"
        }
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
                    if (countdownForResume) {
                        countdownForResume = false
                        phase = RecorderPhase.RECORDING
                        engine.resumeRecording()
                        statusMessage = "Recording"
                    } else {
                        beginRecording()
                    }
                }
            }
            RecorderPhase.RECORDING -> {
                originalSeconds++
                elapsedSeconds++
            }
            RecorderPhase.IDLE, RecorderPhase.PAUSED -> Unit
        }
    }

    private fun resetTimelineForRecording() {
        elapsedSeconds = 0L
        originalSeconds = 0L
        excludedRanges = emptyList()
        cutInSec = null
        cutOutSec = null
        showCutPreview = false
    }

    private fun beginRecording() {
        resetTimelineForRecording()
        phase = RecorderPhase.RECORDING
        engine.setCrop(frame)
        engine.startRecording(recordingSource, frame)
        statusMessage = "Recording"
    }

    // Phase 7 helpers.

    fun selectQuality(index: Int, optionCount: Int) {
        if (!canChangeQuality || optionCount <= 0) return
        selectedQualityIndex = index.coerceIn(0, optionCount - 1)
        engine.setQuality(QualityLadder.maxDimensionForIndex(selectedQualityIndex))
    }

    fun setMic(enabled: Boolean) { micEnabled = enabled }
    fun setAppAudio(enabled: Boolean) { appAudioEnabled = enabled }
    fun setTouchIndicator(enabled: Boolean) { touchIndicatorEnabled = enabled }
    fun setGridGuides(enabled: Boolean) { gridGuidesEnabled = enabled }
    fun setAutoSave(enabled: Boolean) { autoSaveEnabled = enabled }

    /** Phase 10: switch recording source; only while idle. */
    fun cycleRecordingSource() {
        if (phase != RecorderPhase.IDLE) return
        val entries = RecordingSource.entries
        recordingSource = entries[(entries.indexOf(recordingSource) + 1) % entries.size]
        statusMessage = "Source: ${recordingSource.label}"
    }

    fun cycleCountdownOption() {
        if (phase != RecorderPhase.IDLE) return
        val options = listOf(0, 3, 5, 10)
        countdownOptionSec = options[(options.indexOf(countdownOptionSec) + 1) % options.size]
        statusMessage = "Countdown option: ${countdownOptionSec}s"
    }

    fun setCountdownOption(sec: Int) {
        if (phase != RecorderPhase.IDLE) return
        countdownOptionSec = sec.coerceIn(0, 30)
    }

    fun cycleResumeCountdownOption() {
        if (phase != RecorderPhase.IDLE && phase != RecorderPhase.PAUSED) return
        val options = listOf(0, 3, 5, 10)
        resumeCountdownOptionSec = options[(options.indexOf(resumeCountdownOptionSec) + 1) % options.size]
        statusMessage = "Resume countdown: ${resumeCountdownOptionSec}s"
    }

    fun setResumeCountdownOption(sec: Int) {
        if (phase != RecorderPhase.IDLE && phase != RecorderPhase.PAUSED) return
        resumeCountdownOptionSec = sec.coerceIn(0, 30)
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
            statusMessage = "Paused by interruption"
        }
    }

    fun onRotationChanged() {
        if (phase == RecorderPhase.RECORDING) {
            pressPauseResume()
            statusMessage = "Paused by rotation"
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

    private fun stopInternal(notifyEngine: Boolean = true) {
        if (notifyEngine) engine.stopRecording()
        val recording = FakeRecording(
            durationSeconds = elapsedSeconds,
            sizeBytes = estimateSizeBytes(elapsedSeconds),
        )
        recordings = recordings + recording
        phase = RecorderPhase.IDLE
        countdownRemaining = 0
        elapsedSeconds = 0L
        // originalSeconds/excludedRanges intentionally retained so Cut
        // can trim this last recording after stop; beginRecording resets them.
        hasTriggeredStopOrPause = true
        cutInSec = null
        cutOutSec = null
        showCutPreview = false
        statusMessage = if (recordingSource == RecordingSource.BROADCAST) {
            "Clip stopped — see Library for original + cropped export"
        } else {
            "Saved recording ${formatElapsed(recording.durationSeconds)}"
        }
    }

    private fun publishWatermark() = engine.setWatermark(watermark)

    // Watermark (Phase 6 skeleton; editable any time, applied per-frame in extension).

    fun setWatermarkEnabled(enabled: Boolean) {
        watermark = watermark.copy(enabled = enabled).sanitized()
        publishWatermark()
    }

    fun setWatermarkText(text: String) {
        watermark = watermark.copy(text = text).sanitized()
        publishWatermark()
    }

    fun setWatermarkAnchor(anchor: WatermarkAnchor) {
        watermark = watermark.copy(anchor = anchor, xPercent = null, yPercent = null).sanitized()
        publishWatermark()
    }

    fun setWatermarkPosition(xPercent: Float, yPercent: Float) {
        watermark = watermark.copy(xPercent = xPercent, yPercent = yPercent).sanitized()
        publishWatermark()
    }

    fun setWatermarkSizeAndOpacity(sizePercent: Float, opacity: Float) {
        watermark = watermark.copy(sizePercent = sizePercent, opacity = opacity).sanitized()
        publishWatermark()
    }

    // Frame editing — no-ops while locked.

    fun moveFrameBy(dxPx: Float, dyPx: Float, containerWidthPx: Float, containerHeightPx: Float) {
        if (frameLocked) return
        frame = FrameGeometry.move(frame, dxPx, dyPx, containerWidthPx, containerHeightPx)
        engine.setCrop(frame)
    }

    fun resizeFrameBy(handle: FrameHandle, dxPx: Float, dyPx: Float, containerWidthPx: Float, containerHeightPx: Float) {
        if (frameLocked) return
        frame = FrameGeometry.resize(frame, handle, dxPx, dyPx, containerWidthPx, containerHeightPx)
        engine.setCrop(frame)
    }

    fun snapFrame(containerWidthPx: Float, containerHeightPx: Float) {
        if (frameLocked) return
        frame = FrameGeometry.snap(frame, containerWidthPx, containerHeightPx)
        engine.setCrop(frame)
    }

    fun applyPreset(preset: FramePreset, containerWidthPx: Float, containerHeightPx: Float) {
        if (frameLocked) return
        frame = FrameGeometry.preset(preset, containerWidthPx, containerHeightPx)
        engine.setCrop(frame)
    }

    /** Preview window: last 30s (TRIM_END) or first 30s (TRIM_START). */
    fun cutPreviewRange(): Pair<Long, Long> {
        val end = originalSeconds
        return if (cutMode == CutMode.TRIM_START) {
            0L to minOf(CUT_PREVIEW_SECONDS, end)
        } else {
            val start = if (end > CUT_PREVIEW_SECONDS) end - CUT_PREVIEW_SECONDS else 0L
            start to end
        }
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
