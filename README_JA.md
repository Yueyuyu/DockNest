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

**スマート格子** はアプリ数に応じて 1〜4 列で表示します。5 件なら `3×2` です。**横カプセル** は 1 行に最大 6 件を表示します。高さを超えた場合はスクロールできます。Dock（5%〜100%）とポップオーバー（15%〜100%）の背景色と不透明度は個別に設定できます。

<p align="center">
  <img src="./docs/ja/showcase-popovers.jpg" width="100%" alt="DockNest ポップオーバースタイル比較" />
</p>

### Liquid Glass Studio と独立外観カスタマイズ

<p align="center">
  <img src="./docs/ja/showcase-studio.jpg" width="100%" alt="DockNest Studio 外観カスタマイズ画面" />
</p>

---

## 主な特徴

> **v0.6.0 新機能**：`⌥M` で未読アプリを順に切り替え、長押しで一覧を表示します。`⌥⇧Space` で検索、一時保管、配置の保存と取り消しができます。サブディスプレイにプロファイルを割り当てられます。対象を特定できない場合、ウインドウを閉じる操作と最小化は無効になります。[詳細と検証範囲（中国語）](docs/workspace.md)
>
> カバーの色は色名とチェックマークで確認できます。サムネイルには先頭の 4 件を表示します。下のプレビューをクリックすると実際のポップオーバーが開きます。移動したアプリはバンドル ID で検索します。見つからない場合は Studio でアプリを右クリックし、「アプリを再選択…」を選びます。履歴に残るのは正常に開いたアプリだけです。

- **起動中アプリを完全統合＆iOS 風ドラッグ統合**：フォルダに入れたチャットアプリ（LINE / Slack / Discord / メッセージ等）は起動中でもメイン Dock に重複表示されず **1 枠** に収約。ドラッグ長押し統合・ポップオーバーからの戻し・ファイルドラッグ＆ドロップにも対応。
- **2×2 ライブ未読＋グローバルショートカット（`⌥M` / `⌥F` / `⌥S`）＆メニューバー入口**：`⌥M` で最新未読アプリへ即ジャンプ＆巡回、`⌥F` で代表フォルダを一発開閉、`⌥S` で Studio を即時表示/非表示。任意のメニューバー常駐アイコンからもプロファイル切替や原生 Dock 復元が可能です。
- **4 方向 Studio テーマ・統一バッジ管理＆自由カラーピッカー（WCAG 自動コントラスト）**：Studio は「システム / ライト / ダーク / Dock 連動」の 4 モードと 4 タブ 1 画面設定を採用。「**バッジと通知**」タブでアプリごとのバッジ表示・バウンス・`⌥M` 対象を一括管理でき、Dock / メニューバー / ウインドウタイトルのマルチ検出、Dock 再起動前プロセスの再起動同期、各アプリの macOS 通知設定ページへのワンクリック遷移に対応。Dock とポップオーバー双方の自由カラー選択時に WCAG 輝度判定と赤バッジ色衝突ガードを自動適用します。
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
