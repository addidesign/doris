#!/bin/bash
# Builds "Doris.app" into ./build.
#   ./build.sh            build only
#   ./build.sh --install  build, copy to /Applications, and open it
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Doris"
APP="build/$APP_NAME.app"

echo "▸ Compiling…"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Doris"

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Doris"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# The icon artwork lives in Resources/AppIcon.png. Delete it to redraw it from scripts/make-icon.swift.
if [ ! -f Resources/AppIcon.png ]; then
  echo "▸ Drawing icon"
  swiftc -O scripts/make-icon.swift -o build/make-icon && build/make-icon Resources/AppIcon.png
fi
if [ ! -f build/AppIcon.icns ] || [ Resources/AppIcon.png -nt build/AppIcon.icns ]; then
  echo "▸ Making AppIcon.icns"
  ICONSET="build/AppIcon.iconset"
  rm -rf "$ICONSET" && mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
[ -f build/AppIcon.icns ] && cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
echo "✓ Built $APP"

if [ "${1:-}" = "--install" ]; then
  osascript -e 'quit app "Doris"' 2>/dev/null || true
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP" /Applications/
  echo "✓ Installed to /Applications/$APP_NAME.app"
  open "/Applications/$APP_NAME.app"
fi
