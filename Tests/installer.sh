#!/bin/bash
# Launch a private copy after ejecting the image, without touching the user's Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
image=${1:?Pass a DMG path relative to the repository root}
temp=$(mktemp -d "${TMPDIR:-/tmp}/visualizer.XXXXXXXX")
trap 'if [[ -L "$temp/volume/Applications" ]]; then hdiutil detach "$temp/volume" || exit 1; fi; rm -rf "$temp"' EXIT
(cd "$(dirname "$image")" && shasum -a 256 -c "$(basename "$image").sha256")
hdiutil attach -readonly -nobrowse -mountpoint "$temp/volume" "$image"
app="Andrew's Visualizer.app"
ditto "$temp/volume/$app" "$temp/$app"
hdiutil detach "$temp/volume"
codesign --verify --deep --strict "$temp/$app"
codesign -dv --verbose=2 "$temp/$app" 2>&1 | grep 'flags=.*runtime'
codesign -d --xml --entitlements "$temp/entitlements.plist" "$temp/$app"
test "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.automation.apple-events' "$temp/entitlements.plist")" = true
open -n -W "$temp/$app" --args --garden-snapshots "$temp/shots"
test -s "$temp/shots/Growth 100.png"
echo "Installed copy rendered a full garden."
