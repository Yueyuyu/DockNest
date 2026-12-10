import Foundation

enum DockPreferenceReadResult: Equatable, Sendable {
    case value(String)
    case missing
    case failed
}

protocol DockDefaultsBackend: Sendable {
    func read(key: String) -> DockPreferenceReadResult
    func writeBool(key: String, value: Bool) -> Bool
    func writeFloat(key: String, rawValue: String) -> Bool
    func delete(key: String) -> Bool
    func restartDockProcess()
}

struct SystemDockDefaultsBackend: DockDefaultsBackend {
    private let domain: String
    private let defaultsExecutablePath: String
    private let restartHandler: @Sendable () -> Void

    init(
        domain: String = "com.apple.dock",
        defaultsExecutablePath: String = "/usr/bin/defaults",
        restartHandler: @escaping @Sendable () -> Void = { DockPersistenceManager.restartDockProcess() }
    ) {
        self.domain = domain
        self.defaultsExecutablePath = defaultsExecutablePath
        self.restartHandler = restartHandler
    }

    func read(key: String) -> DockPreferenceReadResult {
        let res = runDefaults(["read", domain, key])
        if res.exitCode == 0 {
            let trimmed = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return .value(trimmed)
        }
        let lowerErr = res.stderr.lowercased()
        if lowerErr.contains("does not exist")
            || lowerErr.contains("could not find key")
            || lowerErr.contains("could not find domain")
            || lowerErr.contains("not found") {
            return .missing
        }
        return .failed
    }

    func writeBool(key: String, value: Bool) -> Bool {
        let res = runDefaults(["write", domain, key, "-bool", value ? "true" : "false"])
        return res.exitCode == 0
    }

    func writeFloat(key: String, rawValue: String) -> Bool {
        let res = runDefaults(["write", domain, key, "-float", rawValue])
        return res.exitCode == 0
    }

    func delete(key: String) -> Bool {
        let res = runDefaults(["delete", domain, key])
        if res.exitCode == 0 { return true }
        let lowerErr = res.stderr.lowercased()
        if lowerErr.contains("does not exist")
            || lowerErr.contains("could not find key")
            || lowerErr.contains("not found") {
            return true
        }
        return false
    }

    func restartDockProcess() {
        restartHandler()
    }

    private func runDefaults(_ args: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: defaultsExecutablePath)
        proc.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (
                proc.terminationStatus,
                String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? ""
            )
        } catch {
            return (-1, "", error.localizedDescription)
        }
    }
}

/// Serialized controller for macOS native Dock auto-hide takeover and verified restoration.
/// All mutating operations (enable, async restore, sync restore on quit/factory reset) share
/// one serial queue so writes can never interleave and backup state is only cleared after
/// write + read-back verification succeeds.
final class NativeDockTakeoverController: @unchecked Sendable {
    private enum BackupKeys {
        static let hadSavedState = "DockNest.nativeDockBackup.saved.v1"
        static let originalAutohideExists = "DockNest.nativeDockBackup.autohideExists.v1"
        static let originalAutohide = "DockNest.nativeDockBackup.autohide.v1"
        static let originalDelayExists = "DockNest.nativeDockBackup.delayExists.v1"
        static let originalDelay = "DockNest.nativeDockBackup.delay.v1"
        static let originalDelayRaw = "DockNest.nativeDockBackup.delayRaw.v1"
    }

    private let backend: any DockDefaultsBackend
    private let defaults: UserDefaults
    private let settleDelaySeconds: TimeInterval
    private let workerQueue = DispatchQueue(label: "dev.docknest.nativeDockTakeover", qos: .userInitiated)
    private let queueKey = DispatchSpecificKey<UInt8>()

    init(
        backend: any DockDefaultsBackend = SystemDockDefaultsBackend(),
        defaults: UserDefaults = .standard,
        settleDelaySeconds: TimeInterval = 0.72
    ) {
        self.backend = backend
        self.defaults = defaults
        self.settleDelaySeconds = settleDelaySeconds
        self.workerQueue.setSpecific(key: queueKey, value: 1)
    }

    var isTakeoverActive: Bool {
        runOnWorkerSync {
            defaults.bool(forKey: BackupKeys.hadSavedState)
        }
    }

    @discardableResult
    func enableTakeoverSync() -> Bool {
        runOnWorkerSync {
            enableTakeoverLocked()
        }
    }

    func enableTakeoverAsync(completion: @escaping @Sendable (Bool) -> Void) {
        workerQueue.async { [self] in
            let ok = enableTakeoverLocked()
            let delay = ok ? settleDelaySeconds : 0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                completion(ok)
            }
        }
    }

    @discardableResult
    func restoreNativeDockSync() -> Bool {
        runOnWorkerSync {
            restoreNativeDockLocked()
        }
    }

    func restoreNativeDockAsync(completion: @escaping @Sendable (Bool) -> Void) {
        workerQueue.async { [self] in
            let ok = restoreNativeDockLocked()
            let delay = ok ? settleDelaySeconds : 0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                completion(ok)
            }
        }
    }

    private func runOnWorkerSync<T>(_ block: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            return block()
        }
        return workerQueue.sync(execute: block)
    }

    private func enableTakeoverLocked() -> Bool {
        if !defaults.bool(forKey: BackupKeys.hadSavedState) {
            let autohideRead = backend.read(key: "autohide")
            let autohideExists: Bool
            let autohideValue: Bool
            switch autohideRead {
            case .value(let raw):
                guard let parsed = Self.parseBool(raw) else { return false }
                autohideExists = true
                autohideValue = parsed
            case .missing:
                autohideExists = false
                autohideValue = false
            case .failed:
                return false
            }

            let delayRead = backend.read(key: "autohide-delay")
            let delayExists: Bool
            let delayRaw: String?
            let delayDouble: Double?
            switch delayRead {
            case .value(let raw):
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let parsed = Double(trimmed) else { return false }
                delayExists = true
                delayRaw = trimmed
                delayDouble = parsed
            case .missing:
                delayExists = false
                delayRaw = nil
                delayDouble = nil
            case .failed:
                return false
            }

            defaults.set(autohideExists, forKey: BackupKeys.originalAutohideExists)
            defaults.set(autohideValue, forKey: BackupKeys.originalAutohide)
            defaults.set(delayExists, forKey: BackupKeys.originalDelayExists)
            if let delayRaw, let delayDouble {
                defaults.set(delayRaw, forKey: BackupKeys.originalDelayRaw)
                defaults.set(delayDouble, forKey: BackupKeys.originalDelay)
            } else {
                defaults.removeObject(forKey: BackupKeys.originalDelayRaw)
                defaults.removeObject(forKey: BackupKeys.originalDelay)
            }
            defaults.set(true, forKey: BackupKeys.hadSavedState)
            defaults.synchronize()
        }

        let wroteAutohide = backend.writeBool(key: "autohide", value: true)
        // Use a large hover delay (1000s) so hovering/dragging on DockNest never wakes the native Dock after 2.5s.
        let wroteDelay = backend.writeFloat(key: "autohide-delay", rawValue: "1000")
        guard wroteAutohide && wroteDelay else {
            return false
        }

        backend.restartDockProcess()
        return true
    }

    private func restoreNativeDockLocked() -> Bool {
        guard defaults.bool(forKey: BackupKeys.hadSavedState) else { return true }

        // 1. Restore autohide (preserving whether the key originally existed)
        let autohideRestored: Bool
        let hasRecordedAutohideExistence = defaults.object(forKey: BackupKeys.originalAutohideExists) != nil
        let origAutohideExists = hasRecordedAutohideExistence ? defaults.bool(forKey: BackupKeys.originalAutohideExists) : true

        if !origAutohideExists {
            let deleted = backend.delete(key: "autohide")
            autohideRestored = deleted && (backend.read(key: "autohide") == .missing)
        } else {
            let origAutohide = defaults.bool(forKey: BackupKeys.originalAutohide)
            let wrote = backend.writeBool(key: "autohide", value: origAutohide)
            if wrote, case .value(let readRaw) = backend.read(key: "autohide"),
               let readBool = Self.parseBool(readRaw) {
                autohideRestored = (readBool == origAutohide)
            } else {
                autohideRestored = false
            }
        }

        // 2. Restore autohide-delay with full floating-point precision
        let delayRestored: Bool
        if defaults.bool(forKey: BackupKeys.originalDelayExists) {
            let rawDelay: String
            if let savedRaw = defaults.string(forKey: BackupKeys.originalDelayRaw),
               !savedRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               Double(savedRaw) != nil {
                rawDelay = savedRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                rawDelay = Self.formatFullPrecision(defaults.double(forKey: BackupKeys.originalDelay))
            }

            if let expected = Double(rawDelay),
               backend.writeFloat(key: "autohide-delay", rawValue: rawDelay),
               case .value(let readRaw) = backend.read(key: "autohide-delay"),
               let actual = Double(readRaw.trimmingCharacters(in: .whitespacesAndNewlines)) {
                delayRestored = abs(actual - expected) < 1e-6
            } else {
                delayRestored = false
            }
        } else {
            let deleted = backend.delete(key: "autohide-delay")
            delayRestored = deleted && (backend.read(key: "autohide-delay") == .missing)
        }

        // 3. Only clear backup state after BOTH keys are written AND verified via read-back
        guard autohideRestored && delayRestored else {
            return false
        }

        defaults.set(false, forKey: BackupKeys.hadSavedState)
        defaults.removeObject(forKey: BackupKeys.originalAutohideExists)
        defaults.removeObject(forKey: BackupKeys.originalAutohide)
        defaults.removeObject(forKey: BackupKeys.originalDelayExists)
        defaults.removeObject(forKey: BackupKeys.originalDelay)
        defaults.removeObject(forKey: BackupKeys.originalDelayRaw)
        defaults.synchronize()

        backend.restartDockProcess()
        return true
    }

    private static func parseBool(_ raw: String) -> Bool? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed == "1" || trimmed == "true" || trimmed == "yes" { return true }
        if trimmed == "0" || trimmed == "false" || trimmed == "no" { return false }
        return nil
    }

    private static func formatFullPrecision(_ value: Double) -> String {
        String(value)
    }
}

/// Safely toggles macOS native Dock auto-hide off the main thread with full backup & verified automatic restoration.
/// Never modifies or deletes the user's persistent-apps list.
enum NativeDockTakeoverManager {
    private static let shared = NativeDockTakeoverController()

    static var isTakeoverActive: Bool {
        shared.isTakeoverActive
    }

    /// Lightweight zero-subprocess check of whether macOS native Dock currently has auto-hide enabled.
    static func isNativeDockAutohideEnabled() -> Bool {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        return (CFPreferencesCopyAppValue("autohide" as CFString, "com.apple.dock" as CFString) as? Bool) ?? false
    }

    static var estimatedNativeDockHeight: CGFloat {
        let tile = (UserDefaults(suiteName: "com.apple.dock")?.object(forKey: "tilesize") as? Double) ?? 56.0
        return CGFloat(max(44.0, min(tile, 96.0))) + 24.0
    }

    static func enableTakeoverAsync(completion: @escaping @Sendable (Bool) -> Void) {
        shared.enableTakeoverAsync(completion: completion)
    }

    static func restoreNativeDockAsync(completion: @escaping @Sendable (Bool) -> Void) {
        shared.restoreNativeDockAsync(completion: completion)
    }

    /// Serialized synchronous restore used on app quit and factory reset.
    /// Waits for any in-flight takeover write on the shared serial queue and preserves backup
    /// flags if restoration fails so a subsequent retry can succeed.
    @discardableResult
    static func restoreNativeDock() -> Bool {
        shared.restoreNativeDockSync()
    }
}
