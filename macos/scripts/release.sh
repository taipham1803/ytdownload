#!/bin/bash
# Makes build/ClipSave-<version>.dmg, signed and notarized.
# Usage: SIGN_ID="Developer ID Application: …" NOTARY_PROFILE=<keychain profile> scripts/release.sh [app|dmg|all]
#   app: build and sign   dmg: package and notarize the signed app   all: both (default)
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_ID:?Set SIGN_ID to a Developer ID Application identity}"
step=${1:-all}; app=build/ClipSave.app
[ -d build/vendor/runtime ] || { echo "Run scripts/vendor.sh first." >&2; exit 1; }
sign() { codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$@"; }

if [ "$step" != dmg ]; then
  scripts/build.sh release
  runtime=$app/Contents/Resources/runtime
  # Everything executable needs its own signature, inside out.
  find "$app/Contents/Resources" -type f \( -name '*.so' -o -name '*.dylib' \) -print0 | xargs -0 codesign --force --options runtime --timestamp --sign "$SIGN_ID"
  sign "$runtime/ffmpeg" "$runtime/ffprobe" "$runtime"/python/bin/python3.*
  sign --entitlements scripts/node.entitlements "$runtime/node"
  sign "$app"
  codesign --verify --deep --strict "$app"
fi

if [ "$step" != app ]; then
  : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"
  version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
  dmg=build/ClipSave-$version.dmg
  work=$(mktemp -d); volume=$work/volume; mkdir "$volume"
  rm -f "$dmg"
  # Mounted by hand because the one-step hdiutil command fails when unmounting is refused.
  hdiutil create -quiet -volname ClipSave -size 400m -fs APFS -type UDIF "$work/rw.dmg"
  hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" "$work/rw.dmg"
  ditto "$app" "$volume/ClipSave.app"; ln -s /Applications "$volume/Applications"
  sync
  # Xcode's simulator service sometimes refuses every unmount. The data is already synced, so forcing is safe.
  hdiutil detach -quiet "$volume" || { sleep 3; hdiutil detach -quiet -force "$volume"; }
  hdiutil convert -quiet "$work/rw.dmg" -format ULFO -o "$dmg"
  rm -rf "$work"
  codesign --timestamp --sign "$SIGN_ID" "$dmg"
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
  echo "Ready: $PWD/$dmg"
fi
