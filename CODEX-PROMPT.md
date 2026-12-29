# CODEX_PROMPT.md - Copy-paste one block per session

## Session starter (use every time)
Read PROJECT.md fully. Tell me which phase we are on by checking README.md / TESTING.md / git status.
Build ONLY that phase. Follow iOS Reality Constraints.
When done: 1) list files changed, 2) exact steps for me to test on Android and/or iPad, 3) PASS criteria check, 4) stop and wait for my PASS/FAIL.
Do not start next phase.

## Phase 0 prompt
Execute Phase 0 in PROJECT.md. Verify downloaded KMP project builds with Gradle JDK Temurin 17, Xcode 16.4. Fix only build config. Update README with versions and run instructions for Android Studio and Xcode.
(History: PASS by owner 2026-12-29 on the basis recorded in TESTING.md — Android emulator launch + GitHub ARM CI iOS build/test/simulator launch; local Intel iOS build blocked by Kotlin/Native host support.)

## Phase 1 prompt
Execute Phase 1. Implement shared Compose UI: movable top control bar, Lock/Unlock (default locked, button shows Unlock), Start/Stop with 3-2-1 countdown, Pause/Resume (only while recording, instant), Cut button (disabled logic only, fake preview). Frame overlay movable/resizable only when unlocked, other buttons disabled then. State machine + unit tests + enable matrix exactly as PROJECT.md. Use FakeRecorderEngine.

## Phase 2 prompt
Execute Phase 2 (iOS primary). Broadcast Upload Extension skeleton in Swift: give step-by-step Xcode clicks for target, App Group, entitlements, provisioning (owner does GUI/Apple ID steps), code the extension sample handler writing segments to shared container and the RPSystemBroadcastPickerView bridge. iOS compilation verification runs on GitHub Actions ARM (macos-15), not the Intel Mac.

## Phase 3 prompt
Execute Phase 3. iOS pause/resume/stop command channel (Darwin notifications app->extension) and timestamp continuity, timer sync.

## Phase 4 prompt
Execute Phase 4. Crop-BEFORE-encode on iOS: GPU crop each frame (Metal/CoreImage in the extension) then encode cropped size only, rotation/even dimensions, no crop re-encode on export. Benchmark full vs half frame.

## Phase 5 prompt
Execute Phase 5. Cut: auto-pause, open last-30s preview with NOTHING cut yet, user selects any IN..OUT part inside it, confirm removes only that part and keeps before/after including tail, cancel deletes nothing, resume/stop/cut-again. Use excluded-range edit list, no full re-encode on cut.

## Phase 6 prompt
Execute Phase 6. Watermark on iOS: upload image/icon OR text, drag anywhere inside recorded frame, programmable X%/Y% + presets + anchor, size/opacity, composite after crop before encode with cached GPU texture, persist. WYSIWYG preview.

## Phase 7 prompt
Execute Phase 7 (split into owner-approved sub-steps first). Quality ladder (max native, lower only, default second-to-max, editable Idle/Paused, locked Recording), fps/bitrate, audio controls+meter, touch indicator in-app, recovery, filename/auto-save, grid guides not recorded, storage estimate, rotation/interruption auto-pause, countdown options, quick trim after stop, watermark presets. (The old "PROJECT.md 3.6-3.7" reference did not exist; use the Phase 7 task list in PROJECT.md.)

## Phase 8 prompt
Execute Phase 8. iOS recordings library, player, share, save to Photos, permissions, errors, polish.

## Phase 9 prompt (OPTIONAL, deferred)
Only if owner approves and both platforms build cleanly: Android MediaProjection recorder with segment writing, pause/resume via PTS offset, stop/save, crop export. Keep shared interface. If Android blocks the iOS build, remove Android instead.

## Phase 10 prompt (OPTIONAL, design first)
Only if requested later: design the in-app-only content recording mode (record app canvas offscreen so controls are never captured). Design doc + owner approval before any code.

## Bugfix prompt template
Phase __ test FAILED. Expected: __. Actual: __. Log/screenshot attached: __.
Fix only this, do not refactor other phases. Explain root cause in plain language first.
