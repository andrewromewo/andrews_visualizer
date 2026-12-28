#!/bin/bash
# Builds build/Andrew's Visualizer.app. Pass --run to open it afterwards.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/Andrew's Visualizer.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Info.plist "$APP/Contents/Info.plist"
rm -f "$APP/Contents/MacOS/AndrewsVisualizer"   # so an open copy keeps running
cp .build/release/AndrewsVisualizer "$APP/Contents/MacOS/AndrewsVisualizer"
codesign --force --sign - "$APP"
touch "$APP"   # so macOS notices changes such as a new icon
echo "Built $APP"
if [[ "${1:-}" == "--run" ]]; then open "$APP"; fi
