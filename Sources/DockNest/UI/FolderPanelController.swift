import AppKit
import SwiftUI

final class FolderFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

@MainActor
final class FolderPanelController: NSObject, NSWindowDelegate {
    private let panel: FolderFloatingPanel
    private let store: DockNestStore
    private let viewState = FolderViewState()
    private var openedFolderID: String?

    init(store: DockNestStore, onOpenStudio: @escaping () -> Void) {
        self.store = store

        let initialRect = NSRect(x: 0, y: 0, width: 356, height: 320)
        self.panel = FolderFloatingPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self

        let rootView = FolderPopoverView(
            store: store,
            viewState: viewState,
            onDismiss: { [weak self] in
                self?.hide()
            },
            onOpenStudio: onOpenStudio
        )

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hosting
    }

    func toggle(folderID: String, anchorX: CGFloat, dockTopY: CGFloat) {
        if panel.isVisible && openedFolderID == folderID {
            hide()
            return
        }
        store.selectedFolderID = folderID
        openedFolderID = folderID
        show(anchorX: anchorX, dockTopY: dockTopY)
    }

    func show(anchorX: CGFloat, dockTopY: CGFloat) {
        store.refreshNow()

        let screen = NSScreen.screens.first { anchorX >= $0.frame.minX && anchorX <= $0.frame.maxX } ?? NSScreen.main
        let fullFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let folder = store.activeFolder
        let cols = max(3, min(folder?.gridColumns ?? 3, 4))
        let appCount = max(1, store.activeTrackedApps.count)
        let rows = Int(ceil(Double(appCount) / Double(cols)))
        let width: CGFloat = cols == 4 ? 436 : 356
        let extraBanner: CGFloat = (!store.isAccessibilityGranted && !store.isDemoMode) ? 54 : (store.isDemoMode ? 42 : 0)
        let height: CGFloat = min(max(CGFloat(rows) * 102 + 128 + extraBanner, 220), 500)

        let margin: CGFloat = 16
        var originX = anchorX - width / 2.0
        originX = max(fullFrame.minX + margin, min(originX, fullFrame.maxX - width - margin))

        var originY = dockTopY + 12
        originY = min(originY, fullFrame.maxY - height - 42)

        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}
