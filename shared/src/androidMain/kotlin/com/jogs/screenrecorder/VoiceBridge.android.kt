package com.jogs.screenrecorder

/** No voice bridge on Android yet (mic listener is iOS-only for now). */
actual fun registerVoiceCommandBridge(handler: (VoiceCommand) -> Unit) {
    // Intentionally no-op: handler is retained by the caller if needed later.
}
