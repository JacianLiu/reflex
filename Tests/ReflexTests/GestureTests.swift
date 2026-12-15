import Foundation
import CoreGraphics
import Testing
@testable import Reflex

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

func testButton(device: UInt64 = 1, usage: Int = 233) -> LiveButton {
    LiveButton(deviceID: device, page: 12, usage: usage)
}

func rule(_ key: UInt16, _ action: ActionType = .tap, steps: [ActionStep] = []) -> ActiveRule {
    ActiveRule(id: UUID(), action: action, shortcut: Shortcut(keyCode: key, modifiers: 0), followUp: steps)
}

func source(_ name: String = "Controller", vendor: Int = 23, product: Int = 160,
            transport: String = "USB", instance: String = "one") -> ButtonSource {
    ButtonSource(vendorID: vendor, productID: product, usagePage: 12, usage: 233, deviceName: name,
                 device: HIDIdentity(transport: transport, primaryPage: 12, primaryUsage: 1,
                                     interface: 3, anchor: instance, location: 1), duration: .paired)
}

@Test("T01: migration preserves settings, key sides, modes, and the old window")
func migration() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let suite = "reflex-test-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }
    let file = root.appendingPathComponent("config.json")
    defaults.set(try fixture("vibekey-mappings"), forKey: "mappings")
    defaults.set(false, forKey: "enabled")
    defaults.set(true, forKey: "showInMenuBar")
    let old = ConfigurationStore(url: file, defaults: defaults).load()
    #expect(old.schemaVersion == 2)
    #expect(old.multiPressMS == 300)
    #expect(!old.enabled)
    #expect(old.mappings.map(\.gesture) == [.single, .hold, .double, .longPress])
    #expect(old.mappings.map(\.action) == [.toggle, .mirrorHold, .tap, .tap])
    #expect(old.mappings[0].legacyToggleOnDown)
    #expect(old.mappings[0].shortcut?.keyCode == 61)
    #expect(old.mappings[1].shortcut?.keyCode == 55)
    #expect(!old.mappings[1].enabled)
    #expect(defaults.bool(forKey: "showInMenuBar"))
    #expect(ConfigurationStore(url: file, defaults: defaults).load() == old)
    #expect(defaults.data(forKey: "mappings") != nil)
}

@Test("T01: unsupported configuration stays intact")
func malformedConfig() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let content = Data("{\"schemaVersion\":99}".utf8)
    try content.write(to: file)
    let store = ConfigurationStore(url: file)
    _ = store.load()
    store.save(Configuration())
    #expect(store.issue != nil)
    #expect(try Data(contentsOf: file) == content)
}

@Test("T02: learning and mapping two same-model HID interfaces independently")
func independentHID() {
    var learn = ButtonLearning()
    let first = source()
    let second = source(instance: "two")
    let left = ButtonEvent(source: first, pressed: true, deviceID: 10)
    let right = ButtonEvent(source: second, pressed: true, deviceID: 11)
    #expect(learn.receive(left) == first)
    #expect(learn.receive(right) == second)
    let firstRule = Mapping(source: first, shortcut: Shortcut(keyCode: 61, modifiers: 0))
    let secondRule = Mapping(source: second, shortcut: Shortcut(keyCode: 105, modifiers: 0))
    let index = BindingIndex([firstRule, secondRule]) { $0.device?.anchor == "one" ? [10] : [11] }
    #expect(index.active[left.key] == [firstRule])
    #expect(index.active[right.key] == [secondRule])
    let ambiguous = BindingIndex([firstRule]) { _ in [10, 11] }
    #expect(ambiguous.active.isEmpty)
    #expect(ambiguous.instances[first.group]?.count == 2)
    #expect(!first.isDJI && !second.isDJI)
}

@Test("A new physical button gets one Single rule and later gestures stay with that button")
@MainActor
func addButtonAndGestures() throws {
    let model = AppModel(smokeTest: true)
    defer { model.stop() }
    let physicalButton = source("Headset", instance: "device-first")
    let otherButton = source("Headset", instance: "device-second")
    model.addLearnedButton(physicalButton, deviceID: 10)
    let first = try #require(model.mappings.first)
    #expect(model.mappings.count == 1)
    #expect(first.gesture == .single && first.action == .tap && first.shortcut == nil)

    model.addGesture(.double, to: physicalButton)
    model.addLearnedButton(physicalButton, deviceID: 10)
    model.addGesture(.double, to: physicalButton)
    model.addLearnedButton(otherButton, deviceID: 11)
    #expect(model.mappings.map(\.gesture) == [.single, .double, .single])
    #expect(model.mappings.map(\.source.group) == [physicalButton.group, physicalButton.group, otherButton.group])
    #expect(model.mappings.first?.id == first.id)

    model.addGesture(.double, to: physicalButton, appID: "com.example.app")
    model.addGesture(.double, to: physicalButton, appID: " COM.EXAMPLE.APP ")
    #expect(model.mappings.map(\.normalizedApp) == ["", "", "com.example.app", ""])
    #expect(model.availableGestures(for: physicalButton) == [.triple, .longPress, .hold])
    model.addGesture(.hold, to: physicalButton)
    #expect(model.mappings.first(where: { $0.gesture == .hold })?.action == .mirrorHold)

    let dji = source("DJI", vendor: 0x2CA3, product: 0x4011)
    model.addLearnedButton(dji, deviceID: 12)
    model.addGesture(.hold, to: dji)
    #expect(model.availableGestures(for: dji) == [.double, .triple])
    #expect(model.mappings.last?.gesture == .single)
}

@Test("T02: learning an external shortcut chord selects the nonmodifier key")
func learnChord() {
    var modifier = source()
    modifier.usagePage = 7
    modifier.usage = 0xE6
    var key = modifier
    key.usage = 0x0D
    var learn = ButtonLearning()
    #expect(learn.receive(ButtonEvent(source: modifier, pressed: true, deviceID: 1)) == nil)
    #expect(learn.receive(ButtonEvent(source: key, pressed: true, deviceID: 1)) == key)
    #expect(learn.receive(ButtonEvent(source: modifier, pressed: false, deviceID: 1)) == nil)
}

@Test("T02: saved mappings follow a specific headset after it reconnects at a different port")
func restoreHeadsetMappings() throws {
    let first = source("USB Headset", instance: "device-first")
    let second = source("USB Headset", instance: "device-second")
    let mappings = [
        Mapping(source: first, shortcut: Shortcut(keyCode: 61, modifiers: 0)),
        Mapping(source: second, shortcut: Shortcut(keyCode: 105, modifiers: 0)),
    ]
    let stored = try JSONDecoder().decode([Mapping].self, from: JSONEncoder().encode(mappings))
    var current = try #require(second.device)
    current.location = 3
    let index = BindingIndex(stored) { saved in
        saved.matches(vendor: second.vendorID, product: second.productID, identity: current) ? [77] : []
    }
    #expect(index.instances[first.group] == [])
    #expect(index.active[testButton(device: 77)] == [mappings[1]])
    #expect(!first.matches(vendor: second.vendorID, product: second.productID + 1, identity: current))

    let portMapping = source("USB Headset", instance: "port-1")
    #expect(!portMapping.matches(vendor: second.vendorID, product: second.productID, identity: current))
    #expect(portMapping.matches(vendor: second.vendorID, product: second.productID, identity: current,
                                previousAnchor: "port-1"))
}

@Test("T03: single press fires immediately on release and ignores stray edges")
func immediateSingle() {
    let engine = GestureRecognizer()
    let button = testButton()
    let r = rule(61)
    let context = RuleContext(rules: [.single: r])
    #expect(engine.input(button, pressed: false, at: 1) { context }.isEmpty)
    #expect(engine.input(button, pressed: true, at: 1.01) { context }.isEmpty)
    #expect(engine.input(button, pressed: true, at: 1.03) { context }.isEmpty)
    #expect(engine.input(button, pressed: false, at: 1.06) { context }.map(\.rule) == [r])
    #expect(engine.nextDeadline == nil)
    #expect(engine.input(button, pressed: false, at: 1.07) { context }.isEmpty)
}

@Test("T04: only the configured press count runs, with a boundary and no early single")
func multipleClicks() {
    let engine = GestureRecognizer()
    let button = testButton()
    let one = rule(61), two = rule(42), three = rule(36)
    let context = RuleContext(rules: [.single: one, .double: two, .triple: three], window: 0.42)
    func click(_ time: Double) -> [GestureOutput] {
        #expect(engine.input(button, pressed: true, at: time) { context }.isEmpty)
        #expect(engine.input(button, pressed: true, at: time + 0.01) { context }.isEmpty)
        return engine.input(button, pressed: false, at: time + 0.06) { context }
    }
    #expect(click(1).isEmpty)
    #expect(engine.advance(to: 1.479).isEmpty)
    #expect(engine.advance(to: 1.481).map(\.rule) == [one])
    #expect(click(2).isEmpty)
    #expect(click(2.2).isEmpty)
    #expect(engine.advance(to: 2.7).map(\.rule) == [two])
    #expect(click(3).isEmpty)
    #expect(click(3.2).isEmpty)
    #expect(click(3.4).map(\.rule) == [three])
    #expect(engine.advance(to: 4).isEmpty)
}

@Test("T04: an unconfigured count is discarded, bounce and unfinished DJI press don't submit")
func discardClicks() {
    let engine = GestureRecognizer()
    let button = testButton()
    let context = RuleContext(rules: [.single: rule(5), .triple: rule(7)], duration: .shortPair)
    func edge(_ down: Bool, _ at: Double) -> [GestureOutput] {
        engine.input(button, pressed: down, at: at) { context }
    }
    #expect(edge(true, 1).isEmpty)
    #expect(edge(false, 1.06).isEmpty)
    #expect(edge(true, 1.07).isEmpty)
    #expect(edge(false, 1.075).isEmpty)
    #expect(edge(true, 1.2).isEmpty)
    #expect(edge(false, 1.25).isEmpty)
    #expect(engine.advance(to: 1.8).isEmpty)
    #expect(edge(true, 2).isEmpty)
    #expect(edge(false, 2.05).isEmpty)
    #expect(edge(true, 2.15).isEmpty)
    #expect(engine.advance(to: 2.8).isEmpty)
    #expect(edge(false, 3).isEmpty)
}

@Test("Multi-press limits accept 10 ms globally and per button without changing the default")
func minimumMultiPressConfiguration() throws {
    var config = Configuration()
    var button = source()
    #expect(config.multiPressMS == 200)
    #expect(Configuration.multiPressRange == 10...800)
    #expect(Configuration.multiPressPresets.first == 10)
    #expect(Configuration.multiPressPresets.allSatisfy { Configuration.multiPressRange.contains($0) })
    for (value, expected) in [(-1, 10), (0, 10), (9, 10), (10, 10), (20, 20), (50, 50),
                              (150, 150), (200, 200), (800, 800), (801, 800)] {
        config.multiPressMS = value
        #expect(config.multiPressWindow(for: button) == expected)
        button.multiPressMS = value
        config.multiPressMS = 420
        #expect(config.multiPressWindow(for: button) == expected)
        button.multiPressMS = nil
    }
    config.multiPressMS = 10
    button.multiPressMS = 20
    config.mappings = [Mapping(source: button)]
    let restored = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(config))
    #expect(restored == config)
    #expect(restored.multiPressWindow(for: source()) == 10)
    #expect(restored.multiPressWindow(for: restored.mappings[0].source) == 20)
}

@Test("The 10 ms override updates every gesture on its button and can return to the general setting")
@MainActor
func minimumMultiPressOverride() {
    let model = AppModel(smokeTest: true)
    defer { model.stop() }
    let button = source()
    let other = source(instance: "other")
    model.addLearnedButton(button, deviceID: 10)
    model.addGesture(.double, to: button)
    model.addLearnedButton(other, deviceID: 11)
    model.setMultiPressWindow(10, for: button)
    #expect(model.mappings.filter { $0.source.group == button.group }.map(\.source.multiPressMS) == [10, 10])
    #expect(model.mappings.last?.source.multiPressMS == nil)
    #expect(model.configuration.multiPressWindow(for: model.mappings[0].source) == 10)
    model.setMultiPressWindow(nil, for: button)
    #expect(model.mappings.allSatisfy { $0.source.multiPressMS == nil })
    #expect(model.configuration.multiPressWindow(for: model.mappings[0].source) == 200)
}

@Test("A 10 ms window waits exactly until expiry and never submits the single early")
func minimumMultiPressDeadline() throws {
    let engine = GestureRecognizer()
    let one = rule(61)
    var config = Configuration()
    config.multiPressMS = 10
    let context = RuleContext(rules: [.single: one, .double: rule(36)], duration: .shortPair,
                              window: Double(config.multiPressWindow(for: source())) / 1000)
    #expect(engine.input(testButton(), pressed: true, at: 1) { context }.isEmpty)
    #expect(engine.input(testButton(), pressed: false, at: 1.05) { context }.isEmpty)
    let deadline = try #require(engine.nextDeadline)
    #expect(abs(deadline - 1.06) < 0.000001)
    #expect(engine.advance(to: deadline - 0.000001).isEmpty)
    #expect(engine.advance(to: deadline).map(\.rule) == [one])
    #expect(engine.nextDeadline == nil)
    #expect(engine.advance(to: 2).isEmpty)
}

@Test("A 10 ms window accepts fast double and rolling triple presses without treating them as bounce")
func minimumMultiPressCounts() {
    for duration in [ButtonDuration.paired, .shortPair, .pulse] {
        let engine = GestureRecognizer()
        let one = rule(61), two = rule(42), three = rule(36)
        let doubleContext = RuleContext(rules: [.single: one, .double: two], duration: duration, window: 0.01)
        let tripleContext = RuleContext(rules: [.single: one, .double: two, .triple: three], duration: duration, window: 0.01)
        func click(_ time: Double, _ context: RuleContext) -> [GestureOutput] {
            let down = engine.input(testButton(), pressed: true, at: time) { context }
            if duration == .pulse { return down }
            #expect(down.isEmpty)
            return engine.input(testButton(), pressed: false, at: time + 0.002) { context }
        }
        #expect(click(1, doubleContext).isEmpty)
        #expect(click(1.008, doubleContext).map(\.rule) == [two])
        #expect(engine.nextDeadline == nil)
        #expect(click(2, tripleContext).isEmpty)
        #expect(click(2.008, tripleContext).isEmpty)
        #expect(click(2.016, tripleContext).map(\.rule) == [three])
        #expect(engine.nextDeadline == nil)
        #expect(engine.advance(to: 3).isEmpty)
    }
}

@Test("A second press at the 10 ms deadline starts a new sequence, not a double")
func minimumMultiPressExpiredSequence() throws {
    let engine = GestureRecognizer()
    let one = rule(61)
    let context = RuleContext(rules: [.single: one, .double: rule(42)], duration: .shortPair, window: 0.01)
    #expect(engine.input(testButton(), pressed: true, at: 1) { context }.isEmpty)
    #expect(engine.input(testButton(), pressed: false, at: 1.002) { context }.isEmpty)
    let deadline = try #require(engine.nextDeadline)
    #expect(engine.input(testButton(), pressed: true, at: deadline) { context }.map(\.rule) == [one])
    #expect(engine.input(testButton(), pressed: false, at: deadline + 0.002) { context }.isEmpty)
    #expect(engine.advance(to: deadline + 0.02).map(\.rule) == [one])
    #expect(engine.nextDeadline == nil)
}

@Test("A 10 ms window still rejects contact bounce for paired and pulse reports")
func minimumMultiPressBounce() {
    for duration in [ButtonDuration.shortPair, .pulse] {
        let engine = GestureRecognizer()
        let two = rule(42)
        let context = RuleContext(rules: [.single: rule(61), .double: two], duration: duration, window: 0.01)
        #expect(engine.input(testButton(), pressed: true, at: 1) { context }.isEmpty)
        if duration != .pulse {
            #expect(engine.input(testButton(), pressed: false, at: 1.001) { context }.isEmpty)
        }
        #expect(engine.input(testButton(), pressed: true, at: 1.002) { context }.isEmpty)
        #expect(engine.input(testButton(), pressed: false, at: 1.003) { context }.isEmpty)
        #expect(engine.input(testButton(), pressed: true, at: 1.008) { context }.map(\.rule) == (duration == .pulse ? [two] : []))
        if duration != .pulse {
            #expect(engine.input(testButton(), pressed: false, at: 1.009) { context }.map(\.rule) == [two])
        }
        #expect(engine.nextDeadline == nil)
    }
}

@Test("A short DJI window reduces the single wait while retaining double press")
func shortDJIWindow() throws {
    let engine = GestureRecognizer()
    let output = FakeOutput()
    let executor = ShortcutExecutor(output: output)
    let button = testButton()
    var dji = source(vendor: 0x2CA3, product: 0x4011)
    let config = Configuration()
    #expect(config.multiPressWindow(for: dji) == 200)
    dji.multiPressMS = 150
    let restored = try JSONDecoder().decode(ButtonSource.self, from: JSONEncoder().encode(dji))
    let window = Double(config.multiPressWindow(for: restored)) / 1000
    let context = RuleContext(rules: [.single: rule(61), .double: rule(36)], duration: .shortPair, window: window)

    #expect(engine.input(button, pressed: true, at: 1) { context }.isEmpty)
    #expect(engine.input(button, pressed: false, at: 1.05) { context }.isEmpty)
    #expect(engine.advance(to: 1.199).isEmpty)
    for event in engine.advance(to: 1.201) { executor.handle(event, at: 1.201) }
    #expect(output.events == [.init(key: 61, down: true)])
    executor.advance(to: 1.3)

    #expect(engine.input(button, pressed: true, at: 2) { context }.isEmpty)
    #expect(engine.input(button, pressed: false, at: 2.05) { context }.isEmpty)
    #expect(engine.input(button, pressed: true, at: 2.16) { context }.isEmpty)
    for event in engine.input(button, pressed: false, at: 2.21, resolve: { context }) {
        executor.handle(event, at: 2.21)
    }
    #expect(output.events.map(\.key) == [61, 61, 36])
    #expect(engine.nextDeadline == nil)
}

@Test("A 200 ms window restarts after every short press and stops at the highest configured count")
func rollingMultiPressWindow() {
    let engine = GestureRecognizer()
    let one = rule(61), two = rule(42), three = rule(36)
    let doubleOnly = RuleContext(rules: [.single: one, .double: two], duration: .shortPair)
    let tripleEnabled = RuleContext(rules: [.single: one, .double: two, .triple: three], duration: .shortPair)

    func click(_ time: Double, _ context: RuleContext) -> [GestureOutput] {
        #expect(engine.input(testButton(), pressed: true, at: time) { context }.isEmpty)
        return engine.input(testButton(), pressed: false, at: time + 0.01) { context }
    }

    #expect(click(1, doubleOnly).isEmpty)
    #expect(engine.advance(to: 1.209).isEmpty)
    #expect(engine.advance(to: 1.211).map(\.rule) == [one])
    #expect(click(2, doubleOnly).isEmpty)
    #expect(click(2.04, doubleOnly).map(\.rule) == [two])
    #expect(engine.nextDeadline == nil)

    #expect(click(3, tripleEnabled).isEmpty)
    #expect(click(3.04, tripleEnabled).isEmpty)
    #expect(click(3.09, tripleEnabled).map(\.rule) == [three])
    #expect(engine.nextDeadline == nil)

    #expect(click(4, tripleEnabled).isEmpty)
    #expect(click(4.19, tripleEnabled).isEmpty)
    #expect(engine.advance(to: 4.211).isEmpty)
    #expect(click(4.38, tripleEnabled).map(\.rule) == [three])
    #expect(engine.nextDeadline == nil)

    #expect(click(5, tripleEnabled).isEmpty)
    #expect(click(5.19, tripleEnabled).isEmpty)
    #expect(engine.advance(to: 5.399).isEmpty)
    #expect(engine.advance(to: 5.401).map(\.rule) == [two])
}

@Test("T04: a configured pulse does not require a paired release")
func pulse() {
    let engine = GestureRecognizer()
    let button = testButton()
    let single = rule(61)
    let context = RuleContext(rules: [.single: single], duration: .pulse)
    #expect(engine.input(button, pressed: true, at: 1) { context }.map(\.rule) == [single])
    #expect(engine.input(button, pressed: true, at: 1.005) { context }.isEmpty)
    #expect(engine.input(button, pressed: true, at: 1.4) { context }.map(\.rule) == [single])
}

@Test("T05: overlapping buttons and reconnect IDs never share click state")
func concurrentGestures() {
    let engine = GestureRecognizer()
    let first = testButton(device: 10)
    let second = testButton(device: 10, usage: 234)
    let third = testButton(device: 11)
    let context = RuleContext(rules: [.single: rule(4), .double: rule(5)])
    for (index, button) in [first, second, third].enumerated() {
        let now = 1 + Double(index) * 0.06
        #expect(engine.input(button, pressed: true, at: now) { context }.isEmpty)
        #expect(engine.input(button, pressed: false, at: now + 0.05) { context }.isEmpty)
    }
    engine.cancel(deviceID: 10)
    #expect(engine.advance(to: 2).map(\.button) == [third])
    let reconnect = testButton(device: 12)
    #expect(engine.input(reconnect, pressed: false, at: 3) { context }.isEmpty)
}

@Test("T06: long press fires once at threshold and clears preceding clicks")
func longPress() {
    let engine = GestureRecognizer()
    let button = testButton()
    let long = rule(61)
    let context = RuleContext(rules: [.longPress: long, .single: rule(9), .double: rule(5)])
    _ = engine.input(button, pressed: true, at: 1) { context }
    _ = engine.input(button, pressed: false, at: 1.06) { context }
    _ = engine.input(button, pressed: true, at: 1.12) { context }
    #expect(engine.advance(to: 1.618).isEmpty)
    #expect(engine.advance(to: 1.622).map(\.rule) == [long])
    #expect(engine.input(button, pressed: false, at: 2) { context }.isEmpty)
    #expect(engine.advance(to: 3).isEmpty)
}

final class FakeOutput: ShortcutOutput {
    struct Event: Equatable { let key: UInt16; let down: Bool }
    var available = true
    var physical: Set<UInt16> = []
    var events: [Event] = []
    func physicalKeyIsDown(_ code: UInt16) -> Bool { physical.contains(code) }
    func send(_ shortcut: Shortcut, pressed: Bool, heldModifiers: [UInt16]) {
        events.append(Event(key: shortcut.keyCode, down: pressed))
    }
}

private final class QuartzOutput: ShortcutOutput {
    let available = true
    private var hidKeys: Set<UInt16> = []
    var events: [FakeOutput.Event] = []
    func physicalKeyIsDown(_ code: UInt16) -> Bool { hidKeys.contains(code) }
    func send(_ shortcut: Shortcut, pressed: Bool, heldModifiers: [UInt16]) {
        KeySender.sendKeyboardEvent(shortcut, pressed: pressed, heldModifiers: heldModifiers,
                                    physicalKeyIsDown: physicalKeyIsDown) { event, tap in
            let key = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let down = event.type == .flagsChanged
                ? event.flags.rawValue & (modifierSideBits[key] ?? 0) != 0
                : event.type == .keyDown
            events.append(.init(key: key, down: down))
            // Measured on macOS: posting at the HID tap feeds back into its key-state table.
            if tap == .cghidEventTap {
                if down { hidKeys.insert(key) }
                else { hidKeys.remove(key) }
            }
        }
    }
}

@Test("Two DJI taps each press and release Command-Shift-P", arguments: [false, true])
func repeatedDJIChord(sideSpecific: Bool) {
    let out = QuartzOutput()
    let executor = ShortcutExecutor(output: out)
    let gestures = GestureRecognizer()
    let button = testButton()
    let shortcut = Shortcut(keyCode: 35, modifiers: 0x120000, modifierSides: sideSpecific ? [55, 56] : nil)
    let action = ActiveRule(id: UUID(), action: .tap, shortcut: shortcut, followUp: [])
    let context = RuleContext(rules: [.single: action], duration: .shortPair)
    for time in [1.0, 2.0] {
        #expect(gestures.input(button, pressed: true, at: time) { context }.isEmpty)
        let completed = gestures.input(button, pressed: false, at: time + 0.03) { context }
        #expect(completed.count == 1)
        for event in completed { executor.handle(event, at: time + 0.03) }
        executor.advance(to: time + 0.1)
    }
    let cycle: [FakeOutput.Event] = sideSpecific
        ? [.init(key: 55, down: true), .init(key: 56, down: true), .init(key: 35, down: true),
           .init(key: 35, down: false), .init(key: 56, down: false), .init(key: 55, down: false)]
        : [.init(key: 35, down: true), .init(key: 35, down: false)]
    #expect(out.events == cycle + cycle)
}

@Test("A side-specific Option chord emits real modifier edges around the main key")
func sideSpecificChord() {
    let out = FakeOutput()
    let executor = ShortcutExecutor(output: out)
    let shortcut = Shortcut(keyCode: 47, modifiers: 0x80000, modifierSides: [61])
    let action = ActiveRule(id: UUID(), action: .tap, shortcut: shortcut, followUp: [])
    let event = GestureOutput(button: testButton(), rule: action, focus: 0)
    executor.handle(event, at: 1)
    #expect(out.events == [.init(key: 61, down: true), .init(key: 47, down: true)])
    out.available = false
    executor.cancel()
    out.available = true
    executor.recoverReleases()
    #expect(out.events.suffix(2) == [.init(key: 47, down: false), .init(key: 61, down: false)])

    out.events.removeAll()
    out.physical = [61]
    executor.handle(event, at: 2)
    executor.advance(to: 2.06)
    #expect(out.events == [.init(key: 47, down: true), .init(key: 47, down: false)])

    out.events.removeAll()
    out.physical.removeAll()
    executor.handle(event, at: 3)
    let holdOption = GestureOutput(button: testButton(device: 2), rule: rule(61, .toggle), focus: 0)
    executor.handle(holdOption, at: 3.02)
    executor.advance(to: 3.06)
    #expect(out.events == [.init(key: 61, down: true), .init(key: 47, down: true), .init(key: 47, down: false)])
    executor.cancel(deviceID: 2)
    #expect(out.events.last == .init(key: 61, down: false))
}

@Test("T06/T14: ownership uses the original key and abnormal releases discard Return")
func ownership() {
    let out = FakeOutput()
    let executor = ShortcutExecutor(output: out)
    let after = ActionStep(delayMS: 200, shortcut: Shortcut(keyCode: 36, modifiers: 0))
    let toggle = rule(61, .toggle, steps: [after])
    let hold = rule(61, .mirrorHold, steps: [after])
    let first = testButton(device: 10), second = testButton(device: 11)
    executor.handle(GestureOutput(button: first, rule: toggle, focus: 0), at: 0)
    executor.handle(GestureOutput(button: second, rule: hold, focus: 0), at: 0.1)
    #expect(out.events == [.init(key: 61, down: true)])
    let edited = ActiveRule(id: toggle.id, action: .toggle, shortcut: Shortcut(keyCode: 58, modifiers: 0), followUp: [])
    executor.handle(GestureOutput(button: first, rule: edited, focus: 0), at: 0.2)
    #expect(out.events.count == 1)
    executor.cancel(deviceID: 11)
    executor.cancel(deviceID: 10)
    executor.advance(to: 2)
    #expect(out.events == [.init(key: 61, down: true), .init(key: 61, down: false)])
}

@Test("T15/T16: focus, permission loss and emergency cleanup suppress queued actions")
func releaseGates() {
    let out = FakeOutput()
    let executor = ShortcutExecutor(output: out)
    let after = ActionStep(delayMS: 200, shortcut: Shortcut(keyCode: 36, modifiers: 0))
    let hold = rule(61, .mirrorHold, steps: [after])
    let button = testButton()
    executor.handle(GestureOutput(button: button, rule: hold, focus: 0), at: 1)
    executor.handle(GestureOutput(button: button, rule: hold, focus: 0, release: true), at: 1.1)
    executor.focus = 1
    executor.advance(to: 2)
    #expect(out.events.map(\.key) == [61, 61])
    executor.handle(GestureOutput(button: button, rule: hold, focus: 1), at: 2)
    out.available = false
    executor.cancel()
    #expect(executor.releasePending)
    executor.advance(to: 5)
    out.available = true
    executor.recoverReleases()
    #expect(!executor.releasePending)
    #expect(out.events.last == .init(key: 61, down: false))
    out.physical = [61]
    executor.handle(GestureOutput(button: button, rule: hold, focus: 1), at: 6)
    executor.cancel()
    #expect(out.events.count == 4)
}

@Test("T06: normal release runs ordered actions; timeout releases without sending")
func sequentialActions() {
    let out = FakeOutput()
    let executor = ShortcutExecutor(output: out)
    let steps = [ActionStep(delayMS: 200, shortcut: Shortcut(keyCode: 36, modifiers: 0)),
                 ActionStep(delayMS: 100, shortcut: Shortcut(keyCode: 48, modifiers: 0))]
    let toggle = rule(61, .toggle, steps: steps)
    let event = GestureOutput(button: testButton(), rule: toggle, focus: 0)
    executor.handle(event, at: 1)
    executor.handle(event, at: 2)
    executor.advance(to: 2.201)
    executor.advance(to: 2.255)
    executor.advance(to: 2.305)
    executor.advance(to: 2.36)
    #expect(out.events.map(\.key) == [61, 61, 36, 36, 48, 48])
    executor.toggleLimit = 1
    executor.handle(event, at: 3)
    executor.advance(to: 4)
    executor.advance(to: 5)
    #expect(out.events.suffix(2) == [.init(key: 61, down: true), .init(key: 61, down: false)])
}

private final class CountingOutput: ShortcutOutput {
    var available = true
    var count = 0
    func physicalKeyIsDown(_ code: UInt16) -> Bool { false }
    func send(_ shortcut: Shortcut, pressed: Bool, heldModifiers: [UInt16]) { count += 1 }
}

@Test("Local single-press processing uses no additional deadline")
func syntheticSingleLatency() {
    let output = CountingOutput()
    let recognizer = GestureRecognizer()
    let executor = ShortcutExecutor(output: output)
    let button = testButton()
    let context = RuleContext(rules: [.single: rule(61)])
    var measurements: [UInt64] = []
    for index in 0..<2_000 {
        let time = Double(index)
        _ = recognizer.input(button, pressed: true, at: time) { context }
        let start = DispatchTime.now().uptimeNanoseconds
        for event in recognizer.input(button, pressed: false, at: time + 0.06, resolve: { context }) {
            executor.handle(event, at: time + 0.06)
        }
        measurements.append(DispatchTime.now().uptimeNanoseconds - start)
        executor.advance(to: time + 0.12)
    }
    let p95 = measurements.sorted()[1899]
    print("Synthetic release → virtual output call p95: \(p95) ns (2,000 events, fake output)")
    #expect(output.count == 4_000)
    #expect(recognizer.nextDeadline == nil)
}

@Test("A serialized instance keeps its mapping group after moving USB ports")
func stablePortChange() {
    let first = source(instance: "device-abc")
    var moved = first
    moved.device?.location = 2
    #expect(first.group == moved.group)
}

@Test("FR-07: OpenLess fills its initial placeholder without overwriting a custom rule")
func openLessExample() {
    let wireless = source(vendor: 0x2CA3, product: 0x4011)
    let empty = Mapping(source: wireless)
    let custom = Mapping(source: wireless, gesture: .double, action: .toggle,
                         shortcut: Shortcut(keyCode: 105, modifiers: 0))
    let example = OpenLessExample.applying(to: [empty, custom], source: wireless)
    #expect(example.count == 3)
    #expect(example[0].id == empty.id)
    #expect(example[0].shortcut?.keyCode == 61)
    #expect(example[1] == custom)
    #expect(example[2].shortcut?.keyCode == 36)
    #expect(OpenLessExample.applying(to: example, source: wireless) == example)
}

@Test("A Right Option tap is released cleanly even when the HID state reports Left Option down")
func modifierRelease() {
    let rightOption = Shortcut(keyCode: 61, modifiers: 0)
    // After the synthetic press the HID state reports key 58, not 61.
    let reportsLeft: (UInt16) -> Bool = { $0 == 58 }
    let down = KeySender.flags(for: rightOption, pressed: true, heldModifiers: [], physicalKeyIsDown: reportsLeft)
    let up = KeySender.flags(for: rightOption, pressed: false, heldModifiers: [], physicalKeyIsDown: reportsLeft)
    #expect(down == 0x80140)
    #expect(up == 0x100)
    // A different modifier the user holds is still carried.
    let withShift = KeySender.flags(for: rightOption, pressed: false, heldModifiers: [], physicalKeyIsDown: { $0 == 56 })
    #expect(withShift == 0x100 | 0x20000 | 0x02)
}

@Test("Only headsets are monitored; keyboards, mice and remotes are skipped")
func headsetOnly() {
    let keyboard: [(page: Int, usage: Int)] = [(1, 6), (12, 1), (1, 128), (1, 2), (1, 1)]
    #expect(!HIDMonitor.isHeadset(transport: "Bluetooth Low Energy", usagePairs: keyboard, hasUSBAudio: false, isDJI: false))
    #expect(!HIDMonitor.isHeadset(transport: "USB", usagePairs: keyboard, hasUSBAudio: false, isDJI: false))
    #expect(!HIDMonitor.isHeadset(transport: "Bluetooth", usagePairs: [(1, 2)], hasUSBAudio: false, isDJI: false))
    // SIMGOT EG280: consumer controls on a USB device with Audio class interfaces.
    #expect(HIDMonitor.isHeadset(transport: "USB", usagePairs: [(12, 1)], hasUSBAudio: true, isDJI: false))
    // A USB media keypad without audio is not a headset.
    #expect(!HIDMonitor.isHeadset(transport: "USB", usagePairs: [(12, 1)], hasUSBAudio: false, isDJI: false))
    #expect(HIDMonitor.isHeadset(transport: "Audio", usagePairs: [(12, 1)], hasUSBAudio: false, isDJI: false))
    #expect(HIDMonitor.isHeadset(transport: "Bluetooth", usagePairs: [(12, 1), (11, 5), (0xFF00, 1)], hasUSBAudio: false, isDJI: false))
    #expect(HIDMonitor.isHeadset(transport: "USB", usagePairs: [(1, 6)], hasUSBAudio: false, isDJI: true))
}
