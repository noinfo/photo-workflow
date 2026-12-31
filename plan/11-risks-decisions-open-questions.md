# 11 — Risks, Decisions, and Open Questions

Status: Draft v0.6 · 2026-12-26

---

## 1. Risk register

Likelihood/impact: Low / Medium / High. Owner is the person who should act, not the person to blame.

| ID | Risk | Likelihood | Impact | Mitigation | Trigger |
|---|---|---|---|---|---|
| R-001 | RAW-to-JPEG match is not good enough on real recipes | Medium | High | Spike first; port LUTzy; multi-pair recipes; honest quality labels; parametric fallback | Mean ΔE00 > 3 on the golden set |
| R-002 | DRO/local tone mapping makes the match visibly different | High | Medium | Recommend DRO off; optional local contrast approximation; lower confidence; document | Visual mismatch in high-DRO pairs |
| R-003 | Apple's RAW decoder changes across iOS versions | Medium | High | Pin decoder version; store it per match; re-match action; regression tests | ΔE drift after OS update |
| R-004 | Cable or card-reader import is flaky on iPhone/iPad | Medium | High | Hardware test list in 05 §11; folder picker fallback; per-file resume; clear errors | Unmounts/errors in the field |
| R-005 | Photos/iCloud splits or hides RAW+JPEG pairs (v1.1) | Medium | Medium | PhotoKit resource inspection; timestamp pairing; "download originals"; manual pair | Pairs show as separate assets |
| R-006 | Storage pressure, because every import copies all originals | High | Medium | Size shown before import; per-project usage; export and remove finished projects; preview cache eviction | Free space low |
| R-007 | Performance/thermal issues on the target devices | Medium | Medium | Reference-device tests; 2048px previews; bounded concurrency; performance budgets | Slider lag/throttling |
| R-008 | Scope creep into a full editor/DAM | High | High | Non-goals; roadmap gates; MVP definition; say no | New feature requests before MVP |
| R-009 | Legal/IP issue with recipes/presets/names | Medium | High | Don't bundle third-party recipes; import user files; nominative use; trademark check; "film looks" wording | Cease-and-desist or App Review rejection |
| R-010 | App Store review rejects photo/local-network features | Low | Medium | Clear purpose strings; privacy policy; no upload; local network explanation; test review notes | Rejection |
| R-011 | Color management bugs (double gamma, wrong ICC) | Medium | High | Explicit spaces; golden tests; ICC fixtures; visual review | Skin/sky shifts, clipped colors |
| R-012 | Export corrupts/omits metadata | Medium | Medium | `CGImageDestination` tests; verify readback; policy tests | Missing copyright/GPS |
| R-013 | Share sheet/services compress or strip metadata | High | Low | Warn; use file URLs; test top services; provide "Save to Files" alternative | User reports quality loss |
| R-014 | Zine prints wrong/upside down | Low | High | Verified imposition; print/fold test; edge ticks; first-time user test | Page order wrong |
| R-015 | Selphy color is poor via AirPrint | Medium | Medium | Test print; output preset; Canon app fallback | Prints too dark/saturated |
| R-016 | Solo maintainer burnout/bus factor (agent fatigue, review backlog) | Medium | High | Modular code; docs; tests; CI; realistic schedule; consider a contractor for hard modules | Slipping milestones |
| R-017 | Wireless RAW expectation mismatch | High | Medium | Be explicit: the RX100 VII A sends JPEG only; wireless RAW is parked (D-027) | User asks "why can't it just send RAW?" |
| R-018 | iOS background limits break long exports | High | Medium | Foreground guidance; BGContinuedProcessingTask; persistent outbox; resume | Export pauses when backgrounded |
| R-019 | Database migration bug loses edits | Low | High | Backup before migration; migration tests; forward-only; project bundle | Crash after update |
| R-020 | Third-party LUT format/size incompatibility | Medium | Low | Validate `.cube`; support 17/33/65; clear errors | Import fails |
| R-021 | AI-agent code quality: invented APIs, overfit tests, skipped errors | High | High | Small task briefs; tests as contract; CI; separate review agent; human merge gate | Repeated red CI/rework |
| R-022 | Agent context drift / inconsistent architecture | High | Medium | `AGENTS.md`; module boundaries; one module per task; ADRs; no giant diffs | Duplicate helpers, boundary violations |
| R-023 | Human bottleneck: review, device testing, color judgment | High | High | Weekly device loop; golden set; task size limits; accept a longer calendar | Backlog of unreviewed diffs |
| R-024 | App Store later changes requirements/support load | Medium | Medium | Keep architecture product-ready; defer onboarding/privacy/support; budget 4–8 weeks | Release decision made late |
| R-025 | Agent-generated security/privacy mistake (secrets, file deletion) | Low | High | No credentials in prompts; CI secret scan; review destructive diffs; sandbox | Secret in repo/log |
| R-026 | Limited Claude usage / local context window causes task thrash | High | High | Route small tasks to Qwen4; reserve Claude for hard reasoning; small file sets; escalate after two loops; batch prompts | Repeated context overflow/quota stalls |
| R-027 | Review capacity lower than expected, so the calendar slips | High | High | Measure two weeks; reforecast; minimum cadence; cut scope (Files-only, iPad-first, JPEG-share-first) or hire help | Review backlog; missed device sessions |
| R-028 | Parallel worktrees start too early, causing conflicts/duplicate abstractions | Medium | Medium | Single-agent first; §5.1 readiness checklist; two agents max; merge queue; human integrator | Merge conflicts/rework spike |

### Added 2026-12-26

| ID | Risk | Likelihood | Impact | Mitigation | Trigger |
|---|---|---|---|---|---|
| R-029 | The app's copy is the only copy after the card is formatted, and is lost with the device, app, or project | Medium | High | Never suggest formatting after import; plain warning on removal; bundle export with originals | User formats the card without a backup |
| R-030 | `ImageCaptureCore` does not list files from these cameras by cable (a card reader works on the iPad) | Medium | Medium | Test first; folder picker fallback; try both USB modes | Empty file list in the spike |

### Top four

1. **R-001/R-002** — the match is the product. De-risk first.
2. **R-004/R-005** — ingest is the daily friction. Make it boringly reliable.
3. **R-021/R-022/R-023/R-026/R-027** — the agent loop must produce reviewed, tested, small diffs, and your review capacity is the real schedule input; otherwise speed becomes rework.
4. **R-009** — legal/IP can kill distribution. Keep recipes user-owned.

---

## 2. Decision log

Statuses: Proposed / Accepted / Superseded.

| ID | Decision | Status | Rationale | Date |
|---|---|---|---|---|
| D-001 | Build a focused native app; do not rebuild a full RAW editor or DAM | Proposed | Differentiation is the match + workflow; scope control. | 2026-12-22 |
| D-002 | Use the camera JPEG as a per-image reference; derive a color/tone transform for the RAW | Proposed | Handles auto WB/exposure and the actual recipe; better than generic profiles. | 2026-12-22 |
| D-003 | SD-card-first ingest; wireless JPEG is complementary | Superseded by D-023 | Sony apps can't send RAW from A6400/RX100 VII; SD is fast/reliable. | 2026-12-22 |
| D-004 | Local-first; no cloud dependency or account for the MVP | Proposed | Privacy, speed, reliability; sync later. | 2026-12-22 |
| D-005 | Reference originals by default; optional consolidate | Superseded by D-022 | Balances storage and reliability; user chooses. | 2026-12-22 |
| D-006 | SQLite/GRDB as system of record | Superseded by D-032 | Migrations, queries, bulk performance, testability. | 2026-12-22 |
| D-007 | Port the MIT LUTzy reverse-LUT extractor for the MVP | Proposed | Proven approach; saves weeks; MIT-compatible. | 2026-12-22 |
| D-008 | Share camera JPEG untouched when no edits; render from RAW when edited | Proposed | Avoids unnecessary re-encode; respects the camera look. | 2026-12-22 |
| D-009 | Printing is a later phase; Selphy via AirPrint; A4 zine template | Proposed | Focus MVP on import/match/edit/share. | 2026-12-22 |
| D-010 | Personal TestFlight/Ad Hoc first; App Store or unlisted only if you choose to release | Accepted | Fast iteration; distribution optional; no App Store tax on the MVP. | 2026-12-22 |
| D-011 | No analytics, no photo upload, no account by default | Proposed | Privacy; the user is the first customer. | 2026-12-22 |
| D-012 | Design personal-first but keep architecture product-ready | Accepted | Avoid a throwaway; distribution remains possible. | 2026-12-22 |
| D-013 | Optimize for iPhone 16 Pro + iPad Pro 12.9" M1; iOS 26+; broaden later if releasing | Accepted | Matches the actual gear; avoids premature compatibility work. | 2026-12-22 |
| D-014 | Use a 17³ LUT per image, 33³ for recipes | Proposed | Storage vs quality; 17³ is ~29 KB/image. | 2026-12-22 |
| D-015 | No bundled third-party recipes/presets | Proposed | IP respect; user imports their own. | 2026-12-22 |
| D-016 | AI agents write most code; the human owns specs, review, device/color testing | Accepted | Leverages agent speed while keeping quality gates human. | 2026-12-22 |
| D-017 | Keep the MVP personal: no onboarding, accounts, cloud, or App Store prep until after it is trusted | Accepted | Focus; release prep is a separate phase. | 2026-12-22 |
| D-018 | Route agent work by difficulty/context: local Qwen4 for small tasks, Claude Code for hard reasoning/review | Proposed | Current tooling has limited usage/context; routing preserves the expensive model for hard work. | 2026-12-22 |
| D-019 | Start single-agent; add parallel worktrees only after the loop, CI, and module boundaries are stable | Proposed | Parallelism before readiness creates conflicts and review backlog. | 2026-12-22 |
| D-020 | Adopt the `ponytail` skill as the default coding style in `AGENTS.md` (level: full) | Accepted | Smallest complete change, no speculative extras, prove it with a test; counters agent overbuilding. | 2026-12-22 |
| D-021 | Include crop/rotate/straighten/flip and rule-of-thirds + Fibonacci-spiral guides in the MVP editor | Accepted | The user asked for these as basic editing tools; they are composition-critical, not advanced effects. | 2026-12-22 |
| D-022 | Every import copies all originals to the device, JPEGs first, then RAWs; no "leave on card" mode | Accepted | Chosen by the user. Survives an unplugged or formatted card; works the same for cable, reader, and wireless. | 2026-12-26 |
| D-023 | Version 1 imports by USB cable or card reader with as few steps as possible; wireless follows later through the same source contract | Accepted | Chosen by the user. RAW needs a cable or reader on most of the cameras; planning for wireless now keeps it cheap. | 2026-12-26 |
| D-024 | Pair automatically only when name, camera, and capture time agree; otherwise ask | Accepted | Removes the 10-second rule that contradicted "never pair across capture times"; safe for bursts. | 2026-12-26 |
| D-025 | Quick duplicate check before copying, full SHA-256 while copying; import progress lives only in the database | Accepted | The review sheet appears without reading every file; no second record that can disagree. | 2026-12-26 |
| D-026 | Import from Apple Photos moves from the MVP to v1.1 | Accepted | The user imports by cable or reader; saves MVP time. | 2026-12-26 |
| D-027 | RX100 VII A is the reference camera for import; wireless means "Send to Smartphone" (JPEG), and "Send to Computer" (RAW) is parked | Accepted | It is the user's most used camera and does not offer "Send to Computer". | 2026-12-26 |
| D-028 | JPEGs sent over Wi-Fi are joined automatically by their RAWs when the camera or card is next plugged in | Accepted | Chosen by the user. Fast sharing at the event without a second, separate library later. | 2026-12-26 |
| D-029 | Fit and apply the match in encoded Display P3 instead of sRGB | Accepted | Vivid RAW reds and greens lie outside sRGB and were cut off before the fit could learn them. Seen in the RX100 VII A match test. Changes 04 §6.1. | 2026-12-28 |
| D-030 | Follow the color cube with two steps that need the camera JPEG: detail and noise by area, then a local color correction | Accepted | One cube per photo cannot treat two things with the same RAW color differently, and the camera does. Does not carry over to RAW-only photos, so recipe profiles (04 §3.2) stay less exact. For edits on top, both are kept as a gain map from the unedited photo (09). | 2026-12-28 |
| D-031 | Editing on top of the match happens in this app; the match is a separate, removable layer on the untouched RAW, with the user's edits alongside it. Carrying the match over to another editor (Lightroom Classic today) is a possible later addition | Accepted | The match is the starting point for the user's own developing, not the finished file. Exposure and white balance on top were tested on real A6400 RAWs (09, Match spike status). | 2026-12-28 |
| D-032 | Use the system's SQLite through a small layer of our own instead of GRDB | Accepted | The import needs a handful of queries; no dependency to keep up to date, and the import logic can be tested on Linux. Move to GRDB if live queries or complex migrations are needed. Changes D-006. | 2026-12-29 |
| D-033 | Open RAWs at full size with Apple's RAW 9 decoder where the system offers it (from iPadOS 27 on), the match and the 2048 px preview stay on RAW 8 | Proposed | RAW 8 showed several times the noise of the camera JPEG at full size, and edits brought back what the match had removed. RAW 9 removes noise before the edits; on the iPad, dark areas of RX100 VII A photos looked cleaner than the JPEG. Costs about 3 s once per photo on an M1. | 2026-12-31 |

### Decisions we are not making yet

- App Store listing type (public vs unlisted) and timing.
- Subscription vs one-time purchase (only if released).
- iCloud sync architecture.
- Whether copied originals are part of the device's iCloud backup.
- Local web gallery vs cloud gallery.
- Whether to support Android/web.
- Whether to add a bundled RAW decoder (LibRaw) if Apple's is insufficient.

---

## 3. Open questions for you

These change the plan; defaults are in brackets.

### Q1. Personal tool or product? — Answered

- **Answer:** personal first; App Store later only if it earns it.
- **Effect:** MVP skips onboarding, support, pricing, privacy policy, and App Store review. Architecture stays product-ready; release prep is Phase 6 if you choose it.

### Q2. Who writes the code? — Answered

- **Answer:** AI agents mostly; you direct, review, install builds, and judge photos.
- **Effect:** the repo must be agent-legible; task briefs and tests are part of the product. See [14-ai-agent-development.md](14-ai-agent-development.md).

### Q3. Exact devices and iOS versions? — Answered

- **Answer:** iPhone 16 Pro and iPad Pro 12.9" (M1), iOS 26+.
- **Effect:** optimize for these; do not spend MVP time on older hardware. Broaden only for an App Store release.

### Q4. Do you own the RAW presets (Lightroom/Capture One)?

- **Why it matters:** whether we can build a RAW-only recipe path from them (with your permission) or rely on `.cube` LUTs/calibration.
- **Default:** assume yes, but do not bundle; import user-created LUTs.

### Q5. How do you get files off the card today? — Answered

- **Answer:** as directly as possible: USB-C to micro-USB cable or card reader. Wireless in the style of Imaging Edge Mobile is wanted later.
- **Effect:** D-022, D-023. The RX100 VII A is the most used camera and comes first (D-027).

### Q6. Do you want iPhone↔iPad sync in year one?

- **Why it matters:** architecture (CloudKit vs project bundle), schedule, conflict handling.
- **Default:** no; project bundle export/import first.

### Q7. What does "basic RAW processing" include?

- **Why it matters:** editor scope and schedule.
- **Default:** MVP = exposure, WB, highlights/shadows/whites/blacks, contrast, saturation, vibrance, crop/rotate/straighten/flip with rule-of-thirds and Fibonacci-spiral guides. v1.1 = lens correction, sharpening, NR.
- **If you need masks/healing:** this becomes a different product; consider Lightroom/Affinity for those.

### Q8. Watermark: text, logo, or both?

- **Why it matters:** asset model and UI.
- **Default:** both; text default, logo optional.

### Q9. Which A4 printer/paper for zines?

- **Why it matters:** color/paper tests and print presets.
- **Default:** any AirPrint inkjet; test with 120–160 gsm matte.

### Q10. Do you want video later?

- **Why it matters:** it is a separate product with different storage/editing/share needs.
- **Default:** no.

### Q11. How many hours per week can you give to review, device testing, and agent direction? — Answered

- **Answer:** currently unknown.
- **Effect:** 15–20 h/week is only a planning placeholder. Measure two weeks of real work and reforecast before committing to a date. The minimum viable cadence is ~3 × 30 min review/week + one 2-hour device session/week; below that, cut scope or hire help.

### Q12. Which agent toolchain will you use? — Answered

- **Answer:** tool-agnostic, with a current stack of Claude Code (paid, limited usage) and local Qwen4 (limited context); route by task difficulty/context.
- **Effect:** `AGENTS.md` is the contract; Claude handles hard reasoning/review, Qwen4 handles small well-scoped tasks, open-weight models are for drafts/experiments. See [14-ai-agent-development.md](14-ai-agent-development.md) §1.1–1.2.

### Q13. When do you want to decide on the App Store?

- **Why it matters:** release prep is 4–8 weeks and adds support/privacy obligations.
- **Default:** after three real events with the personal build.
- **If earlier:** start Phase 6 in parallel only after the match/ingest are stable; do not let it delay the MVP.

### Q14. What are the Claude Code usage limits or monthly budget?

- **Why it matters:** it determines how much hard reasoning/debugging you can delegate versus reserve for yourself.
- **Default:** treat it as constrained; reserve Claude for architecture, hard debugging, and review.
- **If tight:** use local Qwen4 for tests/docs/boilerplate; batch Claude prompts; consider a contractor for the hardest module.

### Q15. When do you want to try parallel worktrees?

- **Why it matters:** parallel agents multiply review and merge work; doing it too early creates conflicts and duplicate abstractions.
- **Default:** only after the single-agent loop, CI, and module boundaries are stable; see [14-ai-agent-development.md](14-ai-agent-development.md) §5.1.
- **If now:** start with two agents on disjoint modules, a merge queue, and a measured rework check.

---

## 4. Legal and IP notes

- **Recipes/presets:** Veres Deni Alex's recipes and RAW presets are his work. The app may store the user's own settings and import the user's own `.cube` LUTs. It must not bundle, redistribute, or reverse-engineer his paid presets without a license. If the app ships with any recipe, get written permission and attribution.
- **Sony:** "Sony", "Alpha", "RX100", "A6400" are trademarks. Use them descriptively ("works with Sony ARW files"), not in the app name or logo, and include a disclaimer of affiliation.
- **Fujifilm/"film simulation":** "Film simulation" is strongly associated with Fujifilm. Prefer "film look" or "recipe look" in marketing. Descriptive use in documentation is fine; a product name that implies Fujifilm affiliation is not.
- **LUTzy:** MIT license. If we port code, include the copyright notice and license text in the app's licenses screen and repo. Verify the exact license file in the repository before shipping.
- **Sample images:** use your own or consented images for the App Store and docs. Do not use third-party photos without a license.
- **Privacy:** if the App Store release happens, a privacy policy is required. The app should be able to say "photos never leave your device" truthfully. If cloud sync/gallery is added, update the policy and the privacy manifest.
- **Printers:** Canon/Selphy names are trademarks; use them descriptively. No vendor SDK is required for AirPrint.

---

## 5. What would make us stop or pivot

| Signal | Pivot |
|---|---|
| Match mean ΔE00 > 3.5 after tuning on 50+ pairs | Pivot to recipe/parametric profiles; consider a different core value. |
| Ingest fails > 5% of the time on the target devices | Change device/reader; make Photos-first; delay. |
| Editor cannot hit < 100 ms slider latency | Simplify preview (lower res, fewer stages) or raise the device floor. |
| Users don't share from the app; they export to Lightroom/Instagram | Re-evaluate the share value; maybe the app is an ingest/match preprocessor. |
| Legal/IP blocks distribution | Keep it personal; remove any bundled recipes/names. |
| The agent loop produces repeated rework or unreviewable diffs after two iterations | Stop adding agents; shrink tasks, strengthen `AGENTS.md`/tests, or bring in a human iOS developer for the hard module. |
| The app is slower than the old workflow | Measure; cut steps; if still slower, stop. |

---

## 6. Assumption log

| Assumption | Confidence | How to validate |
|---|---|---|
| The camera JPEG is the look the user wants | High | User confirmation; golden set. |
| RAW+JPEG pairs share a basename | High | Card inspection. |
| Apple RAW supports both cameras | High | Apple list; device test. |
| `CIRAWFilter` neutral render is stable enough | Medium | Spike across iOS versions. |
| Cable and card reader work reliably on both devices | Medium | 05 §11. |
| `ImageCaptureCore` lists and fetches files from a card reader | High | Worked on the iPad on 2026-12-29 (05 §11); iPhone open. |
| `ImageCaptureCore` lists and fetches files from these cameras by cable | Low | 05 §11, test 9. |
| Photos exposes both resources | High | PhotoKit test. |
| A 17³ LUT is enough for per-image storage | Medium | Visual comparison vs 33³. |
| The user will accept a quality label instead of perfection | Medium | Personal dogfood. |
| AirPrint to Selphy is good enough | Medium | Print test. |
| Zine template folds correctly | High | Print/fold test. |
| AI agents can produce tested, reviewable diffs from the task contract | Medium | Phase 0 agent spike; rework rate. |
| The human can sustain 15–20 h/week of review/device testing | Low | Actual two-week log; adjust scope if not. |
| Claude Code usage is sufficient for the hard tasks | Medium | Track quota/stalls; route to Qwen4. |
| Local Qwen4 can handle small tasks within its context window | Medium | Model-routing pilot; escalate after two loops. |
| Parallel worktrees are worth the integration overhead | Low | Only after §5.1 checklist; measure rework. |
| The iPhone 16 Pro and iPad Pro M1 meet the performance targets | High | Spike + Instruments. |

---

## 7. Change control

- New scope enters through the roadmap, not by accretion.
- A decision that changes the architecture gets a new D-xxx entry and a short note in the affected doc.
- A risk that materializes gets an incident note and a test.
- The README's key decisions table stays in sync with this document.
- At each phase gate, review this document and close/retire risks.

---

## 8. The one risk that matters most

If the match is not visibly better than a generic camera-matching profile, the product has no reason to exist. Everything else can be fixed with time; this cannot. Spend the first two weeks proving it, with real files from your cameras and your recipes, and be willing to walk away from the idea if the evidence says so.

The second risk is execution: an agent-first build can generate a lot of code that looks plausible and is not. The Phase 0 agent spike is not optional. If the loop cannot produce a small, tested, reviewable diff from the contract, fix the loop before building the app.
