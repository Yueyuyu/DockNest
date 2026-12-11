cask "docknest" do
  version "0.5.0"
  sha256 "e73695c69d56da3dab8e4ac88b9b5cc202226afc0a254c8a4c5912d7a174231a"

  url "https://github.com/Yueyuyu/DockNest/releases/download/v#{version}/DockNest-#{version}-universal.dmg"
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
