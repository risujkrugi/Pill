# Working with the source

Use Xcode 26 and run the commands from the repository root. The build has no third-party packages.

```bash
source Scripts/toolchain.sh
xcrun swift-format format -i -r Sources Brand/Render.swift
./build.sh
```

- If you change a data format, keep it compatible with existing JSON files and UserDefaults keys. Positions 0–8 match the original 3 × 3 grid.
- After changing the interface, check search near the screen edges, pinning, the hidden menu bar icon and reopening Settings. Check it with Reduce Motion turned on.
- Edit the mark in `Brand/AppIcon.icon/Assets/mark.svg`. The generator supports one closed path with absolute M, C and Z commands. If the adaptive catalog is unavailable, the build uses a dark high-contrast icon.
- Don't add built apps, listening history, personal settings, keys or certificates to the repository.

Describe how to reproduce the original problem and what you checked. For visual changes, attach a screenshot without personal data.

## Releasing for macOS

1. Update `CFBundleShortVersionString` and raise `CFBundleVersion` in `Info.plist`. For your own release, set your own bundle identifier. To check for updates, set `PillGitHubRepo` to `owner/repository`. If it is empty, the check and its settings are off.
2. Run the style check and the build on a clean copy. To distribute the app, put the full name of an available Developer ID Application certificate in the `PILL_SIGNING_IDENTITY` environment variable. Don't add private keys to the repository.
3. On a clean profile, check the launch, access to Spotify, search, hover, auto-pause, priority of other audio and the return to full brightness. Check an update over the previous version without removing user settings.

```bash
xcrun swift-format lint --strict -r Sources Brand/Render.swift
./build.sh
./Scripts/package.sh
(cd .build/releases && shasum -a 256 -c SHA256SUMS.txt)
```

The `.build/releases` folder holds a DMG for Apple silicon, a ZIP with the source and SHA256SUMS.txt. The packaging script uses the app that is already built, so build again after any change. GitHub Actions checks the code style and builds the app without publishing or secrets.

### Before a public release

With a Developer ID Application certificate, the build script turns on Hardened Runtime and the Apple Events entitlement. The packaging script signs the image with the same certificate. A local ad hoc signature is for development.

For a public release, go through [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). After stapling the ticket to the DMG, calculate the checksums again, because the file has changed. Check the image on another Mac, then attach the files to a release tagged `v<version>`. Don't publish the whole build folder.

Pill Stream uses an undocumented virtual display API. Before a release, check that it works on the supported macOS versions. To check the sound, use your own test recording and a separate listener.
