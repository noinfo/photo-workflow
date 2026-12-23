# 05 — Import, Transfer, and Storage

Status: Draft v0.4 · 2026-12-22

The match engine is worthless if the files cannot get onto the device reliably. This document is deliberately blunt about the Sony constraints.

**Your devices:** iPhone 16 Pro and iPad Pro 12.9" (M1), both USB-C; the iPad's Thunderbolt/USB 4 port is the faster ingest path. Lightning is only relevant if the App Store release adds older-device support.

---

## 1. The Sony reality

### 1.1 Your bodies

| Camera | Sony app | RAW transfer to phone? | Notes |
|---|---|---|---|
| A6400 / A6400A | Imaging Edge Mobile | **No** — RAW is converted to JPEG when sent | Creators' App not on Sony's compatibility list for this body. |
| RX100 VII / VII A | Imaging Edge Mobile | **No** — RAW is converted to JPEG when sent | Same. |
| A6000 | Imaging Edge Mobile | **No** — JPEG only | No Picture Profile; Creative Style only. |

Sony's Imaging Edge Mobile help guides state plainly: "RAW images are converted to JPEG format when they are sent" and "When RAW & JPEG is selected, only the JPEG image will be sent." That is the constraint the product must design around.

Sony's newer Creators' App does support RAW on newer bodies, but the A6400 and RX100 VII are not on that list. Do not build a workflow that assumes Creators' App will work with these cameras.

### 1.2 No FTP on these bodies

Public compatibility lists and the camera specs indicate the A6400 and RX100 VII do not have built-in stills FTP. Some Sony bodies (A7 IV, A7S III, A1, etc.) do; these do not. Verify on your firmware, but do not make FTP a dependency.

### 1.3 What this means

**Wireless RAW ingest is not available through Sony's apps for your current cameras.** The reliable RAW path is:

1. Remove the SD card.
2. Insert it into a USB-C SD reader.
3. Import via Files (direct to the app) or Photos (then PhotoKit).
4. Pair RAW+JPEG in the app.
5. Match.

Wireless JPEG via Imaging Edge Mobile remains useful for immediate sharing when you do not need the RAW yet. It is a complement, not the RAW path.

If wireless RAW becomes a hard requirement, the realistic options are:

- a newer Sony body supported by Creators' App with RAW transfer,
- a body with built-in FTP,
- a custom tethering solution (desktop SDK; not a small mobile feature),
- a Wi-Fi SD card (slow, fragile, not recommended).

---

## 2. Transfer options

| Method | Formats | Speed | Reliability | Complexity | Role |
|---|---|---|---|---|---|
| USB-C SD reader → Files → app | RAW+JPEG, exact files | High (UHS-II reader) | High | Low | **Primary** |
| USB-C SD reader → Photos → app | RAW+JPEG as one asset | High | High; iCloud may defer RAW | Low | Secondary/alternative |
| Camera USB cable → Photos | RAW+JPEG | Medium/slow | Medium; tether/power | Low | Fallback |
| Imaging Edge Mobile → Photos | JPEG only | Slow per image | Medium | Low | Quick JPEG share |
| AirDrop/Files from Mac | Any | High | High | Low | Ad hoc/desktop-assisted |
| External SSD (iPad) → Files | Any | High | High | Low | Archive/consolidated projects |
| FTP from camera | n/a on these bodies | — | — | High | Future/new body |
| Cloud drive sync | Any | Network-dependent | Medium | Medium | Not a primary ingest |

### 2.1 Recommended: SD reader → Files → app

Why:

- The app sees the exact DCIM folder structure and filenames, so pairing is deterministic.
- It can copy or reference the files, hash them, and resume.
- It does not depend on Photos’ asset model, iCloud, or Sony’s app.
- It is fast: a UHS-II reader on USB-C can move a 16 GB card in a couple of minutes, often less.

Caveats:

- Your devices are USB-C; a Lightning adapter is only needed if you later support older iPhones/iPads.
- Some USB-C hubs/readers draw too much power or unmount under load; test.
- Files may show the card as read-only; that is correct. The app never writes to it.

### 2.2 Photos-first

Why:

- Photos is the system library; imports are managed, backed up (if iCloud Photos is on), and available to other apps.
- PhotoKit exposes the RAW as an alternate resource for a RAW+JPEG asset.
- The app can import from Photos without asking the user to manage folders.

Caveats:

- Photos shows the JPEG by default; the RAW is behind it. The app must explicitly fetch `PHAssetResource` and choose the RAW resource.
- With "Optimize iPhone Storage", the RAW may not be local; `PHAssetResourceManager` will download it, which can be slow and network-dependent.
- Photos may split some pairs into separate assets depending on how they were imported; the app must handle that.
- Importing the same card twice can create duplicates; hash-based dedupe helps, but Photos’ own duplicate handling is separate.

### 2.3 Imaging Edge Mobile (JPEG only)

Use it when:

- you want to send a few JPEGs immediately and do not need RAW,
- the card reader is not available,
- the camera is already connected.

Do not use it when:

- you need the RAW,
- you need exact filenames for pairing,
- you are importing a large batch (slow, battery-heavy).

If you use it, import the JPEGs into Photos, then later import the card’s RAW+JPEG into the app. The app should dedupe by capture time/hash and offer "RAW only" for the card import to avoid duplicate JPEGs.

### 2.4 Camera cable

The A6400/RX100 VII can be connected via USB and imported through Photos (mass storage/PTP). It works, but it is slower, drains the camera, and is awkward on a tripod/event. Keep it as a fallback.

---

## 3. Import UX

### 3.1 Entry points

- **Import from Card**: opens a document picker at the last card/folder; remembers the bookmark.
- **Import from Photos**: opens a PhotoKit picker filtered to RAW/JPEG; supports a date range/album.
- **Import Files**: AirDrop/Files share sheet; files arrive in the app’s inbox.
- **Resume**: if an import batch is incomplete, the project shows a resume banner.

### 3.2 Scan and review sheet

Before copying anything, show:

```
Found on card
─────────────
84 RAW+JPEG pairs
3 RAW only
1 JPEG only
2 duplicates (already in this project)
0 unreadable files

Destination: New project “Harbor walk”  [Change]
Storage: Reference originals (fast)  /  Copy into project (safer)
[Cancel]  [Import 90 items]
```

The user can expand a list of unpaired/duplicate/error items before committing. No silent skips.

### 3.3 Import progress

Phases:

1. **Scanning** — enumerate, read metadata, pair, hash.
2. **Copying** — only if consolidating; otherwise reference.
3. **Indexing** — write DB records.
4. **Thumbnails** — fast embedded previews first.
5. **Proxies** — 2048 px, background, can continue after the grid is usable.
6. **Done** — summary with counts and any failures.

Progress shows `processed / total`, current filename, phase, and a cancel button. Cancel leaves a resumable batch.

### 3.4 Post-import

- If "Auto-match on import" is on, queue a match batch after indexing; show a non-blocking progress pill.
- If the project is referenced and the card is removed, show an offline badge and keep proxies usable.
- Offer "Eject card" guidance only after all writes/reads are complete; the OS handles unmount.

---

## 4. Pairing

### 4.1 Filename rules

Sony typically writes:

- `DSC01234.ARW` + `DSC01234.JPG`
- `_DSC1234.ARW` + `_DSC1234.JPG`
- Sometimes `.JPG` vs `.jpg`; compare case-insensitively.

The extension is not the only signal; some cards/software rename. Use multiple signals.

### 4.2 Pairing algorithm

For each RAW:

1. **Exact basename**: same stem, case-insensitive, same folder. Confidence 1.0.
2. **Adjacent folder**: same stem, parent folder differs by one level (e.g., `100MSDCF` vs `101MSDCF`). Confidence 0.95.
3. **Capture time**: same camera model, capture timestamps within 2 seconds, dimensions/aspect match. Confidence 0.8.
4. **Sequence + time**: same camera, sequence number ±1, time within 10 seconds. Confidence 0.6.
5. **Manual**: user selects.

Never pair across different camera models or capture dates. If multiple candidates remain, mark "ambiguous" and ask.

### 4.3 Pair review

- Paired tiles show a small RAW/JPEG link badge.
- Unpaired tiles show a one-sided badge and a "Pair" action.
- Ambiguous pairs show a "Choose JPEG" sheet with thumbnails and timestamps.
- A "Pairing report" lists exact/probable/manual/unpaired counts.

### 4.4 Manual pair/unpair

- Select a RAW, tap "Pair with JPEG", pick from candidates or the project.
- Unpair keeps both assets but marks them unpaired.
- Manual pairs persist; a re-import does not overwrite them.

---

## 5. Storage strategy

### 5.1 Referenced vs consolidated

| Mode | What happens | Pros | Cons | Use when |
|---|---|---|---|---|
| **Referenced** | App stores a bookmark/path and proxies; originals stay on card/SSD/Photos | Fast, no duplication, low app storage | Card must be reconnected for full-res export; stale bookmark risk | Quick event work; card stays with you |
| **Consolidated** | App copies originals into the project container | Self-contained; reliable; works offline | Uses 2× storage during copy; slower; backup burden | Important shoots; travel; archive |
| **Photos-managed** | Originals stay in Photos; app references PhotoKit assets | System backup; available to other apps | iCloud download; Photos edits/deletes can orphan | You already use Photos as the library |

Default: **referenced** for speed, with a prominent "Consolidate project" action and a warning before deleting the card. For a paid event or a trip, recommend consolidated.

### 5.2 Storage math

Assume a 24 MP ARW ≈ 25 MB and a JPEG ≈ 8 MB. A pair ≈ 33 MB.

| Shoot | Pairs | Originals | Proxies (2 MB) | Thumbnails | LUTs (17³) | Total app storage (referenced) |
|---|---|---|---|---|---|---|
| Walk | 50 | 1.65 GB | 100 MB | 2 MB | 1.5 MB | ~105 MB |
| Event | 300 | 9.9 GB | 600 MB | 12 MB | 9 MB | ~620 MB |
| Big event | 1,000 | 33 GB | 2 GB | 40 MB | 29 MB | ~2.1 GB |
| Trip | 2,000 | 66 GB | 4 GB | 80 MB | 58 MB | ~4.1 GB |

Consolidated adds the originals (1.65–66 GB). Plan free space before import; show a warning if the projected usage exceeds 90% of free space. A 128 GB iPad with a nearly full photo library should reference originals and consolidate only keepers, not a whole event.

### 5.3 Cache management

- Thumbnails are cheap; keep them.
- Proxies are regenerable; evict least-recently-used when storage is low.
- Per-image LUTs are small; keep them (they are edits).
- Exports are in the Outbox until shared/cleared; offer "Clear shared exports".
- Never evict edits or recipe LUTs without a backup.

### 5.4 External SSD (iPad)

- Use the Files document picker to select a folder on the SSD.
- Referenced mode works if the SSD stays connected; consolidated mode copies onto the SSD if the app supports a project root there (later).
- For travel, a small USB-C SSD is a good home for consolidated projects and exports.
- Eject safely; the app should detect disappearance and switch to offline mode.

### 5.5 iCloud Photos

- `PHAssetResourceManager.requestData` can download the original; show progress and allow cancel.
- If the network is unavailable, keep the proxy and mark "RAW unavailable offline".
- Do not assume the RAW is local just because the asset is in the library.
- Offer "Download originals for this project" as an explicit action with a size estimate.

### 5.6 Deleting the card

The app never deletes card files. After a successful import and (optionally) a verified backup/export:

- show a checklist: imported count, verified proxies, project bundle exported,
- advise formatting the card in the camera, not the computer,
- never auto-format.

---

## 6. Metadata

Extract and store:

- capture date/time + timezone offset,
- camera make/model/serial (if available),
- lens, focal length, aperture, shutter, ISO,
- orientation,
- dimensions,
- color space/ICC,
- GPS (optional; stripped on share by default),
- copyright/artist/credit (if present),
- Picture Profile/Creative Style hints if the maker notes expose them (best-effort; do not depend on it).

Use metadata for:

- pairing (camera + time),
- sorting/filtering,
- share metadata policy,
- display (camera/lens/ISO in the info panel),
- recipe hints (if a future version reads Sony maker notes).

Do not rely on metadata for the match itself; the JPEG pixels are the reference.

---

## 7. Import state machine

```
idle
  → scanning
      → review (user confirms)
          → importing
              → indexing
                  → thumbnails
                      → proxies (background)
                          → complete
  → paused (card removed / user cancel / error)
      → resume → importing
  → failed (unrecoverable; report + retry)
```

Rules:

- A batch is identified by a UUID and a journal file.
- Each file gets a state: `pending`, `copied`, `indexed`, `proxyDone`, `failed`, `skipped`.
- The journal is append-only and fsynced at phase boundaries.
- On relaunch, incomplete batches are offered for resume; never auto-delete partial work.
- A file is only marked `indexed` after the DB transaction commits.
- Duplicate hashes are detected before copy; the user chooses skip/keep both.

---

## 8. Error handling

| Error | Message | Action |
|---|---|---|
| Card unreadable | "Can’t read this card. Try another reader or cable." | Retry, choose another source. |
| Permission denied | "Files access is needed to read the card." | Open Settings. |
| Not enough space | "This import needs 9.9 GB; 3.2 GB free." | Switch to referenced, free space, or select fewer. |
| File corrupt | "DSC01234.ARW is unreadable." | Skip; keep original; report. |
| Duplicate | "Already imported as DSC01234." | Skip / keep both. |
| Card removed | "Import paused — reconnect the card to resume." | Resume. |
| iCloud offline | "RAW is in iCloud and can’t be downloaded now." | Continue with proxy; retry later. |
| Database error | "Couldn’t save the import. Your files are safe." | Retry; export diagnostics. |

Every error keeps the originals intact and offers a next step.

---

## 9. What about wireless, really?

### 9.1 Imaging Edge Mobile

- Works for JPEG.
- Can transfer original-size JPEGs (slow) or 2 MP (fast).
- RAW is converted; RAW+JPEG sends JPEG only.
- Good for a quick social share, not for the RAW workflow.

### 9.2 Creators' App

- Supports RAW on newer bodies.
- Not compatible with the A6400/RX100 VII per Sony's list.
- If you upgrade a body later, the app could add a "Sony Creators' App import" path via Photos; it is still Photos-mediated, not a direct API.

### 9.3 FTP

- Not available on these bodies.
- On a future body, an in-app FTP server could receive RAW+JPEG as you shoot. This is a compelling pro feature but a large reliability/security project. Keep it on the "later/new body" list.

### 9.4 Wi-Fi SD cards

- Not recommended: slow, flaky, battery-heavy, often JPEG-only or app-specific.
- A USB-C reader is faster and more reliable.

### 9.5 The honest recommendation

For events:

1. Use the SD reader for the RAW+JPEG import. It is the fastest reliable path.
2. Use Imaging Edge Mobile only if you need to send a JPEG before you can get to the card.
3. Keep the card until the project is imported and backed up.

For travel:

1. iPad + USB-C reader + a small SSD.
2. Import referenced to the iPad, consolidate keepers to the SSD.
3. Export a project bundle as a backup.

---

## 10. Acceptance tests for ingest

1. **Pairing:** 100 pairs from an A6400 card and 100 from an RX100 VII card pair at ≥ 99% exact/probable; the rest are manually fixable.
2. **Duplicates:** importing the same card twice produces zero duplicate assets.
3. **Resume:** ejecting at 40% and resuming imports exactly once.
4. **Photos:** a RAW+JPEG asset exposes both resources; the app fetches the RAW, not the JPEG.
5. **iCloud:** an optimized asset downloads on demand; offline shows a clear state.
6. **Storage:** a 1,000-pair referenced import uses < 2.5 GB of app storage.
7. **No writes:** the card’s modification times/checksums are unchanged after import.
8. **Offline:** a referenced project with the card removed still shows proxies and explains what is unavailable.
9. **Corrupt file:** one bad ARW does not abort the batch; it is reported and skipped.
10. **Low space:** the import refuses to start or pauses safely; no partial database records.

---

## 11. Open items to verify on your hardware

- Exact A6400/RX100 VII firmware menus for FTP (expect none).
- Whether your card reader mounts reliably on the iPhone and iPad under load.
- Whether Photos imports your RAW+JPEG pairs as one asset or two on your iOS version.
- How long an iCloud RAW download takes for a typical 300-photo event.
- Whether the camera USB cable import is fast enough to be a real fallback.
- Whether an external SSD can stay powered by the iPad during a long import.

Record the answers in [12-research-notes.md](12-research-notes.md) and update the ingest priorities.
