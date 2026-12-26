# 12 — Research Notes

Status: Draft v0.6 · 2026-12-26

These are the facts that shape the plan, with sources and confidence. "Verified" means a primary source (Sony, Apple, Canon, the project’s own docs) states it. "Secondary" means a reputable third party or community source. "To verify" means we need to test it on the actual hardware.

---

## 0. User-provided environment (not externally verified)

These are facts from you, not research claims:

- iPhone 16 Pro (USB-C, A18 Pro) and iPad Pro 12.9" (M1, USB-C/Thunderbolt).
- iOS/iPadOS 26+ (assumed; confirm the installed version).
- Personal-first project; App Store release is a later option.
- Code is written mostly by AI agents; the human reviews, tests on devices, and judges photos.
- Agent tooling: Claude Code with a paid subscription (limited usage) and a local Qwen4 model with a limited context window; other open-weight models may be used for drafts/experiments.
- Review time is currently unknown; the schedule needs a two-week calibration before it can be trusted.
- Parallel worktrees are a possible later optimization, not a current setup.
- Cameras: Sony RX100 VII A (most used), A6400, occasional A6000.
- RAW+JPEG with Veres Deni Alex-style Picture Profile recipes.

**Implications:** optimize the MVP for these two devices; skip older-device compatibility work until/unless the App Store release happens; the iPad is the primary editing device; the iPhone is the primary capture/share device. The agent-first build needs the repo contract in [14-ai-agent-development.md](14-ai-agent-development.md), plus model routing and a capacity calibration because the tooling is usage/context-limited and review time is unknown.

---

## 1. Sony transfer reality

### 1.1 Imaging Edge Mobile sends JPEG, not RAW

**Verified (Sony).** Sony's help guides for the A6400 and RX100 VII/M7A state:

- "RAW images are converted to JPEG format when they are sent."
- "When [RAW+JPEG] or [RAW+HEIF] is selected, only the JPEG or HEIF image is sent."

Sources:

- Sony, ILCE-6400 Help Guide, "Send to Smartphone Func.: Send to Smartphone": https://helpguide.sony.net/ilc/2450/v1/en/contents/241H_transfer_smartphone.html
- Sony, DSC-RX100M7A Help Guide, "Send to Smartphone Func.: Send to Smartphone": https://helpguide.sony.net/dsc/2410/v1/en/contents/0703B_transfer_smartphone.html
- Sony Canada, "Which file formats are supported by the Imaging Edge Mobile app for transfer?": https://www.sony.ca/en/electronics/support/compact-cameras-dsc-rx-series/dsc-rx100m7g/articles/00020267

**Implication:** this mode never delivers RAW. RAW needs a cable, a card reader, or the separate "Send to Computer" mode (§1.6).

### 1.2 Creators' App compatibility

**Verified (Sony).** Sony's compatibility article lists the cameras that use Creators' App. The A6400 and RX100 VII are not on that list; they use Imaging Edge Mobile. The list includes newer bodies such as the A6700, A7 IV, A7C II, etc.

Source:

- Sony, "[Creators' App] What are the differences between Creators' App, Imaging Edge Mobile Plus, and Imaging Edge Mobile?": https://www.sony.com/electronics/support/articles/CCCA99004

**Implication:** do not design around Creators' App for the current cameras. If a newer body is added later, the app can support a Photos-mediated RAW import from Creators' App.

### 1.3 No built-in stills FTP (reported; verify)

**Secondary (verify).** Public compatibility lists state the A6400 and RX100 VII have no built-in stills FTP. Some Sony bodies (A7 IV, A7S III, A1, etc.) do.

Sources:

- Pixid, "Which Cameras Can Send Photos Over FTP? (2026 List)": https://www.pixid.app/blog/en/camera-ftp-list
- DeadlineFTP, Sony setup guide ("Cameras without FTP: ... A6000 series (A6100, A6400, A6600, etc.)"): https://deadlineftp.com/camera-setup-sony.html

**To verify:** check the camera menu on your firmware. Do not make FTP a dependency either way.

### 1.4 A6400/RX100 VII have Picture Profile

**Verified (Sony).** Both bodies have a Picture Profile menu with gamma, color mode, saturation, color phase, color depth, detail, etc. The A6400 supports PP1–PP10; the RX100 VII has the same menu family.

Sources:

- Sony, ILCE-6400 Help Guide, "Picture Profile": https://helpguide.sony.net/ilc/1810/v1/en/contents/TP0002273496.html
- Sony, DSC-RX100M7 Help Guide, "Picture Profile": https://helpguide.sony.net/dsc/1920/v1/en/contents/TP0001211745.html

**Useful nuance:** Sony's A6400 help guide notes that when developing RAW with shooting settings, some Picture Profile parameters are not reflected (Black Level, Black Gamma, Knee, Color Depth). This supports the decision to use the camera JPEG as the reference rather than assuming the RAW can reproduce the profile from metadata.

### 1.5 RX100 VII A

**Secondary.** The RX100M7A appears to be an RX100 VII variant with a different charging arrangement (external charger). **Verified (Sony):** it has a [micro-USB, USB 2.0 port and 2.4 GHz Wi-Fi](https://helpguide.sony.net/dsc/2410/v1/en/contents/1008_specifications_CX64210.html). For this project, treat it as an RX100 VII for RAW/JPEG behavior; Apple lists both "RX100 VII" and "RX100 VII A."

**To verify:** confirm the exact model string in EXIF and that Apple's RAW decoder handles its ARW files.

### 1.6 "Send to Computer" is a different mode, and may carry RAW

Added 2026-12-26. Nothing in this section has been tested on your cameras.

- **Verified (Sony menu lists):** "Send to Computer" is in the Network menu of the [A6400](https://helpguide.sony.net/ilc/1810/v1/en/contents/TP0002264729.html) and the [RX100 VII](https://helpguide.sony.net/dsc/1920/v1/en/index.html). It is not listed for the [A6400A](https://helpguide.sony.net/ilc/2450/v1/en/index.html) or the [RX100 VII A](https://helpguide.sony.net/dsc/2410/v1/en/index.html). Sony's pages do not say whether RAW is sent.
- **Secondary:** [RawShare](https://play.google.com/store/apps/details?id=io.rawshare&hl=en_US) (Android) lists the A6400 as verified for RAW and JPEG over this mode. [camera-wifi-transfer](https://github.com/dykomenko/camera-wifi-transfer) (GPL-3.0) reports ARW downloads from an A6500. [SonyWirelessTransfer](https://github.com/mathewvarghesemanu/SonyWirelessTransfer) (Swift, Mac, MIT) was tested by its author on an A6400 and pairs through `ImageCaptureCore`.
- **Secondary, for "Send to Smartphone":** [ImagingEdge4Linux](https://github.com/schorschii/ImagingEdge4Linux) (GPL-3.0) lists the A6000, A6400, and RX100 VII as working, JPEG only, with original-size JPEGs unmodified. [almasony_transfer](https://github.com/aivinalex/almasony_transfer) (GPL-3.0) confirmed on an A6400 that RAW is not offered.

### 1.7 Connected cameras and storage on iOS

Added 2026-12-26.

- **Verified (Apple):** [`ICDeviceBrowser`](https://developer.apple.com/documentation/imagecapturecore/icdevicebrowser) is available from iOS 13. [`BGContinuedProcessingTask`](https://developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask) is available from iOS 26, continues work the user started, and can be terminated by the system.
- **Secondary:** a developer got an [empty file list](https://developer.apple.com/forums/thread/763676) from a Sony A7R IV on iPhone and Mac (September 2024, no solution posted). Another reported that a [bookmark to an external drive failed](https://developer.apple.com/forums/thread/750286) after it was disconnected or the device restarted; Apple's engineer knew no better approach (April 2024). Background tasks were [reported to stop](https://developer.apple.com/forums/thread/796138) on a locked device, with Apple saying a fix should be in iOS 26.1 and a later report disagreeing.
- **Verified (Apple engineer):** [network discovery by multicast](https://developer.apple.com/forums/thread/838025) needs an entitlement Apple must approve.

---

## 2. Apple RAW and photo library

### 2.1 Apple RAW support

**Verified (Apple).** Apple's RAW support list (current as of December 2026, iOS/iPadOS/macOS 27) includes:

- Sony Alpha 6000
- Sony Alpha 6400, 6400A
- Sony RX100 VII, RX100 VII A

Source:

- Apple, "Digital camera RAW formats supported by version 27 of iOS, iPadOS, macOS, visionOS": https://support.apple.com/en-us/127493

**Implication:** `CIRAWFilter` should decode the target ARW files without a bundled decoder. Verify on device and across OS updates.

### 2.2 CIRAWFilter

**Verified (Apple).** `CIRAWFilter` creates a `CIImage` from RAW data and exposes controls such as exposure, neutral temperature/tint, baseline exposure, decoder version, draft mode, and highlight recovery (availability varies). The output is rendered lazily; an unsupported format yields a nil output image.

Sources:

- Apple Developer, `CIRAWFilter`: https://developer.apple.com/documentation/coreimage/cirawfilter
- Apple Developer, `CIRAWFilterOption`: https://developer.apple.com/documentation/coreimage/cirawfilteroption
- Apple Developer, RAW image options: https://developer.apple.com/documentation/coreimage/raw-image-options

**Implication:** the app can decode, preview, and apply LUTs with a supported, hardware-accelerated path. Pin the decoder version for reproducibility.

### 2.3 Photos RAW+JPEG asset model

**Verified (Apple).** A Photos asset can contain a JPEG as the primary `.photo` resource and a RAW as `.alternatePhoto`. `PHAssetResource.assetResources(for:)` exposes both; `PHAssetResourceManager` retrieves the data.

Sources:

- Apple Developer, `PHAssetResource`: https://developer.apple.com/documentation/photos/phassetresource
- Apple Developer, `PHAssetResourceType.alternatePhoto`: https://developer.apple.com/documentation/photos/phassetresourcetype/alternatephoto
- Apple WWDC21, "Capture and process ProRAW images" (RAW+JPEG resource discussion): https://developer.apple.com/videos/play/wwdc2021/10160/

**Implication:** the app can import from Photos and get the RAW even though Photos displays the JPEG. iCloud optimization can defer the RAW, so the app needs download/progress handling.

### 2.4 Photos import behavior

**Secondary.** Community reports and RAW-app documentation indicate that Photos imports RAW+JPEG pairs as a single asset, displays the JPEG, and keeps the RAW as an alternate resource. Some import paths can split pairs; the app must handle both.

Sources:

- Gentlemen Coders, "How RAW works on iOS": https://support.gentlemencoders.com/how-raw-works-on-ios/
- Raw Smith, "Import RAW Files from an SD Card to iPhone or iPad": https://rawsmith.app/blog/import-raw-from-sd-card-iphone-ipad/

**To verify:** your exact iPhone/iPad and iOS version, with your card and reader.

---

## 3. Reverse-LUT prior art

### 3.1 LUTzy (MIT)

**Verified (project docs + repo).** LUTzy is a native macOS app (SwiftUI + Core Image, macOS 26, MIT) that applies `.cube` LUTs to RAW/DNG and can derive a LUT from a RAW+JPEG pair. Its documented approach:

1. Develop the RAW with `CIRAWFilter` at neutral settings.
2. Decode the JPEG with orientation.
3. Check aspect ratio; align with a center patch (±4 px).
4. Scale to a working size (long edge ≤ 3000 px).
5. Mask edges (blur difference) and clipped/near-black pixels.
6. Sample up to 200k pixels.
7. Fill a 33³ cube by binning and neighbor fill.
8. Write `.cube` + a report (tone curve, saturation, sharpening, coverage, alignment, EXIF).

It explicitly cannot reproduce sharpening, noise reduction, vignetting, local tone mapping, or colors not present in the frame; it maps one specific neutral develop in sRGB.

Sources:

- Tim VanBenschoten, "How LUTzy's reverse-LUT works": https://timvanbenschoten.com/code/lutzy/how-the-reverse-lut-works
- GitHub, `tsvb/lutzy` (MIT): https://github.com/tsvb/lutzy
- LUTzy page: https://timvanbenschoten.com/code/lutzy

**Implication:** the core match is feasible and has a proven, permissively licensed reference implementation. Port it for the MVP, then improve with lattice regression/parametric fitting.

### 3.2 Other LUT-fitting work

**Secondary.** Several open tools fit LUTs from image pairs:

- `MuneAkira6/measured-lut` — browser-based, homography alignment, block holdout, lattice regression with smoothness/prior; reports median ΔE00 drops from ~6.5 to ~1.1 on well-aligned pairs. https://github.com/MuneAkira6/measured-lut
- `rmanalan/sluty` — RBF fit from before/after TIFs; emphasizes turning off spatial effects. https://github.com/rmanalan/sluty
- `wilecoyote2015/darktabe_lut_generator` — darktable LUT generation from RAW+OOC pairs. https://github.com/wilecoyote2015/darktabe_lut_generator
- Gong et al., "Concise Radiometric Calibration Using The Power of Ranking" — rank-based matrix/curve/LUT calibration from RAW-JPEG pairs. https://arxiv.org/pdf/1707.08943

**Implication:** there is a body of practice for this problem. The MVP can start simple; the quality targets are achievable with better fitting.

### 3.3 Adobe's camera-matching profiles

**Verified (Adobe).** Lightroom/ACR "Camera Settings" raw defaults select a camera-matching profile based on the in-camera style (Sony Creative Style, etc.). This is a generic per-camera profile, not a per-image fit from the actual JPEG pair.

Sources:

- Adobe Blog, "Streamline edits with the improved Raw Defaults": https://blog.adobe.com/en/publish/2020/06/16/streamline-edits-with-the-improved-raw-defaults
- Adobe Community, "In-camera camera style vs Camera Matching Style on RAW+JPG": https://community.adobe.com/questions-680/in-camera-camera-style-vs-camera-matching-style-on-raw-jpg-930406

**Implication:** existing tools get close, but not to the specific JPEG. That is the gap.

---

## 4. Film recipes and IP

### 4.1 Veres Deni Alex recipes

**Verified (author's site).** The recipes are in-camera Sony Picture Profile settings (black level, gamma, black gamma, knee, color mode, saturation, color phase, color depth, detail; plus white balance Kelvin and color filter). They are calibrated primarily on the a6700; older cameras may need in-camera color matching. The bundle has grown to 80+ recipes (84 as of the May 2025 update). The author also sells separate RAW presets for Lightroom and Capture One.

Sources:

- Veres Deni Alex, "Sony Film Simulation Recipes": https://www.veresdenialex.com/sony-film-simulation-recipes
- "8 Free Sony Film Simulations": https://www.veresdenialex.com/8-free-sony-film-simulations
- "New Film Simulation Update: Best Sony Picture Profiles" (84 recipes, RAW presets mention): https://www.veresdenialex.com/post/new-film-simulation-update-best-sony-picture-profiles
- Product page, "Sony Picture Profile Film Simulation Recipes - PDF" (notes RAW presets are separate): https://veresdenialex.com/product-page/sony-film-simulation-recipes-pdf
- Product page, RAW presets (Lightroom): https://www.veresdenialex.com/product-page/sony-film-simulation-presets-lightroom-presets

**Implication:** the app should not bundle or redistribute the recipes/presets. It can store the user's own settings and import the user's own LUTs/calibration. The per-image JPEG match sidesteps the recipe IP entirely because it uses the user's own photo pair.

### 4.2 A6400/RX100 VII recipe compatibility

**Verified (author + Sony).** The author says all Sony cameras with the Picture Profile menu can use the recipes, with color differences across models; older models may need in-camera adjustments. Both target bodies have the menu (see §1.4).

**Implication:** the user's JPEGs are the ground truth for their specific camera/recipe adaptation. Matching the actual JPEG is more robust than assuming the recipe renders identically on an A6400 vs an a6700.

---

## 5. Printing

### 5.1 Canon Selphy CP1500

**Verified (Canon).** The CP1500 supports AirPrint, Wi-Fi 802.11 b/g (2.4 GHz), 4x6 prints, and glossy/semi-gloss/satin finishes. Canon's manual documents printing from an iPhone/iPad via AirPrint.

Sources:

- Canon, SELPHY CP1500 Advanced User Guide, "Printing from a Smartphone via AirPrint (iOS)": https://cam.start.canon/en/P001/manual/html/UG-03_Print_Wi-Fi_0030.html
- Canon, CP1500 spec sheet (AirPrint, Wi-Fi, print finishes): https://downloads.canon.com/selphy/SELPHY-CP1500-Spec-Sheet.pdf
- Canon USA support, CP1500 specs: https://www.usa.canon.com/support/p/selphy-cp1500

**Implication:** no vendor SDK is required; `UIPrintInteractionController` can print. Color is still a test-and-preset problem because AirPrint's color path is opaque.

### 5.2 A4 8-page zine imposition

**Verified (multiple templates).** The standard one-sheet 8-page mini zine on A4 landscape uses:

- 4 columns × 2 rows, panels 74.25 × 105 mm.
- Top row, left to right: pages 5, 4, 3, 2, rotated 180°.
- Bottom row, left to right: pages 6, 7, 8, 1, upright.
- One horizontal cut along the center line through the two middle panels only.
- Fold lengthwise, then into eight panels, open the slit, push the ends together, flatten.

Sources:

- Made Good Designs, "Free 8-Page Zine Template": https://madegooddesigns.com/tools/zine-template
- Trimto, "Mini Zine Maker": https://trimto.net/mini-zine-maker
- PrintReadyKit, "Zine Maker": https://printreadykit.com/tools/zine-maker
- Steadleaf Press, "Make a Pocket-Sized Staple-Free Zine" (cut coordinates): https://steadleafpress.com/books/f036-make-a-pocket-sized-staple-free-zine

**Implication:** the template is known and testable. Implement it exactly; do not improvise page order.

---

## 6. Competitive landscape

| Tool | What it does well | Why it doesn't solve this |
|---|---|---|
| **Sony Imaging Edge Mobile** | Free, camera-integrated, JPEG transfer | JPEG only on these bodies; clunky; no editing/match/share presets. |
| **Sony Creators' App** | RAW transfer on newer bodies; remote/settings | Not compatible with A6400/RX100 VII; no per-image match. |
| **Lightroom Mobile** | Mature RAW editing, presets, cloud | Generic camera-matching profiles; not per-image JPEG fit; RAW+JPEG pairing is limited on mobile; subscription. |
| **Lightroom Classic** | RAW+JPEG pairs, camera profiles, batch | Desktop; generic profiles; still manual matching. |
| **Darkroom** | Excellent mobile UI, RAW, film-inspired looks | No per-image JPEG match found; no event-specific share/print workflow. |
| **Photomator / Pixelmator** | Strong RAW/ML editing, Apple-native | No per-image JPEG match; no import/pair/share loop. |
| **RAW Power** | Fast RAW editing, batch, Photos integration | No per-image JPEG match; no event share workflow. |
| **Nitro** | RAW editing, Apple Photos integration | No per-image JPEG match. |
| **LUTzy** | Reverse-LUT from RAW+JPEG, macOS, MIT | macOS-only; not a mobile ingest/share workflow. |
| **Gibbstone** | Builds Lightroom match packages/LUTs from a reference | Web/desktop tool; not a mobile workflow; not per-pair batch. |
| **Cascable** | Tethering/remote capture | Not an editor/share workflow. |
| **VSCO/RNI** | Film presets | Generic looks; no camera JPEG match. |

**Conclusion:** no existing tool owns the loop. Build the focused app; reuse the proven reverse-LUT core.

---

## 7. Facts to verify on hardware

These are deliberately unresolved until tested:

1. Your exact A6400/RX100 VII firmware FTP menus (expect none).
2. Whether Photos imports your RAW+JPEG pairs as one asset or two on your iOS version.
3. iCloud RAW download time/size for a 300-photo event.
4. Cable and card reader behavior on the iPhone 16 Pro and iPad Pro M1; see the test list in [05-import-transfer-storage.md](05-import-transfer-storage.md) §11.
5. `CIRAWFilter` output for your ARW files across iOS 26/27; decoder version behavior.
6. Match quality on your actual recipes, especially DRO on/off and B&W.
7. Performance on the iPhone 16 Pro and iPad Pro M1 (fit/apply/export).
8. Selphy AirPrint color and borderless behavior with your paper/finish.
9. A4 zine panel dimensions after printing at 100% on your printer.
10. Whether the A6400's JPEGs embed enough maker-note info to identify the Picture Profile (nice-to-have, not required).

Record results here and update the affected docs.

---

## 8. Sources (quick list)

- Sony ILCE-6400 Help Guide, Send to Smartphone: https://helpguide.sony.net/ilc/2450/v1/en/contents/241H_transfer_smartphone.html
- Sony DSC-RX100M7A Help Guide, Send to Smartphone: https://helpguide.sony.net/dsc/2410/v1/en/contents/0703B_transfer_smartphone.html
- Sony, Imaging Edge Mobile formats: https://www.sony.ca/en/electronics/support/compact-cameras-dsc-rx-series/dsc-rx100m7g/articles/00020267
- Sony, Creators' App differences/compatibility: https://www.sony.com/electronics/support/articles/CCCA99004
- Sony, ILCE-6400 Picture Profile: https://helpguide.sony.net/ilc/1810/v1/en/contents/TP0002273496.html
- Sony, DSC-RX100M7 Picture Profile: https://helpguide.sony.net/dsc/1920/v1/en/contents/TP0001211745.html
- Apple, RAW support list: https://support.apple.com/en-us/127493
- Apple, CIRAWFilter: https://developer.apple.com/documentation/coreimage/cirawfilter
- Apple, PHAssetResource: https://developer.apple.com/documentation/photos/phassetresource
- Apple, PHAssetResourceType.alternatePhoto: https://developer.apple.com/documentation/photos/phassetresourcetype/alternatephoto
- Apple WWDC21, ProRAW resources: https://developer.apple.com/videos/play/wwdc2021/10160/
- LUTzy reverse-LUT notes: https://timvanbenschoten.com/code/lutzy/how-the-reverse-lut-works
- LUTzy repo: https://github.com/tsvb/lutzy
- measured-lut: https://github.com/MuneAkira6/measured-lut
- sluty: https://github.com/rmanalan/sluty
- darktable LUT generator: https://github.com/wilecoyote2015/darktabe_lut_generator
- Rank-based calibration paper: https://arxiv.org/pdf/1707.08943
- Adobe Raw Defaults: https://blog.adobe.com/en/publish/2020/06/16/streamline-edits-with-the-improved-raw-defaults
- Veres Deni Alex, Sony Film Simulation Recipes: https://www.veresdenialex.com/sony-film-simulation-recipes
- Veres Deni Alex, 8 free recipes: https://www.veresdenialex.com/8-free-sony-film-simulations
- Veres Deni Alex, 84-recipe update: https://www.veresdenialex.com/post/new-film-simulation-update-best-sony-picture-profiles
- Canon CP1500 AirPrint manual: https://cam.start.canon/en/P001/manual/html/UG-03_Print_Wi-Fi_0030.html
- Canon CP1500 spec sheet: https://downloads.canon.com/selphy/SELPHY-CP1500-Spec-Sheet.pdf
- Made Good Designs zine template: https://madegooddesigns.com/tools/zine-template
- Trimto mini zine: https://trimto.net/mini-zine-maker
- PrintReadyKit zine: https://printreadykit.com/tools/zine-maker
- Pixid FTP list: https://www.pixid.app/blog/en/camera-ftp-list

All sources accessed 2026-12-22 unless noted.
