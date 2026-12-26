# 13 — Glossary

Status: Draft v0.6 · 2026-12-26

Terms used across the plan. Keep definitions short and practical.

---

## File formats

**ARW** — Sony's RAW file format. Contains sensor data plus metadata and an embedded preview. The A6400/RX100 VII write compressed ARW.

**RAW** — Unprocessed (or minimally processed) sensor data. More editing latitude than JPEG; not directly shareable without rendering.

**JPEG** — Compressed, rendered image. The camera's JPEG contains the film recipe look. The app treats it as the reference.

**HEIF/HEIC** — Modern compressed image format used by Apple. Smaller than JPEG, good quality, but less universally compatible. Optional output.

**DNG** — Adobe's open RAW container. Not used by these Sony cameras natively, but relevant if a future camera or workflow uses it.

**`.cube`** — A plain-text 3D LUT format widely supported by color tools. The app imports/exports these.

**Sidecar** — A small file next to an image that stores edits/metadata without modifying the original. The app stores edits in its database and LUTs as files, conceptually similar.

---

## Sony terms

**Picture Profile (PP)** — Sony's in-camera menu for gamma, color mode, black level, knee, detail, etc. The A6400 and RX100 VII have it. Film recipes often use it.

**Creative Style** — An older Sony style menu (Standard, Vivid, Portrait, B&W, etc.) with limited contrast/saturation/sharpness adjustments. The A6000 uses this rather than Picture Profile.

**Creative Look** — A newer Sony style menu (ST, PT, NT, VV, FL, etc.) on newer bodies. Not the primary path for the A6400/RX100 VII.

**DRO (Dynamic Range Optimizer)** — Sony's local tone mapping. It lifts shadows/compresses highlights spatially. A global LUT cannot reproduce it exactly; recommend off/fixed for matching.

**S-Log / HLG** — Log/HDR gamma curves. A JPEG shot with S-Log looks flat; matching it produces a log-like result unless a view transform is applied. Warn the user.

**Imaging Edge Mobile** — Sony's older phone app, used by the A6400/RX100 VII. Transfers JPEG only; RAW is converted.

**Creators' App** — Sony's newer phone app. Supports RAW on newer bodies, but not the A6400/RX100 VII.

**Send to Computer** — A separate Sony Wi-Fi mode meant for desktop software. Reported to send RAW from the A6400; not in the RX100 VII A or A6400A menu.

**FTP transfer** — A camera-to-server upload feature on some Sony bodies. Not available on the A6400/RX100 VII (verify).

---

## Color and imaging

**Color space** — A defined range of colors and a transfer function. sRGB is the web/default; Adobe RGB is wider; Display P3 is Apple's display space.

**sRGB** — Standard RGB color space. The default output for shares and consumer prints.

**Adobe RGB** — Wider-gamut RGB space sometimes used in-camera. If a JPEG is Adobe RGB, convert with its ICC profile; don't treat it as sRGB.

**Linear light** — Light values proportional to physical intensity. Correct for exposure, white balance, and matrix operations.

**Gamma** — The nonlinear encoding of light values for display/storage. Mixing linear and gamma-encoded data causes color errors.

**ICC profile** — A file describing a device's color behavior. Embedded in some JPEGs; used to convert to a common space.

**Tone curve** — A mapping from input luminance to output luminance. Controls contrast, shadows, highlights.

**HSL** — Hue, saturation, lightness. A color mixer adjusts ranges of colors independently.

**White balance** — Adjusts the image's color temperature/tint so neutral objects look neutral. Can be set in-camera or in post.

**ΔE00 (CIEDE2000)** — A perceptual color-difference metric. Lower is closer. Mean < 2.5 and p95 < 6 are reasonable match targets.

**Clipping** — Pixels at 0 or 255 in a channel, losing detail. Show warnings; don't silently crush.

**Gamut mapping** — Bringing out-of-gamut colors into the output space without harsh clipping.

**Soft proofing** — Simulating a printer/paper's color on screen. Not in the MVP.

---

## LUTs and matching

**LUT (look-up table)** — A table that maps input colors to output colors.

**3D LUT** — A 3D grid of color transforms, interpolated at runtime. Captures cross-channel shifts that sliders cannot. Typical sizes: 17³, 33³, 65³.

**Per-image match** — A LUT/transform fitted from one RAW+JPEG pair. Specific to that photo; not reusable.

**Recipe profile** — A transform fitted from multiple pairs with the same camera/recipe/lighting. Reusable on RAW-only images, with per-image exposure/WB correction.

**Reverse LUT** — A LUT derived from a rendered image (the JPEG) relative to a neutral RAW render. The core technique.

**Coverage** — The fraction of LUT cells that received direct samples. Low coverage means more guesswork in sparse colors.

**Holdout** — Samples withheld from the fit to measure quality honestly. Hold out spatial blocks, not neighboring pixels.

**Lattice regression** — Fitting the LUT lattice values so trilinear interpolation matches the samples, with smoothness/prior terms.

**Identity LUT** — A LUT that passes colors through unchanged. Used as a fallback for unsampled regions.

**Neutral render** — The RAW decoded with no exposure/WB/tone edits. The reference input for the LUT.

**Decoder version** — The version of Apple's RAW decoder. Pinning it keeps a match reproducible across OS updates.

---

## Apple frameworks

**Core Image** — Apple's GPU-accelerated image processing framework. Used for RAW decode, LUTs, curves, resize.

**`CIRAWFilter`** — Core Image's RAW decoder/filter. Produces a `CIImage` from RAW data with controls for exposure, neutral temperature/tint, decoder version, etc.

**`CIContext`** — The rendering context for Core Image. Use one shared Metal-backed context.

**`CIColorCube` / `CIColorCubeWithColorSpace`** — Core Image filters that apply a 3D LUT.

**PhotoKit** — Apple's framework for accessing the Photos library.

**`PHAsset`** — A photo/video asset in Photos.

**`PHAssetResource`** — A underlying resource of an asset (JPEG, RAW, video, adjustment data).

**`.alternatePhoto`** — The resource type for a secondary image, e.g., the RAW in a RAW+JPEG asset.

**`PHAssetResourceManager`** — Downloads/retrieves resource data, including from iCloud.

**`UIActivityViewController`** — The system share sheet.

**`UIPrintInteractionController`** — The system print dialog/AirPrint.

**`BGContinuedProcessingTask`** — iOS 26 API that lets work the user started continue in the background. Not a guarantee of unlimited time.

**`ImageCaptureCore`** — Apple's framework for finding and reading connected cameras and cards.

---

## AI-agent development

**Agent / coding agent** — An AI system that reads the repo, edits files, runs commands/tests, and reports a result. It is a contributor, not an authority.

**Orchestrator** — The person/tool that splits work, supplies context, sequences tasks, and integrates results. In this project, you plus the agent tool.

**`AGENTS.md`** — The repo-root contract every agent reads: build/test commands, module map, rules, “do not” list, definition of done.

**Task brief** — A small, self-contained work order: goal, context, files, acceptance criteria, verification, non-goals.

**Worktree** — A separate working directory/branch for a task, used to parallelize agents without file conflicts.

**Merge queue** — A serialized integration path; agents do not merge directly to `main`.

**Golden image / golden pair** — A reference input/output used to catch rendering/color regressions. Not a guarantee of quality by itself.

**Snapshot test** — A UI/image regression test that compares a rendered result to a stored reference within a tolerance.

**Definition of done** — The evidence required for a task to count as complete: tests, output, screenshots, device check, docs. “It compiles” is not done.

**Context window** — The amount of text/code a model can consider at once. Limited-context models need smaller tasks and explicit file lists.

**Model routing** — Choosing a model per task based on difficulty, context size, cost/usage, and privacy. Here: Qwen4 for small tasks, Claude Code for hard reasoning/review.

**Token/usage budget** — The paid or compute limit for a model. Treat it as a constraint; reserve expensive reasoning for hard tasks.

**Ponytail** — The default coding-style skill for this repo: solve the whole problem with the smallest complete change, avoid speculative abstractions/options/dependencies, and prove non-trivial logic with a test/self-check. Levels: lite, full (default), ultra. It never cuts validation, error handling, security, accessibility, or hardware calibration.

**Rule of thirds** — A composition guide that divides the frame into a 3×3 grid and places key elements on the lines/intersections.

**Fibonacci spiral guide** — A composition overlay based on the golden-ratio spiral; used to place the subject/flow. It is display-only and can be rotated/mirrored; it is never baked into the export.

---

## App and workflow

**DAM (Digital Asset Manager)** — A catalog/library app for organizing photos (Lightroom Classic, Capture One). The app is not a DAM.

**Proxy** — A smaller preview image used for fast editing/display. Regenerable; not the original.

**Thumbnail** — A tiny image for grids. Cheap to keep.

**Content hash** — A SHA-256 fingerprint of a file. Used for dedupe and to verify copies.

**Non-destructive editing** — Storing adjustments separately from the original pixels; the original is never modified.

**Edit stack** — The ordered set of adjustments applied to a RAW (decode → match → tone → color → crop → output).

**Outbox** — A persistent queue of rendered exports ready to share/retry.

**Project bundle** — A portable backup of a project's metadata, edits, LUTs, and optional originals.

**TestFlight** — Apple's beta distribution service. Builds expire after 90 days.

**Unlisted App Store** — An App Store distribution option where the app is available by link, not public listing (still reviewed).

**AirPrint** — Apple's driverless printing protocol. The CP1500 supports it.

**Dye-sub (dye sublimation)** — The Selphy's printing process; 4x6 prints with a distinctive look and limited gamut.

**Imposition** — Arranging pages on a sheet so they read correctly after folding/cutting.

**Bleed** — Image area extending beyond the trim/panel edge to avoid white slivers.

**Gutter** — The inner margin near the fold/spine where content is hard to see.

**Zine** — A small self-published booklet. Here: 8 pages from one A4 sheet, one cut, no staples.

**Panel** — One page area on the flat zine sheet (74.25 × 105 mm on A4).

---

## Acronyms

- **EV** — Exposure value.
- **WB** — White balance.
- **NR** — Noise reduction.
- **CA** — Chromatic aberration.
- **PPI** — Pixels per inch (print resolution).
- **DPI** — Dots per inch (printer resolution; often used loosely for PPI).
- **A4** — 210 × 297 mm paper.
- **A5/A6** — Half/quarter of A4.
- **MVP** — Minimum viable product.
- **P0/P1/P2** — Priority levels (MVP / next / later).
- **ADR** — Architecture decision record.
- **CI** — Continuous integration.
- **DB** — Database.
- **UI/UX** — User interface / user experience.
- **HIG** — Apple Human Interface Guidelines.
- **DAM** — Digital asset manager.
- **LUT** — Look-up table.
- **ICC** — International Color Consortium (profile).
- **ΔE** — Color difference (Delta E).
