# 02 — Workflows and Requirements

Status: Draft v0.6 · 2026-12-26

This document turns the vision into concrete user flows and testable requirements. If a requirement is not here, it is either out of scope or a detail in another document.

---

## 1. Current workflow (as described)

### At an event

1. Shoot RAW+JPEG with a film recipe.
2. Want to send a few photos to people nearby.
3. Open Sony's app, connect to the camera, select JPEGs, wait for Wi-Fi transfer.
4. If a RAW is needed, it is not available; the app converts it to JPEG.
5. Share from Photos, usually with no resize/watermark preset.
6. Later, at home, import the card to a computer, find the matching RAWs, and edit them by hand to approximate the JPEG look.
7. Export again, share again, maybe print.

**Pain points:** duplicate work, split libraries, RAW/JPEG mismatch, slow wireless, no event-specific share preset, no reliable watermark/resize, no print path.

### At a desk

1. Remove the card, insert it into a reader.
2. Import to Photos or a folder.
3. Open a RAW editor; apply a preset or camera-matching profile.
4. Adjust each image to match the JPEG.
5. Export JPEGs, resize, watermark in another tool.
6. Upload/share.

**Pain points:** the camera-matching profile is generic, not per image; the JPEG is the actual reference; the export/share steps are disconnected from the edit.

---

## 2. Target workflows

### W1 — Event quick share (primary)

**Goal:** from card to 15 shared photos in under 10 minutes, ideally under 5.

1. Connect the camera by USB cable, or insert the card into the reader.
2. Open the app. It shows what is connected and how many photos are new.
3. Check the review sheet: 84 new pairs, 3 unpaired RAWs, 1 already imported, 0 errors.
4. Tap "Import". JPEGs copy first, so the grid fills in and camera JPEGs can be shared right away.
5. RAWs follow. Unplug when the app says every file is copied and checked.
6. Tap "Match all" (or it runs automatically if enabled). Progress is visible; the app flags low-confidence pairs.
7. Review the grid: filter "Needs attention" (3), fix exposure/crop on two, accept the rest.
8. Select 15–20 photos. Tap "Share".
9. Choose "Event share" preset: 2048px long edge, JPEG q82, watermark on, GPS off, filenames `2026-12-22-Event-001.jpg`.
10. Preview the first/last image, tap "Share", choose AirDrop/Messages/Files.
11. The outbox shows "18 ready"; share sheet opens; after sending, mark as shared.

**Target time:** 4–8 minutes for 80 pairs on an iPad; 6–12 minutes on an iPhone.

### W2 — Desk edit and archive

1. Import the camera or card into a project; everything is copied.
2. Match all; review low-confidence pairs.
3. Edit keepers: exposure, WB, tone, crop/rotate/straighten; apply a look to a batch.
4. Export full-resolution JPEG/HEIF to Photos/Files.
5. Export a project bundle including originals for backup.
6. Format the card in the camera only after verifying the import and the backup.

**Target:** 100 pairs imported in under 2 minutes; 100 matched in under 2 minutes on iPad; export 20 full-res images in under 1 minute.

### W3 — RAW-only or missing JPEG

1. Import RAW-only files.
2. The app offers "Apply recipe" instead of "Match JPEG".
3. Choose a saved recipe profile (calibrated earlier from pairs) or a `.cube` LUT.
4. Adjust exposure/WB per image; the recipe handles the base look.
5. Match strength and basic edits as usual.
6. If no recipe exists, the app suggests "Calibrate from pairs" and explains how.

**Target:** a RAW-only shoot is usable in under 2 minutes, with a clear warning that the look is a recipe approximation, not a per-image match.

### W4 — Print a zine (later)

1. Select 8 photos from a project (cover + 7).
2. Open "Print → Zine".
3. The app lays them out on one A4 landscape sheet: pages 5/4/3/2 upside down on top, 6/7/8/1 on the bottom.
4. Add optional captions/page numbers; choose safe margin and marks.
5. Preview the folded result; export PDF or print via AirPrint.
6. Fold, cut the center slit, push the ends together, flatten.

**Target:** a printable zine PDF in under 5 minutes; one test print folds correctly on the first try.

### W5 — Selphy 4x6 (later)

1. Select a photo; open "Print → 4x6".
2. Choose borderless/bordered, caption/watermark off, fit/fill.
3. Preview; print via AirPrint to the CP1500.
4. The app shows print status and allows a reprint.

**Target:** one print in under 30 seconds after the printer is configured.

---

## 3. Workflow details and edge cases

### 3.1 Import sources

| Source | What it gives | RAW? | Reliability | Role |
|---|---|---|---|---|
| Card reader (USB-C) | Exact files, RAW+JPEG | Yes | To test | Version 1 |
| Camera USB cable | Exact files, RAW+JPEG; slower | Yes | To test | Version 1 |
| Folder picker in Files | Exact files, folder structure | Yes | To test | Version 1 fallback |
| Photos library via PhotoKit | Managed assets, RAW+JPEG resources, iCloud | Yes (may download) | iCloud-dependent | v1.1 |
| AirDrop/Files from Mac | Whatever is sent | Yes | High | v1.1 |
| Wi-Fi "Send to Smartphone" | JPEG only; RAW converted to JPEG | No | To test | Later |
| Wi-Fi "Send to Computer" | RAW+JPEG (reported, A6400); not on the RX100 VII A | Yes | To test | Parked |

### 3.2 Pairing rules

Pair automatically only when file stem (case-insensitive), camera, and capture time (within 2 seconds) all agree. Ask in every other plausible case. Details: [05-import-transfer-storage.md](05-import-transfer-storage.md) §4.

- **Exact:** all automatic conditions hold.
- **Manual:** user-selected pair.
- **Ambiguous:** plausible candidates; the user is asked.
- **Unpaired:** no candidate; show a badge and a "Pair" action.

Never silently pair across different capture times or cameras. A wrong pair is worse than an unpaired RAW.

### 3.3 Match edge cases

| Case | Behavior |
|---|---|
| No JPEG for a RAW | Offer recipe LUT / manual edit; mark "unmatched". |
| JPEG but no RAW | Treat as a normal JPEG asset; editable with JPEG adjustments later (not MVP). |
| Aspect ratio differs > 1% | Refuse automatic match; explain (crop/digital zoom/rotation) and offer manual crop or recipe. |
| Rotated JPEG | Apply EXIF orientation before sampling; match normally. |
| Adobe RGB JPEG | Convert with ICC to sRGB for match; output sRGB unless user chooses otherwise. |
| S-Log/HLG JPEG | Warn that the JPEG is a log/HDR look; match as-is but recommend a view transform; low confidence. |
| DRO on | Match global tone/color; warn that local DRO is not fully reproducible; suggest DRO off for future shoots. |
| Monochrome recipe | LUT can map color to gray; hue edits are lost; show a B&W badge. |
| Corrupt/truncated file | Skip with a clear error; never crash; offer "remove from project". |
| Duplicate import | Hash match; offer skip/replace/keep both. |
| iCloud-only asset | Download with progress; allow cancel; show offline state. |
| Card ejected mid-import | Pause, mark incomplete, allow resume after reinsert. |

### 3.4 Editing edge cases

- Crop after match: the LUT is pixel-local, so color remains valid. No re-fit needed.
- Rotate after match: same.
- Copy adjustments to a different camera/recipe: copy the manual adjustments, not the per-image LUT. Warn.
- Apply a per-image LUT to another photo: disallow or label "reference-specific"; per-image LUTs are not reusable looks.
- Reset: revert to neutral RAW, or revert to matched RAW? Offer both: "Reset adjustments" and "Remove match".
- Undo across app restart: persist the edit history or at least the last stable state; document the guarantee.

### 3.5 Sharing edge cases

- No edits: share the camera JPEG untouched by default (no re-encode, no quality loss).
- Edited: render from RAW with the edit stack; export JPEG q90+.
- Watermark on a camera JPEG: re-encode at q95; preserve metadata where possible.
- GPS: stripped by default for shares; originals untouched.
- Large batch: 100 photos may exceed share-sheet practicality; suggest 20–30 or a local gallery (later).
- Share sheet fails/cancels: files stay in the outbox; retry without re-rendering.
- Duplicate share: mark "shared" with a timestamp; warn on re-share.

---

## 4. Functional requirements

Priority: **P0** = MVP, **P1** = v1.1, **P2** = later.

### 4.1 Projects and library

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| LIB-01 | Create/open/rename/archive projects | P0 | Project persists across launches; archive hides without deleting. |
| LIB-02 | Project grid with cover, counts, last edited, camera(s) | P0 | Loads 1,000 assets in < 0.8 s. |
| LIB-03 | Filter by paired/unpaired/matched/needs attention/edited/shared | P0 | Filters compose; counts match. |
| LIB-04 | Sort by capture time, filename, import order | P0 | Stable, locale-aware. |
| LIB-05 | Multi-select, select all, select range | P0 | Works with 1,000 items without lag. |
| LIB-06 | Remove from project (never touch the camera, card, or Photos) | P0 | Confirmation says the app's own copy is deleted, shows its size, and offers an export first. |
| LIB-07 | Project bundle export/import | P0 | Bundle restores edits/LUTs on another device; originals optional. |
| LIB-08 | Ratings/flags | P1 | Persist; filter. |
| LIB-09 | Duplicate/visual similarity grouping | P2 | Does not block UI. |

### 4.2 Import and pairing

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| IMP-01 | Import from a camera on a USB cable or a card reader | P0 | Plug in, review, import; folder picker as fallback; handles 1,000 files. |
| IMP-02 | Import from Photos with PhotoKit | P1 | Retrieves RAW and JPEG resources for a pair. |
| IMP-03 | Pair RAW+JPEG by name, camera, and capture time | P0 | 99%+ exact on the golden card, zero wrong pairs; asks about the rest. |
| IMP-04 | Show paired/unpaired/duplicate/error states | P0 | Counts match the scan; no silent skips. |
| IMP-05 | Detect duplicates | P0 | Quick check before copying, SHA-256 while copying; re-importing the same card adds nothing. |
| IMP-06 | Copy all originals, JPEGs first, and verify each copy | P0 | JPEGs usable before RAWs finish; everything works with the camera and card gone. |
| IMP-07 | Resume interrupted import | P0 | Reconnect, tap resume; no duplicates/loss. |
| IMP-08 | Generate thumbnails/proxies in background | P0 | Grid usable before proxies finish. |
| IMP-09 | Extract metadata (camera, lens, date, orientation, ICC, GPS) | P0 | Displayed correctly; used for pairing/filtering. |
| IMP-10 | Never modify/delete source files | P0 | Card and Photos are read-only; verified by test. |
| IMP-11 | Import from AirDrop/Files share sheet | P1 | Opens the app with files; same pairing. |
| IMP-12 | Watch a folder for new files | P2 | Optional; not required. |
| IMP-13 | Join a RAW to a JPEG imported earlier | P0 | Same project, one photo, shared marks and edits kept; the JPEG is not copied again. |
| IMP-14 | Wireless import from Sony cameras | P2 | Uses the same review, pairing, and verification as version 1. |

### 4.3 Matching

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| MAT-01 | One-tap match for the current pair | P0 | Produces a matched preview in < 2.5 s iPad / < 3.5 s iPhone. |
| MAT-02 | Batch match a selection/project | P0 | 100 pairs < 2 min iPad; progress/cancel. |
| MAT-03 | Match strength 0–100% | P0 | 0 = neutral RAW, 100 = full match; smooth. |
| MAT-04 | Quality/confidence indicator | P0 | Good/Fair/Poor with a reason (coverage, ΔE, clipping). |
| MAT-05 | Before/after reference JPEG | P0 | Press-and-hold or split view; no accidental edits. |
| MAT-06 | Store match non-destructively | P0 | Reopen project; match persists; can remove/re-fit. |
| MAT-07 | RAW-only recipe fallback | P1 | Apply a saved recipe LUT; clear "approximate" label. |
| MAT-08 | Calibrate a reusable recipe from multiple pairs | P1 | Select 5–20 pairs; fit; validate; save with camera/recipe metadata. |
| MAT-09 | Import `.cube` LUTs | P1 | 17/33/65 sizes; validate; preview. |
| MAT-10 | Handle poor matches gracefully | P0 | Explain why; suggest re-fit/manual/recipe; never silently accept. |
| MAT-11 | Match a cropped/rotated pair | P0 | Orientation handled; aspect mismatch refused with explanation. |
| MAT-12 | Match monochrome/B&W recipes | P0 | Produces a B&W match; warns hue edits are unavailable. |

### 4.4 Editing

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| EDT-01 | Exposure (±3 EV) | P0 | Linear-light correct; no banding in 8-bit preview. |
| EDT-02 | White balance temp/tint + eyedropper | P0 | Eyedropper neutralizes a gray patch; values persist. |
| EDT-03 | Highlights/shadows/whites/blacks | P0 | Smooth, no halos at default; clipping indicators accurate. |
| EDT-04 | Contrast | P0 | Curve-based; preserves black/white points. |
| EDT-05 | Saturation/vibrance | P0 | Vibrance protects skin tones reasonably. |
| EDT-06 | Crop/rotate/straighten/flip/aspect ratios | P0 | Non-destructive; 90° rotation, flip H/V, ±15° straighten; crop handles; original recoverable. |
| EDT-07 | Non-destructive edit stack | P0 | Every change autosaves within 1 s; undo/redo 50 steps. |
| EDT-08 | Copy/paste/sync adjustments | P1 | Works across selection; excludes per-image LUT. |
| EDT-09 | HSL/color mixer | P1 | 8 channels; hue/sat/lum. |
| EDT-10 | Clarity | P0 | Local contrast; no halos at default. Texture stays P1. |
| EDT-11 | Sharpening/noise reduction | P1 | Output sharpening separate from capture sharpening. |
| EDT-12 | Lens correction/vignetting/CA | P1 | Auto where available; manual fallback. |
| EDT-13 | Histogram/clipping warnings | P0 | RGB + luma; toggle. |
| EDT-14 | Reset adjustments / remove match | P0 | Two distinct actions; confirm. |
| EDT-15 | Before/after | P0 | Press-and-hold; split view on iPad. |
| EDT-16 | Presets (built-in/user) | P1 | Create/rename/delete; preview. |
| EDT-17 | Composition guides: rule of thirds and Fibonacci spiral | P0 | Guides toggle on/off; spiral can rotate/mirror; guides are display-only and never appear in export. |

### 4.5 Sharing and export

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| SHR-01 | Select a collection and open Share | P0 | 1–100 images; selection persists. |
| SHR-02 | Longest-edge resize presets + custom | P0 | 1024/1600/2048/4096/original; no upscaling unless asked. |
| SHR-03 | JPEG quality/format control | P0 | JPEG q60–100; HEIF optional. |
| SHR-04 | Watermark text | P0 | Text, font, size, color, opacity, position, margin; preview. |
| SHR-05 | Watermark logo | P1 | PNG with alpha; scale/position; no distortion. |
| SHR-06 | Metadata policy | P0 | Strip GPS by default; preserve copyright/capture date; add credit. |
| SHR-07 | Filename pattern | P0 | `{date}-{project}-{seq}`; collision-safe. |
| SHR-08 | System share sheet/AirDrop/Messages/Files | P0 | Multiple images; progress; cancel. |
| SHR-09 | Save to Photos | P0 | Saves rendered JPEGs; originals untouched. |
| SHR-10 | Shared Album export | P1 | Adds to an existing/new shared album via PhotoKit. |
| SHR-11 | Persistent outbox + retry | P0 | Survives app kill; no re-render on retry. |
| SHR-12 | Export verification | P0 | Reads back dimensions/color/size; reports failures. |
| SHR-13 | Share camera JPEG untouched when no edits | P0 | Byte-identical except metadata policy; no re-encode. |
| SHR-14 | Local web gallery | P2 | QR join; read-only; expires; no internet. |
| SHR-15 | Print-size export | P1 | 300 ppi at target size; correct crop. |

### 4.6 Printing (later)

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| PRT-01 | Selphy CP1500 4x6 via AirPrint | P2 | Prints borderless/bordered; correct orientation. |
| PRT-02 | 4x6 layout with fit/fill/caption | P2 | Preview matches print; no unexpected crop. |
| PRT-03 | A4 8-page zine layout | P2 | Correct imposition; folds into a readable zine. |
| PRT-04 | Zine PDF export + AirPrint | P2 | 300 dpi images; vector text; marks optional. |
| PRT-05 | Fold/cut instructions | P2 | In-app steps; optional printable instruction sheet. |
| PRT-06 | Print presets/calibration | P2 | Selphy/A4 presets; test-print workflow. |

### 4.7 System and settings

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| SYS-01 | First-run permissions and SD import guidance | P0 | User can complete first import without docs; no marketing onboarding. |
| SYS-02 | Storage dashboard/cache control | P0 | Shows usage; clear cache safely. |
| SYS-03 | Diagnostics export | P0 | Logs + device info; no photos by default. |
| SYS-04 | Appearance (light/dark/system) | P1 | Follows system by default. |
| SYS-05 | iCloud sync of edits/recipes | P1 | Optional; conflict handling; no originals. |
| SYS-06 | Accessibility | P0 | VoiceOver, Dynamic Type, Reduce Motion, contrast. |
| SYS-07 | Privacy controls | P0 | No analytics by default; explicit opt-in. |
| SYS-08 | Backup/restore project bundle | P0 | Restores on a clean install. |
| SYS-09 | Keyboard shortcuts (iPad) | P1 | Import, match, undo, share, next/previous. |
| SYS-10 | Multi-window (iPad) | P2 | Two projects side by side. |

---

## 5. Non-functional requirements

### Performance

| Metric | Target | Notes |
|---|---|---|
| Cold start | < 1.5 s | To interactive project list. |
| Project open (1,000 assets) | < 0.8 s | Thumbnails cached. |
| Thumbnail scroll | 60 fps | No main-thread decode. |
| Preview render | < 100 ms | 2048px preview, GPU. |
| Slider latency | < 50 ms | At preview resolution. |
| Match one pair | < 2.5 s iPad, < 3.5 s iPhone | 24 MP, reference devices. |
| Batch match 100 | < 2 min iPad | Bounded concurrency. |
| Export 24 MP | < 1.5 s | JPEG q90, no watermark. |
| Batch export 20 | < 35 s | 2048px share preset. |
| Peak memory | < 300 MB | Single edit; batch bounded. |

### Reliability

- Autosave every edit within 1 s; crash-safe journal.
- Atomic export: write to temp, verify, then move.
- Import progress is stored per file in the database: resume after interruption.
- No destructive operation without confirmation.
- Originals are opened read-only; never write to the card.
- Every error has a user-readable message and a recovery action.
- App is fully usable when the camera or card is gone.

### Compatibility

- iPhone 16 Pro and iPad Pro 12.9" (M1), portrait and landscape.
- iOS 26+ initially; test iOS 27.
- USB-C card readers; older Lightning devices are only a concern if the App Store release happens.
- Photos with "Optimize iPhone Storage" on/off.
- External SSD via Files on iPad.
- Dynamic Type up to XXXL; VoiceOver; Reduce Motion.

### Privacy and security

- No photo upload, no account, no analytics by default.
- Optional diagnostics explicitly opt-in; logs exclude filenames/locations by default.
- Local web gallery (later) uses a random token, read-only, expires, and never requires an account.
- Data protection: files encrypted at rest by iOS; appropriate `NSFileProtection` class.
- No third-party analytics/ad SDKs. The ported MIT LUTzy code is the only third-party code; vendor and audit it and include its license.

### Maintainability

- Modular Swift packages with clear boundaries; small files that an agent can load as context.
- `AGENTS.md` with build/test commands, module map, rules, and a "do not" list.
- Deterministic build/test commands and a fixture set; CI on every change.
- Unit tests for color math and pairing; golden-image tests for rendering.
- Every P0 behavior has an acceptance test; an agent cannot mark a task done without command output.
- Feature flags for risky features.
- Migrations tested from every prior schema.
- No private APIs.

---

## 6. MVP acceptance scenarios

These are the tests that decide whether the MVP is done.

### A. First import

Given a card with 50 RAW+JPEG pairs and 2 RAW-only files, when I import the folder, then I see 52 items, 50 paired, 2 unmatched, 0 duplicates, and no files changed on the card.

### B. Interrupted import

Given a 200-file import, when I eject the card at 40%, then the app pauses, marks the batch incomplete, and after reinserting the card and tapping Resume, imports the remaining files exactly once.

### C. Match quality

Given 20 pairs from the golden set, when I tap Match all, then at least 18 are rated Good/Fair, the 2 poor ones explain why, and the mean ΔE00 is < 2.5 on the good pairs.

### D. Edit persistence

Given a matched photo with exposure +0.7, contrast +10, and a crop, when I force-quit and reopen, then the preview and all values are restored exactly.

### E. Event share

Given 18 selected photos, when I choose Event share with watermark on and GPS off, then the outbox produces 18 JPEGs with long edge 2048, no GPS, a visible watermark, and the share sheet opens with all 18.

### F. Camera JPEG passthrough

Given a photo with no edits, when I share it, then the exported file is the camera JPEG (no re-encode), with GPS stripped if requested, and the copyright preserved.

### G. Export failure

Given a full disk, when I export, then the app reports "Not enough space", does not leave a partial file, and the project is unchanged.

### H. Low-confidence match

Given a pair with DRO on and a flat wall, when I match, then the app reports Fair/Poor, explains low color coverage, and suggests a recipe or manual adjustment.

### I. Camera and card gone

Given a completed import and a disconnected camera or card, when I open the project, then matching, editing, and full-size export all work.

### J. Accessibility

Given VoiceOver and XXXL text, when I import, match, and share, then every control is reachable and labeled, and no text is clipped.

### K. Crop and composition guides

Given a matched photo, when I rotate 90°, straighten, flip, crop to 4:5, toggle rule-of-thirds and Fibonacci-spiral guides, and export, then the orientation/crop are correct, the guides are absent from the file, and the original is still recoverable.

---

## 7. Out of scope for this document

- Exact UI layout (see [06-editing-ux.md](06-editing-ux.md)).
- Exact color algorithm (see [04-raw-look-pipeline.md](04-raw-look-pipeline.md)).
- Exact print imposition math (see [08-printing.md](08-printing.md)).
- Exact schema and modules (see [03-solution-and-architecture.md](03-solution-and-architecture.md)).

---

## 8. Requirement hygiene

- Every P0 requirement has an acceptance test in [10-testing-and-reliability.md](10-testing-and-reliability.md).
- Every requirement has a single owner module in the architecture.
- If a requirement cannot be tested, rewrite it until it can.
- New requirements enter through the roadmap, not by accretion in the editor.
