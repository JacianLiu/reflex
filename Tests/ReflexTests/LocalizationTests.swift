import Foundation
import Testing
@testable import Reflex

@Test("The interface defaults to Simplified Chinese and remembers explicit choices")
func languagePreference() throws {
    let suite = "reflex-language-test-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let preference = LanguagePreference(defaults: defaults)
    #expect(preference.selected == .simplifiedChinese)
    preference.selected = .english
    #expect(LanguagePreference(defaults: defaults).selected == .english)
    preference.selected = .simplifiedChinese
    #expect(LanguagePreference(defaults: defaults).selected == .simplifiedChinese)
    defaults.set("unsupported", forKey: "interfaceLanguage")
    #expect(LanguagePreference(defaults: defaults).selected == .simplifiedChinese)
}

@Test("The same model state renders Chinese and English labels and dynamic messages")
func languageCatalog() {
    let version = "1.0.1"
    let notice: AppText = "Reflex \(version) is available."
    let route: AppText = "Wireless: \("DJI Wireless"). Fallback: \("USB Mic")."

    #expect(AppLanguage.simplifiedChinese("Mappings") == "按键映射")
    #expect(AppLanguage.english("Mappings") == "Mappings")
    #expect(AppLanguage.simplifiedChinese(Gesture.single.label) == "单击")
    #expect(AppLanguage.english(MonitorHealth.stale.label) == "Status expired")
    #expect(AppLanguage.simplifiedChinese(VoicePreset.macDictation.label) == "macOS 听写")
    #expect(AppLanguage.simplifiedChinese(RouteStatus().reason) == "自动切换已关闭")
    #expect(AppLanguage.english(notice) == "Reflex 1.0.1 is available.")
    #expect(AppLanguage.simplifiedChinese(notice) == "Reflex 1.0.1 已可更新。")
    #expect(AppLanguage.simplifiedChinese(route) == "无线输入：DJI Wireless。备用输入：USB Mic。")
    let formatted: AppText = "Read \("80%") complete"
    #expect(AppLanguage.english(formatted) == "Read 80% complete")
}

@Test("Diagnostic presentation translates known events while preserving the raw log")
func localizedDiagnosticLog() {
    let events = """
    2026-12-13T00:02:48Z Reflex started
    2026-12-13T00:02:49Z DJI monitor healthy
    2026-12-13T00:02:49Z HID interface open=true exclusive=false
    2026-12-13T00:02:50Z DJI transmitter availability: unavailable
    2026-12-13T00:02:50Z Historical event
    """
    #expect(Log.localized(events, language: .english) == events)
    let rendered = Log.localized(events, language: .simplifiedChinese)
    #expect(rendered.contains("2026-12-13T00:02:48Z Reflex 已启动"))
    #expect(rendered.contains("DJI 监测：正在接收状态"))
    #expect(rendered.contains("HID 接口 · 已打开：是 · 已独占：否"))
    #expect(rendered.contains("DJI 发射器可用性：不可用"))
    #expect(rendered.contains("Historical event"))
}
