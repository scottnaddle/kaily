import Foundation
#if canImport(Security)
import Security
#endif

/// Where a resolved API key came from.
public enum KeySource: String, Sendable, Equatable {
    /// A key the user saved (Keychain).
    case userKeychain
    /// A key bundled at build time through Info.plist (xcconfig).
    case bundledInfoPlist
}

/// Storage for user-provided correction API keys.
public protocol APIKeyStoring: Sendable {
    func readKey(for provider: CorrectionProvider) -> String?
    func saveKey(_ key: String, for provider: CorrectionProvider) throws
    func deleteKey(for provider: CorrectionProvider) throws
}

public enum APIKeyStoreError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedProvider
    case emptyKey
    case keychainFailure(Int)
    case unavailable

    public var errorDescription: String? {
        switch self {
        case .unsupportedProvider:
            return "이 교정 엔진은 API 키를 사용하지 않습니다."
        case .emptyKey:
            return "API 키가 비어 있습니다."
        case .keychainFailure(let status):
            return "키체인 저장에 실패했습니다. (코드 \(status))"
        case .unavailable:
            return "이 환경에서는 키체인을 사용할 수 없습니다."
        }
    }
}

extension CorrectionProvider {
    /// Keychain account name used for this provider's API key, if it uses one.
    public var apiKeyAccount: String? {
        switch self {
        case .gemini:
            return "gemini"
        case .openai:
            return "openai"
        case .claude:
            return "claude"
        case .managedProxy:
            return "proxyToken"
        case .appleIntelligence:
            return nil
        }
    }

    /// Info.plist key that may hold a bundled API key for this provider.
    public var bundledAPIKeyInfoPlistKey: String? {
        switch self {
        case .gemini:
            return "GEMINI_API_KEY"
        case .openai:
            return "OPENAI_API_KEY"
        case .claude:
            return "ANTHROPIC_API_KEY"
        case .managedProxy, .appleIntelligence:
            return nil
        }
    }
}

/// Normalizes raw API key text. Rejects empty values and unexpanded xcconfig placeholders.
public func normalizedAPIKeyValue(_ raw: String?) -> String? {
    guard let raw else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    guard !trimmed.hasPrefix("\"") else { return nil }
    guard !trimmed.hasPrefix("$") else { return nil }
    return trimmed
}

/// Returns a masked representation such as "••••1234". Never returns the full key.
public func maskedKey(_ key: String) -> String {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    return "••••" + String(trimmed.suffix(4))
}

/// Keychain-backed store.
///
/// Tries the shared access group first so the companion app and the keyboard
/// extension can share keys on paid developer accounts. Legacy shared groups and the
/// process-local Keychain are read as fallbacks and migrated into the primary group
/// when possible. When the access group is not entitled
/// (`errSecMissingEntitlement`, -34018), as with free Personal Team builds, it falls
/// back to the process-local Keychain without an access group.
public final class KeychainAPIKeyStore: APIKeyStoring, Sendable {
    public static let defaultService = "com.koautocorrectkeyboard.apikeys"
    public static let missingEntitlementStatus = -34018

    public let service: String
    public let accessGroup: String?
    public let legacyAccessGroups: [String]

    public init(
        service: String = KeychainAPIKeyStore.defaultService,
        accessGroup: String? = AppGroup.keychainAccessGroup ?? AppGroup.identifier,
        legacyAccessGroups: [String] = [AppGroup.identifier]
    ) {
        self.service = service
        self.accessGroup = Self.normalizedGroup(accessGroup)
        self.legacyAccessGroups = legacyAccessGroups.compactMap(Self.normalizedGroup)
    }

    private static func normalizedGroup(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
        return trimmed
    }

    private var sharedGroups: [String] {
        var groups: [String] = []
        if let accessGroup {
            groups.append(accessGroup)
        }
        for group in legacyAccessGroups where !groups.contains(group) {
            groups.append(group)
        }
        return groups
    }

    public func readKey(for provider: CorrectionProvider) -> String? {
        guard let account = provider.apiKeyAccount else { return nil }
        #if canImport(Security)
        var primaryUnavailable = false
        for group in sharedGroups {
            let result = copyKey(account: account, accessGroup: group)
            if result.status == errSecSuccess, let key = result.key {
                if group != accessGroup, let accessGroup {
                    _ = upsert(key, account: account, accessGroup: accessGroup)
                }
                return key
            }
            if group == accessGroup,
               result.status == OSStatus(Self.missingEntitlementStatus) {
                primaryUnavailable = true
            }
        }
        let local = copyKey(account: account, accessGroup: nil)
        if local.status == errSecSuccess, let key = local.key {
            if let accessGroup, !primaryUnavailable {
                _ = upsert(key, account: account, accessGroup: accessGroup)
            }
            return key
        }
        return nil
        #else
        return nil
        #endif
    }

    public func saveKey(_ key: String, for provider: CorrectionProvider) throws {
        guard let account = provider.apiKeyAccount else {
            throw APIKeyStoreError.unsupportedProvider
        }
        guard let normalized = normalizedAPIKeyValue(key) else {
            throw APIKeyStoreError.emptyKey
        }
        #if canImport(Security)
        if let accessGroup {
            let status = upsert(normalized, account: account, accessGroup: accessGroup)
            if status == errSecSuccess { return }
            if status != OSStatus(Self.missingEntitlementStatus) {
                throw APIKeyStoreError.keychainFailure(Int(status))
            }
        }
        let status = upsert(normalized, account: account, accessGroup: nil)
        guard status == errSecSuccess else {
            throw APIKeyStoreError.keychainFailure(Int(status))
        }
        #else
        throw APIKeyStoreError.unavailable
        #endif
    }

    public func deleteKey(for provider: CorrectionProvider) throws {
        guard let account = provider.apiKeyAccount else {
            throw APIKeyStoreError.unsupportedProvider
        }
        #if canImport(Security)
        var failure: OSStatus?
        for group in sharedGroups {
            let status = remove(account: account, accessGroup: group)
            if status != errSecSuccess,
               status != errSecItemNotFound,
               status != OSStatus(Self.missingEntitlementStatus) {
                failure = failure ?? status
            }
        }
        let localStatus = remove(account: account, accessGroup: nil)
        if localStatus != errSecSuccess, localStatus != errSecItemNotFound {
            failure = failure ?? localStatus
        }
        if let failure {
            throw APIKeyStoreError.keychainFailure(Int(failure))
        }
        #else
        throw APIKeyStoreError.unavailable
        #endif
    }

    /// Deletes every credential for this service from all shared/legacy access groups
    /// and the local Keychain. Used only for first-launch cleanup after reinstalling.
    public func deleteAllStoredCredentials() {
        #if canImport(Security)
        var groups: [String?] = sharedGroups.map { Optional($0) }
        if !groups.contains(where: { $0 == nil }) {
            groups.append(nil)
        }
        for group in groups {
            _ = removeAll(accessGroup: group)
        }
        #endif
    }

    #if canImport(Security)
    private func baseQuery(account: String, accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    private func copyKey(account: String, accessGroup: String?) -> (status: OSStatus, key: String?) {
        var query = baseQuery(account: account, accessGroup: accessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return (status, nil)
        }
        let key = normalizedAPIKeyValue(String(data: data, encoding: .utf8))
        return (status, key)
    }

    private func upsert(_ key: String, account: String, accessGroup: String?) -> OSStatus {
        let data = Data(key.utf8)
        let query = baseQuery(account: account, accessGroup: accessGroup)

        let updateStatus = SecItemUpdate(
            query as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess {
            return errSecSuccess
        }
        if updateStatus != errSecItemNotFound {
            return updateStatus
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            return SecItemUpdate(
                query as CFDictionary,
                [kSecValueData as String: data] as CFDictionary
            )
        }
        return addStatus
    }

    private func remove(account: String, accessGroup: String?) -> OSStatus {
        SecItemDelete(baseQuery(account: account, accessGroup: accessGroup) as CFDictionary)
    }

    private func removeAll(accessGroup: String?) -> OSStatus {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return SecItemDelete(query as CFDictionary)
    }
    #endif
}

/// In-memory store for unit tests and previews.
public final class InMemoryAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [CorrectionProvider: String] = [:]

    public init(keys: [CorrectionProvider: String] = [:]) {
        for (provider, key) in keys {
            if let normalized = normalizedAPIKeyValue(key) {
                self.keys[provider] = normalized
            }
        }
    }

    public func readKey(for provider: CorrectionProvider) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return keys[provider]
    }

    public func saveKey(_ key: String, for provider: CorrectionProvider) throws {
        guard provider.apiKeyAccount != nil else {
            throw APIKeyStoreError.unsupportedProvider
        }
        guard let normalized = normalizedAPIKeyValue(key) else {
            throw APIKeyStoreError.emptyKey
        }
        lock.lock()
        keys[provider] = normalized
        lock.unlock()
    }

    public func deleteKey(for provider: CorrectionProvider) throws {
        guard provider.apiKeyAccount != nil else {
            throw APIKeyStoreError.unsupportedProvider
        }
        lock.lock()
        keys[provider] = nil
        lock.unlock()
    }
}

public enum APIKeyResolver {
    /// Resolves the API key for a provider: the user's saved key first, then the bundled Info.plist key.
    public static func resolveKey(
        for provider: CorrectionProvider,
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        bundle: Bundle = .main
    ) -> (key: String, source: KeySource)? {
        if let userKey = normalizedAPIKeyValue(keyStore.readKey(for: provider)) {
            return (userKey, .userKeychain)
        }
        if let bundled = bundledKey(for: provider, bundle: bundle) {
            return (bundled, .bundledInfoPlist)
        }
        return nil
    }

    public static func bundledKey(for provider: CorrectionProvider, bundle: Bundle = .main) -> String? {
        guard let plistKey = provider.bundledAPIKeyInfoPlistKey else { return nil }
        return normalizedAPIKeyValue(bundle.object(forInfoDictionaryKey: plistKey) as? String)
    }

    /// Short Korean status text for UI: "저장됨 (••••1234)", "기본 키 사용 중", or "미설정".
    public static func statusText(
        for provider: CorrectionProvider,
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        bundle: Bundle = .main,
        bundledLabel: String = "기본 키 사용 중"
    ) -> String {
        guard let resolved = resolveKey(for: provider, keyStore: keyStore, bundle: bundle) else {
            return "미설정"
        }
        switch resolved.source {
        case .userKeychain:
            return "저장됨 (\(maskedKey(resolved.key)))"
        case .bundledInfoPlist:
            return bundledLabel
        }
    }
}
