# match-spike

A Mac command-line tool for the go/no-go test in [plan/09-roadmap.md](../../plan/09-roadmap.md) §3: can a RAW be made to look like its camera JPEG? It follows [plan/04-raw-look-pipeline.md](../../plan/04-raw-look-pipeline.md) §4.

## Run it

Needs macOS 15 or later and Xcode 26 or later. From this folder:

```bash
swift run -c release match-spike ~/Pictures/match-test
```

The folder must hold the pairs directly, with matching names (`DSC01234.ARW` and `DSC01234.JPG`). The photos are only read. Results go to `match-results/` here, or to a second folder you name. If that folder exists, the tool uses the next free name (`match-results-2`), so earlier results stay:

- `report.md`: color difference, coverage and timing per pair, how many pairs pass, and the three spots per photo with the largest color difference. The last column is for your own judgment.
- `<name>-compare.jpg`: RAW without match, matched RAW, camera JPEG, side by side.
- `<name>-detail.jpg`: the same three at 100%, from the center, to judge sharpness.
- `<name>-edits.jpg`: the photo developed further, 2 stops and 1 stop darker, unedited, 1 and 2 stops brighter, cooler, warmer. Top row on the match, bottom row without it. "Highlights back" in the report belongs to it.
- `<name>-matched.jpg`: the matched RAW at the size of the JPEG.

This repository is public. Keep photos and results out of it; `.gitignore` here blocks the usual file types.

## Test it

```bash
swift test -c release -Xswiftc -enable-testing
```

The tests use made-up images. They do not cover decoding a real ARW file, which only a run on real photos can show.

## Good to know

- The fit is the plan's option A (average per cell, then fill neighbors), written from the plan's description, with no LUTzy code. Empty cells fall back to a global color transform instead of identity, so black-and-white looks stay neutral in colors the photo did not contain.
- "Excellent" needs more than 8% coverage, and the plan expects 2 to 5% from one photo. Expect "Good" as the best label in practice until the threshold is tuned.
- The fit learns from small averages all over the frame, including textured, dark and vivid areas, and works in Display P3 because vivid RAW colors lie outside sRGB. The plan names sRGB for this; that needs a decision if the change holds up on real photos.
- The mean covers smooth, unclipped areas only. "No texture" covers the whole frame by comparing small averaged tiles. If it is close to the mean, the mean can be trusted for the detailed areas as well. If it is much higher, the color is wrong in the detailed areas.
- One color cube per photo cannot treat two things with the same RAW color differently, but the camera does: an orange print next to skin, a leaf in the shade, DRO. A last step corrects this by area, following the JPEG. "Uneven L", "Shadows" and "No texture" show the cube alone, "Finished" the result.
- Like the detail step, the local correction needs the camera JPEG and does not carry over to RAW-only photos.
- Edits go into the RAW decode, before the color cube. The detail and local steps are not run again on the edited photo: what they changed on the unedited one is kept as a factor per pixel in linear light (`GainMap`). Running them again turned white windows pink and cyan 2 stops down.
- Detail and noise are brought to the JPEG's level afterwards, separately for calm and busy areas and for four sizes of detail. That sharpens texture without roughening skin. It needs the camera JPEG, so it does not carry over to RAW-only photos.
- The camera straightens lens distortion in its JPEG, and Apple's decoder does not for every lens. The RAW is first moved onto the JPEG (shift plus radial stretch, up to about 5% of the frame).
- The color cube is smoothed a little, because a jagged one turns invisible noise into blotches. More smoothing would shift the color of small, distinct objects.
- Not included: lattice regression (option B), recipe profiles from several pairs, and iPhone/iPad timing.
