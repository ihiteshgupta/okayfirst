#!/bin/zsh
# Builds "build/OkayFirst.app" for this Mac. Options, as environment variables:
#   UNIVERSAL=1  for Apple silicon and Intel
#   SIGN_ID=...  sign with a Developer ID certificate instead of for this Mac only
#   DEV_SIGN=1   keep the Accessibility permission between rebuilds. Weaker (any app using the same id would inherit
#                the permission), so use it only while developing and never for a copy you share.
set -e
cd "$(dirname "$0")/.."
VERSION=$(<VERSION); ID=local.okayfirst.app
DEST="${DEST:-build/OkayFirst.app}"; APP=".build/stage/OkayFirst.app"; SDK=$(xcrun --show-sdk-version)
rm -rf .build/stage; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ -n "$UNIVERSAL" ]]; then ARCHS=(arm64 x86_64); else ARCHS=($(uname -m)); fi
PARTS=()
for A in $ARCHS; do
  swift build -c release --product OkayFirst --arch $A
  # SwiftPM marks the program as built for macOS 14, and macOS then gives it the old window style. Name the real SDK.
  xcrun vtool -set-build-version macos 14.0 "$SDK" -replace -output .build/stage/$A "$(swift build -c release --arch $A --show-bin-path)/OkayFirst" 2>/dev/null
  xcrun strip -S -x .build/stage/$A 2>/dev/null   # no debug paths from this Mac
  PARTS+=(.build/stage/$A)
done
lipo -create $PARTS -output "$APP/Contents/MacOS/OkayFirst"; chmod 755 "$APP/Contents/MacOS/OkayFirst"
swift scripts/icon.swift assets/icon.svg .build/AppIcon.iconset && iconutil -c icns .build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleName</key><string>OkayFirst</string>
  <key>CFBundleExecutable</key><string>OkayFirst</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Makes and names folders in the Finder window you approve, without bringing Finder to the front.</string>
</dict></plist>
PLIST
SIGN=(codesign --force --options runtime --entitlements scripts/app.entitlements)   # hardened: no other code can be loaded into it
if [[ -n "$SIGN_ID" ]]; then $SIGN -s "$SIGN_ID" "$APP"
elif [[ -n "$DEV_SIGN" ]]; then $SIGN -s - -i $ID -r="designated => identifier \"$ID\"" "$APP"
else $SIGN -s - -i $ID "$APP"; fi
mkdir -p "$(dirname "$DEST")"; rm -rf "$DEST"; mv "$APP" "$DEST"
echo "built: $DEST"
