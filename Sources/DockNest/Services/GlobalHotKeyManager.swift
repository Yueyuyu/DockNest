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
    private var jumpUnreadRef: EventHotKeyRef?
    private var toggleFolderRef: EventHotKeyRef?
    private var toggleStudioRef: EventHotKeyRef?

    var onJumpToUnread: (() -> Void)?
    var onToggleFolder: (() -> Void)?
    var onToggleStudio: (() -> Void)?

    init() {
        installHandlerIfNeeded()
    }

    deinit {
        if let ref = jumpUnreadRef {
            UnregisterEventHotKey(ref)
        }
        if let ref = toggleFolderRef {
            UnregisterEventHotKey(ref)
        }
        if let ref = toggleStudioRef {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    func apply(jumpUnread: GlobalHotKeyShortcut, toggleFolder: GlobalHotKeyShortcut, toggleStudio: GlobalHotKeyShortcut = .defaultToggleStudio) {
        unregister(&jumpUnreadRef)
        unregister(&toggleFolderRef)
        unregister(&toggleStudioRef)

        if jumpUnread.enabled {
            jumpUnreadRef = register(shortcut: jumpUnread, id: Self.jumpUnreadID)
        }
        if toggleFolder.enabled {
            toggleFolderRef = register(shortcut: toggleFolder, id: Self.toggleFolderID)
        }
        if toggleStudio.enabled {
            toggleStudioRef = register(shortcut: toggleStudio, id: Self.toggleStudioID)
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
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
            let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            let firedID = hotKeyID.id
            Task { @MainActor in
                manager.handleHotKey(id: firedID)
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventSpec, selfPtr, &eventHandlerRef)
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

    private func unregister(_ ref: inout EventHotKeyRef?) {
        if let existing = ref {
            UnregisterEventHotKey(existing)
            ref = nil
        }
    }

    private func handleHotKey(id: UInt32) {
        switch id {
        case Self.jumpUnreadID:
            onJumpToUnread?()
        case Self.toggleFolderID:
            onToggleFolder?()
        case Self.toggleStudioID:
            onToggleStudio?()
        default:
            break
        }
    }
}
