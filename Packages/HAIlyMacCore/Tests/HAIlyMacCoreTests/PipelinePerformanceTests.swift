import Foundation
import XCTest
import HAIlyMacCore

final class PipelinePerformanceTests: XCTestCase {
    func testPipelinePerformance() {
        let engine = SentenceExtractionEngine()
        let text = String(repeating: "오늘 회의는 3시에 시작합니다. ", count: 10)
        let snapshot = makeSnapshot(value: text)
        let validator = ReplacementValidator()

        measure {
            guard case .success(let target) = engine.extract(
                snapshot,
                mode: .auto,
                translate: false
            ) else {
                return
            }
            _ = KoreanSentenceEnding.evaluate(text)
            _ = CorrectionPreflight.decide(text: target.text, mode: .auto)
            let replacement = target.text
            _ = validator.validate(
                original: target,
                at: snapshot,
                now: snapshot,
                replacement: replacement
            )
            _ = CaretMath.shift(
                snapshot.selection,
                replacing: target.replaceRange,
                newLength: replacement.utf16.count
            )
        }
    }
}
