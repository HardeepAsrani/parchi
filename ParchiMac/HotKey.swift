import Carbon.HIToolbox

/// A system-wide keyboard shortcut that works while other apps are in front.
///
/// This uses `RegisterEventHotKey` from Carbon, Apple's old C API. It is still
/// the standard way to register a global hotkey on macOS, and unlike watching
/// all key presses, it needs no Accessibility or Input Monitoring permission.
final class HotKey {
    struct Modifiers: OptionSet {
        let rawValue: UInt32
        static let command = Modifiers(rawValue: UInt32(cmdKey))
        static let option = Modifiers(rawValue: UInt32(optionKey))
        static let control = Modifiers(rawValue: UInt32(controlKey))
        static let shift = Modifiers(rawValue: UInt32(shiftKey))
    }

    /// Key codes are physical key positions, not characters.
    static let spaceKey = UInt32(kVK_Space)

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    /// Returns nil if the shortcut couldn't be registered, for example
    /// because another app already uses it.
    init?(keyCode: UInt32, modifiers: Modifiers, action: @escaping () -> Void) {
        self.action = action

        // Carbon calls a plain C function, which can't capture Swift values.
        // We pass `self` through as an opaque pointer and get it back inside.
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handler: EventHandlerUPP = { _, _, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            // Carbon delivers hotkey events on the main thread.
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        guard InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPointer, &handlerRef) == noErr else {
            return nil
        }

        // The signature is any four-character code that identifies our app.
        let id = EventHotKeyID(signature: OSType(0x5052_4348) /* "PRCH" */, id: 1)
        guard RegisterEventHotKey(keyCode, modifiers.rawValue, id, GetApplicationEventTarget(), 0, &hotKeyRef) == noErr else {
            RemoveEventHandler(handlerRef)
            return nil
        }
    }

    // `isolated` runs the cleanup on the main actor, where the references
    // were created (this whole app target defaults to the main actor).
    isolated deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
