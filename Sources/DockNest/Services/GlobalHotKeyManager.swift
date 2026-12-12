import Carbon.HIToolbox
import Foundation

/// Official macOS Carbon global hotkey manager (`RegisterEventHotKey`).
/// Requires zero Input Monitoring permissions and supports dynamic re-registration.
@MainActor
final class GlobalHotKeyManager {
    private static let signature: OSType = 0x444E5354 // 'DNST'
    private static let jumpUnreadID: UInt32 = 1
    private static let toggleFolderID: UInt32 = 2
    private static let toggleStudioID: UInt32 = 3

    private var eventHandlerRef: EventHandlerRef?
    private var bindings: [UInt32: (shortcut: GlobalHotKeyShortcut, ref: EventHotKeyRef)] = [:]
    var onStatus: ((String) -> Void)?
    var onUnreadList: (() -> Void)?
    var onSearch: (() -> Void)?
    private var pendingJump: DispatchWorkItem?
    private var holding = false
    var onJumpToUnread: (() -> Void)?
    var onToggleFolder: (() -> Void)?
    var onToggleStudio: (() -> Void)?

    init() {
        installHandlerIfNeeded()
    }

    deinit {
        for binding in bindings.values { UnregisterEventHotKey(binding.ref) }
        if let handler = eventHandlerRef { RemoveEventHandler(handler) }
    }

    func stop() {
        pendingJump?.cancel()
        pendingJump = nil
        holding = false
        for binding in bindings.values { UnregisterEventHotKey(binding.ref) }
        bindings.removeAll()
    }

    func apply(jumpUnread: GlobalHotKeyShortcut, toggleFolder: GlobalHotKeyShortcut,
               toggleStudio: GlobalHotKeyShortcut = .defaultToggleStudio, search: Bool = true) {
        pendingJump?.cancel()
        pendingJump = nil
        holding = false
        update([1: jumpUnread, 2: toggleFolder, 3: toggleStudio,
                4: GlobalHotKeyShortcut(enabled: search, keyCode: 49, modifiers: 0x0a00)])
    }

    private func update(_ desired: [UInt32: GlobalHotKeyShortcut]) {
        var notes: [String] = []
        for id in desired.keys.sorted() where desired[id]?.enabled == false {
            if let old = bindings.removeValue(forKey: id) { UnregisterEventHotKey(old.ref) }
        }
        for id in desired.keys.sorted() {
            guard let key = desired[id], key.enabled else { continue }
            let old = bindings[id]
            if old?.shortcut == key { continue }
            if eventHandlerRef != nil, let ref = register(shortcut: key, id: id) {
                if let old { UnregisterEventHotKey(old.ref) }
                bindings[id] = (key, ref)
            } else {
                var message = "\(key.displayString) 注册失败"
                if let old { message += "，仍用 \(old.shortcut.displayString)" }
                var alternative = key
                alternative.modifiers ^= 0x1000
                if eventHandlerRef != nil, let probe = register(shortcut: alternative, id: 99) {
                    UnregisterEventHotKey(probe)
                    message += "，可试 \(alternative.displayString)"
                }
                notes.append(message)
            }
        }
        let active = bindings.keys.sorted().compactMap { bindings[$0]?.shortcut.displayString }.joined(separator: "  ")
        onStatus?((notes + [active.isEmpty ? "未注册快捷键" : "已注册 " + active]).joined(separator: " · "))
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        let eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var specs = [eventSpec, EventTypeSpec(eventClass: UInt32(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr else { return status }
            guard hotKeyID.signature == 0x444E5354 else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            let firedID = hotKeyID.id
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            Task { @MainActor in
                manager.handleHotKey(id: firedID, released: released)
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 2, &specs, selfPtr, &eventHandlerRef)
    }

    private func register(shortcut: GlobalHotKeyShortcut, id: UInt32) -> EventHotKeyRef? {
        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        return status == noErr ? hotKeyRef : nil
    }

    private func handleHotKey(id: UInt32, released: Bool) {
        if released {
            guard id == Self.jumpUnreadID, pendingJump != nil else { return }
            pendingJump?.cancel()
            pendingJump = nil
            if !holding { onJumpToUnread?() }
            holding = false
            return
        }
        switch id {
        case Self.jumpUnreadID:
            guard pendingJump == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.pendingJump != nil else { return }
                self.holding = true
                self.onUnreadList?()
            }
            pendingJump = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: work)
        case 4:
            onSearch?()
        case Self.toggleFolderID:
            onToggleFolder?()
        case Self.toggleStudioID:
            onToggleStudio?()
        default:
            break
        }
    }
}
