# ScreenRecorder - PROJECT.md
# Feed this file + CODEX_PROMPT.md to Codex / OpenCode. Build ONE phase at a time. Stop at each PASS gate.

## 1. Goal
Kotlin Multiplatform (Android + iOS/iPad) screen recorder.
Shared UI/logic: Kotlin + Compose Multiplatform.
Android recorder: Kotlin + MediaProjection.
iOS recorder: Swift + ReplayKit Broadcast Upload Extension, called from Kotlin via expect/actual.
Existing downloaded KMP project from kmp.jetbrains.com is the base. Do NOT recreate project structure.
Environment: Intel Mac, Xcode 16.4, Android Studio, JDK Temurin 17 for Gradle (not bundled JDK 25), CocoaPods installed.

## 2. iOS Reality Constraints - DO NOT VIOLATE
1. iOS has NO system overlay permission. No floating buttons over other apps. Do not attempt private APIs.
2. ReplayKit Broadcast Extension records whole screen, cannot exclude UI drawn on screen, cannot draw UI.
3. Therefore:
   - Control bar is inside our app.
   - Movable frame = CROP RECTANGLE (normalized 0..1: x,y,width,height). Recording is full frame; saved/exported video is cropped to frame. Preview shows crop.
   - Buttons excluded from final video because they are outside crop OR because export crops them out. If user frames whole screen including controls, warn user.
   - Alternative in-app mode (Phase 8 optional): record only app content layer rendered offscreen, controls never in frames.
4. Broadcast Extension: ~50MB RAM limit, separate target in Xcode, App Group shared container, user must start via RPSystemBroadcastPickerView / Control Center. Cannot auto-start silently.
5. Pause/Resume/Cut in Broadcast mode: iOS gives continuous sample buffers. Implement pause by dropping buffers and adjusting timestamps (PTS offset), NOT by stopping ReplayKit. Cut = truncate segment file / edit list, see Phase 6.
6. No DRM recording. Black frames expected for protected content.

## 3. User Requirements (verbatim intent, normalized)
Movable control bar at top of screen (draggable within app), 4 buttons:
1. Lock/Unlock frame
2. Start/Stop
3. Pause/Resume
4. Cut

### 3.1 Lock/Unlock + Frame
- Default state: LOCKED. Button shows "Unlock" (action to unlock). Clarify icon+label: show current action.
- Frame: rectangle with handles/edges top,bottom,left,right + corners. Only inside frame is kept in final video.
- When UNLOCKED (editing frame): frame can move and resize by dragging edges/corners/body. Other 3 buttons DISABLED.
- Click Lock again: frame locked, other buttons enabled.
- Persist frame rect. Clamp to screen, min size 160x90, snap to edges within 12pt, show dimensions + aspect ratio. Presets: Full, 16:9, 9:16, 1:1, 4:3.

### 3.2 Start/Stop
- Start: 3..2..1 countdown overlay (large, cancellable by tapping Stop/Cancel), then recording starts. Button becomes Stop.
- Stop: stop recording, finalize/save MP4, button becomes Start. Show saved file in list, duration, size.
- Timer HH:MM:SS while recording, red dot blink. Exclude countdown from recording (start capture after countdown, or drop buffers during countdown).

### 3.3 Pause/Resume
- Enabled only while recording (not idle, not countdown, not frame-editing).
- Default shows Pause. Tap Pause -> instantly pause (drop frames/audio, freeze timer), button shows Resume.
- Tap Resume -> instantly resume, no countdown, button shows Pause. No gap/black frames in output; timestamps must be continuous.

### 3.4 Cut (remove any part of last 30 seconds)
- Enabled only while recording.
- Tap Cut: auto-pause recording, open preview of LAST 30 seconds (or whole if <30s). NOTHING is cut yet.
- User selects ANY part inside that preview: set IN point and OUT point by scrubbing / drag handles. Example: preview is 00:15-00:45 of recording, user selects 00:32-00:38, only those 6 seconds are removed.
- Keep everything before IN and everything after OUT, including tail after OUT up to pause point. Do NOT cut to end unless user selects up to end.
- Preview selected part, show duration to remove, Confirm Cut / Cancel.
- Confirm: remove only IN..OUT, close preview, return to paused state, elapsed time reduced by removed duration.
- Cancel: close preview, remain paused, nothing deleted.
- After cut, user may Resume, Stop, or Cut again. Next Cut again shows new last 30 seconds of current kept timeline.
- Validation: IN < OUT, minimum cut 0.5s, handles cannot cross, show IN/OUT timestamps in total recording time, not just preview time.
- Implementation: segment + edit decision list. Mark IN..OUT as excluded range; do not re-encode whole file on cut. Final export skips excluded ranges with continuous timestamps/audio.

 Phase 0 - Verify base project
Tasks: open downloaded KMP project, set Gradle JDK 17, run Android app, run iOS app in Xcode on simulator + real iPad if available, document versions in README.
PASS: both apps launch showing template UI, screenshot/log attached, no Java 25 error.

### Phase 1 - Shared UI shell + state machine (no recording yet)
Tasks: movable top control bar (drag handle, clamp to safe area), 4 buttons with labels/icons, frame overlay with handles, lock/unlock logic, enable matrix, countdown UI, timer UI, fake engine.
PASS: manual test script in TESTING.md passes; unit tests for state machine pass; frame drag/resize works with mouse/touch; other buttons disabled while unlocked.

### Phase 2 - Android recorder
Tasks: MediaProjection permission flow, foreground service, segment writer, pause by dropping frames + PTS offset, stop/save, crop on export.
PASS: record 20s on Android, pause 5s mid-way, output duration excludes pause, no black gap, crop matches frame.

### Phase 3 - iOS app + Broadcast Extension skeleton
Tasks: Xcode targets: iosApp + BroadcastUploadExtension, App Group, entitlements, RPSystemBroadcastPickerView in SwiftUI/UIKit bridge, extension receives sample buffers and writes segments to shared container, main app lists segments.
PASS: start from picker on real iPad, record 15s switching apps, stop, file appears in app. Document Apple ID / provisioning steps. Simulator failure is expected, note it.

### Phase 4 - iOS pause/resume/stop commands
Tasks: Darwin notification command channel app->extension, timestamp offset logic, timer sync.
PASS: same pause test as Android on iPad, output continuous.

### Phase 5 - Crop-before-encode iOS + Android parity
Tasks: GPU crop each frame before encoder (Metal/CoreImage iOS extension, OpenGL Android), handle rotation/scale/even H.264 dimensions, encoder size = crop size. No export re-encode for crop. Benchmark full vs half frame: file size, CPU/thermal note in README.
PASS: frame x=0.1,y=0.2,w=0.5,h=0.5 produces only that region, controls outside frame not visible, segment files already cropped size, half-frame file notably smaller than full-frame for same duration.

### Phase 6 - Cut any part of last 30 seconds
Tasks: auto-pause, generate preview (last 30s), IN/OUT scrub handles, select any sub-range, preview selection, confirm/cancel, excluded-range edit list, resume/stop/cut-again flow. Nothing cut on opening preview.
PASS: record 45s, open Cut (shows 15-45s), select 32-38s only, confirm, resume record 10s, stop. Final duration approx 49s (45-6+10), 32-38s absent, 38-45s still present. Repeat cut twice. Cancel test deletes nothing.

### Phase 7 - Watermark image/text, drag + programmable position
Tasks: upload image, text watermark editor, drag inside frame, X%/Y% + presets + anchor, size/opacity, GPU texture cache, composite after crop before encode on Android+iOS, persist settings.
PASS: image watermark at Bottom-Right 80% opacity appears in recording at correct position/size; drag to custom X=23% Y=71% matches output; text watermark same test; watermark OFF produces clean video; no noticeable frame drop vs Phase 5 benchmark.

### Phase 8 - Quality, audio, touch, recovery and helpers
Tasks: quality ladder max/second-to-max default/edit-lock Idle+Paused, fps/bitrate, mic/system audio + meter, touch indicator in-app, recovery of unfinished segments, filename template + auto-save, grid guides, storage estimate, rotation auto-pause, countdown options, interruption pause, quick trim after stop, watermark presets. Annotate-while-paused only if ahead of schedule (v1.1).
PASS: default quality is second-to-max for current frame; cannot change quality while recording, can while paused; max vs 720p file size difference verified; recovery after force-kill mid-recording; touch dot visible in-app recording when ON and absent when OFF; guides not in output.

### Phase 9 - Recordings library + polish
Tasks: list, player, share sheet, save to Photos (permission strings), delete, storage usage, error handling (permission denied, extension killed, low storage), accessibility labels, dark/light.
PASS: full user journey from fresh install documented.

### Phase 10 - OPTIONAL in-app content mode
Only if requested later: record only app canvas offscreen so controls truly never captured, even full-frame.

## 6. Rules For Coding Agent
- One phase per session. Do not jump ahead. At PASS gate, summarize changed files, how to test, known limits, then STOP and wait.
- Do not use private iOS APIs, do not promise system overlay.
- Keep Swift code minimal and isolated in iosApp + extension; shared logic in Kotlin.
- No new heavy dependencies without listing license + size + Intel Mac compatibility.
- Every phase update README.md + TESTING.md.
- If a requirement is impossible on iOS, implement closest legal alternative above and document it, do not fake it.
