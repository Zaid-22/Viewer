#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
iconset="$PWD/.build/Viewer.iconset"
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/folio-clang-cache"
export SWIFT_MODULECACHE_PATH="${TMPDIR:-/tmp}/folio-swift-cache"
swift -module-cache-path "$SWIFT_MODULECACHE_PATH" Scripts/generate-icon.swift "$iconset" Configuration/ViewerIcon.png
python3 Scripts/package-icon.py "$iconset" Configuration/AppIcon.icns
