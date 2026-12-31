# 09 — Roadmap

Status: Draft v0.6 · 2026-12-26

This is a personal-first build with AI agents writing most of the code. The schedule is therefore gated less by typing and more by:

- how fast you can write clear task briefs,
- how fast you can review diffs,
- how often you can test on the iPhone 16 Pro and iPad Pro M1,
- how long color/print judgment takes,
- how much rework the agents create,
- how much Claude Code usage/context you actually have.

The hours below are **human hours** (direction, review, device testing, color judgment), not agent token time.

**Your review capacity is currently unknown.** Do not commit to a calendar date until you have measured two weeks of real work. The estimates below are a range for planning, not a promise. See [14-ai-agent-development.md](14-ai-agent-development.md) §1.3.

---

## 1. Phase overview

| Phase | Focus | Duration | Exit gate |
|---|---|---|---|
| 0 | De-risk + agent setup: match, ingest, print, repo contract | 2–3 weeks | Match/ingest credible; agents can build/test |
| 1 | Foundation + ingest | 3–4 weeks | 100 pairs imported, paired, resumable |
| 2 | Match + basic editor | 4–6 weeks | ≥85% of golden pairs good; edits persist |
| 3 | Share workflow | 3–4 weeks | 20 photos to AirDrop in < 60 s |
| 4 | Personal hardening | 2–3 weeks | Three real events, zero data loss |
| 5 | Print | 4–6 weeks | Selphy and zine pass acceptance |
| 6 | App Store release (optional) | 4–8 weeks | Review-ready, supported, privacy-complete |
| 7 | Sync/advanced | ongoing | Only after 1–4 are solid |

**MVP = Phase 0–4.** Printing is Phase 5; App Store is Phase 6 only if you choose it; sync is Phase 7.

---

## 2. Estimates

### 2.1 Human hours

| Area | Human hours | Notes |
|---|---|---|
| Repo/AGENTS.md/CI/TestFlight | 30–50 | One-time plumbing; agents help, you sign/install |
| Data model, DB, migrations | 50–80 | Includes migration tests |
| Ingest/pairing/resume | 100–150 | The most underestimated area |
| Match engine (port + tune) | 120–180 | Includes golden-set evaluation |
| Editor UI + render pipeline | 150–220 | Preview, sliders, crop, undo |
| Export/share/watermark/outbox | 80–120 | Includes metadata/verification |
| Personal hardening/accessibility | 70–110 | Three real events, stress tests |
| **Total to MVP** | **600–910** | Plus 15–25% buffer → **690–1,140** |
| Print (Selphy + zine) | 100–150 | Layout, PDF, color/paper tests |
| App Store release (optional) | 80–150 | Privacy, support, review, broader devices |
| Sync/advanced | ongoing | Only after the core is trusted |

These are estimates, not promises. The match spike can reduce or expand the whole plan.

### 2.2 Calendar time

Use your realistic weekly human hours. Do not assume agent time equals your time.

| Human hours/week | Calendar to MVP (600–910 h, plus buffer) |
|---|---|
| 10 h/week | 14–23 months |
| 15 h/week | 9–15 months |
| 20 h/week | 7–11 months |
| 25 h/week | 6–9 months |
| 30 h/week | 5–7 months |

The practical reading: **if you can give 20–25 h/week to direction, review, and device testing, plan for roughly 6–10 months.** At 10–15 h/week, plan for a year or more. Do not compress the estimate by assuming the agents will “just handle it”; the human review and real-device loop is the bottleneck.

### 2.3 What AI agents change

They compress:

- boilerplate and UI scaffolding,
- well-specified modules with tests,
- refactors with a clear target,
- docs/changelogs from a diff.

They do not compress:

- deciding what “good” looks like,
- color/skin-tone judgment,
- card-reader/iCloud/printing weirdness,
- Xcode signing/TestFlight setup the first time,
- reviewing a 2,000-line diff,
- debugging a regression that only appears on device.

Plan for agent speed, but budget human review. See [14-ai-agent-development.md](14-ai-agent-development.md).

---

## 3. Phase 0 — De-risk + agent setup (2–3 weeks)

### Goal

Prove the three assumptions that can kill the project, make the repo agent-ready, and measure how much human time the loop actually takes.

1. The RAW-to-JPEG match is good enough on your cameras and recipes.
2. The SD/Photos ingest is reliable on your devices.
3. The print paths work (or are clearly feasible).
4. Agents can build, test, and produce a reviewable diff from the repo contract.
5. You have a realistic human-hours baseline for planning.

### Work

**Match spike**

- Build a small macOS/iOS command-line or SwiftUI spike that:
  - decodes A6400 and RX100 VII ARW with `CIRAWFilter`,
  - takes a RAW+JPEG pair,
  - ports the LUTzy extractor (MIT) or reimplements the bin+fill fit,
  - applies the LUT and exports a matched JPEG,
  - computes ΔE00 mean/p95 and coverage.
- Run 10–20 pairs per camera across 3–5 recipes, including a B&W recipe, skin, sky, foliage, tungsten, high ISO, DRO on/off.
- Time the fit and apply on the iPad Pro M1 and iPhone 16 Pro.

**Ingest spike**

- Work through the hardware test list in [05-import-transfer-storage.md](05-import-transfer-storage.md) §11: cable and card reader, both devices.
- Decide whether plug-in import works through `ImageCaptureCore` or needs the folder picker.
- Test with the RX100 VII A first; it is the most used camera.
- Test one reader under sustained load.

**Print spike**

- Print one Selphy 4x6 and one A4 zine test sheet; fold the zine.
- Record color/paper notes and panel measurements.

**Agent setup**

- Write `AGENTS.md`: build/test commands, module map, rules, “do not” list, definition of done, and the `ponytail` coding-style rules (default level: full, distilled inline).
- Create the task template and one tiny vertical slice to prove the loop.
- Set up CI (build + tests) and a fixture folder with one synthetic image pair and one real RAW+JPEG pair.
- Decide the branch/worktree/merge convention; start single-agent.
- Run the same small task on local Qwen4 and Claude Code; record correctness, context fit, time, and review effort. Write the routing rules.
- Start the two-week human-hours log (brief/review/device/color/rework). Reforecast at the end of Phase 1.
- Add a review-agent prompt and a human merge gate.

### Deliverables

- `spike/match-report.md` with per-pair ΔE, visual notes, timing, failure modes.
- `spike/ingest-report.md` with device/card/Photos behavior.
- `spike/print-report.md` with Selphy/zine photos and measurements.
- `AGENTS.md`, task template, CI workflow, fixture set.
- A go/no-go recommendation.

### Exit criteria

- Match mean ΔE00 < 3 on at least 70% of pairs, with a clear path to < 2.5.
- Fit time < 4 s per 24 MP pair on the target devices.
- Import works with your cable and card reader on both devices.
- The zine folds correctly from the template.
- An agent can complete one small task under the `ponytail` rules with tests and a reviewable diff.
- You have at least one measured task’s human time (brief/review/device) and a two-week log started.
- No fatal legal/technical blocker.

If the match fails, stop and reassess before writing the app.

### Match spike status (2026-12-28)

Tool: `tools/match-spike`. 16 RX100 VII A pairs, Kodak Gold or no recipe.

- Numbers: all 16 pairs below mean ΔE00 3 (0.96 to 1.84 on held-out areas, color cube alone). Fit about 1 s per pair on the Mac.
- By eye: color is a go for the RX100 VII A with these looks. Faces are clean; dark leather still differs slightly at 100%, acceptable as a starting point.
- The first version passed the numbers while visibly missing sand, reds, greens and an orange print. Keep the visual check for every batch.
- A6400, 13 pairs, stock camera colors: all below mean ΔE00 3 (0.92 to 1.56). By eye: go. Two photos were blurred toward the edges at first: the camera had straightened lens distortion in the JPEG, and Apple's decoder had not in the RAW, about 2% of the frame. The tool now lines the RAW up with the JPEG first; at full size the edges are good and the center is sharp enough.
- For the app: a RAW without a JPEG from such a lens stays distorted unless the correction is learned from earlier pairs of the same lens.
- Developing further from the match (exposure by 1 and 2 stops, white balance), tried on scaled-down copies of three real photos:
  - Running the stored detail and local steps again on the edited photo fails: 2 stops down, white windows turn pink and cyan (color shift up to 8.5 at p95).
  - Keeping what the steps changed on the unedited photo as a factor per pixel in linear light works: at most 1.7 at p95, no halos or color patches seen. The tool does this now (`GainMap`).
  - On real A6400 RAWs, by eye on four photos: fine, with a lot of detail recovered in bright areas 2 stops down. Exposure and white balance go into the RAW decode, before the cube cuts to 0...1. Of the three photos with pure white areas, 95%, 83% and 27% of the white showed detail again. The 27% (DSC04959) is measured on the RAW without the match, so the match does not cause it; most likely the sensor was full there.
  - Known limit: 2 stops up, whites burn out earlier with the match than without it, because the camera's look is brighter and has more contrast. Seen on white clothing in DSC05355.
  - The render order in 03 §6 follows from this.
- iPad speed, 5 pairs: decode and fit 2.3 to 3.1 s, so the gate of 4 s is met there. A 2048 pixel preview adds 3.0 to 3.2 s.
- Too slow for batches: 100 pairs one after another would take about 10 minutes with previews, and the goal is 2 (02 §5). Before or during Phase 2: move the detail and local steps to the GPU, and leave out what only the report needs, such as the second fit on held-out areas.
- Open: black and white, more recipes, timing on the iPhone.

---

## 4. Phase 1 — Foundation + ingest (3–4 weeks)

### Goal

A usable project shell that can import, pair, and display a shoot reliably.

### Work

- Xcode project, Swift packages, CI, TestFlight/Ad Hoc pipeline.
- SQLite schema, migrations, repositories.
- Projects list, create/open/rename/archive.
- Import from the camera by cable or from a card reader, with the folder picker as fallback:
  - scan, metadata, pair, dedupe, copy JPEGs then RAWs, verify, resume.
- Thumbnails/proxies; grid; filters; selection.
- Storage dashboard; import paused/resume state.
- Basic diagnostics/logging.
- Agent tasks: pairing, import records, metadata, proxy generation, repository tests.

### Exit criteria

- 100 pairs from each camera import and pair at ≥ 99%.
- Re-import produces zero duplicates.
- Eject/resume works.
- Grid scrolls at 60 fps with 1,000 assets.
- No source file is modified.
- TestFlight/Ad Hoc build installs and runs on both devices.

### Status (2026-12-29)

First slice written: projects (create, rename, delete), import from a camera, card reader, or picked folder with review sheet, pairing, duplicate check, checked copying and resume, and the photo grid. Tried by the user on the iPad Pro M1 with a real RX100 VII A card in a reader: works well.

Second slice written: opening a photo, with the RAW matched to its JPEG at preview size, kept after the first time, and hold to compare. Full size, zoom, and edits on top wait for the GPU version of the last match steps. On the iPad Pro M1 a photo took 4.5 s (0.8 s RAW, 3.8 s match). The match now uses all processor cores and skips the scores the app does not show: 1.3 s on the same iPad, about 0.7 s of it for the RAW. That is close enough to the goal of 1.2 s to move on.

First slice of Phase 2 written: exposure, temperature and tint on top of the match, saved per photo. Tried by the user on the iPad Pro M1: works, survives a restart, and dark edits bring back bright areas. The match on top of an edit runs on the GPU and the opened RAW stays cached: about 15 ms per change there, against the goal of 50 ms below. Only the RAW development changes; the gain map is measured on the unedited photo as in 03 §6. Each match is stored (color cube and alignment, about 430 KB, next to a preview in best quality), and the gain map is computed from those when editing starts. Editing is then ready in about 0.4 s on the iPad. Pairs are matched in the background after an import or when a project is opened. The first try stopped the app after about 60 photos, because Core Image had kept 6 GB of intermediate images; its cache is now cleared after each photo, and 99 pairs ran through in one go at 1.3 s each.

Second slice of Phase 2 written: contrast, highlights and shadows. Highlights and shadows go under the match, like the exposure. For darker highlights the RAW is developed a second time, up to 2 stops darker, and blended in where the photo is bright, so that detail above white comes back. Contrast is an S-curve on top of the match. A first version that looked at single pixels was too weak for the user, because it flattened fine detail. Highlights and shadows now follow the brightness of the surroundings, measured with a guided filter that stops at strong edges to avoid halos. Whites, blacks and saturation are still missing.

Third slice, asked for by the user: a white balance eyedropper and clarity. The eyedropper moves temperature and tint until the tapped spot is gray in the finished photo, because the camera's look has a color of its own that the RAW knows nothing about. Clarity strengthens or softens local contrast in middle tones, measured with the same guided filter. On the iPad the first version ran out of temperature under lamps, so the slider now reaches 500 mired each way instead of 60. What lies beyond the decoder's limit of 2000 K is done with color factors. The gallery shows photos with their edits.

Fourth slice: cropping with fixed or free shapes, quarter turns, mirroring, straightening up to 15°, and guide lines (thirds, Fibonacci spiral). Turning the photo twice and mirroring it is the same as flipping it upside down, so there is no button for that. The crop is stored as insets of the turned photo and applied last.

Fifth slice, asked for by the user: pinch, drag and double tap to look closer, while viewing and while editing. Once the photo rests, the part on screen is developed again from all pixels of the RAW and laid over the 2048 px preview. Noise and fine detail are brought to the level of the camera JPEG place by place, and the RAW is opened with a decoder that removes noise (D-033). The caption says whether the screen shows the preview or full size.

First slice of Phase 3 written ahead of the remaining Phase 2 sliders, so that photos can leave the app: select in the grid or take the photo on screen, and share at 2048 px or full size in sRGB through the system's share sheet. Edited photos go out as edited, others as the camera JPEG. Capture data is kept, location, maker notes and serial numbers are not. The grid now shows whole photos in lines of equal height instead of cropped squares. Still missing from 07: presets, watermark, credit, name patterns, outbox.

Still missing in Phase 1: choosing the JPEG for an uncertain RAW (05 §4), picking single photos in the review sheet when space is short, selection, archive, storage dashboard, and logging.

---

## 5. Phase 2 — Match + basic editor (4–6 weeks)

### Goal

The core loop: match a pair, adjust it, and export a full-resolution image.

### Work

- Port the match engine into the app; fit/apply; quality metrics.
- Per-image LUT storage; match strength; re-match; remove match.
- Batch match with progress/cancel; auto-match on import.
- Editor UI:
  - canvas, filmstrip, before/after,
  - Light panel (exposure, contrast, highlights, shadows, whites, blacks),
  - Color panel (saturation, vibrance, temp, tint, eyedropper),
  - Crop/rotate/straighten/flip with rule-of-thirds and Fibonacci-spiral guides.
- Non-destructive edit stack, autosave, undo/redo.
- Preview renderer (2048 px) and full-res export (JPEG/HEIF).
- Basic preset support (Neutral, Match, user preset later).
- Golden-image tests and performance tests.

### Exit criteria

- ≥85% of golden pairs rated Good/Excellent; mean ΔE00 < 2.5 on the good pairs.
- One-tap match < 2.5 s on iPad Pro M1, < 3.5 s on iPhone 16 Pro.
- Slider latency < 50 ms at preview resolution.
- Force-quit restores edits exactly.
- 24 MP export < 1.5 s; output color/metadata correct.
- Crop/rotation/straighten/flip are non-destructive and export correctly; guides never bake into the image.
- No crashes in a 1,000-pair batch.

---

## 6. Phase 3 — Share workflow (3–4 weeks)

### Goal

The event loop: select, preset, share, done.

### Work

- Export presets (Event, Message, High quality, Original).
- Resize, output sharpening, sRGB, JPEG/HEIF.
- Watermark text (logo later).
- Metadata policy (GPS strip, copyright/credit).
- Filename patterns.
- Share screen, previews, outbox, retry.
- Save to Photos, Shared Album.
- Camera JPEG passthrough.
- Export verification.

### Exit criteria

- 20 photos at 2048 px export and reach the share sheet in < 60 s on iPad Pro M1.
- Watermark consistent; GPS stripped by default; copyright preserved.
- No-edit JPEG share is byte-identical except metadata.
- Outbox survives app kill; retry does not re-render.
- Full-disk and cancel cases are safe.

---

## 7. Phase 4 — Personal hardening (2–3 weeks)

### Goal

Make it reliable enough to trust with a real event, for you.

### Work

- Performance: cold start, grid, preview, batch, memory, thermal.
- Reliability: interrupted import/export, corrupt files, low storage, iCloud offline, OS update, card ejection.
- Accessibility: VoiceOver, Dynamic Type, contrast, Reduce Motion.
- Empty/error/offline states and a minimal first-run flow (permissions/import, not marketing onboarding).
- Diagnostics export, MetricKit, opt-in crash reporting.
- Device testing on iPhone 16 Pro and iPad Pro 12.9" M1.
- Use it for three real events; keep a paper/notes log of friction.

### Exit criteria

- Zero data loss in the stress suite.
- Crash-free sessions > 99.5%.
- All P0 acceptance scenarios pass on both devices.
- Three real events completed; you would use it again.
- No P0 bugs open.

This phase replaces a public beta. If you later choose the App Store, add an external TestFlight beta in Phase 6.

---

## 8. Phase 5 — Print (4–6 weeks)

### Goal

Selphy 4x6 and A4 8-page zine from the same edits.

### Work

- Selphy 4x6 layout and AirPrint; color test/preset.
- Zine template, imposition, PDF export, fold instructions.
- Print previews, marks, safe margins, captions.
- Print tests on the actual printers/paper.
- Optional: contact sheet, postcard.

### Exit criteria

- Selphy prints match the preview; color preset documented.
- A4 zine folds correctly; pages read 1–8; text safe.
- 10 consecutive prints without failure.
- A first-time user can make a zine without a tutorial.

---

## 9. Phase 6 — App Store release (optional, 4–8 weeks)

Only if the personal build has earned it.

- Onboarding, privacy policy, support URL, screenshots, review notes.
- Broader device/iOS matrix; decide whether to support older iPhones/iPads.
- Privacy manifest, export compliance, licenses/attribution, age rating.
- External TestFlight beta (5–15 photographers).
- App Store submission, review fixes, launch/support plan.
- Pricing/business model decision, if any.

Exit: approved build, support process, no P0/P1 launch bugs. This phase is not part of the MVP and should not delay it.

---

## 10. Phase 7 — Sync and advanced (later)

Only after the MVP is trusted.

- iCloud sync of edits/recipes (not originals).
- Project bundle import/export across devices.
- Local web gallery.
- Wireless import: Sony "Send to Smartphone" (JPEG).
- Culling/ratings, face-aware crop, duplicate detection.
- iPad multi-window, keyboard shortcuts.
- Shortcuts/Action extension.

---

## 11. Critical path

```
Agent setup ──► Ingest ──────────────┐
     │                              ▼
     └──► Match spike ──► Match ──► Editor ──► Share ──► Personal hardening
                                                              │
                                                              ├──► Print
                                                              └──► App Store (optional)
```

- The match spike is the first technical gate. Do not parallelize the editor before it passes.
- Start single-agent. Do not add worktrees until the [14-ai-agent-development.md](14-ai-agent-development.md) §5.1 readiness checklist is true; parallel work is an optimization, not a phase.
- Agent setup is a gate too: if the loop cannot produce a tested diff, fix the contract before building more.
- Ingest can start in parallel with the match spike, but the app shell should wait for the spike’s data model.
- Print can start once export/render is stable; it depends on the render pipeline, not the share UI.
- App Store is a separate phase, not a hidden tax on the MVP.

---

## 12. Resourcing options

### A. You direct AI agents (recommended for this project)

- Current stack: Claude Code (paid, limited usage) for hard reasoning/review; local Qwen4 (limited context) for small, well-scoped tasks; open-weight models as fallback/experiments.
- Pros: control, low cash cost, fits the personal-first goal, agents handle most implementation.
- Cons: you must write clear tasks, review diffs, run devices, and judge color/UX; bad specs create rework; limited Claude usage/context can stall work; review capacity is unknown.
- Needs: a Mac with Xcode, both devices, a card reader, patience, and [14-ai-agent-development.md](14-ai-agent-development.md).
- Start single-agent. Add worktrees only after the §5.1 readiness checklist is true.

### B. Hybrid: agents + a contractor for hard parts

- Agents: boilerplate, tests, UI, docs.
- Contractor: Core Image/color pipeline, PhotoKit edge cases, signing/CI, performance.
- You: product, device testing, color judgment, integration.
- This is the best fit if the match spike stalls or you hate Xcode debugging.

### C. Hire an experienced iOS developer

- Pros: faster, fewer platform mistakes.
- Cons: cost; needs this plan as the spec and access to devices/cameras.
- Look for: SwiftUI, Core Image/Metal, PhotoKit, photo-app experience. Color science is a plus but not required if the LUTzy approach is ported.

### D. No-code/Shortcut MVP first

- Build a Shortcut that imports from Photos, applies a Lightroom preset, resizes, and shares.
- It will not do per-image matching, but it validates the event-share demand and buys time.
- Do not mistake it for the product.

---

## 13. Release plan

### Personal use

- TestFlight internal from Phase 1; weekly or phase builds.
- Ad Hoc for a stable daily build if you do not want 90-day TestFlight expiry.
- Build expires after 90 days (TestFlight) or the provisioning year (Ad Hoc); keep a rolling build.
- Collect feedback in a notes file and a mailto link; no analytics by default.

### Distribution options

| Option | Requirements | Use |
|---|---|---|
| TestFlight | App Store Connect, light review | Personal iteration, friends |
| Ad Hoc | Device UDIDs, 100 devices/year | Private stable build |
| Unlisted App Store | App Review, link-only | Personal/friends without 90-day rebuilds |
| Public App Store | App Review, privacy policy, support | Product |
| Custom Apps (Apple Business Manager) | Organization | Internal distribution |

For personal use, TestFlight or an unlisted app is enough. If you want friends to use it without 90-day rebuilds, unlisted/App Store is better.

### App Store readiness (only if releasing)

- Privacy policy and support URL.
- Privacy manifest (photo library, local network if gallery, diagnostics).
- Screenshots and preview video.
- Export compliance (encryption).
- Licenses/attribution (LUTzy MIT, fonts, any LUTs).
- Age rating, category (Photo & Video).
- Review notes explaining why photo access is needed and that nothing is uploaded.

---

## 14. Backlog (epics and sample stories)

### Epic: Agent infrastructure

- As the director, I can give an agent a task and get a tested diff with command output.
- As the director, I can run the full test suite in one command.
- As the director, I can see which plan doc governs a module.

### Epic: Ingest

- As a user, I can connect my camera or card and see pairs, unpaired files, and duplicates before committing.
- As a user, I can resume an interrupted import without duplicates.
- As a user, I can browse and share JPEGs while the RAWs are still copying.
- As a user, I can unplug the camera and format the card without breaking my project.

### Epic: Match

- As a user, I can match one photo and see a quality rating.
- As a user, I can match a whole shoot and review the ones that need attention.
- As a user, I can adjust match strength and remove the match.
- As a user, I can apply a recipe when there is no JPEG.

### Epic: Edit

- As a user, I can adjust exposure/tone/color and see it immediately.
- As a user, I can crop/rotate/straighten/flip without losing the original, with rule-of-thirds and Fibonacci-spiral guides.
- As a user, I can undo/redo and trust autosave.

### Epic: Share

- As a user, I can select 15 photos and share them with a preset in three taps.
- As a user, I can add a watermark and strip GPS.
- As a user, I can retry a failed share without re-rendering.

### Epic: Print

- As a user, I can print a 4x6 on the Selphy.
- As a user, I can make an 8-page A4 zine and fold it.

### Epic: Trust

- As a user, I never lose an edit or an original.
- As a user, I can export a project backup and restore it.

### Epic: App Store (optional)

- As a new user, I can onboard without a manual.
- As the maintainer, I can support and update the app without drowning.

---

## 15. Decision gates

| Gate | Question | If no |
|---|---|---|
| G-2 | Have you measured two weeks of real review/device hours? | Do not commit to a calendar date; keep scope flexible and reforecast after Phase 1. |
| G-1 | Can the agent loop produce a tested, reviewable, ponytail-compliant diff from the contract? | Fix `AGENTS.md`/task size/CI before building more. |
| G0 | Is the match good enough? | Pivot to recipe/parametric; reconsider scope. |
| G1 | Is ingest reliable on both devices? | Change reader or cable; use the folder picker; bring Photos import forward; delay. |
| G2 | Is the editor fast enough? | Lower preview resolution; simplify tools; optimize. |
| G3 | Is sharing actually faster? | Cut steps; default preset; measure with a stopwatch. |
| G4 | Is it reliable enough for a real event? | Extend hardening; add tests; don't ship. |
| G5 | Is print worth it? | Keep as a separate small feature; don't block MVP. |
| G6 | Is the App Store worth the support burden? | Stay personal/unlisted; don't submit. |

---

## 16. What could compress the schedule

- Use LUTzy’s extractor as-is (MIT) and defer the parametric fit.
- Start with the folder picker only; add plug-in import once it is proven. (Photos already moved to v1.1, D-026.)
- Ship JPEG-only share passthrough before full RAW rendering.
- Use system share sheet only; skip Shared Albums/local gallery.
- Use a simple 17³ LUT and bin+fill; skip lattice regression.
- Use the iPad as the first device; add the iPhone share flow next.
- Let agents write tests/snapshots while you do device testing.
- Use local Qwen4 for boilerplate/tests/docs; reserve Claude for hard reasoning/debugging.
- Batch Claude prompts and reuse context; avoid re-reading the whole repo.
- Keep the personal scope: no onboarding, accounts, cloud, or App Store prep.

## What could expand it

- App Store release, onboarding, support, privacy.
- iCloud sync.
- Local web gallery.
- Full RAW editing (masks, healing).
- Android/web.
- Wireless RAW ingest.
- Print color management/CMYK.
- Agent rework from vague tasks or giant diffs.
- Claude Code usage limits or context-window thrash.
- Review capacity lower than expected (the most likely schedule risk).

---

## 17. Recommended first release

Call it **0.1 “Match”**:

- Import by cable or card reader.
- Pair.
- Match + strength + quality.
- Six light controls + crop/rotate/straighten/flip + thirds/Fibonacci guides.
- Export full-res.
- Event share preset with watermark/resize/GPS.
- TestFlight/Ad Hoc.

No print, no sync, no recipe calibration, no App Store. Use it for three real events. Then decide what to build next based on what actually annoyed you.
