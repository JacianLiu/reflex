import CryptoKit
import Foundation
import IOKit.hid

struct ButtonEvent {
    let source: ButtonSource
    let pressed: Bool
    let deviceID: UInt64
    var key: LiveButton { LiveButton(deviceID: deviceID, page: source.usagePage, usage: source.usage) }
}

final class HIDMonitor {
    final class Device {
        let ref: IOHIDDevice
        let vendorID: Int
        let productID: Int
        let name: String
        let registryID: UInt64
        let identity: HIDIdentity
        private let previousAnchor: String?
        var seized = false
        var opened = false
        var seizeRefused = false
        private var pressed: [Int: Set<IOHIDElementCookie>] = [:]
        private var supported: [Int: Bool] = [:]
        private var describedButtons: Set<ButtonSource>?
        private var observedButtons: Set<ButtonSource> = []

        var isDJI: Bool { DJIReceiver.matches(vendor: vendorID, product: productID, transport: identity.transport) }
        var canSeize: Bool { identity.primaryPage == 0x0C || identity.primaryPage == 0x0B }
        var shortOnly: Bool { isDJI || (name == "Free3-P" && identity.transport.lowercased().contains("bluetooth")) }

        init(ref: IOHIDDevice) {
            self.ref = ref
            vendorID = Self.int(ref, kIOHIDVendorIDKey)
            productID = Self.int(ref, kIOHIDProductIDKey)
            name = Self.string(ref, kIOHIDProductKey) ?? "HID Device"
            let service = IOHIDDeviceGetService(ref)
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &id)
            registryID = id
            let transport = Self.string(ref, kIOHIDTransportKey) ?? "Unknown"
            let hidLocation = Self.int(ref, kIOHIDLocationIDKey)
            let location = UInt32(truncatingIfNeeded: hidLocation != 0 ? hidLocation : Self.registryNumber(service, "locationID") ?? 0)
            let serial = Self.string(ref, kIOHIDSerialNumberKey).flatMap { $0.isEmpty ? nil : $0 }
            let address = Self.string(ref, "DeviceAddress").flatMap { $0.isEmpty ? nil : $0 }
            let direct = Self.identifier(serial) ?? Self.identifier(address)
            let parentKey: String? = switch transport.lowercased() {
            case "usb": "USB Serial Number"
            case let value where value.contains("bluetooth"): "DeviceAddress"
            default: nil
            }
            let inherited = parentKey.flatMap { Self.identifier(Self.registryProperty(service, $0) as? String) }
            let portAnchor = location != 0 ? "port-\(location)" : "shared"
            let anchor = (direct ?? inherited).map(Self.deviceAnchor) ?? portAnchor
            let legacy = (serial ?? address).map(Self.deviceAnchor) ?? portAnchor
            previousAnchor = anchor != legacy ? legacy : nil
            identity = HIDIdentity(transport: transport, primaryPage: Self.int(ref, kIOHIDPrimaryUsagePageKey),
                                   primaryUsage: Self.int(ref, kIOHIDPrimaryUsageKey),
                                   interface: Self.registryNumber(service, "bInterfaceNumber"),
                                   anchor: anchor, location: location == 0 ? nil : location)
        }

        func button(page: Int, usage: Int) -> ButtonSource {
            ButtonSource(vendorID: vendorID, productID: productID, usagePage: page, usage: usage,
                         deviceName: name, device: identity, duration: shortOnly ? .shortPair : .paired)
        }

        func canReport(_ source: ButtonSource) -> Bool {
            guard source.matches(vendor: vendorID, product: productID, identity: identity, previousAnchor: previousAnchor)
            else { return false }
            let key = source.usagePage << 16 | source.usage
            if let value = supported[key] { return value }
            let query = [kIOHIDElementUsagePageKey: source.usagePage, kIOHIDElementUsageKey: source.usage]
            let elements = IOHIDDeviceCopyMatchingElements(ref, query as CFDictionary, 0) as? [IOHIDElement] ?? []
            let result = elements.contains(where: Self.isInput)
            supported[key] = result
            return result
        }

        var buttons: [ButtonSource] {
            let known = advertisedButtons.union(observedButtons)
            if known.isEmpty && identity.isAnalogHeadset {
                // Common jack controls are configurable candidates when the descriptor is unavailable.
                return [0xCD, 0xE9, 0xEA].map { button(page: 0x0C, usage: $0) }
            }
            return known.sorted { ($0.usagePage, $0.usage) < ($1.usagePage, $1.usage) }
        }

        private var advertisedButtons: Set<ButtonSource> {
            if let describedButtons { return describedButtons }
            guard let elements = IOHIDDeviceCopyMatchingElements(ref, nil, 0) as? [IOHIDElement] else { return [] }
            let buttons = Set(elements.compactMap { element -> ButtonSource? in
                let page = Int(IOHIDElementGetUsagePage(element))
                let usage = Int(IOHIDElementGetUsage(element))
                guard Self.isCatalogUsage(page, usage), Self.isInput(element),
                      !IOHIDElementIsArray(element), !IOHIDElementIsRelative(element),
                      IOHIDElementGetLogicalMin(element) == 0, IOHIDElementGetLogicalMax(element) == 1 else { return nil }
                return button(page: page, usage: usage)
            })
            describedButtons = buttons
            return buttons
        }

        func observePress(page: Int, usage: Int) -> Bool {
            let key = page << 16 | usage
            let firstSupported = supported[key] != true
            supported[key] = true
            guard Self.isCatalogUsage(page, usage) else { return false }
            let source = button(page: page, usage: usage)
            return observedButtons.insert(source).inserted && (firstSupported || !advertisedButtons.contains(source))
        }

        func transition(page: Int, usage: Int, cookie: IOHIDElementCookie, down: Bool) -> Bool {
            let key = page << 16 | usage
            let wasDown = !(pressed[key]?.isEmpty ?? true)
            if down { pressed[key, default: []].insert(cookie) }
            else {
                pressed[key]?.remove(cookie)
                if pressed[key]?.isEmpty == true { pressed.removeValue(forKey: key) }
            }
            return wasDown != (pressed[key] != nil)
        }

        func clearInput() { pressed.removeAll() }

        func refreshCapabilities() {
            describedButtons = nil
            supported = supported.filter(\.value)
        }

        private static func isCatalogUsage(_ page: Int, _ usage: Int) -> Bool {
            // Skip collection IDs and telephony state indicators. Other keys can still be learned by pressing them.
            (page == 0x0C && usage > 0x1F && usage < 0xFFFF)
                || (page == 0x0B && (0x20...0x2F).contains(usage))
        }

        private static func isInput(_ element: IOHIDElement) -> Bool {
            switch IOHIDElementGetType(element) {
            case kIOHIDElementTypeInput_Misc, kIOHIDElementTypeInput_Button,
                 kIOHIDElementTypeInput_Axis, kIOHIDElementTypeInput_ScanCodes: true
            default: false
            }
        }

        private static func int(_ ref: IOHIDDevice, _ key: String) -> Int {
            (IOHIDDeviceGetProperty(ref, key as CFString) as? NSNumber)?.intValue ?? 0
        }

        private static func string(_ ref: IOHIDDevice, _ key: String) -> String? {
            IOHIDDeviceGetProperty(ref, key as CFString) as? String
        }

        private static func registryNumber(_ service: io_service_t, _ key: String) -> Int? {
            (registryProperty(service, key) as? NSNumber)?.intValue
        }

        private static func registryProperty(_ service: io_service_t, _ key: String) -> CFTypeRef? {
            IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }

        private static func identifier(_ value: String?) -> String? {
            guard let value, value.contains(where: { $0.isLetter || ($0.isNumber && $0 != "0") }) else { return nil }
            return value
        }

        private static func deviceAnchor(_ identifier: String) -> String {
            let token = SHA256.hash(data: Data(identifier.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
            return "device-\(token)"
        }
    }

    var pulseButtons: Set<LiveButton> = []
    var onEvent: ((ButtonEvent) -> Void)?
    var onDevicesChanged: (() -> Void)?
    var onUnavailable: ((UInt64) -> Void)?
    private var interfaces: [Device] = []
    private var headphoneJackConnected = false
    var devices: [Device] { headphoneJackConnected ? interfaces : interfaces.filter { !$0.identity.isAnalogHeadset } }
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let matching: [[String: Int]] = [
            [kIOHIDDeviceUsagePageKey: 0x0C],
            [kIOHIDDeviceUsagePageKey: 0x0B],
            [kIOHIDDeviceUsagePageKey: 0x01, kIOHIDDeviceUsageKey: 0x06],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<HIDMonitor>.fromOpaque(context!).takeUnretainedValue().added(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            Unmanaged<HIDMonitor>.fromOpaque(context!).takeUnretainedValue().removed(device)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerOpen(manager, 0)
        // A reopened manager does not report devices it already matched, e.g. after the Mac wakes.
        for ref in IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? [] { added(ref) }
    }

    func stop() {
        guard started else { return }
        started = false
        for device in interfaces { close(device) }
        interfaces.removeAll()
        headphoneJackConnected = false
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, 0)
    }

    func candidates(for source: ButtonSource) -> [Device] { devices.filter { $0.canReport(source) } }

    func setHeadphoneJackConnected(_ connected: Bool) {
        guard headphoneJackConnected != connected else { return }
        headphoneJackConnected = connected
        for device in interfaces where device.identity.isAnalogHeadset {
            if connected {
                device.seizeRefused = false
                device.refreshCapabilities()
                reopen(device, seize: false)
            } else {
                close(device)
                onUnavailable?(device.registryID)
            }
        }
        onDevicesChanged?()
    }

    func setSeized(_ wanted: Set<UInt64>) {
        for device in devices {
            let want = device.canSeize && wanted.contains(device.registryID)
            if want != device.seized && !(want && device.seizeRefused) { reopen(device, seize: want) }
        }
    }

    func reopenAll() {
        for device in devices {
            device.seizeRefused = false
            device.refreshCapabilities()
            reopen(device, seize: false)
        }
    }

    /// Reflex maps headset controls only. Keyboards, mice and remotes are left to the system.
    static func isHeadset(transport: String, usagePairs: [(page: Int, usage: Int)], hasUSBAudio: Bool,
                          isDJI: Bool) -> Bool {
        if isDJI || transport.caseInsensitiveCompare("Audio") == .orderedSame { return true }
        if transport.caseInsensitiveCompare("USB") == .orderedSame { return hasUSBAudio }
        // Without an audio interface to check, accept only devices that declare nothing but
        // media and telephony controls (vendor pages aside).
        let controls = usagePairs.filter { $0.page < 0xFF00 }
        return !controls.isEmpty && controls.allSatisfy { $0.page == 0x0C || $0.page == 0x0B }
    }

    private static func usagePairs(_ ref: IOHIDDevice) -> [(page: Int, usage: Int)] {
        let pairs = IOHIDDeviceGetProperty(ref, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Any]] ?? []
        return pairs.compactMap { pair in
            guard let page = (pair[kIOHIDDeviceUsagePageKey] as? NSNumber)?.intValue,
                  let usage = (pair[kIOHIDDeviceUsageKey] as? NSNumber)?.intValue else { return nil }
            return (page, usage)
        }
    }

    /// True when the USB device that owns this HID interface also has an Audio class interface.
    private static func hasUSBAudio(_ ref: IOHIDDevice) -> Bool {
        var entry = IOHIDDeviceGetService(ref)
        IOObjectRetain(entry)
        defer { IOObjectRelease(entry) }
        while entry != 0 && IOObjectConformsTo(entry, "IOUSBHostDevice") == 0 {
            var parent: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            entry = status == KERN_SUCCESS ? parent : 0
        }
        guard entry != 0 else { return false }
        var children: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &children) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(children) }
        while case let child = IOIteratorNext(children), child != 0 {
            defer { IOObjectRelease(child) }
            let value = IORegistryEntryCreateCFProperty(child, "bInterfaceClass" as CFString, kCFAllocatorDefault, 0)
            if (value?.takeRetainedValue() as? NSNumber)?.intValue == 1 { return true }
        }
        return false
    }

    private func added(_ ref: IOHIDDevice) {
        guard (IOHIDDeviceGetProperty(ref, kIOHIDBuiltInKey as CFString) as? Bool) != true,
              (IOHIDDeviceGetProperty(ref, "VirtualHIDDevice" as CFString) as? Bool) != true else { return }
        let device = Device(ref: ref)
        guard Self.isHeadset(transport: device.identity.transport, usagePairs: Self.usagePairs(ref),
                             hasUSBAudio: Self.hasUSBAudio(ref), isDJI: device.isDJI) else { return }
        guard !interfaces.contains(where: { $0.ref === ref || (device.registryID != 0 && $0.registryID == device.registryID) }) else { return }
        interfaces.append(device)
        guard !device.identity.isAnalogHeadset || headphoneJackConnected else { return }
        reopen(device, seize: false)
        onDevicesChanged?()
    }

    private func removed(_ ref: IOHIDDevice) {
        guard let index = interfaces.firstIndex(where: { $0.ref === ref }) else { return }
        let device = interfaces.remove(at: index)
        guard !device.identity.isAnalogHeadset || headphoneJackConnected else { return }
        close(device)
        onUnavailable?(device.registryID)
        onDevicesChanged?()
    }

    private func close(_ device: Device) {
        if device.opened {
            IOHIDDeviceUnscheduleFromRunLoop(device.ref, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(device.ref, 0)
        }
        device.opened = false
        device.seized = false
        device.clearInput()
    }

    private func reopen(_ device: Device, seize: Bool) {
        if device.opened { onUnavailable?(device.registryID) }
        close(device)
        var result = IOHIDDeviceOpen(device.ref, IOOptionBits(seize ? kIOHIDOptionsTypeSeizeDevice : kIOHIDOptionsTypeNone))
        if seize && result != kIOReturnSuccess {
            device.seizeRefused = true
            result = IOHIDDeviceOpen(device.ref, 0)
        }
        device.opened = result == kIOReturnSuccess
        device.seized = seize && !device.seizeRefused && device.opened
        Log.write("HID interface open=\(device.opened) exclusive=\(device.seized)")
        guard device.opened else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputValueCallback(device.ref, { context, _, _, value in
            Unmanaged<HIDMonitor>.fromOpaque(context!).takeUnretainedValue().input(value)
        }, context)
        IOHIDDeviceScheduleWithRunLoop(device.ref, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    private func input(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let page = Int(IOHIDElementGetUsagePage(element))
        let usage = Int(IOHIDElementGetUsage(element))
        guard page != 0, page != 0x0D, usage > 0, usage < 0xFFFF,
              IOHIDValueGetLength(value) <= 4, page != 0x07 || usage >= 4,
              page != 0x01 || usage >= 0x80 else { return }
        let ref = IOHIDElementGetDevice(element)
        guard let device = devices.first(where: { $0.ref === ref }) else { return }
        let pressed = IOHIDValueGetIntegerValue(value) != 0
        if pressed && device.observePress(page: page, usage: usage) { onDevicesChanged?() }
        let key = LiveButton(deviceID: device.registryID, page: page, usage: usage)
        let transition = device.transition(page: page, usage: usage, cookie: IOHIDElementGetCookie(element), down: pressed)
        guard transition || (pressed && pulseButtons.contains(key)) else { return }
        onEvent?(ButtonEvent(source: device.button(page: page, usage: usage), pressed: pressed,
                             deviceID: device.registryID))
    }
}
