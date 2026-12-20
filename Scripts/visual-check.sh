#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/folio-clang-cache"
export SWIFT_MODULECACHE_PATH="${TMPDIR:-/tmp}/folio-swift-cache"
mkdir -p .build/visual-checks
source_files=()
while IFS= read -r source; do source_files+=("$source"); done < <(find "$PWD/Sources/Folio" -name '*.swift' ! -name FolioApp.swift | sort)
swiftc -swift-version 5 -module-cache-path "$SWIFT_MODULECACHE_PATH" -parse-as-library -lz "${source_files[@]}" "$PWD/Scripts/VisualChecks.swift" -o .build/visual-checks/Render
.build/visual-checks/Render "$PWD" "${1:-/tmp/Folio-VisualChecks}" "${2:-}"
