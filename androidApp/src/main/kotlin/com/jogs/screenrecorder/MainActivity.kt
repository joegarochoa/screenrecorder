package com.jogs.screenrecorder

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.tooling.preview.Preview

class MainActivity : ComponentActivity() {

    private val projectionLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { result ->
        val data = result.data
        if (result.resultCode == Activity.RESULT_OK && data != null) {
            recorderEngine.onPermissionGranted(result.resultCode, data)
        } else {
            recorderEngine.onPermissionDenied()
        }
    }

    private lateinit var recorderEngine: AndroidRecorderEngine

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        recorderEngine = AndroidRecorderEngine(applicationContext) { intent ->
            projectionLauncher.launch(intent)
        }

        setContent {
            val controller = remember(recorderEngine) { RecorderController(recorderEngine) }
            MaterialTheme {
                RecorderScreen(controller)
            }
        }
    }
}

@Preview
@Composable
fun AppAndroidPreview() {
    App()
}
