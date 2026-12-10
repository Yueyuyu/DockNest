<p align="center">
  <img src="./docs/logo.png" width="112" height="112" alt="DockNest 坞巢 Logo" />
</p>

<h1 align="center">DockNest（坞巢）</h1>

<p align="center">
  <strong>原生 Liquid Glass 风格 macOS 替代程序坞 —— 真正把运行中的应用收进带实时红点的文件夹。</strong><br/>
  纯 Swift &amp; SwiftUI · 单进程零冗余 · 双弹窗样式 · 120fps 物理拖动排序 · 无需安装 Xcode 即可编译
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
| 点击文件夹后的弹窗形态 | 固定列表/网格 | **自适应宫格（2×2～4×N）与横向胶囊自由切换** |
| 弹窗与程序坞独立背景色调/透明度 | 不支持 | **支持 —— 6 色调（含跟随系统）+ 15%～100% 独立透明度** |
| 接管安全性与防重叠 | — | **先试运行再接管，四层防重叠护栏，退出自动原样还原** |

---

## 效果示例

### 双弹窗样式 × 6 种独立玻璃色调

每个文件夹可单独切换 **自适应宫格**（1～4 个自动 `2×2` 对称满格、5～9 个 `3×3`、10+ 个 `4×N` 独立滚动）或 **极简横向胶囊**（1～6 个单行紧贴程序坞、零冗余标题、最短鼠标移动距离）；弹窗背景色与透明度与底部程序坞完全解耦，盖在白底黑字窗口上依然清晰不透底。

<p align="center">
  <img src="./docs/zh/showcase-popovers.jpg" width="100%" alt="DockNest 双弹窗样式与独立玻璃色调对比" />
</p>

### Liquid Glass 工作台与独立外观设置

在一个通透工作台里完成全部配置：自定义 2×2 实时封面或极简图标、6 种封面玻璃主题、实时预览与模拟红点测试，以及独立调节**底部程序坞外观**（`5%～100%` 透明度、`32px～68px` 图标、`0px～16px` 间距）和**文件夹弹窗外观**（`15%～100%` 透明度 + 6 种独立色调），内置 **中 / 英 / 日 / 韩** 四语一键切换。

<p align="center">
  <img src="./docs/zh/showcase-studio.jpg" width="100%" alt="DockNest 液态玻璃工作台与独立外观设置界面" />
</p>

---

## 核心亮点

- **真正折叠运行中的应用**：收进文件夹的软件，无论是否正在运行，主程序坞上彻底不再重复占格。
- **2×2 实时缩略图 + 后台红点引擎**：不用点开文件夹，看 2×2 缩略图哪一格亮起红点就能分辨是谁来了消息；AX 红点轮询运行在独立后台串行队列，遇到系统暂时不可读时自动保留最近一次有效未读数，既不丢红点也不误跳动。
- **双弹窗样式 + 一体成型指向角**：支持「自适应宫格」与「横向胶囊」一键切换，底部小尖角自动瞄准所点文件夹图标，大文件夹支持中间独立滚动。
- **120fps 物理拖动排序**：彻底告别系统拖放鬼影，支持文件夹与常驻应用在程序坞上自由混排、全内存图标缓存与零闪烁玻璃背景。
- **四层防重叠 & 回读校验无损还原**：接管使用 `1000` 秒隐藏延迟杜绝底部悬停顶出原生 Dock，结合 `visibleFrame` 几何护栏与实时 `autohide` 校对杜绝重叠；恢复时写入并回读验证原始键存在性与完整浮点延迟，退出应用自动 100% 恢复原生程序坞。
- **配置容错 & 深度应用扫描**：未知枚举字段按字段安全回退不丢分类，损坏的 `config.json` 原件只读保护并支持一键备份恢复；应用扫描支持递归子目录（如 `/System/Applications/Utilities/终端`），遇到 `.app` 即停止向下遍历。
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

#（可选）运行零依赖自动化回归校验
./scripts/verify.sh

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

---

## 权限说明与安全兜底

- **辅助功能权限（只读）**：仅用于在本机读取 `com.apple.dock` 的 `AXStatusLabel` 未读红点数（系统原生 Dock 开启自动隐藏后依然实时可读）。
- **绝不删改你的原生程序坞图标**：接管模式仅开启系统自带的 `autohide`，恢复时通过写入回读校验确保还原成功，点击「恢复系统原生程序坞」或退出 `DockNest` 时会自动 100% 还原你原本的设置。
- **极端情况一键兜底命令**（如强制断电/强杀进程未还原）：
  ```bash
  defaults write com.apple.dock autohide -bool false && defaults delete com.apple.dock autohide-delay 2>/dev/null; killall Dock
  ```

---

## 开源协议

[MIT](./LICENSE)
