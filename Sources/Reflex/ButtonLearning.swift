import Foundation

struct ButtonLearning {
    private var candidate: LiveButton?

    mutating func receive(_ event: ButtonEvent) -> ButtonSource? {
        if event.source.usagePage == 0x07 && (0xE0...0xE7).contains(event.source.usage) {
            if event.pressed {
                candidate = event.key
                return nil
            }
            guard candidate == event.key else { return nil }
        } else if !event.pressed { return nil }
        reset()
        return event.source
    }

    mutating func reset() { candidate = nil }
}

struct BindingIndex {
    var instances: [ButtonGroup: [UInt64]] = [:]
    var active: [LiveButton: [Mapping]] = [:]

    init(_ mappings: [Mapping], candidates: (ButtonSource) -> [UInt64]) {
        for mapping in mappings {
            let group = mapping.source.group
            let ids = instances[group] ?? candidates(mapping.source)
            instances[group] = ids
            guard ids.count == 1, let id = ids.first else { continue }
            let button = LiveButton(deviceID: id, page: group.page, usage: group.usage)
            active[button, default: []].append(mapping)
        }
    }
}
