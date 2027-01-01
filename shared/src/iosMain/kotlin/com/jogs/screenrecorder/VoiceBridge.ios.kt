package com.jogs.screenrecorder

import platform.Foundation.NSNotificationCenter
import platform.Foundation.NSOperationQueue
import platform.Foundation.NSNumber
import platform.Foundation.NSUserDefaults

private var retainedVoiceHandler: ((VoiceCommand) -> Unit)? = null
private var retainedBroadcastStatusHandler: ((String) -> Unit)? = null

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

/**
 * Observes com.jogs.screenrecorder.broadcast.status.* local
 * notifications (Swift reposts the extension's Darwin status echoes)
 * and forwards the suffix (started/paused/resumed/finished) to the
 * shared controller for state reconciliation.
 */
actual fun registerBroadcastStatusBridge(handler: (String) -> Unit) {
    retainedBroadcastStatusHandler = handler
    val center = NSNotificationCenter.defaultCenter
    retainedObservers.add(
        center.addObserverForName(
            null,
            null,
            NSOperationQueue.mainQueue(),
        ) { notification ->
            val name = notification?.name as? String ?: return@addObserverForName
            val prefix = "com.jogs.screenrecorder.broadcast.status."
            if (name.startsWith(prefix)) {
                retainedBroadcastStatusHandler?.invoke(name.removePrefix(prefix))
            }
        }
    )
}

/** Restores the defined frame saved in the shared App Group suite. */
actual fun loadPersistedFrame(): CropFrame? {
    val defaults = NSUserDefaults(suiteName = IosNotificationRecorderEngine.GROUP_ID)
        ?: return null
    if (defaults.objectForKey("frame.x") == null) return null
    val x = defaults.doubleForKey("frame.x").toFloat()
    val y = defaults.doubleForKey("frame.y").toFloat()
    val w = defaults.doubleForKey("frame.width").toFloat()
    val h = defaults.doubleForKey("frame.height").toFloat()
    if (x !in 0f..1f || y !in 0f..1f || w !in 0.01f..1f || h !in 0.01f..1f) return null
    if (x + w > 1.01f || y + h > 1.01f) return null
    return CropFrame(x = x, y = y, width = w, height = h)
}

private var retainedVoiceStateHandler: ((Boolean, String) -> Unit)? = null
private var retainedVoiceListening = false
private var retainedVoiceStatus = "Voice idle"

/**
 * Observes voice.state.{listening,status} local notifications posted
 * by the Swift listener and forwards (listening, status) pairs.
 */
actual fun registerVoiceStateBridge(handler: (Boolean, String) -> Unit) {
    retainedVoiceStateHandler = handler
    val center = NSNotificationCenter.defaultCenter
    retainedObservers.add(
        center.addObserverForName(
            "com.jogs.screenrecorder.voice.state.listening",
            null,
            NSOperationQueue.mainQueue(),
        ) { notification ->
            val value = (notification?.`object` as? NSNumber)?.boolValue ?: false
            retainedVoiceListening = value
            retainedVoiceStateHandler?.invoke(retainedVoiceListening, retainedVoiceStatus)
        }
    )
    retainedObservers.add(
        center.addObserverForName(
            "com.jogs.screenrecorder.voice.state.status",
            null,
            NSOperationQueue.mainQueue(),
        ) { notification ->
            val value = notification?.`object` as? String ?: retainedVoiceStatus
            retainedVoiceStatus = value
            retainedVoiceStateHandler?.invoke(retainedVoiceListening, retainedVoiceStatus)
        }
    )
}

/** Observes broadcast.session local notifications (NSNumber object). */
actual fun registerBroadcastSessionBridge(handler: (Boolean) -> Unit) {
    retainedObservers.add(
        NSNotificationCenter.defaultCenter.addObserverForName(
            "com.jogs.screenrecorder.broadcast.session",
            null,
            NSOperationQueue.mainQueue(),
        ) { notification ->
            val active = (notification?.`object` as? NSNumber)?.boolValue ?: false
            handler(active)
        }
    )
}
