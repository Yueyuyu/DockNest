#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/VERSION"
DEFAULT_VERSION="$(tr -d '[:space:]' < "${VERSION_FILE}")"
VERSION="${1:-${DOCKNEST_VERSION:-${DEFAULT_VERSION}}}"
VERSION="${VERSION#v}"
SHA256="${2:-${DOCKNEST_DMG_SHA256:-:no_check}}"
ARCH_SUFFIX="${3:-universal}"
OUT_PATH="${4:-${ROOT_DIR}/packaging/homebrew/Casks/docknest.rb}"

mkdir -p "$(dirname "${OUT_PATH}")"

if [[ "${SHA256}" == ":no_check" ]]; then
  SHA_LINE="  sha256 :no_check"
else
  SHA_LINE="  sha256 \"${SHA256}\""
fi

cat > "${OUT_PATH}" <<EOF
cask "docknest" do
  version "${VERSION}"
${SHA_LINE}

  url "https://github.com/Yueyuyu/DockNest/releases/download/v#{version}/DockNest-#{version}-${ARCH_SUFFIX}.dmg"
  name "DockNest"
  desc "Liquid Glass macOS Dock replacement with badge-aware running-app folders"
  homepage "https://github.com/Yueyuyu/DockNest"

  depends_on macos: ">= :ventura"

  app "DockNest.app"

  zap trash: [
    "~/Library/Application Support/DockNest",
    "~/Library/Preferences/dev.docknest.app.plist",
  ]

  caveats <<~EOS
    Because indie open-source builds of DockNest are not yet Apple Developer notarized,
    if macOS Gatekeeper blocks the first launch, run:
      xattr -cr /Applications/DockNest.app

    Grant Accessibility permission in System Settings to read real-time app unread badges.
  EOS
end
EOF

echo "==> Generated Homebrew Cask at ${OUT_PATH} (v${VERSION}, ${ARCH_SUFFIX})"
