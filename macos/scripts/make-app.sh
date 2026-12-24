#!/usr/bin/env bash
# Build FrogFirst.app (release), ad-hoc sign it and install it into ~/Applications.
#   ./macos/scripts/make-app.sh [--debug]
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=release; [ "${1:-}" = "--debug" ] && CONFIG=debug
APP_NAME=FrogFirst
BUNDLE_ID=com.frogfirst.mac
VERSION=$(git -C .. describe --tags --always 2>/dev/null || echo 0.1)
OUT=build/$APP_NAME.app
PROJECT_DIR=$(cd .. && pwd) # the app keeps its data in $PROJECT_DIR/data and $PROJECT_DIR/backups
DEST="$HOME/Applications/$APP_NAME.app"

# SwiftUI/SwiftData macros (@State, @Model, @Query) ship only with full Xcode, not with Command Line Tools.
# A fresh macOS install selects Command Line Tools, so point this build at Xcode without needing sudo.
XCODE_DEV=/Applications/Xcode.app/Contents/Developer
if [ -z "${DEVELOPER_DIR:-}" ] && [[ "$(xcode-select -p 2>/dev/null || true)" != *.app/Contents/Developer ]]; then
  [ -d "$XCODE_DEV" ] || { echo "Xcode.app is required (Command Line Tools alone cannot build FrogFirst)"; exit 1; }
  export DEVELOPER_DIR="$XCODE_DEV"
fi
echo "▸ toolchain: ${DEVELOPER_DIR:-$(xcode-select -p)}"

echo "▸ swift build -c $CONFIG"
swift build -c "$CONFIG" --product "$APP_NAME" 2>&1 | { grep -v '^\[' || true; }
BIN=$(swift build -c "$CONFIG" --show-bin-path)/$APP_NAME
[ -x "$BIN" ] || { echo "build failed: $BIN missing"; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/$APP_NAME"

# App icon from the web logo PNG
ICON_SRC=Resources/AppIcon-1024src.png
if [ -f "$ICON_SRC" ]; then
  ICONSET=$(mktemp -d)/AppIcon.iconset; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$ICON_SRC" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2)); [ $d -le 512 ] && sips -z $d $d "$ICON_SRC" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  cp "$ICON_SRC" "$ICONSET/icon_512x512@2x.png"
  iconutil -c icns "$ICONSET" -o "$OUT/Contents/Resources/AppIcon.icns"
fi

cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>vi</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>FrogFirstProjectDir</key><string>$PROJECT_DIR</string>
  <key>NSHumanReadableCopyright</key><string>FrogFirst — Eat the frog first</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$OUT"
codesign --verify --verbose=1 "$OUT" 2>&1 | tail -1

# replace the installed copy (quit it first if running)
if pgrep -f "$DEST/Contents/MacOS/$APP_NAME" >/dev/null; then
  osascript -e "tell application \"$APP_NAME\" to quit" >/dev/null 2>&1 || true; sleep 2
fi
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "$OUT" "$DEST"
echo "✓ installed $DEST ($CONFIG, $VERSION)"
