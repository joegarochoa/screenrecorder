# CODEX_PROMPT.md - Copy-paste one block per session

## Session starter (use every time)
Read PROJECT.md fully. Tell me which phase we are on by checking README.md / git status.
Build ONLY that phase. Follow iOS Reality Constraints.
When done: 1) list files changed, 2) exact steps for me to test on Android and/or iPad, 3) PASS criteria check, 4) stop and wait for my PASS/FAIL.
Do not start next phase.

## Phase 0 prompt
Execute Phase 0 in PROJECT.md. Verify downloaded KMP project builds with Gradle JDK Temurin 17, Xcode 16.4. Fix only build config. Update README with versions and run instructions for Android Studio and Xcode.

## Phase 1 prompt
Execute Phase 1. Implement shared Compose UI: movable top control bar, Lock/Unlock (default locked, button shows Unlock), Start/Stop with 3-2-1 countdown, Pause/Resume (only while recording, instant), Cut button (disabled logic only, fake preview). Frame overlay movable/resizable only when unlocked, other buttons disabled then. State machine + unit tests + enable matrix exactly as PROJECT.md. Use FakeRecorderEngine.

## Phase 2 prompt
Execute Phase 2 Android MediaProjection recorder with segment writing, pause/resume via PTS offset, stop/save, crop export. Keep shared interface from Phase 1.

## Phase 3 prompt
Execute Phase 3 iOS Broadcast Upload Extension skeleton in Swift. Give me step-by-step Xcode clicks for target, App Group, entitlements, provisioning, because you cannot click Xcode for me. Code the extension sample handler writing segments to shared container and picker bridge.

## Phase 4 prompt
Execute Phase 4 iOS pause/resume/stop command channel and timestamp continuity.

## Phase 5 prompt
Execute Phase 5 crop-BEFORE-encode: GPU crop each frame then encode cropped size only, iOS Metal/CoreImage in extension + Android OpenGL, rotation/even dimensions, no crop re-encode on export. Benchmark full vs half frame.

## Phase 6 prompt
Execute Phase 6 Cut: auto-pause, open last-30s preview with NOTHING cut yet, user selects any IN..OUT part inside it, confirm removes only that part and keeps before/after including tail, cancel deletes nothing, resume/stop/cut-again. Use excluded-range edit list, no full re-encode on cut.

## Phase 7 prompt
Execute Phase 7 Watermark: upload image/icon OR text, drag anywhere inside recorded frame, programmable X%/Y% + presets + anchor, size/opacity, composite after crop before encode with cached GPU texture, persist. WYSIWYG preview.

## Phase 8 prompt
Execute Phase 8 all added suggestions in PROJECT.md 3.6-3.7: quality ladder (max native, lower only, default second-to-max, editable Idle/Paused, locked Recording), fps/bitrate, audio controls+meter, touch indicator in-app, recovery, filename/auto-save, grid guides not recorded, storage estimate, rotation/interruption auto-pause, countdown options, quick trim after stop, watermark presets.

## Phase 9 prompt
Execute Phase 9 recordings library, player, share, save to Photos, permissions, errors, polish.

## Bugfix prompt template
Phase __ test FAILED. Expected: __. Actual: __. Log/screenshot attached: __.
Fix only this, do not refactor other phases. Explain root cause in plain language first.
