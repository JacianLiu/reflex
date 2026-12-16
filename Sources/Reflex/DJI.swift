import Foundation
import IOKit

struct DJIReceiver: Equatable, Identifiable {
    let id: UInt64
    let location: UInt32
    var settingsKey: String { "usb-\(location)" }
    static let vendor = 0x2CA3
    static let product = 0x4011

    static func matches(vendor: Int, product: Int, transport: String?) -> Bool {
        vendor == Self.vendor && product == Self.product && (transport == nil || transport?.lowercased() == "usb")
    }
}

struct Transmitter: Decodable, Equatable, Identifiable {
    let slot: Int
    let charging: Bool?
    let battery: Int?
    let level: Int?
    var id: Int { slot }
    /// DJI reports a coarse gauge from 1 (full) to 7 (about to shut off), with no percentages,
    /// so Reflex shows a word and a matching battery symbol instead of the raw band.
    var batteryStatus: (label: AppText, symbol: String)? {
        if charging == true { return ("Charging", "battery.100percent.bolt") }
        switch battery {
        case 1: return ("Full", "battery.100percent")
        case 2, 3: return ("Good", "battery.75percent")
        case 4, 5: return ("About half", "battery.50percent")
        case 6: return ("Low", "battery.25percent")
        case 7: return ("About to shut off", "battery.0percent")
        default: return nil
        }
    }
}

enum MonitorHealth: String, Decodable {
    case disabled, absent, probing, healthy, stale, accessFailed, unsupported, stopped

    var label: AppText {
        switch self {
        case .disabled: "Monitoring off"
        case .absent: "Receiver disconnected"
        case .probing: "Checking vendor status protocol…"
        case .healthy: "Receiving status"
        case .stale: "Status expired"
        case .accessFailed: "Vendor interface unavailable. Quit MicShift or DJI Mic Control and retry."
        case .unsupported: "No supported status stream detected. HID mapping remains available."
        case .stopped: "DJI helper stopped. Retrying…"
        }
    }
}

enum Availability: String {
    case unknown, absent, unavailable, available
}

struct DJIFrame: Decodable {
    let schemaVersion: Int
    let receiverPresent: Bool
    let health: MonitorHealth
    let protocolVersion: Int?
    let statusAgeMs: Int?
    let firmware: String?
    let model: String?
    let transmitters: [Transmitter]

    static func decode(_ line: Data) -> Self? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard line.count <= 8192, let value = try? decoder.decode(Self.self, from: line),
              value.schemaVersion == 1, value.transmitters.count <= 2,
              Set(value.transmitters.map(\.slot)).count == value.transmitters.count,
              value.transmitters.allSatisfy({
                  (1...2).contains($0.slot) && $0.battery.map { (1...7).contains($0) } != false
                      && $0.level.map { (0...255).contains($0) } != false
              }),
              value.statusAgeMs.map({ $0 >= 0 }) != false,
              value.firmware.map({ $0.count <= 32 && $0.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") } }) != false,
              value.model == nil || ["DJI Mic Mini", "DJI Mic Mini 2"].contains(value.model!),
              value.health != .healthy || (value.receiverPresent && [1, 2].contains(value.protocolVersion ?? 0)
                  && (0...1500).contains(value.statusAgeMs ?? -1)) else { return nil }
        return value
    }
}

struct ReceiverState: Equatable {
    var health: MonitorHealth = .probing
    var version: Int?
    var transmitters: [Transmitter] = []
    var firmware: String?
    var model: String?
    var lastStatus: Date?

    var availability: Availability {
        if health == .absent { return .absent }
        guard health == .healthy else { return .unknown }
        if transmitters.contains(where: { version == 1 || $0.charging == false }) { return .available }
        if version == 2 && transmitters.contains(where: { $0.charging == nil }) { return .unknown }
        return .unavailable
    }

    /// Transmitters whose battery the menu shows, in slot order. The receiver pairs at most two.
    var batteryTransmitters: [Transmitter] {
        guard health == .healthy else { return [] }
        return Array(transmitters.filter { $0.batteryStatus != nil }.sorted { $0.slot < $1.slot }.prefix(2))
    }

    var lowestBattery: Transmitter? {
        transmitters.filter { $0.battery != nil }.max { ($0.battery ?? 0) < ($1.battery ?? 0) }
    }

    func transmitter(_ slot: Int) -> Transmitter? { transmitters.first { $0.slot == slot } }
}

struct ReceiverSafety {
    private(set) var wasVerified = false
    private(set) var blocksMapping = false

    /// Returns true when pending gestures and virtual keys need to be cancelled.
    mutating func apply(_ state: ReceiverState) -> Bool {
        let before = blocksMapping
        if state.health == .healthy { wasVerified = true }
        switch state.health {
        case .disabled: blocksMapping = false
        case .healthy: blocksMapping = state.availability != .available
        case .absent: blocksMapping = true
        case .probing, .unsupported, .accessFailed, .stopped, .stale:
            blocksMapping = wasVerified
        }
        return blocksMapping && !before
    }
}

final class USBDiscovery {
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var watchdog: Timer?
    var onChange: (([DJIReceiver]) -> Void)?
    private var last: [DJIReceiver]?

    func start() {
        guard watchdog == nil else { return }
        if let port = IONotificationPortCreate(kIOMainPortDefault) {
            self.port = port
            IONotificationPortSetDispatchQueue(port, .main)
            for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                let status = IOServiceAddMatchingNotification(port, notification, matching(), { context, it in
                    USBDiscovery.drain(it)
                    Unmanaged<USBDiscovery>.fromOpaque(context!).takeUnretainedValue().refresh()
                }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
                if status == KERN_SUCCESS {
                    iterators.append(iterator)
                    Self.drain(iterator)
                }
            }
        }
        watchdog = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    private func matching() -> CFMutableDictionary {
        let dict = IOServiceMatching("IOUSBHostDevice")!
        let values = ["idVendor": DJIReceiver.vendor, "idProduct": DJIReceiver.product]
        (dict as NSMutableDictionary)["IOPropertyMatch"] = values
        return dict
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    func refresh() {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching(), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        var found: [DJIReceiver] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
                  let location = IORegistryEntryCreateCFProperty(service, "locationID" as CFString,
                       kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber else { continue }
            found.append(DJIReceiver(id: id, location: location.uint32Value))
        }
        found.sort { $0.id < $1.id }
        guard found != last else { return }
        last = found
        onChange?(found)
    }

    func stop() {
        watchdog?.invalidate()
        watchdog = nil
        iterators.forEach { IOObjectRelease($0) }
        iterators.removeAll()
        if let port { IONotificationPortDestroy(port) }
        port = nil
        last = nil
    }
}

/// Restricts the helper to the app bundle and bounds incremental IPC reads.
final class HelperProcess {
    private var process: Process?
    private var output: FileHandle?
    private var buffer = Data()
    private var generation = 0
    private let executable: URL?
    var onLine: ((Data) -> Void)?
    var onExit: ((Int32) -> Void)?
    var isRunning: Bool { process != nil }

    init(executable: URL? = Bundle.main.url(forAuxiliaryExecutable: "dji-link-monitor")) {
        self.executable = executable
    }

    func start(_ arguments: [String]) throws {
        stop()
        guard let url = executable else {
            throw CocoaError(.fileNoSuchFile)
        }
        let current = generation
        let process = Process()
        let pipe = Pipe()
        let handle = pipe.fileHandleForReading
        self.process = process
        output = handle
        process.executableURL = url
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        handle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                self.receive(data)
            }
        }
        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                // Readability may still have queued the last pipe write, especially
                // for one-shot discovery. Let EOF process those lines first.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    guard self.generation == current else { return }
                    self.stop()
                    self.onExit?(process.terminationStatus)
                }
            }
        }
        do { try process.run() }
        catch { stop(); throw error }
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { output?.readabilityHandler = nil; return }
        buffer.append(data)
        // The discovery inventory can contain several composite devices.
        if buffer.count > 256 * 1024 { stop(); onExit?(-1); return }
        while let newline = buffer.firstIndex(of: 10) {
            let line = Data(buffer[..<newline])
            buffer.removeSubrange(...newline)
            onLine?(line)
        }
    }

    func stop() {
        generation += 1
        output?.readabilityHandler = nil
        output = nil
        if let process, process.isRunning { process.terminate() }
        process = nil
        buffer.removeAll()
    }
}

final class DJISession {
    let receiver: DJIReceiver
    private(set) var state = ReceiverState()
    var onChange: ((ReceiverState) -> Void)?
    var onLevels: (([Int: Int]) -> Void)?
    private let helper = HelperProcess()
    private var watchdog: Timer?
    private var receiveAt = 0.0
    private var retryAt = 0.0
    private var retryDelay = 2.0
    private var lastStatusMono: Double?
    private var monitoring = false

    init(_ receiver: DJIReceiver) {
        self.receiver = receiver
        helper.onLine = { [weak self] in self?.receive($0) }
        helper.onExit = { [weak self] _ in self?.failed(.stopped) }
    }

    func setMonitoring(_ enabled: Bool) {
        guard enabled != monitoring else { return }
        monitoring = enabled
        if enabled {
            retryDelay = 2
            lastStatusMono = nil
            publish(ReceiverState())
            start()
            watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
        } else {
            watchdog?.invalidate()
            watchdog = nil
            helper.stop()
            onLevels?([:])
            publish(ReceiverState(health: .disabled))
        }
    }

    private func start() {
        receiveAt = ProcessInfo.processInfo.systemUptime
        do { try helper.start(["--monitor", String(receiver.id)]) }
        catch { failed(.stopped) }
    }

    private func receive(_ line: Data) {
        guard let frame = DJIFrame.decode(line) else { failed(.unsupported); return }
        if frame.health == .stale { failed(.stale); return }
        receiveAt = ProcessInfo.processInfo.systemUptime
        if frame.health == .healthy {
            retryDelay = 2
            lastStatusMono = receiveAt - Double(frame.statusAgeMs ?? 0) / 1000
        } else {
            lastStatusMono = nil
        }
        let sampled = lastStatusMono.map { Date().addingTimeInterval($0 - receiveAt) }
        let timestamp: Date? = sampled.map { date in
            if let old = state.lastStatus, date.timeIntervalSince(old) < 1 { return old }
            return date
        } ?? state.lastStatus
        let tx = frame.transmitters.map {
            Transmitter(slot: $0.slot, charging: frame.protocolVersion == 1 ? nil : $0.charging,
                        battery: $0.battery, level: nil)
        }
        onLevels?(frame.health == .healthy ? Dictionary(uniqueKeysWithValues: frame.transmitters.compactMap {
            transmitter in transmitter.level.map { (transmitter.slot, $0) }
        }) : [:])
        publish(ReceiverState(health: frame.health, version: frame.protocolVersion,
                              transmitters: tx,
                              firmware: frame.firmware, model: frame.model, lastStatus: timestamp))
    }

    private func check() {
        guard monitoring else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if helper.isRunning && (now - receiveAt > 3.25 || lastStatusMono.map({ now - $0 > 2.5 }) == true) {
            failed(.stale)
        } else if !helper.isRunning && now >= retryAt {
            start()
        }
    }

    private func failed(_ health: MonitorHealth) {
        helper.stop()
        lastStatusMono = nil
        retryAt = ProcessInfo.processInfo.systemUptime + retryDelay
        retryDelay = min(30, retryDelay * 2)
        onLevels?([:])
        publish(ReceiverState(health: health, version: state.version, lastStatus: state.lastStatus))
    }

    private func publish(_ value: ReceiverState) {
        guard value != state else { return }
        if value.health != state.health { Log.write("DJI monitor \(value.health.rawValue)") }
        state = value
        onChange?(value)
    }
}
