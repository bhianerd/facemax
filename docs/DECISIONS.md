# Decisions

## 2026-12-29: First version

**Native Swift menu bar app, built with SwiftPM.** No Xcode project to keep in sync; `scripts/build-app.sh` wraps the binary in an app bundle with the camera permission text and `LSUIElement` so there's no Dock icon.

**Prior art checked first.** Photo-a-day apps exist (Selfie A Day, TimeShutter, Lapsey, AgeLapse, the immich timelapse tool) and a Mac posture coach (unfurl), but none take the photo on a Mac and check grooming and skin against your own history. Borrowed: eye alignment for the timelapse (AgeLapse, immich-automated-selfie-timelapse), menu bar + webcam posture check idea (unfurl).

**All analysis on device with Apple Vision, $0.** No paid API calls. Vision gives face landmarks, capture quality, body pose and person segmentation; the rest is plain color math in CIELAB on patches placed from the landmarks.

**Scores are relative to your own baseline, not to other people.** Absolute "skin redness" depends on lighting, camera and skin tone, so it would be unfair and noisy. The baseline is the 35th percentile (on the better side) of up to 45 recent good-light days, not the median, so a slow slip over weeks doesn't drag the baseline down with it. Posture angles (shoulder tilt, head tilt) use fixed targets because level is level.

**No overall looks score.** Three category scores (skin, grooming, posture) plus one practical tip. Tips never comment on face shape, features, weight or build; a unit test checks the tip text for that.

**Low light softens skin readings** (half weight) and those days don't feed the baseline, so a dim evening photo doesn't read as bad skin.

**"Letting things go" note** fires when the same reading was clearly past your usual on at least 4 of the last 7 photos (including today), or when a category's 7-day average drops 6+ points below the 4 weeks before. At most one note per category, worded gently.

**Daily prompt:** at a set time (default 9:00; if the Mac was asleep, at the next wake/unlock) or the first open/unlock after 5 am. At most one prompt an hour, none once today's photo exists. Auto-snap counts down 3 seconds once you've been lined up with the outline for a second.

**Testing without a person:** Vision can't be unit-tested with synthetic faces, so `facemax-cli selftest` takes a real public-domain portrait and applies controlled edits (redder, darker lower face, tilted, dimmer) and checks that each reading moves the right way, then runs the full score path. Core scoring has plain unit tests with simulated histories.

**Release for a Mac app:** no TestFlight. `release.sh` builds and signs (Apple Development certificate if present, else ad-hoc), tags `v<version>-build<N>`, attaches the zip to a GitHub release in the private repo, and `--install` puts it in /Applications.

**Builds and tests run in GitHub Actions (Dec 29).** `.github/workflows/ci.yml` runs on a macOS runner for every PR and push to main: unit tests, the Vision self-test, preview images and the app build, with the previews and the zipped app as downloadable artifacts. No Mac session needed for routine builds. The repo is public so the macOS runners are free; the workflow still cancels superseded runs and caches the SwiftPM build.

**Camera window has fixed sizes (Jan 2).** On a real Mac the camera window opened 680 x 152 points: the live preview is an AppKit view with no natural size, and with only an aspect ratio SwiftUI gave it almost no height. The preview is now a fixed 640 x 360 and both the camera and result screens are 672 x 500, so the window never collapses or jumps. `FacemaxUITests` measures the size each window would open at, including the real camera window, and checks that the old layout still reads as collapsed, so the cloud build fails if this comes back.

**One instruction at a time, a short menu, settings in their own window (Jan 2).** The camera screen shows one line, most important first (camera access, errors, checking, fit). The menu shows today's scores and tip with one photo button; reminder, auto-snap, login and folder settings moved to a Settings window. A first-open setup explains the scores and auto-snap and sets the reminder before the camera ever opens; until it's been shown, the scheduler doesn't open the camera.

**Full report per area (Jan 2).** Abs asked for a report as detailed as paid face-analysis reports. The app already measured 13 readings but showed three scores and a tip, so the report now shows all of them: the photo marked where each reading was taken, each reading against his usual with a two-week trend, what to do about anything above his usual, a three-step plan per area, and what limits the read (light, learning days, out of frame, camera). Still no overall looks score.

**Visual system (Jan 2).** Abs's agent file asks for a design system from VoltAgent/awesome-design-md. Picked the Apple analysis (design-md/apple/DESIGN.md) because this is a native Mac app: it uses the system font and native controls, near-black ink on white and parchment, one blue for actions, hairline cards without shadows and one soft shadow for the photo. Adapted for dark mode; no logos or brand names.

**Face shape as a reference (Jan 2).** Abs asked for face shape as a reference, which replaces the earlier "no face shape" rule for this page only. It's descriptive: five proportions from Vision face landmarks (estimated length to width, jaw to cheeks, middle to lower face, eye spacing, left-right difference), a shape bucket, and haircuts, beard lines and glasses that tend to suit it. It has no score and no ideal, isn't part of the daily scores or slip notes, and averages the median of up to 30 well-lit, level, sharp photos, learning until there are five. The page says that a close laptop camera distorts proportions and that the forehead is estimated. No attractiveness rating. Daily tips still never comment on features.
