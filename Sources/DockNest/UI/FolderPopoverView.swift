import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FolderPopoverMetrics: Equatable {
    let style: FolderPopoverStyle
    let columns: Int
    let rows: Int
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let pointerHeight: CGFloat
    let requiresScroll: Bool

    static func compute(
        style: FolderPopoverStyle,
        appCount: Int,
        showPermissionBanner: Bool,
        showDemoBanner: Bool,
        isEditing: Bool = false
    ) -> FolderPopoverMetrics {
        let pointerH: CGFloat = 9
        let bannerExtra: CGFloat = (showPermissionBanner ? 52 : 0)
            + (showDemoBanner ? 40 : 0)
            + (isEditing ? 30 : 0)

        if appCount <= 0 {
            return FolderPopoverMetrics(
                style: style,
                columns: 2,
                rows: 1,
                width: 262,
                height: 196 + bannerExtra + pointerH,
                cornerRadius: 26,
                pointerHeight: pointerH,
                requiresScroll: false
            )
        }

        switch style {
        case .horizontalCapsule:
            let cols = min(appCount, 6)
            let rows = Int(ceil(Double(appCount) / Double(cols)))
            let hasBanner = showPermissionBanner || showDemoBanner || isEditing
            if rows == 1 {
                // Ultra-compact single-row floating capsule: [Apps... | Compact Actions]
                let tileWidth: CGFloat = 62
                let tileSpacing: CGFloat = 4
                let tilesSpan = CGFloat(cols) * tileWidth + CGFloat(max(0, cols - 1)) * tileSpacing
                let rawWidth = 12 + tilesSpan + 8 + 22 + 10
                let minWidth: CGFloat = hasBanner ? 268 : 124
                let width = max(minWidth, min(rawWidth, 444))
                let height = 94 + bannerExtra + pointerH
                return FolderPopoverMetrics(
                    style: style,
                    columns: cols,
                    rows: 1,
                    width: width,
                    height: height,
                    cornerRadius: 24,
                    pointerHeight: pointerH,
                    requiresScroll: false
                )
            } else {
                // 7+ apps wrap neatly into 6-column scrollable rows
                let width: CGFloat = 432
                let tileRowHeight: CGFloat = 82
                let rowSpacing: CGFloat = 8
                let gridHeight = CGFloat(rows) * tileRowHeight + CGFloat(max(0, rows - 1)) * rowSpacing + 8
                let chromeHeight: CGFloat = 72 + bannerExtra + pointerH
                let naturalHeight = chromeHeight + gridHeight
                let maxPanelHeight: CGFloat = 460
                return FolderPopoverMetrics(
                    style: style,
                    columns: 6,
                    rows: rows,
                    width: width,
                    height: min(max(naturalHeight, 200 + pointerH), maxPanelHeight),
                    cornerRadius: 24,
                    pointerHeight: pointerH,
                    requiresScroll: naturalHeight > maxPanelHeight
                )
            }

        case .compactGrid:
            // Smart symmetric column adaptation:
            // 1 -> 1x1, 2 -> 2x1, 3-4 -> 2x2, 5-6 -> 3x2, 7-9 -> 3x3, 10+ -> 4xN
            let cols: Int
            let width: CGFloat
            switch appCount {
            case 1:
                cols = 1
                width = 212
            case 2...4:
                cols = 2
                width = 252
            case 5...9:
                cols = 3
                width = 342
            default:
                cols = 4
                width = 432
            }

            let rows = Int(ceil(Double(appCount) / Double(cols)))
            let tileRowHeight: CGFloat = 94
            let rowSpacing: CGFloat = 10
            let gridHeight = CGFloat(rows) * tileRowHeight + CGFloat(max(0, rows - 1)) * rowSpacing + 8
            let chromeHeight: CGFloat = 76 + bannerExtra + pointerH
            let naturalHeight = chromeHeight + gridHeight
            let maxPanelHeight: CGFloat = 500
            let finalHeight = min(max(naturalHeight, 178 + pointerH), maxPanelHeight)

            return FolderPopoverMetrics(
                style: style,
                columns: cols,
                rows: rows,
                width: width,
                height: finalHeight,
                cornerRadius: 26,
                pointerHeight: pointerH,
                requiresScroll: naturalHeight > maxPanelHeight
            )
        }
    }
}

/// Seamless Liquid Glass rounded card merged with a soft bottom anchor caret.
struct PopoverBubbleShape: InsettableShape {
    var cornerRadius: CGFloat = 26
    var pointerWidth: CGFloat = 16
    var pointerHeight: CGFloat = 9
    var pointerOffsetX: CGFloat = 0
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> PopoverBubbleShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rawRect: CGRect) -> Path {
        let rect = rawRect.insetBy(dx: insetAmount, dy: insetAmount)
        let r = min(max(4, cornerRadius - insetAmount), rect.width / 2, max(8, (rect.height - pointerHeight) / 2))
        let cardBottom = rect.maxY - pointerHeight
        let minCenter = rect.minX + r + pointerWidth / 2 + 6
        let maxCenter = rect.maxX - r - pointerWidth / 2 - 6
        let cx = min(max(rect.midX + pointerOffsetX, minCenter), maxCenter)
        let halfW = pointerWidth / 2

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.minY + r),
            radius: r,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: cardBottom - r))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: cardBottom - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: cx + halfW + 2, y: cardBottom))
        p.addQuadCurve(
            to: CGPoint(x: cx + 1.5, y: rect.maxY - 1.2),
            control: CGPoint(x: cx + halfW * 0.45, y: cardBottom + 1)
        )
        p.addQuadCurve(
            to: CGPoint(x: cx - 1.5, y: rect.maxY - 1.2),
            control: CGPoint(x: cx, y: rect.maxY + 0.6)
        )
        p.addQuadCurve(
            to: CGPoint(x: cx - halfW - 2, y: cardBottom),
            control: CGPoint(x: cx - halfW * 0.45, y: cardBottom + 1)
        )
        p.addLine(to: CGPoint(x: rect.minX + r, y: cardBottom))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: cardBottom - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.minY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }
}

@MainActor
final class FolderViewState: ObservableObject {
    @Published var isEditing: Bool = false
    @Published var hoveredAppID: String? = nil
    @Published var hoveredTipID: String? = nil
    @Published var draggingBundleID: String? = nil
    @Published var fileDropTargetBundleID: String? = nil
    @Published var isPointerInside: Bool = false
    @Published var pointerOffsetX: CGFloat = 0
}

/// Supports both Smart Compact Grid (Option B, default) and Horizontal Liquid Capsule (Option A),
/// decoupling high-frost legibility from Dock background opacity so text never bleeds through.
struct FolderPopoverView: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var viewState: FolderViewState
    var onDismiss: () -> Void
    var onOpenStudio: () -> Void
    var onLayoutMetricsChanged: (() -> Void)? = nil
    var onHoverPanelChanged: ((Bool) -> Void)? = nil

    private var currentFolder: FolderGroupConfig? {
        store.activeFolder
    }

    var body: some View {
        let t = store.l10n
        let apps = store.activeTrackedApps
        let style = currentFolder?.popoverStyle ?? .compactGrid
        let systemIsDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let palette = store.popoverAdaptivePalette(systemIsDark: systemIsDark)
        let isDark = !palette.isLight
        let popColor = palette.baseSurface.swiftUIColor
        let popOpacity = max(0.15, min(store.config.popoverBackgroundOpacity, 1.0))
        let showPermBanner = !store.isAccessibilityGranted && !store.isDemoMode
        let metrics = FolderPopoverMetrics.compute(
            style: style,
            appCount: apps.count,
            showPermissionBanner: showPermBanner,
            showDemoBanner: store.isDemoMode,
            isEditing: viewState.isEditing
        )
        let bubbleShape = PopoverBubbleShape(
            cornerRadius: metrics.cornerRadius,
            pointerWidth: 16,
            pointerHeight: metrics.pointerHeight,
            pointerOffsetX: viewState.pointerOffsetX
        )

        let primaryInk = palette.inkPrimary.swiftUIColor
        let secondaryInk = palette.inkSecondary.swiftUIColor

        ZStack {
            VisualEffectBackdrop(
                material: isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                alpha: CGFloat(max(0.35, min(popOpacity + 0.18, 1.0)))
            )

            popColor
                .opacity(popOpacity)

            LinearGradient(
                colors: [
                    Color.white.opacity(isDark ? 0.11 : 0.60),
                    Color.white.opacity(isDark ? 0.02 : 0.10),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            if style == .horizontalCapsule && !apps.isEmpty && metrics.rows == 1 {
                horizontalSingleRowContent(
                    apps: apps,
                    metrics: metrics,
                    showPermBanner: showPermBanner,
                    t: t,
                    palette: palette,
                    primaryInk: primaryInk,
                    secondaryInk: secondaryInk
                )
            } else {
                compactGridContent(
                    apps: apps,
                    metrics: metrics,
                    showPermBanner: showPermBanner,
                    t: t,
                    palette: palette,
                    primaryInk: primaryInk,
                    secondaryInk: secondaryInk
                )
            }
        }
        .preferredColorScheme(isDark ? .dark : .light)
        .frame(width: metrics.width)
        .frame(maxHeight: .infinity)
        .clipShape(bubbleShape)
        .overlay(
            bubbleShape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            isDark ? Color.white.opacity(0.24) : Color.white.opacity(0.96),
                            isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.10)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.1
                )
        )
        .onHover { inside in
            viewState.isPointerInside = inside
            onHoverPanelChanged?(inside)
        }
    }

    // MARK: - Option A: Single-Row Horizontal Capsule

    private func horizontalSingleRowContent(
        apps: [TrackedApp],
        metrics: FolderPopoverMetrics,
        showPermBanner: Bool,
        t: L10n,
        palette: AdaptiveSurfacePalette,
        primaryInk: Color,
        secondaryInk: Color
    ) -> some View {
        let isDark = !palette.isLight
        let pillFill = isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.055)

        return VStack(spacing: 8) {
            if showPermBanner {
                permissionBanner(t: t, isDark: isDark, primaryInk: primaryInk)
            }
            if store.isDemoMode {
                demoBanner(t: t, isDark: isDark, primaryInk: primaryInk)
            }
            if viewState.isEditing {
                editingHintStrip(t: t, isDark: isDark, secondaryInk: secondaryInk)
            }

            HStack(spacing: 8) {
                // Compact horizontal app strip (no left folder title)
                HStack(spacing: 4) {
                    ForEach(apps) { app in
                        AppTileView(
                            app: app,
                            palette: palette,
                            primaryInk: primaryInk,
                            compactCapsule: true,
                            isEditing: viewState.isEditing,
                            isHovering: viewState.hoveredAppID == app.bundleIdentifier,
                            isFileDropTargeted: viewState.fileDropTargetBundleID == app.bundleIdentifier,
                            onHoverChange: { hovering in
                                viewState.hoveredAppID = hovering ? app.bundleIdentifier : nil
                            },
                            onTap: {
                                store.activateApp(app)
                                onDismiss()
                            },
                            onRemove: {
                                if let folderID = currentFolder?.id {
                                    store.moveAppOutToMainDock(bundleIdentifier: app.bundleIdentifier, fromFolderID: folderID)
                                    onLayoutMetricsChanged?()
                                }
                            }
                        )
                        .frame(width: 62)
                        .contextMenu {
                            childAppContextMenu(app: app, t: t)
                        }
                        .onDrag {
                            viewState.draggingBundleID = app.bundleIdentifier
                            let folderID = currentFolder?.id ?? ""
                            return NSItemProvider(object: "docknest-popout::\(folderID)::\(app.bundleIdentifier)" as NSString)
                        }
                        .onDrop(
                            of: [UTType.fileURL, UTType.plainText],
                            delegate: PopoverAppDropDelegate(
                                targetApp: app,
                                viewState: viewState,
                                onReorder: { sourceID, targetID in
                                    if let folderID = currentFolder?.id {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                            store.reorderApp(sourceBundleID: sourceID, targetBundleID: targetID, inFolderID: folderID)
                                        }
                                    }
                                },
                                onFileDrop: { urls in
                                    store.openFiles(urls, bundleID: app.bundleIdentifier, withAppPath: app.appPath, appName: app.name)
                                    onDismiss()
                                }
                            )
                        )
                    }
                }

                // Right stacked compact utility buttons
                VStack(spacing: 6) {
                    reorderButton(t: t, pillFill: pillFill, secondaryInk: secondaryInk, tipAbove: false, size: 22)
                    studioButton(t: t, pillFill: pillFill, secondaryInk: secondaryInk, tipAbove: true, size: 22)
                }
                .zIndex(50)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.top, 8)
        .padding(.bottom, 8 + metrics.pointerHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    // MARK: - Option B: Smart Compact Grid (also used for multi-row 7+ apps in Capsule mode)

    private func compactGridContent(
        apps: [TrackedApp],
        metrics: FolderPopoverMetrics,
        showPermBanner: Bool,
        t: L10n,
        palette: AdaptiveSurfacePalette,
        primaryInk: Color,
        secondaryInk: Color
    ) -> some View {
        let isDark = !palette.isLight
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: metrics.columns)

        return VStack(spacing: 11) {
            headerBar(t: t, palette: palette, primaryInk: primaryInk, secondaryInk: secondaryInk)
                .zIndex(50)

            if showPermBanner {
                permissionBanner(t: t, isDark: isDark, primaryInk: primaryInk)
            }

            if store.isDemoMode {
                demoBanner(t: t, isDark: isDark, primaryInk: primaryInk)
            }

            if viewState.isEditing {
                editingHintStrip(t: t, isDark: isDark, secondaryInk: secondaryInk)
            }

            folderGridSection(
                apps: apps,
                columns: columns,
                compactCapsule: metrics.style == .horizontalCapsule,
                t: t,
                palette: palette,
                primaryInk: primaryInk,
                secondaryInk: secondaryInk
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .zIndex(10)
        }
        .padding(.horizontal, 15)
        .padding(.top, 14)
        .padding(.bottom, 14 + metrics.pointerHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Shared Header, Buttons & Banners

    private func headerBar(t: L10n, palette: AdaptiveSurfacePalette, primaryInk: Color, secondaryInk: Color) -> some View {
        let isDark = !palette.isLight
        let pillFill = isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.055)

        return HStack(spacing: 7) {
            Text(currentFolder?.name ?? t.appDisplayName)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundColor(primaryInk)
                .lineLimit(1)

            if let summary = store.activeDockBadgeSummary {
                Text(summary)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundColor(palette.badgeText.swiftUIColor)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(palette.badgeFill.swiftUIColor))
            }

            Spacer(minLength: 6)

            reorderButton(t: t, pillFill: pillFill, secondaryInk: secondaryInk, tipAbove: false)
            studioButton(t: t, pillFill: pillFill, secondaryInk: secondaryInk, tipAbove: false)
        }
        .padding(.horizontal, 2)
    }

    private func reorderButton(t: L10n, pillFill: Color, secondaryInk: Color, tipAbove: Bool, size: CGFloat = 26) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                viewState.isEditing.toggle()
            }
            onLayoutMetricsChanged?()
        } label: {
            Group {
                if viewState.isEditing {
                    Image(systemName: "checkmark")
                        .font(.system(size: size < 24 ? 9.5 : 10.5, weight: .semibold))
                        .foregroundColor(.accentColor)
                } else {
                    FolderReorderGlyph(ink: secondaryInk, size: size < 24 ? 11 : 13)
                }
            }
                .frame(width: size, height: size)
                .background(
                    Circle().fill(viewState.isEditing ? Color.accentColor.opacity(0.22) : pillFill)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.liquidPlain)
        .accessibilityLabel(t.reorderAppsTooltip)
        .onHover { hovering in
            viewState.hoveredTipID = hovering ? "reorder" : (viewState.hoveredTipID == "reorder" ? nil : viewState.hoveredTipID)
        }
        .overlay(alignment: tipAbove ? .topTrailing : .bottomTrailing) {
            if viewState.hoveredTipID == "reorder" {
                LiquidTooltipBubble(text: t.reorderAppsTooltip)
                    .offset(y: tipAbove ? -28 : 28)
            }
        }
        .zIndex(viewState.hoveredTipID == "reorder" ? 200 : 1)
    }

    private func studioButton(t: L10n, pillFill: Color, secondaryInk: Color, tipAbove: Bool, size: CGFloat = 26) -> some View {
        Button {
            onDismiss()
            onOpenStudio()
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: size < 24 ? 10 : 11, weight: .medium))
                .foregroundColor(secondaryInk)
                .frame(width: size, height: size)
                .background(Circle().fill(pillFill))
                .contentShape(Circle())
        }
        .buttonStyle(.liquidPlain)
        .onHover { hovering in
            viewState.hoveredTipID = hovering ? "studio" : (viewState.hoveredTipID == "studio" ? nil : viewState.hoveredTipID)
        }
        .overlay(alignment: tipAbove ? .topTrailing : .bottomTrailing) {
            if viewState.hoveredTipID == "studio" {
                LiquidTooltipBubble(text: t.menuOpenStudio)
                    .offset(y: tipAbove ? -28 : 28)
            }
        }
        .zIndex(viewState.hoveredTipID == "studio" ? 200 : 1)
    }

    private func permissionBanner(t: L10n, isDark: Bool, primaryInk: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "hand.raised.fill")
                .foregroundColor(.orange)
                .font(.system(size: 11.5))
            Text(t.accessMissing)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(primaryInk.opacity(0.92))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button(t.openSettings) {
                store.requestAccessibilityPermission()
            }
            .font(.system(size: 10.5, weight: .semibold))
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6.5)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(isDark ? 0.18 : 0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
                )
        )
    }

    private func demoBanner(t: L10n, isDark: Bool, primaryInk: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "sparkles")
                .foregroundColor(.accentColor)
                .font(.system(size: 11.5))
            Text(t.demoBanner)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(primaryInk.opacity(0.90))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button(t.exitDemo) {
                store.exitDemoMode()
                onLayoutMetricsChanged?()
            }
            .font(.system(size: 10.5, weight: .semibold))
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.accentColor.opacity(isDark ? 0.22 : 0.12))
        )
    }

    private func editingHintStrip(t: L10n, isDark: Bool, secondaryInk: Color) -> some View {
        Text(t.dragReorderHint)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundColor(secondaryInk)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
            )
    }

    private func folderGridSection(
        apps: [TrackedApp],
        columns: [GridItem],
        compactCapsule: Bool,
        t: L10n,
        palette: AdaptiveSurfacePalette,
        primaryInk: Color,
        secondaryInk: Color
    ) -> some View {
        Group {
            if apps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 24))
                        .foregroundColor(secondaryInk)
                    Text(t.emptyFolderTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(primaryInk)
                    Button(t.emptyFolderAction) {
                        onDismiss()
                        onOpenStudio()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 16)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(apps) { app in
                            AppTileView(
                                app: app,
                                palette: palette,
                                primaryInk: primaryInk,
                                compactCapsule: compactCapsule,
                                isEditing: viewState.isEditing,
                                isHovering: viewState.hoveredAppID == app.bundleIdentifier,
                                isFileDropTargeted: viewState.fileDropTargetBundleID == app.bundleIdentifier,
                                onHoverChange: { hovering in
                                    viewState.hoveredAppID = hovering ? app.bundleIdentifier : nil
                                },
                                onTap: {
                                    store.activateApp(app)
                                    onDismiss()
                                },
                                onRemove: {
                                    if let folderID = currentFolder?.id {
                                        store.moveAppOutToMainDock(bundleIdentifier: app.bundleIdentifier, fromFolderID: folderID)
                                        onLayoutMetricsChanged?()
                                    }
                                }
                            )
                            .contextMenu {
                                childAppContextMenu(app: app, t: t)
                            }
                            .onDrag {
                                viewState.draggingBundleID = app.bundleIdentifier
                                let folderID = currentFolder?.id ?? ""
                                return NSItemProvider(object: "docknest-popout::\(folderID)::\(app.bundleIdentifier)" as NSString)
                            }
                            .onDrop(
                                of: [UTType.fileURL, UTType.plainText],
                                delegate: PopoverAppDropDelegate(
                                    targetApp: app,
                                    viewState: viewState,
                                    onReorder: { sourceID, targetID in
                                        if let folderID = currentFolder?.id {
                                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                                store.reorderApp(sourceBundleID: sourceID, targetBundleID: targetID, inFolderID: folderID)
                                            }
                                        }
                                    },
                                    onFileDrop: { urls in
                                        store.openFiles(urls, bundleID: app.bundleIdentifier, withAppPath: app.appPath, appName: app.name)
                                        onDismiss()
                                    }
                                )
                            )
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func childAppContextMenu(app: TrackedApp, t: L10n) -> some View {
        Button(t.ctxNewWindow) {
            store.activateApp(app)
            onDismiss()
        }
        if let folderID = currentFolder?.id {
            Button(t.ctxMoveOutToDock) {
                store.moveAppOutToMainDock(bundleIdentifier: app.bundleIdentifier, fromFolderID: folderID)
                onLayoutMetricsChanged?()
            }
        }
        Button(t.ctxShowInFinder) {
            store.showInFinder(appPath: app.appPath)
        }
        if app.isRunning {
            Divider()
            if store.isAppHidden(bundleIdentifier: app.bundleIdentifier) {
                Button(t.ctxShowApp) { store.unhideApp(bundleIdentifier: app.bundleIdentifier) }
            } else {
                Button(t.ctxHideApp) { store.hideApp(bundleIdentifier: app.bundleIdentifier) }
            }
            Button(t.ctxQuitApp) { store.quitApp(bundleIdentifier: app.bundleIdentifier) }
            Button(t.ctxForceQuitApp) { store.forceQuitApp(bundleIdentifier: app.bundleIdentifier) }
        }
    }
}

private struct PopoverAppDropDelegate: DropDelegate {
    let targetApp: TrackedApp
    let viewState: FolderViewState
    let onReorder: (String, String) -> Void
    let onFileDrop: ([URL]) -> Void

    func dropEntered(info: DropInfo) {
        if info.hasItemsConforming(to: [UTType.fileURL]) {
            viewState.fileDropTargetBundleID = targetApp.bundleIdentifier
            return
        }
        guard let sourceID = viewState.draggingBundleID, sourceID != targetApp.bundleIdentifier else { return }
        onReorder(sourceID, targetApp.bundleIdentifier)
    }

    func dropExited(info: DropInfo) {
        if viewState.fileDropTargetBundleID == targetApp.bundleIdentifier {
            viewState.fileDropTargetBundleID = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        viewState.fileDropTargetBundleID = nil
        if info.hasItemsConforming(to: [UTType.fileURL]) {
            let providers = info.itemProviders(for: [UTType.fileURL])
            extractDroppedFileURLs(from: providers) { urls in
                guard !urls.isEmpty else { return }
                onFileDrop(urls)
            }
            return true
        }
        viewState.draggingBundleID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if info.hasItemsConforming(to: [UTType.fileURL]) {
            return DropProposal(operation: .copy)
        }
        return DropProposal(operation: .move)
    }
}

func extractDroppedFileURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    var collected: [URL] = []

    for provider in providers {
        guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { continue }
        group.enter()
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var resolved: URL?
            if let data = item as? Data {
                resolved = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                resolved = url
            } else if let str = item as? String {
                resolved = URL(string: str)
            }
            if let resolved {
                lock.lock()
                collected.append(resolved)
                lock.unlock()
            }
            group.leave()
        }
    }

    group.notify(queue: .main) {
        Task { @MainActor in
            completion(collected)
        }
    }
}

private struct AppTileView: View {
    let app: TrackedApp
    let palette: AdaptiveSurfacePalette
    let primaryInk: Color
    var compactCapsule: Bool = false
    let isEditing: Bool
    let isHovering: Bool
    var isFileDropTargeted: Bool = false
    let onHoverChange: (Bool) -> Void
    let onTap: () -> Void
    let onRemove: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isDark = !palette.isLight
        let iconSize: CGFloat = compactCapsule ? 44 : 52
        let corner: CGFloat = compactCapsule ? 11.5 : 13.5
        let basePad = compactCapsule
            ? Color.clear
            : (isDark ? Color.white.opacity(0.055) : Color.black.opacity(0.036))
        let hoverPad = isDark ? Color.white.opacity(0.13) : Color.black.opacity(0.075)
        let badgeFill = palette.badgeFill.swiftUIColor
        let runningDotColor = DockRGBColor.solveContrast(
            on: palette.baseSurface,
            base: DockRGBColor(red: 0.18, green: 0.80, blue: 0.44),
            minContrast: 3.0,
            preferDarker: palette.isLight
        ).swiftUIColor

        VStack(spacing: compactCapsule ? 4 : 6) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: AppCatalog.icon(forAppPath: app.appPath))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: iconSize, height: iconSize)
                    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                    .shadow(
                        color: app.hasAnyUnread ? badgeFill.opacity(0.28) : Color.black.opacity(isDark ? 0.34 : 0.14),
                        radius: app.hasAnyUnread ? 7 : 4,
                        y: 2.5
                    )
                    .scaleEffect(isHovering && !isEditing && !reduceMotion ? 1.07 : 1.0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isHovering)

                if isEditing {
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.red)
                            .background(Circle().fill(Color.white).padding(2))
                    }
                    .buttonStyle(.liquidPlain)
                    .offset(x: 6, y: -6)
                } else if let badge = app.displayBadgeText {
                    AppUnreadBadge(badge: badge, palette: palette)
                }
            }

            HStack(spacing: compactCapsule ? 3 : 4) {
                if app.isRunning {
                    Circle()
                        .fill(runningDotColor)
                        .frame(width: 4.5, height: 4.5)
                }
                Text(app.name)
                    .font(.system(size: compactCapsule ? 10.5 : 11.5, weight: .medium))
                    .foregroundColor(primaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, compactCapsule ? 5 : 10)
        .padding(.horizontal, compactCapsule ? 2 : 6)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isHovering && !isEditing ? hoverPad : basePad)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isFileDropTargeted
                                ? Color.accentColor
                                : (app.hasAnyUnread
                                    ? badgeFill.opacity(isDark ? 0.30 : 0.22)
                                    : (compactCapsule ? Color.clear : Color.white.opacity(isDark ? 0.06 : 0.45))),
                            lineWidth: isFileDropTargeted ? 2.0 : 0.8
                        )
                )
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            onHoverChange(hovering)
        }
        .onTapGesture {
            if !isEditing {
                onTap()
            }
        }
    }
}

struct AppUnreadBadge: View {
    let badge: String
    let palette: AdaptiveSurfacePalette
    var compact = false
    var body: some View {
        Text(badge).font(.system(size: compact ? 7 : 10.5, weight: .bold, design: .rounded))
            .foregroundColor(palette.badgeText.swiftUIColor)
            .padding(.horizontal, badge.count > 1 ? (compact ? 3 : 6) : 0)
            .frame(minWidth: compact ? 12 : 20, minHeight: compact ? 12 : 20)
            .background(Capsule().fill(palette.badgeFill.swiftUIColor)
                .overlay(Capsule().strokeBorder(palette.badgeHalo.swiftUIColor, lineWidth: compact ? 1 : 1.6)))
            .shadow(color: palette.badgeFill.swiftUIColor.opacity(0.35), radius: compact ? 1 : 3.5, y: 1)
            .offset(x: compact ? 5 : 6, y: compact ? -3 : -5)
    }
}

/// Both header sizes use the same strokes, independent of the system symbol palette.
struct FolderReorderGlyph: View {
    let ink: Color
    let size: CGFloat
    var body: some View {
        Path { path in
            for sign: CGFloat in [1, -1] {
                let x = size * (0.5 - sign * 0.235)
                let tip = size * (0.5 - sign * 0.38)
                path.move(to: CGPoint(x: x, y: size - tip))
                path.addLine(to: CGPoint(x: x, y: tip))
                path.move(to: CGPoint(x: x - size * 0.17, y: tip + sign * size * 0.19))
                path.addLine(to: CGPoint(x: x, y: tip))
                path.addLine(to: CGPoint(x: x + size * 0.17, y: tip + sign * size * 0.19))
            }
        }
        .stroke(ink, style: StrokeStyle(lineWidth: max(1, size * 0.12), lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
    }
}
