#!/bin/bash
# Builds CiteChecker.app, signs it with the Developer ID certificate (hardened runtime), and makes a notarised,
# stapled DMG to give to people, as Fern's scripts/make-dmg.sh does.
#
#   scripts/make-dmg.sh   → build/CiteChecker.dmg (and build/CiteChecker-<version>.dmg, the same)
#
# Needs, once: a "Developer ID Application" certificate in the login keychain, and notarisation credentials saved as a
# keychain profile ("mbsearch", Fern's and Inkling's, by default). CITECHECKER_SIGN_ID and CITECHECKER_NOTARY_PROFILE
# override either.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/CiteChecker.app"
PROFILE="${CITECHECKER_NOTARY_PROFILE:-mbsearch}"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)"
DMG="build/CiteChecker.dmg"

ID="${CITECHECKER_SIGN_ID:-$(security find-identity -v -p codesigning \
  | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)}"
if [[ -z "$ID" ]]; then
  echo "No Developer ID Application certificate in the keychain (security find-identity -v -p codesigning)." >&2
  exit 1
fi
if ! xcrun notarytool history --keychain-profile "$PROFILE" > /dev/null 2>&1; then
  echo "No notarisation credentials saved as \"$PROFILE\": run" >&2
  echo "  xcrun notarytool store-credentials $PROFILE --apple-id <Apple ID> --team-id <team ID>" >&2
  exit 1
fi

scripts/build.sh
codesign --force --options runtime --timestamp --sign "$ID" "$APP"
codesign --verify --strict --deep "$APP"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/dmg/CiteChecker.app"
ln -s /Applications "$STAGE/dmg/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "CiteChecker" -srcfolder "$STAGE/dmg" -format UDZO "$DMG"
codesign --force --timestamp --sign "$ID" "$DMG"

echo "Notarising…"
RESULT="$(xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait --output-format json)"
STATUS="$(plutil -extract status raw -o - - <<< "$RESULT")"
if [[ "$STATUS" != "Accepted" ]]; then
  SUBMISSION="$(plutil -extract id raw -o - - <<< "$RESULT")"
  echo "Notarisation $STATUS. Apple's log:" >&2
  xcrun notarytool log "$SUBMISSION" --keychain-profile "$PROFILE" >&2
  exit 1
fi
xcrun stapler staple -q "$DMG"
spctl --assess --type open --context context:primary-signature "$DMG"
cp "$DMG" "build/CiteChecker-$VERSION.dmg"
echo "Built $DMG ($VERSION)"
