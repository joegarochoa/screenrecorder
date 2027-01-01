package com.jogs.screenrecorder

import platform.Foundation.NSNotificationCenter
import platform.Foundation.NSUserDefaults

/**
 * iOS recording engine (new spec architecture 2027-01-01).
 *
 * BROADCAST (default): the system picker starts/stops the broadcast
 * SESSION (user-confirmed, never auto-tapped). Inside a session, our
 * Record/Pause/Resume/Stop are CLIPS driven by commands written to the
 * shared App Group suite (clip.command + sequence), which the
 * extension polls. Frame/quality/watermark settings also live in the
 * suite. SCREEN_CAPTURE / IN_APP remain debug modes driven by local
 * notifications (own-app capture only).
 */
class IosNotificationRecorderEngine : RecorderEngine {

    // Defaults to BROADCAST so relays work for picker-started sessions
    // (owner device finding 2027-01-01: Stop only stopped the timer).
    private var activeSource: RecordingSource = RecordingSource.BROADCAST
    private var commandSeq = 0L

    private val defaults: NSUserDefaults? get() = NSUserDefaults(suiteName = GROUP_ID)

    private fun post(name: String) {
        NSNotificationCenter.defaultCenter.postNotificationName(name, null)
    }

    private fun writeCommand(command: String) {
        commandSeq++
        val d = defaults ?: return
        d.setObject(command, forKey = "clip.command")
        d.setInteger(commandSeq, forKey = "clip.commandSeq")
    }

    override fun setCrop(frame: CropFrame) {
        val d = defaults ?: return
        d.setDouble(frame.x.toDouble(), forKey = "frame.x")
        d.setDouble(frame.y.toDouble(), forKey = "frame.y")
        d.setDouble(frame.width.toDouble(), forKey = "frame.width")
        d.setDouble(frame.height.toDouble(), forKey = "frame.height")
    }

    override fun setQuality(maxDimension: Int) {
        defaults?.setInteger(maxDimension.toLong(), forKey = "quality.maxDimension")
    }

    override fun setWatermark(settings: WatermarkSettings) {
        val d = defaults ?: return
        d.setBool(settings.enabled, forKey = "wm.enabled")
        d.setObject(settings.text, forKey = "wm.text")
        d.setObject(settings.anchor.name, forKey = "wm.anchor")
        if (settings.xPercent != null) {
            d.setDouble(settings.xPercent.toDouble(), forKey = "wm.xPercent")
        } else {
            d.removeObjectForKey("wm.xPercent")
        }
        if (settings.yPercent != null) {
            d.setDouble(settings.yPercent.toDouble(), forKey = "wm.yPercent")
        } else {
            d.removeObjectForKey("wm.yPercent")
        }
        d.setDouble(settings.sizePercent.toDouble(), forKey = "wm.sizePercent")
        d.setDouble(settings.opacity.toDouble(), forKey = "wm.opacity")
    }

    override fun startRecording(source: RecordingSource, frame: CropFrame) {
        activeSource = source
        setCrop(frame)
        when (source) {
            RecordingSource.BROADCAST -> writeCommand("recording")
            RecordingSource.SCREEN_CAPTURE ->
                post("com.jogs.screenrecorder.screencapture.start")
            RecordingSource.IN_APP ->
                post("com.jogs.screenrecorder.inapp.start")
        }
    }

    override fun pauseRecording() {
        when (activeSource) {
            RecordingSource.BROADCAST -> writeCommand("paused")
            RecordingSource.SCREEN_CAPTURE ->
                post("com.jogs.screenrecorder.screencapture.pause")
            RecordingSource.IN_APP ->
                post("com.jogs.screenrecorder.inapp.pause")
        }
    }

    override fun resumeRecording() {
        when (activeSource) {
            RecordingSource.BROADCAST -> writeCommand("recording")
            RecordingSource.SCREEN_CAPTURE ->
                post("com.jogs.screenrecorder.screencapture.start")
            RecordingSource.IN_APP ->
                post("com.jogs.screenrecorder.inapp.resume")
        }
    }

    override fun toggleVoiceListening() {
        post("com.jogs.screenrecorder.voice.toggle")
    }

    override fun setVoicePhrases(settings: VoiceCommandSettings) {
        val d = NSUserDefaults.standardUserDefaults
        d.setObject(settings.startPhrase, forKey = "voice.start")
        d.setObject(settings.stopPhrase, forKey = "voice.stop")
        d.setObject(settings.pausePhrase, forKey = "voice.pause")
        d.setObject(settings.resumePhrase, forKey = "voice.resume")
    }

    override fun stopRecording() {
        when (activeSource) {
            RecordingSource.BROADCAST -> writeCommand("stopClip")
            RecordingSource.SCREEN_CAPTURE ->
                post("com.jogs.screenrecorder.screencapture.stop")
            RecordingSource.IN_APP ->
                post("com.jogs.screenrecorder.inapp.stop")
        }
    }

    companion object {
        const val GROUP_ID = "group.com.jogs.screenrecorder"
    }
}

actual fun platformRecorderEngine(): RecorderEngine = IosNotificationRecorderEngine()
