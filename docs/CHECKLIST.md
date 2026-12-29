# CHECKLIST.md — agent memory & pre-proceed gate (ScreenRecorder)

Purpose: this agent has no memory between sessions. **Before planning,
coding, testing, or reporting anything, read this whole file and tick
each item (mentally, in order).** If a mandatory item is unchecked,
unclear, or a referenced file conflicts with another, STOP and ask
the owner — never proceed on assumption.

Tick key: `[ ]` todo · `[x]` verified/read · `N/A` only with a reason
recorded in the phase report / `TESTING.md`.

---

## 0. Session start — before any plan or code

- [ ] Owner's current instruction understood; hat declared: **Architect** or **Worker** (`AGENTS.md` §1)
- [ ] Read, in order: `AGENTS.md` → this checklist → `PROJECT.md` → the matching block in `CODEX-PROMPT.md` → `docs/WORKFLOW.md` → `TESTING.md` → `README.md` (see §1)
- [ ] Current phase determined from evidence, not memory: latest `TESTING.md` log rows + owner's last PASS/FAIL verdict. If `TESTING.md` and the owner's words disagree, ask.
- [ ] Git status checked if a repo exists (there was none on 2026-12-29 — see §11); never claim a clean/dirty tree without looking
- [ ] Devices available this session confirmed with owner: Android device/emulator? iPhone/iPad? simulator only? (drives which PASS items can be more than `NOT_RUN`)
- [ ] Single-agent rule confirmed: **only this agent, free model**. No subagent/other model in this project unless the owner explicitly approves it in this session (`AGENTS.md` §1). Global always-ask policy (`~/.config/opencode/AGENTS.md`) still applies outside this stricter project rule.
- [ ] Owner is final approver: Worker never marks its own phase PASS.

## 1. Reference index — every MD file and what to get from it

Project files:

| File | Read it for |
|---|---|
| `PROJECT.md` | Product truth: §1 goal/stack, **§2 iOS constraints**, **§3 requirements 3.1–3.4**, §5 phases 0–10 + PASS criteria, §6 coding rules |
| `CODEX-PROMPT.md` | Session starter, the exact per-phase prompt block, bugfix template |
| `AGENTS.md` | Single-agent/hats rules, source-of-truth order, hard rules, ask-first list, evidence labels |
| `docs/WORKFLOW.md` | The loop, 8 quality gates, exact commands, retry/escalation, phase-report format |
| `docs/CHECKLIST.md` (this file) | Pre-proceed checklist + distilled requirements + open gaps |
| `TESTING.md` | Baseline versions, evidence log (state of phases), phase checklists, testing limits |
| `README.md` | Current run instructions/status (template until Phase 0 updates it — verify, don't trust) |

AI-STARTER-KIT (source kit this project's process was adapted from;
referenced by filename so it survives folder moves):

| Kit file | Borrowed for |
|---|---|
| `03_PROJECT_BUILDER_MASTER_INSTRUCTIONS.md` | Source-of-truth order, before-coding checks, completion definition |
| `07_AUTONOMOUS_WORKFLOW_AND_TASK_PROTOCOL.md` | Task ownership/dependencies/reporting discipline (collapsed to one agent here) |
| `08_QUALITY_GATES_AND_TESTING.md` | Gate structure + PASS/FAIL/NOT_RUN/BLOCKED/N/A evidence labels |
| `10_PROJECT_DOCUMENTATION_STRUCTURE.md` | Doc-structure ideas — **adapted, not copied** (no `docs/00–06` tree in this KMP layout) |
| `11_SECURITY_AND_PERMISSION_POLICY.md` | Ask-before list, secrets rules |
| `13_PROJECT_INTAKE_TEMPLATE.md` / `14_FINAL_REPORT_TEMPLATE.md` | Intake/report shapes (summarized in `docs/WORKFLOW.md` §5) |

Not used in this repo by design: kit bootstrap/environment-isolation
files (`01`, `02`, `12`) — one-time separate OpenCode setup, not project files.

## 2. Environment & baseline — verify, never assume

- [ ] Gradle wrapper version (`gradle/wrapper/gradle-wrapper.properties`) vs recorded baseline in `TESTING.md` §1
- [ ] AGP / Kotlin / Compose Multiplatform / SDK versions (`gradle/libs.versions.toml`)
- [ ] Actual Gradle JDK in Android Studio settings — PROJECT requires Temurin 17; repo daemon toolchain says Azul 21. Record the *observed* one in `TESTING.md` (build already succeeded once on an unverified JDK)
- [ ] Xcode version observed (PROJECT states 16.4, Intel Mac)
- [ ] Intel-Mac simulator check: shared targets were only `iosArm64` + `iosSimulatorArm64` (`shared/build.gradle.kts`). Simulator on Intel likely needs an `iosX64` target or a real iPad — confirm from the actual Xcode error before changing build config, and only inside an approved Phase 0 plan
- [ ] `TEAM_ID` in `iosApp/Configuration/Config.xcconfig` — empty at baseline; required before device signing/provisioning (Phase 3)
- [ ] Do not read out, print, or commit `local.properties` contents or any signing material

## 3. iOS hard constraints — re-check before every iOS-touching plan

Source: `PROJECT.md` §2. All must hold:

- [ ] No system overlay / floating buttons over other apps; no private APIs, ever
- [ ] ReplayKit Broadcast Extension records the **whole screen**; it cannot draw UI and cannot exclude on-screen UI
- [ ] Control bar lives **inside our app**; movable frame = normalized crop rectangle (0..1); preview shows the crop
- [ ] "Buttons excluded from video" only via crop/export — if the user's frame is full-screen including controls, warn the user
- [ ] Extension is a separate Xcode target, ~50 MB RAM budget, App Group shared container; user starts it via `RPSystemBroadcastPickerView` / Control Center — **never auto-start silently**
- [ ] Pause/resume in Broadcast mode = drop sample buffers + PTS offset (never stop ReplayKit mid-recording); cut = segment/edit-list operations
- [ ] No DRM recording — black frames for protected content are expected, not a bug
- [ ] Any iOS-impossible requirement → closest legal alternative in PROJECT.md §2, documented — never faked

## 4. Product requirements distilled — check the active phase against these

Source: `PROJECT.md` §3. Tick only the phase-relevant rows; quote the section in the plan.

Lock/Unlock + frame (§3.1):
- [ ] Default LOCKED, button shows action: "Unlock"
- [ ] Frame draggable/resizable by edges, corners, and body **only when unlocked**; Start/Stop, Pause/Resume, Cut all disabled while unlocked
- [ ] Lock again re-enables the other buttons; frame rect persisted
- [ ] Clamped to screen, min 160×90, snap within 12 pt, dimensions + aspect shown; presets Full / 16:9 / 9:16 / 1:1 / 4:3

Start/Stop (§3.2):
- [ ] 3→2→1 countdown, large, cancellable; countdown excluded from recording
- [ ] Stop finalizes/saves MP4; saved item listed with duration + size
- [ ] HH:MM:SS timer + blinking red dot while recording

Pause/Resume (§3.3):
- [ ] Enabled only while recording (not idle/countdown/frame-editing)
- [ ] Instant pause/resume, no countdown on resume, timer freezes, **continuous timestamps, no black gap in output**

Cut (§3.4) — the most misread requirement; re-read it literally:
- [ ] Only while recording; tap Cut auto-pauses, opens preview of **last 30 s** (or whole recording if shorter); **nothing is cut on opening**
- [ ] User picks **any** IN..OUT sub-range inside the preview (e.g. 00:32–00:38); confirm removes **only** IN..OUT and **keeps the tail after OUT** up to the pause point
- [ ] Cancel deletes nothing and stays paused; after confirm: paused again, elapsed reduced by removed duration; resume/stop/cut-again all work; next Cut shows the new last 30 s of the *kept* timeline
- [ ] Validation: IN < OUT, minimum cut 0.5 s, handles can't cross, timestamps shown in total-recording time
- [ ] Implementation: segment + excluded-range edit list, no full re-encode on cut; export skips ranges with continuous timestamps/audio

## 5. Architect gate — before any Worker coding

- [ ] Phase identified from §0 evidence; scope **and exclusions** restated from `PROJECT.md` §5 + the `CODEX-PROMPT.md` block for that phase
- [ ] Existing code/tests/docs in the touched areas actually inspected (not assumed from file names)
- [ ] Source set for each change named: `commonMain` / `androidMain` / `iosMain` / Swift in `iosApp` (+ extension target when it exists); expect/actual boundary respected
- [ ] Files that will change listed; dependencies/shared-file risks noted
- [ ] New dependency? License + size + Intel-Mac compatibility listed for owner approval — or "no new dependencies" stated
- [ ] Owner-only physical steps listed explicitly (Xcode clicks, provisioning, device taps, permission dialogs, force-kill test…)
- [ ] Test plan written with exact commands/devices from `docs/WORKFLOW.md` §3 and the phase PASS items copied into `TESTING.md` §4
- [ ] **STOP — owner approves/corrects the plan.** No code before this tick.

## 6. Worker gate — while implementing (approved plan only)

- [ ] Smallest reversible change; project structure not recreated (`PROJECT.md` §1); existing behavior preserved unless the plan requires change
- [ ] Swift minimal and isolated in `iosApp` + extension; shared logic/UI in Kotlin
- [ ] Tests added/updated with the change (state machine first, from Phase 1)
- [ ] No secrets/signing values in code, docs, logs, or reports; permission flows use OS dialogs, never bypassed
- [ ] No scope creep into the next phase; deviations from the approved plan flagged in the report, not silently absorbed
- [ ] If reality contradicts the plan (build error, missing spec §11): stop, report root cause in plain language, propose fix — don't silently redesign

## 7. Verification & evidence gate — before requesting PASS

- [ ] Phase commands actually run (build + host tests + iOS-sim tests as applicable) — results observed, not assumed
- [ ] Device-only PASS items genuinely run on a device, or honestly labeled `NOT_RUN`/`BLOCKED` + reason (simulator never proves ReplayKit behavior)
- [ ] Recordings verified on the **output files** (duration math, crop region, pause gap, cut ranges) — UI state alone is not evidence (Phase 2 onward)
- [ ] Every run appended to `TESTING.md` evidence log: date, phase, command/step, device/sim, label, who executed it
- [ ] Labels used per `AGENTS.md` §5; `NOT_RUN`/`BLOCKED` never converted to PASS; mandatory PASS item not run ⇒ verdict requested is **not** PASS
- [ ] Failure? Bugfix loop: reproduce → root cause → fix only that → re-run → max 3 repair cycles, then escalate with logs (`docs/WORKFLOW.md` §4)
- [ ] Self-review done: final file list/diff re-read, edge cases, missed tests, secrets scan — findings fixed or reported, never dropped; Worker still does **not** self-approve

## 8. Security & ask-first gate

Ask the owner **before**: installing software/packages/plugins/MCP/skills;
touching files outside this project; reading credential stores;
network uploads/sharing; `git push`; deleting data; deployments,
publishing, app-store actions; anything billable; changing approved
product behavior. (Approved-plan local edits/tests inside the project
need no separate ask.) Never weaken security/validation to make a
test pass.

## 9. Report & stop gate — end of every phase

- [ ] `README.md` **and** `TESTING.md` updated this phase
- [ ] Report in `docs/WORKFLOW.md` §5 format: changed files · exact owner test steps · PASS-criteria check per item · evidence links · known limits
- [ ] Status vocabulary only: `COMPLETE` · `COMPLETE_WITH_ACCEPTED_LIMITATIONS` · `BLOCKED` · `NEEDS_OWNER_DECISION`
- [ ] **STOP and wait for owner's PASS/FAIL.** FAIL → bugfix template (`CODEX-PROMPT.md` last block). Do not start, plan, or sketch-code the next phase.

## 10. Phase map — one line each (detail + PASS criteria: `PROJECT.md` §5)

Scope correction (owner, 2026-12-29): **iOS first — iPad primary,
iPhone compatible. Android secondary:** keep only while both build
cleanly; remove Android if it demonstrably blocks iOS (removal does
not fix the Intel host blocker — root cause is CPU arch). Phase
order in `PROJECT.md` is to be revised iOS-first pending approval;
until then treat Android Phase 2 / Android halves of 5/8 as deferred,
and Android evidence in `TESTING.md` as template sanity only that
never counts toward an iPad phase PASS.

| Phase | Core deliverable | Owner-device needed? |
|---|---|---|
| 0 Verify base | Versions recorded, both template apps launch | Simulator + iPad if available |
| 1 UI shell | Control bar, frame, lock logic, countdown, fake engine, state-machine tests | Touch/drag manual test |
| 2 Android recorder | MediaProjection, service, segments, pause PTS, crop export | Android device recording test |
| 3 iOS extension skeleton | Broadcast target, App Group, picker bridge, segment files | **iPad + Xcode GUI/provisioning by owner** |
| 4 iOS commands | Darwin-notification pause/resume/stop, timestamp continuity | iPad |
| 5 Crop-before-encode | GPU crop (Metal/GLES) before encoder, benchmarks | Android + iPad benchmarks |
| 6 Cut | Last-30s preview, IN/OUT edit list, no re-encode on cut | Recording duration tests |
| 7 Watermark | Image/text, drag + X%/Y%, GPU composite after crop | Visual QA on device |
| 8 Quality/audio/helpers | Quality ladder, audio, touch dot, recovery, guides… (**split before starting**) | Device permissions/interruption tests |
| 9 Library & polish | List/player/share/Photos, errors, a11y, dark/light | Fresh-install journey |
| 10 In-app mode (optional) | Offscreen app-content recording — **needs separate design if ever requested** | TBD |

## 11. Known open gaps — never silently "fix" outside an approved plan

- [ ] Gradle JDK deviation (observed Phase 0): system Temurin 17 present; daemon/project actually Zulu 21 (works, no Java 25 error). Owner to accept deviation or direct a Temurin-17-only setup at the Phase 0 gate
- [x] **RESOLVED via CI (local Intel still blocked):** Kotlin/Native 2.5 does not support `macos-x86_64` hosts — all iOS targets disabled on this Intel Mac. Owner decision 2026-12-29 — GitHub Actions ARM (`macos-15`) from a public repo (no physical ARM Mac available): runs 52427794396 + 52428866937 both **success** (iOS tests + Xcode build + simulator launch + screenshot artifact). Remaining: real-iPad verification deferred by owner decision 2026-12-29 (iPad available; signing path revisit before Phase 3), agent screenshot visual check NOT_RUN (artifact API 401; repo-screenshot automation run 52432305318 cancelled while queued, abandoned — owner visual PASS on run 52428866937 is the evidence). Evidence: `TESTING.md` log 2026-12-29
- [ ] CocoaPods not found on PATH (PROJECT.md says installed; template currently needs no Podfile) — install only with owner approval if a later phase needs pods
- [ ] `TEAM_ID` empty — blocks Phase 3 provisioning until owner sets Apple team
- [x] Phase 1 owner PASS (2026-12-29); Phase 2 signing decision = **free** (owner): Personal Team only for now — App Groups capability commonly fails on free profiles, so Phase 2 is split 2A free skeleton/CI-simulator, 2B real-iPad/App Group requires paid ADP later
- [ ] Phase 8 spec gap: `CODEX-PROMPT.md` cites "PROJECT.md 3.6–3.7," but PROJECT.md defines only §3.1–3.4 — Phase 8 item list must be owner-approved (and split) from the `PROJECT.md` Phase 8 summary before planning it
- [ ] Doc inconsistency: `PROJECT.md` §2 calls the in-app mode "Phase 8 optional"; §5 defines it as Phase 10 — treat Phase 10 as correct, flag for doc cleanup at a gate
- [ ] No git repo at baseline (2026-12-29) — recommend owner-approved `git init` before Phase 1 code so diffs/rollback exist
- [x] `README.md` updated in Phase 0 (2026-12-29) with observed versions, run instructions, and the Intel/Kotlin-Native blocker

## 12. End-of-session memory update

- [ ] `TESTING.md` evidence log + §1 baseline reflect everything observed this session (no memory-only facts left unrecorded)
- [ ] Phase state unambiguous for the next session: current phase, last verdict, blockers, exact next prompt block from `CODEX-PROMPT.md`
- [ ] Any new gap/lesson discovered → added to §11 (or the relevant section) **in the phase report for owner approval**, not silently edited into rules
- [ ] Final message states hat, what changed, evidence labels, and the stop point
