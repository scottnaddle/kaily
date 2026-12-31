import HangulKeyboardCore
import XCTest

final class SharedSettingsTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "HangulKeyboardCoreTests.Settings.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testDefaults() {
        let store = SharedSettingsStore(defaults: defaults)
        XCTAssertEqual(
            store.load(),
            SharedSettings(
                autoCorrectEnabled: true,
                triggerOnPunctuation: true,
                triggerOnReturn: true,
                debounceMilliseconds: 250
            )
        )
    }

    func testSharedSettingsDefaultValues() {
        let settings = SharedSettings()
        XCTAssertTrue(settings.autoCorrectEnabled)
        XCTAssertTrue(settings.triggerOnPunctuation)
        XCTAssertTrue(settings.triggerOnReturn)
        XCTAssertEqual(settings.debounceMilliseconds, 250)
    }

    func testDebounceClamping() {
        let store = SharedSettingsStore(defaults: defaults)

        store.save(SharedSettings(debounceMilliseconds: 5000))
        XCTAssertEqual(store.load().debounceMilliseconds, 2000)

        store.save(SharedSettings(debounceMilliseconds: -100))
        XCTAssertEqual(store.load().debounceMilliseconds, 0)

        defaults.set(5000, forKey: SharedSettingsStore.debounceMillisecondsKey)
        XCTAssertEqual(store.load().debounceMilliseconds, 2000)

        defaults.set(-1, forKey: SharedSettingsStore.debounceMillisecondsKey)
        XCTAssertEqual(store.load().debounceMilliseconds, 0)

        let clampedLow = SharedSettings(debounceMilliseconds: -50)
        XCTAssertEqual(clampedLow.debounceMilliseconds, 0)
        let clampedHigh = SharedSettings(debounceMilliseconds: 9999)
        XCTAssertEqual(clampedHigh.debounceMilliseconds, 2000)
    }

    func testPersistenceAcrossUserDefaultsSuite() {
        let firstStore = SharedSettingsStore(defaults: defaults)
        let saved = SharedSettings(
            autoCorrectEnabled: false,
            triggerOnPunctuation: false,
            triggerOnReturn: true,
            debounceMilliseconds: 600
        )
        firstStore.save(saved)

        let secondDefaults = UserDefaults(suiteName: suiteName)!
        let secondStore = SharedSettingsStore(defaults: secondDefaults)
        XCTAssertEqual(secondStore.load(), saved)

        secondStore.update { settings in
            settings.autoCorrectEnabled = true
            settings.debounceMilliseconds = 1200
        }

        let thirdStore = SharedSettingsStore(suiteName: suiteName)
        let reloaded = thirdStore.load()
        XCTAssertTrue(reloaded.autoCorrectEnabled)
        XCTAssertFalse(reloaded.triggerOnPunctuation)
        XCTAssertTrue(reloaded.triggerOnReturn)
        XCTAssertEqual(reloaded.debounceMilliseconds, 1200)
    }

    func testAppGroupDefaultIdentifier() {
        XCTAssertEqual(AppGroup.defaultIdentifier, "group.com.moodlelab.koautocorrectkeyboard")
        XCTAssertFalse(AppGroup.identifier.isEmpty)
    }

    func testProviderAndModelDefaults() {
        let store = SharedSettingsStore(defaults: defaults)
        let loaded = store.load()
        XCTAssertEqual(loaded.selectedProvider, .gemini)
        XCTAssertEqual(loaded.geminiModel, "gemini-3.5-flash-lite")
        XCTAssertEqual(loaded.openAIModel, "gpt-6-luna")
        XCTAssertEqual(loaded.claudeModel, "claude-haiku-5-5")

        let settings = SharedSettings()
        XCTAssertEqual(settings.selectedProvider, .gemini)
        XCTAssertEqual(settings.geminiModel, "gemini-3.5-flash-lite")
        XCTAssertEqual(settings.openAIModel, "gpt-6-luna")
        XCTAssertEqual(settings.claudeModel, "claude-haiku-5-5")
        XCTAssertEqual(SharedSettings.claudeModelPresets, ["claude-haiku-5-5", "claude-sonnet-5-5"])

        XCTAssertEqual(CorrectionProvider.allCases, [.gemini, .openai, .claude, .managedProxy, .appleIntelligence])
        XCTAssertEqual(
            CorrectionProvider.selectableProviders,
            [.gemini, .openai, .claude, .appleIntelligence]
        )
        XCTAssertEqual(CorrectionProvider.gemini.vendorDisplayName, "Google Gemini")
        XCTAssertEqual(CorrectionProvider.openai.vendorDisplayName, "OpenAI")
        XCTAssertEqual(CorrectionProvider.claude.vendorDisplayName, "Anthropic Claude")
        XCTAssertEqual(
            CorrectionProvider.gemini.apiKeyConsoleURL?.absoluteString,
            "https://aistudio.google.com/apikey"
        )
        XCTAssertEqual(
            CorrectionProvider.openai.apiKeyConsoleURL?.absoluteString,
            "https://platform.openai.com/api-keys"
        )
        XCTAssertEqual(
            CorrectionProvider.claude.apiKeyConsoleURL?.absoluteString,
            "https://console.anthropic.com/settings/keys"
        )
        XCTAssertEqual(LegalLinks.privacyPolicy.absoluteString, "https://ko-autocorrect-proxy.scottnaddle.workers.dev/privacy")
        XCTAssertEqual(LegalLinks.termsOfUse.absoluteString, "https://ko-autocorrect-proxy.scottnaddle.workers.dev/terms")
        XCTAssertEqual(LegalLinks.support.absoluteString, "https://ko-autocorrect-proxy.scottnaddle.workers.dev/support")
        XCTAssertNil(AppGroup.normalizedKeychainAccessGroup(""))
        XCTAssertNil(AppGroup.normalizedKeychainAccessGroup("$(AppIdentifierPrefix)$(APP_GROUP_ID)"))
        XCTAssertEqual(
            AppGroup.normalizedKeychainAccessGroup("  ABCDE12345.group.test  "),
            "ABCDE12345.group.test"
        )
        XCTAssertEqual(CorrectionProvider.openai.displayName, "OpenAI (GPT)")
        XCTAssertEqual(CorrectionProvider.openai.shortName, "GPT")
        XCTAssertEqual(CorrectionProvider.claude.displayName, "Claude (Haiku 5.5)")
        XCTAssertEqual(CorrectionProvider.claude.shortName, "Claude")
        XCTAssertEqual(CorrectionProvider.claude.apiKeyAccount, "claude")
        XCTAssertEqual(CorrectionProvider.claude.bundledAPIKeyInfoPlistKey, "ANTHROPIC_API_KEY")
        XCTAssertEqual(CorrectionProvider.appleIntelligence.shortName, "Apple")
        XCTAssertEqual(CorrectionProvider.managedProxy.displayName, "간편 구독")
        XCTAssertEqual(CorrectionProvider.managedProxy.shortName, "간편구독")
        XCTAssertEqual(CorrectionProvider.managedProxy.apiKeyAccount, "proxyToken")
        XCTAssertEqual(settings.proxyBaseURL, "https://ko-autocorrect-proxy.scottnaddle.workers.dev")
        XCTAssertEqual(settings.autoAssistMode, .correct)
        XCTAssertEqual(settings.autoTranslateLanguage, .english)
        XCTAssertTrue(settings.autoCorrectEnabled)
    }

    func testAutoAssistModeDefaultsPreserveAutoCorrectAndDisableTranslate() {
        let store = SharedSettingsStore(defaults: defaults)
        let loaded = store.load()
        XCTAssertEqual(loaded.autoAssistMode, .correct)
        XCTAssertTrue(loaded.autoCorrectEnabled)
        XCTAssertEqual(loaded.autoTranslateLanguage, .english)
        XCTAssertEqual(AutoAssistMode.correct.next, .translate)
        XCTAssertEqual(AutoAssistMode.translate.next, .off)
        XCTAssertEqual(AutoAssistMode.off.next, .correct)
        XCTAssertEqual(AutoAssistMode.translate.toolbarLabel(language: .english), "🇺🇸 번역")
        XCTAssertEqual(TranslationLanguage.english.shortCode, "EN")
    }

    func testAutoAssistModeCycleAndLanguagePersistSeparatelyFromAIEditor() {
        let store = SharedSettingsStore(defaults: defaults)
        XCTAssertEqual(store.cycleAutoAssistMode(), .translate)
        XCTAssertEqual(store.load().autoAssistMode, .translate)
        XCTAssertFalse(store.load().autoCorrectEnabled)

        store.setAutoTranslateLanguage(.japanese)
        XCTAssertEqual(store.load().autoTranslateLanguage, .japanese)
        XCTAssertEqual(store.cycleAutoAssistMode(), .off)
        XCTAssertEqual(store.load().autoAssistMode, .off)
        XCTAssertEqual(store.cycleAutoAssistMode(), .correct)
        XCTAssertTrue(store.load().autoCorrectEnabled)
        XCTAssertEqual(store.load().autoTranslateLanguage, .japanese)

        let editorDefaults = UserDefaults(suiteName: suiteName)!
        let editorStore = AIEditorPreferencesStore(defaults: editorDefaults)
        editorStore.record(tab: .translate, style: .witty, language: .spanish, emojify: true)
        XCTAssertEqual(editorStore.load().lastLanguage, .spanish)
        XCTAssertEqual(store.load().autoTranslateLanguage, .japanese)

        store.setAutoCorrectEnabled(false)
        XCTAssertEqual(store.load().autoAssistMode, .off)
        store.setAutoAssistMode(.translate)
        XCTAssertEqual(SharedSettingsStore(suiteName: suiteName).load().autoAssistMode, .translate)
        XCTAssertFalse(store.load().autoCorrectEnabled)
    }

    func testLegacyAutoCorrectFlagMigratesToAssistMode() {
        defaults.set(false, forKey: SharedSettingsStore.autoCorrectEnabledKey)
        defaults.removeObject(forKey: SharedSettingsStore.autoAssistModeKey)
        let loaded = SharedSettingsStore(defaults: defaults).load()
        XCTAssertEqual(loaded.autoAssistMode, .off)
        XCTAssertFalse(loaded.autoCorrectEnabled)
    }

    func testProviderAndModelPersistence() {
        let store = SharedSettingsStore(defaults: defaults)
        store.save(
            SharedSettings(
                selectedProvider: .openai,
                geminiModel: "gemini-2.5-flash",
                openAIModel: "gpt-4o-mini",
                claudeModel: "claude-sonnet-5-5"
            )
        )

        let reloaded = SharedSettingsStore(suiteName: suiteName).load()
        XCTAssertEqual(reloaded.selectedProvider, .openai)
        XCTAssertEqual(reloaded.geminiModel, "gemini-2.5-flash")
        XCTAssertEqual(reloaded.openAIModel, "gpt-4o-mini")
        XCTAssertEqual(reloaded.claudeModel, "claude-sonnet-5-5")
        XCTAssertTrue(reloaded.autoCorrectEnabled)

        store.setSelectedProvider(.appleIntelligence)
        store.setAutoCorrectEnabled(false)
        let afterToggle = store.load()
        XCTAssertEqual(afterToggle.selectedProvider, .appleIntelligence)
        XCTAssertFalse(afterToggle.autoCorrectEnabled)
        XCTAssertEqual(afterToggle.openAIModel, "gpt-4o-mini")

        store.update { $0.selectedProvider = .gemini }
        XCTAssertEqual(store.load().selectedProvider, .gemini)
        XCTAssertEqual(store.load().geminiModel, "gemini-2.5-flash")
        XCTAssertEqual(store.load().claudeModel, "claude-sonnet-5-5")

        store.setSelectedProvider(.claude)
        store.setClaudeModel("claude-haiku-5-5")
        let afterClaude = store.load()
        XCTAssertEqual(afterClaude.selectedProvider, .claude)
        XCTAssertEqual(afterClaude.claudeModel, "claude-haiku-5-5")
    }

    func testInvalidStoredProviderAndEmptyModelsFallBackToDefaults() {
        defaults.set("unknown-provider", forKey: SharedSettingsStore.selectedProviderKey)
        defaults.set("none", forKey: SharedSettingsStore.selectedProviderKey)
        defaults.set("   ", forKey: SharedSettingsStore.geminiModelKey)
        defaults.set("", forKey: SharedSettingsStore.openAIModelKey)
        defaults.set("  ", forKey: SharedSettingsStore.claudeModelKey)
        let loaded = SharedSettingsStore(defaults: defaults).load()
        XCTAssertEqual(loaded.selectedProvider, .gemini)
        XCTAssertEqual(loaded.geminiModel, "gemini-3.5-flash-lite")
        XCTAssertEqual(loaded.openAIModel, "gpt-6-luna")
        XCTAssertEqual(loaded.claudeModel, "claude-haiku-5-5")
    }

    func testFactorySelectsCorrectorForSelectedProvider() {
        let store = SharedSettingsStore(defaults: defaults)
        let keyStore = InMemoryAPIKeyStore()
        AIConsentStore(defaults: defaults).grant()

        store.setSelectedProvider(.openai)
        let openAI = SentenceCorrectorFactory.unwrapped(
            SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        )
        XCTAssertTrue(openAI is OpenAISentenceCorrector)
        XCTAssertEqual((openAI as? OpenAISentenceCorrector)?.model, "gpt-6-luna")
        XCTAssertEqual(openAI.availability, .unavailable("OpenAI API 키가 설정되지 않았습니다."))
        XCTAssertEqual(SentenceCorrectorFactory.activeProvider(settingsStore: store), .openai)

        store.setOpenAIModel("gpt-4.1-mini")
        let customModel = SentenceCorrectorFactory.unwrapped(
            SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        )
        XCTAssertEqual((customModel as? OpenAISentenceCorrector)?.model, "gpt-4.1-mini")

        try? keyStore.saveKey("user-openai-key-1234", for: .openai)
        let keyed = SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        XCTAssertEqual(keyed.availability, .available)

        store.setSelectedProvider(.gemini)
        store.setGeminiModel("gemini-2.5-flash")
        let gemini = SentenceCorrectorFactory.unwrapped(
            SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        )
        XCTAssertTrue(gemini is GeminiSentenceCorrector)
        XCTAssertEqual((gemini as? GeminiSentenceCorrector)?.model, "gemini-2.5-flash")
        XCTAssertEqual(gemini.availability, .unavailable("Gemini API 키가 설정되지 않았습니다."))

        try? keyStore.saveKey("user-gemini-key-1234", for: .gemini)
        let keyedGemini = SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        XCTAssertEqual(keyedGemini.availability, .available)

        store.setSelectedProvider(.claude)
        let claude = SentenceCorrectorFactory.unwrapped(
            SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        )
        XCTAssertTrue(claude is ClaudeSentenceCorrector)
        XCTAssertEqual((claude as? ClaudeSentenceCorrector)?.model, "claude-haiku-5-5")
        XCTAssertEqual(claude.availability, .unavailable("Claude API 키가 설정되지 않았습니다."))

        store.setClaudeModel("claude-sonnet-5-5")
        let customClaude = SentenceCorrectorFactory.unwrapped(
            SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        )
        XCTAssertEqual((customClaude as? ClaudeSentenceCorrector)?.model, "claude-sonnet-5-5")

        try? keyStore.saveKey("user-anthropic-key-1234", for: .claude)
        let keyedClaude = SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        XCTAssertEqual(keyedClaude.availability, .available)

        store.setSelectedProvider(.appleIntelligence)
        let apple = SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        XCTAssertFalse(apple is OpenAISentenceCorrector)
        XCTAssertFalse(apple is GeminiSentenceCorrector)
        XCTAssertFalse(apple is ClaudeSentenceCorrector)
        XCTAssertEqual(SentenceCorrectorFactory.activeProvider(settingsStore: store), .appleIntelligence)
    }

    func testAPIKeyResolverPrefersUserKeyAndMasks() {
        let keyStore = InMemoryAPIKeyStore()
        let emptyBundle = Bundle(for: SharedSettingsTests.self)

        XCTAssertNil(APIKeyResolver.resolveKey(for: .openai, keyStore: keyStore, bundle: emptyBundle))
        XCTAssertEqual(
            APIKeyResolver.statusText(for: .openai, keyStore: keyStore, bundle: emptyBundle),
            "미설정"
        )

        try? keyStore.saveKey("sk-user-abcd1234", for: .openai)
        let resolved = APIKeyResolver.resolveKey(for: .openai, keyStore: keyStore, bundle: emptyBundle)
        XCTAssertEqual(resolved?.key, "sk-user-abcd1234")
        XCTAssertEqual(resolved?.source, .userKeychain)
        XCTAssertEqual(
            APIKeyResolver.statusText(for: .openai, keyStore: keyStore, bundle: emptyBundle),
            "저장됨 (••••1234)"
        )

        try? keyStore.deleteKey(for: .openai)
        XCTAssertNil(keyStore.readKey(for: .openai))
        XCTAssertEqual(maskedKey("sk-user-abcd1234"), "••••1234")

        XCTAssertThrowsError(try keyStore.saveKey("   ", for: .gemini))
        XCTAssertThrowsError(try keyStore.saveKey("anything-key", for: .appleIntelligence))
    }

    @MainActor
    func testCoordinatorReloadCorrectorUsesSelectedProvider() {
        let store = SharedSettingsStore(defaults: defaults)
        let keyStore = InMemoryAPIKeyStore()
        AIConsentStore(defaults: defaults).grant()
        let coordinator = CorrectionCoordinator(
            proxy: MockTextDocumentProxy(),
            settingsStore: store,
            keyStore: keyStore
        )
        XCTAssertEqual(coordinator.activeProvider(settingsStore: store), .gemini)

        store.setSelectedProvider(.openai)
        coordinator.reloadCorrector()
        XCTAssertEqual(coordinator.activeProvider, .openai)
        XCTAssertEqual(
            coordinator.correctorAvailability,
            .unavailable("OpenAI API 키가 설정되지 않았습니다.")
        )

        try? keyStore.saveKey("user-openai-key-1234", for: .openai)
        coordinator.reloadCorrector()
        XCTAssertEqual(coordinator.correctorAvailability, .available)
    }
}
