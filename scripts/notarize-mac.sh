#!/usr/bin/env bash
# Run on the signing Mac after scripts/build-app.sh. Only finished, verified
# artifacts appear in build/distribution. Keys never leave the Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the name stored by xcrun notarytool store-credentials}"
app=build/Softly.app
[[ -x $app/Contents/MacOS/Softly && ! -e build/distribution ]] || {
  echo "Build Softly first and move any previous build/distribution aside." >&2
  exit 1
}
if [[ -z ${SIGN_IDENTITY:-} ]]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/{print $2}')
  [[ $SIGN_IDENTITY =~ ^[A-Fa-f0-9]{40}$ ]] || {
    echo "Select one Developer ID Application certificate with SIGN_IDENTITY." >&2
    exit 1
  }
fi
work=$(mktemp -d build/notary.XXXXXXXX)
mkdir "$work/out" "$work/dmg"
dmg="$work/out/Softly-mac.dmg"
zip="$work/out/Softly-mac.zip"
sign() {
  codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$@"
}
notarize() {
  local file=$1 receipt=$2 target=$3
  xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist > "$receipt"
  if [[ $(plutil -extract status raw "$receipt") != Accepted ]]; then
    echo "Notarization failed. Inspect $receipt on the signing Mac." >&2
    exit 1
  fi
  xcrun stapler staple "$target"
  xcrun stapler validate "$target"
}

echo "Signing Softly and its libraries…"
for lib in "$app"/Contents/Frameworks/*.framework "$app/Contents/Resources/libSoftlyNowPlaying.dylib"; do
  sign "$lib"
done
sign --entitlements Resources/Distribution.entitlements "$app"
codesign --verify --deep --strict "$app"
details=$(codesign -dvvv "$app" 2>&1)
grep -q '^Authority=Developer ID Application:' <<<"$details"
grep -q '^Timestamp=' <<<"$details"
grep -q '(runtime)' <<<"$details"
echo "Submitting the app to Apple…"
ditto -c -k --keepParent "$app" "$work/submission.zip"
notarize "$work/submission.zip" "$work/app.plist" "$app"
spctl --assess --type execute "$app"
syspolicy_check distribution "$app"
ditto -c -k --keepParent "$app" "$zip"
ditto "$app" "$work/dmg/Softly.app"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -volname Softly -srcfolder "$work/dmg" -format UDZO "$dmg"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dmg"
echo "Submitting the disk image to Apple…"
notarize "$dmg" "$work/dmg.plist" "$dmg"
spctl --assess --type open --context context:primary-signature "$dmg"
ditto -x -k "$zip" "$work/check"
codesign --verify --deep --strict "$work/check/Softly.app"
xcrun stapler validate "$work/check/Softly.app"
spctl --assess --type execute "$work/check/Softly.app"
mv "$work/out" build/distribution
echo "Verified the Mac ZIP and DMG in build/distribution."
