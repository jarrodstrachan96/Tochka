#!/usr/bin/env bash
# Publishes a GitHub release that Tochka's in-app updater can install.
#
#   scripts/release.sh 0.2.0              # release notes generated from commits
#   scripts/release.sh 0.2.0 notes.md     # release notes from a file
#
# Sets the version in Resources/Info.plist, runs the tests, builds the release app,
# zips it as Tochka-<version>.zip, commits, tags v<version>, pushes, and creates the
# GitHub release with the zip attached. The updater looks for that zip on the latest
# release, so the repository's releases must be public for it to find them.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh <version> [notes file]}"
NOTES="${2:-}"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "Version must look like 1.2.3" >&2; exit 2; }
[[ -z "$(git status --porcelain)" ]] || { echo "Commit or stash your changes first." >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
  echo "Tag v$VERSION already exists." >&2; exit 1
fi

PLIST=Resources/Info.plist
BUILD=$(( $(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST") + 1 ))
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD" "$PLIST"

scripts/test.sh
scripts/build-app.sh
ZIP="build/Tochka-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent build/Tochka.app "$ZIP"

git commit -q -am "Release $VERSION"
git tag "v$VERSION"
git push -q
git push -q origin "v$VERSION"

if [[ -n "$NOTES" ]]; then
  gh release create "v$VERSION" "$ZIP" --title "Tochka $VERSION" --notes-file "$NOTES"
else
  gh release create "v$VERSION" "$ZIP" --title "Tochka $VERSION" --generate-notes
fi
echo "Released Tochka $VERSION"
