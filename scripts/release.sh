#!/bin/bash
# Publishes the version in project.yml as a GitHub Release: the notarized DMG, the Sparkle
# update feed that installed copies read, and the bundled Mole's source (GPL-3.0).
#
# Requires everything notarize.sh does, plus `gh` signed in and mac'd's Sparkle key in the
# login keychain (generate_keys --account macd). Bump CFBundleShortVersionString and
# CFBundleVersion in project.yml, commit, and push before running.
set -euo pipefail

REPO="Deveshb15/macd"
SPARKLE_ACCOUNT="macd"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

fail() { echo "error: $*" >&2; exit 1; }

version="$(awk -F'"' '/CFBundleShortVersionString:/ { print $2 }' project.yml)"
build="$(awk -F'"' '/CFBundleVersion:/ { print $2 }' project.yml)"
[[ -n "$version" && -n "$build" ]] || fail "couldn't read the version from project.yml"
tag="v$version"

[[ -z "$(git status --porcelain)" ]] || fail "commit or stash your changes first"
git fetch --quiet --tags origin
[[ -n "$(git branch -r --contains HEAD)" ]] || fail "push HEAD first; the release tags this commit on GitHub"
! git rev-parse -q --verify "refs/tags/$tag" >/dev/null || fail "tag $tag already exists; bump the version in project.yml"
! gh release view "$tag" -R "$REPO" >/dev/null 2>&1 || fail "release $tag already exists"

# Sparkle only offers an update whose build number is higher than the installed one.
if feed="$(curl -fsSL "https://github.com/$REPO/releases/latest/download/appcast.xml")"; then
    live_build="$(sed -n 's:.*<sparkle\:version>\(.*\)</sparkle\:version>.*:\1:p' <<<"$feed" | head -1)"
    if [[ -n "$live_build" ]] && [[ "$build" == "$live_build" || "$(printf '%s\n%s\n' "$live_build" "$build" | sort -V | tail -1)" != "$build" ]]; then
        fail "CFBundleVersion $build must be higher than the live release's $live_build"
    fi
fi

scripts/notarize.sh

SPARKLE_BIN="build/release/SourcePackages/artifacts/sparkle/Sparkle/bin"
APP="build/release/export/Macd.app"
# Installed copies verify every update against the key baked into them; a mismatch would
# strand them on this version.
shipped_key="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP/Contents/Info.plist")"
[[ "$shipped_key" == "$("$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -p)" ]] \
    || fail "SUPublicEDKey in project.yml doesn't match the '$SPARKLE_ACCOUNT' key in the keychain"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/updates"
cp build/macd.dmg "$TMP/updates/"
"$SPARKLE_BIN/generate_appcast" --account "$SPARKLE_ACCOUNT" \
    --download-url-prefix "https://github.com/$REPO/releases/download/$tag/" \
    -o "$TMP/appcast.xml" "$TMP/updates"

mole_version="$(sed -n 's/^MOLE_VERSION="\(.*\)"/\1/p' scripts/fetch-mole.sh)"
mole_commit="$(sed -n 's/^MOLE_COMMIT="\([0-9a-f]*\)".*/\1/p' scripts/fetch-mole.sh)"
mole_source="$TMP/mole-$mole_version-source.tar.gz"
curl -fsSL -o "$mole_source" "https://github.com/tw93/Mole/archive/$mole_commit.tar.gz"

# Upload to a draft first: releases/latest ignores drafts, so the live feed only moves once
# every asset is in place.
gh release create "$tag" -R "$REPO" --draft --title "mac'd $version" --generate-notes \
    --target "$(git rev-parse HEAD)" \
    build/macd.dmg "$TMP/appcast.xml" "$mole_source"
gh release edit "$tag" -R "$REPO" --draft=false
git fetch --quiet --tags origin

curl -fsSL "https://github.com/$REPO/releases/latest/download/appcast.xml" | grep -q "<sparkle:version>$build</sparkle:version>" \
    || fail "published, but the live feed doesn't show build $build yet; check the release page"
echo "Released mac'd $version: https://github.com/$REPO/releases/tag/$tag"
