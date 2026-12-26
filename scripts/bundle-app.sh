#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Tietiezhi Harness"
EXECUTABLE_NAME="TietiezhiHarness"
CONFIG="${1:-debug}"

SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export SDKROOT
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
MIN_VERSION="$(/usr/bin/plutil -extract LSMinimumSystemVersion raw "${ROOT_DIR}/Resources/App/Info.plist")"

BUILD_ARGS=(
  --package-path "$ROOT_DIR"
  -c "$CONFIG"
  --sdk "$SDKROOT"
  -Xlinker -platform_version -Xlinker macos -Xlinker "$MIN_VERSION" -Xlinker "$SDK_VERSION"
)

swift build "${BUILD_ARGS[@]}" --product "$EXECUTABLE_NAME"

BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"
rm -rf "$APP_BUNDLE"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_DIR}/${EXECUTABLE_NAME}" "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
cp "${ROOT_DIR}/Resources/App/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${ROOT_DIR}/Resources/App/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
echo "Bundled: ${APP_BUNDLE}"
