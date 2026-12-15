import AppKit
import ApplicationServices
import Combine
import SwiftUI

struct SystemDockWindowSummary: Equatable {
    let ownerName: String
    let layer: Int
    let bounds: CGRect
    let alpha: Double
}

struct DisplayDescriptor: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let frame: NSRect
    let visibleFrame: NSRect
    let isPrimary: Bool
}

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
    private let additional = AdditionalDocks()
    private var fullScreenCache: [UInt32: (time: TimeInterval, result: Bool)] = [:]
    private var screenObserver: NSObjectProtocol?
    private var workspaceActivateObserver: NSObjectProtocol?
    private var workspaceSpaceObserver: NSObjectProtocol?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var capsuleLocalRect: CGRect = .zero
    private var visibleCapsuleScreenRect: NSRect = .zero
    private var settleCheckTimer: Timer?
    private var visibilityPollTimer: Timer?
    private var folderHoverOpenTimer: Timer?
    private var windowPreviewHoverTimer: Timer?
    private var hasPositionedOnce: Bool = false
    private var isAutoHidden: Bool = false
    private var activeScreenID: UInt32?

    var isAnyPopoverVisible: (() -> Bool)?
    var onYieldToSystemOverlay: (() -> Void)?
    var onFolderHoverOpen: ((String, NSPoint, Bool) -> Void)?
    var onFolderHoverLeave: (() -> Void)?
    var onAppHoverPreviewShow: ((DockAppItem, NSPoint, NSScreen?) -> Void)?
    var onAppHoverPreviewLeave: (() -> Void)?
    var onPopOutDismissFolder: (() -> Void)?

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
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let rootView = CustomDockView(
            store: store,
            state: viewState,
            targetScreenWidth: { [weak self] in
                self?.resolvedTargetScreen()?.frame.width ?? (NSScreen.main ?? NSScreen.screens.first)?.frame.width ?? 1440
            },
            onFolderClick: { [weak self] folderID in
                self?.cancelHoverTimers()
                self?.viewState.hoveredID = nil
                let mouse = NSEvent.mouseLocation
                onFolderClick(folderID, mouse)
            },
            onFolderHoverChange: { [weak self] folderID, isHovering in
                self?.handleFolderHover(folderID: folderID, isHovering: isHovering)
            },
            onFolderFileDragEntered: { [weak self] folderID in
                guard let self else { return }
                let mouse = NSEvent.mouseLocation
                self.onFolderHoverOpen?(folderID, mouse, false)
            },
            onAppHoverChange: { [weak self] item, isHovering in
                self?.handleAppHover(item: item, isHovering: isHovering)
            },
            onPopOutDropped: { [weak self] in
                self?.onPopOutDismissFolder?()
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
        startVisibilityMonitor()
        reposition()

        store.onTakeoverTransitionRequested = { [weak self] enableTakeover in
            self?.performZeroOverlapTakeoverTransition(enable: enableTakeover)
        }
        store.onDisplayOrVisibilityChanged = { [weak self] in
            self?.evaluateAutoHideAndReposition(forceReposition: true)
        }
    }

    deinit {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = workspaceActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        if let obs = workspaceSpaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        if let mon = globalMouseMonitor {
            NSEvent.removeMonitor(mon)
        }
        if let mon = localMouseMonitor {
            NSEvent.removeMonitor(mon)
        }
        settleCheckTimer?.invalidate()
        visibilityPollTimer?.invalidate()
        folderHoverOpenTimer?.invalidate()
        windowPreviewHoverTimer?.invalidate()
    }

    // MARK: - Display Enumeration & Pure Testable Predicates

    static func connectedDisplays() -> [DisplayDescriptor] {
        let screens = NSScreen.screens
        let primaryID = screens.first.flatMap { displayID(for: $0) }
        return screens.enumerated().map { idx, screen in
            let did = displayID(for: screen) ?? UInt32(idx + 1)
            let name: String
            if #available(macOS 10.15, *) {
                name = screen.localizedName
            } else {
                name = "Display \(idx + 1)"
            }
            return DisplayDescriptor(
                id: did,
                name: name,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                isPrimary: did == primaryID
            )
        }
    }

    static func displayID(for screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func resolveTargetDisplay(
        mode: DockDisplayMode,
        preferredDisplayID: UInt32?,
        mouseLocation: NSPoint,
        displays: [DisplayDescriptor]
    ) -> DisplayDescriptor? {
        guard !displays.isEmpty else { return nil }
        let primary = displays.first(where: { $0.isPrimary }) ?? displays[0]
        switch mode {
        case .primaryScreen:
            return primary
        case .followMouse:
            return displays.first(where: { $0.frame.contains(mouseLocation) }) ?? primary
        case .specificScreen:
            if let preferred = preferredDisplayID,
               let match = displays.first(where: { $0.id == preferred }) {
                return match
            }
            return primary
        }
    }

    static func shouldAutoHideDock(
        mode: DockVisibilityMode,
        isFrontmostFullscreenOnTargetScreen: Bool,
        isPointerAtBottomRevealEdge: Bool,
        isPointerInsideDock: Bool,
        isAnyPopoverVisible: Bool,
        isDragging: Bool,
        isSystemMissionControlOrForcedDockActive: Bool = false
    ) -> Bool {
        if isSystemMissionControlOrForcedDockActive {
            return true
        }
        if isAnyPopoverVisible || isDragging {
            return false
        }
        switch mode {
        case .alwaysShow:
            return false
        case .autoHideOnFullscreen:
            return isFrontmostFullscreenOnTargetScreen && !isPointerAtBottomRevealEdge && !isPointerInsideDock
        case .autoHideAlways:
            return !isPointerAtBottomRevealEdge && !isPointerInsideDock
        }
    }

    /// Detects when macOS Mission Control / Exposé is active, or when macOS forcibly reveals
    /// the native Dock bar at the bottom of `targetScreenCGFrame` while DockNest takeover is active.
    static func shouldYieldToSystemDockOrMissionControl(
        windows: [SystemDockWindowSummary],
        targetScreenCGFrame: CGRect,
        takeoverNativeDock: Bool
    ) -> Bool {
        for win in windows {
            guard win.ownerName == "Dock", win.alpha > 0.05 else { continue }
            let rect = win.bounds
            guard rect.intersects(targetScreenCGFrame),
                  abs(rect.midX - targetScreenCGFrame.midX) < targetScreenCGFrame.width * 0.55 else {
                continue
            }

            // 1. Mission Control / Exposé full-screen backdrop or top Spaces bar (always yield)
            if win.layer >= 18 {
                let isFullOverlay = rect.width >= targetScreenCGFrame.width - 12
                    && rect.height >= targetScreenCGFrame.height - 60
                let isSpacesTopBar = rect.minY <= targetScreenCGFrame.minY + 6
                    && rect.width >= targetScreenCGFrame.width - 12
                    && rect.height >= 40
                    && rect.height < targetScreenCGFrame.height * 0.45
                if isFullOverlay || isSpacesTopBar {
                    return true
                }
            }

            // 2. While DockNest owns the bottom edge (takeoverNativeDock == true), yield whenever
            //    macOS forcibly shows the native Dock bar at kCGDockWindowLevel (20) so the two never overlap.
            if takeoverNativeDock && win.layer == 20 {
                let isVisibleBottomBar = rect.maxY >= targetScreenCGFrame.maxY - 24
                    && rect.minY < targetScreenCGFrame.maxY - 24
                    && rect.height >= 36
                    && rect.height <= 220
                    && rect.width >= 180
                if isVisibleBottomBar {
                    return true
                }
            }
        }
        return false
    }

    /// Pure hit-test predicate used by WindowServer click-through gating and regression tests.
    static func shouldCaptureMouse(point: NSPoint, capsuleScreenRect: NSRect, isDragging: Bool) -> Bool {
        if isDragging { return true }
        guard !capsuleScreenRect.isEmpty else { return false }
        let r = min(18, capsuleScreenRect.height / 2)
        return CGPath(roundedRect: capsuleScreenRect, cornerWidth: r, cornerHeight: r, transform: nil).contains(point)
    }

    /// Pure fullscreen detection predicate handling both notched MacBooks (e.g. Y=33, H=949 on 1512x982)
    /// via `AXFullScreen` and borderless full-frame games/video players via CGWindow bounds.
    static func isFullscreenWindowMatch(
        axFullScreen: Bool?,
        windowRect: CGRect,
        targetScreenCGFrame: CGRect
    ) -> Bool {
        let onTargetScreen = windowRect.intersects(targetScreenCGFrame)
            && abs(windowRect.midX - targetScreenCGFrame.midX) < targetScreenCGFrame.width * 0.5
        guard onTargetScreen else { return false }

        if axFullScreen == true {
            return true
        }
        // Fallback for borderless fullscreen videos/games that span the entire display (including notch area)
        return abs(windowRect.minX - targetScreenCGFrame.minX) <= 4
            && abs(windowRect.minY - targetScreenCGFrame.minY) <= 4
            && abs(windowRect.width - targetScreenCGFrame.width) <= 4
            && abs(windowRect.height - targetScreenCGFrame.height) <= 4
    }

    // MARK: - Show / Hide / Coordinates

    func show() {
        isAutoHidden = false
        reposition()
        panel.orderFrontRegardless()
        updateMousePassthrough(for: NSEvent.mouseLocation)
    }

    func hide() {
        additional.closeAll()
        cancelHoverTimers()
        panel.orderOut(nil)
    }

    func revealTemporarilyIfHidden() {
        guard isAutoHidden else { return }
        applyAutoHiddenState(false)
    }

    func setOverlayPopoverVisible(_ visible: Bool) {
        if viewState.suppressHoverTooltips != visible {
            viewState.suppressHoverTooltips = visible
        }
        if visible && viewState.hoveredID != nil {
            viewState.hoveredID = nil
        }
    }

    var dockTopScreenY: CGFloat {
        if visibleCapsuleScreenRect.height > 10 {
            return visibleCapsuleScreenRect.maxY
        }
        let iconSize = CGFloat(store.config.dockIconSize)
        return panel.frame.minY + iconSize + 30
    }

    func folderCenterX(_ id: String) -> CGFloat {
        guard let local = viewState.centers["folder:" + id] ?? viewState.centers["sys.more"] else { return dockCenterScreenX }
        return panel.frame.minX + local
    }

    var dockCenterScreenX: CGFloat {
        if visibleCapsuleScreenRect.width > 10 {
            return visibleCapsuleScreenRect.midX
        }
        return panel.frame.midX
    }

    func resolvedTargetScreen(mouseLocation: NSPoint = NSEvent.mouseLocation) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }
        if store.config.dockDisplayMode == .followMouse, !store.config.workspace.screenProfiles.isEmpty {
            let free = screens.filter { screen in
                guard let id = Self.displayID(for: screen) else { return true }
                return store.config.workspace.screenProfiles[String(id)] == nil
            }
            return free.first(where: { $0.frame.contains(mouseLocation) }) ?? free.first ?? screens.first
        }
        let displays = Self.connectedDisplays()
        guard let target = Self.resolveTargetDisplay(
            mode: store.config.dockDisplayMode,
            preferredDisplayID: store.config.preferredDisplayID,
            mouseLocation: mouseLocation,
            displays: displays
        ) else {
            return screens.first
        }
        return screens.first(where: { Self.displayID(for: $0) == target.id }) ?? screens.first
    }

    // MARK: - Hover-to-Open Folder & Window Preview Coordination

    private func cancelHoverTimers() {
        folderHoverOpenTimer?.invalidate()
        folderHoverOpenTimer = nil
        windowPreviewHoverTimer?.invalidate()
        windowPreviewHoverTimer = nil
    }

    private func handleFolderHover(folderID: String, isHovering: Bool) {
        folderHoverOpenTimer?.invalidate()
        folderHoverOpenTimer = nil
        if isHovering {
            onAppHoverPreviewLeave?()
            guard store.config.hoverToOpenFolder, !viewState.isDraggingAny else { return }
            let delay = Double(max(100, min(store.config.hoverOpenDelayMs, 800))) / 1000.0
            folderHoverOpenTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, !self.viewState.isDraggingAny else { return }
                    let mouse = NSEvent.mouseLocation
                    self.onFolderHoverOpen?(folderID, mouse, true)
                }
            }
        } else {
            onFolderHoverLeave?()
        }
    }

    private func handleAppHover(item: DockAppItem, isHovering: Bool) {
        windowPreviewHoverTimer?.invalidate()
        windowPreviewHoverTimer = nil
        if isHovering {
            guard store.config.enableWindowPreview, item.isRunning, !viewState.isDraggingAny else { return }
            windowPreviewHoverTimer = Timer.scheduledTimer(withTimeInterval: 0.30, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, !self.viewState.isDraggingAny else { return }
                    let mouse = NSEvent.mouseLocation
                    self.onAppHoverPreviewShow?(item, mouse, self.resolvedTargetScreen(mouseLocation: mouse))
                }
            }
        } else {
            onAppHoverPreviewLeave?()
        }
    }

    // MARK: - Mouse Monitors, Auto-Hide & Multi-Screen Follow

    private func installMousePassthroughMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            let loc = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.handlePointerLocationUpdate(loc)
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let loc = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.handlePointerLocationUpdate(loc)
            }
            return event
        }
    }

    private func handlePointerLocationUpdate(_ loc: NSPoint) {
        additional.route(store: store, point: loc, fullscreen: isFrontmostAppFullscreen)
        // Multi-display followMouse: switch Dock to pointer's screen when no popover or drag is active
        if store.config.dockDisplayMode == .followMouse,
           !viewState.isDraggingAny,
           !(isAnyPopoverVisible?() ?? false),
           !store.isTransitioningTakeover {
            if let screen = resolvedTargetScreen(mouseLocation: loc),
               let sid = Self.displayID(for: screen),
               sid != activeScreenID {
                activeScreenID = sid
                reposition()
            }
        }

        evaluateAutoHide(mouseLocation: loc)
        updateMousePassthrough(for: loc)
    }

    private func startVisibilityMonitor() {
        workspaceActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.fullScreenCache.removeAll()
                self?.evaluateAutoHide(mouseLocation: NSEvent.mouseLocation)
            }
        }

        workspaceSpaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.fullScreenCache.removeAll()
                self?.evaluateAutoHide(mouseLocation: NSEvent.mouseLocation)
            }
        }

        visibilityPollTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let loc = NSEvent.mouseLocation
                self.evaluateAutoHide(mouseLocation: loc)
                if self.store.config.dockVisibilityMode != .alwaysShow {
                    self.additional.route(store: self.store, point: loc, fullscreen: self.isFrontmostAppFullscreen)
                }
            }
        }
    }

    private func evaluateAutoHideAndReposition(forceReposition: Bool) {
        evaluateAutoHide(mouseLocation: NSEvent.mouseLocation)
        if forceReposition && !isAutoHidden {
            reposition()
        }
    }

    private func evaluateAutoHide(mouseLocation: NSPoint) {
        guard store.config.showCustomDock, !store.isTransitioningTakeover else { return }
        let mode = store.config.dockVisibilityMode
        guard let screen = resolvedTargetScreen(mouseLocation: mouseLocation) else { return }

        let edgeTriggerHeight: CGFloat = isAutoHidden ? 18 : 34
        let atBottomEdge = mouseLocation.x >= screen.frame.minX
            && mouseLocation.x <= screen.frame.maxX
            && mouseLocation.y >= screen.frame.minY - 2
            && mouseLocation.y <= screen.frame.minY + edgeTriggerHeight

        // The route to Undo keeps the Dock open without intercepting clicks in the gap.
        let local = NSPoint(x: mouseLocation.x - panel.frame.minX, y: panel.frame.maxY - mouseLocation.y)
        let nearUndo = store.launchFailure == nil && store.showUndo && !viewState.undoRect.isEmpty &&
            viewState.undoRect.insetBy(dx: -8, dy: -8).union(CGRect(x: viewState.undoRect.midX, y: capsuleLocalRect.minY, width: 1, height: 1)).contains(local)
        let insideDock = !isAutoHidden && (nearUndo || visibleCapsuleScreenRect.insetBy(dx: -8, dy: -8).contains(mouseLocation))
        let isFullscreen = (mode == .autoHideOnFullscreen)
            ? isFrontmostAppFullscreen(on: screen)
            : false
        let yieldToSystemOverlay = isSystemMissionControlOrForcedDockActive(on: screen)

        let shouldHide = Self.shouldAutoHideDock(
            mode: mode,
            isFrontmostFullscreenOnTargetScreen: isFullscreen,
            isPointerAtBottomRevealEdge: atBottomEdge,
            isPointerInsideDock: insideDock,
            isAnyPopoverVisible: isAnyPopoverVisible?() ?? false,
            isDragging: viewState.isDraggingAny,
            isSystemMissionControlOrForcedDockActive: yieldToSystemOverlay
        )

        if yieldToSystemOverlay && (isAnyPopoverVisible?() ?? false) {
            onYieldToSystemOverlay?()
        }

        if shouldHide != isAutoHidden {
            applyAutoHiddenState(shouldHide)
        }
    }

    private func isSystemMissionControlOrForcedDockActive(on screen: NSScreen) -> Bool {
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let targetCGFrame = CGRect(
            x: screen.frame.minX,
            y: primaryMaxY - screen.frame.maxY,
            width: screen.frame.width,
            height: screen.frame.height
        )
        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        var dockWindows: [SystemDockWindowSummary] = []
        for entry in rawList {
            guard let owner = entry[kCGWindowOwnerName as String] as? String,
                  owner == "Dock",
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  layer >= 18,
                  let dict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict) else {
                continue
            }
            let alpha = (entry[kCGWindowAlpha as String] as? Double) ?? 1.0
            dockWindows.append(SystemDockWindowSummary(ownerName: owner, layer: layer, bounds: rect, alpha: alpha))
        }
        return Self.shouldYieldToSystemDockOrMissionControl(
            windows: dockWindows,
            targetScreenCGFrame: targetCGFrame,
            takeoverNativeDock: store.config.takeoverNativeDock
        )
    }

    private func applyAutoHiddenState(_ hidden: Bool) {
        isAutoHidden = hidden
        guard !store.isTransitioningTakeover else { return }
        let restingRect = computeTargetPanelRect()
        let hiddenRect = NSRect(
            x: restingRect.origin.x,
            y: restingRect.origin.y - restingRect.height - 14,
            width: restingRect.width,
            height: restingRect.height
        )

        if hidden {
            viewState.hoveredID = nil
            panel.ignoresMouseEvents = true
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
                panel.animator().setFrame(hiddenRect, display: true)
                panel.animator().alphaValue = 0
            }
        } else {
            if !panel.isVisible {
                panel.setFrame(hiddenRect, display: true)
                panel.alphaValue = 0
                panel.orderFrontRegardless()
            }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.24
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(restingRect, display: true)
                panel.animator().alphaValue = 1
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.recomputeVisibleCapsuleScreenRect()
                    self.updateMousePassthrough(for: NSEvent.mouseLocation)
                }
            })
        }
    }

    /// Detects native macOS fullscreen windows on `screen` (including notched MacBook Pro displays
    /// where native Fullscreen Spaces start below the 33pt notch) using official `AXFullScreen` +
    /// borderless full-frame CGWindow bounds fallback.
    func isFrontmostAppFullscreen(on screen: NSScreen) -> Bool {
        let id = Self.displayID(for: screen) ?? 0
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = fullScreenCache[id], now - cached.time < 0.35 { return cached.result }
        let result = readFullscreen(on: screen)
        fullScreenCache[id] = (now, result)
        return result
    }

    private func readFullscreen(on screen: NSScreen) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              front.bundleIdentifier != "com.apple.finder" else {
            return false
        }

        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let targetCGFrame = CGRect(
            x: screen.frame.minX,
            y: primaryMaxY - screen.frame.maxY,
            width: screen.frame.width,
            height: screen.frame.height
        )

        let frontPID = front.processIdentifier
        let axFullScreen = focusedWindowAXFullScreen(pid: frontPID)

        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return axFullScreen == true
        }

        for entry in rawList {
            guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  pid == frontPID,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let dict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict),
                  rect.width >= 200, rect.height >= 200 else {
                continue
            }
            if Self.isFullscreenWindowMatch(
                axFullScreen: axFullScreen,
                windowRect: rect,
                targetScreenCGFrame: targetCGFrame
            ) {
                return true
            }
        }
        return false
    }

    private func focusedWindowAXFullScreen(pid: pid_t) -> Bool? {
        let appEl = AXUIElementCreateApplication(pid)
        var winRef: AnyObject?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winEl = winRef else {
            return nil
        }
        var fsRef: AnyObject?
        guard AXUIElementCopyAttributeValue(winEl as! AXUIElement, "AXFullScreen" as CFString, &fsRef) == .success,
              let num = fsRef as? NSNumber else {
            return nil
        }
        return num.boolValue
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
            let screenX = frame.minX + capsuleLocalRect.minX
            let screenY = frame.maxY - capsuleLocalRect.maxY
            visibleCapsuleScreenRect = NSRect(
                x: screenX,
                y: screenY,
                width: capsuleLocalRect.width,
                height: capsuleLocalRect.height
            )
        } else {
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
        if isAutoHidden {
            if !panel.ignoresMouseEvents {
                panel.ignoresMouseEvents = true
            }
            return
        }
        let capture = Self.shouldCaptureMouse(
            point: mouseLocation,
            capsuleScreenRect: visibleCapsuleScreenRect,
            isDragging: viewState.isDraggingAny
        )
        let local = NSPoint(x: mouseLocation.x - panel.frame.minX, y: panel.frame.maxY - mouseLocation.y)
        let overUndo = store.launchFailure == nil && store.showUndo && Self.shouldCaptureMouse(point: local, capsuleScreenRect: viewState.undoRect, isDragging: false)
        let shouldIgnore = !capture && !overUndo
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
                self?.fullScreenCache.removeAll()
                self?.reposition()
            }
        }
    }

    // MARK: - Zero-Overlap Takeover / Restore Transitions

    func performZeroOverlapTakeoverTransition(enable: Bool, isAutoResume: Bool = false) {
        guard !store.isTransitioningTakeover else { return }
        store.isTransitioningTakeover = true
        isAutoHidden = false
        settleCheckTimer?.invalidate()
        settleCheckTimer = nil
        viewState.hoveredID = nil

        let initialInset = currentNativeDockBottomInset()

        let willReloadDock = enable ? true : NativeDockTakeoverManager.willRestartDockOnRestore

        let onBackendFinished: @Sendable (TakeoverOperationResult) -> Void = { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self = self else { return }

                if result.succeeded && result.usedSmoothTransition {
                    let actualTakeover = NativeDockTakeoverManager.isTakeoverActive
                    let prefUpdate: Bool? = isAutoResume ? nil : (enable ? (actualTakeover ? true : nil) : false)
                    self.store.commitTakeoverState(actualTakeover, updateLaunchPreference: prefUpdate)
                    let targetRect = self.computeTargetPanelRect(overrideTakeoverState: actualTakeover)
                    self.hasPositionedOnce = true
                    if !self.panel.isVisible {
                        self.panel.setFrame(targetRect, display: true)
                        self.panel.alphaValue = 0
                        self.panel.orderFrontRegardless()
                    }

                    NSAnimationContext.runAnimationGroup({ ctx in
                        ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.34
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

                if self.panel.isVisible && self.panel.alphaValue > 0.05 {
                    let startFrame = self.panel.frame
                    let exitOffsetY: CGFloat = enable ? -10 : 10
                    let exitFrame = NSRect(
                        x: startFrame.origin.x,
                        y: startFrame.origin.y + exitOffsetY,
                        width: startFrame.width,
                        height: startFrame.height
                    )
                    NSAnimationContext.runAnimationGroup({ ctx in
                        ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
                        ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                        self.panel.animator().alphaValue = 0
                        self.panel.animator().setFrame(exitFrame, display: true)
                    }, completionHandler: { [weak self] in
                        Task { @MainActor [weak self] in
                            self?.waitForNativeDockSettled(
                                expectHidden: enable,
                                initialInset: initialInset,
                                succeeded: result.succeeded,
                                requestedEnable: enable,
                                isAutoResume: isAutoResume
                            )
                        }
                    })
                } else {
                    self.waitForNativeDockSettled(
                        expectHidden: enable,
                        initialInset: initialInset,
                        succeeded: result.succeeded,
                        requestedEnable: enable,
                        isAutoResume: isAutoResume
                    )
                }
            }
        }

        let triggerBackend: () -> Void = {
            if enable {
                // Always lock `autohide-delay=1000` during takeover so hovering the bottom screen edge
                // in ANY visibility mode (alwaysShow / fullscreen / auto-hide) never pops macOS's native Dock over DockNest.
                NativeDockTakeoverManager.enableTakeoverAsync(
                    suppressBottomEdgePeek: true,
                    completion: onBackendFinished
                )
            } else {
                NativeDockTakeoverManager.restoreNativeDockAsync(completion: onBackendFinished)
            }
        }

        if willReloadDock && panel.isVisible && panel.alphaValue > 0.05 {
            // Pre-fade DockNest out BEFORE restarting Dock.app so the two Docks never overlap for even 1 frame.
            let startFrame = panel.frame
            let exitOffsetY: CGFloat = enable ? -10 : 10
            let exitFrame = NSRect(
                x: startFrame.origin.x,
                y: startFrame.origin.y + exitOffsetY,
                width: startFrame.width,
                height: startFrame.height
            )
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                panel.animator().alphaValue = 0
                panel.animator().setFrame(exitFrame, display: true)
            }, completionHandler: {
                Task { @MainActor in
                    triggerBackend()
                }
            })
        } else {
            triggerBackend()
        }
    }

    private func currentNativeDockBottomInset() -> CGFloat {
        let screen = resolvedTargetScreen()
        let fullFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = screen?.visibleFrame ?? fullFrame
        return visibleFrame.minY - fullFrame.minY
    }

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
        evaluateAutoHide(mouseLocation: NSEvent.mouseLocation)
        store.refreshNow()
    }

    private func waitForNativeDockSettled(
        expectHidden: Bool,
        initialInset: CGFloat,
        succeeded: Bool,
        requestedEnable: Bool,
        isAutoResume: Bool
    ) {
        let startTime = Date()
        let minWait: TimeInterval = succeeded ? 0.18 : 0.0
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
            completeRevealAfterTransition(succeeded: succeeded, requestedEnable: requestedEnable, isAutoResume: isAutoResume)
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
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                        self?.completeRevealAfterTransition(succeeded: succeeded, requestedEnable: requestedEnable, isAutoResume: isAutoResume)
                    }
                }
            }
        }
    }

    private func completeRevealAfterTransition(succeeded: Bool, requestedEnable: Bool, isAutoResume: Bool) {
        let actualTakeover = NativeDockTakeoverManager.isTakeoverActive
        let prefUpdate: Bool? = isAutoResume ? nil : (requestedEnable ? (actualTakeover ? true : nil) : false)
        store.commitTakeoverState(actualTakeover, updateLaunchPreference: prefUpdate)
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

        panel.setFrame(entryRect, display: true)
        hasPositionedOnce = true
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.26
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().setFrame(targetRect, display: true)
            panel.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }
                self.recomputeVisibleCapsuleScreenRect()
                self.updateMousePassthrough(for: NSEvent.mouseLocation)
                self.store.isTransitioningTakeover = false
                self.evaluateAutoHide(mouseLocation: NSEvent.mouseLocation)
                self.store.refreshNow()
            }
        })
    }

    private func computeTargetPanelRect(overrideTakeoverState: Bool? = nil) -> NSRect {
        let screen = resolvedTargetScreen()
        if let screen {
            activeScreenID = Self.displayID(for: screen)
        }
        let fullFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = screen?.visibleFrame ?? fullFrame

        let fit = DockCapacity(screen: fullFrame.width, desired: store.config.dockIconSize, gap: store.config.dockIconSpacing,
                               main: store.dockMainEntries.count, running: store.dockRunningApps.count)
        let panelWidth = fit.width
        let panelHeight = fit.icon + 92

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
        if !store.isTransitioningTakeover {
            additional.refresh(store: store, primary: resolvedTargetScreen(), fullscreen: isFrontmostAppFullscreen)
        }
        guard store.config.showCustomDock else {
            panel.orderOut(nil)
            return
        }
        guard !store.isTransitioningTakeover || ignoreTransitionLock else { return }
        guard !isAutoHidden else { return }

        let targetRect = computeTargetPanelRect()
        let cur = panel.frame
        let verticalShift = abs(cur.origin.y - targetRect.origin.y)
        let horizontalShift = abs(cur.origin.x - targetRect.origin.x)
        let needsResize = horizontalShift > 0.5
            || verticalShift > 0.5
            || abs(cur.width - targetRect.width) > 0.5
            || abs(cur.height - targetRect.height) > 0.5

        if needsResize {
            if hasPositionedOnce && panel.isVisible && (verticalShift > 16 || horizontalShift > 160) {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22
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
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
    }
}
