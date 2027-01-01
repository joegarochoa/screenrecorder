package com.jogs.screenrecorder

import kotlin.math.roundToInt
import platform.Foundation.NSNotificationCenter

/**
 * iOS recording engine: routes shared-controller actions by source via
 * in-process notifications the Swift layer observes.
 *
 * - BROADCAST (default, whole device screen + speaker/game audio):
 *   start posts `broadcast.requestStart` — Swift presents the system
 *   broadcast picker (iOS requires the user's picker confirmation; no
 *   silent auto-start). Pause/resume/stop post `broadcast.*`, which
 *   Swift forwards to the Broadcast Upload Extension over Darwin
 *   notifications (extension drops samples while paused; stop ends the
 *   broadcast and saves to Photos).
 * - SCREEN_CAPTURE / IN_APP: in-app-only capture (own windows / content
 *   view only, no other apps, no device audio) — kept as debug modes.
 *
 * The defined crop frame is published as a `crop.custom.x.y.w.h`
 * notification (thousandths) for Swift to forward to the extension.
 */
class IosNotificationRecorderEngine : RecorderEngine {

    // Defaults to BROADCAST: a broadcast started manually from the
    // picker (without Start) must still receive Pause/Resume/Stop
    // relays (owner device finding 2027-01-01: Stop only stopped the
    // timer while recording continued).
    private var activeSource: RecordingSource = RecordingSource.BROADCAST
    private var lastCropName: String? = null

    private fun post(name: String) {
        NSNotificationCenter.defaultCenter.postNotificationName(name, null)
    }

    override fun setCrop(frame: CropFrame) {
        val name = cropNotificationName(frame)
        if (name == lastCropName) return
        lastCropName = name
        post(name)
    }

    override fun startRecording(source: RecordingSource, frame: CropFrame) {
        activeSource = source
        setCrop(frame)
        when (source) {
            RecordingSource.BROADCAST ->
                post("com.jogs.screenrecorder.broadcast.requestStart")
            RecordingSource.SCREEN_CAPTURE ->
                post("com.jogs.screenrecorder.screencapture.start")
            RecordingSource.IN_APP ->
                post("com.jogs.screenrecorder.inapp.start")
        }
    }

    override fun pauseRecording() {
        when (activeSource) {
            RecordingSource.BROADCAST ->
                post("com.jogs.screenrecorder.broadcast.pause")
            RecordingSource.SCREEN_CAPTURE ->
                post("com.jogs.screenrecorder.screencapture.pause")
            RecordingSource.IN_APP ->
                post("com.jogs.screenrecorder.inapp.pause")
        }
    }

    override fun resumeRecording() {
        when (activeSource) {
            RecordingSource.BROADCAST ->
                post("com.jogs.screenrecorder.broadcast.resume")
            RecordingSource.SCREEN_CAPTURE ->
                post("com.jogs.screenrecorder.screencapture.start")
            RecordingSource.IN_APP ->
                post("com.jogs.screenrecorder.inapp.resume")
        }
    }

    override fun stopRecording() {
        when (activeSource) {
            RecordingSource.BROADCAST ->
                post("com.jogs.screenrecorder.broadcast.stop")
            RecordingSource.SCREEN_CAPTURE ->
                post("com.jogs.screenrecorder.screencapture.stop")
            RecordingSource.IN_APP ->
                post("com.jogs.screenrecorder.inapp.stop")
        }
    }

    companion object {
        /** Encodes a normalized crop frame as thousandths in the name. */
        fun cropNotificationName(frame: CropFrame): String {
            fun t(v: Float): Int = (v * 1000f).roundToInt().coerceIn(0, 1000)
            return "com.jogs.screenrecorder.crop.custom." +
                "${t(frame.x)}.${t(frame.y)}.${t(frame.width)}.${t(frame.height)}"
        }
    }
}

actual fun platformRecorderEngine(): RecorderEngine = IosNotificationRecorderEngine()
