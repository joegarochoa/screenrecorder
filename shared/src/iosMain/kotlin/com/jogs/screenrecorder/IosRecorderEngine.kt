package com.jogs.screenrecorder

import platform.Foundation.NSNotificationCenter

/**
 * iOS recording engine: forwards shared-controller actions to the Swift
 * layer via in-process notifications. ScreenCaptureRecorder (app target)
 * observes screencapture.* names and drives RPScreenRecorder segments;
 * the broadcast extension observes broadcast.* names for pause/resume/stop.
 * Broadcast *start* remains the system picker's job (no silent start).
 */
class IosNotificationRecorderEngine : RecorderEngine {

    private fun post(name: String) {
        NSNotificationCenter.defaultCenter.postNotificationName(name, null)
    }

    override fun startRecording() {
        post("com.jogs.screenrecorder.screencapture.start")
    }

    override fun pauseRecording() {
        post("com.jogs.screenrecorder.screencapture.pause")
        post("com.jogs.screenrecorder.broadcast.pause")
    }

    override fun resumeRecording() {
        post("com.jogs.screenrecorder.screencapture.start")
        post("com.jogs.screenrecorder.broadcast.resume")
    }

    override fun stopRecording() {
        post("com.jogs.screenrecorder.screencapture.stop")
        post("com.jogs.screenrecorder.broadcast.stop")
    }
}

actual fun platformRecorderEngine(): RecorderEngine = IosNotificationRecorderEngine()
