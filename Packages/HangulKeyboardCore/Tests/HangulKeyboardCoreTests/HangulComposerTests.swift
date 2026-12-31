import Dispatch
import HangulKeyboardCore
import XCTest

final class HangulComposerTests: XCTestCase {
    private func apply(_ delta: ComposerDelta, to buffer: inout String) {
        if delta.deleteCount > 0 {
            buffer = String(buffer.dropLast(delta.deleteCount))
        }
        buffer.append(delta.insertText)
    }

    private func type(_ keys: String, into composer: HangulComposer, buffer: inout String) {
        for key in keys {
            apply(composer.process(key), to: &buffer)
        }
    }

    func testGanada() {
        let composer = HangulComposer()
        var buffer = ""
        type("rkskek", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "가나다")
    }

    func testAnnyeonghaseyo() {
        let composer = HangulComposer()
        var buffer = ""
        type("dkssudgktpdy", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "안녕하세요")
    }

    func testDoubleConsonant() {
        let composer = HangulComposer()
        var buffer = ""
        type("Rk", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "까")
        XCTAssertEqual(composer.preedit, "까")
    }

    func testDoubleVowel() {
        let composer = HangulComposer()
        var buffer = ""
        type("dO", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "얘")
    }

    func testCompoundVowelWa() {
        let composer = HangulComposer()
        var buffer = ""
        type("rhk", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "과")
    }

    func testFinalConsonantMovesToNextSyllable() {
        let composer = HangulComposer()
        var buffer = ""
        type("ekfr", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "닭")
        type("k", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "달가")
    }

    func testCompoundFinalConsonantGS() {
        let composer = HangulComposer()
        var buffer = ""
        type("rkrt", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "갃")
    }

    func testCompoundFinalConsonantBS() {
        let composer = HangulComposer()
        var buffer = ""
        type("rkqt", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "값")
    }

    func testFineGrainedBackspace() {
        let composer = HangulComposer()
        var buffer = ""
        type("rks", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "간")
        XCTAssertEqual(composer.preedit, "간")

        let first = composer.backspace()
        XCTAssertNotNil(first)
        if let first {
            apply(first, to: &buffer)
        }
        XCTAssertEqual(composer.preedit, "가")
        XCTAssertEqual(buffer, "가")

        let second = composer.backspace()
        XCTAssertNotNil(second)
        if let second {
            apply(second, to: &buffer)
        }
        XCTAssertEqual(composer.preedit, "ㄱ")
        XCTAssertEqual(buffer, "ㄱ")

        let third = composer.backspace()
        XCTAssertNotNil(third)
        if let third {
            apply(third, to: &buffer)
        }
        XCTAssertEqual(composer.preedit, "")
        XCTAssertEqual(buffer, "")

        XCTAssertNil(composer.backspace())
    }

    func testComposerDeltaOnMockBuffer() {
        let composer = HangulComposer()
        var buffer = ""

        let first = composer.process("r")
        XCTAssertEqual(first, ComposerDelta(deleteCount: 0, insertText: "ㄱ"))
        apply(first, to: &buffer)
        XCTAssertEqual(buffer, "ㄱ")

        let second = composer.process("k")
        XCTAssertEqual(second, ComposerDelta(deleteCount: 1, insertText: "가"))
        apply(second, to: &buffer)
        XCTAssertEqual(buffer, "가")

        let third = composer.process("s")
        XCTAssertEqual(third, ComposerDelta(deleteCount: 1, insertText: "간"))
        apply(third, to: &buffer)
        XCTAssertEqual(buffer, "간")

        let fourth = composer.process("k")
        apply(fourth, to: &buffer)
        XCTAssertEqual(buffer, "가나")
    }

    func testFlushAndReset() {
        let composer = HangulComposer()
        var buffer = ""
        type("rkskek", into: composer, buffer: &buffer)
        XCTAssertEqual(buffer, "가나다")
        XCTAssertFalse(composer.preedit.isEmpty)

        let flushed = composer.flush()
        apply(flushed, to: &buffer)
        XCTAssertEqual(buffer, "가나다")
        XCTAssertEqual(composer.preedit, "")
        XCTAssertEqual(composer.flush(), .empty)
        XCTAssertNil(composer.backspace())

        var secondBuffer = ""
        type("rk", into: composer, buffer: &secondBuffer)
        XCTAssertEqual(composer.preedit, "가")
        composer.reset()
        XCTAssertEqual(composer.preedit, "")
        XCTAssertNil(composer.backspace())

        var thirdBuffer = ""
        type("rk", into: composer, buffer: &thirdBuffer)
        XCTAssertEqual(thirdBuffer, "가")
    }

    func testConcurrentProcessCalls() {
        let composer = HangulComposer()
        DispatchQueue.concurrentPerform(iterations: 200) { _ in
            _ = composer.process("r")
        }
        XCTAssertFalse(composer.preedit.isEmpty)
        composer.reset()
        XCTAssertTrue(composer.preedit.isEmpty)
    }
}
