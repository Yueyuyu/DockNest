import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: DockNestStore!
    private var dockController: CustomDockController!
    private var panelController: FolderPanelController!
    private var windowPreviewController: WindowPreviewPanelController!
    private var studioController: StudioWindowController!
    private var hotKeyManager: GlobalHotKeyManager!
    private var sigtermSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Handle SIGTERM gracefully (e.g. `pkill -TERM -x DockNest` during upgrades) so native Dock is restored cleanly.
        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler { [weak self] in
            self?.quitAndRestore()
        }
        termSource.resume()
        self.sigtermSource = termSource

        // Enforce strict single-instance: terminate any lingering older DockNest process and wait briefly
        // for it to fully exit before initializing store/takeover state so two processes never race.
        let myPID = ProcessInfo.processInfo.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.docknest.app"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter { $0.processIdentifier != myPID }
        for other in others {
            other.forceTerminate()
        }
        if !others.isEmpty {
            let deadline = Date().addingTimeInterval(0.6)
            while Date() < deadline && others.contains(where: { !$0.isTerminated }) {
                Thread.sleep(forTimeInterval: 0.02)
            }
        }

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
                    anchorX: mousePoint.x,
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

        dockController.onFolderHoverOpen = { [weak self] folderID, mousePoint, openedByHover in
            guard let self else { return }
            self.windowPreviewController.hideImmediately()
            self.panelController.openForHoverOrDrop(
                folderID: folderID,
                anchorX: mousePoint.x,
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
                let midX = self.dockController.resolvedTargetScreen()?.frame.midX ?? NSScreen.main?.frame.midX ?? 720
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

        // Register official Carbon global hotkeys (zero extra permissions required)
        hotKeyManager = GlobalHotKeyManager()
        hotKeyManager.onJumpToUnread = { [weak self] in
            self?.store.jumpToLatestUnreadApp()
        }
        hotKeyManager.onToggleFolder = { [weak self] in
            guard let self, let fid = self.store.primaryFolderIDForHotKey() else { return }
            self.dockController.revealTemporarilyIfHidden()
            self.windowPreviewController.hideImmediately()
            self.panelController.toggle(
                folderID: fid,
                anchorX: self.dockController.dockCenterScreenX,
                dockTopY: self.dockController.dockTopScreenY
            )
        }
        hotKeyManager.apply(
            jumpUnread: store.config.jumpUnreadHotKey,
            toggleFolder: store.config.toggleFolderHotKey
        )
        store.onHotKeysChanged = { [weak self] in
            guard let self else { return }
            self.hotKeyManager.apply(
                jumpUnread: self.store.config.jumpUnreadHotKey,
                toggleFolder: self.store.config.toggleFolderHotKey
            )
        }

        // Show Liquid Glass Dock immediately (or seamlessly auto-resume bottom takeover after quit/reboot)
        if store.shouldAutoResumeTakeoverOnLaunch {
            dockController.performZeroOverlapTakeoverTransition(enable: true, isAutoResume: true)
        } else {
            dockController.show()
        }

        let shouldStartSilently = CommandLine.arguments.contains("--background")
            || (store.config.silentLaunchOnStartup && store.config.hasCompletedOnboarding)
        if !shouldStartSilently {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.studioController.showStudioOrOnboarding()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        studioController.showStudioOrOnboarding()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Safety net: always restore user's native macOS Dock on quit
        NativeDockTakeoverManager.restoreNativeDock()
    }

    private func quitAndRestore() {
        dockController.hide()
        panelController.hide()
        windowPreviewController.hideImmediately()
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
