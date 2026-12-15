<p align="center">
  <img src="./docs/logo.png" width="112" height="112" alt="DockNest Logo" />
</p>

<h1 align="center">DockNest</h1>

<p align="center">
  <strong>A native Liquid Glass macOS Dock replacement that truly collapses running apps into badge-aware folders.</strong><br/>
  Pure Swift &amp; SwiftUI · Single Process · Dual Popover Styles · Drag-to-Reorder · Zero Xcode Required
</p>

<p align="center">
  <a href="https://github.com/Yueyuyu/DockNest/releases/latest">
    <img src="https://img.shields.io/github/v/release/Yueyuyu/DockNest?style=flat-square&color=007AFF&label=Download" alt="Download Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B%20(Universal)-007AFF?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+ Universal" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" />
  <img src="https://img.shields.io/badge/i18n-EN%20%7C%20中文%20%7C%20日本語%20%7C%20한국어-5856D6?style=flat-square" alt="Multilingual" />
</p>

<p align="center">
  <strong>English</strong> · <a href="./README_ZH.md">简体中文</a> · <a href="./README_JA.md">日本語</a> · <a href="./README_KO.md">한국어</a>
</p>

<p align="center">
  <img src="./docs/en/showcase-hero.jpg" width="100%" alt="DockNest Hero Showcase — Collapse Running Messengers into Badge-Aware Liquid Glass Folders" />
</p>

---

## Why DockNest?

macOS does not let you merge running messaging apps (WeChat, QQ, Lark/Feishu, Slack, Discord, Telegram, Messages, etc.) into a single Dock folder — even with native Dock stacks, running apps still claim separate Dock slots on the right and crowd your bar.

| Capability | Native macOS Dock / Stacks | DockNest |
| :--- | :--- | :--- |
| Collapse **running** apps into 1 folder slot | No (running apps always expand separately) | **Yes — 4+ active apps take only 1 slot** |
| Real-time unread badge aggregation + per-app indicator | No | **Yes — 2×2 live mini red dots + total badge** |
| Folder popover layout | Fixed stack / fan | **Smart Adaptive Grid (1–4 columns) or Horizontal Capsule** |
| Separate background colors and opacity | No | **Dock 5%–100% · Popover 15%–100%** |
| Safety & reversibility | N/A | **Preview-first, anti-overlap guard, auto-restores on quit** |

---

## Visual Tour

### Two Popover Styles × Six Independent Glass Themes

The **Smart Adaptive Grid** uses one to four columns. Five apps fit in a `3×2` grid. The **Horizontal Capsule** fits up to six apps per row. Both scroll when needed. Choose a separate color and opacity for the Dock and the popover.

<p align="center">
  <img src="./docs/en/showcase-popovers.jpg" width="100%" alt="DockNest Popover Styles — Smart Adaptive Grid and Ultra-Compact Horizontal Capsule" />
</p>

### Liquid Glass Studio & Independent Appearance Controls

Customize folder covers (`2×2` live thumbnails or minimal SF Symbols), switch popover styles, pick a **4-way Studio theme** (*Follow System / Light / Dark / Follow Dock*), manage per-app badges & macOS notification deep links, and fine-tune Dock & Popover preset tints or **custom colors** (with automatic WCAG luminance ink adaptation and red-badge Hue-Collision Guard), opacity, icon size (`32px–68px`), and spacing (`0px–16px`) across 4 single-screen Settings tabs — all in **English, 简体中文, 日本語, and 한국어**.

<p align="center">
  <img src="./docs/en/showcase-studio.jpg" width="100%" alt="DockNest Liquid Glass Studio — Folder Management and Independent Dock & Popover Controls" />
</p>

---

## Highlights

> **New in v0.6.0:** Tap `⌥M` to cycle through unread apps or hold it for the list. Open Search, Shelf and Layouts with `⌥⇧Space`. Save a scene, assign it to a second display or undo layout changes. Window actions require a unique match. [Usage and verification notes in Chinese](docs/workspace.md)
>
> Cover color shows the selected name and a checkmark. The thumbnail cover shows the first four apps. Click the preview below to open the actual popover. DockNest looks up moved apps by bundle ID. If the lookup fails, right-click the app in Studio and choose **Locate app…**. Only successful launches or activations appear in Recents.

- **True Collapse of Running Apps & iOS-Style Merge/Pop-Out**: Once grouped inside a DockNest folder, apps stay neatly inside even while running — zero duplicate icons on the main bar. Drag any Dock app onto a folder or another app (hold `280ms`) to merge directly, or drag out of a popover back onto the Dock.
- **2×2 Live Thumbnail, Multi-Source Badge Diagnostics & Unified Alert Controls**: Identify which child app received new messages directly on the 2×2 cover; background serial polling reads Dock `AXStatusLabel` with safe menu-bar & window-title fallbacks and retains your last valid count on transient errors. In **Badges & Alerts**, toggle per-app badge visibility, bounce, and `⌥M` unread jump, spot apps started before a Dock restart with one-click **Relaunch**, and jump straight to each app's macOS Notification Settings page. Press **`⌥M`** to jump/cycle through unread apps, **`⌥F`** to toggle your primary folder, **`⌥S`** to toggle Studio, or access quick actions from the optional top menu bar icon.
- **Dual Popover Styles, Live Studio Preview & Hover-to-Open**: Switch between **Smart Adaptive Grid** and **Ultra-Compact Horizontal Capsule** per folder with an instant live-morphing preview right inside Studio, optional hover-to-open folders, seamless bottom anchor carets, and independent scrolling for large folders.
- **Zero-Restart Smooth Takeover, Fullscreen Auto-Hide & Multi-Display**: Prefers Apple's official `System Events` for zero-`killall Dock` smooth transitions (`CFPreferences` fallback included), passes clicks cleanly through transparent Dock margins, supports **Always Show / Hide in Fullscreen / Auto-Hide**, and works across multiple displays (**Primary / Follow Mouse / Specific Display**).
- **Focus Profiles, File Drag-and-Drop & Opt-In Window Previews**: Switch Work / Off-Work profiles to hide or mute work folders without leaking running apps back to the Dock; drop files onto apps, Trash, or folders (auto-opens after `300ms`); optionally enable **ScreenCaptureKit live window previews** on hover (off by default to keep permissions minimal).
- **Login-Item Silent Startup, Config Backup & Native SHA-256 Updater**: Native `SMAppService` Launch at Login with `keyAELaunchedAsLogInItem` silent-startup separation (manual launch still opens Studio cleanly, and reopening surfaces the running Studio without killing takeover), versioned JSON config export/import (with automatic pre-import backup), resilient config decoding, recursive app discovery (including `/System/Applications/Utilities`), and built-in GitHub Releases update checking with SHA-256 verification.
- **Private by Design**: Single process, zero telemetry, zero modifications to third-party app bundles — network is only accessed when you explicitly click **Check for Updates**.

---

## Download & Quick Start

### Option 1: Direct Download (Universal — Apple Silicon & Intel)

1. Download the latest Universal `.dmg` (`DockNest-<version>-universal.dmg`) from **[GitHub Releases](https://github.com/Yueyuyu/DockNest/releases/latest)**.
2. If upgrading an existing version, **quit DockNest first** (it automatically restores your native Dock), then drag `DockNest.app` into `/Applications` in Finder and click **Replace**.
3. Because indie open-source builds are not notarized with a paid Apple Developer ID yet, run once in Terminal before first launch:
   ```bash
   xattr -cr /Applications/DockNest.app
   ```

### Option 2: Homebrew Cask

Each release ships a ready-to-use `docknest.rb` Cask recipe (also tracked in [`packaging/homebrew/Casks/docknest.rb`](./packaging/homebrew/Casks/docknest.rb)):

```bash
brew install --cask https://github.com/Yueyuyu/DockNest/releases/latest/download/docknest.rb
```

### Option 3: Build from Source

No 15 GB Xcode download needed — macOS **Command Line Tools** (`xcode-select --install`) is all you need.

```bash
git clone https://github.com/Yueyuyu/DockNest.git
cd DockNest
chmod +x scripts/*.sh

# (Recommended) Create a local self-signed code-signing cert once so macOS
# Accessibility permission persists across rebuilds:
./scripts/setup_dev_cert.sh

# (Optional) Run the zero-dependency regression verification suite
./scripts/verify.sh

# Build DockNest.app
./scripts/build_app.sh

# Quit any existing instance cleanly (SIGTERM restores native Dock) and replace /Applications/DockNest.app
# (avoids nesting DockNest.app/DockNest.app when upgrading)
pkill -TERM -x DockNest 2>/dev/null || true
sleep 1
rm -rf /Applications/DockNest.app
cp -R dist/DockNest.app /Applications/DockNest.app

# (Optional) Build distributable Universal DMG (Apple Silicon + Intel)
DOCKNEST_UNIVERSAL=1 ./scripts/build_dmg.sh

# Launch DockNest
open /Applications/DockNest.app
```

---

## Permissions & Safety Guarantee

- **Accessibility** lets DockNest read `AXStatusLabel` and check full-screen state. Selecting a preview action can raise, minimize or close a window. Minimize and Close are disabled when DockNest cannot identify one target.
- **Automation Permission (Optional, One-Time)**: Used with macOS `System Events` so Dock takeover & restore glide smoothly with zero `killall Dock` desktop stutter; if declined, automatically falls back to `CFPreferences` + Dock restart.
- **Screen Recording Permission (Optional, Off by Default)**: Never requested unless you explicitly enable **Hover Window Previews** in Settings. Without it, window preview degrades gracefully to clean title cards.
- **Native Dock recovery** preserves `persistent-apps`. DockNest backs up `autohide` and `autohide-delay` before takeover. Choosing **Restore Native Dock** or quitting normally triggers restoration and a read-back check. If the check fails, the backup is kept for another attempt.
- **Manual Recovery Command** (in case of forced crash/power loss):
  ```bash
  defaults write com.apple.dock autohide -bool false && defaults delete com.apple.dock autohide-delay 2>/dev/null; killall Dock
  ```

---

## Project Structure

```text
DockNest/
├── VERSION                                  # Single source of truth for app & DMG versioning
├── Package.swift
├── docs/                                    # Workspace guide, release notes & screenshots
├── Sources/DockNest/
│   ├── AppMain.swift                        # Single-instance reopen, menu bar entry, login-item silent launch & SIGTERM restore
│   ├── Localization/Localization.swift      # Built-in EN / ZH / JA / KO strings
│   ├── Models/
│   │   ├── AdaptiveSurfaceEngine.swift      # 4-layer WCAG contrast math, Hue-Collision Guard & 4-way Studio palette
│   │   ├── DockWorkspace.swift              # Scene layouts, undo snapshots and Dock capacity
│   │   └── FolderModels.swift               # Resilient Codable config, popover styles, custom colors & hotkeys
│   ├── Services/
│   │   ├── AppCatalog.swift                 # Recursive app discovery (incl. Utilities) & icon cache
│   │   ├── BadgeMonitor.swift               # Background AX polling, Focus Profiles, hotkey cycling & backup
│   │   ├── DockPersistenceManager.swift     # Read-only native Dock app order inspector
│   │   ├── GlobalHotKeyManager.swift        # Carbon hotkeys, hold detection and registration feedback
│   │   ├── LaunchAtLoginManager.swift       # Native SMAppService login item integration
│   │   ├── NativeDockTakeoverManager.swift  # Zero-restart System Events takeover & verified CFPreferences fallback
│   │   ├── UpdateCheckerService.swift       # Native GitHub Releases SemVer + SHA-256 updater
│   │   └── WindowPreviewService.swift       # Optional thumbnails and verified window targeting
│   └── UI/
│       ├── AdditionalDocks.swift            # Secondary display launchers for assigned profiles
│       ├── CustomDockController.swift       # Multi-display, fullscreen auto-hide, click-through & smooth glide
│       ├── CustomDockView.swift             # Drag feedback, merging, overflow and file drop
│       ├── DockTileRenderer.swift           # Cached 2x2 live thumbnail & SF Symbol cover renderer
│       ├── FolderPanelController.swift      # Caret-anchored floating folder popover & hover-open bridge
│       ├── FolderPopoverView.swift          # Smart Grid & Horizontal Capsule dual-style popover + file drop
│       ├── LiquidGlassControls.swift        # Custom toggles, steppers, slider, tooltips & popovers
│       ├── OnboardingView.swift             # First-launch guided setup preserving existing folders
│       ├── StudioView.swift                 # Adaptive 4-way Liquid Glass Studio, 3-tab settings & custom color pickers
│       ├── StudioWindowController.swift     # Borderless frosted glass window host with theme appearance sync
│       ├── WindowPreviewPanelController.swift # Window previews and action confirmation
│       └── WorkspacePanel.swift             # Search, unread list, recent apps, file shelf and layouts
├── packaging/homebrew/Casks/docknest.rb     # Homebrew Cask formula
├── scripts/
│   ├── generate_app_icon.swift              # CoreGraphics generator for Crystal Glass logo & .icns
│   ├── generate_homebrew_cask.sh            # Live SHA-256 Homebrew Cask generator
│   ├── setup_dev_cert.sh                    # One-time local code-signing cert setup
│   ├── build_app.sh                         # Release build (native or Universal arm64+x86_64) + sign
│   ├── build_dmg.sh                         # Distributable Universal DMG packager + hdiutil verify
│   ├── verify.sh                            # Zero-dependency regression test runner
│   └── verify_regression.swift              # 14-group isolated regression suite covering core invariants
└── .github/workflows/release.yml            # macos-26 CI verification & Universal Release DMG + Cask builder
```

## License

[MIT](./LICENSE)
