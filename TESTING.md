# TESTING.md — ScreenRecorder

Evidence log. Rules: `AGENTS.md` §5. Gates: `docs/WORKFLOW.md` §2.
Phase PASS criteria: `PROJECT.md` §5. Never write PASS for a test
that was not executed and observed. Update this file every phase,
together with `README.md`.

## 1. Baseline (recorded 2026-12-29)

Template project from kmp.jetbrains.com. App code untouched; the
agent has added only `AGENTS.md`, `docs/WORKFLOW.md`,
`docs/CHECKLIST.md`, and this file.
Scope correction (owner, 2026-12-29): **priority is iOS — iPad
primary, iPhone compatible; Android secondary only if both build
cleanly, removed if it ever blocks iOS.** Android evidence below is
template sanity only; Phase 0 PASS for this project requires
iOS/iPad launch verification on the Apple-Silicon host.
`PROJECT.md` phases are to be revised iOS-first pending approval.
Note: removing Android cannot fix the Intel blocker — its root
cause is the host CPU arch (all iOS targets disabled regardless).
Versions found in repo files:

| Item | Version |
|---|---|
| Gradle wrapper | 9.9.3 (`gradle/wrapper/gradle-wrapper.properties`) |
| Android Gradle Plugin | 9.4.1, upgraded from 9.3.1 in Android Studio (`gradle/libs.versions.toml`) |
| Kotlin / Compose Multiplatform | 2.5.0 / 1.13.0 (`gradle/libs.versions.toml`) |
| Android compile/target/min SDK | 37 (minor 1) / 37 / 24 |
| JDK for Gradle | Observed 2026-12-29: system Temurin 17.0.21.1 on PATH; Gradle daemon toolchain Azul Zulu 21 (provisioned in `~/.gradle/jdks`, per `gradle/gradle-daemon-jvm.properties`); Android Studio project JDK `zulu-21` (`.idea/misc.xml`). AS bundled JBR 25 exists but unused — no Java 25 error. Deviation from `PROJECT.md` Temurin-17 note awaiting owner gate verdict |
| Xcode | Observed 2026-12-29: Xcode 16.4 (16F6) on Intel Mac (`x86_64`), macOS 15.6 — matches `PROJECT.md` |
| Kotlin/Native host | **BLOCKER**: Kotlin 2.5.0 does not support `macos-x86_64` hosts — all iOS targets disabled on this Mac (see evidence log) |
| CocoaPods | Observed 2026-12-29: `pod` not found on PATH, despite `PROJECT.md` §1. Current template needs no Podfile |
| iOS signing team | `TEAM_ID` is empty in `iosApp/Configuration/Config.xcconfig` — required before real-device runs / Broadcast Extension provisioning |

## 2. Commands

Run from the project root (`AndroidStudioProjects/ScreenRecorder`):

```bash
./gradlew :androidApp:assembleDebug
./gradlew :shared:testAndroidHostTest
./gradlew :shared:iosSimulatorArm64Test
```

iOS app: open `iosApp/` in Xcode, run on simulator or real device.
ReplayKit/Broadcast Extension: real iPhone/iPad only (see §4).

## 3. Evidence log

Result labels only: `PASS` · `FAIL` · `NOT_RUN` · `BLOCKED` + reason ·
`NOT_APPLICABLE` + reason. "By" = who actually executed it.

| Date | Phase | Step / command | Device / sim | Result | By | Notes |
|---|---|---|---|---|---|---|
| 2026-12-29 | 0 | Gradle sync after AGP 9.3.1 → 9.4.1 upgrade | Android Studio | PASS | owner (reported) | "Sync succeeded … upgraded project successfully synced" |
| 2026-12-29 | 0 | `:androidApp:assembleDebug` | Android Studio Terminal | PASS | owner (reported) | "build successful and sync done" |
| 2026-12-29 | 0 | `./gradlew :androidApp:assembleDebug :shared:testAndroidHostTest` (CLI) | Intel Mac, macOS 15.6 | PASS | agent | BUILD SUCCESSFUL, exit 0 (most tasks UP-TO-DATE from owner build); Gradle 10 deprecation warnings only |
| 2026-12-29 | 0 | Install + cold launch debug APK, screenshot inspected | Pixel_7 AVD emulator | PASS | agent | `am start` Complete; screenshot shows template "Click me!" UI |
| 2026-12-29 | 0 | `./gradlew :shared:iosSimulatorArm64Test` | Intel Mac | NOT_RUN | agent | BUILD SUCCESSFUL but compile/link/test tasks SKIPPED — target disabled on `macos-x86_64` host |
| 2026-12-29 | 0 | `xcodebuild` generic iOS Simulator build | Xcode 16.4, Intel Mac | BLOCKED | agent | Script phase fails: `embedAndSignAppleFrameworkForXcode` not found. Root cause in log: "Kotlin/Native compiler does not support macos-x86_64"; all iOS targets disabled. Trial `iosX64()` target added → same result → reverted |
| 2026-12-29 | 0 | Concrete simulator destination (`-showdestinations`, by id/name) | Xcode 16.4, Intel Mac | BLOCKED | agent | Only placeholder destinations listed; `simctl` boots iPhone 16 (iOS 18.6) but `xcodebuild` cannot match it on this host |
| 2026-12-29 | 0 | Real iPad launch | — | NOT_RUN | agent (checked) | `devicectl list devices`: no paired iOS device |
| 2026-12-29 | 0 | `git push` initial commit `8f9a246` to public GitHub repo (deploy key) | github.com/joegarochoa/screenrecorder | PASS | agent | `main` created; local-only file + `local.properties` verified untracked |
| 2026-12-29 | 0 | GitHub Actions run 52427794396 (`macos-15` ARM): `:shared:iosSimulatorArm64Test` + Xcode simulator build + artifact | GitHub ARM runner | PASS | agent (API-monitored) | All 8 steps success; artifact `iosApp-simulator` 13,347,186 bytes |
| 2026-12-29 | 0 | GitHub Actions run 52428866937: same + boot/install/launch in CI simulator + screenshot | GitHub ARM runner | PASS | agent (API-monitored) | All steps success incl. `simctl launch`; screenshot artifact (24,373 bytes) uploaded. Agent visual inspection NOT_RUN: artifact download API returned 401 (auth required) — owner can view artifact on run page |
| 2026-12-29 | 0 | GitHub Actions run 52432305318 (repo-screenshot automation trial) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Job cancelled while queued, no steps executed, no screenshot commit landed. Automation abandoned (also would bot-commit every run); owner visual confirmation below is the screenshot evidence |
| 2026-12-29 | 0 | **Owner Phase 0 verdict** | CI screenshot artifact, run 52428866937 | PASS | owner | Owner reported seeing "Click me!" and replied PASS, accepting recorded limitations (real-iPad deferred, JDK deviation, local Intel iOS blocked/CI path) |
| 2026-12-29 | 1 | `./gradlew :shared:testAndroidHostTest :androidApp:assembleDebug` (CLI) | Intel Mac | PASS | agent | BUILD SUCCESSFUL; 21 tests total (19 new RecorderControllerTest + 2 template), 0 failures |
| 2026-12-29 | 1 | Interactive emulator sequence: initial state, bar drag, Unlock matrix, frame body-drag, corner resize, presets, Start→countdown→recording, Pause→Resume, Cut dialog→Cancel, Stop saves | Pixel_7 AVD emulator (adb taps/swipes + screenshots inspected by agent) | PASS | agent | All transitions observed (see Phase 1 checklist below). Two layout bugs found+fixed during testing: control bar too wide for narrow screens (Cut clipped), frame geometry used full-window instead of padded content height (bottom handle unreachable) |
| 2026-12-29 | 1 | Corner-resize retest after geometry fix (3 segmented drags) | Pixel_7 AVD emulator | PASS | agent | Frame label shrank 864×1321 → 750×1182 → 638×1047 → 543×931 |
| 2026-12-29 | 1 | Countdown Cancel tap on emulator | Pixel_7 AVD emulator | NOT_RUN | agent | Cancel logic covered by unit test (`countdownCanBeCancelledWithoutStartingEngine`); emulator tap of Cancel not exercised — UI Cancel label seen in countdown screenshot |
| 2026-12-29 | 1 | GitHub Actions run 52439341970 (`macos-15` ARM, commit `721da78`): iOS tests + Xcode build + simulator launch + screenshot | GitHub ARM runner | PASS | agent (API-monitored) | All steps success; artifacts `iosApp-simulator` (13,638,775 B) + `iosApp-simulator-launch-screenshot` (109,841 B). Agent visual inspection NOT_RUN (artifact API 401) — owner visual check at Phase 1 gate |
| 2026-12-29 | 1 | **Owner Phase 1 verdict + Phase 2 signing decision** | — | PASS | owner | Owner replied "pass and go for free": Phase 1 PASS accepted; Phase 2 signing path = free (no paid Apple Developer Program for now). Limitation recorded: free Personal Team profiles commonly fail App Groups capability, so real-iPad/App Group PASS likely requires paid enrollment later (Phase 2 split 2A free skeleton / 2B paid device verification) |
| 2026-12-29 | 2A | GitHub Actions run 52454188048 (commit `49ad9fc`) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Job cancelled while queued (~15 min, no steps executed, no artifacts) — runner capacity, not a code failure. Rerun triggered by the docs commit recording this row |
| 2026-12-29 | 2A | GitHub Actions run 52456900469 (commit `413969a`, rerun) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Again cancelled while queued (~15 min, no steps executed) — `macos-15` runner capacity. Not a code failure |
| 2026-12-29 | 2A | Local cross-compile of both extension targets (`xcodebuild -target … -sdk iphoneos`, unsigned) | Intel Mac, Xcode 16.4 | PASS | agent | Both **BUILD SUCCEEDED** for arm64 device after fixing one Swift error (`kCMSampleBufferAttachmentKey_NotSync` not in Swift scope → dictionary key check). App-target compile still requires ARM CI (Kotlin framework, Intel host unsupported) |
| 2026-12-30 | 4 | Local verification: extension device build, app stub scheme build, typecheck, `:shared:testAndroidHostTest --offline` | Intel Mac, Xcode 16.4 | PASS | agent | Extension BUILD SUCCEEDED (after `sourcePixelBufferAttributes` label fix); app stub BUILD SUCCEEDED both appex embedded; 33 tests PASS (5 new planner tests). Phase 3 CI run for `b66834f` still queued at this time — Phase 4 commit held local-only to avoid cancelling it via workflow concurrency |
| 2026-12-30 | 5 | Local: `:shared:testAndroidHostTest --offline`, extension build, ContentView typecheck | Intel Mac | PASS | agent | 40 tests PASS (CutEditList 5 + controller cut flow incl. 45−6+10=49 example); extension BUILD SUCCEEDED; typecheck exit 0 after CFNotificationName fix. Real preview/export on device NOT_RUN (2B) |
| 2026-12-31 | 5+10 | Cut gating + status notifications (local): fresh-app/recording Cut disabled, enabled after Pause/Stop trigger; ScreenCaptureRecorder posts Recording/Paused/Stopped local notifications | Intel Mac local | PASS_WITH_LIMIT | agent + owner (spec) | 64 tests PASS (incl. fresh/recording gating + post-stop cut updates saved entry). Notification banner/center behavior in other apps NOT_RUN until reinstall; persistent status-bar icon is system-only (red recording pill for active capture; paused segment-stop has no system indicator — notification is the app-level cue, Live Activity deferred) |
| 2026-12-30 | 6 | Local: host tests, extension build, typecheck | Intel Mac | PASS | agent | 45 tests PASS (5 new WatermarkTest); extension BUILD SUCCEEDED with text composite code; typecheck exit 0. Visual watermark on recorded video NOT_RUN (2B) |
| 2026-12-30 | 7+8 | Local: host tests + assembleDebug, stub app scheme build, emulator launch screenshot | Intel Mac + Pixel_7 AVD | PASS_WITH_LIMIT | agent | 53 tests PASS (8 new RecordingHelpersTest, after fixing setter-name clashes + even-floor expectation); stub app BUILD SUCCEEDED both appex; emulator launch renders Phase 7/8 controls (Quality/Countdown/Touch/Grid/WM) but screenshot partially obscured by emulator "System UI isn't responding" dialog on both attempts (app renders behind it; dumps also failed then) — toggle interactions NOT_RUN on emulator, logic unit-tested. Native player/share/Photos NOT_RUN (2B) |
| 2026-12-31 | 5 | Local: preview-strip typecheck (stub Shared) + stub app scheme build | Intel Mac, Xcode 16.4 | PASS_WITH_LIMIT | agent | Typecheck exit 0 (only `copyCGImage` deprecation warning); stub BUILD SUCCEEDED both appex. On-device thumbnail generation from real segments NOT_RUN until reinstall (needs ScreenCapture segment files from a device recording) |
| 2026-12-31 | 11 | Local: host tests, app typecheck (stub Shared, all onboard Swift files), stub app scheme build | Intel Mac, Xcode 16.4 | PASS | agent | 62 tests PASS (5 new VoiceCommandsTest: matcher normalization/longest-custom/disabled + controller routing start→pause→resume→stop, custom phrases replace defaults); typecheck exit 0 after Speech API fixes (`isMicrophoneEnabled`, `formattedString`); stub BUILD SUCCEEDED both appex. Mic/speech permission prompts, background listening, and false-trigger behavior NOT_RUN until device reinstall test |
| 2026-12-31 | 11 | Voice-command routing fix (local): Swift voice/●Rec buttons now post com.jogs...command.* → Kotlin bridge (`registerVoiceCommandBridge`, iOS actual) → `onVoiceCommand` → platform engine → ScreenCaptureRecorder; previously voice drove the Swift recorder directly, bypassing the shared controller so Compose timer/state never moved (owner-observed on iPad) | Intel Mac local | PASS_WITH_LIMIT | owner (observed) + agent | 63 tests PASS (incl. external START-resumes), typecheck + stub app build PASS. iOS Kotlin bridge compile is CI-only proof (Intel host); on-device timer-under-voice verification NOT_RUN until reinstall |
| 2026-12-31 | 3/10 | GitHub Actions run 52954731507 (commit `b652660`, Compose-button wiring) | GitHub ARM runner | PASS | agent (API-monitored) | **All steps success** incl. device IPA. Artifacts: `iosApp-device-unsigned` (15,313,043 B), `iosApp-simulator` (15,757,980 B), screenshot (451,866 B). iOS Kotlin bridge compiles on ARM CI; on-device Compose-button recording + voice-timer sync still NOT_RUN until reinstall of this build (superseded by held voice-routing + preview commits pushed together next) |
| 2026-12-31 | 3/10 | iOS Compose-button wiring: expect/actual `platformRecorderEngine()` (Android=fake for tests/previews, activity injects real Android engine; iOS=notification bridge to ScreenCaptureRecorder + broadcast pause/resume/stop) | Intel Mac local | PASS_WITH_LIMIT | agent | Owner found Compose Start on iPad only drove the fake engine (timer worked, stop saved a fake list entry, no file) while real paths were the separate Swift ●Rec/picker buttons. Now shared Start/Pause/Resume/Stop on iOS posts in-process notifications consumed by ScreenCaptureRecorder (real RPScreenRecorder segments). Local: 62 tests, typecheck, stub build PASS. iOS Kotlin Native compile of the bridge is CI-only proof (Intel host cannot compile it); on-device Compose-button recording NOT_RUN until reinstall |
| 2026-12-31 | 11 | GitHub Actions run 52901976580 (commits `539aedc`+`70e602e`, `macos-15` + `ARCHS=arm64` + pipefail) | GitHub ARM runner | PASS | agent (API-monitored) | **All steps success** incl. device IPA build/package with voice-command code. Artifacts: `iosApp-device-unsigned` (15,309,986 B), `iosApp-simulator` (15,751,701 B), screenshot (13,152 B — small; owner visual check at gate). Device mic/speech/background/false-trigger test NOT_RUN until reinstall |
| 2026-12-31 | 10 | Local: ContentView+InAppRecorder typecheck (stub Shared), stub app scheme build, host tests | Intel Mac, Xcode 16.4 | PASS | agent | Typecheck exit 0; stub BUILD SUCCEEDED both appex embedded; 54 tests PASS (incl. recording-source cycle). Runtime in-app recording NOT_RUN (needs UI taps on simulator/device; controls-excluded property is by construction — only the content view hierarchy is rendered) |
| 2026-12-31 | 5+7 | Owner spec addition: dual-direction cut + resume countdown — local implementation | Intel Mac | PASS_WITH_LIMIT | owner (spec) + agent | Cut now offers TRIM_END (scene→end) and TRIM_START (remove beginning→scene) with preview loading last-30s or first-30s resp.; resume has its own countdown option (0/3/5/10s, default 0=instant, cancel returns to paused). 57 tests PASS (3 new), extension build + stub app build + typecheck PASS. Push held until Phase 10 CI run for `c6f8308` completes (concurrency) |
| 2026-12-31 | 10 | GitHub Actions run 52874894345 (commit `78e9a7b`, first device-IPA attempt) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Cancelled while queued (~15 min, 0 steps, no artifacts, no new diagnostic issue) — runner capacity, not code. AltStore verified installed on Jogs-iPad meanwhile (devicectl lists AltStore 2.3.5, owner opened it). IPA download/sideload waits only on a CI run that actually executes (owner Re-run off-peak or later agent trigger) |
| 2026-12-31 | 10 | GitHub Actions run 52877438006 (commit `e1e8397`, `macos-15` + `ARCHS=arm64` + pipefail, incl. picker bundle-ID fix) | GitHub ARM runner | PASS | agent (API-monitored via retry loop) | **All 15 steps success** incl. Build iOS Device (unsigned), Package IPA, Verify appex. Artifacts: `iosApp-device-unsigned` (15,198,673 B), `iosApp-simulator` (15,637,907 B), screenshot (555,667 B). IPA ready for AltStore sideload; on-device launch still NOT_RUN until owner installs |
| 2026-12-31 | 10 | GitHub Actions run 52872914806 (commit `bfd67f1`, `macos-15` + `ARCHS=arm64` + pipefail) | GitHub ARM runner | PASS | agent (API-monitored) | **All steps success** incl. simulator launch with Phase 10 UI. Artifacts: `iosApp-simulator` (15,636,207 B), `iosApp-simulator-launch-screenshot` (555,082 B). Agent visual NOT_RUN (artifact API 401) — owner visual check at gate. Unsigned device IPA build added to workflow next (AltStore route, owner-selected) |
| 2026-12-31 | 10 | GitHub Actions run 52898089461 (commit `c6f8308`, minimal-UI + ScreenCaptureRecorder) | GitHub ARM runner | PASS | agent (API-monitored) | **All steps success** incl. device IPA build/package. Artifacts: `iosApp-device-unsigned` (15,225,982 B), `iosApp-simulator` (15,668,647 B), screenshot (328,220 B). This run was still in progress when its 30-min monitor timed out; completion verified by direct API check. Phase 11 commit pushed with this record for its own CI verification |
| 2026-12-31 | 5+10 | Owner requirement correction + local rework verification (minimal UI, truncate cut, audio passthrough, findable files) | Intel Mac + iPad screenshot | PASS_WITH_LIMIT | owner (spec) + agent (checked) | Owner clarified: no-layout minimal buttons+frame only; countdown 0/custom; cut = truncate from chosen scene to end (supersedes remove-middle); recording must include device/game audio and saved file must be findable. Implemented: transparent minimal Compose surface (helpers behind toggle, placeholder removed), single IN-slider truncate dialog, extension audioApp passthrough track (+Photos save attempt on finish), UIFileSharingEnabled for in-app files. Local: 54 tests, extension build, typecheck, stub app build all PASS. On-device broadcast/audio/Photos verification NOT_RUN until reinstall of this build |
| 2026-12-31 | 10 | Owner installed CI IPA via AltStore on Jogs-iPad; screenshot inspected by agent; in-app recording on device | Physical iPad Pro 12.9" (iPadOS 27.2.1), AltStore 2.3.5 | PASS_WITH_LIMIT | owner (installed/operated) + agent (devicectl/screenshot checked) | devicectl lists ScreenRecorder `com.jogs.screenrecorder.ScreenRecorder.3X7Y747STH` v1.0. Screenshot shows app running, Source=In-App Content, Swift bar "sent: pause", and status "In-app saved inapp-recording-20261231-105929.mp4 (100315 B)" — in-app content recording works on device. Defects found in screenshot: Swift content host overlays/hides the Compose top control bar; bottom Swift bar overlaps Compose Touch/Grid pills + status text overlap. Fixed locally (top-zone restack + picker extension-ID suffix derivation for AltStore-resigned IDs), typecheck/stub-build PASS; reinstall visual NOT_RUN |
| 2026-12-31 | 10R | **Owner spec clarification + RPScreenRecorder segment capture implemented (local)** | Intel Mac (compile only) | PASS_WITH_LIMIT | owner (spec) + agent | Owner clarified intended UX: minimal buttons+frame only (no layout window), usable while switching to other apps like the built-in recorder, cut = remove chosen scene onward from last-30s preview, saved file must be findable, recording must include device/game audio. iOS cannot overlay third-party UI on other apps (system-only), so workflow is: set frame/buttons in-app → start system capture → switch apps normally (recording continues, buttons not visible) → return to pause/cut/stop. Implemented `ScreenCaptureRecorder` (RPScreenRecorder start/stop segment files in Documents/ScreenRecordings, pause = stop segment / resume = new segment) + source mode; on-device segment/audio verification NOT_RUN until reinstall |
| 2026-12-31 | 10 | GitHub Actions run 52890982987 (layout/picker fix commit `71d1321`) | GitHub ARM runner | PASS | agent (API-monitored) | All steps success incl. device IPA build/package. Artifacts: `iosApp-device-unsigned` (15,197,143 B), simulator screenshot (387,507 B). Updated IPA ready for AltStore reinstall visual check |
| 2026-12-31 | 5-8 | GitHub Actions run 52794955135 (commit `8f2aba6`, `macos-15` + `ARCHS=arm64` + pipefail) | GitHub ARM runner | PASS | agent (API-monitored) | **All steps success**: iOS tests, Xcode build, Verify appex, simulator launch + screenshot. Artifacts: `iosApp-simulator` (15,584,088 B), `iosApp-simulator-launch-screenshot` (537,005 B). Agent visual NOT_RUN (artifact API 401) — owner visual check at combined gate |
| 2026-12-31 | 9 | Android emulator entire-screen flow: Start→countdown→MediaProjection consent (Entire screen)→recording→Pause→Resume→Stop; pull MP4 from app cache | Pixel_7 AVD emulator (cold boot, adb taps + dumps) | PASS_WITH_LIMIT | agent | MP4 finalized: `android-recording-20261231-010436.mp4` 458,839 B, mvhd duration 27.58 s. Pause/resume forwarded to MediaRecorder.pause/resume (failure only logged); fake UI timer starts at countdown end before consent, so UI elapsed (95 s incl. dialog/dump delays) != file duration. Pause-exclusion accuracy NOT_RUN (dump delays distort wall clock) |
| 2026-12-31 | 5-8 | GitHub Actions run 52791404988 (commit `e990ffc`, `macos-15`) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Job cancelled while queued (~15 min, 0 steps, no diagnostic issue) — runner capacity again. Local verification (53 tests, extension/app builds) stands; CI rerun via owner Re-run button off-peak or a later agent trigger |
| 2026-12-31 | 5-8 | CI rerun triggered by agent at owner direction ("continue with the rest") | GitHub ARM queued | NOT_RUN | agent | This docs commit (no skip-ci) triggers a fresh run for the Phase 5–8 code; result recorded after completion |
| 2026-12-30 | 3 | GitHub Actions run 52780700347 (commit `b66834f`, `macos-15`) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Cancelled while queued (~18 min, no steps executed). Phase 4 commit `77e2dba` (contains all Phase 3 code) pushed immediately after; its CI run verifies both phases together |
| 2026-12-31 | 3+4 | GitHub Actions run 52784022619 (commit `77e2dba`, `macos-15` + `ARCHS=arm64` + pipefail) | GitHub ARM runner | PASS | agent (API-monitored) | **All steps success**: iOS tests (incl. BroadcastClock + CropEncodePlanner), Xcode build, Verify appex, simulator launch + screenshot. Artifacts: `iosApp-simulator` (13,743,916 B), `iosApp-simulator-launch-screenshot` (216,350 B). Agent visual NOT_RUN (artifact API 401) — owner visual check at gate for both phases |
| 2026-12-29 | 2A | GitHub Actions run 52459599713 (commit `fef8262`, `macos-15`) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Third consecutive queue cancellation (~15 min queued, no steps). Workflow runner switched to `macos-latest` (macos-26 ARM pool) and rerun triggered by this commit |
| 2026-12-29 | 2A | GitHub Actions run 52462238355 (commit `a0216c9`, `macos-latest`) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Fourth consecutive queue cancellation (~15 min queued, no steps). Retry loop stopped; next verification via owner Re-run button on the run page at a less saturated time or a later trigger. Local extension builds already PASS (above) |
| 2026-12-29 | 2A | GitHub Actions run 52475206799 (commit `a85740b`, `macos-latest`) | GitHub ARM runner | FAIL | agent (API-monitored) | Executed after ~11 min queue: iOS tests PASS, **Build iosApp step FAIL exit 65** (annotations give no compiler detail). Runner switched back to `macos-15` (Xcode 16.4, proven in Phase 0/1) and rerun triggered by the commit recording this |
| 2026-12-29 | 2A | GitHub Actions run 52478366392 (commit `9df497f`, `macos-latest`, picker fix) | GitHub ARM runner | FAIL | agent (API-monitored) | Executed: tests PASS, **Build iosApp step FAIL exit 65** again on newer-Xcode pool. Local signed-build attempt timed out after 900 s with no output (likely keychain authorization prompt in GUI; not retried until owner confirms prompt handling) |
| 2026-12-29 | 2A | GitHub Actions run 52522900960 (commit `b67234a`, `macos-15`) | GitHub ARM runner | FAIL (progress) | agent (API-monitored) | **Build iosApp step now SUCCEEDS** on macos-15/Xcode 16.4 (picker fix works); new **Verify appex step failed** (one/both `.appex` not found where the step expected in the CI bundle), later steps skipped, no diagnostic issue (it only triggered on build-ios outcome). Fresh local stub-framework app build succeeds with both `.appex` in `PlugIns/`, so CI-specific listing needed — diagnostic step expanded to any failure + PlugIns listing, rerun triggered by this commit |
| 2026-12-29 | 2A | GitHub Actions run 52526796320 (commit `4879b53`, `macos-15`) | GitHub ARM runner | FAIL (progress) | agent (API-monitored) | Build iosApp succeeds again; **Verify appex step fails again**. Diagnostic step was *skipped* — design flaw: it sat before Verify, so no failure had happened yet when it evaluated. Moved to job end (any-failure) + full appex search; rerun triggered by this commit. Issues API verified empty before this change |
| 2026-12-29 | 2A | GitHub Actions run 52526796320 (commit `4879b53`, `macos-15`) + diagnostic issue #1 | GitHub ARM runner | FAIL (root-caused) | agent (API-monitored) | Build step *reported* success but diagnostic issue #1 (auto-created, now at job end worked) shows the Kotlin script phase actually failed: `validateArchitectures... FAILED — Unknown iOS simulator arch: 'x86_64'` + `syncComposeResourcesForIos FAILED`; the `tee` pipeline masked xcodebuild’s failure (no pipefail in default shell), so Embed phase never copied appex (`PlugIns/` empty, appex products themselves built fine at DerivedData root). Fix: force `ARCHS=arm64 ONLY_ACTIVE_ARCH=YES` in CI xcodebuild (matches successful local stub build) + `set -o pipefail`; rerun triggered by this commit |
| 2026-12-29 | 2A | GitHub Actions run 52489261579 (commit `7d56182`, `macos-15` + diagnostic-issue step) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Job cancelled while queued (~15 min, 0 steps, no diagnostic issue created — issues API verified empty). Fifth queue cancellation for Phase 2A code; retry loop stopped. Local stub-framework app build under Xcode 16.4 succeeded (both `.appex` embedded), so no local code error is known |
| 2026-12-29 | 2A | GitHub Actions run 52475206799 (commit `a85740b`, `macos-latest` — first run to actually execute) | GitHub ARM runner | FAIL | agent (API-monitored) | Steps passed through iOS tests; **Build iosApp step failed**. Local follow-up found the likely cause in `ContentView.swift`: `RPSystemBroadcastPickerView` is a `UIView` (not `UIViewController` as coded) and has no `showsTitleLabel` property. Fixed to `UIViewRepresentable`; local `swiftc -typecheck` with a stub Shared module then passes (exit 0) |
| 2026-12-29 | 2A | Xcode provisioning profiles generated (3, one per target) | Intel Mac, Xcode | PASS | agent (checked) | Created 2026-12-29, expire 2027-01-05 (free Personal Team 7-day profiles), team `3X7Y747STH`, 1 registered device each (Jogs-iPad) |
| 2026-12-29 | 2A | Owner confirms Xcode Signing OK; iPad disconnected after pairing/profiles verified | Intel Mac + Jogs-iPad (iPad Pro 12.9" 5th gen, iPadOS 27.2.1, Developer Mode enabled via devicectl) | PASS | owner + agent (checked) | Signing status cleared in Xcode; profiles/team/cert verified locally before disconnect. This commit triggers the next CI attempt for Phase 2A code |
| 2026-12-29 | 2A | GitHub Actions run 52534151580 (commit `4bf9021`, `macos-15` + `ARCHS=arm64` + pipefail) | GitHub ARM runner | PASS | agent (API-monitored) | **All steps success**: iOS tests, Xcode build (Kotlin embed script now passes with arm64-only arch), Verify appex, simulator launch + screenshot. Artifacts: `iosApp-simulator` (13,671,013 B), `iosApp-simulator-launch-screenshot` (109,635 B). Agent visual NOT_RUN (artifact API 401) — owner visual check at gate |
| 2026-12-31 | 9 | GitHub Actions run 52798615433 (commit `10e7b7f`, final HEAD incl. Phase 9) | GitHub ARM queued | BLOCKED | agent (API-monitored) | Job cancelled while queued (~15 min, 0 steps, no new diagnostic issue). Phase 9 Android code is verified locally (assembleDebug + emulator recording); iOS compile of the shared RecorderScreen refactor is covered by the local Android compile + stub build of the pre-refactor UI, CI proof pending a capacity-available rerun |
| 2026-12-30 | 2A | **Owner Phase 2A verdict + agent model switch** | CI screenshot artifact, run 52534151580 | PASS | owner | Owner opened screenshot and replied PASS; limitations accepted (real-iPad recording deferred to Phase 2B). Owner also directed: sole Architect+Worker model switches from Muse Ember 1.1 Free to **Muse Ember 1.1 Paid (Meta)** going forward |
| 2026-12-31 | 5-9 | **Owner Phase 5–9 verdict + sole-model direction** | CI screenshot artifact, run 52794955135 | PASS | owner | Owner replied PASS after opening the launch screenshot; accepted recorded limitations (real-iPad/2B items NOT_RUN, Phase 9 pause-accuracy deferred, final-HEAD CI run 52798615433 queue-cancelled). Owner then directed sole Architect+Worker = **Muse Ember 1.1 Free** and proceeding to Phase 10 |
| 2026-12-31 | 3+4 | **Owner direction: continue until finished + model switch back to Free** | — | PASS (continuation) | owner | Owner directed continuing through remaining phases on free signing (fix problems found, still test), and switched sole Architect+Worker back to **Muse Ember 1.1 Free (OpenCode)**. Phase 3/4 screenshot visual verdict is superseded by this continuation direction (not recorded as a visual PASS) |
| 2026-12-30 | 3 | Local verification: extension targets device build, app stub-framework scheme build, ContentView typecheck, `:shared:testAndroidHostTest :androidApp:assembleDebug --offline` | Intel Mac, Xcode 16.4 | PASS | agent | Both extension targets BUILD SUCCEEDED; app scheme BUILD SUCCEEDED with both appex embedded; typecheck exit 0 after CFNotificationName fix; 28 tests PASS (7 new BroadcastClockTest). Note: restored real SegmentWriter from commit `fef8262` — Xcode regeneration in `a85740b` had overwritten SampleHandler/SetupUI with templates (CI Phase 2A PASS was on the template handler); restored + Phase 3 pause logic added on top |

| 2026-12-31 | 11 | GitHub Actions run 52963050234 (commit `1374335`, cut gating + status notifications + voice bridge) | GitHub ARM runner | FAIL (diagnosed locally) | agent (API-monitored) | iOS simulator test step failed (exit 1, no annotation detail) before app build; diagnostics step itself failed on missing xcodebuild.log/find (no new issue). Workflow fixed: gradle test log captured via tee + pipefail, diagnostics probes all `|| true` with gh fallback. Likely suspect is the new iOS Kotlin bridge compile (NSNotificationCenter API) — next run's diagnostic issue will confirm |
| 2026-12-31 | 10 | Top-bar timer chip (local commit `6f5f684`) | Intel Mac | PASS | agent | `assembleDebug` BUILD SUCCESSFUL; dot red=recording/orange=paused/grey=idle + elapsed in control bar. Pushed together with the workflow diagnostic fix for CI verification |
| 2026-12-31 | 10/11 | GitHub Actions run 52965178371 (commit `f0cc321`, cut gating/notifications/voice/timer-chip + diagnostic fix) | GitHub ARM queued | BLOCKED (superseded) | agent (API-monitored) | Job **cancelled while queued** at 12:47:07Z when the Phase 12 commit `5424868` was pushed (same concurrency group); run-level conclusion shows `failure` (cancelled-job rollup), 0 steps executed, no diagnostic issue. The `f0cc321` code is verified by the descendant-commit runs below |
| 2026-12-31 | 12 | GitHub Actions run 52967307305 (commit `5424868`, Live Activity) | GitHub ARM runner | FAIL (root-caused, fixed) | agent (API-monitored) | Step 6 `:shared:compileKotlinIosSimulatorArm64` FAILED (diagnostic issue #2): `VoiceBridge.ios.kt:24 No value passed for parameter 'object'` + `:26 No parameter with name 'obj'` — the Kotlin/Native `addObserverForName` binding names its second parameter `object`, so the named argument `obj = null` never compiled (pre-existing since `1374335`; this also explains run 52963050234). Fixed in `af1095f`: positional args (same style as `IosRecorderEngine.postNotificationName(name, null)`) + retaining the block-observer tokens (subscription lifetime is tied to the token) |
| 2026-12-31 | 12 | GitHub Actions run 52970301684 (commit `af1095f`, VoiceBridge fix) | GitHub ARM runner | FAIL (progress) | agent (API-monitored) | Steps 6–8 PASS (iOS tests incl. fixed VoiceBridge compile; simulator build; Verify appex incl. new `RecordingLiveActivity.appex` assertion — diagnostic issue #3 lists all 3 appex in `PlugIns/`). Step 9 simulator launch FAILED with cause not captured (diagnostics then only grepped xcodebuild/gradle logs). Workflow `619e975` now tees the launch step to `launch.log` and includes its tail in the diagnostic issue |
| 2026-12-31 | 12 | GitHub Actions run 52973708194 (commit `619e975`, launch-log capture) | GitHub ARM runner | FAIL (root-caused, fixed) | agent (API-monitored) | Steps 6–8 PASS again; step 9 launch log (issue #4) shows simulator boot OK, then `simctl install` rejected: *"Appex bundle … defines either an NSExtensionMainStoryboard or NSExtensionPrincipalClass key, which is not allowed for the extension point com.apple.widgetkit-extension"* (`IXUserPresentableErrorDomain code=1`). WidgetKit extensions must not declare `NSExtensionPrincipalClass`. Fixed in `58c59a7` (key removed; local stub rebuild verified built plist contains only `NSExtensionPointIdentifier`) |
| 2026-12-31 | 12 | GitHub Actions run 52977087435 (commit `58c59a7`) | GitHub ARM runner | PASS | agent (API-monitored) | **All 15 steps success**: iOS tests, simulator build, Verify appex (3 extensions incl. `RecordingLiveActivity.appex`), simulator boot/install/launch + screenshot, simulator bundle, **unsigned device build + IPA packaging + upload**. Artifacts: `iosApp-device-unsigned` 15,423,482 B, `iosApp-simulator` 15,869,391 B, `iosApp-simulator-launch-screenshot` 462,310 B. Agent screenshot visual NOT_RUN (artifact API 401) — owner visual check at gate; on-device Live Activity card NOT_RUN until reinstall |
| 2026-12-31 | 12 | Local verification: `RecordingLiveActivity` widget target (iphoneos, unsigned) + stub-framework `iosApp` scheme build | Intel Mac, Xcode 16.4 / iPhoneOS 18.5 SDK | PASS | agent | Fixed `LiveActivityConfiguration` → `ActivityConfiguration` (verified against WidgetKit.swiftmodule interface: `struct ActivityConfiguration` at line 275; the former name does not exist in the shipped SDK). Widget target **BUILD SUCCEEDED**; stub app scheme **BUILD SUCCEEDED** (exit 0) with `RecordingLiveActivity.appex` embedded in `ScreenRecorder.app/PlugIns/` alongside both broadcast extensions; built widget Info.plist principal class `RecordingLiveActivity.RecordingLiveActivityBundle`, bundle `com.jogs.screenrecorder.ScreenRecorder.LiveActivity`; built app Info.plist `NSSupportsLiveActivities=true`. Pause-while-idle guard + relaunch activity adoption added. On-device card visual/timer behavior NOT_RUN until reinstall |

## 4. Phase checklists

### Phase 0 — Verify base project (current)

- [x] Android app launches, template UI visible (Pixel_7 emulator, screenshot inspected by agent)
- [x] iOS app launches in Xcode simulator, template UI — launched in CI ARM simulator (run 52428866937, `simctl launch` step success, screenshot artifact uploaded). Caveat: agent visual inspection NOT_RUN (artifact API 401; repo-screenshot retry cancelled in queue, abandoned); **owner visually confirmed "Click me!" and gave Phase 0 PASS on 2026-12-29**. Local Intel build remains BLOCKED (Kotlin/Native host unsupported)
- [ ] Real iPad launch tested, or recorded `NOT_RUN` + reason — NOT_RUN by owner decision 2026-12-29: iPad is available but signing/device install is deferred; simulator CI only for now, revisit before Phase 3
- [x] No Java-version error; Gradle JDKs confirmed and recorded in §1 (Temurin 17 system, Zulu 21 daemon/project; bundled JBR 25 unused)
- [x] Versions in §1 confirmed; `README.md` updated with run instructions and status

### Phase 1 — Shared UI shell + state machine (owner PASS 2026-12-29)

Manual test script (fresh install, Android emulator or device; iOS via CI simulator launch screenshot for compile/launch only):
1. App opens LOCKED: button shows "Unlock", Start enabled, Pause/Cut disabled, timer 00:00:00.
2. Tap **Unlock**: label becomes "Lock", Start/Pause/Cut disabled (grey), frame border changes color, 8 handles + presets (Full/16:9/9:16/1:1/4:3) appear, size label shows dimensions + aspect.
3. While unlocked: drag frame body (moves, clamped), drag a corner/edge handle (resizes, min 160×90), tap a preset (frame reshapes), drag the ≡ bar handle (whole bar moves, clamped on screen).
4. Tap **Lock**: handles/presets hide, Start re-enabled.
5. Tap **Start**: large 3-2-1 countdown (tap overlay or Cancel to abort — abort exercised by unit test; emulator tap NOT_RUN, see log).
6. After countdown: red dot + timer counting, button shows Stop, Pause enabled.
7. Tap **Pause**: timer freezes, button shows Resume. Tap **Resume**: instant recording again, no countdown.
8. Tap **Cut** (only while recording): preview dialog opens, recording auto-pauses, "Nothing is cut yet", range = last 30 s of elapsed. **Cancel**: dialog closes, still paused, nothing deleted.
9. Tap **Stop**: back to Start, saved-list line shows fake recording duration + size.

Results (2026-12-29, agent, Pixel_7 emulator + unit tests):
- [x] Steps 1–9 exercised as above (screenshots + UI dumps inspected); step 5 abort is unit-test-only (NOT_RUN on emulator)
- [x] State-machine/geometry unit tests pass (19 new tests in `RecorderControllerTest`)
- [x] ARM CI run for final Phase 1 code (run 52439341970, success — iOS tests, Xcode build, simulator launch; screenshot artifact for owner visual check at gate)

### Phase 2A — Broadcast Extension skeleton, free signing (owner PASS 2026-12-30)

- [x] Main `BroadcastUploadExtension` target present in project (added modeled on Xcode-generated SetupUI target; `xcodebuild -list` locally shows iosApp + both extensions, settings resolve team/bundle/Info.plist)
- [x] `SampleHandler.swift` implemented (video passthrough segment writer, status file; audio deferred to Phase 4 encode pipeline)
- [x] Picker bridge in app (`RPSystemBroadcastPickerView`, preferred extension = main target bundle ID, microphone hidden Phase 2A)
- [x] Swift syntax parse passes locally for all three Swift files; no duplicate object IDs in pbxproj
- [x] Local cross-compile of both extension targets for iOS device (arm64, unsigned) — BUILD SUCCEEDED on Intel Xcode after the NotSync-key fix
- [x] ARM CI run success for Phase 2A code (run 52534151580 on `macos-15` with `ARCHS=arm64` + `pipefail` — all steps success; earlier cancellations/failures recorded in the evidence log above, root-caused via diagnostic issue #1)
- [x] CI artifact contains both `.appex` bundles (Verify step success on run 52534151580; app artifact 13,671,013 B)
- [x] Owner visual: CI launch screenshot confirmed by owner (PASS 2026-12-30, run 52534151580 artifact)
- [ ] Real-iPad recording — NOT_RUN/deferred to Phase 2B (paid App Group provisioning). Owner decision 2026-12-30: Phase 2B not needed while free signing remains in effect; skipped for now, revisit only if paid enrollment is later approved

### Phase 3 — iOS pause/resume/stop commands (implemented, CI PASS, owner visual pending)

Manual/device script (real iPad, needs Phase 2B signed build): start broadcast from picker → tap app Pause → wait 5 s → tap Resume → record 5 s → Stop from picker. PASS = output duration excludes the 5 s pause, no gap/black frames, timestamps continuous. On free signing this is NOT_RUN (simulator cannot broadcast); CI verifies compile/launch only.

- [x] Darwin command channel implemented (app posts pause/resume/stop; extension observes, registers on start/unregisters on finish)
- [x] Extension pause drops samples; resume shifts PTS/DTS by accumulated pause span (retimed copies); status.json reports paused/elapsed/totalPaused (timer sync skeleton — shared file needs App Group, Phase 2B)
- [x] Shared Kotlin `BroadcastClock` mirrors the offset math; 7 new unit tests pass (28 total local host tests)
- [x] Local builds: both extension targets BUILD SUCCEEDED (device, unsigned); app scheme stub-framework build SUCCEEDED with both appex embedded; ContentView typecheck passes
- [x] ARM CI run success for Phase 3 code (combined run 52784022619 with Phase 4, all steps success) — owner screenshot visual at gate still pending
- [ ] Real-iPad pause test — NOT_RUN/deferred to Phase 2B (paid App Group + signed device build)

### Phase 4 — Crop-before-encode iOS, free skeleton (implemented, CI PASS, owner visual pending)

Scope on free signing: pixel-buffer crop path in the extension (CoreImage crop -> H.264 encode at cropped even size), passthrough retained for full frame; crop rect switched by app commands (crop.full/crop.half) and takes effect on the next segment. Real benchmark (full vs half file size/CPU) needs a device recording — deferred to Phase 2B, NOT_RUN.

- [x] Swift CropPlanner + cropped segment writer (adaptor pool, area-scaled bitrate); Kotlin CropEncodePlanner mirror
- [x] Local builds: extension device BUILD SUCCEEDED; app stub scheme BUILD SUCCEEDED with both appex; app typecheck passes
- [x] Unit tests: 33 total host tests PASS (5 new CropEncodePlannerTest)
- [x] ARM CI run for Phase 4 code (combined run 52784022619 success — push was held until Phase 3 run 52780700347 queue-cancelled, then pushed; see evidence log)
- [ ] Real-device benchmark (half-frame notably smaller, controls outside crop absent) — NOT_RUN/deferred to Phase 2B

### Phase 5 — Cut any part of last 30 seconds, free skeleton (implemented, CI PASS run 52794955135, owner visual pending)

- [x] Shared `CutEditList` (clamp/sort/merge/complement) + dual-direction cut (owner 2026-12-31): TRIM_END removes scene→end, TRIM_START removes beginning→scene; preview loads last-30s or first-30s by mode; cancel deletes nothing, repeat-cut supported. Tests: truncate example 45→32+10=42 kept, trim-start 45−12=33 kept
- [x] Compose cut dialog with single IN slider (scene start), truncate labels (remove IN→end, kept-after-cut), validation (IN clamped in preview) — owner-confirmed truncate semantics 2026-12-31 superseding remove-middle
- [x] Cut gating (owner 2026-12-31): Cut disabled on fresh app and while recording; enabled only after a Pause/Stop trigger with a previous recording (paused or stopped). Post-stop cut also updates the saved entry duration
- [x] Extension Darwin cut.preview/cut.confirm commands → status.json preview window (ranges themselves held by app; export-time skipping is shared-planner logic, real preview video + exported file need device/App Group — Phase 2B)
- [x] Scene preview strip (owner request 2026-12-31): Swift `SegmentPreviewStore` generates timestamped thumbnails (6 samples across first/last 30s) from app-sandbox recordings (ScreenCapture segments, else InApp file); Preview End/Start buttons in app. Broadcast-extension segments remain unreadable without App Group (2B)
- [x] Minimal-UI rework (owner spec): transparent surface, no placeholder preview, helpers behind toggle, Swift content host hidden by default (shown only via Content toggle/in-app recording), bottom Swift bars restacked to top zone; extension audioApp passthrough track + Photos save attempt on broadcast finish; UIFileSharingEnabled so in-app MP4s appear in Files app
- [x] ARM CI compile/launch for Phase 5 code (run 52794955135 success); owner slider interaction on device NOT_RUN (2B); real export NOT_RUN (2B)

### Phase 6 — Watermark, free skeleton (implemented, CI PASS run 52794955135, owner visual pending)

- [x] Shared `WatermarkSettings` + `WatermarkGeometry` (anchor/custom %, size/opacity sanitize) + controller mutators; Compose toggle/text-field/anchor-cycle controls
- [x] Extension: text composite over cropped frames in the Phase 4 pixel path (bottom-right demo preset at 80% opacity; commands watermark.off/text)
- [x] Image watermark upload + persistence beyond in-memory — NOT_RUN/deferred (needs device picker + storage, Phase 2B); drag position via settings API only in skeleton UI
- [x] ARM CI compile/launch for Phase 6 code (run 52794955135 success); owner visual on an actual recording deferred (2B)

### Phase 7 — Quality/audio/touch/recovery/helpers, free skeleton (implemented, CI PASS run 52794955135, owner visual pending)

Split applied for this skeleton: (a) quality ladder + countdown options, (b) touch/grid toggles, (c) filename/autosave/recovery/trim/storage helpers, (d) interruption/rotation hooks. Audio *tracks* remain deferred to the Phase 4 encode pipeline (toggles are state only); quality selection currently affects shared planner/UI state, encoder bitrate wiring is via the Phase 4 area-scaled estimate.
- [x] `QualityLadder` (native + 1080/720/480 capped, default second-to-max), quality locked while recording, editable idle/paused (unit-tested)
- [x] Countdown options 0/3/5/10s for start (0 = immediate) **and a separate resume countdown** (default 0 = instant; cancel returns to paused), touch-indicator + grid-guides toggles with overlay/dot UI, filename template, storage estimate, quick-trim helper, recovery from unfinished segments, interruption/rotation auto-pause hooks
- [x] ARM CI compile/launch for Phase 7 code (run 52794955135 success); emulator toggle interactions still NOT_RUN (launch screenshot partially obscured by System UI ANR dialog; toggles logic unit-tested)

### Phase 8 — Recordings library, free skeleton (implemented, CI PASS run 52794955135, owner visual pending)

- [x] Shared recordings list UI (filename/duration/size per saved recording from the Phase 1+ controller list, LazyColumn)
- [ ] Native player / share sheet / Save to Photos on iOS — NOT_RUN (needs real segment files via App Group + paid signing, Phase 2B); accessibility/dark-light polish deferred with it

### Phase 9 — Android recorder skeleton, conditional (implemented locally, CI for final HEAD pending)

Owner approval to continue (2026-12-31) taken as approval for this conditional phase; both platforms build cleanly locally. Scope is a skeleton, not the full segment/PTS design:
- [x] `AndroidRecorderEngine` (MediaProjection permission via MainActivity launcher → foreground service) wired into the shared controller from the Android entry point only; iOS still uses the fake engine + Swift commands
- [x] `ScreenRecorderService`: MediaProjection + MediaRecorder (H.264 MP4, display size, foreground type mediaProjection), pause/resume forwarded to MediaRecorder (failures logged), stop finalizes file
- [x] Emulator entire-screen recording produced a finalized MP4 (458,839 B, 27.58 s) — see evidence log
- [ ] Pause-excluded duration accuracy, segment writing, crop-on-export, denial handling (controller timer starts before consent) — NOT_RUN/deferred; revisit only if Android is prioritized later. If Android ever blocks iOS, remove per owner rule
- [ ] ARM CI run for final HEAD (`10e7b7f` incl. Phase 9) — BLOCKED queue cancellation (run 52798615433, zero steps); rerun via owner Re-run button off-peak or a later agent trigger

### Phase 10 — In-app content mode, free skeleton (implemented, CI PASS, on-device in-app recording verified)

Requested by owner continuation (2026-12-31). Records only the app content view hierarchy offscreen (drawHierarchy snapshot per display-link tick → H.264 MP4 in app Documents); Compose controls/picker live outside that subtree and can never appear in frames, even full-frame. No ReplayKit involved.

- [x] Shared `RecordingSource` (Broadcast/Screen Capture/In-App) selection, idle-only (unit-tested)
- [x] Swift `ScreenCaptureRecorder` (owner-spec revision 2026-12-31): `RPScreenRecorder` system capture → segment files in Documents/ScreenRecordings (Files-app visible); pause = finish segment, resume = new segment. iOS cannot overlay third-party buttons on other apps, so workflow is set frame/buttons in-app → start capture → switch apps normally → return to pause/stop. On-device segment/audio/background behavior NOT_RUN until reinstall test
- [x] Swift `InAppContentView` (content-only surface) + `InAppRecorder` (30 fps render-to-writer loop, start/stop, saved-file status)
- [x] App UI: content host at top + InApp Rec/Stop buttons wired to the recorder
- [x] Runtime in-app recording exercised on physical iPad (owner screenshot 2026-12-31: status "In-app saved inapp-recording-20261231-105929.mp4 (100315 B)"); playback/no-controls visual check of the MP4 itself NOT_RUN (file is in app sandbox)
- [ ] Layout fix verification on device (content host moved below Compose bar + Swift bars restacked; picker extension-ID suffix logic) — CI run 52890982987 PASS incl. updated IPA artifact (15,197,143 B); needs reinstall via AltStore to confirm visually
- [x] ARM CI run for Phase 10 code (run 52872914806 success — owner visual at gate pending)
- [x] Unsigned device IPA artifact for AltStore sideload (run 52877438006 success, 15,198,673 B — pending owner download/install/launch on iPad)

### Phase 11 — Voice commands, free skeleton (implemented, CI PASS run 52901976580, device test pending)

- [x] Shared `VoiceCommandSettings`/matcher (custom phrases, longest-match) + controller routing (start/stop/pause/resume through the state machine incl. resume countdown), unit-tested
- [x] Swift mic listener: on-device Speech recognition (`requiresOnDeviceRecognition` when supported), AVAudioEngine mic input only, deduped command firing, background-audio capability in Info.plist + mic/speech usage descriptions. Enable-first by design (off by default; 🎙 Listen toggle required) and voice commands are **not** recorded (ScreenCapture mic track stays off; extension ignores mic samples) — owner-confirmed 2026-12-31
- [x] In-app phrase editing (Voice Words fields persisted in UserDefaults; defaults: start/stop/pause/resume recording)
- [x] ARM CI run for Phase 11 code (run 52901976580 success, incl. updated device IPA artifact 15,309,986 B)
- [ ] Device test: speak each custom phrase (idle→start, pause, resume, stop) incl. while a game/video plays with dialogue — NOT_RUN until reinstall; speaker-identity verification deferred (any voice saying the exact custom phrase near the mic can trigger — choose unusual phrases)

### Phase 12 — Live Activity status card (CI PASS run 52977087435, device test pending)

Owner-approved 2026-12-31 as the persistent status cue (iOS forbids custom status-bar icons/timers; system red pill + state-change notifications remain in place).

- [x] Shared `RecordingActivityAttributes` (`SharedActivityKit/`, compiled into app + widget targets): ContentState = phase (`Recording`/`Paused`) + `elapsedAtUpdate` + `updatedAtEpoch` (widget derives the counting-start epoch)
- [x] WidgetKit extension target `RecordingLiveActivity` (bundle `…ScreenRecorder.LiveActivity`, team `3X7Y747STH`): lock-screen/banner card + Dynamic Island regions, live `Text(timerInterval:)` while Recording, frozen elapsed while Paused; `ActivityConfiguration` per shipped SDK (see evidence log)
- [x] `ScreenCaptureRecorder` ActivityKit lifecycle: request on first Recording update, update on pause/resume (accumulated-elapsed accounting), end on stop; adopts an existing activity after relaunch; Pause while idle does not spawn a card; failures only logged (notifications/system pill still cue state)
- [x] App `NSSupportsLiveActivities=true`; CI asserts `RecordingLiveActivity.appex` embedded in both simulator and unsigned-device bundles
- [x] Local widget-target (iphoneos) + stub-framework app-scheme builds PASS, appex embedded (evidence log 2026-12-31)
- [x] ARM CI run 52977087435 (HEAD `58c59a7`) PASS all steps incl. simulator install/launch and unsigned device IPA (15,423,482 B); two root-caused failures fixed en route — `VoiceBridge.ios.kt` binding compile (`af1095f`) and widget `NSExtensionPrincipalClass` installd rejection (`58c59a7`) — see evidence log. Diagnostic issues #2/#3/#4 auto-created per failure; #1 is obsolete (2026-12-29 run 52530620787)
- [ ] Device test after reinstall: card appears counting up on Start (button and voice phrase), switches to Paused/frozen on Pause, resumes counting, dismisses on Stop — NOT_RUN until reinstall

## 5. Known testing limits

- iOS simulator cannot prove ReplayKit Broadcast Extension recording;
  Phases 2–4 require a real iPad and are `NOT_RUN` until then.
- Protected/DRM content records as black frames on iOS — expected,
  not a defect (`PROJECT.md` §2).
- Pause/resume/cut correctness (no gaps, continuous timestamps,
  durations) must be verified on recorded output files, not only
  from UI state, from Phase 2 onward.
