#!/bin/bash
# Package an existing verified build. Never upload or publish from this script.
set -euo pipefail
cd "$(dirname "$0")/.."
app=.build/Pill.app
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
for key in CFBundleIdentifier CFBundleVersion CFBundleShortVersionString; do
  if [[ "$(plutil -extract "$key" raw Info.plist)" != "$(plutil -extract "$key" raw "$app/Contents/Info.plist")" ]]; then
    echo 'Build does not match Info.plist. Run ./build.sh first.' >&2
    exit 1
  fi
done
codesign --verify --strict --deep "$app"
stage=$(mktemp -d .build/release.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/image" "$stage/out"
ditto --norsrc --noextattr "$app" "$stage/image/Pill.app"
codesign --verify --strict --deep "$stage/image/Pill.app"
ln -s /Applications "$stage/image/Applications"
dmg="Pill-$version-arm64.dmg"
src="Pill-$version-source.zip"
# HFS+ preserves the executable bit and the Applications symlink without mounting.
hdiutil makehybrid -hfs -hfs-volume-name "Pill $version" -o "$stage/volume.dmg" "$stage/image"
hdiutil convert "$stage/volume.dmg" -format UDZO -o "$stage/out/$dmg"
hdiutil verify "$stage/out/$dmg"
if [[ "${PILL_SIGNING_IDENTITY:-}" == "Developer ID Application:"* ]]; then
  codesign --timestamp --sign "$PILL_SIGNING_IDENTITY" "$stage/out/$dmg"
fi
# Only source files needed for this project, never caches, local settings or keys.
export COPYFILE_DISABLE=1
{
  printf '%s\n' README.md CONTRIBUTING.md LICENSE Info.plist .editorconfig .gitignore build.sh \
    Scripts/toolchain.sh Scripts/package.sh Scripts/Pill.entitlements .github/workflows/check.yml \
    Brand/Render.swift Brand/compile.sh Brand/AppIcon.icon/icon.json Brand/AppIcon.icon/Assets/mark.svg
  find Sources -type f \( -name '*.swift' -o -name '*.m' -o -name '*.h' -o -name '*.c' \) ! -name '._*'
} | LC_ALL=C sort > "$stage/files"
while IFS= read -r path; do
  [[ -f "$path" && ! -L "$path" ]] || { echo "Invalid source: $path" >&2; exit 1; }
done < "$stage/files"
zip -X -q "$stage/out/$src" -@ < "$stage/files"
unzip -tq "$stage/out/$src"
(cd "$stage/out" && shasum -a 256 "$dmg" "$src" > SHA256SUMS.txt)
mkdir -p .build/releases
mv "$stage/out/"* .build/releases/
echo "Created .build/releases/$dmg and $src"
