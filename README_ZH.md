<p align="center">
  <img src="./docs/logo.png" width="120" height="120" alt="DockNest 坞巢 Logo" />
</p>

<h1 align="center">DockNest（坞巢）</h1>

<p align="center">
  <strong>原生 Liquid Glass 风格 macOS 替代程序坞 —— 真正把运行中的应用收进带实时红点的文件夹。</strong><br/>
  纯 Swift &amp; SwiftUI · 单进程零冗余 · 120fps 物理拖动排序 · 无需安装 Xcode 即可编译
</p>

<p align="center">
  <a href="https://github.com/Yueyuyu/DockNest/releases/latest">
    <img src="https://img.shields.io/github/v/release/Yueyuyu/DockNest?style=flat-square&color=007AFF&label=立即下载" alt="下载最新版" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-007AFF?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" />
  <img src="https://img.shields.io/badge/多语言-中文%20%7C%20EN%20%7C%20日本語%20%7C%20한국어-5856D6?style=flat-square" alt="多语言" />
</p>

<p align="center">
  <a href="./README.md">English</a> · <strong>简体中文</strong> · <a href="./README_JA.md">日本語</a> · <a href="./README_KO.md">한국어</a>
</p>

---

## 为什么做 DockNest？

macOS 原生程序坞不支持像 iPhone 一样把微信、QQ、企业微信、钉钉、飞书、Slack 等多个运行中的通讯软件合并进一个文件夹——即便用系统文件夹替身，软件一启动仍会在程序坞右侧各占一格，越用越满。

**DockNest（坞巢）** 用一条原生 **Liquid Glass 液态玻璃替代程序坞** 彻底解决这个痛点：

- **真正折叠运行中的应用**：收进文件夹的软件，无论是否正在运行，主程序坞上彻底不再重复占格——5 个通讯软件同时在线也**只占 1 格**。
- **2×2 实时缩略图 + 子应用红点定位**：不用点开文件夹，看 2×2 缩略图哪一格亮起红点就能分辨是谁来了消息，右上角同步汇总总未读数。
- **120fps 物理拖动排序**：彻底告别卡顿的系统拖放鬼影，支持文件夹与常驻应用在程序坞上自由混排、全内存图标缓存与零闪烁玻璃背景。
- **安全试运行 & 100% 无损可逆**：默认先在原程序坞上方并排试运行，确认软件一个不少后再一键接管底部；零重叠淡入淡出过场，**退出应用自动 100% 恢复系统原生程序坞**。
- **高度可定制 Liquid Glass 工作台**：6 种程序坞玻璃色调、**5%～100% 透明度**、**32px～68px 图标大小**、**0px～16px 图标间距**（默认 `0px` 精确对齐苹果原生程序坞视觉间隔）、2×2 缩略图或极简图标封面，以及一键外观/出厂重置。
- **内置中 / 英 / 日 / 韩四语**：右上角一键切换即时生效。
- **纯本地零联网**：单进程运行、不修改任何第三方应用包、零数据上报。

---

## 下载与安装

### 方式一：直接下载安装包（Apple Silicon）

1. 前往 **[GitHub Releases](https://github.com/Yueyuyu/DockNest/releases/latest)** 下载最新的 `.dmg` 安装包。
2. 如已安装旧版，请先**退出正在运行的 DockNest**（会自动恢复原生程序坞）；双击打开 `.dmg` 并将 `DockNest.app` 拖入 `/Applications`（应用程序），访达弹窗时点击 **替换（Replace）**。
3. 个人开源版暂未购买 Apple 付费公证证书，首次打开前请在终端执行一次即可：
   ```bash
   xattr -cr /Applications/DockNest.app
   ```

### 方式二：本地源码一键编译

无需下载十几 GB 的 Xcode，只需 macOS 自带的 **Command Line Tools**（`xcode-select --install`）：

```bash
git clone https://github.com/Yueyuyu/DockNest.git
cd DockNest
chmod +x scripts/*.sh

#（推荐）一次性创建本地固定开发签名证书，之后重编译不会丢失辅助功能权限：
./scripts/setup_dev_cert.sh

# 编译生成 DockNest.app
./scripts/build_app.sh

# 如已运行旧版先正常退出（触发 SIGTERM 自动恢复原生程序坞），再先删后拷（避免 cp -R 嵌套成 DockNest.app/DockNest.app）
pkill -TERM -x DockNest 2>/dev/null || true
sleep 1
rm -rf /Applications/DockNest.app
cp -R dist/DockNest.app /Applications/DockNest.app

#（可选）打包标准安装包 DMG
./scripts/build_dmg.sh

# 启动 DockNest
open /Applications/DockNest.app
```

> **直接下载 Release 里的 `.dmg` 时提示“无法验证开发者”？**
> 个人开源版暂未购买 Apple 付费公证证书，首次拖入 `/Applications` 后在终端运行一次即可正常打开：
> ```bash
> xattr -cr /Applications/DockNest.app
> ```

---

## 权限说明与安全兜底

- **辅助功能权限（只读）**：仅用于在本机读取 `com.apple.dock` 的 `AXStatusLabel` 未读红点数（系统原生 Dock 开启自动隐藏后依然实时可读）。
- **绝不删改你的原生程序坞图标**：接管模式仅开启系统自带的 `autohide`，点击「恢复系统原生程序坞」或退出 `DockNest` 时会自动 100% 还原你原本的设置。
- **极端情况一键兜底命令**（如强制断电/强杀进程未还原）：
  ```bash
  defaults write com.apple.dock autohide -bool false && defaults delete com.apple.dock autohide-delay 2>/dev/null; killall Dock
  ```

---

## 开源协议

[MIT](./LICENSE)
