#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"

swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
app="$project_dir/dist/轻词.app"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
ditto "$bin_dir/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
/usr/bin/ditto "$project_dir/Sources/MenuDictionary/Resources/Tabler" "$app/Contents/Resources/Tabler"
/usr/bin/ditto "$project_dir/Sources/MenuDictionary/Resources/Brands" "$app/Contents/Resources/Brands"
install -m 644 "$project_dir/Assets/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
install -m 755 "$bin_dir/MenuDictionary" "$app/Contents/MacOS/MenuDictionary"
/usr/libexec/PlistBuddy -x -c 'Print' "$project_dir/Info.plist" > "$app/Contents/Info.plist"
if [[ -n "${RELEASE_VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "$RELEASE_VERSION" "$app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "${BUILD_NUMBER:?需要构建号}" "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

if [[ "${1:-}" == "--open" ]]; then
  open "$app"
fi
printf '%s\n' "$app"
