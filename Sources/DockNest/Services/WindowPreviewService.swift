import AppKit
import ApplicationServices
import Foundation
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif

struct WindowPreviewItem: Identifiable {
    let id: CGWindowID
    let windowID: CGWindowID
    let pid: pid_t
    let bundleIdentifier: String
    let appName: String
    let appPath: String
    let title: String
    let bounds: CGRect
    var thumbnail: NSImage?
    var verifiedForActions = false
}

enum WindowPreviewService {
    static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecordingPermission() {
        let granted = CGRequestScreenCaptureAccess()
        if !granted,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Enumerates standard user windows belonging to `bundleIdentifier`.
    static func listWindows(bundleIdentifier: String, appName: String, appPath: String) -> [WindowPreviewItem] {
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).map(\.processIdentifier))
        guard !pids.isEmpty else { return [] }

        guard let rawList = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var items: [WindowPreviewItem] = []
        for entry in rawList {
            guard let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t,
                  pids.contains(ownerPID),
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let wid = entry[kCGWindowNumber as String] as? CGWindowID,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 90, bounds.height >= 70 else {
                continue
            }

            let rawTitle = (entry[kCGWindowName as String] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let isOnScreen = (entry[kCGWindowIsOnscreen as String] as? Bool) ?? false
            // Skip unnamed offscreen utility shells unless it's the only window
            if rawTitle.isEmpty && !isOnScreen { continue }

            items.append(
                WindowPreviewItem(
                    id: wid,
                    windowID: wid,
                    pid: ownerPID,
                    bundleIdentifier: bundleIdentifier,
                    appName: appName,
                    appPath: appPath,
                    title: rawTitle.isEmpty ? appName : rawTitle,
                    bounds: bounds,
                    thumbnail: nil
                )
            )
            if items.count >= 8 { break }
        }
        return items
    }

    /// Enriches windows with crisp ScreenCaptureKit thumbnails on macOS 14+ when Screen Recording is granted.
    static func fetchThumbnails(for items: [WindowPreviewItem]) async -> [WindowPreviewItem] {
        guard !items.isEmpty, hasScreenRecordingPermission else { return items }
        #if canImport(ScreenCaptureKit)
        if #available(macOS 14.0, *) {
            do {
                let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                let byID = Dictionary(uniqueKeysWithValues: shareable.windows.map { ($0.windowID, $0) })
                var enriched = items
                for idx in enriched.indices {
                    guard let scWin = byID[enriched[idx].windowID] else { continue }
                    let filter = SCContentFilter(desktopIndependentWindow: scWin)
                    let cfg = SCStreamConfiguration()
                    let aspect = max(0.4, min(2.4, enriched[idx].bounds.width / max(1, enriched[idx].bounds.height)))
                    cfg.width = 380
                    cfg.height = max(140, Int(380.0 / aspect))
                    cfg.showsCursor = false
                    if let cgImg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) {
                        enriched[idx].thumbnail = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                    }
                }
                return enriched
            } catch {
                return items
            }
        }
        #endif
        return items
    }

    static func focusWindow(_ item: WindowPreviewItem) {
        if let app = NSRunningApplication(processIdentifier: item.pid) {
            app.unhide()
            app.activate(options: [.activateIgnoringOtherApps])
        }
        if let axWin = matchingAXWindow(for: item) {
            AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
        }
    }

    static func minimizeWindow(_ item: WindowPreviewItem) -> Bool {
        guard let win = matchingAXWindow(for: item) else { return false }
        return AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
    }

    static func closeWindow(_ item: WindowPreviewItem) -> Bool {
        guard let win = matchingAXWindow(for: item) else { return false }
        var button: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win, kAXCloseButtonAttribute as CFString, &button) == .success,
              let button, CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        return AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
    }

    static func sameFrame(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 2 && abs(lhs.minY - rhs.minY) <= 2 &&
        abs(lhs.width - rhs.width) <= 2 && abs(lhs.height - rhs.height) <= 2
    }

    static func uniqueIndex(title: String, bounds: CGRect, windows: [(String, CGRect)]) -> Int? {
        guard !title.isEmpty else { return nil }
        let matched = windows.indices.filter { title == windows[$0].0 && sameFrame(bounds, windows[$0].1) }
        return matched.count == 1 ? matched[0] : nil
    }

    static func confirmedRemoved(_ item: WindowPreviewItem, minimized: Bool) -> Bool {
        guard let records = CGWindowListCopyWindowInfo(.optionIncludingWindow, item.windowID) as? [[String: Any]] else { return false }
        if records.isEmpty { return true }
        guard minimized, let win = matchingAXWindow(for: item) else { return false }
        var flag: CFTypeRef?
        return AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &flag) == .success && flag as? Bool == true
    }

    static func canControl(_ item: WindowPreviewItem) -> Bool { matchingAXWindow(for: item) != nil }

    private static func matchingAXWindow(for item: WindowPreviewItem) -> AXUIElement? {
        guard AXIsProcessTrusted(), NSRunningApplication(processIdentifier: item.pid)?.bundleIdentifier == item.bundleIdentifier,
              let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, item.windowID) as? [[String: Any]],
              rows.count == 1, let row = rows.first,
              row[kCGWindowNumber as String] as? CGWindowID == item.windowID,
              row[kCGWindowOwnerPID as String] as? pid_t == item.pid,
              let dict = row[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: dict), sameFrame(bounds, item.bounds),
              let name = (row[kCGWindowName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, name == item.title else { return nil }
        let app = AXUIElementCreateApplication(item.pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &ref) == .success,
              let windows = ref as? [AXUIElement] else { return nil }
        var candidates: [(String, CGRect)] = []
        var elements: [AXUIElement] = []
        for win in windows {
            var title: CFTypeRef?, position: CFTypeRef?, size: CFTypeRef?
            guard AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &title) == .success,
                  (title as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == name else { continue }
            var pt = CGPoint.zero, sz = CGSize.zero
            guard AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &position) == .success,
                  AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &size) == .success,
                  let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
                  AXValueGetValue(position as! AXValue, .cgPoint, &pt),
                  AXValueGetValue(size as! AXValue, .cgSize, &sz) else { return nil }
            candidates.append((name, CGRect(origin: pt, size: sz)))
            elements.append(win)
        }
        guard let index = uniqueIndex(title: name, bounds: bounds, windows: candidates) else { return nil }
        return elements[index]
    }
}
