# Facemax

A small Mac menu bar app that takes one shoulders-up photo a day with the FaceTime camera and gives you a short daily check on the things you can change:

- **Skin:** redness, breakouts and texture, under-eye shadows.
- **Grooming:** beard length and cheek line, stray brow hair, hair length and styling.
- **Posture:** level shoulders, head sitting forward, head tilt.

Each day gets three scores and one practical tip. When something has drifted from your usual for most of a week ("letting things go"), it says so gently. The Progress window shows weekly trends, two days side by side, and an eye-aligned timelapse.

There is deliberately no overall looks score and nothing about face shape, features, weight or build. Scores compare you with **your own** well-kept usual, so lighting, skin tone and camera differences cancel out. Single days bounce around with light and sleep; the 7-day line is what matters.

## Privacy
Everything runs on your Mac with Apple Vision. Photos and scores live in `~/Library/Application Support/Facemax/` and are never uploaded.

## How it works
| Part | Where |
|---|---|
| Face landmarks, capture quality, body pose, person segmentation | Apple Vision (`Sources/FacemaxVision/FaceAnalyzer.swift`) |
| Skin and grooming readings from CIELAB color and fine detail in face patches | `PixelPlanes.swift` |
| Your baseline (35th percentile of recent good-light days, so slow slips still show) | `Sources/FacemaxCore/Baseline.swift` |
| Scores, tips, slip notes | `Scorer.swift`, `TipLibrary.swift`, `Trends.swift` |
| When to ask for the photo | `Schedule.swift` + the app's `Scheduler` |

## Scripts
- `scripts/test.sh` runs unit tests, a scripted Vision self-test on a public-domain NASA portrait (controlled edits must move each reading the right way), and renders preview images into `docs/previews/`.
- `scripts/build-app.sh` builds and signs `dist/Facemax.app`.
- `scripts/release.sh [--minor|--patch] [PRs...] [--install]` merges, tests, bumps the version, updates the changelog, builds, tags and attaches the zip to a GitHub release. `--install` copies it to /Applications.

Every PR and push to main is built and tested on a GitHub Actions macOS runner; the previews and the zipped app are attached to each run.

Requires macOS 14 and Xcode 16 or newer.
