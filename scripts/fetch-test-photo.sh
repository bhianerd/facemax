#!/usr/bin/env bash
# Downloads a public-domain NASA astronaut portrait (shoulders-up) for the Vision self-test.
# Idempotent: does nothing if the photo is already there.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=Tests/FacemaxVisionTests/Fixtures/portrait.jpg
[[ -s "$OUT" ]] && { echo "Test photo already present."; exit 0; }
URL="$(curl -fsSL 'https://images-api.nasa.gov/search?q=astronaut%20official%20portrait&media_type=image' | /usr/bin/python3 -c '
import sys, json
items = json.load(sys.stdin)["collection"]["items"]
for it in items:
    title = it["data"][0].get("title", "").lower()
    if "portrait" in title:
        print(it["links"][0]["href"].replace("~thumb", "~medium")); break
')"
[[ -n "$URL" ]] || { echo "Couldn't find a portrait in NASA's image library." >&2; exit 1; }
TMP="$(mktemp "${OUT}.XXXXXX")"
trap 'rm -f "$TMP"' EXIT
curl -fsSL "$URL" -o "$TMP"
mv "$TMP" "$OUT"
trap - EXIT
echo "Saved $OUT from $URL"
