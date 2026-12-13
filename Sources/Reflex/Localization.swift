import Foundation
import Observation
import SwiftUI

/// Delay translation until presentation so existing notices, errors, and status
/// messages update when the language changes.
struct AppText: Equatable, ExpressibleByStringInterpolation {
    let key: String
    let arguments: [String]

    init(_ key: String) {
        self.key = key
        arguments = []
    }

    init(stringLiteral value: String) { self.init(value) }

    init(stringInterpolation: StringInterpolation) {
        key = stringInterpolation.key
        arguments = stringInterpolation.arguments
    }

    struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var arguments: [String] = []

        init(literalCapacity: Int, interpolationCount: Int) {
            key.reserveCapacity(literalCapacity + interpolationCount * 2)
            arguments.reserveCapacity(interpolationCount)
        }

        mutating func appendLiteral(_ literal: String) {
            key += literal.replacingOccurrences(of: "%", with: "%%")
        }

        mutating func appendInterpolation<T>(_ value: T) {
            key += "%@"
            arguments.append(String(describing: value))
        }
    }
}

enum AppLanguage: String, CaseIterable, Sendable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    var name: String { self == .simplifiedChinese ? "简体中文" : "English" }
    var locale: Locale { Locale(identifier: rawValue) }

    private static let chineseBundle: Bundle? = {
        // SwiftPM products are also shipped inside a signed macOS app bundle.
        let resources: Bundle? = Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.url(forResource: "Reflex_Reflex", withExtension: "bundle").flatMap(Bundle.init(url:))
            : .module
        guard let resources, let name = resources.localizations.first(where: {
            $0.caseInsensitiveCompare(AppLanguage.simplifiedChinese.rawValue) == .orderedSame
        }), let url = resources.url(forResource: name, withExtension: "lproj") else { return nil }
        return Bundle(url: url)
    }()

    func callAsFunction(_ text: AppText) -> String {
        let format = self == .simplifiedChinese
            ? Self.chineseBundle?.localizedString(forKey: text.key, value: text.key, table: nil) ?? text.key
            : text.key
        guard !text.arguments.isEmpty else { return format }
        return String(format: format, locale: locale, arguments: text.arguments)
    }

    func deviceName(_ name: String, identity: HIDIdentity? = nil, distinguished: Bool = false) -> String {
        if identity?.isAnalogHeadset == true { return self("3.5 mm Headset") }
        if distinguished, let suffix = identity?.distinguishingSuffix { return "\(deviceName(name)) · \(suffix)" }
        return name == "HID Device" ? self("HID Device") : name
    }

    func transport(_ name: String) -> String {
        switch name.lowercased() {
        case "bluetooth": self("Bluetooth")
        case "bluetooth low energy": self("Bluetooth Low Energy")
        case "unknown": self("Unknown")
        default: name
        }
    }
}

@Observable
final class LanguagePreference {
    private static let key = "interfaceLanguage"
    private let defaults: UserDefaults
    var selected: AppLanguage {
        didSet { defaults.set(selected.rawValue, forKey: Self.key) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selected = defaults.string(forKey: Self.key).flatMap(AppLanguage.init(rawValue:)) ?? .simplifiedChinese
    }
}

private enum ReflexLanguageKey: EnvironmentKey {
    static let defaultValue: AppLanguage = .simplifiedChinese
}

extension EnvironmentValues {
    var reflexLanguage: AppLanguage {
        get { self[ReflexLanguageKey.self] }
        set { self[ReflexLanguageKey.self] = newValue }
    }
}
