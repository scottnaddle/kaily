import Foundation

public enum LegacyProviderMigration {
    public static let doneKey = "legacyProviderMigration.v1"

    @discardableResult
    public static func runIfNeeded(
        settingsStore: SharedSettingsStore,
        keyStore: any APIKeyStoring,
        appleAvailability: CorrectorAvailability
    ) -> CorrectionProvider? {
        let defaults = settingsStore.storageDefaults
        guard !defaults.bool(forKey: doneKey) else { return nil }
        defer { defaults.set(true, forKey: doneKey) }

        var migrated: CorrectionProvider?
        if let raw = defaults.string(forKey: SharedSettingsStore.selectedProviderKey) {
            let isLegacy = raw == CorrectionProvider.managedProxy.rawValue
            let parsed = CorrectionProvider(rawValue: raw)
            let isInvalid = parsed == nil || parsed == CorrectionProvider.managedProxy
            if isLegacy || isInvalid {
                let fallback: CorrectionProvider = appleAvailability == .available
                    ? .appleIntelligence
                    : .gemini
                defaults.set(fallback.rawValue, forKey: SharedSettingsStore.selectedProviderKey)
                migrated = fallback
            }
        }

        if let existing = keyStore.readKey(for: .managedProxy),
           ReviewDemoCode.matches(existing) {
            // Keep an active review demo code.
        } else {
            try? keyStore.deleteKey(for: .managedProxy)
        }
        defaults.removeObject(forKey: SharedSettingsStore.managedUsageSnapshotKey)
        defaults.removeObject(forKey: SharedSettingsStore.managedDeviceIDKey)
        return migrated
    }
}
