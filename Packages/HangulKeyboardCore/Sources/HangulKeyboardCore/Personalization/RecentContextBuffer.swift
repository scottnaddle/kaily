import Foundation

public final class RecentContextBuffer: @unchecked Sendable {
    public static let storageKey = "personalization.recentContext"
    private static let maxSentences = 3
    private static let maxCharacters = 240

    private struct Entry: Codable, Equatable {
        let text: String
        let time: Date
        let scope: String
    }

    private let defaults: UserDefaults
    private let ttl: TimeInterval
    private let now: @Sendable () -> Date
    private let lock = NSLock()

    public init(
        defaults: UserDefaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard,
        ttl: TimeInterval = 900,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.defaults = defaults
        self.ttl = ttl
        self.now = now
    }

    public func record(_ sentence: String, scope: String?) {
        guard let scope, !scope.isEmpty else { return }
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let text = Self.cappedText(trimmed)
        guard !text.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }

        var entries = liveEntriesLocked().0
        var scoped = entries.filter { $0.scope == scope }

        if let last = scoped.last, last.text == text {
            scoped[scoped.count - 1] = Entry(text: text, time: now(), scope: scope)
        } else {
            scoped.append(Entry(text: text, time: now(), scope: scope))
        }

        scoped = Self.prunedScopedEntries(scoped)
        let otherEntries = entries.filter { $0.scope != scope }
        entries = otherEntries + scoped
        saveEntriesLocked(Self.boundedScopes(entries, keeping: scope))
    }

    public func recentSentences(scope: String?, excluding current: String?) -> [String] {
        guard let scope, !scope.isEmpty else { return [] }

        lock.lock()
        defer { lock.unlock() }

        let (entries, pruned) = liveEntriesLocked()
        if pruned {
            saveEntriesLocked(entries)
        }

        let currentTrimmed = current?.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentCapped = currentTrimmed.map { Self.cappedText($0) }
        var texts = entries
            .filter { $0.scope == scope }
            .map(\.text)
            .filter { text in
                guard let currentTrimmed, !currentTrimmed.isEmpty else { return true }
                if text == currentTrimmed { return false }
                if let currentCapped, text == currentCapped { return false }
                return true
            }

        if texts.count > Self.maxSentences {
            texts = Array(texts.suffix(Self.maxSentences))
        }
        while texts.count > 1 && texts.reduce(0, { $0 + $1.count }) > Self.maxCharacters {
            texts.removeFirst()
        }
        if let last = texts.last, last.count > Self.maxCharacters {
            texts[texts.count - 1] = String(last.suffix(Self.maxCharacters))
        }
        return texts
    }

    public func replaceRecordedSentence(_ oldText: String, with newText: String, scope: String?) {
        guard let scope, !scope.isEmpty else { return }
        let oldTrimmed = oldText.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldCapped = Self.cappedText(oldTrimmed)
        let newTrimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newTrimmed.isEmpty else { return }
        let replacement = Self.cappedText(newTrimmed)

        lock.lock()
        defer { lock.unlock() }

        var entries = liveEntriesLocked().0
        var scoped = entries.filter { $0.scope == scope }
        var replaced = false

        for index in scoped.indices {
            let existingText = scoped[index].text
            guard existingText == oldTrimmed || existingText == oldCapped else {
                continue
            }
            scoped[index] = Entry(
                text: replacement,
                time: scoped[index].time,
                scope: scope
            )
            replaced = true
        }

        if !replaced {
            if scoped.last?.text != replacement {
                scoped.append(Entry(text: replacement, time: now(), scope: scope))
            }
        }

        var deduped: [Entry] = []
        for entry in scoped {
            if deduped.last?.text == entry.text {
                deduped[deduped.count - 1] = entry
            } else {
                deduped.append(entry)
            }
        }
        scoped = Self.prunedScopedEntries(deduped)

        entries = entries.filter { $0.scope != scope } + scoped
        saveEntriesLocked(entries)
    }

    /// Drops entries past the TTL from storage.
    public func pruneExpired() {
        lock.lock()
        defer { lock.unlock() }
        let (entries, pruned) = liveEntriesLocked()
        if pruned {
            saveEntriesLocked(entries)
        }
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Self.storageKey)
    }

    private static let maxScopes = 3

    /// Keeps storage small: at most maxScopes documents, preferring the current scope.
    private static func boundedScopes(_ entries: [Entry], keeping scope: String) -> [Entry] {
        var scopes: [String] = []
        for entry in entries where !scopes.contains(entry.scope) {
            scopes.append(entry.scope)
        }
        guard scopes.count > maxScopes else { return entries }
        let ranked = scopes.sorted { lhs, rhs in
            if lhs == scope { return true }
            if rhs == scope { return false }
            let lt = entries.filter { $0.scope == lhs }.map(\.time).max() ?? .distantPast
            let rt = entries.filter { $0.scope == rhs }.map(\.time).max() ?? .distantPast
            return lt > rt
        }
        let kept = Set(ranked.prefix(maxScopes))
        return entries.filter { kept.contains($0.scope) }
    }

    private static func cappedText(_ text: String) -> String {
        if text.count > maxCharacters {
            return String(text.suffix(maxCharacters))
        }
        return text
    }

    private static func prunedScopedEntries(_ entries: [Entry]) -> [Entry] {
        var result = entries
        while result.count > maxSentences {
            result.removeFirst()
        }
        while result.count > 1 && result.reduce(0, { $0 + $1.text.count }) > maxCharacters {
            result.removeFirst()
        }
        if let last = result.last, last.text.count > maxCharacters {
            result[result.count - 1] = Entry(
                text: String(last.text.suffix(maxCharacters)),
                time: last.time,
                scope: last.scope
            )
        }
        return result
    }

    private func liveEntriesLocked() -> ([Entry], Bool) {
        let loaded = loadEntriesLocked()
        let current = now()
        let live = loaded.filter { current.timeIntervalSince($0.time) <= ttl }
        return (live, live.count != loaded.count)
    }

    private func loadEntriesLocked() -> [Entry] {
        guard let data = defaults.data(forKey: Self.storageKey),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else {
            return []
        }
        return entries
    }

    private func saveEntriesLocked(_ entries: [Entry]) {
        if entries.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
            return
        }
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

public enum PreviousSentenceExtractor {
    public static func precedingSentences(
        in contextBefore: String,
        currentBody: String,
        currentTrailing: String
    ) -> [String] {
        guard !contextBefore.isEmpty else { return [] }

        var prefix = contextBefore
        let suffix = currentBody + currentTrailing
        if !suffix.isEmpty, prefix.hasSuffix(suffix) {
            prefix.removeLast(suffix.count)
        } else if !currentBody.isEmpty, prefix.hasSuffix(currentBody) {
            prefix.removeLast(currentBody.count)
        } else {
            // Could not locate the current sentence; avoid echoing it as context.
            return []
        }

        let sentences = extractSentences(from: prefix)
        var recent = Array(sentences.suffix(3))
        while recent.count > 1 && recent.reduce(0, { $0 + $1.count }) > CorrectionPromptBuilder.maxContextCharacters {
            recent.removeFirst()
        }
        if let last = recent.last, last.count > CorrectionPromptBuilder.maxContextCharacters {
            recent[recent.count - 1] = String(last.suffix(CorrectionPromptBuilder.maxContextCharacters))
        }
        return recent
    }

    static func extractSentences(from text: String) -> [String] {
        var sentences: [String] = []
        var current = ""

        func flush() {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            current = ""
            guard !trimmed.isEmpty else { return }
            let hasMeaningfulCharacter = trimmed.contains { $0.isLetter || $0.isNumber }
            if !hasMeaningfulCharacter {
                if !sentences.isEmpty {
                    sentences[sentences.count - 1] += trimmed
                }
                return
            }
            sentences.append(trimmed)
        }

        for character in text {
            if character == "\n" || character == "\r" {
                flush()
            } else if character == "." || character == "?" || character == "!" || character == "。" {
                current.append(character)
                flush()
            } else {
                current.append(character)
            }
        }
        flush()

        return sentences
            .map(CorrectionPromptBuilder.sanitizeContextText)
            .filter { !$0.isEmpty }
    }
}
