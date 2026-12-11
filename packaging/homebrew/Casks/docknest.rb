cask "docknest" do
  version "0.5.1"
  sha256 "1452b21a67b6bcbee1f2d006b96e474e004892372278d68b6e7d6f194c7e3707"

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
