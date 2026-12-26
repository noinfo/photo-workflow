# 14 — AI-Agent Development

Status: Draft v0.6 · 2026-12-26

This project is written mostly by AI agents. That is a legitimate way to build software, but it fails in predictable ways: agents invent APIs, overfit tests, duplicate utilities, skip error handling, make enormous diffs, or confidently “fix” the wrong layer. This document is the operating manual that keeps the repo legible and the output trustworthy.

It is tool-agnostic. The current setup is Claude Code (limited usage) plus a local Qwen4 model (limited context); the rules matter more than the brand. Start with one agent at a time, measure the human loop, and add worktrees only when the readiness checklist says they are worth it.

---

## 1. Operating model

| Role | Who | Owns |
|---|---|---|
| Product owner / photographer | You | What “good” looks like, priorities, real-event testing, color/UX judgment, App Store decision |
| Orchestrator | You + the agent tool | Splitting work, supplying context, sequencing, reviewing summaries |
| Coding agents | AI | Implementation, tests, refactors, docs within a task |
| Review agent | AI (separate context) | Diff review, test review, architecture/consistency check |
| Human reviewer | You (or a developer friend) | Merge approval, device testing, risky changes, final call |
| Device lab | You | iPhone 16 Pro, iPad Pro 12.9" M1, card reader, printers |

The human is not a typist. The human is the editor-in-chief and the test lab.

**Minimum setup:** a Mac with Xcode 26+ (match the installed SDK), the paid Apple developer account, both devices, a USB-C SD card reader, and access to App Store Connect/TestFlight. If you do not have a Mac, solve that before starting; the agent loop cannot install/sign iOS builds without one (a cloud Mac/CI can help, but you still need a way to run device builds).

### 1.1 Current toolchain (as of 2026-12-22)

| Tool | Use it for | Avoid | Constraint |
|---|---|---|---|
| **Claude Code** (paid) | Multi-file reasoning, architecture, hard debugging (Core Image/PhotoKit/signing), diff review, task-brief writing | Boilerplate, repetitive test generation, re-reading the whole repo | Limited usage; reserve it for work that needs judgment |
| **Local Qwen4** | One-module tasks, tests, docs, simple refactors, offline/private experiments | Cross-module architecture, color science, Apple API guesses, large-context tasks | Limited context window; keep the file set small and verify compile/tests |
| **Other open-weight models** | Experiments, test suggestions, doc drafts, fallback | Final code without tests/review; anything with credentials | Quality/context vary; treat output as a draft |

The contract is tool-agnostic, but the routing is not. Use the cheapest capable model for the task, and escalate when the task crosses a module boundary or needs Apple-specific judgment.

### 1.2 Model routing rules

1. **Start with Claude** for architecture, task decomposition, and any change spanning more than one module.
2. **Use local Qwen4** for a single file or a single behavior with a clear test: “add table-driven tests for PairingEngine”, “rename this type”, “write the changelog from this diff”.
3. **Escalate after two failed loops.** If the local model cannot compile/test a small task in two attempts, stop and move it to Claude or do it yourself.
4. **Reserve Claude for review/debugging.** Do not burn paid usage on boilerplate that a local model can do with tests.
5. **Never let a model judge color.** Match quality is a golden-set ΔE plus your eyes on the device.
6. **Keep context small.** Send the task brief, the relevant plan section, the file list, and short snippets—not the whole repo. Aim to stay under half the model’s context window.
7. **Write down what worked.** Put durable rules in `AGENTS.md`, not in a prompt you will forget.
8. **No secrets.** Never paste App Store Connect keys, passwords, or certificates into a local or hosted model.

### 1.3 Review capacity is unknown; calibrate it

You do not yet know your sustainable review/device-testing hours. Do not pretend otherwise. For the first two weeks of real work, log:

- minutes writing the task brief,
- minutes reviewing the diff,
- minutes running/installing on devices,
- minutes on color/UX judgment,
- minutes of rework caused by the agent.

Then compute your actual human hours per week and per task. Reforecast the roadmap at the Phase 0/1 gate with those numbers. Until then, the calendar is a range, not a commitment.

**Minimum viable cadence:** about 3 × 30 minutes of diff review per week plus one 2-hour device session per week. If you cannot sustain that, cut scope (Files-only ingest, iPad-first, JPEG-share-first) or bring in a contractor; do not assume the agents will cover the gap.

### What agents are good at here

- Implementing well-specified modules (pairing, resizing, metadata, SQLite repositories).
- Writing tests from acceptance criteria.
- Refactoring with a clear target and a test suite.
- Generating boilerplate UI, settings screens, and diagnostics.
- Porting a known algorithm (LUTzy) when the source is available.
- Writing docs and changelogs from a diff.

### What agents are bad at here

- Judging whether skin tones look right.
- Deciding what “intuitive” means without a real device.
- Knowing that a Sony JPEG has DRO/local tone mapping that a LUT cannot reproduce.
- Debugging a card reader that unmounts only under load.
- Making product trade-offs (what to cut).
- Resisting the urge to build a full Lightroom.
- Recognizing when the plan is wrong.

Those are your jobs. The plan is designed to make them explicit.

---

## 2. The repo contract: `AGENTS.md`

The repo root must have an `AGENTS.md` that every agent reads first. It is not a vague style guide; it is the build contract.

It must contain:

1. **Project one-liner and current phase.**
2. **Build command** (scheme, destination, derived data path).
3. **Test commands** (unit, integration, UI, snapshot; how to run one test).
4. **Lint/format commands** (if any).
5. **Module map** (what lives where; dependency rules).
6. **Data model and migration rules.**
7. **Color/render rules** (linear vs encoded, LUT spaces, no double gamma).
8. **Concurrency rules** (no main-thread I/O, actors, cancellation).
9. **UI rules** (SwiftUI patterns, accessibility, design tokens).
10. **Device/test constraints** (iPhone 16 Pro, iPad Pro M1; simulator is not enough for color/perf).
11. **“Do not” list** (see §7).
12. **Definition of done** (see §6).
13. **Where the plan lives** (root `README.md`, then the relevant doc in `plan/`).
14. **How to update the plan** (decision log entry, not silent edits).
15. **Coding style: the `ponytail` skill** (default level: full). Include the distilled rules inline so a local model without skill loading still follows them; name the skill for agents that can load it.

### Example skeleton

```markdown
# AGENTS.md

## Project
Pocket Darkroom: Sony RAW+JPEG match + share workflow. Current phase: 1 (ingest).

## Build
xcodebuild -project app/PocketDarkroom.xcodeproj -scheme PocketDarkroom \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' build

## Test
xcodebuild test -project app/PocketDarkroom.xcodeproj -scheme PocketDarkroom \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
# One test:
xcodebuild test ... -only-testing:PocketDarkroomTests/PairingTests

## Modules
- Core: models, SQLite/GRDB, files, logging. No Core Image, no SwiftUI.
- Ingest: import sources, pairing, verified copy, resume. No rendering.
- Imaging: CIRAWFilter, LUT fit/apply, color math. No UI.
- Editor: edit stack, preview/full render. Calls Imaging.
- Export: presets, resize, watermark, metadata, outbox.
- Print: Selphy/zine layouts and PDF.
- UI: SwiftUI screens; thin.

## Rules
- No new dependencies without a plan decision.
- No private APIs.
- No main-thread file I/O or Core Image rendering.
- Every DB change has a migration + migration test.
- Every P0 behavior has an acceptance test.
- Never modify or delete source photos.
- Never claim success without command output.

## Coding style — ponytail (full)
- Follow the `ponytail` skill for every coding task. Default level: full.
- Smallest complete change: no unrequested features, options, abstractions, wrappers, or dependencies.
- Use what the codebase/platform already has; deletion beats addition.
- Finish every caller, test, fixture, and config the change touches.
- Non-trivial logic gets one small test or assert-based self-check; see it fail against a deliberately broken copy before calling it green.
- Never cut validation, data-loss error handling, security, accessibility, or hardware calibration.
- Reply with what you skipped or did not check, and any risk.

## Definition of done
- Tests pass; output pasted in the task summary.
- Acceptance criteria met.
- Error/empty/offline states handled.
- Accessibility labels present.
- Performance budget checked or noted.
- Plan docs updated if behavior changed.
```

Keep it short enough that an agent can load it every time. Put deep details in `plan/` and link.

### 2.1 Ponytail is the default coding style

The `ponytail` skill is a lazy-senior-dev discipline: solve the whole problem with the smallest complete change, then report what you skipped and the risk. It exists because agents default to overbuilding — extra abstractions, options, dependencies, and “for later” code that nobody asked for.

Use it as follows:

- **Default level: full.** Build what the task needs, including the callers/tests/fixtures it breaks; no speculative extras.
- **Ultra** only when the request itself is vague or potentially over-scoped; use it to push back before building.
- **Lite** only when the user explicitly asks to see a smaller option first.
- **The AGENTS.md must contain the distilled rules inline**, not just the word “ponytail”. Local Qwen4 may not be able to load a skill; Claude Code can. Both must follow the same rules.
- **Ponytail does not replace verification.** It explicitly requires a test/self-check for non-trivial logic and forbids cutting validation, error handling, security, accessibility, or hardware calibration. That is compatible with this project's definition of done.

The goal is not “write less code” for its own sake. It is “write only the code the task needs, and prove it works.”

---

## 3. The task contract

Every agent task should be a small, self-contained brief. A good task fits in one screen and produces one reviewable diff.

### Template

```markdown
## Goal
One sentence: what user-visible or testable outcome?

## Context
- Plan doc / requirement IDs:
- Current behavior:
- Relevant files/modules:
- Devices/OS:

## Constraints
- Do not touch:
- Dependencies: none / approved:
- Performance:
- Accessibility:
- Data migration: yes/no

## Style
- ponytail (full): smallest complete change; no speculative extras; test/self-check non-trivial logic.

## Acceptance criteria
- [ ] Testable statement 1
- [ ] Testable statement 2
- [ ] Error case:
- [ ] Empty/offline case:

## Verification
- Commands to run:
- Expected output:
- Device check (if needed):

## Non-goals
- Explicitly not in this task.

## Deliverable
- Diff + tests + short summary + command output.
- What you skipped or did not check, and any risk.
```

### Bad task vs good task

**Bad:** “Build the editor.”

**Good:** “Implement `ExposureAdjustment` in the render pipeline: add a Float exposure value to `Edit`, apply it in linear light before the match LUT, add a slider in the Light panel (range −3…+3, step 0.05), persist it, and add unit tests for +0, +1, −1 EV on a synthetic 18% gray image. Do not change the LUT fit. Acceptance: preview updates under 50 ms; force-quit restores the value; VoiceOver announces ‘Exposure, plus 0.3 EV’.”

The good task names the module, the order of operations, the test, the UI, the persistence, and the performance budget. That is what an agent needs.

---

## 4. Work decomposition

### Vertical slices

Each slice should cross the stack just enough to be testable:

- model field → repository → render → UI control → test.
- import scanner → pairing → DB insert → grid tile → test.
- export preset → render → file write → verification → share sheet → test.

Avoid horizontal slices like “write all the models” or “build all the UI.” They create large unreviewable diffs and hide integration bugs.

### Size

- Target: one agent task ≤ ~400 changed lines, excluding generated fixtures and tests.
- If a task needs more, split it.
- If a task touches more than two modules, it is probably a design task, not an implementation task.

### Ownership

Assign one module per agent where possible:

- Agent A: `Ingest`
- Agent B: `Imaging/LUT`
- Agent C: `Editor` UI
- Agent D: `Export`
- Agent E: tests/CI/review

Do not let two agents edit the same files concurrently. Use a merge queue and a human integrator.

### Sequencing

The dependency order is:

```
Core models/DB → Ingest → Match engine → Editor → Export/Share → Print
```

UI can be prototyped against fake data in parallel, but do not merge UI that depends on an unstable model.

---

## 5. Parallelization without chaos

If you run multiple agents:

- Use one git worktree/branch per task.
- Give each agent a disjoint file set.
- Merge in dependency order, not completion order.
- Run the full test suite after each merge.
- Keep a human-owned integration branch; agents do not merge to `main`.
- Use a review agent on the diff before the human sees it.
- If two agents need the same file, serialize them.

Agents are fast; merge conflicts and duplicated abstractions are the real cost. Optimize for clean integration, not maximum parallelism.

### 5.1 Readiness checklist before using worktrees

Do not parallelize because it sounds efficient. Parallelize only when all of these are true:

- [ ] The single-agent loop is stable: task brief → tested diff → human review, with low rework.
- [ ] CI is green and runs the full suite on every branch.
- [ ] `AGENTS.md` and the task template are in use.
- [ ] Module boundaries are enforced; each task has a disjoint file set.
- [ ] A merge queue/integration branch exists; agents do not merge to `main`.
- [ ] You have enough review time to handle multiple diffs per week.
- [ ] You have a way to run device builds for each merged change.

Start with **two agents maximum** on genuinely independent modules. Measure integration time and rework. If parallel work creates more review work than it saves, stop. Worktrees are an optimization, not a phase.

---

## 6. Verification and definition of done

An agent’s “done” is not a claim. It is evidence.

### Required evidence

- The exact commands run.
- The test output (pass/fail counts).
- A screenshot or screen recording for UI changes.
- A sample export for color/render changes (or a golden-image diff).
- A note on what was not tested.

### Definition of done

- [ ] Acceptance criteria met.
- [ ] Unit/integration tests added or updated.
- [ ] Full test suite passes locally/CI.
- [ ] Error, empty, offline, and permission states handled.
- [ ] Accessibility labels/hints for new controls.
- [ ] Performance budget checked (or a measured note if not).
- [ ] No new warnings/errors in the build.
- [ ] No secrets, private APIs, or unapproved dependencies.
- [ ] Plan/decision docs updated if behavior or scope changed.
- [ ] Diff is reviewable (not a 2,000-line surprise).

### Human verification

- Run on iPhone 16 Pro and iPad Pro M1.
- Test with a real card and a real RAW+JPEG pair.
- Judge color/UX on the device, not the simulator.
- For print, print and fold; do not trust the preview.

---

## 7. Guardrails

### Hard “do not”

- Do not modify or delete files on the SD card or in Photos.
- Do not add a third-party dependency without a decision entry.
- Do not use private APIs.
- Do not put secrets, API keys, or Apple credentials in the repo or in prompts.
- Do not change the database schema without a migration and a migration test.
- Do not change the render order without a golden-image test and a plan note.
- Do not silently change a requirement, threshold, or plan decision.
- Do not use force unwraps/try! in async or file paths where failure is possible.
- Do not perform file I/O or Core Image rendering on the main thread.
- Do not claim “done” without command output.
- Do not generate a whole feature in one giant diff.
- Do not invent Apple/Sony APIs; check the docs or ask.
- Do not bundle third-party recipes, presets, fonts, or sample images without a license.

### Soft “ask first”

- New UI patterns or navigation changes.
- New dependencies.
- Any change to the LUT fit algorithm.
- Any change to export metadata policy.
- Any change to the DB schema.
- Any change that touches App Store/privacy.
- Any performance trade-off that lowers preview quality.

### Allowed without asking

- Adding tests.
- Fixing a compiler warning in touched code.
- Extracting a small helper within the same module (with tests).
- Improving error messages.
- Updating docs to match implemented behavior.

---

## 8. Human-in-the-loop checkpoints

| Checkpoint | Human action | Frequency |
|---|---|---|
| Task brief approval | Read the goal/acceptance; cut scope if needed | Every task |
| Diff review | Skim for architecture, error handling, tests; reject giant diffs | Every merge |
| Device build | Install and use the flow on iPhone/iPad | Weekly or every phase |
| Color review | Compare matched RAW to JPEG at fit/100%; judge skin/sky | Every match-engine change |
| UX review | Use it for a real selection/share; note friction | Every UI phase |
| Print review | Print/fold; measure; judge color | Every print change |
| Plan review | Check decisions/risks/roadmap after a phase | Phase gate |

If you skip the device/color checkpoints, the agents will optimize for tests and screenshots, and the product will drift away from the photographs.

---

## 9. Prompt patterns for this project

### Routing examples

- **Local Qwen4:** “Add table-driven tests for `PairingEngine`; do not change production code. Run the tests and paste output.”
- **Claude Code:** “Debug why the RAW preview is blank on iPhone 16 Pro. Read `AGENTS.md`, `plan/04-raw-look-pipeline.md` §4, and `Imaging/RawDecoder.swift`. Propose the smallest fix with a failing test.”
- **Open-weight model:** “Draft a changelog from this diff and list user-visible changes; do not edit code.”

### Ingest task

```
Read AGENTS.md and plan/05-import-transfer-storage.md §4.
Implement folder pairing for Sony basenames (DSC01234.ARW + DSC01234.JPG),
case-insensitive, same camera, capture times within 2 seconds.
Return a PairingResult with exact/ambiguous/unpaired. Never pair on time alone.
Do not touch PhotoKit. Add unit tests for exact, case, timestamp, ambiguous,
different camera, and duplicate cases. Run the PairingTests and paste output.
```

### Match task

```
Read plan/04-raw-look-pipeline.md §4 and the LUTzy extractor source.
Port the neutral CIRAWFilter decode + 33³ bin/fill fit into Imaging/LutFit.
Do not change the apply order. Add a synthetic test where the JPEG is a known
gamma shift; assert mean ΔE00 < 1. Add a cancellation test. Provide the
fit time on the simulator and a note on device testing needed.
```

### UI task

```
Read plan/06-editing-ux.md §3.4 and the design tokens.
Build the Light panel with six sliders bound to Edit. No new dependencies.
Use the existing SliderStyle. Add VoiceOver labels and values. Add a snapshot
test for iPhone 16 Pro and iPad Pro 12.9. Do not change the render pipeline.
```

### Bug fix

```
Reproduce first. Write a failing test that captures the bug. Then fix the
smallest layer that explains it. Do not refactor unrelated code. Paste the
failing and passing output. If the bug is in a dependency/OS, document it and
propose a workaround instead of guessing.
```

### Review task

```
Review this diff against AGENTS.md and the relevant plan doc. Check:
architecture boundaries, error handling, cancellation, main-thread I/O,
DB migration, test quality, accessibility, and unapproved dependencies.
List blocking issues first. Do not rewrite the code; produce a review.
```

---

## 10. CI and the device loop

### CI (every change)

- Build for iPhone and iPad.
- Unit + integration tests.
- Snapshot tests (tolerance-based).
- Golden-image/ΔE regression for the match engine.
- Migration test from the previous schema.
- Static checks: warnings, secrets, dependency diff.

### TestFlight/Ad Hoc (weekly or phase)

- Archive, upload, install on both devices.
- Run the critical path: import → pair → match → edit → share.
- Test one real card and one real event selection.
- Record build number, device, iOS, and notes.

### Device lab

- iPhone 16 Pro (primary capture/share; USB-C card reader).
- iPad Pro 12.9" M1 (primary editing; USB-C/Thunderbolt reader).
- Selphy CP1500 and A4 printer when printing starts.
- A real SD card with both cameras’ files; a second card for error tests.

Simulator is fine for layout and logic; it is not fine for RAW decode performance, color, card readers, iCloud, or printing.

---

## 11. Security and secrets

- No Apple ID passwords, App Store Connect keys, or signing certificates in prompts or the repo.
- Use CI secrets/environment variables for `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY`.
- If an agent needs a credential to run a command, stop and have the human run it.
- Review any agent-generated script that deletes files, changes signing, or uploads a build.
- Keep the app’s network surface at zero in the MVP. The later local gallery needs a security review.

---

## 12. Metrics that actually matter

- **CI pass rate** on first try (low means vague tasks or flaky tests).
- **Rework rate** (how often a merged task is reopened).
- **Regression count** per phase (especially color/DB).
- **Diff size** (large diffs correlate with hidden risk).
- **Device-test cadence** (weekly is the minimum for UI/render changes).
- **Time from task to verified device build** (the real cycle time).
- **Human review minutes per task** (the schedule input).
- **Context/usage pressure** (how often a task fails because the model ran out of context or quota).
- **Golden-set ΔE drift** (the match engine’s health).
- **Crash-free sessions** in personal use.

Do not optimize for lines of code or number of agent tasks. Optimize for verified, small, reversible changes.

---

## 13. Common failure modes and fixes

| Failure | Symptom | Fix |
|---|---|---|
| Agent invents an API | Code does not compile; confident explanation | Require doc links/compile output; pin SDK; ask for a minimal repro |
| Test overfitting | Tests pass, real photo fails | Add golden-image/device tests; hold out data; human visual review |
| Giant diff | 2,000 lines, many modules | Reject; split by vertical slice; require a plan |
| Duplicate utilities | Three resize helpers | Architecture review; centralize in Imaging/Export |
| Skipped error handling | Happy path only | Acceptance criteria must include error/empty/offline |
| Main-thread I/O | UI hitch during import | Signpost tests; code review; static rule |
| DB migration surprise | Crash after update | Migration test from every prior schema; backup |
| Color drift | Match looks different after “cleanup” | Golden-image regression; render-order lock |
| Scope creep | “While I was there…” | Non-goals in every task; reject unrelated changes |
| Plan drift | Docs say X, code does Y | Update the source doc + decision log in the same PR |
| Secret leak | Key in a prompt/log | Rotate; remove; CI secret scan; never paste credentials |
| Context overflow | Local model forgets constraints or edits the wrong file | Smaller task, explicit file list, summarize prior attempts, escalate to Claude |
| Paid quota exhausted | Work stops mid-task; rushed prompts | Reserve Claude for hard reasoning; use local model for tests/docs; batch prompts |
| Premature parallelism | Merge conflicts, duplicate helpers, review backlog | Use the §5.1 readiness checklist; start with two agents max |

---

## 14. App Store later (not now)

If you decide to release:

- Add onboarding, privacy policy, support URL, screenshots, and review notes.
- Broaden the device matrix (older iPhone/iPad) or state the minimum clearly.
- Run a separate security/privacy review (photo access, local network if gallery, diagnostics).
- Budget 4–8 weeks of human time; agents can draft, but you submit and support.
- Do not let App Store prep leak into the MVP. The personal build must earn the release first.

---

## 15. First agent backlog

These are sized for early agent work, in dependency order. Each needs its own task brief.

1. **Repo skeleton + `AGENTS.md` + CI** — build, test, one placeholder test, TestFlight later.
2. **Core models + SQLite schema + migrations** — Project, Asset, Pair, Edit; migration test.
3. **Folder source + pairing** — list/fetch contract; exact/case/time/ambiguous/late partner; unit tests.
4. **Verified copy + resume** — JPEGs first; per-file records; pause/resume; no duplicates; integration test.
   Then the connected-device source, once the ingest spike has proven it.
5. **Thumbnail/proxy generation** — 256 px/2048 px; memory-bounded; cache.
6. **Neutral RAW decode wrapper** — `CIRAWFilter`, pinned decoder, draft preview; unit test on a fixture.
7. **LUT fit (port LUTzy)** — bin/fill 33³; synthetic gamma/matrix tests; timing.
8. **LUT apply + match strength** — `CIColorCube`, encoded-space blend; snapshot.
9. **Edit model + exposure/WB render** — linear light; persistence; undo.
10. **Editor shell** — canvas, filmstrip, before/after; fake data first.
11. **Export preset + resize + sRGB** — longest edge; verification; tests.
12. **Watermark + metadata policy** — text, GPS strip, copyright; tests.
13. **Outbox + share sheet** — persistent jobs; retry; UI test.
14. **Device build + real card test** — the first end-to-end personal build.

Do not start with the zine or the local gallery. Earn the core loop first.

---

## 16. The one rule

If an agent cannot prove it with a test, a device build, or a real photo, it is not done. The plan is the spec; the device is the judge; the photographs are the product.
