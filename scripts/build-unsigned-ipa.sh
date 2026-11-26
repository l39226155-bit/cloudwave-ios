#!/usr/bin/env bash
#
# Builds an UNSIGNED .ipa from this Xcode project.
#
# Requires macOS with Xcode command line tools (xcodebuild). It cannot run on
# Windows or Linux: iOS binaries need Apple's SDK and macOS toolchain.
# No Apple Developer account, team or certificate is used: signing is the job
# of Sideloadly / AltStore / SideStore afterwards.
#
# Usage:  ./scripts/build-unsigned-ipa.sh
# Output: dist/Cloudwave-<version>-unsigned.ipa  (+ .sha256)
#
set -euo pipefail

cd "$(dirname "$0")/.."

PROJECT="Cloudwave.xcodeproj"
SCHEME="Cloudwave"
CONFIGURATION="Release"
BUILD_DIR="build"
DIST_DIR="dist"

VERSION="${VERSION:-$(tr -d '[:space:]' < VERSION)}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
IPA_NAME="Cloudwave-${VERSION}-unsigned.ipa"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: xcodebuild not found. This build must run on macOS with Xcode installed." >&2
  exit 1
fi

echo "==> Cloudwave ${VERSION} (${BUILD_NUMBER}) — unsigned device build"
xcodebuild -version

rm -rf "$BUILD_DIR" "$DIST_DIR"
mkdir -p "$DIST_DIR"

# CODE_SIGNING_ALLOWED=NO produces an unsigned .app bundle. The bundle still
# needs to be signed by a real identity before it can be installed; that step
# happens on the device's behalf in Sideloadly/AltStore.
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD_DIR" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGN_ENTITLEMENTS="" \
  build

APP_PATH="$BUILD_DIR/Build/Products/${CONFIGURATION}-iphoneos/Cloudwave.app"
if [ ! -d "$APP_PATH" ]; then
  echo "error: build product not found at $APP_PATH" >&2
  exit 1
fi

mkdir -p "$DIST_DIR/Payload"
cp -R "$APP_PATH" "$DIST_DIR/Payload/Cloudwave.app"

# Remove any stale signature artefacts; the IPA must be cleanly unsigned.
rm -rf "$DIST_DIR/Payload/Cloudwave.app/_CodeSignature"
find "$DIST_DIR/Payload/Cloudwave.app" -name "*.dSYM" -prune -exec rm -rf {} + 2>/dev/null || true

/usr/bin/plutil -extract CFBundleShortVersionString raw "$DIST_DIR/Payload/Cloudwave.app/Info.plist" \
  | sed 's/^/    Info.plist version: /'

( cd "$DIST_DIR" && zip -qry "$IPA_NAME" Payload )
( cd "$DIST_DIR" && shasum -a 256 "$IPA_NAME" > "${IPA_NAME}.sha256" )

SIZE="$(du -h "$DIST_DIR/$IPA_NAME" | cut -f1)"
echo
echo "==> Built dist/${IPA_NAME} (${SIZE})"
cat "$DIST_DIR/${IPA_NAME}.sha256"
echo "    Install with Sideloadly or AltStore; see docs/INSTALL.md"
