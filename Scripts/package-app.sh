#!/bin/sh
set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT_DIR=${BEEPSCOUT_OUTPUT_DIR:-${TMPDIR%/}}
APP_PATH="$OUTPUT_DIR/BeepScout.app"
CONTENTS_PATH="$APP_PATH/Contents"
MACOS_PATH="$CONTENTS_PATH/MacOS"
RESOURCES_PATH="$CONTENTS_PATH/Resources"

cd "$PROJECT_DIR"
check=$(mktemp -d)/updater-check
swiftc -parse-as-library Sources/BeepScout/Updater.swift Scripts/UpdaterCheck.swift -o "$check" && "$check"
# Universal binary: Apple silicon and Intel.
swift build --configuration release --product beep-scout --arch arm64 --arch x86_64
mkdir -p "$OUTPUT_DIR"
mkdir -p "$MACOS_PATH" "$RESOURCES_PATH"
BIN_DIR=$(swift build --configuration release --product beep-scout --arch arm64 --arch x86_64 --show-bin-path)
cp "$BIN_DIR/beep-scout" "$MACOS_PATH/BeepScout"
# Strip debug info: it holds the build machine's source paths.
strip -S -x "$MACOS_PATH/BeepScout"
cp Packaging/Info.plist "$CONTENTS_PATH/Info.plist"
# The download build (BEEPSCOUT_DMG=1) updates itself from the GitHub releases.
[ "${BEEPSCOUT_DMG:-0}" != 1 ] || /usr/libexec/PlistBuddy -c "Add :UpdateRepo string MaurizioJJ/BeepScout" "$CONTENTS_PATH/Info.plist"
make_icns() { # $1 master PNG, $2 output .icns
  set_dir=$(mktemp -d)/AppIcon.iconset; mkdir -p "$set_dir"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$1" --out "$set_dir/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$1" --out "$set_dir/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$set_dir" -o "$2"
}
ICON_PNG=$(mktemp -d)/AppIcon.png
swift Scripts/make-app-icon.swift "$ICON_PNG"
make_icns "$ICON_PNG" "$CONTENTS_PATH/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP_PATH"
plutil -lint "$CONTENTS_PATH/Info.plist"
codesign --verify --deep --strict "$APP_PATH"

printf 'Packaged app: %s\n' "$APP_PATH"

# Optional DMG: BEEPSCOUT_DMG=1 ./Scripts/package-app.sh
if [ "${BEEPSCOUT_DMG:-0}" = 1 ]; then
  VERSION=$(plutil -extract CFBundleShortVersionString raw "$CONTENTS_PATH/Info.plist")
  STAGE=$(mktemp -d)
  ditto "$APP_PATH" "$STAGE/BeepScout.app"
  ln -s /Applications "$STAGE/Applications"
  DMG="$OUTPUT_DIR/BeepScout-$VERSION.dmg"
  rm -f "$DMG"
  hdiutil create -volname "BeepScout $VERSION" -srcfolder "$STAGE" -format UDZO -quiet "$DMG"
  rm -rf "$STAGE"
  printf 'Disk image: %s\n' "$DMG"
fi
