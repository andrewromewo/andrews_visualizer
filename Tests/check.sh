#!/bin/bash
# Checks everything except main.swift, which starts the real app.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
SOURCES=()
for file in Sources/AndrewsVisualizer/*.swift; do
  [[ "$file" == */main.swift ]] || SOURCES+=("$file")
done
swiftc "${SOURCES[@]}" Tests/*.swift -o .build/VisualizerChecks
.build/VisualizerChecks "$@"
