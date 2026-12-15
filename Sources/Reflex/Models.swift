import Foundation
import CoreGraphics

/// One physical control on one HID device, e.g. the DJI receiver's button.
struct ButtonSource: Codable, Hashable {
    var vendorID: Int
    var productID: Int
    var usagePage: Int
    var usage: Int
    var deviceName: String

    var device: HIDIdentity?
    var duration: ButtonDuration?
    var multiPressMS: Int?

    var supportsDuration: Bool { !isDJI && (duration ?? .paired) == .paired }
    var isDJI: Bool {
        DJIReceiver.matches(vendor: vendorID, product: productID, transport: device?.transport)
    }

    var group: ButtonGroup {
        var match = device
        if match?.anchor.hasPrefix("device-") == true { match?.location = nil }
        return ButtonGroup(vendor: vendorID, product: productID, page: usagePage, usage: usage, device: match)
    }

    var buttonName: AppText {
        if usagePage == 0x0C, let name = consumerUsageNames[usage] { return AppText(name) }
        if usagePage == 0x0B, let name = phoneUsageNames[usage] { return AppText(name) }
        if usagePage == 0x07, let name = hidKeyName(usage) { return AppText(name) }
        if usagePage == 0x09 { return "Mouse \(usage)" }
        return AppText(String(format: "0x%02X:0x%02X", usagePage, usage))
    }

    func matches(vendor: Int, product: Int, identity: HIDIdentity, previousAnchor: String? = nil) -> Bool {
        guard vendor == vendorID, product == productID else { return false }
        guard let device else { return true }
        return device.transport == identity.transport && device.primaryPage == identity.primaryPage
            && device.primaryUsage == identity.primaryUsage && device.interface == identity.interface
            && (device.anchor == identity.anchor || device.anchor == previousAnchor)
    }
}

/// A keyboard shortcut to synthesize. `keyCode` may itself be a modifier key
/// (e.g. Right Option) for modifier-only shortcuts used by push-to-talk dictation apps.
struct Shortcut: Codable, Hashable {
    var keyCode: UInt16
    var modifiers: UInt64
    var modifierSides: [UInt16]?

    var qualifiedFlags: CGEventFlags {
        CGEventFlags(rawValue: (modifierSides ?? []).reduce(modifiers) { $0 | (modifierSideBits[$1] ?? 0) })
    }

    var flags: CGEventFlags { CGEventFlags(rawValue: modifiers) }
    var isModifierOnly: Bool { modifierKeyFlag[keyCode] != nil }

    var display: String {
        var s = ""
        if flags.contains(.maskSecondaryFn) && keyCode != 63 { s += "fn " }
        if flags.contains(.maskControl) && !isModifierOnly { s += "⌃" }
        if flags.contains(.maskAlternate) && !isModifierOnly { s += modifierSides?.contains(61) == true ? "Right ⌥ " : "⌥" }
        if flags.contains(.maskShift) && !isModifierOnly { s += "⇧" }
        if flags.contains(.maskCommand) && !isModifierOnly { s += "⌘" }
        return s + keyName(keyCode)
    }
}

extension Shortcut {
    private func side(left: UInt16, right: UInt16) -> String? {
        if modifierSides?.contains(right) == true { return "right" }
        if modifierSides?.contains(left) == true { return "left" }
        return nil
    }

    private var keycapName: AppText {
        let name = keyName(keyCode)
        return name.hasPrefix("Key ") ? "Key \(keyCode)" : AppText(name)
    }

    /// The shortcut split into keycaps: modifiers first, then the key.
    var keycaps: [(label: AppText, sub: String?)] {
        var caps: [(AppText, String?)] = []
        if !isModifierOnly {
            if flags.contains(.maskSecondaryFn) { caps.append(("fn", nil)) }
            if flags.contains(.maskControl) { caps.append(("⌃", side(left: 59, right: 62))) }
            if flags.contains(.maskAlternate) { caps.append(("⌥", side(left: 58, right: 61))) }
            if flags.contains(.maskShift) { caps.append(("⇧", side(left: 56, right: 60))) }
            if flags.contains(.maskCommand) { caps.append(("⌘", side(left: 55, right: 54))) }
            caps.append((keycapName, nil))
            return caps
        }
        let side: [UInt16: (AppText, String?)] = [
            54: ("⌘", "right"), 55: ("⌘", "left"), 56: ("⇧", "left"), 60: ("⇧", "right"),
            58: ("⌥", "left"), 61: ("⌥", "right"), 59: ("⌃", "left"), 62: ("⌃", "right"), 63: ("fn", nil),
        ]
        if flags.contains(.maskControl) { caps.append(("⌃", nil)) }
        if flags.contains(.maskAlternate) { caps.append(("⌥", nil)) }
        if flags.contains(.maskShift) { caps.append(("⇧", nil)) }
        if flags.contains(.maskCommand) { caps.append(("⌘", nil)) }
        caps.append(side[keyCode] ?? (keycapName, nil))
        return caps
    }
}

enum ButtonDuration: String, Codable, CaseIterable {
    case paired, shortPair, pulse
}

struct HIDIdentity: Codable, Hashable {
    var transport: String
    var primaryPage: Int
    var primaryUsage: Int
    var interface: Int?
    var anchor: String
    var location: UInt32?

    // Analog headsets report through the Mac's audio codec, with one identity for the jack.
    var isAnalogHeadset: Bool { transport.caseInsensitiveCompare("Audio") == .orderedSame }

    var distinguishingSuffix: String? {
        if anchor.hasPrefix("device-") { return String(anchor.suffix(6)).uppercased() }
        return location.map { String($0, radix: 16, uppercase: true) }
    }
}

struct ButtonGroup: Hashable {
    let vendor: Int
    let product: Int
    let page: Int
    let usage: Int
    let device: HIDIdentity?
}

struct LiveButton: Hashable {
    let deviceID: UInt64
    let page: Int
    let usage: Int
}

enum Gesture: String, Codable, CaseIterable {
    case single, double, triple, longPress, hold

    var label: AppText {
        switch self {
        case .single: "Single"
        case .double: "Double"
        case .triple: "Triple"
        case .longPress: "Long Press"
        case .hold: "Hold"
        }
    }

    static let clicks: [Gesture] = [.single, .double, .triple]
}

enum ActionType: String, Codable, CaseIterable {
    case tap, toggle, mirrorHold, sequence, disabled

    var label: AppText {
        switch self {
        case .tap: "Tap"
        case .toggle: "Toggle"
        case .mirrorHold: "Mirror Hold"
        case .sequence: "Sequence"
        case .disabled: "Disabled"
        }
    }
}

struct ActionStep: Codable, Hashable, Identifiable {
    var id = UUID()
    var delayMS = 150
    var shortcut: Shortcut?
}

struct Mapping: Codable, Identifiable, Hashable {
    var id = UUID()
    var source: ButtonSource
    var gesture: Gesture = .single
    var action: ActionType = .tap
    var shortcut: Shortcut?
    var enabled = true
    var appID = ""
    var preset: VoicePreset?
    var followUp: [ActionStep] = []
    var legacyToggleOnDown = false

    var canRun: Bool { enabled && action != .disabled && (preset != nil || shortcut != nil) }
    var valid: Bool {
        if gesture == .hold { return source.supportsDuration && (action == .mirrorHold || action == .disabled) }
        if gesture == .longPress && !source.supportsDuration { return false }
        return action != .mirrorHold
    }

    var normalizedApp: String { Self.normalizedAppID(appID) }

    static func normalizedAppID(_ appID: String) -> String {
        appID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

let modifierSideBits: [UInt16: UInt64] = [
    59: 0x01, 56: 0x02, 60: 0x04, 55: 0x08, 54: 0x10, 58: 0x20, 61: 0x40, 62: 0x2000,
]

let consumerUsageNames: [Int: String] = [
    0x30: "Power", 0xB0: "Play", 0xB1: "Pause", 0xB5: "Next Track", 0xB6: "Previous Track",
    0xB7: "Stop", 0xCD: "Play/Pause", 0xE2: "Mute", 0xE9: "Volume +", 0xEA: "Volume −",
    0x221: "Search", 0x223: "Home", 0x224: "Back",
]

private let phoneUsageNames: [Int: String] = [
    0x20: "Call", 0x2B: "Speakerphone", 0x2F: "Microphone Mute",
]

/// Modifier keys and the flag each one sets.
let modifierKeyFlag: [UInt16: CGEventFlags] = [
    54: .maskCommand, 55: .maskCommand,
    56: .maskShift, 60: .maskShift,
    58: .maskAlternate, 61: .maskAlternate,
    59: .maskControl, 62: .maskControl,
    63: .maskSecondaryFn,
]

func keyName(_ code: UInt16) -> String {
    let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
        29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "↩", 37: "L",
        38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
        47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
        54: "Right ⌘", 55: "Left ⌘", 56: "Left ⇧", 57: "⇪", 58: "Left ⌥", 59: "Left ⌃",
        60: "Right ⇧", 61: "Right ⌥", 62: "Right ⌃", 63: "fn",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        105: "F13", 106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
        114: "Help", 115: "Home", 116: "PgUp", 117: "⌦", 118: "F4", 119: "End",
        120: "F2", 121: "PgDn", 122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑",
        64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
    return names[code] ?? "Key \(code)"
}

/// Names for HID Keyboard page (0x07) usages.
func hidKeyName(_ u: Int) -> String? {
    switch u {
    case 0x04...0x1D: return String(UnicodeScalar(UInt8(0x41 + u - 0x04)))
    case 0x1E...0x26: return String(u - 0x1D)
    case 0x27: return "0"
    case 0x3A...0x45: return "F\(u - 0x39)"
    case 0x68...0x73: return "F\(u - 0x68 + 13)"
    default: break
    }
    let names: [Int: String] = [
        0x28: "Return", 0x29: "Esc", 0x2A: "Delete", 0x2B: "Tab", 0x2C: "Space", 0x2D: "-", 0x2E: "=",
        0x2F: "[", 0x30: "]", 0x31: "\\", 0x33: ";", 0x34: "'", 0x35: "`", 0x36: ",", 0x37: ".", 0x38: "/",
        0x49: "Insert", 0x4A: "Home", 0x4B: "Page Up", 0x4C: "Forward Delete", 0x4D: "End", 0x4E: "Page Down",
        0x4F: "→", 0x50: "←", 0x51: "↓", 0x52: "↑", 0x65: "Menu",
        0xE0: "Left ⌃", 0xE1: "Left ⇧", 0xE2: "Left ⌥", 0xE3: "Left ⌘",
        0xE4: "Right ⌃", 0xE5: "Right ⇧", 0xE6: "Right ⌥", 0xE7: "Right ⌘",
    ]
    return names[u]
}
