import AppKit
import CoreServices
import Foundation

enum AppCatalog {
    /// Read the on-disk identifier, even if a different bundle was previously cached at this path.
    static func matches(_ url: URL, bundleID: String, backgroundOnly: Bool = false) -> Bool {
        guard !bundleID.isEmpty, url.isFileURL, url.pathExtension.lowercased() == "app",
              !url.pathComponents.contains(".Trash"), !url.pathComponents.contains(".Trashes"),
              let info = CFBundleCopyInfoDictionaryForURL(url as CFURL) as? [String: Any] else { return false }
        return info["CFBundleIdentifier"] as? String == bundleID &&
               (!backgroundOnly || info["LSBackgroundOnly"] as? Bool == true)
    }

    /// Launch Services can finish after a short-lived background utility has already exited.
    /// Only use the on-disk identity in that case, never to override a conflicting identifier.
    static func confirmsLaunch(at target: URL, bundleID: String, reportedID: String?, terminated: Bool) -> Bool {
        if let reportedID { return reportedID == bundleID }
        return terminated && matches(target, bundleID: bundleID, backgroundOnly: true)
    }

    static func launchURL(bundleID: String, path: String, alternatives: () -> [URL]) -> URL? {
        let saved = URL(fileURLWithPath: path)
        if matches(saved, bundleID: bundleID) { return saved }
        return alternatives().first { matches($0, bundleID: bundleID) }
    }

    static let knownMessengerBundleIDs: Set<String> = [
        "com.tencent.xinWeChat",
        "com.tencent.qq",
        "com.tencent.WeWorkMac",
        "com.alibaba.DingTalkMac",
        "com.electron.lark",
        "com.bytedance.feishu",
        "ru.keepcoder.Telegram",
        "org.telegram.desktop",
        "com.tinyspeck.slackmacgap",
        "com.hnc.Discord",
        "net.whatsapp.WhatsApp",
        "jp.naver.line.mac",
        "com.kakao.KakaoTalkMac",
        "com.microsoft.teams2",
        "com.apple.MobileSMS",
        "com.apple.mail"
    ]

    private static let aiKeywords = ["chatgpt", "claude", "antigravity", "cursor", "codex", "ollama", "lm studio", "poe", "cherry", "deepseek", "doubao", "kimi"]
    private static let devKeywords = ["xcode", "vscode", "visual studio", "intellij", "webstorm", "pycharm", "goland", "datagrip", "iterm", "warp", "terminal", "docker", "orbstack", "postman", "apifox", "dbx", "github", "sourcetree", "fork"]
    private static let productivityKeywords = ["notion", "obsidian", "wps", "word", "excel", "powerpoint", "pages", "numbers", "keynote", "notes", "备忘录", "calendar", "日历", "raycast", "alfred", "figma", "linear", "xmind"]

    static func scanInstalledApps(searchRoots: [URL]? = nil) -> [InstalledAppInfo] {
        let pinnedPaths = DockPersistenceManager.pinnedAppPaths()
        let roots: [URL] = searchRoots ?? [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true)
        ]

        var seenBundleIDs = Set<String>()
        var results: [InstalledAppInfo] = []

        for url in collectAppBundleURLs(in: roots, maxDepth: 3) {
            guard let bundle = Bundle(url: url),
                  let bundleID = bundle.bundleIdentifier,
                  !bundleID.isEmpty,
                  !bundleID.hasPrefix("dev.docknest."),
                  !bundleID.hasPrefix("dev.badgefolder."),
                  !seenBundleIDs.contains(bundleID) else {
                continue
            }
            seenBundleIDs.insert(bundleID)

            let rawFileName = url.deletingPathExtension().lastPathComponent
            let displayName = localizedAppName(for: url, bundle: bundle, fallback: rawFileName)
            let category = classify(bundleID: bundleID, name: displayName, rawFileName: rawFileName, bundle: bundle)
            let normalizedPath = url.standardizedFileURL.path

            results.append(
                InstalledAppInfo(
                    bundleIdentifier: bundleID,
                    name: displayName,
                    rawFileName: rawFileName,
                    appPath: normalizedPath,
                    category: category,
                    isPinnedInDock: pinnedPaths.contains(normalizedPath)
                )
            )
        }

        return results.sorted { lhs, rhs in
            if lhs.category != rhs.category {
                let order: [AppCategoryFilter] = [.messaging, .ai, .developer, .productivity, .all]
                let lIdx = order.firstIndex(of: lhs.category) ?? 99
                let rIdx = order.firstIndex(of: rhs.category) ?? 99
                if lIdx != rIdx { return lIdx < rIdx }
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// Recursively discovers `.app` bundles under application roots (including subdirectories such as
    /// `/System/Applications/Utilities`) while stopping immediately at `.app` package boundaries.
    static func collectAppBundleURLs(in roots: [URL], maxDepth: Int = 3) -> [URL] {
        let fm = FileManager.default
        let skippedContainerExts: Set<String> = ["framework", "bundle", "xcframework", "plugin", "appex", "prefpane", "pkg"]
        var visitedDirs = Set<String>()
        var discovered: [URL] = []

        func walk(_ dir: URL, depth: Int) {
            let canonical = dir.resolvingSymlinksInPath().standardizedFileURL.path
            guard visitedDirs.insert(canonical).inserted else { return }

            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey],
                options: [.skipsHiddenFiles]
            ) else {
                return
            }

            for url in items {
                let ext = url.pathExtension.lowercased()
                if ext == "app" {
                    discovered.append(url)
                    // Never descend inside an `.app` bundle (avoids embedded helper apps / XPC services)
                    continue
                }

                guard depth < maxDepth, !skippedContainerExts.contains(ext) else { continue }
                guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]),
                      values.isDirectory == true,
                      values.isSymbolicLink != true,
                      values.isPackage != true else {
                    continue
                }

                walk(url, depth: depth + 1)
            }
        }

        for root in roots {
            walk(root, depth: 0)
        }

        return discovered
    }

    static func defaultSuggestedFolders(l10n: L10n) -> [FolderGroupConfig] {
        let installed = scanInstalledApps()
        let messengers = installed
            .filter { $0.category == .messaging }
            .prefix(8)
            .map { StoredAppEntry(bundleIdentifier: $0.bundleIdentifier, name: $0.name, appPath: $0.appPath) }

        let folder = FolderGroupConfig.makeDefault(
            name: l10n.defaultMessagingFolder,
            theme: .frost,
            symbolName: "bubble.left.and.bubble.right.fill",
            apps: Array(messengers)
        )
        return [folder]
    }

    static func localizedAppName(for url: URL, bundle: Bundle, fallback: String) -> String {
        if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
           let mdName = MDItemCopyAttribute(mdItem, kMDItemDisplayName) as? String {
            let cleaned = mdName.replacingOccurrences(of: ".app", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                return cleaned
            }
        }

        let prefersChinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
        if prefersChinese {
            for lproj in ["zh-Hans", "zh_CN", "zh-Hant"] {
                if let stringsURL = bundle.url(forResource: "InfoPlist", withExtension: "strings", subdirectory: "\(lproj).lproj"),
                   let dict = NSDictionary(contentsOf: stringsURL) as? [String: String] {
                    if let name = dict["CFBundleDisplayName"] ?? dict["CFBundleName"], !name.isEmpty {
                        return name
                    }
                }
            }
        }

        if let loc = bundle.localizedInfoDictionary {
            if let name = (loc["CFBundleDisplayName"] as? String) ?? (loc["CFBundleName"] as? String), !name.isEmpty {
                return name
            }
        }

        let fmName = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return fmName.isEmpty ? fallback : fmName
    }

    private static func classify(bundleID: String, name: String, rawFileName: String, bundle: Bundle) -> AppCategoryFilter {
        if knownMessengerBundleIDs.contains(bundleID) {
            return .messaging
        }
        let haystack = "\(bundleID) \(name) \(rawFileName)".lowercased()
        if aiKeywords.contains(where: { haystack.contains($0) }) {
            return .ai
        }
        if devKeywords.contains(where: { haystack.contains($0) }) {
            return .developer
        }
        if productivityKeywords.contains(where: { haystack.contains($0) }) {
            return .productivity
        }

        if let lsCategory = bundle.infoDictionary?["LSApplicationCategoryType"] as? String {
            if lsCategory.contains("social-networking") { return .messaging }
            if lsCategory.contains("developer-tools") { return .developer }
            if lsCategory.contains("productivity") || lsCategory.contains("business") { return .productivity }
        }
        return .all
    }

    private static var iconCache: [String: NSImage] = [:]
    private static let cacheLock = NSLock()

    static func icon(forAppPath path: String) -> NSImage {
        cacheLock.lock()
        if let cached = iconCache[path] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let resolved: NSImage
        if FileManager.default.fileExists(atPath: path) {
            let icon = NSWorkspace.shared.icon(forFile: path)
            icon.size = NSSize(width: 128, height: 128)
            resolved = icon
        } else {
            let fallback = NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil) ?? NSImage()
            fallback.size = NSSize(width: 128, height: 128)
            resolved = fallback
        }

        cacheLock.lock()
        iconCache[path] = resolved
        cacheLock.unlock()
        return resolved
    }

    static let cachedFinderIcon: NSImage = {
        let path = "/System/Library/CoreServices/Finder.app"
        if FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return NSImage(systemSymbolName: "face.smiling.fill", accessibilityDescription: nil) ?? NSImage()
    }()

    static let cachedTrashIcon: NSImage = {
        let trashIcns = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/TrashIcon.icns"
        if let img = NSImage(contentsOfFile: trashIcns) {
            return img
        }
        return NSImage(systemSymbolName: "trash.fill", accessibilityDescription: nil) ?? NSImage()
    }()

    static let cachedStudioIcon: NSImage = {
        if let appIcon = NSImage(named: NSImage.applicationIconName) {
            return appIcon
        }
        return NSApp.applicationIconImage ?? (NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: nil) ?? NSImage())
    }()
}
