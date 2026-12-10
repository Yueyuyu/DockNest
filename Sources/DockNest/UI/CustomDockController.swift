import AppKit
import Combine
import SwiftUI

final class CustomDockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class CustomDockController: NSObject {
    private let panel: CustomDockPanel
    private let store: DockNestStore
    private let viewState = CustomDockUIState()
    private var cancellables = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?

    init(
        store: DockNestStore,
        onFolderClick: @escaping (String, NSPoint) -> Void,
        onOpenStudio: @escaping () -> Void,
        onQuitApp: @escaping () -> Void
    ) {
        self.store = store

        self.panel = CustomDockPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 112),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let rootView = CustomDockView(
            store: store,
            state: viewState,
            onFolderClick: { folderID in
                let mouse = NSEvent.mouseLocation
                onFolderClick(folderID, mouse)
            },
            onOpenStudio: onOpenStudio,
            onQuitDockNest: onQuitApp
        )

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hosting

        observeChanges()
        reposition()

        store.onTakeoverTransitionRequested = { [weak self] enableTakeover in
            self?.performZeroOverlapTakeoverTransition(enable: enableTakeover)
        }
    }

    deinit {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func show() {
        reposition()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    var dockTopScreenY: CGFloat {
        // Return top edge of the visible glass capsule so folder popovers anchor right above it
        let iconSize = CGFloat(store.config.dockIconSize)
        return panel.frame.minY + iconSize + 30
    }

    private func observeChanges() {
        store.objectWillChange
            .debounce(for: .milliseconds(40), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.reposition()
            }
            .store(in: &cancellables)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reposition()
            }
        }
    }

    func performZeroOverlapTakeoverTransition(enable: Bool) {
        store.isTransitioningTakeover = true

        // Clean, zero-jitter fade-out -> background native Dock switch -> exact hidden reposition -> smooth fade-in
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }

                let finishReveal: @Sendable (Bool) -> Void = { [weak self] succeeded in
                    Task { @MainActor in
                        guard let self = self else { return }
                        let actualTakeover = NativeDockTakeoverManager.isTakeoverActive
                        self.store.commitTakeoverState(actualTakeover)
                        if !succeeded {
                            self.store.lastActionMessage = enable
                                ? self.store.l10n.dockTakeoverFailed
                                : self.store.l10n.dockRestoreFailed
                        }
                        // Reposition strictly while invisible (zero visible frame jump!)
                        self.reposition(ignoreTransitionLock: true)
                        NSAnimationContext.runAnimationGroup({ ctx in
                            ctx.duration = 0.24
                            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                            self.panel.animator().alphaValue = 1
                        }, completionHandler: { [weak self] in
                            Task { @MainActor in
                                self?.store.isTransitioningTakeover = false
                            }
                        })
                    }
                }

                if enable {
                    NativeDockTakeoverManager.enableTakeoverAsync(completion: finishReveal)
                } else {
                    NativeDockTakeoverManager.restoreNativeDockAsync(completion: finishReveal)
                }
            }
        })
    }

    func reposition(ignoreTransitionLock: Bool = false) {
        guard store.config.showCustomDock else {
            panel.orderOut(nil)
            return
        }
        guard !store.isTransitioningTakeover || ignoreTransitionLock else { return }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let fullFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = screen?.visibleFrame ?? fullFrame

        let totalIcons = CGFloat(1 + store.dockMainEntries.count + store.dockRunningApps.count + 2)
        let desired = CGFloat(store.config.dockIconSize)
        let spacing = max(0, min(CGFloat(store.config.dockIconSpacing), 16))
        let maxW = fullFrame.width - 44
        let dividerOverhead: CGFloat = store.dockRunningApps.isEmpty ? 28 : 52
        let spacingTotal = max(0, totalIcons - 1) * spacing
        let fitted = floor((maxW - dividerOverhead - spacingTotal - 48) / max(1, totalIcons))
        let effectiveSize = max(26, min(desired, fitted))
        let hPad = max(15, round(effectiveSize * 0.34))

        let rawWidth = totalIcons * effectiveSize + spacingTotal + dividerOverhead + hPad * 2 + 24
        let panelWidth = min(max(rawWidth, 260), maxW)
        let panelHeight = effectiveSize + 72

        let originX = fullFrame.midX - panelWidth / 2.0
        let nativeDockBottomInset = visibleFrame.minY - fullFrame.minY
        let originY: CGFloat
        if store.config.takeoverNativeDock && nativeDockBottomInset < 24 {
            originY = fullFrame.minY + 6
        } else {
            let minPreviewY = fullFrame.minY + NativeDockTakeoverManager.estimatedNativeDockHeight + 12
            originY = max(visibleFrame.minY + 12, minPreviewY)
        }

        let targetRect = NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight)
        let cur = panel.frame
        let needsResize = abs(cur.origin.x - targetRect.origin.x) > 0.5
            || abs(cur.origin.y - targetRect.origin.y) > 0.5
            || abs(cur.width - targetRect.width) > 0.5
            || abs(cur.height - targetRect.height) > 0.5

        if needsResize {
            panel.setFrame(targetRect, display: true)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }
}
