import Foundation
import Observation

public enum AppLanguage: String, Codable, CaseIterable, Sendable, Identifiable {
    case en = "en"
    case zhHans = "zh-Hans"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .en: return "English"
        case .zhHans: return "简体中文"
        }
    }

    public var shortCode: String {
        switch self {
        case .en: return "EN"
        case .zhHans: return "中文"
        }
    }
}

@Observable
@MainActor
public final class LocalizationManager {
    public static let shared = LocalizationManager()

    public var currentLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(currentLanguage.rawValue, forKey: "LumaForge.Language")
        }
    }

    private var tables: [String: [String: String]] = [:]
    private var pluginTables: [String: [String: String]] = [:]

    public init(initialLanguage: AppLanguage? = nil) {
        if let initialLanguage {
            self.currentLanguage = initialLanguage
        } else if let saved = UserDefaults.standard.string(forKey: "LumaForge.Language"),
                  let parsed = AppLanguage(rawValue: saved) {
            self.currentLanguage = parsed
        } else {
            let preferred = Locale.preferredLanguages.first ?? "en"
            self.currentLanguage = preferred.hasPrefix("zh") ? .zhHans : .en
        }
        loadBuiltInTables()
    }

    private func loadBuiltInTables() {
        for lang in AppLanguage.allCases {
            if let url = Bundle.module.url(forResource: lang.rawValue, withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let dict = try? JSONDecoder().decode([String: String].self, from: data) {
                tables[lang.rawValue] = dict
            }
        }
    }

    public func registerPluginLocales(locales: [String: [String: String]]) {
        for (langCode, entries) in locales {
            var existing = pluginTables[langCode] ?? [:]
            for (k, v) in entries {
                existing[k] = v
            }
            pluginTables[langCode] = existing
        }
    }

    public func keys(for language: AppLanguage) -> Set<String> {
        Set((tables[language.rawValue] ?? [:]).keys)
    }

    public func t(_ key: String) -> String {
        let code = currentLanguage.rawValue
        if let val = tables[code]?[key] ?? pluginTables[code]?[key] {
            return val
        }
        if let fallback = tables[AppLanguage.en.rawValue]?[key] ?? pluginTables[AppLanguage.en.rawValue]?[key] {
            return fallback
        }
        return key
    }

    public func t(_ key: String, language: AppLanguage) -> String {
        let code = language.rawValue
        if let val = tables[code]?[key] ?? pluginTables[code]?[key] {
            return val
        }
        if let fallback = tables[AppLanguage.en.rawValue]?[key] ?? pluginTables[AppLanguage.en.rawValue]?[key] {
            return fallback
        }
        return key
    }

    public func toggleLanguage() {
        currentLanguage = (currentLanguage == .en) ? .zhHans : .en
    }
}
