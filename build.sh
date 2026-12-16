#!/usr/bin/env bash
# Build CtrlClickFix.app (and optionally a .dmg) on a Mac.
#   ./build.sh        -> dist/CtrlClickFix.app
#   ./build.sh dmg    -> dist/CtrlClickFix.app and dist/CtrlClickFix.dmg
set -euo pipefail
cd "$(dirname "$0")"

NAME=CtrlClickFix
OUT=dist
APP="$OUT/$NAME.app"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found. Run this once, then try again:  xcode-select --install"
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

ARCH="$(uname -m)"   # arm64 on Apple silicon, x86_64 on Intel
swiftc -O -swift-version 5 -target "$ARCH-apple-macos13.0" Sources/main.swift -o "$APP/Contents/MacOS/$NAME"

cp Resources/Info.plist "$APP/Contents/Info.plist"
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature (free). Real signing needs a paid Apple developer account.
codesign --force --deep --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "dmg" ]]; then
  STAGE="$OUT/dmg"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "$OUT/$NAME.dmg" >/dev/null
  rm -rf "$STAGE"
  echo "Built $OUT/$NAME.dmg"
fi
