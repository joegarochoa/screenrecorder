package com.jogs.screenrecorder

import platform.Foundation.NSNotificationCenter
import platform.Foundation.NSOperationQueue

private var retainedVoiceHandler: ((VoiceCommand) -> Unit)? = null

// Block-observer tokens must be retained: NSNotificationCenter ties
// the subscription to the returned token's lifetime, so discarding
// the token would silently unsubscribe the voice bridge.
private val retainedObservers = mutableListOf<Any>()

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
        // Positional args: the Kotlin/Native binding names the second
        // parameter `object`, which is not a usable named argument.
        retainedObservers.add(
            center.addObserverForName(
                "com.jogs.screenrecorder.command.$suffix",
                null,
                NSOperationQueue.mainQueue(),
            ) {
                retainedVoiceHandler?.invoke(command)
            }
        )
    }
}
