import AppKit
import Carbon.HIToolbox
import TochkaCore

/// System-wide keyboard shortcuts via Carbon's RegisterEventHotKey, which (unlike key
/// event monitors) needs no Accessibility permission.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var registered: [UInt32: (ref: EventHotKeyRef, action: () -> Void)] = [:]
    private var nextID: UInt32 = 1
    private var handlerInstalled = false
    private var suspendCount = 0
    /// Called when shortcuts should be registered again after `resume()`.
    var onResume: (() -> Void)?

    private static let signature: OSType = 0x546F_6368 // 'Toch'

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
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
            let id = hotKeyID.id
            MainActor.assumeIsolated {
                HotKeyCenter.shared.fire(id)
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    func unregisterAll() {
        for entry in registered.values {
            UnregisterEventHotKey(entry.ref)
        }
        registered = [:]
    }

    /// Registers a shortcut. Returns false if the combination is taken by another app.
    @discardableResult
    func register(_ combo: KeyCombo, action: @escaping () -> Void) -> Bool {
        guard !isSuspended else { return false }
        installHandlerIfNeeded()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.modifiers,
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else { return false }
        registered[id] = (ref, action)
        return true
    }

    /// Releases every shortcut, e.g. while recording a new one, so the keys reach the recorder.
    func suspend() {
        suspendCount += 1
        unregisterAll()
    }

    func resume() {
        suspendCount = max(0, suspendCount - 1)
        if suspendCount == 0 { onResume?() }
    }

    var isSuspended: Bool { suspendCount > 0 }

    private func fire(_ id: UInt32) {
        registered[id]?.action()
    }
}

extension KeyCombo {
    /// Builds a combo from a key-down event, or nil if it isn't a usable shortcut.
    @MainActor
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon: UInt32 = 0
        var symbols = ""
        if flags.contains(.control) { carbon |= KeyCombo.control; symbols += "⌃" }
        if flags.contains(.option) { carbon |= KeyCombo.option; symbols += "⌥" }
        if flags.contains(.shift) { carbon |= KeyCombo.shift; symbols += "⇧" }
        if flags.contains(.command) { carbon |= KeyCombo.cmd; symbols += "⌘" }

        let keyCode = UInt32(event.keyCode)
        let isFunctionKey = Self.functionKeyNames[keyCode] != nil
        // Plain letters would hijack typing, so require a modifier unless it's an F-key.
        guard carbon != 0 || isFunctionKey else { return nil }

        let name = Self.specialKeyNames[keyCode]
            ?? Self.functionKeyNames[keyCode]
            ?? event.charactersIgnoringModifiers?.uppercased()
            ?? "?"
        self.init(keyCode: keyCode, modifiers: carbon, display: symbols + name)
    }

    private static let functionKeyNames: [UInt32: String] = [
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3", UInt32(kVK_F4): "F4",
        UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6", UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8",
        UInt32(kVK_F9): "F9", UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
    ]

    private static let specialKeyNames: [UInt32: String] = [
        UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "⇥",
        UInt32(kVK_Delete): "⌫", UInt32(kVK_ForwardDelete): "⌦", UInt32(kVK_Escape): "⎋",
        UInt32(kVK_LeftArrow): "←", UInt32(kVK_RightArrow): "→", UInt32(kVK_UpArrow): "↑", UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_Home): "↖", UInt32(kVK_End): "↘", UInt32(kVK_PageUp): "⇞", UInt32(kVK_PageDown): "⇟",
    ]
}
