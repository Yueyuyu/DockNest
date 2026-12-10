import Foundation

/// Safely toggles macOS native Dock auto-hide off the main thread with full backup & automatic restoration.
/// Never modifies or deletes the user's persistent-apps list.
enum NativeDockTakeoverManager {
    private enum BackupKeys {
        static let hadSavedState = "DockNest.nativeDockBackup.saved.v1"
        static let originalAutohide = "DockNest.nativeDockBackup.autohide.v1"
        static let originalDelayExists = "DockNest.nativeDockBackup.delayExists.v1"
        static let originalDelay = "DockNest.nativeDockBackup.delay.v1"
    }

    private static let workerQueue = DispatchQueue(label: "dev.docknest.nativeDockTakeover", qos: .userInitiated)

    static var isTakeoverActive: Bool {
        UserDefaults.standard.bool(forKey: BackupKeys.hadSavedState)
    }

    static var estimatedNativeDockHeight: CGFloat {
        let tile = (UserDefaults(suiteName: "com.apple.dock")?.object(forKey: "tilesize") as? Double) ?? 56.0
        return CGFloat(max(44.0, min(tile, 96.0))) + 24.0
    }

    static func enableTakeoverAsync(completion: @escaping @Sendable () -> Void) {
        workerQueue.async {
            let defaults = UserDefaults.standard
            if !defaults.bool(forKey: BackupKeys.hadSavedState) {
                let currentAutohide = readDockBool(key: "autohide") ?? false
                let currentDelay = readDockFloat(key: "autohide-delay")

                defaults.set(currentAutohide, forKey: BackupKeys.originalAutohide)
                if let delay = currentDelay {
                    defaults.set(true, forKey: BackupKeys.originalDelayExists)
                    defaults.set(delay, forKey: BackupKeys.originalDelay)
                } else {
                    defaults.set(false, forKey: BackupKeys.originalDelayExists)
                }
                defaults.set(true, forKey: BackupKeys.hadSavedState)
            }

            runDefaults(["write", "com.apple.dock", "autohide", "-bool", "true"])
            runDefaults(["write", "com.apple.dock", "autohide-delay", "-float", "2.5"])
            DockPersistenceManager.restartDockProcess()

            // Wait for macOS Dock restart to fully settle off-screen before fading DockNest in
            Thread.sleep(forTimeInterval: 0.72)
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    static func restoreNativeDockAsync(completion: @escaping @Sendable () -> Void) {
        workerQueue.async {
            restoreNativeDockSync()
            // Wait for native Dock to finish relaunching and updating screen visibleFrame
            Thread.sleep(forTimeInterval: 0.72)
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    /// Synchronous variant used strictly inside applicationWillTerminate so app exit always restores native Dock cleanly.
    static func restoreNativeDock() {
        restoreNativeDockSync()
    }

    private static func restoreNativeDockSync() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: BackupKeys.hadSavedState) else { return }

        let origAutohide = defaults.bool(forKey: BackupKeys.originalAutohide)
        runDefaults(["write", "com.apple.dock", "autohide", "-bool", origAutohide ? "true" : "false"])

        if defaults.bool(forKey: BackupKeys.originalDelayExists) {
            let origDelay = defaults.double(forKey: BackupKeys.originalDelay)
            runDefaults(["write", "com.apple.dock", "autohide-delay", "-float", String(format: "%.2f", origDelay)])
        } else {
            runDefaults(["delete", "com.apple.dock", "autohide-delay"])
        }

        defaults.set(false, forKey: BackupKeys.hadSavedState)
        DockPersistenceManager.restartDockProcess()
    }

    private static func readDockBool(key: String) -> Bool? {
        guard let output = runDefaultsOutput(["read", "com.apple.dock", key]) else { return nil }
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed == "1" || trimmed == "true" { return true }
        if trimmed == "0" || trimmed == "false" { return false }
        return nil
    }

    private static func readDockFloat(key: String) -> Double? {
        guard let output = runDefaultsOutput(["read", "com.apple.dock", key]) else { return nil }
        return Double(output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func runDefaults(_ args: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = args
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }

    private static func runDefaultsOutput(_ args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
