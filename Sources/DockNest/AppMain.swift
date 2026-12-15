import AppKit
import Carbon
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var store: DockNestStore!
    private var dockController: CustomDockController!
    private var panelController: FolderPanelController!
    private var windowPreviewController: WindowPreviewPanelController!
    private var studioController: StudioWindowController!
    private var workspace: WorkspaceController!
    private var hotKeyManager: GlobalHotKeyManager!
    private var statusItem: NSStatusItem?
    private var sigtermSource: DispatchSourceSignal?
    private var reopenObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.docknest.app"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter { $0.processIdentifier != myPID }

        if !others.isEmpty {
            if CommandLine.arguments.contains("--replace") {
                for other in others {
                    other.terminate()
                }
                let deadline = Date().addingTimeInterval(1.2)
                while Date() < deadline && others.contains(where: { !$0.isTerminated }) {
                    Thread.sleep(forTimeInterval: 0.02)
                }
                for other in others where !other.isTerminated {
                    other.forceTerminate()
                }
            } else {
                // Standard macOS single-instance UX: ask the running instance to surface Studio cleanly
                // without force-killing it (which would disrupt active native Dock takeover).
                DistributedNotificationCenter.default().postNotificationName(
                    SharedNotifications.reopenStudio,
                    object: bundleID,
                    userInfo: nil,
                    deliverImmediately: true
                )
                NSApp.terminate(nil)
                return
            }
        }

        // Handle SIGTERM gracefully (e.g. `pkill -TERM -x DockNest` during upgrades) so native Dock is restored cleanly.
        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler { [weak self] in
            self?.quitAndRestore()
        }
        termSource.resume()
        self.sigtermSource = termSource

        // Always stay .accessory so DockNest never adds an extra icon to the native macOS Dock.
        NSApp.setActivationPolicy(.accessory)

        store = DockNestStore()

        panelController = FolderPanelController(
            store: store,
            onOpenStudio: { [weak self] in
                self?.studioController.showStudioOrOnboarding()
            }
        )

        windowPreviewController = WindowPreviewPanelController(store: store)

        dockController = CustomDockController(
            store: store,
            onFolderClick: { [weak self] folderID, mousePoint in
                guard let self = self else { return }
                self.windowPreviewController.hideImmediately()
                self.panelController.toggle(
                    folderID: folderID,
                    anchorX: self.dockController.folderCenterX(folderID),
                    dockTopY: self.dockController.dockTopScreenY
                )
            },
            onOpenStudio: { [weak self] in
                self?.windowPreviewController.hideImmediately()
                self?.studioController.showStudioOrOnboarding()
            },
            onQuitApp: { [weak self] in
                self?.quitAndRestore()
            }
        )

        dockController.isAnyPopoverVisible = { [weak self] in
            guard let self else { return false }
            return self.panelController.isVisible || self.windowPreviewController.isVisible
        }

        let syncOverlayTooltipSuppression: () -> Void = { [weak self] in
            guard let self else { return }
            let anyVisible = self.panelController.isVisible || self.windowPreviewController.isVisible
            self.dockController.setOverlayPopoverVisible(anyVisible)
        }
        panelController.onVisibilityChanged = { _ in
            syncOverlayTooltipSuppression()
        }
        windowPreviewController.onVisibilityChanged = { _ in
            syncOverlayTooltipSuppression()
        }
        dockController.onYieldToSystemOverlay = { [weak self] in
            self?.panelController.hide()
            self?.windowPreviewController.hideImmediately()
        }

        dockController.onFolderHoverOpen = { [weak self] folderID, mousePoint, openedByHover in
            guard let self else { return }
            self.windowPreviewController.hideImmediately()
            self.panelController.openForHoverOrDrop(
                folderID: folderID,
                anchorX: self.dockController.folderCenterX(folderID),
                dockTopY: self.dockController.dockTopScreenY,
                openedByHover: openedByHover
            )
        }

        dockController.onFolderHoverLeave = { [weak self] in
            self?.panelController.scheduleHoverClose(delay: 0.24)
        }

        dockController.onAppHoverPreviewShow = { [weak self] item, mousePoint, screen in
            guard let self, !self.panelController.isVisible else { return }
            self.windowPreviewController.show(
                bundleIdentifier: item.bundleIdentifier,
                appName: item.name,
                appPath: item.appPath,
                anchorX: mousePoint.x,
                dockTopY: self.dockController.dockTopScreenY,
                screen: screen
            )
        }

        dockController.onAppHoverPreviewLeave = { [weak self] in
            self?.windowPreviewController.scheduleHide(delay: 0.22)
        }

        dockController.onPopOutDismissFolder = { [weak self] in
            self?.panelController.hide()
        }

        studioController = StudioWindowController(
            store: store,
            onPreviewFolder: { [weak self] in
                guard let self = self, let id = self.store.activeFolder?.id else { return }
                let midX = self.dockController.folderCenterX(id)
                self.panelController.toggle(
                    folderID: id,
                    anchorX: midX,
                    dockTopY: self.dockController.dockTopScreenY
                )
            },
            onQuitDockNest: { [weak self] in
                self?.quitAndRestore()
            }
        )

        store.onStudioAppearanceChanged = { [weak self] in
            self?.studioController.applyThemeAppearance()
        }

        store.onMenuBarStateChanged = { [weak self] in
            self?.syncMenuBarItem()
        }

        // Listen for duplicate launch reopen notifications from Spotlight / Applications double-click
        reopenObserver = DistributedNotificationCenter.default().addObserver(
            forName: SharedNotifications.reopenStudio,
            object: bundleID,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.studioController.showStudioOrOnboarding()
            }
        }

        // Register official Carbon global hotkeys (zero extra permissions required)
        workspace = WorkspaceController(store: store)
        store.onWorkspace = { [weak self] tab in self?.workspace.show(tab) }
        hotKeyManager = GlobalHotKeyManager()
        hotKeyManager.onStatus = { [weak self] status in self?.store.registrationStatus = status }
        hotKeyManager.onSearch = { [weak self] in self?.workspace.show(.search) }
        hotKeyManager.onUnreadList = { [weak self] in self?.workspace.show(.unread) }
        hotKeyManager.onJumpToUnread = { [weak self] in
            self?.store.jumpToLatestUnreadApp()
        }
        hotKeyManager.onToggleFolder = { [weak self] in
            guard let self, let fid = self.store.primaryFolderIDForHotKey() else { return }
            self.dockController.revealTemporarilyIfHidden()
            self.windowPreviewController.hideImmediately()
            self.panelController.toggle(
                folderID: fid,
                anchorX: self.dockController.folderCenterX(fid),
                dockTopY: self.dockController.dockTopScreenY
            )
        }
        hotKeyManager.onToggleStudio = { [weak self] in
            self?.studioController.toggleStudio()
        }
        hotKeyManager.apply(
            jumpUnread: store.config.jumpUnreadHotKey,
            toggleFolder: store.config.toggleFolderHotKey,
            toggleStudio: store.config.toggleStudioHotKey,
            search: store.config.workspace.searchHotKey
        )
        store.onHotKeysChanged = { [weak self] in
            guard let self else { return }
            self.hotKeyManager.apply(
                jumpUnread: self.store.config.jumpUnreadHotKey,
                toggleFolder: self.store.config.toggleFolderHotKey,
                toggleStudio: self.store.config.toggleStudioHotKey,
                search: self.store.config.workspace.searchHotKey
            )
        }

        // Configure optional top menu bar quick entry
        syncMenuBarItem()

        // Show Liquid Glass Dock immediately (or seamlessly auto-resume bottom takeover after quit/reboot)
        if store.shouldAutoResumeTakeoverOnLaunch {
            dockController.performZeroOverlapTakeoverTransition(enable: true, isAutoResume: true)
        } else {
            dockController.show()
        }

        // Separate Login Item silent startup from manual user launch (manual double-click opens Studio cleanly)
        let shouldStartSilently = CommandLine.arguments.contains("--background")
            || (wasLaunchedAsLoginItem() && store.config.silentLaunchOnStartup && store.config.hasCompletedOnboarding)
        if !shouldStartSilently {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.studioController.showStudioOrOnboarding()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        studioController?.showStudioOrOnboarding()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let observer = reopenObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            reopenObserver = nil
        }
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        // Safety net: always restore user's native macOS Dock on quit
        if store != nil {
            NativeDockTakeoverManager.restoreNativeDock()
        }
    }

    private func wasLaunchedAsLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else {
            return false
        }
        guard event.eventID == AEEventID(kAEOpenApplication) else {
            return false
        }
        guard let prop = event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData)) else {
            return false
        }
        return prop.enumCodeValue == DescType(keyAELaunchedAsLogInItem)
    }

    // MARK: - Optional Menu Bar Quick Entry

    private func syncMenuBarItem() {
        guard store != nil else { return }
        if !store.config.showMenuBarIcon {
            if let existing = statusItem {
                NSStatusBar.system.removeStatusItem(existing)
                statusItem = nil
            }
            return
        }

        let item: NSStatusItem
        if let existing = statusItem {
            item = existing
        } else {
            item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            statusItem = item
        }

        if let button = item.button {
            if button.image == nil {
                let img = NSImage(systemSymbolName: "square.grid.2x2.fill", accessibilityDescription: "DockNest")
                img?.isTemplate = true
                button.image = img
                button.imagePosition = .imageLeading
            }
            let unread = store.totalVisibleUnreadCount
            button.title = unread > 0 ? " \(unread > 99 ? "99+" : "\(unread)")" : ""
            button.toolTip = store.l10n.appDisplayName
        }
    }

    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            rebuildStatusMenu(menu)
        }
    }

    private func rebuildStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let t = store.l10n

        let openItem = NSMenuItem(
            title: "\(t.menuOpenStudio)  (\(store.config.toggleStudioHotKey.displayString))",
            action: #selector(menuActionOpenStudio),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)
        let tools = NSMenuItem(title: t.workspaceTitle, action: #selector(menuActionWorkspace), keyEquivalent: "")
        tools.target = self
        menu.addItem(tools)

        let unread = store.totalVisibleUnreadCount
        let jumpSuffix = unread > 0 ? " [\(unread > 99 ? "99+" : "\(unread)")]" : ""
        let jumpItem = NSMenuItem(
            title: "\(t.hotkeyJumpUnreadLabel)\(jumpSuffix)  (\(store.config.jumpUnreadHotKey.displayString))",
            action: #selector(menuActionJumpUnread),
            keyEquivalent: ""
        )
        jumpItem.target = self
        menu.addItem(jumpItem)

        let folderItem = NSMenuItem(
            title: "\(t.hotkeyToggleFolderLabel)  (\(store.config.toggleFolderHotKey.displayString))",
            action: #selector(menuActionTogglePrimaryFolder),
            keyEquivalent: ""
        )
        folderItem.target = self
        menu.addItem(folderItem)

        menu.addItem(.separator())

        let takeoverTitle = store.config.takeoverNativeDock ? t.restoreNativeDockBtn : t.enableTakeoverBtn
        let takeoverItem = NSMenuItem(
            title: takeoverTitle,
            action: #selector(menuActionToggleTakeover),
            keyEquivalent: ""
        )
        takeoverItem.target = self
        menu.addItem(takeoverItem)

        if !store.config.focusProfiles.isEmpty {
            let profileParent = NSMenuItem(title: t.ctxSwitchProfile, action: nil, keyEquivalent: "")
            let sub = NSMenu()

            let allItem = NSMenuItem(
                title: t.focusProfileAll,
                action: #selector(menuActionSelectProfile(_:)),
                keyEquivalent: ""
            )
            allItem.target = self
            allItem.representedObject = nil
            allItem.state = store.config.activeProfileID == nil ? .on : .off
            sub.addItem(allItem)
            sub.addItem(.separator())

            for profile in store.config.focusProfiles {
                let pItem = NSMenuItem(
                    title: profile.name,
                    action: #selector(menuActionSelectProfile(_:)),
                    keyEquivalent: ""
                )
                pItem.target = self
                pItem.representedObject = profile.id
                pItem.state = store.config.activeProfileID == profile.id ? .on : .off
                sub.addItem(pItem)
            }

            profileParent.submenu = sub
            menu.addItem(profileParent)
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: t.quitDockNest,
            action: #selector(menuActionQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func menuActionWorkspace() { workspace.show(.search) }

    @objc private func menuActionOpenStudio() {
        studioController.showStudioOrOnboarding()
    }

    @objc private func menuActionJumpUnread() {
        store.jumpToLatestUnreadApp()
    }

    @objc private func menuActionTogglePrimaryFolder() {
        guard let fid = store.primaryFolderIDForHotKey() else { return }
        dockController.revealTemporarilyIfHidden()
        windowPreviewController.hideImmediately()
        panelController.toggle(
            folderID: fid,
            anchorX: dockController.folderCenterX(fid),
            dockTopY: dockController.dockTopScreenY
        )
    }

    @objc private func menuActionToggleTakeover() {
        store.setTakeoverNativeDock(!store.config.takeoverNativeDock)
    }

    @objc private func menuActionSelectProfile(_ sender: NSMenuItem) {
        store.setActiveProfile(sender.representedObject as? String)
    }

    @objc private func menuActionQuit() {
        quitAndRestore()
    }

    private func quitAndRestore() {
        dockController?.hide()
        panelController?.hide()
        windowPreviewController?.hideImmediately()
        NativeDockTakeoverManager.restoreNativeDock()
        NSApp.terminate(nil)
    }
}

@main
enum DockNestMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
