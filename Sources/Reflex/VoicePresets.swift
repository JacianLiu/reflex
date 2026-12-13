import CoreGraphics
import Foundation

enum VoicePreset: String, Codable, CaseIterable, Identifiable {
    case openLess, codexVoice, codexHold, codexToggle, claudeEntry, claudeDictation
    case hermes, wisprHandsFree, wisprDoubleOption, macDictation, focusedVoice

    var id: Self { self }

    var label: AppText {
        switch self {
        case .openLess: "OpenLess · Right Option"
        case .codexVoice: "Codex Voice Chat"
        case .codexHold: "Codex Hold to Dictate"
        case .codexToggle: "Codex Toggle Dictation"
        case .claudeEntry: "Claude Quick Entry"
        case .claudeDictation: "Claude Voice Dictation"
        case .hermes: "Hermes Voice Mode"
        case .wisprHandsFree: "Wispr Flow Hands-free"
        case .wisprDoubleOption: "Wispr Flow Double Option"
        case .macDictation: "macOS Dictation"
        case .focusedVoice: "Focused App Voice"
        }
    }

    var linked: Bool {
        [.codexVoice, .codexHold, .codexToggle, .claudeEntry, .claudeDictation].contains(self)
    }

    var defaultAction: ActionType {
        switch self {
        case .codexHold, .focusedVoice: .toggle
        case .claudeEntry, .wisprDoubleOption, .macDictation: .sequence
        default: .tap
        }
    }

    var defaults: [Shortcut] {
        switch self {
        case .openLess: [Shortcut(keyCode: 61, modifiers: 0)]
        case .codexHold: [Shortcut(keyCode: 2, modifiers: CGEventFlags([.maskControl, .maskShift]).rawValue)]
        case .hermes: [Shortcut(keyCode: 11, modifiers: CGEventFlags.maskControl.rawValue)]
        case .wisprHandsFree: [Shortcut(keyCode: 49, modifiers: CGEventFlags.maskSecondaryFn.rawValue)]
        case .wisprDoubleOption, .claudeEntry: Array(repeating: Shortcut(keyCode: 58, modifiers: 0), count: 2)
        case .macDictation: Array(repeating: Shortcut(keyCode: 63, modifiers: 0), count: 2)
        default: []
        }
    }
}

enum LinkedStatus: String {
    case loaded = "Linked shortcut loaded"
    case missing = "Configuration file missing"
    case unreadable = "Configuration file is unreadable"
    case invalid = "Configuration or shortcut format is invalid"
    case unset = "Shortcut not configured"
    case off = "Shortcut explicitly turned off"
}

struct LinkedShortcut {
    var status: LinkedStatus
    var keys: [Shortcut] = []
}

final class VoiceSettings {
    private let codex: URL
    private let claude: URL
    private(set) var linked: [VoicePreset: LinkedShortcut] = [:]
    private var cached: [URL: FileStamp] = [:]

    private struct FileStamp: Equatable {
        var date: Date?
        var size: UInt64?
        var inode: UInt64?
    }

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        codex = home.appendingPathComponent(".codex/keybindings.json")
        claude = home.appendingPathComponent("Library/Application Support/Claude/config.json")
    }

    @discardableResult
    func refresh(force: Bool = false) -> Bool {
        let items: [(URL, [VoicePreset])] = [
            (codex, [.codexVoice, .codexHold, .codexToggle]),
            (claude, [.claudeEntry, .claudeDictation]),
        ]
        var changed = false
        for (url, presets) in items {
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let stamp = FileStamp(date: attrs?[.modificationDate] as? Date,
                                  size: (attrs?[.size] as? NSNumber)?.uint64Value,
                                  inode: (attrs?[.systemFileNumber] as? NSNumber)?.uint64Value)
            guard force || cached[url] != stamp else { continue }
            cached[url] = stamp
            changed = true
            let result = Self.read(url)
            for preset in presets {
                switch result {
                case let .success(root): linked[preset] = Self.parse(preset, root: root)
                case let .failure(error): linked[preset] = LinkedShortcut(status: error.status)
                }
            }
        }
        return changed
    }

    private struct ReadError: Error { let status: LinkedStatus }

    private static func read(_ url: URL) -> Result<Any, ReadError> {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let cap = 512 * 1024
            let data = try handle.read(upToCount: cap + 1) ?? Data()
            guard data.count <= cap, let json = try? JSONSerialization.jsonObject(with: data) else {
                return .failure(ReadError(status: .invalid))
            }
            return .success(json)
        } catch {
            let failure = error as NSError
            let missing = (failure.domain == NSCocoaErrorDomain &&
                [CocoaError.fileNoSuchFile.rawValue, CocoaError.fileReadNoSuchFile.rawValue].contains(failure.code))
                || (failure.domain == NSPOSIXErrorDomain && failure.code == Int(POSIXErrorCode.ENOENT.rawValue))
            return .failure(ReadError(status: missing ? .missing : .unreadable))
        }
    }

    static func parse(_ preset: VoicePreset, root: Any) -> LinkedShortcut {
        var value: Any?
        switch preset {
        case .codexVoice, .codexHold, .codexToggle:
            guard let list = root as? [[String: Any]] else { return LinkedShortcut(status: .invalid) }
            let commands: [VoicePreset: String] = [
                .codexVoice: "realtimeVoice", .codexHold: "globalDictationHold", .codexToggle: "globalDictationToggle",
            ]
            guard let binding = list.first(where: { $0["command"] as? String == commands[preset] }) else {
                return LinkedShortcut(status: .unset)
            }
            value = binding["key"] ?? NSNull()
        case .claudeEntry, .claudeDictation:
            guard let config = root as? [String: Any] else { return LinkedShortcut(status: .invalid) }
            guard let preferences = config["preferences"] else { return LinkedShortcut(status: .unset) }
            guard let prefs = preferences as? [String: Any] else { return LinkedShortcut(status: .invalid) }
            value = prefs[preset == .claudeEntry ? "quickEntryShortcut" : "quickEntryDictationShortcut"]
            if let dictionary = value as? [String: Any] { value = dictionary["accelerator"] }
        default: return LinkedShortcut(status: .unset)
        }
        guard let value else { return LinkedShortcut(status: .unset) }
        if value is NSNull { return LinkedShortcut(status: .off) }
        guard let text = value as? String, text.count <= 120 else { return LinkedShortcut(status: .invalid) }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["off", "", "disabled"].contains(key) { return LinkedShortcut(status: .off) }
        let keys: [Shortcut]
        switch key {
        case "double-tap-option": keys = VoicePreset.wisprDoubleOption.defaults
        case "capslock", "caps-lock": keys = [Shortcut(keyCode: 57, modifiers: 0)]
        case "double-tap-capslock", "double-tap-caps-lock":
            keys = Array(repeating: Shortcut(keyCode: 57, modifiers: 0), count: 2)
        default: keys = accelerator(key).map { [$0] } ?? []
        }
        return LinkedShortcut(status: keys.isEmpty ? .invalid : .loaded, keys: keys)
    }

    static func accelerator(_ text: String) -> Shortcut? {
        let tokens = text.lowercased().split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let modifierCodes: [String: UInt16] = [
            "cmd": 55, "command": 55, "meta": 55, "super": 55, "commandorcontrol": 55, "cmdorctrl": 55,
            "ctrl": 59, "control": 59, "alt": 58, "option": 58, "shift": 56, "fn": 63, "function": 63,
            "rightoption": 61, "leftoption": 58, "rightalt": 61, "leftalt": 58,
            "rightcommand": 54, "leftcommand": 55, "rightcontrol": 62, "leftcontrol": 59,
            "rightshift": 60, "leftshift": 56,
        ]
        let aliases: [String: String] = [
            "return": "↩", "enter": "↩", "escape": "⎋", "esc": "⎋", "tab": "⇥", "backspace": "⌫",
            "delete": "⌦", "backslash": "\\", "up": "↑", "down": "↓", "left": "←", "right": "→",
            "arrowup": "↑", "arrowdown": "↓", "arrowleft": "←", "arrowright": "→",
            "pageup": "pgup", "pagedown": "pgdn", "spacebar": "space", "capslock": "⇪",
        ]
        guard let last = tokens.last, !last.isEmpty else { return nil }
        let normalized = last.replacingOccurrences(of: " ", with: "")
        let code = modifierCodes[normalized] ?? (0...126).map(UInt16.init).first {
            keyName($0).lowercased() == (aliases[normalized] ?? normalized) && !normalized.hasPrefix("key ")
        }
        guard let code else { return nil }
        var flags = CGEventFlags()
        var sides: [UInt16] = []
        for token in tokens.dropLast() {
            let token = token.replacingOccurrences(of: " ", with: "")
            guard let modifier = modifierCodes[token], let flag = modifierKeyFlag[modifier] else { return nil }
            flags.insert(flag)
            if token.hasPrefix("right") || token.hasPrefix("left") { sides.append(modifier) }
        }
        return Shortcut(keyCode: code, modifiers: flags.rawValue, modifierSides: sides.isEmpty ? nil : sides)
    }

    func effectiveRules(_ mappings: [Mapping], frontmost: String, latched: [ActiveRule],
                        dictationFallback: Bool) -> [Gesture: ActiveRule] {
        let app = frontmost.lowercased()
        let eligible = mappings.filter { $0.enabled && $0.valid }
        var chosen: [Gesture: ActiveRule] = [:]
        var matchedApp: Set<Gesture> = []
        for gesture in Gesture.allCases {
            if let active = latched.first(where: { item in eligible.contains { $0.id == item.id && $0.gesture == gesture } }) {
                chosen[gesture] = active
                continue
            }
            let preferred = eligible.first { $0.gesture == gesture && !$0.normalizedApp.isEmpty && $0.normalizedApp == app }
            let global = eligible.first { $0.gesture == gesture && $0.normalizedApp.isEmpty }
            if let mapping = preferred ?? global, mapping.canRun,
               let rule = resolve(mapping, app: app, dictationFallback: dictationFallback) {
                chosen[gesture] = rule
                if preferred != nil { matchedApp.insert(gesture) }
            }
        }
        if let legacy = chosen[.single], legacy.legacyToggleOnDown,
           matchedApp.isEmpty || matchedApp.contains(.single) { return [.single: legacy] }
        if let held = chosen[.hold] {
            if let active = Gesture.clicks.first(where: { gesture in
                guard let item = chosen[gesture] else { return false }
                return latched.contains(item)
            }), let item = chosen[active] { return [active: item] }
            if !matchedApp.isEmpty && !matchedApp.contains(.hold) { chosen[.hold] = nil }
            else { return [.hold: held] }
        }
        return chosen
    }

    func resolve(_ mapping: Mapping, app: String, dictationFallback: Bool) -> ActiveRule? {
        var keys = mapping.shortcut.map { [$0] } ?? []
        var action = mapping.action
        if let preset = mapping.preset {
            if preset == .focusedVoice {
                let candidate: VoicePreset? = switch app {
                case "com.openai.codex": .codexHold
                case "com.anthropic.claudefordesktop": .claudeDictation
                case "com.nousresearch.hermes": .hermes
                default: nil
                }
                if let candidate {
                    let resolved = shortcuts(for: candidate)
                    if !resolved.isEmpty {
                        keys = resolved
                        if mapping.action == .toggle && candidate != .codexHold { action = .tap }
                    } else if keys.isEmpty && dictationFallback {
                        keys = VoicePreset.macDictation.defaults
                        action = .sequence
                    }
                } else if keys.isEmpty && dictationFallback {
                    keys = VoicePreset.macDictation.defaults
                    action = .sequence
                }
            } else {
                let resolved = shortcuts(for: preset)
                if !resolved.isEmpty { keys = resolved }
            }
        }
        guard let first = keys.first, action != .disabled else { return nil }
        let steps = keys.dropFirst().map { ActionStep(delayMS: 100, shortcut: $0) }
        return ActiveRule(id: mapping.id, action: keys.count > 1 && action == .tap ? .sequence : action,
                          shortcut: first, followUp: steps + mapping.followUp,
                          legacyToggleOnDown: mapping.legacyToggleOnDown)
    }

    private func shortcuts(for preset: VoicePreset) -> [Shortcut] {
        if let binding = linked[preset] {
            if binding.status == .off { return [] }
            if binding.status == .loaded { return binding.keys }
        }
        return preset.defaults
    }
}

enum OpenLessExample {
    static func applying(to mappings: [Mapping], source: ButtonSource) -> [Mapping] {
        let examples: [(Gesture, Shortcut)] = [
            (.single, Shortcut(keyCode: 61, modifiers: 0)),
            (.double, Shortcut(keyCode: 42, modifiers: CGEventFlags.maskAlternate.rawValue)),
            (.triple, Shortcut(keyCode: 36, modifiers: CGEventFlags.maskCommand.rawValue)),
        ]
        var updated = mappings
        for (gesture, shortcut) in examples {
            if let index = updated.firstIndex(where: {
                $0.source.group == source.group && $0.gesture == gesture && $0.normalizedApp.isEmpty
            }) {
                let current = updated[index]
                if current.enabled && current.action == .tap && current.shortcut == nil
                    && current.preset == nil && current.followUp.isEmpty {
                    updated[index].shortcut = shortcut
                }
            } else {
                updated.append(Mapping(source: source, gesture: gesture, shortcut: shortcut))
            }
        }
        return updated
    }
}
