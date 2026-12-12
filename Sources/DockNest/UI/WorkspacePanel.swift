import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class WorkspaceState: ObservableObject {
    @Published var tab: WorkspaceTab = .search
    @Published var query = ""
    @Published var selected = 0
    @Published var installed: [InstalledAppInfo] = []
    @Published var recent: [String] = []
    @Published var files: [URL] = []
    @Published var sceneName = ""
    @Published var preview: String?
    @Published var scanning = false
    var scannedAt = Date.distantPast

    func addFiles(_ urls: [URL]) {
        for url in urls where url.isFileURL && !files.contains(url.standardizedFileURL) { files.append(url.standardizedFileURL) }
    }

    func remember(_ id: String) {
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        recent = Array(recent.prefix(30))
    }

    struct Result: Identifiable {
        let id: String
        let name: String
        let path: String
        let badge: String?
    }

    func results(_ store: DockNestStore) -> [Result] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if tab == .unread {
            return store.orderedUnreadApps().filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) }
                .map { Result(id: $0.id, name: $0.name, path: $0.appPath, badge: $0.displayBadgeText) }
        }
        let all = Set(store.config.folders.flatMap { $0.apps.map(\.id) })
        let hidden = all.subtracting(store.visibleFolders.flatMap { $0.apps.map(\.id) })
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let items = installed.filter { app in
            if tab != .search && hidden.contains(app.id) { return false }
            if tab == .running && !running.contains(app.id) { return false }
            if tab == .recent && !recent.contains(app.id) { return false }
            return text.isEmpty || [app.name, app.rawFileName, app.bundleIdentifier].contains { $0.localizedCaseInsensitiveContains(text) }
        }.map { Result(id: $0.id, name: $0.name, path: $0.appPath, badge: nil) }
        if tab != .recent { return items }
        return items.sorted { (recent.firstIndex(of: $0.id) ?? 30) < (recent.firstIndex(of: $1.id) ?? 30) }
    }
}

@MainActor
final class WorkspaceController: NSObject, NSWindowDelegate {
    private let store: DockNestStore
    let state = WorkspaceState()
    private var panel: NSPanel?
    private var monitor: Any?
    private var observer: NSObjectProtocol?

    init(store: DockNestStore) {
        self.store = store
        super.init()
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular, let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
            Task { @MainActor in self?.state.remember(id) }
        }
    }

    deinit {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    func show(_ tab: WorkspaceTab) {
        state.query = ""
        state.selected = 0
        state.tab = tab
        if !state.scanning, Date().timeIntervalSince(state.scannedAt) > 30 {
            state.scanning = true
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let apps = AppCatalog.scanInstalledApps()
                DispatchQueue.main.async { [weak self] in
                    self?.state.installed = apps
                    self?.state.scannedAt = Date()
                    self?.state.scanning = false
                }
            }
        }
        if panel == nil {
            let win = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 544, height: 460), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
            win.title = "DockNest"
            win.isReleasedWhenClosed = false
            win.level = .floating
            win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            win.delegate = self
            win.contentViewController = NSHostingController(rootView: WorkspaceView(store: store, state: state, open: { [weak self] item in self?.activate(item) }))
            win.center()
            panel = win
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.panel?.isKeyWindow == true else { return event }
                if let client = self.panel?.firstResponder as? NSTextInputClient, client.hasMarkedText() { return event }
                if event.keyCode == 53 { self.panel?.orderOut(nil); return nil }
                guard self.state.tab != .shelf, self.state.tab != .scenes, [125, 126, 36, 76].contains(event.keyCode) else { return event }
                let rows = self.state.results(self.store)
                guard !rows.isEmpty else { return nil }
                if event.keyCode == 36 || event.keyCode == 76 {
                    if rows.indices.contains(self.state.selected) { self.activate(rows[self.state.selected]) }
                } else {
                    self.state.selected = (self.state.selected + (event.keyCode == 125 ? 1 : -1) + rows.count) % rows.count
                }
                return nil
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        if tab == .search || tab == .unread {
            DispatchQueue.main.async { [weak self] in
                guard let win = self?.panel, let root = win.contentView else { return }
                func field(in view: NSView) -> NSTextField? {
                    if let field = view as? NSTextField, field.isEditable { return field }
                    for child in view.subviews { if let found = field(in: child) { return found } }
                    return nil
                }
                if let input = field(in: root) { win.makeFirstResponder(input) }
            }
        }
    }

    private func activate(_ item: WorkspaceState.Result) {
        store.activateApp(bundleIdentifier: item.id, appPath: item.path) { [weak self] in
            self?.state.remember(item.id)
            self?.panel?.orderOut(nil)
        }
    }
}

struct WorkspaceView: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: WorkspaceState
    let open: (WorkspaceState.Result) -> Void
    private var t: L10n { store.l10n }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: $state.tab) {
                ForEach(WorkspaceTab.allCases, id: \.self) { tab in Text(tab.label(t)).tag(tab) }
            }.labelsHidden().pickerStyle(.segmented)
                .onChange(of: state.tab) { _ in state.query = ""; state.selected = 0 }
            switch state.tab {
            case .shelf: shelf
            case .scenes: scenes
            default: list
            }
            Divider()
            HStack {
                Text(store.launchFailure ?? (state.tab == .shelf ? t.pick("仅保留引用，退出时清空", "References only, cleared on quit", "終了時に参照を消去", "종료하면 참조 삭제") : (state.tab == .scenes ? "Esc" : "↑ ↓   ↩    Esc")))
                    .font(.caption).foregroundColor(store.launchFailure == nil ? .secondary : .primary).lineLimit(2)
                Spacer()
                Button(t.undoTitle) { store.undoLayout() }.disabled(!store.canUndoLayout)
            }
        }.padding(18).frame(width: 544, height: 460)
            .background(Color(nsColor: .windowBackgroundColor))
    }

    private var list: some View {
        let rows = state.results(store)
        return VStack {
            TextField(t.pick("搜索应用", "Search apps", "アプリを検索", "앱 검색"), text: $state.query)
                .textFieldStyle(.roundedBorder).onChange(of: state.query) { _ in state.selected = 0 }
            if rows.isEmpty {
                Spacer()
                Text(state.scanning && state.tab != .unread ? "…" : t.pick("暂无匹配项", "No matches", "該当なし", "결과 없음")).foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                                Button { open(item) } label: {
                                    HStack {
                                        Image(nsImage: AppCatalog.icon(forAppPath: item.path)).resizable().frame(width: 30, height: 30)
                                        Text(item.name).lineLimit(1)
                                        Spacer()
                                        if let badge = item.badge { Text(badge).foregroundStyle(.white).padding(.horizontal, 7).background(.red, in: Capsule()) }
                                    }.padding(7).contentShape(Rectangle())
                                        .background(index == state.selected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                }.buttonStyle(.plain).id(index)
                            }
                        }
                    }.onChange(of: state.selected) { index in proxy.scrollTo(index) }
                        .onChange(of: rows.map(\.id)) { _ in state.selected = 0 }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var shelf: some View {
        VStack {
            Label(t.pick("拖入文件，再拖到目标应用", "Drop files here, then drag to an app", "ファイルを置いてアプリへドラッグ", "파일을 놓은 뒤 앱으로 드래그"), systemImage: "tray.and.arrow.down")
                .frame(maxWidth: .infinity).padding(18)
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.secondary, style: StrokeStyle(lineWidth: 1, dash: [4])))
            ScrollView {
                ForEach(state.files, id: \.self) { url in
                    HStack {
                        Label(url.lastPathComponent, systemImage: "doc").lineLimit(1).help(url.path)
                            .onDrag { NSItemProvider(object: url as NSURL) }
                        Spacer()
                        Button { state.files.removeAll { $0 == url } } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain)
                    }.padding(8)
                }
            }
        }.contentShape(Rectangle()).onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            extractDroppedFileURLs(from: providers) { state.addFiles($0) }
            return !providers.isEmpty
        }
    }

    private func displaySummary(_ layout: SceneLayout?) -> String {
        guard let layout else { return t.pick("沿用当前屏幕设置", "Use current display settings", "現在の画面設定を使用", "현재 화면 설정 사용") }
        let mode = t.dockDisplayModeName(layout.displayMode)
        guard layout.displayMode == .specificScreen, let id = layout.displayID else { return mode }
        let name = CustomDockController.connectedDisplays().first { $0.id == id }?.name
        return mode + " · " + (name ?? t.pick("未连接", "Disconnected", "未接続", "연결 끊김"))
    }

    private var scenes: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TextField(t.pick("场景名称", "Scene name", "シーン名", "장면 이름"), text: $state.sceneName)
                    Button(t.pick("另存当前布局", "Save layout as", "現在の配置を保存", "현재 배치 저장")) {
                        store.saveScene(named: state.sceneName)
                        state.sceneName = ""
                    }.disabled(state.sceneName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text(t.pick("智能文件夹会随未读、运行状态和最近使用自动更新。", "Unread, Running and Recent update automatically.", "未読・実行中・最近は自動更新", "읽지 않음, 실행 중, 최근은 자동으로 업데이트됩니다.")).foregroundStyle(.secondary).font(.caption)
                Button(t.focusProfileAll) { store.setActiveProfile(nil) }
                ForEach(store.config.focusProfiles) { profile in
                    HStack {
                        Label(profile.name, systemImage: profile.symbolName)
                        Spacer()
                        Button(t.pick("预览", "Preview", "プレビュー", "미리보기")) { state.preview = profile.id }
                        Button(store.config.activeProfileID == profile.id ? "✓" : t.ctxSwitchProfile) { store.setActiveProfile(profile.id) }
                    }
                    if profile.id == state.preview {
                        let layout = store.config.workspace.layouts[profile.id]
                        let titles = store.entries(for: profile).map(\.title)
                        Text(titles.joined(separator: "  ›  ")).font(.callout)
                        let hidden = store.config.folders.filter { profile.hiddenFolderIDs.contains($0.id) }.map { "◌ " + $0.name }
                        Text(([displaySummary(layout)] + hidden).joined(separator: "  ·  "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Divider()
                Text(t.pick("副屏程序坞 · 为不同屏幕分配场景", "Additional displays · assign a profile", "サブ画面のシーン", "보조 화면 장면")).font(.headline)
                ForEach(CustomDockController.connectedDisplays()) { screen in
                    Picker(screen.name, selection: Binding(get: { store.config.workspace.screenProfiles[String(screen.id)] ?? "" }, set: { store.assignScreen(screen.id, profile: $0.isEmpty ? nil : $0) })) {
                        Text(t.pick("关闭", "Off", "オフ", "끄기")).tag("")
                        ForEach(store.config.focusProfiles) { Text($0.name).tag($0.id) }
                    }
                }
                Text(t.pick("仅在主程序坞未占用的屏幕显示。", "Shown only where the main Dock is absent.", "メイン Dock のない画面のみ", "메인 Dock이 없는 화면에만 표시")).font(.caption).foregroundStyle(.secondary)
                Toggle(t.pick("相邻图标放大", "Magnify neighbors", "隣のアイコンも拡大", "인접 아이콘 확대"), isOn: Binding(get: { store.config.workspace.wave }, set: { _ in store.toggleWave() }))
                Toggle("⌥⇧Space · " + WorkspaceTab.search.label(t), isOn: Binding(get: { store.config.workspace.searchHotKey }, set: { _ in store.toggleSearchShortcut() }))
            }.padding(5)
        }
    }
}

extension DockMainEntry {
    var title: String {
        switch self { case .folder(let folder): return folder.name
        case .app(let app): return app.name }
    }
}

extension L10n {
    var undoTitle: String { pick("撤销布局", "Undo layout", "配置を戻す", "배치 실행 취소") }
    var workspaceTitle: String { pick("搜索与布局", "Search & layout", "検索と配置", "검색 및 배치") }
}

extension WorkspaceTab {
    func label(_ t: L10n) -> String {
        switch self {
        case .search: return t.pick("搜索", "Search", "検索", "검색")
        case .unread: return t.pick("未读速览", "Unread", "未読", "읽지 않음")
        case .running: return t.pick("运行中", "Running", "実行中", "실행 중")
        case .recent: return t.pick("最近", "Recent", "最近", "최근")
        case .shelf: return t.pick("文件暂存", "Shelf", "一時保管", "임시 보관")
        case .scenes: return t.pick("布局", "Layouts", "配置", "배치")
        }
    }
}
