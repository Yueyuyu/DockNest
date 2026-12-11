import Foundation

enum DockPreferenceReadResult: Equatable, Sendable {
    case value(String)
    case missing
    case failed
}

struct TakeoverOperationResult: Equatable, Sendable {
    let succeeded: Bool
    /// `true` when macOS `System Events` smoothly animated Dock auto-hide with ZERO `killall Dock` restart.
    let usedSmoothTransition: Bool
}

protocol DockDefaultsBackend: Sendable {
    func read(key: String) -> DockPreferenceReadResult
    func writeBool(key: String, value: Bool) -> Bool
    func writeFloat(key: String, rawValue: String) -> Bool
    func delete(key: String) -> Bool
    /// Official macOS Scripting (`System Events`) smooth toggle — avoids `killall Dock` desktop stutter.
    /// Returns `true` if applied cleanly without restarting `Dock.app`.
    func setAutohideSmoothly(_ enabled: Bool) -> Bool
    func restartDockProcess()
}

/// Official CoreFoundation `CFPreferences` + `System Events` backend for `com.apple.dock`.
/// Prefers smooth zero-restart `System Events` toggling so Stage Manager & desktop never stutter;
/// automatically falls back to `CFPreferences` + `killall Dock` if Automation permission is unavailable.
struct SystemDockDefaultsBackend: DockDefaultsBackend {
    private let domain: String
    private let allowSmoothSystemEvents: Bool
    private let restartHandler: @Sendable () -> Void

    init(
        domain: String = "com.apple.dock",
        allowSmoothSystemEvents: Bool = true,
        restartHandler: @escaping @Sendable () -> Void = { DockPersistenceManager.restartDockProcess() }
    ) {
        self.domain = domain
        self.allowSmoothSystemEvents = allowSmoothSystemEvents && (domain == "com.apple.dock")
        self.restartHandler = restartHandler
    }

    func read(key: String) -> DockPreferenceReadResult {
        let cfDomain = domain as CFString
        let cfKey = key as CFString
        CFPreferencesAppSynchronize(cfDomain)
        guard let raw = CFPreferencesCopyAppValue(cfKey, cfDomain) else {
            return .missing
        }
        if let num = raw as? NSNumber {
            if CFGetTypeID(raw) == CFBooleanGetTypeID() {
                return .value(num.boolValue ? "1" : "0")
            }
            if CFNumberGetType(num as CFNumber) == .float32Type || CFNumberGetType(num as CFNumber) == .floatType {
                return .value(String(num.floatValue))
            }
            return .value(String(num.doubleValue))
        }
        if let str = raw as? String {
            return .value(str.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return .failed
    }

    func writeBool(key: String, value: Bool) -> Bool {
        let cfDomain = domain as CFString
        CFPreferencesSetAppValue(key as CFString, value ? kCFBooleanTrue : kCFBooleanFalse, cfDomain)
        return CFPreferencesAppSynchronize(cfDomain)
    }

    func writeFloat(key: String, rawValue: String) -> Bool {
        guard let doubleVal = Double(rawValue.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        let cfDomain = domain as CFString
        CFPreferencesSetAppValue(key as CFString, NSNumber(value: doubleVal), cfDomain)
        return CFPreferencesAppSynchronize(cfDomain)
    }

    func delete(key: String) -> Bool {
        let cfDomain = domain as CFString
        CFPreferencesSetAppValue(key as CFString, nil, cfDomain)
        return CFPreferencesAppSynchronize(cfDomain)
    }

    func setAutohideSmoothly(_ enabled: Bool) -> Bool {
        guard allowSmoothSystemEvents else { return false }

        let targetLiteral = enabled ? "true" : "false"
        let proc = Process()
        let outPipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = [
            "-e",
            "tell application \"System Events\" to set autohide of dock preferences to \(targetLiteral)",
            "-e",
            "tell application \"System Events\" to get autohide of dock preferences"
        ]
        proc.standardOutput = outPipe
        proc.standardError = Pipe()

        let finished = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in
            finished.signal()
        }

        do {
            try proc.run()
        } catch {
            return false
        }

        // Allow ample time for macOS first-time Automation prompt if shown (normal runs complete in ~50ms)
        if finished.wait(timeout: .now() + 20.0) == .timedOut {
            proc.terminate()
            return false
        }
        guard proc.terminationStatus == 0 else { return false }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let outStr = String(data: outData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return outStr == targetLiteral
    }

    func restartDockProcess() {
        restartHandler()
    }
}

/// Serialized controller for macOS native Dock auto-hide takeover and verified restoration.
/// Prefers smooth zero-restart `System Events` animation (no `killall Dock` stutter),
/// falling back cleanly to `CFPreferences` + `killall Dock` when needed.
final class NativeDockTakeoverController: @unchecked Sendable {
    private enum BackupKeys {
        static let hadSavedState = "DockNest.nativeDockBackup.saved.v1"
        static let originalAutohideExists = "DockNest.nativeDockBackup.autohideExists.v1"
        static let originalAutohide = "DockNest.nativeDockBackup.autohide.v1"
        static let originalDelayExists = "DockNest.nativeDockBackup.delayExists.v1"
        static let originalDelay = "DockNest.nativeDockBackup.delay.v1"
        static let originalDelayRaw = "DockNest.nativeDockBackup.delayRaw.v1"
        static let modifiedDelay = "DockNest.nativeDockBackup.modifiedDelay.v1"
    }

    private let backend: any DockDefaultsBackend
    private let defaults: UserDefaults
    private let settleDelaySeconds: TimeInterval
    private let workerQueue = DispatchQueue(label: "dev.docknest.nativeDockTakeover", qos: .userInitiated)
    private let queueKey = DispatchSpecificKey<UInt8>()

    init(
        backend: any DockDefaultsBackend = SystemDockDefaultsBackend(),
        defaults: UserDefaults = .standard,
        settleDelaySeconds: TimeInterval = 0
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

    var willRestartDockOnRestore: Bool {
        runOnWorkerSync {
            guard defaults.bool(forKey: BackupKeys.hadSavedState) else { return false }
            return defaults.object(forKey: BackupKeys.modifiedDelay) == nil
                ? true
                : defaults.bool(forKey: BackupKeys.modifiedDelay)
        }
    }

    @discardableResult
    func enableTakeoverSync(suppressBottomEdgePeek: Bool = false) -> Bool {
        runOnWorkerSync {
            enableTakeoverLocked(suppressBottomEdgePeek: suppressBottomEdgePeek).succeeded
        }
    }

    func enableTakeoverDetailedSync(suppressBottomEdgePeek: Bool = false) -> TakeoverOperationResult {
        runOnWorkerSync {
            enableTakeoverLocked(suppressBottomEdgePeek: suppressBottomEdgePeek)
        }
    }

    func enableTakeoverAsync(
        suppressBottomEdgePeek: Bool = false,
        completion: @escaping @Sendable (TakeoverOperationResult) -> Void
    ) {
        workerQueue.async { [self] in
            let result = enableTakeoverLocked(suppressBottomEdgePeek: suppressBottomEdgePeek)
            let delay = (result.succeeded && !result.usedSmoothTransition) ? settleDelaySeconds : 0
            if delay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    completion(result)
                }
            } else {
                DispatchQueue.main.async {
                    completion(result)
                }
            }
        }
    }

    /// When DockNest itself is in Auto-Hide mode during takeover, ensures `autohide-delay = 1000`
    /// is applied to `com.apple.dock` so moving the cursor to the bottom screen edge to wake DockNest
    /// never triggers macOS's native Dock on top of DockNest.
    @discardableResult
    func ensureBottomEdgeSuppressedSync() -> Bool {
        runOnWorkerSync {
            ensureBottomEdgeSuppressedLocked()
        }
    }

    func ensureBottomEdgeSuppressedAsync(completion: (@Sendable (Bool) -> Void)? = nil) {
        workerQueue.async { [self] in
            let ok = ensureBottomEdgeSuppressedLocked()
            if let completion {
                DispatchQueue.main.async {
                    completion(ok)
                }
            }
        }
    }

    @discardableResult
    func restoreNativeDockSync() -> Bool {
        runOnWorkerSync {
            restoreNativeDockLocked().succeeded
        }
    }

    func restoreNativeDockDetailedSync() -> TakeoverOperationResult {
        runOnWorkerSync {
            restoreNativeDockLocked()
        }
    }

    func restoreNativeDockAsync(completion: @escaping @Sendable (TakeoverOperationResult) -> Void) {
        workerQueue.async { [self] in
            let result = restoreNativeDockLocked()
            let delay = (result.succeeded && !result.usedSmoothTransition) ? settleDelaySeconds : 0
            if delay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    completion(result)
                }
            } else {
                DispatchQueue.main.async {
                    completion(result)
                }
            }
        }
    }

    private func runOnWorkerSync<T>(_ block: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            return block()
        }
        return workerQueue.sync(execute: block)
    }

    private func waitUntilAutohideMatches(_ expected: Bool, maxAttempts: Int = 10, intervalUs: useconds_t = 15_000) -> Bool {
        for attempt in 0..<maxAttempts {
            if case .value(let readRaw) = backend.read(key: "autohide"),
               Self.parseBool(readRaw) == expected {
                return true
            }
            if attempt + 1 < maxAttempts {
                usleep(intervalUs)
            }
        }
        return false
    }

    private func enableTakeoverLocked(suppressBottomEdgePeek: Bool = false) -> TakeoverOperationResult {
        if !defaults.bool(forKey: BackupKeys.hadSavedState) {
            let autohideRead = backend.read(key: "autohide")
            let autohideExists: Bool
            let autohideValue: Bool
            switch autohideRead {
            case .value(let raw):
                guard let parsed = Self.parseBool(raw) else {
                    return TakeoverOperationResult(succeeded: false, usedSmoothTransition: false)
                }
                autohideExists = true
                autohideValue = parsed
            case .missing:
                autohideExists = false
                autohideValue = false
            case .failed:
                return TakeoverOperationResult(succeeded: false, usedSmoothTransition: false)
            }

            let delayRead = backend.read(key: "autohide-delay")
            let delayExists: Bool
            let delayRaw: String?
            let delayDouble: Double?
            switch delayRead {
            case .value(let raw):
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let parsed = Double(trimmed) else {
                    return TakeoverOperationResult(succeeded: false, usedSmoothTransition: false)
                }
                delayExists = true
                delayRaw = trimmed
                delayDouble = parsed
            case .missing:
                delayExists = false
                delayRaw = nil
                delayDouble = nil
            case .failed:
                return TakeoverOperationResult(succeeded: false, usedSmoothTransition: false)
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
            defaults.set(false, forKey: BackupKeys.modifiedDelay)
            defaults.set(true, forKey: BackupKeys.hadSavedState)
            defaults.synchronize()
        }

        // Fast zero-stutter path: toggle macOS Dock auto-hide smoothly via System Events (NO killall Dock!)
        // Skipped when suppressBottomEdgePeek is required (e.g. DockNest Auto-Hide mode) so `autohide-delay=1000`
        // actually loads into Dock.app and prevents native Dock from popping over DockNest at y=0.
        if !suppressBottomEdgePeek && backend.setAutohideSmoothly(true) {
            if waitUntilAutohideMatches(true) {
                return TakeoverOperationResult(succeeded: true, usedSmoothTransition: true)
            }
        }

        // Full suppression / fallback path: CFPreferences (`autohide=true`, `autohide-delay=1000`) + reload Dock
        let wroteAutohide = backend.writeBool(key: "autohide", value: true)
        let wroteDelay = backend.writeFloat(key: "autohide-delay", rawValue: "1000")
        guard wroteAutohide && wroteDelay else {
            return TakeoverOperationResult(succeeded: false, usedSmoothTransition: false)
        }
        defaults.set(true, forKey: BackupKeys.modifiedDelay)
        defaults.synchronize()

        backend.restartDockProcess()
        return TakeoverOperationResult(succeeded: true, usedSmoothTransition: false)
    }

    private func ensureBottomEdgeSuppressedLocked() -> Bool {
        guard defaults.bool(forKey: BackupKeys.hadSavedState) else { return false }
        if defaults.bool(forKey: BackupKeys.modifiedDelay),
           case .value(let raw) = backend.read(key: "autohide-delay"),
           let val = Double(raw), val >= 100 {
            return true
        }
        let wroteAutohide = backend.writeBool(key: "autohide", value: true)
        let wroteDelay = backend.writeFloat(key: "autohide-delay", rawValue: "1000")
        guard wroteAutohide && wroteDelay else { return false }
        defaults.set(true, forKey: BackupKeys.modifiedDelay)
        defaults.synchronize()
        backend.restartDockProcess()
        return true
    }

    private func restoreNativeDockLocked() -> TakeoverOperationResult {
        guard defaults.bool(forKey: BackupKeys.hadSavedState) else {
            return TakeoverOperationResult(succeeded: true, usedSmoothTransition: true)
        }

        let hasRecordedAutohideExistence = defaults.object(forKey: BackupKeys.originalAutohideExists) != nil
        let origAutohideExists = hasRecordedAutohideExistence ? defaults.bool(forKey: BackupKeys.originalAutohideExists) : true
        let origAutohide = defaults.bool(forKey: BackupKeys.originalAutohide)
        let didModifyDelay = defaults.object(forKey: BackupKeys.modifiedDelay) == nil
            ? true
            : defaults.bool(forKey: BackupKeys.modifiedDelay)

        // Fast zero-stutter restore when we didn't need to mutate autohide-delay
        if !didModifyDelay && backend.setAutohideSmoothly(origAutohide) {
            let matched = waitUntilAutohideMatches(origAutohide)
            var autohideVerified = matched
            if matched && !origAutohideExists && !origAutohide {
                // Clean up key existence silently without needing killall Dock
                _ = backend.delete(key: "autohide")
                autohideVerified = (backend.read(key: "autohide") == .missing)
            }

            if autohideVerified {
                clearBackupKeys()
                return TakeoverOperationResult(succeeded: true, usedSmoothTransition: true)
            }
        }

        // Full verified CFPreferences restore + Dock restart (used when delay was modified or System Events unavailable)
        let autohideRestored: Bool
        if !origAutohideExists {
            let deleted = backend.delete(key: "autohide")
            autohideRestored = deleted && (backend.read(key: "autohide") == .missing)
        } else {
            let wrote = backend.writeBool(key: "autohide", value: origAutohide)
            if wrote, case .value(let readRaw) = backend.read(key: "autohide"),
               let readBool = Self.parseBool(readRaw) {
                autohideRestored = (readBool == origAutohide)
            } else {
                autohideRestored = false
            }
        }

        let delayRestored: Bool
        if !didModifyDelay {
            delayRestored = true
        } else if defaults.bool(forKey: BackupKeys.originalDelayExists) {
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

        guard autohideRestored && delayRestored else {
            return TakeoverOperationResult(succeeded: false, usedSmoothTransition: false)
        }

        clearBackupKeys()
        backend.restartDockProcess()
        return TakeoverOperationResult(succeeded: true, usedSmoothTransition: false)
    }

    private func clearBackupKeys() {
        defaults.set(false, forKey: BackupKeys.hadSavedState)
        defaults.removeObject(forKey: BackupKeys.originalAutohideExists)
        defaults.removeObject(forKey: BackupKeys.originalAutohide)
        defaults.removeObject(forKey: BackupKeys.originalDelayExists)
        defaults.removeObject(forKey: BackupKeys.originalDelay)
        defaults.removeObject(forKey: BackupKeys.originalDelayRaw)
        defaults.removeObject(forKey: BackupKeys.modifiedDelay)
        defaults.synchronize()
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

/// Safely toggles macOS native Dock auto-hide off the main thread with smooth zero-restart animation
/// (via official System Events) and full backup & read-back verified restoration.
/// Never modifies or deletes the user's persistent-apps list.
enum NativeDockTakeoverManager {
    private static let shared = NativeDockTakeoverController()

    static var isTakeoverActive: Bool {
        shared.isTakeoverActive
    }

    static var willRestartDockOnRestore: Bool {
        shared.willRestartDockOnRestore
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

    static func enableTakeoverAsync(
        suppressBottomEdgePeek: Bool = false,
        completion: @escaping @Sendable (TakeoverOperationResult) -> Void
    ) {
        shared.enableTakeoverAsync(suppressBottomEdgePeek: suppressBottomEdgePeek, completion: completion)
    }

    static func ensureBottomEdgeSuppressedAsync(completion: (@Sendable (Bool) -> Void)? = nil) {
        shared.ensureBottomEdgeSuppressedAsync(completion: completion)
    }

    static func restoreNativeDockAsync(completion: @escaping @Sendable (TakeoverOperationResult) -> Void) {
        shared.restoreNativeDockAsync(completion: completion)
    }

    /// Serialized synchronous restore used on app quit and factory reset.
    @discardableResult
    static func restoreNativeDock() -> Bool {
        shared.restoreNativeDockSync()
    }
}
