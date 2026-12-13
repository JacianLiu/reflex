import AppKit
import CoreGraphics
import ApplicationServices

/// Synthesizes keyboard and media-key events. Needs the Accessibility permission.
struct KeySender: ShortcutOutput {
    private static let source = CGEventSource(stateID: .privateState)
    static let eventTag: Int64 = 0x52464C58

    var available: Bool { AXIsProcessTrusted() }

    func physicalKeyIsDown(_ code: UInt16) -> Bool {
        CGEventSource.keyState(.hidSystemState, key: code)
    }

    func send(_ shortcut: Shortcut, pressed: Bool, heldModifiers: [UInt16]) {
        let code = shortcut.keyCode
        guard let event = CGEvent(keyboardEventSource: Self.source, virtualKey: code, keyDown: pressed) else { return }
        var raw = shortcut.qualifiedFlags.rawValue
        for modifier in modifierKeyFlag.keys where heldModifiers.contains(modifier) || physicalKeyIsDown(modifier) {
            raw |= (modifierKeyFlag[modifier]?.rawValue ?? 0) | (modifierSideBits[modifier] ?? 0)
        }
        if let flag = modifierKeyFlag[code] {
            event.type = .flagsChanged
            raw |= 0x100
            if pressed { raw |= flag.rawValue | (modifierSideBits[code] ?? 0) }
        }
        event.flags = CGEventFlags(rawValue: raw)
        event.setIntegerValueField(.eventSourceUserData, value: Self.eventTag)
        event.post(tap: .cghidEventTap)
    }

    /// Re-emit a consumer-page button that a seized device produced but that has no
    /// mapping, so e.g. the receiver's volume keys keep working.
    static func passthroughConsumer(usage: Int, pressed: Bool) {
        let nxKey: Int32? = [
            0xE9: 0,  // NX_KEYTYPE_SOUND_UP
            0xEA: 1,  // NX_KEYTYPE_SOUND_DOWN
            0xE2: 7,  // NX_KEYTYPE_MUTE
            0xCD: 16, // NX_KEYTYPE_PLAY
            0xB0: 16, 0xB1: 16,
            0xB5: 17, // NX_KEYTYPE_NEXT
            0xB6: 18, // NX_KEYTYPE_PREVIOUS
        ][usage]
        guard let nxKey else { return }
        let data1 = Int((nxKey << 16) | ((pressed ? 0xA : 0xB) << 8))
        let ev = NSEvent.otherEvent(
            with: .systemDefined, location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: pressed ? 0xA00 : 0xB00),
            timestamp: 0, windowNumber: 0, context: nil,
            subtype: 8, data1: data1, data2: -1)
        if let event = ev?.cgEvent {
            event.setIntegerValueField(.eventSourceUserData, value: eventTag)
            event.post(tap: .cghidEventTap)
        }
    }
}
