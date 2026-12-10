import AppKit
import Foundation

enum FolderCoverStyle: String, Codable, CaseIterable, Identifiable {
    case grid2x2 = "grid2x2"
    case symbol = "symbol"

    var id: String { rawValue }
}

enum FolderGlassTheme: String, Codable, CaseIterable, Identifiable {
    case frost = "frost"
    case slate = "slate"
    case ocean = "ocean"
    case obsidian = "obsidian"
    case violet = "violet"
    case emerald = "emerald"

    var id: String { rawValue }

    var gradientColors: (top: NSColor, bottom: NSColor, border: NSColor, symbolColor: NSColor) {
        switch self {
        case .frost:
            return (
                NSColor(calibratedRed: 0.96, green: 0.98, blue: 1.00, alpha: 0.94),
                NSColor(calibratedRed: 0.84, green: 0.89, blue: 0.96, alpha: 0.94),
                NSColor.white.withAlphaComponent(0.88),
                NSColor(calibratedRed: 0.12, green: 0.16, blue: 0.25, alpha: 1.0)
            )
        case .slate:
            return (
                NSColor(calibratedRed: 0.24, green: 0.30, blue: 0.42, alpha: 0.94),
                NSColor(calibratedRed: 0.11, green: 0.15, blue: 0.24, alpha: 0.96),
                NSColor.white.withAlphaComponent(0.30),
                NSColor.white
            )
        case .ocean:
            return (
                NSColor(calibratedRed: 0.14, green: 0.52, blue: 0.84, alpha: 0.94),
                NSColor(calibratedRed: 0.06, green: 0.27, blue: 0.54, alpha: 0.96),
                NSColor.white.withAlphaComponent(0.36),
                NSColor.white
            )
        case .obsidian:
            return (
                NSColor(calibratedRed: 0.17, green: 0.18, blue: 0.22, alpha: 0.96),
                NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 0.98),
                NSColor.white.withAlphaComponent(0.20),
                NSColor.white
            )
        case .violet:
            return (
                NSColor(calibratedRed: 0.48, green: 0.30, blue: 0.84, alpha: 0.94),
                NSColor(calibratedRed: 0.24, green: 0.13, blue: 0.50, alpha: 0.96),
                NSColor.white.withAlphaComponent(0.34),
                NSColor.white
            )
        case .emerald:
            return (
                NSColor(calibratedRed: 0.12, green: 0.62, blue: 0.48, alpha: 0.94),
                NSColor(calibratedRed: 0.05, green: 0.34, blue: 0.27, alpha: 0.96),
                NSColor.white.withAlphaComponent(0.32),
                NSColor.white
            )
        }
    }
}

struct StoredAppEntry: Codable, Equatable, Identifiable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    var name: String
    var appPath: String
}

struct FolderGroupConfig: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var coverStyle: FolderCoverStyle
    var glassTheme: FolderGlassTheme
    var symbolName: String
    var gridColumns: Int
    var bounceOnNewBadge: Bool
    var apps: [StoredAppEntry]

    static func makeDefault(
        name: String,
        theme: FolderGlassTheme = .frost,
        symbolName: String = "bubble.left.and.bubble.right.fill",
        apps: [StoredAppEntry] = []
    ) -> FolderGroupConfig {
        FolderGroupConfig(
            id: UUID().uuidString,
            name: name,
            coverStyle: .grid2x2,
            glassTheme: theme,
            symbolName: symbolName,
            gridColumns: 3,
            bounceOnNewBadge: true,
            apps: apps
        )
    }
}

enum DockSurfaceTint: String, Codable, CaseIterable, Identifiable {
    case darkSmoke = "darkSmoke"
    case clearLight = "clearLight"
    case obsidian = "obsidian"
    case ocean = "ocean"
    case frost = "frost"
    case violet = "violet"

    var id: String { rawValue }

    var baseColor: NSColor {
        switch self {
        case .darkSmoke: return NSColor(calibratedRed: 0.09, green: 0.12, blue: 0.18, alpha: 1.0)
        case .clearLight: return NSColor(calibratedRed: 0.96, green: 0.98, blue: 1.00, alpha: 1.0)
        case .obsidian: return NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.09, alpha: 1.0)
        case .ocean: return NSColor(calibratedRed: 0.07, green: 0.24, blue: 0.44, alpha: 1.0)
        case .frost: return NSColor(calibratedRed: 0.90, green: 0.93, blue: 0.97, alpha: 1.0)
        case .violet: return NSColor(calibratedRed: 0.22, green: 0.13, blue: 0.38, alpha: 1.0)
        }
    }

    var isDark: Bool {
        switch self {
        case .clearLight, .frost: return false
        case .darkSmoke, .obsidian, .ocean, .violet: return true
        }
    }
}

struct DockNestAppConfig: Codable, Equatable {
    var hasCompletedOnboarding: Bool
    var showCustomDock: Bool
    var takeoverNativeDock: Bool
    var dockIconSize: Double
    var dockIconSpacing: Double
    var dockSurfaceTint: DockSurfaceTint
    var dockBackgroundOpacity: Double
    var pollIntervalSeconds: Double
    var language: AppLanguage
    var folders: [FolderGroupConfig]
    /// Custom unified order for folders ("folder:<id>") and pinned apps ("app:<bundleID>") on the main Dock bar.
    var dockItemOrder: [String]

    static let empty = DockNestAppConfig(
        hasCompletedOnboarding: false,
        showCustomDock: true,
        takeoverNativeDock: false,
        dockIconSize: 48,
        dockIconSpacing: 0,
        dockSurfaceTint: .darkSmoke,
        dockBackgroundOpacity: 0.58,
        pollIntervalSeconds: 1.5,
        language: .system,
        folders: [],
        dockItemOrder: []
    )
}

enum DockMainEntry: Identifiable, Equatable {
    case folder(FolderGroupConfig)
    case app(DockAppItem)

    var id: String {
        switch self {
        case .folder(let f): return "folder:\(f.id)"
        case .app(let a): return "app:\(a.bundleIdentifier)"
        }
    }
}

struct DockAppItem: Identifiable, Equatable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    let name: String
    let appPath: String
    let isPinned: Bool
    let isRunning: Bool
    let badgeText: String?
    let hasAnyUnread: Bool
}

struct LiveBadgeSnapshot: Codable, Equatable {
    var timestamp: TimeInterval
    var isAccessibilityGranted: Bool
    var byBundleID: [String: String]
    var byTitle: [String: String]
}

struct TrackedApp: Identifiable, Equatable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    var name: String
    var appPath: String
    var badgeLabel: String?
    var unreadCount: Int
    var hasUnreadDot: Bool
    var isRunning: Bool

    var hasAnyUnread: Bool {
        unreadCount > 0 || hasUnreadDot
    }

    var displayBadgeText: String? {
        if let label = badgeLabel, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, label != "0" {
            return label
        }
        if unreadCount > 0 {
            return unreadCount > 99 ? "99+" : "\(unreadCount)"
        }
        if hasUnreadDot {
            return "•"
        }
        return nil
    }
}

enum AppCategoryFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case messaging = "messaging"
    case developer = "developer"
    case ai = "ai"
    case productivity = "productivity"

    var id: String { rawValue }
}

struct InstalledAppInfo: Identifiable, Hashable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    let name: String
    let rawFileName: String
    let appPath: String
    let category: AppCategoryFilter
    let isPinnedInDock: Bool
}

enum BadgeParser {
    static func parse(_ rawLabel: String?) -> (count: Int, hasDot: Bool, cleanLabel: String?) {
        guard let raw = rawLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return (0, false, nil)
        }
        if raw == "0" {
            return (0, false, nil)
        }
        let digits = raw.filter { $0.isNumber }
        if let number = Int(digits), number > 0 {
            return (number, false, raw)
        }
        return (0, true, raw)
    }
}

enum SharedPaths {
    static var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = base.appendingPathComponent("DockNest", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var configFileURL: URL {
        appSupportDir.appendingPathComponent("config.json")
    }

    static var liveBadgesFileURL: URL {
        appSupportDir.appendingPathComponent("live_badges.json")
    }

    static var dockFoldersDir: URL {
        let dir = appSupportDir.appendingPathComponent("DockFolders", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

enum SharedNotifications {
    static let configChanged = Notification.Name("dev.docknest.configChanged")
    static let openStudio = Notification.Name("dev.docknest.openStudio")
    static let requestPermission = Notification.Name("dev.docknest.requestPermission")
    static let badgesUpdated = Notification.Name("dev.docknest.badgesUpdated")
}
