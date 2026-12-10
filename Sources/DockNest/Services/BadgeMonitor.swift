import AppKit
import ApplicationServices
import Combine
import Foundation

struct DockBadgeSnapshot: Equatable, Sendable {
    let byBundleID: [String: String]
    let byTitle: [String: String]

    static let empty = DockBadgeSnapshot(byBundleID: [:], byTitle: [:])
}

enum DockBadgeReadResult: Equatable, Sendable {
    case success(DockBadgeSnapshot)
    case failed
}

struct RunningAppInfo: Equatable, Sendable {
    let bundleIdentifier: String
    let bundleURL: URL?
    let localizedName: String?
}

@MainActor
final class DockNestStore: ObservableObject {
    typealias TrustChecker = @Sendable () -> Bool
    typealias BadgeReader = @Sendable () -> DockBadgeReadResult
    typealias PinnedPathsReader = @Sendable () -> [String]
    typealias RunningAppsProvider = @MainActor () -> [RunningAppInfo]
    typealias NativeAutohideReader = @Sendable () -> Bool?

    @Published var config: DockNestAppConfig
    @Published var selectedFolderID: String?
    @Published var trackedAppsByFolder: [String: [TrackedApp]] = [:]
    @Published var dockMainEntries: [DockMainEntry] = []
    @Published var dockPinnedApps: [DockAppItem] = []
    @Published var dockRunningApps: [DockAppItem] = []
    @Published var isAccessibilityGranted: Bool = false
    @Published var isBadgeReadDegraded: Bool = false
    @Published var isDemoMode: Bool = false
    @Published var launchAtLogin: Bool = LaunchAtLoginManager.isEnabled
    @Published var lastActionMessage: String?
    @Published var corruptedConfigURL: URL?
    @Published var bouncingFolderID: String?
    @Published var isTransitioningTakeover: Bool = false
    var isDraggingDockItem: Bool = false
    /// Invoked by CustomDockController to coordinate zero-overlap fade/slide animations during Dock takeover & restore.
    var onTakeoverTransitionRequested: ((Bool) -> Void)?

    private let configFileURL: URL
    private let trustChecker: TrustChecker
    private let badgeReader: BadgeReader
    private let pinnedPathsReader: PinnedPathsReader
    private let runningAppsProvider: RunningAppsProvider
    private let nativeAutohideReader: NativeAutohideReader
    private let suggestedFoldersProvider: (L10n) -> [FolderGroupConfig]

    private var demoCounts: [String: Int] = [:]
    private var previousTotalUnreadByFolder: [String: Int] = [:]
    private var lastValidDockSnapshot: DockBadgeSnapshot = .empty
    private var lastKnownPinnedPaths: [String] = []
    private var seededDefaultFolderIDOnMissingConfig: String?
    private var isConfigSaveLockedForCorruption: Bool = false
    private var hasPromptedAccessibilityInSession: Bool = false
    private var isPollInFlight: Bool = false
    private var pendingRefreshRequested: Bool = false
    private var timer: Timer?

    private static let pollQueue = DispatchQueue(label: "dev.docknest.badgePolling", qos: .utility)

    var l10n: L10n { L10n(config.language) }

    init(
        configFileURL: URL = SharedPaths.configFileURL,
        autoStartPolling: Bool = true,
        trustChecker: @escaping TrustChecker = { AXIsProcessTrusted() },
        badgeReader: @escaping BadgeReader = { DockNestStore.readDockBadges() },
        pinnedPathsReader: @escaping PinnedPathsReader = { DockPersistenceManager.orderedPinnedAppPaths() },
        runningAppsProvider: @escaping RunningAppsProvider = { DockNestStore.systemRunningApps() },
        nativeAutohideReader: @escaping NativeAutohideReader = { NativeDockTakeoverManager.isNativeDockAutohideEnabled() },
        suggestedFoldersProvider: @escaping (L10n) -> [FolderGroupConfig] = { AppCatalog.defaultSuggestedFolders(l10n: $0) }
    ) {
        self.configFileURL = configFileURL
        self.trustChecker = trustChecker
        self.badgeReader = badgeReader
        self.pinnedPathsReader = pinnedPathsReader
        self.runningAppsProvider = runningAppsProvider
        self.nativeAutohideReader = nativeAutohideReader
        self.suggestedFoldersProvider = suggestedFoldersProvider

        let loadResult = ConfigStorage.load(from: configFileURL)
        switch loadResult {
        case .missing:
            var fresh = DockNestAppConfig.empty
            let suggested = suggestedFoldersProvider(L10n(fresh.language))
            fresh.folders = suggested
            self.config = fresh
            self.seededDefaultFolderIDOnMissingConfig = suggested.count == 1 ? suggested.first?.id : nil
            self.selectedFolderID = fresh.folders.first?.id
            saveConfig()

        case .loaded(var loaded, _):
            let liveAutohide = nativeAutohideReader()
            if loaded.takeoverNativeDock && (!NativeDockTakeoverManager.isTakeoverActive || liveAutohide == false) {
                loaded.takeoverNativeDock = false
            }
            self.config = loaded
            self.seededDefaultFolderIDOnMissingConfig = nil
            self.selectedFolderID = loaded.folders.first?.id

        case .corrupted(let originalURL, _):
            // Preserve the corrupted file completely untouched on disk; block accidental saves until user recovers.
            self.config = .empty
            self.corruptedConfigURL = originalURL
            self.isConfigSaveLockedForCorruption = true
            self.seededDefaultFolderIDOnMissingConfig = nil
            self.selectedFolderID = nil
        }

        rebuildDerivedState(
            dockData: .empty,
            nativePinnedPaths: lastKnownPinnedPaths,
            runningApps: runningAppsProvider(),
            allowBounce: false
        )

        if autoStartPolling {
            refreshNow()
            startPolling()
        }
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

    // MARK: - Single-Process Background Serial Polling Engine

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
        guard !isTransitioningTakeover else { return }
        if isPollInFlight {
            pendingRefreshRequested = true
            return
        }
        isPollInFlight = true

        let checkTrust = trustChecker
        let readBadges = badgeReader
        let readPinned = pinnedPathsReader
        let readAutohide = nativeAutohideReader

        Self.pollQueue.async { [weak self] in
            let trusted = checkTrust()
            let badgeResult: DockBadgeReadResult = trusted ? readBadges() : .failed
            let pinnedPaths = readPinned()
            let liveAutohide = readAutohide()

            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.applyPollResult(
                    trusted: trusted,
                    badgeResult: badgeResult,
                    nativePinnedPaths: pinnedPaths,
                    runningApps: self.runningAppsProvider(),
                    liveNativeAutohide: liveAutohide
                )
                self.isPollInFlight = false
                if self.pendingRefreshRequested {
                    self.pendingRefreshRequested = false
                    self.refreshNow()
                }
            }
        }
    }

    /// Deterministic state update entry point (used both by background polling and isolated regression tests).
    func applyPollResult(
        trusted: Bool,
        badgeResult: DockBadgeReadResult,
        nativePinnedPaths: [String],
        runningApps: [RunningAppInfo],
        liveNativeAutohide: Bool? = nil
    ) {
        if !isTransitioningTakeover && config.takeoverNativeDock {
            if liveNativeAutohide == false || !NativeDockTakeoverManager.isTakeoverActive {
                config.takeoverNativeDock = false
                saveConfig()
            }
        }
        if isAccessibilityGranted != trusted {
            isAccessibilityGranted = trusted
        }

        let effectiveSnapshot: DockBadgeSnapshot
        if !trusted {
            lastValidDockSnapshot = .empty
            if isBadgeReadDegraded { isBadgeReadDegraded = false }
            effectiveSnapshot = .empty
        } else {
            switch badgeResult {
            case .success(let snapshot):
                lastValidDockSnapshot = snapshot
                if isBadgeReadDegraded { isBadgeReadDegraded = false }
                effectiveSnapshot = snapshot
            case .failed:
                // Retain the last known valid badge snapshot on transient AX errors so
                // unread counts never vanish or falsely bounce when Dock reconnects.
                if !isBadgeReadDegraded { isBadgeReadDegraded = true }
                effectiveSnapshot = lastValidDockSnapshot
            }
        }

        lastKnownPinnedPaths = nativePinnedPaths
        rebuildDerivedState(
            dockData: effectiveSnapshot,
            nativePinnedPaths: nativePinnedPaths,
            runningApps: runningApps,
            allowBounce: true
        )
    }

    private func rebuildDerivedStateSync() {
        let dockData = isAccessibilityGranted ? lastValidDockSnapshot : .empty
        rebuildDerivedState(
            dockData: dockData,
            nativePinnedPaths: lastKnownPinnedPaths,
            runningApps: runningAppsProvider(),
            allowBounce: true
        )
    }

    private func rebuildDerivedState(
        dockData: DockBadgeSnapshot,
        nativePinnedPaths: [String],
        runningApps: [RunningAppInfo],
        allowBounce: Bool
    ) {
        let runningBundleIDs = Set(runningApps.map { $0.bundleIdentifier })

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

            // Trigger gentle visual bounce animation on our Liquid Glass Dock when unread genuinely increases
            let currentTotal = list.reduce(0) { $0 + $1.unreadCount } + (list.contains(where: { $0.hasUnreadDot }) ? 1 : 0)
            let prevTotal = previousTotalUnreadByFolder[folder.id] ?? currentTotal
            if allowBounce && folder.bounceOnNewBadge && currentTotal > prevTotal {
                triggerFolderBounce(folder.id)
            }
            previousTotalUnreadByFolder[folder.id] = currentTotal
        }

        if trackedAppsByFolder != nextFolderMap {
            trackedAppsByFolder = nextFolderMap
        }

        // 2. Build Liquid Glass Dock's pinned apps (read-only mirror of native Dock persistent-apps,
        //    automatically HIDING all apps that belong to any DockNest folder!)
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
            let bid = app.bundleIdentifier
            guard !bid.isEmpty,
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
        if enabled {
            NativeDockTakeoverManager.enableTakeoverAsync { [weak self] result in
                Task { @MainActor in
                    guard let self = self else { return }
                    self.commitTakeoverState(NativeDockTakeoverManager.isTakeoverActive)
                    if !result.succeeded {
                        self.lastActionMessage = self.l10n.dockTakeoverFailed
                    }
                }
            }
        } else {
            NativeDockTakeoverManager.restoreNativeDockAsync { [weak self] result in
                Task { @MainActor in
                    guard let self = self else { return }
                    self.commitTakeoverState(NativeDockTakeoverManager.isTakeoverActive)
                    if !result.succeeded {
                        self.lastActionMessage = self.l10n.dockRestoreFailed
                    }
                }
            }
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

    func setPopoverSurfaceTint(_ tint: PopoverSurfaceTint) {
        config.popoverSurfaceTint = tint
        saveConfig()
    }

    func setPopoverBackgroundOpacity(_ opacity: Double) {
        config.popoverBackgroundOpacity = max(0.15, min(opacity, 1.0))
        saveConfig()
    }

    func resetAppearanceDefaults() {
        config.dockIconSize = 48
        config.dockIconSpacing = 0
        config.dockSurfaceTint = .darkSmoke
        config.dockBackgroundOpacity = 0.58
        config.popoverSurfaceTint = .followSystem
        config.popoverBackgroundOpacity = 0.88
        saveConfig()
        lastActionMessage = l10n.appearanceResetDone
    }

    func revealCorruptedConfigInFinder() {
        guard let url = corruptedConfigURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @discardableResult
    func recoverFromCorruptedConfig() -> URL? {
        let fm = FileManager.default
        var backupURL: URL?
        if let brokenURL = corruptedConfigURL, fm.fileExists(atPath: brokenURL.path) {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = formatter.string(from: Date())
            let candidate = brokenURL.deletingLastPathComponent()
                .appendingPathComponent("config.corrupted-\(stamp).json")
            try? fm.copyItem(at: brokenURL, to: candidate)
            if fm.fileExists(atPath: candidate.path) {
                backupURL = candidate
            }
        }

        isConfigSaveLockedForCorruption = false
        corruptedConfigURL = nil

        var fresh = DockNestAppConfig.empty
        fresh.language = config.language
        let suggested = suggestedFoldersProvider(L10n(fresh.language))
        fresh.folders = suggested
        seededDefaultFolderIDOnMissingConfig = suggested.count == 1 ? suggested.first?.id : nil
        config = fresh
        selectedFolderID = fresh.folders.first?.id
        saveConfig()
        rebuildDerivedStateSync()
        lastActionMessage = l10n.corruptedConfigRecovered
        return backupURL
    }

    func factoryResetAll() {
        let restored = NativeDockTakeoverManager.restoreNativeDock()
        demoCounts.removeAll()
        isDemoMode = false
        isConfigSaveLockedForCorruption = false
        corruptedConfigURL = nil
        let currentLang = config.language
        var fresh = DockNestAppConfig.empty
        fresh.language = currentLang
        fresh.takeoverNativeDock = !restored && NativeDockTakeoverManager.isTakeoverActive
        let suggested = suggestedFoldersProvider(L10n(currentLang))
        fresh.folders = suggested
        seededDefaultFolderIDOnMissingConfig = suggested.count == 1 ? suggested.first?.id : nil
        config = fresh
        selectedFolderID = fresh.folders.first?.id
        saveConfig()
        rebuildDerivedStateSync()
        if !restored {
            lastActionMessage = l10n.dockRestoreFailed
        }
        refreshNow()
    }

    // MARK: - App & System Actions

    func activateApp(bundleIdentifier: String, appPath: String) {
        if isDemoMode {
            demoCounts[bundleIdentifier] = 0
            rebuildDerivedStateSync()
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

    func skipOnboarding() {
        seededDefaultFolderIDOnMissingConfig = nil
        config.showCustomDock = true
        config.hasCompletedOnboarding = true
        saveConfig()
        rebuildDerivedStateSync()
    }

    func completeOnboarding(initialFolders: [FolderGroupConfig]) {
        if !initialFolders.isEmpty {
            let isUntouchedFreshSeed = config.folders.isEmpty
                || (config.folders.count == 1
                    && seededDefaultFolderIDOnMissingConfig != nil
                    && config.folders[0].id == seededDefaultFolderIDOnMissingConfig)

            if isUntouchedFreshSeed {
                config.folders = initialFolders
                selectedFolderID = initialFolders.first?.id
            } else {
                // Preserve every existing user-created or pre-loaded folder instead of overwriting config.folders
                for incoming in initialFolders {
                    if let idx = config.folders.firstIndex(where: { $0.id == incoming.id }) {
                        config.folders[idx] = incoming
                    } else {
                        let incomingName = incoming.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let incomingApps = incoming.apps.map { $0.bundleIdentifier }
                        let isExactDuplicate = config.folders.contains { existing in
                            existing.name.trimmingCharacters(in: .whitespacesAndNewlines) == incomingName
                                && existing.apps.map { $0.bundleIdentifier } == incomingApps
                        }
                        if !isExactDuplicate {
                            config.folders.append(incoming)
                            if !config.dockItemOrder.isEmpty {
                                let folderKey = "folder:\(incoming.id)"
                                if let lastFolderIdx = config.dockItemOrder.lastIndex(where: { $0.hasPrefix("folder:") }) {
                                    config.dockItemOrder.insert(folderKey, at: lastFolderIdx + 1)
                                } else {
                                    config.dockItemOrder.insert(folderKey, at: 0)
                                }
                            }
                        }
                    }
                }
                if selectedFolderID == nil || !config.folders.contains(where: { $0.id == selectedFolderID }) {
                    selectedFolderID = config.folders.first?.id
                }
            }
        }
        seededDefaultFolderIDOnMissingConfig = nil
        config.showCustomDock = true
        config.hasCompletedOnboarding = true
        saveConfig()
        rebuildDerivedStateSync()
        refreshNow()
    }

    func createFolder(name: String, theme: FolderGlassTheme = .frost, symbol: String = "folder.fill") -> FolderGroupConfig {
        seededDefaultFolderIDOnMissingConfig = nil
        let folder = FolderGroupConfig.makeDefault(name: name, theme: theme, symbolName: symbol, apps: [])
        config.folders.append(folder)
        if !config.dockItemOrder.isEmpty {
            let folderKey = "folder:\(folder.id)"
            if let lastFolderIdx = config.dockItemOrder.lastIndex(where: { $0.hasPrefix("folder:") }) {
                config.dockItemOrder.insert(folderKey, at: lastFolderIdx + 1)
            } else {
                config.dockItemOrder.insert(folderKey, at: 0)
            }
        }
        selectedFolderID = folder.id
        saveConfig()
        rebuildDerivedStateSync()
        refreshNow()
        return folder
    }

    func deleteFolder(id: String) {
        seededDefaultFolderIDOnMissingConfig = nil
        config.folders.removeAll { $0.id == id }
        config.dockItemOrder.removeAll { $0 == "folder:\(id)" }
        if selectedFolderID == id {
            selectedFolderID = config.folders.first?.id
        }
        saveConfig()
        rebuildDerivedStateSync()
        refreshNow()
    }

    func updateFolder(_ updated: FolderGroupConfig) {
        seededDefaultFolderIDOnMissingConfig = nil
        guard let idx = config.folders.firstIndex(where: { $0.id == updated.id }) else { return }
        config.folders[idx] = updated
        saveConfig()
        rebuildDerivedStateSync()
        refreshNow()
    }

    func addApp(bundleIdentifier: String, name: String, appPath: String, toFolderID folderID: String) {
        seededDefaultFolderIDOnMissingConfig = nil
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        guard !config.folders[idx].apps.contains(where: { $0.bundleIdentifier == bundleIdentifier }) else { return }
        config.folders[idx].apps.append(
            StoredAppEntry(bundleIdentifier: bundleIdentifier, name: name, appPath: appPath)
        )
        saveConfig()
        rebuildDerivedStateSync()
        refreshNow()
    }

    func addApp(_ app: InstalledAppInfo, toFolderID folderID: String) {
        addApp(bundleIdentifier: app.bundleIdentifier, name: app.name, appPath: app.appPath, toFolderID: folderID)
    }

    func removeApp(bundleIdentifier: String, fromFolderID folderID: String) {
        seededDefaultFolderIDOnMissingConfig = nil
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        config.folders[idx].apps.removeAll { $0.bundleIdentifier == bundleIdentifier }
        demoCounts.removeValue(forKey: bundleIdentifier)
        saveConfig()
        rebuildDerivedStateSync()
        refreshNow()
    }

    func reorderApp(sourceBundleID: String, targetBundleID: String, inFolderID folderID: String) {
        seededDefaultFolderIDOnMissingConfig = nil
        guard sourceBundleID != targetBundleID,
              let idx = config.folders.firstIndex(where: { $0.id == folderID }),
              let fromIdx = config.folders[idx].apps.firstIndex(where: { $0.bundleIdentifier == sourceBundleID }),
              let toIdx = config.folders[idx].apps.firstIndex(where: { $0.bundleIdentifier == targetBundleID }) else {
            return
        }
        let item = config.folders[idx].apps.remove(at: fromIdx)
        config.folders[idx].apps.insert(item, at: toIdx)
        saveConfig()
        rebuildDerivedStateSync()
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
        rebuildDerivedStateSync()
    }

    func exitDemoMode() {
        isDemoMode = false
        demoCounts.removeAll()
        rebuildDerivedStateSync()
        refreshNow()
    }

    // MARK: - Persistence

    func commitTakeoverState(_ enabled: Bool) {
        config.takeoverNativeDock = enabled
        saveConfig()
    }

    private func saveConfig() {
        guard !isConfigSaveLockedForCorruption else { return }
        do {
            let dir = configFileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: configFileURL, options: .atomic)
        } catch {
            // Ignore write errors
        }
    }

    // MARK: - System Providers & Accessibility Dock Badge Reader

    private static func systemRunningApps() -> [RunningAppInfo] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let bid = app.bundleIdentifier, !bid.isEmpty else { return nil }
                return RunningAppInfo(
                    bundleIdentifier: bid,
                    bundleURL: app.bundleURL,
                    localizedName: app.localizedName
                )
            }
    }

    nonisolated static func readDockBadges() -> DockBadgeReadResult {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return .failed
        }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        guard let children = copyAttribute(dockElement, attribute: kAXChildrenAttribute as String) as? [AXUIElement],
              !children.isEmpty else {
            return .failed
        }

        var byBundleID: [String: String] = [:]
        var byTitle: [String: String] = [:]
        var readableListCount = 0

        for child in children {
            guard let listItems = copyAttribute(child, attribute: kAXChildrenAttribute as String) as? [AXUIElement],
                  !listItems.isEmpty else {
                continue
            }
            readableListCount += 1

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

        guard readableListCount > 0 else {
            return .failed
        }

        return .success(DockBadgeSnapshot(byBundleID: byBundleID, byTitle: byTitle))
    }

    nonisolated private static func copyAttribute(_ element: AXUIElement, attribute: String) -> AnyObject? {
        var value: AnyObject?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return status == .success ? value : nil
    }
}
