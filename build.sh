#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source Scripts/toolchain.sh
mkdir -p .build
stage=$(mktemp -d .build/stage.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Pill.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
plutil -lint Info.plist
cp Info.plist "$contents/"
bash Brand/compile.sh "$contents/Resources"

sources=()
while IFS= read -r file; do
  sources+=("$file")
done < <(find Sources -name '*.swift' -type f | LC_ALL=C sort)
objects=()
for source in Sources/App/VirtualDisplayBridge.m Sources/Audio/*.m; do
  object="$stage/$(basename "$source" .m).o"
  xcrun clang -O2 -fobjc-arc -target "$target" -c "$source" -o "$object"
  objects+=("$object")
done
xcrun swiftc "${swift_flags[@]}" -O -whole-module-optimization -import-objc-header Sources/App/Pill-Bridging-Header.h \
  "${sources[@]}" "${objects[@]}" -framework AudioToolbox -framework CoreAudio -o "$contents/MacOS/Pill"
identity="${PILL_SIGNING_IDENTITY:--}"
sign_flags=()
if [[ "$identity" == "Developer ID Application:"* ]]; then
  sign_flags=(--options runtime --timestamp --entitlements Scripts/Pill.entitlements)
fi
codesign --force --sign "$identity" ${sign_flags[@]+"${sign_flags[@]}"} "$bundle"
codesign --verify --strict "$bundle"
if [[ -e .build/Pill.app ]]; then
  mv .build/Pill.app "$stage/previous.app"
fi
if ! mv "$bundle" .build/Pill.app; then
  if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" .build/Pill.app; fi
  exit 1
fi
echo "Built $PWD/.build/Pill.app"
