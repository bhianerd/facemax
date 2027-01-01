#!/usr/bin/env bash
# Everything that can be checked without a person in front of the camera:
# unit tests, the Vision self-test on a real portrait, and preview images for PRs.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/fetch-test-photo.sh
swift build
swift test
CLI="$(swift build --show-bin-path)/facemax-cli"
"$CLI" selftest Tests/FacemaxVisionTests/Fixtures/portrait.jpg
"$CLI" simulate 40 | tail -8
"$CLI" render-previews docs/previews Tests/FacemaxVisionTests/Fixtures/portrait.jpg
echo "All checks passed. Previews are in docs/previews."
