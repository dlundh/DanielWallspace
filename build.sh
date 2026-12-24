#!/bin/bash
# ./build.sh            build into .build/app (hidden, so Spotlight does not list a second copy)
# ./build.sh --install  build, copy to /Applications, and launch
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/DanielWallspace"
APP=".build/app/DanielWallspace.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Asset catalog version of the icon, which current macOS looks for first.
SET=.build/Icon.xcassets/AppIcon.appiconset
rm -rf .build/Icon.xcassets; mkdir -p "$SET"
IMAGES=""
for s in 16 32 128 256 512; do
  for x in 1 2; do
    sips -z $((s*x)) $((s*x)) Resources/AppIcon.png --out "$SET/$s@$x.png" >/dev/null
    IMAGES="$IMAGES{\"idiom\":\"mac\",\"size\":\"${s}x$s\",\"scale\":\"${x}x\",\"filename\":\"$s@$x.png\"},"
  done
done
echo "{\"images\":[${IMAGES%,}],\"info\":{\"author\":\"xcode\",\"version\":1}}" > "$SET/Contents.json"
xcrun actool .build/Icon.xcassets --compile "$APP/Contents/Resources" --platform macosx --minimum-deployment-target 14.0 \
  --app-icon AppIcon --output-partial-info-plist .build/icon-partial.plist >/dev/null || echo "warning: no asset catalog icon, using the icns only"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')"
# The lock screen extension needs macOS 26 or later; without it the app still works.
APPEX="$APP/Contents/Extensions/DanielWallspaceExtension.appex"
if ./build-extension.sh "$APPEX" "$APP/Contents/MacOS/DanielWallspace"; then
  codesign --force --options runtime --entitlements Extension/Extension.entitlements --sign "${IDENTITY:--}" "$APPEX"
else
  rm -rf "$APP/Contents/Extensions"
  echo "warning: built without the lock screen extension"
fi
codesign --force --options runtime --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"
if [ "${1:-}" = "--install" ]; then
  pkill -x DanielWallspace 2>/dev/null || true
  pkill -x DanielWallspaceExtension 2>/dev/null || true   # otherwise macOS keeps running the old copy
  rm -rf /Applications/DanielWallspace.app
  mv "$APP" /Applications/
  touch /Applications/DanielWallspace.app
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/DanielWallspace.app
  open /Applications/DanielWallspace.app
fi
