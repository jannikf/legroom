#!/bin/bash
#
# Build a signed, notarized Legroom release.
#
#   scripts/release.sh 0.1.0
#
# Produces dist/Legroom-0.1.0.dmg and dist/Legroom-0.1.0.zip, both notarized and stapled.
#
# Needs a "Developer ID Application" identity in the keychain, plus notarization credentials,
# either as an App Store Connect API key:
#   NOTARY_KEY_PATH=/path/AuthKey_XXXX.p8  NOTARY_KEY_ID=XXXX  NOTARY_ISSUER_ID=uuid
# or as a saved notarytool profile (one-time setup, stored in the keychain):
#   xcrun notarytool store-credentials blink-notary --key AuthKey_XXXX.p8 --key-id XXXX --issuer uuid
#   NOTARY_PROFILE=blink-notary   (the default)
#
# SKIP_NOTARIZE=1 builds and signs without notarizing (for testing the pipeline).

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh <version>, e.g. 0.1.0}"
if ! [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
    echo "Version must look like 2.1 or 0.1.0 (got \"$VERSION\")" >&2
    exit 1
fi

IDENTITY="${LEGROOM_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep '"Developer ID Application:' | head -1 | awk '{print $2}' || true)}"
if [ -z "$IDENTITY" ]; then
    echo "No \"Developer ID Application\" signing identity found in the keychain." >&2
    exit 1
fi

DIST="dist"
DMG="$DIST/Legroom-$VERSION.dmg"
ZIP="$DIST/Legroom-$VERSION.zip"
rm -rf "$DIST"
mkdir -p "$DIST"

# 1. Build and sign the app (hardened runtime + secure timestamp).
LEGROOM_SIGN_IDENTITY="$IDENTITY" LEGROOM_VERSION="$VERSION" LEGROOM_RELEASE=1 ./build.sh
codesign --verify --strict --verbose=2 Legroom.app

# 2. Disk image with a drag-to-Applications link. The layout only finds its picture on a volume
#    called Legroom (see scripts/make-dmg-layout.py).
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto Legroom.app "$STAGE/Legroom.app"
ln -s /Applications "$STAGE/Applications"
mkdir "$STAGE/.background"
cp Resources/DiskImage/background.tiff "$STAGE/.background/"
cp Resources/DiskImage/layout.dsstore "$STAGE/.DS_Store"
hdiutil create -quiet -volname "Legroom" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

notarize() {
    if [ -n "${NOTARY_KEY_PATH:-}" ]; then
        xcrun notarytool submit "$1" --wait --timeout 30m \
            --key "$NOTARY_KEY_PATH" --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER_ID:?}"
    else
        xcrun notarytool submit "$1" --wait --timeout 30m --keychain-profile "${NOTARY_PROFILE:-blink-notary}"
    fi
}

if [ "${SKIP_NOTARIZE:-}" = "1" ]; then
    echo "⚠️  SKIP_NOTARIZE=1 — not notarized."
    ditto -c -k --keepParent Legroom.app "$ZIP"
else
    # 3. Notarize the disk image. Apple's ticket covers the app inside it too, so stapling
    #    both lets the zip and the DMG open without a network check.
    echo "Notarizing (usually 1–5 minutes)…"
    OUT="$(notarize "$DMG" 2>&1)" || { echo "$OUT"; exit 1; }
    echo "$OUT"
    if ! grep -q "status: Accepted" <<<"$OUT"; then
        ID="$(grep -m1 -E '^\s*id:' <<<"$OUT" | awk '{print $2}')"
        echo "Notarization was not accepted. Log:" >&2
        if [ -n "${NOTARY_KEY_PATH:-}" ]; then
            xcrun notarytool log "$ID" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" >&2 || true
        else
            xcrun notarytool log "$ID" --keychain-profile "${NOTARY_PROFILE:-blink-notary}" >&2 || true
        fi
        exit 1
    fi
    xcrun stapler staple "$DMG"
    xcrun stapler staple Legroom.app
    ditto -c -k --keepParent Legroom.app "$ZIP"

    spctl --assess --type execute --verbose=2 Legroom.app
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

( cd "$DIST" && shasum -a 256 "$(basename "$DMG")" "$(basename "$ZIP")" > SHA256SUMS.txt )
echo ""
echo "✓ Release $VERSION ready:"
ls -lh "$DIST"
