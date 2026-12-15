import SwiftUI
import AppKit
import Observation
import UserNotifications

@main
struct ReflexApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("showInMenuBar") private var showInMenuBar = false

    var body: some Scene {
        MenuBarExtra(isInserted: $showInMenuBar) {
            MenuContent(model: delegate.model, showMappings: delegate.showWindow, openSettings: delegate.showSettings)
        } label: {
            Image(systemName: delegate.model.enabled ? "mic.fill" : "mic.slash")
        }
    }
}

/// Runs in the background. Opening the app again (Finder, Spotlight, Launchpad)
/// brings up the settings window, so no menu bar icon is needed.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel(smokeTest: ProcessInfo.processInfo.arguments.contains("--smoke-test"),
                         benchmark: ProcessInfo.processInfo.arguments.contains("--benchmark-idle"))
    private var window: NSWindow?
    private var settingsWindow: NSWindow?
    private let settingsCommand = NSMenuItem()
    private let addButtonCommand = NSMenuItem()
    private let emergencyCommand = NSMenuItem()
    private let undoCommand = NSMenuItem()
    private let mappingUndo = UndoManager()
    private var termination: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ note: Notification) {
        signal(SIGTERM, SIG_IGN)
        let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termination.setEventHandler { NSApp.terminate(nil) }
        termination.resume()
        self.termination = termination
        NotificationCenter.default.addObserver(self, selector: #selector(updateAvailable),
                                               name: .reflexUpdateAvailable, object: nil)
        installCommands()
        observeLanguage()
        // Stay silent once set up (e.g. launched at login); otherwise show the window.
        if !ProcessInfo.processInfo.arguments.contains("--benchmark-idle") &&
            (model.mappings.isEmpty || !model.hasAccessibility || !model.hasInputMonitoring) {
            showWindow()
        }
        if ProcessInfo.processInfo.arguments.contains("--smoke-test") {
            guard Bundle.main.url(forAuxiliaryExecutable: "dji-link-monitor") != nil,
                  AppLanguage.simplifiedChinese("Mappings") == "按键映射",
                  AppLanguage.english("Mappings") == "Mappings",
                  AppLanguage.simplifiedChinese(SettingsPane.microphone.label) == "麦克风",
                  AppLanguage.english(SettingsPane.microphone.label) == "Microphone" else { exit(1) }
            showWindow()
            showSettings()
            guard let settingsWindow, settingsWindow.toolbar != nil,
                  let tabs = settingsWindow.contentViewController as? NSTabViewController,
                  tabs.tabViewItems.count == SettingsPane.allCases.count,
                  let microphoneIndex = SettingsPane.allCases.firstIndex(of: .microphone) else { exit(1) }
            tabs.selectedTabViewItemIndex = microphoneIndex
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
        }
    }

    @objc private func updateAvailable() {
        let language = model.languagePreference.selected
        let update = UNMutableNotificationContent()
        update.title = language("Reflex update available")
        update.body = language("Open Reflex to download the verified disk image.")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "ReflexUpdate", content: update,
                                                                     trigger: nil))
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
        termination?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func showWindow() {
        if window == nil {
            let host = NSHostingController(rootView: MainView(model: model, openSettings: showSettings))
            let w = NSWindow(contentViewController: host)
            w.title = "Reflex"
            w.setContentSize(NSSize(width: 680, height: 475))
            w.styleMask.insert([.resizable, .fullSizeContentView])
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        if let window { present(window) }
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            for pane in SettingsPane.allCases {
                let host = NSHostingController(rootView: SettingsPaneView(model: model, pane: pane))
                let tab = NSTabViewItem(viewController: host)
                tab.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
                tabs.addTabViewItem(tab)
            }
            let settings = NSWindow(contentViewController: tabs)
            settings.setContentSize(NSSize(width: 580, height: 430))
            settings.styleMask.remove([.resizable, .miniaturizable])
            settings.isReleasedWhenClosed = false
            settings.delegate = self
            settings.center()
            settingsWindow = settings
            updateCommandTitles()
        }
        if let settingsWindow { present(settingsWindow) }
    }

    private func present(_ window: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func installCommands() {
        let main = NSApp.mainMenu ?? NSMenu()
        if NSApp.mainMenu == nil { NSApp.mainMenu = main }
        if main.items.isEmpty {
            let app = NSMenuItem()
            app.submenu = NSMenu()
            main.addItem(app)
        }
        guard let appMenu = main.items.first?.submenu else { return }
        let commands: [(NSMenuItem, Selector, String)] = [
            (settingsCommand, #selector(showSettings), ","),
            (addButtonCommand, #selector(addButton), "n"),
            (emergencyCommand, #selector(emergencyStop), ""),
        ]
        for (index, command) in commands.enumerated() {
            let (item, action, shortcut) = command
            item.target = self
            item.action = action
            item.keyEquivalent = shortcut
            appMenu.insertItem(item, at: min(index + 1, appMenu.items.count))
        }
        if !main.items.compactMap(\.submenu).contains(where: {
            $0.items.contains { $0.action == Selector(("undo:")) || $0.keyEquivalent == "z" }
        }) {
            let editMenu = NSMenu()
            undoCommand.target = self
            undoCommand.action = #selector(undo)
            undoCommand.keyEquivalent = "z"
            editMenu.addItem(undoCommand)
            let edit = NSMenuItem()
            edit.submenu = editMenu
            main.addItem(edit)
        }
        updateCommandTitles()
    }

    @objc private func undo() {
        let activeWindow = NSApp.keyWindow
        (activeWindow?.firstResponder?.undoManager ?? activeWindow?.undoManager)?.undo()
    }

    @objc private func addButton() {
        showWindow()
        model.learnButton()
    }

    @objc private func emergencyStop() { model.emergencyStop() }

    private func observeLanguage() {
        withObservationTracking {
            _ = model.languagePreference.selected
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.updateCommandTitles()
                self?.observeLanguage()
            }
        }
    }

    private func updateCommandTitles() {
        let language = model.languagePreference.selected
        settingsCommand.title = language("Settings…")
        addButtonCommand.title = language("Add Button")
        emergencyCommand.title = language("Emergency Stop")
        undoCommand.title = language("Undo")
        undoCommand.menu?.title = language("Edit")
        if let settingsWindow, let tabs = settingsWindow.contentViewController as? NSTabViewController {
            for (pane, tab) in zip(SettingsPane.allCases, tabs.tabViewItems) {
                tab.label = language(pane.label)
            }
            settingsWindow.title = language("Settings")
        }
    }

    func windowWillReturnUndoManager(_ sender: NSWindow) -> UndoManager? {
        sender === window ? mappingUndo : nil
    }

    func windowWillClose(_ notification: Notification) {
        if let closed = notification.object as? NSWindow {
            if closed === window { model.learning = false }
            if [window, settingsWindow].compactMap({ $0 }).contains(where: { $0 !== closed && $0.isVisible }) { return }
        }
        NSApp.setActivationPolicy(.accessory)
    }

}

struct MenuContent: View {
    @Bindable var model: AppModel
    var showMappings: () -> Void
    var openSettings: () -> Void
    private var language: AppLanguage { model.languagePreference.selected }

    var body: some View {
        Toggle(language("Enabled"), isOn: $model.enabled)
        ForEach(model.receivers) { receiver in
            if let state = model.receiverStates[receiver.id] {
                switch state.availability {
                case .available: Text(language("DJI · Available"))
                case .unavailable: Text(language("DJI · No usable transmitter"))
                default: Text("DJI · \(language(state.health.label))")
                }
                if let battery = state.lowestBattery { Text(language("Battery · \(language(battery.batteryLabel))")) }
            }
        }
        Button(language("Emergency Stop"), action: model.emergencyStop)
        if model.updater.configured {
            Button(language("Check for Updates…")) { openSettings(); model.updater.check() }
        }
        Button(language("Mappings"), action: showMappings)
        Button(language("Settings…"), action: openSettings).keyboardShortcut(",")
        Divider()
        Button(language("Quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
