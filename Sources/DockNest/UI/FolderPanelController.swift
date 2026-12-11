import AppKit
import Combine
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
    private var cancellables = Set<AnyCancellable>()
    private var openedFolderID: String?
    private var openedViaHover: Bool = false
    private var hoverCloseTimer: Timer?
    private var lastAnchorX: CGFloat = 720
    private var lastDockTopY: CGFloat = 100

    var isVisible: Bool { panel.isVisible }
    var isPointerInside: Bool { viewState.isPointerInside }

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
            },
            onHoverPanelChanged: { [weak self] inside in
                guard let self else { return }
                if inside {
                    self.cancelHoverClose()
                } else if self.openedViaHover {
                    self.scheduleHoverClose(delay: 0.24)
                }
            }
        )

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hosting

        // Keep an already-open folder popover synchronized live when popover style or folder apps change in Studio
        store.$config
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.repositionIfVisible()
            }
            .store(in: &cancellables)
    }

    func toggle(folderID: String, anchorX: CGFloat, dockTopY: CGFloat) {
        cancelHoverClose()
        if panel.isVisible && openedFolderID == folderID && !openedViaHover {
            hide()
            return
        }
        store.selectedFolderID = folderID
        openedFolderID = folderID
        openedViaHover = false
        viewState.isEditing = false
        viewState.hoveredTipID = nil
        show(anchorX: anchorX, dockTopY: dockTopY, activateApp: true)
    }

    func openForHoverOrDrop(folderID: String, anchorX: CGFloat, dockTopY: CGFloat, openedByHover: Bool = true) {
        cancelHoverClose()
        if panel.isVisible && openedFolderID == folderID {
            return
        }
        store.selectedFolderID = folderID
        openedFolderID = folderID
        openedViaHover = openedByHover
        viewState.isEditing = false
        viewState.hoveredTipID = nil
        show(anchorX: anchorX, dockTopY: dockTopY, activateApp: false)
    }

    func scheduleHoverClose(delay: TimeInterval = 0.24) {
        guard openedViaHover else { return }
        hoverCloseTimer?.invalidate()
        hoverCloseTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.openedViaHover, !self.viewState.isPointerInside else { return }
                self.hide()
            }
        }
    }

    func cancelHoverClose() {
        hoverCloseTimer?.invalidate()
        hoverCloseTimer = nil
    }

    func show(anchorX: CGFloat, dockTopY: CGFloat, activateApp: Bool = true) {
        lastAnchorX = anchorX
        lastDockTopY = dockTopY
        store.refreshNow()
        applyPanelFrame(anchorX: anchorX, dockTopY: dockTopY)
        if activateApp {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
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
        cancelHoverClose()
        openedViaHover = false
        viewState.hoveredTipID = nil
        viewState.fileDropTargetBundleID = nil
        viewState.isPointerInside = false
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}
