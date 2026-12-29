# Pocket Darkroom

**Working title.** A Sony-first iPhone/iPad workflow for RAW+JPEG film looks, fast event sharing, and small prints.

- Status: Draft v0.6
- Date: 2026-12-26
- This repo: planning only for now. Code will live under `app/` later.
- Working name: "Pocket Darkroom" is a placeholder. Trademark/App Store name check is pending.
- Project shape: personal-first; optional App Store release later.
- Build model: AI agents write most of the code; you direct, review, test on devices, and judge the photos. Start with one agent at a time; parallel worktrees are a later optimization, not a starting assumption.

---

## Read this first

1. The camera's JPEG is the reference. It already contains the film look. The app's core job is to make the RAW look like that JPEG, per image, then let you edit from there. We are not rebuilding Lightroom.
2. Sony's phone app cannot send RAW from these cameras: Imaging Edge Mobile converts RAW to JPEG. Version 1 therefore imports by USB cable or card reader and copies everything to the device, JPEGs first. Wireless JPEG import comes later, and the design leaves room for it.
3. The highest-risk technical claim is the RAW-to-JPEG match. It is feasible: a proven open-source macOS implementation (LUTzy, MIT) already derives a 3D LUT from a RAW+JPEG pair using Core Image's `CIRAWFilter`. We will port and validate that approach on iOS before building the rest.
4. The MVP is deliberately narrow: import and pair, one-tap match, basic RAW edits, and an event-share preset with resize/watermark. Printing, sync, and a local web gallery come later.
5. "Reliable" means edits are never lost, imports resume, exports are verified, and originals are never modified. Reliability is a feature with tests, not a slogan.
6. The code is written mostly by AI agents. That works only if the repo is agent-legible: small modules, explicit specs, deterministic build/test commands, fixtures, and a human who reviews diffs and tests on real devices. The repo-root `AGENTS.md` includes the `ponytail` skill rules — smallest complete change, no speculative extras, prove it with a test. See [14-ai-agent-development.md](plan/14-ai-agent-development.md).

---

## The plan in one page

### The problem

You shoot RAW+JPEG with Sony cameras. The JPEG has the film recipe look; the RAW has the headroom. Getting both onto an iPhone/iPad is awkward, matching the RAW to the JPEG is manual, basic RAW editing is fragmented across apps, and sharing a small set of event photos takes too many steps.

### The bet

Use each camera JPEG as a per-image color/tone reference:

```
neutral RAW render  ──►  derived color transform  ──►  matched RAW
        ▲                        ▲
        │                        │
   CIRAWFilter              camera JPEG
```

The transform is fitted from the actual pair, so it handles auto white balance, exposure, and the specific recipe without guessing camera settings. The user can then adjust the matched RAW normally.

### The product

A native iPhone/iPad app that does five things well:

1. **Ingest** a shoot from the camera by cable or from a card reader, pairing RAW+JPEG automatically.
2. **Match** each RAW to its JPEG in one tap, or match a whole shoot in a batch.
3. **Edit** the matched RAW with a small, intuitive set of controls.
4. **Share** a selection quickly: longest-edge resize, watermark, GPS stripping, AirDrop/Messages/Files/Shared Album.
5. **Print** later: Canon Selphy 4x6, and an 8-page A4 zine from one sheet.

### The build

- Native SwiftUI app, iPhone + iPad, iOS 26+.
- Reference hardware: iPhone 16 Pro and iPad Pro 12.9" (M1). Optimize for these first; broaden support only if the App Store release happens.
- Core Image + Metal for RAW decode, LUT application, and adjustments.
- `CIRAWFilter` for Sony ARW; Apple's RAW support covers the A6000, A6400/A6400A, RX100 VII, and RX100 VII A.
- SQLite built into iOS as the system of record; files for LUTs and proxies.
- Port the MIT-licensed LUTzy reverse-LUT extractor for the MVP; improve the fit later.
- No cloud dependency, no analytics by default, no account required.
- Agent-first implementation: vertical slices, tests as the contract, CI on every change, human review before merge. Current stack: Claude Code (paid, limited usage) for hard reasoning/review; local Qwen4 (limited context) for small, well-scoped tasks; open-weight models as fallback/experiments. See [14-ai-agent-development.md](plan/14-ai-agent-development.md).
- `AGENTS.md` includes the `ponytail` skill rules (default level: full): the smallest complete change, no unrequested abstractions/options/dependencies, and a test/self-check for non-trivial logic.
- Schedule is provisional until you measure your actual review/device-testing hours. The roadmap gives ranges, not a promised date.
- TestFlight/Ad Hoc for personal use; App Store or unlisted distribution only if you decide to release later.

### The MVP

- Import from the camera by USB cable or from a card reader; everything is copied to the device, JPEGs first.
- Minimal first-run permissions/import guidance (not marketing onboarding).
- Pair RAW+JPEG; show paired/unpaired states.
- One-tap and batch match; match strength; quality indicator.
- Basic edits: exposure, WB, highlights/shadows/whites/blacks, contrast, saturation, crop/rotate/straighten/flip with rule-of-thirds and Fibonacci-spiral guides.
- Non-destructive edits, autosave, undo/redo.
- Export full-resolution JPEG/HEIF.
- Project backup/export bundle (edits + LUTs + thumbnails; originals optional).
- Event share preset: 2048px long edge, JPEG, watermark optional, GPS stripped, share sheet.
- Persistent outbox with retry.

### Not in the MVP

- Full DAM/catalog, albums, facial recognition, AI culling.
- Video.
- Android.
- Cloud sync between devices.
- Wireless import (designed for, built later) and import from Apple Photos (v1.1).
- Layers, masks, healing, compositing.
- RAW-only camera tethering.
- A public web service.
- App Store onboarding, marketing, support, and review prep (deferred until/if you release).

### How we will know it works

| Goal | Target |
|---|---|
| Card to first shared photo, 20-photo event | under 2 minutes |
| Match 100 RAW+JPEG pairs on iPad Pro M1 | under 2 minutes |
| Match quality on the golden set (50+ pairs/camera) | mean ΔE00 < 2.5, p95 < 6 |
| Slider-to-preview latency | under 50 ms at preview resolution |
| Export a 24 MP image | under 1.5 seconds |
| Data loss in stress tests | zero |
| Crash-free sessions in personal use | > 99.5% |

---

## Document map

| Doc | What it answers | Read if you are... |
|---|---|---|
| [01-vision-and-scope.md](plan/01-vision-and-scope.md) | Why this exists, principles, scope, non-goals | deciding whether to do it |
| [02-workflows-and-requirements.md](plan/02-workflows-and-requirements.md) | Current/target workflows, requirements, acceptance criteria | scoping or testing |
| [03-solution-and-architecture.md](plan/03-solution-and-architecture.md) | Build vs buy, system design, data model, tech stack | building it |
| [04-raw-look-pipeline.md](plan/04-raw-look-pipeline.md) | The RAW-to-JPEG match, color science, limitations, quality targets | building or reviewing the core |
| [05-import-transfer-storage.md](plan/05-import-transfer-storage.md) | Sony transfer reality, SD/Photos ingest, pairing, storage | dealing with files |
| [06-editing-ux.md](plan/06-editing-ux.md) | Screens, gestures, editor layout, accessibility | designing or using it |
| [07-sharing.md](plan/07-sharing.md) | Export presets, watermark, metadata, event sharing, outbox | sharing photos |
| [08-printing.md](plan/08-printing.md) | Selphy CP1500, A4 8-page zine, imposition, color tests | printing |
| [09-roadmap.md](plan/09-roadmap.md) | Phases, estimates, exit criteria, release plan | planning the work |
| [10-testing-and-reliability.md](plan/10-testing-and-reliability.md) | Test strategy, device matrix, stress tests, release checklist | ensuring quality |
| [11-risks-decisions-open-questions.md](plan/11-risks-decisions-open-questions.md) | Risk register, decision log, questions for you | deciding/tracking |
| [12-research-notes.md](plan/12-research-notes.md) | Sources, verified facts, competitive landscape | checking claims |
| [13-glossary.md](plan/13-glossary.md) | Terms and acronyms | new to the domain |
| [14-ai-agent-development.md](plan/14-ai-agent-development.md) | How AI agents build this without turning the repo into mush | directing the build |

---

## Key decisions (summary)

| ID | Decision | Status |
|---|---|---|
| D-001 | Build a focused native app; do not rebuild a full RAW editor or DAM | Proposed |
| D-002 | Use the camera JPEG as a per-image reference; derive a color/tone transform for the RAW | Proposed |
| D-003 | SD-card-first ingest; wireless JPEG is complementary, not the RAW path | Superseded by D-023 |
| D-004 | Local-first; no cloud dependency or account for the MVP | Proposed |
| D-005 | Reference originals by default; optional "consolidate project" copy | Superseded by D-022 |
| D-032 | SQLite built into iOS as system of record; files for LUTs and proxies | Accepted |
| D-007 | Port the MIT LUTzy reverse-LUT extractor for the MVP | Proposed |
| D-008 | Share the camera JPEG untouched when there are no edits; render from RAW when edited | Proposed |
| D-009 | Printing is a later phase; Selphy via AirPrint; A4 zine via a template | Proposed |
| D-010 | Personal TestFlight/Ad Hoc first; App Store or unlisted only if you choose to release | Accepted |
| D-011 | No analytics, no photo upload, no account by default | Proposed |
| D-012 | Design personal-first but keep the architecture product-ready | Accepted |
| D-013 | Optimize for iPhone 16 Pro + iPad Pro 12.9" M1; iOS 26+; broaden later if releasing | Accepted |
| D-014 | Use a 17³ LUT per image, 33³ for recipes | Proposed |
| D-015 | No bundled third-party recipes/presets | Proposed |
| D-016 | AI agents write most code; the human owns specs, review, device/color testing | Accepted |
| D-017 | Keep the MVP personal: no onboarding, accounts, cloud, or App Store prep until after it is trusted | Accepted |
| D-018 | Route agent work by difficulty/context: local Qwen4 for small tasks, Claude Code for hard reasoning/review | Proposed |
| D-019 | Start single-agent; add parallel worktrees only after the loop, CI, and module boundaries are stable | Proposed |
| D-020 | Adopt the `ponytail` skill as the default coding style in `AGENTS.md` (level: full) | Accepted |
| D-021 | Include crop/rotate/straighten/flip and rule-of-thirds + Fibonacci-spiral guides in the MVP editor | Accepted |
| D-022 | Every import copies all originals to the device, JPEGs first, then RAWs; no "leave on card" mode | Accepted |
| D-023 | Version 1 imports by USB cable or card reader with as few steps as possible; wireless follows later through the same source contract | Accepted |
| D-024 | Pair automatically only when name, camera, and capture time agree; otherwise ask | Accepted |
| D-025 | Quick duplicate check before copying, full SHA-256 while copying; import progress lives only in the database | Accepted |
| D-026 | Import from Apple Photos moves from the MVP to v1.1 | Accepted |
| D-027 | RX100 VII A is the reference camera for import; wireless means "Send to Smartphone" (JPEG), and "Send to Computer" (RAW) is parked | Accepted |
| D-028 | JPEGs sent over Wi-Fi are joined automatically by their RAWs when the camera or card is next plugged in | Accepted |
| D-029 | Fit and apply the match in Display P3 instead of sRGB | Proposed |
| D-030 | Follow the color cube with detail and local color steps that need the camera JPEG | Proposed |

Full rationale and status live in [11-risks-decisions-open-questions.md](plan/11-risks-decisions-open-questions.md).

---

## Assumptions

These are working assumptions. Correct them and the plan changes.

- The primary devices are an iPhone 16 Pro and an iPad Pro 12.9" (M1), both USB-C. An SD card reader is available.
- The iPad Pro is the primary editing device; the iPhone 16 Pro is the primary capture/share device. Both must work.
- The cameras are used in RAW+JPEG mode, with the film recipe baked into the JPEG.
- The A6400/RX100 VII recipes are Sony Picture Profile recipes; the A6000 may use Creative Style and will be supported best-effort.
- The RAW files are Sony ARW, compressed, and supported by Apple's RAW engine.
- The project is personal-first. An App Store release is a later option, not a requirement for the MVP.
- The developer account is used for TestFlight and eventual distribution; the app is built in Swift/SwiftUI.
- AI agents write most of the implementation. You can run Xcode, install builds on both devices, review diffs, and make product/color judgments. If you cannot or will not do the review/device loop, the schedule and quality assumptions change.
- Current agent stack: Claude Code with a paid subscription (limited usage) and a local Qwen4 model with a limited context window; other open-weight models may be used for small/offline tasks. The repo contract is tool-agnostic.
- Review time is currently unknown. The plan treats the calendar as provisional until you measure two weeks of real review/device-testing work.
- Parallel worktrees are a later optimization; the first build loop is single-agent.
- `AGENTS.md` includes the `ponytail` skill rules inline (default level: full); the distilled rules matter because local Qwen4 may not load skills.
- "Basic RAW processing" means exposure, white balance, tone, color, and crop/rotate/straighten/flip with rule-of-thirds and Fibonacci-spiral guides in the MVP; lens correction, sharpening, and noise reduction follow in v1.1. It does not mean layers, masks, retouching, or compositing.
- The user is willing to change a few camera settings (for example, DRO) if it materially improves RAW matching.

---

## Open questions

Answered questions are kept for context. New questions are at the bottom.

1. **Personal tool or product?** — **Answered:** personal first; App Store later only if it earns it.
2. **Who writes the code?** — **Answered:** AI agents mostly; you direct, review, and test.
3. **Which exact devices?** — **Answered:** iPhone 16 Pro, iPad Pro 12.9" M1; iOS 26+.
4. **Do you own the Veres Deni Alex RAW presets (Lightroom/Capture One)?** [Assume yes, but do not bundle them.] This affects the RAW-only recipe workflow.
5. **How do you currently get files off the card?** — **Answered:** as directly as possible, by USB-C to micro-USB cable or card reader; ideally also wirelessly later.
6. **Do you want iPhone↔iPad sync in year one?** [No; export/import a project bundle first.] This affects architecture and schedule.
7. **What does "basic RAW processing" include for you?** [The list in the assumptions.] Add/remove before the editor is built.
8. **Watermark: text, logo, or both?** [Both; text default, logo optional.] This affects the asset model and UI.
9. **Which A4 printer do you have for zines?** [Unknown; any AirPrint inkjet.] This affects color/paper testing.
10. **Do you want video support later?** [No.] This would be a separate product.
11. **How many hours per week can you give to review, device testing, and agent direction?** — **Answered:** currently unknown. Treat 15–20 h/week as a planning placeholder only; measure two weeks of real work and reforecast before committing to a date. See [09-roadmap.md](plan/09-roadmap.md).
12. **Which agent toolchain will you use?** — **Answered:** tool-agnostic, with a current stack of Claude Code (paid, limited usage) and local Qwen4 (limited context); route by task difficulty/context. See [14-ai-agent-development.md](plan/14-ai-agent-development.md).
13. **When do you want to decide on the App Store?** [After three real events with the personal build.] This keeps the MVP focused; release prep is a separate phase.
14. **What are the Claude Code usage limits or monthly budget?** [Unknown; treat as constrained.] This determines how much hard reasoning/debugging you can delegate versus reserve for yourself.
15. **When do you want to try parallel worktrees?** [Only after the single-agent loop, CI, and module boundaries are stable.] Parallelism is an optimization, not a starting condition.

---

## Next ten actions

1. **Spike the match.** On macOS or iOS, take 10 RAW+JPEG pairs from each camera and recipe, derive a LUT with the LUTzy approach, measure ΔE00 and visual quality. This is the go/no-go gate.
2. **Confirm the transfer reality on your devices.** Work through the hardware test list in [05-import-transfer-storage.md](plan/05-import-transfer-storage.md) §11; the first eight tests need no code.
3. **Build the golden dataset.** 50 pairs per camera across recipes, lighting, skin, sky, foliage, high ISO, black-and-white, cropped, and Adobe RGB.
4. **Write `AGENTS.md` and the task template.** Build/test commands, module map, coding rules, device constraints, "do not" list. See [14-ai-agent-development.md](plan/14-ai-agent-development.md).
5. **Set up the repo and CI.** `plan/`, `app/`, `AGENTS.md`, a fixture folder, a build/test workflow, and a TestFlight build.
6. **Run a model-routing pilot.** Give the same small task to local Qwen4 and Claude Code; compare correctness, context fit, time, and review effort. Use the result to set the routing rules.
7. **Measure two weeks of human hours.** Log brief/review/device/color/rework time per task. Reforecast the calendar with real numbers, not guesses.
8. **Prototype the editor screen** with a fake image pipeline: filmstrip, match button, three sliders, before/after.
9. **Prototype the event-share flow** with 20 photos: select, preset, watermark, share sheet, outbox.
10. **Run one real event on the personal build** before deciding whether the App Store is worth it.

---

## Suggested future repo layout

```
/
├── README.md                 # one-page plan entry point
├── AGENTS.md                 # build/test commands, code rules, agent guardrails
├── plan/                     # plan docs
├── app/                      # Xcode project/workspace (later)
│   ├── PocketDarkroom.xcodeproj
│   ├── Packages/
│   │   ├── Core/
│   │   ├── Imaging/
│   │   ├── Ingest/
│   │   ├── Editor/
│   │   ├── Export/
│   │   └── Print/
│   ├── Tests/
│   └── Fixtures/             # small RAW+JPEG pairs, synthetic images
├── .github/workflows/        # CI: build, test, snapshot, TestFlight
├── docs/                     # user-facing docs (later)
└── tools/                    # calibration scripts, fixtures (later)
```

---

## Change log

| Date | Version | Change |
|---|---|---|
| 2026-12-22 | 0.1 | Initial plan set: vision, requirements, architecture, RAW pipeline, ingest, UX, sharing, printing, roadmap, testing, risks, research, glossary. |
| 2026-12-22 | 0.2 | Tailored to the actual setup: personal-first with App Store later, AI-agent implementation, iPhone 16 Pro + iPad Pro 12.9" M1, tightened performance targets, added the agent-development operating manual. |
| 2026-12-22 | 0.3 | Tailored the agent plan to the real tooling: Claude Code (limited usage) + local Qwen4 (limited context), model routing, single-agent first, parallel worktrees as a later optimization, and capacity calibration because review time is unknown. |
| 2026-12-22 | 0.4 | Added the `ponytail` skill to the `AGENTS.md` contract (default level: full), including the distilled rules inline so local models without skill loading still follow them. |
| 2026-12-22 | 0.5 | Added crop/rotate/straighten/flip plus rule-of-thirds and Fibonacci-spiral guides as explicit MVP editing requirements, UI, tests, and decisions. |
| 2026-12-26 | 0.6 | Import step reworked: copy everything (JPEGs first), cable or card reader in version 1, stricter pairing, database-only progress, Photos import moved to v1.1, RX100 VII A as reference camera, wireless modes researched, hardware test list added. |
