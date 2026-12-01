#!/bin/bash
# Tests, then builds ~/Applications/Sit Upright.app and build/Sit-Upright.zip (to share)
# Universal: Apple Silicon and Intel, macOS 15 and later
set -euo pipefail
cd "$(dirname "$0")"
MIN=15.0
mkdir -p build
swiftc -O Posture.swift Activity.swift tests/main.swift -o build/tests
build/tests ${1:+"$1"}
for arch in arm64 x86_64; do
  swiftc -O -target $arch-apple-macosx$MIN Posture.swift Activity.swift UI.swift main.swift -o build/SitUpright-$arch
done
lipo -create build/SitUpright-arm64 build/SitUpright-x86_64 -output build/SitUpright
APP="build/Sit Upright.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset
swift icon.swift build/icon.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon.png --out build/icon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon.png --out build/icon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/icon.icns"
cp build/SitUpright "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Sit Upright</string>
<key>CFBundleDisplayName</key><string>Sit Upright</string>
<key>CFBundleIdentifier</key><string>com.charlesmurillon.situpright-monitor</string>
<key>CFBundleExecutable</key><string>SitUpright</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>3.2</string>
<key>CFBundleVersion</key><string>20</string>
<key>LSMinimumSystemVersion</key><string>$MIN</string>
<key>LSUIElement</key><true/>
<key>NSCameraUsageDescription</key><string>Sit Upright looks at your posture live, on this Mac only. No photo or video is saved or sent. Nobody else can see you.</string>
</dict></plist>
P
# With a Developer ID certificate: signed for distribution. Without one: ad-hoc, for this Mac.
ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')
if [ -n "$ID" ]; then codesign -s "$ID" --force --options runtime --timestamp --entitlements entitlements.plist "$APP"
else codesign -s - --force --deep "$APP"; fi
rm -f build/Sit-Upright.zip
ditto -c -k --keepParent "$APP" build/Sit-Upright.zip
mkdir -p ~/Applications
rm -rf ~/Applications/"Sit Upright.app"
cp -R "$APP" ~/Applications/
echo "Installed: ~/Applications/Sit Upright.app"
