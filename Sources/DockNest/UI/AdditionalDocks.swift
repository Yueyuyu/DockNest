import AppKit
import SwiftUI

/// Secondary displays are launchers. They never request ownership of the system Dock.
@MainActor
final class AdditionalDocks {
    private var panelKeys: [UInt32: String] = [:]
    private var panels: [UInt32: CustomDockPanel] = [:]

    func closeAll() {
        for panel in panels.values { panel.orderOut(nil) }
        panels.removeAll()
        panelKeys.removeAll()
    }

    func refresh(store: DockNestStore, primary: NSScreen?, fullscreen: (NSScreen) -> Bool) {
        let profiles = store.config.workspace.screenProfiles
        guard store.config.showCustomDock, !profiles.isEmpty else { closeAll(); return }
        var keep = Set<UInt32>()
        for screen in NSScreen.screens where screen != primary {
            guard let id = CustomDockController.displayID(for: screen), let key = profiles[String(id)],
                  let profile = store.config.focusProfiles.first(where: { $0.id == key }) else { continue }
            let count = store.entries(for: profile).count
            guard count > 0 else { continue }
            let limit = max(2, Int((screen.visibleFrame.width - 48) / 48))
            let panel = panels[id] ?? makePanel()
            panels[id] = panel
            keep.insert(id)
            let binding = profile.id + ":" + String(limit)
            if panelKeys[id] != binding {
                panel.contentViewController = NSHostingController(rootView: AdditionalDockView(store: store, profileID: profile.id, limit: limit))
                panelKeys[id] = binding
            }
            let width = CGFloat(min(limit, count) * 48 + 16)
            panel.setFrame(CGRect(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.minY + 8, width: width, height: 60), display: true)
        }
        for id in Set(panels.keys).subtracting(keep) { panels.removeValue(forKey: id)?.orderOut(nil); panelKeys.removeValue(forKey: id) }
        route(store: store, point: NSEvent.mouseLocation, fullscreen: fullscreen)
    }

    func route(store: DockNestStore, point: NSPoint, fullscreen: (NSScreen) -> Bool) {
        guard !panels.isEmpty else { return }
        for screen in NSScreen.screens {
            guard let id = CustomDockController.displayID(for: screen), let panel = panels[id] else { continue }
            let mode = store.config.dockVisibilityMode
            let inside = CustomDockController.shouldCaptureMouse(point: point, capsuleScreenRect: panel.frame, isDragging: false)
            let hide = CustomDockController.shouldAutoHideDock(mode: mode,
                isFrontmostFullscreenOnTargetScreen: mode == .autoHideOnFullscreen && fullscreen(screen),
                isPointerAtBottomRevealEdge: screen.frame.contains(point) && point.y <= screen.visibleFrame.minY + 18,
                isPointerInsideDock: inside, isAnyPopoverVisible: false, isDragging: false)
            if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
            if hide && panel.isVisible { panel.orderOut(nil) }
            if !hide && !panel.isVisible { panel.orderFrontRegardless() }
        }
    }

    private func makePanel() -> CustomDockPanel {
        let panel = CustomDockPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return panel
    }
}

private struct AdditionalDockView: View {
    @ObservedObject var store: DockNestStore
    let profileID: String
    let limit: Int

    var body: some View {
        let entries = store.config.focusProfiles.first(where: { $0.id == profileID }).map { store.entries(for: $0) } ?? []
        let count = entries.count > limit ? limit - 1 : limit
        HStack(spacing: 0) {
            ForEach(Array(entries.prefix(count))) { entry in
                switch entry {
                case .folder(let folder):
                    Menu { contents(folder) } label: {
                        icon(DockTileRenderer.renderFolderIcon(folder: folder, apps: Array(store.trackedApps(for: folder.id).prefix(4))), store.dockBadgeSummary(for: folder.id))
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 48).help(folder.name)
                case .app(let app):
                    Button { store.activateApp(bundleIdentifier: app.id, appPath: app.appPath) } label: {
                        icon(AppCatalog.icon(forAppPath: app.appPath), app.badgeText)
                    }.buttonStyle(.plain).frame(width: 48).help(app.name)
                }
            }
            if entries.count > limit {
                Menu {
                    ForEach(Array(entries.dropFirst(count))) { entry in
                        switch entry {
                        case .folder(let folder): Menu(folder.name) { contents(folder) }
                        case .app(let app): Button(app.name) { store.activateApp(bundleIdentifier: app.id, appPath: app.appPath) }
                        }
                    }
                } label: { Image(systemName: "ellipsis.circle") }.frame(width: 48)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func icon(_ image: NSImage, _ badge: String?) -> some View {
        Image(nsImage: image).resizable().frame(width: 37, height: 37)
            .overlay(alignment: .topTrailing) {
                if let badge { AppUnreadBadge(badge: badge, palette: store.dockAdaptivePalette, compact: true) }
            }
    }

    @ViewBuilder private func contents(_ folder: FolderGroupConfig) -> some View {
        ForEach(store.trackedApps(for: folder.id)) { app in
            Button(app.name + (app.displayBadgeText.map { " · " + $0 } ?? "")) { store.activateApp(app) }
        }
    }
}
