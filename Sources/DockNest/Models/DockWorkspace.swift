import Foundation

struct SceneLayout: Codable, Equatable {
    var order: [String]
    var displayMode: DockDisplayMode
    var displayID: UInt32?
    var hiddenFolderIDs: [String]
    var screenProfiles: [String: String]?
}

struct DockWorkspace: Codable, Equatable {
    var layouts: [String: SceneLayout] = [:]
    var defaultDisplayLayout: SceneLayout?
    var excludedFromUnread: [String] = []
    var screenProfiles: [String: String] = [:]
    var wave = false
    var searchHotKey = true

    static func mergedOrder(_ order: [String], defaults: [String], visible: [String]) -> [String] {
        var seen = Set<String>()
        let baseline = (order + defaults + visible).filter { seen.insert($0).inserted }
        let eligible = Set(visible)
        var next = visible.makeIterator()
        return baseline.map { eligible.contains($0) ? next.next() ?? $0 : $0 }
    }
}

struct DockLayoutUndo {
    let folders: [FolderGroupConfig]
    let order: [String]
    let profiles: [FocusProfile]
    let active: String?
    let selected: String?
    let mode: DockDisplayMode
    let screen: UInt32?
    let workspace: DockWorkspace

    init(_ config: DockNestAppConfig, selected: String?) {
        folders = config.folders
        order = config.dockItemOrder
        profiles = config.focusProfiles
        active = config.activeProfileID
        self.selected = selected
        mode = config.dockDisplayMode
        screen = config.preferredDisplayID
        workspace = config.workspace
    }

    func restore(_ config: inout DockNestAppConfig) {
        config.folders = folders
        config.dockItemOrder = order
        config.focusProfiles = profiles
        config.activeProfileID = active
        config.dockDisplayMode = mode
        config.preferredDisplayID = screen
        config.workspace.layouts = workspace.layouts
        config.workspace.defaultDisplayLayout = workspace.defaultDisplayLayout
        config.workspace.screenProfiles = workspace.screenProfiles
        config.workspace.excludedFromUnread = workspace.excludedFromUnread
    }
}

/// Single layout budget for both the NSPanel and its SwiftUI content.
struct DockCapacity {
    let icon: CGFloat
    let spacing: CGFloat
    let mainCount: Int
    let runningCount: Int
    let overflow: Bool
    let width: CGFloat

    init(screen: CGFloat, desired: CGFloat, gap: CGFloat, main: Int, running: Int) {
        let count = CGFloat(main + running + 3)
        let budget = max(160, screen - 52)
        let requested = max(0, min(16, gap))
        // Finder, Studio, Trash, dividers, padding and nested stack gaps.
        let fixed: CGFloat = (running > 0 ? 56 : 34) + max(30, round(desired * 0.34) * 2)
        let available = budget - fixed
        let fitGap = floor((available - count * 26) / (count + 3))
        spacing = max(0, min(requested, fitGap))
        icon = max(26, min(desired, floor((available - spacing * (count + 3)) / count)))
        let capacity = max(1, Int(floor((available - spacing * 3) / (icon + spacing))) - 3)
        overflow = main + running > capacity
        let direct = max(0, capacity - (overflow ? 1 : 0))
        mainCount = min(main, direct)
        runningCount = min(running, direct - mainCount)
        let visible = CGFloat(mainCount + runningCount + 3 + (overflow ? 1 : 0))
        width = min(screen - 28, max(240, fixed + visible * icon + (visible + 3) * spacing + 24))
    }
}

enum WorkspaceTab: String, CaseIterable {
    case search = "搜索", unread = "未读", running = "运行中", recent = "最近", shelf = "暂存", scenes = "布局"
}
