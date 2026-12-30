package com.jogs.screenrecorder

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaRecorder
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Phase 9 Android skeleton: MediaProjection + MediaRecorder foreground
 * service. Writes one MP4 per recording (no segments/PTS pause editing
 * beyond MediaRecorder.pause() where the platform supports it).
 */
class ScreenRecorderService : Service() {

    private var recorder: MediaRecorder? = null
    private var projection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> startRecording(intent)
            ACTION_PAUSE -> runCatching { recorder?.pause() }
                .onFailure { Log.w(TAG, "pause unsupported/failed", it) }
            ACTION_RESUME -> runCatching { recorder?.resume() }
                .onFailure { Log.w(TAG, "resume unsupported/failed", it) }
            ACTION_STOP -> stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun startRecording(intent: Intent) {
        val resultCode = intent.getIntExtra(EXTRA_RESULT_CODE, android.app.Activity.RESULT_CANCELED)
        @Suppress("DEPRECATION")
        val data: Intent? = if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(EXTRA_DATA, Intent::class.java)
        } else {
            intent.getParcelableExtra(EXTRA_DATA)
        }
        if (data == null) {
            stopSelf()
            return
        }

        startForegroundWithNotification()

        val metrics = resources.displayMetrics
        val stamp = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date())
        val output = File(cacheDir, "android-recording-$stamp.mp4")
        lastOutputFile = output

        val mediaRecorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(this)
        } else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }
        recorder = mediaRecorder
        try {
            mediaRecorder.setVideoSource(MediaRecorder.VideoSource.SURFACE)
            mediaRecorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            mediaRecorder.setOutputFile(output.absolutePath)
            mediaRecorder.setVideoEncodingBitRate(8_000_000)
            mediaRecorder.setVideoFrameRate(30)
            mediaRecorder.setVideoSize(metrics.widthPixels, metrics.heightPixels)
            mediaRecorder.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
            mediaRecorder.prepare()

            val manager = getSystemService(MediaProjectionManager::class.java)
            val proj = manager?.getMediaProjection(resultCode, data)
            projection = proj
            proj?.registerCallback(
                object : MediaProjection.Callback() {
                    override fun onStop() {
                        stopSelf()
                    }
                },
                Handler(Looper.getMainLooper()),
            )
            virtualDisplay = proj?.createVirtualDisplay(
                "ScreenRecorder",
                metrics.widthPixels,
                metrics.heightPixels,
                metrics.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                mediaRecorder.surface,
                null,
                null,
            )
            mediaRecorder.start()
            Log.i(TAG, "recording to ${output.absolutePath}")
        } catch (e: Exception) {
            Log.e(TAG, "failed to start recording", e)
            stopSelf()
        }
    }

    private fun startForegroundWithNotification() {
        val channelId = "screen_recorder"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "Screen recording",
                NotificationManager.IMPORTANCE_LOW,
            )
            (getSystemService(NotificationManager::class.java))?.createNotificationChannel(channel)
        }
        val notification: Notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }.setContentTitle("Recording screen")
            .setSmallIcon(android.R.drawable.presence_video_online)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(1, notification)
        }
    }

    override fun onDestroy() {
        runCatching { recorder?.stop() }
        runCatching { recorder?.reset() }
        recorder?.release()
        recorder = null
        virtualDisplay?.release()
        virtualDisplay = null
        projection?.stop()
        projection = null
        super.onDestroy()
    }

    companion object {
        private const val TAG = "ScreenRecorderService"
        const val ACTION_START = "com.jogs.screenrecorder.action.START_RECORDING"
        const val ACTION_PAUSE = "com.jogs.screenrecorder.action.PAUSE_RECORDING"
        const val ACTION_RESUME = "com.jogs.screenrecorder.action.RESUME_RECORDING"
        const val ACTION_STOP = "com.jogs.screenrecorder.action.STOP_RECORDING"
        const val EXTRA_RESULT_CODE = "resultCode"
        const val EXTRA_DATA = "data"

        @Volatile
        var lastOutputFile: File? = null
    }
}
