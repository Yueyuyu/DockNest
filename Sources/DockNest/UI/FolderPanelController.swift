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
    private var lastAnchorX: CGFloat = 720
    private var lastDockTopY: CGFloat = 100

    init(store: DockNestStore, onOpenStudio: @escaping () -> Void) {
        self.store = store

        let initialRect = NSRect(x: 0, y: 0, width: 252, height: 274)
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
            onOpenStudio: onOpenStudio,
            onLayoutMetricsChanged: { [weak self] in
                self?.repositionIfVisible()
            }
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
        viewState.isEditing = false
        viewState.hoveredTipID = nil
        show(anchorX: anchorX, dockTopY: dockTopY)
    }

    func show(anchorX: CGFloat, dockTopY: CGFloat) {
        lastAnchorX = anchorX
        lastDockTopY = dockTopY
        store.refreshNow()
        applyPanelFrame(anchorX: anchorX, dockTopY: dockTopY)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func repositionIfVisible() {
        guard panel.isVisible else { return }
        applyPanelFrame(anchorX: lastAnchorX, dockTopY: lastDockTopY)
    }

    private func applyPanelFrame(anchorX: CGFloat, dockTopY: CGFloat) {
        let screen = NSScreen.screens.first { anchorX >= $0.frame.minX && anchorX <= $0.frame.maxX } ?? NSScreen.main
        let fullFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let style = store.activeFolder?.popoverStyle ?? .compactGrid
        let showPermBanner = !store.isAccessibilityGranted && !store.isDemoMode
        let metrics = FolderPopoverMetrics.compute(
            style: style,
            appCount: store.activeTrackedApps.count,
            showPermissionBanner: showPermBanner,
            showDemoBanner: store.isDemoMode,
            isEditing: viewState.isEditing
        )

        let margin: CGFloat = 16
        var originX = anchorX - metrics.width / 2.0
        originX = max(fullFrame.minX + margin, min(originX, fullFrame.maxX - metrics.width - margin))

        // Keep the bottom caret aimed directly at the clicked Dock folder icon even near screen edges
        let panelMidX = originX + metrics.width / 2.0
        viewState.pointerOffsetX = anchorX - panelMidX

        var originY = dockTopY + 6
        originY = min(originY, fullFrame.maxY - metrics.height - 42)

        panel.setFrame(NSRect(x: originX, y: originY, width: metrics.width, height: metrics.height), display: true)
    }

    func hide() {
        viewState.hoveredTipID = nil
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}
