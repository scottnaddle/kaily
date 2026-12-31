import Foundation

public enum AppGroup {
    public static let defaultIdentifier = "group.com.moodlelab.koautocorrectkeyboard"
    public static let keychainAccessGroupInfoKey = "KeychainAccessGroup"

    public static var identifier: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String,
           !value.isEmpty,
           !value.hasPrefix("$(") {
            return value
        }
        return defaultIdentifier
    }

    public static var keychainAccessGroup: String? {
        normalizedKeychainAccessGroup(
            Bundle.main.object(forInfoDictionaryKey: keychainAccessGroupInfoKey) as? String
        )
    }

    public static func normalizedKeychainAccessGroup(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
        return trimmed
    }
}
