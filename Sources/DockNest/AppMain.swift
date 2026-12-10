import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: DockNestStore!
    private var dockController: CustomDockController!
    private var panelController: FolderPanelController!
    private var studioController: StudioWindowController!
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

        dockController = CustomDockController(
            store: store,
            onFolderClick: { [weak self] folderID, mousePoint in
                guard let self = self else { return }
                self.panelController.toggle(
                    folderID: folderID,
                    anchorX: mousePoint.x,
                    dockTopY: self.dockController.dockTopScreenY
                )
            },
            onOpenStudio: { [weak self] in
                self?.studioController.showStudioOrOnboarding()
            },
            onQuitApp: { [weak self] in
                self?.quitAndRestore()
            }
        )

        studioController = StudioWindowController(
            store: store,
            onPreviewFolder: { [weak self] in
                guard let self = self, let id = self.store.activeFolder?.id else { return }
                let midX = NSScreen.main?.frame.midX ?? 720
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

        // Show our Liquid Glass Dock immediately (starts in safe preview mode above native Dock by default)
        dockController.show()

        if !CommandLine.arguments.contains("--background") {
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
