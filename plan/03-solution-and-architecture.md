# 03 — Solution and Architecture

Status: Draft v0.6 · 2026-12-26

---

## 1. Build vs buy

### The options

| Option | What it looks like | Strengths | Gaps |
|---|---|---|---|
| **A. Assemble existing apps** | Imaging Edge Mobile → Photos → Lightroom Mobile (with Veres Deni Alex RAW presets) → Darkroom/Photomator → Shortcuts for resize/watermark | No code; mature RAW engines; good editing | No per-image RAW↔JPEG match; RAW+JPEG pairing is poor on mobile; share workflow still fragmented; subscription; no zine layout |
| **B. Build a focused app** | SwiftUI app with import, match, basic edit, share, later print | Owns the loop; per-image match; fast event workflow; no subscription; can reuse MIT LUTzy core | Months of work; must maintain RAW/color pipeline; AI agents help with code but not device testing/color judgment; App Store overhead only if released |
| **C. Build a desktop helper + iPad viewer** | Mac derives LUTs/proxies; iPad edits/shares | Easier color science on Mac; larger screen | Requires a Mac in the field; defeats the mobile goal; sync complexity |
| **D. Fork LUTzy and bolt on workflow** | Add import/share/print to the macOS app | Fastest path to the match; proven code | macOS-only; not iPhone/iPad; still need a mobile app |
| **E. Web app / PWA** | Browser-based RAW via WASM | Cross-platform | Slow, memory-heavy, poor Photos/SD integration, no reliable background export |

### Recommendation

**Option B, with the LUTzy extractor ported into it.** Build a narrow native app around the match, not a general-purpose editor. Reuse the proven Core Image approach and MIT-licensed code from LUTzy for the MVP; keep the door open to a better parametric fit later.

Why not Option A: the core value — per-image match — is exactly what the existing apps do not do. Lightroom's "Camera Settings" default picks a generic camera-matching profile; it does not fit the actual JPEG. Manual preset application still leaves exposure/WB/tone differences per image. The event-share workflow would still be a chain of apps.

Why not a full editor: the market already has excellent RAW editors. The differentiator is the workflow and the match. Building masks, healing, layers, and a catalog would consume the schedule and dilute the product.

---

## 2. System context

```
┌──────────────┐      SD card       ┌──────────────────────────────┐
│ Sony camera  │ ─────────────────► │ iPhone / iPad                │
│ A6400        │                    │                              │
│ RX100 VII A  │   USB-C reader     │  ┌────────────────────────┐  │
│ A6000        │                    │  │ Pocket Darkroom        │  │
└──────────────┘                    │  │                        │  │
                                    │  │  Ingest → Pair → Match │  │
┌──────────────┐   PhotoKit         │  │  → Edit → Export       │  │
│ Photos /     │ ◄────────────────► │  │  → Share / Print       │  │
│ iCloud       │                    │  └────────────────────────┘  │
└──────────────┘                    │                              │
                                    │  Files / external SSD        │
┌──────────────┐   AirPrint         │                              │
│ Selphy CP1500│ ◄───────────────── │                              │
│ A4 printer   │                    │                              │
└──────────────┘                    └──────────────────────────────┘
```

The app is local-first. The only network dependencies are optional: iCloud Photos downloads, iCloud sync (later), and a local web gallery (later, no internet).

---

## 3. Module architecture

```
PocketDarkroom/
├── App/
│   ├── PocketDarkroomApp.swift
│   ├── AppState.swift
│   └── Routing.swift
├── Core/
│   ├── Models/            # Project, Asset, Pair, Edit, Recipe, Preset
│   ├── Database/          # SQLite schema, migrations, repositories
│   ├── Files/             # paths, atomic writes, hashing
│   ├── Logging/           # OSLog, signposts, diagnostics
│   └── Settings/
├── Ingest/
│   ├── ImportSource.swift      # list + fetch contract
│   ├── DeviceSource.swift      # camera cable / card reader
│   ├── FolderSource.swift      # folder picker fallback
│   ├── PairingEngine.swift
│   ├── ImportSession.swift
│   └── ProxyGenerator.swift
├── Imaging/
│   ├── RawDecoder.swift        # CIRAWFilter wrapper
│   ├── ColorSpaces.swift
│   ├── LutFit/                 # reverse-LUT extractor (ported)
│   ├── LutApply.swift
│   ├── ToneCurves.swift
│   ├── DeltaE.swift
│   └── ImageQuality.swift
├── Editor/
│   ├── EditStack.swift
│   ├── RenderPipeline.swift
│   ├── PreviewRenderer.swift
│   └── UndoManager.swift
├── Export/
│   ├── ExportPreset.swift
│   ├── Resizer.swift
│   ├── WatermarkRenderer.swift
│   ├── MetadataWriter.swift
│   ├── Exporter.swift
│   └── Outbox.swift
├── Print/
│   ├── SelphyLayout.swift
│   ├── ZineImposition.swift
│   ├── PDFRenderer.swift
│   └── PrintController.swift
└── UI/
    ├── Projects/
    ├── Import/
    ├── Review/
    ├── Develop/
    ├── Share/
    ├── Print/
    └── Settings/
```

### Module boundaries

- **Core** knows nothing about UI or Core Image. It owns the data model and file locations.
- **Ingest** owns source access and pairing. It produces `Asset` records and proxy files; it does not render edits.
- **Imaging** owns RAW decode, color math, LUT fit/apply, and quality metrics. It is the only module that imports Core Image.
- **Editor** owns the edit stack and preview/full-res rendering. It calls Imaging; it does not talk to PhotoKit.
- **Export** owns output presets, resize, watermark, metadata, and the outbox. It calls Editor for pixels.
- **Print** owns layouts and PDF/AirPrint. It calls Export/Editor for pixels.
- **UI** is thin; it observes state and sends intents.

This separation makes the color pipeline testable without a UI, and the UI testable with fake images.

---

### Agent-first code layout

Because AI agents write most of the code, the layout is part of the architecture:

- `AGENTS.md` at the repo root is the build/test contract; every agent reads it first. It includes the `ponytail` coding-style rules (smallest complete change, no speculative extras, prove it with a test).
- Each package has a small public API and a test target. Agents should not reach across module boundaries or duplicate helpers.
- Prefer small files (roughly ≤ 400 lines) with explicit types over clever abstractions. Agents load context poorly when a file is a maze.
- Put the plan doc that governs a module in the task brief, not in the agent's memory. The plan is the spec.
- Every module has a deterministic fixture set (tiny synthetic images, one real RAW+JPEG pair) so agents can run tests without your photo library.
- Context is a budget: tasks should name a small file set and the relevant plan section; do not expect a limited-context local model to hold the whole repo. Route hard/cross-module work to Claude Code.
- Human review is a merge gate, not a suggestion. See [14-ai-agent-development.md](14-ai-agent-development.md).

---

## 4. Technology choices

| Concern | Choice | Why |
|---|---|---|
| Language/UI | Swift 6, SwiftUI | Native performance, Photos/print integration, iPad support. |
| Minimum OS | iOS 26 (test 27) | Modern APIs, `CIRAWFilter` maturity; matches the personal devices. |
| Reference devices | iPhone 16 Pro, iPad Pro 12.9" (M1) | Optimize for these first; broaden only for an App Store release. |
| RAW decode | `CIRAWFilter` / Core Image | Apple-supported, hardware-accelerated, supports the target Sonys. |
| GPU | Metal-backed `CIContext` | LUTs, curves, resize, preview at interactive speed. |
| Color math | Accelerate/vDSP + simd | Fast fitting and ΔE on CPU; no GPU readback for small samples. |
| Persistence | The system's SQLite (D-032) | Deterministic migrations, WAL, testability, performance at 10k+ assets. |
| Files | `FileManager`, system folder picker | Copied originals; fallback import source. |
| Connected cameras | `ImageCaptureCore` (to be proven in the ingest spike) | Cable and card reader without picking a folder. |
| Photos | PhotoKit (`PHAssetResource`, `PHAssetResourceManager`) | RAW+JPEG resources, iCloud download, shared albums. |
| Share | `UIActivityViewController` / `ShareLink` | System share sheet, AirDrop, Messages, Files. |
| Print | `UIPrintInteractionController`, PDFKit/Core Graphics | AirPrint, 4x6, zine PDF. |
| PDF | `UIGraphicsPDFRenderer` or PDFKit | Vector text, 300 dpi images, marks. |
| Background | `BGContinuedProcessingTask`, `Task` cancellation | Imports/exports the user starts; system progress display; can still be stopped. |
| Logging | OSLog + MetricKit | Privacy-friendly diagnostics; crash/hang metrics. |
| Tests | XCTest, XCUITest, snapshot tests | Unit, UI, visual regression. |
| CI | Xcode Cloud or GitHub Actions macOS + fastlane | Build, test, TestFlight upload; agent changes must pass CI. |

### Why SQLite instead of SwiftData

SwiftData is convenient, but this app needs:

- deterministic migrations across beta builds,
- complex queries (pairing candidates, filters, counts),
- bulk inserts of 1,000 assets in a transaction,
- crash-safe WAL behavior,
- testable repositories without a UI context.

SQLite gives those directly, through a small layer of our own (D-032). If the team strongly prefers SwiftData, keep the repository protocol so it can be swapped. The schema is the contract, not the framework.

---

## 5. Data model

### Entities

```
Project 1──* Asset
Project 1──* ImportBatch
Asset   1──0..1 Pair (as RAW)
Asset   1──0..1 Pair (as JPEG)
Asset   1──1 Edit
Recipe  1──* Asset (optional applied recipe)
ExportPreset 1──* ExportJob
Watermark 1──* ExportPreset
PrintProject 1──* PrintItem
```

### Tables (essential fields)

#### `projects`

| Field | Type | Notes |
|---|---|---|
| id | TEXT/UUID | Primary key |
| name | TEXT | User-editable |
| createdAt | DATE | |
| updatedAt | DATE | |
| coverAssetID | TEXT | Nullable |
| cameraModels | TEXT (JSON) | Derived/cached |
| notes | TEXT | |
| archived | BOOL | |

#### `assets`

| Field | Type | Notes |
|---|---|---|
| id | TEXT/UUID | |
| projectID | TEXT | FK |
| kind | TEXT | `raw` / `jpeg` |
| fileName | TEXT | Original name |
| relativePath | TEXT | For scanned folders |
| source | TEXT | `device` / `folder`; later `photos` / `airdrop` / `wifi` |
| sourceIdentifier | TEXT | Identifier within the source, if any |
| contentHash | TEXT | SHA-256 |
| fileSize | INTEGER | |
| captureDate | DATE | EXIF |
| cameraMake/Model | TEXT | |
| lens | TEXT | |
| width/height | INTEGER | |
| orientation | INTEGER | EXIF |
| colorSpace | TEXT | sRGB/Adobe RGB/unknown |
| gpsLatitude/Longitude | REAL | Nullable |
| proxyPath | TEXT | Cache |
| thumbnailPath | TEXT | Cache |
| importBatchID | TEXT | |
| createdAt | DATE | |

Indexes: `(projectID, captureDate)`, `(contentHash)`, `(projectID, kind)`, `(sourceIdentifier)`.

#### `pairs`

| Field | Type | Notes |
|---|---|---|
| id | TEXT/UUID | |
| projectID | TEXT | |
| rawAssetID | TEXT | Nullable if unpaired |
| jpegAssetID | TEXT | Nullable if unpaired |
| confidence | TEXT | `exact` / `manual` / `ambiguous` / `unpaired` |
| score | REAL | 0–1 |
| createdAt | DATE | |

Unique constraint on `(rawAssetID)` and `(jpegAssetID)`.

#### `edits`

| Field | Type | Notes |
|---|---|---|
| assetID | TEXT | PK, FK |
| version | INTEGER | Schema/edit version |
| matchLUTPath | TEXT | Nullable; per-image LUT |
| matchStrength | REAL | 0–1 |
| matchQuality | REAL | ΔE/confidence summary |
| exposure | REAL | EV |
| wbTemp | REAL | Kelvin, nullable = as-shot |
| wbTint | REAL | |
| highlights | REAL | |
| shadows | REAL | |
| whites | REAL | |
| blacks | REAL | |
| contrast | REAL | |
| saturation | REAL | |
| vibrance | REAL | |
| clarity | REAL | |
| sharpen | REAL | |
| noiseReduction | REAL | |
| cropLeft, cropTop, cropRight, cropBottom | REAL | Insets as parts of the turned photo, 0 is the whole photo. The aspect follows from them. |
| rotation | REAL | 0/90/180/270 degrees |
| straighten | REAL | Degrees, −15…+15 |
| mirrored | BOOL | Horizontal flip, before turning. A vertical flip is this plus 180°. |
| recipeID | TEXT | Nullable |
| presetID | TEXT | Nullable |
| updatedAt | DATE | |

The edit record is small. LUTs and proxies are files; paths are relative to the project’s application-support directory.

#### `recipes`

| Field | Type | Notes |
|---|---|---|
| id | TEXT/UUID | |
| name | TEXT | |
| cameraModel | TEXT | |
| type | TEXT | `perImage` / `cameraRecipe` / `lut` |
| lutPath | TEXT | `.cube` or binary |
| lutSize | INTEGER | 17/33/65 |
| source | TEXT | `calibrated` / `imported` / `builtin` |
| calibrationStats | TEXT (JSON) | ΔE, coverage, pair count |
| notes | TEXT | Recipe settings, lighting |
| createdAt | DATE | |

Per-image LUTs are stored on the edit, not as reusable recipes. Only multi-pair calibrations become recipes.

#### `export_presets`

| Field | Type | Notes |
|---|---|---|
| id | TEXT/UUID | |
| name | TEXT | |
| longestEdge | INTEGER | 0 = original |
| quality | REAL | 0–1 |
| format | TEXT | `jpeg` / `heif` |
| colorSpace | TEXT | `sRGB` default |
| watermarkID | TEXT | Nullable |
| stripGPS | BOOL | Default true |
| preserveCopyright | BOOL | Default true |
| filenamePattern | TEXT | |
| sharpenForOutput | BOOL | |

#### `watermarks`

| Field | Type | Notes |
|---|---|---|
| id | TEXT/UUID | |
| type | TEXT | `text` / `image` |
| text | TEXT | |
| fontName | TEXT | |
| fontSizeRatio | REAL | Relative to short edge |
| color | TEXT | Hex + alpha |
| opacity | REAL | |
| position | TEXT | 9 anchors |
| marginRatio | REAL | |
| imagePath | TEXT | PNG with alpha |

#### `export_jobs`

| Field | Type | Notes |
|---|---|---|
| id | TEXT/UUID | |
| projectID | TEXT | |
| assetIDs | TEXT (JSON) | |
| presetSnapshot | TEXT (JSON) | Immutable at creation |
| status | TEXT | `queued` / `rendering` / `ready` / `shared` / `failed` |
| outputPaths | TEXT (JSON) | |
| error | TEXT | |
| createdAt/updatedAt | DATE | |

#### `import_batches`

| Field | Type | Notes |
|---|---|---|
| id | TEXT/UUID | |
| projectID | TEXT | |
| source | TEXT | |
| total/processed/failed | INTEGER | |
| status | TEXT | `scanning` / `importing` / `paused` / `complete` / `failed` |
| startedAt/completedAt | DATE | |

#### `import_files`

One row per file in a batch. This is the only record of import progress.

| Field | Type | Notes |
|---|---|---|
| batchID | TEXT | FK |
| fileName / folder | TEXT | As reported by the source |
| fileSize | INTEGER | Nullable until fetched |
| captureDate | DATE | Nullable until fetched |
| cameraModel | TEXT | Nullable until fetched |
| state | TEXT | `pending` / `copied` / `skipped` / `failed` |
| assetID | TEXT | Set in the same transaction as `copied` |
| error | TEXT | |

### File layout

```
Application Support/
└── PocketDarkroom/
    ├── pocketdarkroom.sqlite
    ├── pocketdarkroom.sqlite-wal
    ├── Projects/
    │   └── <projectID>/
    │       ├── Originals/
    │       ├── LUTs/
    │       │   ├── <assetID>-match.cube
    │       │   └── <recipeID>.cube
    │       ├── Proxies/
    │       │   └── <assetID>.heic
    │       ├── Thumbnails/
    │       │   └── <assetID>.jpg
    │       ├── Exports/
    │       │   └── <jobID>/
    │       └── project.json        # manifest for bundle export
    └── Caches/
        └── Fit/                    # transient sampling buffers
```

Every import copies originals into `Projects/<projectID>/Originals/`. The app treats them as read-only.

---

## 6. Render pipeline

### Order of operations

```
1. RAW decode (CIRAWFilter, neutral) with the user's exposure, white balance, highlights and shadows
2. Lens alignment (measured against the camera JPEG)
3. Match LUT (per-image), then the gain map (detail and local color) * matchStrength
4. Tone: whites, blacks, contrast
5. Color: saturation, vibrance, HSL (later)
6. Clarity (local contrast)
7. Crop + rotation + straighten + flip
8. CA / vignette (where available)
9. Output sharpening + noise reduction (export only)
10. Watermark (export only)
11. Color space conversion + encode
```

Why this order (tested in `tools/match-spike`, see [09-roadmap.md](09-roadmap.md) "Match spike status"):

- Exposure, WB and highlight recovery in the decode, because only the decoder still has what is above white. The LUT cuts everything to 0...1, so a highlights control after it can only darken white, not bring detail back.
- Lens alignment before the match, because the camera JPEG is already straightened and the gain map belongs to its pixels.
- The gain map is measured once on the unedited photo and stored. Running the detail and local steps again on an edited photo shifts colors in bright areas.
- The match strength blend is applied in the same space as the fit.
- Tone/color after the match, so the user’s adjustments are relative to the matched look.
- Crop after color, because the LUT is pixel-local and crop does not affect it.
- Output sharpening/watermark last, so they are not baked into the edit.

### Preview vs export

- **Preview:** `CIRAWFilter` draft mode if available; decode at 2048px long edge; render with the same pipeline; cache the last preview. Sliders re-render only the changed stages where possible, but correctness first.
- **Export:** full resolution; no draft mode; 16-bit float working space; output 8-bit JPEG/HEIF or 16-bit TIFF (later).
- **Thumbnails:** 256px, generated on import, stored as JPEG/HEIC; use the camera JPEG for JPEG assets, the embedded preview for RAW (fast) or a draft decode.

### Color management

- Working space: linear extended sRGB for exposure/WB and compositing; convert to the fit space for the LUT.
- Match/fit space: sRGB (encoded) for the MVP, following LUTzy’s proven approach; the LUT is applied after the neutral render in the same space it was fit.
- Display: sRGB or Display P3, managed by Core Image/UIKit; do not double-convert.
- Output: sRGB by default; Adobe RGB only if the user explicitly chooses and the source supports it.
- JPEG ICC: read and honor the embedded profile; if absent, assume sRGB. Adobe RGB JPEGs are converted for matching and output back to sRGB by default.
- Print: sRGB for AirPrint; no CMYK in the MVP.

### Why a LUT and not just sliders

A 3D LUT captures cross-channel color shifts and hue twists that a small set of global sliders cannot. It is also fast on the GPU. The trade-off is that a LUT cannot represent spatial effects (sharpening, noise reduction, vignetting, local tone mapping). The product must be honest about that boundary; see [04-raw-look-pipeline.md](04-raw-look-pipeline.md).

---

## 7. Concurrency and state

### Actors

- `ImportActor`: one import at a time; scans, hashes, copies, writes DB in batches; yields progress.
- `MatchActor`: bounded concurrency (2 on iPhone, 4 on iPad); fits LUTs; writes results; cancellable.
- `RenderActor`: preview and full-res renders; serial per asset; uses a shared `CIContext`.
- `ExportActor`: renders and writes files; bounded concurrency; updates the outbox.
- `DatabaseActor`: serialized writes; reads via pools.

### Rules

- No Core Image or file I/O on the main thread.
- The UI observes immutable snapshots; it never holds a `CIImage` across awaits.
- Every long task checks `Task.isCancelled` between files and inside the sampling loop.
- Progress is `AsyncStream<ProgressEvent>` with `completed/total/currentFileName/phase`.
- Use `autoreleasepool` around per-image work to keep memory flat.
- On memory warning: drop preview caches, cancel non-essential proxy generation, keep the current edit.

### Background

- Imports/exports the user starts use `BGContinuedProcessingTask` (iOS 26+).
- iOS may suspend the app; the outbox and the per-file import records make resume safe.
- Show a clear "Keep the app open" message for large batches; do not promise background completion.

---

## 8. Persistence and integrity

### SQLite

- WAL mode; `synchronous=NORMAL` for speed, with the understanding that a power loss can lose the last transaction but not corrupt the DB.
- Foreign keys on; migrations in numbered steps; a schema version in `PRAGMA user_version`.
- Bulk inserts in a single transaction per 100 assets.
- Vacuum/checkpoint on idle; backup the DB before migrations.

### Files

- Write to a temp file in the same volume, `fsync`, then atomic rename.
- Content hash (SHA-256) on import; store; use for dedupe and copy verification.
- Never write to the source card. Open read-only.
- Proxies are regenerable; edits/LUTs are not, so back them up in the project bundle.

### Project bundle

A `.pocketdarkroom` package (zip or directory) containing:

- `project.json` (metadata, asset list, edit records, recipe references)
- `LUTs/` (per-image and recipe LUTs)
- `Thumbnails/` (optional, for preview)
- `Originals/` (optional, if "include originals" is chosen)
- `README.txt` (how to restore)

This is the backup/migration path and the basis for future sync.

---

## 9. Security and privacy

- No network calls in the MVP except PhotoKit/iCloud (system) and optional diagnostics.
- No analytics SDK, no ad SDK, no account.
- Logs: no filenames, GPS, or thumbnails by default; a diagnostics export is explicit.
- Data protection: `NSFileProtectionCompleteUntilFirstUserAuthentication` for the DB and project files; proxies can be `CompleteUntilFirstUserAuthentication`.
- Local web gallery (later): random 128-bit token in the URL, read-only, no directory listing, expires on app background/close, optional PIN, clear UI explaining the network.
- If cloud sync is added: end-to-end encryption for edits? At minimum, CloudKit private database; no photo upload by default.
- App Store privacy manifest only if/when the release happens: no tracking; photo library access; local network (if gallery); diagnostics (opt-in).

---

## 10. Distribution and operations

### Environments

- `Debug`: verbose logs, fake fixtures, no analytics.
- `Personal` (TestFlight/Ad Hoc): feature flags, diagnostics opt-in, crash reporting via MetricKit.
- `Release` (only if/when the App Store release happens): no verbose logs, stable flags.

### CI

- Build + unit tests on every PR.
- Snapshot tests on the UI targets.
- A nightly performance run on a reference simulator/device.
- TestFlight upload on tagged personal builds via fastlane/Xcode Cloud.
- Code signing with an App Store Connect API key; no secrets in the repo.
- Agent-generated changes are not merged unless CI passes and a human reviews the diff.

### Release checklist

**Personal build (MVP):**

- Version/build bump; changelog.
- Migration test from the previous build.
- Golden-image regression pass.
- Device smoke test (iPhone 16 Pro, iPad Pro M1, card reader, printer when applicable).
- Rollback plan: keep the previous TestFlight/Ad Hoc build; DB migration is forward-only, so test downgrade not supported; document.

**App Store release (later, optional):**

- Privacy manifest, privacy policy, support URL, App Store metadata/screenshots.
- Broader device/iOS matrix and review notes.
- Export compliance, licenses/attribution, age rating.
- A support/response plan; you are the maintainer.

---

## 11. Architecture decisions (summary)

| ID | Decision | Alternatives considered | Why |
|---|---|---|---|
| ADR-001 | Focused app, not a full editor | Lightroom clone; existing-app chain | Differentiation is the match + workflow; scope control. |
| ADR-002 | Per-image JPEG-referenced match | Generic camera profile; recipe preset only | Handles auto WB/exposure and the actual recipe; better starting point. |
| ADR-003 | Cable and card reader first; wireless later through the same source contract | Wireless first; Photos first; cloud ingest | RAW needs a cable or reader on most of the cameras; see D-023. |
| ADR-004 | Local-first, no account | Cloud library | Privacy, reliability, speed; sync later. |
| ADR-005 | SQLite built into iOS | SwiftData/Core Data | Migrations, queries, bulk performance, testability. |
| ADR-006 | Port LUTzy MIT extractor | Reimplement from scratch | Proven approach; saves weeks; MIT-compatible. |
| ADR-007 | Core Image + Metal | Custom Metal pipeline; LibRaw | Apple-supported RAW, fast LUTs, less maintenance. |
| ADR-008 | Copy all originals, JPEGs first | Reference originals; copy keepers only | Survives unplugging and formatting; one behavior for every source; see D-022. |
| ADR-009 | Persistent outbox | Share immediately from memory | Retry without re-render; survives app kill. |
| ADR-010 | No analytics by default | Standard analytics SDK | Privacy; the user is the first customer. |
| ADR-011 | Agent-first repo contract (`AGENTS.md`, small modules, tests as spec, `ponytail` style) | Ad-hoc agent prompts; giant tasks; overbuilding | Keeps AI-generated code reviewable, minimal, and testable. |
| ADR-012 | Personal-first; App Store release is a separate optional phase | Product launch in MVP | Focus; avoids onboarding/support/privacy tax before the core is trusted. |
| ADR-013 | Reference devices: iPhone 16 Pro + iPad Pro 12.9" M1 | Broad device support from day one | Matches the actual gear; performance/testing effort stays focused. |

Full risk/decision log: [11-risks-decisions-open-questions.md](11-risks-decisions-open-questions.md).

---

## 12. What we deliberately keep simple

- One window on iPhone; iPad can add a sidebar later.
- One project open at a time in the MVP.
- One active import and one active export at a time; queue the rest.
- No cloud, no accounts, no collaboration.
- No custom camera profiles beyond LUTs.
- No video, no live photos, no RAW burst.

Simplicity is how the app stays reliable.
