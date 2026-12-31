import Foundation

public struct AIEditorPreferences: Equatable, Sendable {
    public var rememberLastAIEditorConfig: Bool
    public var lastTab: AIEditorTab
    public var lastStyle: StylePreset
    public var lastLanguage: TranslationLanguage
    public var lastEmojify: Bool

    public init(
        rememberLastAIEditorConfig: Bool = true,
        lastTab: AIEditorTab = .correct,
        lastStyle: StylePreset = .business,
        lastLanguage: TranslationLanguage = .english,
        lastEmojify: Bool = false
    ) {
        self.rememberLastAIEditorConfig = rememberLastAIEditorConfig
        self.lastTab = lastTab
        self.lastStyle = lastStyle
        self.lastLanguage = lastLanguage
        self.lastEmojify = lastEmojify
    }
}

public final class AIEditorPreferencesStore: @unchecked Sendable {
    public static let rememberKey = "aiEditor.rememberLastConfig"
    public static let lastTabKey = "aiEditor.lastTab"
    public static let lastStyleKey = "aiEditor.lastStyle"
    public static let lastLanguageKey = "aiEditor.lastLanguage"
    public static let lastEmojifyKey = "aiEditor.lastEmojify"

    private static var defaultValues: [String: Any] {
        [
            rememberKey: true,
            lastTabKey: AIEditorTab.correct.rawValue,
            lastStyleKey: StylePreset.business.rawValue,
            lastLanguageKey: TranslationLanguage.english.rawValue,
            lastEmojifyKey: false
        ]
    }

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init() {
        let defaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard
        self.defaults = defaults
        defaults.register(defaults: Self.defaultValues)
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        defaults.register(defaults: Self.defaultValues)
    }

    public convenience init(userDefaults: UserDefaults) {
        self.init(defaults: userDefaults)
    }

    public init(suiteName: String) {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        self.defaults = defaults
        defaults.register(defaults: Self.defaultValues)
    }

    public func load() -> AIEditorPreferences {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked()
    }

    public func initialConfig() -> AIEditorPreferences {
        lock.lock()
        defer { lock.unlock() }
        let stored = loadLocked()
        guard stored.rememberLastAIEditorConfig else {
            return AIEditorPreferences(
                rememberLastAIEditorConfig: stored.rememberLastAIEditorConfig
            )
        }
        return stored
    }

    public func record(
        tab: AIEditorTab,
        style: StylePreset,
        language: TranslationLanguage,
        emojify: Bool
    ) {
        lock.lock()
        defer { lock.unlock() }
        let remember = defaults.bool(forKey: Self.rememberKey)
        guard remember else { return }
        defaults.set(tab.rawValue, forKey: Self.lastTabKey)
        defaults.set(style.rawValue, forKey: Self.lastStyleKey)
        defaults.set(language.rawValue, forKey: Self.lastLanguageKey)
        defaults.set(emojify, forKey: Self.lastEmojifyKey)
    }

    public func setRememberLastAIEditorConfig(_ remember: Bool) {
        lock.lock()
        defer { lock.unlock() }
        defaults.set(remember, forKey: Self.rememberKey)
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Self.rememberKey)
        defaults.removeObject(forKey: Self.lastTabKey)
        defaults.removeObject(forKey: Self.lastStyleKey)
        defaults.removeObject(forKey: Self.lastLanguageKey)
        defaults.removeObject(forKey: Self.lastEmojifyKey)
    }

    private func loadLocked() -> AIEditorPreferences {
        let remember = defaults.bool(forKey: Self.rememberKey)
        let tab = defaults.string(forKey: Self.lastTabKey)
            .flatMap(AIEditorTab.init(rawValue:)) ?? .correct
        let style = defaults.string(forKey: Self.lastStyleKey)
            .flatMap(StylePreset.init(rawValue:)) ?? .business
        let language = defaults.string(forKey: Self.lastLanguageKey)
            .flatMap(TranslationLanguage.init(rawValue:)) ?? .english
        let emojify = defaults.bool(forKey: Self.lastEmojifyKey)
        return AIEditorPreferences(
            rememberLastAIEditorConfig: remember,
            lastTab: tab,
            lastStyle: style,
            lastLanguage: language,
            lastEmojify: emojify
        )
    }
}
