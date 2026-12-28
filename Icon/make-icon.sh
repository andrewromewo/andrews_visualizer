#!/bin/bash
# Redraws AppIcon.icns from make-icon.swift.
set -euo pipefail
cd "$(dirname "$0")"
OUT="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$OUT"
swift make-icon.swift "$OUT"
iconutil -c icns "$OUT" -o AppIcon.icns
