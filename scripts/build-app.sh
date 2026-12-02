#!/bin/bash
# Baut Plattenwerk.app (nur auf macOS). Aufruf: scripts/build-app.sh [Version]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-1.0.0}"
BUILD="${GITHUB_RUN_NUMBER:-1}"
APP="build/Plattenwerk.app"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Plattenwerk"

rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Plattenwerk"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# smartctl als Universal-Binary (Intel + Apple Silicon) mitliefern
SMARTCTL="${SMARTCTL_UNIVERSAL:-$(command -v smartctl || true)}"
if [ -n "$SMARTCTL" ]; then
  cp "$(realpath "$SMARTCTL")" "$APP/Contents/Resources/smartctl"
  chmod +x "$APP/Contents/Resources/smartctl"
  echo "smartctl:"; lipo -info "$APP/Contents/Resources/smartctl"; otool -L "$APP/Contents/Resources/smartctl"
fi
echo "App:"; lipo -info "$APP/Contents/MacOS/Plattenwerk"

codesign --force --deep --sign - "$APP"
(cd build && ditto -c -k --keepParent Plattenwerk.app Plattenwerk.zip)
echo "Fertig: build/Plattenwerk.zip"
