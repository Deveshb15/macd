#!/bin/bash
# Builds a Developer ID–signed release, notarizes it, and produces a stapled DMG.
#
# Requires:
#   NOTARY_PROFILE     a keychain profile created with:
#                      xcrun notarytool store-credentials <profile> --apple-id … --team-id …
# Optional:
#   DEVELOPMENT_TEAM   Apple Developer team ID (default: 728M4WMSGG)
set -euo pipefail

DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-728M4WMSGG}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"

# Sign by certificate hash: the bare name "Developer ID Application" matches any team's certificate.
IDENTITY="$(security find-identity -v -p codesigning \
    | awk -F'"' -v team="($DEVELOPMENT_TEAM)" '$2 ~ /^Developer ID Application: / && index($2, team) { split($1, f, " "); print f[2] }' \
    | sort -u)"
if [[ -z "$IDENTITY" || "$IDENTITY" == *$'\n'* ]]; then
    echo "error: need exactly one valid 'Developer ID Application: … ($DEVELOPMENT_TEAM)' identity in the keychain" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build/release"
ARCHIVE="$BUILD/Macd.xcarchive"
EXPORT="$BUILD/export"
APP="$EXPORT/Macd.app"
DMG="$ROOT/build/macd.dmg"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cd "$ROOT"
[[ -x Vendor/mole/mole ]] || scripts/fetch-mole.sh
xcodegen generate --quiet

rm -rf "$ARCHIVE" "$EXPORT"
# Xcode narrows the "Developer ID Application" name to DEVELOPMENT_TEAM's certificate.
xcodebuild -project Macd.xcodeproj -scheme Macd -configuration Release \
    -derivedDataPath "$BUILD" \
    -archivePath "$ARCHIVE" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="Developer ID Application" \
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
    OTHER_CODE_SIGN_FLAGS="--timestamp" \
    archive

# Exporting re-signs embedded frameworks' helpers (Sparkle) for Developer ID distribution.
EXPORT_OPTIONS="$TMP/ExportOptions.plist"
cat > "$EXPORT_OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>signingStyle</key><string>manual</string>
    <key>signingCertificate</key><string>Developer ID Application</string>
    <key>teamID</key><string>$DEVELOPMENT_TEAM</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" -exportOptionsPlist "$EXPORT_OPTIONS"

codesign --verify --deep --strict --verbose=2 "$APP"

rm -f "$DMG"
STAGING="$TMP/dmg"
mkdir "$STAGING"
cp -R "$APP" "$STAGING/mac'd.app"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "mac'd" -srcfolder "$STAGING" -ov -format UDZO "$DMG"
codesign --sign "$IDENTITY" --timestamp "$DMG"

xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"
spctl --assess --type exec --verbose "$APP"
echo "Notarized DMG: $DMG"
