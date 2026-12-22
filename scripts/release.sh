#!/bin/zsh
# Makes dist/OkayFirst-<version>.zip and its checksum, for Apple silicon and Intel. Publishes nothing.
set -e
cd "$(dirname "$0")/.."
Z="OkayFirst-$(<VERSION).zip"
rm -rf dist; unset DEV_SIGN
UNIVERSAL=1 DEST=dist/OkayFirst.app ./scripts/build-app.sh
cd dist; ditto -c -k --norsrc --noextattr --keepParent OkayFirst.app "$Z"; shasum -a 256 "$Z" > "$Z.sha256"; cat "$Z.sha256"
