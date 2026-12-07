import LumaLocalization
import Testing

@Suite("Localization Engine Tests")
@MainActor
struct LocalizationTests {
    @Test("EN and zh-Hans dictionaries have exact key parity")
    func localeParity() {
        let manager = LocalizationManager(initialLanguage: .en)
        let enKeys = manager.keys(for: .en)
        let zhKeys = manager.keys(for: .zhHans)

        #expect(!enKeys.isEmpty)
        let missingInZh = enKeys.subtracting(zhKeys)
        let missingInEn = zhKeys.subtracting(enKeys)
        #expect(missingInZh.isEmpty, "Missing in zh-Hans: \(missingInZh)")
        #expect(missingInEn.isEmpty, "Missing in en: \(missingInEn)")
    }

    @Test("Live language switching and plugin locale fallback")
    func liveSwitchAndPluginFallback() {
        let manager = LocalizationManager(initialLanguage: .en)
        #expect(manager.t("studio.image") == "Image")
        manager.toggleLanguage()
        #expect(manager.currentLanguage == .zhHans)
        #expect(manager.t("studio.image") == "图片")

        manager.registerPluginLocales(locales: [
            "en": ["plugin.testKey": "English Only Plugin Label"]
        ])
        // Even in zh-Hans, falls back to EN
        #expect(manager.t("plugin.testKey") == "English Only Plugin Label")
    }
}
