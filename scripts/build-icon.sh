#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
iconset="$work_dir/AppIcon.iconset"
mkdir "$iconset"
sips -s format png Assets/AppIcon.svg --out "$work_dir/master.png" >/dev/null
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    pixels=$((size * scale))
    suffix=""
    if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
    sips -z "$pixels" "$pixels" "$work_dir/master.png" --out "$iconset/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
iconutil --convert icns "$iconset" -o Assets/AppIcon.icns
