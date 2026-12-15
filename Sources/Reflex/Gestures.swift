import Foundation

struct ActiveRule: Equatable {
    let id: UUID
    let action: ActionType
    let shortcut: Shortcut
    let followUp: [ActionStep]
    var legacyToggleOnDown = false
}

struct RuleContext: Equatable {
    var rules: [Gesture: ActiveRule] = [:]
    var focus: UInt64 = 0
    var duration: ButtonDuration = .paired
    var window = Double(Configuration.defaultMultiPressMS) / 1000

    // Keep debounce shorter than the next-press window, including at the 10 ms minimum.
    var debounce: Double { min(0.025, window / 2) }
}

struct GestureOutput: Equatable {
    let button: LiveButton
    let rule: ActiveRule
    let focus: UInt64
    var release = false
}

/// Per-button state, driven by monotonic times supplied by the event loop.
final class GestureRecognizer {
    private struct Pending {
        let context: RuleContext
        var clicks = 0
        var downAt: Double?
        var releaseAt: Double?
        var delivered = false

        var maxClicks: Int {
            if context.rules[.triple] != nil { return 3 }
            return context.rules[.double] != nil ? 2 : 1
        }

        var deadline: Double? {
            if let downAt {
                if delivered { return nil }
                if context.rules[.longPress] != nil { return downAt + 0.5 }
                return downAt + (context.duration == .shortPair ? 0.5 : 3)
            }
            return releaseAt.map { $0 + context.window }
        }

        func output(_ key: LiveButton, _ gesture: Gesture, release: Bool = false) -> GestureOutput? {
            context.rules[gesture].map { GestureOutput(button: key, rule: $0, focus: context.focus, release: release) }
        }
    }

    private var states: [LiveButton: Pending] = [:]
    private var blocked: Set<LiveButton> = []
    private var recent: [LiveButton: Double] = [:]
    var nextDeadline: Double? { states.values.compactMap(\.deadline).min() }
    var onIncomplete: (() -> Void)?

    func input(_ key: LiveButton, pressed: Bool, at time: Double, resolve: () -> RuleContext) -> [GestureOutput] {
        var output = advance(to: time)
        if blocked.contains(key) {
            if !pressed { blocked.remove(key) }
            return output
        }
        if pressed, states[key]?.downAt != nil { return output }
        if pressed {
            let context = states[key]?.context ?? resolve()
            guard !context.rules.isEmpty else { return output }
            if let last = recent[key], time - last < context.debounce {
                if context.duration != .pulse { blocked.insert(key) }
                return output
            }
            var state = states[key] ?? Pending(context: context)
            if context.duration == .pulse {
                recent[key] = time
                completeClick(key, &state, time, &output)
                return output
            }
            state.downAt = time
            if let event = state.output(key, .hold) {
                output.append(event)
                state.delivered = true
            } else if state.maxClicks == 1, context.rules[.longPress] == nil,
                      context.rules[.single]?.legacyToggleOnDown == true,
                      let event = state.output(key, .single) {
                output.append(event)
                state.delivered = true
            }
            states[key] = state
        } else if var state = states[key], state.downAt != nil {
            recent[key] = time
            if state.delivered {
                if let event = state.output(key, .hold, release: true) { output.append(event) }
                states.removeValue(forKey: key)
            } else {
                completeClick(key, &state, time, &output)
            }
        }
        return output
    }

    func advance(to time: Double) -> [GestureOutput] {
        recent = recent.filter { time - $0.value < 0.025 }
        var output: [GestureOutput] = []
        for (key, var state) in states {
            guard let deadline = state.deadline, time >= deadline else { continue }
            if state.downAt != nil {
                if let event = state.output(key, .longPress) {
                    output.append(event)
                    state.delivered = true
                    states[key] = state
                } else {
                    states.removeValue(forKey: key)
                    blocked.insert(key)
                    onIncomplete?()
                }
            } else {
                if let event = state.output(key, Gesture.clicks[state.clicks - 1]) { output.append(event) }
                states.removeValue(forKey: key)
            }
        }
        return output
    }

    private func completeClick(_ key: LiveButton, _ state: inout Pending, _ time: Double,
                               _ output: inout [GestureOutput]) {
        state.clicks += 1
        if state.clicks >= state.maxClicks {
            if let event = state.output(key, Gesture.clicks[state.clicks - 1]) { output.append(event) }
            states.removeValue(forKey: key)
        } else {
            state.downAt = nil
            state.releaseAt = time
            states[key] = state
        }
    }

    func cancel(deviceID: UInt64? = nil) {
        if let deviceID {
            states = states.filter { $0.key.deviceID != deviceID }
            blocked = blocked.filter { $0.deviceID != deviceID }
            recent = recent.filter { $0.key.deviceID != deviceID }
        } else {
            states.removeAll()
            recent.removeAll()
            blocked.removeAll()
        }
    }
}
