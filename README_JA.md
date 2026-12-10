<p align="center">
  <img src="./docs/logo.png" width="120" height="120" alt="DockNest Logo" />
</p>

<h1 align="center">DockNest</h1>

<p align="center">
  <strong>起動中のアプリも未読バッジ付きフォルダに完全収納できる、Liquid Glass 製 macOS 代替 Dock。</strong><br/>
  Pure Swift &amp; SwiftUI · シングルプロセス · 120fps ドラッグ並び替え · Xcode 不要でビルド可能
</p>

<p align="center">
  <a href="./README.md">English</a> · <a href="./README_ZH.md">简体中文</a> · <strong>日本語</strong> · <a href="./README_KO.md">한국어</a>
</p>

---

## 主な特徴

- **起動中アプリを本当にフォルダへ統合**：フォルダに入れたチャットアプリ（LINE / Slack / Discord / WeChat など）は起動中でもメイン Dock に重複表示されず、**1 枠だけ**に収まります。
- **2×2 ライブサムネイル＋個別赤ドット表示**：フォルダを開かずにどのアプリに新着があるか一目で把握でき、合計未読数も自動集計されます。
- **120fps 物理ドラッグ並び替え**：フォルダとアプリを Dock 上で自由に混在ドラッグ可能。アイコンの完全メモリキャッシュと背景分離によりチラつきゼロ。
- **安全プレビュー＆完全復元**：最初は純正 Dock の上にプレビュー表示し、確認後にワンクリックで置換。終了時には純正 Dock へ自動復元されます。
- **自在な Liquid Glass カスタマイズ**：6 種類のガラス色調、**5%〜100% 不透明度**、**32px〜68px アイコンサイズ**、**0px〜16px 間隔**（標準 `0px` で純正 Dock と同等の密度）、カバー切替＆リセット機能。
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
