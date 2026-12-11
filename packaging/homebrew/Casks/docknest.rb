cask "docknest" do
  version "0.4.10"
  sha256 "28135d2b00563a4897ccd02215585985d526d332ced6ec6d40d0cf6de219f07f"

  url "https://github.com/Yueyuyu/DockNest/releases/download/v#{version}/DockNest-#{version}-arm64.dmg"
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
