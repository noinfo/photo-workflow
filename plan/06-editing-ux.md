# 06 — Editing UX

Status: Draft v0.6 · 2026-12-26

The interface should feel like a camera accessory: immediate, quiet, and predictable. The user should not need to understand color science to get a good result.

**Reference devices:** iPhone 16 Pro (capture/share) and iPad Pro 12.9" M1 (editing). The iPad is the primary canvas; the iPhone is the primary quick-share device.

---

## 1. Design goals

1. **The photo is the interface.** Chrome is dark, small, and out of the way. The image gets the space.
2. **One obvious next action.** After import: Match. After match: Review. After review: Share.
3. **Few controls, well chosen.** The MVP has six light controls, one match control, and crop. Advanced tools are behind a "More" tab, not on the first screen.
4. **State is always visible.** Paired/unpaired, matched/not, edited/shared, offline. No guessing.
5. **No dead ends.** Every error has a recovery action. Every empty state has a next step.
6. **Fast feedback.** Sliders feel immediate; batch work shows progress and can continue in the background.
7. **Accessible by default.** VoiceOver, Dynamic Type, contrast, Reduce Motion.

---

## 2. Information architecture

```
Projects
├── Project
│   ├── Review (grid)
│   │   ├── Filters (paired, unmatched, needs attention, edited, shared)
│   │   └── Selection mode
│   ├── Develop (single photo)
│   │   ├── Match
│   │   ├── Light
│   │   ├── Color
│   │   ├── Crop
│   │   └── More (later)
│   ├── Share
│   └── Print (later)
├── Recipes
├── Outbox
└── Settings
    ├── Import
    ├── Storage
    ├── Appearance
    ├── Diagnostics
    └── About
```

Navigation:

- iPhone: tab bar for Projects / Recipes / Outbox / Settings; project screens push.
- iPad: sidebar for Projects / Recipes / Outbox / Settings; project grid + detail; editor can use a three-column layout later. MVP can use the same navigation with a larger canvas.

---

## 3. Screen-by-screen

### 3.1 Projects

```
┌─────────────────────────────────────┐
│ Pocket Darkroom            + Import │
│                                     │
│ ┌─────────────┐  ┌─────────────┐   │
│ │  [cover]    │  │  [cover]    │   │
│ │ Harbor walk │  │ Studio test │   │
│ │ 84 pairs    │  │ 12 pairs    │   │
│ │ 2h ago      │  │ Yesterday   │   │
│ └─────────────┘  └─────────────┘   │
│                                     │
│ Recent                              │
│ ...                                 │
└─────────────────────────────────────┘
```

- Large cover thumbnails, project name, pair count, last edited, camera badges.
- "+ Import" is always visible.
- Long-press: rename, duplicate, archive, export bundle, delete.
- Swipe: archive/delete (the confirmation says the app's copies are deleted and offers an export; the camera and card are untouched).
- Empty state: "Connect your camera or card reader" with "Choose a folder" as the fallback.

### 3.2 Import review

A sheet, not a full screen:

```
84 new pairs · 3 RAW only · 1 JPEG only
212 already imported · 6 videos ignored
Add to: New project “Harbor walk”  [Change]
Needs 2.9 GB · 41 GB free
[Show details]                 [Import]
```

Details expand to a list with per-item status and reasons. Duplicates are off by default; unpaired RAWs are on.

### 3.3 Review grid

```
┌─────────────────────────────────────┐
│ ‹ Harbor walk   84 pairs   [Match all]│
│ [All] [Needs attention 3] [Edited 5] │
│                                     │
│ ┌────┐ ┌────┐ ┌────┐ ┌────┐        │
│ │ R/J│ │ R/J│ │ !  │ │ R/J│        │
│ └────┘ └────┘ └────┘ └────┘        │
│ ┌────┐ ┌────┐ ┌────┐ ┌────┐        │
│ │ R  │ │ R/J│ │ ✓  │ │ R/J│        │
│ └────┘ └────┘ └────┘ └────┘        │
│                                     │
│ 18 selected            [Share]      │
└─────────────────────────────────────┘
```

- Tiles are square-ish (4:5 or 1:1) with the image cropped to fill; tap to open.
- Badges:
  - `R/J` paired,
  - `R` RAW only,
  - `!` needs attention (low-confidence match, unpaired, error),
  - `✓` edited/shared (small, unobtrusive).
- Filter chips at top; counts live.
- "Match all" is a prominent button until all pairs are matched; then it becomes a progress/status chip.
- Selection mode: tap "Select", then tap tiles; bottom bar shows count + Share + More (pair, remove, export).
- Sort menu: capture time, filename, import order.
- Thumbnails use the camera JPEG for JPEG assets and a draft RAW render for RAWs; the matched preview replaces it when ready.

### 3.4 Develop (iPhone)

```
┌─────────────────────────────────────┐
│ ‹  Harbor walk        ↶ ↷   ⋯       │
│                                     │
│                                     │
│              [ image ]              │
│                                     │
│                                     │
│  [Match ✓ Good]   [Before]          │
│                                     │
│  ┌────┐┌────┐┌────┐┌────┐          │
│  │    ││    ││    ││    │  filmstrip│
│  └────┘└────┘└────┘└────┘          │
│                                     │
│  [Match] [Light] [Color] [Crop]     │
│                                     │
│  Exposure            +0.30          │
│  ─────────●─────────                │
│  Contrast            +10            │
│  ───────────●───────                │
│  ...                                │
└─────────────────────────────────────┘
```

- Top bar: back, project name, undo/redo, more (info, reset, copy/paste, export).
- Canvas: fit-to-screen; pinch to zoom; double-tap to 100%; drag to pan.
- Press-and-hold canvas: show the camera JPEG (or the unedited RAW if "before" is set to neutral). A small "JPEG" / "Before" label appears.
- Match chip: "Matched · Good" or "Needs attention"; tap to open the Match panel.
- Filmstrip: horizontal, selected item highlighted; scrolls with the current photo. A small badge shows matched/edited.
- Tool tabs: Match, Light, Color, Crop. "More" later.
- Sliders: large touch targets, value label, double-tap to reset, long-press for fine control (± with drag). Haptics at 0 and detents.
- Bottom safe area: no controls under the home indicator.

### 3.5 Develop (iPad)

```
┌───────────┬─────────────────────────┬──────────────┐
│ Projects  │                         │  Match       │
│           │                         │  [Good 94%]  │
│ Harbor    │        [ image ]        │  Strength 80│
│ 84 pairs  │                         │  ──────●───  │
│           │                         │  [Re-match]  │
│ Filters   │                         │              │
│           │                         │  Light       │
│           │                         │  Exposure    │
│           │                         │  ...         │
│           ├─────────────────────────┤              │
│           │  [filmstrip]            │  Color       │
└───────────┴─────────────────────────┴──────────────┘
```

- Sidebar: projects/filters; can collapse.
- iPad Pro 12.9": large canvas; supports split before/after (draggable divider).
- Inspector: tool tabs on the right; sliders vertical or horizontal depending on space.
- Filmstrip: bottom, full width.
- Keyboard: arrows navigate, `M` match, `Space` before/after, `⌘Z` undo, `⌘S` export, `⌘↩` share.
- Multi-window later: compare two projects.

### 3.6 Match panel

```
Match to camera JPEG
┌────────────┐  ┌────────────┐
│  JPEG ref  │  │  Matched   │
└────────────┘  └────────────┘
Quality: Good (ΔE 1.8, coverage 12%)
[ ] Use recipe instead: Kodak Gold V2
Strength  ─────────●────  85%
[Re-match]  [Remove match]
Why this rating?
```

- Shows the reference JPEG and the matched RAW side by side (small).
- Quality label + reason; "Why?" opens a short explanation (coverage, clipping, DRO, aspect).
- "Use recipe" switch for RAW-only or when the JPEG is not the target.
- Strength slider; default 100% for the first match, remember last value per project.
- Re-match is disabled if the pair is unpaired.
- Remove match returns to neutral RAW; confirm if there are edits on top.

### 3.7 Light panel

Controls (MVP):

- Exposure (−3…+3 EV)
- Contrast (−100…+100)
- Highlights (−100…+100)
- Shadows (−100…+100)
- Whites (−100…+100)
- Blacks (−100…+100)

Each has a reset (double-tap label), a value, and a subtle "auto" suggestion? No auto in MVP; keep it manual and predictable.

### 3.8 Color panel

MVP:

- Saturation (−100…+100)
- Vibrance (−100…+100)
- Temperature (Kelvin or relative −100…+100)
- Tint (−100…+100)
- Eyedropper (WB picker)

Later:

- HSL 8 channels
- Color grading (shadows/mids/highlights)
- Black & white mix

### 3.9 Crop panel

- Aspect presets: Original, 1:1, 4:5, 3:2, 16:9, Free.
- Rotation: 90° steps, flip horizontal/vertical.
- Straighten: slider (−15…+15°) with a visible horizon grid.
- Crop handles: drag corners/edges, move the crop, reset to original.
- Guides: off, rule of thirds, Fibonacci spiral. The spiral can be rotated/mirrored; guides are display-only and never exported.
- "Reset crop" resets crop, rotation, straighten, and flip.
- Crop/rotation are non-destructive; the original is always recoverable.
- When cropping, the match LUT remains valid; no re-fit needed.

### 3.10 Share screen

See [07-sharing.md](07-sharing.md). UX summary:

```
Share 18 photos
Preset: [Event share ▾]
Longest edge 2048 · JPEG 82 · sRGB
Watermark: On (© Your Name)  [Edit]
Location: Remove
[Preview first]  [Share]
```

A horizontal preview of the first 3–5 exports, the preset summary, and a single primary button. Advanced options are collapsed.

### 3.11 Outbox

- List of export jobs with status, count, destination, time.
- "Share again", "Save to Files", "Clear".
- Failed jobs show the error and a retry.
- Jobs survive app kill; the files are on disk.

### 3.12 Recipes

- List of recipe profiles with camera, lighting, quality, pair count.
- Detail: preview, stats, apply to selection, export `.cube`, delete.
- "Calibrate new recipe" wizard: select pairs, name, camera, lighting, fit, review, save.
- Import `.cube` via Files.
- No bundled third-party recipes.

### 3.13 Settings

- Import: auto-match on import.
- Storage: usage, clear cache, clear shared exports, project bundles.
- Appearance: system/light/dark.
- Diagnostics: export logs, crash reports opt-in.
- About: version, licenses (LUTzy MIT attribution), privacy.

---

## 4. Visual design

### Tone

- Dark, neutral chrome; the photo is the brightest thing on screen.
- Accent color: a warm amber or a muted teal? Choose one. Recommendation: warm amber (#D89A4A) for match/primary, cool gray for secondary. Avoid pure white chrome.
- Typography: system font (SF Pro); rounded for numbers? Keep SF Pro; monospaced digits for values.
- Icons: SF Symbols; no custom icon set in the MVP.
- Corners: 12–16 pt; controls 10–12 pt; no excessive shadows.
- Background: near-black (#0E0E10) in dark mode; warm off-white (#F7F4EF) in light mode. The image should not sit on pure black if it has dark shadows; use a subtle border.

### Color and contrast

- Text: primary 90% white, secondary 60%, tertiary 40% in dark mode; inverse in light.
- Accent only for primary actions and match state; not for decoration.
- Quality colors: green (good), amber (fair), red (poor) with icons/text, not color alone.
- Histogram: RGB channels with clipping toggles; use accessible colors.

### Motion

- 150–250 ms transitions; spring for sheets; no bouncing.
- Match progress: a thin ring around the match chip; not a full-screen spinner.
- Reduce Motion: cross-fade instead of slide; no parallax.

### Haptics

- Light impact on slider detents and selection.
- Success notification on export complete.
- Warning on failed export.
- Respect the system haptics setting.

---

## 5. Interaction details

### Gestures

| Gesture | Action |
|---|---|
| Tap tile | Open Develop |
| Double-tap canvas | Zoom 100% / fit |
| Pinch | Zoom |
| Drag | Pan (when zoomed) |
| Press-and-hold canvas | Show reference/before |
| Swipe filmstrip | Previous/next |
| Swipe down on canvas (not zoomed) | Back to grid? Avoid; use the back button. |
| Long-press slider label | Reset |
| Two-finger tap | Toggle before/after? Optional. |

Avoid hidden gestures that conflict with system navigation. Every gesture has a visible alternative.

### Sliders

- Track height 4 pt; thumb 28 pt; touch target 44 pt.
- Value label above/beside; tap to edit numerically (optional).
- Fine control: drag vertically after horizontal? Keep it simple: long-press then drag for 0.1 increments.
- No acceleration curves that make small adjustments impossible.
- Double-tap the label to reset; a small "reset" button appears when changed.

### Selection

- Tap "Select" to enter; tap tiles to toggle; drag to range-select (later).
- Bottom bar: count, Share, More.
- "Select all" / "Select none" in the More menu.
- Selection survives filter changes? Yes, but show "18 selected (3 hidden by filter)" to avoid confusion.

### Before/after

- Press-and-hold: show the reference. Which reference?
  - If a match exists: the camera JPEG.
  - If no match: the neutral RAW.
  - A small label says which.
- Split view (iPad): draggable divider; double-tap divider to reset to center.
- "Before" never changes the edit.

### Batch

- Select > Match: shows a progress sheet with counts and a cancel; the grid updates as results arrive.
- Select > Apply look/recipe: same.
- Select > Export: goes to Share with the selection.
- Errors are summarized; tap to see the failed items.

---

## 6. Empty, loading, and error states

### Empty project

```
No photos yet
Connect your camera or card reader.
[Choose a folder instead]
```

### No pairs

```
12 RAW files, no matching JPEGs
You can apply a recipe or edit them manually.
[Choose recipe]  [Edit]
```

### Match running

```
Matching 42 of 84…
[Cancel]
```
The grid remains scrollable; matched tiles update in place.

### Poor match

```
This match is approximate
The JPEG has strong local contrast (DRO?) or few colors.
Try a different reference frame or a recipe.
[Use recipe]  [Edit manually]
```

### Import interrupted

```
Import paused
Reconnect the camera or card to continue. 84 photos are already here.
[Resume]
```

### Export failed

```
Couldn’t export 2 of 18 photos
Not enough space. Free up 240 MB and retry.
[Retry]  [View details]
```

### Permission

```
Pocket Darkroom needs access to your photo library to import RAW+JPEG pairs.
[Continue]  [Not now]
```
Explain why before the system prompt; handle limited access gracefully.

---

## 7. Accessibility

- **VoiceOver:** every control has a label, value, and hint. Sliders are adjustable; the canvas has a description ("Photo 3 of 18, matched, good quality").
- **Dynamic Type:** layouts reflow; no text clipped at XXXL; values can truncate but remain accessible.
- **Contrast:** meet WCAG AA for text; quality states use icon + text, not color alone.
- **Reduce Motion:** replace slides/springs with fades; no auto-playing transitions.
- **Differentiate Without Color:** badges use shapes/labels.
- **Hit targets:** ≥ 44×44 pt.
- **Focus:** iPad keyboard focus rings; full keyboard access.
- **Captions/alt:** the app doesn't generate captions; it exposes metadata and a user note field (later).

---

## 8. Onboarding

Goal: first import in under 2 minutes without documentation.

1. **Welcome:** one sentence: "Match your Sony RAWs to the film look your camera already made."
2. **Photo access:** explain why; request; handle limited.
3. **Import:** "Connect your camera or card reader" with a simple diagram; folder picker as fallback.
4. **First project:** name it; import 5–10 photos.
5. **First match:** show a before/after; tap Match; explain the quality badge.
6. **First share:** select 3; show the Event preset; share.
7. **Done:** "You can change everything later. Originals are never modified."

Do not require an account, a tutorial video, or a cloud sign-in.

---

## 9. Design system (MVP)

| Token | Value |
|---|---|
| Background (dark) | #0E0E10 |
| Surface (dark) | #1A1A1D |
| Surface raised | #242428 |
| Text primary | #F2F0EB (90%) |
| Text secondary | #B8B4AC (60%) |
| Accent | #D89A4A |
| Success | #4FAE7A |
| Warning | #D9A441 |
| Danger | #D96A5A |
| Corner radius | 12 / 16 |
| Spacing | 4 / 8 / 12 / 16 / 24 / 32 |
| Type | SF Pro; 34/28/22/17/15/13/11 |
| Control height | 44 pt minimum |

Photography apps live or die on the image presentation. Use a neutral surround, no gradients behind the photo, and a subtle 1 px border so dark images do not merge into the background.

---

## 10. UX acceptance tests

1. A first-time user can import 10 photos from a card and see them without reading docs.
2. The primary action after import is obvious (Match all).
3. A matched photo can be compared to its JPEG with one press.
4. A slider change is visible in under 50 ms and survives a force-quit.
5. A poor match explains itself and offers a next step.
6. A user can select 15 photos and reach the share sheet in three taps from the grid.
7. Every error state has a recovery action.
8. VoiceOver can complete import → match → edit exposure → share.
9. XXXL text does not clip critical labels.
10. The app never blocks the UI on a batch operation.

---

## 11. What not to build in the MVP

- A full histogram/curve editor.
- Layers, masks, brushing, healing.
- A file browser or folder tree.
- A social feed or discover page.
- Animated tutorials.
- Custom themes beyond light/dark.
- A settings labyrinth.

The MVP should feel finished, not stripped. Fewer controls, better defaults, clear states.
