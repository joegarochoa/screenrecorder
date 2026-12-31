package com.jogs.screenrecorder

import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.os.Build

/**
 * Phase 9 Android skeleton engine (conditional/deferred phase, iOS-first
 * project): bridges the shared RecorderEngine to MediaProjection
 * permission + ScreenRecorderService. Pause/resume/stop are forwarded
 * as service commands; segment/PTS handling is the service's job.
 */
class AndroidRecorderEngine(
    private val context: Context,
    private val requestPermission: (Intent) -> Unit,
) : RecorderEngine {

    override fun startRecording(source: RecordingSource, frame: CropFrame) {
        // Android skeleton: source/frame are iOS-routing concerns; the
        // MediaProjection permission flow is unchanged.
        val manager = context.getSystemService(MediaProjectionManager::class.java) ?: return
        requestPermission(manager.createScreenCaptureIntent())
    }

    fun onPermissionGranted(resultCode: Int, data: Intent) {
        val intent = Intent(context, ScreenRecorderService::class.java).apply {
            action = ScreenRecorderService.ACTION_START
            putExtra(ScreenRecorderService.EXTRA_RESULT_CODE, resultCode)
            putExtra(ScreenRecorderService.EXTRA_DATA, data)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
    }

    fun onPermissionDenied() {
        // Shared controller already transitioned to Recording after countdown;
        // the skeleton keeps the fake timer running. Real denial handling
        // (reset controller state) arrives with the full Phase 9.
    }

    override fun pauseRecording() {
        context.startService(
            Intent(context, ScreenRecorderService::class.java).setAction(ScreenRecorderService.ACTION_PAUSE),
        )
    }

    override fun resumeRecording() {
        context.startService(
            Intent(context, ScreenRecorderService::class.java).setAction(ScreenRecorderService.ACTION_RESUME),
        )
    }

    override fun stopRecording() {
        context.stopService(Intent(context, ScreenRecorderService::class.java))
    }
}
