import AppKit
import ApplicationServices
import Combine
import Foundation
import UniformTypeIdentifiers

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
    @Published var registrationStatus = ""
    @Published private(set) var canUndoLayout = false
    @Published private(set) var showUndo = false
    var onWorkspace: ((WorkspaceTab) -> Void)?
    private var history: [DockLayoutUndo] = []
    private var undoGeneration = 0
    private var bounceGeneration = 0
    @Published var dockMainEntries: [DockMainEntry] = []
    @Published var dockPinnedApps: [DockAppItem] = []
    @Published var dockRunningApps: [DockAppItem] = []
    @Published var isAccessibilityGranted: Bool = false
    @Published var isBadgeReadDegraded: Bool = false
    @Published var isDemoMode: Bool = false
    @Published var launchAtLogin: Bool = LaunchAtLoginManager.isEnabled
    @Published var launchAtLoginStatus: LaunchAtLoginStatus = LaunchAtLoginManager.status
    @Published var updateOutcome: UpdateCheckOutcome = .idle
    @Published var lastActionMessage: String?
    @Published private(set) var launchFailure: String?
    private var launchFailureTimer: DispatchWorkItem?
    @Published var corruptedConfigURL: URL?
    @Published var bouncingFolderID: String?
    @Published var isTransitioningTakeover: Bool = false
    var isDraggingDockItem: Bool = false
    /// Invoked by CustomDockController to coordinate zero-overlap fade/slide animations during Dock takeover & restore.
    var onTakeoverTransitionRequested: ((Bool) -> Void)?
    /// Invoked when global hotkey config changes so AppDelegate updates Carbon hotkey registrations.
    var onHotKeysChanged: (() -> Void)?
    /// Invoked when display strategy or auto-hide visibility mode changes.
    var onDisplayOrVisibilityChanged: (() -> Void)?
    /// Invoked when Studio theme mode or Dock surface tint changes (for `followDock` appearance sync).
    var onStudioAppearanceChanged: (() -> Void)?
    /// Invoked when menu bar icon visibility, unread counts, language, or takeover state changes.
    var onMenuBarStateChanged: (() -> Void)?

    private let configFileURL: URL
    private let trustChecker: TrustChecker
    private let badgeReader: BadgeReader
    private let pinnedPathsReader: PinnedPathsReader
    private let runningAppsProvider: RunningAppsProvider
    private let nativeAutohideReader: NativeAutohideReader
    private let suggestedFoldersProvider: (L10n) -> [FolderGroupConfig]

    private var demoCounts: [String: Int] = [:]
    private var previousTotalUnreadByFolder: [String: Int] = [:]
    private var previousUnreadByBundleID: [String: Int] = [:]
    private var unreadUpdatedAtByBundleID: [String: Date] = [:]
    private var unreadUpdateSequence: Int = 0
    private var unreadSequenceByBundleID: [String: Int] = [:]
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
            if loaded.takeoverNativeDock && autoStartPolling {
                NativeDockTakeoverManager.ensureBottomEdgeSuppressedAsync()
            }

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

    // MARK: - Folder & Focus Profile Accessors

    var activeProfile: FocusProfile? {
        guard let pid = config.activeProfileID else { return nil }
        return config.focusProfiles.first(where: { $0.id == pid })
    }

    /// Folders currently visible on the Dock after applying the active Focus Profile's hidden list.
    var visibleFolders: [FolderGroupConfig] {
        guard let profile = activeProfile, !profile.hiddenFolderIDs.isEmpty else {
            return config.folders
        }
        let hidden = Set(profile.hiddenFolderIDs)
        return config.folders.filter { !hidden.contains($0.id) }
    }

    func isFolderMuted(_ folderID: String) -> Bool {
        if let folder = config.folders.first(where: { $0.id == folderID }), !folder.bounceOnNewBadge {
            return true
        }
        if let profile = activeProfile, profile.mutedFolderIDs.contains(folderID) {
            return true
        }
        return false
    }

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

    var totalVisibleUnreadCount: Int {
        visibleFolders.reduce(0) { acc, folder in
            let apps = trackedApps(for: folder.id)
            let count = apps.reduce(0) { $0 + $1.unreadCount }
            if count > 0 { return acc + count }
            return acc + (apps.contains(where: { $0.hasUnreadDot }) ? 1 : 0)
        }
    }

    // MARK: - 4-Layer Adaptive Color Palettes (Dock, Popover & Studio)

    var resolvedDockSurfaceRGB: DockRGBColor {
        if let hex = config.dockCustomHex, let parsed = DockRGBColor(hex: hex) {
            return parsed
        }
        return DockRGBColor(nsColor: config.dockSurfaceTint.baseColor)
    }

    var dockAdaptivePalette: AdaptiveSurfacePalette {
        AdaptiveSurfacePalette(baseSurface: resolvedDockSurfaceRGB)
    }

    func resolvedPopoverSurfaceRGB(systemIsDark: Bool) -> DockRGBColor {
        if let hex = config.popoverCustomHex, let parsed = DockRGBColor(hex: hex) {
            return parsed
        }
        return DockRGBColor(nsColor: config.popoverSurfaceTint.resolvedBaseColor(systemIsDark: systemIsDark))
    }

    func popoverAdaptivePalette(systemIsDark: Bool) -> AdaptiveSurfacePalette {
        AdaptiveSurfacePalette(baseSurface: resolvedPopoverSurfaceRGB(systemIsDark: systemIsDark))
    }

    func studioAdaptivePalette(systemIsDark: Bool) -> AdaptiveStudioPalette {
        AdaptiveStudioPalette(
            mode: config.studioThemeMode,
            systemIsDark: systemIsDark,
            dockSurface: resolvedDockSurfaceRGB
        )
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
                let effectiveScore = parsed.count > 0 ? parsed.count : (parsed.hasDot ? 1 : 0)
                let prevAppScore = previousUnreadByBundleID[entry.bundleIdentifier] ?? 0
                if effectiveScore > 0 {
                    if effectiveScore > prevAppScore || unreadSequenceByBundleID[entry.bundleIdentifier] == nil {
                        unreadUpdateSequence += 1
                        unreadSequenceByBundleID[entry.bundleIdentifier] = unreadUpdateSequence
                        unreadUpdatedAtByBundleID[entry.bundleIdentifier] = Date()
                    }
                } else {
                    unreadSequenceByBundleID.removeValue(forKey: entry.bundleIdentifier)
                    unreadUpdatedAtByBundleID.removeValue(forKey: entry.bundleIdentifier)
                }
                previousUnreadByBundleID[entry.bundleIdentifier] = effectiveScore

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
            // (respecting folder bounce setting AND active Focus Profile mute/hide rules).
            let currentTotal = list.reduce(0) { $0 + $1.unreadCount } + (list.contains(where: { $0.hasUnreadDot }) ? 1 : 0)
            let prevTotal = previousTotalUnreadByFolder[folder.id] ?? currentTotal
            let hiddenByProfile = activeProfile?.hiddenFolderIDs.contains(folder.id) ?? false
            let muted = isFolderMuted(folder.id)
            if allowBounce && !hiddenByProfile && !muted && currentTotal > prevTotal {
                triggerFolderBounce(folder.id)
            }
            previousTotalUnreadByFolder[folder.id] = currentTotal
        }

        if trackedAppsByFolder != nextFolderMap {
            trackedAppsByFolder = nextFolderMap
            onMenuBarStateChanged?()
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

        // 4. Merge visible folders + pinned apps into one unified sortable list respecting config.dockItemOrder
        if !isDraggingDockItem {
            let builtMain = buildOrderedMainEntries(folders: visibleFolders, pinnedApps: pinnedItems)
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

        for key in activeOrder {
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

        persistVisibleOrder(ids)
        dockMainEntries = buildOrderedMainEntries(folders: visibleFolders, pinnedApps: dockPinnedApps)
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
    }

    /// Persists the final drag order once the user releases the mouse button.
    func commitDockOrder() {
        persistVisibleOrder(dockMainEntries.map { $0.id })
        saveConfig()
        rebuildDerivedStateSync()
    }

    private func triggerFolderBounce(_ folderID: String) {
        bounceGeneration += 1
        let generation = bounceGeneration
        bouncingFolderID = folderID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) { [weak self] in
            if self?.bounceGeneration == generation {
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

    var shouldAutoResumeTakeoverOnLaunch: Bool {
        config.hasCompletedOnboarding
            && config.showCustomDock
            && config.preferTakeoverOnLaunch
            && !config.takeoverNativeDock
            && corruptedConfigURL == nil
    }

    func setTakeoverNativeDock(_ enabled: Bool) {
        guard !isTransitioningTakeover else { return }
        if let coordinator = onTakeoverTransitionRequested {
            coordinator(enabled)
            return
        }
        if enabled {
            NativeDockTakeoverManager.enableTakeoverAsync(suppressBottomEdgePeek: true) { [weak self] result in
                Task { @MainActor in
                    guard let self = self else { return }
                    let active = NativeDockTakeoverManager.isTakeoverActive
                    self.commitTakeoverState(active, updateLaunchPreference: active ? true : nil)
                    if !result.succeeded {
                        self.lastActionMessage = self.l10n.dockTakeoverFailed
                    }
                }
            }
        } else {
            NativeDockTakeoverManager.restoreNativeDockAsync { [weak self] result in
                Task { @MainActor in
                    guard let self = self else { return }
                    self.commitTakeoverState(NativeDockTakeoverManager.isTakeoverActive, updateLaunchPreference: false)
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
        config.dockCustomHex = nil
        saveConfig()
        onStudioAppearanceChanged?()
    }

    func setDockCustomHex(_ hex: String?) {
        config.dockCustomHex = DockRGBColor.normalizedHex(hex)
        saveConfig()
        onStudioAppearanceChanged?()
    }

    func clearDockCustomHex() {
        config.dockCustomHex = nil
        saveConfig()
        onStudioAppearanceChanged?()
    }

    func setDockBackgroundOpacity(_ opacity: Double) {
        config.dockBackgroundOpacity = max(0.05, min(opacity, 1.0))
        saveConfig()
    }

    func setPopoverSurfaceTint(_ tint: PopoverSurfaceTint) {
        config.popoverSurfaceTint = tint
        config.popoverCustomHex = nil
        saveConfig()
    }

    func setPopoverCustomHex(_ hex: String?) {
        config.popoverCustomHex = DockRGBColor.normalizedHex(hex)
        saveConfig()
    }

    func clearPopoverCustomHex() {
        config.popoverCustomHex = nil
        saveConfig()
    }

    func setPopoverBackgroundOpacity(_ opacity: Double) {
        config.popoverBackgroundOpacity = max(0.15, min(opacity, 1.0))
        saveConfig()
    }

    func setStudioThemeMode(_ mode: StudioThemeMode) {
        config.studioThemeMode = mode
        saveConfig()
        onStudioAppearanceChanged?()
    }

    func resetAppearanceDefaults() {
        config.dockIconSize = 48
        config.dockIconSpacing = 0
        config.dockSurfaceTint = .darkSmoke
        config.dockCustomHex = nil
        config.dockBackgroundOpacity = 0.58
        config.popoverSurfaceTint = .followSystem
        config.popoverCustomHex = nil
        config.popoverBackgroundOpacity = 0.88
        config.studioThemeMode = .followSystem
        saveConfig()
        onStudioAppearanceChanged?()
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
        clearLayoutHistory()
        config = fresh
        selectedFolderID = fresh.folders.first?.id
        saveConfig()
        rebuildDerivedStateSync()
        onHotKeysChanged?()
        onDisplayOrVisibilityChanged?()
        onStudioAppearanceChanged?()
        onMenuBarStateChanged?()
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
        clearLayoutHistory()
        config = fresh
        selectedFolderID = fresh.folders.first?.id
        saveConfig()
        rebuildDerivedStateSync()
        onHotKeysChanged?()
        onDisplayOrVisibilityChanged?()
        onStudioAppearanceChanged?()
        onMenuBarStateChanged?()
        if !restored {
            lastActionMessage = l10n.dockRestoreFailed
        }
        refreshNow()
    }

    // MARK: - App & System Actions

    func activateApp(bundleIdentifier: String, appPath: String, onSuccess: (() -> Void)? = nil) {
        openApp(bundleID: bundleIdentifier, path: appPath, activates: true, onSuccess: onSuccess)
    }

    func activateApp(_ app: TrackedApp) {
        activateApp(bundleIdentifier: app.bundleIdentifier, appPath: app.appPath)
    }

    private func openApp(bundleID: String, path: String, activates: Bool, files: [URL] = [],
                         onSuccess: (() -> Void)? = nil) {
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        guard let target = AppCatalog.launchURL(bundleID: bundleID, path: path, alternatives: {
            let running = runningAppsProvider().first { $0.bundleIdentifier == bundleID }?.bundleURL
            return [running, NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)].compactMap { $0 }
        }) else {
            reportLaunchFailure(l10n.launchFailed(name, missing: true))
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = activates
        let finished: @Sendable (NSRunningApplication?, Error?) -> Void = { [weak self] app, error in
            let succeeded = error == nil && app.map {
                AppCatalog.confirmsLaunch(at: target, bundleID: bundleID, reportedID: $0.bundleIdentifier,
                                          terminated: $0.isTerminated)
            } == true
            Task { @MainActor in
                guard let self else { return }
                guard succeeded else {
                    self.reportLaunchFailure(self.l10n.launchFailed(name, missing: false))
                    return
                }
                self.repairAppPath(bundleID: bundleID, oldPath: path, target: target)
                if self.isDemoMode && activates && files.isEmpty {
                    self.demoCounts[bundleID] = 0
                    self.rebuildDerivedStateSync()
                }
                onSuccess?()
            }
        }
        if files.isEmpty {
            NSWorkspace.shared.openApplication(at: target, configuration: config, completionHandler: finished)
        } else {
            NSWorkspace.shared.open(files, withApplicationAt: target, configuration: config, completionHandler: finished)
        }
    }

    private func reportLaunchFailure(_ message: String) {
        launchFailureTimer?.cancel()
        launchFailure = message
        let clear = DispatchWorkItem { [weak self] in self?.launchFailure = nil }
        launchFailureTimer = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: clear)
    }

    func locateApp(_ app: TrackedApp) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "\(l10n.locateApp) \(app.name)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard AppCatalog.matches(url, bundleID: app.id) else {
            reportLaunchFailure(l10n.launchFailed(app.name, missing: true))
            return
        }
        repairAppPath(bundleID: app.id, oldPath: app.appPath, target: url)
        launchFailure = nil
    }

    // A delayed launch must not undo a subsequent edit, or change another copy of the same app.
    func repairAppPath(bundleID: String, oldPath: String, target: URL) {
        guard target.path != oldPath, AppCatalog.matches(target, bundleID: bundleID) else { return }
        var folders = config.folders
        for i in folders.indices {
            for j in folders[i].apps.indices where folders[i].apps[j].id == bundleID && folders[i].apps[j].appPath == oldPath {
                folders[i].apps[j].appPath = target.path
            }
        }
        guard folders != config.folders else { return }
        config.folders = folders
        saveConfig()
        rebuildDerivedStateSync()
    }

    func quitApp(bundleIdentifier: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier) {
            app.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.refreshNow()
        }
    }

    func forceQuitApp(bundleIdentifier: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier) {
            app.forceTerminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshNow()
        }
    }

    func hideApp(bundleIdentifier: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier) {
            app.hide()
        }
    }

    func unhideApp(bundleIdentifier: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier) {
            app.unhide()
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    func isAppHidden(bundleIdentifier: String) -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first?.isHidden ?? false
    }

    func showInFinder(appPath: String) {
        let url = URL(fileURLWithPath: appPath)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openFiles(_ urls: [URL], bundleID: String, withAppPath appPath: String, appName: String) {
        guard !urls.isEmpty else { return }
        openApp(bundleID: bundleID, path: appPath, activates: true, files: urls) { [weak self] in
            guard let self else { return }
            self.lastActionMessage = self.l10n.toastOpenedWithApp(urls.count, appName)
        }
    }

    func moveFilesToTrash(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        var trashedCount = 0
        for url in urls {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                trashedCount += 1
            } catch {
                // Skip protected or missing files safely
            }
        }
        if trashedCount > 0 {
            lastActionMessage = l10n.toastTrashedFiles(trashedCount)
        }
    }

    func emptyTrashWithConfirmation() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = l10n.ctxEmptyTrash
        alert.informativeText = l10n.ctxEmptyTrashConfirmMsg
        alert.addButton(withTitle: l10n.ctxEmptyTrash)
        alert.addButton(withTitle: l10n.cancelBtn)
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", "tell application \"Finder\" to empty the trash"]
            try? proc.run()
            proc.waitUntilExit()
        }
    }

    func launchAllApps(inFolderID folderID: String) {
        guard let folder = config.folders.first(where: { $0.id == folderID }) else { return }
        for entry in folder.apps {
            openApp(bundleID: entry.bundleIdentifier, path: entry.appPath, activates: false)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.refreshNow()
        }
    }

    func hideAllApps(inFolderID folderID: String) {
        guard let folder = config.folders.first(where: { $0.id == folderID }) else { return }
        for entry in folder.apps {
            hideApp(bundleIdentifier: entry.bundleIdentifier)
        }
    }

    func quitAllApps(inFolderID folderID: String) {
        guard let folder = config.folders.first(where: { $0.id == folderID }) else { return }
        for entry in folder.apps {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: entry.bundleIdentifier) {
                app.terminate()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshNow()
        }
    }

    func toggleFolderBounceMute(folderID: String) {
        guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
        config.folders[idx].bounceOnNewBadge.toggle()
        saveConfig()
        rebuildDerivedStateSync()
    }

    // MARK: - Unread Hotkey Jumping & Cycling

    /// Returns badged apps across visible folders sorted by most recent badge increase first.
    func orderedUnreadApps(includeMuted: Bool = false) -> [TrackedApp] {
        var candidates: [TrackedApp] = []
        var seen = Set<String>()
        for folder in visibleFolders {
            if !includeMuted && (config.workspace.excludedFromUnread.contains(folder.id) || activeProfile?.mutedFolderIDs.contains(folder.id) == true) { continue }
            for app in trackedApps(for: folder.id) where app.hasAnyUnread {
                if seen.insert(app.bundleIdentifier).inserted {
                    candidates.append(app)
                }
            }
        }
        return candidates.sorted { lhs, rhs in
            let lSeq = unreadSequenceByBundleID[lhs.bundleIdentifier] ?? 0
            let rSeq = unreadSequenceByBundleID[rhs.bundleIdentifier] ?? 0
            if lSeq != rSeq { return lSeq > rSeq }
            if lhs.unreadCount != rhs.unreadCount { return lhs.unreadCount > rhs.unreadCount }
            return lhs.name < rhs.name
        }
    }

    func nextUnreadAppToActivate(frontmostBundleID: String? = NSWorkspace.shared.frontmostApplication?.bundleIdentifier) -> TrackedApp? {
        let ordered = orderedUnreadApps()
        guard !ordered.isEmpty else { return nil }
        if let front = frontmostBundleID, let index = ordered.firstIndex(where: { $0.bundleIdentifier == front }) {
            return ordered[(index + 1) % ordered.count]
        }
        return ordered[0]
    }

    @discardableResult
    func jumpToLatestUnreadApp(frontmostBundleID: String? = NSWorkspace.shared.frontmostApplication?.bundleIdentifier) -> TrackedApp? {
        guard let target = nextUnreadAppToActivate(frontmostBundleID: frontmostBundleID) else {
            lastActionMessage = l10n.hotkeyNoUnreadToast
            return nil
        }
        activateApp(bundleIdentifier: target.id, appPath: target.appPath) { [weak self] in
            guard let self else { return }
            self.lastActionMessage = self.l10n.hotkeyJumpedToast(target.name)
        }
        return target
    }

    func primaryFolderIDForHotKey() -> String? {
        let visible = visibleFolders
        guard !visible.isEmpty else { return nil }
        // Prefer visible folder containing the most recent unread app
        if let latest = orderedUnreadApps().first,
           let owner = visible.first(where: { f in trackedApps(for: f.id).contains(where: { $0.bundleIdentifier == latest.bundleIdentifier }) }) {
            return owner.id
        }
        if let sel = selectedFolderID, visible.contains(where: { $0.id == sel }) {
            return sel
        }
        return visible.first?.id
    }

    // MARK: - iOS-Style Drag Merge & Pop-Out

    func moveAppIntoFolder(bundleIdentifier: String, name: String, appPath: String, folderID: String) {
        guard let folder = config.folders.first(where: { $0.id == folderID }) else { return }
        addApp(bundleIdentifier: bundleIdentifier, name: name, appPath: appPath, toFolderID: folderID)
        config.dockItemOrder.removeAll { $0 == "app:\(bundleIdentifier)" }
        for id in Array(config.workspace.layouts.keys) {
            config.workspace.layouts[id]?.order.removeAll { $0 == "app:\(bundleIdentifier)" }
        }
        saveConfig()
        rebuildDerivedStateSync()
        lastActionMessage = l10n.toastMovedToFolder(name, folder.name)
    }

    @discardableResult
    func createFolderMergingApps(first: StoredAppEntry, second: StoredAppEntry, targetAppKey: String? = nil) -> FolderGroupConfig {
        seededDefaultFolderIDOnMissingConfig = nil
        captureLayout()
        let folderName = "\(first.name) · \(second.name)"
        let folder = FolderGroupConfig.makeDefault(
            name: folderName,
            theme: .frost,
            symbolName: "square.grid.2x2.fill",
            apps: [first, second]
        )
        config.folders.append(folder)
        let newKey = "folder:\(folder.id)"
        if let targetKey = targetAppKey, let idx = config.dockItemOrder.firstIndex(of: targetKey) {
            config.dockItemOrder[idx] = newKey
        } else if !config.dockItemOrder.isEmpty {
            config.dockItemOrder.insert(newKey, at: 0)
        }
        let removed = ["app:\(first.bundleIdentifier)", "app:\(second.bundleIdentifier)"]
        config.dockItemOrder.removeAll { removed.contains($0) }
        for id in Array(config.workspace.layouts.keys) {
            if let targetAppKey, let index = config.workspace.layouts[id]?.order.firstIndex(of: targetAppKey) {
                config.workspace.layouts[id]?.order[index] = newKey
            }
            config.workspace.layouts[id]?.order.removeAll { removed.contains($0) }
        }
        selectedFolderID = folder.id
        saveConfig()
        rebuildDerivedStateSync()
        refreshNow()
        lastActionMessage = l10n.toastCreatedMergedFolder(folder.name)
        return folder
    }

    func moveAppOutToMainDock(bundleIdentifier: String, fromFolderID folderID: String) {
        let appName = config.folders
            .first(where: { $0.id == folderID })?
            .apps.first(where: { $0.bundleIdentifier == bundleIdentifier })?.name ?? bundleIdentifier
        removeApp(bundleIdentifier: bundleIdentifier, fromFolderID: folderID)
        lastActionMessage = l10n.toastMovedBackToDock(appName)
    }

    // MARK: - Focus Profiles

    func setActiveProfile(_ id: String?) {
        let valid = id.flatMap { candidate in config.focusProfiles.contains(where: { $0.id == candidate }) ? candidate : nil }
        let target = valid.flatMap { config.workspace.layouts[$0] }
        let previous = config.workspace.defaultDisplayLayout
        if target != nil && previous == nil {
            config.workspace.defaultDisplayLayout = SceneLayout(order: [], displayMode: config.dockDisplayMode,
                displayID: config.preferredDisplayID, hiddenFolderIDs: [], screenProfiles: config.workspace.screenProfiles)
        }
        config.activeProfileID = valid
        if let layout = target ?? previous {
            config.dockDisplayMode = layout.displayMode
            config.preferredDisplayID = layout.displayID
            if let screens = layout.screenProfiles { config.workspace.screenProfiles = screens }
            if target == nil { config.workspace.defaultDisplayLayout = nil }
        }
        saveConfig()
        rebuildDerivedStateSync()
        onDisplayOrVisibilityChanged?()
        onMenuBarStateChanged?()
    }

    @discardableResult
    func createFocusProfile(
        name: String,
        symbolName: String = "briefcase.fill",
        hiddenFolderIDs: [String] = [],
        mutedFolderIDs: [String] = []
    ) -> FocusProfile {
        let profile = FocusProfile(
            name: name,
            symbolName: symbolName,
            hiddenFolderIDs: hiddenFolderIDs,
            mutedFolderIDs: mutedFolderIDs
        )
        config.focusProfiles.append(profile)
        saveConfig()
        return profile
    }

    func updateFocusProfile(_ updated: FocusProfile) {
        guard let idx = config.focusProfiles.firstIndex(where: { $0.id == updated.id }) else { return }
        captureLayout()
        config.focusProfiles[idx] = updated
        config.workspace.layouts[updated.id]?.hiddenFolderIDs = updated.hiddenFolderIDs
        saveConfig()
        rebuildDerivedStateSync()
    }

    func deleteFocusProfile(id: String) {
        captureLayout()
        if config.activeProfileID == id { setActiveProfile(nil) }
        config.workspace.layouts.removeValue(forKey: id)
        config.workspace.screenProfiles = config.workspace.screenProfiles.filter { $0.value != id }
        for key in Array(config.workspace.layouts.keys) {
            let screens = config.workspace.layouts[key]?.screenProfiles?.filter { $0.value != id }
            config.workspace.layouts[key]?.screenProfiles = screens
        }
        config.focusProfiles.removeAll { $0.id == id }
        if config.activeProfileID == id {
            config.activeProfileID = nil
        }
        saveConfig()
        rebuildDerivedStateSync()
    }

    func seedPresetFocusProfilesIfEmpty() {
        guard config.focusProfiles.isEmpty else { return }
        let firstFolderIDs = config.folders.first.map { [$0.id] } ?? []
        _ = createFocusProfile(
            name: l10n.focusProfileWorkDefault,
            symbolName: "briefcase.fill",
            hiddenFolderIDs: [],
            mutedFolderIDs: []
        )
        _ = createFocusProfile(
            name: l10n.focusProfileOffWorkDefault,
            symbolName: "moon.stars.fill",
            hiddenFolderIDs: firstFolderIDs,
            mutedFolderIDs: firstFolderIDs
        )
    }

    // MARK: - Startup, Display, Visibility, Hover, Preview & Hotkey Settings

    func setSilentLaunchOnStartup(_ enabled: Bool) {
        config.silentLaunchOnStartup = enabled
        saveConfig()
    }

    func setDockVisibilityMode(_ mode: DockVisibilityMode) {
        config.dockVisibilityMode = mode
        saveConfig()
        if config.takeoverNativeDock {
            NativeDockTakeoverManager.ensureBottomEdgeSuppressedAsync()
        }
        onDisplayOrVisibilityChanged?()
    }

    func setDockDisplayMode(_ mode: DockDisplayMode) {
        captureLayout()
        config.dockDisplayMode = mode
        if let id = config.activeProfileID { config.workspace.layouts[id]?.displayMode = mode }
        saveConfig()
        onDisplayOrVisibilityChanged?()
    }

    func setPreferredDisplayID(_ id: UInt32?) {
        captureLayout()
        config.preferredDisplayID = id
        if let active = config.activeProfileID { config.workspace.layouts[active]?.displayID = id }
        saveConfig()
        onDisplayOrVisibilityChanged?()
    }

    func setHoverToOpenFolder(_ enabled: Bool) {
        config.hoverToOpenFolder = enabled
        saveConfig()
    }

    func setHoverOpenDelayMs(_ ms: Int) {
        config.hoverOpenDelayMs = max(100, min(ms, 800))
        saveConfig()
    }

    func setEnableWindowPreview(_ enabled: Bool) {
        config.enableWindowPreview = enabled
        saveConfig()
    }

    func setJumpUnreadHotKey(_ shortcut: GlobalHotKeyShortcut) {
        config.jumpUnreadHotKey = shortcut
        saveConfig()
        onHotKeysChanged?()
        onMenuBarStateChanged?()
    }

    func setToggleFolderHotKey(_ shortcut: GlobalHotKeyShortcut) {
        config.toggleFolderHotKey = shortcut
        saveConfig()
        onHotKeysChanged?()
        onMenuBarStateChanged?()
    }

    func setToggleStudioHotKey(_ shortcut: GlobalHotKeyShortcut) {
        config.toggleStudioHotKey = shortcut
        saveConfig()
        onHotKeysChanged?()
        onMenuBarStateChanged?()
    }

    func setShowMenuBarIcon(_ enabled: Bool) {
        config.showMenuBarIcon = enabled
        saveConfig()
        onMenuBarStateChanged?()
    }

    // MARK: - Config Export / Import (JSON Backup & Migration)

    func exportConfigData(appVersion: String = UpdateCheckerService.currentAppVersion) throws -> Data {
        try ConfigStorage.exportJSON(config: config, appVersion: appVersion)
    }

    @discardableResult
    func importConfigData(_ data: Data) throws -> Int {
        let imported = try ConfigStorage.parseImportedJSON(data: data)
        let fm = FileManager.default
        if fm.fileExists(atPath: configFileURL.path) {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = formatter.string(from: Date())
            let backupURL = configFileURL.deletingLastPathComponent()
                .appendingPathComponent("config.pre-import-\(stamp).json")
            try? fm.copyItem(at: configFileURL, to: backupURL)
        }
        // Keep current live takeover flag aligned with actual native Dock state so import never creates overlap drift
        var applied = imported
        applied.takeoverNativeDock = NativeDockTakeoverManager.isTakeoverActive
        isConfigSaveLockedForCorruption = false
        corruptedConfigURL = nil
        clearLayoutHistory()
        config = applied
        selectedFolderID = applied.folders.first?.id
        saveConfig()
        rebuildDerivedStateSync()
        onHotKeysChanged?()
        onDisplayOrVisibilityChanged?()
        onStudioAppearanceChanged?()
        onMenuBarStateChanged?()
        refreshNow()
        lastActionMessage = l10n.toastConfigImported(applied.folders.count)
        return applied.folders.count
    }

    func presentExportConfigPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd"
        panel.nameFieldStringValue = "DockNest-Backup-\(formatter.string(from: Date())).json"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try exportConfigData()
            try data.write(to: url, options: .atomic)
            lastActionMessage = l10n.toastConfigExported
        } catch {
            lastActionMessage = error.localizedDescription
        }
    }

    func presentImportConfigPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            _ = try importConfigData(data)
        } catch {
            lastActionMessage = l10n.toastConfigImportFailed
        }
    }

    // MARK: - Native GitHub Releases Update Checker

    func checkForUpdates() {
        updateOutcome = .checking
        UpdateCheckerService.checkForUpdates { [weak self] outcome in
            Task { @MainActor in
                self?.updateOutcome = outcome
            }
        }
    }

    func downloadVerifiedUpdate() {
        guard case .available(let info) = updateOutcome else { return }
        updateOutcome = .downloading(progress: 0.25, version: info.version)
        UpdateCheckerService.downloadAndVerifyDMG(info: info) { [weak self] outcome in
            Task { @MainActor in
                self?.updateOutcome = outcome
                if case .downloadedAndVerified(let fileURL, _) = outcome {
                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                }
            }
        }
    }

    func openDownloadedUpdate() {
        guard case .downloadedAndVerified(let fileURL, _) = updateOutcome else { return }
        NSWorkspace.shared.open(fileURL)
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
        onMenuBarStateChanged?()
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
        captureLayout()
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
        captureLayout()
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
        captureLayout()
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
        captureLayout()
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
        captureLayout()
        let item = config.folders[idx].apps.remove(at: fromIdx)
        config.folders[idx].apps.insert(item, at: toIdx)
        saveConfig()
        rebuildDerivedStateSync()
        refreshNow()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        let res = LaunchAtLoginManager.setEnabled(enabled)
        launchAtLoginStatus = res.status
        launchAtLogin = (res.status == .enabled)
        if let err = res.errorMessage, !res.succeeded {
            lastActionMessage = err
        }
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginStatus = LaunchAtLoginManager.status
        launchAtLogin = (launchAtLoginStatus == .enabled)
    }

    func simulateIncomingMessage(forFolderID folderID: String? = nil) {
        let targetFolder = folderID.flatMap { id in config.folders.first(where: { $0.id == id }) } ?? activeFolder
        guard let folder = targetFolder, let chosen = folder.apps.randomElement() else { return }
        isDemoMode = true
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

    func commitTakeoverState(_ enabled: Bool, updateLaunchPreference: Bool? = nil) {
        config.takeoverNativeDock = enabled
        if let pref = updateLaunchPreference {
            config.preferTakeoverOnLaunch = pref
        }
        saveConfig()
        onMenuBarStateChanged?()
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


extension DockNestStore {
    var activeOrder: [String] {
        config.activeProfileID.flatMap { config.workspace.layouts[$0]?.order } ?? config.dockItemOrder
    }

    private var allLayoutKeys: [String] {
        config.folders.map { "folder:" + $0.id } + dockPinnedApps.map { "app:" + $0.bundleIdentifier }
    }

    private func persistVisibleOrder(_ keys: [String]) {
        let baseline = DockWorkspace.mergedOrder(activeOrder, defaults: allLayoutKeys, visible: [])
        let order = DockWorkspace.mergedOrder(baseline, defaults: [], visible: keys)
        guard order != baseline else { return }
        captureLayout()
        if let id = config.activeProfileID, config.workspace.layouts[id] != nil {
            config.workspace.layouts[id]?.order = order
        } else { config.dockItemOrder = order }
    }

    private func clearLayoutHistory() {
        history.removeAll()
        canUndoLayout = false
        showUndo = false
    }

    private func captureLayout() {
        if history.count >= 20 { history.removeFirst() }
        history.append(DockLayoutUndo(config, selected: selectedFolderID))
        canUndoLayout = true
        showUndo = true
        undoGeneration += 1
        let token = undoGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.undoGeneration == token { self?.showUndo = false }
        }
    }

    func undoLayout() {
        guard !isDraggingDockItem, let snapshot = history.popLast() else { return }
        snapshot.restore(&config)
        selectedFolderID = snapshot.selected
        canUndoLayout = !history.isEmpty
        showUndo = false
        saveConfig()
        rebuildDerivedStateSync()
        onDisplayOrVisibilityChanged?()
        onMenuBarStateChanged?()
    }

    func saveScene(named name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !trimmed.isEmpty else { return }
        captureLayout()
        let layout = SceneLayout(order: DockWorkspace.mergedOrder(activeOrder, defaults: allLayoutKeys, visible: []),
                                 displayMode: config.dockDisplayMode, displayID: config.preferredDisplayID,
                                 hiddenFolderIDs: activeProfile?.hiddenFolderIDs ?? [], screenProfiles: config.workspace.screenProfiles)
        let profile = FocusProfile(name: trimmed, symbolName: "square.stack", hiddenFolderIDs: layout.hiddenFolderIDs,
                                   mutedFolderIDs: activeProfile?.mutedFolderIDs ?? [])
        config.focusProfiles.append(profile)
        config.workspace.layouts[profile.id] = layout
        setActiveProfile(profile.id)
    }

    func entries(for profile: FocusProfile) -> [DockMainEntry] {
        let visible = config.folders.filter { !profile.hiddenFolderIDs.contains($0.id) }
        let entries = buildOrderedMainEntries(folders: visible, pinnedApps: dockPinnedApps)
        let ordering = config.workspace.layouts[profile.id]?.order ?? config.dockItemOrder
        let indexed = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return DockWorkspace.mergedOrder(ordering, defaults: allLayoutKeys, visible: []).compactMap { indexed[$0] }
    }

    func assignScreen(_ id: UInt32, profile: String?) {
        captureLayout()
        config.workspace.screenProfiles[String(id)] = profile
        if let active = config.activeProfileID {
            let bindings = config.workspace.screenProfiles
            config.workspace.layouts[active]?.screenProfiles = bindings
        }
        saveConfig()
        onDisplayOrVisibilityChanged?()
    }

    func toggleUnreadParticipation(_ id: String) {
        if config.workspace.excludedFromUnread.contains(id) {
            config.workspace.excludedFromUnread.removeAll { $0 == id }
        } else { config.workspace.excludedFromUnread.append(id) }
        saveConfig()
    }

    func toggleWave() {
        config.workspace.wave.toggle()
        saveConfig()
    }

    func toggleSearchShortcut() {
        config.workspace.searchHotKey.toggle()
        saveConfig()
        onHotKeysChanged?()
    }
}
