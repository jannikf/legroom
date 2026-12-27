#!/bin/bash
#
# Build Legroom.app
#
#   ./build.sh            build Legroom.app in the project folder
#   ./build.sh install    build, copy to /Applications and (re)start it
#
# macOS ties Full Disk Access to the app's signature, and an ad-hoc signature changes on every
# build. So Legroom is signed with a stable identity when there is one, picked in order:
#   1. $LEGROOM_SIGN_IDENTITY (name or SHA-1 hash of any code-signing identity)
#   2. a "Developer ID Application" certificate, the identity releases are signed with
#   3. the first "Apple Development" certificate in your keychain
#
# Environment:
#   LEGROOM_VERSION=1.2.3   set the version in Info.plist (used by scripts/release.sh)
#   LEGROOM_RELEASE=1       universal build with a secure timestamp (required for notarization)

set -euo pipefail
cd "$(dirname "$0")"

APP="Legroom.app"
ARCHS=()
[ "${LEGROOM_RELEASE:-}" = "1" ] && ARCHS=(--arch arm64 --arch x86_64)

echo "Building Legroom…"
swift build -c release --product Legroom ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release --product Legroom ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Legroom" "$APP/Contents/MacOS/Legroom"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
if [ "${LEGROOM_RELEASE:-}" != "1" ]; then
    # Local builds aren't replaced by the published release automatically (see Updater.swift).
    /usr/libexec/PlistBuddy -c "Add :LegroomDevelopmentBuild bool true" "$APP/Contents/Info.plist"
fi
if [ -n "${LEGROOM_VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $LEGROOM_VERSION" \
                            -c "Set :CFBundleVersion $LEGROOM_VERSION" "$APP/Contents/Info.plist"
fi

IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
IDENTITY="${LEGROOM_SIGN_IDENTITY:-}"
for kind in "Developer ID Application" "Apple Development"; do
    # The hash: several certificates can share the same name.
    [ -n "$IDENTITY" ] || IDENTITY="$(grep "\"$kind:" <<<"$IDENTITIES" | head -1 | awk '{print $2}' || true)"
done
if [ -n "$IDENTITY" ]; then
    TIMESTAMP="--timestamp=none"
    [ "${LEGROOM_RELEASE:-}" = "1" ] && TIMESTAMP="--timestamp"
    codesign --force --options runtime "$TIMESTAMP" --sign "$IDENTITY" "$APP"
else
    codesign --force --sign - "$APP"
    echo "⚠️  Ad-hoc signed. macOS forgets Full Disk Access after each rebuild."
fi
echo "✓ Built $APP"

if [ "${1:-}" = "install" ]; then
    pkill -x Legroom 2>/dev/null && sleep 1 || true
    rm -rf "/Applications/$APP"
    cp -R "$APP" /Applications/
    open "/Applications/$APP"
    echo "✓ Installed and started /Applications/$APP"
fi
