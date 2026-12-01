#!/bin/bash
# Build, send to Apple for notarization, attach the stamp, make build/Sit-Upright.dmg.
# Needs a "Developer ID Application" certificate, and once: xcrun notarytool store-credentials situpright
set -euo pipefail
cd "$(dirname "$0")"
./build.sh "$@"
APP="build/Sit Upright.app"
[[ "$(codesign -dvv "$APP" 2>&1)" == *"Authority=Developer ID Application"* ]] || { echo "Not signed with a Developer ID, stopping"; exit 1; }
notarize() {
  xcrun notarytool submit "$1" --keychain-profile situpright --wait | tee build/notary.log
  grep -q "status: Accepted" build/notary.log || { echo "Apple refused it: xcrun notarytool log <id> --keychain-profile situpright"; exit 1; }
}
notarize build/Sit-Upright.zip
xcrun stapler staple "$APP"
# The download: a window that shows where to drag the app. Needs dmgbuild (installed in build/venv).
[ -x build/venv/bin/dmgbuild ] || { python3 -m venv build/venv; build/venv/bin/pip install -q dmgbuild; }
DMG=build/Sit-Upright.dmg
rm -f "$DMG" build/Sit-Upright.zip
build/venv/bin/python dmg/make.py "$APP" "$DMG"
codesign -s "Developer ID Application" --timestamp "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"
spctl -a -vv -t open --context context:primary-signature "$DMG"
spctl -a -vv "$APP"
rm -rf /Applications/"Sit Upright.app"
ditto "$APP" /Applications/"Sit Upright.app"
echo "Ready: $DMG"
