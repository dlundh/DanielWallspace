#!/bin/bash
# Compiles the wallpaper extension into the .appex given as $1; $2 is the app binary, used to render thumbnails.
set -euo pipefail
cd "$(dirname "$0")"
APPEX="$1"
SDK="$(xcrun --show-sdk-path)"
STUBS=.build/stubs
for f in WallpaperTypes WallpaperExtensionKit; do
  mkdir -p "$STUBS/$f.framework"
  # The SDK stub lists only arm64e; ordinary apps are arm64.
  sed 's/ arm64e-macos/ arm64-macos, arm64e-macos/g' "$SDK/System/Library/PrivateFrameworks/$f.framework/$f.tbd" > "$STUBS/$f.framework/$f.tbd"
done
mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
xcrun swiftc -O -swift-version 5 -parse-as-library -application-extension -target arm64-apple-macos26.0 \
  -module-name DanielWallspaceExtension -I Extension/Interfaces -F "$STUBS" \
  -framework WallpaperTypes -framework WallpaperExtensionKit -Xlinker -e -Xlinker _NSExtensionMain \
  Extension/WallpaperExtension.swift Extension/LibraryWatcher.swift Sources/DanielWallspace/Scenes.swift Sources/DanielWallspace/SharedLibrary.swift \
  -o "$APPEX/Contents/MacOS/DanielWallspaceExtension"
cp Extension/Info.plist "$APPEX/Contents/"
"$2" --render-scenes "$APPEX/Contents/Resources" >/dev/null
