# 08 — Printing

Status: Draft v0.4 · 2026-12-22

Printing is a later phase, but the plan needs to leave room for it now: the same edits should flow to a 4x6 Selphy print or an A4 zine without re-editing.

Two workflows:

1. **Canon Selphy CP1500** — 4x6 dye-sub prints, AirPrint.
2. **A4 8-page zine** — one sheet, one cut, no staples.

---

## 1. Canon Selphy CP1500

### 1.1 What is verified

- The CP1500 supports AirPrint (Canon spec sheet and manual).
- It prints 4x6-class (100×148 mm paper) dye-sub prints.
- It supports glossy, semi-gloss, and satin finishes.
- It connects via Wi-Fi 802.11 b/g (2.4 GHz) and USB-C (for computer/flash drive, not charging).
- Canon’s own SELPHY Photo Layout app is an alternative, but AirPrint means our app can print directly without a vendor SDK.

### 1.2 Print path

```
Edited image → printer paper canvas (use the printer's 4x6 printable rect; Canon 100×148 mm ≈ 1181×1748 at 300 ppi)
  → crop/fit → optional border/caption
  → sRGB → output sharpening for print
  → UIPrintInteractionController (AirPrint)
  → Canon SELPHY CP1500
```

- Use `UIPrintInteractionController` with `UIPrintInfo.outputType = .photo`.
- Select the 4x6 paper size from `UIPrintPaper` / the printer’s supported papers.
- Test borderless vs bordered; the printer may crop or add a margin. The preview must match the print.
- Print one at a time; show status; allow reprint.
- If AirPrint color is poor, provide an "Open in SELPHY Photo Layout" fallback via the share sheet (export a 4x6 JPEG, share to Canon’s app).

### 1.3 Layout

- Canon's 4x6 paper is 100×148 mm, slightly taller/narrower than 3:2 (1.5). Use the printer's printable rect; a 3:2 camera image nearly fills it, with a small crop or border depending on mode.
- Modes:
  - **Fill** (crop to the paper aspect) — default for a full-bleed print.
  - **Fit** (white border) — preserves the whole frame.
  - **Polaroid-style border** — optional; thicker bottom border, caption area.
- Add a small caption/date on the border (optional); never over the image unless the user chooses.
- Watermark: off by default; a small credit on the border is better for prints.

### 1.4 Color and paper

Dye-sub has a smaller gamut and different contrast than a screen. Expect:

- saturated reds/oranges to shift,
- deep shadows to block up,
- highlights to roll off,
- skin tones to warm slightly.

Plan a calibration test:

1. Print a test image with a gray ramp, skin tones, sky, foliage, saturated primaries, and a black/white patch.
2. Compare under daylight (D50-ish) and indoor light.
3. Adjust a "Selphy" output preset: brightness, contrast, saturation, shadow lift.
4. Reprint and compare; document the offsets.
5. Repeat for glossy vs satin if the user changes media.

Do not promise ICC-accurate proofing through AirPrint; the color path is partly opaque. A measured, repeatable preset is better than a theoretical profile.

### 1.5 Print UX

```
Print 4x6
[preview]
Fit: (•) Fill  ( ) Fit  ( ) Border
Finish: Glossy / Semi-gloss / Satin (printer-dependent)
Caption: [ optional ]
Copies: 1
[Print]
```

- Show the printable area and safe margins.
- Warn if the image is low resolution for the 4x6 paper at 300 ppi (< ~1181×1748; use the printer's printable rect).
- Show "Printer not found" with a link to Wi-Fi settings.
- Print status: preparing, sending, printing, done/failed.
- Keep a "recent prints" list for reprints.

### 1.6 Acceptance tests

- A 3:2 image prints with only the expected paper-aspect crop in Fill mode; the preview matches.
- A 4:5 image in Fit mode shows the whole frame with even borders.
- The print orientation matches the preview.
- Ten consecutive prints do not jam or duplicate.
- Color is acceptable under daylight; the preset is documented.
- AirPrint failure shows a clear error and the job can be retried.

---

## 2. A4 8-page zine

### 2.1 The format

One A4 landscape sheet, printed on one side, folded and cut into an 8-page booklet.

- Sheet: A4 landscape, 297 × 210 mm.
- Panels: 4 columns × 2 rows, each 74.25 × 105 mm.
- Print: one side only, actual size (100%), landscape.
- Fold: in half long way; fold into eight panels; cut a horizontal slit across the two middle panels; fold into a booklet.
- No staples, glue, or thread.

### 2.2 Imposition (verified)

On the flat sheet:

| Panel position | Top row (printed upside down) | Bottom row (right way up) |
|---|---|---|
| 1st from left | Page 5 | Page 6 |
| 2nd from left | Page 4 | Page 7 |
| 3rd from left | Page 3 | Page 8 (back cover) |
| 4th from left | Page 2 | Page 1 (front cover) |

So the top row, left to right, is **5, 4, 3, 2**, rotated 180°. The bottom row, left to right, is **6, 7, 8, 1**, upright. Page 1 is the front cover; page 8 is the back cover.

### 2.3 Cut and fold

Coordinates on A4 landscape (297 × 210 mm), origin at the lower-left:

- Vertical fold lines at x = 74.25, 148.5, 222.75 mm.
- Horizontal fold line at y = 105 mm.
- Cut: horizontal along y = 105 mm, from x = 74.25 to x = 222.75 mm (through the two middle panels only).
- Do not cut to the sheet edge; do not cut the vertical folds.

Fold sequence:

1. Print one side, landscape, 100% scale.
2. Fold in half along the long horizontal center line; crease; unfold.
3. Fold in half along the short vertical center line; crease; unfold.
4. Fold each outer edge to the center crease to make the quarter folds; unfold.
5. Fold the sheet in half along the vertical center; cut the horizontal slit through both layers from the center fold to the next crease (this creates the full slit when unfolded).
6. Unfold, fold along the long horizontal center line with the print outside, push the ends together so the slit opens into a diamond, and flatten into a booklet with page 1 on the front.

### 2.4 Page design

- Each panel is 74.25 × 105 mm (aspect ≈ 0.707, A6-ish).
- Safe margin: 5 mm from the panel edge for text/important content; images may bleed to the panel edge but not to the sheet edge.
- Home printers cannot print to the sheet edge; keep a 5 mm sheet margin. Full-bleed panels will have a thin white border unless trimmed.
- Gutter: the fold side loses ~2–3 mm visually; keep faces/text away from the fold.
- Resolution: 300 ppi at panel size → 877 × 1240 px per panel. Use higher-resolution originals and downscale.
- Color: sRGB; the printer may be more saturated; test.
- Paper: 120–160 gsm matte/inkjet; thick paper cracks at folds. Score folds if needed.
- Text: vector, embedded fonts; minimum 8 pt for captions, 10–12 pt for body.
- Marks: optional dashed fold lines and a solid cut line; or edge ticks only for a clean look.

### 2.5 Zine UX

```
Zine — 8 pages from one A4 sheet
[cover] [p2] [p3] [p4]
[p5] [p6] [p7] [back]

Pages: 8/8 selected
Style: (•) Full bleed  ( ) White border  ( ) Polaroid
Captions: On/Off
Marks: (•) Edge ticks  ( ) Full lines  ( ) None
Margin: 5 mm
[Preview folded]  [Export PDF]  [Print]
```

- Pick exactly 8 images; page 1 is the cover, page 8 the back cover.
- Reorder by drag; swap cover.
- Optional captions/page numbers; keep them inside the safe area.
- "Preview folded" shows a 3D-ish or page-by-page preview; at minimum, show the flat sheet with page numbers and a folded reading-order strip.
- Export a PDF with:
  - one A4 landscape page,
  - 300 ppi images,
  - vector text,
  - crop/fold marks optional,
  - PDF metadata (title, author).
- Print via AirPrint or share the PDF to a print shop.
- Include an in-app "How to fold" sheet with the six steps; do not print it on the zine sheet.

### 2.6 Imposition engine

Model the template generically:

```swift
struct ZineTemplate {
    let paper: CGSize          // 297×210 mm
    let rows: Int              // 2
    let columns: Int           // 4
    let panelSize: CGSize      // 74.25×105 mm
    let pageMap: [Int]         // flat panel index -> page number (1...8)
    let rotations: [Int]       // 0 or 180 per panel
    let cutSegments: [Segment] // horizontal slit
    let foldLines: [Line]
}
```

For the A4 8-page template:

- `pageMap` (left-to-right, top row then bottom row): `[5,4,3,2, 6,7,8,1]`
- `rotations`: `[180,180,180,180, 0,0,0,0]`

Render the PDF with `UIGraphicsPDFRenderer` at 300 dpi; place images with aspect fill/fit; draw text; draw marks in a light gray/red (user choice). Test the output by printing at 100% and measuring the panel dimensions.

### 2.7 Folding instructions (in-app)

1. Print on one side, A4 landscape, 100% scale. Do not "fit to page".
2. Fold in half along the long edge; crease; unfold.
3. Fold in half along the short edge; crease; unfold.
4. Fold each outer edge to the center crease; unfold. You should see 8 panels.
5. Fold in half along the short edge; cut along the center horizontal line through the two middle panels only.
6. Unfold; fold along the long horizontal center line with the print outside; push the ends together so the slit opens; flatten. Page 1 is the cover.

Add a diagram with the cut line in red and folds dashed.

### 2.8 Acceptance tests

- The PDF prints at 100% with panels exactly 74.25 × 105 mm (measure with a ruler).
- The top row is upside down on the flat sheet; after folding, every page reads upright.
- The cut is only through the two middle panels; the sheet does not fall apart.
- Page order reads 1, 2–3, 4–5, 6–7, 8.
- Text is inside the safe area; no text is cut off at the fold.
- A full-bleed image has no unexpected white stripe beyond the printer margin.
- The fold instructions match the actual template.

---

## 3. Color and paper testing

### 3.1 Test targets

- A gray ramp (0–100%) to check contrast/black crush.
- Skin tones (light/medium/deep) to check hue shifts.
- Sky/foliage to check saturation.
- Saturated primaries to check gamut clipping.
- A black-and-white high-contrast image to check neutrality.

### 3.2 Viewing

- Judge prints under daylight (window light, 5000–6500 K) and typical indoor light.
- Do not judge under a warm desk lamp only.
- Compare the print to the screen at a reasonable brightness (not max).

### 3.3 Presets

Create output presets per printer/paper:

- `Selphy Glossy`
- `Selphy Satin`
- `A4 Matte 120gsm`
- `A4 Glossy`

Each preset can adjust brightness/contrast/saturation/shadow lift. Document the settings and the test date. Re-test when ink/paper changes.

---

## 4. Later expansions

- **4-page A4 folded card** (one fold, 4 panels) for invitations/thank-yous.
- **A3 8-page zine** (larger panels).
- **Contact sheet** (35-up) for selection/proofing.
- **Postcard** 4x6 with a caption/address area.
- **Soft proofing** with ICC profiles where the printer/manufacturer provides them.
- **CMYK PDF export** for a print shop; requires a different color path and is not a consumer feature.
- **Canon SELPHY Photo Layout integration** if a URL scheme/API exists; otherwise share a 4x6 JPEG to the app.

Do not build these before the Selphy and A4 zine are reliable.

---

## 5. Print acceptance summary

| Test | Pass criteria |
|---|---|
| Selphy 3:2 fill | Preview matches; only the expected paper-aspect crop; orientation correct. |
| Selphy 4:5 fit | Whole frame visible; even border. |
| Selphy color | Acceptable skin/neutrals under daylight; preset documented. |
| Selphy batch | 10 prints, no failures/duplicates. |
| Zine imposition | Pages read 1–8; top row upside down correctly. |
| Zine cut | Slit only through two middle panels; booklet holds together. |
| Zine text | Inside safe area; legible at 100%. |
| Zine PDF | 300 ppi images; vector text; A4 landscape; marks optional. |
| Fold instructions | Match the template; first-time user succeeds. |
