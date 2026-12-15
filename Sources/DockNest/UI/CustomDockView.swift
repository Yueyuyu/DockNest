import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class CustomDockUIState: ObservableObject {
    @Published var hoveredID: String? = nil
    @Published var suppressHoverTooltips: Bool = false
    @Published var dragSourceIndex: Int? = nil
    @Published var dragTargetIndex: Int? = nil
    @Published var mergeTargetIndex: Int? = nil
    @Published var dragTranslationX: CGFloat = 0
    @Published var dragTranslationY: CGFloat = 0
    @Published var isSnappingBack: Bool = false
    @Published var fileDropHighlightedID: String? = nil
    @Published var isPopOutDropActive: Bool = false

    var mergeHoverWorkItem: DispatchWorkItem? = nil
    @Published var mergeHoverCandidateIndex: Int?
    @Published var merging = false
    var candidateStart = Date()
    var centers: [String: CGFloat] = [:]
    var undoRect: CGRect = .zero

    var isDraggingAny: Bool {
        dragSourceIndex != nil
    }

    func cancelPendingMerge() {
        mergeHoverWorkItem?.cancel()
        mergeHoverWorkItem = nil
        mergeHoverCandidateIndex = nil
        if mergeTargetIndex != nil {
            mergeTargetIndex = nil
        }
    }

    nonisolated static func resolvedTooltipText(
        title: String,
        isDraggingAny: Bool,
        isHovered: Bool,
        suppressHoverTooltips: Bool,
        mergeBadgeHint: String?
    ) -> String? {
        if let mergeBadgeHint {
            return mergeBadgeHint
        }
        guard !isDraggingAny, !suppressHoverTooltips, isHovered else {
            return nil
        }
        return title
    }
}

/// Isolated Equatable background layer — guarantees 0 backdrop redraws & 0 WindowServer flicker during drag.
private struct DockGlassBackdropView: View, Equatable {
    let palette: AdaptiveSurfacePalette
    let alpha: Double
    let cornerRadius: CGFloat
    let isPopOutDropActive: Bool

    var body: some View {
        let isDark = !palette.isLight
        ZStack {
            VisualEffectBackdrop(
                material: isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                alpha: max(0.08, min(alpha, 1.0))
            )

            palette.baseSurface.swiftUIColor
                .opacity(alpha)

            LinearGradient(
                colors: [
                    Color.white.opacity((isDark ? 0.14 : 0.28) * max(0.25, alpha)),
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
                    isPopOutDropActive
                        ? LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.32 : 0.78),
                                Color.white.opacity(isDark ? 0.10 : 0.28)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isPopOutDropActive ? 2.0 : 1.1
                )
        )
        .shadow(color: Color.black.opacity(0.28), radius: 20, y: 8)
    }
}

/// Top-level container: owns layout metrics and isolated non-flickering glass backdrop.
struct CustomDockView: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: CustomDockUIState
    var targetScreenWidth: () -> CGFloat = { (NSScreen.main ?? NSScreen.screens.first)?.frame.width ?? 1440 }
    var onFolderClick: (String) -> Void
    var onFolderHoverChange: ((String, Bool) -> Void)? = nil
    var onFolderFileDragEntered: ((String) -> Void)? = nil
    var onAppHoverChange: ((DockAppItem, Bool) -> Void)? = nil
    var onPopOutDropped: (() -> Void)? = nil
    var onOpenStudio: () -> Void
    var onQuitDockNest: () -> Void
    var onCapsuleLocalFrameChanged: ((CGRect) -> Void)? = nil

    private var fit: DockCapacity {
        DockCapacity(screen: targetScreenWidth(), desired: store.config.dockIconSize, gap: store.config.dockIconSpacing,
                     main: store.dockMainEntries.count, running: store.dockRunningApps.count)
    }
    private var iconSpacing: CGFloat { fit.spacing }
    private var effectiveIconSize: CGFloat { fit.icon }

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
                fit: fit,
                onFolderClick: onFolderClick,
                onFolderHoverChange: onFolderHoverChange,
                onFolderFileDragEntered: onFolderFileDragEntered,
                onAppHoverChange: onAppHoverChange,
                onOpenStudio: onOpenStudio,
                onQuitDockNest: onQuitDockNest
            )
            .padding(.horizontal, max(15, round(effectiveIconSize * 0.34)))
            .padding(.top, max(9, round(effectiveIconSize * 0.20)))
            .padding(.bottom, max(5, round(effectiveIconSize * 0.11)))
            .background(
                ZStack {
                    DockGlassBackdropView(
                        palette: store.dockAdaptivePalette,
                        alpha: store.config.dockBackgroundOpacity,
                        cornerRadius: dockCornerRadius,
                        isPopOutDropActive: state.isPopOutDropActive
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
            .onDrop(
                of: [UTType.plainText],
                delegate: DockPopOutDropDelegate(
                    store: store,
                    state: state,
                    onPopOutCompleted: {
                        onPopOutDropped?()
                    }
                )
            )
            .padding(.bottom, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .overlay(alignment: .top) {
            if let failure = store.launchFailure {
                Label(failure, systemImage: "exclamationmark.circle")
                    .font(.caption.bold()).lineLimit(1).padding(.horizontal, 11).padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
                    .allowsHitTesting(false)
            } else if store.showUndo && !state.isDraggingAny {
                Button { store.undoLayout() } label: {
                    Label(store.l10n.undoTitle, systemImage: "arrow.uturn.backward")
                        .font(.caption.bold()).padding(.horizontal, 11).padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                }.buttonStyle(.plain).padding(.top, 1)
                .background(GeometryReader { geo in
                    let frame = geo.frame(in: .named("dockPanelRoot"))
                    Color.clear.onAppear { state.undoRect = frame }.onChange(of: frame) { state.undoRect = $0 }
                })
            }
        }
        .coordinateSpace(name: "dockPanelRoot")
        .transaction { if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { $0.disablesAnimations = true } }
    }
}

/// Interactive icon row: observes hover & drag state independently from the glass backdrop.
private struct CustomDockIconsStrip: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var state: CustomDockUIState
    let effectiveIconSize: CGFloat
    let iconSpacing: CGFloat
    let fit: DockCapacity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onFolderClick: (String) -> Void
    var onFolderHoverChange: ((String, Bool) -> Void)?
    var onFolderFileDragEntered: ((String) -> Void)?
    var onAppHoverChange: ((DockAppItem, Bool) -> Void)?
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
                isDropHighlighted: state.fileDropHighlightedID == "sys.finder",
                mergeBadgeHint: nil,
                onTap: { store.openFinder() }
            )
            .onDrop(
                of: [UTType.fileURL],
                delegate: DockFileDropDelegate(
                    slotID: "sys.finder",
                    state: state,
                    onFilesDropped: { urls in
                        NSWorkspace.shared.activateFileViewerSelecting(urls)
                    }
                )
            )
            .contextMenu {
                Button(t.ctxNewWindow) { store.openFinder() }
                Divider()
                profileAndDockMenuItems(t: t)
            }

            // 2. Zero-Ghost 120fps Physics Drag Zone + iOS-style Merge Drop
            HStack(spacing: iconSpacing) {
                ForEach(Array(store.dockMainEntries.prefix(fit.mainCount).enumerated()), id: \.element.id) { index, entry in
                    let isDragged = state.dragSourceIndex == index
                    let isMergeTarget = state.mergeTargetIndex == index
                    let xOffset = computedOffsetX(for: index, isDragged: isDragged)
                    let yOffset = isDragged ? state.dragTranslationY : 0

                    mainEntryView(
                        entry: entry,
                        isDragging: isDragged,
                        isMergeTarget: isMergeTarget,
                        t: t
                    )
                    .background(GeometryReader { geo in
                        let mid = geo.frame(in: .named("dockPanelRoot")).midX
                        Color.clear.onAppear { state.centers[entry.id] = mid }
                            .onChange(of: mid) { state.centers[entry.id] = $0 }
                            .onDisappear { state.centers.removeValue(forKey: entry.id) }
                    })
                    .overlay { dropCue(index: index) }
                    .scaleEffect(isDragged && state.merging && !reduceMotion ? 0.24 : neighborScale(index))
                    .opacity(isDragged && state.merging ? 0.12 : 1)
                    .animation(.easeOut(duration: 0.16), value: state.merging)
                    .animation(.easeOut(duration: 0.12), value: state.hoveredID)
                    .offset(x: xOffset, y: yOffset)
                    .zIndex(isDragged ? 300 : (isMergeTarget ? 220 : 1))
                    .animation(
                        isDragged
                            ? (state.isSnappingBack ? .spring(response: 0.20, dampingFraction: 0.84) : nil)
                            : .interactiveSpring(response: 0.20, dampingFraction: 0.84),
                        value: isDragged ? state.dragTranslationX : CGFloat(state.mergeTargetIndex != nil ? -2 : (state.dragTargetIndex ?? -1))
                    )
                    .highPriorityGesture(makeReorderGesture(for: index))
                }
            }
            .coordinateSpace(name: "dockMainTrack")

            // 3. Running Unpinned Apps
            if fit.runningCount > 0 {
                dockDivider

                ForEach(Array(store.dockRunningApps.prefix(fit.runningCount))) { item in
                    let slotID = "running.\(item.bundleIdentifier)"
                    dockIconSlot(
                        id: slotID,
                        title: item.name,
                        icon: AppCatalog.icon(forAppPath: item.appPath),
                        badgeText: item.badgeText,
                        isRunning: true,
                        isBouncing: false,
                        isDragging: false,
                        isDropHighlighted: state.fileDropHighlightedID == slotID,
                        mergeBadgeHint: nil,
                        onHoverChanged: { isIn in
                            onAppHoverChange?(item, isIn)
                        },
                        onTap: { store.activateApp(bundleIdentifier: item.bundleIdentifier, appPath: item.appPath) }
                    )
                    .onDrop(
                        of: [UTType.fileURL],
                        delegate: DockFileDropDelegate(
                            slotID: slotID,
                            state: state,
                            onFilesDropped: { urls in
                                store.openFiles(urls, bundleID: item.bundleIdentifier, withAppPath: item.appPath, appName: item.name)
                            }
                        )
                    )
                    .contextMenu {
                        appContextMenu(item: item, t: t)
                    }
                }
            }

            dockDivider

            if fit.overflow {
                Menu {
                    ForEach(Array(store.dockMainEntries.dropFirst(fit.mainCount))) { item in
                        Button(item.title) {
                            switch item {
                            case .folder(let folder): onFolderClick(folder.id)
                            case .app(let app): store.activateApp(bundleIdentifier: app.id, appPath: app.appPath)
                            }
                        }
                    }
                    ForEach(Array(store.dockRunningApps.dropFirst(fit.runningCount))) { app in
                        Button(app.name) { store.activateApp(bundleIdentifier: app.id, appPath: app.appPath) }
                    }
                } label: { Image(systemName: "ellipsis.circle.fill").font(.title2).foregroundStyle(store.dockAdaptivePalette.inkPrimary.swiftUIColor) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: effectiveIconSize)
                .background(GeometryReader { geo in
                    let mid = geo.frame(in: .named("dockPanelRoot")).midX
                    Color.clear.onAppear { state.centers["sys.more"] = mid }
                        .onChange(of: mid) { state.centers["sys.more"] = $0 }
                        .onDisappear { state.centers.removeValue(forKey: "sys.more") }
                })
                .help(t.pick("更多", "More", "その他", "더 보기"))
            }

            // 4. Trash (supports dropping files safely to Trash + Empty Trash context menu)
            dockIconSlot(
                id: "sys.trash",
                title: t.trashName,
                icon: AppCatalog.cachedTrashIcon,
                badgeText: nil,
                isRunning: false,
                isBouncing: false,
                isDragging: false,
                isDropHighlighted: state.fileDropHighlightedID == "sys.trash",
                mergeBadgeHint: nil,
                onTap: { store.openTrash() }
            )
            .onDrop(
                of: [UTType.fileURL],
                delegate: DockFileDropDelegate(
                    slotID: "sys.trash",
                    state: state,
                    onFilesDropped: { urls in
                        store.moveFilesToTrash(urls)
                    }
                )
            )
            .contextMenu {
                Button(t.ctxOpenTrash) { store.openTrash() }
                Button(t.ctxEmptyTrash) { store.emptyTrashWithConfirmation() }
            }

            // 5. Studio (with Focus Profile switcher in right-click menu)
            dockIconSlot(
                id: "sys.studio",
                title: store.activeProfile.map { "\(t.studioName) · \($0.name)" } ?? t.studioName,
                icon: AppCatalog.cachedStudioIcon,
                badgeText: nil,
                isRunning: store.activeProfile != nil,
                isBouncing: false,
                isDragging: false,
                isDropHighlighted: false,
                mergeBadgeHint: nil,
                onTap: onOpenStudio
            )
            .contextMenu {
                profileAndDockMenuItems(t: t)
            }
        }
    }

    // MARK: - Pure Math Zero-Jitter Offset & Gesture (+ iOS-Style Merge)

    private func neighborScale(_ index: Int) -> CGFloat {
        guard store.config.workspace.wave, !reduceMotion, !state.isDraggingAny, !state.suppressHoverTooltips,
              let hover = store.dockMainEntries.firstIndex(where: { $0.id == state.hoveredID }) else { return 1 }
        return abs(index - hover) == 1 ? 1.055 : 1
    }

    @ViewBuilder private func dropCue(index: Int) -> some View {
        if state.mergeHoverCandidateIndex == index && !state.merging {
            TimelineView(.animation(minimumInterval: 1 / 30.0, paused: reduceMotion || state.mergeTargetIndex != nil)) { clock in
                let progress = state.mergeTargetIndex == index || reduceMotion ? 1 : min(1, max(0.03, clock.date.timeIntervalSince(state.candidateStart) / 0.28))
                Circle().trim(from: 0, to: progress)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: effectiveIconSize + 5, height: effectiveIconSize + 5)
            }.allowsHitTesting(false)
        } else if let source = state.dragSourceIndex, index == state.dragTargetIndex, source != index, state.mergeTargetIndex == nil {
            Capsule().fill(Color.accentColor).frame(width: 3, height: effectiveIconSize)
                .offset(x: (source < index ? 1 : -1) * slotStride / 2).allowsHitTesting(false)
        }
    }

    private func computedOffsetX(for index: Int, isDragged: Bool) -> CGFloat {
        if isDragged {
            return state.dragTranslationX
        }
        // When hovering centered over a merge target, freeze other icons in place so the drop halo stays steady
        if state.mergeHoverCandidateIndex != nil {
            return 0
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
                    state.cancelPendingMerge()
                    store.isDraggingDockItem = true
                }

                guard let activeSrc = state.dragSourceIndex else { return }
                let count = min(fit.mainCount, store.dockMainEntries.count)
                guard count > 0, activeSrc >= 0, activeSrc < count else { resetDragStateImmediately(); return }

                let stride = slotStride
                let minX = -CGFloat(activeSrc) * stride - 12
                let maxX = CGFloat(count - 1 - activeSrc) * stride + 12
                let clampedX = max(minX, min(maxX, value.translation.width))
                let dampedY = max(-10, min(4, value.translation.height * 0.12)) - 5

                state.dragTranslationX = clampedX
                state.dragTranslationY = dampedY

                let rawSlotPos = CGFloat(activeSrc) + clampedX / stride
                let nearestIdx = max(0, min(count - 1, Int(round(rawSlotPos))))
                let distFromCenter = abs(rawSlotPos - CGFloat(nearestIdx))

                // Check iOS-style merge eligibility: only when dragging a standalone `.app` centered directly onto another slot
                let sourceIsApp: Bool
                if case .app = store.dockMainEntries[activeSrc] {
                    sourceIsApp = true
                } else {
                    sourceIsApp = false
                }

                if sourceIsApp && nearestIdx != activeSrc && distFromCenter < 0.24 {
                    if state.mergeHoverCandidateIndex != nearestIdx {
                        state.cancelPendingMerge()
                        state.dragTargetIndex = nearestIdx
                        state.candidateStart = Date()
                        state.mergeHoverCandidateIndex = nearestIdx
                        let work = DispatchWorkItem {
                            guard state.dragSourceIndex == activeSrc,
                                  state.mergeHoverCandidateIndex == nearestIdx else { return }
                            withAnimation(.spring(response: 0.20, dampingFraction: 0.78)) {
                                state.mergeTargetIndex = nearestIdx
                            }
                        }
                        state.mergeHoverWorkItem = work
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
                    }
                } else {
                    if state.mergeHoverCandidateIndex != nil || state.mergeTargetIndex != nil {
                        state.cancelPendingMerge()
                    }
                    if state.dragTargetIndex != nearestIdx {
                        state.dragTargetIndex = nearestIdx
                    }
                }
            }
            .onEnded { _ in
                guard let src = state.dragSourceIndex else {
                    resetDragStateImmediately()
                    return
                }

                // Handle iOS-style merge drop (app -> folder or app -> app)
                if let mergeIdx = state.mergeTargetIndex,
                   src < store.dockMainEntries.count,
                   mergeIdx < store.dockMainEntries.count,
                   src != mergeIdx,
                   case .app(let draggedApp) = store.dockMainEntries[src] {
                    let targetEntry = store.dockMainEntries[mergeIdx]
                    state.merging = true
                    state.isSnappingBack = true
                    state.dragTranslationX = CGFloat(mergeIdx - src) * slotStride
                    state.dragTranslationY = 0
                    DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0 : 0.16)) {
                        guard state.dragSourceIndex == src, state.mergeTargetIndex == mergeIdx else { resetDragStateImmediately(); return }
                        resetDragStateImmediately()
                        switch targetEntry {
                        case .folder(let folder):
                            store.moveAppIntoFolder(
                                bundleIdentifier: draggedApp.bundleIdentifier,
                                name: draggedApp.name,
                                appPath: draggedApp.appPath,
                                folderID: folder.id
                            )
                        case .app(let targetApp):
                            let first = StoredAppEntry(
                                bundleIdentifier: targetApp.bundleIdentifier,
                                name: targetApp.name,
                                appPath: targetApp.appPath
                            )
                            let second = StoredAppEntry(
                                bundleIdentifier: draggedApp.bundleIdentifier,
                                name: draggedApp.name,
                                appPath: draggedApp.appPath
                            )
                            _ = store.createFolderMergingApps(
                                first: first,
                                second: second,
                                targetAppKey: targetEntry.id
                            )
                        }
                    }
                    return
                }

                state.cancelPendingMerge()
                guard let dst = state.dragTargetIndex else {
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
        state.merging = false
        state.cancelPendingMerge()
        state.dragSourceIndex = nil
        state.dragTargetIndex = nil
        state.dragTranslationX = 0
        state.dragTranslationY = 0
        state.isSnappingBack = false
        store.isDraggingDockItem = false
    }

    // MARK: - Main Entry View

    @ViewBuilder
    private func mainEntryView(entry: DockMainEntry, isDragging: Bool, isMergeTarget: Bool, t: L10n) -> some View {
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
                isDropHighlighted: isMergeTarget || state.fileDropHighlightedID == entry.id,
                mergeBadgeHint: isMergeTarget ? t.dropToAddFolderHint(folder.name) : nil,
                onHoverChanged: { isIn in
                    onFolderHoverChange?(folder.id, isIn)
                },
                onTap: { onFolderClick(folder.id) }
            )
            .onDrop(
                of: [UTType.fileURL],
                delegate: DockFolderAutoOpenDropDelegate(
                    slotID: entry.id,
                    folderID: folder.id,
                    state: state,
                    onAutoOpenFolder: { fid in
                        onFolderFileDragEntered?(fid)
                    }
                )
            )
            .contextMenu {
                folderContextMenu(folder: folder, t: t)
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
                isDropHighlighted: isMergeTarget || state.fileDropHighlightedID == entry.id,
                mergeBadgeHint: isMergeTarget ? t.dropToMergeNewFolderHint : nil,
                onHoverChanged: { isIn in
                    onAppHoverChange?(item, isIn)
                },
                onTap: { store.activateApp(bundleIdentifier: item.bundleIdentifier, appPath: item.appPath) }
            )
            .onDrop(
                of: [UTType.fileURL],
                delegate: DockFileDropDelegate(
                    slotID: entry.id,
                    state: state,
                    onFilesDropped: { urls in
                        store.openFiles(urls, bundleID: item.bundleIdentifier, withAppPath: item.appPath, appName: item.name)
                    }
                )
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
        isDropHighlighted: Bool,
        mergeBadgeHint: String?,
        onHoverChanged: ((Bool) -> Void)? = nil,
        onTap: @escaping () -> Void
    ) -> some View {
        let rawHovered = state.hoveredID == id
        let hovered = !state.isDraggingAny && !state.suppressHoverTooltips && rawHovered
        let tipText = CustomDockUIState.resolvedTooltipText(
            title: title,
            isDraggingAny: state.isDraggingAny,
            isHovered: rawHovered,
            suppressHoverTooltips: state.suppressHoverTooltips,
            mergeBadgeHint: mergeBadgeHint
        )

        return VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: effectiveIconSize, height: effectiveIconSize)
                    .clipShape(RoundedRectangle(cornerRadius: effectiveIconSize * 0.23, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: effectiveIconSize * 0.23, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: isDropHighlighted ? 2.4 : 0)
                    )
                    .shadow(
                        color: isDropHighlighted
                            ? Color.accentColor.opacity(0.45)
                            : Color.black.opacity(isDragging ? 0.36 : (hovered ? 0.28 : 0.15)),
                        radius: isDropHighlighted ? 12 : (isDragging ? 12 : (hovered ? 8 : 4)),
                        y: isDragging ? 8 : (hovered ? 5 : 2)
                    )

                if let badge = badgeText {
                    let dockPalette = store.dockAdaptivePalette
                    Text(badge)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(dockPalette.badgeText.swiftUIColor)
                        .padding(.horizontal, badge.count > 1 ? 6 : 0)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(
                            ZStack {
                                Capsule()
                                    .fill(dockPalette.badgeHalo.swiftUIColor.opacity(0.95))
                                Capsule()
                                    .fill(dockPalette.badgeFill.swiftUIColor)
                                    .padding(1.5)
                            }
                        )
                        .shadow(color: dockPalette.badgeFill.swiftUIColor.opacity(0.45), radius: 3, y: 1)
                        .scaleEffect(isBouncing && !reduceMotion ? 1.26 : 1)
                        .animation(.easeOut(duration: 0.14), value: isBouncing)
                        .offset(x: 5, y: -4)
                }
            }
            .scaleEffect(reduceMotion ? 1 : isDropHighlighted ? 1.15 : (isDragging ? 1.08 : (hovered ? 1.14 : 1.0)))
            .offset(y: reduceMotion || isDragging || !hovered ? 0 : -8)
            .animation(.spring(response: 0.20, dampingFraction: 0.74), value: hovered)
            .animation(.spring(response: 0.18, dampingFraction: 0.78), value: isDragging)
            .animation(.spring(response: 0.20, dampingFraction: 0.76), value: isDropHighlighted)
            .animation(.spring(response: 0.30, dampingFraction: 0.45), value: isBouncing)
            .overlay(alignment: .top) {
                if let label = tipText {
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(mergeBadgeHint != nil ? .white : Color(red: 0.08, green: 0.11, blue: 0.18))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(mergeBadgeHint != nil ? Color.accentColor.opacity(0.95) : Color.white.opacity(0.92))
                                .shadow(color: Color.black.opacity(0.18), radius: 8, y: 3)
                                .overlay(Capsule().strokeBorder(Color.white.opacity(mergeBadgeHint != nil ? 0.35 : 1), lineWidth: 1))
                        )
                        .offset(y: -34)
                        .allowsHitTesting(false)
                }
            }

            Circle()
                .fill(isRunning && !isDragging ? store.dockAdaptivePalette.runningDot.swiftUIColor : Color.clear)
                .frame(width: 4.5, height: 4.5)
        }
        .contentShape(Rectangle())
        .onHover { isIn in
            guard !state.isDraggingAny else { return }
            state.hoveredID = isIn ? id : (state.hoveredID == id ? nil : state.hoveredID)
            onHoverChanged?(isIn)
        }
        .onTapGesture {
            guard !state.isDraggingAny else { return }
            onTap()
        }
    }

    // MARK: - Rich Context Menus

    @ViewBuilder
    private func folderContextMenu(folder: FolderGroupConfig, t: L10n) -> some View {
        Button(t.ctxExpandFolder) { onFolderClick(folder.id) }
        Button(t.ctxLaunchAllInFolder) { store.launchAllApps(inFolderID: folder.id) }
        if store.folderHasRunningApp(folder.id) {
            Button(t.ctxHideAllInFolder) { store.hideAllApps(inFolderID: folder.id) }
            Button(t.ctxQuitAllInFolder) { store.quitAllApps(inFolderID: folder.id) }
        }
        Divider()
        Button(folder.bounceOnNewBadge ? t.ctxMuteBounce : t.ctxUnmuteBounce) {
            store.toggleFolderBounceMute(folderID: folder.id)
        }
        Button((store.config.workspace.excludedFromUnread.contains(folder.id) ? "" : "✓ ") + t.pick("参与未读轮切", "Include in unread cycling", "未読切替に含める", "읽지 않은 앱 순환")) {
            store.toggleUnreadParticipation(folder.id)
        }
        Button(t.menuSimulate) { store.simulateIncomingMessage(forFolderID: folder.id) }
        Divider()
        Button(t.ctxEditFolder) {
            store.selectedFolderID = folder.id
            onOpenStudio()
        }
    }

    @ViewBuilder
    private func appContextMenu(item: DockAppItem, t: L10n) -> some View {
        Button(t.ctxNewWindow) {
            store.activateApp(bundleIdentifier: item.bundleIdentifier, appPath: item.appPath)
        }

        if !store.config.folders.isEmpty {
            Menu(t.ctxAddToFolder) {
                ForEach(store.config.folders) { folder in
                    Button(folder.name) {
                        store.moveAppIntoFolder(
                            bundleIdentifier: item.bundleIdentifier,
                            name: item.name,
                            appPath: item.appPath,
                            folderID: folder.id
                        )
                    }
                }
            }
        }

        Button(t.ctxShowInFinder) {
            store.showInFinder(appPath: item.appPath)
        }

        if item.isRunning {
            Divider()
            if store.isAppHidden(bundleIdentifier: item.bundleIdentifier) {
                Button(t.ctxShowApp) { store.unhideApp(bundleIdentifier: item.bundleIdentifier) }
            } else {
                Button(t.ctxHideApp) { store.hideApp(bundleIdentifier: item.bundleIdentifier) }
            }
            Button(t.ctxQuitApp) {
                store.quitApp(bundleIdentifier: item.bundleIdentifier)
            }
            Button(t.ctxForceQuitApp) {
                store.forceQuitApp(bundleIdentifier: item.bundleIdentifier)
            }
        }
    }

    @ViewBuilder
    private func profileAndDockMenuItems(t: L10n) -> some View {
        Button(t.menuOpenStudio) { onOpenStudio() }
        ForEach(WorkspaceTab.allCases, id: \.self) { tab in
            Button(tab.label(t)) { store.onWorkspace?(tab) }
        }
        Button(t.undoTitle) { store.undoLayout() }.disabled(!store.canUndoLayout)

        if !store.config.focusProfiles.isEmpty {
            Menu(t.ctxSwitchProfile) {
                Button(store.config.activeProfileID == nil ? "✓ \(t.focusProfileAll)" : t.focusProfileAll) {
                    store.setActiveProfile(nil)
                }
                Divider()
                ForEach(store.config.focusProfiles) { profile in
                    let isSelected = store.config.activeProfileID == profile.id
                    Button(isSelected ? "✓ \(profile.name)" : profile.name) {
                        store.setActiveProfile(profile.id)
                    }
                }
            }
        }

        Divider()
        if store.config.takeoverNativeDock {
            Button(t.restoreNativeDockBtn) { store.setTakeoverNativeDock(false) }
        } else {
            Button(t.enableTakeoverBtn) { store.setTakeoverNativeDock(true) }
        }
        Divider()
        Button(t.quitDockNest) { onQuitDockNest() }
    }

    private var dockDivider: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(store.dockAdaptivePalette.divider.swiftUIColor)
            .frame(width: 1.2, height: effectiveIconSize * 0.62)
            .padding(.horizontal, 5)
            .padding(.bottom, 8)
    }
}

// MARK: - File Drop & Pop-Out Drop Delegates

private struct DockFileDropDelegate: DropDelegate {
    let slotID: String
    let state: CustomDockUIState
    let onFilesDropped: ([URL]) -> Void

    func dropEntered(info: DropInfo) {
        if info.hasItemsConforming(to: [UTType.fileURL]) {
            state.fileDropHighlightedID = slotID
        }
    }

    func dropExited(info: DropInfo) {
        if state.fileDropHighlightedID == slotID {
            state.fileDropHighlightedID = nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        state.fileDropHighlightedID = nil
        let providers = info.itemProviders(for: [UTType.fileURL])
        guard !providers.isEmpty else { return false }
        extractDroppedFileURLs(from: providers) { urls in
            guard !urls.isEmpty else { return }
            onFilesDropped(urls)
        }
        return true
    }
}

private final class FolderAutoOpenDropBox {
    var timer: Timer?
}

private struct DockFolderAutoOpenDropDelegate: DropDelegate {
    let slotID: String
    let folderID: String
    let state: CustomDockUIState
    let onAutoOpenFolder: (String) -> Void
    private let box = FolderAutoOpenDropBox()

    func dropEntered(info: DropInfo) {
        guard info.hasItemsConforming(to: [UTType.fileURL]) else { return }
        state.fileDropHighlightedID = slotID
        box.timer?.invalidate()
        box.timer = Timer.scheduledTimer(withTimeInterval: 0.30, repeats: false) { _ in
            Task { @MainActor in
                onAutoOpenFolder(folderID)
            }
        }
    }

    func dropExited(info: DropInfo) {
        box.timer?.invalidate()
        box.timer = nil
        if state.fileDropHighlightedID == slotID {
            state.fileDropHighlightedID = nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        box.timer?.invalidate()
        box.timer = nil
        state.fileDropHighlightedID = nil
        // Open folder so user can pick the exact child app if they dropped early
        onAutoOpenFolder(folderID)
        return true
    }
}

private struct DockPopOutDropDelegate: DropDelegate {
    let store: DockNestStore
    let state: CustomDockUIState
    let onPopOutCompleted: () -> Void

    func dropEntered(info: DropInfo) {
        if info.hasItemsConforming(to: [UTType.plainText]) {
            state.isPopOutDropActive = true
        }
    }

    func dropExited(info: DropInfo) {
        state.isPopOutDropActive = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        state.isPopOutDropActive = false
        let providers = info.itemProviders(for: [UTType.plainText])
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
            let str: String?
            if let data = item as? Data {
                str = String(data: data, encoding: .utf8)
            } else if let s = item as? String {
                str = s
            } else if let ns = item as? NSString {
                str = ns as String
            } else {
                str = nil
            }
            guard let payload = str, payload.hasPrefix("docknest-popout::") else { return }
            let parts = payload.components(separatedBy: "::")
            guard parts.count == 3 else { return }
            let folderID = parts[1]
            let bundleID = parts[2]
            Task { @MainActor in
                store.moveAppOutToMainDock(bundleIdentifier: bundleID, fromFolderID: folderID)
                onPopOutCompleted()
            }
        }
        return true
    }
}
