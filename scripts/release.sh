#!/usr/bin/env bash
# One-line release, no Claude session needed:
#   ./scripts/release.sh [--minor|--patch] [PR numbers in merge order...] [--install]
# Merges the given PRs in order (marking drafts ready), runs every test, bumps the build number
# (and the version if --minor/--patch), adds a CHANGELOG entry, builds and signs dist/Facemax.app,
# tags v<version>-build<N>, and attaches the zip to a GitHub release in this private repo.
# --install also copies the app to /Applications and opens it.
# Safe to re-run: merged PRs and existing tags are skipped.
set -euo pipefail
cd "$(dirname "$0")/.."

BUMP=""; INSTALL=0; PRS=()
for a in "$@"; do
  case "$a" in
    --minor|--patch) BUMP="${a#--}" ;;
    --install) INSTALL=1 ;;
    *) PRS+=("$a") ;;
  esac
done

if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
  echo "Local changes found. Commit or stash them first, so the release matches its tag." >&2
  exit 1
fi
git checkout main >/dev/null 2>&1
git pull --ff-only

for pr in "${PRS[@]:-}"; do
  [[ -z "$pr" ]] && continue
  state="$(gh pr view "$pr" --json state -q .state)"
  if [[ "$state" == "MERGED" ]]; then echo "PR #$pr already merged."; continue; fi
  if [[ "$(gh pr view "$pr" --json isDraft -q .isDraft)" == "true" ]]; then gh pr ready "$pr"; fi
  gh pr edit "$pr" --base main >/dev/null
  gh pr merge "$pr" --squash --delete-branch
  git pull --ff-only
done

./scripts/test.sh

source version.env
if [[ -n "$BUMP" ]]; then
  IFS=. read -r MA MI PA <<<"$MARKETING_VERSION"
  if [[ "$BUMP" == minor ]]; then MI=$((MI+1)); PA=0; else PA=$((PA+1)); fi
  MARKETING_VERSION="$MA.$MI.$PA"
fi
TAG_EXISTS=0
git rev-parse -q --verify "refs/tags/v$MARKETING_VERSION-build$BUILD_NUMBER" >/dev/null && TAG_EXISTS=1
if [[ $TAG_EXISTS == 1 ]]; then BUILD_NUMBER=$((BUILD_NUMBER+1)); fi
printf 'MARKETING_VERSION=%s\nBUILD_NUMBER=%s\n' "$MARKETING_VERSION" "$BUILD_NUMBER" > version.env
TAG="v$MARKETING_VERSION-build$BUILD_NUMBER"

# Changelog: titles of PRs merged since the last tag.
LAST_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"
NOTES="$(git log --pretty='- %s' ${LAST_TAG:+$LAST_TAG..}HEAD | grep -v '^- Release ' || true)"
[[ -z "$NOTES" ]] && NOTES="- Maintenance build."
if ! grep -q "## $TAG" CHANGELOG.md; then
  { echo "# Changelog"; echo; echo "## $TAG ($(date +%Y-%m-%d))"; echo "$NOTES"; echo; tail -n +3 CHANGELOG.md; } > CHANGELOG.tmp
  mv CHANGELOG.tmp CHANGELOG.md
fi

./scripts/build-app.sh

git add version.env CHANGELOG.md
git diff --cached --quiet || git commit -m "Release $TAG"
git tag -a "$TAG" -m "Facemax $TAG" 2>/dev/null || echo "Tag $TAG already exists."
git push origin main --follow-tags

ZIP="dist/Facemax-$MARKETING_VERSION-build$BUILD_NUMBER.zip"
if gh release view "$TAG" >/dev/null 2>&1; then
  gh release upload "$TAG" "$ZIP" --clobber
else
  gh release create "$TAG" "$ZIP" --title "Facemax $TAG" --notes "$NOTES"
fi

if [[ $INSTALL == 1 ]]; then
  osascript -e 'quit app "Facemax"' 2>/dev/null || true
  rm -rf /Applications/Facemax.app
  cp -R dist/Facemax.app /Applications/
  open /Applications/Facemax.app
  echo "Installed and opened /Applications/Facemax.app"
fi
echo "Released $TAG"
