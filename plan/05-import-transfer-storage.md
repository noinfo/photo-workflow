# 05 — Import, Transfer, and Storage

Status: Draft v0.6 · 2026-12-26

The match engine is worthless if the files cannot get onto the device reliably. This document says how photos get off the camera, how they are paired and stored, and what still has to be tested on real hardware.

**Your devices:** iPhone 16 Pro and iPad Pro 12.9" (M1), both USB-C. **Your cameras:** RX100 VII A (most used, so plan and test for it first), A6400, occasionally A6000.

---

## 1. Decisions

| Topic | Decision | Log |
|---|---|---|
| What an import does | Copies everything to the device, JPEGs first, then RAWs. No "leave it on the card" mode. | D-022 |
| Sources in version 1 | Camera on a USB cable, or a card reader. | D-023 |
| Wireless | Later, but the design leaves room for it now. | D-023 |
| Wi-Fi first, RAWs on plug-in | JPEGs sent over Wi-Fi are joined by their RAWs at the next cable or card import. | D-028 |
| Automatic pairing | Only when name, camera, and capture time all agree. Otherwise ask. | D-024 |
| Duplicates and resume | Quick check before copying, full check while copying; progress lives only in the database. | D-025 |
| Import from Apple Photos | Moves to v1.1. | D-026 |
| Reference camera | RX100 VII A. Wireless RAW is parked because it does not offer it. | D-027 |

**Why copy.** iOS may not let the app reopen a card after it is unplugged: a developer reported exactly this for an external drive, and Apple's engineer knew no better approach ([forum thread](https://developer.apple.com/forums/thread/750286)). Formatting the card would also leave edits without their RAWs. A camera on a cable or over Wi-Fi may offer no lasting file location to point back to at all.

---

## 2. Sources

| Source | Formats | Role | Status |
|---|---|---|---|
| Card reader (USB-C) | RAW+JPEG | Version 1 | Test on device |
| Camera on USB-C to micro-USB cable | RAW+JPEG | Version 1 | Test on device |
| Folder picker (card, SSD, any folder in Files) | RAW+JPEG | Version 1 fallback | Test on device |
| Apple Photos | RAW+JPEG as one asset | v1.1 | See §9 |
| AirDrop / Files share sheet | Any | v1.1 (IMP-11) | — |
| Wi-Fi, "Send to Smartphone" | JPEG only | Later | See §8 |
| Wi-Fi, "Send to Computer" | RAW+JPEG (reported) | Parked; not on the RX100 VII A | See §8 |

### 2.1 Plug in and import

The goal is: plug in, see the new photos, tap Import. No folder picking.

- **First choice:** Apple's `ImageCaptureCore` (`ICDeviceBrowser`, iOS 13+), which finds connected cameras and can report plug and unplug events. It could cover both the cable and the reader with one code path.
- **Known doubt:** a developer got an [empty file list from a Sony A7R IV](https://developer.apple.com/forums/thread/763676) on iPhone and Mac, while other apps could read the same camera. The camera's USB mode may matter. This is the first thing the ingest spike must settle.
- **Fallback:** the system folder picker. The user picks the card once per import. Remembering the card is a convenience, never a requirement.

The A6400 and RX100 VII A have four USB modes: Auto, Mass Storage, MTP, and PC Remote ([A6400](https://helpguide.sony.net/ilc/1810/v1/en/contents/TP0002241316.html), [RX100 VII A](https://helpguide.sony.net/dsc/2410/v1/en/contents/0601_usb_connection.html)). Sony asks for "Ctrl w/ Smartphone" to be Off first, and uses [Mass Storage](https://helpguide.sony.net/dsc/2410/v1/en/contents/0903_connection_pc.html) in its RX100 VII A instructions for computers, so start testing there.

The RX100 VII A has a [micro-USB port with USB 2.0](https://helpguide.sony.net/dsc/2410/v1/en/contents/1008_specifications_CX64210.html), and by default [draws power from the device it is plugged into](https://helpguide.sony.net/dsc/2410/v1/en/contents/0601B_usb_power_supply.html). That spares the camera battery but uses the phone's. If iOS refuses the connection, try USB Power Supply Off.

### 2.2 Expected copy time

Estimates, not measurements. Assumes 33 MB per pair, about 100 MB/s from a reader and 35 MB/s over the cable.

| Shoot | Reader: JPEGs / everything | Cable: JPEGs / everything |
|---|---|---|
| 100 pairs | 8 s / 35 s | 25 s / 1.5 min |
| 300 pairs | 25 s / 1.5–2 min | 70 s / 4–5 min |
| 1,000 pairs | 80 s / 5–6 min | 4 min / 16 min |

JPEGs first is what makes the cable usable at an event.

### 2.3 One contract for every source

A source does two things:

1. **List** its files: name, folder, size, capture time, camera, type.
2. **Fetch** one file to a temporary location on the device.

Everything after that (duplicates, pairing, verification, storage, previews) is shared. Version 1 already needs two sources (connected device and folder), so this is not speculative; wireless becomes a third source later. No source may leak its own concepts, such as folder paths or bookmarks, into the rest of the app.

---

## 3. Import flow

### 3.1 Scan

- Look only at photos (`.ARW`, `.JPG`, case-insensitive). Count videos and other files, and say they were ignored.
- Read only names, sizes, and photo headers. Do not read whole files before the review sheet: hashing 300 pairs in full would take about 100 seconds from a reader.
- Mark a file as already imported when camera, name, size, and capture time match a photo in **any** project. The default selection is what is new.

### 3.2 Review sheet

```
84 new pairs · 3 RAW only · 1 JPEG only
212 already imported · 6 videos ignored

Add to: New project “Harbor walk”  [Change]
Needs 2.9 GB · 41 GB free
[Show details]             [Import]
```

- Details list every unpaired, uncertain, duplicate, or unreadable file. No silent skips.
- There is no storage choice to make.
- If RAWs belong to JPEGs already in a project, suggest that project.
- If space is short, say so here and let the user select fewer photos. Keep a safety margin: warn when the import would use more than 90% of free space.

### 3.3 Copy

1. JPEGs, newest first. The grid opens as soon as the first ones land; browsing and sharing camera JPEGs work immediately.
2. RAWs, newest first. A pair can be matched as soon as its RAW has landed. RAW-only photos show a placeholder until then.
3. Previews are built in the background and never hold up copying.

For each file: copy to a temporary file while hashing (SHA-256), flush it, read it back and compare the hash, move it into place, then record it in one database transaction.

Progress shows two honest stages: "Photos ready to view 85/85" and "RAWs 31/87 · keep the camera connected".

### 3.4 Finish

- Say "All 172 files are copied and checked. You can unplug." only when every selected file is verified. If anything failed, name the files instead.
- Never suggest that the card can be formatted just because the import finished. One copy on one device is not a backup. Suggest exporting a project bundle with originals first, and formatting in the camera.
- If "Auto-match on import" is on, match each pair once both files are there.

---

## 4. Pairing

A wrong pair is worse than an unpaired RAW.

**Pair automatically** only when all of these hold:

- same file stem, case-insensitive (`DSC01234.ARW` + `DSC01234.JPG`, or `_DSC1234`),
- same camera model (and serial, if both files have one),
- capture times within 2 seconds,
- same folder, when both came from the same card.

**Ask** in every other plausible case: the names differ but the times are within 2 seconds, there are several candidates, or metadata is missing. In a burst, several frames share the same 2 seconds, so time alone is never enough.

**Never** pair across camera models or capture times. File numbers restart after 9999, so the same name in another folder can be a different photo.

| Confidence | Meaning |
|---|---|
| `exact` | All automatic conditions hold |
| `manual` | Chosen by the user; a re-import never overwrites it |
| `ambiguous` | Plausible candidates; the user is asked |
| `unpaired` | No candidate |

**Late partners.** Pairing also runs against photos already imported. A JPEG that arrived earlier (over Wi-Fi, or from an interrupted import) is joined by its RAW later, in the same project, without creating a second photo.

Paired tiles show a small RAW/JPEG badge, unpaired tiles a one-sided badge with a "Pair" action, and ambiguous ones a "Choose JPEG" sheet with thumbnails and times. Different crops do not prevent pairing; they are handled when matching.

---

## 5. Duplicates, interruption, and resume

- **Duplicates:** the quick check in §3.1 decides what is offered. The full hash, taken while copying, is the final word: if it matches an existing photo, the new copy is discarded and reported.
- **One record of progress:** every file in an import has a row in the database: `pending`, `copied`, `skipped`, or `failed`. There is no separate journal file that could disagree with it.
- **`copied` means verified and recorded.** The photo record and the file's state are saved in the same transaction, after the file is in place.
- **On relaunch:** delete temporary files, and copy again anything not marked `copied`. Never delete a verified photo.
- **On reconnect:** scan again and continue with files whose camera, name, size, and capture time match the pending rows. If the picker is in use, the user picks the card again.

```
scanning → review → copying JPEGs → copying RAWs → complete
                        ↕                ↕
                    paused (unplugged, cancelled, no space, app closed)
```

A bad file is marked `failed` and the import carries on.

**In the background:** use `BGContinuedProcessingTask` ([iOS 26](https://developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask)). It is meant for work the user starts and shows progress in a Live Activity. The system can still stop it, and developers have [reported stops while the device is locked](https://developer.apple.com/forums/thread/796138). Resume is therefore the guarantee; background copying is a bonus. Ask the user to keep the app open for long imports.

---

## 6. Storage

Assume a 24 MP ARW ≈ 25 MB and a JPEG ≈ 8 MB.

| Shoot | Pairs | Originals | Previews, thumbnails, LUTs | Total |
|---|---|---|---|---|
| Walk | 50 | 1.65 GB | 0.1 GB | ~1.8 GB |
| Event | 300 | 9.9 GB | 0.6 GB | ~10.5 GB |
| Big event | 1,000 | 33 GB | 2.1 GB | ~35 GB |
| Trip | 2,000 | 66 GB | 4.1 GB | ~70 GB |

- Originals live in `Projects/<projectID>/Originals/` and are treated as read-only by the app.
- **The app's copy may be the only copy** once the card is formatted. Removing a photo or project deletes that copy, so the confirmation must say so in plain words, with the size and an offer to export first. Deleting the app deletes everything in it.
- Previews can be rebuilt; drop the least recently used when space is low. Never drop originals, edits, or recipe LUTs automatically.
- The storage screen shows usage per project, so finished shoots can be exported and removed.
- Copying straight to an external SSD is a later option.

**Open:** whether originals should be part of the device's iCloud backup. Including them is safer but can use a lot of iCloud storage.

---

## 7. Metadata and errors

Store capture time and time zone offset, camera make/model/serial, lens, focal length, aperture, shutter, ISO, orientation, dimensions, color profile, GPS, and copyright. Use Picture Profile or Creative Style hints only if they happen to be there. The match itself relies on JPEG pixels, not metadata.

| Problem | Message | Next step |
|---|---|---|
| Nothing found on the camera | "Connected, but no photos found. Check the camera's USB setting." | Show the setting; offer the folder picker. |
| Unplugged | "Import paused. Reconnect to continue. 84 photos are already here." | Resume. |
| Not enough space | "This import needs 9.9 GB; 3.2 GB is free." | Select fewer or free up space. |
| Unreadable file | "DSC01234.ARW could not be read. It is still on the card." | Continue; retry later. |
| Copy does not match | "DSC01234.ARW did not copy correctly." | Retry once automatically, then report. |
| Permission denied | "Pocket Darkroom needs access to the connected camera." | Open Settings. |
| Database error | "Couldn't save the import. Your card is unchanged." | Retry; export diagnostics. |

---

## 8. Wireless import (later)

Sony has two different Wi-Fi modes. Earlier versions of this plan only considered the first.

| | Send to Smartphone | Send to Computer |
|---|---|---|
| Used by | Imaging Edge Mobile | Sony's desktop software |
| Delivers | JPEG only; RAW is converted | RAW+JPEG, per third-party apps |
| Connection | Phone joins the camera's own Wi-Fi | Both on the same Wi-Fi or a phone hotspot |
| Protocol | SOAP over HTTP, `192.168.122.1:64321` | PTP/IP, TCP port 15740 |
| First-time setup | Join the camera's Wi-Fi | One-time pairing over USB |
| **RX100 VII A** | In the menu; third parties report the RX100 VII working | **Not in the menu** |
| A6400 | Reported working | Reported working |
| A6400A | In the menu | **Not in the menu** |
| A6000 | Reported working | Untested |

Sources are in [12-research-notes.md](12-research-notes.md) §1.6. Nothing here has been tested on your cameras.

**Decision:** wireless means Send to Smartphone. It covers all three cameras and serves the event case: JPEGs now, RAWs by cable later. Send to Computer is parked, because the most used camera does not have it (D-027).

**On the RX100 VII A:** Wi-Fi is [2.4 GHz only](https://helpguide.sony.net/dsc/2410/v1/en/contents/1008_specifications_CX64210.html), so expect it to suit a handful of photos, not a whole shoot. Photos can be [picked on the camera or on the phone](https://helpguide.sony.net/dsc/2410/v1/en/contents/0703B_transfer_smartphone.html). The connection details are shown as a QR code on the camera, which the app could scan.

**What it needs on iOS**

- Send to Smartphone: permission to join the camera's Wi-Fi and to use the local network. The camera's address is fixed, so no network search is needed.
- Send to Computer (parked): the camera is found with a network broadcast that needs [Apple's approval](https://developer.apple.com/forums/thread/838025), and pairing uses Sony-specific USB commands that are proven on Mac but not on iOS.

**How it should feel (D-028)**

1. At the event, you send a few JPEGs from the camera over Wi-Fi. They land in a project and can be shared right away. Each shows "RAW missing".
2. Later you plug in the camera or card. The app recognizes those photos and says: "12 RAWs for photos you already have · 72 new pairs".
3. The RAWs join their JPEGs in the same project. Nothing appears twice, and shared marks and ratings stay.
4. The rest of the shoot is offered for the same project in the same import.

Photos are recognized by camera, name, and capture time (§4), so this also works if the card is read on its own.

**What version 1 must do so this stays cheap**

- Keep the source contract in §2.3, with size and capture time allowed to be missing until a file is fetched.
- Keep late pairing in §4.
- Always request original-size JPEGs. If only a reduced one arrived, the full-size file replaces it later.

**Licences:** [SonyWirelessTransfer](https://github.com/mathewvarghesemanu/SonyWirelessTransfer) is Swift and MIT-licensed, so it can be ported with attribution, but it only covers Send to Computer. ImagingEdge4Linux, almasony_transfer, and camera-wifi-transfer are GPL-3.0: do not copy their code into the app.

**Not planned:** FTP (reported unavailable on these cameras), Wi-Fi SD cards, and Creators' App (does not support these cameras).

---

## 9. Import from Apple Photos (v1.1)

- Photos usually keeps a RAW+JPEG pair as one asset: JPEG as `.photo`, RAW as `.alternatePhoto`. The app must fetch the RAW explicitly.
- With "Optimize iPhone Storage" the RAW may only be in iCloud. Show the download size and progress, and allow cancel.
- Some import paths split pairs into two assets; the pairing rules in §4 apply.
- Photos is another source under §2.3: files are copied into the project like any other.

---

## 10. Acceptance tests

1. **Pairing:** 100 pairs each from the RX100 VII A and A6400 are at least 99% `exact`, with zero wrong pairs.
2. **Burst:** a 30-frame burst pairs correctly. With the JPEGs renamed, the app asks instead of guessing.
3. **Repeated numbers:** two photos with the same name in different folders are never mixed up.
4. **Duplicates:** importing the same card twice adds nothing, also when the first import went to another project.
5. **Resume:** unplug at 40%, reconnect, resume: every file is there exactly once. Repeat with the app killed.
6. **JPEGs first:** with 300 pairs, browsing and sharing a camera JPEG works before the first RAW has finished.
7. **Verification:** a deliberately damaged copy is detected and never reported as imported.
8. **Independence:** after the import, everything works with the camera and card gone, including matching and full-size export.
9. **Late RAW:** a JPEG imported alone is joined by its RAW in a later import: same project, one photo, shared marks kept, and the JPEG is not copied again.
10. **No writes:** the card's files and modification times are unchanged.
11. **Bad file:** one corrupt ARW is reported and does not stop the import.
12. **Low space:** the import refuses to start or pauses safely; no half-recorded photos.
13. **Removal:** removing a project warns that the app's copies are deleted.
14. **Same behavior:** tests 1, 4, 5, and 10 pass for the cable and the reader.

---

## 11. Hardware test list

Start with the RX100 VII A. Use a card with about 20 RAW+JPEG pairs, one RAW-only photo, a burst, and a video. Record results in [12-research-notes.md](12-research-notes.md).

**Status (2026-12-29):** the card reader works on the iPad without picking a folder, see the results under "With a small test app". The cable test below has not been run yet.

### First: the RX100 VII A cable test

Shows whether the cable route works at all. Needs the camera, its micro-USB cable to USB-C, the iPad, and a few RAW+JPEG photos on the card.

1. On the camera, set Network → Ctrl w/ Smartphone to Off, and Setup → USB Connection to Mass Storage.
2. Connect the camera to the iPad and turn it on.
3. Open Files: does the camera appear, and are the ARW files in its DCIM folder?
4. Open Photos: does an import view appear, and does it show the RAW+JPEG photos?
5. Unplug, set USB Connection to MTP, and repeat steps 2 to 4.

| USB mode | In Files? | In Photos? | ARW files there? | Notes |
|---|---|---|---|---|
| Mass Storage | | | | |
| MTP | | | | |

### All tests without any code

| # | Test | What to note |
|---|---|---|
| 1 | Cable test above, USB mode Mass Storage | Does it appear in Files? In the import view of Photos? Are the ARW files there? |
| 2 | Same with USB mode MTP | Same |
| 3 | Repeat 1 and 2 on the iPhone, with USB Power Supply On and Off | Same; any warning about power? |
| 4 | Put the card in the reader, on the iPad and the iPhone | Does it appear in Files? Are the ARW files in DCIM? |
| 5 | Repeat 1 and 2 with the A6400, and the A6000 if at hand | Same, per camera |
| 6 | Send 5 photos from the RX100 VII A with Imaging Edge Mobile, image size Original | How long does it take, and how many steps? This is the bar for wireless later |
| 7 | Copy the DCIM folder in Files, by reader and by cable | Time and size, any disconnects |
| 8 | Leave the camera connected for 10 minutes | Does it go to sleep, disconnect, or run low on battery? |

### With a small test app

The app is in `tools/device-spike`; its README says what to tap for each test.

**Results, iPad, iPadOS 27.2.1, 2026-12-29:**

- Test 9, card reader: works. iOS asked for permission and granted it. The card appeared as a mass storage camera, and the list of 99 ARW and 99 JPG was complete after 4 s.
- Speed: 10 files, 155 MB, in 1.7 s (89 MB/s), all with the expected size. At that rate 100 pairs of this size take about 35 s.
- `mediaFiles` lists the ARW files itself, and also attaches each one to its JPG. The import must not count them twice.
- Test 10, exact copies: all 198 files are byte-identical to the card. Comparing them read the card again and took 70 s for 2.8 GB, twice as long as copying.
- Test 11, unplugged during a copy: the running file fails with `com.apple.ImageCaptureCore` -9934, then the removal is reported. After plugging in again, the finished files were skipped and the rest was fetched.
- Test 13, in the background: without a background task the copy stops at once and goes on by itself when the app returns. The file that was running took the whole minute, no file was lost, and all sizes were right. These copies were not compared byte by byte. The import needs `BGContinuedProcessingTask` (section on background copying), and should keep the screen on while it runs.
- For the real import: `requestDownload` writes the file itself, so §3 cannot hash while copying with it. To check first in Phase 1: read through `requestReadData` in pieces, hash them, and write the file ourselves. Otherwise a check against the card means reading it twice.
- Open: test 12 with the card unplugged in between (only matters for the folder picker fallback), the cable, and the iPhone.

| # | Test | What it decides |
|---|---|---|
| 9 | List and fetch files through `ImageCaptureCore`: reader, then cable in each USB mode, both devices | Whether plug-in import works without the folder picker |
| 10 | Check that fetched ARW files are byte-identical to the card | Whether that route is safe for originals |
| 11 | Unplug during a copy, then reconnect | Which error arrives and how to resume |
| 12 | Pick the card, unplug it, reopen it from a saved bookmark | Whether resume needs a new pick |
| 13 | Lock the device and switch apps during a long copy | How far background copying can be trusted |
