#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DockNest"
REVISION="${DOCKNEST_REVISION:-$(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || echo local)}"
if [[ -n "$(git -C "$ROOT_DIR" status --porcelain -- Sources scripts 2>/dev/null)" ]]; then REVISION="${REVISION}-dev"; fi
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
BUNDLE_ID="dev.docknest.app"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"

cd "${ROOT_DIR}"
mkdir -p "${DIST_DIR}"

echo "==> Generating Crystal Liquid Glass logo & .icns..."
swift "${ROOT_DIR}/scripts/generate_app_icon.swift" \
  "${ROOT_DIR}/docs/logo.png" \
  "${DIST_DIR}/AppIcon.icns"

if [[ "${UNIVERSAL}" == "1" ]]; then
  echo "==> Building ${APP_NAME} v${VERSION} (release, Universal arm64 + x86_64)..."
  swift build -c release --arch arm64 --arch x86_64
  BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/${APP_NAME}"
else
  echo "==> Building ${APP_NAME} v${VERSION} (release, native $(uname -m))..."
  swift build -c release
  BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
fi

if [[ ! -f "${BIN_PATH}" ]]; then
  echo "Error: compiled binary not found at ${BIN_PATH}"
  exit 1
fi

ARCH_INFO="$(lipo -info "${BIN_PATH}")"
echo "    Binary architectures: ${ARCH_INFO}"
if [[ "${UNIVERSAL}" == "1" ]]; then
  if [[ "${ARCH_INFO}" != *"arm64"* || "${ARCH_INFO}" != *"x86_64"* ]]; then
    echo "Error: expected Universal binary (arm64 + x86_64), got: ${ARCH_INFO}"
    exit 1
  fi
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${DIST_DIR}/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>BuildRevision</key>
    <string>${REVISION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>DockNest uses System Events to smoothly show and hide the macOS Dock without restarting it.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>DockNest uses Screen Recording only when you opt in to live hover window thumbnail previews.</string>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
</dict>
</plist>
EOF

if [[ -n "${DOCKNEST_SIGN_IDENTITY:-}" ]]; then
  SIGN_IDENTITY="${DOCKNEST_SIGN_IDENTITY}"
elif security find-identity -v -p codesigning 2>/dev/null | grep -q "DockNest Dev"; then
  SIGN_IDENTITY="DockNest Dev"
else
  SIGN_IDENTITY="-"
fi
echo "==> Signing ${APP_BUNDLE} (identity: ${SIGN_IDENTITY})..."
codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"

echo "==> Done! App bundle ready at:"
echo "    ${APP_BUNDLE}"
