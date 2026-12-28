#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc Sources/AndrewsVisualizer/{Analyzer,AudioTap,Director,Palette,Renderer,Shaders}.swift Tests/VisualizerChecks.swift -o .build/VisualizerChecks
.build/VisualizerChecks "$@"
