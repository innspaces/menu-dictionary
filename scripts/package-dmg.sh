#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
if ! command -v uvx >/dev/null; then
  echo "打包需要 uv，请先安装 uv（brew install uv）。" >&2
  exit 1
fi
"$project_dir/scripts/build-app.sh"

dist_dir="$project_dir/dist"
app="$dist_dir/轻词.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
archs=$(lipo -archs "$app/Contents/MacOS/MenuDictionary")
output="$dist_dir/轻词-$version-${archs// /-}.dmg"

# 在独立目录中组装镜像，校验通过后再替换同版本的构建产物。
work_dir=$(mktemp -d "$dist_dir/.dmg.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT
# 合并普通与 Retina 分辨率，Finder 会按显示器选择对应的背景。
sips -s format png "$project_dir/Assets/Installer.svg" --out "$work_dir/paper@2x.png" >/dev/null
sips -Z 460 "$work_dir/paper@2x.png" --out "$work_dir/paper.png" >/dev/null
tiffutil -cathidpicheck "$work_dir/paper.png" "$work_dir/paper@2x.png" -out "$work_dir/paper.tiff"
uvx --from dmgbuild==1.6.7 dmgbuild --no-hidpi -s "$project_dir/scripts/dmg-settings.py" \
  -D "app=$app" -D "background=$work_dir/paper.tiff" "轻词" "$work_dir/release.dmg"
hdiutil verify -quiet "$work_dir/release.dmg"
mv -f "$work_dir/release.dmg" "$output"
printf '%s\n' "$output"
