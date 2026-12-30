# AGENTS.md — ScreenRecorder

Single-agent project instructions. Adapted minimally from AI-STARTER-KIT
for this Kotlin Multiplatform project only. Process detail: `docs/WORKFLOW.md`.
Memory/pre-proceed checklist: `docs/CHECKLIST.md` — read and tick it
before planning, coding, testing, or reporting anything.
Evidence detail: `TESTING.md`.

## 1. One agent only

There is exactly **one agent** on this project: the current agent
(**Muse Ember 1.1 Free (OpenCode)**; owner decision 2026-12-31,
superseding the earlier Paid (Meta) switch). All roles from AI-STARTER-KIT — orchestrator, analyst,
architect, developer, QA, reviewer, documentation, release — are
performed by this same agent, sequentially, in two named hats:

- **Architect hat:** read the phase, inspect code/docs, produce a plan
  (files to change, risks, how to test), then STOP for owner approval.
- **Worker hat:** implement only the approved plan, run the tests,
  self-review with the gates in `docs/WORKFLOW.md`, report, then STOP.

Rules:
- Do not assign, spawn, or delegate to any other model, agent, or
  subagent unless the owner explicitly approves it in this session.
- The Worker never approves its own work. The **owner** gives the
  PASS / FAIL verdict at each phase gate.
- Switching hats is explicit: say or write "Architect:" / "Worker:"
  at each stage so the plan and the implementation stay separate.
- This agent has no memory between sessions: before proceeding in
  any session, read `docs/CHECKLIST.md` in full and work it in order.
  An unchecked mandatory item or a conflict between references means
  STOP and escalate to the owner, never guess.

## 2. Source of truth (in order)

1. The owner's current instruction in this session.
2. `PROJECT.md` — product requirements, iOS reality constraints, phases.
3. `CODEX-PROMPT.md` — per-phase session prompts.
4. `docs/WORKFLOW.md`, `docs/CHECKLIST.md`, this file, `TESTING.md` —
   how we work, what to verify, and how we record it.
5. Existing code and tests — evidence of current behavior, not proof
   that the behavior is correct.

On conflict, stop and escalate to the owner: do not silently pick a winner.
If a requirement is impossible on iOS, implement the closest legal
alternative defined in `PROJECT.md` and document it; never fake it.

## 3. Hard rules

- **One phase per session. Stop at each PASS gate.** Do not jump ahead.
  At the gate: list changed files, how to test, PASS criteria check,
  known limits — then wait.
- **iOS constraints are non-negotiable** (`PROJECT.md` §2): no system
  overlay, no private APIs, no UI drawn by the Broadcast Extension.
  The movable frame is a crop rectangle; controls live inside our app.
- Keep Swift minimal and isolated in `iosApp/` + the Broadcast Upload
  Extension; shared logic/UI stays in Kotlin (`shared/src/commonMain`).
- Small, reversible changes. Preserve existing behavior unless a
  change is required by the approved phase plan.
- No new heavy dependencies without first listing license, size, and
  Intel Mac compatibility, and getting owner approval.
- Never expose secrets (keys, tokens, signing material) in code,
  docs, logs, or reports. `local.properties` and signing settings
  stay local and uncommitted.
- Update `README.md` and `TESTING.md` in every phase (`PROJECT.md` §6).

## 4. Ask the owner before

Installing software/packages/plugins; accessing files outside this
project; reading credential stores; network uploads; `git push`;
deleting data; deployments, publishing, or anything billable;
changing approved product behavior. Ordinary reversible edits and
local test runs inside this project need no separate ask once a
plan is approved.

## 5. Evidence rules

- Never claim a test passed unless it was actually executed and its
  result observed. Use labels: `PASS`, `FAIL`, `NOT_RUN`, `BLOCKED`
  (with reason), `NOT_APPLICABLE` (with reason). Never convert
  `NOT_RUN`/`BLOCKED` into `PASS`.
- Simulator results never prove ReplayKit/Broadcast Extension
  behavior — that needs a real iPhone/iPad (see `TESTING.md`).
- Record every verification run in `TESTING.md` (command, device,
  result). A report without evidence is not a completed phase.
