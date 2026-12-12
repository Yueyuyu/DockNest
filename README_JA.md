<p align="center">
  <img src="./docs/logo.png" width="112" height="112" alt="DockNest Logo" />
</p>

<h1 align="center">DockNest</h1>

<p align="center">
  <strong>起動中のアプリも未読バッジ付きフォルダに完全収納できる、Liquid Glass 製 macOS 代替 Dock。</strong><br/>
  Pure Swift &amp; SwiftUI · シングルプロセス · 2 種類のポップオーバー · ドラッグで並べ替え · Xcode 不要でビルド可能
</p>

<p align="center">
  <a href="./README.md">English</a> · <a href="./README_ZH.md">简体中文</a> · <strong>日本語</strong> · <a href="./README_KO.md">한국어</a>
</p>

<p align="center">
  <img src="./docs/ja/showcase-hero.jpg" width="100%" alt="DockNest ヒーロープレビュー" />
</p>

---

## プレビュー

### 2 つのポップオーバースタイル × 6 種の独立ガラステーマ

フォルダごとに **スマート格子**（1〜4 件は `2×2`、5〜9 件は `3×3`、10 件以上はスクロール可能な `4×N`）と **横カプセル**（1〜6 件を 1 行コンパクト表示）を切替可能。ポップオーバーの色調・不透明度（15%〜100%）は Dock バーから独立しているため、白いウィンドウ上でも文字が透けずくっきり読めます。

<p align="center">
  <img src="./docs/ja/showcase-popovers.jpg" width="100%" alt="DockNest ポップオーバースタイル比較" />
</p>

### Liquid Glass Studio と独立外観カスタマイズ

<p align="center">
  <img src="./docs/ja/showcase-studio.jpg" width="100%" alt="DockNest Studio 外観カスタマイズ画面" />
</p>

---

## 主な特徴

> **開発中・未リリース**　`⌥M` で未読アプリを順に切り替え、長押しで一覧を表示します。`⌥⇧Space` で検索、一時保管、配置の保存と取り消しができます。サブディスプレイにプロファイルを割り当てられます。対象を特定できない場合、ウインドウを閉じる操作と最小化は無効になります。[詳細と検証範囲（中国語）](docs/workspace.md)

- **起動中アプリを完全統合＆iOS 風ドラッグ統合**：フォルダに入れたチャットアプリ（LINE / Slack / Discord / メッセージ等）は起動中でもメイン Dock に重複表示されず **1 枠** に収約。ドラッグ長押し統合・ポップオーバーからの戻し・ファイルドラッグ＆ドロップにも対応。
- **2×2 ライブ未読＋グローバルショートカット（`⌥M` / `⌥F` / `⌥S`）＆メニューバー入口**：`⌥M` で最新未読アプリへ即ジャンプ＆巡回、`⌥F` で代表フォルダを一発開閉、`⌥S` で Studio を即時表示/非表示。任意のメニューバー常駐アイコンからもプロファイル切替や原生 Dock 復元が可能です。
- **4 方向 Studio テーマ＆自由カラーピッカー（WCAG 自動コントラスト）**：Studio は「システム / ライト / ダーク / Dock 連動」の 4 モードに対応し、3 タブ 1 画面設定を採用。Dock とポップオーバー双方の自由カラー選択時に WCAG 輝度判定と赤バッジ色衝突ガードを自動適用します。
- **再起動ゼロ切替・フルスクリーン自動非表示・マルチディスプレイ**：公式 `System Events` で `killall Dock` なしに滑らか切替（周囲透明域クリック透過付き）。全画面時の自動退避・マウス追従マルチディスプレイ・フォーカスプロファイル・任意オンの `ScreenCaptureKit` ウインドウプレビュー・ログイン項目限定のサイレント起動・設定 JSON バックアップ・SHA-256 検証付きアップデート確認を搭載。
- **Universal（Apple Silicon + Intel）＆ 4 言語対応**：**日本語 / English / 简体中文 / 한국어** をアプリ内で即座に切替。

## ダウンロード＆ビルド

- **[GitHub Releases](https://github.com/Yueyuyu/DockNest/releases/latest)** から Universal 版 `.dmg`（Apple Silicon / Intel 両対応）をダウンロードするか、Homebrew Cask でインストールできます：
  ```bash
  brew install --cask https://github.com/Yueyuyu/DockNest/releases/latest/download/docknest.rb
  ```
- 初回起動前に必要に応じて `xattr -cr /Applications/DockNest.app` を実行してください。

ソースからビルドする場合：

```bash
git clone https://github.com/Yueyuyu/DockNest.git
cd DockNest
chmod +x scripts/*.sh

#（推奨）ローカル署名証明書を一度だけ作成（再ビルド後もアクセシビリティ権限を維持）
./scripts/setup_dev_cert.sh

#（任意）回帰チェックを実行
./scripts/verify.sh

./scripts/build_app.sh
pkill -TERM -x DockNest 2>/dev/null || true
sleep 1
rm -rf /Applications/DockNest.app
cp -R dist/DockNest.app /Applications/DockNest.app
open /Applications/DockNest.app
```

> 万一強制終了などで純正 Dock が隠れたままになった場合：
> ```bash
> defaults write com.apple.dock autohide -bool false && defaults delete com.apple.dock autohide-delay 2>/dev/null; killall Dock
> ```

## ライセンス

[MIT](./LICENSE)
