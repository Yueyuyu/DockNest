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
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var capsuleLocalRect: CGRect = .zero
    private var visibleCapsuleScreenRect: NSRect = .zero
    private var settleCheckTimer: Timer?
    private var hasPositionedOnce: Bool = false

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
            onQuitDockNest: onQuitApp,
            onCapsuleLocalFrameChanged: { [weak self] localRect in
                self?.updateCapsuleLocalRect(localRect)
            }
        )

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hosting

        observeChanges()
        installMousePassthroughMonitors()
        reposition()

        store.onTakeoverTransitionRequested = { [weak self] enableTakeover in
            self?.performZeroOverlapTakeoverTransition(enable: enableTakeover)
        }
    }

    deinit {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let mon = globalMouseMonitor {
            NSEvent.removeMonitor(mon)
        }
        if let mon = localMouseMonitor {
            NSEvent.removeMonitor(mon)
        }
        settleCheckTimer?.invalidate()
    }

    func show() {
        reposition()
        panel.orderFrontRegardless()
        updateMousePassthrough(for: NSEvent.mouseLocation)
    }

    func hide() {
        panel.orderOut(nil)
    }

    var dockTopScreenY: CGFloat {
        // Return exact top edge of the visible glass capsule so folder popovers anchor right above it
        if visibleCapsuleScreenRect.height > 10 {
            return visibleCapsuleScreenRect.maxY
        }
        let iconSize = CGFloat(store.config.dockIconSize)
        return panel.frame.minY + iconSize + 30
    }

    /// Pure hit-test predicate used by WindowServer click-through gating and regression tests.
    static func shouldCaptureMouse(point: NSPoint, capsuleScreenRect: NSRect, isDragging: Bool) -> Bool {
        if isDragging { return true }
        guard !capsuleScreenRect.isEmpty else { return false }
        return capsuleScreenRect.contains(point)
    }

    private func installMousePassthroughMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            let loc = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.updateMousePassthrough(for: loc)
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let loc = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.updateMousePassthrough(for: loc)
            }
            return event
        }
    }

    private func updateCapsuleLocalRect(_ localRect: CGRect) {
        guard localRect.width > 10 && localRect.height > 10 else { return }
        capsuleLocalRect = localRect
        recomputeVisibleCapsuleScreenRect()
        updateMousePassthrough(for: NSEvent.mouseLocation)
    }

    private func recomputeVisibleCapsuleScreenRect() {
        let frame = panel.frame
        if capsuleLocalRect.width > 10 && capsuleLocalRect.height > 10 {
            // Convert SwiftUI top-left local coords into AppKit bottom-left screen coords
            let screenX = frame.minX + capsuleLocalRect.minX
            let screenY = frame.maxY - capsuleLocalRect.maxY
            visibleCapsuleScreenRect = NSRect(
                x: screenX,
                y: screenY,
                width: capsuleLocalRect.width,
                height: capsuleLocalRect.height
            )
        } else {
            // Instant fallback before first SwiftUI GeometryReader report
            let iconSize = CGFloat(store.config.dockIconSize)
            let estHeight = iconSize + max(9, round(iconSize * 0.20)) + max(5, round(iconSize * 0.11)) + 9
            visibleCapsuleScreenRect = NSRect(
                x: frame.minX + 12,
                y: frame.minY + 6,
                width: max(0, frame.width - 24),
                height: estHeight
            )
        }
    }

    private func updateMousePassthrough(for mouseLocation: NSPoint) {
        let capture = Self.shouldCaptureMouse(
            point: mouseLocation,
            capsuleScreenRect: visibleCapsuleScreenRect,
            isDragging: viewState.isDraggingAny
        )
        let shouldIgnore = !capture
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
            if shouldIgnore && viewState.hoveredID != nil {
                viewState.hoveredID = nil
            }
        }
    }

    private func observeChanges() {
        store.objectWillChange
            .debounce(for: .milliseconds(40), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.reposition()
            }
            .store(in: &cancellables)

        viewState.$dragSourceIndex
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.updateMousePassthrough(for: NSEvent.mouseLocation)
                }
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
        guard !store.isTransitioningTakeover else { return }
        store.isTransitioningTakeover = true
        settleCheckTimer?.invalidate()
        settleCheckTimer = nil
        viewState.hoveredID = nil

        let initialInset = currentNativeDockBottomInset()

        let onBackendFinished: @Sendable (TakeoverOperationResult) -> Void = { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self = self else { return }

                if result.succeeded && result.usedSmoothTransition {
                    // ZERO-RESTART 120FPS LOCKSTEP GLIDE:
                    // Native macOS Dock is smoothly sliding via System Events (no killall Dock stutter).
                    // Keep DockNest visible and glide seamlessly into exact target slot in lockstep!
                    let actualTakeover = NativeDockTakeoverManager.isTakeoverActive
                    self.store.commitTakeoverState(actualTakeover)
                    let targetRect = self.computeTargetPanelRect(overrideTakeoverState: actualTakeover)
                    self.hasPositionedOnce = true

                    NSAnimationContext.runAnimationGroup({ ctx in
                        ctx.duration = 0.34
                        ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                        self.panel.animator().setFrame(targetRect, display: true)
                        self.panel.animator().alphaValue = 1
                    }, completionHandler: { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self = self else { return }
                            self.recomputeVisibleCapsuleScreenRect()
                            self.updateMousePassthrough(for: NSEvent.mouseLocation)
                            self.unlockSmoothTransitionWhenVisibleFrameSettles(expectHidden: actualTakeover)
                        }
                    })
                    return
                }

                // Fallback path (when Automation permission is unavailable and Dock restarted):
                // Smooth fade-out -> event-driven visibleFrame settle -> gentle glide-in reveal.
                let startFrame = self.panel.frame
                let exitOffsetY: CGFloat = enable ? -10 : 10
                let exitFrame = NSRect(
                    x: startFrame.origin.x,
                    y: startFrame.origin.y + exitOffsetY,
                    width: startFrame.width,
                    height: startFrame.height
                )
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.12
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                    self.panel.animator().alphaValue = 0
                    self.panel.animator().setFrame(exitFrame, display: true)
                }, completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.waitForNativeDockSettled(
                            expectHidden: enable,
                            initialInset: initialInset,
                            succeeded: result.succeeded,
                            requestedEnable: enable
                        )
                    }
                })
            }
        }

        if enable {
            NativeDockTakeoverManager.enableTakeoverAsync(completion: onBackendFinished)
        } else {
            NativeDockTakeoverManager.restoreNativeDockAsync(completion: onBackendFinished)
        }
    }

    private func currentNativeDockBottomInset() -> CGFloat {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let fullFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = screen?.visibleFrame ?? fullFrame
        return visibleFrame.minY - fullFrame.minY
    }

    /// Keeps `isTransitioningTakeover` locked briefly after the smooth 120fps glide until macOS
    /// finishes committing `NSScreen.visibleFrame`, preventing any brief jump-back bounce.
    private func unlockSmoothTransitionWhenVisibleFrameSettles(expectHidden: Bool) {
        let startTime = Date()
        let maxWait: TimeInterval = 0.45

        if Date().timeIntervalSince(startTime) >= maxWait
            || (expectHidden ? currentNativeDockBottomInset() < 24 : currentNativeDockBottomInset() >= 24) {
            finalizeSmoothTransition()
            return
        }

        settleCheckTimer?.invalidate()
        settleCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.035, repeats: true) { [weak self] timer in
            Task { @MainActor [weak self] in
                guard let self = self else {
                    timer.invalidate()
                    return
                }
                let ready = Date().timeIntervalSince(startTime) >= maxWait
                    || (expectHidden ? self.currentNativeDockBottomInset() < 24 : self.currentNativeDockBottomInset() >= 24)
                if ready {
                    self.finalizeSmoothTransition()
                }
            }
        }
    }

    private func finalizeSmoothTransition() {
        settleCheckTimer?.invalidate()
        settleCheckTimer = nil
        recomputeVisibleCapsuleScreenRect()
        updateMousePassthrough(for: NSEvent.mouseLocation)
        store.isTransitioningTakeover = false
        store.refreshNow()
    }

    /// Event-driven wait for macOS Dock restart to finish updating `NSScreen.visibleFrame`
    /// instead of a blind hardcoded sleep — finishes ~2x faster when Dock responds quickly and
    /// never teleports after reveal when CPU is busy.
    private func waitForNativeDockSettled(
        expectHidden: Bool,
        initialInset: CGFloat,
        succeeded: Bool,
        requestedEnable: Bool
    ) {
        let startTime = Date()
        let minWait: TimeInterval = succeeded ? 0.18 : 0.0
        // If native Dock was already side-positioned (inset < 24 in both states), settle quickly after Dock relaunch
        let maxWait: TimeInterval = (!succeeded) ? 0.0 : ((expectHidden && initialInset < 24) ? 0.34 : 1.15)

        func isSettledNow() -> Bool {
            if !succeeded { return true }
            let elapsed = Date().timeIntervalSince(startTime)
            if elapsed >= maxWait { return true }
            if elapsed < minWait { return false }
            let inset = currentNativeDockBottomInset()
            return expectHidden ? (inset < 24) : (inset >= 24)
        }

        if isSettledNow() {
            completeRevealAfterTransition(succeeded: succeeded, requestedEnable: requestedEnable)
            return
        }

        settleCheckTimer?.invalidate()
        settleCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.035, repeats: true) { [weak self] timer in
            Task { @MainActor [weak self] in
                guard let self = self else {
                    timer.invalidate()
                    return
                }
                if isSettledNow() {
                    timer.invalidate()
                    self.settleCheckTimer = nil
                    // Brief 40ms frame buffer so macOS WindowServer finishes committing visibleFrame
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                        self?.completeRevealAfterTransition(succeeded: succeeded, requestedEnable: requestedEnable)
                    }
                }
            }
        }
    }

    private func completeRevealAfterTransition(succeeded: Bool, requestedEnable: Bool) {
        let actualTakeover = NativeDockTakeoverManager.isTakeoverActive
        store.commitTakeoverState(actualTakeover)
        if !succeeded {
            store.lastActionMessage = requestedEnable
                ? store.l10n.dockTakeoverFailed
                : store.l10n.dockRestoreFailed
        }

        let targetRect = computeTargetPanelRect()
        let entryOffsetY: CGFloat = actualTakeover ? 12 : -12
        let entryRect = NSRect(
            x: targetRect.origin.x,
            y: targetRect.origin.y + entryOffsetY,
            width: targetRect.width,
            height: targetRect.height
        )

        // Position invisibly at subtle entry offset, then glide + fade smoothly into final resting position
        panel.setFrame(entryRect, display: true)
        hasPositionedOnce = true

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.26
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().setFrame(targetRect, display: true)
            panel.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }
                self.recomputeVisibleCapsuleScreenRect()
                self.updateMousePassthrough(for: NSEvent.mouseLocation)
                self.store.isTransitioningTakeover = false
                self.store.refreshNow()
            }
        })
    }

    private func computeTargetPanelRect(overrideTakeoverState: Bool? = nil) -> NSRect {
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
        if let forcedTakeover = overrideTakeoverState {
            if forcedTakeover {
                originY = fullFrame.minY + 6
            } else {
                let minPreviewY = fullFrame.minY + NativeDockTakeoverManager.estimatedNativeDockHeight + 12
                originY = max(visibleFrame.minY + 12, minPreviewY)
            }
        } else if store.config.takeoverNativeDock && nativeDockBottomInset < 24 {
            originY = fullFrame.minY + 6
        } else {
            let minPreviewY = fullFrame.minY + NativeDockTakeoverManager.estimatedNativeDockHeight + 12
            originY = max(visibleFrame.minY + 12, minPreviewY)
        }

        return NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight)
    }

    func reposition(ignoreTransitionLock: Bool = false) {
        guard store.config.showCustomDock else {
            panel.orderOut(nil)
            return
        }
        guard !store.isTransitioningTakeover || ignoreTransitionLock else { return }

        let targetRect = computeTargetPanelRect()
        let cur = panel.frame
        let verticalShift = abs(cur.origin.y - targetRect.origin.y)
        let needsResize = abs(cur.origin.x - targetRect.origin.x) > 0.5
            || verticalShift > 0.5
            || abs(cur.width - targetRect.width) > 0.5
            || abs(cur.height - targetRect.height) > 0.5

        if needsResize {
            if hasPositionedOnce && panel.isVisible && verticalShift > 16 {
                // Smooth glide when native Dock appears/disappears externally (e.g. Option+Cmd+D)
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.22
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                    panel.animator().setFrame(targetRect, display: true)
                }, completionHandler: { [weak self] in
                    Task { @MainActor in
                        self?.recomputeVisibleCapsuleScreenRect()
                        self?.updateMousePassthrough(for: NSEvent.mouseLocation)
                    }
                })
            } else {
                panel.setFrame(targetRect, display: true)
            }
        }
        hasPositionedOnce = true
        recomputeVisibleCapsuleScreenRect()
        updateMousePassthrough(for: NSEvent.mouseLocation)
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }
}
