import AppKit
import Foundation
import SwiftUI

private final class MockDockBackend: DockDefaultsBackend, @unchecked Sendable {
    private let lock = NSLock()
    var values: [String: String] = [:]
    var failWrites = false
    var failReads = false
    var allowSmooth = false
    var writeDelaySeconds: TimeInterval = 0
    var restartCount = 0

    func read(key: String) -> DockPreferenceReadResult {
        lock.lock()
        defer { lock.unlock() }
        if failReads { return .failed }
        if let v = values[key] { return .value(v) }
        return .missing
    }

    func writeBool(key: String, value: Bool) -> Bool {
        let delay: TimeInterval
        lock.lock()
        delay = writeDelaySeconds
        lock.unlock()
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }

        lock.lock()
        defer { lock.unlock() }
        if failWrites { return false }
        values[key] = value ? "1" : "0"
        return true
    }

    func writeFloat(key: String, rawValue: String) -> Bool {
        let delay: TimeInterval
        lock.lock()
        delay = writeDelaySeconds
        lock.unlock()
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }

        lock.lock()
        defer { lock.unlock() }
        if failWrites { return false }
        values[key] = rawValue
        return true
    }

    func delete(key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if failWrites { return false }
        values.removeValue(forKey: key)
        return true
    }

    func setAutohideSmoothly(_ enabled: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard allowSmooth && !failWrites else { return false }
        values["autohide"] = enabled ? "1" : "0"
        return true
    }

    func restartDockProcess() {
        lock.lock()
        restartCount += 1
        lock.unlock()
    }
}

private func assertTrue(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("FAIL: \(msg)\n", stderr)
        exit(1)
    }
}

private func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ msg: String) {
    if actual != expected {
        fputs("FAIL: \(msg) (actual=\(actual), expected=\(expected))\n", stderr)
        exit(1)
    }
}

private func makeTempDir() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DockNestVerify-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private final class AtomicBoolBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return storage }
        set { lock.lock(); defer { lock.unlock() }; storage = newValue }
    }
}

private func findScrollView(in view: NSView) -> NSScrollView? {
    if let sv = view as? NSScrollView { return sv }
    for sub in view.subviews {
        if let found = findScrollView(in: sub) { return found }
    }
    return nil
}

@MainActor
private func runAllChecks() {
    let tempRoot = makeTempDir()
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    // ---------------------------------------------------------
    // 1. Native Dock restore: failure preserves flag, precision 0.1234, missing key existence, race serialization
    // ---------------------------------------------------------
    do {
        let suiteName = "dev.docknest.verify.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let backend = MockDockBackend()
        // autohide key originally absent; autohide-delay originally 0.1234
        backend.values["autohide-delay"] = "0.1234"

        let controller = NativeDockTakeoverController(backend: backend, defaults: defaults, settleDelaySeconds: 0)
        assertTrue(controller.enableTakeoverSync(), "enableTakeoverSync should succeed")
        assertTrue(controller.isTakeoverActive, "isTakeoverActive should be true after enable")
        assertTrue(backend.values["autohide"] == "1" && backend.values["autohide-delay"] == "1000", "takeover writes expected")

        // Simulate restore write failure -> backup flag MUST remain true
        backend.failWrites = true
        assertTrue(!controller.restoreNativeDockSync(), "restore should fail when backend writes fail")
        assertTrue(controller.isTakeoverActive, "backup flag must stay true after failed restore")
        assertTrue(backend.values["autohide"] == "1" && backend.values["autohide-delay"] == "1000", "dock unchanged on failed write")

        // Recover backend writes -> retry restore succeeds with exact key absence & 0.1234 precision
        backend.failWrites = false
        assertTrue(controller.restoreNativeDockSync(), "retry restore should succeed")
        assertTrue(!controller.isTakeoverActive, "backup flag should clear after verified restore")
        assertTrue(backend.values["autohide"] == nil, "originally absent autohide key must be deleted, not set false")
        assertTrue(backend.values["autohide-delay"] == "0.1234", "autohide-delay precision 0.1234 must be preserved, got \(backend.values["autohide-delay"] ?? "nil")")

        // Race test: slow async enable immediately followed by sync restore
        backend.values = ["autohide": "0", "autohide-delay": "0.1234"]
        backend.writeDelaySeconds = 0.08
        let enableDone = DispatchSemaphore(value: 0)
        controller.enableTakeoverAsync { _ in
            enableDone.signal()
        }
        Thread.sleep(forTimeInterval: 0.02)
        let restoredAfterRace = controller.restoreNativeDockSync()
        _ = enableDone.wait(timeout: .now() + 2.0)

        assertTrue(restoredAfterRace, "sync restore during slow async enable should succeed")
        assertTrue(!controller.isTakeoverActive, "takeover flag must be false after serialized race restore")
        assertTrue(backend.values["autohide"] == "0", "autohide must end at 0 after race, got \(backend.values["autohide"] ?? "nil")")
        assertTrue(backend.values["autohide-delay"] == "0.1234", "delay must end at 0.1234 after race, got \(backend.values["autohide-delay"] ?? "nil")")

        // Smooth zero-restart path test (System Events succeeds -> ZERO killall Dock, delay untouched!)
        let smoothBackend = MockDockBackend()
        smoothBackend.allowSmooth = true
        smoothBackend.values["autohide-delay"] = "0.1234"
        let smoothCtrl = NativeDockTakeoverController(backend: smoothBackend, defaults: defaults, settleDelaySeconds: 0)
        let enableRes = smoothCtrl.enableTakeoverDetailedSync()
        assertTrue(enableRes.succeeded && enableRes.usedSmoothTransition, "smooth path should succeed without restart")
        assertTrue(smoothBackend.restartCount == 0, "smooth path must NOT call restartDockProcess")
        assertTrue(!smoothCtrl.willRestartDockOnRestore, "pure smooth takeover does not require Dock restart on restore")
        assertTrue(smoothBackend.values["autohide"] == "1" && smoothBackend.values["autohide-delay"] == "0.1234", "smooth path keeps original delay untouched")

        // Upgrade smooth takeover to bottom-edge suppression -> locks autohide-delay=1000 & marks modifiedDelay
        assertTrue(smoothCtrl.ensureBottomEdgeSuppressedSync(), "ensureBottomEdgeSuppressedSync should succeed")
        assertTrue(smoothBackend.values["autohide-delay"] == "1000", "bottom-edge suppression must write autohide-delay=1000")
        assertTrue(smoothCtrl.willRestartDockOnRestore, "modified delay must require Dock reload on restore")
        let suppressedRestore = smoothCtrl.restoreNativeDockDetailedSync()
        assertTrue(suppressedRestore.succeeded && !suppressedRestore.usedSmoothTransition, "restore after suppression must verify & reload Dock")
        assertTrue(smoothBackend.values["autohide"] == nil && smoothBackend.values["autohide-delay"] == "0.1234", "restore after suppression must preserve exact 0.1234 delay")

        // Direct takeover with suppressBottomEdgePeek: true immediately locks autohide-delay=1000
        let directSuppressed = smoothCtrl.enableTakeoverDetailedSync(suppressBottomEdgePeek: true)
        assertTrue(directSuppressed.succeeded && !directSuppressed.usedSmoothTransition, "direct suppressed takeover writes delay=1000")
        assertTrue(smoothBackend.values["autohide"] == "1" && smoothBackend.values["autohide-delay"] == "1000", "direct suppressed takeover writes both keys")
        assertTrue(smoothCtrl.restoreNativeDockDetailedSync().succeeded, "direct suppressed takeover restores cleanly")
        assertTrue(smoothBackend.values["autohide"] == nil && smoothBackend.values["autohide-delay"] == "0.1234", "direct suppressed restore cleans keys & restores 0.1234")

        // Pure smooth round-trip with 0 restarts
        smoothBackend.restartCount = 0
        assertTrue(smoothCtrl.enableTakeoverDetailedSync().usedSmoothTransition, "pure smooth enable")
        let restoreRes = smoothCtrl.restoreNativeDockDetailedSync()
        assertTrue(restoreRes.succeeded && restoreRes.usedSmoothTransition, "smooth restore should succeed without restart")
        assertTrue(smoothBackend.restartCount == 0, "smooth restore must NOT call restartDockProcess")
        assertTrue(smoothBackend.values["autohide"] == nil && smoothBackend.values["autohide-delay"] == "0.1234", "smooth restore cleans key existence & preserves delay")

        // Real zero-subprocess CFPreferences backend test on an isolated throwaway domain
        let isolatedDomain = "dev.docknest.verify.cfpref.\(UUID().uuidString)"
        let cfBackend = SystemDockDefaultsBackend(domain: isolatedDomain, allowSmoothSystemEvents: false, restartHandler: {})
        defer {
            _ = cfBackend.delete(key: "autohide")
            _ = cfBackend.delete(key: "autohide-delay")
        }
        assertTrue(cfBackend.read(key: "autohide") == .missing, "fresh CFPreferences domain key must be .missing")
        assertTrue(cfBackend.writeFloat(key: "autohide-delay", rawValue: "0.1234"), "CFPreferences writeFloat should succeed")
        let cfController = NativeDockTakeoverController(backend: cfBackend, defaults: defaults, settleDelaySeconds: 0)
        assertTrue(cfController.enableTakeoverSync(), "CFPreferences enableTakeoverSync should succeed")
        assertTrue(cfBackend.read(key: "autohide") == .value("1"), "CFPreferences should write autohide=1")
        assertTrue(cfController.restoreNativeDockSync(), "CFPreferences restoreNativeDockSync should succeed")
        assertTrue(cfBackend.read(key: "autohide") == .missing, "CFPreferences restore must delete originally absent autohide key")
        assertTrue(cfBackend.read(key: "autohide-delay") == .value("0.1234"), "CFPreferences restore must preserve exact 0.1234 delay")
        print("PASS [1/15]: NativeDockTakeoverManager CFPreferences backend, serialization, failure preservation & precision")
    }

    // ---------------------------------------------------------
    // 2. Config decoding: unknown field fallback preserves folders; truncated JSON untouched + backup recovery
    // ---------------------------------------------------------
    do {
        let unknownTintURL = tempRoot.appendingPathComponent("unknown_tint.json")
        let rawUnknown = """
        {
          "hasCompletedOnboarding": true,
          "dockSurfaceTint": "nonexistent_future_tint",
          "popoverSurfaceTint": "nonexistent_popover_tint",
          "language": "martian",
          "folders": [
            { "id": "f1", "name": "工作群", "coverStyle": "grid2x2", "glassTheme": "unknown_theme", "popoverStyle": "unknown_popover_style", "symbolName": "folder.fill", "gridColumns": 3, "bounceOnNewBadge": true, "apps": [] },
            { "id": "f2", "name": "设计组", "coverStyle": "unknown_cover", "glassTheme": "ocean", "symbolName": "folder.fill", "gridColumns": 4, "bounceOnNewBadge": false, "apps": [] }
          ]
        }
        """
        try! rawUnknown.data(using: .utf8)!.write(to: unknownTintURL)
        let store1 = DockNestStore(
            configFileURL: unknownTintURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            suggestedFoldersProvider: { _ in [] }
        )
        assertTrue(store1.corruptedConfigURL == nil, "unknown enum value must NOT mark config corrupted")
        assertTrue(store1.config.folders.count == 2, "must preserve 2/2 folders on unknown dockSurfaceTint, got \(store1.config.folders.count)")
        assertTrue(store1.config.dockSurfaceTint == .darkSmoke, "unknown dockSurfaceTint must fall back to .darkSmoke")
        assertTrue(store1.config.popoverSurfaceTint == .followSystem, "unknown popoverSurfaceTint must fall back to .followSystem")
        assertTrue(store1.config.folders[0].popoverStyle == .compactGrid, "unknown popoverStyle must fall back to .compactGrid")
        assertTrue(store1.config.folders[0].glassTheme == .frost, "unknown glassTheme must fall back to .frost")
        assertTrue(store1.config.folders[1].coverStyle == .grid2x2, "unknown coverStyle must fall back to .grid2x2")
        assertTrue(String(data: try! Data(contentsOf: unknownTintURL), encoding: .utf8) == rawUnknown, "existing config file must not be overwritten at startup")

        // Truncated JSON test
        let truncatedURL = tempRoot.appendingPathComponent("truncated.json")
        let brokenText = "{ \"folders\": [ { \"id\": \"keep-me\""
        try! brokenText.data(using: .utf8)!.write(to: truncatedURL)
        let store2 = DockNestStore(
            configFileURL: truncatedURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            suggestedFoldersProvider: { _ in [FolderGroupConfig.makeDefault(name: "默认")] }
        )
        assertTrue(store2.corruptedConfigURL == truncatedURL, "truncated JSON must populate corruptedConfigURL")
        store2.setDockIconSize(54) // Attempt mutation while locked
        assertTrue(String(data: try! Data(contentsOf: truncatedURL), encoding: .utf8) == brokenText, "corrupted config must stay untouched on disk before explicit recovery")

        let backupURL = store2.recoverFromCorruptedConfig()
        assertTrue(backupURL != nil && FileManager.default.fileExists(atPath: backupURL!.path), "recovery must create corrupted backup copy")
        assertTrue(String(data: try! Data(contentsOf: backupURL!), encoding: .utf8) == brokenText, "backup copy must match original corrupted bytes")
        assertTrue(store2.corruptedConfigURL == nil, "corruptedConfigURL clears after recovery")
        assertTrue(store2.config.folders.count == 1, "fresh default folder restored after recovery")

        // Missing file test
        let missingURL = tempRoot.appendingPathComponent("fresh_missing.json")
        let store3 = DockNestStore(
            configFileURL: missingURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            suggestedFoldersProvider: { _ in [FolderGroupConfig.makeDefault(name: "初始分类")] }
        )
        assertTrue(FileManager.default.fileExists(atPath: missingURL.path), "missing config file should initialize on disk")
        assertTrue(store3.config.folders.count == 1, "missing config seeds suggested folder")
        print("PASS [2/15]: Config resilient decoding, missing-only init & corrupted file protection")
    }

    // ---------------------------------------------------------
    // 3. Onboarding preserves existing user folders (never wipes 3 -> 1)
    // ---------------------------------------------------------
    do {
        let onboardingURL = tempRoot.appendingPathComponent("onboarding_preserve.json")
        var preConfig = DockNestAppConfig.empty
        preConfig.hasCompletedOnboarding = false
        preConfig.folders = [
            FolderGroupConfig.makeDefault(name: "分类A"),
            FolderGroupConfig.makeDefault(name: "分类B"),
            FolderGroupConfig.makeDefault(name: "分类C")
        ]
        try! JSONEncoder().encode(preConfig).write(to: onboardingURL)

        let store = DockNestStore(
            configFileURL: onboardingURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            suggestedFoldersProvider: { _ in [] }
        )
        assertTrue(store.config.folders.count == 3, "should load 3 pre-existing folders")

        let wizardFolder = FolderGroupConfig.makeDefault(name: "向导新建")
        store.completeOnboarding(initialFolders: [wizardFolder])
        assertTrue(store.config.hasCompletedOnboarding, "onboarding should be marked completed")
        let names = Set(store.config.folders.map { $0.name })
        assertTrue(names.contains("分类A") && names.contains("分类B") && names.contains("分类C"), "all 3 existing folders must survive onboarding, got \(names)")
        assertTrue(names.contains("向导新建"), "wizard folder should also be kept")

        // Fresh launch (missing file) replaces untouched single seed folder cleanly without duplicate
        let freshURL = tempRoot.appendingPathComponent("onboarding_fresh.json")
        let freshStore = DockNestStore(
            configFileURL: freshURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            suggestedFoldersProvider: { _ in [FolderGroupConfig.makeDefault(name: "默认")] }
        )
        freshStore.completeOnboarding(initialFolders: [FolderGroupConfig.makeDefault(name: "我的通讯")])
        assertTrue(freshStore.config.folders.count == 1 && freshStore.config.folders[0].name == "我的通讯", "fresh untouched seed should cleanly become wizard folder")
        print("PASS [3/15]: Onboarding preserves pre-existing folders & handles fresh seed cleanly")
    }

    // ---------------------------------------------------------
    // 4. Badge read failure preserves last valid unread count, avoids false bounce, runs off main thread
    // ---------------------------------------------------------
    do {
        let badgeURL = tempRoot.appendingPathComponent("badges.json")
        var cfg = DockNestAppConfig.empty
        cfg.hasCompletedOnboarding = true
        let folder = FolderGroupConfig.makeDefault(
            name: "通讯",
            apps: [StoredAppEntry(bundleIdentifier: "com.test.chat", name: "TestChat", appPath: "/Applications/TestChat.app")]
        )
        cfg.folders = [folder]
        try! JSONEncoder().encode(cfg).write(to: badgeURL)

        let ranOffMainThread = AtomicBoolBox()
        let bgDone = DispatchSemaphore(value: 0)

        let store = DockNestStore(
            configFileURL: badgeURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: {
                ranOffMainThread.value = !Thread.isMainThread
                bgDone.signal()
                return .success(DockBadgeSnapshot(byBundleID: ["com.test.chat": "7"], byTitle: [:]))
            },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            suggestedFoldersProvider: { _ in [] }
        )

        // Initial 7 unread
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(byBundleID: ["com.test.chat": "7"], byTitle: [:])),
            nativePinnedPaths: [],
            runningApps: []
        )
        assertTrue(store.dockBadgeSummary(for: folder.id) == "7", "should show 7 unread")
        store.bouncingFolderID = nil

        // Transient AX read failure -> MUST retain 7 unread
        store.applyPollResult(trusted: true, badgeResult: .failed, nativePinnedPaths: [], runningApps: [])
        assertTrue(store.dockBadgeSummary(for: folder.id) == "7", "transient AX failure must keep 7 unread, got \(store.dockBadgeSummary(for: folder.id) ?? "nil")")
        assertTrue(store.isBadgeReadDegraded, "should flag degraded read state")

        // Recovery with same 7 unread -> MUST NOT trigger false bounce
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(byBundleID: ["com.test.chat": "7"], byTitle: [:])),
            nativePinnedPaths: [],
            runningApps: []
        )
        assertTrue(store.dockBadgeSummary(for: folder.id) == "7", "should still show 7 unread")
        assertTrue(store.bouncingFolderID == nil, "recovering same 7 unread must NOT trigger false bounce")
        assertTrue(!store.isBadgeReadDegraded, "degraded flag clears on success")

        // Legitimate empty read -> clears unread cleanly
        store.applyPollResult(trusted: true, badgeResult: .success(.empty), nativePinnedPaths: [], runningApps: [])
        assertTrue(store.dockBadgeSummary(for: folder.id) == nil, "legitimate empty read should clear unread")

        // Genuine increase 0 -> 2 triggers bounce
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(byBundleID: ["com.test.chat": "2"], byTitle: [:])),
            nativePinnedPaths: [],
            runningApps: []
        )
        assertTrue(store.bouncingFolderID == folder.id, "genuine unread increase 0->2 should trigger bounce")

        // Verify refreshNow() runs badgeReader off the main thread
        store.refreshNow()
        assertTrue(bgDone.wait(timeout: .now() + 2.0) == .success, "background poll should execute")
        assertTrue(ranOffMainThread.value, "badgeReader must run on background serial queue, not main thread")

        // Verify takeover state self-heals when native Dock autohide becomes false externally (prevents overlap)
        store.config.takeoverNativeDock = true
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(.empty),
            nativePinnedPaths: [],
            runningApps: [],
            liveNativeAutohide: false
        )
        assertTrue(!store.config.takeoverNativeDock, "takeoverNativeDock must auto-sync to false when native Dock is visible")

        // Verify v0.5.0 config migration & auto-resume takeover on relaunch after clean quit/reboot
        let legacyTakeoverURL = tempRoot.appendingPathComponent("legacy_takeover.json")
        let legacyRaw = """
        {
          "hasCompletedOnboarding": true,
          "showCustomDock": true,
          "takeoverNativeDock": true,
          "folders": []
        }
        """
        try! legacyRaw.data(using: .utf8)!.write(to: legacyTakeoverURL)
        let relaunchStore = DockNestStore(
            configFileURL: legacyTakeoverURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            nativeAutohideReader: { false },
            suggestedFoldersProvider: { _ in [] }
        )
        assertTrue(relaunchStore.config.preferTakeoverOnLaunch, "legacy v0.5.0 config with takeoverNativeDock=true must migrate preferTakeoverOnLaunch=true")
        assertTrue(!relaunchStore.config.takeoverNativeDock, "live takeoverNativeDock starts false after clean quit restored native Dock")
        assertTrue(relaunchStore.shouldAutoResumeTakeoverOnLaunch, "completed onboarding + preferTakeoverOnLaunch must trigger auto-resume on launch")

        // Explicit user restore clears launch preference so next launch stays in safe preview mode
        relaunchStore.commitTakeoverState(false, updateLaunchPreference: false)
        assertTrue(!relaunchStore.config.preferTakeoverOnLaunch && !relaunchStore.shouldAutoResumeTakeoverOnLaunch, "explicit restore must disable auto-resume on next launch")

        // Incomplete onboarding must never auto-resume takeover
        relaunchStore.config.hasCompletedOnboarding = false
        relaunchStore.config.preferTakeoverOnLaunch = true
        assertTrue(!relaunchStore.shouldAutoResumeTakeoverOnLaunch, "incomplete onboarding must never auto-resume takeover")
        print("PASS [4/15]: Badge failure retention, zero false bounce, background polling, anti-overlap & auto-resume sync")
    }

    // ---------------------------------------------------------
    // 5. Popover layout styles (Smart Grid Option B + Horizontal Capsule Option A) & 18-app scrolling
    // ---------------------------------------------------------
    do {
        _ = NSApplication.shared

        // Verify adaptive metrics for Option B (Smart Grid) & Option A (Horizontal Capsule)
        let grid4 = FolderPopoverMetrics.compute(style: .compactGrid, appCount: 4, showPermissionBanner: false, showDemoBanner: false)
        assertTrue(grid4.columns == 2 && grid4.rows == 2, "4 apps in Smart Grid must be 2x2, got \(grid4.columns)x\(grid4.rows)")
        let grid6 = FolderPopoverMetrics.compute(style: .compactGrid, appCount: 6, showPermissionBanner: false, showDemoBanner: false)
        assertTrue(grid6.columns == 3 && grid6.rows == 2, "6 apps in Smart Grid must be 3x2, got \(grid6.columns)x\(grid6.rows)")
        let cap4 = FolderPopoverMetrics.compute(style: .horizontalCapsule, appCount: 4, showPermissionBanner: false, showDemoBanner: false)
        assertTrue(cap4.columns == 4 && cap4.rows == 1 && cap4.height < 140, "4 apps in Horizontal Capsule must be compact single-row, got \(cap4.columns)x\(cap4.rows) h=\(cap4.height)")

        let scrollURL = tempRoot.appendingPathComponent("scroll18.json")
        var apps: [StoredAppEntry] = []
        for i in 1...18 {
            apps.append(StoredAppEntry(bundleIdentifier: "com.test.app\(i)", name: "App \(i)", appPath: "/System/Applications/Utilities/Terminal.app"))
        }
        var cfg = DockNestAppConfig.empty
        cfg.hasCompletedOnboarding = true
        cfg.folders = [FolderGroupConfig.makeDefault(name: "大文件夹", apps: apps)]
        try! JSONEncoder().encode(cfg).write(to: scrollURL)

        let store = DockNestStore(
            configFileURL: scrollURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            suggestedFoldersProvider: { _ in [] }
        )
        let grid18 = FolderPopoverMetrics.compute(style: .compactGrid, appCount: 18, showPermissionBanner: false, showDemoBanner: false)
        let viewState = FolderViewState()
        let view = FolderPopoverView(store: store, viewState: viewState, onDismiss: {}, onOpenStudio: {})
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: grid18.width, height: grid18.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        hosting.frame = NSRect(x: 0, y: 0, width: grid18.width, height: grid18.height)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hosting.layoutSubtreeIfNeeded()

        let scrollView = findScrollView(in: hosting)
        assertTrue(scrollView != nil, "18-app folder popover must contain an NSScrollView")
        if let sv = scrollView {
            let docHeight = sv.documentView?.frame.height ?? 0
            let clipHeight = sv.contentView.bounds.height
            assertTrue(sv.frame.height <= 500 && sv.frame.height > 200, "scrollView viewport should fit inside 500pt panel, got \(sv.frame.height)")
            assertTrue(docHeight > clipHeight, "18-app document height (\(docHeight)) should exceed viewport (\(clipHeight)) for vertical scrolling")
        }
        window.close()
        print("PASS [5/15]: Smart Grid (2x2/3x2/4xN scroll) & Horizontal Capsule metrics and 18-app scrolling verified")
    }

    // ---------------------------------------------------------
    // 6. Subdirectory app discovery (Terminal.app) & stopping at .app boundary
    // ---------------------------------------------------------
    do {
        let sysApps = AppCatalog.scanInstalledApps(searchRoots: [URL(fileURLWithPath: "/System/Applications", isDirectory: true)])
        assertTrue(
            sysApps.contains(where: { $0.bundleIdentifier == "com.apple.Terminal" }),
            "scanInstalledApps must find /System/Applications/Utilities/Terminal.app"
        )

        // Synthetic fixture: SubDir/Outer.app containing Contents/Helpers/InnerHelper.app
        let fixtureRoot = tempRoot.appendingPathComponent("AppsFixture", isDirectory: true)
        let outerApp = fixtureRoot.appendingPathComponent("Utilities/Outer.app", isDirectory: true)
        let innerApp = outerApp.appendingPathComponent("Contents/Helpers/InnerHelper.app", isDirectory: true)
        try! FileManager.default.createDirectory(at: innerApp.appendingPathComponent("Contents", isDirectory: true), withIntermediateDirectories: true)

        let outerPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>com.verify.outer</string>
            <key>CFBundleName</key><string>Outer</string>
        </dict></plist>
        """
        let innerPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>com.verify.inner</string>
            <key>CFBundleName</key><string>InnerHelper</string>
        </dict></plist>
        """
        try! outerPlist.data(using: .utf8)!.write(to: outerApp.appendingPathComponent("Contents/Info.plist"))
        try! innerPlist.data(using: .utf8)!.write(to: innerApp.appendingPathComponent("Contents/Info.plist"))

        let fixtureApps = AppCatalog.scanInstalledApps(searchRoots: [fixtureRoot])
        let ids = Set(fixtureApps.map { $0.bundleIdentifier })
        assertTrue(ids.contains("com.verify.outer"), "must discover app inside subdirectory")
        assertTrue(!ids.contains("com.verify.inner"), "must NOT descend inside .app package to discover nested helper apps")
        print("PASS [6/15]: AppCatalog discovers Utilities/Terminal.app and stops at .app boundaries")
    }

    // ---------------------------------------------------------
    // 7. Dock click-through: transparent dead zone above/beside visible glass capsule must pass through
    // ---------------------------------------------------------
    do {
        let capsule = NSRect(x: 200, y: 12, width: 800, height: 84) // maxY = 96
        // 1pt above visible glass border (where underlying app buttons like Cancel/Save sit) -> MUST pass through!
        assertTrue(
            !CustomDockController.shouldCaptureMouse(point: NSPoint(x: 600, y: 97), capsuleScreenRect: capsule, isDragging: false),
            "point 1pt above visible Dock capsule must pass through to underlying window"
        )
        // Side transparent margin -> MUST pass through!
        assertTrue(
            !CustomDockController.shouldCaptureMouse(point: NSPoint(x: 195, y: 50), capsuleScreenRect: capsule, isDragging: false),
            "point in side transparent margin must pass through"
        )
        // Inside visible glass capsule -> MUST capture!
        assertTrue(
            CustomDockController.shouldCaptureMouse(point: NSPoint(x: 600, y: 50), capsuleScreenRect: capsule, isDragging: false),
            "point inside visible Dock capsule must be captured"
        )
        // During active drag -> MUST capture even if cursor drifts slightly above capsule!
        assertTrue(
            CustomDockController.shouldCaptureMouse(point: NSPoint(x: 600, y: 110), capsuleScreenRect: capsule, isDragging: true),
            "active drag gesture must keep capturing mouse even above capsule"
        )
        print("PASS [7/15]: CustomDockController click-through outside visible glass capsule verified")
    }

    // ---------------------------------------------------------
    // 8. Focus Profiles: hide folders without leaking apps to main Dock & mute bounce
    // ---------------------------------------------------------
    do {
        let cfgURL = tempRoot.appendingPathComponent("profiles_config.json")
        let workFolder = FolderGroupConfig.makeDefault(
            name: "Work Chat",
            apps: [StoredAppEntry(bundleIdentifier: "com.test.workchat", name: "WorkChat", appPath: "/System/Applications/Notes.app")]
        )
        let personalFolder = FolderGroupConfig.makeDefault(
            name: "Personal",
            apps: [StoredAppEntry(bundleIdentifier: "com.test.personal", name: "Personal", appPath: "/System/Applications/Mail.app")]
        )
        let offWork = FocusProfile(
            name: "Off-Work",
            symbolName: "moon.stars.fill",
            hiddenFolderIDs: [workFolder.id],
            mutedFolderIDs: [workFolder.id, personalFolder.id]
        )
        var initial = DockNestAppConfig.empty
        initial.hasCompletedOnboarding = true
        initial.folders = [workFolder, personalFolder]
        initial.focusProfiles = [offWork]
        try! JSONEncoder().encode(initial).write(to: cfgURL)

        let runningApps = [
            RunningAppInfo(bundleIdentifier: "com.test.workchat", bundleURL: URL(fileURLWithPath: "/System/Applications/Notes.app"), localizedName: "WorkChat"),
            RunningAppInfo(bundleIdentifier: "com.test.personal", bundleURL: URL(fileURLWithPath: "/System/Applications/Mail.app"), localizedName: "Personal")
        ]
        let store = DockNestStore(
            configFileURL: cfgURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { runningApps }
        )

        assertEqual(store.visibleFolders.count, 2, "all folders visible by default")
        store.setActiveProfile(offWork.id)
        assertEqual(store.visibleFolders.count, 1, "Off-Work profile must hide Work Chat folder")
        assertEqual(store.visibleFolders[0].id, personalFolder.id, "Personal folder stays visible")
        assertTrue(!store.dockMainEntries.contains(where: { $0.id == "folder:\(workFolder.id)" }), "hidden folder must not appear on main Dock")
        assertTrue(!store.dockRunningApps.contains(where: { $0.bundleIdentifier == "com.test.workchat" }), "hidden folder's running apps must NOT spill back onto main Dock")

        // Badge arrives on muted personal folder -> must NOT trigger bounce
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(byBundleID: ["com.test.personal": "4"], byTitle: [:])),
            nativePinnedPaths: [],
            runningApps: runningApps
        )
        assertTrue(store.bouncingFolderID == nil, "muted folder in Focus Profile must NOT bounce")

        store.setActiveProfile(nil)
        assertEqual(store.visibleFolders.count, 2, "switching back to All restores both folders")
        print("PASS [8/15]: Focus Profiles hide folders without leaking apps & respect per-profile mute")
    }

    // ---------------------------------------------------------
    // 9. Global Hotkey Unread Recency & Cycling
    // ---------------------------------------------------------
    do {
        let cfgURL = tempRoot.appendingPathComponent("hotkey_unread.json")
        let folderA = FolderGroupConfig.makeDefault(
            name: "Chat A",
            apps: [
                StoredAppEntry(bundleIdentifier: "com.test.app1", name: "App1", appPath: "/System/Applications/Notes.app"),
                StoredAppEntry(bundleIdentifier: "com.test.app2", name: "App2", appPath: "/System/Applications/Mail.app")
            ]
        )
        var initial = DockNestAppConfig.empty
        initial.hasCompletedOnboarding = true
        initial.folders = [folderA]
        try! JSONEncoder().encode(initial).write(to: cfgURL)

        let store = DockNestStore(
            configFileURL: cfgURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] }
        )

        // App1 gets unread first
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(byBundleID: ["com.test.app1": "1"], byTitle: [:])),
            nativePinnedPaths: [],
            runningApps: []
        )
        assertEqual(store.nextUnreadAppToActivate(frontmostBundleID: "com.other")?.bundleIdentifier, "com.test.app1", "first unread app should be selected")

        // App2 gets unread more recently -> should jump to App2 first
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(byBundleID: ["com.test.app1": "1", "com.test.app2": "2"], byTitle: [:])),
            nativePinnedPaths: [],
            runningApps: []
        )
        assertEqual(store.nextUnreadAppToActivate(frontmostBundleID: "com.other")?.bundleIdentifier, "com.test.app2", "most recent unread app must take priority")
        // If App2 is already frontmost -> cycles cleanly to App1!
        assertEqual(store.nextUnreadAppToActivate(frontmostBundleID: "com.test.app2")?.bundleIdentifier, "com.test.app1", "when top unread app is frontmost, hotkey must cycle to next unread app")
        assertEqual(store.primaryFolderIDForHotKey(), folderA.id, "primary folder hotkey should resolve folder with unread")
        print("PASS [9/15]: Global hotkey unread recency tracking & multi-app cycling verified")
    }

    // ---------------------------------------------------------
    // 10. iOS-Style Drag Merge & Pop-Out Back to Main Dock
    // ---------------------------------------------------------
    do {
        let cfgURL = tempRoot.appendingPathComponent("ios_merge.json")
        var initial = DockNestAppConfig.empty
        initial.hasCompletedOnboarding = true
        initial.folders = []
        initial.dockItemOrder = ["app:com.apple.Notes", "app:com.apple.mail", "app:com.apple.Calculator"]
        try! JSONEncoder().encode(initial).write(to: cfgURL)

        let store = DockNestStore(
            configFileURL: cfgURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] }
        )

        // Merge two apps into a brand-new folder in place
        let merged = store.createFolderMergingApps(
            first: StoredAppEntry(bundleIdentifier: "com.apple.Notes", name: "Notes", appPath: "/System/Applications/Notes.app"),
            second: StoredAppEntry(bundleIdentifier: "com.apple.mail", name: "Mail", appPath: "/System/Applications/Mail.app"),
            targetAppKey: "app:com.apple.Notes"
        )
        assertEqual(store.config.folders.count, 1, "merging two apps creates 1 folder")
        assertEqual(merged.apps.count, 2, "merged folder contains both apps")
        assertEqual(store.config.dockItemOrder.first, "folder:\(merged.id)", "merged folder replaces target slot in dockItemOrder")

        // Drag a 3rd app into that existing folder
        store.moveAppIntoFolder(bundleIdentifier: "com.apple.Calculator", name: "Calculator", appPath: "/System/Applications/Calculator.app", folderID: merged.id)
        assertEqual(store.config.folders[0].apps.count, 3, "moving 3rd app into folder updates count to 3")
        assertTrue(!store.config.dockItemOrder.contains("app:com.apple.Calculator"), "merged app key removed from main dock order")

        // Pop an app back out to main Dock
        store.moveAppOutToMainDock(bundleIdentifier: "com.apple.mail", fromFolderID: merged.id)
        assertEqual(store.config.folders[0].apps.count, 2, "pop-out removes app from folder")
        print("PASS [10/15]: iOS-style app-to-app merge, app-to-folder drop & pop-out back to Dock verified")
    }

    // ---------------------------------------------------------
    // 11. Multi-Monitor Display Strategy & Fullscreen Auto-Hide State Machine
    // ---------------------------------------------------------
    do {
        let d1 = DisplayDescriptor(id: 101, name: "Built-in", frame: NSRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 944), isPrimary: true)
        let d2 = DisplayDescriptor(id: 202, name: "Studio Display", frame: NSRect(x: 1512, y: 0, width: 2560, height: 1440), visibleFrame: NSRect(x: 1512, y: 0, width: 2560, height: 1415), isPrimary: false)

        assertEqual(CustomDockController.resolveTargetDisplay(mode: .primaryScreen, preferredDisplayID: 202, mouseLocation: NSPoint(x: 2000, y: 400), displays: [d1, d2])?.id, 101, "primaryScreen must pick primary display")
        assertEqual(CustomDockController.resolveTargetDisplay(mode: .followMouse, preferredDisplayID: nil, mouseLocation: NSPoint(x: 2000, y: 400), displays: [d1, d2])?.id, 202, "followMouse must track pointer display")
        assertEqual(CustomDockController.resolveTargetDisplay(mode: .specificScreen, preferredDisplayID: 202, mouseLocation: NSPoint(x: 100, y: 100), displays: [d1, d2])?.id, 202, "specificScreen must pick preferred display")
        assertEqual(CustomDockController.resolveTargetDisplay(mode: .specificScreen, preferredDisplayID: 999, mouseLocation: NSPoint(x: 100, y: 100), displays: [d1, d2])?.id, 101, "disconnected specificScreen must fall back to primary")

        // Auto-hide state machine
        assertTrue(!CustomDockController.shouldAutoHideDock(mode: .alwaysShow, isFrontmostFullscreenOnTargetScreen: true, isPointerAtBottomRevealEdge: false, isPointerInsideDock: false, isAnyPopoverVisible: false, isDragging: false), "alwaysShow never auto-hides")
        assertTrue(CustomDockController.shouldAutoHideDock(mode: .autoHideOnFullscreen, isFrontmostFullscreenOnTargetScreen: true, isPointerAtBottomRevealEdge: false, isPointerInsideDock: false, isAnyPopoverVisible: false, isDragging: false), "autoHideOnFullscreen hides when frontmost app is fullscreen")
        assertTrue(!CustomDockController.shouldAutoHideDock(mode: .autoHideOnFullscreen, isFrontmostFullscreenOnTargetScreen: true, isPointerAtBottomRevealEdge: true, isPointerInsideDock: false, isAnyPopoverVisible: false, isDragging: false), "bottom edge pointer reveals Dock in fullscreen")
        assertTrue(!CustomDockController.shouldAutoHideDock(mode: .autoHideAlways, isFrontmostFullscreenOnTargetScreen: false, isPointerAtBottomRevealEdge: false, isPointerInsideDock: false, isAnyPopoverVisible: true, isDragging: false), "open popover keeps autoHideAlways Dock visible")
        assertTrue(CustomDockController.shouldAutoHideDock(mode: .autoHideAlways, isFrontmostFullscreenOnTargetScreen: false, isPointerAtBottomRevealEdge: false, isPointerInsideDock: false, isAnyPopoverVisible: false, isDragging: false), "autoHideAlways hides when pointer away")

        // Notched MacBook Pro (1512x982) native Fullscreen Spaces start below 33pt notch (Y=33, H=949)
        let notchedScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notchedFullscreenWindow = CGRect(x: 0, y: 33, width: 1512, height: 949)
        assertTrue(CustomDockController.isFullscreenWindowMatch(axFullScreen: true, windowRect: notchedFullscreenWindow, targetScreenCGFrame: notchedScreen), "notched MacBook native fullscreen must match via AXFullScreen")
        assertTrue(!CustomDockController.isFullscreenWindowMatch(axFullScreen: false, windowRect: notchedFullscreenWindow, targetScreenCGFrame: notchedScreen), "normal maximized desktop window on notched Mac must NOT false-positive as fullscreen")
        assertTrue(CustomDockController.isFullscreenWindowMatch(axFullScreen: nil, windowRect: notchedScreen, targetScreenCGFrame: notchedScreen), "borderless full-frame video/game spanning full display must match fallback")
        let otherScreenWindow = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        assertTrue(!CustomDockController.isFullscreenWindowMatch(axFullScreen: true, windowRect: otherScreenWindow, targetScreenCGFrame: notchedScreen), "fullscreen window on secondary display must NOT hide Dock on primary display")
        print("PASS [11/15]: Multi-display selection & fullscreen/auto-hide state machine verified")
    }

    // ---------------------------------------------------------
    // 12. Config Export/Import Backup + UpdateChecker SemVer & SHA-256 Parsing
    // ---------------------------------------------------------
    do {
        let cfgURL = tempRoot.appendingPathComponent("export_import.json")
        let f1 = FolderGroupConfig.makeDefault(name: "Exported Group", theme: .ocean, apps: [
            StoredAppEntry(bundleIdentifier: "com.test.exp", name: "Exp", appPath: "/System/Applications/Notes.app")
        ])
        var orig = DockNestAppConfig.empty
        orig.hasCompletedOnboarding = true
        orig.folders = [f1]
        orig.dockDisplayMode = .followMouse
        orig.dockVisibilityMode = .autoHideAlways
        orig.hoverToOpenFolder = true
        orig.enableWindowPreview = false

        let exportedData = try! ConfigStorage.exportJSON(config: orig, appVersion: "0.5.0")
        let parsed = try! ConfigStorage.parseImportedJSON(data: exportedData)
        assertEqual(parsed.folders.count, 1, "exported config round-trips folder count")
        assertEqual(parsed.folders[0].name, "Exported Group", "exported config preserves folder name")
        assertEqual(parsed.dockDisplayMode, .followMouse, "exported config preserves display mode")
        assertEqual(parsed.dockVisibilityMode, .autoHideAlways, "exported config preserves visibility mode")
        assertTrue(parsed.hoverToOpenFolder && !parsed.enableWindowPreview, "exported config preserves hover & opt-in preview defaults")

        // Reject arbitrary unrelated JSON cleanly
        var rejectedBadJSON = false
        do {
            _ = try ConfigStorage.parseImportedJSON(data: "{\"hello\":\"world\"}".data(using: .utf8)!)
        } catch {
            rejectedBadJSON = true
        }
        assertTrue(rejectedBadJSON, "unrelated JSON must be rejected on import")

        // Verify store.importConfigData creates pre-import backup
        try! JSONEncoder().encode(DockNestAppConfig.empty).write(to: cfgURL)
        let store = DockNestStore(configFileURL: cfgURL, autoStartPolling: false, trustChecker: { true }, badgeReader: { .success(.empty) }, pinnedPathsReader: { [] }, runningAppsProvider: { [] })
        let importedCount = try! store.importConfigData(exportedData)
        assertEqual(importedCount, 1, "importConfigData returns imported folder count")
        let preImportBackups = (try? FileManager.default.contentsOfDirectory(atPath: tempRoot.path))?.filter { $0.hasPrefix("config.pre-import-") } ?? []
        assertTrue(!preImportBackups.isEmpty, "importConfigData must back up previous config before overwriting")

        // UpdateChecker SemVer & Universal DMG + SHA-256 parsing
        assertTrue(UpdateCheckerService.isNewer("0.5.0", than: "0.4.10"), "0.5.0 > 0.4.10")
        assertTrue(UpdateCheckerService.isNewer("v0.5.1", than: "0.5.0"), "v0.5.1 > 0.5.0")
        assertTrue(!UpdateCheckerService.isNewer("0.5.0", than: "0.5.0"), "equal version is not newer")
        assertTrue(!UpdateCheckerService.isNewer("0.4.10", than: "0.5.0"), "older version is not newer")

        let mockReleaseJSON = """
        {
          "tag_name": "v0.5.1",
          "html_url": "https://github.com/Yueyuyu/DockNest/releases/tag/v0.5.1",
          "body": "Notes\\n---\\n### SHA-256 Checksum\\n```text\\nabcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789  DockNest-0.5.1-universal.dmg\\n```",
          "assets": [
            {"name": "DockNest-0.5.1-arm64.dmg", "browser_download_url": "https://example.com/arm64.dmg"},
            {"name": "DockNest-0.5.1-universal.dmg", "browser_download_url": "https://example.com/universal.dmg"}
          ]
        }
        """.data(using: .utf8)!
        let info = try! UpdateCheckerService.parseReleaseJSON(mockReleaseJSON, hostArch: "arm64")
        assertEqual(info.version, "0.5.1", "parsed version strips v prefix")
        assertEqual(info.dmgAssetName, "DockNest-0.5.1-universal.dmg", "must prefer universal DMG over single-arch DMG")
        assertEqual(info.expectedSHA256, "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789", "must extract matching SHA-256 checksum")
        print("PASS [12/15]: Config export/import backup & UpdateChecker SemVer/Universal/SHA-256 verified")
    }

    // ---------------------------------------------------------
    // 13. 4-Layer Adaptive Color Engine, Hue-Collision Guard, 4-Way Studio Theme & Entry Closure Config
    // ---------------------------------------------------------
    do {
        // Rendered material depends on wallpaper. Test the source palette before compositing.
        for level in 0...255 {
            let v = Double(level) / 255
            let surface = DockRGBColor(red: v, green: v, blue: v)
            let palette = AdaptiveSurfacePalette(baseSurface: surface)
            for ink in [palette.inkPrimary, palette.inkSecondary, palette.inkMuted] {
                assertTrue(surface.contrast(with: ink) >= 4.5, "gray \(level) label contrast")
            }
            assertTrue(palette.badgeFill.contrast(with: palette.badgeText) >= 4.5, "badge text contrast")
        }
        for language in [AppLanguage.zh, .en, .ja, .ko] {
            let t = L10n(language)
            assertEqual(Set(FolderGlassTheme.allCases.map(t.glassTheme)).count, 6, "distinct swatch names")
            assertTrue(!t.coverColor.isEmpty && t.reorderHint != t.coverHint, "cover guidance")
        }
        let whitePal = AdaptiveSurfacePalette(baseSurface: DockRGBColor(hex: "#F6F8FC")!)
        assertTrue(whitePal.isLight, "light frost surface must resolve as light")
        assertTrue(whitePal.baseSurface.contrast(with: whitePal.inkPrimary) >= 12.0, "dark ink on light frost must have high WCAG contrast")
        assertTrue(!whitePal.badgeCollisionShifted, "light frost must not trigger red badge collision")

        let darkPal = AdaptiveSurfacePalette(baseSurface: DockRGBColor(hex: "#141A26")!)
        assertTrue(!darkPal.isLight, "dark smoke surface must resolve as dark")
        assertTrue(darkPal.baseSurface.contrast(with: darkPal.inkPrimary) >= 12.0, "white ink on dark smoke must have high WCAG contrast")
        assertTrue(!darkPal.badgeCollisionShifted, "dark smoke must not trigger red badge collision")

        // Red custom background MUST trigger Hue-Collision Guard so unread badge stays >= 4.5:1 legible
        let redSurface = DockRGBColor(hex: "#E63329")!
        let redPal = AdaptiveSurfacePalette(baseSurface: redSurface)
        assertTrue(redPal.badgeCollisionShifted, "vivid red Dock/Popover background must trigger Hue-Collision Guard")
        assertTrue(redSurface.contrast(with: redPal.badgeFill) >= 4.5, "shifted unread badge must maintain >= 4.5:1 contrast against red background")
        assertTrue(redPal.badgeFill.contrast(with: redPal.badgeText) >= 4.5, "badge label ink must maintain >= 4.5:1 contrast against shifted badge fill")

        // 4-Way Studio Theme resolution (`followSystem / light / dark / followDock`)
        let followSysLight = AdaptiveStudioPalette(mode: .followSystem, systemIsDark: false, dockSurface: DockRGBColor(hex: "#141A26")!)
        assertTrue(!followSysLight.isDark && followSysLight.nsAppearanceName == nil, "followSystem must inherit nil NSAppearance")
        let forcedDark = AdaptiveStudioPalette(mode: .dark, systemIsDark: false, dockSurface: DockRGBColor(hex: "#F6F8FC")!)
        assertTrue(forcedDark.isDark && forcedDark.nsAppearanceName == .darkAqua, "forced dark must override light system")
        let followLightDock = AdaptiveStudioPalette(mode: .followDock, systemIsDark: true, dockSurface: DockRGBColor(hex: "#F5E9D3")!)
        assertTrue(!followLightDock.isDark && followLightDock.isTintedFromDock && followLightDock.nsAppearanceName == .aqua, "followDock on warm light custom color must resolve light Studio appearance")
        let followDarkDock = AdaptiveStudioPalette(mode: .followDock, systemIsDark: false, dockSurface: DockRGBColor(hex: "#1B2A4A")!)
        assertTrue(followDarkDock.isDark && followDarkDock.isTintedFromDock && followDarkDock.nsAppearanceName == .darkAqua, "followDock on deep navy custom color must resolve dark Studio appearance")

        // Backward-compatible decoding of legacy v0.5.1 config (missing custom hex, studioThemeMode, toggleStudioHotKey, showMenuBarIcon)
        let legacyJSON = """
        {
          "hasCompletedOnboarding": true,
          "dockIconSize": 50,
          "dockSurfaceTint": "ocean",
          "language": "zh-Hans",
          "folders": []
        }
        """.data(using: .utf8)!
        let decodedLegacy = try! JSONDecoder().decode(DockNestAppConfig.self, from: legacyJSON)
        assertEqual(decodedLegacy.studioThemeMode, .followSystem, "legacy config defaults studioThemeMode to followSystem")
        assertEqual(decodedLegacy.toggleStudioHotKey, .defaultToggleStudio, "legacy config defaults toggleStudioHotKey to Option+S")
        assertTrue(decodedLegacy.showMenuBarIcon, "legacy config defaults showMenuBarIcon to true")
        assertTrue(decodedLegacy.dockCustomHex == nil && decodedLegacy.popoverCustomHex == nil, "legacy config leaves custom hex nil")

        // Round-trip of custom hex, Studio theme, 3rd hotkey & menu bar visibility via ConfigStorage export/import
        var v060 = DockNestAppConfig.empty
        v060.dockCustomHex = "#ff4422" // normalized to uppercase
        v060.popoverCustomHex = "224466"
        v060.studioThemeMode = .followDock
        v060.toggleStudioHotKey = GlobalHotKeyShortcut.toggleStudioPresets[1]
        v060.showMenuBarIcon = false
        let exported = try! ConfigStorage.exportJSON(config: v060, appVersion: "0.6.0")
        let imported = try! ConfigStorage.parseImportedJSON(data: exported)
        assertEqual(imported.dockCustomHex, "#FF4422", "custom dock hex normalizes & round-trips")
        assertEqual(imported.popoverCustomHex, "#224466", "custom popover hex normalizes & round-trips")
        assertEqual(imported.studioThemeMode, .followDock, "studioThemeMode round-trips")
        assertEqual(imported.toggleStudioHotKey, GlobalHotKeyShortcut.toggleStudioPresets[1], "toggleStudioHotKey round-trips")
        assertTrue(!imported.showMenuBarIcon, "showMenuBarIcon round-trips")

        // Store state setters & resetAppearanceDefaults
        let cfgURL = tempRoot.appendingPathComponent("adaptive_store.json")
        let store = DockNestStore(
            configFileURL: cfgURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] }
        )
        store.setDockCustomHex("#E63329")
        assertTrue(store.dockAdaptivePalette.badgeCollisionShifted, "store dockAdaptivePalette must activate collision guard for red custom hex")
        for alpha in [0.05, 0.10, 0.45, 1.0] {
            store.setDockBackgroundOpacity(alpha)
            assertEqual(store.config.dockBackgroundOpacity, alpha, "dock opacity preserved")
        }
        store.setStudioThemeMode(.followDock)
        assertEqual(store.config.studioThemeMode, .followDock, "store updates studioThemeMode")
        store.setDockSurfaceTint(.frost)
        assertTrue(store.config.dockCustomHex == nil, "selecting a preset tint clears dockCustomHex")
        store.setDockCustomHex("#E63329")
        store.resetAppearanceDefaults()
        assertTrue(store.config.dockCustomHex == nil && store.config.popoverCustomHex == nil && store.config.studioThemeMode == .followSystem, "resetAppearanceDefaults clears custom hexes and restores followSystem Studio theme")

        print("PASS [13/15]: 4-layer adaptive color engine, Hue-Collision Guard, 4-way Studio theme & entry closure config verified")
    }

    do {
        let url = tempRoot.appendingPathComponent("workspace.json")
        let apps = (1...4).map { StoredAppEntry(bundleIdentifier: "test.\($0)", name: "App \($0)", appPath: "/System/Applications/Notes.app") }
        let daily = FolderGroupConfig.makeDefault(name: "日常", apps: apps)
        let work = FolderGroupConfig.makeDefault(name: "工作", apps: [apps[0]])
        let personal = FolderGroupConfig.makeDefault(name: "个人")
        var config = DockNestAppConfig.empty
        config.hasCompletedOnboarding = true
        config.folders = [daily, work, personal]
        config.dockItemOrder = config.folders.map { "folder:" + $0.id }
        try! JSONEncoder().encode(config).write(to: url)
        func load() -> DockNestStore {
            DockNestStore(configFileURL: url, autoStartPolling: false, trustChecker: { true },
                          badgeReader: { .success(.empty) }, pinnedPathsReader: { [] }, runningAppsProvider: { [] }, nativeAutohideReader: { false })
        }
        let dock = load()
        dock.simulateIncomingMessage(forFolderID: personal.id)
        assertTrue(!dock.isDemoMode, "empty folder must not start test badges")
        // Fake bundles exercise identity and relocation without starting a real application.
        func fixture(_ name: String, _ bundleID: String, background: Bool = false) -> URL {
            let url = tempRoot.appendingPathComponent(name + ".app", isDirectory: true)
            let contents = url.appendingPathComponent("Contents")
            try! FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundlePackageType": "APPL",
                                       "CFBundleName": name, "LSBackgroundOnly": background]
            try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            return url
        }
        let movedApp = fixture("Moved", apps[0].id)
        let otherApp = fixture("Other", "test.other")
        assertEqual(AppCatalog.launchURL(bundleID: apps[0].id, path: otherApp.path) { [otherApp, movedApp] }, movedApp, "relocate by identity")
        assertTrue(AppCatalog.launchURL(bundleID: apps[0].id, path: otherApp.path) { [otherApp] } == nil, "reject unrelated replacement")
        assertEqual(AppCatalog.launchURL(bundleID: apps[0].id, path: movedApp.path) { fatalError("unnecessary lookup") }, movedApp, "prefer original")
        let tool = fixture("Background", apps[0].id, background: true)
        func confirmed(_ url: URL, _ id: String?, exited: Bool) -> Bool {
            AppCatalog.confirmsLaunch(at: url, bundleID: apps[0].id, reportedID: id, terminated: exited)
        }
        assertTrue(confirmed(movedApp, apps[0].id, exited: false), "ordinary launch with a matching identifier")
        assertTrue(confirmed(tool, nil, exited: true), "terminated background utility with a verified bundle")
        assertTrue(!confirmed(movedApp, nil, exited: true) && !confirmed(tool, nil, exited: false) &&
                   !confirmed(tool, "test.other", exited: true) &&
                   !confirmed(fixture("Unrelated", "test.other", background: true), nil, exited: true),
                   "never infer a missing or conflicting app identity outside a verified background launch")
        let missing = "test.missing." + UUID().uuidString
        let recents = WorkspaceState()
        dock.activateApp(bundleIdentifier: missing, appPath: otherApp.path) { recents.remember(missing) }
        assertTrue(dock.launchFailure != nil && recents.recent.isEmpty, "missing target gives feedback, no recent")
        dock.repairAppPath(bundleID: apps[0].id, oldPath: apps[0].appPath, target: otherApp)
        assertEqual(dock.config.folders, config.folders, "wrong identifier cannot change folders")
        dock.repairAppPath(bundleID: apps[0].id, oldPath: apps[0].appPath, target: movedApp)
        let saved = load().config.folders
        assertTrue(saved[0].apps[0].appPath == movedApp.path && saved[1].apps[0].appPath == movedApp.path &&
                   saved[0].apps[1] == apps[1], "repair all matching references only")
        dock.repairAppPath(bundleID: apps[0].id, oldPath: apps[0].appPath, target: fixture("Another", apps[0].id))
        assertEqual(dock.config.folders, saved, "delayed result cannot undo new path")
        func unread(_ count: Int) {
            let labels = Dictionary(uniqueKeysWithValues: apps.prefix(count).map { ($0.id, "1") })
            dock.applyPollResult(trusted: true, badgeResult: .success(DockBadgeSnapshot(byBundleID: labels, byTitle: [:])), nativePinnedPaths: [], runningApps: [])
        }
        for count in 0...4 {
            unread(count)
            let order = dock.orderedUnreadApps().map(\.id)
            assertEqual(order.count, count, "deduplicated unread count")
            if count == 0 { assertTrue(dock.nextUnreadAppToActivate() == nil, "empty unread") }
            for i in order.indices {
                assertEqual(dock.nextUnreadAppToActivate(frontmostBundleID: order[i])?.id, order[(i + 1) % count], "round robin")
            }
        }
        dock.toggleFolderBounceMute(folderID: daily.id)
        unread(3)
        assertEqual(dock.orderedUnreadApps().count, 3, "badge motion is independent from keyboard access")
        let scene = dock.createFocusProfile(name: "Quiet", hiddenFolderIDs: [work.id])
        dock.setActiveProfile(scene.id)
        dock.toggleUnreadParticipation(daily.id)
        assertTrue(dock.orderedUnreadApps().isEmpty, "hidden and opted-out folders stay excluded")
        dock.toggleUnreadParticipation(daily.id)
        dock.commitDockOrder()
        assertEqual(dock.config.dockItemOrder, config.dockItemOrder, "click never drops hidden positions")
        dock.moveDockMainEntryInMemory(from: 1, to: 0)
        dock.commitDockOrder()
        let reversed = Array(config.dockItemOrder.reversed())
        assertEqual(load().config.dockItemOrder, reversed, "hidden position survives restart")
        dock.saveScene(named: "Snapshot")
        let snapshot = dock.activeProfile!
        dock.moveDockMainEntryInMemory(from: 1, to: 0)
        dock.commitDockOrder()
        assertEqual(dock.config.dockItemOrder, reversed, "scene has an independent order")
        assertEqual(dock.entries(for: snapshot).map(\.title), ["日常", "个人"], "preview honors hidden rules")
        dock.undoLayout()
        assertEqual(dock.entries(for: snapshot).map(\.title), ["个人", "日常"], "undo scene reorder")
        let beforeDeletion = dock.config.folders
        dock.deleteFolder(id: daily.id)
        dock.undoLayout()
        assertEqual(dock.config.folders, beforeDeletion, "undo restores exact pre-delete settings")
        let start = dock.config.folders.count
        _ = dock.createFolderMergingApps(first: apps[1], second: apps[2])
        dock.undoLayout()
        assertEqual(dock.config.folders.count, start, "undo merge")
        dock.assignScreen(42, profile: snapshot.id)
        assertEqual(load().config.workspace.screenProfiles["42"], snapshot.id, "display binding")
        dock.undoLayout()
        assertTrue(dock.config.workspace.screenProfiles.isEmpty, "undo screen binding")
        let tools = WorkspaceState()
        let stub = tempRoot.appendingPathComponent("document.txt")
        tools.addFiles([stub, stub])
        assertEqual(tools.files, [stub.standardizedFileURL], "shelf deduplicates file URLs")
        assertTrue(!FileManager.default.fileExists(atPath: stub.path), "shelf does not write to disk")
        let wide = DockCapacity(screen: 1280, desired: 48, gap: 10, main: 34, running: 0)
        assertTrue(wide.width <= 1252 && wide.spacing < 10 && !wide.overflow, "dense screen compresses spacing first")
        let tight = DockCapacity(screen: 1024, desired: 48, gap: 16, main: 54, running: 8)
        assertTrue(tight.overflow && tight.width <= 996 && tight.mainCount < 54, "reserve a More menu")
        let rect = CGRect(x: 100, y: 100, width: 800, height: 600)
        let moved = rect.offsetBy(dx: 12, dy: 0)
        let matches = [("README", moved), ("README", rect)]
        assertEqual(WindowPreviewService.uniqueIndex(title: "README", bounds: rect, windows: matches), 1, "same-title geometry")
        assertTrue(WindowPreviewService.uniqueIndex(title: "README", bounds: rect, windows: matches + [("README", rect)]) == nil, "ambiguous identity")
        assertTrue(WindowPreviewService.uniqueIndex(title: "README", bounds: rect, windows: [("README", moved)]) == nil, "moved or stale target")
        assertEqual(WindowPreviewService.uniqueIndex(title: "README", bounds: rect, windows: [("README", rect.offsetBy(dx: -2, dy: 2))]), 0, "inclusive frame tolerance")
        assertTrue(WindowPreviewService.uniqueIndex(title: "README", bounds: rect, windows: [("README", rect.offsetBy(dx: 2.1, dy: 0))]) == nil, "outside frame tolerance")
        assertTrue(WindowPreviewService.uniqueIndex(title: "", bounds: rect, windows: [("", rect)]) == nil, "unnamed window is unsafe")
        print("PASS [14/15]: workspace, screen assignments, unread, undo, shelf, overflow and window identity")
    }

    // ---------------------------------------------------------
    // 15. Unified badge & notification management: multi-source readers,
    //     resilient per-app preferences, stale Dock restart detection & deep links
    // ---------------------------------------------------------
    do {
        // 15a. Status label normalization & strict menu-bar / window-title regex guards
        assertEqual(DockNestStore.normalizeStatusLabel(" 12 " as NSString), "12", "trimmed string badge")
        assertTrue(DockNestStore.normalizeStatusLabel("0" as NSString) == nil, "zero string badge ignored")
        assertEqual(DockNestStore.normalizeStatusLabel(NSNumber(value: 7)), "7", "NSNumber badge accepted")
        assertTrue(DockNestStore.normalizeStatusLabel(NSNumber(value: 0)) == nil, "zero NSNumber ignored")
        assertTrue(DockNestStore.normalizeStatusLabel(NSNumber(value: true)) == nil, "boolean NSNumber must not become badge")

        assertEqual(DockNestStore.extractMenuBarBadgeLabel("3"), "3", "menu bar single digit")
        assertEqual(DockNestStore.extractMenuBarBadgeLabel("99+"), "99+", "menu bar 99+")
        assertEqual(DockNestStore.extractMenuBarBadgeLabel("•"), "•", "menu bar dot")
        assertEqual(DockNestStore.extractMenuBarBadgeLabel("●"), "•", "menu bar solid dot")
        for nonBadge in ["0", "73%", "2026", "236 B/s", "Spotlight", "Siri", "10:25", ""] {
            assertTrue(DockNestStore.extractMenuBarBadgeLabel(nonBadge) == nil, "menu bar false positive rejected: \(nonBadge)")
        }

        assertEqual(DockNestStore.extractWindowTitleBadgeLabel("(3) DemoChat"), "3", "leading parenthesized count")
        assertEqual(DockNestStore.extractWindowTitleBadgeLabel("[12] DemoChat"), "12", "leading bracket count")
        assertEqual(DockNestStore.extractWindowTitleBadgeLabel("（99+） 聊天工具"), "99+", "leading CJK parenthesized count")
        assertEqual(DockNestStore.extractWindowTitleBadgeLabel("(4) DemoChat - Design Team", candidateAppNames: ["DemoChat"]), "4", "leading count with room subtitle")
        assertEqual(DockNestStore.extractWindowTitleBadgeLabel("DemoChat (5)", candidateAppNames: ["聊天工具", "DemoChat"]), "5", "trailing app-name match")
        assertTrue(DockNestStore.extractWindowTitleBadgeLabel("DemoChat(窗口)", candidateAppNames: ["DemoChat"]) == nil, "non-numeric suffix rejected")
        assertTrue(DockNestStore.extractWindowTitleBadgeLabel("DemoChat (2026)", candidateAppNames: ["DemoChat"]) == nil, "4-digit year rejected")
        assertTrue(DockNestStore.extractWindowTitleBadgeLabel("DemoChat - Design Team (12)", candidateAppNames: ["DemoChat"]) == nil, "group member count in subtitle rejected")

        // 15b. Notification Settings official URL builder
        assertEqual(
            DockNestStore.notificationSettingsURL(bundleIdentifier: nil).absoluteString,
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "overview notification settings URL"
        )
        assertEqual(
            DockNestStore.notificationSettingsURL(bundleIdentifier: "com.example.DemoChat").absoluteString,
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=com.example.DemoChat",
            "per-app notification settings URL"
        )

        // 15c. Stale Dock restart detector
        let dockStart = Date(timeIntervalSince1970: 1_700_000_100)
        assertTrue(DockNestStore.isLaunchedBeforeDockRestart(appLaunchDate: dockStart.addingTimeInterval(-60), dockLaunchDate: dockStart), "app launched before Dock restart flagged")
        assertTrue(!DockNestStore.isLaunchedBeforeDockRestart(appLaunchDate: dockStart.addingTimeInterval(-0.4), dockLaunchDate: dockStart), "within 1s boot tolerance not flagged")
        assertTrue(!DockNestStore.isLaunchedBeforeDockRestart(appLaunchDate: dockStart.addingTimeInterval(15), dockLaunchDate: dockStart), "app launched after Dock restart not flagged")
        assertTrue(!DockNestStore.isLaunchedBeforeDockRestart(appLaunchDate: nil, dockLaunchDate: dockStart), "missing launchDate not flagged")

        // 15d. Case-insensitive / path / alias matching & primary-over-fallback merge priority
        let primary = DockBadgeSnapshot(
            byBundleID: ["com.Example.ChatA": "4"],
            byTitle: ["chatb-en": "2"],
            byAppPath: ["/Applications/ChatC.app": "8"],
            dockLaunchDate: dockStart
        )
        let fallback = DockBadgeSnapshot(
            byBundleID: ["com.example.chata": "99", "com.example.chatd": "6"],
            byTitle: [:],
            sourceByBundleID: ["com.example.chata": .windowTitle, "com.example.chatd": .menuBarTitle]
        )
        let merged = primary.mergingFallback(fallback)
        let matchA = merged.resolveMatch(bundleIdentifier: "com.example.chata", appPath: "/Applications/ChatA.app", candidateNames: ["ChatA"])
        assertEqual(matchA?.label, "4", "primary Dock AX beats fallback and matches case-insensitively")
        assertEqual(matchA?.source, .dockAX, "primary source preserved")

        let matchB = merged.resolveMatch(bundleIdentifier: "com.example.chatb", appPath: "/Applications/ChatB.app", candidateNames: ["聊天B", "ChatB-EN"])
        assertEqual(matchB?.label, "2", "alias title fallback matches English/Chinese alias")

        let matchC = merged.resolveMatch(bundleIdentifier: "com.example.chatc", appPath: "/Applications/ChatC.app", candidateNames: ["ChatC"])
        assertEqual(matchC?.label, "8", "standardized path fallback matches when bundle ID missing")

        let matchD = merged.resolveMatch(bundleIdentifier: "com.example.chatd", appPath: "/Applications/ChatD.app", candidateNames: ["ChatD"])
        assertEqual(matchD?.label, "6", "fallback fills missing app")
        assertEqual(matchD?.source, .menuBarTitle, "fallback source preserved")

        // 15e. Resilient per-app preference decoding (corrupted single key doesn't discard valid keys or folders)
        let cfgURL = tempRoot.appendingPathComponent("badge_prefs_config.json")
        let resilientJSON = """
        {
          "hasCompletedOnboarding": true,
          "folders": [
            {
              "id": "f-comm",
              "name": "Comm",
              "apps": [
                { "bundleIdentifier": "com.example.Alpha", "name": "Alpha", "appPath": "/Applications/Alpha.app" },
                { "bundleIdentifier": "com.example.Beta", "name": "Beta", "appPath": "/Applications/Beta.app" },
                { "bundleIdentifier": "com.example.Gamma", "name": "Gamma", "appPath": "/Applications/Gamma.app" }
              ]
            }
          ],
          "appBadgePreferences": {
            "com.example.Alpha": { "showBadge": false, "bounceOnNewBadge": true, "includeInUnreadJump": true },
            "com.example.Broken": "not-an-object"
          }
        }
        """
        try! resilientJSON.data(using: .utf8)!.write(to: cfgURL)
        guard case .loaded(let decodedCfg, _) = ConfigStorage.load(from: cfgURL) else {
            assertTrue(false, "config with partial invalid appBadgePreferences must still load")
            return
        }
        assertEqual(decodedCfg.folders.count, 1, "folders preserved despite broken pref entry")
        assertEqual(decodedCfg.appBadgePreferences["com.example.alpha"]?.showBadge, false, "valid pref normalized to lowercase and preserved")
        assertTrue(decodedCfg.appBadgePreferences["com.example.broken"] == nil, "malformed pref entry safely skipped")

        // 15f. Store end-to-end policy enforcement (showBadge / bounceOnNewBadge / includeInUnreadJump / diagnostics / persistence)
        let runningApps: [RunningAppInfo] = [
            RunningAppInfo(bundleIdentifier: "com.example.Alpha", bundleURL: URL(fileURLWithPath: "/Applications/Alpha.app"), localizedName: "Alpha", launchDate: dockStart.addingTimeInterval(10), processIdentifier: 1001),
            RunningAppInfo(bundleIdentifier: "com.example.Beta", bundleURL: URL(fileURLWithPath: "/Applications/Beta.app"), localizedName: "Beta", launchDate: dockStart.addingTimeInterval(10), processIdentifier: 1002),
            RunningAppInfo(bundleIdentifier: "com.example.Gamma", bundleURL: URL(fileURLWithPath: "/Applications/Gamma.app"), localizedName: "Gamma", launchDate: dockStart.addingTimeInterval(-120), processIdentifier: 1003)
        ]
        let store = DockNestStore(
            configFileURL: cfgURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            fallbackBadgeReader: { _ in .empty },
            pinnedPathsReader: { [] },
            runningAppsProvider: { runningApps },
            nativeAutohideReader: { false }
        )

        // Baseline: Alpha has showBadge=false; Beta & Gamma default true; Gamma launched before Dock restart
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(
                byBundleID: ["com.example.alpha": "5"],
                byTitle: [:],
                sourceByBundleID: ["com.example.alpha": .dockAX],
                dockLaunchDate: dockStart
            )),
            nativePinnedPaths: [],
            runningApps: runningApps
        )
        assertTrue(store.dockBadgeSummary(for: "f-comm") == nil, "hidden app badge must not appear in folder summary")
        assertEqual(store.totalVisibleUnreadCount, 0, "hidden app badge excluded from totalVisibleUnreadCount")
        assertTrue(store.orderedUnreadApps().isEmpty, "hidden app excluded from orderedUnreadApps")
        assertTrue(store.bouncingFolderID == nil, "hidden app must not trigger bounce")
        let alphaDiag = store.appBadgeDiagnostics.first(where: { $0.id == "com.example.alpha" })
        assertEqual(alphaDiag?.rawBadgeLabel, "5", "diagnostics still report raw badge reading even when hidden")
        assertEqual(alphaDiag?.badgeSource, .dockAX, "diagnostics report source")
        let gammaDiag = store.appBadgeDiagnostics.first(where: { $0.id == "com.example.gamma" })
        assertEqual(gammaDiag?.needsRelaunchSync, true, "running app with no badge launched before Dock restart needs relaunch sync")

        // Turn off bounceOnNewBadge for Beta (keeping showBadge=true, includeInUnreadJump=true)
        store.setAppBadgePreference(AppBadgePreference(showBadge: true, bounceOnNewBadge: false, includeInUnreadJump: true), for: "com.example.Beta")
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(
                byBundleID: ["com.example.alpha": "5", "com.example.beta": "3"],
                byTitle: [:],
                sourceByBundleID: ["com.example.alpha": .dockAX, "com.example.beta": .windowTitle],
                dockLaunchDate: dockStart
            )),
            nativePinnedPaths: [],
            runningApps: runningApps
        )
        assertEqual(store.dockBadgeSummary(for: "f-comm"), "3", "Beta badge visible when showBadge=true")
        assertTrue(store.bouncingFolderID == nil, "Beta unread increase must NOT trigger bounce when bounceOnNewBadge=false")
        assertEqual(store.orderedUnreadApps().map(\.id), ["com.example.Beta"], "Beta still included in unread jump")

        // Exclude Beta from unread jump while keeping badge visible
        store.setAppBadgePreference(AppBadgePreference(showBadge: true, bounceOnNewBadge: false, includeInUnreadJump: false), for: "com.example.Beta")
        assertEqual(store.dockBadgeSummary(for: "f-comm"), "3", "Beta badge stays visible when includeInUnreadJump=false")
        assertTrue(store.orderedUnreadApps().isEmpty, "Beta excluded from ⌥M unread jump when includeInUnreadJump=false")
        assertEqual(store.orderedUnreadApps(includeMuted: true).map(\.id), ["com.example.Beta"], "includeMuted still lists Beta")

        // Gamma gets a live badge -> triggers bounce (bounceOnNewBadge=true) AND clears needsRelaunchSync
        store.applyPollResult(
            trusted: true,
            badgeResult: .success(DockBadgeSnapshot(
                byBundleID: ["com.example.alpha": "5", "com.example.beta": "3", "com.example.gamma": "2"],
                byTitle: [:],
                sourceByBundleID: ["com.example.gamma": .menuBarTitle],
                dockLaunchDate: dockStart
            )),
            nativePinnedPaths: [],
            runningApps: runningApps
        )
        assertEqual(store.bouncingFolderID, "f-comm", "Gamma unread increase must trigger bounce")
        assertEqual(store.dockBadgeSummary(for: "f-comm"), "5", "folder summary aggregates Beta(3) + Gamma(2), excluding hidden Alpha(5)")
        assertEqual(store.appBadgeDiagnostics.first(where: { $0.id == "com.example.gamma" })?.needsRelaunchSync, false, "live badge clears needsRelaunchSync")

        // Persistence round-trip + reset defaults
        let reloaded = DockNestStore(
            configFileURL: cfgURL,
            autoStartPolling: false,
            trustChecker: { true },
            badgeReader: { .success(.empty) },
            fallbackBadgeReader: { _ in .empty },
            pinnedPathsReader: { [] },
            runningAppsProvider: { [] },
            nativeAutohideReader: { false }
        )
        assertEqual(reloaded.appBadgePreference(for: "com.example.ALPHA").showBadge, false, "persisted showBadge survives reload case-insensitively")
        assertEqual(reloaded.appBadgePreference(for: "com.example.beta").includeInUnreadJump, false, "persisted includeInUnreadJump survives reload")
        reloaded.resetAppBadgePreferences()
        assertTrue(!reloaded.hasCustomAppBadgePreferences, "reset clears all custom app badge preferences")
        assertEqual(reloaded.appBadgePreference(for: "com.example.alpha"), .default, "reset restores default preference")

        // 15g. Mission Control / forced native Dock overlap yield & popover tooltip suppression
        let targetScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let normalNoDock: [SystemDockWindowSummary] = []
        assertTrue(
            !CustomDockController.shouldYieldToSystemDockOrMissionControl(
                windows: normalNoDock,
                targetScreenCGFrame: targetScreen,
                takeoverNativeDock: true
            ),
            "normal desktop with hidden native Dock must not yield"
        )
        let missionControlOverlay = [
            SystemDockWindowSummary(ownerName: "Dock", layer: 20, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), alpha: 1.0)
        ]
        assertTrue(
            CustomDockController.shouldYieldToSystemDockOrMissionControl(
                windows: missionControlOverlay,
                targetScreenCGFrame: targetScreen,
                takeoverNativeDock: false
            ),
            "Mission Control full overlay must yield even in preview mode"
        )
        let spacesTopBar = [
            SystemDockWindowSummary(ownerName: "Dock", layer: 20, bounds: CGRect(x: 0, y: 0, width: 1512, height: 112), alpha: 1.0)
        ]
        assertTrue(
            CustomDockController.shouldYieldToSystemDockOrMissionControl(
                windows: spacesTopBar,
                targetScreenCGFrame: targetScreen,
                takeoverNativeDock: true
            ),
            "Mission Control Spaces top bar must trigger yield"
        )
        let forcedNativeDockBar = [
            SystemDockWindowSummary(ownerName: "Dock", layer: 20, bounds: CGRect(x: 100, y: 902, width: 1312, height: 80), alpha: 1.0)
        ]
        assertTrue(
            CustomDockController.shouldYieldToSystemDockOrMissionControl(
                windows: forcedNativeDockBar,
                targetScreenCGFrame: targetScreen,
                takeoverNativeDock: true
            ),
            "forced native Dock bar during active takeover must yield to prevent double-Dock overlap"
        )
        assertTrue(
            !CustomDockController.shouldYieldToSystemDockOrMissionControl(
                windows: forcedNativeDockBar,
                targetScreenCGFrame: targetScreen,
                takeoverNativeDock: false
            ),
            "normal native Dock bar in Safe Preview mode must NOT hide DockNest"
        )
        assertTrue(
            CustomDockController.shouldAutoHideDock(
                mode: .alwaysShow,
                isFrontmostFullscreenOnTargetScreen: false,
                isPointerAtBottomRevealEdge: true,
                isPointerInsideDock: true,
                isAnyPopoverVisible: true,
                isDragging: false,
                isSystemMissionControlOrForcedDockActive: true
            ),
            "Mission Control yield overrides alwaysShow and open popover"
        )

        assertEqual(
            CustomDockUIState.resolvedTooltipText(
                title: "Comm",
                isDraggingAny: false,
                isHovered: true,
                suppressHoverTooltips: false,
                mergeBadgeHint: nil
            ),
            "Comm",
            "hover tooltip displays when no popover is open"
        )
        assertTrue(
            CustomDockUIState.resolvedTooltipText(
                title: "Comm",
                isDraggingAny: false,
                isHovered: true,
                suppressHoverTooltips: true,
                mergeBadgeHint: nil
            ) == nil,
            "hover tooltip suppressed while folder popover or window preview is open"
        )
        assertEqual(
            CustomDockUIState.resolvedTooltipText(
                title: "Comm",
                isDraggingAny: true,
                isHovered: false,
                suppressHoverTooltips: true,
                mergeBadgeHint: "Drop to add"
            ),
            "Drop to add",
            "drag-merge hint still displays when dragging onto a folder"
        )

        print("PASS [15/15]: unified badge center, multi-source fallback, per-app policies, stale Dock sync, Mission Control yield & popover tooltip guard")
    }

    print("ALL REGRESSION CHECKS PASSED!")
}

@main
enum RegressionVerifyRunner {
    static func main() {
        MainActor.assumeIsolated {
            runAllChecks()
        }
    }
}
