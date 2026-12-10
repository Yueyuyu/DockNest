#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT_DIR}"

echo "==> Checking VERSION single source of truth..."
if [[ ! -f "${ROOT_DIR}/VERSION" ]]; then
  echo "FAIL: VERSION file missing"
  exit 1
fi
VER="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
if [[ -z "${VER}" ]]; then
  echo "FAIL: VERSION file empty"
  exit 1
fi
echo "    VERSION = ${VER}"

if grep -Eq '^VERSION="[0-9]+\.[0-9]+' scripts/build_app.sh scripts/build_dmg.sh; then
  echo "FAIL: hardcoded VERSION found in build scripts"
  exit 1
fi

echo "==> Compiling & running zero-dependency regression suite against production Sources..."
TMP_BIN="$(mktemp -t docknest_verify)"
trap 'rm -f "${TMP_BIN}"' EXIT

SWIFT_SOURCES=()
while IFS= read -r file; do
  SWIFT_SOURCES+=("${file}")
done < <(find Sources/DockNest -name '*.swift' ! -name 'AppMain.swift' | sort)

swiftc \
  -O \
  -parse-as-library \
  -target arm64-apple-macosx13.0 \
  -sdk "$(xcrun --show-sdk-path)" \
  "${SWIFT_SOURCES[@]}" \
  scripts/verify_regression.swift \
  -o "${TMP_BIN}"

"${TMP_BIN}"
