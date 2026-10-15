#!/bin/bash
# Builds the styled install DMG for an app: the Disk Map background, mac'd's icon on the
# mounted disk, and the drag-to-Applications layout. Signing is left to the caller.
#
# Usage: scripts/make-dmg.sh <path/to/Macd.app> <output.dmg>
# create-dmg lays the window out through Finder, so this needs a logged-in session; macOS
# asks once to let the calling app control Finder.
set -euo pipefail

[[ $# -eq 2 ]] || { echo "usage: $0 <path/to/Macd.app> <output.dmg>" >&2; exit 64; }
APP="$1"
OUT="$2"
command -v create-dmg >/dev/null || { echo "error: create-dmg is missing. Run: brew install create-dmg" >&2; exit 1; }
[[ -d "$APP" ]] || { echo "error: no app at $APP" >&2; exit 1; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Window layout in Finder points. The background art is drawn from the same numbers.
WIDTH=660
HEIGHT=400
ICON_SIZE=128
TEXT_SIZE=13
APP_X=170
APP_Y=190
APPS_X=490
APPS_Y=190
TITLE_BAR=32 # Finder's window bounds include the title bar (measured on macOS 26).

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/src"
cp -R "$APP" "$TMP/src/mac'd.app"

swift "$ROOT/scripts/generate-art.swift" dmg-background "$TMP/art" \
    "$WIDTH" "$HEIGHT" "$ICON_SIZE" "$TEXT_SIZE" "$APP_X" "$APP_Y" "$APPS_X" "$APPS_Y"
tiffutil -cathidpicheck "$TMP/art/background.png" "$TMP/art/background@2x.png" -out "$TMP/background.tiff"

# Build inside TMP so a failed run leaves nothing at OUT.
create-dmg \
    --volname "mac'd" \
    --volicon "$APP/Contents/Resources/AppIcon.icns" \
    --background "$TMP/background.tiff" \
    --window-pos 200 120 \
    --window-size "$WIDTH" "$((HEIGHT + TITLE_BAR))" \
    --icon-size "$ICON_SIZE" \
    --text-size "$TEXT_SIZE" \
    --icon "mac'd.app" "$APP_X" "$APP_Y" \
    --hide-extension "mac'd.app" \
    --app-drop-link "$APPS_X" "$APPS_Y" \
    --hdiutil-quiet \
    "$TMP/macd.dmg" "$TMP/src"

mkdir -p "$(dirname "$OUT")"
mv -f "$TMP/macd.dmg" "$OUT"
echo "Styled DMG: $OUT"
