<p align="center">
  <img src="./docs/logo.png" width="120" height="120" alt="DockNest Logo" />
</p>

<h1 align="center">DockNest</h1>

<p align="center">
  <strong>실행 중인 앱까지 실시간 미확인 배지 폴더로 완벽히 합쳐주는 Liquid Glass macOS 대체 Dock.</strong><br/>
  Pure Swift &amp; SwiftUI · 단일 프로세스 · 120fps 드래그 정렬 · Xcode 없이 즉시 빌드
</p>

<p align="center">
  <a href="./README.md">English</a> · <a href="./README_ZH.md">简体中文</a> · <a href="./README_JA.md">日本語</a> · <strong>한국어</strong>
</p>

---

## 주요 기능

- **실행 중인 앱 완벽 통합**：폴더에 넣은 메신저 앱(KakaoTalk, Slack, Discord, Telegram, WeChat 등)은 실행 중에도 Dock에 중복 표시되지 않고 **단 1칸**만 차지합니다.
- **2×2 실시간 썸네일 & 앱별 빨간 점 표시**：폴더를 열지 않고도 어느 앱에 새 메시지가 왔는지 즉시 확인하고 총 미확인 수를 한눈에 볼 수 있습니다.
- **120fps 물리 드래그 순서 변경**：폴더와 일반 앱을 Dock 위에서 자유롭게 드래그해 정렬할 수 있으며, 아이콘 캐싱과 배경 분리로 깜빡임이 없습니다.
- **안전 미리보기 & 100% 원복 보장**：먼저 기본 Dock 위에서 안전하게 미리본 뒤 원클릭으로 전환하며, 종료 시 기본 Dock을 자동으로 원상 복구합니다.
- **세밀한 Liquid Glass 커스터마이징**：6가지 글래스 배경 톤, **5%–100% 불투명도**, **32px–68px 아이콘 크기**, **0px–16px 간격** (기본 `0px`로 macOS 기본 Dock 간격 구현), 2×2 / 심볼 커버 및 초기화 지원.
- **4개 국어 기본 내장**：앱 내에서 **한국어 / English / 简体中文 / 日本語** 즉시 전환.

## 다운로드 및 빌드

- **[GitHub Releases](https://github.com/Yueyuyu/DockNest/releases/latest)** 에서 최신 `.dmg`를 다운로드한 뒤, 기존 버전이 실행 중이면 먼저 종료하고 Finder에서 `/Applications`로 드래그해 **「대치」** 를 선택하세요. 첫 실행 전 `xattr -cr /Applications/DockNest.app` 을 실행하세요.

소스에서 직접 빌드하는 경우:

```bash
git clone https://github.com/Yueyuyu/DockNest.git
cd DockNest
chmod +x scripts/*.sh

# (권장) 로컬 코드 서명 인증서 1회 생성 (재빌드 시에도 손쉬운 사용 권한 유지)
./scripts/setup_dev_cert.sh

./scripts/build_app.sh
pkill -TERM -x DockNest 2>/dev/null || true
sleep 1
rm -rf /Applications/DockNest.app
cp -R dist/DockNest.app /Applications/DockNest.app
open /Applications/DockNest.app
```

> 비정상 종료 시 기본 Dock 즉시 복구 명령어：
> ```bash
> defaults write com.apple.dock autohide -bool false && defaults delete com.apple.dock autohide-delay 2>/dev/null; killall Dock
> ```

## 라이선스

[MIT](./LICENSE)
