import Foundation
import XCTest
import HangulKeyboardCore
import HAIlyMacCore

final class CorrectionCacheTests: XCTestCase {
    private func key(
        provider: CorrectionProvider = .gemini,
        model: String = "model",
        mode: String = "correct",
        targetLanguage: String? = nil,
        text: String = "안녕하세요."
    ) -> CorrectionCacheKey {
        CorrectionCacheKey(
            provider: provider,
            model: model,
            mode: mode,
            targetLanguage: targetLanguage,
            text: text
        )
    }

    func testHitAndMiss() {
        let cache = CorrectionCache()
        let itemKey = key()
        XCTAssertNil(cache.get(itemKey))
        cache.set("안녕하세요!", for: itemKey)
        XCTAssertEqual(cache.get(itemKey), "안녕하세요!")
    }

    func testLRUEvictionOrder() {
        let cache = CorrectionCache(capacity: 2)
        let first = key(text: "첫 번째")
        let second = key(text: "두 번째")
        let third = key(text: "세 번째")

        cache.set("1", for: first)
        cache.set("2", for: second)
        XCTAssertEqual(cache.get(first), "1")
        cache.set("3", for: third)

        XCTAssertEqual(cache.get(first), "1")
        XCTAssertNil(cache.get(second))
        XCTAssertEqual(cache.get(third), "3")
    }

    func testTTLExpirationUsesInjectedClock() {
        let clock = MutableClock()
        let cache = CorrectionCache(
            ttl: 600,
            clock: { clock.now }
        )
        let itemKey = key()
        cache.set("결과", for: itemKey)
        clock.advance(599)
        XCTAssertEqual(cache.get(itemKey), "결과")
        clock.advance(2)
        XCTAssertNil(cache.get(itemKey))
    }

    func testDifferentProviderOrModelMisses() {
        let cache = CorrectionCache()
        cache.set("결과", for: key(provider: .gemini, model: "a"))
        XCTAssertNil(cache.get(key(provider: .openai, model: "a")))
        XCTAssertNil(cache.get(key(provider: .gemini, model: "b")))
    }

    func testRemoveAllClearsEntries() {
        let cache = CorrectionCache()
        let itemKey = key()
        cache.set("결과", for: itemKey)
        cache.removeAll()
        XCTAssertNil(cache.get(itemKey))
    }
}
