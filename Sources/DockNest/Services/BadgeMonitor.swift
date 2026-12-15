import AppKit
import ApplicationServices
import Combine
import Foundation
import UniformTypeIdentifiers

struct DockBadgeSnapshot: Equatable, Sendable {
    let byBundleID: [String: String]
    let byTitle: [String: String]
    let byAppPath: [String: String]
    let sourceByBundleID: [String: BadgeReadSource]
    let sourceByTitle: [String: BadgeReadSource]
    let sourceByAppPath: [String: BadgeReadSource]
    let dockLaunchDate: Date?

    init(
        byBundleID: [String: String],
        byTitle: [String: String],
        byAppPath: [String: String] = [:],
        sourceByBundleID: [String: BadgeReadSource] = [:],
        sourceByTitle: [String: BadgeReadSource] = [:],
        sourceByAppPath: [String: BadgeReadSource] = [:],
        dockLaunchDate: Date? = nil
    ) {
        var normIDs: [String: String] = [:]
        var normIDSources: [String: BadgeReadSource] = [:]
        for (k, v) in byBundleID {
            let nk = k.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !nk.isEmpty else { continue }
            normIDs[nk] = v
            normIDSources[nk] = sourceByBundleID[k] ?? sourceByBundleID[nk] ?? .dockAX
        }

        var normTitles: [String: String] = [:]
        var normTitleSources: [String: BadgeReadSource] = [:]
        for (k, v) in byTitle {
            let nk = k.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !nk.isEmpty else { continue }
            normTitles[nk] = v
            normTitleSources[nk] = sourceByTitle[k] ?? sourceByTitle[nk] ?? .dockAX
        }

        var normPaths: [String: String] = [:]
        var normPathSources: [String: BadgeReadSource] = [:]
        for (k, v) in byAppPath {
            let nk = URL(fileURLWithPath: k).standardizedFileURL.path
            guard !nk.isEmpty else { continue }
            normPaths[nk] = v
            normPathSources[nk] = sourceByAppPath[k] ?? sourceByAppPath[nk] ?? .dockAX
        }

        self.byBundleID = normIDs
        self.byTitle = normTitles
        self.byAppPath = normPaths
        self.sourceByBundleID = normIDSources
        self.sourceByTitle = normTitleSources
        self.sourceByAppPath = normPathSources
        self.dockLaunchDate = dockLaunchDate
    }

    func resolveMatch(
        bundleIdentifier: String,
        appPath: String,
        candidateNames: [String]
    ) -> (label: String, source: BadgeReadSource)? {
        let normID = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !normID.isEmpty, let label = byBundleID[normID] {
            return (label, sourceByBundleID[normID] ?? .dockAX)
        }
        if !appPath.isEmpty {
            let stdPath = URL(fileURLWithPath: appPath).standardizedFileURL.path
            if let label = byAppPath[stdPath] {
                return (label, sourceByAppPath[stdPath] ?? .dockAX)
            }
        }
        for name in candidateNames {
            let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty, let label = byTitle[key] {
                return (label, sourceByTitle[key] ?? .dockAX)
            }
        }
        return nil
    }

    func mergingFallback(_ fallback: DockBadgeSnapshot) -> DockBadgeSnapshot {
        guard !fallback.byBundleID.isEmpty || !fallback.byAppPath.isEmpty || !fallback.byTitle.isEmpty else {
            return self
        }
        var mergedIDs = byBundleID
        var mergedIDSources = sourceByBundleID
        for (k, v) in fallback.byBundleID where mergedIDs[k] == nil {
            mergedIDs[k] = v
            mergedIDSources[k] = fallback.sourceByBundleID[k] ?? .windowTitle
        }

        var mergedPaths = byAppPath
        var mergedPathSources = sourceByAppPath
        for (k, v) in fallback.byAppPath where mergedPaths[k] == nil {
            mergedPaths[k] = v
            mergedPathSources[k] = fallback.sourceByAppPath[k] ?? .windowTitle
        }

        var mergedTitles = byTitle
        var mergedTitleSources = sourceByTitle
        for (k, v) in fallback.byTitle where mergedTitles[k] == nil {
            mergedTitles[k] = v
            mergedTitleSources[k] = fallback.sourceByTitle[k] ?? .windowTitle
        }

        return DockBadgeSnapshot(
            byBundleID: mergedIDs,
            byTitle: mergedTitles,
            byAppPath: mergedPaths,
            sourceByBundleID: mergedIDSources,
            sourceByTitle: mergedTitleSources,
            sourceByAppPath: mergedPathSources,
            dockLaunchDate: dockLaunchDate ?? fallback.dockLaunchDate
        )
    }

    static let empty = DockBadgeSnapshot(byBundleID: [:], byTitle: [:])
}

struct BadgeFallbackTarget: Equatable, Sendable {
    let bundleIdentifier: String
    let appPath: String
    let candidateNames: [String]
    let processIdentifier: pid_t
}

enum DockBadgeReadResult: Equatable, Sendable {
    case success(DockBadgeSnapshot)
    case failed
}

struct RunningAppInfo: Equatable, Sendable {
    let bundleIdentifier: String
    let bundleURL: URL?
    let localizedName: String?
    let launchDate: Date?
    let processIdentifier: pid_t?

    init(
        bundleIdentifier: String,
        bundleURL: URL?,
        localizedName: String?,
        launchDate: Date? = nil,
        processIdentifier: pid_t? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.bundleURL = bundleURL
        self.localizedName = localizedName
        self.launchDate = launchDate
        self.processIdentifier = processIdentifier
    }
}

private final class BundleAliasCache: @unchecked Sendable {
    static let shared = BundleAliasCache()
    private let lock = NSLock()
    private var storage: [String: [String]] = [:]

    func names(forStandardizedPath stdPath: String, compute: () -> [String]) -> [String] {
        lock.lock()
        if let existing = storage[stdPath] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let discovered = compute()
        lock.lock()
        storage[stdPath] = discovered
        lock.unlock()
        return discovered
    }
}

@MainActor
final class DockNestStore: ObservableObject {
    typealias TrustChecker = @Sendable () -> Bool
    typealias BadgeReader = @Sendable () -> DockBadgeReadResult
    typealias FallbackBadgeReader = @Sendable ([BadgeFallbackTarget]) -> DockBadgeSnapshot
    typealias PinnedPathsReader = @Sendable () -> [String]
    typealias RunningAppsProvider = @MainActor () -> [RunningAppInfo]
    typealias NativeAutohideReader = @Sendable () -> Bool?

    @Published var config: DockNestAppConfig
    @Published var selectedFolderID: String?
    @Published var trackedAppsByFolder: [String: [TrackedApp]] = [:]
    @Published var appBadgeDiagnostics: [AppBadgeDiagnostic] = []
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
    @Published var lastActionMessage: String? {
        didSet {
            toastClearTimer?.cancel()
            toastClearTimer = nil
            guard lastActionMessage != nil else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.lastActionMessage = nil
            }
            toastClearTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
        }
    }
    private var toastClearTimer: DispatchWorkItem?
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
    private let fallbackBadgeReader: FallbackBadgeReader
    private let pinnedPathsReader: PinnedPathsReader
    private let runningAppsProvider: RunningAppsProvider
    private let nativeAutohideReader: NativeAutohideReader
    private let suggestedFoldersProvider: (L10n) -> [FolderGroupConfig]

    private var demoCounts: [String: Int] = [:]
    private var previousBounceEligibleUnreadByFolder: [String: Int] = [:]
    private var previousUnreadByBundleID: [String: Int] = [:]
    private var unreadUpdatedAtByBundleID: [String: Date] = [:]
    private var unreadUpdateSequence: Int = 0
    private var unreadSequenceByBundleID: [String: Int] = [:]
    private var lastValidDockSnapshot: DockBadgeSnapshot = .empty
    private var lastKnownDockLaunchDate: Date?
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
        fallbackBadgeReader: @escaping FallbackBadgeReader = { DockNestStore.readFallbackBadges(for: $0) },
        pinnedPathsReader: @escaping PinnedPathsReader = { DockPersistenceManager.orderedPinnedAppPaths() },
        runningAppsProvider: @escaping RunningAppsProvider = { DockNestStore.systemRunningApps() },
        nativeAutohideReader: @escaping NativeAutohideReader = { NativeDockTakeoverManager.isNativeDockAutohideEnabled() },
        suggestedFoldersProvider: @escaping (L10n) -> [FolderGroupConfig] = { AppCatalog.defaultSuggestedFolders(l10n: $0) }
    ) {
        self.configFileURL = configFileURL
        self.trustChecker = trustChecker
        self.badgeReader = badgeReader
        self.fallbackBadgeReader = fallbackBadgeReader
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
        let readFallbacks = fallbackBadgeReader
        let readPinned = pinnedPathsReader
        let readAutohide = nativeAutohideReader
        let fallbackTargets = buildFallbackTargets(runningApps: runningAppsProvider())

        Self.pollQueue.async { [weak self] in
            let trusted = checkTrust()
            let dockLaunch = DockNestStore.currentDockLaunchDate()
            var badgeResult: DockBadgeReadResult = trusted ? readBadges() : .failed
            if trusted, case .success(let primary) = badgeResult, !fallbackTargets.isEmpty {
                let missingTargets = fallbackTargets.filter { target in
                    primary.resolveMatch(
                        bundleIdentifier: target.bundleIdentifier,
                        appPath: target.appPath,
                        candidateNames: target.candidateNames
                    ) == nil
                }
                if !missingTargets.isEmpty {
                    let fallback = readFallbacks(missingTargets)
                    badgeResult = .success(primary.mergingFallback(fallback))
                }
            }
            let pinnedPaths = readPinned()
            let liveAutohide = readAutohide()

            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.applyPollResult(
                    trusted: trusted,
                    badgeResult: badgeResult,
                    nativePinnedPaths: pinnedPaths,
                    runningApps: self.runningAppsProvider(),
                    liveNativeAutohide: liveAutohide,
                    dockLaunchDate: dockLaunch
                )
                self.isPollInFlight = false
                if self.pendingRefreshRequested {
                    self.pendingRefreshRequested = false
                    self.refreshNow()
                }
            }
        }
    }

    private func buildFallbackTargets(runningApps: [RunningAppInfo]) -> [BadgeFallbackTarget] {
        var runningByLowerID: [String: RunningAppInfo] = [:]
        for app in runningApps {
            let key = app.bundleIdentifier.lowercased()
            if runningByLowerID[key] == nil {
                runningByLowerID[key] = app
            }
        }
        var seen = Set<String>()
        var targets: [BadgeFallbackTarget] = []
        for folder in config.folders {
            for entry in folder.apps {
                let lowerID = entry.bundleIdentifier.lowercased()
                guard seen.insert(lowerID).inserted,
                      let running = runningByLowerID[lowerID],
                      let pid = running.processIdentifier else {
                    continue
                }
                let names = Self.candidateAppNames(
                    entryName: entry.name,
                    appPath: entry.appPath,
                    runningLocalizedName: running.localizedName
                )
                targets.append(
                    BadgeFallbackTarget(
                        bundleIdentifier: entry.bundleIdentifier,
                        appPath: entry.appPath,
                        candidateNames: names,
                        processIdentifier: pid
                    )
                )
            }
        }
        return targets
    }

    /// Deterministic state update entry point (used both by background polling and isolated regression tests).
    func applyPollResult(
        trusted: Bool,
        badgeResult: DockBadgeReadResult,
        nativePinnedPaths: [String],
        runningApps: [RunningAppInfo],
        liveNativeAutohide: Bool? = nil,
        dockLaunchDate: Date? = nil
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

        if let resolvedDockLaunch = effectiveSnapshot.dockLaunchDate ?? dockLaunchDate {
            lastKnownDockLaunchDate = resolvedDockLaunch
        }

        lastKnownPinnedPaths = nativePinnedPaths
        rebuildDerivedState(
            dockData: effectiveSnapshot,
            nativePinnedPaths: nativePinnedPaths,
            runningApps: runningApps,
            allowBounce: true,
            dockLaunchDate: effectiveSnapshot.dockLaunchDate ?? dockLaunchDate ?? lastKnownDockLaunchDate
        )
    }

    private func rebuildDerivedStateSync(allowBounce: Bool = true) {
        let dockData = isAccessibilityGranted ? lastValidDockSnapshot : .empty
        rebuildDerivedState(
            dockData: dockData,
            nativePinnedPaths: lastKnownPinnedPaths,
            runningApps: runningAppsProvider(),
            allowBounce: allowBounce,
            dockLaunchDate: dockData.dockLaunchDate ?? lastKnownDockLaunchDate
        )
    }

    private func rebuildDerivedState(
        dockData: DockBadgeSnapshot,
        nativePinnedPaths: [String],
        runningApps: [RunningAppInfo],
        allowBounce: Bool,
        dockLaunchDate: Date? = nil
    ) {
        var runningByLowerID: [String: RunningAppInfo] = [:]
        for app in runningApps {
            let key = app.bundleIdentifier.lowercased()
            if runningByLowerID[key] == nil {
                runningByLowerID[key] = app
            }
        }
        let effectiveDockLaunchDate = dockData.dockLaunchDate ?? dockLaunchDate

        // 1. Update every folder's child apps + live unread counts + unified diagnostics
        var groupedLowerBundleIDs = Set<String>()
        var nextFolderMap: [String: [TrackedApp]] = [:]
        var diagOrder: [String] = []
        var diagBuilders: [String: (entry: StoredAppEntry, folderIDs: [String], folderNames: [String], isRunning: Bool, rawLabel: String?, source: BadgeReadSource, launchedBeforeDockRestart: Bool, pref: AppBadgePreference)] = [:]

        for folder in config.folders {
            var list: [TrackedApp] = []
            var bounceEligibleTotal = 0

            for entry in folder.apps {
                let lowerID = entry.bundleIdentifier.lowercased()
                groupedLowerBundleIDs.insert(lowerID)
                let runningInfo = runningByLowerID[lowerID]
                let isRunning = runningInfo != nil
                let pref = appBadgePreference(for: entry.bundleIdentifier)
                let candidateNames = Self.candidateAppNames(
                    entryName: entry.name,
                    appPath: entry.appPath,
                    runningLocalizedName: runningInfo?.localizedName
                )

                let rawLabel: String?
                let source: BadgeReadSource
                if isDemoMode {
                    let simulated = demoCounts[entry.bundleIdentifier] ?? 0
                    rawLabel = simulated > 0 ? "\(simulated)" : nil
                    source = rawLabel != nil ? .demo : .none
                } else if let match = dockData.resolveMatch(
                    bundleIdentifier: entry.bundleIdentifier,
                    appPath: entry.appPath,
                    candidateNames: candidateNames
                ) {
                    rawLabel = match.label
                    source = match.source
                } else {
                    rawLabel = nil
                    source = .none
                }

                let launchedBeforeDockRestart = isRunning && Self.isLaunchedBeforeDockRestart(
                    appLaunchDate: runningInfo?.launchDate,
                    dockLaunchDate: effectiveDockLaunchDate
                )

                if var existing = diagBuilders[lowerID] {
                    if !existing.folderIDs.contains(folder.id) {
                        existing.folderIDs.append(folder.id)
                        existing.folderNames.append(folder.name)
                    }
                    diagBuilders[lowerID] = existing
                } else {
                    diagOrder.append(lowerID)
                    diagBuilders[lowerID] = (
                        entry: entry,
                        folderIDs: [folder.id],
                        folderNames: [folder.name],
                        isRunning: isRunning,
                        rawLabel: rawLabel,
                        source: source,
                        launchedBeforeDockRestart: launchedBeforeDockRestart,
                        pref: pref
                    )
                }

                let visibleRawLabel = pref.showBadge ? rawLabel : nil
                let parsed = BadgeParser.parse(visibleRawLabel)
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

                if pref.showBadge && pref.bounceOnNewBadge {
                    bounceEligibleTotal += effectiveScore
                }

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

            // Trigger gentle visual bounce animation on our Liquid Glass Dock when bounce-eligible unread increases
            // (respecting folder bounce setting, per-app badge/bounce settings, AND active Focus Profile mute/hide rules).
            let prevBounceTotal = previousBounceEligibleUnreadByFolder[folder.id] ?? bounceEligibleTotal
            let hiddenByProfile = activeProfile?.hiddenFolderIDs.contains(folder.id) ?? false
            let muted = isFolderMuted(folder.id)
            if allowBounce && !hiddenByProfile && !muted && bounceEligibleTotal > prevBounceTotal {
                triggerFolderBounce(folder.id)
            }
            previousBounceEligibleUnreadByFolder[folder.id] = bounceEligibleTotal
        }

        let nextDiagnostics: [AppBadgeDiagnostic] = diagOrder.compactMap { lowerID in
            guard let item = diagBuilders[lowerID] else { return nil }
            return AppBadgeDiagnostic(
                bundleIdentifier: item.entry.bundleIdentifier,
                name: item.entry.name,
                appPath: item.entry.appPath,
                folderIDs: item.folderIDs,
                folderNames: item.folderNames,
                isRunning: item.isRunning,
                rawBadgeLabel: item.rawLabel,
                badgeSource: item.source,
                launchedBeforeDockRestart: item.launchedBeforeDockRestart,
                preference: item.pref
            )
        }
        if appBadgeDiagnostics != nextDiagnostics {
            appBadgeDiagnostics = nextDiagnostics
        }

        if trackedAppsByFolder != nextFolderMap {
            trackedAppsByFolder = nextFolderMap
            onMenuBarStateChanged?()
        }

        // 2. Build Liquid Glass Dock's pinned apps (read-only mirror of native Dock persistent-apps,
        //    automatically HIDING all apps that belong to any DockNest folder!)
        var pinnedItems: [DockAppItem] = []
        var shownLowerBundleIDs = Set<String>(["com.apple.finder"])

        for path in nativePinnedPaths {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let url = URL(fileURLWithPath: path)
            guard let bundle = Bundle(url: url),
                  let bid = bundle.bundleIdentifier,
                  !bid.isEmpty,
                  !bid.hasPrefix("dev.docknest."),
                  !bid.hasPrefix("dev.badgefolder.") else {
                continue
            }
            let lowerID = bid.lowercased()
            guard !groupedLowerBundleIDs.contains(lowerID),
                  !shownLowerBundleIDs.contains(lowerID) else {
                continue
            }
            shownLowerBundleIDs.insert(lowerID)

            let rawName = url.deletingPathExtension().lastPathComponent
            let name = AppCatalog.localizedAppName(for: url, bundle: bundle, fallback: rawName)
            let runningInfo = runningByLowerID[lowerID]
            let pref = appBadgePreference(for: bid)
            let rawLabel: String? = pref.showBadge
                ? dockData.resolveMatch(
                    bundleIdentifier: bid,
                    appPath: path,
                    candidateNames: Self.candidateAppNames(entryName: name, appPath: path, runningLocalizedName: runningInfo?.localizedName)
                )?.label
                : nil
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
                    isRunning: runningInfo != nil,
                    badgeText: badgeText,
                    hasAnyUnread: parsed.count > 0 || parsed.hasDot
                )
            )
        }

        // 3. Build currently running unpinned apps (ALSO automatically HIDING all apps inside any DockNest folder!)
        var runningItems: [DockAppItem] = []
        for app in runningApps {
            let bid = app.bundleIdentifier
            let lowerID = bid.lowercased()
            guard !bid.isEmpty,
                  !bid.hasPrefix("dev.docknest."),
                  !bid.hasPrefix("dev.badgefolder."),
                  !groupedLowerBundleIDs.contains(lowerID),
                  !shownLowerBundleIDs.contains(lowerID),
                  let url = app.bundleURL else {
                continue
            }
            shownLowerBundleIDs.insert(lowerID)

            let path = url.standardizedFileURL.path
            let bundle = Bundle(url: url)
            let rawName = url.deletingPathExtension().lastPathComponent
            let name = bundle.map { AppCatalog.localizedAppName(for: url, bundle: $0, fallback: rawName) } ?? (app.localizedName ?? rawName)
            let pref = appBadgePreference(for: bid)
            let rawLabel: String? = pref.showBadge
                ? dockData.resolveMatch(
                    bundleIdentifier: bid,
                    appPath: path,
                    candidateNames: Self.candidateAppNames(entryName: name, appPath: path, runningLocalizedName: app.localizedName)
                )?.label
                : nil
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

    // MARK: - Per-App Badge Preferences & Notification Diagnostics

    func appBadgePreference(for bundleIdentifier: String) -> AppBadgePreference {
        let key = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return config.appBadgePreferences[key] ?? .default
    }

    func setAppBadgePreference(_ preference: AppBadgePreference, for bundleIdentifier: String) {
        let key = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return }
        if preference.isDefault {
            config.appBadgePreferences.removeValue(forKey: key)
        } else {
            config.appBadgePreferences[key] = preference
        }
        saveConfig()
        rebuildDerivedStateSync(allowBounce: false)
        onMenuBarStateChanged?()
    }

    var hasCustomAppBadgePreferences: Bool {
        !config.appBadgePreferences.isEmpty
    }

    var appsNeedingRelaunchSyncCount: Int {
        appBadgeDiagnostics.filter(\.needsRelaunchSync).count
    }

    func resetAppBadgePreferences() {
        guard !config.appBadgePreferences.isEmpty else { return }
        config.appBadgePreferences = [:]
        saveConfig()
        rebuildDerivedStateSync(allowBounce: false)
        onMenuBarStateChanged?()
        lastActionMessage = l10n.toastBadgePrefsReset
    }

    nonisolated static func notificationSettingsURL(bundleIdentifier: String?) -> URL {
        let base = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        guard let raw = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return URL(string: base)!
        }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+")
        let encoded = raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
        return URL(string: "\(base)?id=\(encoded)") ?? URL(string: base)!
    }

    func openSystemNotificationSettings(bundleIdentifier: String? = nil) {
        let url = Self.notificationSettingsURL(bundleIdentifier: bundleIdentifier)
        NSWorkspace.shared.open(url)
    }

    func relaunchApp(bundleIdentifier: String, appPath: String) {
        let fallbackName = URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
        let displayName = appBadgeDiagnostics.first(where: { $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame })?.name ?? fallbackName
        guard let target = AppCatalog.launchURL(bundleID: bundleIdentifier, path: appPath, alternatives: {
            let running = runningAppsProvider().first { $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame }?.bundleURL
            return [running, NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)].compactMap { $0 }
        }) else {
            reportLaunchFailure(l10n.launchFailed(displayName, missing: true))
            return
        }

        let running = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier?.caseInsensitiveCompare(bundleIdentifier) == .orderedSame
        }

        if running.isEmpty {
            openApp(bundleID: bundleIdentifier, path: target.path, activates: false) { [weak self] in
                guard let self else { return }
                self.lastActionMessage = self.l10n.toastAppRelaunched(displayName)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    self?.refreshNow()
                }
            }
            return
        }

        for app in running {
            app.terminate()
        }

        Task { @MainActor [weak self] in
            let deadline = Date().addingTimeInterval(4.0)
            while Date() < deadline && running.contains(where: { !$0.isTerminated }) {
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            guard let self else { return }
            if running.contains(where: { !$0.isTerminated }) {
                self.lastActionMessage = self.l10n.toastAppRelaunchWaiting(displayName)
                return
            }
            self.openApp(bundleID: bundleIdentifier, path: target.path, activates: false) { [weak self] in
                guard let self else { return }
                self.lastActionMessage = self.l10n.toastAppRelaunched(displayName)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    self?.refreshNow()
                }
            }
        }
    }

    // MARK: - Unread Hotkey Jumping & Cycling

    /// Returns badged apps across visible folders sorted by most recent badge increase first.
    func orderedUnreadApps(includeMuted: Bool = false) -> [TrackedApp] {
        var candidates: [TrackedApp] = []
        var seen = Set<String>()
        for folder in visibleFolders {
            if !includeMuted && (config.workspace.excludedFromUnread.contains(folder.id) || activeProfile?.mutedFolderIDs.contains(folder.id) == true) { continue }
            for app in trackedApps(for: folder.id) where app.hasAnyUnread {
                if !includeMuted && !appBadgePreference(for: app.bundleIdentifier).includeInUnreadJump {
                    continue
                }
                if seen.insert(app.bundleIdentifier.lowercased()).inserted {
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
        if let front = frontmostBundleID,
           let index = ordered.firstIndex(where: { $0.bundleIdentifier.caseInsensitiveCompare(front) == .orderedSame }) {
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
                    localizedName: app.localizedName,
                    launchDate: app.launchDate,
                    processIdentifier: app.processIdentifier
                )
            }
    }

    nonisolated static func currentDockLaunchDate() -> Date? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.launchDate
    }

    nonisolated static func isLaunchedBeforeDockRestart(
        appLaunchDate: Date?,
        dockLaunchDate: Date?,
        toleranceSeconds: TimeInterval = 1.0
    ) -> Bool {
        guard let appLaunch = appLaunchDate, let dockLaunch = dockLaunchDate else {
            return false
        }
        return appLaunch.addingTimeInterval(toleranceSeconds) < dockLaunch
    }

    nonisolated static func normalizeStatusLabel(_ raw: AnyObject?) -> String? {
        if let text = raw as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != "0" else { return nil }
            return trimmed
        }
        if let num = raw as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return nil
            }
            let intVal = num.intValue
            return intVal > 0 ? "\(intVal)" : nil
        }
        return nil
    }

    nonisolated static func extractMenuBarBadgeLabel(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        if trimmed == "•" || trimmed == "●" {
            return "•"
        }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        guard let regex = try? NSRegularExpression(pattern: "^([1-9]\\d{0,2}\\+?)$"),
              let match = regex.firstMatch(in: trimmed, range: range),
              let tokenRange = Range(match.range(at: 1), in: trimmed) else {
            return nil
        }
        return String(trimmed[tokenRange])
    }

    nonisolated static func extractWindowTitleBadgeLabel(_ title: String?, candidateAppNames: [String] = []) -> String? {
        guard let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        let fullRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)

        // 1. Leading unread indicator: "(3) App", "[12] App", "（99+） 应用"
        if let leadingRegex = try? NSRegularExpression(pattern: "^[\\(\\[\\（]([1-9]\\d{0,2}\\+?)[\\)\\]\\）]\\s+\\S"),
           let match = leadingRegex.firstMatch(in: trimmed, range: fullRange),
           let tokenRange = Range(match.range(at: 1), in: trimmed) {
            return String(trimmed[tokenRange])
        }

        // 2. Trailing unread indicator: "App (3)", "应用 (12)"
        if let trailingRegex = try? NSRegularExpression(pattern: "^(.+?)\\s*[\\(\\[\\（]([1-9]\\d{0,2}\\+?)[\\)\\]\\）]$"),
           let match = trailingRegex.firstMatch(in: trimmed, range: fullRange),
           let prefixRange = Range(match.range(at: 1), in: trimmed),
           let tokenRange = Range(match.range(at: 2), in: trimmed) {
            let prefix = String(trimmed[prefixRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prefix.isEmpty else { return nil }
            let normalizedCandidates = candidateAppNames
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            if !normalizedCandidates.isEmpty {
                guard normalizedCandidates.contains(prefix.lowercased()) else { return nil }
            } else {
                // Without candidate names, reject multi-segment titles like "Project - Channel (12)"
                if prefix.contains(" - ") || prefix.contains(" — ") || prefix.contains(" / ") {
                    return nil
                }
            }
            return String(trimmed[tokenRange])
        }

        return nil
    }

    nonisolated static func candidateAppNames(
        entryName: String,
        appPath: String,
        runningLocalizedName: String? = nil
    ) -> [String] {
        var collected: [String] = []
        var seen = Set<String>()
        func add(_ raw: String?) {
            guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
            let key = s.lowercased()
            if seen.insert(key).inserted {
                collected.append(s)
            }
        }

        add(entryName)
        add(runningLocalizedName)

        if !appPath.isEmpty {
            let stdPath = URL(fileURLWithPath: appPath).standardizedFileURL.path
            let cachedBundleNames = BundleAliasCache.shared.names(forStandardizedPath: stdPath) {
                var discovered: [String] = []
                let url = URL(fileURLWithPath: stdPath)
                let baseName = url.deletingPathExtension().lastPathComponent
                if !baseName.isEmpty { discovered.append(baseName) }
                if let bundle = Bundle(url: url) {
                    if let info = bundle.infoDictionary {
                        if let v = info["CFBundleDisplayName"] as? String { discovered.append(v) }
                        if let v = info["CFBundleName"] as? String { discovered.append(v) }
                    }
                    if let loc = bundle.localizedInfoDictionary {
                        if let v = loc["CFBundleDisplayName"] as? String { discovered.append(v) }
                        if let v = loc["CFBundleName"] as? String { discovered.append(v) }
                    }
                }
                return discovered
            }

            for name in cachedBundleNames {
                add(name)
            }
        }

        return collected
    }

    nonisolated static func readDockBadges() -> DockBadgeReadResult {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return .failed
        }
        let dockLaunchDate = dockApp.launchDate

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        AXUIElementSetMessagingTimeout(dockElement, 0.4)
        guard let children = copyAttribute(dockElement, attribute: kAXChildrenAttribute as String) as? [AXUIElement],
              !children.isEmpty else {
            return .failed
        }

        var byBundleID: [String: String] = [:]
        var byTitle: [String: String] = [:]
        var byAppPath: [String: String] = [:]
        var sourceByBundleID: [String: BadgeReadSource] = [:]
        var sourceByTitle: [String: BadgeReadSource] = [:]
        var sourceByAppPath: [String: BadgeReadSource] = [:]
        var readableListCount = 0

        for child in children {
            guard let listItems = copyAttribute(child, attribute: kAXChildrenAttribute as String) as? [AXUIElement],
                  !listItems.isEmpty else {
                continue
            }
            readableListCount += 1

            for item in listItems {
                guard let statusLabel = normalizeStatusLabel(copyAttribute(item, attribute: "AXStatusLabel")) else {
                    continue
                }

                let rawURLObj = copyAttribute(item, attribute: "AXURL")
                let resolvedURL: URL? = (rawURLObj as? URL) ?? (rawURLObj as? String).flatMap { URL(string: $0) }
                if let urlValue = resolvedURL {
                    let stdPath = urlValue.standardizedFileURL.path
                    if !stdPath.isEmpty {
                        byAppPath[stdPath] = statusLabel
                        sourceByAppPath[stdPath] = .dockAX
                    }
                    if let bundle = Bundle(url: urlValue),
                       let bundleID = bundle.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                       !bundleID.isEmpty {
                        byBundleID[bundleID] = statusLabel
                        sourceByBundleID[bundleID] = .dockAX
                    }
                }

                if let title = copyAttribute(item, attribute: kAXTitleAttribute as String) as? String {
                    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !cleanTitle.isEmpty {
                        byTitle[cleanTitle] = statusLabel
                        sourceByTitle[cleanTitle] = .dockAX
                    }
                }
            }
        }

        guard readableListCount > 0 else {
            return .failed
        }

        return .success(
            DockBadgeSnapshot(
                byBundleID: byBundleID,
                byTitle: byTitle,
                byAppPath: byAppPath,
                sourceByBundleID: sourceByBundleID,
                sourceByTitle: sourceByTitle,
                sourceByAppPath: sourceByAppPath,
                dockLaunchDate: dockLaunchDate
            )
        )
    }

    nonisolated static func readFallbackBadges(for targets: [BadgeFallbackTarget]) -> DockBadgeSnapshot {
        guard !targets.isEmpty else { return .empty }
        var byBundleID: [String: String] = [:]
        var sourceByBundleID: [String: BadgeReadSource] = [:]

        for target in targets {
            let normID = target.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !normID.isEmpty, target.processIdentifier > 0 else { continue }

            let appElement = AXUIElementCreateApplication(target.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, 0.15)

            // Fallback 1: App's own visible status bar items (AXExtrasMenuBar)
            if let extrasObj = copyAttribute(appElement, attribute: "AXExtrasMenuBar"),
               CFGetTypeID(extrasObj) == AXUIElementGetTypeID() {
                let extrasBar = extrasObj as! AXUIElement
                if let items = copyAttribute(extrasBar, attribute: kAXChildrenAttribute as String) as? [AXUIElement] {
                    var matchedMenuBar: String?
                    for item in items.prefix(6) {
                        if let status = normalizeStatusLabel(copyAttribute(item, attribute: "AXStatusLabel")) {
                            matchedMenuBar = status
                            break
                        }
                        if let title = copyAttribute(item, attribute: kAXTitleAttribute as String) as? String,
                           let extracted = extractMenuBarBadgeLabel(title) {
                            matchedMenuBar = extracted
                            break
                        }
                    }
                    if let matchedMenuBar {
                        byBundleID[normID] = matchedMenuBar
                        sourceByBundleID[normID] = .menuBarTitle
                        continue
                    }
                }
            }

            // Fallback 2: Strict unread count pattern in app window titles
            if let windows = copyAttribute(appElement, attribute: kAXWindowsAttribute as String) as? [AXUIElement] {
                for window in windows.prefix(6) {
                    if let title = copyAttribute(window, attribute: kAXTitleAttribute as String) as? String,
                       let extracted = extractWindowTitleBadgeLabel(title, candidateAppNames: target.candidateNames) {
                        byBundleID[normID] = extracted
                        sourceByBundleID[normID] = .windowTitle
                        break
                    }
                }
            }
        }

        return DockBadgeSnapshot(
            byBundleID: byBundleID,
            byTitle: [:],
            sourceByBundleID: sourceByBundleID
        )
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
