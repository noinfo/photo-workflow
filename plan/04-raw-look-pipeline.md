# 04 — The RAW Look Pipeline

Status: Draft v0.5 · 2026-12-22

This is the technical heart of the product. If this pipeline is not good, the app is just another RAW editor with a nicer share sheet.

---

## 1. The problem in color terms

A camera JPEG is the output of a long pipeline:

```
sensor RAW → black level → demosaic → white balance → color matrix →
tone curve → creative look (Picture Profile) → saturation/hue tweaks →
local tone mapping (DRO) → sharpening → noise reduction → JPEG encode
```

A RAW file stops near the beginning. The camera JPEG is a **rendered reference**; the RAW is **scene data**. We want a transform that takes a neutral RAW render and makes it look like the JPEG:

```
J ≈ T(R_neutral)
```

where:

- `R_neutral` is the RAW decoded with neutral settings (no exposure/WB/tone edits),
- `J` is the camera JPEG,
- `T` is a color/tone transform.

If `T` is a 3D LUT, we can evaluate it quickly on the GPU. The question is how to fit it from a single pair (or a set of pairs) robustly.

---

## 2. What can and cannot be matched

| Effect | In the JPEG? | Can a global color/tone transform match it? | Strategy |
|---|---|---|---|
| Exposure / baseline brightness | Yes | Yes | Fit; per-image. |
| White balance | Yes | Yes | Fit; per-image. |
| Color matrix / camera color science | Yes | Yes | Fit. |
| Picture Profile tone curve | Yes | Yes | Fit. |
| Saturation / hue shifts (global) | Yes | Yes | Fit. |
| Color Depth per hue (global) | Yes | Mostly | Fit; residual LUT. |
| DRO / local tone mapping | Yes | **No** (spatial) | Recommend DRO off/fixed; optional local contrast approximation; lower confidence. |
| Sharpening | Yes | **No** (spatial) | Do not fit; apply output sharpening separately. |
| Noise reduction | Yes | **No** (spatial) | Do not fit; apply RAW NR separately. |
| Vignetting / lens correction | Yes | **No** (spatial) | Use lens correction separately; do not bake into the LUT. |
| Chromatic aberration correction | Yes | **No** (spatial) | Separate correction. |
| JPEG compression artifacts | Yes | **No** | Ignore; use high-quality JPEG. |
| Cropping / digital zoom | Maybe | Only overlapping pixels | Refuse if aspect differs > 1%; or match the overlap. |
| Monochrome / B&W | Yes | Yes (maps color to gray) | Fit; warn hue edits are lost. |
| S-Log / HLG JPEG | Yes | Yes, but the target is log/HDR | Warn; apply a view transform or match as-is. |

The honest product claim is: **we match global tone and color; we do not reproduce local camera processing.** For most film recipes with DRO off, that is the majority of the look.

---

## 3. Two kinds of match (do not confuse them)

### 3.1 Per-image match

Fit `T` from one RAW+JPEG pair. It captures the look *and* the exposure/WB of that frame. It is excellent for that photo and **not reusable** on another photo, because it has baked in the scene’s lighting and the camera’s auto decisions.

Use it for:

- the default "Match" button,
- batch matching each pair to its own JPEG,
- the starting point for edits.

Store it as a per-asset LUT (compressed 17³ or 33³) or as fit parameters. Do not offer "apply this match to another photo".

### 3.2 Recipe profile

Fit `T` from multiple pairs shot with the same camera, recipe, and similar lighting. It captures the recipe’s color/tone character without a specific scene’s exposure/WB. It is reusable on RAW-only images, with a per-image exposure/WB correction.

Use it for:

- RAW-only shoots,
- images whose JPEG is missing/corrupt,
- a consistent look across a batch.

Store it as a named recipe with camera model, recipe name, lighting notes, and calibration stats.

**UI rule:** per-image matches are labeled "Matched to this JPEG"; recipe profiles are labeled "Recipe: Kodak Gold V2 — daylight". Never let the user think a per-image match is a portable preset.

---

## 4. MVP algorithm: single-pair reverse LUT

This follows the proven approach used by LUTzy (MIT), adapted to iOS and our data model.

### 4.1 Step 1 — Decode the RAW neutrally

Use `CIRAWFilter` with:

- no exposure adjustment,
- no neutral temperature/tint override,
- no baseline exposure change,
- highlight recovery enabled if available,
- draft mode off for the fit (on for previews only),
- a pinned decoder version if reproducibility matters (see §9).

The output is a `CIImage` in the working color space. Convert it to the fit space (sRGB, encoded) for sampling. Do not apply the user’s edit stack; the LUT must map from the same neutral render it will be applied to.

**Critical:** if the fit uses a different decode than the apply, the LUT will double-apply or miss adjustments. The fit and apply must share the exact `RawDecoder` configuration.

### 4.2 Step 2 — Decode the JPEG

- Apply EXIF orientation.
- Read the embedded ICC profile; convert to sRGB if needed.
- If no profile, assume sRGB (and flag it).
- Decode at 8-bit sRGB for the fit (the MVP follows LUTzy’s encoded-space fit).

### 4.3 Step 3 — Validate and align

- Aspect ratios must match within 1%. If not, refuse with a clear reason (crop mode, digital zoom, rotated JPEG, wrong file).
- Pixel dimensions may differ; scale both to a common working size, long edge ≤ 3000 px (2000 px on iPhone).
- Align with a center patch (up to 512×512), converting to luminance, trying shifts of ±4 px in x/y; pick the highest correlation. This corrects small decode/crop offsets.

### 4.4 Step 4 — Mask and sample

Sample only pixels that teach color, not edges or clipping:

- Convert both images to the same space.
- Blur the JPEG with a small box blur (radius ~3) and compare to the original; if any channel differs by more than ~2/255, treat as an edge and skip. This removes sharpening halos.
- Skip near-black (e.g., luminance < 2/255) and clipped pixels (any channel ≥ 250/255 or ≤ 2/255), where the JPEG’s tone mapping is not informative.
- Sample up to ~200,000 pixels, randomly or stratified across the image. Stratified sampling improves coverage of shadows/highlights.
- Keep the RAW value and JPEG value for each sample.

### 4.5 Step 5 — Fit the LUT

For a 33³ LUT, there are 35,937 lattice points. A single photo covers only a small fraction of the color cube (often 2–5%), so the fit must fill holes smoothly.

Two implementation options:

**A. Bin + neighbor fill (LUTzy MVP approach)**

1. For each sample, find the nearest lattice cell from the neutral RAW color.
2. Accumulate the JPEG color in that cell.
3. Average each cell.
4. Fill empty cells by averaging neighbors (26-connected) for several rounds.
5. Fill remaining empty cells with identity (or a smooth prior).
6. Optionally smooth the cube to reduce noise.

This is simple, fast, and proven. Its weakness is that sparse regions are filled by diffusion, not a principled model.

**B. Lattice regression (better, slightly more work)**

Solve for the lattice values so that trilinear interpolation matches the samples:

```
minimize  Σ || LUT(R_i) - J_i ||²
        + λ1 * smoothness(LUT)
        + λ2 * distance-to-prior(LUT)
```

- `smoothness`: second differences along each axis, plus mixed differences (thin-plate-like).
- `prior`: a 3×3 matrix fitted in linear light, or a global tone curve, to pull empty corners toward a plausible transform rather than identity.
- Solve with a sparse linear system (Accelerate) or a few iterations of gradient descent.

This handles sparse coverage and saturated corners better. It is the recommended Phase 2 upgrade if the MVP quality is borderline.

**LUT size:** 33³ for quality; 17³ for storage/performance. Fit at 33³, optionally downsample to 17³ for per-image storage if size matters. A 17³ LUT is ~29 KB as Float16 (4,913 × 3 × 2 bytes), so 1,000 images ≈ 29 MB. A 33³ is ~215 KB, so 1,000 ≈ 215 MB. Use 17³ per-image by default; 33³ for recipe profiles.

### 4.6 Step 6 — Evaluate quality

Hold out a subset of samples (e.g., 20% by spatial block, not random pixels, to avoid neighbor leakage). Compute:

- **ΔE00** mean and p95 between `LUT(R_i)` and `J_i`.
- **Coverage:** fraction of LUT cells with direct samples, and fraction of image pixels in well-sampled regions.
- **Clipping:** percentage of pixels clipped in RAW or JPEG.
- **Alignment score:** correlation of the center patch.
- **Residual bias:** average per-channel error in shadows/midtones/highlights.

Quality labels:

| Label | Criteria (guideline) | UI |
|---|---|---|
| Excellent | mean ΔE00 < 1.5, p95 < 4, coverage > 8% | Green "Matched" |
| Good | mean < 2.5, p95 < 6 | Green "Matched" |
| Fair | mean < 4, p95 < 9 | Amber "Check" |
| Poor | mean ≥ 4 or p95 ≥ 9 or coverage < 1% | Red "Manual/recipe" |

These thresholds are starting points; tune on the golden set. The label is a guide, not a guarantee.

### 4.7 Step 7 — Apply

- Apply the LUT after the neutral RAW decode, in the same space it was fit.
- Blend with the neutral render by `matchStrength`:
  ```
  output = mix(neutral, LUT(neutral), strength)
  ```
  Do the blend in linear light or in the encoded space? For perceptual consistency, blend in the encoded sRGB space where the LUT lives; test both. Document the choice.
- Then apply the user’s tone/color/crop adjustments on top.
- For preview, use a draft decode and a 17³ LUT; for export, use the full decode and the stored 33³/17³ LUT.

### 4.8 Pseudocode

```swift
struct MatchResult {
    let lut: LUT3D            // 17³ or 33³
    let deltaEMean: Double
    let deltaEP95: Double
    let coverage: Double
    let alignment: Double
    let quality: MatchQuality
}

func match(rawURL: URL, jpegURL: URL) async throws -> MatchResult {
    let raw = try rawDecoder.decodeNeutral(rawURL, maxEdge: 3000)
    let jpeg = try jpegDecoder.decode(jpegURL, applyOrientation: true, to: .sRGB)

    try validateAspect(raw, jpeg, tolerance: 0.01)
    let (rawAligned, jpegAligned, alignment) = alignCenter(raw, jpeg, maxShift: 4)

    let samples = sampleColorPairs(
        raw: rawAligned,
        jpeg: jpegAligned,
        maxSamples: 200_000,
        skipEdges: true,
        skipClipped: true
    )

    let fit = try LUTFit.fit(
        samples: samples,
        size: 33,
        regularization: .lattice(smoothness: 1e-4, prior: .matrix)
    )

    let validation = evaluate(
        fit.lut,
        samples: fit.holdout,
        metric: .ciede2000
    )

    return MatchResult(
        lut: fit.lut,
        deltaEMean: validation.mean,
        deltaEP95: validation.p95,
        coverage: fit.coverage,
        alignment: alignment,
        quality: MatchQuality(validation, fit.coverage)
    )
}
```

---

## 5. Recipe calibration (multi-pair)

A single pair is a scene-specific sample. A recipe profile needs to generalize.

### 5.1 Capture guidance

- Same camera, same recipe, same Picture Profile settings.
- DRO off (or fixed) for consistency.
- sRGB JPEGs, highest quality.
- 5–20 pairs across:
  - daylight, shade, tungsten, mixed light,
  - skin tones, sky, foliage, saturated objects,
  - shadows, midtones, highlights,
  - low and high ISO (note noise, but don’t fit it).
- Optional: a gray card and a ColorChecker frame for better neutrality/coverage.

### 5.2 Fit

1. Fit a global parametric model first:
   - exposure/baseline,
   - white balance (temperature/tint or RGB gains),
   - 3×3 color matrix in linear light,
   - per-channel tone curves (monotonic),
   - saturation/vibrance and hue twists.
2. Fit a residual 17³ LUT on the residual errors.
3. Regularize toward the parametric model in sparse regions.
4. Hold out entire images (not pixels) for validation; report per-image ΔE.
5. Store the recipe with camera model, recipe name, lighting, pair count, and quality.

This gives a reusable, editable profile: the parametric part can be exposed as sliders later; the residual LUT captures the rest.

### 5.3 Applying a recipe to RAW-only images

- Decode neutral.
- Apply the recipe transform.
- Estimate per-image exposure/WB correction (gray-world or percentile matching) and apply before the recipe.
- Show "Recipe (approximate)" and a confidence based on how close the image’s color distribution is to the calibration set.
- Let the user tweak match strength.

### 5.4 Why not just use the Lightroom preset?

The user may own Veres Deni Alex’s RAW presets for Lightroom/Capture One. Those are valuable, but:

- They are tied to a specific RAW processor’s color science; applying the same numbers in Core Image does not reproduce them.
- Lightroom presets are not a portable LUT; they are parameter sets.
- Redistributing them in an app requires a license.

The app can import `.cube` LUTs the user creates (e.g., with LUTzy, or a future calibration export), and can calibrate its own recipe profiles from pairs. It should not bundle or reverse-engineer the presets.

---

## 6. Color management details

### 6.1 Spaces

| Stage | Space | Why |
|---|---|---|
| RAW decode | Camera linear → working linear | `CIRAWFilter` handles the camera matrix. |
| Exposure/WB | Linear extended sRGB | Physically correct multiplication. |
| Fit/apply LUT | Encoded sRGB | Stable, perceptually uniform enough, matches LUTzy. |
| Display | sRGB / Display P3 | Managed by Core Image/UIKit. |
| Share | sRGB | Maximum compatibility. |
| Print | sRGB (AirPrint) | Consumer printers expect sRGB. |

### 6.2 Pitfalls

- **Double gamma:** don’t apply a gamma-encoded curve to linear data without converting. Be explicit about the space at every step.
- **Double LUT:** don’t apply the match LUT and then a “camera profile” that does the same thing. The neutral decode must be truly neutral.
- **JPEG ICC:** Adobe RGB JPEGs must be converted, not treated as sRGB. If the profile is missing, flag it.
- **Wide gamut:** saturated colors may fall outside sRGB; use a gamut mapping/compression step on output. Don’t clip silently.
- **Apple decoder changes:** a new iOS version can change the neutral render. Pin `decoderVersion` for existing projects, or re-fit on upgrade. Store the decoder version with each match.
- **Orientation:** apply EXIF orientation before sampling; otherwise the LUT learns nonsense.
- **Crop:** if the JPEG is cropped (digital zoom), the aspect check catches most cases; otherwise match only the overlap and store the offset.

### 6.3 Decoder version pinning

`CIRAWFilter` exposes `decoderVersion` and `supportedDecoderVersions`. For reproducibility:

- Store the decoder version used at fit time.
- On playback/export, request the same version if available.
- If unavailable, re-fit or warn that the match may drift.
- Provide a "Re-match with current decoder" action.

This is a reliability feature, not a color-science nicety. A match that changes after an OS update is a bug from the user’s perspective.

---

## 7. Interaction with basic edits

The match is a starting point, not a lock. The editor exposes:

- **Match strength:** 0–100%; 100% is the fitted transform.
- **Match quality:** label + reason.
- **Remove match:** return to neutral RAW.
- **Re-match:** refit after changing crop/orientation (usually unnecessary).
- **Recipe:** switch to a reusable profile.

Then the basic adjustments:

- exposure, WB, highlights, shadows, whites, blacks, contrast,
- saturation, vibrance,
- crop/rotate/straighten/flip plus rule-of-thirds and Fibonacci-spiral guides,
- clarity, sharpen, NR (later).

The user can push the look away from the JPEG; that is expected. The app should not “correct” them back.

### 7.1 Match strength blending

At 100%, the image matches the JPEG as closely as the transform allows. At 0%, it is the neutral RAW. Intermediate values are useful when:

- the JPEG look is too strong,
- the match overcorrects skin tones,
- the user wants a softer starting point.

Blend in the encoded space (where the LUT lives) for predictable results; test linear blending as an alternative. Store the choice in the render version.

### 7.2 Local contrast / DRO

If the camera’s DRO is on, the JPEG has local tone mapping that a global LUT cannot reproduce. Options:

1. **Recommend DRO off** for RAW+JPEG matching. This is the cleanest fix.
2. **Approximate** with a local contrast/clarity pass at low strength; label it "approximate".
3. **Accept** the difference; lower the confidence and explain.

Do not claim a perfect match when DRO is active. The quality metric should include a DRO warning if the JPEG’s local contrast is much higher than the RAW render’s.

### 7.3 Sharpening and noise

- Do not fit sharpening/NR; they are spatial.
- Apply capture sharpening (light) and output sharpening (by output size) separately.
- For high-ISO images, apply noise reduction before the LUT? Or after? The LUT is color-only; NR before the LUT can change colors near edges. Prefer: decode → light NR → match → adjustments → output sharpening. Test.
- The JPEG’s NR may smooth colors; the match will not. Expect texture differences at high ISO.

---

### 7.4 Camera settings that make matching easier

These are recommendations, not requirements. Change them only if they do not break the look you want.

| Setting | Recommendation | Why |
|---|---|---|
| File format | RAW+JPEG | The pair is the product. |
| JPEG quality | Extra Fine / highest | Fewer compression artifacts in the reference. |
| JPEG color space | sRGB for shares; Adobe RGB only if you need it | Simpler match; fewer gamut surprises. |
| DRO | Off, or one fixed level | Auto DRO is local tone mapping a LUT can’t reproduce. |
| Picture Effect | Off | Local/vignette effects are not matchable. |
| Lens compensation | On (shading/CA/distortion) | The JPEG includes it; keep it consistent. |
| Aspect ratio | 3:2 (full sensor) | Avoids cropped JPEGs that can’t align with the RAW. |
| Picture Profile / Creative Style | Fixed per shoot | Consistency makes recipe profiles reusable. |
| White balance | Fixed Kelvin/Color Filter if the recipe calls for it; AWB is workable | Per-image match handles AWB, but fixed WB is more consistent across a shoot. |
| Noise reduction / detail | Per the recipe | Don’t change the look just for matching; expect texture differences at high ISO. |
| Optional | A gray-card or ColorChecker frame per lighting setup | Improves recipe calibration, not required for per-image match. |

The app should not silently change camera settings; it can show this checklist in the recipe/calibration help.

---

## 8. Quality targets and test protocol

### 8.1 Golden set

At least 50 pairs per camera (A6400, RX100 VII A; A6000 optional), across:

- 5+ recipes, including a B&W recipe,
- daylight, shade, tungsten, mixed,
- skin tones (all tones), sky, foliage, saturated objects,
- low/high key, backlit, high dynamic range,
- ISO 100, 800, 3200, 6400,
- DRO off and on (to measure the penalty),
- sRGB and Adobe RGB JPEGs,
- a cropped/digital-zoom pair (negative test).

### 8.2 Metrics

- ΔE00 mean/p95 on held-out blocks.
- Perceptual visual A/B at 100% and fit-to-screen.
- Skin-tone preference (informal panel of 3–5 photographers).
- Match time and memory.
- Failure modes: low coverage, clipping, aspect mismatch, decoder drift.

### 8.3 Targets

| Metric | MVP target | Stretch |
|---|---|---|
| Mean ΔE00 | < 2.5 | < 1.5 |
| p95 ΔE00 | < 6 | < 4 |
| Good/Excellent rate | ≥ 85% of pairs | ≥ 95% |
| Match time (24 MP, iPad Pro M1) | < 2.5 s | < 1.5 s |
| Match time (24 MP, iPhone 16 Pro) | < 3.5 s | < 2.5 s |
| Peak memory per fit | < 250 MB | < 150 MB |

These are targets, not measured results. AI agents can implement the algorithm, but a human must approve the golden-set ΔE and the visual A/B; agents are not allowed to tune color by vibes or declare a match “good” from a passing test alone.

If the MVP cannot hit mean < 3 on the golden set, stop and reassess before building the editor.

### 8.4 Visual review protocol

- Side-by-side at fit-to-screen: does the overall color/contrast match?
- 100% crop on skin, sky, foliage: are hue shifts plausible?
- Toggle: does the match look like the JPEG, or like a different preset?
- Shadow/highlight rolloff: are blacks crushed or highlights tinted?
- B&W: is the luminance mapping close?

Record pass/fail and notes per pair; use the notes to improve the fit, not to hand-tune individual images.

---

## 9. Performance and memory

### Fit

- Work at long edge 2000–3000 px; 200k samples.
- Convert to Float32; reuse buffers.
- Sample on the CPU from a downscaled `CGImage` (not a full-resolution `CIImage` render).
- Fit the LUT on the CPU with Accelerate; 33³ lattice regression is a sparse system (~100k unknowns), solvable in well under a second for a good implementation. If it is slow, use bin+fill for the MVP.
- Avoid retaining full-resolution buffers; use `autoreleasepool`.

### Apply

- `CIColorCubeWithColorSpace` with a 33³/17³ cube; GPU.
- Preview at 2048 px; export at full resolution.
- Use one shared `CIContext` with a Metal device; don’t create a context per image.
- For batch, process 2–4 images concurrently; bound by memory, not CPU.

### Storage

| Item | Size | 1,000 images |
|---|---|---|
| 17³ LUT Float16 | ~29 KB | ~29 MB |
| 33³ LUT Float16 | ~215 KB | ~215 MB |
| Proxy (2048 px HEIC) | ~1–2 MB | ~1–2 GB |
| Thumbnail (256 px JPEG) | ~20–40 KB | ~20–40 MB |
| Edit record | ~1 KB | ~1 MB |

Use 17³ per-image; 33³ for recipes. Compress LUTs (zlib) if needed; they compress well.

---

## 10. Failure modes and recovery

| Failure | Detection | User experience | Recovery |
|---|---|---|---|
| No JPEG | Pair missing | "Unmatched RAW" badge | Apply recipe or edit manually. |
| Aspect mismatch | > 1% difference | "Can’t match: different crop" | Manual crop/recipe; explain. |
| Low coverage | < 1% cells | "Low color coverage" (Fair/Poor) | Try a different frame; use recipe. |
| Clipped highlights | > 10% clipped | "Highlights clipped in JPEG" | Match midtones; warn. |
| DRO on | Local contrast divergence | "DRO limits match" | Recommend DRO off; approximate. |
| Decoder drift | ΔE increases after OS update | "Match may have drifted" | Re-match; pin decoder. |
| Corrupt file | Decode error | "Can’t read this file" | Skip; remove from project; keep original. |
| Out of memory | Allocation failure | "Not enough memory" | Lower working size; process one at a time. |
| Cancelled | User cancel | Progress stops; partial results kept | Resume/redo. |

---

## 11. Future improvements

1. **Parametric + residual fit** (recommended): smaller, editable, generalizes better.
2. **Multi-image calibration** with ColorChecker/gray card; per-lighting recipe variants.
3. **Local tone mapping approximation** for DRO, using a guided filter or learned model; clearly labeled approximate.
4. **Camera profile database**: precomputed recipe profiles for common camera/recipe combos, user-importable, not bundled without permission.
5. **Learned color transform**: a small neural network or tone-mapping model for local effects; only if it beats the LUT on the golden set and runs on-device.
6. **Soft proofing** for Selphy/A4 printers; ICC profiles where available.
7. **HDR/HLG handling**: view transform + tone mapping for HDR JPEGs.

Do not add these before the MVP proves the core match.

---

## 12. What we will not claim

- "Identical to the camera JPEG." Local processing, sharpening, noise reduction, and JPEG compression make bit-identical impossible.
- "Works on every camera/recipe." The engine is generic; the quality depends on the pair and the recipe. The app should measure and report.
- "One LUT works for all photos." Per-image matches are per-image; recipes are calibrated and labeled approximate.
- "RAW is always better." Sometimes the camera JPEG is the better image; the app should let the user share it untouched.

Honesty is part of the UX. The quality indicator is the contract.
