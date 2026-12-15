import CoreAudio
import Foundation

struct AudioInput: Equatable, Identifiable {
    let object: AudioDeviceID
    let uid: String
    let name: String
    let builtIn: Bool
    let usb: Bool
    var id: String { uid }

    var wirelessCandidate: Bool {
        let n = (name + " " + uid).lowercased()
        return usb && (n.contains("wireless mic rx") || n.contains("dji mic mini"))
    }
}

protocol AudioHardware: AnyObject {
    func inputs() -> [AudioInput]
    func defaultInput() -> String?
    func setDefaultInput(_ uid: String) throws
}

final class CoreAudioHardware: AudioHardware {
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private typealias Listener = (AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)
    private var listeners: [Listener] = []
    private var jackListeners: [AudioDeviceID: [Listener]] = [:]
    private var cached: [AudioInput] = []

    func start(onDevices: @escaping () -> Void, onDefault: @escaping () -> Void,
               onHeadphoneJack: @escaping (Bool) -> Void) {
        guard listeners.isEmpty else { return }
        let updateJack: () -> Void = { [weak self] in self?.updateHeadphoneJack(onHeadphoneJack) }
        listeners = [
            Self.listen(Self.system, Self.address(kAudioHardwarePropertyDevices)) {
                updateJack()
                onDevices()
            },
            Self.listen(Self.system, Self.address(kAudioHardwarePropertyDefaultInputDevice), onDefault),
            Self.listen(Self.system, Self.address(kAudioHardwarePropertyDefaultOutputDevice), updateJack),
        ].compactMap { $0 }
        updateJack()
    }

    func stop() {
        Self.unlisten(Self.system, listeners)
        listeners.removeAll()
        for (id, entries) in jackListeners { Self.unlisten(id, entries) }
        jackListeners.removeAll()
    }

    func inputs() -> [AudioInput] {
        guard let ids = Self.deviceIDs() else { return cached }
        cached = ids.compactMap { id in
            let scope = kAudioDevicePropertyScopeInput
            guard let uid = Self.string(id, kAudioDevicePropertyDeviceUID),
                  let name = Self.string(id, kAudioObjectPropertyName),
                  Self.scalar(id, kAudioDevicePropertyDeviceIsAlive) == 1,
                  Self.scalar(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope) != 0,
                  Self.scalar(id, kAudioDevicePropertyIsHidden) != 1,
                  Self.hasStreams(id, scope) else { return nil }
            let transport = Self.scalar(id, kAudioDevicePropertyTransportType)
            return AudioInput(object: id, uid: uid, name: name,
                              builtIn: transport == kAudioDeviceTransportTypeBuiltIn,
                              usb: transport == kAudioDeviceTransportTypeUSB)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return cached
    }

    func defaultInput() -> String? {
        let id = Self.scalar(Self.system, kAudioHardwarePropertyDefaultInputDevice)
        return id == 0 ? nil : Self.string(id, kAudioDevicePropertyDeviceUID)
    }

    func setDefaultInput(_ uid: String) throws {
        guard let device = cached.first(where: { $0.uid == uid }) else { throw RouteError.missing }
        var id = device.object
        var address = Self.address(kAudioHardwarePropertyDefaultInputDevice)
        let status = AudioObjectSetPropertyData(Self.system, &address, 0, nil,
                                                UInt32(MemoryLayout<AudioDeviceID>.size), &id)
        guard status == noErr else { throw RouteError.system(status) }
    }

    private func updateHeadphoneJack(_ handler: @escaping (Bool) -> Void) {
        guard !listeners.isEmpty, let ids = Self.deviceIDs() else { return }
        let scope = kAudioDevicePropertyScopeOutput
        let outputs = Set(ids.filter {
            Self.scalar($0, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBuiltIn && Self.hasStreams($0, scope)
        })
        for id in Set(jackListeners.keys).subtracting(outputs) {
            if let entries = jackListeners.removeValue(forKey: id) { Self.unlisten(id, entries) }
        }
        for id in outputs where jackListeners[id] == nil {
            jackListeners[id] = [Self.address(kAudioDevicePropertyJackIsConnected, scope),
                                 Self.address(kAudioDevicePropertyDataSource, scope),
                                 Self.address(kAudioDevicePropertyDeviceIsAlive)].compactMap { address in
                Self.listen(id, address) { [weak self] in self?.updateHeadphoneJack(handler) }
            }
        }
        handler(outputs.contains { id in
            guard Self.scalar(id, kAudioDevicePropertyDeviceIsAlive) == 1 else { return false }
            return Self.detectsHeadphones(
                jack: Self.readScalar(id, kAudioDevicePropertyJackIsConnected, scope),
                uid: Self.string(id, kAudioDevicePropertyDeviceUID),
                source: Self.scalar(id, kAudioDevicePropertyDataSource, scope)
            )
        })
    }

    static func detectsHeadphones(jack: UInt32?, uid: String?, source: UInt32) -> Bool {
        if let jack { return jack != 0 }
        // A separate, live headphone output appears on insertion on recent Macs.
        // Older Macs can instead switch the built-in output's data source.
        return uid == "BuiltInHeadphoneOutputDevice" || source == 0x6864_706E // 'hdpn'
    }

    private static func deviceIDs() -> [AudioDeviceID]? {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let stride = MemoryLayout<AudioDeviceID>.stride
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
              Int(size).isMultiple(of: stride), size < 65536 else { return nil }
        guard size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / stride)
        let status = ids.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, $0.baseAddress!)
        }
        return status == noErr ? Array(ids.prefix(Int(size) / stride)) : nil
    }

    private static func hasStreams(_ id: AudioDeviceID, _ scope: UInt32) -> Bool {
        var streams = address(kAudioDevicePropertyStreams, scope)
        var bytes: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr && bytes > 0
    }

    private static func listen(_ id: AudioObjectID, _ property: AudioObjectPropertyAddress,
                               _ handler: @escaping () -> Void) -> Listener? {
        var address = property
        let listener: AudioObjectPropertyListenerBlock = { _, _ in handler() }
        return AudioObjectAddPropertyListenerBlock(id, &address, .main, listener) == noErr ? (address, listener) : nil
    }

    private static func unlisten(_ id: AudioObjectID, _ entries: [Listener]) {
        for (var address, block) in entries {
            AudioObjectRemovePropertyListenerBlock(id, &address, .main, block)
        }
    }

    private static func address(_ selector: UInt32, _ scope: UInt32 = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func scalar(_ id: AudioObjectID, _ selector: UInt32,
                               _ scope: UInt32 = kAudioObjectPropertyScopeGlobal) -> UInt32 {
        readScalar(id, selector, scope) ?? 0
    }

    private static func readScalar(_ id: AudioObjectID, _ selector: UInt32, _ scope: UInt32) -> UInt32? {
        var address = address(selector, scope)
        var size: UInt32 = 4
        var result: UInt32 = 0
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &result) == noErr else { return nil }
        return result
    }

    private static func string(_ id: AudioObjectID, _ selector: UInt32) -> String? {
        var address = address(selector)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var result: CFString?
        let success = withUnsafeMutablePointer(to: &result) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0) == noErr
        }
        return success ? result as String? : nil
    }
}

enum RouteError: Error {
    case missing, system(OSStatus)
}

struct RouteStatus: Equatable {
    var current: String?
    var target: String?
    var reason: AppText = "Automatic switching off"
    var error: AppText?
    var manual = false
}

/// Changes the default input for one receiver and remembers the user's other input.
final class AudioRouter {
    private let audio: AudioHardware
    private(set) var devices: [AudioInput] = []
    private(set) var status = RouteStatus()
    private var settings = AudioSettings()
    private var receiver: String?
    private var availability: Availability = .unknown
    private var confirmed = false
    private var lastTrusted: Availability?
    private(set) var preferredInput: String?
    var wirelessInputs: Set<String> = []
    private var lastObservedInput: String?
    private var inventoried = false
    private var newlyAttached: [String: Double] = [:]
    private var previousInput: String?
    private var owned: String?
    private var expected: (uid: String, prior: String?, until: Double)?
    private var planned: (uid: String, reason: AppText, due: Double)?
    private var attempts = 0
    var nextDeadline: Double? { [planned?.due, expected?.until].compactMap { $0 }.min() }

    init(_ audio: AudioHardware, preferredInput: String? = nil) {
        self.audio = audio
        self.preferredInput = preferredInput
    }

    func refreshDevices(at time: Double) {
        let priorUIDs = Set(devices.map(\.uid))
        devices = audio.inputs()
        newlyAttached = newlyAttached.filter { time < $0.value && eligible($0.key) }
        if inventoried {
            // Core Audio's inventory and default-input notifications can arrive in either order.
            for device in devices where !priorUIDs.contains(device.uid) {
                newlyAttached[device.uid] = time + 1
            }
        }
        inventoried = true
        observeDefault(at: time)
        evaluate(at: time)
    }

    func observeDefault(at time: Double) {
        let current = audio.defaultInput()
        let prior = lastObservedInput
        status.current = current
        if current == nil || current.map(eligible) == true { lastObservedInput = current }
        if let expected {
            if current == expected.uid { self.expected = nil; return }
            if time < expected.until && current == expected.prior { return }
            self.expected = nil
            if current == expected.prior {
                owned = nil
                status.error = "Core Audio did not confirm the input change."
                if attempts < 3 { planned = (expected.uid, status.reason, time + 2) }
                return
            }
        }
        guard let current, current != prior, current != owned, eligible(current) else { return }
        let priorDisappeared = prior.map { !eligible($0) } == true
        let wasJustAttached = newlyAttached.removeValue(forKey: current).map { time < $0 } == true
        if priorDisappeared || wasJustAttached {
            owned = nil
            if priorDisappeared { status.manual = false }
            return
        }
        if isNonDJIInput(current, wireless: settings.wirelessUID), prior != nil || preferredInput == nil {
            preferredInput = current
        }
        guard settings.automatic, confirmed, prior != nil else { return }
        owned = nil
        previousInput = nil
        cancelPlan()
        status.manual = true
        status.reason = "Manual input selection. Waiting for a receiver state change."
        status.error = nil
    }

    func update(receiver: String?, settings: AudioSettings, availability: Availability, at time: Double) {
        if self.receiver != receiver || self.settings != settings {
            stop(at: time)
            self.receiver = receiver
            self.settings = settings
        }
        self.availability = availability
        if availability == .available || availability == .unavailable || availability == .absent {
            if let lastTrusted, lastTrusted != availability {
                status.manual = false
                cancelPlan()
            }
            lastTrusted = availability
            if availability != .absent { confirmed = true }
        }
        evaluate(at: time)
    }

    func resume(at time: Double) {
        status.manual = false
        cancelPlan()
        evaluate(at: time)
    }

    private func eligible(_ uid: String) -> Bool { !uid.isEmpty && devices.contains { $0.uid == uid } }

    private func isNonDJIInput(_ uid: String, wireless: String) -> Bool {
        uid != wireless && !wirelessInputs.contains(uid) && devices.contains { $0.uid == uid && !$0.wirelessCandidate }
    }

    func fallbackInput(for policy: AudioSettings) -> String? {
        if !policy.fallbackUID.isEmpty {
            return policy.fallbackUID != policy.wirelessUID && eligible(policy.fallbackUID) ? policy.fallbackUID : nil
        }
        if let preferredInput, isNonDJIInput(preferredInput, wireless: policy.wirelessUID) { return preferredInput }
        return devices.first { $0.builtIn && $0.uid != policy.wirelessUID }?.uid
    }

    private func evaluate(at time: Double) {
        guard settings.automatic && settings.monitoring, receiver != nil else { return }
        guard !status.manual else { return }
        guard !settings.wirelessUID.isEmpty else { return }
        guard let fallback = fallbackInput(for: settings) else {
            cancelPlan()
            status.reason = "Choose valid wireless and fallback inputs."
            status.error = "The selected fallback input is unavailable or matches the wireless input."
            return
        }

        let target: String
        let reason: AppText
        switch availability {
        case .available:
            target = settings.wirelessUID
            reason = "A transmitter is available."
        case .unavailable, .absent:
            guard confirmed else { return }
            target = fallback
            reason = availability == .absent ? "Receiver removed." : "No transmitter is available."
        case .unknown:
            guard owned == settings.wirelessUID, status.current == owned else {
                cancelPlan()
                status.reason = "Waiting for trustworthy DJI status."
                return
            }
            target = fallback
            reason = "Receiver status unavailable. Returning to the fallback input."
        }
        status.target = target
        status.reason = reason
        guard eligible(target) else { planned = nil; status.error = "The target input is missing."; return }
        guard status.current != target else { planned = nil; status.error = nil; attempts = 0; return }
        guard expected?.uid != target, planned?.uid != target, attempts < 3 else { return }
        planned = (target, reason, time + 0.3)
    }

    func advance(to time: Double) {
        if let expected, time >= expected.until { observeDefault(at: time) }
        guard let planned, time >= planned.due else { return }
        self.planned = nil
        observeDefault(at: time)
        guard !status.manual, eligible(planned.uid), status.current != planned.uid, status.target == planned.uid else { return }
        do {
            attempts += 1
            if previousInput == nil, let preferredInput, isNonDJIInput(preferredInput, wireless: settings.wirelessUID) {
                previousInput = preferredInput
            }
            try audio.setDefaultInput(planned.uid)
            owned = planned.uid
            expected = (planned.uid, status.current, time + 1)
            status.error = nil
            observeDefault(at: time)
            Log.write("Default input changed by Reflex")
        } catch {
            status.error = "Core Audio could not change the default input. Attempt \(attempts) of 3."
            Log.write("Default input change failed")
            if attempts < 3 { self.planned = (planned.uid, planned.reason, time + 2) }
        }
    }

    func suspend() {
        planned = nil
        expected = nil
    }

    private func cancelPlan() {
        planned = nil
        status.target = nil
        attempts = 0
    }

    func stop(at time: Double) {
        let current = audio.defaultInput()
        if settings.restoreOnStop, let owned, current == owned,
           let previousInput, previousInput != current, eligible(previousInput) {
            do { try audio.setDefaultInput(previousInput) }
            catch { Log.write("Could not restore the previous default input") }
        }
        settings = AudioSettings()
        confirmed = false
        lastTrusted = nil
        owned = nil
        expected = nil
        previousInput = nil
        cancelPlan()
        status = RouteStatus(current: audio.defaultInput())
    }
}
