#!/bin/bash
# Builds SimpleScreenShot and packages DMGs.
#
#   ./Tools/build_release.sh           builds both DMGs into ./dmg
#       GitHub variant    : donation links + update check  -> publish this one
#       App Store variant : APPSTORE flag, no network, no donation links
#                           (DMG is for local testing only; Apple does not accept DMGs)
#   ./Tools/build_release.sh archive   makes an .xcarchive of the App Store variant
#                                      -> Xcode > Window > Organizer > Distribute App
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd "$(dirname "$0")/.."

VERSION="$(grep -m1 '"MARKETING_VERSION"' SimpleScreenShot.xcodeproj/project.xcproj | sed 's/.*: "\(.*\)".*/\1/')"
OUT="build/release"
APPSTORE_SETTINGS=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) APPSTORE' 'ENABLE_OUTGOING_NETWORK_CONNECTIONS=NO')

if [ "${1:-}" = "archive" ]; then
  xcodebuild -project SimpleScreenShot.xcodeproj -scheme SimpleScreenShot -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$OUT/SimpleScreenShot-AppStore.xcarchive" \
    "${APPSTORE_SETTINGS[@]}" archive
  echo "Archive: $OUT/SimpleScreenShot-AppStore.xcarchive"
  echo "Next: open Xcode > Window > Organizer > Archives > Distribute App > App Store Connect."
  exit 0
fi

# build_dmg <name> <dmg path> [extra xcodebuild settings...]
build_dmg() {
  local name="$1" dmg="$2"; shift 2
  local derived="$OUT/DerivedData-$name"
  xcodebuild -project SimpleScreenShot.xcodeproj -scheme SimpleScreenShot \
    -configuration Release -destination 'platform=macOS' \
    -derivedDataPath "$derived" "$@" build
  local app="$derived/Build/Products/Release/SimpleScreenShot.app"
  test -d "$app" || { echo "Build failed: $app is missing"; exit 1; }
  codesign --force --deep --sign - "$app"
  local stage="$OUT/stage-$name"
  rm -rf "$stage"; mkdir -p "$stage"
  cp -R "$app" "$stage/"
  ln -s /Applications "$stage/Applications"
  hdiutil create -volname "SimpleScreenShot" -srcfolder "$stage" -ov -format UDZO "$dmg"
  echo "Created $dmg"
}

mkdir -p "$OUT" dmg
build_dmg github "dmg/SimpleScreenShot-$VERSION-macOS-arm64.dmg"
build_dmg appstore "dmg/SimpleScreenShot-$VERSION-AppStore-variant-macOS-arm64.dmg" "${APPSTORE_SETTINGS[@]}"

echo
echo "Publish only: dmg/SimpleScreenShot-$VERSION-macOS-arm64.dmg"
echo "For the App Store run: ./Tools/build_release.sh archive"
