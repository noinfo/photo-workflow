# 10 — Testing and Reliability

Status: Draft v0.6 · 2026-12-26

Reliability is the product promise that matters most after the look. A photo app that loses an edit or a file is worse than a slow one. This document defines how we prove reliability instead of hoping for it.

---

## 1. Quality strategy

### Test pyramid

```
        ┌─────────────────────┐
        │  Manual device lab   │  real cards, printers, iCloud, interruptions
        ├─────────────────────┤
        │  UI tests (XCUITest) │  critical flows, permissions, errors
        ├─────────────────────┤
        │  Snapshot tests      │  editor, grid, share, zine
        ├─────────────────────┤
        │  Integration tests   │  import, pair, match, export, DB migrations
        ├─────────────────────┤
        │  Unit tests          │  color math, ΔE, pairing, resizing, metadata
        └─────────────────────┘
```

- Unit tests must run in seconds and be deterministic.
- Integration tests use a small fixture library (RAW+JPEG pairs) checked into a test bundle or downloaded from a test artifact store.
- UI tests cover the critical path, not every screen.
- Manual testing covers what simulators cannot: card readers, printers, iCloud, thermal, interruptions.

### What "done" means

A feature is done when:

- the requirement has an acceptance test,
- the test passes on iPhone and iPad,
- the error states are implemented,
- the behavior survives a force-quit/relaunch,
- accessibility labels exist,
- the performance budget is met or a regression is documented,
- the user-facing copy is written.

---

### 1.1 Testing AI-generated code

AI agents can write a lot of code and a lot of tests. The risk is tests that assert the implementation instead of the behavior, or a green suite that never touches a real photo.

Rules:

- The task brief includes acceptance tests; the agent must add or update them.
- The agent must paste the exact command and pass/fail output. “Tests pass” without output is not evidence.
- A bug fix starts with a failing regression test.
- New parsing/pairing logic gets table-driven tests plus a fuzz/truncated-input case.
- Render/color changes get a golden-image or ΔE test and a human visual check.
- UI changes get a snapshot test and a device screenshot.
- Coverage is not the goal; the critical paths and failure modes are.
- A separate review agent checks the tests for overfitting/emptiness; a human reviews the diff.
- No agent merges its own work. No agent approves its own “done”.
- Flaky tests are quarantined and fixed, not ignored.
- The full suite runs in CI on every merge; a red CI blocks integration.
- The gate is model-agnostic: a change from local Qwen4, Claude, or a human must pass the same tests; there is no “trusted model” shortcut.
- The `ponytail` rules apply: non-trivial logic needs a small test or assert-based self-check; see it fail against a deliberately broken copy before calling it green; never cut validation, error handling, security, accessibility, or hardware calibration.

---

## 2. Test data

### 2.1 Golden dataset

At least 50 pairs per camera, plus negative cases.

| Dimension | Coverage |
|---|---|
| Cameras | A6400, RX100 VII A; A6000 optional |
| Recipes | 5+ Picture Profiles per camera, including B&W |
| Light | Daylight, shade, tungsten, mixed, golden hour |
| Subjects | Skin (light/medium/deep), sky, foliage, saturated objects, architecture, food |
| Exposure | Low key, high key, backlit, +/−2 EV |
| ISO | 100, 800, 3200, 6400 |
| DRO | Off and on (to measure penalty) |
| Color space | sRGB, Adobe RGB |
| Edge cases | Cropped/digital zoom, rotated, monochrome, S-Log JPEG, corrupt file, missing JPEG, duplicate filename |

Store:

- originals (RAW+JPEG),
- expected match metrics (mean/p95 ΔE, coverage),
- visual pass/fail notes,
- a small set of "hero" pairs for snapshot tests,
- a license/consent note for any non-user images.

### 2.2 Fixtures for tests

- Tiny synthetic images (color swatches, gradients, checkerboards) for unit tests.
- One real pair per camera for integration tests; keep the files small enough for CI (or download them).
- Fake metadata: time zones, missing GPS, Adobe RGB profile, odd orientations.
- Fake DB states: empty, 1 asset, 1,000 assets, interrupted import, failed export.

Do not check the user’s personal photos into a public repo. Use synthetic or consented images, or keep the golden set in a private artifact store.

---

## 3. Unit tests

### 3.1 Color math

- sRGB ↔ linear conversion round-trips within 1e-5.
- Temperature/tint conversions; known white points.
- Matrix multiplication and inverse; identity cases.
- Tone curve monotonicity; no negative/over-1 values.
- 3D LUT trilinear interpolation at lattice points returns the lattice value.
- LUT apply matches a reference implementation on synthetic swatches.
- ΔE00 against published test vectors; known pairs.
- Gamut mapping: no NaN, no clipping surprises.

### 3.2 Match fit

- Identity pair (RAW render == JPEG) produces an identity LUT (within tolerance).
- A synthetic gamma shift is recovered.
- A synthetic 3×3 matrix is recovered.
- Sparse coverage fills smoothly; no wild values at corners.
- Holdout error is computed on blocks, not neighboring pixels.
- Cancellation stops within 100 ms.
- Corrupt/empty samples throw a typed error.

### 3.3 Pairing

- Exact basename, case-insensitive.
- Same name in another folder with a different capture time: not paired.
- Same name, same camera, within 2 s: paired. Outside 2 s: not paired.
- Different name within 2 s (burst): `.ambiguous`, never paired automatically.
- RAW imported after its JPEG joins the existing photo.
- Different camera models never paired.
- Ambiguous candidates produce `.ambiguous`, not a guess.
- Manual pair persists across re-import.
- Duplicate hashes skip/keep-both.

### 3.4 Resize/metadata

- Longest edge exact for landscape/portrait/square.
- No upscaling unless requested.
- Aspect preserved within 1 px.
- Orientation normalized.
- GPS stripped/preserved per policy.
- Copyright/credit preserved/added.
- Filename tokens and collisions.
- JPEG quality/subsampling options.

### 3.5 Persistence

- Migrations from every prior schema to current.
- Bulk insert 1,000 assets in one transaction.
- Crash during transaction leaves a consistent DB.
- A file is `copied` only together with its asset record.
- Project bundle round-trip.

### 3.6 Crop/rotation/guides

- 90° rotation swaps width/height correctly and is reversible.
- Flip H/V is idempotent when applied twice; orientation metadata is normalized on export.
- Straighten keeps the crop inside the image; no transparent/black corners leak into export.
- Crop rect stays normalized after rotation/flip; reset restores the full frame.
- Rule-of-thirds and Fibonacci-spiral guides render only in the editor, never in the exported file.
- Fibonacci guide can rotate/mirror without changing the crop.

---

## 4. Integration tests

| Test | What it proves |
|---|---|
| Import a fixture folder with 20 pairs | Scan, pair, hash, DB, proxies. |
| Re-import the same folder | Zero duplicates. |
| Eject at 40% then resume | No loss/duplication. |
| Import a RAW-only folder | Unpaired state, recipe path. |
| Import from a fake camera source | List/fetch contract, unplug errors, missing metadata. |
| Copy damaged on write | Verification catches it; never reported as imported. |
| Match 10 pairs and export | LUT apply, color, metadata. |
| Force-quit after edit, relaunch | Edit restored. |
| Export to a full disk | No partial file; clear error. |
| Kill during export | Outbox resumes/retries; no corrupt file. |
| Delete project | Warning shown; app copies and DB cleaned; card untouched. |
| Project bundle export/import | Edits/LUTs restored on a clean install. |

Use dependency injection for file systems, PhotoKit, and clocks so tests are deterministic.

---

## 5. UI tests

Critical flows:

1. First launch → onboarding → photo permission → import from a fixture folder → grid.
2. Select a pair → match → see quality → adjust exposure → force-quit → reopen → value persists.
3. Open Crop → rotate 90° → straighten → flip → toggle thirds/Fibonacci → export → orientation correct and no guide lines in the file.
4. Select 10 → share → Event preset → watermark → outbox ready → share sheet appears.
5. Unpaired RAW → "Choose recipe" → apply → export.
6. Unplugged during import → paused banner → reconnect → resume completes; full-size export works unplugged.
7. Full disk → export error → free space → retry.
8. VoiceOver: import → match → edit → crop → share.
9. Dynamic Type XXXL: no clipped primary controls.

UI tests should use a launch argument to load a deterministic fixture project and disable animations.

---

## 6. Snapshot/visual tests

- Editor at iPhone 16 Pro and iPad Pro 12.9" sizes, light/dark.
- Grid with paired/unpaired/needs-attention badges.
- Match panel with Good/Fair/Poor states.
- Crop panel with rule-of-thirds and Fibonacci-spiral guides, rotated/straightened state.
- Share screen with/without watermark.
- Zine flat sheet and folded preview.
- Error/empty/offline states.

Use a perceptual diff with a tolerance; font rendering differs across OS versions. Review diffs manually before accepting.

---

## 7. Color tests

### 7.1 Objective

- ΔE00 on the golden set; track mean/p95 per camera/recipe.
- Histogram comparison (shadows/mids/highlights) for tone.
- Saturation/hue shift checks on synthetic swatches.
- Grayscale neutrality (no color cast).
- Skin-tone hue consistency (avoid orange/green shifts).

### 7.2 Subjective

- A/B at fit-to-screen and 100%.
- Toggle test: can a photographer tell which is the JPEG?
- Preference test: if forced to choose, which looks better? (Sometimes the match is technically close but the JPEG is preferred; note it.)
- B&W luminance mapping.

### 7.3 Regression

- Store the golden-set metrics in CI; fail if mean ΔE regresses by > 10% or p95 by > 15%.
- Store hero images and diff them; a visual regression is a test failure.
- Re-run after every OS/Xcode update and before release.

---

## 8. Performance tests

Use `XCTMetric` / Instruments on a reference device, not just the simulator.

| Test | Target | Tool |
|---|---|---|
| Cold start | < 1.5 s | XCTApplicationLaunchMetric |
| Project open 1,000 assets | < 0.8 s | Signpost |
| Grid scroll | 60 fps | Instruments |
| Preview render | < 100 ms | Signpost |
| Slider latency | < 50 ms | Manual + signpost |
| Match one 24 MP pair | < 2.5 s iPad / < 3.5 s iPhone | XCTClockMetric |
| Batch match 100 | < 2 min iPad | Signpost |
| Export 24 MP | < 1.5 s | XCTClockMetric |
| Export 20 at 2048 | < 35 s | Signpost |
| Peak memory | < 300 MB | Instruments |
| Thermal | no sustained throttling in a 300-pair batch | Instruments |

Performance budgets are part of code review. A feature that blows the budget needs a design change, not a "we'll optimize later".

---

## 9. Reliability tests

### 9.1 Interruptions

- Eject the card during import.
- Kill the app during import.
- Kill the app during a DB transaction.
- Kill the app during export.
- Lock the device during a batch.
- Background/foreground during export.
- Low power mode during a batch.
- Incoming call/notification during a share.

Expected: no data loss, no duplicate imports, no corrupt exports, resumable state.

### 9.2 Storage

- Disk full before import.
- Disk fills during import.
- Disk fills during export.
- Cache eviction under pressure.
- 1,000-pair project on a 64 GB device.
- External SSD removed during a read.

### 9.3 Source changes

- Card removed; reinserted.
- Files renamed/moved on the card.
- Camera sleeps or changes USB mode mid-import.

### 9.4 Bad inputs

- Truncated ARW.
- JPEG with wrong extension.
- RAW+JPEG from different frames.
- Aspect mismatch (crop/digital zoom).
- Adobe RGB JPEG without profile.
- Huge panorama/odd dimensions.
- Filenames with Unicode/emoji.
- Duplicate filenames from different folders.

### 9.5 OS/device

- iOS 26 and 27.
- iPhone with 4 GB RAM (if supported) and 8 GB.
- iPad with M-series and A-series.
- Light/dark, large text, reduced motion.
- Low power mode.
- Different locales/time zones.

### 9.6 Data integrity checks

- Hash the source card before/after import: unchanged.
- Hash exported files: verify size/dimensions/color.
- Reopen the DB after a crash: `PRAGMA integrity_check`.
- Compare edits before/after relaunch: exact.
- Project bundle restore: asset count, edit count, LUT hashes match.

---

## 10. Device matrix

Personal MVP:

- iPhone 16 Pro (A18 Pro), iOS 26+.
- iPad Pro 12.9" (M1), iPadOS 26+.

These are the reference devices. Optimize for them; do not spend MVP time on older hardware unless/until the App Store release happens.

Test at least:

| Device | Why |
|---|---|
| iPhone 16 Pro | Primary capture/share; USB-C card reader. |
| iPad Pro 12.9" M1 | Primary editing; Thunderbolt/USB 4 reader. |
| 128 GB storage configuration | Storage pressure with copied originals. |
| iCloud-optimized library | RAW download behavior (v1.1, with Photos import). |
| Simulator (iPhone 16 Pro / iPad Pro 12.9") | Layout/logic; not color/perf/card-reader. |

If the App Store release happens, add the oldest supported iPhone/iPad to the matrix and re-run the performance/color suite. Do not raise the minimum silently; make it a product decision.

---

## 11. Print tests

### Selphy

- 3:2 fill, 4:5 fit, borderless/bordered.
- Color target: gray ramp, skin, sky, foliage, primaries.
- 10 consecutive prints.
- Printer offline/out of paper/cover open errors.
- Different finishes (glossy/satin) if available.

### Zine

- Print at 100% on A4; measure panels.
- Fold/cut; check page order and orientation.
- Text safety at the fold.
- Full-bleed vs white border.
- Different paper weights (120/160 gsm).
- First-time user test: can they fold it from the in-app instructions?

---

## 12. Personal dogfood and optional beta

### Personal dogfood (MVP)

- You use the build for three real events.
- Log time-to-share, failures, awkward moments, battery/storage behavior, and your own review/device hours per task.
- Test with the actual card reader and both cameras.
- Keep the previous build installed for comparison/rollback.

### Optional external beta (only before an App Store release)

- 5–15 photographers, including at least 3 Sony RAW+JPEG shooters.
- At least one non-technical user.
- At least one iPhone-only user and one iPad-first user.

### What to collect

- A completed event share (time, count, issues).
- A failed/awkward moment.
- Crash logs (opt-in).
- A 1–10 "would you use it again?" score.
- Device/iOS/card reader/printer details.

### Cadence

- Weekly build; changelog; known issues.
- A short feedback note after each event.
- A 30-minute call with 3 testers only if the App Store release is planned.

### Exit

- Three real personal events completed; you would use it again.
- Crash-free > 99.5%.
- No P0 bugs; P1 bugs triaged with workarounds.
- If external beta: 10 users complete the event flow without help; at least 70% say they would use it again.

---

## 13. Release checklist

### Technical (personal MVP)

- [ ] All P0 tests pass on the device matrix.
- [ ] Migration from the previous build passes.
- [ ] Golden-set metrics within thresholds.
- [ ] Performance budgets met.
- [ ] No known data-loss bugs.
- [ ] Diagnostics export works.
- [ ] Licenses/attribution included (LUTzy MIT, fonts, LUTs).
- [ ] Version/build number bumped; changelog written.

### Personal build

- [ ] Minimal first-run flow tested (permissions, import, match, share).
- [ ] Empty/error/offline states reviewed.
- [ ] Share copy reviewed; no jargon.
- [ ] Watermark preview correct.
- [ ] Print preview correct (when printing ships).
- [ ] Built and installed on iPhone 16 Pro and iPad Pro M1.
- [ ] Used for three real events; notes reviewed.

### App Store release (only if chosen)

- [ ] Privacy manifest, privacy policy, support URL.
- [ ] Onboarding tested with a new user.
- [ ] App Store screenshots/metadata.
- [ ] Broader device/iOS matrix passed.
- [ ] Export compliance, licenses/attribution, age rating.
- [ ] Support inbox/monitoring plan.

### Operational

- [ ] TestFlight/Ad Hoc build processed and tested.
- [ ] Previous build retained for rollback.
- [ ] Known-issues note written.

---

## 14. Incident response

If a data-loss or corruption bug is found:

1. Stop the beta/release.
2. Reproduce with a minimal fixture.
3. Add a regression test.
4. Assess affected users/projects; provide a recovery path (project bundle, DB backup, logs).
5. Fix, test the migration, and ship a patch.
6. Write a short post-mortem: cause, impact, fix, prevention.

Keep a DB backup before migrations; keep exports until the user clears them; never delete originals without an explicit, clearly worded confirmation.

---

## 15. Reliability invariants

These must always hold:

1. A file on the camera, on the card, or in Photos is never modified or deleted by the app.
2. An edit is either fully saved or not saved; never half-saved.
3. An export is either complete and verified or absent; never a partial file presented as ready.
4. An import is idempotent: re-running it does not duplicate assets.
5. A crash never corrupts the database; at worst it loses the last transaction.
6. A finished import never depends on the camera or card again.
7. A failed operation always leaves the previous good state intact.

If a feature cannot preserve these invariants, it is not ready.
