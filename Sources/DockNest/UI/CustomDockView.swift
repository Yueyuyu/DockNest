import AppKit
import SwiftUI

@MainActor
final class CustomDockUIState: ObservableObject {
    @Published var hoveredID: String? = nil
    @Published var dragSourceIndex: Int? = nil
    @Published var dragTargetIndex: Int? = nil
    @Published var dragTranslationX: CGFloat = 0
    @Published var dragTranslationY: CGFloat = 0
    @Published var isSnappingBack: Bool = false

    var isDraggingAny: Bool {
        dragSourceIndex != nil
    }
}

/// Isolated Equatable background layer — guarantees 0 backdrop redraws & 0 WindowServer flicker during drag.
private struct DockGlassBackdropView: View, Equatable {
    let tint: DockSurfaceTint
    let alpha: Double
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            VisualEffectBackdrop(
                material: tint.isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                alpha: max(0.08, min(alpha, 1.0))
            )

            Color(tint.baseColor)
                .opacity(alpha)

            LinearGradient(
                colors: [
                    Color.white.opacity((tint.isDark ? 0.14 : 0.28) * max(0.25, alpha)),
                    Color.white.opacity(0.02 * alpha),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(tint.isDark ? 0.32 : 0.78),
                            Color.white.opacity(tint.isDark ? 0.10 : 0.28)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.1
                )
        )
        .shadow(color: Color.black.opacity(0.28), radius: 20, y: 8)
    }
}

/// Top-level container: owns layout metrics and isolated non-flickering glass backdrop.
struct CustomDockView: View {
    @ObservedObject var store: DockNestStore
    let state: CustomDockUIState
    var onFolderClick: (String) -> Void
    var onOpenStudio: () -> Void
    var onQuitDockNest: () -> Void
    var onCapsuleLocalFrameChanged: ((CGRect) -> Void)? = nil

    private var iconSpacing: CGFloat {
        max(0, min(CGFloat(store.config.dockIconSpacing), 16))
    }

    private var effectiveIconSize: CGFloat {
        let desired = CGFloat(store.config.dockIconSize)
        let screenW = (NSScreen.main ?? NSScreen.screens.first)?.frame.width ?? 1440
        let totalIcons = CGFloat(1 + store.dockMainEntries.count + store.dockRunningApps.count + 2)
        guard totalIcons > 0 else { return desired }
        let maxW = screenW - 56
        let dividerOverhead: CGFloat = store.dockRunningApps.isEmpty ? 28 : 52
        let spacingTotal = max(0, totalIcons - 1) * iconSpacing
        let hPadTotal: CGFloat = 34
        let fitted = floor((maxW - dividerOverhead - spacingTotal - hPadTotal) / totalIcons)
        return max(26, min(desired, fitted))
    }

    private var dockCornerRadius: CGFloat {
        max(18, round(effectiveIconSize * 0.44))
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            CustomDockIconsStrip(
                store: store,
                state: state,
                effectiveIconSize: effectiveIconSize,
                iconSpacing: iconSpacing,
                onFolderClick: onFolderClick,
                onOpenStudio: onOpenStudio,
                onQuitDockNest: onQuitDockNest
            )
            .padding(.horizontal, max(15, round(effectiveIconSize * 0.34)))
            .padding(.top, max(9, round(effectiveIconSize * 0.20)))
            .padding(.bottom, max(5, round(effectiveIconSize * 0.11)))
            .background(
                ZStack {
                    DockGlassBackdropView(
                        tint: store.config.dockSurfaceTint,
                        alpha: store.config.dockBackgroundOpacity,
                        cornerRadius: dockCornerRadius
                    )
                    .equatable()

                    GeometryReader { geo in
                        let frame = geo.frame(in: .named("dockPanelRoot"))
                        Color.clear
                            .onAppear { onCapsuleLocalFrameChanged?(frame) }
                            .onChange(of: frame) { newFrame in
                                onCapsuleLocalFrameChanged?(newFrame)
                            }
                    }
                    .allowsHitTesting(false)
                }
            )
            .padding(.bottom, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .coordinateSpace(name: "dockPanelRoot")
    }
}

/// Interactive icon row: observes hover & drag state independently from the glass backdrop.
private struct CustomDockIconsStrip: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: CustomDockUIState
    let effectiveIconSize: CGFloat
    let iconSpacing: CGFloat
    var onFolderClick: (String) -> Void
    var onOpenStudio: () -> Void
    var onQuitDockNest: () -> Void

    private var slotStride: CGFloat {
        effectiveIconSize + iconSpacing
    }

    var body: some View {
        let t = store.l10n

        HStack(spacing: iconSpacing) {
            // 1. Finder (cached icon, zero disk IO)
            dockIconSlot(
                id: "sys.finder",
                title: t.finderName,
                icon: AppCatalog.cachedFinderIcon,
                badgeText: nil,
                isRunning: true,
                isBouncing: false,
                isDragging: false,
                onTap: { store.openFinder() }
            )

            // 2. Zero-Ghost 120fps Physics Drag Zone
            HStack(spacing: iconSpacing) {
                ForEach(Array(store.dockMainEntries.enumerated()), id: \.element.id) { index, entry in
                    let isDragged = state.dragSourceIndex == index
                    let xOffset = computedOffsetX(for: index, isDragged: isDragged)
                    let yOffset = isDragged ? state.dragTranslationY : 0

                    mainEntryView(entry: entry, isDragging: isDragged, t: t)
                        .offset(x: xOffset, y: yOffset)
                        .zIndex(isDragged ? 300 : 1)
                        .animation(
                            isDragged
                                ? (state.isSnappingBack ? .spring(response: 0.20, dampingFraction: 0.84) : nil)
                                : .interactiveSpring(response: 0.20, dampingFraction: 0.84),
                            value: isDragged ? state.dragTranslationX : CGFloat(state.dragTargetIndex ?? -1)
                        )
                        .highPriorityGesture(makeReorderGesture(for: index))
                }
            }
            .coordinateSpace(name: "dockMainTrack")

            // 3. Running Unpinned Apps
            if !store.dockRunningApps.isEmpty {
                dockDivider

                ForEach(store.dockRunningApps) { item in
                    dockIconSlot(
                        id: "running.\(item.bundleIdentifier)",
                        title: item.name,
                        icon: AppCatalog.icon(forAppPath: item.appPath),
                        badgeText: item.badgeText,
                        isRunning: true,
                        isBouncing: false,
                        isDragging: false,
                        onTap: { store.activateApp(bundleIdentifier: item.bundleIdentifier, appPath: item.appPath) }
                    )
                    .contextMenu {
                        appContextMenu(item: item, t: t)
                    }
                }
            }

            dockDivider

            // 4. Trash (cached icon, zero disk IO)
            dockIconSlot(
                id: "sys.trash",
                title: t.trashName,
                icon: AppCatalog.cachedTrashIcon,
                badgeText: nil,
                isRunning: false,
                isBouncing: false,
                isDragging: false,
                onTap: { store.openTrash() }
            )

            // 5. Studio (cached icon, zero disk IO)
            dockIconSlot(
                id: "sys.studio",
                title: t.studioName,
                icon: AppCatalog.cachedStudioIcon,
                badgeText: nil,
                isRunning: false,
                isBouncing: false,
                isDragging: false,
                onTap: onOpenStudio
            )
            .contextMenu {
                Button(t.menuOpenStudio) { onOpenStudio() }
                Divider()
                if store.config.takeoverNativeDock {
                    Button(t.restoreNativeDockBtn) { store.setTakeoverNativeDock(false) }
                } else {
                    Button(t.enableTakeoverBtn) { store.setTakeoverNativeDock(true) }
                }
                Divider()
                Button(t.quitDockNest) { onQuitDockNest() }
            }
        }
    }

    // MARK: - Pure Math Zero-Jitter Offset & Gesture

    private func computedOffsetX(for index: Int, isDragged: Bool) -> CGFloat {
        if isDragged {
            return state.dragTranslationX
        }
        guard let src = state.dragSourceIndex, let dst = state.dragTargetIndex else {
            return 0
        }
        if dst > src && index > src && index <= dst {
            return -slotStride
        }
        if dst < src && index >= dst && index < src {
            return slotStride
        }
        return 0
    }

    private func makeReorderGesture(for sourceIndex: Int) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("dockMainTrack"))
            .onChanged { value in
                guard !state.isSnappingBack else { return }

                if state.dragSourceIndex == nil {
                    state.dragSourceIndex = sourceIndex
                    state.dragTargetIndex = sourceIndex
                    state.hoveredID = nil
                    store.isDraggingDockItem = true
                }

                guard let activeSrc = state.dragSourceIndex else { return }
                let count = store.dockMainEntries.count
                guard count > 0 else { return }

                let stride = slotStride
                let minX = -CGFloat(activeSrc) * stride - 12
                let maxX = CGFloat(count - 1 - activeSrc) * stride + 12
                let clampedX = max(minX, min(maxX, value.translation.width))
                let dampedY = max(-10, min(4, value.translation.height * 0.12)) - 5

                state.dragTranslationX = clampedX
                state.dragTranslationY = dampedY

                let stepDelta = Int(round(clampedX / stride))
                let nextTarget = max(0, min(count - 1, activeSrc + stepDelta))
                if state.dragTargetIndex != nextTarget {
                    state.dragTargetIndex = nextTarget
                }
            }
            .onEnded { _ in
                guard let src = state.dragSourceIndex, let dst = state.dragTargetIndex else {
                    resetDragStateImmediately()
                    return
                }

                let finalSnapX = CGFloat(dst - src) * slotStride
                state.isSnappingBack = true
                withAnimation(.spring(response: 0.18, dampingFraction: 0.86)) {
                    state.dragTranslationX = finalSnapX
                    state.dragTranslationY = 0
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        if src != dst {
                            store.moveDockMainEntryInMemory(from: src, to: dst)
                        }
                        state.dragSourceIndex = nil
                        state.dragTargetIndex = nil
                        state.dragTranslationX = 0
                        state.dragTranslationY = 0
                        state.isSnappingBack = false
                    }
                    store.isDraggingDockItem = false
                    store.commitDockOrder()
                }
            }
    }

    private func resetDragStateImmediately() {
        state.dragSourceIndex = nil
        state.dragTargetIndex = nil
        state.dragTranslationX = 0
        state.dragTranslationY = 0
        state.isSnappingBack = false
        store.isDraggingDockItem = false
    }

    // MARK: - Main Entry View

    @ViewBuilder
    private func mainEntryView(entry: DockMainEntry, isDragging: Bool, t: L10n) -> some View {
        switch entry {
        case .folder(let folder):
            let childApps = store.trackedApps(for: folder.id)
            let cover = DockTileRenderer.renderFolderIcon(folder: folder, apps: Array(childApps.prefix(4)))
            dockIconSlot(
                id: entry.id,
                title: folder.name,
                icon: cover,
                badgeText: store.dockBadgeSummary(for: folder.id),
                isRunning: store.folderHasRunningApp(folder.id),
                isBouncing: store.bouncingFolderID == folder.id,
                isDragging: isDragging,
                onTap: { onFolderClick(folder.id) }
            )
            .contextMenu {
                Button(t.menuToggleFolder) { onFolderClick(folder.id) }
                Button(t.menuOpenStudio) {
                    store.selectedFolderID = folder.id
                    onOpenStudio()
                }
                Button(t.menuSimulate) { store.simulateIncomingMessage(forFolderID: folder.id) }
            }

        case .app(let item):
            dockIconSlot(
                id: entry.id,
                title: item.name,
                icon: AppCatalog.icon(forAppPath: item.appPath),
                badgeText: item.badgeText,
                isRunning: item.isRunning,
                isBouncing: false,
                isDragging: isDragging,
                onTap: { store.activateApp(bundleIdentifier: item.bundleIdentifier, appPath: item.appPath) }
            )
            .contextMenu {
                appContextMenu(item: item, t: t)
            }
        }
    }

    // MARK: - Single Dock Icon Slot

    private func dockIconSlot(
        id: String,
        title: String,
        icon: NSImage,
        badgeText: String?,
        isRunning: Bool,
        isBouncing: Bool,
        isDragging: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        let hovered = !state.isDraggingAny && state.hoveredID == id

        return VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: effectiveIconSize, height: effectiveIconSize)
                    .clipShape(RoundedRectangle(cornerRadius: effectiveIconSize * 0.23, style: .continuous))
                    .shadow(
                        color: Color.black.opacity(isDragging ? 0.36 : (hovered ? 0.28 : 0.15)),
                        radius: isDragging ? 12 : (hovered ? 8 : 4),
                        y: isDragging ? 8 : (hovered ? 5 : 2)
                    )

                if let badge = badgeText {
                    Text(badge)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, badge.count > 1 ? 5 : 0)
                        .frame(minWidth: 19, minHeight: 19)
                        .background(
                            Capsule()
                                .fill(Color(red: 1.0, green: 0.23, blue: 0.19))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.95), lineWidth: 1.4))
                        )
                        .shadow(color: Color.red.opacity(0.45), radius: 3, y: 1)
                        .offset(x: 5, y: -4)
                }
            }
            .scaleEffect(isDragging ? 1.10 : (hovered ? 1.14 : 1.0))
            .offset(y: isDragging ? 0 : (hovered ? -8 : (isBouncing ? -10 : 0)))
            .animation(.spring(response: 0.20, dampingFraction: 0.74), value: hovered)
            .animation(.spring(response: 0.18, dampingFraction: 0.78), value: isDragging)
            .animation(.spring(response: 0.30, dampingFraction: 0.45), value: isBouncing)
            .overlay(alignment: .top) {
                if hovered {
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(red: 0.08, green: 0.11, blue: 0.18))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.92))
                                .shadow(color: Color.black.opacity(0.16), radius: 8, y: 3)
                                .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1))
                        )
                        .offset(y: -34)
                        .allowsHitTesting(false)
                }
            }

            Circle()
                .fill(isRunning && !isDragging ? (store.config.dockSurfaceTint.isDark ? Color.white.opacity(0.88) : Color.black.opacity(0.68)) : Color.clear)
                .frame(width: 4.5, height: 4.5)
        }
        .contentShape(Rectangle())
        .onHover { isIn in
            guard !state.isDraggingAny else { return }
            state.hoveredID = isIn ? id : (state.hoveredID == id ? nil : state.hoveredID)
        }
        .onTapGesture {
            guard !state.isDraggingAny else { return }
            onTap()
        }
    }

    @ViewBuilder
    private func appContextMenu(item: DockAppItem, t: L10n) -> some View {
        Button(t.openApp) {
            store.activateApp(bundleIdentifier: item.bundleIdentifier, appPath: item.appPath)
        }

        if !store.config.folders.isEmpty {
            Menu(t.moveIntoFolder) {
                ForEach(store.config.folders) { folder in
                    Button(folder.name) {
                        store.addApp(
                            bundleIdentifier: item.bundleIdentifier,
                            name: item.name,
                            appPath: item.appPath,
                            toFolderID: folder.id
                        )
                    }
                }
            }
        }

        if item.isRunning {
            Divider()
            Button(t.quitApp) {
                store.quitApp(bundleIdentifier: item.bundleIdentifier)
            }
        }
    }

    private var dockDivider: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(store.config.dockSurfaceTint.isDark ? Color.white.opacity(0.26) : Color.black.opacity(0.18))
            .frame(width: 1.2, height: effectiveIconSize * 0.62)
            .padding(.horizontal, 5)
            .padding(.bottom, 8)
    }
}
