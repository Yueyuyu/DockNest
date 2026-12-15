<p align="center">
  <img src="./docs/logo.png" width="112" height="112" alt="DockNest Logo" />
</p>

<h1 align="center">DockNest</h1>

<p align="center">
  <strong>실행 중인 앱까지 실시간 미확인 배지 폴더로 완벽히 합쳐주는 Liquid Glass macOS 대체 Dock.</strong><br/>
  Pure Swift &amp; SwiftUI · 단일 프로세스 · 2가지 팝오버 스타일 · 드래그 정렬 · Xcode 없이 즉시 빌드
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

**스마트 그리드**는 앱 수에 따라 1~4열로 배치합니다. 앱이 5개면 `3×2`입니다. **가로 캡슐**은 한 줄에 최대 6개를 표시합니다. 높이를 넘으면 스크롤할 수 있습니다. Dock(5%~100%)과 팝오버(15%~100%)의 배경색과 불투명도는 따로 설정합니다.

<p align="center">
  <img src="./docs/ko/showcase-popovers.jpg" width="100%" alt="DockNest 팝오버 스타일 비교" />
</p>

### Liquid Glass Studio 및 독립 외관 설정

<p align="center">
  <img src="./docs/ko/showcase-studio.jpg" width="100%" alt="DockNest Studio 외관 설정 화면" />
</p>

---

## 주요 기능

> **v0.6.0 신규 기능**：`⌥M` 키를 짧게 누르면 읽지 않은 앱을 순환하고 길게 누르면 목록이 열립니다. `⌥⇧Space` 키로 검색, 임시 보관, 배치 저장 및 실행 취소 기능을 이용할 수 있습니다. 보조 디스플레이에 프로필을 지정할 수 있습니다. 대상 창을 특정할 수 없으면 닫기와 최소화가 비활성화됩니다. [사용 및 검증 범위 안내(중국어)](docs/workspace.md)
>
> 선택한 커버 색상은 이름과 체크 표시로 확인합니다. 썸네일에는 처음 4개 앱이 표시됩니다. 아래 미리보기를 클릭하면 실제 팝오버가 열립니다. 이동한 앱은 번들 ID로 찾습니다. 찾지 못하면 Studio에서 앱을 오른쪽 클릭하고 ‘앱 다시 선택…’을 선택하세요. 정상적으로 열린 앱만 최근 목록에 남습니다.

- **실행 중인 앱 완벽 통합 & iOS 스타일 드래그 병합**：폴더에 넣은 메신저(카카오톡, Slack, Discord, 텔레그램 등)는 실행 중에도 Dock에 중복 표시되지 않고 **단 1칸**만 차지합니다. 드래그 유지로 폴더 병합/생성, 팝오버 밖으로 꺼내기, 파일 드래그 열기/휴지통 이동까지 지원합니다.
- **2×2 실시간 배지 & 전역 단축키(`⌥M` / `⌥F` / `⌥S`) 및 메뉴 막대 진입점**：`⌥M`으로 최신 미확인 앱으로 즉시 이동·순환하고, `⌥F`로 대표 폴더를, `⌥S`로 Studio를 바로 여닫습니다. 선택형 상단 메뉴 막대 아이콘에서도 집중 프로필 전환과 기본 Dock 복원이 가능합니다.
- **4방향 Studio 테마 · 통합 배지 관리 & 자유 색상 피커(WCAG 자동 대비)**：Studio는 시스템/라이트/다크/Dock 연동 4모드와 4탭 단일 화면 설정을 제공합니다. **배지 및 알림** 탭에서 앱별 배지 표시·바운스·`⌥M` 이동 포함 여부를 일괄 제어하고, Dock/메뉴 막대/창 제목 다중 감지, Dock 재시작 이전 프로세스 재실행 동기화 및 각 앱의 macOS 알림 설정 바로가기를 지원합니다. Dock·팝오버 자유 색상 선택 시 WCAG 밝기 대비 조정과 빨간 배지 색상 충돌 자동 회피를 적용합니다.
- **재시작 없는 전환 · 전체 화면 자동 숨김 · 다중 디스플레이**：공식 `System Events`로 `killall Dock` 버벅임 없이 전환하며 투명 여백 클릭 투과를 지원합니다. 전체 화면 자동 숨김, 마우스 추적 멀티 모니터, 집중 프로필(Focus Profiles), 선택형 `ScreenCaptureKit` 창 미리보기(기본 꺼짐), 로그인 항목 전용 조용한 시작, 설정 JSON 백업/복원 및 SHA-256 검증 업데이트 확인을 제공합니다.
- **Universal(Apple Silicon + Intel) & 4개 국어 지원**：**한국어 / English / 简体中文 / 日本語** 즉시 전환.

## 다운로드 및 빌드

- **[GitHub Releases](https://github.com/Yueyuyu/DockNest/releases/latest)** 에서 Universal `.dmg`(Apple Silicon · Intel 겸용)를 다운로드하거나 Homebrew Cask로 설치할 수 있습니다：
  ```bash
  brew install --cask https://github.com/Yueyuyu/DockNest/releases/latest/download/docknest.rb
  ```
- 첫 실행 전 필요 시 `xattr -cr /Applications/DockNest.app` 을 실행하세요.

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
