#!/usr/bin/env bash
# Builds dist/Facemax.app (menu bar app) and dist/Facemax-<version>-build<N>.zip.
# Signs with your Apple Development certificate if one is in the keychain, otherwise ad-hoc.
set -euo pipefail
cd "$(dirname "$0")/.."
source version.env

swift build -c release --product Facemax
BIN="$(swift build -c release --product Facemax --show-bin-path)/Facemax"

APP=dist/Facemax.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Facemax"
sed -e "s/__VERSION__/$MARKETING_VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
if [[ -n "$IDENTITY" ]]; then
  codesign --force --timestamp=none --sign "$IDENTITY" "$APP"
  echo "Signed with: $IDENTITY"
else
  codesign --force --sign - "$APP"
  echo "Signed ad-hoc (no Apple Development certificate found)."
fi
codesign --verify --strict "$APP"

ZIP="dist/Facemax-$MARKETING_VERSION-build$BUILD_NUMBER.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Built $APP and $ZIP"
