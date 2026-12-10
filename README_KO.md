<p align="center">
  <img src="./docs/logo.png" width="112" height="112" alt="DockNest Logo" />
</p>

<h1 align="center">DockNest</h1>

<p align="center">
  <strong>실행 중인 앱까지 실시간 미확인 배지 폴더로 완벽히 합쳐주는 Liquid Glass macOS 대체 Dock.</strong><br/>
  Pure Swift &amp; SwiftUI · 단일 프로세스 · 2가지 팝오버 스타일 · 120fps 드래그 정렬 · Xcode 없이 즉시 빌드
</p>

<p align="center">
  <a href="./README.md">English</a> · <a href="./README_ZH.md">简体中文</a> · <a href="./README_JA.md">日本語</a> · <strong>한국어</strong>
</p>

<p align="center">
  <img src="./docs/ko/showcase-hero.jpg" width="100%" alt="DockNest 메인 화면 미리보기" />
</p>

---

## 화면 미리보기

### 2가지 팝오버 스타일 × 6가지 독립 글래스 테마

폴더마다 **스마트 그리드**(`1–4`개 `2×2`, `5–9`개 `3×3`, `10`개 이상 스크롤 `4×N`)와 **가로 캡슐**(`1–6`개 단일 행 초컴팩트 배치)을 선택할 수 있으며, 팝오버 색상과 불투명도(`15%–100%`)를 Dock 바와 독립적으로 설정해 밝은 창 위에서도 또렷하게 보입니다.

<p align="center">
  <img src="./docs/ko/showcase-popovers.jpg" width="100%" alt="DockNest 팝오버 스타일 비교" />
</p>

### Liquid Glass Studio 및 독립 외관 설정

<p align="center">
  <img src="./docs/ko/showcase-studio.jpg" width="100%" alt="DockNest Studio 외관 설정 화면" />
</p>

---

## 주요 기능

- **실행 중인 앱 완벽 통합**：폴더에 넣은 메신저 앱(KakaoTalk, Slack, Discord, Telegram, WeChat 등)은 실행 중에도 Dock에 중복 표시되지 않고 **단 1칸**만 차지합니다.
- **2×2 실시간 썸네일 & 백그라운드 배지 엔진**：폴더를 열지 않고도 어느 앱에 새 메시지가 왔는지 즉시 확인하며, 일시적인 AX 읽기 실패 시에도 기존 미확인 수를 유지합니다.
- **120fps 물리 드래그 순서 변경**：폴더와 일반 앱을 Dock 위에서 자유롭게 드래그해 정렬할 수 있으며, 아이콘 캐싱과 배경 분리로 깜빡임이 없습니다.
- **4중 겹침 방지 & 검증된 원복 보장**：안전 미리보기 시작, `1000s` 자동 숨김 지연, `visibleFrame` 겹침 방지 가드 및 종료 시 읽기 검증 복원을 지원합니다.
- **복원력 있는 설정 & 하위 폴더 앱 탐색**：알 수 없는 설정값은 안전하게 폴백하고 손상된 설정 파일은 원본을 보존합니다. `/System/Applications/Utilities/Terminal.app` 등 유틸리티 앱도 자동 검색합니다.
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

# (선택) 회귀 검증 스위트 실행
./scripts/verify.sh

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
