#!/usr/bin/env bash
# Builds a distributable Macutilus: universal (Apple Silicon + Intel), optimized,
# stripped, signed, packaged as .zip and .dmg in dist/.
#
# Signing and notarization are optional, controlled by environment variables:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)"
#       Sign with your Developer ID and the hardened runtime. Without it the app is
#       ad-hoc signed, and other Macs will block it until the user allows it in
#       System Settings › Privacy & Security.
#   NOTARY_PROFILE="macutilus"
#       Notarize with Apple and staple the ticket. Create the profile once with:
#       xcrun notarytool store-credentials macutilus --apple-id you@example.com --team-id TEAMID
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
ARCHS=(--arch arm64 --arch x86_64)
DIST="dist"
APP="$DIST/Macutilus.app"
NAME="Macutilus-$VERSION"

echo "==> Building Macutilus $VERSION (universal, release)"
swift build -c release "${ARCHS[@]}"
BIN_DIR="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

if [ ! -f Resources/AppIcon.icns ]; then
  TMP_ICON="$(mktemp -d)"
  swift scripts/make-icon.swift "$TMP_ICON/AppIcon.iconset"
  iconutil -c icns "$TMP_ICON/AppIcon.iconset" -o Resources/AppIcon.icns
fi

echo "==> Assembling $APP"
rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Macutilus" "$APP/Contents/MacOS/Macutilus"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Keep debug symbols outside the app, for symbolicating crash reports.
dsymutil "$APP/Contents/MacOS/Macutilus" -o "$DIST/$NAME.dSYM"
strip -rSTx "$APP/Contents/MacOS/Macutilus"

echo "==> Signing"
if [ -n "${DEVELOPER_ID:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
else
  echo "    DEVELOPER_ID not set: ad-hoc signing (fine for your own Macs)"
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"

echo "==> Packaging"
DMG_ROOT="$(mktemp -d)"
cp -R "$APP" "$DMG_ROOT/"
ln -s /Applications "$DMG_ROOT/Applications"
hdiutil create -quiet -volname "Macutilus" -srcfolder "$DMG_ROOT" -format UDZO -ov "$DIST/$NAME.dmg"
if [ -n "${DEVELOPER_ID:-}" ]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID" "$DIST/$NAME.dmg"
fi

if [ -n "${NOTARY_PROFILE:-}" ]; then
  if [ -z "${DEVELOPER_ID:-}" ]; then
    echo "error: notarization requires DEVELOPER_ID" >&2
    exit 1
  fi
  echo "==> Notarizing (this can take a few minutes)"
  xcrun notarytool submit "$DIST/$NAME.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DIST/$NAME.dmg"
  xcrun stapler staple "$APP"
fi

# Zip after stapling so the zipped app carries the notarization ticket.
ditto -c -k --keepParent "$APP" "$DIST/$NAME.zip"

echo "==> Done"
echo "    $(lipo -archs "$APP/Contents/MacOS/Macutilus") — $(du -h "$APP/Contents/MacOS/Macutilus" | cut -f1) binary"
ls -1 "$DIST"
