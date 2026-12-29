#!/bin/bash
# Build in a fresh staging directory. Never re-sign a developer's running copy.
set -euo pipefail
cd "$(dirname "$0")"
fail() { echo "$*" >&2; exit 1; }
case "$#:${1:-}" in
  0:) mode=release ;;
  1:--preview) mode=preview ;;
  *) fail "Usage: ./release.sh [--preview]" ;;
esac
[[ $(uname -m) == arm64 ]] || fail "Run on an Apple silicon Mac outside Rosetta."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
name="Andrews-Visualizer-$version-arm64"
volume="Andrew's Visualizer"
identity=-
timestamp=--timestamp=none
if [[ $mode == release ]]; then
  identity=${DEVELOPER_ID_APPLICATION:-}
  [[ $identity == "Developer ID Application: "* ]] || fail "Set DEVELOPER_ID_APPLICATION to your full signing identity or use --preview."
  security find-identity -v -p codesigning | grep -F "\"$identity\"" >/dev/null || fail "Signing identity unavailable in Keychain."
  : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the notarytool Keychain profile name}"
  timestamp=--timestamp
  xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null
else
  name="$name-preview"
  volume="$volume Preview"
fi

mkdir -p "build/$mode"
stage=$(mktemp -d "$PWD/build/stage.XXXXXXXX")
mount="$stage/mount"
cleanup() {
  if [[ -d "$mount" ]] && ! rmdir "$mount" 2>/dev/null; then
    hdiutil detach "$mount" || return 1
  fi
  rm -rf "$stage"
}
trap cleanup EXIT

# Only the packaging tool needs Python. Cache it separately from the app.
envdir=build/packaging-env
[[ -x "$envdir/bin/python3" ]] || python3 -m venv "$envdir"
"$envdir/bin/python3" -m pip --disable-pip-version-check install -q --only-binary=:all: --require-hashes -r Packaging/requirements.txt
swift Packaging/Background.swift "$stage/background"
swift build -c release
bin=$(swift build -c release --show-bin-path)
app="$stage/Andrew's Visualizer.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Info.plist "$app/Contents/"
cp Icon/AppIcon.icns "$app/Contents/Resources/"
cp "$bin/AndrewsVisualizer" "$app/Contents/MacOS/"
lipo -verify_arch arm64 "$app/Contents/MacOS/AndrewsVisualizer"
codesign --force --options runtime --entitlements Packaging/Visualizer.entitlements \
  "$timestamp" --sign "$identity" "$app"
codesign --verify --strict --deep "$app"

notarize() {
  local upload=$1 target=$2
  xcrun notarytool submit "$upload" --keychain-profile "$NOTARY_PROFILE" --wait \
    --output-format plist > "$stage/result.plist" || { cat "$stage/result.plist"; return 1; }
  plutil -p "$stage/result.plist"
  [[ $(plutil -extract status raw "$stage/result.plist") == Accepted ]] || fail "Apple did not accept this submission."
  xcrun stapler staple "$target"
  xcrun stapler validate "$target"
}

if [[ $mode == release ]]; then
  ditto -c -k --keepParent "$app" "$stage/app.zip"
  notarize "$stage/app.zip" "$app"
fi

dmg="$stage/$name.dmg"
"$envdir/bin/dmgbuild" -s Packaging/layout.py -D "app=$app" \
  -D "background=$stage/background.png" "$volume" "$dmg"
if [[ $mode == release ]]; then
  codesign --timestamp --sign "$identity" "$dmg"
  notarize "$dmg" "$dmg"
  codesign --verify --strict "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
fi

hdiutil verify "$dmg" -quiet
mkdir "$mount"
hdiutil attach "$dmg" -readonly -nobrowse -mountpoint "$mount" -quiet
[[ $(readlink "$mount/Applications") == /Applications ]] || fail "Missing Applications link"
[[ -s "$mount/.DS_Store" ]] || fail "Missing Finder layout"
installed="$stage/Applications/${app##*/}"
mkdir "$stage/Applications"
ditto "$mount/${app##*/}" "$installed"
hdiutil detach "$mount" -quiet
codesign --verify --strict --deep "$installed"
cmp "$app/Contents/MacOS/AndrewsVisualizer" "$installed/Contents/MacOS/AndrewsVisualizer"
if [[ $mode == release ]]; then
  xcrun stapler validate "$installed"
  spctl --assess --type execute --verbose "$installed"
fi
(cd "$stage" && shasum -a 256 "$name.dmg" > "$name.dmg.sha256")
mv "$dmg" "$dmg.sha256" "build/$mode/"
echo "Verified build/$mode/$name.dmg"
if [[ $mode == preview ]]; then echo "Local preview only. Ad hoc signature, no notarization."; fi
