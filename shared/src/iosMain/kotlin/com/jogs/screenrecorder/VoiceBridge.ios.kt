package com.jogs.screenrecorder

import platform.Foundation.NSNotificationCenter
import platform.Foundation.NSOperationQueue

private var retainedVoiceHandler: ((VoiceCommand) -> Unit)? = null

/**
 * Observes com.jogs.screenrecorder.command.{start,pause,resume,stop}
 * posted by the Swift voice listener / command buttons and forwards
 * them into the shared controller (which then drives the recorder
 * engine, keeping timer/UI state in sync).
 */
actual fun registerVoiceCommandBridge(handler: (VoiceCommand) -> Unit) {
    retainedVoiceHandler = handler
    val center = NSNotificationCenter.defaultCenter
    val commands = listOf(
        "start" to VoiceCommand.START,
        "pause" to VoiceCommand.PAUSE,
        "resume" to VoiceCommand.RESUME,
        "stop" to VoiceCommand.STOP,
    )
    for ((suffix, command) in commands) {
        center.addObserverForName(
            name = "com.jogs.screenrecorder.command.$suffix",
            obj = null,
            queue = NSOperationQueue.mainQueue(),
        ) {
            retainedVoiceHandler?.invoke(command)
        }
    }
}
