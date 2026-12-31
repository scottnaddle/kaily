import Foundation

/// Review demo codes are a build-review-only credential. They are stored in the
/// managed-proxy Keychain slot and routed through the HAILY Worker proxy.
public enum ReviewDemoCode {
    public static let prefix = "HAILY-REVIEW-"
    public static let statusText = "심사용 데모 코드 사용 중"

    public static func matches(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix(prefix)
    }

    public static func normalizedCode(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(prefix) else { return nil }
        return trimmed
    }

    public static func storedCode(keyStore: any APIKeyStoring) -> String? {
        normalizedCode(keyStore.readKey(for: .managedProxy))
    }

    public static func isActive(keyStore: any APIKeyStoring) -> Bool {
        storedCode(keyStore: keyStore) != nil
    }
}
