#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DockNest"
VERSION_FILE="${ROOT_DIR}/VERSION"
if [[ ! -f "${VERSION_FILE}" ]]; then
  echo "Error: VERSION file not found at ${VERSION_FILE}"
  exit 1
fi
DEFAULT_VERSION="$(tr -d '[:space:]' < "${VERSION_FILE}")"
VERSION="${DOCKNEST_VERSION:-${DEFAULT_VERSION}}"
VERSION="${VERSION#v}"
if [[ -z "${VERSION}" ]]; then
  echo "Error: empty version string"
  exit 1
fi

ARCH="$(uname -m)"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_STAGING="${DIST_DIR}/dmg_staging"
DMG_PATH="${DIST_DIR}/${APP_NAME}-${VERSION}-${ARCH}.dmg"

BUILT_VERSION=""
if [[ -f "${APP_BUNDLE}/Contents/Info.plist" ]]; then
  BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_BUNDLE}/Contents/Info.plist" 2>/dev/null || true)"
fi

if [[ ! -d "${APP_BUNDLE}" || "${BUILT_VERSION}" != "${VERSION}" ]]; then
  DOCKNEST_VERSION="${VERSION}" "${ROOT_DIR}/scripts/build_app.sh"
fi

echo "==> Creating DMG at ${DMG_PATH}..."
rm -rf "${DMG_STAGING}" "${DMG_PATH}"
mkdir -p "${DMG_STAGING}"

cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"

hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "${DMG_STAGING}" \
  -ov \
  -format UDZO \
  "${DMG_PATH}"

rm -rf "${DMG_STAGING}"

echo "==> Verifying DMG..."
hdiutil verify "${DMG_PATH}"

echo "==> DMG ready at:"
echo "    ${DMG_PATH}"
