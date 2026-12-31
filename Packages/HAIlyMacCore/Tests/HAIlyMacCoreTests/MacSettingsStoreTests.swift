import Foundation
import XCTest
import HangulKeyboardCore
import HAIlyMacCore

final class MacSettingsStoreTests: XCTestCase {
    func testDefaultSettings() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "defaults")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = MacSettingsStore(defaults: defaults).load()

        XCTAssertTrue(settings.enabled)
        XCTAssertTrue(settings.isEnabled)
        XCTAssertEqual(settings.mode, .autoCorrect)
        XCTAssertEqual(settings.autoAssistMode, .autoCorrect)
        XCTAssertEqual(settings.targetLanguage, .english)
        XCTAssertEqual(settings.provider, .gemini)
        XCTAssertEqual(settings.selectedProvider, .gemini)
        XCTAssertEqual(settings.correctHotKey, .defaultCorrect)
        XCTAssertEqual(settings.undoHotKey, .defaultUndo)
        XCTAssertEqual(settings.correctHotKey.display, "⌃⌥Space")
        XCTAssertEqual(settings.undoHotKey.display, "⌃⌥Z")
        XCTAssertFalse(settings.clipboardFallbackEnabled)
        XCTAssertTrue(settings.noPunctuationTriggerEnabled)
        XCTAssertEqual(settings.idleTriggerDelay, 1.8)
        XCTAssertEqual(
            settings.latencyLoggingEnabled,
            MacSettings.defaultLatencyLoggingEnabled
        )
        XCTAssertEqual(settings.excludedBundleIDs, Set<String>())
        XCTAssertEqual(settings.undoWindow, 30)
        XCTAssertEqual(settings.geminiModel, SharedSettings.defaultGeminiModel)
        XCTAssertEqual(settings.openAIModel, SharedSettings.defaultOpenAIModel)
        XCTAssertEqual(settings.claudeModel, SharedSettings.defaultClaudeModel)
        XCTAssertEqual(settings.geminiModel, GeminiSentenceCorrector.defaultModel)
        XCTAssertEqual(settings.openAIModel, OpenAISentenceCorrector.defaultModel)
        XCTAssertEqual(settings.claudeModel, ClaudeSentenceCorrector.defaultModel)
        XCTAssertEqual(settings.hudPosition, .aboveSentence)
    }

    func testSettingsRoundTrip() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "roundtrip")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = MacSettingsStore(defaults: defaults)
        let custom = MacSettings(
            enabled: false,
            mode: .translate,
            targetLanguage: .japanese,
            provider: .claude,
            correctHotKey: HotKeySpec(
                keyCode: 40,
                carbonModifiers: HotKeySpec.carbonCommand | HotKeySpec.carbonShift,
                display: "⌘⇧K"
            ),
            undoHotKey: HotKeySpec(
                keyCode: 6,
                carbonModifiers: HotKeySpec.carbonOption,
                display: "⌥Z"
            ),
            clipboardFallbackEnabled: true,
            excludedBundleIDs: ["com.example.A", "com.example.B"],
            undoWindow: 45,
            geminiModel: "gemini-custom",
            openAIModel: "gpt-custom",
            claudeModel: "claude-custom",
            hudPosition: .screenTopRight
        )

        store.save(custom)
        let loaded = MacSettingsStore(defaults: defaults).load()

        XCTAssertEqual(loaded, custom)
        XCTAssertFalse(loaded.enabled)
        XCTAssertEqual(loaded.mode, .translate)
        XCTAssertEqual(loaded.targetLanguage, .japanese)
        XCTAssertEqual(loaded.provider, .claude)
        XCTAssertEqual(loaded.clipboardFallbackEnabled, true)
        XCTAssertEqual(
            loaded.excludedBundleIDs,
            Set(["com.example.A", "com.example.B"])
        )
        XCTAssertEqual(loaded.undoWindow, 45)
        XCTAssertEqual(loaded.geminiModel, "gemini-custom")
        XCTAssertEqual(loaded.openAIModel, "gpt-custom")
        XCTAssertEqual(loaded.claudeModel, "claude-custom")
        XCTAssertEqual(loaded.hudPosition, .screenTopRight)
    }

    func testUnsupportedProvidersFallBackToGemini() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "provider")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = MacSettingsStore(defaults: defaults)
        var settings = MacSettings()
        settings.provider = .managedProxy
        store.save(settings)
        XCTAssertEqual(store.load().provider, .gemini)

        settings.provider = .appleIntelligence
        store.save(settings)
        XCTAssertEqual(store.load().provider, .gemini)

        defaults.set("managedProxy", forKey: MacSettingsStore.providerKey)
        XCTAssertEqual(store.load().provider, .gemini)

        defaults.set("appleIntelligence", forKey: MacSettingsStore.providerKey)
        XCTAssertEqual(store.load().provider, .gemini)

        defaults.set("notAProvider", forKey: MacSettingsStore.providerKey)
        XCTAssertEqual(store.load().provider, .gemini)

        XCTAssertEqual(
            MacSettings(provider: .managedProxy).provider,
            .gemini
        )
        XCTAssertEqual(
            MacSettings(provider: .appleIntelligence).provider,
            .gemini
        )
    }

    func testInvalidStoredValuesFallBackToDefaults() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "invalid")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("bogus", forKey: MacSettingsStore.modeKey)
        defaults.set("bogus", forKey: MacSettingsStore.targetLanguageKey)
        defaults.set(Data("not json".utf8), forKey: MacSettingsStore.correctHotKeyKey)
        defaults.set(Data("{}".utf8), forKey: MacSettingsStore.undoHotKeyKey)
        defaults.set("$(GEMINI_MODEL)", forKey: MacSettingsStore.geminiModelKey)
        defaults.set("   ", forKey: MacSettingsStore.openAIModelKey)
        defaults.set("\"quoted\"", forKey: MacSettingsStore.claudeModelKey)
        defaults.set("bogus", forKey: MacSettingsStore.hudPositionKey)

        let loaded = MacSettingsStore(defaults: defaults).load()

        XCTAssertEqual(loaded.mode, .autoCorrect)
        XCTAssertEqual(loaded.targetLanguage, .english)
        XCTAssertEqual(loaded.correctHotKey, .defaultCorrect)
        XCTAssertEqual(loaded.undoHotKey, .defaultUndo)
        XCTAssertEqual(loaded.geminiModel, SharedSettings.defaultGeminiModel)
        XCTAssertEqual(loaded.openAIModel, SharedSettings.defaultOpenAIModel)
        XCTAssertEqual(loaded.claudeModel, SharedSettings.defaultClaudeModel)
        XCTAssertEqual(loaded.hudPosition, .aboveSentence)
    }

    func testSettingsAliasesAndNormalization() {
        var settings = MacSettings(
            excludedBundleIDs: [" com.example.A ", "", "   "],
            undoWindow: -5,
            geminiModel: "",
            openAIModel: "$(OPENAI_MODEL)",
            claudeModel: "\"quoted\""
        )
        XCTAssertEqual(
            settings.excludedBundleIDs,
            Set([" com.example.A ", "", "   "])
        )
        XCTAssertEqual(settings.undoWindow, 0)
        XCTAssertEqual(settings.geminiModel, SharedSettings.defaultGeminiModel)
        XCTAssertEqual(settings.openAIModel, SharedSettings.defaultOpenAIModel)
        XCTAssertEqual(settings.claudeModel, SharedSettings.defaultClaudeModel)

        settings.isEnabled = false
        XCTAssertFalse(settings.enabled)
        settings.autoAssistMode = .translate
        XCTAssertEqual(settings.mode, .translate)
        settings.selectedProvider = .openai
        XCTAssertEqual(settings.provider, .openai)
        settings.selectedProvider = .appleIntelligence
        XCTAssertEqual(settings.provider, .gemini)

        let normalized = settings.normalized()
        XCTAssertEqual(normalized.excludedBundleIDs, Set(["com.example.A"]))
        XCTAssertEqual(normalized.undoWindow, 0)
    }

    func testKeysUseHailyMacPrefix() {
        let keys = [
            MacSettingsStore.enabledKey,
            MacSettingsStore.modeKey,
            MacSettingsStore.targetLanguageKey,
            MacSettingsStore.providerKey,
            MacSettingsStore.correctHotKeyKey,
            MacSettingsStore.undoHotKeyKey,
            MacSettingsStore.clipboardFallbackEnabledKey,
            MacSettingsStore.noPunctuationTriggerEnabledKey,
            MacSettingsStore.idleTriggerDelayKey,
            MacSettingsStore.latencyLoggingEnabledKey,
            MacSettingsStore.excludedBundleIDsKey,
            MacSettingsStore.undoWindowKey,
            MacSettingsStore.geminiModelKey,
            MacSettingsStore.openAIModelKey,
            MacSettingsStore.claudeModelKey,
            MacSettingsStore.hudPositionKey
        ]
        for key in keys {
            XCTAssertTrue(key.hasPrefix(MacSettingsStore.keyPrefix), key)
        }
    }

    func testMacAPIKeysUsesDedicatedServiceAndNoAccessGroup() {
        let store = MacAPIKeys.makeStore()
        XCTAssertEqual(store.service, "com.ubion.haily.mac.apikeys")
        XCTAssertNil(store.accessGroup)
        XCTAssertEqual(MacAPIKeys.keychainService, "com.ubion.haily.mac.apikeys")
    }

    func testMacAssistModeCoreConversion() {
        XCTAssertEqual(MacAssistMode.autoCorrect.coreMode, .correct)
        XCTAssertEqual(MacAssistMode.translate.coreMode, .translate)
        XCTAssertEqual(MacAssistMode.off.coreMode, .off)
    }

    func testNewSpeedSettingsRoundTrip() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "newsettings")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = MacSettingsStore(defaults: defaults)
        let custom = MacSettings(
            noPunctuationTriggerEnabled: false,
            idleTriggerDelay: 2.6,
            latencyLoggingEnabled: true
        )
        store.save(custom)
        let loaded = MacSettingsStore(defaults: defaults).load()

        XCTAssertFalse(loaded.noPunctuationTriggerEnabled)
        XCTAssertEqual(loaded.idleTriggerDelay, 2.6)
        XCTAssertTrue(loaded.latencyLoggingEnabled)
    }

    func testMissingNewKeysUseDefaults() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "legacy")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(false, forKey: MacSettingsStore.enabledKey)
        let loaded = MacSettingsStore(defaults: defaults).load()

        XCTAssertTrue(loaded.noPunctuationTriggerEnabled)
        XCTAssertEqual(loaded.idleTriggerDelay, 1.8)
        XCTAssertEqual(
            loaded.latencyLoggingEnabled,
            MacSettings.defaultLatencyLoggingEnabled
        )
    }

    func testHUDPositionRoundTripAndInvalidValue() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "hudposition")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = MacSettingsStore(defaults: defaults)
        XCTAssertEqual(store.load().hudPosition, .aboveSentence)

        store.save(MacSettings(hudPosition: .screenTopRight))
        XCTAssertEqual(store.load().hudPosition, .screenTopRight)
        XCTAssertEqual(
            defaults.string(forKey: MacSettingsStore.hudPositionKey),
            HUDPositionPreference.screenTopRight.rawValue
        )

        defaults.set("notAPosition", forKey: MacSettingsStore.hudPositionKey)
        XCTAssertEqual(store.load().hudPosition, .aboveSentence)
    }

    func testIdleTriggerDelayClamps() {
        XCTAssertEqual(MacSettings(idleTriggerDelay: -1).idleTriggerDelay, 0)
        XCTAssertEqual(MacSettings(idleTriggerDelay: 0).idleTriggerDelay, 0)
        XCTAssertEqual(MacSettings(idleTriggerDelay: 0.3).idleTriggerDelay, 1.0)
        XCTAssertEqual(MacSettings(idleTriggerDelay: 3.2).idleTriggerDelay, 3.2)
        XCTAssertEqual(MacSettings(idleTriggerDelay: 10).idleTriggerDelay, 5.0)

        var settings = MacSettings()
        settings.idleTriggerDelay = -5
        XCTAssertEqual(settings.normalized().idleTriggerDelay, 0)
        settings.idleTriggerDelay = 0.2
        XCTAssertEqual(settings.normalized().idleTriggerDelay, 1.0)
        settings.idleTriggerDelay = 99
        XCTAssertEqual(settings.normalized().idleTriggerDelay, 5.0)
    }
}
