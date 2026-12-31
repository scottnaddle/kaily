import Foundation

public struct SentenceExtractor: Sendable {
    public let minimumLength: Int
    public let maxLength: Int

    public init(minimumLength: Int = 2, maxLength: Int = 300) {
        self.minimumLength = max(0, minimumLength)
        self.maxLength = max(1, maxLength)
    }

    public func extract(from before: String?, maxLength: Int? = nil) -> ExtractedSentence? {
        guard let before, !before.isEmpty else { return nil }

        let characters = Array(before)
        var trailingStart = characters.count
        while trailingStart > 0, characters[trailingStart - 1].isWhitespace {
            trailingStart -= 1
        }
        guard trailingStart > 0 else { return nil }

        let trailingWhitespace = String(characters[trailingStart...])
        let core = Array(characters[..<trailingStart])
        let coreEnd = core.count

        let paragraphStart = Self.paragraphStart(in: core, coreEnd: coreEnd)
        let effectiveMaxLength = max(1, maxLength ?? self.maxLength)

        var start = paragraphStart
        if coreEnd - paragraphStart > effectiveMaxLength {
            let starts = Self.sentenceStarts(in: core, paragraphStart: paragraphStart, coreEnd: coreEnd)
            if let candidate = starts.first(where: {
                $0 > paragraphStart && coreEnd - $0 <= effectiveMaxLength
            }) {
                start = candidate
            } else if let last = starts.last, last > paragraphStart {
                start = last
            }
        }

        var leadingEnd = start
        while leadingEnd < coreEnd, core[leadingEnd] == " " || core[leadingEnd] == "\t" {
            leadingEnd += 1
        }

        let leadingWhitespace = String(core[start..<leadingEnd])
        let body = String(core[leadingEnd..<coreEnd])

        guard !body.isEmpty else { return nil }
        guard body.count >= minimumLength else { return nil }
        guard Self.containsMeaningfulCharacter(body) else { return nil }

        return ExtractedSentence(
            leadingWhitespace: leadingWhitespace,
            body: body,
            trailingWhitespace: trailingWhitespace
        )
    }

    /// Extracts only the last completed sentence so previously translated
    /// sentences are never sent back through the translator.
    public func extractLastCompletedSentence(from before: String?) -> ExtractedLastSentence? {
        guard let before, !before.isEmpty else { return nil }

        let characters = Array(before)
        var contentEnd = characters.count
        while contentEnd > 0, characters[contentEnd - 1].isWhitespace {
            contentEnd -= 1
        }
        guard contentEnd > 0 else { return nil }

        let documentTrailing = Array(characters[contentEnd...])
        let endedByNewline = documentTrailing.contains(where: \.isNewline)
        let core = Array(characters[..<contentEnd])

        let sentenceEnd: Int
        if Self.isTerminator(core[core.count - 1]) {
            sentenceEnd = core.count
        } else if endedByNewline {
            sentenceEnd = core.count
        } else if let terminatorIndex = Self.lastTerminatorIndex(in: core) {
            var runEnd = terminatorIndex + 1
            while runEnd < core.count, Self.isTerminator(core[runEnd]) {
                runEnd += 1
            }
            sentenceEnd = runEnd
        } else {
            return nil
        }

        var sentenceStart = 0
        var index = sentenceEnd - 1
        while index >= 0, Self.isTerminator(core[index]) {
            index -= 1
        }
        while index >= 0 {
            if core[index].isNewline {
                sentenceStart = index + 1
                break
            }
            if Self.isTerminator(core[index]) {
                var after = index + 1
                while after < sentenceEnd, Self.isTerminator(core[after]) {
                    after += 1
                }
                sentenceStart = after
                break
            }
            index -= 1
        }

        var leadingEnd = sentenceStart
        while leadingEnd < sentenceEnd, core[leadingEnd] == " " || core[leadingEnd] == "\t" {
            leadingEnd += 1
        }

        let body = String(core[leadingEnd..<sentenceEnd])
        guard !body.isEmpty else { return nil }
        guard body.count >= minimumLength else { return nil }
        guard Self.containsMeaningfulCharacter(body) else { return nil }

        var immediateEnd = sentenceEnd
        while immediateEnd < characters.count,
              characters[immediateEnd] == " " || characters[immediateEnd] == "\t" {
            immediateEnd += 1
        }

        return ExtractedLastSentence(
            prefix: String(characters[..<leadingEnd]),
            leadingWhitespace: String(core[sentenceStart..<leadingEnd]),
            body: body,
            immediateTrailingWhitespace: String(characters[sentenceEnd..<immediateEnd]),
            suffixAfterBody: String(characters[sentenceEnd...])
        )
    }

    private static func lastTerminatorIndex(in core: [Character]) -> Int? {
        var index = core.count - 1
        while index >= 0 {
            if isTerminator(core[index]) {
                return index
            }
            index -= 1
        }
        return nil
    }

    private static func paragraphStart(in core: [Character], coreEnd: Int) -> Int {
        var index = coreEnd - 1
        while index >= 0 {
            if core[index].isNewline {
                return index + 1
            }
            index -= 1
        }
        return 0
    }

    private static func sentenceStarts(
        in core: [Character],
        paragraphStart: Int,
        coreEnd: Int
    ) -> [Int] {
        var starts: [Int] = [paragraphStart]
        var index = paragraphStart
        while index < coreEnd {
            guard isTerminator(core[index]) else {
                index += 1
                continue
            }
            while index < coreEnd, isTerminator(core[index]) {
                index += 1
            }
            while index < coreEnd, core[index] == " " || core[index] == "\t" {
                index += 1
            }
            if index < coreEnd {
                starts.append(index)
            }
        }
        return starts
    }

    private static func isTerminator(_ character: Character) -> Bool {
        character == "." || character == "?" || character == "!" || character == "。"
    }

    private static func containsMeaningfulCharacter(_ body: String) -> Bool {
        body.unicodeScalars.contains { scalar in
            CharacterSet.letters.contains(scalar)
                || CharacterSet.decimalDigits.contains(scalar)
        }
    }
}
