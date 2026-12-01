#!/bin/bash
# Build, send to Apple for notarization, attach the stamp, make build/Sit-Upright.zip.
# Needs a "Developer ID Application" certificate, and once: xcrun notarytool store-credentials situpright
set -euo pipefail
cd "$(dirname "$0")"
./build.sh "$@"
APP="build/Sit Upright.app"
[[ "$(codesign -dvv "$APP" 2>&1)" == *"Authority=Developer ID Application"* ]] || { echo "Not signed with a Developer ID, stopping"; exit 1; }
xcrun notarytool submit build/Sit-Upright.zip --keychain-profile situpright --wait | tee build/notary.log
grep -q "status: Accepted" build/notary.log || { echo "Apple refused it: xcrun notarytool log <id> --keychain-profile situpright"; exit 1; }
xcrun stapler staple "$APP"
rm -f build/Sit-Upright.zip
ditto -c -k --keepParent "$APP" build/Sit-Upright.zip
spctl -a -vv "$APP"
rm -rf ~/Applications/"Sit Upright.app"
ditto "$APP" ~/Applications/"Sit Upright.app"
echo "Ready: build/Sit-Upright.zip"
