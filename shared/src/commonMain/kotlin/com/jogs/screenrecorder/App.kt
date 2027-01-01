package com.jogs.screenrecorder

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Slider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

@Composable
@Preview
fun App() {
    MaterialTheme {
        val controller = remember { RecorderController() }
        RecorderScreen(controller)
    }
}

/**
 * Phase 1 shared UI shell: movable control bar, crop-frame overlay and
 * fake recorder state machine. No real capture (FakeRecorderEngine).
 */
@Composable
fun RecorderScreen(controller: RecorderController) {
    var containerSize by remember { mutableStateOf(IntSize.Zero) }
    var barSize by remember { mutableStateOf(IntSize.Zero) }
    var barOffset by remember { mutableStateOf(IntOffset.Zero) }
    var showHelpers by remember { mutableStateOf(false) }

    LaunchedEffect(controller.phase) {
        while (controller.phase == RecorderPhase.COUNTDOWN || controller.phase == RecorderPhase.RECORDING) {
            delay(1000)
            controller.tickOneSecond()
        }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .onSizeChanged { containerSize = it }
            .statusBarsPadding()
            .navigationBarsPadding(),
    ) {
        val density = LocalDensity.current
        // Frame geometry must use the padded content size (maxWidth/maxHeight here),
        // not the full window size reported by onSizeChanged.
        val containerWPx = with(density) { maxWidth.toPx() }
        val containerHPx = with(density) { maxHeight.toPx() }

        // Minimal surface (owner spec 2026-12-31): no preview layout —
        // only the crop frame and compact controls. In-app content is
        // shown by the Swift overlay only when that source is selected.

        if (controller.gridGuidesEnabled) {
            Box(
                Modifier
                    .align(Alignment.TopStart)
                    .offset(x = maxWidth / 3)
                    .width(1.dp)
                    .fillMaxHeight()
                    .background(Color.White.copy(alpha = 0.5f)),
            )
            Box(
                Modifier
                    .align(Alignment.TopStart)
                    .offset(x = maxWidth * 2 / 3)
                    .width(1.dp)
                    .fillMaxHeight()
                    .background(Color.White.copy(alpha = 0.5f)),
            )
            Box(
                Modifier
                    .align(Alignment.TopStart)
                    .offset(y = maxHeight / 3)
                    .height(1.dp)
                    .fillMaxWidth()
                    .background(Color.White.copy(alpha = 0.5f)),
            )
            Box(
                Modifier
                    .align(Alignment.TopStart)
                    .offset(y = maxHeight * 2 / 3)
                    .height(1.dp)
                    .fillMaxWidth()
                    .background(Color.White.copy(alpha = 0.5f)),
            )
        }

        FrameOverlay(
            controller = controller,
            containerWPx = containerWPx,
            containerHPx = containerHPx,
            maxWidth = maxWidth,
            maxHeight = maxHeight,
        )

        ControlBar(
            controller = controller,
            barOffset = barOffset,
            onBarSizeChanged = { barSize = it },
            onDrag = { dragAmount ->
                val maxX = (containerWPx.toInt() - barSize.width).coerceAtLeast(0)
                val maxY = (containerHPx.toInt() - barSize.height).coerceAtLeast(0)
                barOffset = IntOffset(
                    x = (barOffset.x + dragAmount.x.toInt()).coerceIn(0, maxX),
                    y = (barOffset.y + dragAmount.y.toInt()).coerceIn(0, maxY),
                )
            },
            modifier = Modifier.align(Alignment.TopStart),
        )

        // Timer / status / saved list (bottom).
        Column(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(bottom = 16.dp, start = 16.dp, end = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Button(
                onClick = { showHelpers = !showHelpers },
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
            ) {
                Text(if (showHelpers) "Hide helpers" else "Helpers", fontSize = 12.sp)
            }
            if (showHelpers) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Button(
                    onClick = { controller.setWatermarkEnabled(!controller.watermark.enabled) },
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Text(if (controller.watermark.enabled) "WM On" else "WM Off", fontSize = 12.sp)
                }
                if (controller.watermark.enabled) {
                    Spacer(modifier = Modifier.width(8.dp))
                    TextField(
                        value = controller.watermark.text,
                        onValueChange = { controller.setWatermarkText(it) },
                        modifier = Modifier.width(150.dp),
                        singleLine = true,
                        label = { Text("Watermark text", fontSize = 10.sp) },
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Button(
                        onClick = {
                            val anchors = WatermarkAnchor.entries
                            val next = anchors[(anchors.indexOf(controller.watermark.anchor) + 1) % anchors.size]
                            controller.setWatermarkAnchor(next)
                        },
                        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                    ) {
                        Text(controller.watermark.anchor.label, fontSize = 12.sp)
                    }
                }
            }
            Spacer(modifier = Modifier.size(8.dp))
            // Phase 7 helper toggles (quality editable only Idle/Paused).
            val qualityOptions = QualityLadder.optionsFor(
                (controller.frame.width * containerWPx).toInt(),
                (controller.frame.height * containerHPx).toInt(),
            )
            val qualityIndex = controller.selectedQualityIndex.coerceIn(
                0, maxOf(0, qualityOptions.lastIndex),
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                Button(
                    onClick = {
                        if (qualityOptions.isNotEmpty()) {
                            controller.selectQuality((qualityIndex + 1) % qualityOptions.size, qualityOptions.size)
                        }
                    },
                    enabled = controller.canChangeQuality,
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Text("Quality: ${qualityOptions.getOrNull(qualityIndex)?.label ?: "-"}", fontSize = 12.sp)
                }
                Spacer(modifier = Modifier.width(8.dp))
                Button(
                    onClick = { controller.cycleCountdownOption() },
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Text("Countdown ${controller.countdownOptionSec}s", fontSize = 12.sp)
                }
                Spacer(modifier = Modifier.width(8.dp))
                Button(
                    onClick = { controller.cycleResumeCountdownOption() },
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Text("Resume ${controller.resumeCountdownOptionSec}s", fontSize = 12.sp)
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Button(
                    onClick = { controller.setTouchIndicator(!controller.touchIndicatorEnabled) },
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Text(if (controller.touchIndicatorEnabled) "Touch On" else "Touch Off", fontSize = 12.sp)
                }
                Spacer(modifier = Modifier.width(8.dp))
                Button(
                    onClick = { controller.setGridGuides(!controller.gridGuidesEnabled) },
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Text(if (controller.gridGuidesEnabled) "Grid On" else "Grid Off", fontSize = 12.sp)
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Button(
                    onClick = { controller.cycleRecordingSource() },
                    enabled = controller.phase == RecorderPhase.IDLE,
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Text("Source: ${controller.recordingSource.label}", fontSize = 12.sp)
                }
            }
            Spacer(modifier = Modifier.size(8.dp))
            // Voice commands live in Helpers (owner spec): enable toggle
            // is a real Button; phrases are text fields. Routing is
            // unchanged — the Swift mic listener still owns recognition
            // and forwards commands into the shared controller.
            Row(verticalAlignment = Alignment.CenterVertically) {
                Button(
                    onClick = { controller.toggleVoiceListening() },
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Text(if (controller.voiceListenActive) "Stop Listen" else "Listen", fontSize = 12.sp)
                }
                Spacer(modifier = Modifier.width(8.dp))
                Text(controller.voiceStatus, fontSize = 12.sp)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextField(
                    value = controller.voiceSettings.startPhrase,
                    onValueChange = { controller.setVoicePhrase(VoiceCommand.START, it) },
                    modifier = Modifier.width(160.dp),
                    singleLine = true,
                    label = { Text("Start phrase", fontSize = 10.sp) },
                )
                Spacer(modifier = Modifier.width(8.dp))
                TextField(
                    value = controller.voiceSettings.stopPhrase,
                    onValueChange = { controller.setVoicePhrase(VoiceCommand.STOP, it) },
                    modifier = Modifier.width(160.dp),
                    singleLine = true,
                    label = { Text("Stop phrase", fontSize = 10.sp) },
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextField(
                    value = controller.voiceSettings.pausePhrase,
                    onValueChange = { controller.setVoicePhrase(VoiceCommand.PAUSE, it) },
                    modifier = Modifier.width(160.dp),
                    singleLine = true,
                    label = { Text("Pause phrase", fontSize = 10.sp) },
                )
                Spacer(modifier = Modifier.width(8.dp))
                TextField(
                    value = controller.voiceSettings.resumePhrase,
                    onValueChange = { controller.setVoicePhrase(VoiceCommand.RESUME, it) },
                    modifier = Modifier.width(160.dp),
                    singleLine = true,
                    label = { Text("Resume phrase", fontSize = 10.sp) },
                )
            }
            }
            if (controller.touchIndicatorEnabled && controller.phase == RecorderPhase.RECORDING) {
                Box(
                    Modifier
                        .align(Alignment.CenterHorizontally)
                        .offset(y = (-90).dp)
                        .size(18.dp)
                        .clip(CircleShape)
                        .border(2.dp, Color.Red, CircleShape),
                )
            }
            Spacer(modifier = Modifier.size(8.dp))
            if (!controller.frameLocked) {
                Row {
                    FramePreset.entries.forEach { preset ->
                        Button(
                            onClick = { controller.applyPreset(preset, containerWPx, containerHPx) },
                            modifier = Modifier.padding(horizontal = 2.dp),
                        ) {
                            Text(preset.label, fontSize = 12.sp)
                        }
                    }
                }
                Spacer(modifier = Modifier.size(8.dp))
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(12.dp)
                        .clip(CircleShape)
                        .background(
                            if (controller.phase == RecorderPhase.RECORDING) Color.Red
                            else Color.Gray,
                        ),
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    RecorderController.formatElapsed(controller.elapsedSeconds),
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                )
            }
            Text(controller.statusMessage, style = MaterialTheme.typography.bodySmall)
            if (controller.recordings.isNotEmpty()) {
                Text(
                    "Recordings (${controller.recordings.size}) — Phase 8 library",
                    style = MaterialTheme.typography.bodySmall,
                )
                androidx.compose.foundation.lazy.LazyColumn(
                    modifier = Modifier.height(96.dp),
                ) {
                    items(controller.recordings.size) { index ->
                        val rec = controller.recordings[index]
                        Text(
                            "${controller.filenameForRecording(index + 1, rec.durationSeconds)} • " +
                                "${RecorderController.formatElapsed(rec.durationSeconds)} • ${rec.sizeBytes / 1024} KB",
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            }
        }

        if (controller.phase == RecorderPhase.COUNTDOWN) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.45f))
                    .clickable { controller.pressStartStop() },
                contentAlignment = Alignment.Center,
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(
                        controller.countdownRemaining.toString(),
                        fontSize = 96.sp,
                        fontWeight = FontWeight.Bold,
                        color = Color.White,
                    )
                    Text("Tap to cancel", color = Color.White)
                }
            }
        }
    }

    if (controller.showCutPreview) {
        val (previewStart, previewEnd) = controller.cutPreviewRange()
        val inn = controller.cutInSec ?: previewStart
        val out = controller.cutOutSec ?: previewEnd
        AlertDialog(
            onDismissRequest = { controller.cancelCutPreview() },
            title = { Text("Cut last 30 seconds") },
            text = {
                Column {
                    Text("Nothing is cut yet. Slide IN to the unwanted scene start:")
                    Row {
                        Button(onClick = { controller.selectCutMode(CutMode.TRIM_END) }) {
                            Text("Cut to End")
                        }
                        Spacer(modifier = Modifier.width(8.dp))
                        Button(onClick = { controller.selectCutMode(CutMode.TRIM_START) }) {
                            Text("Cut from Start")
                        }
                    }
                    Text("IN: ${RecorderController.formatElapsed(inn)}")
                    if (previewEnd > previewStart) {
                        Slider(
                            value = inn.toFloat(),
                            onValueChange = { controller.setCutIn(it.toLong()) },
                            valueRange = previewStart.toFloat()..previewEnd.toFloat(),
                        )
                    }
                    Text(
                        if (controller.cutMode == CutMode.TRIM_START) {
                            "OUT: scene time (keep from here onwards)"
                        } else {
                            "OUT: end of recording (truncate)"
                        },
                    )
                    Text(
                        if (controller.cutMode == CutMode.TRIM_START) {
                            "Remove first: ${RecorderController.formatElapsed(inn)}"
                        } else {
                            "Remove: ${RecorderController.formatElapsed(maxOf(0L, controller.originalSeconds - inn))} to end"
                        },
                    )
                    Text("Kept after cut: ${RecorderController.formatElapsed(controller.keptDurationAfterCut())}")
                }
            },
            confirmButton = {
                Button(
                    onClick = { controller.confirmCutPreview() },
                    enabled = controller.canConfirmCut,
                ) {
                    Text("Cut to end")
                }
            },
            dismissButton = {
                TextButton(onClick = { controller.cancelCutPreview() }) {
                    Text("Cancel")
                }
            },
        )
    }
}

@Composable
private fun ControlBar(
    controller: RecorderController,
    barOffset: IntOffset,
    onBarSizeChanged: (IntSize) -> Unit,
    onDrag: (androidx.compose.ui.geometry.Offset) -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 6.dp,
        shape = RoundedCornerShape(12.dp),
        modifier = modifier
            .offset { barOffset }
            .padding(start = 8.dp, top = 8.dp)
            .onSizeChanged { onBarSizeChanged(it) },
    ) {
        Row(
            modifier = Modifier.padding(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // Drag handle — the rest of the bar is buttons, so dragging lives here.
            Box(
                modifier = Modifier
                    .size(width = 36.dp, height = 40.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(MaterialTheme.colorScheme.tertiaryContainer)
                    .pointerInput(Unit) {
                        detectDragGestures { change, dragAmount ->
                            change.consume()
                            onDrag(dragAmount)
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                Text("≡", fontSize = 22.sp)
            }
            Spacer(modifier = Modifier.width(4.dp))
            Button(
                onClick = { controller.toggleLock() },
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 8.dp),
            ) {
                Text(controller.lockLabel, fontSize = 14.sp)
            }
            Spacer(modifier = Modifier.width(4.dp))
            Button(
                onClick = { controller.pressStartStop() },
                enabled = controller.canPressStartStop,
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 8.dp),
            ) {
                Text(controller.startStopLabel, fontSize = 14.sp)
            }
            Spacer(modifier = Modifier.width(4.dp))
            Button(
                onClick = { controller.pressPauseResume() },
                enabled = controller.canPressPauseResume,
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 8.dp),
            ) {
                Text(controller.pauseResumeLabel, fontSize = 14.sp)
            }
            Spacer(modifier = Modifier.width(4.dp))
            Button(
                onClick = { controller.openCutPreview() },
                enabled = controller.canPressCut,
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 8.dp),
            ) {
                Text("Cut", fontSize = 14.sp)
            }
            Spacer(modifier = Modifier.width(8.dp))
            Box(
                modifier = Modifier
                    .size(10.dp)
                    .clip(CircleShape)
                    .background(
                        when (controller.phase) {
                            RecorderPhase.RECORDING -> Color.Red
                            RecorderPhase.PAUSED -> Color(0xFFFF9800)
                            else -> Color.Gray
                        },
                    ),
            )
            Spacer(modifier = Modifier.width(4.dp))
            Text(
                RecorderController.formatElapsed(controller.elapsedSeconds),
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
            )
        }
    }
}

@Composable
private fun FrameOverlay(
    controller: RecorderController,
    containerWPx: Float,
    containerHPx: Float,
    maxWidth: androidx.compose.ui.unit.Dp,
    maxHeight: androidx.compose.ui.unit.Dp,
) {
    val frame = controller.frame
    val locked = controller.frameLocked
    val borderColor = if (locked) {
        MaterialTheme.colorScheme.primary
    } else {
        MaterialTheme.colorScheme.tertiary
    }
    val (wPx, hPx) = FrameGeometry.sizePx(frame, containerWPx, containerHPx)

    Box(
        modifier = Modifier
            .offset(x = maxWidth * frame.x, y = maxHeight * frame.y)
            .size(width = maxWidth * frame.width, height = maxHeight * frame.height)
            .border(3.dp, borderColor, RoundedCornerShape(8.dp))
            .pointerInput(locked, containerWPx, containerHPx) {
                if (!locked) {
                    detectDragGestures(
                        onDragEnd = { controller.snapFrame(containerWPx, containerHPx) },
                    ) { change, dragAmount ->
                        change.consume()
                        controller.moveFrameBy(dragAmount.x, dragAmount.y, containerWPx, containerHPx)
                    }
                }
            },
    ) {
        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(start = 36.dp, top = 36.dp)
                .clip(RoundedCornerShape(4.dp))
                .background(Color.Black.copy(alpha = 0.55f))
                .padding(horizontal = 6.dp, vertical = 2.dp),
        ) {
            Text(
                "$wPx × $hPx • ${FrameGeometry.aspectLabel(frame, containerWPx, containerHPx)}",
                color = Color.White,
                fontSize = 12.sp,
            )
        }
        if (!locked) {
            FrameHandleBox(Modifier.align(Alignment.TopStart), FrameHandle.TOP_LEFT, controller, containerWPx, containerHPx)
            FrameHandleBox(Modifier.align(Alignment.TopCenter), FrameHandle.TOP, controller, containerWPx, containerHPx)
            FrameHandleBox(Modifier.align(Alignment.TopEnd), FrameHandle.TOP_RIGHT, controller, containerWPx, containerHPx)
            FrameHandleBox(Modifier.align(Alignment.CenterStart), FrameHandle.LEFT, controller, containerWPx, containerHPx)
            FrameHandleBox(Modifier.align(Alignment.CenterEnd), FrameHandle.RIGHT, controller, containerWPx, containerHPx)
            FrameHandleBox(Modifier.align(Alignment.BottomStart), FrameHandle.BOTTOM_LEFT, controller, containerWPx, containerHPx)
            FrameHandleBox(Modifier.align(Alignment.BottomCenter), FrameHandle.BOTTOM, controller, containerWPx, containerHPx)
            FrameHandleBox(Modifier.align(Alignment.BottomEnd), FrameHandle.BOTTOM_RIGHT, controller, containerWPx, containerHPx)
        }
    }
}

@Composable
private fun FrameHandleBox(
    modifier: Modifier,
    handle: FrameHandle,
    controller: RecorderController,
    containerWPx: Float,
    containerHPx: Float,
) {
    Box(
        modifier = modifier
            .size(30.dp)
            .clip(RoundedCornerShape(6.dp))
            .background(MaterialTheme.colorScheme.tertiary)
            .border(2.dp, MaterialTheme.colorScheme.surface, RoundedCornerShape(6.dp))
            .pointerInput(handle, controller.frameLocked, containerWPx, containerHPx) {
                if (!controller.frameLocked) {
                    detectDragGestures(
                        onDragEnd = { controller.snapFrame(containerWPx, containerHPx) },
                    ) { change, dragAmount ->
                        change.consume()
                        controller.resizeFrameBy(handle, dragAmount.x, dragAmount.y, containerWPx, containerHPx)
                    }
                }
            },
    )
}
