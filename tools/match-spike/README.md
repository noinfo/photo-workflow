# match-spike

A Mac command-line tool for the go/no-go test in [plan/09-roadmap.md](../../plan/09-roadmap.md) §3: can a RAW be made to look like its camera JPEG? It follows [plan/04-raw-look-pipeline.md](../../plan/04-raw-look-pipeline.md) §4.

## Run it

Needs macOS 15 or later and Xcode 26 or later. From this folder:

```bash
swift run -c release match-spike ~/Pictures/match-test
```

The folder must hold the pairs directly, with matching names (`DSC01234.ARW` and `DSC01234.JPG`). The photos are only read. Results go to `match-results/` here, or to a second folder you name:

- `report.md`: color difference, coverage and timing per pair, and how many pairs pass. The last column is for your own judgment.
- `<name>-compare.jpg`: RAW without match, matched RAW, camera JPEG, side by side.
- `<name>-matched.jpg`: the matched RAW at full size.

This repository is public. Keep photos and results out of it; `.gitignore` here blocks the usual file types.

## Test it

```bash
swift test
```

The tests use made-up images. They do not cover decoding a real ARW file, which only a run on real photos can show.

## Good to know

- The fit is the plan's option A (average per cell, then fill neighbors), written from the plan's description, with no LUTzy code. Empty cells fall back to a global color transform instead of identity, so black-and-white looks stay neutral in colors the photo did not contain.
- "Excellent" needs more than 8% coverage, and the plan expects 2 to 5% from one photo. Expect "Good" as the best label in practice until the threshold is tuned.
- The mean covers smooth, unclipped areas only. "Whole frame" also covers edges and clipped areas and will be higher.
- "No texture" covers the whole frame too, but compares small averaged tiles. If it is close to the mean, the mean can be trusted for the detailed areas as well. If it is much higher, the color is wrong somewhere the fit could not sample.
- Not included: lattice regression (option B), recipe profiles from several pairs, and iPhone/iPad timing.
