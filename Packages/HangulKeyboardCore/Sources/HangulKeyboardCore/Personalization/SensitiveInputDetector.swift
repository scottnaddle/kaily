import Foundation

public struct InputTraits: Equatable, Sendable {
    public let isSecureTextEntry: Bool
    public let textContentType: String?
    public let keyboardType: String?

    public init(
        isSecureTextEntry: Bool = false,
        textContentType: String? = nil,
        keyboardType: String? = nil
    ) {
        self.isSecureTextEntry = isSecureTextEntry
        self.textContentType = textContentType
        self.keyboardType = keyboardType
    }
}

public enum SensitiveInputDetector {
    private static let sensitiveTextContentTypes: Set<String> = [
        "password",
        "newpassword",
        "creditcardnumber",
        "creditcardexpiration",
        "creditcardexpirationmonth",
        "creditcardexpirationyear",
        "creditcardsecuritycode",
        "creditcardtype",
        "creditcardname",
        "creditcardgivenname",
        "creditcardmiddlename",
        "creditcardfamilyname",
        "onetimecode",
        // Actual UITextContentType.rawValue strings (HTML autocomplete tokens).
        "new-password",
        "one-time-code",
        "cc-number",
        "cc-exp",
        "cc-exp-month",
        "cc-exp-year",
        "cc-csc",
        "cc-type",
        "cc-name",
        "cc-given-name",
        "cc-additional-name",
        "cc-family-name"
    ]

    public static func isSensitive(_ traits: InputTraits) -> Bool {
        if traits.isSecureTextEntry {
            return true
        }
        if let contentType = traits.textContentType?.lowercased(),
           sensitiveTextContentTypes.contains(contentType) {
            return true
        }
        return false
    }
}
