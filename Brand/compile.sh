#!/bin/bash
set -euo pipefail
out="$1"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
flags=()
mkdir "$tmp/catalog"
if xcrun actool Brand/AppIcon.icon --compile "$tmp/catalog" --platform macosx \
  --minimum-deployment-target 26.0 --target-device mac --app-icon AppIcon \
  --output-partial-info-plist "$tmp/icon.plist" >"$tmp/log" 2>&1 &&
  [[ -s "$tmp/catalog/Assets.car" && -s "$tmp/catalog/AppIcon.icns" ]] &&
  assetutil --info "$tmp/catalog/Assets.car" >"$tmp/assets.json" &&
  grep -q NSAppearanceNameDarkAqua "$tmp/assets.json"; then
  cp "$tmp/catalog/Assets.car" "$tmp/catalog/AppIcon.icns" "$out/"
else
  echo "Adaptive icon unavailable. Using the high-contrast icon." >&2
  mkdir "$tmp/Pill.iconset"
  flags=(--fallback)
  plutil -remove CFBundleIconName "$out/../Info.plist"
fi
xcrun swift -enable-bare-slash-regex Brand/Render.swift "$tmp" ${flags[@]+"${flags[@]}"}
cp "$tmp"/PillMenu*.png "$out/"
if [[ -f "$tmp/AppIcon.icns" ]]; then cp "$tmp/AppIcon.icns" "$out/"; fi
