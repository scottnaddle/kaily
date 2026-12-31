import Foundation
import HangulKeyboardCore

public enum MacAPIKeys {
    public static let keychainService = "com.ubion.haily.mac.apikeys"

    public static func makeStore() -> KeychainAPIKeyStore {
        KeychainAPIKeyStore(service: keychainService, accessGroup: nil)
    }
}
