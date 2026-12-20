#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/folio-clang-cache"
export SWIFT_MODULECACHE_PATH="${TMPDIR:-/tmp}/folio-swift-cache"
# Direct compilation also works on managed Macs where SwiftPM cannot run dsymutil.
if [[ "${VIEWER_COMPILER:-swiftpm}" == "swiftc" ]]; then
    binary_dir="$PWD/.build/local-$configuration"
    mkdir -p "$binary_dir"
    case "$configuration" in
        release) options=(-O -whole-module-optimization) ;;
        debug) options=(-Onone -D DEBUG) ;;
        *) echo "Expected release or debug" >&2; exit 2 ;;
    esac
    sources=()
    while IFS= read -r source; do sources+=("$source"); done < <(find "$PWD/Sources/Folio" -name '*.swift' | sort)
    swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 5 -module-name Folio \
        -module-cache-path "$SWIFT_MODULECACHE_PATH" -parse-as-library -lz \
        "${options[@]}" "${sources[@]}" -o "$binary_dir/Viewer"
else
    swift build --disable-sandbox -c "$configuration" -Xswiftc -module-cache-path -Xswiftc "$SWIFT_MODULECACHE_PATH"
    binary_dir="$(swift build --disable-sandbox -c "$configuration" --show-bin-path)"
fi
bash Scripts/build-icon.sh
# Sign outside synced Desktop folders, which may attach prohibited Finder metadata.
stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/viewer-build.XXXXXX")"
trap 'rm -rf "$stage_dir"' EXIT
app_path="$stage_dir/Viewer.app"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources" "$PWD/build"
cp -X "$binary_dir/Viewer" "$app_path/Contents/MacOS/Viewer"
cp -X Configuration/Info.plist "$app_path/Contents/Info.plist"
cp -X Configuration/AppIcon.icns "$app_path/Contents/Resources/"
# Reuse a developer certificate across updates to preserve app-scoped file grants.
# Ad-hoc builds remain available without credentials, but their identity changes with the binary.
signing_identity="${VIEWER_SIGNING_IDENTITY:--}"
if [[ "$signing_identity" == "-" ]]; then
    codesign --force --sign - --entitlements Configuration/Folio.entitlements "$app_path"
else
    codesign --force --sign "$signing_identity" --options runtime --timestamp --entitlements Configuration/Folio.entitlements "$app_path"
fi
codesign --verify --deep --strict "$app_path"
# The archive preserves the verified signature when the workspace is cloud-synced.
ditto -c -k --norsrc --keepParent "$app_path" "$PWD/build/Viewer.zip"
ditto --norsrc "$app_path" "$PWD/build/Viewer.app"
printf 'Built %s\nSigned archive: %s\n' "$PWD/build/Viewer.app" "$PWD/build/Viewer.zip"
