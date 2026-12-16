import CryptoKit
import Foundation
import Testing
@testable import Reflex

@Test("GitHub release assets may redirect to GitHub's download host")
func updateRedirects() throws {
    let base = "https://github.com/example/reflex"
    let feed = try #require(URL(string: base + "/releases/latest/download/update.json"))
    let asset = try #require(URL(string: base + "/releases/download/v1.2.3/Reflex-1.2.3-macOS-universal.dmg"))
    let cdn = try #require(URL(string: "https://release-assets.githubusercontent.com/github-production-release-asset/123/456"))
    let other = try #require(URL(string: "https://cdn.example.org/update.json"))
    let regular = try #require(URL(string: base + "/blob/main/README.md"))
    let insecure = try #require(URL(string: "http://release-assets.githubusercontent.com/asset"))
    let spoofed = try #require(URL(string: "https://release-assets.githubusercontent.com.example.org/asset"))
    let externalFeed = try #require(URL(string: "https://cdn.example.org/feed.json"))

    #expect(SignedRelease.permitsDownloadDestination(cdn, from: feed))
    #expect(SignedRelease.permitsDownloadDestination(cdn, from: asset))
    #expect(SignedRelease.permitsDownloadDestination(asset, from: feed))
    #expect(SignedRelease.permitsDownloadDestination(externalFeed, from: other))
    #expect(!SignedRelease.permitsDownloadDestination(other, from: asset))
    #expect(!SignedRelease.permitsDownloadDestination(cdn, from: regular))
    #expect(!SignedRelease.permitsDownloadDestination(cdn, from: externalFeed))
    #expect(!SignedRelease.permitsDownloadDestination(insecure, from: feed))
    #expect(!SignedRelease.permitsDownloadDestination(spoofed, from: feed))
}

@Test("An audio HID interface alone does not establish headphone jack presence")
func headphoneJackPresence() {
    #expect(!CoreAudioHardware.detectsHeadphones(jack: nil, uid: "BuiltInSpeakerDevice", source: 0x6973_706B))
    #expect(CoreAudioHardware.detectsHeadphones(jack: nil, uid: "BuiltInHeadphoneOutputDevice", source: 0x6864_706E))
    #expect(CoreAudioHardware.detectsHeadphones(jack: nil, uid: "BuiltInOutputDevice", source: 0x6864_706E))
    #expect(CoreAudioHardware.detectsHeadphones(jack: 1, uid: "BuiltInOutputDevice", source: 0))
    #expect(!CoreAudioHardware.detectsHeadphones(jack: 0, uid: "BuiltInHeadphoneOutputDevice", source: 0x6864_706E))
}

@Test("T07: USB candidates require the exact product and a USB transport")
func recognition() {
    #expect(source("Wireless Mic Rx", vendor: 33, product: 23).isDJI == false)
    #expect(source(vendor: 0x2CA3, product: 0x4012).isDJI == false)
    #expect(source(vendor: 0x2CA3, product: 0x4011, transport: "Bluetooth").isDJI == false)
    let dji = source(vendor: 0x2CA3, product: 0x4011)
    #expect(dji.isDJI)
    #expect(!dji.supportsDuration)
}

@Test("T08/T09/T10: fixture frames distinguish slots, charging, bands and v1 degradation")
func protocolFrames() throws {
    let v2 = try #require(DJIFrame.decode(fixture("dji-v2-charging")))
    #expect(v2.transmitters.map(\.slot) == [1, 2])
    #expect(v2.transmitters.map(\.charging) == [true, false])
    #expect(v2.transmitters.map(\.battery) == [2, 6])
    var state = ReceiverState(health: v2.health, version: v2.protocolVersion, transmitters: v2.transmitters)
    #expect(state.availability == .available)
    #expect(state.lowestBattery?.battery == 6)
    state.transmitters.removeLast()
    #expect(state.availability == .unavailable)
    state.transmitters = [Transmitter(slot: 1, charging: nil, battery: nil, level: 0)]
    #expect(state.availability == .unknown)
    let v1 = try #require(DJIFrame.decode(fixture("dji-v1-link")))
    #expect(v1.transmitters.first?.charging == nil)
    state = ReceiverState(health: v1.health, version: v1.protocolVersion, transmitters: v1.transmitters)
    #expect(state.availability == .available)
    state.health = .stale
    #expect(state.availability == .unknown)
    #expect(DJIFrame.decode(Data([0xFF, 0x7B])) == nil)
}

@Test("T08/T11: malformed, duplicate, stale and version-mismatched frames fail closed")
func malformedIPC() throws {
    let original = try fixture("dji-v2-charging")
    var payload = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
    func encoded() throws -> Data { try JSONSerialization.data(withJSONObject: payload) }
    payload["status_age_ms"] = 9999
    #expect(DJIFrame.decode(try encoded()) == nil)
    payload["status_age_ms"] = 20
    payload["schema_version"] = 3
    #expect(DJIFrame.decode(try encoded()) == nil)
    payload["schema_version"] = 1
    payload["transmitters"] = [["slot": 1], ["slot": 1]]
    #expect(DJIFrame.decode(try encoded()) == nil)
    payload["health"] = "stopped"
    payload["transmitters"] = []
    let frame = try #require(DJIFrame.decode(try encoded()))
    #expect(ReceiverState(health: frame.health, version: frame.protocolVersion).availability == .unknown)
}

final class FakeAudio: AudioHardware {
    var current: String? = "headset"
    var available = ["internal", "wireless", "headset"]
    var requested: [String] = []
    var failing = false
    func inputs() -> [AudioInput] {
        available.enumerated().map { index, uid in
            AudioInput(object: UInt32(index + 1), uid: uid, name: uid, builtIn: uid == "internal", usb: uid == "wireless")
        }
    }
    func defaultInput() -> String? { current }
    func setDefaultInput(_ uid: String) throws {
        requested.append(uid)
        if failing { throw CocoaError(.fileWriteUnknown) }
        current = uid
    }
}

private let pair = AudioSettings(automatic: true, wirelessUID: "wireless", fallbackUID: "internal")

@Test("A reconnecting DJI session falls back to the input selected before it connected")
func remembersInputBeforeDJI() {
    let audio = FakeAudio()
    let router = AudioRouter(audio)
    audio.available.removeAll { $0 == "wireless" }
    router.refreshDevices(at: 0)
    audio.available.append("wireless")
    audio.current = "wireless" // macOS chose the receiver before Reflex wrote anything.
    router.refreshDevices(at: 1)
    var settings = pair
    settings.fallbackUID = ""
    router.update(receiver: "rx", settings: settings, availability: .available, at: 2)
    router.update(receiver: "rx", settings: settings, availability: .unavailable, at: 3)
    router.advance(to: 4)
    #expect(audio.requested == ["headset"])
    router.update(receiver: "rx", settings: settings, availability: .available, at: 5)
    router.advance(to: 6)
    #expect(audio.requested == ["headset", "wireless"])
}

@Test("A headset hotplug does not replace the remembered input or defeat a healthy DJI route")
func headsetHotplugDuringDJI() {
    let audio = FakeAudio()
    audio.available.removeAll { $0 == "headset" }
    audio.current = "internal"
    let router = AudioRouter(audio)
    router.refreshDevices(at: 0)
    var settings = pair
    settings.fallbackUID = ""
    router.update(receiver: "rx", settings: settings, availability: .available, at: 1)
    router.advance(to: 2)
    audio.available.append("headset")
    audio.current = "headset"
    router.refreshDevices(at: 3)
    #expect(!router.status.manual)
    router.advance(to: 4)
    #expect(audio.current == "wireless")

    audio.current = "headset" // Explicit selection, with no inventory change.
    router.refreshDevices(at: 6)
    router.advance(to: 7)
    #expect(router.status.manual)
    #expect(audio.current == "headset")
    router.update(receiver: "rx", settings: settings, availability: .unavailable, at: 8)
    router.advance(to: 9)
    #expect(audio.current == "headset")
    audio.available.removeAll { $0 == "headset" }
    audio.current = "internal"
    router.refreshDevices(at: 10)
    router.advance(to: 11)
    #expect(audio.current == "internal")
    #expect(router.status.target == "internal")
}

@Test("A saved input survives a restart while DJI is already the default")
func restoresSavedInput() throws {
    let config = Configuration(preferredInputUID: "headset")
    let restored = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(config))
    let audio = FakeAudio()
    audio.current = "wireless"
    audio.available.removeAll { $0 == "headset" }
    let router = AudioRouter(audio, preferredInput: restored.preferredInputUID)
    router.wirelessInputs = ["wireless"]
    router.refreshDevices(at: 0)
    var settings = pair
    settings.fallbackUID = ""
    router.update(receiver: "rx", settings: settings, availability: .unavailable, at: 1)
    router.advance(to: 2)
    #expect(audio.current == "internal")
    #expect(router.preferredInput == "headset")

    audio.available.append("headset")
    router.refreshDevices(at: 3)
    router.advance(to: 4)
    #expect(audio.current == "headset")
    #expect(router.preferredInput == "headset")
}

@Test("System input status follows manual changes with automatic switching off")
func defaultInputStatusWithoutRouting() {
    let audio = FakeAudio()
    let router = AudioRouter(audio)
    router.refreshDevices(at: 0)
    #expect(router.status.current == "headset")

    var settings = pair
    settings.automatic = false
    router.update(receiver: "rx", settings: settings, availability: .available, at: 1)
    audio.current = "internal"
    router.observeDefault(at: 2)
    #expect(router.status.current == "internal")
    router.update(receiver: "rx", settings: settings, availability: .unavailable, at: 3)
    router.advance(to: 4)
    #expect(audio.requested.isEmpty)

    audio.current = nil
    router.observeDefault(at: 5)
    #expect(router.status.current == nil)
}

@Test("T11/T12: no first acquisition on unknown, debounce flaps, avoid duplicate writes")
func routingDebounce() {
    let audio = FakeAudio()
    let router = AudioRouter(audio)
    router.refreshDevices(at: 0)
    router.update(receiver: "rx", settings: pair, availability: .unknown, at: 0)
    router.advance(to: 10)
    #expect(audio.requested.isEmpty)
    router.update(receiver: "rx", settings: pair, availability: .available, at: 10)
    router.update(receiver: "rx", settings: pair, availability: .unavailable, at: 10.1)
    router.update(receiver: "rx", settings: pair, availability: .available, at: 10.2)
    router.advance(to: 10.4)
    #expect(audio.requested.isEmpty)
    router.advance(to: 10.6)
    #expect(audio.requested == ["wireless"])
    router.update(receiver: "rx", settings: pair, availability: .available, at: 11)
    router.advance(to: 12)
    #expect(audio.requested == ["wireless"])
    router.update(receiver: "rx", settings: pair, availability: .unknown, at: 12)
    router.advance(to: 13)
    #expect(audio.requested == ["wireless", "internal"])
    router.stop(at: 14)
    #expect(audio.current == "headset")
}

@Test("T12: failed sets retry, missing fallback and same-input pairs are rejected")
func routeErrors() {
    let audio = FakeAudio()
    let router = AudioRouter(audio)
    router.refreshDevices(at: 0)
    audio.failing = true
    router.update(receiver: "rx", settings: pair, availability: .available, at: 1)
    router.advance(to: 1.4)
    #expect(router.status.error != nil)
    #expect(audio.current == "headset")
    audio.failing = false
    router.advance(to: 3.5)
    #expect(audio.current == "wireless")
    audio.available.removeAll { $0 == "internal" }
    router.refreshDevices(at: 4)
    router.update(receiver: "rx", settings: pair, availability: .unavailable, at: 5)
    router.advance(to: 8)
    #expect(audio.requested == ["wireless", "wireless"])
    #expect(router.status.error != nil)
    var invalid = pair
    invalid.fallbackUID = "wireless"
    router.update(receiver: "rx", settings: invalid, availability: .available, at: 9)
    #expect(router.status.error != nil)
}

@Test("T13: manual default selection persists through repeats, errors and exit")
func manualRouting() {
    let audio = FakeAudio()
    let router = AudioRouter(audio)
    router.refreshDevices(at: 0)
    router.update(receiver: "rx", settings: pair, availability: .available, at: 1)
    router.advance(to: 2)
    audio.current = "headset"
    router.observeDefault(at: 2.5)
    #expect(router.status.manual)
    router.update(receiver: "rx", settings: pair, availability: .available, at: 3)
    router.update(receiver: "rx", settings: pair, availability: .unknown, at: 4)
    router.update(receiver: "rx", settings: pair, availability: .available, at: 5)
    router.advance(to: 6)
    #expect(audio.requested == ["wireless"])
    #expect(audio.current == "headset")
    router.update(receiver: "rx", settings: pair, availability: .unavailable, at: 10)
    router.advance(to: 11)
    #expect(audio.current == "internal")
    audio.current = "headset"
    router.stop(at: 11.2)
    #expect(audio.current == "headset")
}

@Test("T14: verified receiver outage flushes pending gestures and keys without sending")
func wirelessSafety() {
    var safety = ReceiverSafety()
    #expect((!safety.apply(ReceiverState(health: .accessFailed))) == true)
    #expect(!safety.blocksMapping)
    var state = ReceiverState(health: .healthy, version: 2,
                              transmitters: [Transmitter(slot: 1, charging: false, battery: 7, level: 0)])
    #expect((!safety.apply(state)) == true)
    let keys = FakeOutput()
    let executor = ShortcutExecutor(output: keys)
    let gestures = GestureRecognizer()
    let button = testButton()
    let after = ActionStep(shortcut: Shortcut(keyCode: 36, modifiers: 0))
    let r = rule(61, .toggle, steps: [after])
    executor.handle(GestureOutput(button: button, rule: r, focus: 0), at: 0)
    let context = RuleContext(rules: [.single: r, .double: rule(36)])
    _ = gestures.input(button, pressed: true, at: 1) { context }
    _ = gestures.input(button, pressed: false, at: 1.05) { context }
    state.transmitters = [Transmitter(slot: 1, charging: true, battery: 7, level: 0)]
    if safety.apply(state) {
        gestures.cancel(deviceID: button.deviceID)
        executor.cancel(deviceID: button.deviceID)
    }
    #expect(safety.blocksMapping)
    #expect(gestures.advance(to: 2).isEmpty)
    executor.advance(to: 4)
    #expect(keys.events.map(\.key) == [61, 61])
    state.transmitters = [Transmitter(slot: 2, charging: false, battery: nil, level: 0)]
    #expect((!safety.apply(state)) == true)
    #expect(!safety.blocksMapping)
    #expect((safety.apply(ReceiverState(health: .stopped))) == true)
    #expect((!safety.apply(ReceiverState(health: .stale))) == true)
}

@Test("T15: application precedence, explicit disable, focus fallback and linked files")
func appRules() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let settings = VoiceSettings(home: root)
    #expect(settings.refresh(force: true))
    #expect(settings.linked[.codexVoice]?.status == .missing)
    let file = root.appendingPathComponent(".codex/keybindings.json")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("[{\"command\":\"globalDictationHold\",\"key\":\"Ctrl+RightOption+Backslash\"}]".utf8).write(to: file)
    #expect(settings.refresh())
    #expect(settings.linked[.codexHold]?.status == .loaded)
    #expect(settings.linked[.codexHold]?.keys.first?.modifierSides == [61])
    #expect(settings.linked[.codexVoice]?.status == .unset)
    let ordinary = Mapping(source: source(), shortcut: Shortcut(keyCode: 61, modifiers: 0))
    var specific = Mapping(source: source(), appID: " COM.OPENAI.CODEX ", preset: .codexHold)
    #expect(settings.effectiveRules([ordinary, specific], frontmost: "com.openai.codex", latched: [],
                                    dictationFallback: false)[.single]?.shortcut.keyCode == 42)
    specific.action = .disabled
    #expect(settings.effectiveRules([ordinary, specific], frontmost: "com.openai.codex", latched: [],
                                    dictationFallback: false).isEmpty)
    #expect(settings.effectiveRules([ordinary, specific], frontmost: "com.example.other", latched: [],
                                    dictationFallback: false)[.single]?.shortcut.keyCode == 61)
    try Data("invalid".utf8).write(to: file, options: .atomic)
    #expect(settings.refresh())
    #expect(settings.linked[.codexHold]?.status == .invalid)
    let focused = Mapping(source: source(), action: .toggle, preset: .focusedVoice)
    #expect(settings.resolve(focused, app: "com.example.other", dictationFallback: false) == nil)
    #expect(settings.resolve(focused, app: "com.example.other", dictationFallback: true)?.followUp.count == 1)
    #expect(VoiceSettings.parse(.claudeEntry, root: ["preferences": ["quickEntryShortcut": "off"]]).status == .off)
}

@Test("T17: diagnostics strip textual identifiers and omit known identity-bearing frames")
func redaction() throws {
    let ascii = Array("SERIAL123456".utf8)
    let raw = ([0x02] + ascii + [0x07]).map { String(format: "%02x", $0) }.joined()
    let input: [String: Any] = ["endpoint": 134, "interface": 6, "timestamp_ms": 400, "length": ascii.count + 2, "data_hex": raw]
    let packet = try #require(DiagnosticPacket.sanitize(input, since: 100))
    #expect(packet.data_hex == "02" + String(repeating: "00", count: ascii.count) + "07")
    #expect(packet.elapsed_ms == 300)
    #expect(DiagnosticPacket.sanitize(input, since: 401) == nil)
    var identity = input
    identity["length"] = 14
    identity["data_hex"] = "550e040000000000005b03001234"
    #expect(DiagnosticPacket.sanitize(identity, since: 100)?.data_hex == String(repeating: "00", count: 14))
    identity["endpoint"] = 6
    #expect(DiagnosticPacket.sanitize(identity, since: 100) == nil)
}

@Test("T17: signed update only accepts newer verified releases and exact image bytes")
func signedUpdates() throws {
    let key = Curve25519.Signing.PrivateKey()
    let artifact = Data("test disk image".utf8)
    let hash = SHA256.hash(data: artifact).map { String(format: "%02x", $0) }.joined()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let release = SignedRelease(schema: 1, version: "1.2.0", expires: now + 3600,
                                asset: URL(string: "https://reflex.example/Reflex.dmg")!, bytes: artifact.count, sha256: hash)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let payload = try encoder.encode(release)
    let signature = try key.signature(for: payload)
    let envelope = try encoder.encode(SignedRelease.Envelope(payload: payload, signature: signature))
    #expect(try SignedRelease.verify(envelope, key: key.publicKey.rawRepresentation, now: now, installed: "1.1.0") == release)
    #expect(try SignedRelease.verify(envelope, key: key.publicKey.rawRepresentation, now: now, installed: "1.3.0") == nil)
    let tampered = try encoder.encode(SignedRelease.Envelope(payload: payload + Data([32]), signature: signature))
    #expect(throws: (any Error).self) {
        try SignedRelease.verify(tampered, key: key.publicKey.rawRepresentation, now: now, installed: "1.1.0")
    }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try artifact.write(to: file)
    try release.verifyArtifact(file)
    try (artifact + Data([0])).write(to: file)
    #expect(throws: (any Error).self) { try release.verifyArtifact(file) }
}

@Test("T11/T16: a replaced helper cannot publish its exit or buffered status")
@MainActor
func helperGeneration() async throws {
    let process = HelperProcess(executable: URL(fileURLWithPath: "/bin/sh"))
    defer { process.stop() }
    var lines: [String] = []
    var exits: [Int32] = []
    process.onLine = { lines.append(String(decoding: $0, as: UTF8.self)) }
    process.onExit = { exits.append($0) }
    try process.start(["-c", "printf '%s\\n' old; sleep 1"])
    try process.start(["-c", "printf '%s\\n' new; exit 7"])
    let start = ContinuousClock.now
    while exits.isEmpty && ContinuousClock.now - start < .seconds(3) {
        try await Task.sleep(for: .milliseconds(30))
    }
    #expect(lines == ["new"])
    #expect(exits == [7])
    #expect(!process.isRunning)
}

@Test("DJI battery bands read as words with matching symbols, and charging wins")
func batteryStatus() {
    func status(_ band: Int?, charging: Bool? = false) -> String? {
        Transmitter(slot: 1, charging: charging, battery: band, level: nil).batteryStatus.map {
            "\(AppLanguage.simplifiedChinese($0.label)) \($0.symbol)"
        }
    }
    #expect(status(1) == "满电 battery.100percent")
    #expect(status(3) == "充足 battery.75percent")
    #expect(status(4) == "一半左右 battery.50percent")
    #expect(status(6) == "电量低 battery.25percent")
    #expect(status(7) == "即将关机 battery.0percent")
    #expect(status(3, charging: true) == "充电中 battery.100percent.bolt")
    #expect(status(nil, charging: nil) == nil)
    #expect(AppLanguage.simplifiedChinese("DJI Mic · \(AppLanguage.simplifiedChinese("Connected"))") == "DJI 麦克风 · 已连接")

    let tx = { (slot: Int, band: Int?) in Transmitter(slot: slot, charging: false, battery: band, level: nil) }
    var state = ReceiverState(health: .healthy, version: 2, transmitters: [tx(2, 6), tx(1, 3)])
    #expect(state.batteryTransmitters.map(\.slot) == [1, 2])
    state.transmitters = [tx(1, 3), tx(2, nil)]
    #expect(state.batteryTransmitters.map(\.slot) == [1])
    state.health = .stale
    #expect(state.batteryTransmitters.isEmpty)
}
