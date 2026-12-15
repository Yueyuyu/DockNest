<p align="center">
  <img src="./docs/logo.png" width="112" height="112" alt="DockNest 坞巢 Logo" />
</p>

<h1 align="center">DockNest（坞巢）</h1>

<p align="center">
  <strong>原生 Liquid Glass 风格 macOS 替代程序坞 —— 真正把运行中的应用收进带实时红点的文件夹。</strong><br/>
  纯 Swift &amp; SwiftUI · 单进程零冗余 · 双弹窗样式 · 拖动排序 · 无需安装 Xcode 即可编译
</p>

<p align="center">
  <a href="https://github.com/Yueyuyu/DockNest/releases/latest">
    <img src="https://img.shields.io/github/v/release/Yueyuyu/DockNest?style=flat-square&color=007AFF&label=立即下载" alt="下载最新版" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B%20(Universal)-007AFF?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+ Universal" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" />
  <img src="https://img.shields.io/badge/多语言-中文%20%7C%20EN%20%7C%20日本語%20%7C%20한국어-5856D6?style=flat-square" alt="多语言" />
</p>

<p align="center">
  <a href="./README.md">English</a> · <strong>简体中文</strong> · <a href="./README_JA.md">日本語</a> · <a href="./README_KO.md">한국어</a>
</p>

<p align="center">
  <img src="./docs/zh/showcase-hero.jpg" width="100%" alt="DockNest 主界面效果展示 — 将运行中的通讯软件真正收进带实时红点的液态玻璃文件夹" />
</p>

---

## 为什么做 DockNest？

macOS 原生程序坞不支持像 iPhone 一样把微信、QQ、企业微信、钉钉、飞书、Slack 等多个运行中的通讯软件合并进一个文件夹——即便用系统文件夹替身，软件一启动仍会在程序坞右侧各占一格，越用越满。

| 能力对比 | macOS 原生程序坞 / 叠放文件夹 | DockNest（坞巢） |
| :--- | :--- | :--- |
| 收纳**正在运行**的应用 | 不支持（一启动就在主栏单独占格） | **支持 —— 4+ 个在线通讯软件只占 1 格** |
| 实时未读红点汇总 + 子应用定位 | 不支持 | **支持 —— 2×2 封面小红点 + 总未读角标** |
| 点击文件夹后的弹窗形态 | 固定列表/网格 | **自适应宫格（1～4 列）或横向胶囊** |
| 独立底色与不透明度 | 不支持 | **程序坞 5%～100% · 弹窗 15%～100%** |
| 接管安全性与防重叠 | — | **先试运行再接管，四层防重叠护栏，退出自动原样还原** |

---

## 效果示例

### 双弹窗样式 × 6 种独立玻璃色调

**自适应宫格**按应用数排成 1～4 列。例如 5 个应用排成 `3×2`。**横向胶囊**每行最多 6 个。内容超出高度时可滚动。程序坞和弹窗的底色与不透明度可分别设置。

<p align="center">
  <img src="./docs/zh/showcase-popovers.jpg" width="100%" alt="DockNest 双弹窗样式与独立玻璃色调对比" />
</p>

### Liquid Glass 工作台与独立外观设置

在一个通透工作台里完成全部配置：自定义 2×2 实时封面或极简图标、6 种封面玻璃主题、实时预览与模拟红点测试；设置页收拢为**外观与配色 / 窗口与热键 / 红点与通知 / 启动与系统**四组一屏子页，支持**工作台四向主题**（跟随系统 / 亮版 / 暗版 / 跟随程序坞）、**统一单应用红点策略与系统通知直达**以及**底部程序坞与文件夹弹窗双自由取色**（WCAG 亮度自动切换深浅文字与运行指示点，鲜红底色自动触发红点撞色避让），内置 **中 / 英 / 日 / 韩** 四语一键切换。

<p align="center">
  <img src="./docs/zh/showcase-studio.jpg" width="100%" alt="DockNest 液态玻璃工作台与独立外观设置界面" />
</p>

---

## 核心亮点

> **v0.6.0 新增工作台增强**：短按 `⌥M` 轮切未读，长按打开未读速览；`⌥⇧Space` 打开搜索、文件暂存与布局；支持预览拖动合并、撤销布局与副屏场景分配；窗口无法唯一确认时关闭和最小化按钮会自动禁用。[详细使用方法与验证范围](docs/workspace.md)
>
> “封面底色”显示所选色名和勾选标记。四格封面取前 4 个应用。点击下方预览图可打开真实弹窗。应用移动后会按应用标识重新定位，找不到时可在工作台右键点“重新选择应用…”。只有成功打开的应用才会进入“最近”。

- **真正折叠运行中的应用 & 类 iOS 拖放合并/移出**：收进文件夹的软件无论是否运行都不再在主程序坞重复占格；支持在程序坞上拖放应用悬停合并进文件夹或新建文件夹，也支持从弹窗拖回底部主栏。
- **2×2 实时红点、多源诊断与统一通知管理**：看 2×2 缩略图小红点一眼分辨谁来了消息，后台串行读取支持程序坞 `AXStatusLabel` 为主并辅以菜单栏/窗口标题回退识别，遇到临时异常自动保底不丢数；在设置页「**红点与通知**」可按应用单独开关红点显示、跳动与 `⌥M` 未读直达，自动识别早于程序坞重启的旧进程并提供一键「重启同步」与精准跳转至对应应用的 macOS 系统通知设置页；随时按 **`⌥M`** 秒切（并轮切）最新有红点的应用，按 **`⌥F`** 一键展开首推文件夹，按 **`⌥S`** 随时呼出/隐藏工作台，也可通过可选的顶部菜单栏快捷入口一键切换场景或恢复原生程序坞。
- **双弹窗样式 + 工作台实时预览 + 悬停自动展开**：支持「自适应宫格」与「横向胶囊」自由切换，工作台内置实时形变预览舞台；可选开启鼠标悬停自动展开文件夹。
- **零重启平滑接管、全屏避让与多显示器**：优先通过苹果官方 `System Events` 零重启切换原生程序坞（不再 `killall Dock` 卡顿台前调度），透明阴影区自动点击穿透；支持 **始终显示 / 全屏自动避让 / 智能自动隐藏** 与 **固定主屏 / 跟随鼠标 / 指定显示器**。
- **专注场景、文件拖拽与可选窗口预览**：支持「工作专注 / 下班免打扰」等 Focus Profiles 按场景隐藏或静音工作分组（隐藏后运行中应用不泄漏回主栏）；支持拖文件到应用打开、拖进废纸篓或悬停文件夹自动弹开；可选开启基于 `ScreenCaptureKit` 的悬停窗口缩略图预览（默认关闭，不额外弹窗要权限）。
- **开机静默自启分流、配置备份与原生更新校验**：原生 `SMAppService` 开机自启并基于 `keyAELaunchedAsLogInItem` 精准区分登录自启与手动打开（手动打开仍正常呼出工作台，重复打开优雅唤起已有窗口不强杀进程）；支持版本化 JSON 一键导出/导入（导入前自动备份旧配置）、配置容错与深度应用扫描，以及内置 GitHub Releases 自动校验 SHA-256 更新下载器。
- **隐私克制**：单进程、零遥测上报、绝不篡改第三方应用包——仅在你主动点击「检查更新」时联网请求 GitHub Releases。

---

## 下载与安装

### 方式一：直接下载通用安装包（Universal — 支持 Apple Silicon 与 Intel）

1. 前往 **[GitHub Releases](https://github.com/Yueyuyu/DockNest/releases/latest)** 下载最新的通用安装包（`DockNest-<版本>-universal.dmg`）。
2. 如已安装旧版，请先**退出正在运行的 DockNest**（会自动恢复原生程序坞）；双击打开 `.dmg` 并将 `DockNest.app` 拖入 `/Applications`（应用程序），访达弹窗时点击 **替换（Replace）**。
3. 个人开源版暂未购买 Apple 付费公证证书，首次打开前请在终端执行一次即可：
   ```bash
   xattr -cr /Applications/DockNest.app
   ```

### 方式二：Homebrew Cask 安装

每个 Release 均自动附带匹配当前 SHA-256 的 `docknest.rb`（仓库内同步维护于 [`packaging/homebrew/Casks/docknest.rb`](./packaging/homebrew/Casks/docknest.rb)）：

```bash
brew install --cask https://github.com/Yueyuyu/DockNest/releases/latest/download/docknest.rb
```

### 方式三：本地源码一键编译

无需下载十几 GB 的 Xcode，只需 macOS 自带的 **Command Line Tools**（`xcode-select --install`）：

```bash
git clone https://github.com/Yueyuyu/DockNest.git
cd DockNest
chmod +x scripts/*.sh

#（推荐）一次性创建本地固定开发签名证书，之后重编译不会丢失辅助功能权限：
./scripts/setup_dev_cert.sh

#（可选）运行零依赖自动化回归校验
./scripts/verify.sh

# 编译生成 DockNest.app
./scripts/build_app.sh

# 如已运行旧版先正常退出（触发 SIGTERM 自动恢复原生程序坞），再先删后拷（避免 cp -R 嵌套成 DockNest.app/DockNest.app）
pkill -TERM -x DockNest 2>/dev/null || true
sleep 1
rm -rf /Applications/DockNest.app
cp -R dist/DockNest.app /Applications/DockNest.app

#（可选）打包双架构 Universal 通用安装包 DMG
DOCKNEST_UNIVERSAL=1 ./scripts/build_dmg.sh

# 启动 DockNest
open /Applications/DockNest.app
```

---

## 权限说明与安全兜底

- **辅助功能权限** 用于在本机读取原生程序坞的 `AXStatusLabel` 和判断全屏状态。在窗口预览中主动选择操作时，还会尝试提升、最小化或关闭指定窗口。目标无法唯一确认时，关闭与最小化不可用。
- **自动化权限（可选，仅首次询问一次）**：用于通过 `System Events` 实现零重启平滑切换原生程序坞；若拒绝会自动回退到 `CFPreferences` + 重启 Dock 模式。
- **屏幕录制权限（可选，默认关闭）**：仅当你主动在设置中开启「悬停窗口缩略图预览」后才会使用；未授权时自动降级为窗口标题卡片，绝不强求。
- **原生程序坞恢复**保留系统的 `persistent-apps` 图标列表。接管前会备份 `autohide` 和 `autohide-delay`。点击「恢复系统原生程序坞」或正常退出时会还原并回读校验。校验失败会保留备份，便于重试。
- **极端情况一键兜底命令**（如强制断电/强杀进程未还原）：
  ```bash
  defaults write com.apple.dock autohide -bool false && defaults delete com.apple.dock autohide-delay 2>/dev/null; killall Dock
  ```

---

## 开源协议

[MIT](./LICENSE)
