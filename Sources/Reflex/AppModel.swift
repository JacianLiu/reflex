import AppKit
import ApplicationServices
import IOKit.hid
import Observation
import ServiceManagement

struct DevicePresentation: Identifiable, Equatable {
    let id: UInt64
    let name: String
    let detail: AppText
    let transport: String
    let opened: Bool
    let keyboard: Bool
    let identity: HIDIdentity
    let buttons: [ButtonSource]

    var identityDetail: AppText {
        if identity.isAnalogHeadset { return "Shared 3.5 mm jack configuration" }
        if identity.anchor.hasPrefix("device-") { return "Recognized by device ID" }
        if identity.anchor.hasPrefix("port-") { return "Recognized by connection port" }
        return "No unique device ID available"
    }
}

@Observable
final class AppModel {
    var configuration: Configuration { didSet { configurationChanged(from: oldValue) } }
    var mappings: [Mapping] {
        get { configuration.mappings }
        set { configuration.mappings = newValue }
    }
    var enabled: Bool {
        get { configuration.enabled }
        set { configuration.enabled = newValue }
    }
    var learning = false {
        didSet {
            learner.reset()
            if learning { cancel(); notice = nil; learnTimer?.invalidate()
                learnTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
                    self?.learning = false
                    self?.rebindGroup = nil
                }
            } else {
                learnTimer?.invalidate()
                learnTimer = nil
            }
        }
    }
    private(set) var devices: [DevicePresentation] = []
    var lastPress: LiveButton?
    var notice: AppText?
    var configIssue: AppText?
    var hasAccessibility = AXIsProcessTrusted()
    var hasInputMonitoring = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    var launchAtLogin = SMAppService.mainApp.status == .enabled {
        didSet {
            guard launchAtLogin != oldValue else { return }
            do { launchAtLogin ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { notice = "Login item: \(error.localizedDescription)" }
        }
    }

    private(set) var receivers: [DJIReceiver] = []
    private var disconnectedReceivers: [DJIReceiver] = []
    var displayReceivers: [DJIReceiver] {
        let displayed = receivers + disconnectedReceivers.filter { old in
            !receivers.contains { $0.settingsKey == old.settingsKey }
        }
        let forgotten = configuration.receiverAudio.keys.filter { key in
            !displayed.contains { $0.settingsKey == key }
        }.sorted().compactMap { key -> DJIReceiver? in
            guard let location = UInt32(key.dropFirst(4)) else { return nil }
            return DJIReceiver(id: UInt64.max - UInt64(location), location: location)
        }
        return displayed + forgotten
    }
    var hasReceiverSettings: Bool { !displayReceivers.isEmpty }
    private(set) var receiverStates: [UInt64: ReceiverState] = [:]
    private(set) var audioInputs: [AudioInput] = []
    private(set) var routeStatus = RouteStatus()
    private(set) var linkedStatuses: [VoicePreset: LinkedStatus] = [:]
    let diagnostics = DiagnosticController()
    let languagePreference: LanguagePreference
    let updater: UpdateController

    private let store: ConfigurationStore
    private let hid = HIDMonitor()
    private let usb = USBDiscovery()
    private let audio = CoreAudioHardware()
    @ObservationIgnored private lazy var router = AudioRouter(audio, preferredInput: configuration.preferredInputUID)
    private let voices = VoiceSettings()
    private let gestures = GestureRecognizer()
    private let executor = ShortcutExecutor(output: KeySender())
    private var sessions: [UInt64: DJISession] = [:]
    private var instances: [ButtonGroup: [UInt64]] = [:]
    private var activeByButton: [LiveButton: [Mapping]] = [:]
    private var passthrough: Set<LiveButton> = []
    private var wirelessSafety: [UInt64: ReceiverSafety] = [:]
    private var autoReceiver: String?
    private var learner = ButtonLearning()
    private var rebindGroup: ButtonGroup?
    private var learnTimer: Timer?
    private var clockTimer: Timer?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var frontmostID = ""
    private var frontmostPID: pid_t = 0
    private var sleeping = false
    private var stopped = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(smokeTest: Bool = false, benchmark: Bool = false) {
        let isolated = smokeTest || benchmark
        let defaults = isolated ? UserDefaults(suiteName: "ReflexSmokeTest")! : .standard
        let temporaryConfig = isolated ? FileManager.default.temporaryDirectory
            .appendingPathComponent("reflex-smoke-\(UUID().uuidString)/config.json") : nil
        let preference = LanguagePreference(defaults: defaults)
        languagePreference = preference
        updater = UpdateController(languagePreference: preference)
        store = ConfigurationStore(url: temporaryConfig, defaults: defaults)
        configuration = store.load()
        configIssue = store.issue
        executor.toggleLimit = configuration.toggleLimitSeconds
        hid.onEvent = { [weak self] in self?.handle($0) }
        hid.onDevicesChanged = { [weak self] in self?.refreshHID() }
        hid.onUnavailable = { [weak self] in self?.cancel(deviceID: $0) }
        usb.onChange = { [weak self] in self?.updateReceivers($0) }
        gestures.onIncomplete = { Log.write("Incomplete HID gesture discarded") }
        diagnostics.onCaptureChanged = { [weak self] in self?.syncMonitoring() }
        router.wirelessInputs = Set(configuration.receiverAudio.values.map(\.wirelessUID))
        if smokeTest {
            router.refreshDevices(at: now)
            routeStatus = router.status
            audioInputs = router.devices
            return
        }
        hid.start()
        usb.start()
        startAudio()
        refreshFocus()
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                self?.refreshFocus()
            },
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.sleep()
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.wake()
            },
        ]
        if mappings.contains(where: { $0.preset != nil }) { refreshLinked(force: true) }
        updater.setAutomatic(configuration.automaticUpdateChecks)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.maintenance() }
        Log.write("Reflex started")
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func openInputMonitoringSettings() {
        if !hasInputMonitoring { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    func availableGestures(for source: ButtonSource, appID: String = "") -> [Gesture] {
        let app = Mapping.normalizedAppID(appID)
        let used = Set(mappings.filter { $0.source.group == source.group && $0.normalizedApp == app }.map(\.gesture))
        let allowed = source.supportsDuration ? Gesture.allCases : Gesture.clicks
        return allowed.filter { !used.contains($0) }
    }

    func addGesture(_ gesture: Gesture, to source: ButtonSource, appID: String = "") {
        guard let lastInGroup = mappings.lastIndex(where: { $0.source.group == source.group }),
              availableGestures(for: source, appID: appID).contains(gesture) else { return }
        mappings.insert(Mapping(source: source, gesture: gesture,
                                action: gesture == .hold ? .mirrorHold : .tap, appID: appID),
                        at: lastInGroup + 1)
    }

    func addLearnedButton(_ source: ButtonSource, deviceID: UInt64) {
        var updated = mappings
        let hasDeviceID = source.device?.anchor.hasPrefix("device-") == true
        for index in updated.indices {
            let saved = updated[index].source
            guard saved.device == nil || (hasDeviceID && saved.device?.anchor.hasPrefix("device-") == false),
                  saved.usagePage == source.usagePage && saved.usage == source.usage,
                  instances[saved.group] == [deviceID] else { continue }
            updated[index].source = source
            updated[index].source.multiPressMS = saved.multiPressMS
        }
        if updated.contains(where: { $0.source.group == source.group }) {
            notice = "This button is already added. Use Add Gesture to add another rule."
        } else {
            updated.append(Mapping(source: source))
        }
        if updated != mappings { mappings = updated }
    }

    func hasMapping(for source: ButtonSource, on id: UInt64) -> Bool {
        mappings.contains {
            let saved = $0.source
            return saved.group == source.group || (saved.usagePage == source.usagePage && saved.usage == source.usage
                && instances[saved.group] == [id])
        }
    }

    func addDetectedButtons(_ buttons: [ButtonSource], on id: UInt64) {
        guard let device = devices.first(where: { $0.id == id }) else { return }
        let sources = Set(buttons)
        let drafts = device.buttons.filter { sources.contains($0) && !hasMapping(for: $0, on: id) }
        if !drafts.isEmpty { mappings += drafts.map { Mapping(source: $0) } }
    }

    func openLessExample(_ source: ButtonSource) {
        let before = mappings
        let updated = OpenLessExample.applying(to: before, source: source)
        if before != updated { mappings = updated }
        notice = before == updated ? "Existing shortcuts were preserved." : "Added OpenLess shortcuts to unused gestures."
    }

    func learnReplacement(_ group: ButtonGroup) {
        guard hasInputMonitoring else { openInputMonitoringSettings(); return }
        rebindGroup = group
        learning = true
    }

    func learnButton() {
        guard hasInputMonitoring else { openInputMonitoringSettings(); return }
        rebindGroup = nil
        learning.toggle()
    }

    func delete(_ mapping: Mapping) { mappings.removeAll { $0.id == mapping.id } }

    func setDuration(_ duration: ButtonDuration, for source: ButtonSource) {
        var updated = mappings
        for index in updated.indices where updated[index].source.group == source.group {
            updated[index].source.duration = duration
        }
        mappings = updated
    }

    func setMultiPressWindow(_ milliseconds: Int?, for source: ButtonSource) {
        var updated = mappings
        for index in updated.indices where updated[index].source.group == source.group {
            updated[index].source.multiPressMS = milliseconds
        }
        mappings = updated
    }

    func matchingDevices(_ source: ButtonSource) -> [DevicePresentation] {
        let ids = instances[source.group] ?? []
        return devices.filter { ids.contains($0.id) }
    }

    func isPressed(_ source: ButtonSource) -> Bool {
        guard let lastPress else { return false }
        return lastPress.page == source.usagePage && lastPress.usage == source.usage
            && (instances[source.group]?.contains(lastPress.deviceID) ?? false)
    }

    func conflicts(_ mapping: Mapping) -> Bool {
        let group = mappings.filter {
            $0.id != mapping.id && $0.source.group == mapping.source.group && $0.normalizedApp == mapping.normalizedApp && $0.canRun
        }
        return mapping.canRun && group.contains {
            $0.gesture == mapping.gesture || $0.gesture == .hold || mapping.gesture == .hold
        }
    }

    private func configurationChanged(from old: Configuration) {
        store.save(configuration)
        configIssue = store.issue
        if old.mappings != mappings || old.enabled != enabled || old.multiPressMS != configuration.multiPressMS
            || old.dictationFallback != configuration.dictationFallback || old.toggleLimitSeconds != configuration.toggleLimitSeconds {
            cancel()
            executor.toggleLimit = configuration.toggleLimitSeconds
            refreshHID()
            if mappings.contains(where: { $0.preset != nil }) { refreshLinked(force: false) }
        }
        if old.receiverAudio != configuration.receiverAudio {
            router.wirelessInputs = Set(configuration.receiverAudio.values.map(\.wirelessUID))
            syncMonitoring()
            syncRoute()
        }
        if old.automaticUpdateChecks != configuration.automaticUpdateChecks {
            updater.setAutomatic(configuration.automaticUpdateChecks)
        }
    }

    private func refreshHID() {
        let index = BindingIndex(mappings) { hid.candidates(for: $0).map(\.registryID) }
        let resolved = index.active
        let wanted = Set(resolved.compactMap { key, rules in
            enabled && hasAccessibility && hasInputMonitoring && rules.contains { $0.valid && $0.canRun }
                ? key.deviceID : nil
        })
        let removed = Set(activeByButton.keys.filter { resolved[$0] == nil }.map(\.deviceID))
        removed.forEach { cancel(deviceID: $0) }
        hid.pulseButtons = Set(resolved.compactMap { key, rules in
            rules.first?.source.duration == .pulse && rules.first?.source.isDJI == false ? key : nil
        })
        instances = index.instances
        activeByButton = resolved
        hid.setSeized(wanted)
        devices = hid.devices.map {
            DevicePresentation(id: $0.registryID, name: $0.name,
                               detail: "Interface \($0.identity.interface.map(String.init) ?? "—")",
                               transport: $0.identity.transport,
                               opened: $0.opened, keyboard: !$0.canSeize || $0.seizeRefused,
                               identity: $0.identity, buttons: $0.buttons)
        }
        syncWirelessSafety()
    }

    private func handle(_ event: ButtonEvent) {
        guard !sleeping && !stopped else { return }
        if learning {
            guard let source = learner.receive(event) else { return }
            learning = false
            if let group = rebindGroup {
                rebindGroup = nil
                var updated = mappings
                for index in updated.indices where updated[index].source.group == group {
                    var replacement = source
                    replacement.multiPressMS = updated[index].source.multiPressMS
                    updated[index].source = replacement
                }
                mappings = updated
            } else {
                addLearnedButton(source, deviceID: event.deviceID)
            }
            return
        }
        let rules = activeByButton[event.key] ?? []
        if !rules.isEmpty {
            if event.pressed { lastPress = event.key }
            else if lastPress == event.key { lastPress = nil }
        }
        guard enabled && hasAccessibility && hasInputMonitoring else { return }
        let seized = hid.devices.contains { $0.registryID == event.deviceID && $0.seized }
        guard !rules.isEmpty || seized else { return }
        if !rules.isEmpty { refreshFocus() }
        let duration = event.source.supportsDuration ? rules.first?.source.duration ?? .paired : .shortPair
        let window = configuration.multiPressWindow(for: rules.first?.source ?? event.source)
        func context() -> RuleContext {
            RuleContext(rules: voices.effectiveRules(rules, frontmost: frontmostID, latched: executor.latchedRules(for: event.key),
                                                   dictationFallback: configuration.dictationFallback), focus: executor.focus,
                        duration: duration, window: Double(window) / 1000)
        }
        if wirelessSafety[event.deviceID]?.blocksMapping == true && !rules.isEmpty { return }
        let time = now
        let resolved = context()
        if event.pressed && resolved.rules.isEmpty && event.source.usagePage == 0x0C,
           seized {
            passthrough.insert(event.key)
            KeySender.passthroughConsumer(usage: event.source.usage, pressed: true)
        }
        if !event.pressed && passthrough.remove(event.key) != nil {
            KeySender.passthroughConsumer(usage: event.source.usage, pressed: false)
        }
        if !rules.isEmpty {
            for output in gestures.input(event.key, pressed: event.pressed, at: time, resolve: { resolved }) {
                executor.handle(output, at: time)
            }
            schedule()
        }
    }

    private func schedule() {
        clockTimer?.invalidate()
        clockTimer = nil
        let times = [gestures.nextDeadline, executor.nextDeadline, router.nextDeadline].compactMap { $0 }
        guard !stopped && !sleeping, let deadline = times.min() else { return }
        let clock = Timer(timeInterval: max(0.001, deadline - now), repeats: false) { [weak self] _ in self?.tick() }
        RunLoop.main.add(clock, forMode: .common)
        clockTimer = clock
    }

    private func tick() {
        refreshFocus()
        let time = now
        for output in gestures.advance(to: time) { executor.handle(output, at: time) }
        executor.advance(to: time)
        router.advance(to: time)
        publishRoute()
        schedule()
    }

    private func refreshFocus() {
        let app = NSWorkspace.shared.frontmostApplication
        let pid = app?.processIdentifier ?? 0
        if pid != frontmostPID {
            frontmostPID = pid
            frontmostID = app?.bundleIdentifier ?? ""
            executor.focus &+= 1
        }
    }

    func emergencyStop() {
        enabled = false
        cancel()
        notice = executor.releasePending
            ? "Paused. Accessibility permission is required to retry virtual key release."
            : "Mappings paused and virtual keys released."
    }

    private func cancel(deviceID: UInt64? = nil) {
        gestures.cancel(deviceID: deviceID)
        executor.cancel(deviceID: deviceID)
        for button in passthrough where deviceID == nil || button.deviceID == deviceID {
            KeySender.passthroughConsumer(usage: button.usage, pressed: false)
            passthrough.remove(button)
        }
        if deviceID == nil || lastPress?.deviceID == deviceID { lastPress = nil }
        schedule()
    }

    func refreshLinked(force: Bool = true) {
        if voices.refresh(force: force) { linkedStatuses = voices.linked.mapValues(\.status) }
    }

    private func maintenance() {
        guard !sleeping && !stopped else { return }
        let im = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        let ax = AXIsProcessTrusted()
        if im != hasInputMonitoring || ax != hasAccessibility {
            cancel()
            if executor.releasePending { notice = "Virtual key release needs Accessibility permission." }
            let inputChanged = im != hasInputMonitoring
            hasInputMonitoring = im
            hasAccessibility = ax
            if inputChanged { hid.reopenAll() }
            executor.recoverReleases()
            refreshHID()
            Log.write("Input permissions changed")
        }
        if mappings.contains(where: { $0.preset != nil }) { refreshLinked(force: false) }
    }

    private func startAudio() {
        audio.start(onDevices: { [weak self] in
            guard let self, !self.sleeping && !self.stopped else { return }
            self.router.refreshDevices(at: self.now)
            self.publishRoute()
            self.syncRoute()
            Log.write("Core Audio input device inventory changed")
        }, onDefault: { [weak self] in
            guard let self, !self.sleeping && !self.stopped else { return }
            self.router.refreshDevices(at: self.now)
            self.publishRoute()
            self.schedule()
        }, onHeadphoneJack: { [weak self] connected in
            guard let self, !self.sleeping && !self.stopped else { return }
            self.hid.setHeadphoneJackConnected(connected)
        })
        router.refreshDevices(at: now)
        publishRoute()
    }

    func audioSettings(_ receiver: DJIReceiver) -> AudioSettings {
        configuration.receiverAudio[receiver.settingsKey] ?? AudioSettings()
    }

    func updateAudio(_ receiver: DJIReceiver, _ settings: AudioSettings) {
        let old = audioSettings(receiver)
        let confirmingPair = settings.automatic && (!old.automatic || old.wirelessUID != settings.wirelessUID
                                                      || old.fallbackUID != settings.fallbackUID)
        if confirmingPair {
            guard router.fallbackInput(for: settings) != nil,
                  audioInputs.contains(where: { $0.uid == settings.wirelessUID && $0.usb }) else {
                notice = "Select and confirm a USB wireless input and a different fallback input."
                return
            }
        }
        var choices = configuration.receiverAudio
        if settings.automatic {
            for id in choices.keys where id != receiver.settingsKey { choices[id]?.automatic = false }
        }
        choices[receiver.settingsKey] = settings
        configuration.receiverAudio = choices
    }

    func resumeAudio() {
        router.resume(at: now)
        publishRoute()
        schedule()
    }

    func suggestedWireless(_ receiver: DJIReceiver) -> String? {
        let candidates = audioInputs.filter(\.wirelessCandidate)
        return receivers.count == 1 && candidates.count == 1 ? candidates.first?.uid : nil
    }

    func audioName(_ uid: String?) -> String {
        audioInputs.first { $0.uid == uid }?.name ?? (uid == nil || uid == "" ? "—" : languagePreference.selected("Unavailable"))
    }

    func fallbackName(for settings: AudioSettings) -> String {
        audioName(settings.fallbackUID.isEmpty ? router.fallbackInput(for: settings) : settings.fallbackUID)
    }

    private func publishRoute() {
        if routeStatus != router.status { routeStatus = router.status }
        if audioInputs != router.devices { audioInputs = router.devices }
        if configuration.preferredInputUID != router.preferredInput {
            configuration.preferredInputUID = router.preferredInput
        }
    }

    private func updateReceivers(_ found: [DJIReceiver]) {
        for (id, session) in sessions where !found.contains(where: { $0.id == id }) {
            session.onChange = nil
            session.setMonitoring(false)
            sessions.removeValue(forKey: id)
            receiverStates.removeValue(forKey: id)
            diagnostics.receiveLevels([:], receiver: id)
            disconnectedReceivers.removeAll { $0.settingsKey == session.receiver.settingsKey }
            disconnectedReceivers.append(session.receiver)
            for dev in hid.devices where dev.isDJI && dev.identity.location == session.receiver.location {
                cancel(deviceID: dev.registryID)
                _ = wirelessSafety[dev.registryID, default: ReceiverSafety()].apply(ReceiverState(health: .absent))
            }
            Log.write("DJI USB receiver disconnected")
        }
        receivers = found
        for receiver in found where sessions[receiver.id] == nil {
            let session = DJISession(receiver)
            session.onChange = { [weak self] state in
                guard let self, self.sessions[receiver.id] != nil else { return }
                let previous = self.receiverStates[receiver.id]
                self.receiverStates[receiver.id] = state
                if previous?.availability != state.availability {
                    Log.write("DJI transmitter availability: \(state.availability)")
                    self.syncRoute()
                }
                if previous?.availability != state.availability || previous?.health != state.health {
                    self.syncWirelessSafety()
                }
            }
            session.onLevels = { [weak self] levels in
                self?.diagnostics.receiveLevels(levels, receiver: receiver.id)
            }
            sessions[receiver.id] = session
            receiverStates[receiver.id] = session.state
            Log.write("DJI USB receiver connected")
        }
        syncMonitoring()
        syncWirelessSafety()
        syncRoute()
    }

    private func syncMonitoring() {
        for session in sessions.values {
            session.setMonitoring(!sleeping && !stopped && audioSettings(session.receiver).monitoring
                                  && diagnostics.capturing != String(session.receiver.id))
        }
    }

    private func syncWirelessSafety() {
        let live = Set(hid.devices.map(\.registryID))
        wirelessSafety = wirelessSafety.filter { live.contains($0.key) }
        for device in hid.devices where device.isDJI {
            guard let receiver = receivers.first(where: { $0.location == device.identity.location })
                ?? (device.identity.location == nil && receivers.count == 1 ? receivers.first : nil),
                  let state = receiverStates[receiver.id] else { continue }
            if wirelessSafety[device.registryID, default: ReceiverSafety()].apply(state) {
                cancel(deviceID: device.registryID)
            }
        }
    }

    private func syncRoute() {
        guard !stopped && !sleeping else { return }
        let key = configuration.receiverAudio.first(where: { $0.value.automatic })?.key
        let active = receivers.first { $0.settingsKey == key }
        let availability = active.flatMap { receiverStates[$0.id]?.availability } ?? .absent
        if active != nil { autoReceiver = key }
        if key != autoReceiver { autoReceiver = nil }
        router.update(receiver: autoReceiver, settings: key.flatMap { configuration.receiverAudio[$0] } ?? AudioSettings(),
                      availability: availability, at: now)
        publishRoute()
        schedule()
    }

    private func sleep() {
        sleeping = true
        learning = false
        cancel()
        diagnostics.stop()
        router.suspend()
        syncMonitoring()
        audio.stop()
        hid.stop()
        usb.stop()
        Log.write("Mac sleeping")
    }

    private func wake() {
        sleeping = false
        startAudio()
        hid.start()
        usb.start()
        syncMonitoring()
        maintenance()
        Log.write("Mac awake")
    }

    func stop() {
        stopped = true
        cancel()
        diagnostics.stop()
        router.stop(at: now)
        syncMonitoring()
        hid.stop()
        usb.stop()
        audio.stop()
        timer?.invalidate()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        if executor.releasePending { Log.write("Virtual key release blocked by missing Accessibility permission") }
    }
}
