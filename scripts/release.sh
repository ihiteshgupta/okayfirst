#!/bin/zsh
# Makes dist/OkayFirst-<version>.dmg and its checksum, for Apple silicon and Intel. Publishes nothing.
set -e
cd "$(dirname "$0")/.."
V=$(<VERSION); D="OkayFirst-$V.dmg"
rm -rf dist; unset DEV_SIGN
UNIVERSAL=1 DEST=dist/disk/OkayFirst.app ./scripts/build-app.sh
ln -s /Applications dist/disk/Applications
hdiutil create -quiet -volname "OkayFirst $V" -srcfolder dist/disk -fs HFS+ -format UDZO "dist/$D"
if [[ -n "$SIGN_ID" ]]; then codesign -s "$SIGN_ID" "dist/$D"; fi
hdiutil verify -quiet "dist/$D"
cd dist; shasum -a 256 "$D" > "$D.sha256"; cat "$D.sha256"
