import Foundation

protocol ShortcutOutput {
    var available: Bool { get }
    func physicalKeyIsDown(_ code: UInt16) -> Bool
    func send(_ shortcut: Shortcut, pressed: Bool, heldModifiers: [UInt16])
}

final class ShortcutExecutor {
    private struct Held {
        let button: LiveButton
        let rule: ActiveRule
        let focus: UInt64
        let shortcut: Shortcut
        let persistent: Bool
        let expires: Double?
    }

    private struct Deferred {
        let button: LiveButton
        let focus: UInt64
        let rule: ActiveRule
        let time: Double
    }

    private let output: ShortcutOutput
    private var held: [UUID: Held] = [:]
    private var emitted: [UInt16: Shortcut] = [:]
    private var pendingReleases: [UInt16: Shortcut] = [:]
    private var deferred: [Deferred] = []
    var focus: UInt64 = 0 {
        didSet { deferred.removeAll { $0.focus != focus } }
    }
    var toggleLimit = 0
    var nextDeadline: Double? { (held.values.compactMap(\.expires) + deferred.map(\.time)).min() }
    var releasePending: Bool { !pendingReleases.isEmpty }

    init(output: ShortcutOutput) { self.output = output }

    func handle(_ event: GestureOutput, at time: Double) {
        let rule = event.rule
        if rule.action == .toggle || event.release {
            if let owner = held.first(where: {
                $0.value.persistent && $0.value.button == event.button && $0.value.rule.id == rule.id
            })?.key {
                normalRelease(owner, at: time)
                return
            }
        }
        guard !event.release, event.focus == focus, output.available else { return }
        switch rule.action {
        case .disabled: break
        case .tap, .sequence:
            press(event, persistent: false, expires: time + 0.05)
        case .toggle, .mirrorHold:
            let expires = rule.action == .toggle && toggleLimit > 0 ? time + Double(toggleLimit) : nil
            press(event, persistent: true, expires: expires)
        }
    }

    func latchedRules(for button: LiveButton) -> [ActiveRule] {
        held.values.filter { $0.button == button && $0.rule.action == .toggle }.map(\.rule)
    }

    private func press(_ event: GestureOutput, persistent: Bool, expires: Double?) {
        recoverReleases()
        let shortcut = event.rule.shortcut
        let code = shortcut.keyCode
        let alreadyHeld = held.values.contains { $0.shortcut.keyCode == code }
        held[UUID()] = Held(button: event.button, rule: event.rule, focus: event.focus, shortcut: shortcut,
                            persistent: persistent, expires: expires)
        if !alreadyHeld && !output.physicalKeyIsDown(code) {
            emitted[code] = shortcut
            output.send(shortcut, pressed: true, heldModifiers: heldModifierCodes)
        }
    }

    private var heldModifierCodes: [UInt16] { emitted.keys.filter { modifierKeyFlag[$0] != nil } }

    private func normalRelease(_ owner: UUID, at time: Double) {
        guard let entry = release(owner), entry.focus == focus, output.available else { return }
        var at = time
        for step in entry.rule.followUp.prefix(20) {
            guard let shortcut = step.shortcut else { continue }
            at += Double(max(75, min(step.delayMS, 10_000))) / 1000
            deferred.append(Deferred(button: entry.button, focus: entry.focus,
                                     rule: ActiveRule(id: UUID(), action: .tap, shortcut: shortcut, followUp: []),
                                     time: at))
        }
    }

    @discardableResult
    private func release(_ owner: UUID) -> Held? {
        guard let entry = held.removeValue(forKey: owner) else { return nil }
        let code = entry.shortcut.keyCode
        if !held.values.contains(where: { $0.shortcut.keyCode == code }),
           let original = emitted.removeValue(forKey: code) {
            if !output.available {
                pendingReleases[code] = original
            } else if !output.physicalKeyIsDown(code) {
                output.send(original, pressed: false, heldModifiers: heldModifierCodes)
            }
        }
        return entry
    }

    func recoverReleases() {
        guard output.available else { return }
        for (code, shortcut) in pendingReleases where !output.physicalKeyIsDown(code) {
            output.send(shortcut, pressed: false, heldModifiers: heldModifierCodes)
        }
        pendingReleases.removeAll()
    }

    func advance(to time: Double) {
        for (owner, entry) in held where entry.expires.map({ time >= $0 }) == true {
            if entry.persistent { release(owner) }
            else { normalRelease(owner, at: time) }
        }
        let due = deferred.filter { $0.time <= time }.sorted { $0.time < $1.time }
        deferred.removeAll { $0.time <= time }
        // On a delayed run-loop tick preserve the spacing between actions.
        if let first = due.first {
            for item in due.dropFirst() {
                deferred.append(Deferred(button: item.button, focus: item.focus, rule: item.rule,
                                         time: time + max(0.075, item.time - first.time)))
            }
            handle(GestureOutput(button: first.button, rule: first.rule, focus: first.focus), at: time)
        }
    }

    func cancel(deviceID: UInt64? = nil) {
        for (owner, entry) in held where deviceID == nil || deviceID == entry.button.deviceID { release(owner) }
        deferred.removeAll { deviceID == nil || deviceID == $0.button.deviceID }
        recoverReleases()
    }
}
