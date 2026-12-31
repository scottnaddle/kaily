import Foundation
import XCTest
import HangulKeyboardCore
import HAIlyMacCore

final class AppExclusionPolicyTests: XCTestCase {
    func testDefaultExcludedContainsExpectedApps() {
        let defaults = AppExclusionPolicy.defaultExcluded
        XCTAssertTrue(defaults.contains("com.apple.Terminal"))
        XCTAssertTrue(defaults.contains("com.googlecode.iterm2"))
        XCTAssertTrue(defaults.contains("dev.warp.Warp-Stable"))
        XCTAssertTrue(defaults.contains("com.mitchellh.ghostty"))
        XCTAssertTrue(defaults.contains("com.1password.1password"))
        XCTAssertTrue(defaults.contains("com.agilebits.onepassword7"))
        XCTAssertTrue(defaults.contains("com.bitwarden.desktop"))
        XCTAssertTrue(defaults.contains("com.apple.keychainaccess"))
        XCTAssertTrue(defaults.contains("com.apple.Passwords"))
        XCTAssertTrue(defaults.contains("org.keepassxc.keepassxc"))
        XCTAssertEqual(defaults.count, 10)
    }

    func testSecureTextFieldRoleAndSubroleAreExcluded() {
        let policy = AppExclusionPolicy()
        XCTAssertEqual(
            policy.decision(
                bundleID: "com.example.Editor",
                role: "AXSecureTextField",
                subrole: nil
            ),
            .secureField
        )
        XCTAssertEqual(
            policy.decision(
                bundleID: "com.example.Editor",
                role: "AXTextField",
                subrole: "AXSecureTextField"
            ),
            .secureField
        )
        XCTAssertEqual(
            policy.decision(
                bundleID: "com.apple.Terminal",
                role: "AXSecureTextField",
                subrole: nil
            ),
            .secureField
        )
    }

    func testSensitiveInputTraitsAreTreatedAsSecure() {
        let policy = AppExclusionPolicy()
        XCTAssertEqual(
            policy.decision(
                bundleID: "com.example.Editor",
                role: "AXTextField",
                subrole: nil,
                inputTraits: InputTraits(isSecureTextEntry: true)
            ),
            .secureField
        )
        XCTAssertEqual(
            policy.decision(
                bundleID: "com.example.Editor",
                role: "AXTextField",
                subrole: nil,
                inputTraits: InputTraits(textContentType: "one-time-code")
            ),
            .secureField
        )
        XCTAssertEqual(
            policy.decision(
                bundleID: "com.example.Editor",
                role: "AXTextField",
                subrole: nil,
                inputTraits: InputTraits()
            ),
            .allowed
        )
    }

    func testDefaultExcludedAppsAreExcluded() {
        let policy = AppExclusionPolicy()
        for bundleID in AppExclusionPolicy.defaultExcluded {
            XCTAssertEqual(
                policy.decision(bundleID: bundleID, role: "AXTextArea", subrole: nil),
                .excludedApp,
                bundleID
            )
        }
    }

    func testHailyOwnBundleIsAlwaysExcluded() {
        let policy = AppExclusionPolicy()
        XCTAssertEqual(
            policy.decision(
                bundleID: AppExclusionPolicy.hailyBundleID,
                role: "AXTextField",
                subrole: nil
            ),
            .excludedApp
        )
        XCTAssertTrue(policy.excludedBundleIDs.contains(AppExclusionPolicy.hailyBundleID))
    }

    func testCustomUserExclusions() {
        let policy = AppExclusionPolicy(userExcluded: ["com.example.Bank"])
        XCTAssertEqual(
            policy.decision(
                bundleID: "com.example.Bank",
                role: "AXTextField",
                subrole: nil
            ),
            .excludedApp
        )
        XCTAssertEqual(
            policy.decision(
                bundleID: "com.example.Editor",
                role: "AXTextField",
                subrole: nil
            ),
            .allowed
        )
        XCTAssertTrue(policy.excludedBundleIDs.contains("com.example.Bank"))
        XCTAssertTrue(policy.excludedBundleIDs.contains("com.apple.Terminal"))
    }

    func testAllowedTextRoles() {
        let policy = AppExclusionPolicy()
        for role in [
            "AXTextField",
            "AXTextArea",
            "AXComboBox",
            "AXSearchField",
            "AXWebArea"
        ] {
            XCTAssertEqual(
                policy.decision(
                    bundleID: "com.example.Editor",
                    role: role,
                    subrole: nil
                ),
                .allowed,
                role
            )
        }
    }

    func testNonTextFieldRoleIsRejected() {
        let policy = AppExclusionPolicy()
        XCTAssertEqual(
            policy.decision(bundleID: "com.example.Editor", role: "AXButton", subrole: nil),
            .notTextField
        )
        XCTAssertEqual(
            policy.decision(bundleID: "com.example.Editor", role: nil, subrole: nil),
            .notTextField
        )
    }

    func testUnknownBundleIDIsRejected() {
        let policy = AppExclusionPolicy()
        XCTAssertEqual(
            policy.decision(bundleID: nil, role: "AXTextField", subrole: nil),
            .unknownApp
        )
        XCTAssertEqual(
            policy.decision(bundleID: "", role: "AXTextField", subrole: nil),
            .unknownApp
        )
    }

    func testSnapshotDecision() {
        let policy = AppExclusionPolicy()
        let allowed = makeSnapshot(
            value: "안녕하세요.",
            bundleID: "com.example.Editor",
            role: "AXTextArea"
        )
        XCTAssertEqual(policy.decision(for: allowed), .allowed)

        let secure = makeSnapshot(
            value: "secret",
            bundleID: "com.example.Editor",
            role: "AXTextField",
            subrole: "AXSecureTextField"
        )
        XCTAssertEqual(policy.decision(for: secure), .secureField)

        let excluded = makeSnapshot(
            value: "ls -la",
            bundleID: "com.apple.Terminal",
            role: "AXTextArea"
        )
        XCTAssertEqual(policy.decision(for: excluded), .excludedApp)
    }
}
