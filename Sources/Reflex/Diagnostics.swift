import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

struct DiscoveryCandidate: Decodable, Identifiable {
    let selection: String
    let vendorID: Int
    let productID: Int
    let deviceVersion: Int
    let serialRedacted: Bool
    let captureSupported: Bool
    let interfaces: [DiscoveryInterface]
    var id: String { selection }
    var label: AppText { "USB \(String(format: "%04X:%04X", vendorID, productID)) · \(interfaces.count) interfaces" }

    private enum CodingKeys: String, CodingKey {
        case selection, interfaces
        case vendorID = "vendor_id", productID = "product_id", deviceVersion = "device_version"
        case serialRedacted = "serial_redacted", captureSupported = "capture_supported"
    }
}

struct DiscoveryInterface: Codable {
    let number: Int
    let alternate_setting: Int
    let `class`: Int
    let subclass: Int
    let `protocol`: Int
    let endpoints: [DiscoveryEndpoint]
}

struct DiscoveryEndpoint: Codable {
    let address: Int
    let direction: String
    let transfer_type: String
    let max_packet_size: Int
    let interval: Int
}

struct DiagnosticPacket: Codable {
    let interface: Int
    let endpoint: Int
    let length: Int
    let data_hex: String
    let elapsed_ms: Int

    static func sanitize(_ raw: [String: Any], since: Int) -> DiagnosticPacket? {
        guard let endpoint = raw["endpoint"] as? Int, (0x81...0x8F).contains(endpoint),
              let interface = raw["interface"] as? Int, (0...255).contains(interface),
              let length = raw["length"] as? Int, (1...1024).contains(length),
              let time = raw["timestamp_ms"] as? Int, time >= since, time - since <= 120_000,
              let hex = raw["data_hex"] as? String, hex.utf8.count == length * 2 else { return nil }
        let chars = Array(hex.utf8)
        var bytes: [UInt8] = []
        for index in stride(from: 0, to: chars.count, by: 2) {
            guard let a = nibble(chars[index]), let b = nibble(chars[index + 1]) else { return nil }
            bytes.append(a << 4 | b)
        }
        // Known v1 status includes serial fields. v2 record transfers may include
        // identity. Keep only their shape, including when a read contains several frames.
        if bytes.indices.contains(where: { i in
            guard i + 11 < bytes.count, bytes[i] == 0x55, bytes[i + 2] == 4 else { return false }
            return bytes[i + 11] == 0 || (bytes[i + 11] == 3 && ![54, 86, 118].contains(bytes[i + 1]))
        }) {
            bytes = Array(repeating: 0, count: length)
        } else {
            var start: Int?
            for index in 0...bytes.count {
                if index < bytes.count && (0x20...0x7E).contains(bytes[index]) {
                    if start == nil { start = index }
                } else if let first = start {
                    if index - first >= 6 { bytes.replaceSubrange(first..<index, with: repeatElement(0, count: index - first)) }
                    start = nil
                }
            }
        }
        return DiagnosticPacket(interface: interface, endpoint: endpoint, length: length,
                                data_hex: bytes.map { String(format: "%02x", $0) }.joined(),
                                elapsed_ms: time - since)
    }

    private static func nibble(_ value: UInt8) -> UInt8? {
        if (48...57).contains(value) { return value - 48 }
        if (97...102).contains(value) { return value - 87 }
        return nil
    }
}

enum DiagnosticMarker: String, Codable, CaseIterable {
    case connected = "Connected"
    case charging = "Placed in charger"
    case poweredOff = "Powered off"
    case disconnected = "Disconnected"
    case reconnected = "Reconnected"
}

struct DiagnosticReport: Encodable {
    struct Mark: Codable {
        let event: DiagnosticMarker
        let elapsed_ms: Int
    }
    let schema_version = 1
    let vendor_id: Int
    let product_id: Int
    let device_version: Int
    let interfaces: [DiscoveryInterface]
    var markers: [Mark] = []
    var packets: [DiagnosticPacket] = []

    init(_ candidate: DiscoveryCandidate) {
        vendor_id = candidate.vendorID
        product_id = candidate.productID
        device_version = candidate.deviceVersion
        interfaces = candidate.interfaces
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

@Observable
final class DiagnosticController {
    private(set) var candidates: [DiscoveryCandidate] = []
    private(set) var capturing: String?
    private(set) var packetCount = 0
    private(set) var message: AppText?
    private(set) var preview = ""
    var showSignalLevels = false {
        didSet { if !showSignalLevels { signalLevels.removeAll() } }
    }
    private(set) var signalLevels: [UInt64: [Int: Int]] = [:]
    var onCaptureChanged: (() -> Void)?
    private let helper = HelperProcess()
    private var report: DiagnosticReport?
    private var startedAt: Int?
    private var startedMono = 0.0

    func receiveLevels(_ levels: [Int: Int], receiver: UInt64) {
        guard showSignalLevels else { return }
        if levels.isEmpty { signalLevels.removeValue(forKey: receiver) }
        else if signalLevels[receiver] != levels { signalLevels[receiver] = levels }
    }

    func scan() {
        guard capturing == nil else { return }
        candidates = []
        message = "Checking USB descriptors…"
        helper.onLine = { [weak self] line in
            guard let self, let items = try? JSONDecoder().decode([DiscoveryCandidate].self, from: line) else { return }
            self.candidates = items.filter(\.captureSupported)
            self.message = self.candidates.isEmpty ? "No audio device with a readable vendor interface was found." : nil
        }
        helper.onExit = { [weak self] code in
            if code != 0 { self?.message = "USB discovery failed. Verify the bundled helper and reconnect the device." }
        }
        do { try helper.start(["--list-discovery-devices"]) }
        catch { message = "The bundled protocol helper is unavailable." }
    }

    func start(_ candidate: DiscoveryCandidate) {
        guard capturing == nil else { return }
        capturing = candidate.id
        report = DiagnosticReport(candidate)
        packetCount = 0
        preview = ""
        message = "Reading vendor status. Add markers as you change the device state."
        startedMono = ProcessInfo.processInfo.systemUptime
        onCaptureChanged?()
        helper.onLine = { [weak self] line in self?.consume(line) }
        helper.onExit = { [weak self] code in
            self?.finish(code == 0 ? "Capture finished." : "Capture ended. The device or vendor interface may be unavailable.")
        }
        do { try helper.start(["--capture-discovery", candidate.id]) }
        catch { finish("The bundled protocol helper is unavailable.") }
    }

    func mark(_ event: DiagnosticMarker) {
        guard capturing != nil, let count = report?.markers.count, count < 100 else { return }
        report?.markers.append(.init(event: event,
            elapsed_ms: Int((ProcessInfo.processInfo.systemUptime - startedMono) * 1000)))
    }

    private func consume(_ line: Data) {
        guard capturing != nil, line.count <= 8192,
              let fields = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let kind = fields["kind"] as? String else { return }
        switch kind {
        case "capture_started":
            guard fields["schema_version"] as? Int == 1 else {
                finish("Discovery protocol version is unsupported.")
                return
            }
            startedAt = fields["timestamp_ms"] as? Int
        case "packet":
            guard packetCount < 400, let startedAt,
                  let packet = DiagnosticPacket.sanitize(fields, since: startedAt) else { return }
            report?.packets.append(packet)
            packetCount += 1
            if packetCount == 400 { finish("Packet limit reached.") }
        case "capture_error":
            message = "A vendor interface could not be read. Close other device control apps and retry."
        default: break
        }
    }

    func stop() {
        if capturing != nil { finish("Capture stopped.") }
        else { helper.stop() }
    }

    private func finish(_ message: AppText) {
        helper.stop()
        capturing = nil
        startedAt = nil
        self.message = message
        if let data = try? report?.json() { preview = String(decoding: data, as: UTF8.self) }
        onCaptureChanged?()
    }

    func export(language: AppLanguage) {
        guard capturing == nil, let data = try? report?.json() else { return }
        let panel = NSSavePanel()
        panel.title = language("Export JSON Locally…")
        panel.prompt = language("Save")
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Reflex-Diagnostics.json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do { try data.write(to: url, options: .atomic); self.message = "Diagnostic report saved locally." }
            catch { self.message = "The report could not be saved." }
        }
    }
}
