# Decisions

## 2026-12-29: First version

**Native Swift menu bar app, built with SwiftPM.** No Xcode project to keep in sync; `scripts/build-app.sh` wraps the binary in an app bundle with the camera permission text and `LSUIElement` so there's no Dock icon.

**Prior art checked first.** Photo-a-day apps exist (Selfie A Day, TimeShutter, Lapsey, AgeLapse, the immich timelapse tool) and a Mac posture coach (unfurl), but none take the photo on a Mac and check grooming and skin against your own history. Borrowed: eye alignment for the timelapse (AgeLapse, immich-automated-selfie-timelapse), menu bar + webcam posture check idea (unfurl).

**All analysis on device with Apple Vision, $0.** No paid API calls. Vision gives face landmarks, capture quality, body pose and person segmentation; the rest is plain color math in CIELAB on patches placed from the landmarks.

**Scores are relative to your own baseline, not to other people.** Absolute "skin redness" depends on lighting, camera and skin tone, so it would be unfair and noisy. The baseline is the 35th percentile (on the better side) of up to 45 recent good-light days, not the median, so a slow slip over weeks doesn't drag the baseline down with it. Posture angles (shoulder tilt, head tilt) use fixed targets because level is level.

**No overall looks score.** Agreed with Abs: three category scores (skin, grooming, posture) plus one practical tip. Tips never comment on face shape, features, weight or build; a unit test checks the tip text for that.

**Low light softens skin readings** (half weight) and those days don't feed the baseline, so a dim evening photo doesn't read as bad skin.

**"Letting things go" note** fires when the same reading was clearly past your usual on at least 4 of the last 7 photos (including today), or when a category's 7-day average drops 6+ points below the 4 weeks before. At most one note per category, worded gently.

**Daily prompt:** at a set time (default 9:00; if the Mac was asleep, at the next wake/unlock) or the first open/unlock after 5 am. At most one prompt an hour, none once today's photo exists. Auto-snap counts down 3 seconds once you've been lined up with the outline for a second.

**Testing without a person:** Vision can't be unit-tested with synthetic faces, so `facemax-cli selftest` takes a real public-domain portrait and applies controlled edits (redder, darker lower face, tilted, dimmer) and checks that each reading moves the right way, then runs the full score path. Core scoring has plain unit tests with simulated histories.

**Release for a Mac app:** no TestFlight. `release.sh` builds and signs (Apple Development certificate if present, else ad-hoc), tags `v<version>-build<N>`, attaches the zip to a GitHub release in the private repo, and `--install` puts it in /Applications.

**Builds and tests run in GitHub Actions (Abs, Dec 29).** `.github/workflows/ci.yml` runs on a macOS runner for every PR and push to main: unit tests, the Vision self-test, preview images and the app build, with the previews and the zipped app as downloadable artifacts. No Mac session needed for routine builds. macOS minutes on a private repo count 10x against the free monthly allowance, so the workflow cancels superseded runs and caches the SwiftPM build.
