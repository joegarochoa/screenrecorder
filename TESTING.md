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

## 4. Phase checklists

### Phase 0 — Verify base project (current)

- [x] Android app launches, template UI visible (Pixel_7 emulator, screenshot inspected by agent)
- [x] iOS app launches in Xcode simulator, template UI — launched in CI ARM simulator (run 52428866937, `simctl launch` step success, screenshot artifact uploaded). Caveat: agent visual inspection NOT_RUN (artifact API 401; repo-screenshot retry cancelled in queue, abandoned); **owner visually confirmed "Click me!" and gave Phase 0 PASS on 2026-12-29**. Local Intel build remains BLOCKED (Kotlin/Native host unsupported)
- [ ] Real iPad launch tested, or recorded `NOT_RUN` + reason — NOT_RUN by owner decision 2026-12-29: iPad is available but signing/device install is deferred; simulator CI only for now, revisit before Phase 3
- [x] No Java-version error; Gradle JDKs confirmed and recorded in §1 (Temurin 17 system, Zulu 21 daemon/project; bundled JBR 25 unused)
- [x] Versions in §1 confirmed; `README.md` updated with run instructions and status

### Phase 1+ (fill in when the phase is planned)

Copy the phase's PASS criteria from `PROJECT.md` here as checkboxes
before coding, then tick only with observed evidence:

- [ ] _(Phase 1: state-machine unit tests pass; frame drag/resize works; other buttons disabled while frame unlocked — manual test script results recorded here)_

## 5. Known testing limits

- iOS simulator cannot prove ReplayKit Broadcast Extension recording;
  Phases 3–5 require a real iPad and are `NOT_RUN` until then.
- Protected/DRM content records as black frames on iOS — expected,
  not a defect (`PROJECT.md` §2).
- Pause/resume/cut correctness (no gaps, continuous timestamps,
  durations) must be verified on recorded output files, not only
  from UI state, from Phase 2 onward.
