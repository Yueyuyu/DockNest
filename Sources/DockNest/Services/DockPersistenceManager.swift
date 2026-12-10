import AppKit
import Foundation

enum DockPersistenceManager {
    private static var dockPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.dock.plist")
    }

    static func pinnedAppPaths() -> Set<String> {
        Set(orderedPinnedAppPaths())
    }

    static func orderedPinnedAppPaths() -> [String] {
        guard let dict = readDockPlist(),
              let persistentApps = dict["persistent-apps"] as? [[String: Any]] else {
            return []
        }

        var paths: [String] = []
        for entry in persistentApps {
            if let path = extractAppPath(from: entry) {
                paths.append(path)
            }
        }
        return paths
    }

    @discardableResult
    static func unpinApps(atPaths targetPaths: [String], restartDock: Bool = true) -> [String] {
        let normalizedTargets = Set(targetPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        guard !normalizedTargets.isEmpty,
              var dict = readDockPlist(),
              let persistentApps = dict["persistent-apps"] as? [[String: Any]] else {
            return []
        }

        var removedPaths: [String] = []
        let filtered = persistentApps.filter { entry in
            if let path = extractAppPath(from: entry), normalizedTargets.contains(path) {
                removedPaths.append(path)
                return false
            }
            return true
        }

        guard !removedPaths.isEmpty else { return [] }
        dict["persistent-apps"] = filtered
        if writeDockPlist(dict) && restartDock {
            restartDockProcess()
        }
        return removedPaths
    }

    @discardableResult
    static func unpinByBundleID(_ targetBundleID: String, restartDock: Bool = true) -> Bool {
        guard var dict = readDockPlist(),
              let persistentApps = dict["persistent-apps"] as? [[String: Any]] else {
            return false
        }
        let before = persistentApps.count
        let filtered = persistentApps.filter { entry in
            guard let tileData = entry["tile-data"] as? [String: Any],
                  let bid = tileData["bundle-identifier"] as? String else {
                return true
            }
            return bid != targetBundleID
        }
        guard filtered.count < before else { return false }
        dict["persistent-apps"] = filtered
        let ok = writeDockPlist(dict)
        if ok && restartDock {
            restartDockProcess()
        }
        return ok
    }

    @discardableResult
    static func pinApp(atPath appPath: String, displayLabel: String? = nil, restartDock: Bool = true) -> Bool {
        let normalized = URL(fileURLWithPath: appPath).standardizedFileURL.path
        guard FileManager.default.fileExists(atPath: normalized),
              var dict = readDockPlist() else {
            return false
        }

        var persistentApps = (dict["persistent-apps"] as? [[String: Any]]) ?? []
        let label = (displayLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? displayLabel!
            : URL(fileURLWithPath: normalized).deletingPathExtension().lastPathComponent

        // If already pinned, update its label in place so renaming reflects cleanly in Dock
        if let existingIndex = persistentApps.firstIndex(where: { extractAppPath(from: $0) == normalized }) {
            var entry = persistentApps[existingIndex]
            if var tileData = entry["tile-data"] as? [String: Any] {
                tileData["file-label"] = label
                entry["tile-data"] = tileData
                persistentApps[existingIndex] = entry
                dict["persistent-apps"] = persistentApps
                let ok = writeDockPlist(dict)
                if ok && restartDock { restartDockProcess() }
                return ok
            }
            return true
        }

        let fileURLString = URL(fileURLWithPath: normalized, isDirectory: true).absoluteString
        let newTile: [String: Any] = [
            "tile-type": "file-tile",
            "tile-data": [
                "file-label": label,
                "file-type": 41,
                "file-data": [
                    "_CFURLString": fileURLString,
                    "_CFURLStringType": 15
                ]
            ]
        ]

        persistentApps.append(newTile)
        dict["persistent-apps"] = persistentApps
        let ok = writeDockPlist(dict)
        if ok && restartDock {
            restartDockProcess()
        }
        return ok
    }

    static func restartDockProcess() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task.arguments = ["Dock"]
        try? task.run()
    }

    private static func readDockPlist() -> [String: Any]? {
        guard let data = try? Data(contentsOf: dockPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return plist
    }

    private static func writeDockPlist(_ dict: [String: Any]) -> Bool {
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
            try data.write(to: dockPlistURL, options: .atomic)
            CFPreferencesAppSynchronize("com.apple.dock" as CFString)
            return true
        } catch {
            return false
        }
    }

    private static func extractAppPath(from entry: [String: Any]) -> String? {
        guard let tileData = entry["tile-data"] as? [String: Any],
              let fileData = tileData["file-data"] as? [String: Any],
              let urlString = fileData["_CFURLString"] as? String else {
            return nil
        }
        if let url = URL(string: urlString), url.isFileURL {
            return url.standardizedFileURL.path
        }
        return URL(fileURLWithPath: urlString).standardizedFileURL.path
    }
}
