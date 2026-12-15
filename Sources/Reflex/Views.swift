import SwiftUI
import AppKit

// MARK: - Main window

struct MainView: View {
    @Bindable var model: AppModel
    let openSettings: () -> Void
    @AppStorage("showInMenuBar") private var showInMenuBar = false

    private var language: AppLanguage { model.languagePreference.selected }

    var body: some View {
        VStack(spacing: 0) {
            Header(model: model)
            ScrollView {
                VStack(spacing: 10) {
                    if !model.hasAccessibility || !model.hasInputMonitoring { PermissionCard(model: model) }
                    if let message = model.configIssue ?? model.notice {
                        Label(language(message), systemImage: "info.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    let groups = Dictionary(grouping: model.mappings, by: { $0.source.group })
                    var seen = Set<ButtonGroup>()
                    let sources = model.mappings.compactMap { mapping in
                        seen.insert(mapping.source.group).inserted ? mapping.source : nil
                    }
                    let showDevice = Set(sources.map {
                        language.deviceName($0.deviceName, identity: $0.device, distinguished: true)
                    }).count > 1
                    ForEach(sources, id: \.group) { source in
                        ButtonMappingGroup(model: model, source: source, showDevice: showDevice,
                                           enabled: groups[source.group]?.contains(where: \.enabled) == true)
                    }
                    if !model.learning { DetectedButtons(model: model) }
                    AddCard(learning: model.learning, hero: model.mappings.isEmpty, action: model.learnButton)
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
            Footer(model: model, showInMenuBar: $showInMenuBar, openSettings: openSettings)
        }
        .environment(\.reflexLanguage, language)
        .environment(\.locale, language.locale)
        .frame(minWidth: 620, minHeight: 380)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct Header: View {
    @Environment(\.reflexLanguage) private var language
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            AppGlyph(size: 30)
            Text("Reflex").font(.system(size: 18, weight: .bold, design: .rounded))
            Spacer()
            if !model.devices.isEmpty { DeviceChip(devices: model.devices) }
            Toggle(language("Enable mappings"), isOn: $model.enabled.animation(.snappy))
                .toggleStyle(.switch)
                .labelsHidden()
                .help(language(model.enabled ? "Pause" : "Resume"))
        }
        .padding(.leading, 20)
        .padding(.trailing, 20)
        .padding(.top, 32)     // clear the traffic lights
        .padding(.bottom, 14)
    }
}

private struct DeviceChip: View {
    @Environment(\.reflexLanguage) private var language
    let devices: [DevicePresentation]

    var body: some View {
        let names = Set(devices.map { language.deviceName($0.name, identity: $0.identity) })
        let label = names.sorted().joined(separator: language == .simplifiedChinese ? "、" : ", ")
        HStack(spacing: 6) {
            Circle()
                .fill(.green)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(.primary.opacity(0.06)))
        .accessibilityLabel(language("Connected devices: \(label)"))
        .help(language("Connected devices: \(label)"))
    }
}

private struct Footer: View {
    @Environment(\.reflexLanguage) private var language
    @Bindable var model: AppModel
    @Binding var showInMenuBar: Bool
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            Toggle(language("Launch at Login"), isOn: $model.launchAtLogin)
            Toggle(language("Show in Menu Bar"), isOn: $showInMenuBar)
            Spacer()
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(language("Settings"))
            .help(language("Settings…"))
            Button(language("Quit")) { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .toggleStyle(.checkbox)
        .font(.system(size: 12))
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Cards

private struct ButtonMappingGroup: View {
    @Environment(\.reflexLanguage) private var language
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: AppModel
    let source: ButtonSource
    let showDevice: Bool
    let enabled: Bool

    var body: some View {
        let pressed = model.isPressed(source)
        let shape = RoundedRectangle(cornerRadius: 12)
        VStack(alignment: .leading, spacing: 0) {
            header(pressed: pressed)
            VStack(spacing: 0) {
                ForEach($model.mappings) { $mapping in
                    if mapping.source.group == source.group {
                        Divider()
                        GestureRow(model: model, mapping: $mapping)
                    }
                }
            }
            .padding(.leading, 58)
            .padding(.trailing, 14)
            .padding(.bottom, 4)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay {
            shape.strokeBorder(pressed ? Color.accentColor : Color(nsColor: .separatorColor),
                               lineWidth: pressed || contrast == .increased ? 2 : 0.5)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pressed)
        .accessibilityElement(children: .contain)
    }

    private func header(pressed: Bool) -> some View {
        let button = language(source.buttonName)
        let device = language.deviceName(source.deviceName, identity: source.device, distinguished: showDevice)
        return HStack(spacing: 8) {
            SourceBadge(usagePage: source.usagePage, usage: source.usage, active: pressed, enabled: enabled)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(button)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if showDevice {
                    Text(device).font(.caption).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .help(device)
            Spacer()
            Menu {
                GestureOptions(model: model, source: source)
            } label: {
                Label(language("Add Gesture"), systemImage: "plus")
            }
            .fixedSize()
            .disabled(model.availableGestures(for: source).isEmpty)
            .accessibilityLabel(language("Add a gesture to \(button)"))
            .help(language("Add Gesture"))

            Menu {
                Button(language("Rebind Button")) { model.learnReplacement(source.group) }
                if source.isDJI {
                    Button(language("OpenLess Example")) { model.openLessExample(source) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(language("Options for \(button)"))
            .help(language("Button Options"))
        }
        .menuStyle(.borderlessButton)
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct GestureOptions: View {
    @Environment(\.reflexLanguage) private var language
    let model: AppModel
    let source: ButtonSource
    var appID = ""

    var body: some View {
        ForEach(model.availableGestures(for: source, appID: appID), id: \.self) { gesture in
            Button(language(gesture.label)) { model.addGesture(gesture, to: source, appID: appID) }
        }
    }
}

private struct GestureRow: View {
    @Environment(\.reflexLanguage) private var language
    @Environment(\.undoManager) private var undoManager
    let model: AppModel
    @Binding var mapping: Mapping
    @State private var editing = false

    private var issue: AppText? {
        if mapping.action != .disabled && !mapping.valid {
            return "This action is unavailable for the selected gesture and device."
        }
        if model.conflicts(mapping) {
            return "These rules overlap. Choose one rule per gesture and application. Hold takes priority over clicks."
        }
        if model.matchingDevices(mapping.source).count > 1 {
            return "Several matching interfaces are connected. Disconnect the others and bind to this device."
        }
        return nil
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                ruleMenu
                if !mapping.appID.isEmpty {
                    Text(mapping.appID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(mapping.appID)
                }
            }
            .frame(width: 152, alignment: .leading)

            if let preset = mapping.preset {
                Button(language(preset.label)) { editing = true }
                    .buttonStyle(.borderless)
                    .lineLimit(1)
                    .font(.callout)
                    .help(language("Rule Settings…"))
            } else {
                ShortcutRecorder(shortcut: $mapping.shortcut)
            }

            Spacer(minLength: 0)
            if let issue {
                Button { editing = true } label: {
                    Image(systemName: "exclamationmark.triangle")
                        .frame(width: 22, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(language(issue))
                .help(language(issue))
            }
            Toggle(language("Enable this rule"), isOn: $mapping.enabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(language("Enable this rule"))
        }
        .padding(.vertical, 6)
        .sheet(isPresented: $editing) {
            RuleDetails(model: model, mapping: $mapping, issue: issue)
        }
    }

    private var ruleMenu: some View {
        Menu {
            Picker(language("Gesture"), selection: Binding(
                get: { mapping.gesture },
                set: { gesture in
                    var changed = mapping
                    changed.gesture = gesture
                    if gesture == .hold { changed.action = .mirrorHold }
                    else if changed.action == .mirrorHold { changed.action = .tap }
                    changed.legacyToggleOnDown = false
                    mapping = changed
                }
            )) {
                ForEach(Gesture.allCases.filter {
                    mapping.source.supportsDuration || Gesture.clicks.contains($0) || $0 == mapping.gesture
                }, id: \.self) { Text(language($0.label)).tag($0) }
            }
            Picker(language("Action"), selection: Binding(
                get: { mapping.action },
                set: { action in
                    var changed = mapping
                    changed.action = action
                    changed.legacyToggleOnDown = false
                    mapping = changed
                }
            )) {
                ForEach(ActionType.allCases.filter {
                    $0 == mapping.action || (mapping.gesture == .hold
                        ? $0 == .mirrorHold || $0 == .disabled : $0 != .mirrorHold)
                }, id: \.self) { Text(language($0.label)).tag($0) }
            }
            Divider()
            Button(language("Rule Settings…")) { editing = true }
            if !mapping.normalizedApp.isEmpty,
               !model.availableGestures(for: mapping.source, appID: mapping.appID).isEmpty {
                Menu(language("Add Gesture for This App")) {
                    GestureOptions(model: model, source: mapping.source, appID: mapping.appID)
                }
            }
            Divider()
            Button(language("Remove rule"), role: .destructive, action: removeRule)
        } label: {
            Text(mapping.action == .tap || mapping.action == .mirrorHold
                 ? language(mapping.gesture.label)
                 : "\(language(mapping.gesture.label)) · \(language(mapping.action.label))")
                .lineLimit(1)
                .font(.callout)
                .frame(maxWidth: 132)
        }
        .menuStyle(.borderlessButton)
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(language("Gesture and Action"))
        .accessibilityValue("\(language(mapping.gesture.label)), \(language(mapping.action.label))")
        .help("\(language(mapping.gesture.label)) · \(language(mapping.action.label))")
    }
    private func removeRule() {
        let removed = mapping
        guard let index = model.mappings.firstIndex(where: { $0.id == removed.id }) else { return }
        model.delete(removed)
        undoManager?.registerUndo(withTarget: model) { model in
            model.mappings.insert(removed, at: min(index, model.mappings.count))
        }
        undoManager?.setActionName(language("Remove rule"))
    }

}

private struct RuleDetails: View {
    @Environment(\.reflexLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    @Binding var mapping: Mapping
    let issue: AppText?

    var body: some View {
        let source = mapping.source
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(language("Rule Settings")).font(.headline)
                    if let issue {
                        Text(language(issue)).font(.callout).foregroundStyle(.secondary)
                    }
                    if source.device == nil {
                        Text(language("Upgraded mapping. Bind it to the connected interface to distinguish matching devices."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if model.matchingDevices(source).contains(where: \.keyboard) {
                        Text(language("The original key may still reach macOS on this interface."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if source.isDJI {
                        Text(language("Long press is handled by DJI. Toggle holds with one short press and releases with the next."))
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Picker(language("Button reports"), selection: Binding(
                            get: { mapping.source.duration ?? .paired },
                            set: { model.setDuration($0, for: source) }
                        )) {
                            Text(language("Press and release")).tag(ButtonDuration.paired)
                            Text(language("Short press and release")).tag(ButtonDuration.shortPair)
                            Text(language("Individual pulses")).tag(ButtonDuration.pulse)
                        }
                        .help(language("Choose individual pulses only when the hardware sends no release report."))
                    }
                    if Gesture.clicks.contains(mapping.gesture) {
                        let presets = [150, 200, 250, 300, 420, 600, 800]
                        let choices = Set(presets + [source.multiPressMS].compactMap { $0 }).sorted()
                        Picker(language("Multi-press window for this button"), selection: Binding(
                            get: { mapping.source.multiPressMS ?? 0 },
                            set: { model.setMultiPressWindow($0 == 0 ? nil : $0, for: source) }
                        )) {
                            Text(language("Use general setting (\(model.configuration.multiPressMS) ms)")).tag(0)
                            ForEach(choices, id: \.self) { ms in
                                Text(language("\(ms) ms")).tag(ms)
                            }
                        }
                        Text(language("A shorter window reduces the single-press wait and requires faster successive presses."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Divider()
                    TextField(language("Application bundle ID (empty = global)"), text: $mapping.appID)
                        .textFieldStyle(.roundedBorder)
                    Picker(language("Preset"), selection: $mapping.preset) {
                        Text(language("Custom shortcut")).tag(nil as VoicePreset?)
                        ForEach(VoicePreset.allCases) { Text(language($0.label)).tag(Optional($0)) }
                    }
                    .onChange(of: mapping.preset) { _, preset in
                        if let preset, mapping.gesture != .hold { mapping.action = preset.defaultAction }
                    }
                    if let preset = mapping.preset {
                        if preset.linked {
                            HStack {
                                Text(language(model.linkedStatuses[preset].map { AppText($0.rawValue) } ?? "Checking link…"))
                                Button(language("Refresh Linked Shortcuts")) { model.refreshLinked() }
                            }
                            .font(.caption)
                        }
                        HStack {
                            Text(language("Custom fallback"))
                            ShortcutRecorder(shortcut: $mapping.shortcut)
                            if mapping.shortcut != nil { Button(language("Clear")) { mapping.shortcut = nil } }
                        }
                    }
                    ForEach($mapping.followUp) { $step in
                        HStack {
                            Text(language("After release"))
                            TextField(language("Delay (ms)"), value: $step.delayMS, format: .number)
                                .frame(width: 68)
                            Text("ms")
                            ShortcutRecorder(shortcut: $step.shortcut)
                            Spacer()
                            Button(language("Remove")) { mapping.followUp.removeAll { $0.id == step.id } }
                        }
                    }
                    if mapping.followUp.count < 16 {
                        Button(language("Add Action After Release")) { mapping.followUp.append(ActionStep()) }
                    }
                    if !mapping.followUp.isEmpty {
                        Text(language("Timed actions run after normal release while the same app remains focused. Confirm any submit shortcut you record."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Spacer()
                Button(language("Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 470, height: 340)
    }
}

private struct DetectedButtons: View {
    @Environment(\.reflexLanguage) private var language
    let model: AppModel

    var body: some View {
        let devices = model.devices.filter { !unassigned(on: $0).isEmpty }
        if let first = devices.first {
            let buttons = unassigned(on: first)
            HStack(spacing: 8) {
                Text(language(devices.count == 1 && first.identity.isAnalogHeadset ? "Headset buttons" : "Detected buttons"))
                    .foregroundStyle(.secondary)
                Spacer()
                if devices.count == 1 && buttons.count <= 3 {
                    ForEach(buttons, id: \.group) { button in
                        configure(button, on: first)
                    }
                    if buttons.count > 1 { addAll(on: first) }
                } else {
                    Menu(language("Choose a button")) {
                        ForEach(devices) { device in
                            let buttons = unassigned(on: device)
                            Section(language.deviceName(device.name, identity: device.identity, distinguished: true)) {
                                ForEach(buttons, id: \.group) { button in
                                    configure(button, on: device)
                                }
                                if buttons.count > 1 { addAll(on: device) }
                            }
                        }
                    }
                }
            }
            .font(.callout)
            .controlSize(.small)
        }
    }

    private func unassigned(on device: DevicePresentation) -> [ButtonSource] {
        device.buttons.filter { !model.hasMapping(for: $0, on: device.id) }
    }

    private func configure(_ button: ButtonSource, on device: DevicePresentation) -> some View {
        let label = language(button.buttonName)
        return Button(label) { model.addDetectedButtons([button], on: device.id) }
            .accessibilityLabel(language("Configure \(label)"))
            .help(language("Configure \(label)"))
    }

    private func addAll(on device: DevicePresentation) -> some View {
        Button(language("Add All")) { model.addDetectedButtons(device.buttons, on: device.id) }
            .help(language("Add buttons without assigning shortcuts"))
    }
}

private struct AddCard: View {
    @Environment(\.reflexLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    var learning: Bool
    var hero: Bool
    var action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: hero ? 14 : 8) {
                ZStack {
                    if learning && !reduceMotion {
                        ForEach(0..<2) { i in
                            Circle()
                                .stroke(Color.accentColor.opacity(0.5), lineWidth: 2)
                                .scaleEffect(pulse ? 2.1 : 1)
                                .opacity(pulse ? 0 : 1)
                                .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)
                                    .delay(Double(i) * 0.8), value: pulse)
                        }
                    }
                    Circle()
                        .fill(learning ? AnyShapeStyle(LinearGradient.brand) : AnyShapeStyle(Color.primary.opacity(0.07)))
                    Image(systemName: learning ? "mic.fill" : "plus")
                        .font(.system(size: hero ? 22 : 15, weight: .semibold))
                        .foregroundStyle(learning ? Color.white : Color.secondary)
                }
                .frame(width: hero ? 54 : 34, height: hero ? 54 : 34)

                Text(language(learning ? "Press the button on your device" : "Add Button"))
                    .font(.system(size: hero ? 15 : 13, weight: .semibold))
                    .foregroundStyle(learning ? .primary : .secondary)
                if learning {
                    Text(language("Click to cancel")).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, hero ? 42 : 15)
            .background {
                if hovering { RoundedRectangle(cornerRadius: 14).fill(.primary.opacity(0.045)) }
            }
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(learning ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.15),
                                  style: StrokeStyle(lineWidth: 1.5, dash: learning ? [] : [6, 5]))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onAppear { pulse = learning }
        .onChange(of: learning) { _, l in pulse = l }
    }
}

private struct PermissionCard: View {
    @Environment(\.reflexLanguage) private var language
    let model: AppModel
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 20))
                .foregroundStyle(.orange)
            Text(language("Input Monitoring reads external buttons. Accessibility sends shortcuts and suppresses mapped media keys."))
                .font(.system(size: 13, weight: .medium))
            Spacer()
            if !model.hasInputMonitoring {
                Button(language("Input Monitoring")) { model.openInputMonitoringSettings() }
            }
            if !model.hasAccessibility {
                Button(language("Accessibility")) { model.requestAccessibility() }
            }
        }
        .controlSize(.small)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.orange.opacity(0.12)))
    }
}

// MARK: - Pieces

struct SourceBadge: View {
    let usagePage: Int
    let usage: Int
    var active = false
    var enabled = true

    private var symbol: String {
        guard usagePage == 0x0C else { return usagePage == 0x0B ? "phone.fill" : "button.programmable" }
        switch usage {
        case 0xE9: return "speaker.wave.3.fill"
        case 0xEA: return "speaker.wave.1.fill"
        case 0xE2: return "speaker.slash.fill"
        case 0xCD, 0xB0, 0xB1: return "playpause.fill"
        case 0xB5: return "forward.fill"
        case 0xB6: return "backward.fill"
        default: return "button.programmable"
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(enabled ? AnyShapeStyle(LinearGradient.brand) : AnyShapeStyle(Color.primary.opacity(0.08)))
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(enabled ? .white : .secondary)
        }
        .frame(width: 38, height: 38)
        .scaleEffect(active ? 0.9 : 1)
    }
}

struct Keycap: View {
    @Environment(\.reflexLanguage) private var language
    let label: AppText
    var sub: String? = nil

    var body: some View {
        VStack(spacing: -1) {
            Text(language(label)).font(.system(size: 13, weight: .semibold, design: .rounded))
            if let sub {
                Text(language(AppText(sub))).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 30, minHeight: 30)
        .padding(.horizontal, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.22), radius: 0, y: 1.5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12))
        )
    }
}

/// Click, then press a key combo — or a lone modifier such as Right ⌥ or fn.
struct ShortcutRecorder: View {
    @Environment(\.reflexLanguage) private var language
    @Binding var shortcut: Shortcut?
    @State private var recording = false
    @State private var monitor: Any?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blink = false

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Group {
                if recording {
                    Text(language("Type a shortcut…"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .opacity(blink && !reduceMotion ? 0.4 : 1)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7).repeatForever(), value: blink)
                        .frame(height: 30)
                        .padding(.horizontal, 12)
                        .background(Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5))
                        .onAppear { blink = true }
                        .onDisappear { blink = false }
                } else if let shortcut {
                    let keys = shortcut.keycaps
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) {
                            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                                Keycap(label: key.label, sub: key.sub)
                            }
                        }
                        Text(keys.map { language($0.label) }.joined(separator: " "))
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else {
                    Text(language("Set Shortcut"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(height: 30)
                        .padding(.horizontal, 12)
                        .background(Capsule().strokeBorder(Color.primary.opacity(0.2),
                                                           style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(language("Click to record a new shortcut"))
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        var pendingModifier: UInt16?
        var fnPressed = CGEventSource.keyState(.hidSystemState, key: 63)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { e in
            if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == KeySender.eventTag { return e }
            var mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            // Function-row and navigation events can carry the function mask
            // even when the user did not hold the physical Fn key.
            if fnPressed { mods.insert(.function) }
            if e.type == .keyDown {
                let raw = UInt64(e.modifierFlags.rawValue)
                let sides = modifierSideBits.keys.sorted().filter { code in
                    guard let bit = modifierSideBits[code], let flag = modifierKeyFlag[code] else { return false }
                    return raw & bit != 0 && raw & flag.rawValue != 0
                }
                shortcut = Shortcut(keyCode: e.keyCode, modifiers: UInt64(mods.rawValue),
                                    modifierSides: sides.isEmpty ? nil : sides)
                stop()
                return nil
            }
            // flagsChanged: a modifier pressed and released alone becomes the shortcut.
            guard let flag = modifierKeyFlag[e.keyCode] else { return nil }
            let side = modifierSideBits[e.keyCode]
            let isDown = e.modifierFlags.rawValue & UInt(side ?? flag.rawValue) != 0
            if e.keyCode == 63 { fnPressed = isDown }
            if isDown {
                pendingModifier = e.keyCode
            } else if pendingModifier == e.keyCode {
                let others = mods.subtracting(NSEvent.ModifierFlags(rawValue: UInt(flag.rawValue)))
                shortcut = Shortcut(keyCode: e.keyCode, modifiers: UInt64(others.rawValue))
                stop()
            }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

struct AppGlyph: View {
    var size: CGFloat
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .frame(width: size * 1.24, height: size * 1.24)   // icon art has a built-in margin
    }
}

extension LinearGradient {
    static let brand = LinearGradient(
        colors: [Color(red: 0.39, green: 0.28, blue: 0.83), Color(red: 0.76, green: 0.22, blue: 0.49)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}
