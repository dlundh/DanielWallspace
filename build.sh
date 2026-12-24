#!/bin/bash
# ./build.sh            build into ./build
# ./build.sh --install  build, copy to /Applications, and launch
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/DanielWallspace"
APP="build/DanielWallspace.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')"
codesign --force --options runtime --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"
if [ "${1:-}" = "--install" ]; then
  pkill -x DanielWallspace 2>/dev/null || true
  rm -rf /Applications/DanielWallspace.app
  cp -R "$APP" /Applications/
  open /Applications/DanielWallspace.app
fi
