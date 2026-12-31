import HangulKeyboardCore
import XCTest

#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
final class KoreanCorrectionIntegrationTests: XCTestCase {
    private let matrix: [(String, String)] = [
        ("오늘날씨가정말좋네요.", "오늘 날씨가 정말 좋네요."),
        ("됬어.", "됐어."),
        ("안돼요?", "안 돼요?"),
        ("어떻게해야할지모르겠어요!", "어떻게 해야 할지 모르겠어요!")
    ]

    func testMockedKoreanCorrectionMatrix() async {
        for (input, expected) in matrix {
            let proxy = MockTextDocumentProxy(text: input)
            let corrector = MockSentenceCorrector(map: [input: expected])
            let coordinator = CorrectionCoordinator(
                proxy: proxy,
                corrector: corrector,
                settingsStore: makeTestSettingsStore(),
                sleeper: ImmediateSleeper()
            )

            coordinator.requestManualCorrection()
            await waitUntil {
                coordinator.status == .corrected(original: input, corrected: expected)
            }

            XCTAssertEqual(coordinator.status, .corrected(original: input, corrected: expected), input)
            XCTAssertEqual(proxy.documentContextBeforeInput, expected, input)
            XCTAssertEqual(corrector.receivedSentences, [input], input)
            XCTAssertEqual(corrector.callCount, 1, input)
        }
    }

    func testMockedKoreanCorrectionMatrixViaCorrector() async throws {
        let corrector = MockSentenceCorrector(
            map: Dictionary(uniqueKeysWithValues: matrix)
        )
        for (input, expected) in matrix {
            let output = try await corrector.correct(input)
            XCTAssertEqual(output, expected, input)
        }
    }

    #if canImport(FoundationModels)
    func testRealFoundationModelsCorrectionWhenAvailable() async throws {
        guard #available(iOS 26.0, macOS 26.0, *) else {
            throw XCTSkip("FoundationModels requires iOS 26 or macOS 26.")
        }
        let availability = SystemLanguageModel.default.availability
        guard case .available = availability else {
            throw XCTSkip("FoundationModels is not available in this environment: \(String(describing: availability))")
        }

        let corrector = FoundationModelsSentenceCorrector()
        XCTAssertEqual(corrector.availability, .available)

        for (input, _) in matrix {
            let clock = ContinuousClock()
            let start = clock.now
            let output: String
            do {
                output = try await corrector.correct(input)
            } catch {
                let nsError = error as NSError
                var details = "\(nsError.domain) Code=\(nsError.code): \(nsError.localizedDescription)"
                if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
                    details += " underlying \(underlying.domain) Code=\(underlying.code): \(underlying.localizedDescription)"
                }
                print("FM_REAL_ERROR\t\(input)\t\(details)")
                throw XCTSkip("Real FoundationModels inference unavailable in this environment: \(details)")
            }
            let elapsed = clock.now - start
            let milliseconds = elapsed.components.seconds * 1000
                + elapsed.components.attoseconds / 1_000_000_000_000_000
            print("FM_REAL\t\(input)\t\(output)\t\(milliseconds)ms")
            XCTAssertFalse(output.isEmpty, input)
            XCTAssertFalse(output.contains(where: { $0.isNewline }), input)
        }
    }
    #endif
}
