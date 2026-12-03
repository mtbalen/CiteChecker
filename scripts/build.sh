#!/bin/bash
# Builds CiteChecker.app in build/ (release, for Apple silicon and Intel, signed to run on this Mac).
#
#   scripts/build.sh              build
#   scripts/build.sh --test       test first (swift test)
#   scripts/build.sh --install    then put it in /Applications (~/Applications if that isn't writable), quitting it
#   scripts/build.sh --open       then open it
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/CiteChecker.app"

if [[ " $* " == *" --test "* ]]; then swift test; fi
# For both kinds of Mac: Apple silicon and Intel, each built on its own and joined.
for arch in arm64 x86_64; do
  swift build -c release --product CiteChecker --triple "$arch-apple-macosx14.0"
done
BIN=".build/arm64-apple-macosx/release"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
lipo -create "$BIN/CiteChecker" ".build/x86_64-apple-macosx/release/CiteChecker" -output "$APP/Contents/MacOS/CiteChecker"
# SwiftPM's resource bundles, if any target gains one.
for bundle in "$BIN"/*.bundle; do [[ -e $bundle ]] && cp -R "$bundle" "$APP/Contents/Resources/"; done
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ " $* " == *" --install "* ]]; then
  osascript -e 'tell application id "com.mischabalen.CiteChecker" to quit' 2> /dev/null || true
  for _ in {1..20}; do pgrep -qf '/CiteChecker\.app/Contents/MacOS/CiteChecker$' || break; sleep 0.5; done
  TARGET="$HOME/Applications/CiteChecker.app"
  if [[ -w /Applications ]]; then TARGET=/Applications/CiteChecker.app; fi
  mkdir -p "$(dirname "$TARGET")"
  rsync -a --delete "$APP/" "$TARGET/"
  APP="$TARGET"
  echo "Installed $APP"
fi
if [[ " $* " == *" --open "* ]]; then open "$APP"; fi
