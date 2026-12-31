import Foundation
import HangulKeyboardCore

public enum ExclusionDecision: Equatable, Sendable {
    case allowed
    case secureField
    case excludedApp
    case notTextField
    case unknownApp

    public var isAllowed: Bool {
        self == .allowed
    }
}

public struct AppExclusionPolicy: Sendable {
    public static let hailyBundleID = "com.ubion.haily.mac"

    public static let defaultExcluded: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "org.keepassxc.keepassxc"
    ]

    private static let textRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField",
        "AXWebArea"
    ]

    public let userExcluded: Set<String>

    public init(userExcluded: Set<String> = []) {
        self.userExcluded = userExcluded
    }

    public var excludedBundleIDs: Set<String> {
        Self.defaultExcluded
            .union(userExcluded)
            .union([Self.hailyBundleID])
    }

    public func decision(
        bundleID: String?,
        role: String?,
        subrole: String?
    ) -> ExclusionDecision {
        decision(
            bundleID: bundleID,
            role: role,
            subrole: subrole,
            inputTraits: nil
        )
    }

    public func decision(
        bundleID: String?,
        role: String?,
        subrole: String?,
        inputTraits: InputTraits?
    ) -> ExclusionDecision {
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" {
            return .secureField
        }
        if let inputTraits,
           SensitiveInputDetector.isSensitive(
               InputTraits(
                   isSecureTextEntry: inputTraits.isSecureTextEntry,
                   textContentType: inputTraits.textContentType,
                   keyboardType: inputTraits.keyboardType
               )
           ) {
            return .secureField
        }

        guard let bundleID, !bundleID.isEmpty else {
            return .unknownApp
        }
        if bundleID == Self.hailyBundleID
            || Self.defaultExcluded.contains(bundleID)
            || userExcluded.contains(bundleID) {
            return .excludedApp
        }

        guard let role, Self.textRoles.contains(role) else {
            return .notTextField
        }
        return .allowed
    }

    public func decision(for snapshot: FocusedTextSnapshot) -> ExclusionDecision {
        decision(
            bundleID: snapshot.bundleID,
            role: snapshot.role,
            subrole: snapshot.subrole
        )
    }
}
