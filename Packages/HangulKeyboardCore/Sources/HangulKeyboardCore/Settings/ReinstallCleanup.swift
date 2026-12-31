import Foundation

public enum ReinstallCleanup {
    public static let launchFlagKey = "haily.hasLaunchedBefore"

    public static let appGroupSettingsKeys: [String] = [
        SharedSettingsStore.selectedProviderKey,
        SharedSettingsStore.autoAssistModeKey,
        SharedSettingsStore.autoCorrectEnabledKey,
        SharedSettingsStore.autoTranslateLanguageKey,
        SharedSettingsStore.triggerOnPunctuationKey,
        SharedSettingsStore.triggerOnReturnKey,
        SharedSettingsStore.debounceMillisecondsKey,
        SharedSettingsStore.geminiModelKey,
        SharedSettingsStore.openAIModelKey,
        SharedSettingsStore.claudeModelKey,
        SharedSettingsStore.proxyBaseURLKey,
        SharedSettingsStore.managedDeviceIDKey,
        SharedSettingsStore.managedUsageSnapshotKey,
        AIConsentStore.decisionKey,
        AIConsentStore.versionKey,
        AIConsentStore.decidedAtKey,
        PersonalizationStore.profileKey,
        RecentContextBuffer.storageKey,
        AIEditorPreferencesStore.rememberKey,
        AIEditorPreferencesStore.lastTabKey,
        AIEditorPreferencesStore.lastStyleKey,
        AIEditorPreferencesStore.lastLanguageKey,
        AIEditorPreferencesStore.lastEmojifyKey
    ]

    public static func hasExistingAppGroupSettings(
        in defaults: UserDefaults,
        suiteName: String
    ) -> Bool {
        let persistent = defaults.persistentDomain(forName: suiteName) ?? [:]
        return appGroupSettingsKeys.contains { persistent[$0] != nil }
    }

    public static func runIfNeeded(
        standardDefaults: UserDefaults,
        appGroupDefaults: UserDefaults,
        appGroupSuiteName: String,
        deleteAllStoredCredentials: () -> Void
    ) {
        guard !standardDefaults.bool(forKey: launchFlagKey) else { return }
        defer { standardDefaults.set(true, forKey: launchFlagKey) }
        guard !hasExistingAppGroupSettings(
            in: appGroupDefaults,
            suiteName: appGroupSuiteName
        ) else { return }
        deleteAllStoredCredentials()
    }
}
