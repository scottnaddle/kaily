import Foundation

public enum ProtectedWordSource: String, Codable, Sendable {
    case learned
    case manual
}

public struct ProtectedWord: Equatable, Codable, Sendable {
    public let text: String
    public let source: ProtectedWordSource
    public let addedAt: Date

    public init(text: String, source: ProtectedWordSource, addedAt: Date) {
        self.text = text
        self.source = source
        self.addedAt = addedAt
    }
}

public struct PersonalizationProfile: Equatable, Sendable {
    public var enabled: Bool
    public var tone: TonePreference
    public var words: [ProtectedWord]

    public static let `default` = PersonalizationProfile()

    public init(
        enabled: Bool = true,
        tone: TonePreference = .auto,
        words: [ProtectedWord] = []
    ) {
        self.enabled = enabled
        self.tone = tone
        self.words = words
    }
}

public final class PersonalizationStore: @unchecked Sendable {
    public static let profileKey = "personalization.profile"
    public static let maxWords = 40
    public static let maxWordLength = 30

    private struct StoredProfile: Codable {
        var enabled: Bool
        var tone: TonePreference
        var words: [ProtectedWord]

        enum CodingKeys: String, CodingKey {
            case enabled
            case tone
            case words
        }

        init(enabled: Bool, tone: TonePreference, words: [ProtectedWord]) {
            self.enabled = enabled
            self.tone = tone
            self.words = words
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
            if let decodedTone = try container.decodeIfPresent(
                TonePreference.self,
                forKey: .tone
            ) {
                tone = decodedTone
            } else {
                tone = .auto
            }
            if let decodedWords = try container.decodeIfPresent(
                [ProtectedWord].self,
                forKey: .words
            ) {
                words = decodedWords
            } else {
                words = []
            }
        }
    }

    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let lock = NSLock()

    public init(
        defaults: UserDefaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.defaults = defaults
        self.now = now
    }

    var storageDefaults: UserDefaults {
        defaults
    }

    public func load() -> PersonalizationProfile {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked()
    }

    public func setEnabled(_ enabled: Bool) {
        lock.lock()
        var profile = loadLocked()
        profile.enabled = enabled
        saveLocked(profile)
        lock.unlock()
        if !enabled {
            // Do not keep typed sentences around while memory is turned off.
            RecentContextBuffer(defaults: defaults).clear()
        }
    }

    public func setTone(_ tone: TonePreference) {
        lock.lock()
        defer { lock.unlock() }
        var profile = loadLocked()
        profile.tone = tone
        saveLocked(profile)
    }

    @discardableResult
    public func addManualWord(_ raw: String) -> Bool {
        guard let word = Self.normalizedWord(raw) else { return false }

        lock.lock()
        defer { lock.unlock() }

        var profile = loadLocked()
        let key = word.lowercased()
        if profile.words.contains(where: { $0.text.lowercased() == key }) {
            return false
        }
        guard insertWord(
            ProtectedWord(text: word, source: .manual, addedAt: now()),
            into: &profile.words
        ) else {
            return false
        }
        saveLocked(profile)
        return true
    }

    public func removeWord(_ word: String) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = Self.normalizedWord(trimmed) ?? trimmed
        let key = normalized.lowercased()

        lock.lock()
        defer { lock.unlock() }

        var profile = loadLocked()
        let originalCount = profile.words.count
        profile.words.removeAll { $0.text.lowercased() == key }
        if profile.words.count != originalCount {
            saveLocked(profile)
        }
    }

    public func removeWord(_ word: ProtectedWord) {
        removeWord(word.text)
    }

    @discardableResult
    public func learnFromUndo(original: String, corrected: String) -> [String] {
        let candidates = UndoLearning.learnedWords(original: original, corrected: corrected)
        guard !candidates.isEmpty else { return [] }

        lock.lock()
        defer { lock.unlock() }

        var profile = loadLocked()
        var added: [String] = []
        for candidate in candidates {
            guard let word = Self.normalizedWord(candidate) else { continue }
            let key = word.lowercased()
            if profile.words.contains(where: { $0.text.lowercased() == key }) {
                continue
            }
            let inserted = insertWord(
                ProtectedWord(text: word, source: .learned, addedAt: now()),
                into: &profile.words
            )
            if inserted {
                added.append(word)
            }
        }
        if !added.isEmpty {
            saveLocked(profile)
        }
        return added
    }

    public func reset() {
        lock.lock()
        var profile = loadLocked()
        profile.words = []
        saveLocked(profile)
        lock.unlock()

        RecentContextBuffer(defaults: defaults).clear()
    }

    public static func normalizedWord(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let trimSet = CharacterSet.punctuationCharacters
            .union(CharacterSet(charactersIn: "\u{201C}\u{201D}\u{2018}\u{2019}「」『』"))

        while let first = text.unicodeScalars.first, trimSet.contains(first) {
            text.removeFirst()
        }
        while let last = text.unicodeScalars.last, trimSet.contains(last) {
            text.removeLast()
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else { return nil }
        guard text.count >= 2, text.count <= maxWordLength else { return nil }
        guard !text.contains(where: { $0.isNewline || $0.isWhitespace }) else { return nil }
        guard text.contains(where: { $0.isLetter }) else { return nil }
        guard !text.unicodeScalars.allSatisfy({ isJamo($0) }) else { return nil }

        let looksLikeNumber = text.contains(where: { $0.isNumber })
            && text.allSatisfy { $0.isNumber || $0.isPunctuation || $0.isSymbol || $0.isWhitespace }
        guard !looksLikeNumber else { return nil }

        return text
    }

    private static func isJamo(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (0x3131...0x318E).contains(value) || (0x1100...0x11FF).contains(value)
    }

    private func loadLocked() -> PersonalizationProfile {
        guard let data = defaults.data(forKey: Self.profileKey),
              let stored = try? JSONDecoder().decode(StoredProfile.self, from: data) else {
            return PersonalizationProfile()
        }
        return PersonalizationProfile(
            enabled: stored.enabled,
            tone: stored.tone,
            words: Self.sanitizedLoadedWords(stored.words)
        )
    }

    private static func sanitizedLoadedWords(_ words: [ProtectedWord]) -> [ProtectedWord] {
        var seen = Set<String>()
        var result: [ProtectedWord] = []
        for word in words {
            guard let normalized = normalizedWord(word.text) else { continue }
            let key = normalized.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(
                ProtectedWord(text: normalized, source: word.source, addedAt: word.addedAt)
            )
            if result.count >= maxWords {
                break
            }
        }
        return result
    }

    private func saveLocked(_ profile: PersonalizationProfile) {
        let stored = StoredProfile(
            enabled: profile.enabled,
            tone: profile.tone,
            words: profile.words
        )
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Self.profileKey)
        }
    }

    /// Inserts at the front (most recent first). Returns false if the word was dropped
    /// because the list is full of manual words and the new word is only learned.
    @discardableResult
    private func insertWord(_ word: ProtectedWord, into words: inout [ProtectedWord]) -> Bool {
        if words.count >= Self.maxWords {
            if let learnedIndex = words.lastIndex(where: { $0.source == .learned }) {
                words.remove(at: learnedIndex)
            } else {
                // Full of manual words: never silently drop one the user added.
                return false
            }
        }
        words.insert(word, at: 0)
        return true
    }
}

public enum UndoLearning {
    public static func learnedWords(original: String, corrected: String) -> [String] {
        // Spacing-only changes carry no vocabulary preference; learning their tokens
        // would protect common particles and endings.
        let compactOriginal = original.filter { !$0.isWhitespace }
        let compactCorrected = corrected.filter { !$0.isWhitespace }
        if compactOriginal == compactCorrected {
            return []
        }
        let originalTokens = original
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        let correctedTokens = corrected
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !originalTokens.isEmpty else { return [] }

        let originalNormalized = originalTokens.map(looseNormalize)
        let correctedNormalized = correctedTokens.map(looseNormalize)
        let matchedOriginalIndices: Set<Int>
        if originalNormalized.count == correctedNormalized.count {
            var matched = Set<Int>()
            for index in originalNormalized.indices {
                if originalNormalized[index] == correctedNormalized[index] {
                    matched.insert(index)
                }
            }
            matchedOriginalIndices = matched
        } else {
            matchedOriginalIndices = lcsMatchedIndices(
                original: originalNormalized,
                corrected: correctedNormalized
            )
        }

        var results: [String] = []
        var seen = Set<String>()
        for index in originalTokens.indices where !matchedOriginalIndices.contains(index) {
            guard let word = PersonalizationStore.normalizedWord(originalTokens[index]) else {
                continue
            }
            // Token only moved across a space (spacing fix): not a vocabulary preference.
            let compactWord = word.filter { !$0.isWhitespace }.lowercased()
            if !compactWord.isEmpty, compactCorrected.lowercased().contains(compactWord) {
                continue
            }
            let key = word.lowercased()
            if seen.insert(key).inserted {
                results.append(word)
            }
        }
        return results
    }

    private static func looseNormalize(_ token: String) -> String {
        var text = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimSet = CharacterSet.punctuationCharacters
            .union(CharacterSet(charactersIn: "\u{201C}\u{201D}\u{2018}\u{2019}「」『』"))
        while let first = text.unicodeScalars.first, trimSet.contains(first) {
            text.removeFirst()
        }
        while let last = text.unicodeScalars.last, trimSet.contains(last) {
            text.removeLast()
        }
        return text.lowercased()
    }

    private static func lcsMatchedIndices(original: [String], corrected: [String]) -> Set<Int> {
        let n = original.count
        let m = corrected.count
        guard n > 0, m > 0 else { return [] }

        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                if original[i] == corrected[j] {
                    dp[i][j] = dp[i + 1][j + 1] + 1
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }

        var matched = Set<Int>()
        var i = 0
        var j = 0
        while i < n && j < m {
            if original[i] == corrected[j] {
                matched.insert(i)
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return matched
    }
}
