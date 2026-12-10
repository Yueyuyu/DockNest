import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class FolderViewState: ObservableObject {
    @Published var isEditing: Bool = false
    @Published var hoveredAppID: String? = nil
    @Published var draggingBundleID: String? = nil
}

struct FolderPopoverView: View {
    @ObservedObject var store: DockNestStore
    @ObservedObject var viewState: FolderViewState
    var onDismiss: () -> Void
    var onOpenStudio: () -> Void

    private var currentFolder: FolderGroupConfig? {
        store.activeFolder
    }

    private var gridColumnCount: Int {
        max(3, min(currentFolder?.gridColumns ?? 3, 4))
    }

    private var panelWidth: CGFloat {
        gridColumnCount == 4 ? 436 : 356
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: gridColumnCount)
    }

    var body: some View {
        let t = store.l10n
        let apps = store.activeTrackedApps
        let tint = store.config.dockSurfaceTint
        let alpha = store.config.dockBackgroundOpacity

        ZStack {
            VisualEffectBackdrop(
                material: tint.isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow
            )
            .opacity(max(0.15, min(alpha + 0.15, 1.0)))

            Color(tint.baseColor)
                .opacity(max(0.10, alpha))

            // Crystal Liquid Glass specular sheen
            LinearGradient(
                colors: [Color.white.opacity(tint.isDark ? 0.14 : 0.28), Color.white.opacity(0.03), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(spacing: 12) {
                headerBar(t: t)

                if !store.isAccessibilityGranted && !store.isDemoMode {
                    permissionBanner(t: t)
                }

                if store.isDemoMode {
                    demoBanner(t: t)
                }

                folderGridSection(apps: apps, t: t)

                footerBar(apps: apps, t: t)
            }
            .padding(18)
        }
        .preferredColorScheme(tint.isDark ? .dark : .light)
        .frame(width: panelWidth)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(tint.isDark ? 0.30 : 0.65),
                            Color.white.opacity(tint.isDark ? 0.08 : 0.20)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
    }

    private func headerBar(t: L10n) -> some View {
        HStack(spacing: 8) {
            Text(currentFolder?.name ?? t.appDisplayName)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)

            if let summary = store.activeDockBadgeSummary {
                Text(summary)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(red: 1.0, green: 0.23, blue: 0.19)))
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    viewState.isEditing.toggle()
                }
            } label: {
                Image(systemName: viewState.isEditing ? "checkmark" : "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(viewState.isEditing ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)

            Button {
                onDismiss()
                onOpenStudio()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help(t.menuOpenStudio)
        }
    }

    private func permissionBanner(t: L10n) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill")
                .foregroundColor(.orange)
                .font(.system(size: 12))
            Text(t.accessMissing)
                .font(.system(size: 11))
                .foregroundColor(.primary.opacity(0.9))
                .lineLimit(2)
            Spacer()
            Button(t.openSettings) {
                store.requestAccessibilityPermission()
            }
            .font(.system(size: 11, weight: .semibold))
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.15))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.35), lineWidth: 1))
        )
    }

    private func demoBanner(t: L10n) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .foregroundColor(.accentColor)
                .font(.system(size: 12))
            Text(t.demoBanner)
                .font(.system(size: 11))
                .foregroundColor(.primary.opacity(0.9))
            Spacer()
            Button(t.exitDemo) {
                store.exitDemoMode()
            }
            .font(.system(size: 11, weight: .medium))
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.accentColor.opacity(0.15)))
    }

    private func folderGridSection(apps: [TrackedApp], t: L10n) -> some View {
        Group {
            if apps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 26))
                        .foregroundColor(.secondary)
                    Text(t.emptyFolderTitle)
                        .font(.system(size: 13, weight: .medium))
                    Button(t.emptyFolderAction) {
                        onDismiss()
                        onOpenStudio()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(apps) { app in
                        AppTileView(
                            app: app,
                            isEditing: viewState.isEditing,
                            isHovering: viewState.hoveredAppID == app.bundleIdentifier,
                            onHoverChange: { hovering in
                                viewState.hoveredAppID = hovering ? app.bundleIdentifier : nil
                            },
                            onTap: {
                                store.activateApp(app)
                                onDismiss()
                            },
                            onRemove: {
                                if let folderID = currentFolder?.id {
                                    store.removeApp(bundleIdentifier: app.bundleIdentifier, fromFolderID: folderID)
                                }
                            }
                        )
                        .onDrag {
                            viewState.draggingBundleID = app.bundleIdentifier
                            return NSItemProvider(object: app.bundleIdentifier as NSString)
                        }
                        .onDrop(
                            of: [UTType.plainText],
                            delegate: PopoverAppDropDelegate(
                                targetBundleID: app.bundleIdentifier,
                                viewState: viewState,
                                onReorder: { sourceID, targetID in
                                    if let folderID = currentFolder?.id {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                            store.reorderApp(sourceBundleID: sourceID, targetBundleID: targetID, inFolderID: folderID)
                                        }
                                    }
                                }
                            )
                        )
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func footerBar(apps: [TrackedApp], t: L10n) -> some View {
        let unreadApps = apps.filter { $0.hasAnyUnread }
        let summaryText: String = {
            if viewState.isEditing {
                return t.dragReorderHint
            }
            if !unreadApps.isEmpty {
                return unreadApps.prefix(3).map { "\($0.name) \($0.displayBadgeText ?? "•")" }.joined(separator: " · ")
            }
            return t.noUnread
        }()

        return HStack(spacing: 8) {
            Text(summaryText)
                .font(.system(size: 11))
                .foregroundColor(unreadApps.isEmpty ? .secondary : .primary.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            Button {
                store.simulateIncomingMessage()
            } label: {
                Image(systemName: "bell.badge")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .help(t.menuSimulate)
        }
        .padding(.top, 8)
        .overlay(Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1), alignment: .top)
    }
}

private struct PopoverAppDropDelegate: DropDelegate {
    let targetBundleID: String
    let viewState: FolderViewState
    let onReorder: (String, String) -> Void

    func dropEntered(info: DropInfo) {
        guard let sourceID = viewState.draggingBundleID, sourceID != targetBundleID else { return }
        onReorder(sourceID, targetBundleID)
    }

    func performDrop(info: DropInfo) -> Bool {
        viewState.draggingBundleID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}

private struct AppTileView: View {
    let app: TrackedApp
    let isEditing: Bool
    let isHovering: Bool
    let onHoverChange: (Bool) -> Void
    let onTap: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: AppCatalog.icon(forAppPath: app.appPath))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .shadow(
                        color: app.hasAnyUnread ? Color.red.opacity(0.28) : Color.black.opacity(0.18),
                        radius: app.hasAnyUnread ? 8 : 5,
                        y: 3
                    )
                    .scaleEffect(isHovering && !isEditing ? 1.08 : 1.0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isHovering)

                if isEditing {
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.red)
                            .background(Circle().fill(Color.white).padding(2))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 6, y: -6)
                } else if let badge = app.displayBadgeText {
                    Text(badge)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, badge.count > 1 ? 6 : 0)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(
                            Capsule()
                                .fill(Color(red: 1.0, green: 0.23, blue: 0.19))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.95), lineWidth: 1.5))
                        )
                        .shadow(color: Color.red.opacity(0.4), radius: 4, y: 1)
                        .offset(x: 6, y: -5)
                }
            }

            HStack(spacing: 4) {
                if app.isRunning {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5, height: 5)
                }
                Text(app.name)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isHovering && !isEditing ? Color.white.opacity(0.24) : Color.clear)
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
