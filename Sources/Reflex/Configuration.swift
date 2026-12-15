import Foundation

struct AudioSettings: Codable, Equatable {
    var monitoring = true
    var automatic = false
    var wirelessUID = ""
    var fallbackUID = ""
    var restoreOnStop = true
}

struct Configuration: Codable, Equatable {
    static let defaultMultiPressMS = 200
    static let multiPressRange = 10...800
    static let multiPressPresets = [10, 20, 30, 50, 100, 150, 200, 250, 300, 420, 600, 800]

    var schemaVersion = 2
    var mappings: [Mapping] = []
    var enabled = true
    var multiPressMS = Self.defaultMultiPressMS
    var toggleLimitSeconds = 0
    var dictationFallback = false
    var receiverAudio: [String: AudioSettings] = [:]
    var automaticUpdateChecks = false
    var preferredInputUID: String?

    func multiPressWindow(for source: ButtonSource) -> Int {
        min(Self.multiPressRange.upperBound, max(Self.multiPressRange.lowerBound, source.multiPressMS ?? multiPressMS))
    }
}

final class ConfigurationStore {
    private struct LegacyMapping: Decodable {
        let id: UUID
        let source: ButtonSource
        let shortcut: Shortcut?
        let mode: String
        let enabled: Bool

        var migrated: Mapping {
            let gesture: Gesture = switch mode {
            case "doubleTap": .double
            case "longPress": .longPress
            case "hold": .hold
            default: .single
            }
            let action: ActionType = switch mode {
            case "hold": .mirrorHold
            case "toggle": .toggle
            default: .tap
            }
            return Mapping(id: id, source: source, gesture: gesture, action: action,
                           shortcut: shortcut, enabled: enabled, legacyToggleOnDown: mode == "toggle")
        }
    }

    let url: URL
    private let defaults: UserDefaults
    private(set) var issue: AppText?
    private var canSave = true

    init(url: URL? = nil, defaults: UserDefaults = .standard) {
        self.url = url ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Reflex/config.json")
        self.defaults = defaults
    }

    func load() -> Configuration {
        do {
            let data = try Data(contentsOf: url)
            let config = try JSONDecoder().decode(Configuration.self, from: data)
            guard config.schemaVersion == 2 else { throw CocoaError(.fileReadUnknown) }
            return config
        } catch CocoaError.fileReadNoSuchFile {
            var config = Configuration()
            config.enabled = defaults.object(forKey: "enabled") as? Bool ?? true
            if let data = defaults.data(forKey: "mappings") {
                do {
                    config.mappings = try JSONDecoder().decode([LegacyMapping].self, from: data).map(\.migrated)
                    config.multiPressMS = 300
                    save(config)
                } catch {
                    issue = "VibeKey settings could not be migrated. The original preferences are preserved."
                }
            }
            return config
        } catch {
            canSave = false
            issue = "Reflex configuration could not be read. The file is preserved at \(url.path)."
            return Configuration()
        }
    }

    func save(_ config: Configuration) {
        guard canSave else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(config).write(to: url, options: [.atomic])
            issue = nil
        } catch {
            issue = "Reflex could not save settings. Check access to the configuration folder."
        }
    }
}
