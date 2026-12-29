#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Tietiezhi Harness"
EXECUTABLE_NAME="TietiezhiHarness"
CONFIG="${1:-debug}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"

case "$CONFIG" in
  debug|release) ;;
  *) echo "Usage: $0 [debug|release]" >&2; exit 1 ;;
esac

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

if [[ -n "${SWIFT_SCRATCH_PATH:-}" ]]; then
  BUILD_ARGS+=(--scratch-path "$SWIFT_SCRATCH_PATH")
fi

swift build "${BUILD_ARGS[@]}" --product "$EXECUTABLE_NAME"

BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"
rm -rf "$APP_BUNDLE"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_DIR}/${EXECUTABLE_NAME}" "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
cp "${ROOT_DIR}/Resources/App/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${ROOT_DIR}/Resources/App/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
if [[ -f "${ROOT_DIR}/changelog.json" ]]; then
  cp "${ROOT_DIR}/changelog.json" "${APP_BUNDLE}/Contents/Resources/changelog.json"
fi

if compgen -G "${BIN_DIR}/*.bundle" >/dev/null; then
  for bundle in "${BIN_DIR}"/*.bundle; do
    cp -R "$bundle" "${APP_BUNDLE}/Contents/Resources/"
  done
fi

SOUNDS_SRC_DIR="${ROOT_DIR}/Sources/TietiezhiHarness/Resources/Sounds"
if [[ -d "$SOUNDS_SRC_DIR" ]]; then
  mkdir -p "${APP_BUNDLE}/Contents/Resources/Sounds"
  shopt -s nullglob
  sound_files=("${SOUNDS_SRC_DIR}"/*.caf)
  shopt -u nullglob
  if (( ${#sound_files[@]} > 0 )); then
    cp "${sound_files[@]}" "${APP_BUNDLE}/Contents/Resources/Sounds/"
  fi
fi

if [[ -n "${APP_VERSION:-}" ]]; then
  /usr/bin/plutil -replace CFBundleShortVersionString -string "$APP_VERSION" "${APP_BUNDLE}/Contents/Info.plist"
fi
if [[ -n "${APP_BUILD:-}" ]]; then
  /usr/bin/plutil -replace CFBundleVersion -string "$APP_BUILD" "${APP_BUNDLE}/Contents/Info.plist"
fi

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$APP_BUNDLE"
fi

echo "Bundled: ${APP_BUNDLE}"
