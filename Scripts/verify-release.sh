#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
verify_dir="$(mktemp -d "${TMPDIR:-/tmp}/viewer-release-check.XXXXXX")"
trap 'rm -rf "$verify_dir"' EXIT
ditto -x -k build/Viewer.zip "$verify_dir"
app_path="$verify_dir/Viewer.app"
codesign --verify --deep --strict --verbose=2 "$app_path"
plutil -lint "$app_path/Contents/Info.plist"
test -x "$app_path/Contents/MacOS/Viewer"
cmp Configuration/AppIcon.icns "$app_path/Contents/Resources/AppIcon.icns"
codesign -d --entitlements :- "$app_path" > "$verify_dir/entitlements.plist" 2>/dev/null
python3 - "$app_path/Contents/Info.plist" "$verify_dir/entitlements.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as f: info = plistlib.load(f)
with open(sys.argv[2], 'rb') as f: entitlements = plistlib.load(f)
assert info['CFBundleExecutable'] == info['CFBundleDisplayName'] == 'Viewer'
assert entitlements['com.apple.security.app-sandbox']
assert entitlements['com.apple.security.files.user-selected.read-write']
assert not entitlements.get('com.apple.security.network.client', False)
print('Verified app metadata, sandbox, user-selected export access, and bundled icon.')
PY
shasum -a 256 build/Viewer.zip > build/Viewer.zip.sha256
