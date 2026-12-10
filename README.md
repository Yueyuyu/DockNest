<p align="center">
  <img src="./docs/logo.png" width="120" height="120" alt="DockNest Logo" />
</p>

<h1 align="center">DockNest</h1>

<p align="center">
  <strong>A native Liquid Glass macOS Dock replacement that truly collapses running apps into badge-aware folders.</strong><br/>
  Pure Swift &amp; SwiftUI · Single Process · 120fps Physics Drag-to-Reorder · Zero Xcode Required
</p>

<p align="center">
  <a href="https://github.com/Yueyuyu/DockNest/releases/latest">
    <img src="https://img.shields.io/github/v/release/Yueyuyu/DockNest?style=flat-square&color=007AFF&label=Download" alt="Download Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-007AFF?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" />
  <img src="https://img.shields.io/badge/i18n-EN%20%7C%20中文%20%7C%20日本語%20%7C%20한국어-5856D6?style=flat-square" alt="Multilingual" />
</p>

<p align="center">
  <strong>English</strong> · <a href="./README_ZH.md">简体中文</a> · <a href="./README_JA.md">日本語</a> · <a href="./README_KO.md">한국어</a>
</p>

---

## Why DockNest?

macOS does not let you merge running messaging apps (WeChat, QQ, Slack, Discord, Feishu/Lark, Telegram, Teams, etc.) into a single Dock folder — even if you use native Dock stacks, running apps still claim separate Dock slots on the right.

**DockNest** solves this cleanly with a lightweight, native **Liquid Glass Dock replacement**:

- **True Collapse of Running Apps**: Once an app is grouped inside a DockNest folder, it disappears from the main bar even while running — 5 running messengers take **only 1 slot**.
- **2×2 Live Thumbnail + Per-App Red Dot Preview**: See which child app has unread messages right on the 2×2 folder preview, alongside the aggregated total unread count badge.
- **120fps Physics Drag-to-Reorder**: Reorder folders and apps freely right on the Dock with native-grade spring animations, full icon bitmap caching, and zero-flicker glass backdrop.
- **Safe Preview First & 100% Reversible**: Starts above your native macOS Dock so you can inspect every app first; switches cleanly with zero-overlap fade transitions and automatically restores your native macOS Dock on quit.
- **Customizable Liquid Glass Studio**: 6 glass surface tints, **5%–100% opacity**, **32px–68px icon size**, **0px–16px icon spacing** (defaults to `0px` matching native macOS Dock geometry), 2×2 grid or minimal SF Symbol covers, and full reset controls.
- **Built-in 4-Language UI**: Instant in-app switching across **English, 简体中文, 日本語, and 한국어**.
- **100% Local & Private**: Single process, zero network requests, zero telemetry, zero modifications to third-party app bundles.

---

## Download & Quick Start

### Option 1: Direct Download (Apple Silicon)

1. Download the latest `.dmg` from **[GitHub Releases](https://github.com/Yueyuyu/DockNest/releases/latest)**.
2. If upgrading an existing version, **quit DockNest first** (it automatically restores your native Dock), then drag `DockNest.app` into `/Applications` in Finder and click **Replace**.
3. Because indie open-source builds are not notarized with a paid Apple Developer ID yet, run once in Terminal before first launch:
   ```bash
   xattr -cr /Applications/DockNest.app
   ```

### Option 2: Build from Source

No 15 GB Xcode download needed — macOS **Command Line Tools** (`xcode-select --install`) is all you need.

```bash
git clone https://github.com/Yueyuyu/DockNest.git
cd DockNest
chmod +x scripts/*.sh

# (Recommended) Create a local self-signed code-signing cert once so macOS
# Accessibility permission persists across rebuilds:
./scripts/setup_dev_cert.sh

# Build DockNest.app
./scripts/build_app.sh

# Quit any existing instance cleanly (SIGTERM restores native Dock) and replace /Applications/DockNest.app
# (avoids nesting DockNest.app/DockNest.app when upgrading)
pkill -TERM -x DockNest 2>/dev/null || true
sleep 1
rm -rf /Applications/DockNest.app
cp -R dist/DockNest.app /Applications/DockNest.app

# (Optional) Build distributable DMG
./scripts/build_dmg.sh

# Launch DockNest
open /Applications/DockNest.app
```

> **Downloading a pre-built unsigned DMG from Releases?**
> Because indie open-source builds are not notarized with a paid Apple Developer ID yet, macOS Gatekeeper may warn on first launch. Run:
> ```bash
> xattr -cr /Applications/DockNest.app
> ```

---

## Permissions & Safety Guarantee

- **Accessibility Permission (Read-Only)**: Used exclusively on-device to read `AXStatusLabel` unread counts from `com.apple.dock` (still readable even when native Dock auto-hide is enabled).
- **Zero Risk to Your Native Dock**: DockNest never deletes or mutates your native Dock's `persistent-apps`. Takeover simply toggles macOS's built-in `autohide` preference and automatically restores your exact original settings whenever you click **Restore Native Dock** or quit DockNest.
- **Manual Recovery Command** (in case of forced crash/power loss):
  ```bash
  defaults write com.apple.dock autohide -bool false && defaults delete com.apple.dock autohide-delay 2>/dev/null; killall Dock
  ```

---

## Project Structure

```text
DockNest/
├── Package.swift
├── Sources/DockNest/
│   ├── AppMain.swift                        # Single-instance accessory app entry & safe quit restore
│   ├── Localization/Localization.swift      # Built-in EN / ZH / JA / KO strings
│   ├── Models/FolderModels.swift            # Folder, glass theme, surface tint & Dock order models
│   ├── Services/
│   │   ├── AppCatalog.swift                 # Localized app discovery & in-memory icon cache
│   │   ├── BadgeMonitor.swift               # Single-process AXStatusLabel reader & Dock state store
│   │   ├── DockPersistenceManager.swift     # Read-only native Dock app order inspector
│   │   ├── NativeDockTakeoverManager.swift  # Async native Dock auto-hide toggle with backup/restore
│   │   └── LaunchAtLoginManager.swift       # Native SMAppService login item integration
│   └── UI/
│       ├── CustomDockController.swift       # Floating panel layout & zero-overlap transitions
│       ├── CustomDockView.swift             # 120fps physics drag-to-reorder Liquid Glass Dock
│       ├── DockTileRenderer.swift           # Cached 2x2 live thumbnail & SF Symbol cover renderer
│       ├── FolderPanelController.swift      # Anchored floating folder popover controller
│       ├── FolderPopoverView.swift          # Liquid Glass folder grid with unread badges
│       ├── LiquidGlassControls.swift        # Custom toggles, steppers, smooth slider & popovers
│       ├── OnboardingView.swift             # First-launch guided folder creation
│       ├── StudioView.swift                 # Adaptive Liquid Glass Studio & Settings/Reset center
│       └── StudioWindowController.swift     # Borderless frosted glass window host
├── scripts/
│   ├── generate_app_icon.swift              # CoreGraphics generator for Crystal Glass logo & .icns
│   ├── setup_dev_cert.sh                    # One-time local code-signing cert setup
│   ├── build_app.sh                         # Release build + bundle + code-sign
│   └── build_dmg.sh                         # Distributable DMG packager
└── .github/workflows/release.yml            # Automated GitHub Release DMG builder
```

## License

[MIT](./LICENSE)
