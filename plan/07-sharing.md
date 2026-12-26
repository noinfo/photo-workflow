# 07 — Sharing

Status: Draft v0.6 · 2026-12-26

Sharing is where the workflow either feels fast or falls apart. The target is simple: **select a small set, choose a preset, share, done** — with the photos looking right and the metadata behaving.

---

## 1. Sharing principles

1. **Don't re-encode when you don't have to.** If a photo has no edits, share the camera JPEG untouched (except metadata policy). The camera already made the JPEG you liked.
2. **Render only what changed.** If a photo is matched or edited, render from the RAW with the edit stack.
3. **One preset, not ten settings.** The event preset should be one tap; advanced controls are optional.
4. **Watermark is a choice, not a default trap.** Show a clear preview; remember the last choice per preset.
5. **Metadata is part of the photo.** Strip GPS by default for shares; preserve copyright/credit; never silently remove capture date.
6. **The outbox is the source of truth.** Export once, share many times, retry without re-rendering.
7. **Verify before claiming success.** Read back the exported file; show real counts.

---

## 2. Export pipeline

```
Source selection
  → resolve assets (camera JPEG or RAW)
  → render if needed (match + edits + crop)
  → output sharpening for size
  → resize (Lanczos, longest edge)
  → watermark
  → metadata policy
  → color space conversion (sRGB)
  → encode JPEG/HEIF
  → atomic write to Outbox
  → verify (dimensions, color space, file size)
  → share sheet / save / shared album
```

### 2.1 Source choice

| Condition | Source | Why |
|---|---|---|
| No match, no edits, JPEG exists | Camera JPEG bytes | Zero re-encode; fastest; preserves the exact look. |
| Match only, no manual edits | Rendered RAW through the match LUT | The point of the app; gives RAW headroom. |
| Manual edits | Rendered RAW | Edits exist only in the app. |
| RAW only | Rendered RAW | No JPEG alternative. |
| JPEG only | JPEG + JPEG adjustments (later) | MVP: share the JPEG or apply global adjustments if supported. |

The UI should show a small badge: "Camera JPEG" or "Edited RAW" on the share preview, so the user knows what they are sending.

### 2.2 Resize

- Longest edge presets: 1024, 1600, 2048, 4096, Original.
- Default: 2048 for event share; 1600 for messaging; 4096 for high-quality sharing; Original for archive/print.
- Never upscale unless the user explicitly chooses "Upscale" (not recommended).
- Use Lanczos or Core Image’s high-quality scaler; avoid nearest/bilinear for downsizing.
- Preserve aspect ratio; apply orientation; no fractional pixel dimensions (round to integer, keep aspect within 1 px).

### 2.3 Output sharpening

- Apply only on export, after resize.
- Amount depends on output size and screen/print:
  - share 2048: light (0.3–0.5 radius, low amount),
  - full-res: capture sharpening only,
  - print: separate print sharpening (later).
- Never bake output sharpening into the edit stack.

### 2.4 Format and quality

- JPEG: default for compatibility; quality 82 for event share, 90–95 for high-quality/watermark re-encode.
- HEIF: optional for storage/Apple-only sharing; not default because Android/Windows compatibility is inconsistent.
- Progressive JPEG: optional; slower to encode, slightly better for web. Default baseline for compatibility.
- Chroma subsampling: 4:2:0 for share (smaller), 4:4:4 for high-quality (larger). Default 4:2:0 at q82; 4:4:4 at q95 if the user chooses.
- Strip metadata? No — apply the policy, don’t blanket-strip.

### 2.5 Color space

- sRGB for all shares by default; embed the sRGB ICC profile.
- If the source is Adobe RGB and the user explicitly wants it, offer "Adobe RGB (compatibility warning)".
- Convert with perceptual/relative colorimetric intent; test skin tones and saturated colors.
- Do not share a Display P3 image to a service that ignores profiles; it will look oversaturated.

### 2.6 File naming

Pattern tokens:

- `{date}` = `YYYY-MM-DD`
- `{project}` = slugified project name
- `{seq}` = zero-padded sequence (001)
- `{original}` = original stem
- `{camera}` = camera model slug

Default event pattern: `{date}-{project}-{seq}.jpg` → `2026-12-22-harbor-walk-001.jpg`.

Collision handling: if the file exists, increment `-2`, `-3`, or use a job-specific subfolder. Never overwrite silently.

---

## 3. Export presets

Presets are immutable snapshots at job creation. Editing a preset later does not change queued jobs.

| Preset | Longest edge | Format | Quality | Watermark | GPS | Use |
|---|---|---|---|---|---|---|
| **Event share** | 2048 | JPEG | 82 | On (optional) | Strip | AirDrop/Messages at an event |
| **Message** | 1600 | JPEG | 80 | Off | Strip | WhatsApp/iMessage, small |
| **High quality** | 4096 | JPEG | 92 | Optional | Strip | Client/friend download |
| **Original** | Original | JPEG/HEIF | 95 | Optional | Preserve | Archive/print |
| **Print 4x6** | Printer paper size (~1800 px long edge) | JPEG | 95 | Off | Preserve | Selphy (later) |
| **Zine** | 300 ppi panel | PDF/JPEG | 95 | Off | Preserve | A4 zine (later) |

### 3.1 Preset editor

- Name, longest edge, format, quality, color space.
- Watermark on/off + which watermark.
- Metadata: strip GPS, preserve copyright, add credit, strip all EXIF (advanced).
- Filename pattern.
- Output sharpening on/off.
- "Reset to default".

Keep the default preset list short; let the user duplicate and customize.

---

## 4. Watermarking

### 4.1 Text watermark

Fields:

- text (e.g., `© Your Name`, `@yourhandle`, event name),
- font (system fonts; a few curated choices),
- size relative to the image short edge (e.g., 2.5–5%),
- color (white/black/custom) with opacity,
- position (9 anchors),
- margin relative to short edge (e.g., 2%),
- optional subtle shadow/outline for legibility on light/dark images.

Defaults:

- bottom-right,
- white, 70% opacity,
- 3% of short edge,
- 2% margin,
- subtle shadow.

### 4.2 Logo watermark

- Import a PNG with alpha; store in app.
- Scale relative to short edge (e.g., 8–15% width).
- Position/margin/opacity.
- Never distort; preserve aspect.
- Provide a "safe on busy backgrounds" preview (light/dark sample).

### 4.3 Watermark rendering

- Render after resize and output sharpening, before encoding.
- Use Core Graphics/Text with the display’s color space, then convert to output sRGB.
- Keep the watermark inside the safe area; never crop it.
- For very small images (long edge < 800), reduce or skip with a warning.
- For print, default off (the print is the artifact); allow a small credit.

### 4.4 Metadata credit

- Add `Artist`, `Copyright`, `Credit`, `UsageTerms` where supported.
- Preserve the camera’s existing copyright if present; don’t overwrite with a blank.
- Optionally add a caption/event name to IPTC.
- Watermark text and metadata credit should be consistent; let the user set both in one place.

---

## 5. Metadata policy

| Field | Event share default | High-quality default | Original/archive |
|---|---|---|---|
| Capture date/time | Keep | Keep | Keep |
| Camera/lens/ISO | Keep | Keep | Keep |
| GPS | **Strip** | **Strip** | Preserve |
| Copyright | Preserve/add | Preserve/add | Preserve |
| Artist/credit | Add | Add | Preserve |
| Orientation | Normalize | Normalize | Preserve |
| Thumbnail | Regenerate | Regenerate | Preserve |
| Maker notes | Strip | Strip | Preserve |
| XMP/IPTC | Preserve copyright/caption | Preserve | Preserve |

Notes:

- Stripping GPS is a privacy default, not a moral judgment; the user can override.
- Preserve capture time even when stripping GPS; it is useful and not sensitive by itself.
- Some services strip metadata on upload regardless; the app can only control the file it hands over.
- For legal/credit, embed copyright and credit; don’t rely on the watermark alone.

---

## 6. Event share flow

### 6.1 The three-tap path

1. In the grid, tap **Select** and choose 12–20 photos.
2. Tap **Share**.
3. Choose **Event share** (preset is remembered), review the count/preview, tap **Share** → AirDrop/Messages/Files.

That is the target. The preset summary should be visible without opening a settings dialog.

### 6.2 Share screen layout

```
Share 18 photos
┌─────────────────────────────────────┐
│ [preview 1] [preview 2] [preview 3] │
│                                     │
│ Preset   Event share          ▾     │
│ Size     2048 px long edge          │
│ Format   JPEG · 82 · sRGB           │
│ Watermark  © Your Name        Edit  │
│ Location   Remove                   │
│ Names      2026-12-22-harbor-001    │
│                                     │
│ [ ] Save to Photos after sharing     │
│                                     │
│            [Share 18]               │
└─────────────────────────────────────┘
```

- Previews are rendered at thumbnail size with the watermark applied; tap to see full-screen.
- A "Camera JPEG" / "Edited RAW" badge per preview.
- "Share 18" is the only primary button.
- Advanced options expand below (quality, color space, filename, sharpening).
- If the selection includes edited photos whose RAW has not finished copying, show a warning and let the user exclude them.

### 6.3 Event selection helpers

- Filter "Last hour" / "Today" / "This shoot".
- "Select unshared" (hide already shared).
- "Select flagged" (later).
- "Auto-select 20" is tempting but risky; don't guess. Let the user choose.

### 6.4 Immediate sharing vs outbox

- For 1–5 images at 2048 px, render inline with a progress overlay; the share sheet opens when ready.
- For larger batches, create an outbox job, show progress, and open the share sheet when the job is ready. The user can leave the screen; a notification/badge says "18 ready".
- Never block the UI while rendering.

### 6.5 Share destinations

| Destination | Notes |
|---|---|
| AirDrop | Best for nearby Apple users; multiple images; no compression by the app. |
| Messages/Mail | System share sheet; size limits vary; 2048 px is safe. |
| Files | Save to a folder/external SSD; good for archive. |
| Photos | Save rendered JPEGs as new assets; originals untouched. |
| Shared Album | PhotoKit; good for family/friends; requires iCloud. |
| WhatsApp/Instagram/etc. | Via share sheet; some apps compress further; warn if quality matters. |
| Local web gallery | Later; for mixed Android/Apple groups; no app install. |

### 6.6 Share sheet behavior

- Use `UIActivityViewController` with file URLs, not `UIImage` (preserves metadata/filename).
- Provide a `UIActivityItemSource` for a custom subject/email body if needed.
- Exclude activities that would degrade quality? No; let the user choose, but label the preset.
- On iPad, anchor the popover to the Share button.
- Handle cancel: keep the outbox files; don't mark as shared.

---

## 7. Outbox

### 7.1 States

```
queued → rendering → ready → sharing → shared
                         ↘ failed (retry)
```

- `queued`: job created, waiting for resources.
- `rendering`: files being written; progress.
- `ready`: files verified; share sheet can open.
- `sharing`: share sheet is open; not a guarantee of delivery.
- `shared`: user completed the share sheet or saved; timestamp.
- `failed`: error; files may be partial and are cleaned up.

### 7.2 Persistence

- Job records in SQLite; files in `Projects/<id>/Exports/<jobID>/`.
- The job stores an immutable preset snapshot and asset IDs.
- On app launch, `rendering` jobs are marked interrupted and can be resumed/retried; `ready` jobs remain shareable.
- Clearing a job deletes only its export files, never originals.

### 7.3 Verification

After writing each file:

- open it with `CGImageSource`,
- check pixel width/height match the expected longest edge,
- check color space is sRGB (or the requested space),
- check file size > 0 and within a plausible range,
- check the watermark is present if enabled (optional pixel test; expensive),
- record the result in the job.

A job is `ready` only if all files verify; otherwise `failed` with per-file errors.

---

## 8. Local web gallery (later)

A differentiator for events with mixed devices, but not MVP.

### Concept

- The app runs a small read-only HTTP server on the local network.
- The host selects 10–50 photos and creates a gallery.
- A QR code/link lets nearby guests open a mobile web page, browse, and download individual images or a ZIP.
- No app install, no account, no internet.

### Requirements

- Random 128-bit URL token; optional 4-digit PIN.
- Read-only; no directory listing; no uploads.
- Serve resized JPEGs (2048 px) only, not originals.
- Expire when the host stops the gallery or the app backgrounds/closes.
- Show connected client count and a stop button.
- Clear privacy notice; guests on the same Wi-Fi/hotspot.
- Handle iOS local network permission; test AirDrop/hotspot scenarios.

### Risks

- iOS background limits; the host must keep the app open.
- Guest Wi-Fi isolation (AP isolation) can block connections.
- Battery/thermal load.
- Security: a local server is a surface; keep it simple, tokenized, read-only, and short-lived.
- App Store review (if released): explain local network use; privacy manifest.

If this proves flaky, fall back to a cloud upload with expiring links (requires backend/privacy policy) or Shared Albums.

---

## 9. Shared Albums

- Use PhotoKit to add exported JPEGs to an existing or new shared album.
- Requires iCloud Photos and a signed-in account.
- Good for family/friends; not a substitute for a client gallery.
- The app should not create a shared album without explicit user action.
- Handle “iCloud not available” and “album full” errors.

---

## 10. Quality and reliability tests

1. **Passthrough:** a no-edit JPEG share is byte-identical except for metadata changes.
2. **Resize:** 2048 px long edge is exact (within 1 px), aspect preserved, no upscaling.
3. **Watermark:** visible in all 9 positions, readable on light/dark, never cropped, consistent across a batch.
4. **GPS:** stripped by default; present when the user chooses preserve.
5. **Copyright:** preserved/added; not blanked.
6. **Color:** sRGB profile embedded; skin tones/saturated colors look correct in Photos, Chrome, and Messages.
7. **Batch:** 20 photos at 2048 px export in < 45 s on iPad; outbox survives app kill.
8. **Failure:** full disk → no partial files; clear error; retry works.
9. **Share cancel:** job remains ready; can share again without re-render.
10. **Duplicate names:** no overwrite; sequence increments.

---

## 11. Sharing UX copy

Keep it short and specific:

- "18 photos ready to share."
- "Camera JPEG · unchanged" / "Edited RAW · matched".
- "GPS location removed."
- "Watermark: © Your Name."
- "Not enough space for 18 photos. Free up 240 MB or choose a smaller size."
- "2 RAWs are still missing. Reconnect the camera to include your edits."

No jargon like "LUT", "color space", or "render" in the primary UI. Put those in an info popover for the curious.

---

## 12. What not to build in the MVP

- A social feed, likes, comments.
- A cloud gallery with accounts and billing.
- Per-photo captions/credits in the share sheet (later; metadata can be set per project).
- Automatic face detection for tagging.
- A full watermark design tool (fonts, strokes, gradients, multiple logos).
- Client proofing/selection links.

The MVP share flow should be boringly reliable.
