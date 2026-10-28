#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/folio-clang-cache"
export SWIFT_MODULECACHE_PATH="${TMPDIR:-/tmp}/folio-swift-cache"
swift build --disable-sandbox -c "$configuration" -Xswiftc -module-cache-path -Xswiftc "$SWIFT_MODULECACHE_PATH"
binary_dir="$(swift build --disable-sandbox -c "$configuration" --show-bin-path)"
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
