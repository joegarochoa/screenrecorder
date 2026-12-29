# WORKFLOW.md — ScreenRecorder

Minimal single-agent workflow, adapted from AI-STARTER-KIT
(`03_PROJECT_BUILDER…`, `07_AUTONOMOUS_WORKFLOW…`, `08_QUALITY_GATES…`)
and trimmed to what this project needs. Roles: see `../AGENTS.md` §1.
Product phases and PASS criteria: `../PROJECT.md` §5 (Phases 0–10).

Environment-isolation/bootstrap files from the starter kit are
intentionally **not** used here: that setup is a one-time, separate
OpenCode environment, not part of this repository.

## 1. The loop (every phase)

1. **Architect:** work `docs/CHECKLIST.md` §0–§5 first (session-start
   memory gate), then read `PROJECT.md` phase + `CODEX-PROMPT.md` prompt.
   Inspect the actual repo (code, tests, git status if present).
   State: scope, files that will change, dependencies/risks,
   test plan (exact commands/devices), open questions.
2. **STOP — owner approves the plan** (or corrects it). No coding yet.
3. **Worker:** implement only the approved plan, smallest change.
   Follow the iOS constraints in `PROJECT.md` §2. Add/update tests.
4. **Verify:** run the phase's commands from §3 below; record each
   run in `TESTING.md` with its real result label.
5. **Self-review (Worker, gate checklist §2):** check the final
   diff/file list, edge cases, secrets, missing tests. Findings are
   fixed or reported — never silently dropped. The Worker does not
   mark its own phase PASS.
6. **Report:** changed files · how the owner tests it · PASS-criteria
   check per item · known limits · evidence links. Then **STOP**.
7. **Owner verdict:** PASS → next phase may be planned.
   FAIL → bugfix loop (§4). Nothing advances on an agent claim alone.

## 2. Quality gates (adapted; mark N/A with a reason, never skip silently)

| Gate | Check for this project |
|---|---|
| 1 Requirements | Phase + acceptance criteria from `PROJECT.md` identified; scope/exclusions clear |
| 2 Architecture | Change sits in the right source set (`commonMain` / `androidMain` / `iosMain` / Swift in `iosApp`); expect/actual boundary respected |
| 3 Implementation | Conventions followed; input validation + error handling; no secrets in logs; permissions enforced by the OS flow, never bypassed |
| 4 Automated tests | Commands in §3 run; exit status recorded in `TESTING.md` |
| 5 Review | Self-review of the diff: correctness, edge cases, maintainability, missing tests (owner is final approver) |
| 6 Security | Auth/signing/secrets, permission strings, dependency licenses, data exposure — as relevant to the phase |
| 7 Documentation | `README.md` + `TESTING.md` updated; decisions recorded here or in `PROJECT.md` |
| 8 Integration | Full relevant build + test run passes; no regressions in earlier phases |

Not applicable here by design (record as such, with reason):
database/server/migration gates, web responsive/a11y gates —
this is an on-device Android + iOS app with no backend.

## 3. Commands (run from project root, owner or Worker as approved)

```bash
./gradlew :androidApp:assembleDebug        # Android build
./gradlew :shared:testAndroidHostTest      # shared logic, Android host
./gradlew :shared:iosSimulatorArm64Test    # shared logic, iOS simulator
```

- iOS app: open `iosApp/` in Xcode and run on simulator or device.
- Broadcast Extension / ReplayKit behavior (Phase 3+): **real iPad
  required**; simulator failure there is expected, not a PASS or FAIL
  of the extension itself. Record device + iOS version in `TESTING.md`.
- Use only the project's real tools above; never invent commands.
  If a run cannot execute, label it `BLOCKED` with the reason.

## 4. Failure handling

1. Reproduce first; explain the root cause in plain language.
2. Fix only the failure — no opportunistic refactors of other phases.
3. Re-run the failing check plus the §2 gates it touches.
4. After 3 unsuccessful repair cycles on the same failure, stop and
   escalate to the owner with the evidence/logs collected.

## 5. Phase report (Worker, at every gate)

```
Phase:                 _        Verdict requested: PASS / FAIL
Changed files:         _
Tested (evidence):     _        (command, device, result — see TESTING.md)
PASS criteria check:   _        (per item, from PROJECT.md)
Known limits:          _
Docs updated:          README.md / TESTING.md (yes/no)
```

Final phase statuses use the gate vocabulary only:
`COMPLETE` · `COMPLETE_WITH_ACCEPTED_LIMITATIONS` · `BLOCKED` ·
`NEEDS_OWNER_DECISION`.
