# Shared by build and artwork scripts. Respect explicit Xcode selections.
if [[ -z "${DEVELOPER_DIR:-}" ]] && ! xcrun --sdk macosx --find actool >/dev/null 2>&1 && [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-${TMPDIR:-/tmp}/pill-modules-$(id -u)}"
target=arm64-apple-macos26.0
swift_flags=(-swift-version 5 -target "$target" -parse-as-library)
