import HangulKeyboardCore
import XCTest

final class ReinstallCleanupTests: XCTestCase {
    private var standardSuiteName: String!
    private var appGroupSuiteName: String!
    private var standardDefaults: UserDefaults!
    private var appGroupDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        standardSuiteName = "HangulKeyboardCoreTests.ReinstallStandard.\(UUID().uuidString)"
        appGroupSuiteName = "HangulKeyboardCoreTests.ReinstallAppGroup.\(UUID().uuidString)"
        standardDefaults = UserDefaults(suiteName: standardSuiteName)
        appGroupDefaults = UserDefaults(suiteName: appGroupSuiteName)
        standardDefaults.removePersistentDomain(forName: standardSuiteName)
        appGroupDefaults.removePersistentDomain(forName: appGroupSuiteName)
    }

    override func tearDown() {
        standardDefaults.removePersistentDomain(forName: standardSuiteName)
        appGroupDefaults.removePersistentDomain(forName: appGroupSuiteName)
        standardDefaults = nil
        appGroupDefaults = nil
        standardSuiteName = nil
        appGroupSuiteName = nil
        super.tearDown()
    }

    func testFreshInstallDeletesCredentialsAndSetsFlag() {
        var deleteCount = 0

        ReinstallCleanup.runIfNeeded(
            standardDefaults: standardDefaults,
            appGroupDefaults: appGroupDefaults,
            appGroupSuiteName: appGroupSuiteName,
            deleteAllStoredCredentials: { deleteCount += 1 }
        )

        XCTAssertEqual(deleteCount, 1)
        XCTAssertTrue(standardDefaults.bool(forKey: ReinstallCleanup.launchFlagKey))
    }

    func testUpgradeWithExistingAppGroupSettingsKeepsCredentialsAndSetsFlag() {
        appGroupDefaults.set(
            CorrectionProvider.openai.rawValue,
            forKey: SharedSettingsStore.selectedProviderKey
        )
        var deleteCount = 0

        ReinstallCleanup.runIfNeeded(
            standardDefaults: standardDefaults,
            appGroupDefaults: appGroupDefaults,
            appGroupSuiteName: appGroupSuiteName,
            deleteAllStoredCredentials: { deleteCount += 1 }
        )

        XCTAssertEqual(deleteCount, 0)
        XCTAssertTrue(standardDefaults.bool(forKey: ReinstallCleanup.launchFlagKey))
    }

    func testEveryPriorAppGroupSettingPreventsCleanup() {
        for key in ReinstallCleanup.appGroupSettingsKeys {
            let standardSuite = "HangulKeyboardCoreTests.ReinstallStandard.\(UUID().uuidString)"
            let appGroupSuite = "HangulKeyboardCoreTests.ReinstallAppGroup.\(UUID().uuidString)"
            let standard = UserDefaults(suiteName: standardSuite)!
            let appGroup = UserDefaults(suiteName: appGroupSuite)!
            defer {
                standard.removePersistentDomain(forName: standardSuite)
                appGroup.removePersistentDomain(forName: appGroupSuite)
            }
            appGroup.set("value", forKey: key)
            var deleteCount = 0

            ReinstallCleanup.runIfNeeded(
                standardDefaults: standard,
                appGroupDefaults: appGroup,
                appGroupSuiteName: appGroupSuite,
                deleteAllStoredCredentials: { deleteCount += 1 }
            )

            XCTAssertEqual(deleteCount, 0, "Expected cleanup to be skipped for \(key)")
            XCTAssertTrue(
                standard.bool(forKey: ReinstallCleanup.launchFlagKey),
                "Expected launch flag to be set for \(key)"
            )
        }
    }

    func testExistingLaunchFlagSkipsCleanup() {
        standardDefaults.set(true, forKey: ReinstallCleanup.launchFlagKey)
        var deleteCount = 0

        ReinstallCleanup.runIfNeeded(
            standardDefaults: standardDefaults,
            appGroupDefaults: appGroupDefaults,
            appGroupSuiteName: appGroupSuiteName,
            deleteAllStoredCredentials: { deleteCount += 1 }
        )

        XCTAssertEqual(deleteCount, 0)
        XCTAssertTrue(standardDefaults.bool(forKey: ReinstallCleanup.launchFlagKey))
    }
}
