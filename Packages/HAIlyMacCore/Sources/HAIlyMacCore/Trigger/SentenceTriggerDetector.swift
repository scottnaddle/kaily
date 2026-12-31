import Foundation

public struct ModifierSet: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let command = ModifierSet(rawValue: 1 << 0)
    public static let control = ModifierSet(rawValue: 1 << 1)
    public static let option = ModifierSet(rawValue: 1 << 2)
    public static let shift = ModifierSet(rawValue: 1 << 3)

    public static let cmd = command
    public static let ctrl = control
    public static let opt = option

    public static let blocked: ModifierSet = [.command, .control, .option]
}

public struct KeyEventInfo: Equatable, Sendable {
    public var keyCode: UInt16
    public var characters: String?
    public var modifiers: ModifierSet
    public var isSynthetic: Bool
    public var timestamp: TimeInterval

    public init(
        keyCode: UInt16,
        characters: String? = nil,
        modifiers: ModifierSet = [],
        isSynthetic: Bool = false,
        timestamp: TimeInterval = 0
    ) {
        self.keyCode = keyCode
        self.characters = characters
        self.modifiers = modifiers
        self.isSynthetic = isSynthetic
        self.timestamp = timestamp
    }
}

public enum TriggerKind: Equatable, Sendable {
    case punctuationSpace(Character)
    case returnKey
    case wordBoundary
    case idle
}

public struct SentenceTriggerDetector: Sendable {
    private static let punctuationCharacters: Set<Character> = [
        ".", "?", "!", "。", "？", "！"
    ]

    private static let spaceKeyCode: UInt16 = 49
    private static let returnKeyCodes: Set<UInt16> = [36, 76]
    private static let historyClearingKeyCodes: Set<UInt16> = [
        123, 124, 125, 126, 51, 117, 53
    ]
    private static let characterKeyCodes: Set<UInt16> = [
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9,
        11, 12, 13, 14, 15, 16, 17,
        18, 19, 20, 21, 22, 23, 25, 26, 28, 29,
        31, 32, 34, 35, 37, 38, 40, 45, 46
    ]

    private let debounce: TimeInterval
    private let emitWordBoundary: Bool
    private var lastPunctuation: Character?
    private var lastWasCharacter = false
    private var lastTriggerTime: TimeInterval?

    public init(debounce: TimeInterval = 0.4, emitWordBoundary: Bool = false) {
        self.debounce = max(0, debounce)
        self.emitWordBoundary = emitWordBoundary
    }

    public static func isCharacterKeyCode(_ keyCode: UInt16) -> Bool {
        characterKeyCodes.contains(keyCode)
    }

    public mutating func handle(_ event: KeyEventInfo) -> TriggerKind? {
        if event.isSynthetic {
            return nil
        }
        if !event.modifiers.isDisjoint(with: .blocked) {
            clearInputState()
            return nil
        }

        if Self.returnKeyCodes.contains(event.keyCode) {
            clearInputState()
            return fire(.returnKey, at: event.timestamp)
        }

        if event.keyCode == Self.spaceKeyCode {
            let previousPunctuation = lastPunctuation
            let previousWasCharacter = lastWasCharacter
            clearInputState()
            if let previousPunctuation,
               Self.punctuationCharacters.contains(previousPunctuation) {
                return fire(.punctuationSpace(previousPunctuation), at: event.timestamp)
            }
            guard emitWordBoundary, previousWasCharacter else {
                return nil
            }
            return fire(.wordBoundary, at: event.timestamp)
        }

        if Self.historyClearingKeyCodes.contains(event.keyCode) {
            clearInputState()
            return nil
        }

        lastPunctuation = Self.punctuation(for: event)
        lastWasCharacter = lastPunctuation == nil
            && Self.characterKeyCodes.contains(event.keyCode)
        return nil
    }

    private mutating func clearInputState() {
        lastPunctuation = nil
        lastWasCharacter = false
    }

    private mutating func fire(_ kind: TriggerKind, at timestamp: TimeInterval) -> TriggerKind? {
        if let lastTriggerTime, timestamp - lastTriggerTime + 1e-9 < debounce {
            return nil
        }
        lastTriggerTime = timestamp
        return kind
    }

    private static func punctuation(for event: KeyEventInfo) -> Character? {
        if let characters = event.characters,
           characters.count == 1,
           let character = characters.first,
           punctuationCharacters.contains(character) {
            return character
        }

        let shifted = event.modifiers.contains(.shift)
        let fallback: Character?
        switch event.keyCode {
        case 47:
            fallback = shifted ? ">" : "."
        case 44:
            fallback = shifted ? "?" : "/"
        case 18:
            fallback = shifted ? "!" : "1"
        default:
            fallback = nil
        }
        guard let fallback, punctuationCharacters.contains(fallback) else {
            return nil
        }
        return fallback
    }
}
