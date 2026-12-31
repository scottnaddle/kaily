import Foundation
import HangulKeyboardCore

public enum ExtractionMode: Equatable, Sendable {
    case auto
    case manual
}

public enum ExtractionSkip: Error, Equatable, Sendable {
    case composing
    case emptyOrTrivial
    case invalidCaret
    case noSentence
    case alreadyTargetLanguage
}

public struct ExtractionTarget: Equatable, Sendable {
    public let text: String
    public let replaceRange: UTF16Range
    public let caret: Int
    public let isSelection: Bool

    public init(
        text: String,
        replaceRange: UTF16Range,
        caret: Int,
        isSelection: Bool
    ) {
        self.text = text
        self.replaceRange = replaceRange
        self.caret = caret
        self.isSelection = isSelection
    }
}

public struct SentenceExtractionEngine: Sendable {
    public let extractor: SentenceExtractor

    public init(extractor: SentenceExtractor = SentenceExtractor(minimumLength: 2, maxLength: 300)) {
        self.extractor = extractor
    }

    public func extract(
        _ snapshot: FocusedTextSnapshot,
        mode: ExtractionMode,
        translate: Bool
    ) -> Result<ExtractionTarget, ExtractionSkip> {
        extract(snapshot, mode: mode, translate: translate, targetLanguage: nil)
    }

    public func extract(
        _ snapshot: FocusedTextSnapshot,
        mode: ExtractionMode,
        translate: Bool,
        targetLanguage: TranslationLanguage?,
        startBoundary: Int? = nil
    ) -> Result<ExtractionTarget, ExtractionSkip> {
        if snapshot.hasMarkedText {
            return .failure(.composing)
        }

        let total = snapshot.value.utf16.count
        let rawStart = snapshot.selection.location
        let rawEnd = rawStart + max(snapshot.selection.length, 0)
        let start = min(max(rawStart, 0), total)
        let end = min(max(rawEnd, start), total)

        guard UTF16Support.isValidBoundary(start, in: snapshot.value),
              UTF16Support.isValidBoundary(end, in: snapshot.value) else {
            return .failure(.invalidCaret)
        }

        let selection = UTF16Range(location: start, length: end - start)
        let caret = selection.end

        if UTF16Support.hasTrailingStandaloneJamo(snapshot.value, beforeUTF16Offset: caret) {
            return .failure(.composing)
        }

        if mode == .manual, selection.length > 0 {
            let selectedText = UTF16Support.slice(snapshot.value, range: selection)
            guard selectedText.utf16.count == selection.length else {
                return .failure(.noSentence)
            }
            if translate,
               let targetLanguage,
               TargetLanguageGuard.isAlreadyInTargetLanguage(selectedText, target: targetLanguage) {
                return .failure(.alreadyTargetLanguage)
            }
            return .success(
                ExtractionTarget(
                    text: selectedText,
                    replaceRange: selection,
                    caret: caret,
                    isSelection: true
                )
            )
        }

        let caretIndex = String.Index(utf16Offset: caret, in: snapshot.value)
        let before = String(snapshot.value[..<caretIndex])

        if translate {
            return extractTranslation(
                before: before,
                snapshot: snapshot,
                mode: mode,
                caret: caret,
                targetLanguage: targetLanguage
            )
        }
        return extractCorrection(
            before: before,
            snapshot: snapshot,
            mode: mode,
            caret: caret,
            startBoundary: startBoundary
        )
    }

    private func autoStartOffset(
        in before: String,
        value: String,
        caret: Int,
        startBoundary: Int?
    ) -> Int {
        let characters = Array(before)
        var offsets: [Int] = [0]
        offsets.reserveCapacity(characters.count + 1)
        for character in characters {
            offsets.append((offsets.last ?? 0) + String(character).utf16.count)
        }

        var contentEnd = characters.count
        while contentEnd > 0, characters[contentEnd - 1].isWhitespace {
            contentEnd -= 1
        }

        var sentenceStart = 0
        var index = contentEnd - 1
        while index >= 0, Self.isTerminator(characters[index]) {
            index -= 1
        }
        while index >= 0 {
            if characters[index].isNewline {
                sentenceStart = index + 1
                break
            }
            if Self.isTerminator(characters[index]) {
                var after = index + 1
                while after < contentEnd, Self.isTerminator(characters[after]) {
                    after += 1
                }
                while after < contentEnd,
                      characters[after] == " " || characters[after] == "\t" {
                    after += 1
                }
                sentenceStart = after
                break
            }
            index -= 1
        }

        let lastSentenceOffset = offsets[min(max(sentenceStart, 0), characters.count)]
        var boundaryOffset = 0
        if let startBoundary,
           startBoundary >= 0,
           startBoundary <= caret,
           UTF16Support.isValidBoundary(startBoundary, in: value) {
            boundaryOffset = startBoundary
        }
        return max(lastSentenceOffset, boundaryOffset)
    }

    private static func isTerminator(_ character: Character) -> Bool {
        character == "." || character == "?" || character == "!" || character == "。"
            || character == "？" || character == "！"
    }

    private func extractCorrection(
        before: String,
        snapshot: FocusedTextSnapshot,
        mode: ExtractionMode,
        caret: Int,
        startBoundary: Int?
    ) -> Result<ExtractionTarget, ExtractionSkip> {
        let input: String
        if mode == .auto {
            let start = autoStartOffset(
                in: before,
                value: snapshot.value,
                caret: caret,
                startBoundary: startBoundary
            )
            let units = Array(snapshot.value.utf16)
            guard start >= 0, start <= caret, caret <= units.count else {
                return .failure(.noSentence)
            }
            input = String(decoding: units[start..<caret], as: UTF16.self)
        } else {
            input = before
        }
        guard let extracted = extractor.extract(from: input) else {
            return .failure(.noSentence)
        }

        let body = extracted.body
        if mode == .auto, CorrectionSkipFilter.shouldSkip(body) {
            return .failure(.emptyOrTrivial)
        }

        let bodyEnd = caret - extracted.trailingWhitespace.utf16.count
        let bodyStart = bodyEnd - body.utf16.count
        guard bodyStart >= 0, bodyEnd <= caret else {
            return .failure(.noSentence)
        }

        let range = UTF16Range(location: bodyStart, length: body.utf16.count)
        guard UTF16Support.matches(snapshot.value, range: range, expected: body) else {
            return .failure(.noSentence)
        }

        return .success(
            ExtractionTarget(
                text: body,
                replaceRange: range,
                caret: caret,
                isSelection: false
            )
        )
    }

    private func extractTranslation(
        before: String,
        snapshot: FocusedTextSnapshot,
        mode: ExtractionMode,
        caret: Int,
        targetLanguage: TranslationLanguage?
    ) -> Result<ExtractionTarget, ExtractionSkip> {
        guard let extracted = extractor.extractLastCompletedSentence(from: before) else {
            return .failure(.noSentence)
        }

        let body = extracted.body
        if mode == .auto, CorrectionSkipFilter.shouldSkip(body) {
            return .failure(.emptyOrTrivial)
        }

        if let targetLanguage,
           TargetLanguageGuard.isAlreadyInTargetLanguage(body, target: targetLanguage) {
            return .failure(.alreadyTargetLanguage)
        }

        let bodyStart = extracted.prefix.utf16.count
        let range = UTF16Range(location: bodyStart, length: body.utf16.count)
        guard range.end <= caret,
              UTF16Support.matches(snapshot.value, range: range, expected: body) else {
            return .failure(.noSentence)
        }

        return .success(
            ExtractionTarget(
                text: body,
                replaceRange: range,
                caret: caret,
                isSelection: false
            )
        )
    }
}
