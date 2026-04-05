#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:?Usage: release.sh <version> [--skip-notarize]}"
SKIP_NOTARIZE="${2:-}"

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build"
DERIVED_DATA="$BUILD_DIR/derived"
APP_NAME="Voican"
SCHEME="Voican"
PROJECT="$PROJECT_ROOT/Voican.xcodeproj"

# These must be set for code signing and notarization.
# Override via environment or edit here once you have your Apple Developer ID.
IDENTITY="${VOICAN_SIGN_IDENTITY:-Developer ID Application}"
TEAM_ID="${VOICAN_TEAM_ID:-}"
NOTARY_PROFILE="${VOICAN_NOTARY_PROFILE:-voican-notary}"

DMG_NAME="$APP_NAME-$VERSION.dmg"
DMG_PATH="$BUILD_DIR/$DMG_NAME"
APP_PATH="$DERIVED_DATA/Build/Products/Release/$APP_NAME.app"

echo "==> Building $APP_NAME $VERSION (Release)"
mkdir -p "$BUILD_DIR"

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$DERIVED_DATA" \
    clean build

echo "==> Signing with: $IDENTITY (inside-out)"

# Sign nested binaries first (inside-out ordering).
# --deep is intentionally NOT used: it signs in undefined order and can produce
# invalid signatures when nested binaries have their own entitlements.
# We enumerate Frameworks, PlugIns, and MacOS subdirectories and sign each
# binary before signing the outer app bundle.

for nested in $(find "$APP_PATH/Contents/Frameworks" \
                     "$APP_PATH/Contents/PlugIns" \
                     "$APP_PATH/Contents/MacOS" \
                     -mindepth 1 -maxdepth 3 \
                     \( -name "*.dylib" -o -name "*.framework" -o -name "*.appex" \) \
                     2>/dev/null | sort -r); do
    echo "   signing nested: $nested"
    codesign --force --timestamp --options runtime \
        --sign "$IDENTITY" \
        "$nested"
done

# Now sign the outer app bundle.
codesign --force --timestamp --options runtime \
    --sign "$IDENTITY" \
    "$APP_PATH"

echo "==> Verifying signature"
codesign --verify --deep --strict "$APP_PATH"

echo "==> Creating DMG"
rm -f "$DMG_PATH"

if command -v create-dmg >/dev/null 2>&1; then
    create-dmg \
        --volname "$APP_NAME $VERSION" \
        --app-drop-link 480 200 \
        --icon "$APP_NAME.app" 180 200 \
        --icon-size 128 \
        --window-size 660 400 \
        --hide-extension "$APP_NAME.app" \
        "$DMG_PATH" \
        "$APP_PATH"
else
    echo "  (create-dmg not found, using hdiutil)"
    STAGING="$BUILD_DIR/dmg-staging"
    rm -rf "$STAGING"
    mkdir -p "$STAGING"
    cp -R "$APP_PATH" "$STAGING/"
    ln -s /Applications "$STAGING/Applications"
    hdiutil create -volname "$APP_NAME $VERSION" \
        -srcfolder "$STAGING" \
        -ov -format UDZO \
        "$DMG_PATH"
    rm -rf "$STAGING"
fi

echo "==> Signing DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG_PATH"

if [[ "$SKIP_NOTARIZE" == "--skip-notarize" ]]; then
    echo "==> Skipping notarization (--skip-notarize)"
else
    if [[ -z "$TEAM_ID" ]]; then
        echo "==> Skipping notarization (VOICAN_TEAM_ID not set)"
        echo "    Set VOICAN_TEAM_ID and run 'xcrun notarytool store-credentials $NOTARY_PROFILE' first."
    else
        echo "==> Notarizing"
        xcrun notarytool submit "$DMG_PATH" \
            --keychain-profile "$NOTARY_PROFILE" \
            --wait

        echo "==> Stapling"
        xcrun stapler staple "$DMG_PATH"
    fi
fi

echo
echo "Done! DMG ready at:"
echo "  $DMG_PATH"
echo
echo "To set up notarization (one-time):"
echo "  export VOICAN_TEAM_ID=YOUR_TEAM_ID"
echo "  export VOICAN_SIGN_IDENTITY='Developer ID Application: Your Name (TEAM_ID)'"
echo "  xcrun notarytool store-credentials voican-notary --team-id \$VOICAN_TEAM_ID --apple-id you@example.com --password APP_SPECIFIC_PASSWORD"
