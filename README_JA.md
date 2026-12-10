<p align="center">
  <img src="./docs/logo.png" width="112" height="112" alt="DockNest Logo" />
</p>

<h1 align="center">DockNest</h1>

<p align="center">
  <strong>起動中のアプリも未読バッジ付きフォルダに完全収納できる、Liquid Glass 製 macOS 代替 Dock。</strong><br/>
  Pure Swift &amp; SwiftUI · シングルプロセス · 2 種類のポップオーバー · 120fps ドラッグ並び替え · Xcode 不要でビルド可能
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

- **起動中アプリを本当にフォルダへ統合**：フォルダに入れたチャットアプリ（LINE / Slack / Discord / WeChat など）は起動中でもメイン Dock に重複表示されず、**1 枠だけ**に収まります。
- **2×2 ライブサムネイル＋バックグラウンド未読同期**：フォルダを開かずにどのアプリに新着があるか一目で把握。AX 取得はバックグラウンド直列キューで実行され、一時的な読み取り失敗時も未読数を保持します。
- **120fps 物理ドラッグ並び替え**：フォルダとアプリを Dock 上で自由に混在ドラッグ可能。アイコンの完全キャッシュと背景分離によりチラつきゼロ。
- **4 層オーバーラップ防止＆検証付き完全復元**：プレビュー開始、`1000s` 自動非表示遅延、`visibleFrame` 保護、終了時の書き込み＋読み戻し検証で純正 Dock を安全に復元します。
- **設定耐障害＆サブディレクトリ探索**：未知フィールドは安全にフォールバックし破損ファイルも保護。`/System/Applications/Utilities/Terminal.app` なども自動検出します。
- **4 言語ネイティブ対応**：**日本語 / English / 简体中文 / 한국어** をアプリ内で即座に切替。

## ダウンロード＆ビルド

- **[GitHub Releases](https://github.com/Yueyuyu/DockNest/releases/latest)** から最新の `.dmg` をダウンロードし、旧版が起動中なら先に終了してから Finder で `/Applications` へドラッグし **「置き換える」** を選択してください。初回起動前に `xattr -cr /Applications/DockNest.app` を実行してください。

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
