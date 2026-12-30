#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-app.sh
identity=8B933A24791E7166C3A17C9D87D1ABAAF24B20ED
requirement="anchor = H\"$identity\""
codesign --verify --strict -R="$requirement" dist/AIM.app
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto dist/AIM.app "$stage/AIM.app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -format UDZO -volname AIM -srcfolder "$stage" dist/AIM.dmg
codesign --sign "$identity" dist/AIM.dmg
codesign --verify --strict -R="$requirement" dist/AIM.dmg
plutil -extract CFBundleShortVersionString raw dist/AIM.app/Contents/Info.plist > dist/version.txt
