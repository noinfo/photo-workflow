# 01 — Vision and Scope

Status: Draft v0.6 · 2026-12-26

---

## 1. The frustration, precisely

You shoot RAW+JPEG on Sony cameras. The JPEG is not a thumbnail; it is the finished look. The film recipe is baked into it, and it is usually what you want to share. The RAW is the negative: more headroom, more latitude, but it does not have the look. Today the workflow is split across too many steps:

- Sony's phone app makes you choose between convenience and RAW; on the A6400 and RX100 VII it sends JPEG only.
- The card, the phone, the iPad, and the computer each hold a different subset of the shoot.
- The RAW and JPEG look different, so you either edit each RAW by hand or give up and share the JPEG.
- Basic RAW edits live in one app, sharing presets in another, watermarking in a third, and printing somewhere else.
- The moment you want to send 15 photos to people at an event, the workflow stops being about photographs and becomes about file management.

The frustration is not that any one tool is bad. It is that no tool owns the *loop*: camera → device → look → edit → share.

---

## 2. The product in one sentence

**Pocket Darkroom turns a Sony RAW+JPEG shoot into a matched, editable, share-ready set on an iPhone or iPad, starting from the look your camera already made.**

The working title is a placeholder. The product is a mobile darkroom for people who shoot JPEG for the look and RAW for the safety net.

---

## 3. The insight

A camera JPEG is a rendered image: demosaiced, white-balanced, tone-mapped, color-graded, sharpened, and compressed. A RAW file is scene data. Matching them is not a preset problem; it is a *rendering* problem.

But you already have the answer key for every frame: the camera made both. If we can learn the transform from *this* RAW to *this* JPEG, we can apply that transform to the RAW and get a much closer starting point than any generic preset. The transform can be a 3D LUT, a parametric color model, or a hybrid. The important part is that it is derived from the pair, not guessed from the recipe name.

This is the product's reason to exist. Everything else — import, editing, sharing, printing — is the workflow around that insight.

---

## 4. Target user

### Primary

You.

- Shoots mostly the Sony RX100 VII A, also the A6400, occasionally the A6000.
- Shoots RAW+JPEG because the JPEG has the film recipe and the RAW is the safety net.
- Uses Veres Deni Alex-style Picture Profile recipes.
- Works on an iPhone 16 Pro and an iPad Pro 12.9" (M1), not always at a desk.
- Values speed, reliability, and a calm interface more than a hundred features.
- Shares small sets at events, not a public portfolio.
- May print small zines or 4x6 prints later.
- Is building this as a personal tool first; an App Store release is a later option.

### Secondary (only if the App Store release happens)

- Sony shooters who use in-camera recipes and want RAW flexibility.
- Fujifilm shooters who want a similar RAW+JPEG match workflow (the engine is camera-agnostic; the recipes and camera profiles are not).
- Photographers who want a lightweight event-sharing tool without a subscription DAM.

### Not the target

- Studio photographers doing tethered capture, compositing, or high-volume retouching.
- Users who want a full catalog with facial recognition and cloud collaboration.
- Video-first creators.
- Android users (for now).

---

## 5. Jobs to be done

### Functional

- "When I get back from a shoot, help me get the RAWs and JPEGs onto my iPad without a computer."
- "When the RAWs look flat next to the JPEGs, make them match the film look automatically, per photo."
- "When I want to change something, give me the few RAW controls that matter, not a wall of sliders."
- "When I'm at an event, let me send 15 good photos to the people there in a couple of minutes."
- "When I print, let me make a small zine or a 4x6 without learning a layout program."

### Emotional

- "I want to trust that the photos I shot are the photos I'll see."
- "I don't want to lose an edit because an app crashed or a card was ejected."
- "I want the tool to feel like a camera accessory, not a subscription platform."

### Social

- "I want to hand someone a link or an AirDrop, not explain which app to install."
- "I want my credit/watermark on the photos I share, without it looking like a billboard."

---

## 6. Product principles

These are tie-breakers for design and engineering decisions.

1. **The JPEG is the spec.** The camera's rendering is the reference. When in doubt, match the JPEG, not a generic idea of "correct" color.
2. **One tap to the starting point.** The default action after import is "Match". Advanced controls are available, but never required for a good result.
3. **Never lose an edit.** Autosave, atomic writes, undo, crash recovery, and a persistent outbox. A crash is an inconvenience, not a data loss event.
4. **Originals are sacred.** The app never modifies or deletes a file on the card or in Photos. "Delete" means remove from the project, not destroy the negative.
5. **Local-first.** The core workflow works with no account, no network, and no cloud. Sync is an enhancement, not a dependency.
6. **Speed is a feature.** A progress spinner is not a workflow. Preview fast, export in the background, and show real progress.
7. **Show confidence, not magic.** If a match is poor, say so and offer a fix. Never pretend a bad LUT is good.
8. **Three taps to share.** Select, choose a preset, share. Everything else is an option, not a required step.
9. **The interface disappears.** Large images, few controls, clear states, no modal maze.
10. **Print is a first-class output, not an afterthought.** The same edit should go to screen, share, Selphy, and paper without re-editing.
11. **Don't become a DAM.** Projects, not a lifelong catalog. Export a bundle and get out of the way.
12. **Respect the recipe authors.** Recipes and presets are intellectual property. Import the user's own; don't redistribute someone else's work without permission.

---

## 7. Scope

### MVP (must ship)

- iPhone + iPad app, optimized for iPhone 16 Pro and iPad Pro 12.9" (M1).
- Import from the camera by USB cable or from a card reader; copies everything, JPEGs first.
- Minimal first-run permissions/import guidance (not marketing onboarding).
- RAW+JPEG pairing with confidence and manual fix.
- Per-image match (one tap and batch), match strength, quality indicator.
- Basic RAW edits: exposure, WB, highlights, shadows, whites, blacks, contrast, clarity, saturation, crop/rotate/straighten/flip with rule-of-thirds and Fibonacci-spiral guides.
- Non-destructive edits, autosave, undo/redo.
- Full-resolution export (JPEG/HEIF).
- Event share preset: longest edge, quality, watermark optional, GPS strip, share sheet.
- Persistent outbox with retry.
- Project backup/export bundle (edits + LUTs + thumbnails; originals optional).

### v1.1 (next)

- Recipe library: import `.cube` LUTs, camera/recipe notes, multi-pair calibration.
- Copy/paste/sync adjustments across a selection.
- HSL/color mixer, texture, sharpening/noise reduction.
- Shared Album export, custom filename patterns.
- iCloud sync of edits/recipes (not originals).
- Better iPad layout: sidebar, keyboard shortcuts, multi-window.

### Later

- Canon Selphy 4x6 printing.
- A4 8-page zine layout and PDF export.
- Local web gallery for mixed-device sharing.
- Wireless import: Sony "Send to Smartphone" (JPEG), with "Send to Computer" (RAW, not on the RX100 VII A) parked.
- Culling/rating, face-aware crop, duplicate detection.
- Shortcuts/Action extension, drag-and-drop from other apps.
- Carry the match over to another editor, first Lightroom Classic: the untouched RAW plus settings that editor can read. Idea to check: put the color cube into a camera profile. The detail and local color steps (D-030) probably cannot come along, so the look would be less exact.
- Public App Store distribution, onboarding, support, privacy policy.

### Explicit non-goals

- A full digital asset manager or cloud catalog.
- Video ingest, editing, or grading.
- layers, masks, healing, compositing, HDR merge, panorama.
- Camera tethering or remote control.
- Android or web editing.
- A social network or print marketplace.
- Bundling third-party film recipe packs without a license.

---

## 8. Success metrics

### User outcomes

- **Time to share:** 20 event photos from card insert to share sheet in under 2 minutes.
- **Time to match:** 100 pairs on iPad Pro M1 under 2 minutes; 100 pairs on iPhone 16 Pro under 3.5 minutes.
- **Editing time:** a keeper goes from import to share-ready in under 60 seconds, including match and small adjustments.
- **Adoption:** you use it for three events in a row without falling back to the old workflow.
- **Trust:** you stop keeping a parallel manual edit "just in case".

### Quality

- **Match quality:** mean ΔE00 < 2.5 and p95 < 6 on the golden set (at least 50 pairs per camera); "excellent" pairs mean < 1.5 and p95 < 4.
- **Visual A/B:** at 100% zoom, a matched RAW is indistinguishable from the JPEG in tone and color for 90% of test pairs, excluding local DRO/sharpening differences.
- **No clipped channel surprises:** highlight/shadow clipping warnings are accurate; the match does not silently crush blacks.

### Reliability

- **Zero data loss** in interrupted import/export, low-storage, corrupt-file, and app-kill tests.
- **Crash-free sessions > 99.5%** in personal use and beta.
- **Resume:** an interrupted 500-file import resumes without duplicating or losing files.
- **Export verification:** every exported file is read back and checked for dimensions, color space, and non-zero size.

### Performance

- Cold start < 1.5 s on the reference devices.
- Project open < 0.8 s for 1,000 assets.
- Slider response < 50 ms at preview resolution.
- 24 MP export < 1.5 s on the reference devices.
- Peak memory < 300 MB for a single-image edit; batch processing bounded by a concurrency limit.

### Product (only if released)

- TestFlight beta retention: 70% of testers use it for a second shoot.
- Support load: fewer than 1 in 50 imports requires manual intervention.
- No privacy incidents; no photo leaves the device without explicit action.

---

## 9. Constraints

### Sony ecosystem

- The A6400 and RX100 VII are not on Sony's Creators' App compatibility list; they use Imaging Edge Mobile.
- Imaging Edge Mobile converts RAW to JPEG when sending. With RAW+JPEG, only the JPEG is sent.
- Neither body appears to have built-in stills FTP (verify on your firmware; public compatibility lists say no).
- Therefore RAW needs a cable or card reader in version 1. Sony's separate "Send to Computer" mode reportedly sends RAW from the A6400, but it is not in the RX100 VII A's menu. See [05-import-transfer-storage.md](05-import-transfer-storage.md) §8.

The product should make cable and reader import excellent, and add wireless later through the same import steps.

### Apple ecosystem

- Apple's RAW engine supports the A6000, A6400/A6400A, RX100 VII, and RX100 VII A as of iOS 27/macOS 27 (December 2026 list).
- `CIRAWFilter` is the supported path; decoder behavior can change across OS versions.
- Photos treats a RAW+JPEG pair as one asset, with the JPEG as the primary resource and the RAW as an alternate resource. Third-party apps can retrieve both via PhotoKit.
- iCloud Photos may keep the RAW in the cloud; the app must handle download/progress and offline states.

### Device

- Primary devices: iPhone 16 Pro and iPad Pro 12.9" (M1), both USB-C. Use a USB-C SD reader; the iPad's Thunderbolt/USB 4 port is the faster ingest path.
- RAW files are large: ~20–30 MB per 24 MP ARW, plus ~5–10 MB JPEG. Storage planning matters, especially on a 128 GB iPad.
- Background execution is limited; long imports and exports need `BGContinuedProcessingTask` (iOS 26), resume, and clear foreground guidance.
- Older iPhones/iPads are only a concern if the App Store release happens; the personal build targets the two devices above.

### Build model

- AI agents write most of the code; you direct, review, install builds, and judge photos.
- The repo must be agent-legible: `AGENTS.md`, small modules, explicit specs, deterministic build/test commands, fixtures, and CI.
- Agents cannot judge skin tones, "intuitive", card-reader flakiness, or print color. Those require the human and the devices.
- The plan is the spec; agent tasks are small vertical slices with acceptance tests. See [14-ai-agent-development.md](14-ai-agent-development.md).

### Legal

- Sony, Alpha, RX100, and related marks belong to Sony. Use nominative references only; do not imply affiliation.
- "Film simulation" is strongly associated with Fujifilm. In marketing, prefer "film looks" or "recipe looks".
- Veres Deni Alex's recipes and RAW presets are his intellectual property. The app can import the user's own files; it must not bundle or redistribute them without permission.
- If the App Store release happens, it needs a privacy policy, support URL, and App Store review compliance.

---

## 10. What "good" looks like

A good session:

1. You come back from a walk with 60 RAW+JPEG pairs.
2. You plug the camera or card into the iPad, tap "Import", and the first JPEGs appear within seconds while the RAWs follow.
3. You tap "Match all". The app matches 60 pairs in under two minutes, flags three low-confidence pairs, and shows the rest as ready.
4. You fix two exposures, crop one, and leave the rest alone.
5. You select 12, choose "Event share", check the watermark, and AirDrop them.
6. You close the iPad. The project is saved; the originals are copied to the iPad and still on the card; the edits are in the project bundle.

A bad session:

- The app shows 120 tiles because it treated RAW and JPEG as separate photos.
- The match takes 10 minutes and produces muddy skin tones.
- A crash loses the last 20 edits.
- Sharing re-encodes the camera JPEG at 70% quality and strips the copyright.
- The zine prints upside down.

The plan is designed to prevent the bad session.

---

## 11. Positioning (one paragraph)

For Sony photographers who shoot RAW+JPEG with in-camera film recipes, Pocket Darkroom is a mobile darkroom that turns the camera's JPEG into a per-image reference, matches the RAW to it automatically, and gets a small set of photos shared in minutes. Unlike Lightroom, Darkroom, or Photomator, it starts from the look you already made and treats the RAW+JPEG pair as the unit of work. Unlike Sony's app, it is built for a photographer's actual event workflow, not just file transfer.

---

## 12. What would change this plan

- If the match spike cannot reach mean ΔE00 < 3 on a meaningful test set, the core bet is weak. Pivot to a parametric camera profile + manual preset workflow, or reconsider the product.
- If SD ingest is unreliable on the target iPhone/iPad, the workflow collapses. Test card readers, Files, and Photos early.
- If Apple's RAW decoder for these cameras is poor or changes destructively across OS updates, consider a bundled RAW decoder (e.g., LibRaw) and a longer schedule.
- If the App Store release becomes the goal, add onboarding, support, privacy, pricing, a broader device/test matrix, and review prep; budget roughly 4–8 weeks and a support burden.
- If the AI-agent loop cannot produce mergeable, tested code after two iterations (vague diffs, repeated regressions, invented APIs), slow down and tighten the specs rather than adding more agents.
- If wireless RAW becomes a hard requirement for every camera, the RX100 VII A cannot meet it with the modes known today; the options are a different body or a cable.

---

## 13. One-line scope test

If a feature does not help you **get a Sony RAW+JPEG shoot onto an iPhone/iPad, match the look, make a basic edit, or share a small set quickly**, it is not in the MVP.
