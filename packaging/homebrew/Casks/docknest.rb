cask "docknest" do
  version "0.6.0"
  sha256 "aadb0dfa9f075157c7b21c94bd2b95dd762d9569dd54d40809a233a28ce2a656"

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
