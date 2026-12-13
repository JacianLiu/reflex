import Foundation

enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Reflex.log")
    private static let lock = NSLock()
    private static let limit = 256 * 1024

    static func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let line = "\(Date().formatted(.iso8601)) \(message.prefix(600))\n"
        let data = Data(line.utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            if let offset = try? handle.seekToEnd(), offset + UInt64(data.count) > limit {
                try? handle.truncate(atOffset: 0)
                try? handle.seek(toOffset: 0)
            }
            try? handle.write(contentsOf: data)
        } else {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    static func recent() -> String {
        lock.lock()
        defer { lock.unlock() }
        let data = (try? Data(contentsOf: url)) ?? Data()
        return String(decoding: data.suffix(12_000), as: UTF8.self)
    }

    static func localized(_ snapshot: String, language: AppLanguage) -> String {
        guard language != .english else { return snapshot }
        return snapshot.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            guard let separator = line.firstIndex(of: " ") else { return String(line) }
            let message = String(line[line.index(after: separator)...])
            return line[...separator] + localizedMessage(message, language: language)
        }.joined(separator: "\n")
    }

    private static func localizedMessage(_ message: String, language: AppLanguage) -> String {
        let monitor = "DJI monitor "
        if message.hasPrefix(monitor), let health = MonitorHealth(rawValue: String(message.dropFirst(monitor.count))) {
            return language("DJI monitor \(language(health.label))")
        }
        let transmitter = "DJI transmitter availability: "
        if message.hasPrefix(transmitter),
           let state = Availability(rawValue: String(message.dropFirst(transmitter.count))) {
            let label: AppText = switch state {
            case .unknown: "Unknown"
            case .absent: "Receiver disconnected"
            case .unavailable: "Unavailable"
            case .available: "Available"
            }
            return language("DJI transmitter availability: \(language(label))")
        }
        let hid = "HID interface open="
        if message.hasPrefix(hid) {
            let fields = message.dropFirst(hid.count).components(separatedBy: " exclusive=")
            if fields.count == 2, let opened = Bool(fields[0]), let seized = Bool(fields[1]) {
                return language("HID interface open=\(language(opened ? "Yes" : "No")) exclusive=\(language(seized ? "Yes" : "No"))")
            }
        }
        return language(AppText(message))
    }

    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: url)
    }
}
