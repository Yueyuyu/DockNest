import AppKit
import SwiftUI

@MainActor
final class WindowPreviewViewState: ObservableObject {
    @Published var appName: String = ""
    @Published var appPath: String = ""
    @Published var items: [WindowPreviewItem] = []
    @Published var hoveredWindowID: CGWindowID? = nil
    @Published var isPointerInside: Bool = false
    @Published var pointerOffsetX: CGFloat = 0
}

private struct WindowPreviewPopoverView: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: WindowPreviewViewState
    var onSelect: (WindowPreviewItem) -> Void
    var onMinimize: (WindowPreviewItem) -> Void
    var onClose: (WindowPreviewItem) -> Void
    var onHoverPanel: (Bool) -> Void

    var body: some View {
        let t = store.l10n
        let systemIsDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let popTint = store.config.popoverSurfaceTint
        let isDark = popTint.resolvedIsDark(systemIsDark: systemIsDark)
        let popColor = popTint.resolvedBaseColor(systemIsDark: systemIsDark)
        let popOpacity = max(0.35, min(store.config.popoverBackgroundOpacity, 1.0))
        let primaryInk = isDark ? Color.white : Color(red: 0.08, green: 0.11, blue: 0.18)
        let secondaryInk = isDark ? Color.white.opacity(0.68) : Color(red: 0.36, green: 0.42, blue: 0.50)

        let shape = PopoverBubbleShape(
            cornerRadius: 22,
            pointerWidth: 16,
            pointerHeight: 9,
            pointerOffsetX: state.pointerOffsetX
        )

        ZStack {
            VisualEffectBackdrop(
                material: isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                alpha: CGFloat(max(0.45, min(popOpacity + 0.16, 1.0)))
            )
            Color(popColor).opacity(popOpacity)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(nsImage: AppCatalog.icon(forAppPath: state.appPath))
                        .resizable()
                        .frame(width: 16, height: 16)
                    Text(state.appName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(primaryInk)
                        .lineLimit(1)
                    Spacer()
                    Text("\(state.items.count)")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundColor(secondaryInk)
                }

                if state.items.isEmpty {
                    Text(t.noOpenWindowsLabel)
                        .font(.system(size: 11.5))
                        .foregroundColor(secondaryInk)
                        .frame(maxWidth: .infinity, minHeight: 72)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(state.items) { item in
                                windowCard(item: item, isDark: isDark, primaryInk: primaryInk, secondaryInk: secondaryInk)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 11)
            .padding(.bottom, 12 + 9)
        }
        .preferredColorScheme(isDark ? .dark : .light)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        isDark ? Color.white.opacity(0.24) : Color.white.opacity(0.92),
                        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.10)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        )
        .onHover { inside in
            state.isPointerInside = inside
            onHoverPanel(inside)
        }
    }

    private func windowCard(
        item: WindowPreviewItem,
        isDark: Bool,
        primaryInk: Color,
        secondaryInk: Color
    ) -> some View {
        let hovered = state.hoveredWindowID == item.windowID
        let cardFill: Color = hovered
            ? (isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.07))
            : (isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.03))
        let strokeColor: Color = hovered ? Color.accentColor.opacity(0.65) : Color.clear

        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                windowThumbnailBody(item: item, isDark: isDark, secondaryInk: secondaryInk)
                if hovered {
                    windowHoverActionButtons(item: item)
                        .disabled(!item.verifiedForActions)
                        .opacity(item.verifiedForActions ? 1 : 0.4)
                        .help(item.verifiedForActions ? item.title : "无法唯一确认窗口，仅可切换应用")
                }
            }

            Text(item.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(primaryInk)
                .lineLimit(1)
                .frame(width: 180, alignment: .leading)
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(strokeColor, lineWidth: 1.2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onHover { inside in
            state.hoveredWindowID = inside ? item.windowID : (state.hoveredWindowID == item.windowID ? nil : state.hoveredWindowID)
        }
        .onTapGesture {
            onSelect(item)
        }
    }

    @ViewBuilder
    private func windowThumbnailBody(item: WindowPreviewItem, isDark: Bool, secondaryInk: Color) -> some View {
        if let thumb = item.thumbnail {
            Image(nsImage: thumb)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 180, height: 104)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            let placeholderFill = isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.045)
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(placeholderFill)
                VStack(spacing: 6) {
                    Image(nsImage: AppCatalog.icon(forAppPath: item.appPath))
                        .resizable()
                        .frame(width: 34, height: 34)
                    Text(item.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(secondaryInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                }
            }
            .frame(width: 180, height: 104)
        }
    }

    private func windowHoverActionButtons(item: WindowPreviewItem) -> some View {
        HStack(spacing: 5) {
            Button(action: { onMinimize(item) }) {
                Image(systemName: "minus")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.orange.opacity(0.92)))
            }
            .buttonStyle(.liquidPlain)

            Button(action: { onClose(item) }) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.red.opacity(0.92)))
            }
            .buttonStyle(.liquidPlain)
        }
        .padding(6)
    }
}

@MainActor
final class WindowPreviewPanelController: NSObject {
    private let panel: NSPanel
    private let store: DockNestStore
    private let state = WindowPreviewViewState()
    private var hideTimer: Timer?
    private var fetchTask: Task<Void, Never>?
    private var currentBundleID: String?

    var isVisible: Bool { panel.isVisible }
    var isPointerInside: Bool { state.isPointerInside }
    var onVisibilityChanged: ((Bool) -> Void)?

    init(store: DockNestStore) {
        self.store = store
        self.panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 176),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let root = WindowPreviewPopoverView(
            store: store,
            state: state,
            onSelect: { [weak self] item in
                WindowPreviewService.focusWindow(item)
                self?.hideImmediately()
            },
            onMinimize: { [weak self] item in
                self?.perform(item, minimize: true)
            },
            onClose: { [weak self] item in
                self?.perform(item, minimize: false)
            },
            onHoverPanel: { [weak self] inside in
                if inside {
                    self?.cancelScheduledHide()
                } else {
                    self?.scheduleHide(delay: 0.22)
                }
            }
        )

        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hosting
    }

    func show(bundleIdentifier: String, appName: String, appPath: String, anchorX: CGFloat, dockTopY: CGFloat, screen: NSScreen?) {
        guard store.config.enableWindowPreview else { return }
        cancelScheduledHide()

        let baseItems = WindowPreviewService.listWindows(
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            appPath: appPath
        )
        guard !baseItems.isEmpty else {
            hideImmediately()
            return
        }

        currentBundleID = bundleIdentifier
        state.appName = appName
        state.appPath = appPath
        state.items = baseItems
        positionPanel(anchorX: anchorX, dockTopY: dockTopY, itemCount: baseItems.count, screen: screen)
        panel.orderFrontRegardless()
        onVisibilityChanged?(true)

        fetchTask?.cancel()
        fetchTask = Task { [weak self] in
            let enriched = await Task.detached(priority: .userInitiated) {
                let thumbnails = await WindowPreviewService.fetchThumbnails(for: baseItems)
                return thumbnails.map { item -> WindowPreviewItem in
                    var result = item
                    result.verifiedForActions = WindowPreviewService.canControl(item)
                    return result
                }
            }.value
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.currentBundleID == bundleIdentifier, self.panel.isVisible else { return }
                self.state.items = enriched
            }
        }
    }

    private func perform(_ item: WindowPreviewItem, minimize: Bool) {
        let requested = minimize ? WindowPreviewService.minimizeWindow(item) : WindowPreviewService.closeWindow(item)
        guard requested else {
            if let i = state.items.firstIndex(where: { $0.id == item.id }) { state.items[i].verifiedForActions = false }
            return
        }
        for delay in [0.25, 0.8, 1.6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.currentBundleID == item.bundleIdentifier,
                      self.state.items.contains(where: { $0.id == item.id && $0.pid == item.pid }),
                      WindowPreviewService.confirmedRemoved(item, minimized: minimize) else { return }
                self.state.items.removeAll { $0.id == item.id }
                if self.state.items.isEmpty { self.hideImmediately() }
            }
        }
    }

    func scheduleHide(delay: TimeInterval = 0.20) {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.state.isPointerInside else { return }
                self.hideImmediately()
            }
        }
    }

    func cancelScheduledHide() {
        hideTimer?.invalidate()
        hideTimer = nil
    }

    func hideImmediately() {
        cancelScheduledHide()
        fetchTask?.cancel()
        fetchTask = nil
        currentBundleID = nil
        state.isPointerInside = false
        panel.orderOut(nil)
        onVisibilityChanged?(false)
    }

    private func positionPanel(anchorX: CGFloat, dockTopY: CGFloat, itemCount: Int, screen: NSScreen?) {
        let targetScreen = screen
            ?? NSScreen.screens.first(where: { anchorX >= $0.frame.minX && anchorX <= $0.frame.maxX })
            ?? NSScreen.main
        let fullFrame = targetScreen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let visibleCards = max(1, min(itemCount, 4))
        let width = min(fullFrame.width - 40, CGFloat(visibleCards) * 194 + CGFloat(max(0, visibleCards - 1)) * 10 + 28)
        let height: CGFloat = 186

        var originX = anchorX - width / 2.0
        originX = max(fullFrame.minX + 16, min(originX, fullFrame.maxX - width - 16))
        state.pointerOffsetX = anchorX - (originX + width / 2.0)

        let originY = min(dockTopY + 8, fullFrame.maxY - height - 40)
        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
    }
}
