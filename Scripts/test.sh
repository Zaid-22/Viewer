#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/standalone-tests
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/folio-clang-cache"
export SWIFT_MODULECACHE_PATH="${TMPDIR:-/tmp}/folio-swift-cache"
source_files=()
while IFS= read -r source; do source_files+=("$source"); done < <(find "$PWD/Sources/Folio" -name '*.swift' ! -name FolioApp.swift | sort)
swiftc -swift-version 5 -D FOLIO_STANDALONE_TESTS -module-cache-path "$SWIFT_MODULECACHE_PATH" -parse-as-library -lz "${source_files[@]}" "$PWD/Tests/FolioTests/DocumentTests.swift" "$PWD/Scripts/TestHarness.swift" -o .build/standalone-tests/FolioTests
.build/standalone-tests/FolioTests
