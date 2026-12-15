import Foundation

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system = "system"
    case zh = "zh"
    case en = "en"
    case ja = "ja"
    case ko = "ko"

    var id: String { rawValue }

    var nativeLabel: String {
        switch self {
        case .system: return "Auto"
        case .zh: return "中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }

    var resolved: ResolvedLanguage {
        switch self {
        case .zh: return .zh
        case .en: return .en
        case .ja: return .ja
        case .ko: return .ko
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            if preferred.hasPrefix("zh") { return .zh }
            if preferred.hasPrefix("ja") { return .ja }
            if preferred.hasPrefix("ko") { return .ko }
            return .en
        }
    }
}

enum ResolvedLanguage {
    case zh, en, ja, ko
}

struct L10n {
    let lang: ResolvedLanguage

    init(_ appLang: AppLanguage) {
        self.lang = appLang.resolved
    }

    func pick(_ zh: String, _ en: String, _ ja: String, _ ko: String) -> String {
        switch lang {
        case .zh: return zh
        case .en: return en
        case .ja: return ja
        case .ko: return ko
        }
    }

    var locateApp: String { pick("重新选择应用…", "Locate app…", "アプリを再選択…", "앱 다시 선택…") }
    func launchFailed(_ name: String, missing: Bool) -> String {
        if missing {
            return pick("找不到「\(name)」，请重新选择应用", "Can’t find \(name). Select the app again.",
                        "\(name) が見つかりません。アプリを再選択してください", "\(name) 앱을 찾을 수 없습니다. 다시 선택하세요")
        }
        return pick("打开「\(name)」失败，请重试", "Couldn’t open \(name). Try again.",
                    "\(name) で開けません。もう一度お試しください", "\(name) 앱으로 열 수 없습니다. 다시 시도하세요")
    }

    // Brand & General
    var appDisplayName: String { pick("DockNest 坞巢", "DockNest", "DockNest", "DockNest") }
    var welcomeTitle: String { pick("欢迎使用 DockNest 坞巢", "Welcome to DockNest", "DockNest へようこそ", "DockNest에 오신 것을 환영합니다") }
    var welcomeSubtitle: String {
        pick(
            "把任意 macOS 应用收纳进通透的程序坞文件夹，实时聚合未读红点。",
            "Group any macOS apps into liquid-glass Dock folders with live aggregated unread badges.",
            "macOS アプリをガラス風 Dock フォルダに整理し、未読バッジをリアルタイム集約します。",
            "원하는 macOS 앱을 리퀴드 글래스 Dock 폴더로 정리하고 읽지 않은 배지를 실시간으로 모아보세요."
        )
    }

    // Default Folder Names
    var defaultMessagingFolder: String { pick("通讯软件", "Messaging", "メッセージ", "메신저") }
    var presetDevFolder: String { pick("开发工具", "Dev Tools", "開発ツール", "개발 도구") }
    var presetAIFolder: String { pick("AI 助手", "AI Studio", "AI アシスタント", "AI 도구") }
    var presetWorkFolder: String { pick("效率办公", "Productivity", "仕事効率化", "생산성") }
    var presetCommonFolder: String { pick("常用应用", "Favorites", "よく使うアプリ", "즐겨찾기") }

    // Categories
    func category(_ cat: AppCategoryFilter) -> String {
        switch cat {
        case .all: return pick("全部", "All", "すべて", "전체")
        case .messaging: return pick("通讯", "Chat", "チャット", "메신저")
        case .developer: return pick("开发", "Dev", "開発", "개발")
        case .ai: return "AI"
        case .productivity: return pick("办公", "Work", "仕事", "업무")
        }
    }

    // Cover Styles & Themes
    func coverStyle(_ style: FolderCoverStyle) -> String {
        switch style {
        case .grid2x2: return pick("2×2 缩略图", "2×2 Grid", "2×2 グリッド", "2×2 그리드")
        case .symbol: return pick("极简图标", "Symbol", "シンボル", "심볼")
        }
    }

    var coverColor: String { pick("封面底色", "Cover color", "カバーの色", "커버 색상") }
    var runningLabel: String { pick("运行中", "Running", "実行中", "실행 중") }
    var reorderHint: String { pick("拖动排序", "Drag to reorder", "ドラッグで並べ替え", "드래그하여 정렬") }
    var coverHint: String { pick("拖动排序，前 4 个显示在封面", "Drag to reorder · First 4 on cover", "ドラッグで並べ替え、先頭 4 件がカバーに", "드래그하여 정렬 · 처음 4개는 커버에 표시") }

    func glassTheme(_ theme: FolderGlassTheme) -> String {
        switch theme {
        case .frost: return pick("冰晶琉璃", "Crystal Frost", "クリスタル", "크리스탈 프로스트")
        case .slate: return pick("深空玻璃", "Deep Slate", "スレート", "딥 슬레이트")
        case .ocean: return pick("青蓝微光", "Ocean Mist", "オーシャン", "오션 미스트")
        case .obsidian: return pick("极客曜石", "Obsidian", "オブシディアン", "옵시디언")
        case .violet: return pick("紫罗兰雾", "Violet Glow", "バイオレット", "바이올렛")
        case .emerald: return pick("森系翡翠", "Emerald", "エメラルド", "에메랄드")
        }
    }

    // Accessibility & Status
    var accessGranted: String { pick("红点权限已连接", "Badges Connected", "権限接続済み", "배지 권한 연결됨") }
    var accessMissing: String { pick("需开启辅助功能权限读取实时红点", "Enable Accessibility to sync live badges", "バッジ取得にはアクセシビリティ権限が必要です", "실시간 배지를 읽으려면 손쉬운 사용 권한이 필요합니다") }
    var accessUpdateHint: String { pick("若重编译或更新后未生效，请在系统设置中点「-」删旧条目后重加。", "After rebuilding, remove the old entry with '-' and re-add DockNest.", "更新後に反映されない場合は「-」で古い項目を削除して再追加してください。", "업데이트 후 반영되지 않으면 '-'로 기존 항목을 삭제 후 다시 추가하세요.") }
    var openSettings: String { pick("去开启", "Enable", "設定を開く", "권한 열기") }

    // Studio Controls
    var folderNamePlaceholder: String { pick("文件夹名称", "Folder Name", "フォルダ名", "폴더 이름") }
    var newFolder: String { pick("新建文件夹", "New Folder", "新規フォルダ", "새 폴더") }
    var deleteFolder: String { pick("删除分类", "Delete", "削除", "삭제") }
    var putOnDock: String { pick("放到程序坞", "Add to Dock", "Dock に追加", "Dock에 추가") }
    var updateOnDock: String { pick("更新程序坞图标", "Update Dock Icon", "Dock アイコン更新", "Dock 아이콘 업데이트") }
    var removeFromDock: String { pick("移出程序坞", "Remove from Dock", "Dock から削除", "Dock에서 제거") }
    var unpinApps: String { pick("取消原应用常驻", "Unpin Source Apps", "元アプリの固定解除", "원본 앱 Dock 고정 해제") }
    var previewPopover: String { pick("预览弹窗", "Preview", "プレビュー", "미리보기") }
    var previewPopoverTooltip: String {
        pick("在底部程序坞上方弹出该文件夹预览", "Preview this folder popover above the Dock", "Dock 上にこのフォルダのポップオーバーを表示", "Dock 위에 이 폴더의 팝오버 미리보기")
    }
    var simulateMsg: String { pick("模拟红点", "Test Badge", "通知テスト", "배지 테스트") }
    var simulateMsgTooltip: String {
        pick("随机给一个应用加未读红点，测试封面和跳动效果", "Add a test unread badge to preview cover dots & bounce", "テスト未読バッジを付けてカバー赤点とバウンスを確認", "테스트 미확인 배지를 추가해 커버 점과 바운스를 확인")
    }
    var reorderAppsTooltip: String {
        pick("编辑顺序或移除文件夹内应用", "Reorder or remove apps in this folder", "アプリの並び替え・削除", "폴더 내 앱 순서 변경 또는 제거")
    }
    var addApp: String { pick("添加应用", "Add Apps", "アプリ追加", "앱 추가") }
    var doneAdding: String { pick("完成添加", "Done", "完了", "완료") }
    var searchAppsPlaceholder: String { pick("搜索中 / 英文应用名...", "Search installed apps...", "アプリ名で検索...", "설치된 앱 검색...") }
    var bounceToggle: String { pick("新消息跳动提醒", "Bounce on unread", "新着時にバウンス", "새 메시지 시 Dock 바운스") }
    var launchAtLogin: String { pick("开机自启", "Launch at Login", "ログイン時起動", "로그인 시 시작") }
    var autoUnpinToggle: String { pick("添加时自动取消原 Dock 固定", "Auto-unpin added apps", "追加時に元固定を解除", "추가 시 원본 Dock 고정 해제") }
    func restoreUnpinned(_ count: Int) -> String {
        pick("恢复已取消的 \(count) 个 Dock 图标", "Restore \(count) Unpinned", "解除した \(count) 件を復元", "해제한 \(count)개 복원")
    }
    func appsSectionTitle(_ count: Int) -> String {
        pick("\(count) 个应用", count == 1 ? "1 app" : "\(count) apps", "\(count) 個のアプリ", "앱 \(count)개")
    }
    var columns3: String { pick("3 列", "3 Col", "3 列", "3열") }
    var columns4: String { pick("4 列", "4 Col", "4 列", "4열") }
    var popoverStyleLabel: String { pick("弹窗样式", "Popover Style", "ポップオーバー", "팝오버 스타일") }
    var popoverStyleTooltip: String {
        pick("切换点击程序坞文件夹后弹出的展示样式", "Switch popup layout when clicking this Dock folder", "Dock フォルダクリック時の表示スタイルを切替", "Dock 폴더 클릭 시 팝오버 레이아웃 전환")
    }
    func popoverStyle(_ style: FolderPopoverStyle) -> String {
        switch style {
        case .compactGrid: return pick("自适应宫格", "Smart Grid", "スマート格子", "스마트 그리드")
        case .horizontalCapsule: return pick("横向胶囊", "Capsule", "横カプセル", "가로 캡슐")
        }
    }
    func popoverAppCount(_ count: Int) -> String {
        pick("\(count) 个应用", "\(count) apps", "\(count) 件", "앱 \(count)개")
    }
    func popoverUnreadCount(_ summary: String) -> String {
        pick("\(summary) 条未读", "\(summary) unread", "\(summary) 件未読", "\(summary)개 미확인")
    }
    var emptyFolderTitle: String { pick("文件夹还是空的", "Folder is empty", "フォルダは空です", "폴더가 비어 있습니다") }
    var emptyFolderAction: String { pick("打开工作台添加应用", "Open Studio to Add Apps", "Studio でアプリを追加", "Studio에서 앱 추가") }
    var pinnedInDockBadge: String { pick("当前在程序坞", "In Dock", "Dock 固定中", "Dock에 고정됨") }
    func coverSlot(_ index: Int) -> String {
        pick("封面 \(index)", "Cover \(index)", "カバー \(index)", "커버 \(index)")
    }
    var gridSlot: String { pick("仅展开时显示", "In popover only", "展開時のみ", "펼칠 때만 표시") }
    var addBtn: String { pick("添加", "Add", "追加", "추가") }
    var removeBtn: String { pick("移除", "Remove", "削除", "제거") }
    var closeBtn: String { pick("关闭", "Close", "閉じる", "닫기") }

    // Onboarding
    var onboardPinToggle: String { pick("创建后立即放到程序坞（独立图标，不占多余格子）", "Pin this folder to the Dock immediately", "作成後にすぐ Dock へ固定する", "생성 후 바로 Dock에 고정하기") }
    var onboardUnpinToggle: String { pick("同时取消所选应用在程序坞的常驻固定（可随时一键恢复）", "Unpin selected apps from Dock (reversible anytime)", "選択したアプリの Dock 固定を解除（いつでも復元可能）", "선택한 앱의 원본 Dock 고정 해제 (언제든 복원 가능)") }
    func selectedCount(_ count: Int) -> String {
        pick("已选择 \(count) 个应用", "\(count) selected", "\(count) 件選択中", "\(count)개 선택됨")
    }
    var finishOnboarding: String { pick("创建并开始使用", "Create & Launch", "作成して開始", "생성하고 시작하기") }
    var skipOnboarding: String { pick("跳过引导", "Skip", "スキップ", "건너뛰기") }

    // Popover & Dock Menu
    var demoBanner: String { pick("演示模式：点击应用可消除模拟红点", "Demo Mode: Click any app to clear badge", "デモ中：クリックでテスト通知を消去", "데모 모드: 앱 클릭 시 테스트 배지 제거") }
    var exitDemo: String { pick("退出", "Exit", "終了", "종료") }
    var exitDemoStudioCaption: String { pick("演示红点中 · 点击恢复真实红点", "Test badges active · Restore live badges", "テスト通知表示中 · 実際の通知に戻す", "테스트 배지 표시 중 · 실제 배지 복원") }
    var dragReorderHint: String { pick("拖动图标即可调整顺序（前 4 个进 2×2 封面）", "Drag icons to reorder (Top 4 appear on cover)", "ドラッグで並び替え（先頭 4 件がカバー表示）", "드래그하여 순서 변경 (상위 4개 커버 표시)") }
    var noUnread: String { pick("暂无未读消息", "All caught up", "未読メッセージはありません", "읽지 않은 메시지 없음") }
    var menuUnreadHeader: String { pick("未读消息", "Unread Messages", "未読メッセージ", "읽지 않은 메시지") }
    var menuToggleFolder: String { pick("打开 / 收起文件夹", "Toggle Folder", "フォルダを開閉", "폴더 열기 / 닫기") }
    var menuOpenStudio: String { pick("打开 DockNest 工作台...", "Open DockNest Studio...", "DockNest Studio を開く...", "DockNest Studio 열기...") }
    var menuSimulate: String { pick("模拟来一条新消息", "Simulate Incoming Badge", "新着通知をテスト", "새 알림 테스트") }

    // Custom Liquid Glass Dock
    var dockPreviewModeTitle: String { pick("安全试运行模式（原程序坞仍保留）", "Safe Preview (Native Dock kept)", "安全プレビュー（純正 Dock を維持）", "안전 미리보기 (기본 Dock 유지)") }
    var dockTakeoverModeTitle: String { pick("已接管底部程序坞（退出自动恢复原样）", "Active Dock Replacement (Auto-restores on quit)", "Dock 置換中（終了時に自動復元）", "Dock 대체 중 (종료 시 자동 복원)") }
    var enableTakeoverBtn: String { pick("接管底部（隐藏原程序坞）", "Take Over Dock", "Dock を置き換える", "하단 Dock 대체하기") }
    var restoreNativeDockBtn: String { pick("恢复系统原生程序坞", "Restore Native Dock", "純正 Dock に戻す", "기본 Dock 복원") }
    var switchingDockBtn: String { pick("切换中...", "Switching...", "切替中...", "전환 중...") }
    var iconSizeLabel: String { pick("图标大小", "Icon Size", "アイコンサイズ", "아이콘 크기") }
    var finderName: String { pick("访达", "Finder", "Finder", "Finder") }
    var trashName: String { pick("废纸篓", "Trash", "ゴミ箱", "휴지통") }
    var studioName: String { pick("工作台", "Studio", "Studio", "Studio") }
    var quitDockNest: String { pick("退出并恢复原生程序坞", "Quit & Restore Native Dock", "終了して純正 Dock を復元", "종료 및 기본 Dock 복원") }
    var moveIntoFolder: String { pick("收进文件夹", "Move to Folder", "フォルダに入れる", "폴더로 이동") }
    var quitApp: String { pick("退出应用", "Quit App", "アプリを終了", "앱 종료") }
    var openApp: String { pick("打开 / 切到前台", "Open / Focus", "開く", "열기") }
    var previewSafetyHint: String {
        pick(
            "安全试运行期间保留原程序坞，核对无误后可一键接管底部。",
            "Native Dock stays visible during preview. Switch anytime once verified.",
            "プレビュー中は純正 Dock を維持します。確認後にワンクリックで切替できます。",
            "미리보기 중에는 기본 Dock이 유지됩니다. 확인 후 원클릭으로 전환하세요."
        )
    }
    var takeoverActiveHint: String {
        pick(
            "已隐藏系统原生程序坞；退出时自动还原原样，下次启动自动续接底部接管。",
            "Native Dock hidden; auto-restores on quit and auto-resumes takeover on next launch.",
            "純正 Dock は非表示中です。終了時に自動復元し、次回起動時に自動で引き継ぎます。",
            "기본 Dock 숨김 상태입니다. 종료 시 자동 복원되며 다음 실행 시 자동으로 다시 전환됩니다."
        )
    }
    // Settings Tab & Appearance & Reset
    var settingsTabTitle: String { pick("外观与设置", "Settings", "外観と設定", "외관 및 설정") }
    var dockAppearanceTitle: String { pick("底部程序坞外观", "Dock Bar Appearance", "Dock バー外観", "하단 Dock 외관") }
    var popoverAppearanceTitle: String { pick("文件夹弹窗外观", "Folder Popover Appearance", "フォルダポップオーバー外観", "폴더 팝오버 외관") }
    var backgroundTintLabel: String { pick("背景色调", "Surface Tint", "背景トーン", "배경 톤") }
    var opacityLabel: String { pick("背景不透明度", "Opacity", "不透明度", "불투명도") }
    var iconSpacingLabel: String { pick("图标间距", "Icon Spacing", "アイコン間隔", "아이콘 간격") }
    var nativeDefaultLabel: String { pick("原生默认", "Default", "標準", "기본값") }
    var dockBehaviorTitle: String { pick("程序坞接管与权限", "Dock Takeover & Permissions", "Dock 置換と権限", "Dock 대체 및 권한") }
    var resetSectionTitle: String { pick("重置与恢复", "Reset & Recovery", "リセットと復元", "초기화 및 복구") }
    var resetAppearanceBtn: String { pick("重置外观为默认", "Reset Appearance", "外観を初期化", "외관 기본값으로 초기화") }
    var factoryResetBtn: String { pick("恢复出厂设置", "Factory Reset", "すべて初期化", "모든 설정 초기화") }
    var factoryResetConfirmBtn: String { pick("确认清空并重新引导", "Confirm Reset All", "初期化を確定", "초기화 확인") }
    var cancelBtn: String { pick("取消", "Cancel", "キャンセル", "취소") }
    func deleteFolderConfirmTitle(_ name: String) -> String {
        pick("删除分类「\(name)」？", "Delete folder \"\(name)\"?", "フォルダ「\(name)」を削除しますか？", "\"\(name)\" 폴더를 삭제할까요?")
    }
    var deleteFolderConfirmMessage: String {
        pick(
            "删除后，文件夹内的应用会自动恢复显示在主程序坞中，不会卸载任何软件。",
            "Apps inside will reappear on your main Dock. No apps will be uninstalled.",
            "削除後、中のアプリはメイン Dock に戻ります。アプリ自体は削除されません。",
            "폴더를 삭제하면 안의 앱들이 메인 Dock에 다시 표시되며, 앱 자체는 삭제되지 않습니다."
        )
    }
    var confirmDeleteBtn: String { pick("确认删除", "Delete", "削除する", "삭제") }
    var appearanceResetDone: String { pick("已恢复默认背景色、不透明度与图标大小", "Appearance reset to defaults", "外観を初期値に戻しました", "외관이 기본값으로 복원되었습니다") }

    func dockTintName(_ tint: DockSurfaceTint) -> String {
        switch tint {
        case .darkSmoke: return pick("深邃暗玻璃", "Dark Smoke", "ダークガラス", "다크 스모크")
        case .clearLight: return pick("清透浅玻璃", "Clear Light", "ライトガラス", "클리어 라이트")
        case .obsidian: return pick("极夜曜石", "Obsidian", "オブシディアン", "옵시디언")
        case .ocean: return pick("深海湛蓝", "Deep Ocean", "ディープオーシャン", "딥 오션")
        case .frost: return pick("霜白磨砂", "Pure Frost", "フロスト", "퓨어 프로스트")
        case .violet: return pick("暗夜紫雾", "Midnight Violet", "バイオレット", "미드나잇 바이올렛")
        }
    }

    func popoverTintName(_ tint: PopoverSurfaceTint) -> String {
        switch tint {
        case .followSystem: return pick("跟随系统", "Auto System", "システム連動", "시스템 자동")
        case .clearLight: return pick("亮白冰晶", "Crystal White", "クリスタル白", "크리스탈 화이트")
        case .frost: return pick("霜白磨砂", "Pure Frost", "フロスト", "퓨어 프로스트")
        case .darkSmoke: return pick("深邃暗玻璃", "Dark Smoke", "ダークガラス", "다크 스모크")
        case .ocean: return pick("深海湛蓝", "Deep Ocean", "ディープオーシャン", "딥 오션")
        case .violet: return pick("暗夜紫雾", "Midnight Violet", "バイオレット", "미드나잇 바이올렛")
        }
    }

    // Feedback Toasts
    func toastUnpinned(_ count: Int) -> String {
        count == 0
            ? pick("这些应用目前均未固定在程序坞中", "None of these apps are currently pinned in Dock", "対象アプリは Dock に固定されていません", "현재 Dock에 고정된 앱이 없습니다")
            : pick("已取消 \(count) 个应用的程序坞常驻固定", "Unpinned \(count) app(s) from Dock", "\(count) 件のアプリの Dock 固定を解除しました", "\(count)개 앱의 Dock 고정을 해제했습니다")
    }
    func toastRestored(_ count: Int) -> String {
        pick("已恢复 \(count) 个应用到程序坞", "Restored \(count) app(s) to Dock", "\(count) 件のアプリを Dock に復元しました", "\(count)개 앱을 Dock에 복원했습니다")
    }
    func toastDeployed(_ name: String) -> String {
        pick("已将「\(name)」放到程序坞（独立图标，无需二次授权）", "Pinned \"\(name)\" to Dock (zero extra permissions)", "「\(name)」を Dock に配置しました", "\"\(name)\" 폴더를 Dock에 배치했습니다")
    }
    func toastRemovedFromDock(_ name: String) -> String {
        pick("已从程序坞移除「\(name)」", "Removed \"\(name)\" from Dock", "「\(name)」を Dock から削除しました", "\"\(name)\" 폴더를 Dock에서 제거했습니다")
    }

    // Recovery & Safety Notices
    var dockTakeoverFailed: String {
        pick("接管原生程序坞未完成，请重试", "Could not complete Dock takeover. Please retry.", "純正 Dock の非表示化に失敗しました。再試行してください。", "기본 Dock 전환에 실패했습니다. 다시 시도해 주세요.")
    }
    var dockRestoreFailed: String {
        pick("恢复原生程序坞失败，已保留原设置备份以便重试", "Native Dock restore failed; original backup preserved for retry.", "純正 Dock の復元に失敗しました。再試行のためバックアップを保持しています。", "기본 Dock 복원에 실패했습니다. 재시도를 위해 원본 백업을 유지합니다.")
    }
    var corruptedConfigTitle: String {
        pick("配置文件损坏，已保留原文件未覆盖", "Config File Corrupted (Original Preserved)", "設定ファイルが破損しています（元ファイルを保持）", "설정 파일이 손상되었습니다 (원본 파일 유지됨)")
    }
    var corruptedConfigMessage: String {
        pick(
            "为防止历史分类丢失，DockNest 未改写原 config.json。你可以先在访达查看或手动修复，也可以点击右侧备份原件并初始化默认配置。",
            "To protect your folders, DockNest left your original config.json untouched. Reveal it in Finder to inspect/repair, or click Backup & Reset.",
            "フォルダ消失を防ぐため、元の config.json は上書きしていません。Finder で確認するか、バックアップして初期化してください。",
            "폴더 유실을 막기 위해 원본 config.json을 덮어쓰지 않았습니다. Finder에서 확인하거나 백업 후 초기화할 수 있습니다."
        )
    }
    var revealConfigInFinder: String {
        pick("在访达中查看", "Reveal in Finder", "Finder で表示", "Finder에서 보기")
    }
    var backupAndResetConfig: String {
        pick("备份原件并恢复默认", "Backup & Reset", "バックアップして初期化", "백업 후 초기화")
    }
    var corruptedConfigRecovered: String {
        pick("已备份损坏配置文件并恢复默认配置", "Backed up corrupted config and restored defaults", "破損ファイルをバックアップして初期化しました", "손상된 설정을 백업하고 기본값으로 복원했습니다")
    }

    // MARK: - v0.5.0 Startup, Behavior, Display, Hotkeys, Profiles, Preview, Updates, Backup

    // Launch at Login & Silent Launch
    var generalStartupSection: String {
        pick("启动与系统集成", "Startup & Updates", "起動とアップデート", "시작 및 업데이트")
    }
    var launchAtLoginLabel: String {
        pick("开机自动启动", "Launch at Login", "ログイン時に自動起動", "로그인 시 자동 실행")
    }
    var launchAtLoginNeedsApproval: String {
        pick("需在系统「登录项」中允许", "Needs approval in Login Items", "システム設定「ログイン項目」で許可が必要", "시스템 설정「로그인 항목」에서 허용 필요")
    }
    var openLoginItemsBtn: String {
        pick("打开登录项", "Open Login Items", "ログイン項目を開く", "로그인 항목 열기")
    }
    var silentLaunchLabel: String {
        pick("静默启动（不弹工作台）", "Silent startup (hide Studio)", "サイレント起動（Studio を非表示）", "조용히 시작 (스튜디오 창 숨김)")
    }

    // Visibility & Auto-hide
    var behaviorDisplaySection: String {
        pick("显示、隐藏与交互行为", "Display & Dock Behavior", "表示・自動非表示・操作", "표시 · 자동 숨김 · 동작")
    }
    var dockVisibilityLabel: String {
        pick("程序坞显示策略", "Dock Visibility", "Dock 表示モード", "Dock 표시 방식")
    }
    func dockVisibilityName(_ mode: DockVisibilityMode) -> String {
        switch mode {
        case .alwaysShow:
            return pick("始终显示", "Always Show", "常に表示", "항상 표시")
        case .autoHideOnFullscreen:
            return pick("全屏自动避让", "Hide in Fullscreen", "フルスクリーン時非表示", "전체 화면 시 자동 숨김")
        case .autoHideAlways:
            return pick("智能自动隐藏", "Auto-Hide", "自動で隠す", "자동 숨김")
        }
    }
    var dockVisibilityHint: String {
        pick(
            "全屏看视频或写代码时自动收起；「智能自动隐藏」下将鼠标移到屏幕底部边缘即可滑出。",
            "Automatically hides for fullscreen apps. In Auto-Hide mode, move cursor to the bottom screen edge to reveal.",
            "フルスクリーン時は自動で退避します。「自動で隠す」では画面下端へカーソルを移動すると表示されます。",
            "전체 화면 앱에서는 자동으로 숨겨집니다. 「자동 숨김」에서는 화면 아래쪽 가장자리로 커서를 옮기면 나타납니다."
        )
    }

    // Multi-Monitor
    var multiDisplayLabel: String {
        pick("多显示器策略", "Multi-Display", "マルチディスプレイ", "다중 디스플레이")
    }
    func dockDisplayModeName(_ mode: DockDisplayMode) -> String {
        switch mode {
        case .primaryScreen:
            return pick("固定主屏", "Primary Screen", "メイン画面に固定", "기본 화면 고정")
        case .followMouse:
            return pick("跟随鼠标所在屏", "Follow Mouse", "マウス追従", "마우스 화면 따라가기")
        case .specificScreen:
            return pick("指定显示器", "Specific Display", "指定ディスプレイ", "특정 디스플레이")
        }
    }
    var targetDisplayPickerLabel: String {
        pick("目标屏幕", "Target Display", "対象画面", "대상 화면")
    }

    // Hover to Open & Window Preview
    var hoverToOpenLabel: String {
        pick("鼠标悬停自动展开文件夹", "Hover to Open Folder", "ホバーでフォルダを自動展開", "마우스 올리면 폴더 자동 열기")
    }
    var hoverDelayLabel: String {
        pick("悬停延迟", "Hover Delay", "ホバー遅延", "호버 지연")
    }
    var windowPreviewLabel: String {
        pick("悬停窗口缩略图预览（可选）", "Hover Window Previews (Optional)", "ホバー時のウインドウプレビュー（任意）", "호버 시 창 미리보기 (선택 기능)")
    }
    var windowPreviewHint: String {
        pick(
            "默认关闭以保持极简权限。开启后悬停运行中的应用可预览/切换/关闭单个窗口（完整缩略图需授予「屏幕录制」权限）。",
            "Off by default to keep permissions minimal. Enable to preview, switch, or close individual windows on hover (live thumbnails need Screen Recording).",
            "最小権限を保つため既定でオフです。有効にすると稼働中アプリのウインドウ一覧・サムネイル切替が使えます（サムネイル表示には画面収録権限が必要）。",
            "최소 권한 유지를 위해 기본 꺼짐 상태입니다. 켜면 실행 중인 앱 위 호버 시 창 미리보기·전환·닫기가 가능합니다 (실시간 썸네일은 화면 기록 권한 필요)."
        )
    }
    var screenRecordingGranted: String {
        pick("屏幕录制权限已就绪", "Screen Recording Ready", "画面収録権限 許可済み", "화면 기록 권한 허용됨")
    }
    var screenRecordingMissing: String {
        pick("未授屏幕录制（仅显示窗口标题卡片）", "No Screen Recording (Title cards only)", "画面収録未許可（タイトルカード表示）", "화면 기록 미허용 (창 제목 카드만 표시)")
    }
    var grantScreenRecordingBtn: String {
        pick("授予屏幕录制", "Grant Permission", "権限を許可", "권한 허용")
    }
    var noOpenWindowsLabel: String {
        pick("当前无可见窗口", "No visible windows", "表示中のウインドウなし", "표시된 창 없음")
    }

    // Global Hotkeys
    var hotkeysProfilesSection: String {
        pick("全局快捷键与专注场景", "Global Hotkeys & Focus Profiles", "ショートカット＆フォーカスプロファイル", "전역 단축키 및 집중 프로필")
    }
    var hotkeyJumpUnreadLabel: String {
        pick("一键直达最新红点应用", "Jump to Latest Unread App", "最新未読アプリへ即ジャンプ", "최신 미확인 앱 바로가기")
    }
    var hotkeyToggleFolderLabel: String {
        pick("一键展开/收起首推文件夹", "Toggle Primary Folder Popover", "主要フォルダを即座に開閉", "대표 폴더 팝오버 열기/닫기")
    }
    var hotkeyNoUnreadToast: String {
        pick("当前所有分组均无未读红点消息", "No unread badges across your folders", "未読バッジのあるアプリはありません", "현재 미확인 배지가 있는 앱이 없습니다")
    }
    func hotkeyJumpedToast(_ appName: String) -> String {
        pick("已切到最新消息：\(appName)", "Jumped to unread app: \(appName)", "未読アプリへ切替: \(appName)", "미확인 앱으로 이동: \(appName)")
    }

    // Focus Profiles
    var focusProfileLabel: String {
        pick("当前专注场景", "Active Focus Profile", "現在のフォーカスモード", "현재 집중 프로필")
    }
    var focusProfileAll: String {
        pick("全部显示（默认）", "All Folders (Default)", "すべて表示（既定）", "모두 표시 (기본)")
    }
    var focusProfileWorkDefault: String {
        pick("工作专注", "Work Focus", "仕事モード", "업무 집중")
    }
    var focusProfileOffWorkDefault: String {
        pick("下班免打扰", "Off-Work", "オフタイム", "퇴근 · 방해금지")
    }
    var addProfileBtn: String {
        pick("+ 新建场景", "+ New Profile", "+ 新規モード", "+ 새 프로필")
    }
    var deleteProfileBtn: String {
        pick("删除场景", "Delete Profile", "モード削除", "프로필 삭제")
    }
    var profileHideFolderTag: String {
        pick("隐藏", "Hide", "非表示", "숨김")
    }
    var profileMuteFolderTag: String {
        pick("静音红点", "Mute", "通知静音", "배지 음소거")
    }
    var profileHint: String {
        pick(
            "不同场景下可独立隐藏工作/娱乐文件夹或静音跳动，右键点击程序坞也能一键切换。",
            "Hide work/personal folders or mute bounce per profile. Right-click the Dock anytime to switch.",
            "モードごとに特定フォルダの非表示やバウンス静音を設定可能。Dock の右クリックからも即切替できます。",
            "프로필별로 업무/개인 폴더 숨김 및 바운스 음소거를 설정하고 Dock 우클릭으로 빠르게 전환할 수 있습니다."
        )
    }

    // Context Menus & iOS-Style Drag Merge / Drag Out
    var ctxAddToFolder: String {
        pick("收入文件夹", "Move to Folder", "フォルダへ収納", "폴더에 넣기")
    }
    var ctxNewWindow: String {
        pick("打开 / 切到前台", "Open / Bring to Front", "開く / 前面へ", "열기 / 앞으로 가져오기")
    }
    var ctxHideApp: String {
        pick("隐藏", "Hide", "隠す", "가리기")
    }
    var ctxShowApp: String {
        pick("显示", "Show", "表示", "보이기")
    }
    var ctxQuitApp: String {
        pick("退出", "Quit", "終了", "종료")
    }
    var ctxForceQuitApp: String {
        pick("强制退出", "Force Quit", "強制終了", "강제 종료")
    }
    var ctxShowInFinder: String {
        pick("在访达中显示", "Show in Finder", "Finder で表示", "Finder에서 보기")
    }
    var ctxRemoveFromDock: String {
        pick("从程序坞移出", "Remove from Dock", "Dock から削除", "Dock에서 제거")
    }
    var ctxExpandFolder: String {
        pick("展开文件夹", "Open Folder", "フォルダを開く", "폴더 열기")
    }
    var ctxLaunchAllInFolder: String {
        pick("启动组内全部应用", "Launch All Apps", "内包アプリをすべて起動", "폴더 내 앱 모두 실행")
    }
    var ctxHideAllInFolder: String {
        pick("隐藏组内运行中应用", "Hide Running Apps", "稼働中アプリをすべて隠す", "실행 중인 앱 모두 가리기")
    }
    var ctxQuitAllInFolder: String {
        pick("退出组内运行中应用", "Quit Running Apps", "稼働中アプリをすべて終了", "실행 중인 앱 모두 종료")
    }
    var ctxMuteBounce: String {
        pick("静音此组红点跳动", "Mute Badge Bounce", "このグループのバウンスを静音", "이 폴더 배지 바운스 끄기")
    }
    var ctxUnmuteBounce: String {
        pick("恢复此组红点跳动", "Enable Badge Bounce", "バウンス通知を再開", "배지 바운스 다시 켜기")
    }
    var ctxEditFolder: String {
        pick("在工作台编辑分组…", "Edit in Studio…", "Studio で編集…", "스튜디오에서 편집…")
    }
    var ctxOpenTrash: String {
        pick("打开废纸篓", "Open Trash", "ゴミ箱を開く", "휴지통 열기")
    }
    var ctxEmptyTrash: String {
        pick("清倒废纸篓…", "Empty Trash…", "ゴミ箱を空にする…", "휴지통 비우기…")
    }
    var ctxEmptyTrashConfirmMsg: String {
        pick(
            "确定要永久清倒废纸篓中的所有项目吗？此操作无法撤销。",
            "Are you sure you want to permanently erase the items in the Trash? You cannot undo this action.",
            "ゴミ箱内のすべての項目を完全に削除しますか？この操作は取り消せません。",
            "휴지통의 모든 항목을 영구적으로 비우시겠습니까? 이 작업은 취소할 수 없습니다."
        )
    }
    var ctxSwitchProfile: String {
        pick("切换专注场景", "Focus Profile", "フォーカス切替", "집중 프로필 전환")
    }
    var ctxMoveOutToDock: String {
        pick("移回主程序坞", "Move Back to Main Dock", "メイン Dock へ戻す", "메인 Dock으로 빼기")
    }
    func dropToAddFolderHint(_ folderName: String) -> String {
        pick("松手收入「\(folderName)」", "Drop to add to \"\(folderName)\"", "ドロップして「\(folderName)」へ収納", "놓아서 \"\(folderName)\" 폴더에 넣기")
    }
    var dropToMergeNewFolderHint: String {
        pick("松手合并新建文件夹", "Drop to create new folder", "ドロップして新規フォルダ作成", "놓아서 새 폴더로 합치기")
    }
    func toastMovedToFolder(_ appName: String, _ folderName: String) -> String {
        pick("已将「\(appName)」收入「\(folderName)」", "Moved \"\(appName)\" into \"\(folderName)\"", "「\(appName)」を「\(folderName)」に収納しました", "\"\(appName)\" 앱을 \"\(folderName)\" 폴더에 넣었습니다")
    }
    func toastCreatedMergedFolder(_ folderName: String) -> String {
        pick("已合并创建新文件夹「\(folderName)」", "Created merged folder \"\(folderName)\"", "新規フォルダ「\(folderName)」を作成しました", "새 폴더 \"\(folderName)\"를 만들었습니다")
    }
    func toastMovedBackToDock(_ appName: String) -> String {
        pick("已将「\(appName)」移回主程序坞", "Moved \"\(appName)\" back to main Dock", "「\(appName)」をメイン Dock へ戻しました", "\"\(appName)\" 앱을 메인 Dock으로 이동했습니다")
    }
    func toastTrashedFiles(_ count: Int) -> String {
        pick("已将 \(count) 项移到废纸篓", "Moved \(count) item(s) to Trash", "\(count) 件をゴミ箱へ移動しました", "\(count)개 항목을 휴지통으로 옮겼습니다")
    }
    func toastOpenedWithApp(_ count: Int, _ appName: String) -> String {
        pick("已用「\(appName)」打开 \(count) 项文件", "Opened \(count) file(s) with \(appName)", "「\(appName)」で \(count) 件を開きました", "\"\(appName)\" 앱으로 파일 \(count)개를 열었습니다")
    }

    // Updates & Backup Import/Export
    var checkForUpdatesBtn: String {
        pick("检查更新", "Check for Updates", "アップデート確認", "업데이트 확인")
    }
    var checkingUpdatesLabel: String {
        pick("正在检查 GitHub Releases…", "Checking GitHub Releases…", "GitHub Releases を確認中…", "GitHub Releases 확인 중…")
    }
    func upToDateLabel(_ version: String) -> String {
        pick("已是最新版本（v\(version)）", "Up to date (v\(version))", "最新バージョンです（v\(version)）", "최신 버전입니다 (v\(version))")
    }
    func updateAvailableLabel(_ version: String) -> String {
        pick("发现新版本 v\(version)", "New version v\(version) available", "新バージョン v\(version) が利用可能", "새 버전 v\(version) 사용 가능")
    }
    var downloadVerifiedDmgBtn: String {
        pick("下载并校验 DMG", "Download & Verify DMG", "DMG をダウンロード＆検証", "DMG 다운로드 및 검증")
    }
    var openReleasePageBtn: String {
        pick("查看更新日志", "Release Notes", "リリースノート", "릴리스 노트")
    }
    var downloadingUpdateLabel: String {
        pick("正在下载并校验 SHA-256…", "Downloading & verifying SHA-256…", "ダウンロード＆SHA-256 検証中…", "다운로드 및 SHA-256 검증 중…")
    }
    func updateDownloadedLabel(_ version: String) -> String {
        pick("v\(version) 已校验下载至「下载」目录", "v\(version) verified & saved to Downloads", "v\(version) を検証済みでダウンロード完了", "v\(version) 검증 완료 · 다운로드 폴더에 저장됨")
    }
    var openDownloadedDmgBtn: String {
        pick("打开安装包", "Open DMG", "DMG を開く", "DMG 열기")
    }
    var configBackupSection: String {
        pick("配置备份与迁移", "Config Backup & Migration", "設定のバックアップ・移行", "설정 백업 및 마이그레이션")
    }
    var exportConfigBtn: String {
        pick("导出配置 JSON…", "Export JSON…", "JSON を書き出す…", "JSON 내보내기…")
    }
    var importConfigBtn: String {
        pick("导入配置 JSON…", "Import JSON…", "JSON を読み込む…", "JSON 가져오기…")
    }
    var toastConfigExported: String {
        pick("已导出 DockNest 配置文件", "Exported DockNest configuration", "設定ファイルを書き出しました", "DockNest 설정 파일을 내보냈습니다")
    }
    func toastConfigImported(_ folderCount: Int) -> String {
        pick("已导入配置（共 \(folderCount) 个分组），原配置已自动备份", "Imported \(folderCount) folder(s) (previous config backed up)", "設定を読み込みました（\(folderCount) フォルダ・旧設定はバックアップ済み）", "설정 가져오기 완료 (\(folderCount)개 폴더 · 기존 설정 자동 백업됨)")
    }
    var toastConfigImportFailed: String {
        pick("导入失败：配置文件格式无效", "Import failed: invalid config file", "読み込み失敗：設定ファイルの形式が不正です", "가져오기 실패: 올바르지 않은 설정 파일입니다")
    }
    var livePopoverPreviewTitle: String {
        pick("弹窗效果实时预览", "Live Popover Preview", "ポップオーバー実時プレビュー", "팝오버 실시간 미리보기")
    }
    func livePopoverPreviewBadge(style: FolderPopoverStyle, cols: Int, rows: Int, count: Int) -> String {
        switch style {
        case .compactGrid:
            return pick(
                "自适应宫格 · \(cols)×\(rows)（含标题栏）",
                "Smart Grid · \(cols)×\(rows) (with header)",
                "スマート格子 · \(cols)×\(rows)（タイトル付き）",
                "스마트 그리드 · \(cols)×\(rows) (제목 포함)"
            )
        case .horizontalCapsule:
            if rows == 1 {
                return pick(
                    "横向胶囊 · 单行 \(count) 应用（无冗余标题）",
                    "Capsule · 1 row × \(count) apps (compact)",
                    "横カプセル · 1 行 \(count) 件（省スペース）",
                    "가로 캡슐 · 1행 \(count)개 (초컴팩트)"
                )
            }
            return pick(
                "横向胶囊 · \(cols) 列 × \(rows) 行滚动",
                "Capsule · \(cols) cols × \(rows) rows",
                "横カプセル · \(cols) 列 × \(rows) 行",
                "가로 캡슐 · \(cols)열 × \(rows)행"
            )
        }
    }
    var livePopoverClickHint: String {
        pick("点击下图打开弹窗", "Click below to open", "下の画像で開く", "아래 미리보기 클릭")
    }

    // MARK: - v0.6.0 Adaptive Color Engine, 4-Way Studio Theme, 3-Tab Settings & Entry Closure

    var settingsTabAppearance: String {
        pick("外观与配色", "Appearance", "外観と配色", "외관 및 색상")
    }
    var settingsTabBehavior: String {
        pick("窗口与热键", "Dock & Hotkeys", "Dock とショートカット", "Dock 및 단축키")
    }
    var settingsTabNotifications: String {
        pick("红点与通知", "Badges & Alerts", "バッジと通知", "배지 및 알림")
    }
    var settingsTabSystem: String {
        pick("启动与系统", "Startup & System", "起動とシステム", "시작 및 시스템")
    }

    var studioThemeLabel: String {
        pick("工作台主题", "Studio Theme", "Studio テーマ", "Studio 테마")
    }
    func studioThemeName(_ mode: StudioThemeMode) -> String {
        switch mode {
        case .followSystem:
            return pick("跟随系统", "System", "システム", "시스템")
        case .light:
            return pick("亮版", "Light", "ライト", "라이트")
        case .dark:
            return pick("暗版", "Dark", "ダーク", "다크")
        case .followDock:
            return pick("跟随程序坞", "Follow Dock", "Dock 連動", "Dock 연동")
        }
    }

    var customColorLabel: String {
        pick("自定义", "Custom", "カスタム", "사용자 색")
    }
    var customColorClearBtn: String {
        pick("恢复预设", "Preset", "プリセット", "프리셋")
    }
    var adaptiveLightInkTag: String {
        pick("深色文字", "Dark text", "明背景・濃字", "밝은 배경")
    }
    var adaptiveDarkInkTag: String {
        pick("浅色文字", "Light text", "暗背景・明字", "어두운 배경")
    }
    var badgeCollisionGuardTag: String {
        pick("已增强角标对比度", "High-contrast badge", "赤バッジ回避中", "배지 충돌 회피")
    }

    var hotkeyToggleStudioLabel: String {
        pick("呼出 / 隐藏工作台", "Toggle Studio", "Studio 表示切替", "Studio 열기/닫기")
    }
    var showMenuBarIconLabel: String {
        pick("顶部菜单栏快捷入口", "Menu Bar Quick Entry", "メニューバー常駐", "메뉴 막대 아이콘")
    }
    var silentLaunchDetailHint: String {
        pick(
            "静默启动仅对开机登录项生效；手动点击图标或按快捷键仍会正常呼出工作台。",
            "Silent launch applies to Login Item startup only; manual open or shortcut still shows Studio.",
            "サイレント起動はログイン自動起動時のみ有効です。手動起動時は Studio を開きます。",
            "조용한 시작은 로그인 자동 실행 시에만 적용되며, 직접 실행 시에는 Studio가 열립니다."
        )
    }

    // MARK: - Unified Badge & Notification Management Center

    var badgeCenterTitle: String {
        pick("红点与通知管理", "Badges & Notifications", "バッジと通知の管理", "배지 및 알림 관리")
    }
    var badgeCenterReadyPill: String {
        pick("多源识别已就绪", "Multi-source ready", "マルチ検出準備完了", "다중 감지 준비됨")
    }
    var badgeCenterDegradedPill: String {
        pick("程序坞连接重连中", "Reconnecting Dock AX", "Dock 接続を再取得中", "Dock 연결 복구 중")
    }
    func badgeCenterNeedSyncPill(_ count: Int) -> String {
        pick("\(count) 项待重启同步", "\(count) need relaunch", "\(count) 件再起動推奨", "\(count)개 재실행 권장")
    }
    var badgeCenterRefreshBtn: String {
        pick("刷新诊断", "Refresh", "再診断", "새로고침")
    }
    var badgeCenterOpenAllSystemBtn: String {
        pick("系统通知总览", "System Alerts", "システム通知", "시스템 알림")
    }
    var badgeCenterResetBtn: String {
        pick("恢复默认", "Reset", "リセット", "초기화")
    }
    var badgeCenterGuideBanner: String {
        pick(
            "若某应用有新消息却无红点，点「系统通知 ↗」确认已开启「允许通知」与「在应用程序图标上显示标记」；程序坞重启前已启动的应用可点「重启同步」。",
            "If an app misses red dots, click System ↗ to enable Allow Notifications & Badge application icon. Apps launched before a Dock restart can use Relaunch.",
            "未読バッジが出ない場合は「通知設定 ↗」で通知許可とアプリアイコンのバッジを確認してください。Dock 再起動前に起動したアプリは「再起動同期」で反映できます。",
            "새 메시지 배지가 보이지 않으면 '알림 설정 ↗'에서 알림 허용과 앱 아이콘 배지를 켜세요. Dock 재시작 전에 실행된 앱은 '재실행 동기화'로 반영할 수 있습니다."
        )
    }
    func badgeCenterGroupedAppsHeader(_ count: Int) -> String {
        pick("已收纳应用（\(count)）", "Grouped Apps (\(count))", "収納アプリ（\(count)）", "폴더 내 앱 (\(count))")
    }
    var badgeCenterFilterAll: String {
        pick("全部", "All", "すべて", "전체")
    }
    var badgeCenterEmptyState: String {
        pick(
            "暂未向文件夹添加应用，可在顶部文件夹页点击「添加应用」加入。",
            "No grouped apps yet. Add apps from any folder tab above.",
            "フォルダにアプリがまだありません。上部のフォルダタブから追加してください。",
            "아직 폴더에 추가된 앱이 없습니다. 상단 폴더 탭에서 앱을 추가하세요."
        )
    }
    var badgeToggleShow: String {
        pick("红点", "Badge", "バッジ", "배지")
    }
    var badgeToggleBounce: String {
        pick("跳动", "Bounce", "バウンス", "바운스")
    }
    var badgeToggleJump: String {
        "⌥M"
    }
    var badgeToggleShowHelp: String {
        pick(
            "在坞巢文件夹封面与弹窗中展示该应用的未读红点",
            "Show unread badge in DockNest folders & popovers",
            "DockNest のフォルダとポップオーバーに未読バッジを表示",
            "DockNest 폴더와 팝오버에 읽지 않은 배지 표시"
        )
    }
    var badgeToggleBounceHelp: String {
        pick(
            "该应用收到新未读时触发程序坞文件夹轻跳提醒",
            "Bounce folder icon when this app gets new unread messages",
            "このアプリの新着未読時にフォルダをバウンス",
            "이 앱에 새 미확인 메시지가 오면 폴더 아이콘 바운스"
        )
    }
    var badgeToggleJumpHelp: String {
        pick(
            "将该应用纳入 ⌥M 未读直达与未读速览列表",
            "Include this app in ⌥M unread jump & unread list",
            "このアプリを ⌥M 未読ジャンプと未読一覧に含める",
            "이 앱을 ⌥M 미확인 이동 및 목록에 포함"
        )
    }
    var badgeOpenAppSystemBtn: String {
        pick("系统通知", "System", "通知設定", "알림 설정")
    }
    var badgeRelaunchSyncBtn: String {
        pick("重启同步", "Relaunch", "再起動同期", "재실행 동기화")
    }
    var badgeStatusNotRunning: String {
        pick("未运行", "Not running", "未起動", "실행 안 됨")
    }
    var badgeStatusNoUnread: String {
        pick("运行中 · 暂无未读", "Running · No unread", "稼働中 · 未読なし", "실행 중 · 미확인 없음")
    }
    var badgeStatusNeedsAccessibility: String {
        pick("需先授予辅助功能权限", "Accessibility permission required", "アクセシビリティ権限が必要", "손쉬운 사용 권한 필요")
    }
    var badgeStatusStaleDock: String {
        pick("早于程序坞重启，可能不同步红点", "Started before Dock restart", "Dock 再起動前に起動済み", "Dock 재시작 전에 실행됨")
    }
    var badgeStatusHiddenTag: String {
        pick("已在坞巢隐藏", "Hidden in DockNest", "DockNest で非表示", "DockNest에서 숨김")
    }
    func badgeSourceLabel(_ source: BadgeReadSource) -> String {
        switch source {
        case .dockAX:
            return pick("程序坞", "Dock", "Dock", "Dock")
        case .menuBarTitle:
            return pick("菜单栏", "Menu Bar", "メニューバー", "메뉴 막대")
        case .windowTitle:
            return pick("窗口标题", "Window", "ウィンドウ", "창 제목")
        case .demo:
            return pick("演示", "Demo", "デモ", "데모")
        case .none:
            return ""
        }
    }
    func badgeStatusLiveReading(_ label: String, source: BadgeReadSource) -> String {
        let src = badgeSourceLabel(source)
        if src.isEmpty {
            return pick("当前红点 \(label)", "Badge \(label)", "バッジ \(label)", "배지 \(label)")
        }
        return pick("红点 \(label) · 来源：\(src)", "Badge \(label) · \(src)", "バッジ \(label) · \(src)", "배지 \(label) · \(src)")
    }
    var toastBadgePrefsReset: String {
        pick(
            "已恢复全部应用默认红点设置",
            "Restored default badge settings for all apps",
            "すべてのアプリのバッジ設定を初期化しました",
            "모든 앱의 배지 설정을 기본값으로 복원했습니다"
        )
    }
    var toastBadgeDiagnosticsRefreshed: String {
        pick(
            "已刷新全部应用红点诊断",
            "Refreshed badge diagnostics",
            "バッジ診断を更新しました",
            "배지 진단을 새로고침했습니다"
        )
    }
    func toastAppRelaunched(_ name: String) -> String {
        pick(
            "已重启「\(name)」以重新同步红点",
            "Relaunched \(name) to re-sync badges",
            "「\(name)」を再起動してバッジを再同期しました",
            "\(name) 앱을 재실행하여 배지를 다시 동기화했습니다"
        )
    }
    func toastAppRelaunchWaiting(_ name: String) -> String {
        pick(
            "「\(name)」等待退出确认，请在应用中确认退出后重新打开",
            "\(name) is waiting for quit confirmation — confirm quit then reopen",
            "「\(name)」の終了確認待ちです。終了後に再度開いてください",
            "\(name) 종료 확인 대기 중입니다. 앱에서 종료 확인 후 다시 열어주세요"
        )
    }
}
