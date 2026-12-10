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

    private func pick(_ zh: String, _ en: String, _ ja: String, _ ko: String) -> String {
        switch lang {
        case .zh: return zh
        case .en: return en
        case .ja: return ja
        case .ko: return ko
        }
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
        pick("已收纳 \(count) 个应用（前 4 个映射至封面四格）", "\(count) Apps (Top 4 shown on cover)", "\(count) 個のアプリ（先頭 4 件をカバー表示）", "앱 \(count)개 (상위 4개 커버 표시)")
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
        pick("封面 #\(index)", "Cover #\(index)", "カバー #\(index)", "커버 #\(index)")
    }
    var gridSlot: String { pick("收起项", "Grid", "グリッド", "그리드") }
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
            "已隐藏系统原生程序坞；点击右侧按钮或退出 DockNest 即可 100% 原样恢复。",
            "Native Dock is auto-hidden and automatically restores whenever you quit DockNest.",
            "純正 Dock は非表示中です。終了またはボタンでいつでも元に戻せます。",
            "기본 Dock이 숨겨져 있으며 종료하거나 복원 버튼을 누르면 즉시 원래대로 돌아옵니다."
        )
    }
    var hiddenInFolderBadge: String {
        pick("已收进文件夹，不再在底部重复出现", "Collapsed inside folder, hidden from main bar", "フォルダ内に統合済み", "폴더에 통합됨")
    }

    // Settings Tab & Appearance & Reset
    var settingsTabTitle: String { pick("外观与设置", "Settings", "外観と設定", "외관 및 설정") }
    var dockAppearanceTitle: String { pick("底部程序坞外观", "Dock Bar Appearance", "Dock バー外観", "하단 Dock 외관") }
    var popoverAppearanceTitle: String { pick("文件夹弹窗外观", "Folder Popover Appearance", "フォルダポップオーバー外観", "폴더 팝오버 외관") }
    var backgroundTintLabel: String { pick("背景色调", "Surface Tint", "背景トーン", "배경 톤") }
    var opacityLabel: String { pick("背景透明度", "Opacity", "不透明度", "불투명도") }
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
    var appearanceResetDone: String { pick("已恢复默认背景色、透明度与图标大小", "Appearance reset to defaults", "外観を初期値に戻しました", "외관이 기본값으로 복원되었습니다") }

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
}
