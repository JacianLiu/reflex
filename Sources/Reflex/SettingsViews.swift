import SwiftUI
import UserNotifications

struct GeneralSettings: View {
    @Environment(\.reflexLanguage) private var language
    @Bindable var model: AppModel

    var body: some View {
        @Bindable var preference = model.languagePreference
        GroupBox(language("Interface")) {
            Picker(language("Language"), selection: $preference.selected) {
                ForEach(AppLanguage.allCases, id: \.self) { option in
                    Text(option.name).tag(option)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        GroupBox(language("Button timing")) {
            VStack(alignment: .leading) {
                Stepper(language("Multi-press window: \(model.configuration.multiPressMS) ms"),
                        value: $model.configuration.multiPressMS, in: Configuration.multiPressRange, step: 10)
                Text(language("A single press waits for this window if the same button also has an active double- or triple-press rule."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Stepper(language(model.configuration.toggleLimitSeconds == 0 ? "Toggle time limit: Off" :
                            "Toggle time limit: \(model.configuration.toggleLimitSeconds) s"),
                        value: $model.configuration.toggleLimitSeconds, in: 0...3600, step: 15)
                Toggle(language("Focused App Voice may fall back to macOS Dictation"), isOn: $model.configuration.dictationFallback)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        GroupBox(language("Permissions")) {
            HStack {
                LabeledContent(language("Input Monitoring"), value: language(model.hasInputMonitoring ? "Granted" : "Required"))
                Button(language("Open Settings"), action: model.openInputMonitoringSettings)
                Divider()
                LabeledContent(language("Accessibility"), value: language(model.hasAccessibility ? "Granted" : "Required"))
                Button(language("Request Access"), action: model.requestAccessibility)
            }
            .frame(height: 30)
        }
        UpdateSettings(model: model)
    }
}

private struct UpdateSettings: View {
    @Environment(\.reflexLanguage) private var language
    @Bindable var model: AppModel

    var body: some View {
        GroupBox(language("Software updates")) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(language("Check for signed updates daily"), isOn: $model.configuration.automaticUpdateChecks)
                    .disabled(!model.updater.configured)
                    .onChange(of: model.configuration.automaticUpdateChecks) { _, enabled in
                        if enabled { UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in } }
                    }
                HStack {
                    Button(language("Check for Updates…")) { model.updater.check() }
                        .disabled(!model.updater.configured || model.updater.working)
                    if model.updater.release != nil {
                        Button(language("Save Verified Disk Image…"), action: model.updater.download)
                            .disabled(model.updater.working)
                    }
                    Text(language(model.updater.message ?? "")).font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct AudioSettingsView: View {
    @Environment(\.reflexLanguage) private var language
    @Bindable var model: AppModel

    var body: some View {
        ForEach(model.displayReceivers) { receiver in
            ReceiverCard(model: model, receiver: receiver)
        }
        if model.displayReceivers.isEmpty { Text(language("Connect a compatible DJI USB receiver.")) }
    }
}

private struct ReceiverCard: View {
    @Environment(\.reflexLanguage) private var language
    let model: AppModel
    let receiver: DJIReceiver
    @State private var confirming = false

    var body: some View {
        let state = model.receiverStates[receiver.id] ?? ReceiverState(health: .absent)
        let settings = model.audioSettings(receiver)
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(language("Monitor DJI hardware"), isOn: setting(\.monitoring))
                Text(language(state.health.label)).font(.callout).foregroundStyle(.secondary)
                if !settings.monitoring {
                    Text(language("Without status monitoring, Reflex cannot detect transmitter disconnects while the USB receiver stays connected."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let version = state.version {
                    let protocolLabel = language("Protocol v\(version)")
                    let firmware = state.firmware.map { language("Firmware \($0)") }
                    Text([protocolLabel, firmware].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if version == 1 {
                        Text(language("Charging and battery are unknown on protocol v1. Audio switching uses link state."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                ForEach(1...2, id: \.self) { slot in
                    LabeledContent("TX\(slot)", value: transmitterLabel(state, slot))
                }
                LabeledContent(language("Last valid status"), value: state.lastStatus?.formatted(.dateTime.hour().minute().second().locale(language.locale)) ?? "—")

                Divider()
                Toggle(language("Automatically switch the system default input"), isOn: Binding(
                    get: { settings.automatic },
                    set: { active in
                        if active { confirming = true }
                        else { setting(\.automatic).wrappedValue = false }
                    }
                ))
                .disabled(!settings.monitoring && !settings.automatic)
                .confirmationDialog(language("Allow Reflex to switch the default input?"), isPresented: $confirming) {
                    Button(language("Enable Automatic Switching")) { setting(\.automatic).wrappedValue = true }
                    Button(language("Cancel"), role: .cancel) {}
                } message: {
                    Text(language("Wireless: \(model.audioName(settings.wirelessUID)). Fallback: \(model.fallbackName(for: settings))."))
                }
                inputPicker(language("Wireless input"), binding: setting(\.wirelessUID),
                            choices: model.audioInputs.filter(\.usb))
                inputPicker(language("Fallback input"), binding: setting(\.fallbackUID),
                            choices: model.audioInputs.filter { $0.uid != settings.wirelessUID },
                            emptyChoice: "Last selected input")
                if settings.fallbackUID.isEmpty {
                    LabeledContent(language("Current fallback"), value: model.fallbackName(for: settings))
                    Text(language("Uses the built-in microphone if the last selected input is unavailable."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let suggested = model.suggestedWireless(receiver), settings.wirelessUID.isEmpty {
                    Button(language("Use \(model.audioName(suggested)) as wireless input")) { setting(\.wirelessUID).wrappedValue = suggested }
                }
                Toggle(language("Restore previous input when automatic switching stops"), isOn: setting(\.restoreOnStop))
                LabeledContent(language("System default input"), value: model.audioName(model.routeStatus.current))
                if settings.automatic {
                    LabeledContent(language("Target"), value: model.audioName(model.routeStatus.target))
                    Text(language(model.routeStatus.reason)).font(.callout)
                    if let error = model.routeStatus.error { Text(language(error)).font(.caption).foregroundStyle(.orange) }
                    if model.routeStatus.manual || model.routeStatus.error != nil {
                        Button(language("Resume Automatic Switching"), action: model.resumeAudio)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(state.model ?? language(state.version == nil ? "DJI USB Receiver" : "DJI Mic Mini Series"))
        }
    }

    private func setting<Value>(_ keyPath: WritableKeyPath<AudioSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.audioSettings(receiver)[keyPath: keyPath] },
            set: { value in
                var settings = model.audioSettings(receiver)
                settings[keyPath: keyPath] = value
                model.updateAudio(receiver, settings)
            }
        )
    }

    private func inputPicker(_ title: String, binding: Binding<String>, choices: [AudioInput],
                             emptyChoice: AppText = "Select Input…") -> some View {
        Picker(title, selection: binding) {
            Text(language(emptyChoice)).tag("")
            if !binding.wrappedValue.isEmpty && !choices.contains(where: { $0.uid == binding.wrappedValue }) {
                Text(language("Previously selected input (unavailable)")).tag(binding.wrappedValue)
            }
            ForEach(choices) { item in Text(item.builtIn ? language("\(item.name) (Built-in)") : item.name).tag(item.uid) }
        }
    }

    private func transmitterLabel(_ state: ReceiverState, _ slot: Int) -> String {
        guard state.health == .healthy else { return language("Unknown") }
        guard let tx = state.transmitter(slot) else { return language("Offline") }
        let charge = language(tx.charging.map { $0 ? "Charging" : "Not charging" } ?? "Charging unknown")
        return language("Connected · \(charge) · Battery \(language(tx.batteryLabel))")
    }
}

struct DiagnosticsView: View {
    @Environment(\.reflexLanguage) private var language
    let model: AppModel
    @State private var selection = ""
    @State private var recent = ""

    var body: some View {
        @Bindable var diagnostics = model.diagnostics
        if !model.receivers.isEmpty {
            GroupBox(language("DJI signal diagnostics")) {
                VStack(alignment: .leading) {
                    Toggle(language("Show protocol signal levels"), isOn: $diagnostics.showSignalLevels)
                    if diagnostics.showSignalLevels {
                        ForEach(model.receivers) { receiver in
                            let levels = diagnostics.signalLevels[receiver.id] ?? [:]
                            Text("TX1: \(levels[1].map(String.init) ?? "—") · TX2: \(levels[2].map(String.init) ?? "—")")
                                .font(.caption)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        GroupBox(language("USB protocol discovery")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(language("Read vendor status endpoints on a selected USB audio device. Known identifiers are removed. Unknown binary data may still contain identifiers. Review before sharing."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(language("Scan USB Devices"), action: diagnostics.scan).disabled(diagnostics.capturing != nil)
                    Picker(language("USB device"), selection: $selection) {
                        Text(language("Select…")).tag("")
                        ForEach(diagnostics.candidates) { Text(language($0.label)).tag($0.id) }
                    }.disabled(diagnostics.capturing != nil)
                    if diagnostics.capturing == nil {
                        Button(language("Start Read-only Capture")) {
                            if let candidate = diagnostics.candidates.first(where: { $0.id == selection }) {
                                diagnostics.start(candidate)
                            }
                        }.disabled(!diagnostics.candidates.contains(where: { $0.id == selection }))
                    } else {
                        Button(language("Stop Capture"), action: diagnostics.stop)
                    }
                }
                if diagnostics.capturing != nil {
                    Menu(language("Mark Device Event")) {
                        ForEach(DiagnosticMarker.allCases, id: \.self) { marker in
                            Button(language(AppText(marker.rawValue))) { diagnostics.mark(marker) }
                        }
                    }
                    Text(language("\(diagnostics.packetCount) packets"))
                }
                if let message = diagnostics.message { Text(language(message)).font(.callout) }
                if !diagnostics.preview.isEmpty {
                    DisclosureGroup(language("Preview redacted JSON")) {
                        ScrollView { Text(diagnostics.preview).font(.system(.caption2, design: .monospaced)).textSelection(.enabled) }
                            .frame(height: 185)
                    }
                    Button(language("Export JSON Locally…")) { diagnostics.export(language: language) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }

        GroupBox(language("Recent events")) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button(language("Refresh")) { recent = Log.recent() }
                    Button(language("Clear Log")) { Log.clear(); recent = "" }
                }
                ScrollView { Text(recent.isEmpty ? language("No recent events") : Log.localized(recent, language: language))
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                    .frame(maxWidth: .infinity, minHeight: 70, maxHeight: 185, alignment: .topLeading)
            }
            .onAppear { recent = Log.recent() }
        }
    }
}

private struct MicrophoneStatusView: View {
    @Environment(\.reflexLanguage) private var language
    let model: AppModel

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                LabeledContent(language("System default input"),
                               value: model.routeStatus.current.map { model.audioName($0) } ?? language("No default input"))
                Text(language("An app with its own microphone selection may use a different input."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

enum SettingsPane: CaseIterable {
    case general, devices, microphone, diagnostics

    var label: AppText {
        switch self {
        case .general: "General"
        case .devices: "Devices"
        case .microphone: "Microphone"
        case .diagnostics: "Diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .devices: "headphones"
        case .microphone: "mic"
        case .diagnostics: "stethoscope"
        }
    }
}

struct SettingsPaneView: View {
    let model: AppModel
    let pane: SettingsPane

    private var language: AppLanguage { model.languagePreference.selected }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch pane {
                case .general: GeneralSettings(model: model)
                case .devices:
                    GroupBox(language("Connected HID interfaces")) {
                        if model.devices.isEmpty {
                            Text(language("No device")).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ForEach(model.devices) { device in
                                VStack(alignment: .leading, spacing: 3) {
                                    LabeledContent(language.deviceName(device.name, identity: device.identity, distinguished: true),
                                                   value: "\(language(device.detail)) · \(language(device.opened ? "Online" : "Unavailable"))")
                                    Text(language(device.identityDetail))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if model.hasReceiverSettings { AudioSettingsView(model: model) }
                case .microphone: MicrophoneStatusView(model: model)
                case .diagnostics: DiagnosticsView(model: model)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .environment(\.reflexLanguage, language)
        .environment(\.locale, language.locale)
    }
}
