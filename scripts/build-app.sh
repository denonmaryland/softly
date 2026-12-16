#!/usr/bin/env bash
# Builds "Softly.app" into ./build. Run on a Mac with Xcode installed.
#   scripts/build-app.sh            build only
#   scripts/build-app.sh --install  also copy to ~/Applications and relaunch
#
# Signing: uses a "Softly Local" code-signing certificate if you have
# one (keeps macOS permissions across rebuilds), otherwise ad-hoc signs.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Softly.app"
IDENTITY="${SIGN_IDENTITY:-}"
if [[ -z $IDENTITY ]]; then
  if security find-identity -v -p codesigning 2>/dev/null | grep -q "Softly Local"; then
    IDENTITY="Softly Local"
  else
    IDENTITY="-"
  fi
fi

# Always ship a universal app, including when CI runs on Apple silicon.
arches=(--arch arm64 --arch x86_64)
BIN=$(swift build -c release "${arches[@]}" --show-bin-path)
swift build -c release "${arches[@]}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BIN/Softly" "$APP/Contents/MacOS/Softly"
FRAMEWORK="$BIN/whisper.framework"
if [[ ! -d $FRAMEWORK ]]; then
  FRAMEWORK=$(find .build/artifacts -type d -path '*macos-arm64_x86_64/whisper.framework' | head -1)
fi
[[ -d $FRAMEWORK ]] || { echo "whisper.framework not found" >&2; exit 1; }
cp -R "$FRAMEWORK" "$APP/Contents/Frameworks/"
# transcribe.cpp (the Instant model) ships the same way.
TRANSCRIBE="$BIN/CTranscribe.framework"
if [[ ! -d $TRANSCRIBE ]]; then
  TRANSCRIBE=$(find .build/artifacts -type d -path '*macos-arm64_x86_64/CTranscribe.framework' | head -1)
fi
[[ -d $TRANSCRIBE ]] || { echo "CTranscribe.framework not found" >&2; exit 1; }
cp -R "$TRANSCRIBE" "$APP/Contents/Frameworks/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Sounds/*.wav "$APP/Contents/Resources/"
# T3 Code's cleanup pass for Instant (bundled by scripts/bundle-cleanup.sh).
cp Resources/Cleanup/cleanup.js "$APP/Contents/Resources/"
# The recording glow: Omarchy's look table and its shader, translated to Metal.
cp Linux/plugin/glow/Looks.js Resources/Glow/glow.metal "$APP/Contents/Resources/"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
# Pauses browser video and any other Now Playing app while you dictate (MediaPauser).
clang -dynamiclib -fobjc-arc -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -framework Foundation \
  Resources/NowPlaying/SoftlyNowPlaying.m -o "$APP/Contents/Resources/libSoftlyNowPlaying.dylib"
# SwiftPM resource bundles (FluidAudio's) are found through Bundle.main.resourceURL.
for bundle in "$BIN"/*.bundle; do
  [[ -d $bundle ]] && cp -R "$bundle" "$APP/Contents/Resources/"
done

codesign --force --sign "$IDENTITY" "$APP/Contents/Frameworks/whisper.framework"
codesign --force --sign "$IDENTITY" "$APP/Contents/Frameworks/CTranscribe.framework"
codesign --force --sign "$IDENTITY" "$APP/Contents/Resources/libSoftlyNowPlaying.dylib"
if [[ $IDENTITY == "-" ]]; then
  # An ad-hoc signature's default designated requirement is the binary's hash,
  # so macOS ties Input Monitoring and Accessibility grants to one exact build
  # and every update silently orphans them (the switches stay on, the app is
  # still refused). Requiring only the bundle identifier keeps the grants
  # across updates.
  codesign --force --sign - -r='designated => identifier "com.denon.Softly"' "$APP"
else
  codesign --force --sign "$IDENTITY" "$APP"
fi
codesign --verify --deep --strict "$APP"
# A universal launcher still fails at startup if any embedded library is thin.
for binary in MacOS/Softly Frameworks/{whisper.framework/whisper,CTranscribe.framework/CTranscribe} Resources/libSoftlyNowPlaying.dylib; do
  slices=" $(lipo -archs "$APP/Contents/$binary") "
  if [[ $slices != *" arm64 "* || $slices != *" x86_64 "* ]]; then
    echo "Expected arm64 and x86_64 in $binary, found$slices" >&2
    exit 1
  fi
done
echo "Built $APP (signed: $IDENTITY)"
codesign -d -r- "$APP" 2>&1 | tail -1

if [[ ${1:-} == --install ]]; then
  mkdir -p "$HOME/Applications"
  pkill -x Softly 2>/dev/null || true
  rm -rf "$HOME/Applications/Softly.app"
  cp -R "$APP" "$HOME/Applications/"
  open "$HOME/Applications/Softly.app"
  echo "Installed to ~/Applications and launched."
fi
