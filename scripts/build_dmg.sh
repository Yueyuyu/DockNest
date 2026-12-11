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

UNIVERSAL="${DOCKNEST_UNIVERSAL:-0}"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_STAGING="${DIST_DIR}/dmg_staging"

BUILT_VERSION=""
BUILT_ARCH_INFO=""
if [[ -f "${APP_BUNDLE}/Contents/Info.plist" ]]; then
  BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_BUNDLE}/Contents/Info.plist" 2>/dev/null || true)"
fi
if [[ -f "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" ]]; then
  BUILT_ARCH_INFO="$(lipo -info "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" 2>/dev/null || true)"
fi

NEEDS_BUILD=0
if [[ ! -d "${APP_BUNDLE}" || "${BUILT_VERSION}" != "${VERSION}" ]]; then
  NEEDS_BUILD=1
elif [[ "${UNIVERSAL}" == "1" && ( "${BUILT_ARCH_INFO}" != *"arm64"* || "${BUILT_ARCH_INFO}" != *"x86_64"* ) ]]; then
  NEEDS_BUILD=1
fi

if [[ "${NEEDS_BUILD}" == "1" ]]; then
  DOCKNEST_VERSION="${VERSION}" DOCKNEST_UNIVERSAL="${UNIVERSAL}" "${ROOT_DIR}/scripts/build_app.sh"
  BUILT_ARCH_INFO="$(lipo -info "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}")"
fi

if [[ "${BUILT_ARCH_INFO}" == *"arm64"* && "${BUILT_ARCH_INFO}" == *"x86_64"* ]]; then
  ARCH_LABEL="universal"
else
  ARCH_LABEL="$(uname -m)"
fi

DMG_PATH="${DIST_DIR}/${APP_NAME}-${VERSION}-${ARCH_LABEL}.dmg"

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
