# ScreenRecorder

Kotlin Multiplatform screen recorder for Android and iOS/iPad.
Product spec and phase plan: [`PROJECT.md`](./PROJECT.md).
Per-phase prompts: [`CODEX-PROMPT.md`](./CODEX-PROMPT.md).
How this project is worked: [`AGENTS.md`](./AGENTS.md),
[`docs/WORKFLOW.md`](./docs/WORKFLOW.md), [`docs/CHECKLIST.md`](./docs/CHECKLIST.md).
Verification evidence: [`TESTING.md`](./TESTING.md).

Layout: `:shared` (Kotlin/Compose Multiplatform, `commonMain` +
platform source sets), `:androidApp`, `iosApp/` (Xcode, SwiftUI shell
hosting the Compose UI). Do not recreate this structure (`PROJECT.md` §1).

**Scope correction (owner, 2026-12-29): priority is iOS — iPad
primary, iPhone compatible.** Android is secondary: keep it only
while both platforms build without jeopardizing iOS; if Android ever
demonstrably blocks the iOS build, remove it (iOS is the top
priority). `PROJECT.md` phase order is to be revised accordingly
pending approval. The completed Android build/emulator launch below
is template sanity evidence only and does not count toward this
project's Phase 0 PASS, which now means iOS/iPad launch verification
on the Apple-Silicon host.

## Status — Phase 0 (2026-12-29)

| Check | Result |
|---|---|
| Gradle sync (AGP 9.3.1 → 9.4.1) | PASS (owner, Android Studio) |
| `:androidApp:assembleDebug` + `:shared:testAndroidHostTest` | PASS (agent CLI run, BUILD SUCCESSFUL) |
| Android app launch, template UI | PASS (Pixel_7 emulator; install + cold launch + screenshot verified) |
| iOS build + simulator launch (GitHub ARM CI) | PASS — runs [52427794396](https://github.com/joegarochoa/screenrecorder/actions/runs/52427794396), [52428866937](https://github.com/joegarochoa/screenrecorder/actions/runs/52428866937); local Intel build still BLOCKED, see below |
| Real iPad launch | NOT_RUN — deferred by owner decision (2026-12-29); simulator CI only until signing path is chosen before Phase 3 |
| **Phase 0 owner verdict** | **PASS (2026-12-29)** — owner visually confirmed "Click me!" on CI launch screenshot; limitations above accepted |
| Phase 1 shared UI shell | **PASS (owner, 2026-12-29)** — movable bar/frame, lock matrix, countdown, fake engine; unit + emulator + ARM CI run 52439341970 PASS (agent screenshot visual NOT_RUN, artifact API 401) |
| Phase 2 signing path | Free (owner decision 2026-12-29): no paid Apple Developer Program for now; App Group/real-iPad verification likely needs paid enrollment later |
| Phase 2A broadcast skeleton | **PASS (owner, 2026-12-30)** — extension targets + picker bridge; ARM CI run 52534151580 all-steps success (agent screenshot visual NOT_RUN, artifact API 401; owner visual confirmed) |
| Sole agent model | **Muse Ember 1.1 Free (OpenCode)** as Architect+Worker (owner decision 2026-12-31, superseding Paid (Meta) switch) |
| Phase 2B (paid App Group/iPad) | **Deferred/skipped by owner (2026-12-30)** — free signing remains in effect; revisit only if paid enrollment is later approved |
| Phase 3 pause/resume/stop commands | Implemented (Darwin channel, PTS pause-offset, app command bar, Kotlin BroadcastClock + tests); local PASS, combined ARM CI run 52784022619 PASS (owner screenshot visual pending at gate) |
| Phase 4 crop-before-encode (free skeleton) | Implemented (CoreImage crop -> H.264 at cropped even size; passthrough for full frame; Kotlin CropEncodePlanner + tests, 33 total PASS); combined ARM CI run 52784022619 PASS (owner screenshot visual pending); real-device benchmark deferred to 2B |
| Phases 5–8 (free skeletons) | Implemented locally (cut = truncate-from-scene or trim-from-start (mode selectable in preview) per owner correction 2026-12-31, plus separate resume-countdown option, watermark settings/composite, quality/audio/touch/recovery helpers, recordings list; 54 tests PASS, stub app build PASS); ARM CI run 52794955135 PASS |
| Phase 9 Android recorder (conditional skeleton) | Implemented locally (MediaProjection foreground service, emulator entire-screen MP4 produced 458,839 B / 27.58 s); pause-accuracy/segments/crop deferred |
| Phase 10 in-app content mode | Implemented skeleton (offscreen content-view rendering to H.264 in-app; controls excluded by construction, RecordingSource toggle); runtime recording NOT_RUN (needs interactive sim/device taps); unsigned device IPA artifact built by CI run 52877438006 (15,198,673 B) for AltStore sideload; ScreenCaptureRecorder (RPScreenRecorder segment files in Documents/ScreenRecordings, Files-visible) added per owner minimal-UI spec — on-device segment/audio/background verification pending reinstall |
| Phase 11 voice commands | Implemented locally (custom phrases, mic-only on-device Speech, background audio mode; 62 tests, typecheck/stub build PASS); device trigger/false-trigger test pending reinstall. Owner start/stop phrases verified on device 2026-12-31; voice-during-broadcast failure fixed 2027-01-01 (audio-session interruption recovery + recognition restart), retest pending reinstall |
| Phase 12 Live Activity status | Implemented (WidgetKit extension + ActivityKit updates on start/pause/resume/stop incl. voice); ARM CI run [52977087435](https://github.com/joegarochoa/screenrecorder/actions/runs/52977087435) PASS all steps incl. simulator install/launch and unsigned device IPA (15,423,482 B); on-device card appearance pending reinstall. iOS cannot draw a custom status-bar timer — system red pill + state notifications remain the other cues |
| Broadcast-first routing (owner device fix) | Owner device test 2026-12-31: voice start/stop work, but `RPScreenRecorder` captured only in-app content (own-app windows, no other apps/device audio). Fixed: default source is now Broadcast (whole screen + speaker audio, cropped in-extension to the defined frame, pause/stop excluded) via the user-confirmed system picker; custom crop transport, cropped-segment speaker audio, extension-ended Stop + lifecycle echoes added. ARM CI run [53004764466](https://github.com/joegarochoa/screenrecorder/actions/runs/53004764466) PASS all steps (device IPA 15,454,647 B); on-device broadcast test pending reinstall. "This App Only"/In-App modes remain as debug modes |
| New design spec (2027-01-01) Phases 1–6 | Owner-supplied redesign adopted and implemented locally at owner's "continue up to the end" direction: manual picker session (no auto-tap), App Group suite commands/frame/quality/watermark + container files, extension writes ORIGINAL full-screen clips (quality-capped, pause PTS-offset), main-app crop-at-export with progress gauge/cancel/retry, clip-pair library, text watermark in export. Local: 68 host tests, extension + stub app builds PASS; ARM CI run [53072784562](https://github.com/joegarochoa/screenrecorder/actions/runs/53072784562) PASS all steps (device IPA 15,558,024 B) including iOS Kotlin compile; all per-phase device gates pending (App Group profile regeneration in Xcode, then iPad test script in TESTING.md). Image-upload watermark deferred |
| **Phases 5–9 owner verdict** | **PASS (owner, 2026-12-31)** — visual confirmed on CI launch screenshot (run 52794955135); limitations recorded in TESTING.md |

### iOS blocker on this Mac (root cause, observed 2026-12-29)

Kotlin/Native 2.5.0 does not support `macos-x86_64` hosts. On this
Intel Mac every iOS target (`iosArm64`, `iosSimulatorArm64`, and a
trial `iosX64` that was added and reverted) is disabled at
configuration time (“The host platform is not supported by
Kotlin/Native: macos-x86_64”), so the Xcode “Compile Kotlin
Framework” script phase fails with
`embedAndSignAppleFrameworkForXcode` task not found, and
`:shared:iosSimulatorArm64Test` is SKIPPED. `xcodebuild` also lists
only placeholder simulator destinations here, although `simctl` can
boot an iPhone 16 simulator.

Owner decision (2026-12-29, superseding an earlier Apple-Silicon-Mac
choice — no physical ARM Mac is available): iOS compilation runs on
GitHub Actions ARM macOS runners (`macos-15`) from a **public** repo
(free standard runners), via `.github/workflows/ios-build.yml`;
this Intel Mac remains the workstation/editor. Public repo created
and pushed (deploy key); ARM CI runs 52427794396 and 52428866937
both succeeded — iOS tests executed, Xcode simulator build,
simulator launch, and screenshot artifact. Remaining Phase 0 limits:
real-iPad launch NOT_RUN (no device paired), screenshot visual check
by owner on the run page. Details and evidence: `TESTING.md`.

## Observed environment (2026-12-29)

| Item | Observed |
|---|---|
| Machine / OS | Intel Mac (`x86_64`), macOS 15.6 |
| Xcode | 16.4 (16F6) |
| Gradle wrapper | 9.9.3 |
| Android Gradle Plugin | 9.4.1 |
| Kotlin / Compose Multiplatform | 2.5.0 / 1.13.0 |
| Android SDK levels | compile 37 (minor 1), target 37, min 24; platforms 34, 37.0, 37.1 installed |
| JDKs present | System Temurin 17.0.21.1 (`java` on PATH); Gradle daemon toolchain Azul Zulu 21 (provisioned, see `gradle/gradle-daemon-jvm.properties`); Android Studio project JDK `zulu-21` (`.idea/misc.xml`); Android Studio bundled JBR 25 exists but Gradle does not use it — no Java 25 error observed. Note: `PROJECT.md` §1 says Temurin 17 — deviation recorded, owner to accept at Phase 0 gate |
| CocoaPods | **Not found** (`pod` not on PATH), despite `PROJECT.md` §1. The current template needs no Podfile (`iosApp` embeds the framework via a Gradle script phase), so this blocks nothing yet |
| iOS simulator runtime | iOS 18.6 (iPhone 16 / iPad sims present, booted via `simctl` for inspection) |
| iOS signing | `TEAM_ID` is empty in `iosApp/Configuration/Config.xcconfig` — set your Apple team before any real-device run |

## Run Android

Android Studio: open the project, wait for Gradle sync, run the
`androidApp` configuration — or a device/emulator of your choice.

Terminal (from project root):

```bash
./gradlew :androidApp:assembleDebug
./gradlew :shared:testAndroidHostTest
```

Verified launch path (Pixel_7 AVD): install
`androidApp/build/outputs/apk/debug/androidApp-debug.apk` with `adb`,
start `com.jogs.screenrecorder/.MainActivity`.

## Run iOS

1. Open `iosApp/` in Xcode 16.4 and select the `iosApp` scheme.
2. On this Intel Mac, local simulator/device builds still stop in
   the “Compile Kotlin Framework” script phase (blocker above) —
   use the GitHub Actions ARM workflow for iOS compile/launch
   verification; artifacts (app + launch screenshot) are on each run.
3. Before real-device runs: set `TEAM_ID` in
   `iosApp/Configuration/Config.xcconfig`, sign in with your Apple
   ID in Xcode Settings → Accounts, and trust/pair the device.
4. ReplayKit Broadcast Extension work (Phase 3+) requires a real
   iPhone/iPad; simulator failure there is expected (`PROJECT.md`).

## Tests

```bash
./gradlew :shared:testAndroidHostTest   # shared logic (Android host)
./gradlew :shared:iosSimulatorArm64Test # iOS simulator — SKIPPED on Intel hosts, see blocker above
```

Every phase updates this file and `TESTING.md`, then stops for the
owner's PASS/FAIL (`PROJECT.md` §6).
