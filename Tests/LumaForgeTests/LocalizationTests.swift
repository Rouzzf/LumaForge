import LumaLocalization
import Testing

@Suite("Localization Engine Tests")
@MainActor
struct LocalizationTests {
    @Test("All 10 major language dictionaries exist and have exact key parity with EN")
    func allTenLocalesParity() {
        let manager = LocalizationManager(initialLanguage: .en)
        let enKeys = manager.keys(for: .en)
        #expect(enKeys.count >= 380)
        #expect(AppLanguage.allCases.count == 10)

        for lang in AppLanguage.allCases {
            let langKeys = manager.keys(for: lang)
            #expect(!langKeys.isEmpty, "Dictionary empty for \(lang.rawValue)")
            let missing = enKeys.subtracting(langKeys)
            let extra = langKeys.subtracting(enKeys)
            #expect(missing.isEmpty, "Missing in \(lang.rawValue): \(missing)")
            #expect(extra.isEmpty, "Extra in \(lang.rawValue): \(extra)")

            for key in enKeys {
                let value = manager.t(key, language: lang)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty value for \(key) in \(lang.rawValue)")
            }
        }
    }

    @Test("System locale detection and live language switching")
    func liveSwitchAndSystemDetection() {
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["ja-JP", "en-US"]) == .ja)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["zh-Hant-TW"]) == .zhHant)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["zh-Hans-CN"]) == .zhHans)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["ko-KR"]) == .ko)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["es-MX"]) == .es)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["fr-FR"]) == .fr)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["de-DE"]) == .de)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["pt-BR"]) == .ptBR)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["ru-RU"]) == .ru)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["it-IT"]) == .en)

        let manager = LocalizationManager(initialLanguage: .en)
        #expect(manager.t("studio.image") == "Image")
        manager.toggleLanguage()
        #expect(manager.currentLanguage == .zhHans)
        #expect(manager.t("studio.image") == "图片")

        manager.setLanguage(.ja)
        #expect(manager.t("studio.image") == "画像")
        manager.setLanguage(.ko)
        #expect(manager.t("studio.image") == "이미지")
        manager.setLanguage(.ru)
        #expect(manager.t("studio.image") == "Фото")

        manager.registerPluginLocales(locales: [
            "en": ["plugin.testKey": "English Only Plugin Label"]
        ])
        #expect(manager.t("plugin.testKey") == "English Only Plugin Label")
    }
}
