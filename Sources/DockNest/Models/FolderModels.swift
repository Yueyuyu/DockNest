import AppKit
import Foundation

enum FolderCoverStyle: String, Codable, CaseIterable, Identifiable {
    case grid2x2 = "grid2x2"
    case symbol = "symbol"

    var id: String { rawValue }
}

enum FolderPopoverStyle: String, Codable, CaseIterable, Identifiable {
    case compactGrid = "compactGrid"
    case horizontalCapsule = "horizontalCapsule"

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

struct AnyDecodableSkip: Decodable {}

struct FolderGroupConfig: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var coverStyle: FolderCoverStyle
    var glassTheme: FolderGlassTheme
    var symbolName: String
    var popoverStyle: FolderPopoverStyle
    var gridColumns: Int
    var bounceOnNewBadge: Bool
    var apps: [StoredAppEntry]

    private enum CodingKeys: String, CodingKey {
        case id, name, coverStyle, glassTheme, symbolName, popoverStyle, gridColumns, bounceOnNewBadge, apps
    }

    init(
        id: String,
        name: String,
        coverStyle: FolderCoverStyle,
        glassTheme: FolderGlassTheme,
        symbolName: String,
        popoverStyle: FolderPopoverStyle = .compactGrid,
        gridColumns: Int = 3,
        bounceOnNewBadge: Bool = true,
        apps: [StoredAppEntry] = []
    ) {
        self.id = id
        self.name = name
        self.coverStyle = coverStyle
        self.glassTheme = glassTheme
        self.symbolName = symbolName
        self.popoverStyle = popoverStyle
        self.gridColumns = max(3, min(gridColumns, 4))
        self.bounceOnNewBadge = bounceOnNewBadge
        self.apps = apps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = (try? c.decode(String.self, forKey: .id))?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = (decodedID?.isEmpty == false) ? decodedID! : UUID().uuidString
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.coverStyle = (try? c.decode(FolderCoverStyle.self, forKey: .coverStyle)) ?? .grid2x2
        self.glassTheme = (try? c.decode(FolderGlassTheme.self, forKey: .glassTheme)) ?? .frost
        let decodedSymbol = (try? c.decode(String.self, forKey: .symbolName))?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.symbolName = (decodedSymbol?.isEmpty == false) ? decodedSymbol! : "folder.fill"
        self.popoverStyle = (try? c.decode(FolderPopoverStyle.self, forKey: .popoverStyle)) ?? .compactGrid
        let rawCols = (try? c.decode(Int.self, forKey: .gridColumns)) ?? 3
        self.gridColumns = max(3, min(rawCols, 4))
        self.bounceOnNewBadge = (try? c.decode(Bool.self, forKey: .bounceOnNewBadge)) ?? true

        if c.contains(.apps), (try? c.decodeNil(forKey: .apps)) != true {
            var arr = try c.nestedUnkeyedContainer(forKey: .apps)
            var parsed: [StoredAppEntry] = []
            while !arr.isAtEnd {
                if let entry = try? arr.decode(StoredAppEntry.self) {
                    parsed.append(entry)
                } else {
                    _ = try? arr.decode(AnyDecodableSkip.self)
                }
            }
            self.apps = parsed
        } else {
            self.apps = []
        }
    }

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
            popoverStyle: .compactGrid,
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

enum PopoverSurfaceTint: String, Codable, CaseIterable, Identifiable {
    case followSystem = "followSystem"
    case clearLight = "clearLight"
    case frost = "frost"
    case darkSmoke = "darkSmoke"
    case ocean = "ocean"
    case violet = "violet"

    var id: String { rawValue }

    func resolvedIsDark(systemIsDark: Bool) -> Bool {
        switch self {
        case .followSystem: return systemIsDark
        case .clearLight, .frost: return false
        case .darkSmoke, .ocean, .violet: return true
        }
    }

    func resolvedBaseColor(systemIsDark: Bool) -> NSColor {
        switch self {
        case .followSystem:
            return systemIsDark
                ? NSColor(calibratedRed: 0.09, green: 0.12, blue: 0.18, alpha: 1.0)
                : NSColor(calibratedRed: 0.975, green: 0.985, blue: 1.00, alpha: 1.0)
        case .clearLight:
            return NSColor(calibratedRed: 0.98, green: 0.99, blue: 1.00, alpha: 1.0)
        case .frost:
            return NSColor(calibratedRed: 0.90, green: 0.93, blue: 0.97, alpha: 1.0)
        case .darkSmoke:
            return NSColor(calibratedRed: 0.09, green: 0.12, blue: 0.18, alpha: 1.0)
        case .ocean:
            return NSColor(calibratedRed: 0.07, green: 0.24, blue: 0.44, alpha: 1.0)
        case .violet:
            return NSColor(calibratedRed: 0.22, green: 0.13, blue: 0.38, alpha: 1.0)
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
    var popoverSurfaceTint: PopoverSurfaceTint
    var popoverBackgroundOpacity: Double
    var pollIntervalSeconds: Double
    var language: AppLanguage
    var folders: [FolderGroupConfig]
    /// Custom unified order for folders ("folder:<id>") and pinned apps ("app:<bundleID>") on the main Dock bar.
    var dockItemOrder: [String]

    private enum CodingKeys: String, CodingKey {
        case hasCompletedOnboarding
        case showCustomDock
        case takeoverNativeDock
        case dockIconSize
        case dockIconSpacing
        case dockSurfaceTint
        case dockBackgroundOpacity
        case popoverSurfaceTint
        case popoverBackgroundOpacity
        case pollIntervalSeconds
        case language
        case folders
        case dockItemOrder
    }

    init(
        hasCompletedOnboarding: Bool,
        showCustomDock: Bool,
        takeoverNativeDock: Bool,
        dockIconSize: Double,
        dockIconSpacing: Double,
        dockSurfaceTint: DockSurfaceTint,
        dockBackgroundOpacity: Double,
        popoverSurfaceTint: PopoverSurfaceTint = .followSystem,
        popoverBackgroundOpacity: Double = 0.88,
        pollIntervalSeconds: Double,
        language: AppLanguage,
        folders: [FolderGroupConfig],
        dockItemOrder: [String]
    ) {
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.showCustomDock = showCustomDock
        self.takeoverNativeDock = takeoverNativeDock
        self.dockIconSize = max(32, min(dockIconSize, 68))
        self.dockIconSpacing = max(0, min(round(dockIconSpacing), 16))
        self.dockSurfaceTint = dockSurfaceTint
        self.dockBackgroundOpacity = max(0.05, min(dockBackgroundOpacity, 1.0))
        self.popoverSurfaceTint = popoverSurfaceTint
        self.popoverBackgroundOpacity = max(0.15, min(popoverBackgroundOpacity, 1.0))
        self.pollIntervalSeconds = max(0.8, min(pollIntervalSeconds, 10.0))
        self.language = language
        self.folders = folders
        self.dockItemOrder = dockItemOrder
    }

    /// Resilient per-field decoding: unknown enum values (e.g. dockSurfaceTint / popoverSurfaceTint / language / glassTheme)
    /// fall back to safe field defaults without discarding saved folders.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.hasCompletedOnboarding = (try? c.decode(Bool.self, forKey: .hasCompletedOnboarding)) ?? false
        self.showCustomDock = (try? c.decode(Bool.self, forKey: .showCustomDock)) ?? true
        self.takeoverNativeDock = (try? c.decode(Bool.self, forKey: .takeoverNativeDock)) ?? false

        let rawSize = (try? c.decode(Double.self, forKey: .dockIconSize)) ?? 48
        self.dockIconSize = max(32, min(rawSize, 68))

        let rawSpacing = (try? c.decode(Double.self, forKey: .dockIconSpacing)) ?? 0
        self.dockIconSpacing = max(0, min(round(rawSpacing), 16))

        self.dockSurfaceTint = (try? c.decode(DockSurfaceTint.self, forKey: .dockSurfaceTint)) ?? .darkSmoke

        let rawOpacity = (try? c.decode(Double.self, forKey: .dockBackgroundOpacity)) ?? 0.58
        self.dockBackgroundOpacity = max(0.05, min(rawOpacity, 1.0))

        self.popoverSurfaceTint = (try? c.decode(PopoverSurfaceTint.self, forKey: .popoverSurfaceTint)) ?? .followSystem

        let rawPopOpacity = (try? c.decode(Double.self, forKey: .popoverBackgroundOpacity)) ?? 0.88
        self.popoverBackgroundOpacity = max(0.15, min(rawPopOpacity, 1.0))

        let rawPoll = (try? c.decode(Double.self, forKey: .pollIntervalSeconds)) ?? 1.5
        self.pollIntervalSeconds = max(0.8, min(rawPoll, 10.0))

        self.language = (try? c.decode(AppLanguage.self, forKey: .language)) ?? .system

        if c.contains(.folders), (try? c.decodeNil(forKey: .folders)) != true {
            var arr = try c.nestedUnkeyedContainer(forKey: .folders)
            var parsed: [FolderGroupConfig] = []
            while !arr.isAtEnd {
                if let folder = try? arr.decode(FolderGroupConfig.self) {
                    parsed.append(folder)
                } else {
                    _ = try? arr.decode(AnyDecodableSkip.self)
                }
            }
            self.folders = parsed
        } else {
            self.folders = []
        }

        if c.contains(.dockItemOrder), (try? c.decodeNil(forKey: .dockItemOrder)) != true {
            var arr = try c.nestedUnkeyedContainer(forKey: .dockItemOrder)
            var parsed: [String] = []
            while !arr.isAtEnd {
                if let item = try? arr.decode(String.self) {
                    parsed.append(item)
                } else {
                    _ = try? arr.decode(AnyDecodableSkip.self)
                }
            }
            self.dockItemOrder = parsed
        } else {
            self.dockItemOrder = []
        }
    }

    static let empty = DockNestAppConfig(
        hasCompletedOnboarding: false,
        showCustomDock: true,
        takeoverNativeDock: false,
        dockIconSize: 48,
        dockIconSpacing: 0,
        dockSurfaceTint: .darkSmoke,
        dockBackgroundOpacity: 0.58,
        popoverSurfaceTint: .followSystem,
        popoverBackgroundOpacity: 0.88,
        pollIntervalSeconds: 1.5,
        language: .system,
        folders: [],
        dockItemOrder: []
    )
}

enum ConfigLoadResult: Equatable {
    case missing
    case loaded(DockNestAppConfig, hadFieldFallbacks: Bool)
    case corrupted(originalURL: URL, reason: String)
}

enum ConfigStorage {
    static func load(from url: URL) -> ConfigLoadResult {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .missing
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .corrupted(originalURL: url, reason: error.localizedDescription)
        }

        // First confirm the file is a valid JSON object (rejects truncated JSON, non-object JSON, garbage)
        guard let rawObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .corrupted(originalURL: url, reason: "Invalid or truncated JSON object")
        }

        do {
            let decoded = try JSONDecoder().decode(DockNestAppConfig.self, from: data)
            let hadFallbacks = detectFieldFallbacks(in: rawObject)
            return .loaded(decoded, hadFieldFallbacks: hadFallbacks)
        } catch {
            return .corrupted(originalURL: url, reason: error.localizedDescription)
        }
    }

    private static func detectFieldFallbacks(in raw: [String: Any]) -> Bool {
        if let tint = raw["dockSurfaceTint"] as? String, DockSurfaceTint(rawValue: tint) == nil {
            return true
        }
        if let popTint = raw["popoverSurfaceTint"] as? String, PopoverSurfaceTint(rawValue: popTint) == nil {
            return true
        }
        if let lang = raw["language"] as? String, AppLanguage(rawValue: lang) == nil {
            return true
        }
        if let folders = raw["folders"] as? [[String: Any]] {
            for f in folders {
                if let style = f["coverStyle"] as? String, FolderCoverStyle(rawValue: style) == nil {
                    return true
                }
                if let theme = f["glassTheme"] as? String, FolderGlassTheme(rawValue: theme) == nil {
                    return true
                }
                if let pStyle = f["popoverStyle"] as? String, FolderPopoverStyle(rawValue: pStyle) == nil {
                    return true
                }
            }
        }
        return false
    }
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
