package com.jogs.screenrecorder

/** No voice bridge on Android yet (mic listener is iOS-only for now). */
actual fun registerVoiceCommandBridge(handler: (VoiceCommand) -> Unit) {
    // Intentionally no-op: handler is retained by the caller if needed later.
}

/** No broadcast extension on Android (MediaProjection skeleton instead). */
actual fun registerBroadcastStatusBridge(handler: (String) -> Unit) {
    // Intentionally no-op.
}

/** No App Group persistence on Android yet (frame resets to default). */
actual fun loadPersistedFrame(): CropFrame? = null

/** No broadcast sessions on Android (MediaProjection skeleton). */
actual fun registerBroadcastSessionBridge(handler: (Boolean) -> Unit) {
    // Intentionally no-op: controller default (active) stands.
}

/** No Swift voice listener on Android. */
actual fun registerVoiceStateBridge(handler: (Boolean, String) -> Unit) {
    // Intentionally no-op.
}
