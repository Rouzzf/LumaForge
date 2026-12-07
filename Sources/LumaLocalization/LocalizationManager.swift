import Foundation
import Observation

public enum AppLanguage: String, Codable, CaseIterable, Sendable, Identifiable {
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case ja = "ja"
    case ko = "ko"
    case es = "es"
    case fr = "fr"
    case de = "de"
    case ptBR = "pt-BR"
    case ru = "ru"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .ptBR: return "Português (Brasil)"
        case .ru: return "Русский"
        }
    }

    public var shortCode: String {
        switch self {
        case .en: return "EN"
        case .zhHans: return "简中"
        case .zhHant: return "繁中"
        case .ja: return "JA"
        case .ko: return "KO"
        case .es: return "ES"
        case .fr: return "FR"
        case .de: return "DE"
        case .ptBR: return "PT"
        case .ru: return "RU"
        }
    }

    public var speechLocaleIdentifier: String {
        switch self {
        case .en: return "en-US"
        case .zhHans: return "zh-CN"
        case .zhHant: return "zh-TW"
        case .ja: return "ja-JP"
        case .ko: return "ko-KR"
        case .es: return "es-ES"
        case .fr: return "fr-FR"
        case .de: return "de-DE"
        case .ptBR: return "pt-BR"
        case .ru: return "ru-RU"
        }
    }

    public static func detectSystemLanguage(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        for raw in preferredLanguages {
            let tag = raw.lowercased()
            if tag.hasPrefix("zh-hant") || tag.hasPrefix("zh-tw") || tag.hasPrefix("zh-hk") || tag.hasPrefix("zh-mo") {
                return .zhHant
            }
            if tag.hasPrefix("zh") {
                return .zhHans
            }
            if tag.hasPrefix("ja") { return .ja }
            if tag.hasPrefix("ko") { return .ko }
            if tag.hasPrefix("es") { return .es }
            if tag.hasPrefix("fr") { return .fr }
            if tag.hasPrefix("de") { return .de }
            if tag.hasPrefix("pt") { return .ptBR }
            if tag.hasPrefix("ru") { return .ru }
            if tag.hasPrefix("en") { return .en }
        }
        return .en
    }
}

@Observable
@MainActor
public final class LocalizationManager {
    public static let shared = LocalizationManager()
    private static let storageKey = "LumaForge.Language"

    public var currentLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(currentLanguage.rawValue, forKey: Self.storageKey)
        }
    }

    private var tables: [String: [String: String]] = [:]
    private var pluginTables: [String: [String: String]] = [:]

    public init(initialLanguage: AppLanguage? = nil) {
        if let initialLanguage {
            self.currentLanguage = initialLanguage
        } else if let saved = UserDefaults.standard.string(forKey: Self.storageKey),
                  let parsed = AppLanguage(rawValue: saved) {
            self.currentLanguage = parsed
        } else {
            self.currentLanguage = AppLanguage.detectSystemLanguage()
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

    public func setLanguage(_ language: AppLanguage) {
        currentLanguage = language
    }

    public func toggleLanguage() {
        let all = AppLanguage.allCases
        guard let idx = all.firstIndex(of: currentLanguage) else {
            currentLanguage = .en
            return
        }
        currentLanguage = all[(idx + 1) % all.count]
    }
}
