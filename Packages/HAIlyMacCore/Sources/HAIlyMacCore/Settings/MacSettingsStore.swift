import Foundation
import HangulKeyboardCore

public enum MacAssistMode: String, Codable, CaseIterable, Sendable {
    case autoCorrect
    case translate
    case off

    public var coreMode: AutoAssistMode {
        switch self {
        case .autoCorrect:
            return .correct
        case .translate:
            return .translate
        case .off:
            return .off
        }
    }
}

public struct MacSettings: Equatable, Sendable {
    public var enabled: Bool
    public var mode: MacAssistMode
    public var targetLanguage: TranslationLanguage
    public var provider: CorrectionProvider
    public var correctHotKey: HotKeySpec
    public var undoHotKey: HotKeySpec
    public var clipboardFallbackEnabled: Bool
    public var noPunctuationTriggerEnabled: Bool
    public var idleTriggerDelay: TimeInterval
    public var latencyLoggingEnabled: Bool
    public var excludedBundleIDs: Set<String>
    public var undoWindow: TimeInterval
    public var geminiModel: String
    public var openAIModel: String
    public var claudeModel: String
    public var hudPosition: HUDPositionPreference

    public static let supportedProviders: [CorrectionProvider] = [
        .gemini,
        .openai,
        .claude
    ]

    public static let `default` = MacSettings()

    public static var defaultLatencyLoggingEnabled: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    public static func normalizedIdleTriggerDelay(_ raw: Double) -> TimeInterval {
        guard raw.isFinite else { return 1.8 }
        if raw <= 0 { return 0 }
        return min(max(raw, 1.0), 5.0)
    }

    public static func normalizedProvider(_ provider: CorrectionProvider) -> CorrectionProvider {
        supportedProviders.contains(provider) ? provider : .gemini
    }

    public init(
        enabled: Bool = true,
        mode: MacAssistMode = .autoCorrect,
        targetLanguage: TranslationLanguage = .english,
        provider: CorrectionProvider = .gemini,
        correctHotKey: HotKeySpec = .defaultCorrect,
        undoHotKey: HotKeySpec = .defaultUndo,
        clipboardFallbackEnabled: Bool = false,
        excludedBundleIDs: Set<String> = [],
        undoWindow: TimeInterval = 30,
        geminiModel: String = SharedSettings.defaultGeminiModel,
        openAIModel: String = SharedSettings.defaultOpenAIModel,
        claudeModel: String = SharedSettings.defaultClaudeModel,
        noPunctuationTriggerEnabled: Bool = true,
        idleTriggerDelay: TimeInterval = 1.8,
        latencyLoggingEnabled: Bool = MacSettings.defaultLatencyLoggingEnabled,
        hudPosition: HUDPositionPreference = .aboveSentence
    ) {
        self.enabled = enabled
        self.mode = mode
        self.targetLanguage = targetLanguage
        self.provider = Self.normalizedProvider(provider)
        self.correctHotKey = correctHotKey
        self.undoHotKey = undoHotKey
        self.clipboardFallbackEnabled = clipboardFallbackEnabled
        self.noPunctuationTriggerEnabled = noPunctuationTriggerEnabled
        self.idleTriggerDelay = Self.normalizedIdleTriggerDelay(idleTriggerDelay)
        self.latencyLoggingEnabled = latencyLoggingEnabled
        self.excludedBundleIDs = excludedBundleIDs
        self.undoWindow = max(0, undoWindow)
        self.geminiModel = SharedSettings.normalizedModel(
            geminiModel,
            fallback: SharedSettings.defaultGeminiModel
        )
        self.openAIModel = SharedSettings.normalizedModel(
            openAIModel,
            fallback: SharedSettings.defaultOpenAIModel
        )
        self.claudeModel = SharedSettings.normalizedModel(
            claudeModel,
            fallback: SharedSettings.defaultClaudeModel
        )
        self.hudPosition = hudPosition
    }

    public var isEnabled: Bool {
        get { enabled }
        set { enabled = newValue }
    }

    public var autoAssistMode: MacAssistMode {
        get { mode }
        set { mode = newValue }
    }

    public var selectedProvider: CorrectionProvider {
        get { provider }
        set { provider = Self.normalizedProvider(newValue) }
    }

    public func normalized() -> MacSettings {
        var copy = self
        copy.provider = Self.normalizedProvider(copy.provider)
        copy.undoWindow = max(0, copy.undoWindow)
        copy.idleTriggerDelay = Self.normalizedIdleTriggerDelay(copy.idleTriggerDelay)
        copy.excludedBundleIDs = Set(
            copy.excludedBundleIDs
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        copy.geminiModel = SharedSettings.normalizedModel(
            copy.geminiModel,
            fallback: SharedSettings.defaultGeminiModel
        )
        copy.openAIModel = SharedSettings.normalizedModel(
            copy.openAIModel,
            fallback: SharedSettings.defaultOpenAIModel
        )
        copy.claudeModel = SharedSettings.normalizedModel(
            copy.claudeModel,
            fallback: SharedSettings.defaultClaudeModel
        )
        return copy
    }
}

public final class MacSettingsStore: @unchecked Sendable {
    public static let keyPrefix = "haily.mac."
    public static let enabledKey = "haily.mac.enabled"
    public static let modeKey = "haily.mac.mode"
    public static let targetLanguageKey = "haily.mac.targetLanguage"
    public static let providerKey = "haily.mac.provider"
    public static let correctHotKeyKey = "haily.mac.correctHotKey"
    public static let undoHotKeyKey = "haily.mac.undoHotKey"
    public static let clipboardFallbackEnabledKey = "haily.mac.clipboardFallbackEnabled"
    public static let noPunctuationTriggerEnabledKey = "haily.mac.noPunctuationTriggerEnabled"
    public static let idleTriggerDelayKey = "haily.mac.idleTriggerDelay"
    public static let latencyLoggingEnabledKey = "haily.mac.latencyLoggingEnabled"
    public static let excludedBundleIDsKey = "haily.mac.excludedBundleIDs"
    public static let undoWindowKey = "haily.mac.undoWindow"
    public static let geminiModelKey = "haily.mac.geminiModel"
    public static let openAIModelKey = "haily.mac.openAIModel"
    public static let claudeModelKey = "haily.mac.claudeModel"
    public static let hudPositionKey = "haily.mac.hudPosition"

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> MacSettings {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked()
    }

    public func save(_ settings: MacSettings) {
        let normalized = settings.normalized()
        lock.lock()
        defer { lock.unlock() }

        defaults.set(normalized.enabled, forKey: Self.enabledKey)
        defaults.set(normalized.mode.rawValue, forKey: Self.modeKey)
        defaults.set(normalized.targetLanguage.rawValue, forKey: Self.targetLanguageKey)
        defaults.set(normalized.provider.rawValue, forKey: Self.providerKey)

        if let data = try? JSONEncoder().encode(normalized.correctHotKey) {
            defaults.set(data, forKey: Self.correctHotKeyKey)
        }
        if let data = try? JSONEncoder().encode(normalized.undoHotKey) {
            defaults.set(data, forKey: Self.undoHotKeyKey)
        }

        defaults.set(
            normalized.clipboardFallbackEnabled,
            forKey: Self.clipboardFallbackEnabledKey
        )
        defaults.set(
            normalized.noPunctuationTriggerEnabled,
            forKey: Self.noPunctuationTriggerEnabledKey
        )
        defaults.set(
            normalized.idleTriggerDelay,
            forKey: Self.idleTriggerDelayKey
        )
        defaults.set(
            normalized.latencyLoggingEnabled,
            forKey: Self.latencyLoggingEnabledKey
        )
        defaults.set(
            Array(normalized.excludedBundleIDs).sorted(),
            forKey: Self.excludedBundleIDsKey
        )
        defaults.set(normalized.undoWindow, forKey: Self.undoWindowKey)
        defaults.set(normalized.geminiModel, forKey: Self.geminiModelKey)
        defaults.set(normalized.openAIModel, forKey: Self.openAIModelKey)
        defaults.set(normalized.claudeModel, forKey: Self.claudeModelKey)
        defaults.set(normalized.hudPosition.rawValue, forKey: Self.hudPositionKey)
    }

    private func loadLocked() -> MacSettings {
        let enabled = storedBool(Self.enabledKey, fallback: true)
        let mode = defaults.string(forKey: Self.modeKey)
            .flatMap { MacAssistMode(rawValue: $0) } ?? .autoCorrect
        let language = defaults.string(forKey: Self.targetLanguageKey)
            .flatMap { TranslationLanguage(rawValue: $0) } ?? .english
        let rawProvider = defaults.string(forKey: Self.providerKey)
            .flatMap { CorrectionProvider(rawValue: $0) } ?? .gemini
        let provider = MacSettings.normalizedProvider(rawProvider)
        let correctHotKey = decodeHotKey(
            forKey: Self.correctHotKeyKey,
            fallback: .defaultCorrect
        )
        let undoHotKey = decodeHotKey(
            forKey: Self.undoHotKeyKey,
            fallback: .defaultUndo
        )
        let clipboardFallback = storedBool(
            Self.clipboardFallbackEnabledKey,
            fallback: false
        )
        let noPunctuationTrigger = storedBool(
            Self.noPunctuationTriggerEnabledKey,
            fallback: true
        )
        let idleTriggerDelay = storedDouble(
            Self.idleTriggerDelayKey,
            fallback: 1.8
        )
        let latencyLogging = storedBool(
            Self.latencyLoggingEnabledKey,
            fallback: MacSettings.defaultLatencyLoggingEnabled
        )
        let excluded = Set(defaults.stringArray(forKey: Self.excludedBundleIDsKey) ?? [])
        let undoWindow = storedDouble(Self.undoWindowKey, fallback: 30)
        let geminiModel = defaults.string(forKey: Self.geminiModelKey)
        let openAIModel = defaults.string(forKey: Self.openAIModelKey)
        let claudeModel = defaults.string(forKey: Self.claudeModelKey)
        let hudPosition = defaults.string(forKey: Self.hudPositionKey)
            .flatMap { HUDPositionPreference(rawValue: $0) } ?? .aboveSentence

        return MacSettings(
            enabled: enabled,
            mode: mode,
            targetLanguage: language,
            provider: provider,
            correctHotKey: correctHotKey,
            undoHotKey: undoHotKey,
            clipboardFallbackEnabled: clipboardFallback,
            excludedBundleIDs: excluded,
            undoWindow: undoWindow,
            geminiModel: SharedSettings.normalizedModel(
                geminiModel,
                fallback: SharedSettings.defaultGeminiModel
            ),
            openAIModel: SharedSettings.normalizedModel(
                openAIModel,
                fallback: SharedSettings.defaultOpenAIModel
            ),
            claudeModel: SharedSettings.normalizedModel(
                claudeModel,
                fallback: SharedSettings.defaultClaudeModel
            ),
            noPunctuationTriggerEnabled: noPunctuationTrigger,
            idleTriggerDelay: idleTriggerDelay,
            latencyLoggingEnabled: latencyLogging,
            hudPosition: hudPosition
        )
    }

    private func decodeHotKey(forKey key: String, fallback: HotKeySpec) -> HotKeySpec {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(HotKeySpec.self, from: data) else {
            return fallback
        }
        return decoded
    }

    private func storedBool(_ key: String, fallback: Bool) -> Bool {
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.bool(forKey: key)
    }

    private func storedDouble(_ key: String, fallback: Double) -> Double {
        guard let value = defaults.object(forKey: key) else { return fallback }
        if let number = value as? Double {
            return number
        }
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        return fallback
    }
}
