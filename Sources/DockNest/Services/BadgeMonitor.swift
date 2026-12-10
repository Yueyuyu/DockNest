import AppKit
import ApplicationServices
import Combine
import Foundation

@MainActor
final class DockNestStore: ObservableObject {
    @Published var config: DockNestAppConfig
    @Published var selectedFolderID: String?
    @Published var trackedAppsByFolder: [String: [TrackedApp]] = [:]
    @Published var dockMainEntries: [DockMainEntry] = []
    @Published var dockPinnedApps: [DockAppItem] = []
    @Published var dockRunningApps: [DockAppItem] = []
    @Published var isAccessibilityGranted: Bool = false
    @Published var isDemoMode: Bool = false
    @Published var launchAtLogin: Bool = LaunchAtLoginManager.isEnabled
    @Published var lastActionMessage: String?
    @Published var bouncingFolderID: String?
    @Published var isTransitioningTakeover: Bool = false
    var isDraggingDockItem: Bool = false
    /// Invoked by CustomDockController to coordinate zero-overlap fade/slide animations during Dock takeover & restore.
    var onTakeoverTransitionRequested: ((Bool) -> Void)?

    private var demoCounts: [String: Int] = [:]
    private var previousTotalUnreadByFolder: [String: Int] = [:]
    private var hasPromptedAccessibilityInSession: Bool = false
    private var timer: Timer?

    var l10n: L10n { L10n(config.language) }

    init() {
        var loaded = Self.loadConfigFromDisk()
        // Always start safely in preview mode unless takeover is actively persisted & wanted;
        // if takeover was saved, sync with actual backup state.
        if loaded.takeoverNativeDock && !NativeDockTakeoverManager.isTakeoverActive {
            loaded.takeoverNativeDock = false
        }
        self.config = loaded

        if config.folders.isEmpty {
            config.folders = AppCatalog.defaultSuggestedFolders(l10n: L10n(config.language))
            saveConfig()
        }

        self.selectedFolderID = config.folders.first?.id
        refreshNow()
        startPolling()
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Folder Accessors

    var activeFolder: FolderGroupConfig? {
        config.folders.first(where: { $0.id == selectedFolderID }) ?? config.folders.first
    }

    func trackedApps(for folderID: String) -> [TrackedApp] {
        trackedAppsByFolder[folderID] ?? []
    }

    var activeTrackedApps: [TrackedApp] {
        guard let id = activeFolder?.id else { return [] }
        return trackedApps(for: id)
    }

    func folderHasRunningApp(_ folderID: String) -> Bool {
        trackedApps(for: folderID).contains { $0.isRunning }
    }

    func dockBadgeSummary(for folderID: String) -> String? {
        let apps = trackedApps(for: folderID)
        let total = apps.reduce(0) { $0 + $1.unreadCount }
        if total > 0 {
            return total > 99 ? "99+" : "\(total)"
        }
        if apps.contains(where: { $0.unreadCount == 0 && $0.hasUnreadDot }) {
            return "•"
        }
        return nil
    }

    var activeDockBadgeSummary: String? {
        guard let id = activeFolder?.id else { return nil }
        return dockBadgeSummary(for: id)
    }

    // MARK: - Single-Process Real-Time Polling Engine

    func startPolling() {
        timer?.invalidate()
        let interval = max(0.8, min(config.pollIntervalSeconds, 10.0))
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshNow()
            }
        }
    }

    func refreshNow() {
        let trusted = AXIsProcessTrusted()
        if isAccessibilityGranted != trusted {
            isAccessibilityGranted = trusted
        }

        let dockData = trusted ? Self.readDockBadges() : DockBadgeSnapshot(byBundleID: [:], byTitle: [:])
        let runningApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let runningBundleIDs = Set(runningApps.compactMap { $0.bundleIdentifier })

        // 1. Update every folder's child apps + live unread counts
        var groupedBundleIDs = Set<String>()
        var nextFolderMap: [String: [TrackedApp]] = [:]

        for folder in config.folders {
            var list: [TrackedApp] = []
            for entry in folder.apps {
                groupedBundleIDs.insert(entry.bundleIdentifier)
                let isRunning = runningBundleIDs.contains(entry.bundleIdentifier)
                let rawLabel: String?
                if isDemoMode {
                    let simulated = demoCounts[entry.bundleIdentifier] ?? 0
                    rawLabel = simulated > 0 ? "\(simulated)" : nil
                } else {
                    rawLabel = dockData.byBundleID[entry.bundleIdentifier]
                        ?? dockData.byTitle[entry.name.lowercased()]
                }
                let parsed = BadgeParser.parse(rawLabel)
                list.append(
                    TrackedApp(
                        bundleIdentifier: entry.bundleIdentifier,
                        name: entry.name,
                        appPath: entry.appPath,
                        badgeLabel: parsed.cleanLabel,
                        unreadCount: parsed.count,
                        hasUnreadDot: parsed.hasDot,
                        isRunning: isRunning
                    )
                )
            }
            nextFolderMap[folder.id] = list

            // Trigger gentle visual bounce animation on our Liquid Glass Dock when unread increases
            let currentTotal = list.reduce(0) { $0 + $1.unreadCount } + (list.contains(where: { $0.hasUnreadDot }) ? 1 : 0)
            let prevTotal = previousTotalUnreadByFolder[folder.id] ?? currentTotal
            if folder.bounceOnNewBadge && currentTotal > prevTotal {
                triggerFolderBounce(folder.id)
            }
            previousTotalUnreadByFolder[folder.id] = currentTotal
        }

        trackedAppsByFolder = nextFolderMap

        // 2. Build Liquid Glass Dock's pinned apps (read-only mirror of native Dock persistent-apps,
        //    automatically HIDING all apps that belong to any DockNest folder!)
        let nativePinnedPaths = DockPersistenceManager.orderedPinnedAppPaths()
        var pinnedItems: [DockAppItem] = []
        var shownBundleIDs = Set<String>(["com.apple.finder"])

        for path in nativePinnedPaths {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let url = URL(fileURLWithPath: path)
            guard let bundle = Bundle(url: url),
                  let bid = bundle.bundleIdentifier,
                  !bid.isEmpty,
                  !bid.hasPrefix("dev.docknest."),
                  !bid.hasPrefix("dev.badgefolder."),
                  !groupedBundleIDs.contains(bid),
                  !shownBundleIDs.contains(bid) else {
                continue
            }
            shownBundleIDs.insert(bid)

            let rawName = url.deletingPathExtension().lastPathComponent
            let name = AppCatalog.localizedAppName(for: url, bundle: bundle, fallback: rawName)
            let rawLabel = dockData.byBundleID[bid] ?? dockData.byTitle[name.lowercased()]
            let parsed = BadgeParser.parse(rawLabel)
            let badgeText: String? = parsed.count > 0
                ? (parsed.count > 99 ? "99+" : "\(parsed.count)")
                : (parsed.hasDot ? "•" : nil)

            pinnedItems.append(
                DockAppItem(
                    bundleIdentifier: bid,
                    name: name,
                    appPath: path,
                    isPinned: true,
                    isRunning: runningBundleIDs.contains(bid),
                    badgeText: badgeText,
                    hasAnyUnread: parsed.count > 0 || parsed.hasDot
                )
            )
        }

        // 3. Build currently running unpinned apps (ALSO automatically HIDING all apps inside any DockNest folder!)
        var runningItems: [DockAppItem] = []
        for app in runningApps {
            guard let bid = app.bundleIdentifier,
                  !bid.isEmpty,
                  !bid.hasPrefix("dev.docknest."),
                  !bid.hasPrefix("dev.badgefolder."),
                  !groupedBundleIDs.contains(bid),
                  !shownBundleIDs.contains(bid),
                  let url = app.bundleURL else {
                continue
            }
            shownBundleIDs.insert(bid)

            let path = url.standardizedFileURL.path
            let bundle = Bundle(url: url)
            let rawName = url.deletingPathExtension().lastPathComponent
            let name = bundle.map { AppCatalog.localizedAppName(for: url, bundle: $0, fallback: rawName) } ?? (app.localizedName ?? rawName)
            let rawLabel = dockData.byBundleID[bid] ?? dockData.byTitle[name.lowercased()]
            let parsed = BadgeParser.parse(rawLabel)
            let badgeText: String? = parsed.count > 0
                ? (parsed.count > 99 ? "99+" : "\(parsed.count)")
                : (parsed.hasDot ? "•" : nil)

            runningItems.append(
                DockAppItem(
                    bundleIdentifier: bid,
                    name: name,
                    appPath: path,
                    isPinned: false,
                    isRunning: true,
                    badgeText: badgeText,
                    hasAnyUnread: parsed.count > 0 || parsed.hasDot
                )
            )
        }

        if pinnedItems != dockPinnedApps {
            dockPinnedApps = pinnedItems
        }
        if runningItems != dockRunningApps {
            dockRunningApps = runningItems
        }

        // 4. Merge folders + pinned apps into one unified sortable list respecting config.dockItemOrder
        if !isDraggingDockItem {
            let builtMain = buildOrderedMainEntries(folders: config.folders, pinnedApps: pinnedItems)
            if builtMain != dockMainEntries {
                dockMainEntries = builtMain
            }
        }
    }

    private func buildOrderedMainEntries(folders: [FolderGroupConfig], pinnedApps: [DockAppItem]) -> [DockMainEntry] {
        var lookup: [String: DockMainEntry] = [:]
        var defaultOrder: [String] = []

        for f in folders {
            let key = "folder:\(f.id)"
            lookup[key] = .folder(f)
            defaultOrder.append(key)
        }
        for a in pinnedApps {
            let key = "app:\(a.bundleIdentifier)"
            lookup[key] = .app(a)
            defaultOrder.append(key)
        }

        var result: [DockMainEntry] = []
        var seen = Set<String>()

        for key in config.dockItemOrder {
            if let entry = lookup[key], !seen.contains(key) {
                result.append(entry)
                seen.insert(key)
            }
        }
        for key in defaultOrder where !seen.contains(key) {
            if let entry = lookup[key] {
                result.append(entry)
                seen.insert(key)
            }
        }
        return result
    }

    func reorderDockMainEntry(sourceID: String, targetID: String) {
        guard sourceID != targetID else { return }
        var ids = dockMainEntries.map { $0.id }
        guard let fromIdx = ids.firstIndex(of: sourceID),
              let toIdx = ids.firstIndex(of: targetID) else {
            return
        }
        let moved = ids.remove(at: fromIdx)
        ids.insert(moved, at: toIdx)

        config.dockItemOrder = ids
        dockMainEntries = buildOrderedMainEntries(folders: config.folders, pinnedApps: dockPinnedApps)
        saveConfig()
    }

    /// Zero-I/O in-memory move called during live 120fps drag gestures.
    func moveDockMainEntryInMemory(from fromIdx: Int, to toIdx: Int) {
        guard fromIdx != toIdx,
              fromIdx >= 0, fromIdx < dockMainEntries.count,
              toIdx >= 0, toIdx < dockMainEntries.count else {
            return
        }
        let item = dockMainEntries.remove(at: fromIdx)
        dockMainEntries.insert(item, at: toIdx)
        config.dockItemOrder = dockMainEntries.map { $0.id }
    }

    /// Persists the final drag order once the user releases the mouse button.
    func commitDockOrder() {
        config.dockItemOrder = dockMainEntries.map { $0.id }
        saveConfig()
    }

    private func triggerFolderBounce(_ folderID: String) {
        bouncingFolderID = folderID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            if self?.bouncingFolderID == folderID {
                self?.bouncingFolderID = nil
            }
        }
    }

    // MARK: - Accessibility & Native Dock Takeover

    func requestAccessibilityPermission() {
        if !hasPromptedAccessibilityInSession {
            hasPromptedAccessibilityInSession = true
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func setTakeoverNativeDock(_ enabled: Bool) {
        guard !isTransitioningTakeover else { return }
        if let coordinator = onTakeoverTransitionRequested {
            coordinator(enabled)
            return
        }
        config.takeoverNativeDock = enabled
        saveConfig()
        if enabled {
            NativeDockTakeoverManager.enableTakeoverAsync {}
        } else {
            NativeDockTakeoverManager.restoreNativeDockAsync {}
        }
    }

    func setDockIconSize(_ size: Double) {
        config.dockIconSize = max(32, min(size, 68))
        saveConfig()
    }

    func setDockIconSpacing(_ spacing: Double) {
        config.dockIconSpacing = max(0, min(round(spacing), 16))
        saveConfig()
    }

    func setDockSurfaceTint(_ tint: DockSurfaceTint) {
        config.dockSurfaceTint = tint
        saveConfig()
    }

    func setDockBackgroundOpacity(_ opacity: Double) {
        config.dockBackgroundOpacity = max(0.05, min(opacity, 1.0))
        saveConfig()
    }

    func resetAppearanceDefaults() {
        config.dockIconSize = 48
        config.dockIconSpacing = 0
        config.dockSurfaceTint = .darkSmoke
        config.dockBackgroundOpacity = 0.58
        saveConfig()
        lastActionMessage = l10n.appearanceResetDone
    }

    func factoryResetAll() {
        NativeDockTakeoverManager.restoreNativeDock()
        demoCounts.removeAll()
        isDemoMode = false
        let currentLang = config.language
        var fresh = DockNestAppConfig.empty
        fresh.language = currentLang
        fresh.folders = AppCatalog.defaultSuggestedFolders(l10n: L10n(currentLang))
        config = fresh
        selectedFolderID = fresh.folders.first?.id
        saveConfig()
        refreshNow()
    }

    // MARK: - App & System Actions

    func activateApp(bundleIdentifier: String, appPath: String) {
        if isDemoMode {
            demoCounts[bundleIdentifier] = 0
            refreshNow()
        }

        let url = URL(fileURLWithPath: appPath)
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            running.unhide()
            running.activate(options: [.activateIgnoringOtherApps])
        }
        let openConfig = NSWorkspace.OpenConfiguration()
        openConfig.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: openConfig, completionHandler: nil)
    }

    func activateApp(_ app: TrackedApp) {
        activateApp(bundleIdentifier: app.bundleIdentifier, appPath: app.appPath)
    }

    func quitApp(bundleIdentifier: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier) {
            app.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.refreshNow()
        }
    }

    func openFinder() {
        if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            finder.activate(options: [.activateIgnoringOtherApps])
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        NSWorkspace.shared.open(home)
    }

    func openTrash() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        NSWorkspace.shared.open(trashURL)
    }

    // MARK: - Folder & App Mutations

    func setLanguage(_ language: AppLanguage) {
        config.language = language
        saveConfig()
    }

    func completeOnboarding(initialFolders: [FolderGroupConfig]) {
        if !initialFolders.isEmpty {
            config.folders = initialFolders
            selectedFolderID = initialFolders.first?.id
        }
        config.showCustomDock = true
        config.hasCompletedOnboarding = true
        saveConfig()
        refreshNow()
    }

    func createFolder(name: String, theme: FolderGlassTheme = .frost, symbol: String = "folder.fill") -> FolderGroupConfig {
        let folder = FolderGroupConfig.makeDefault(name: name, theme: theme, symbolName: symbol, apps: [])
        config.folders.append(folder)
        if !config.dockItemOrder.isEmpty {
            let folderKey = "folder:\(folder.id)"
            // Insert right after the last existing folder in dockItemOrder
            if let lastFolderIdx = config.dockItemOrder.lastIndex(where: { $0.hasPrefix("folder:") }) {
                config.dockItemOrder.insert(folderKey, at: lastFolderIdx + 1)
            } else {
                config.dockItemOrder.insert(folderKey, at: 0)
            }
        }
        selectedFolderID = folder.id
        saveConfig()
        refreshNow()
        return folder
    }

    func deleteFolder(id: String) {
        config.folders.removeAll { $0.id == id }
        config.dockItemOrder.removeAll { $0 == "folder:\(id)" }
        if selectedFolderID == id {
            selectedFolderID = config.folders.first?.id
        }
        saveConfig()
        refreshNow()
    }

    func updateFolder(_ updated: FolderGroupConfig) {
        guard let idx = config.folders.firstIndex(where: { $0.id == updated.id }) else { return }
        config.folders[idx] = updated
        saveConfig()
        refreshNow()
    }

    func addApp(bundleIdentifier: String, name: String, appPath: String, toFolderID folderID: String) {
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        guard !config.folders[idx].apps.contains(where: { $0.bundleIdentifier == bundleIdentifier }) else { return }
        config.folders[idx].apps.append(
            StoredAppEntry(bundleIdentifier: bundleIdentifier, name: name, appPath: appPath)
        )
        saveConfig()
        refreshNow()
    }

    func addApp(_ app: InstalledAppInfo, toFolderID folderID: String) {
        addApp(bundleIdentifier: app.bundleIdentifier, name: app.name, appPath: app.appPath, toFolderID: folderID)
    }

    func removeApp(bundleIdentifier: String, fromFolderID folderID: String) {
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        config.folders[idx].apps.removeAll { $0.bundleIdentifier == bundleIdentifier }
        demoCounts.removeValue(forKey: bundleIdentifier)
        saveConfig()
        refreshNow()
    }

    func reorderApp(sourceBundleID: String, targetBundleID: String, inFolderID folderID: String) {
        guard sourceBundleID != targetBundleID,
              let idx = config.folders.firstIndex(where: { $0.id == folderID }),
              let fromIdx = config.folders[idx].apps.firstIndex(where: { $0.bundleIdentifier == sourceBundleID }),
              let toIdx = config.folders[idx].apps.firstIndex(where: { $0.bundleIdentifier == targetBundleID }) else {
            return
        }
        let item = config.folders[idx].apps.remove(at: fromIdx)
        config.folders[idx].apps.insert(item, at: toIdx)
        saveConfig()
        refreshNow()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLoginManager.setEnabled(enabled)
        launchAtLogin = LaunchAtLoginManager.isEnabled
    }

    func simulateIncomingMessage(forFolderID folderID: String? = nil) {
        isDemoMode = true
        let targetFolder = folderID.flatMap { id in config.folders.first(where: { $0.id == id }) } ?? activeFolder
        guard let folder = targetFolder, let chosen = folder.apps.randomElement() else { return }
        demoCounts[chosen.bundleIdentifier, default: 0] += Int.random(in: 1...3)
        refreshNow()
    }

    func exitDemoMode() {
        isDemoMode = false
        demoCounts.removeAll()
        refreshNow()
    }

    // MARK: - Persistence (Backward-compatible decoding)

    func commitTakeoverState(_ enabled: Bool) {
        config.takeoverNativeDock = enabled
        saveConfig()
    }

    private func saveConfig() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: SharedPaths.configFileURL, options: .atomic)
        } catch {
            // Ignore write errors
        }
    }

    private struct LegacyCompatConfig: Decodable {
        var hasCompletedOnboarding: Bool?
        var showCustomDock: Bool?
        var takeoverNativeDock: Bool?
        var dockIconSize: Double?
        var dockIconSpacing: Double?
        var dockSurfaceTint: DockSurfaceTint?
        var dockBackgroundOpacity: Double?
        var pollIntervalSeconds: Double?
        var language: AppLanguage?
        var folders: [FolderGroupConfig]?
        var dockItemOrder: [String]?
    }

    private static func loadConfigFromDisk() -> DockNestAppConfig {
        guard let data = try? Data(contentsOf: SharedPaths.configFileURL) else {
            return .empty
        }
        if let decoded = try? JSONDecoder().decode(DockNestAppConfig.self, from: data) {
            return decoded
        }
        if let legacy = try? JSONDecoder().decode(LegacyCompatConfig.self, from: data) {
            return DockNestAppConfig(
                hasCompletedOnboarding: legacy.hasCompletedOnboarding ?? false,
                showCustomDock: legacy.showCustomDock ?? true,
                takeoverNativeDock: legacy.takeoverNativeDock ?? false,
                dockIconSize: legacy.dockIconSize ?? 48,
                dockIconSpacing: legacy.dockIconSpacing ?? 0,
                dockSurfaceTint: legacy.dockSurfaceTint ?? .darkSmoke,
                dockBackgroundOpacity: legacy.dockBackgroundOpacity ?? 0.58,
                pollIntervalSeconds: legacy.pollIntervalSeconds ?? 1.5,
                language: legacy.language ?? .system,
                folders: legacy.folders ?? [],
                dockItemOrder: legacy.dockItemOrder ?? []
            )
        }
        return .empty
    }

    // MARK: - Accessibility Dock Badge Reader

    private struct DockBadgeSnapshot {
        let byBundleID: [String: String]
        let byTitle: [String: String]
    }

    private static func readDockBadges() -> DockBadgeSnapshot {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return DockBadgeSnapshot(byBundleID: [:], byTitle: [:])
        }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        guard let children = copyAttribute(dockElement, attribute: kAXChildrenAttribute as String) as? [AXUIElement] else {
            return DockBadgeSnapshot(byBundleID: [:], byTitle: [:])
        }

        var byBundleID: [String: String] = [:]
        var byTitle: [String: String] = [:]

        for child in children {
            guard let listItems = copyAttribute(child, attribute: kAXChildrenAttribute as String) as? [AXUIElement] else {
                continue
            }
            for item in listItems {
                guard let statusLabel = copyAttribute(item, attribute: "AXStatusLabel") as? String,
                      !statusLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }

                if let urlValue = copyAttribute(item, attribute: "AXURL") as? URL,
                   let bundle = Bundle(url: urlValue),
                   let bundleID = bundle.bundleIdentifier {
                    byBundleID[bundleID] = statusLabel
                }

                if let title = copyAttribute(item, attribute: kAXTitleAttribute as String) as? String,
                   !title.isEmpty {
                    byTitle[title.lowercased()] = statusLabel
                }
            }
        }

        return DockBadgeSnapshot(byBundleID: byBundleID, byTitle: byTitle)
    }

    private static func copyAttribute(_ element: AXUIElement, attribute: String) -> AnyObject? {
        var value: AnyObject?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return status == .success ? value : nil
    }
}
