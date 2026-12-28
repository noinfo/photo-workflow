# device-spike

A small iPad and iPhone app for the tests "With a small test app" in [plan/05-import-transfer-storage.md](../../plan/05-import-transfer-storage.md) §11, plus the match speed test in [plan/09-roadmap.md](../../plan/09-roadmap.md) §3. It is a throwaway test, not the start of the real app.

The card is only read. Copies go into the app's own folder, and "Delete copies" removes only those.

## Install it

Needs Xcode 26 or later and iOS or iPadOS 26 or later.

1. Open `DeviceSpike.xcodeproj` in Xcode.
2. Select the DeviceSpike target, open Signing & Capabilities, and choose your team. If Xcode says the bundle identifier is taken, change it to anything unique. Do not commit either change.
3. Connect the iPad or iPhone, choose it at the top, and press Run. The first time, the device asks you to trust the Mac and to turn on Developer Mode.

The app keeps working after you unplug the Mac, which you need to do to free the port for the card reader or camera. Start it from the Home Screen for the tests.

## Run the tests

Every step writes to the log in the app. "Share the log" sends it as a file. It contains file names but no photos.

| Test in plan/05 §11 | What to do |
|---|---|
| 9, card reader | Start the app, plug in the reader. Do files show up under "Plugged-in camera or card"? Tap "Fetch 10 files". |
| 9, cable | Same with the camera, once in each USB mode (Mass Storage, MTP). |
| 10, exact copies | After fetching, put the card in the reader, tap "Pick the DCIM folder", then "Compare copies with this folder". |
| 11, unplug during a copy | Tap "Fetch all photos", unplug, plug in again, and tap it again. Finished files should be skipped. |
| 12, reopen without picking | Pick the DCIM folder, unplug the reader, plug it in again, tap "List it again". |
| 13, in the background | Start "Fetch all photos" or "Copy all photos", lock the device for a minute, unlock it. The times in the log show whether it went on. |
| Match speed | With RAW+JPEG pairs fetched or copied, tap "Match up to 5 pairs". The plan asks for less than 4 s to decode and fit. |

If nothing shows up in the first section, the folder picker still allows tests 7, 12, 13 and the speed test.

## Check it without a device

```bash
xcodebuild build-for-testing -project DeviceSpike.xcodeproj -scheme DeviceSpike \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

The tests cover copying, comparing and pairing files. Cameras, cards and speed need a real device.

## Good to know

- Since iOS 18, [developers report](https://developer.apple.com/forums/thread/756960) that iOS refuses access to plugged-in cameras without asking the user. The app logs the answer and searches anyway, so the result is visible either way.
- The match speed test makes a preview of 2048 pixels, not the full size. The last two steps still run on the CPU and need about 1 GB at full size.
- `BGContinuedProcessingTask` is not used. Test 13 shows what happens without it.
