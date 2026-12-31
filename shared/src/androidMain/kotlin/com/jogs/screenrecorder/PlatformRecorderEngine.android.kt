package com.jogs.screenrecorder

/**
 * Android host tests and previews use the fake engine. The real Android
 * engine (MediaProjection service) is injected by MainActivity, which
 * owns the permission launcher.
 */
actual fun platformRecorderEngine(): RecorderEngine = FakeRecorderEngine()
