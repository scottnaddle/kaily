import AppKit
import Combine
import Foundation
import HAIlyMacCore
import HangulKeyboardCore
import os

enum ConnectionTestState: Equatable {
    case idle
    case testing
    case success
    case failure(String)
}

enum MenuBarStatus: Equatable {
    case active
    case paused
    case busy
    case needsPermission
}

@MainActor
final class AssistOrchestrator: ObservableObject {
    private static let latencyLogger = Logger(subsystem: "app.haily.mac", category: "latency")

    @Published private(set) var settings: MacSettings
    @Published private(set) var permissions: MacPermissionStatus
    @Published private(set) var isBusy = false
    @Published private(set) var isCheckingPermissions = false
    @Published private(set) var configuredKeyMasks: [CorrectionProvider: String] = [:]
    @Published private(set) var undoAvailable = false
    @Published private(set) var connectionTestState: ConnectionTestState = .idle
    @Published private(set) var connectionTestProvider: CorrectionProvider?
    @Published private(set) var keyErrorMessage: String?
    @Published private(set) var recentLatencySummary: String?

    private let settingsStore: MacSettingsStore
    private let keyStore: any APIKeyStoring
    private let accessibility: AccessibilityService
    private let textReplacer: TextReplacer
    private let extractionEngine: SentenceExtractionEngine
    private let validator: ReplacementValidator
    private let undoHistory: UndoHistoryManager
    private let keyEventMonitor: KeyEventMonitor
    private let hotkeyManager: HotkeyManager
    private let hud: FloatingHUDController
    private let correctionCache = CorrectionCache()
    private var boundaryTracker = CorrectionBoundaryTracker()
    private var resolvedKeys: [CorrectionProvider: String] = [:]
    private var recentOutputs: [String] = []
    private var latencySamples: [Double] = []

    private var isStarted = false
    private var currentTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?
    private var connectionTestTask: Task<Void, Never>?
    private var connectionTestResetTask: Task<Void, Never>?
    private var warmTask: Task<Void, Never>?
    private var warmLoopTask: Task<Void, Never>?
    private var lastWarmAt: Date?
    private var lastRequestAt: Date?
    private var lastKeyActivityAt: Date?
    private var lastWordBoundaryCheck: TimeInterval = 0
    private var requestGeneration = 0
    private var hudShownForGeneration: Int?
    private var lastCorrectedBundleID: String?

    init() {
        let store = MacSettingsStore()
        let loaded = store.load()
        let accessibilityService = AccessibilityService()

        settingsStore = store
        settings = loaded
        keyStore = MacAPIKeys.makeStore()
        accessibility = accessibilityService
        textReplacer = TextReplacer()
        extractionEngine = SentenceExtractionEngine()
        validator = ReplacementValidator()
        undoHistory = UndoHistoryManager(window: loaded.undoWindow, capacity: 10)
        keyEventMonitor = KeyEventMonitor()
        hotkeyManager = HotkeyManager()
        let hudController = FloatingHUDController()
        hudController.positionPreference = loaded.hudPosition
        hud = hudController
        permissions = accessibilityService.permissionStatus()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        configureMonitors()
        configureHotkeys()
        hotkeyManager.start(
            correct: settings.correctHotKey,
            undo: settings.undoHotKey
        )
        hud.onUndo = { [weak self] in
            self?.undoLast()
        }
        refreshKeyStatus()
        refreshPermissions()
        refreshUndoAvailability()
        startPermissionPolling()
        startWarmLoop()
        warmIfNeeded()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        permissionPollTask?.cancel()
        permissionPollTask = nil
        connectionTestTask?.cancel()
        connectionTestTask = nil
        connectionTestResetTask?.cancel()
        connectionTestResetTask = nil
        warmTask?.cancel()
        warmTask = nil
        warmLoopTask?.cancel()
        warmLoopTask = nil
        cancelActiveWork()
        keyEventMonitor.stop()
        hotkeyManager.stop()
        hud.onUndo = nil
        correctionCache.removeAll()
        recentOutputs.removeAll()
        boundaryTracker.reset()
    }

    var menuBarStatus: MenuBarStatus {
        if isBusy {
            return .busy
        }
        if !permissions.hasAllPermissions {
            return .needsPermission
        }
        if !settings.enabled || settings.mode == .off {
            return .paused
        }
        return .active
    }

    var menuBarSymbolName: String {
        switch menuBarStatus {
        case .active, .paused, .busy:
            return "sparkles"
        case .needsPermission:
            return "exclamationmark.triangle"
        }
    }

    var menuBarOpacity: Double {
        menuBarStatus == .paused ? 0.45 : 1
    }

    var menuBarAccessibilityLabel: String {
        switch menuBarStatus {
        case .active:
            return "KAILY – 활성"
        case .paused:
            return "KAILY – 꺼짐"
        case .busy:
            return "KAILY – 교정 중"
        case .needsPermission:
            return "KAILY – 권한 필요"
        }
    }

    var allExcludedBundleIDs: [String] {
        Array(AppExclusionPolicy.defaultExcluded.union(settings.excludedBundleIDs)).sorted()
    }

    func isDefaultExcluded(_ bundleID: String) -> Bool {
        AppExclusionPolicy.defaultExcluded.contains(bundleID)
    }

    func setEnabled(_ enabled: Bool) {
        updateSettings { $0.enabled = enabled }
        if !enabled {
            cancelActiveWork()
        }
    }

    func setMode(_ mode: MacAssistMode) {
        updateSettings { $0.mode = mode }
        if mode == .off {
            cancelActiveWork()
        }
    }

    func setTargetLanguage(_ language: TranslationLanguage) {
        updateSettings { $0.targetLanguage = language }
    }

    func setProvider(_ provider: CorrectionProvider) {
        let normalized = MacSettings.normalizedProvider(provider)
        guard normalized != settings.provider else { return }
        updateSettings { $0.provider = normalized }
        keyErrorMessage = nil
        resetConnectionTest()
        correctionCache.removeAll()
        recentOutputs.removeAll()
        boundaryTracker.reset()
        warmIfNeeded(force: true)
    }

    func setClipboardFallbackEnabled(_ enabled: Bool) {
        updateSettings { $0.clipboardFallbackEnabled = enabled }
    }

    func setNoPunctuationTriggerEnabled(_ enabled: Bool) {
        updateSettings { $0.noPunctuationTriggerEnabled = enabled }
    }

    func setHUDPosition(_ position: HUDPositionPreference) {
        updateSettings { $0.hudPosition = position }
    }

    func addExcludedBundleID(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updateSettings { $0.excludedBundleIDs.insert(trimmed) }
    }

    func addFrontmostAppToExcluded() {
        guard let bundleID = accessibility.frontmostAppInfo().bundleID,
              !bundleID.isEmpty,
              bundleID != AppExclusionPolicy.hailyBundleID else {
            return
        }
        updateSettings { $0.excludedBundleIDs.insert(bundleID) }
    }

    func removeExcludedBundleID(_ bundleID: String) {
        updateSettings { $0.excludedBundleIDs.remove(bundleID) }
    }

    func keyMask(for provider: CorrectionProvider) -> String? {
        configuredKeyMasks[provider]
    }

    func isKeyConfigured(_ provider: CorrectionProvider) -> Bool {
        configuredKeyMasks[provider] != nil
    }

    func refreshKeyStatus() {
        var masks: [CorrectionProvider: String] = [:]
        var keys: [CorrectionProvider: String] = [:]
        for provider in MacSettings.supportedProviders {
            if let resolved = APIKeyResolver.resolveKey(
                for: provider,
                keyStore: keyStore,
                bundle: .main
            ) {
                masks[provider] = maskedKey(resolved.key)
                keys[provider] = resolved.key
            }
        }
        let changed = keys != resolvedKeys
        resolvedKeys = keys
        configuredKeyMasks = masks
        if changed, isStarted {
            correctionCache.removeAll()
            recentOutputs.removeAll()
            warmIfNeeded(force: true)
        }
    }

    @discardableResult
    func saveAPIKey(_ raw: String, for provider: CorrectionProvider) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            keyErrorMessage = "API 키를 입력해 주세요"
            return false
        }
        do {
            try keyStore.saveKey(trimmed, for: provider)
            keyErrorMessage = nil
            refreshKeyStatus()
            resetConnectionTest()
            return true
        } catch {
            keyErrorMessage = error.localizedDescription
            return false
        }
    }

    func deleteAPIKey(for provider: CorrectionProvider) {
        do {
            try keyStore.deleteKey(for: provider)
            keyErrorMessage = nil
            refreshKeyStatus()
            resetConnectionTest()
        } catch {
            keyErrorMessage = error.localizedDescription
        }
    }

    func testConnection() {
        let provider = settings.provider
        let snapshot = settings
        connectionTestResetTask?.cancel()
        connectionTestTask?.cancel()
        connectionTestProvider = provider
        connectionTestState = .testing

        let store = keyStore
        let cachedKey = resolvedKeys[MacSettings.normalizedProvider(provider)]
        let transport = MacNetworkSession.shared.transport
        connectionTestTask = Task { @MainActor [weak self] in
            let bundle = MacCorrectorFactory.make(
                settings: snapshot,
                keyStore: store,
                bundle: .main,
                transport: transport,
                timeout: 15,
                apiKey: cachedKey
            )
            do {
                _ = try await bundle.corrector.correct(
                    "안녕하세요.",
                    manual: true,
                    hints: .none
                )
                guard !Task.isCancelled else { return }
                guard let self, self.settings.provider == provider else { return }
                self.connectionTestState = .success
                self.scheduleConnectionTestReset()
            } catch {
                guard !Task.isCancelled else { return }
                guard let self, self.settings.provider == provider else { return }
                if let mapped = CorrectionErrorMapper.map(error, diagnostics: bundle.diagnostics) {
                    self.connectionTestState = .failure(mapped.message)
                    self.scheduleConnectionTestReset()
                } else {
                    self.connectionTestState = .idle
                    self.connectionTestProvider = nil
                }
            }
        }
    }

    func refreshPermissions() {
        let newStatus = accessibility.permissionStatus()
        let old = permissions
        permissions = newStatus

        guard isStarted else { return }
        guard newStatus != old else { return }

        if newStatus.isAccessibilityTrusted || newStatus.isInputMonitoringGranted {
            configureMonitors()
        }
        if !newStatus.isAccessibilityTrusted {
            cancelActiveWork()
        }
    }

    func recheckPermissions(showSpinner: Bool = true) {
        guard showSpinner else {
            refreshPermissions()
            return
        }
        isCheckingPermissions = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self else { return }
            self.refreshPermissions()
            self.isCheckingPermissions = false
            self.refreshUndoAvailability()
        }
    }

    func openSettings(for permission: MacPermission) {
        accessibility.openSettings(for: permission)
    }

    func refreshUndoAvailability() {
        if let bundleID = lastCorrectedBundleID {
            undoAvailable = undoHistory.latest(for: bundleID) != nil
        } else {
            undoAvailable = false
        }
    }

    func triggerManualCorrection() {
        guard settings.enabled, settings.mode != .off else { return }
        guard accessibility.isAccessibilityTrusted() else {
            refreshPermissions()
            return
        }
        startAssist(trigger: .manualHotkey)
    }

    func undoLast() {
        Task { @MainActor [weak self] in
            await self?.performUndo()
        }
    }

    private func updateSettings(_ mutate: (inout MacSettings) -> Void) {
        let previous = settings
        var updated = previous
        mutate(&updated)
        let normalized = updated.normalized()
        settings = normalized
        settingsStore.save(normalized)

        if normalized.correctHotKey != previous.correctHotKey
            || normalized.undoHotKey != previous.undoHotKey {
            configureHotkeys()
            hotkeyManager.start(
                correct: normalized.correctHotKey,
                undo: normalized.undoHotKey
            )
        }
        if normalized.noPunctuationTriggerEnabled != previous.noPunctuationTriggerEnabled
            || normalized.idleTriggerDelay != previous.idleTriggerDelay {
            applyMonitorConfiguration()
        }
        if normalized.hudPosition != previous.hudPosition {
            hud.positionPreference = normalized.hudPosition
        }
    }

    private func configureMonitors() {
        keyEventMonitor.onTrigger = { [weak self] kind in
            guard let self else { return }
            guard self.settings.enabled, self.settings.mode != .off else { return }
            guard self.permissions.isAccessibilityTrusted else { return }
            self.startAssist(trigger: .automatic(kind))
        }
        keyEventMonitor.onKeyActivity = { [weak self] in
            self?.handleKeyActivity()
        }
        applyMonitorConfiguration()
        keyEventMonitor.start()
    }

    private func applyMonitorConfiguration() {
        let noPunctuation = settings.noPunctuationTriggerEnabled
        keyEventMonitor.configure(
            noPunctuation: noPunctuation,
            idleDelay: noPunctuation ? settings.idleTriggerDelay : 0
        )
    }

    private func handleKeyActivity() {
        lastKeyActivityAt = Date()
        warmIfNeeded()
    }

    private func warmIfNeeded(force: Bool = false) {
        if force {
            warmTask?.cancel()
            warmTask = nil
            lastWarmAt = nil
        }
        let now = Date()
        guard force || WarmupPolicy.shouldWarm(
            now: now,
            lastWarm: lastWarmAt,
            lastRequest: lastRequestAt,
            lastKeyActivity: lastKeyActivityAt
        ) else {
            return
        }
        guard warmTask == nil else { return }
        let provider = settings.provider
        lastWarmAt = now
        warmTask = Task { @MainActor [weak self] in
            await ConnectionWarmer.warm(provider: provider)
            self?.warmTask = nil
        }
    }

    private func startWarmLoop() {
        warmLoopTask?.cancel()
        warmLoopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled, let self, self.isStarted else { break }
                self.warmIfNeeded()
            }
        }
    }

    private func configureHotkeys() {
        hotkeyManager.onCorrect = { [weak self] in
            self?.triggerManualCorrection()
        }
        hotkeyManager.onUndo = { [weak self] in
            self?.undoLast()
        }
    }

    private func startPermissionPolling() {
        permissionPollTask?.cancel()
        permissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { break }
                self?.refreshPermissions()
            }
        }
    }

    private func resetConnectionTest() {
        connectionTestTask?.cancel()
        connectionTestTask = nil
        connectionTestResetTask?.cancel()
        connectionTestResetTask = nil
        connectionTestState = .idle
        connectionTestProvider = nil
    }

    private func scheduleConnectionTestReset() {
        connectionTestResetTask?.cancel()
        connectionTestResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.connectionTestState == .testing {
                return
            }
            self.connectionTestState = .idle
            self.connectionTestProvider = nil
        }
    }

    private func startAssist(trigger: AssistTriggerKind) {
        guard settings.enabled, settings.mode != .off else { return }
        guard accessibility.isAccessibilityTrusted() else {
            refreshPermissions()
            return
        }
        if case .automatic = trigger, isBusy {
            return
        }

        currentTask?.cancel()

        if isBusy || hudShownForGeneration != nil {
            isBusy = false
            hudShownForGeneration = nil
            hud.hide()
        }

        requestGeneration += 1
        let generation = requestGeneration
        let snapshot = settings
        currentTask = Task { @MainActor [weak self] in
            await self?.runAssist(
                trigger: trigger,
                settingsSnapshot: snapshot,
                generation: generation
            )
        }
    }

    private func cancelActiveWork() {
        requestGeneration += 1
        currentTask?.cancel()
        currentTask = nil
        isBusy = false
        hudShownForGeneration = nil
        hud.hide()
    }

    private func isCurrent(_ generation: Int) -> Bool {
        requestGeneration == generation
    }

    private func showWorkingHUD(
        translate: Bool,
        anchor: HUDAnchor?,
        generation: Int
    ) {
        guard isCurrent(generation) else { return }
        isBusy = true
        hudShownForGeneration = generation
        hud.showWorking(translate: translate, anchor: anchor)
    }

    private func finishWorking(generation: Int) {
        if hudShownForGeneration == generation {
            isBusy = false
            hudShownForGeneration = nil
        }
    }

    private func presentError(
        _ message: String,
        anchor: HUDAnchor?,
        generation: Int
    ) {
        guard isCurrent(generation) else { return }
        finishWorking(generation: generation)
        let resolvedAnchor = anchor ?? accessibility.focusedWindowAnchor()
        hud.showError(message, anchor: resolvedAnchor)
    }

    private func awaitCommittedSnapshot(
        kind: TriggerKind,
        generation: Int
    ) async -> FocusedElementContext? {
        let delays: [UInt64] = [0, 8_000_000, 16_000_000, 32_000_000, 64_000_000]
        var lastContext: FocusedElementContext?
        for delay in delays {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled, isCurrent(generation) else { return nil }
            guard let context = accessibility.readFocusedContext() else { continue }
            lastContext = context
            if context.snapshot.hasMarkedText {
                continue
            }
            switch kind {
            case .idle:
                return context
            case .punctuationSpace(_), .returnKey, .wordBoundary:
                if isCommittedCaret(context.snapshot) {
                    return context
                }
            }
        }
        if let lastContext, !lastContext.snapshot.hasMarkedText {
            return lastContext
        }
        return nil
    }

    private func awaitWordBoundaryContext(
        settingsSnapshot: MacSettings,
        generation: Int
    ) async -> FocusedElementContext? {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastWordBoundaryCheck >= 0.1 else {
            return nil
        }
        lastWordBoundaryCheck = now

        let policy = AppExclusionPolicy(userExcluded: settingsSnapshot.excludedBundleIDs)
        let delays: [UInt64] = [0, 8_000_000, 16_000_000, 32_000_000, 64_000_000]
        for delay in delays {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled, isCurrent(generation) else { return nil }
            guard let light = accessibility.readFocusedContext(lightweight: true) else {
                continue
            }
            if light.snapshot.hasMarkedText {
                return nil
            }
            guard policy.decision(for: light.snapshot) == .allowed else {
                return nil
            }
            guard let nearText = accessibility.readTextNearCaret(
                element: light.element,
                maxUTF16: 200,
                timeout: 0.2
            ) else {
                continue
            }
            guard let last = nearText.last, last.isWhitespace || last.isNewline else {
                continue
            }
            let verdict = KoreanSentenceEnding.evaluate(nearText)
            guard case .ending = verdict else {
                return nil
            }
            guard let full = accessibility.readFocusedContext() else {
                continue
            }
            if full.snapshot.hasMarkedText {
                return nil
            }
            guard isCommittedCaret(full.snapshot) else {
                continue
            }
            guard case .ending = KoreanSentenceEnding.evaluate(
                textBeforeCaret(full.snapshot)
            ) else {
                return nil
            }
            return full
        }
        return nil
    }

    private func lastCharacter(in value: String, beforeUTF16 offset: Int) -> Character? {
        let units = Array(value.utf16)
        guard offset > 0, offset <= units.count else { return nil }
        return String(decoding: units[0..<offset], as: UTF16.self).last
    }

    private func textBeforeCaret(_ snapshot: FocusedTextSnapshot) -> String {
        let units = Array(snapshot.value.utf16)
        let total = min(max(snapshot.caret, 0), units.count)
        return String(decoding: units[0..<total], as: UTF16.self)
    }

    private func isCommittedCaret(_ snapshot: FocusedTextSnapshot) -> Bool {
        guard let last = lastCharacter(in: snapshot.value, beforeUTF16: snapshot.caret) else {
            return false
        }
        return last.isWhitespace || last.isNewline
    }

    private func markProcessedNoChange(
        context: FocusedElementContext,
        checkedEnd: Int
    ) {
        boundaryTracker.markChecked(
            snapshot: context.snapshot,
            checkedEnd: checkedEnd
        )
    }

    private func splice(
        _ value: String,
        range: UTF16Range,
        replacement: String
    ) -> String {
        let total = value.utf16.count
        let startOffset = min(max(range.location, 0), total)
        let endOffset = min(max(range.location + max(0, range.length), startOffset), total)
        let startIndex = String.Index(utf16Offset: startOffset, in: value)
        let endIndex = String.Index(utf16Offset: endOffset, in: value)
        return String(value[..<startIndex]) + replacement + String(value[endIndex...])
    }

    private func makeCacheKey(
        for text: String,
        settings: MacSettings,
        translate: Bool
    ) -> CorrectionCacheKey {
        let provider = MacSettings.normalizedProvider(settings.provider)
        let model: String
        switch provider {
        case .openai:
            model = settings.openAIModel
        case .claude:
            model = settings.claudeModel
        case .gemini, .managedProxy, .appleIntelligence:
            model = settings.geminiModel
        }
        return CorrectionCacheKey(
            provider: provider,
            model: model,
            mode: translate ? "translate" : "correct",
            targetLanguage: settings.targetLanguage.rawValue,
            text: text
        )
    }

    private func triggerLabel(for trigger: AssistTriggerKind) -> String {
        switch trigger {
        case .manualHotkey:
            return "manual"
        case .automatic(let kind):
            switch kind {
            case .punctuationSpace(_):
                return "auto.punct"
            case .returnKey:
                return "auto.return"
            case .wordBoundary:
                return "auto.word"
            case .idle:
                return "auto.idle"
            }
        }
    }

    private func recordLatency(
        trace: AssistLatencyTrace,
        trigger: AssistTriggerKind,
        path: String,
        cacheHit: Bool,
        tries: Int,
        textLength: Int,
        settings: MacSettings
    ) {
        let total = trace.totalMilliseconds() ?? 0
        latencySamples.append(total)
        if latencySamples.count > 20 {
            latencySamples.removeFirst(latencySamples.count - 20)
        }
        let sorted = latencySamples.sorted()
        let p50 = sorted[sorted.count / 2]
        recentLatencySummary = String(
            format: "최근 지연: p50 %.0fms / 마지막 %.0fms",
            p50,
            total
        )

        let metrics = MacNetworkSession.shared.lastMetrics
        let reused: String
        if let metrics, let reusedValue = metrics.reusedConnection {
            reused = reusedValue ? "1" : "0"
        } else {
            reused = "?"
        }
        let proto = metrics?.networkProtocolName ?? "?"
        let ttfb: String
        if let metrics, let ttfbValue = metrics.requestToFirstByte {
            ttfb = String(format: "%.0f", ttfbValue * 1000)
        } else {
            ttfb = "?"
        }
        let line = "trig=\(triggerLabel(for: trigger)) path=\(path) cache=\(cacheHit ? "hit" : "miss") len=\(textLength) net(reused=\(reused) proto=\(proto) ttfb=\(ttfb)ms tries=\(tries)) \(trace.summary())"
        guard settings.latencyLoggingEnabled else { return }
        Self.latencyLogger.info("\(line, privacy: .public)")
    }

    private func runAssist(
        trigger: AssistTriggerKind,
        settingsSnapshot: MacSettings,
        generation: Int
    ) async {
        var trace = AssistLatencyTrace()
        trace.mark(.keyDown)
        trace.mark(.triggerReceived)

        let extractionMode = trigger.extractionMode
        let translate = settingsSnapshot.mode == .translate
        let policy = AppExclusionPolicy(userExcluded: settingsSnapshot.excludedBundleIDs)

        var context: FocusedElementContext?
        if case .automatic(let kind) = trigger {
            switch kind {
            case .wordBoundary:
                context = await awaitWordBoundaryContext(
                    settingsSnapshot: settingsSnapshot,
                    generation: generation
                )
            case .idle, .punctuationSpace(_), .returnKey:
                context = await awaitCommittedSnapshot(
                    kind: kind,
                    generation: generation
                )
            }
            guard !Task.isCancelled, isCurrent(generation) else { return }
            guard let context else { return }
            trace.mark(.snapshotCommitted)

            if kind == .idle {
                let snapshot = context.snapshot
                guard let last = lastCharacter(
                    in: snapshot.value,
                    beforeUTF16: snapshot.caret
                ), !last.isWhitespace, !last.isNewline else {
                    return
                }
                let before = textBeforeCaret(snapshot)
                guard case .ending = KoreanSentenceEnding.evaluate(before) else {
                    return
                }
            }
        } else {
            context = await awaitCommittedSnapshot(
                kind: .idle,
                generation: generation
            )
            guard context != nil else {
                presentError("교정할 문장이 없음", anchor: nil, generation: generation)
                return
            }
            trace.mark(.snapshotCommitted)
        }
        guard let context else { return }

        let decision = policy.decision(for: context.snapshot)
        guard decision == .allowed else {
            if case .manualHotkey = trigger {
                let message: String
                switch decision {
                case .secureField, .excludedApp:
                    message = "이 앱에서는 사용할 수 없음"
                case .notTextField, .unknownApp:
                    message = "교정할 문장이 없음"
                case .allowed:
                    message = ""
                }
                if !message.isEmpty {
                    presentError(message, anchor: nil, generation: generation)
                }
            }
            return
        }

        let startBoundary: Int? = extractionMode == .auto
            ? boundaryTracker.boundary(for: context.snapshot)
            : nil
        let extractionResult = extractionEngine.extract(
            context.snapshot,
            mode: extractionMode,
            translate: translate,
            targetLanguage: settingsSnapshot.targetLanguage,
            startBoundary: startBoundary
        )
        let target: ExtractionTarget
        switch extractionResult {
        case .success(let extracted):
            target = extracted
        case .failure(let skip):
            if case .manualHotkey = trigger,
               skip != .composing,
               skip != .alreadyTargetLanguage {
                presentError("교정할 문장이 없음", anchor: nil, generation: generation)
            }
            return
        }
        trace.mark(.extracted)

        if case .automatic(.idle) = trigger {
            let effective = target.text.filter { character in
                !character.isWhitespace
                    && !character.isPunctuation
                    && !character.isSymbol
            }
            guard effective.count >= 8 else {
                markProcessedNoChange(context: context, checkedEnd: target.replaceRange.end)
                return
            }
        }

        if translate {
            let reason = AutoTranslateGuardrails.skipReason(
                mode: .translate,
                isFullAccessEnabled: true,
                inputTraits: InputTraits(isSecureTextEntry: false),
                sentence: target.text,
                targetLanguage: settingsSnapshot.targetLanguage
            )
            if let reason {
                if case .manualHotkey = trigger, reason != .alreadyTargetLanguage {
                    presentError("교정할 문장이 없음", anchor: nil, generation: generation)
                }
                return
            }
        }

        var cacheKey: CorrectionCacheKey?
        if translate {
            trace.mark(.preflightDone)
            cacheKey = makeCacheKey(
                for: target.text,
                settings: settingsSnapshot,
                translate: true
            )
        } else {
            let preflight = CorrectionPreflight.decide(
                text: target.text,
                mode: extractionMode,
                recentOutputs: recentOutputs
            )
            trace.mark(.preflightDone)
            if case .skip(_) = preflight {
                markProcessedNoChange(context: context, checkedEnd: target.replaceRange.end)
                recordLatency(
                    trace: trace,
                    trigger: trigger,
                    path: "skip",
                    cacheHit: false,
                    tries: 0,
                    textLength: target.text.utf16.count,
                    settings: settingsSnapshot
                )
                return
            }
            cacheKey = makeCacheKey(
                for: target.text,
                settings: settingsSnapshot,
                translate: false
            )
        }

        let cachedReplacement = cacheKey.flatMap { correctionCache.get($0) }
        let requestAnchor = accessibility.hudAnchor(
            element: context.element,
            caret: target.caret,
            sentenceStart: target.replaceRange.location
        )

        let replacement: String
        var cacheHit = false
        if let cachedReplacement {
            cacheHit = true
            replacement = cachedReplacement
        } else {
            showWorkingHUD(translate: translate, anchor: requestAnchor, generation: generation)
            trace.mark(.requestStart)
            lastRequestAt = Date()
            let correctorBundle = MacCorrectorFactory.make(
                settings: settingsSnapshot,
                keyStore: keyStore,
                bundle: .main,
                transport: MacNetworkSession.shared.transport,
                timeout: 15,
                apiKey: resolvedKeys[MacSettings.normalizedProvider(settingsSnapshot.provider)]
            )
            let computed: String
            do {
                if translate {
                    let request = TextTransformRequest(
                        text: target.text,
                        mode: .translate,
                        language: settingsSnapshot.targetLanguage
                    )
                    computed = try await correctorBundle.transformer.transform(request)
                } else {
                    computed = try await correctorBundle.corrector.correct(
                        target.text,
                        manual: extractionMode == .manual,
                        hints: .none
                    )
                }
            } catch {
                guard !Task.isCancelled, isCurrent(generation) else { return }
                finishWorking(generation: generation)
                if let mapped = CorrectionErrorMapper.map(
                    error,
                    diagnostics: correctorBundle.diagnostics
                ) {
                    hud.showError(hudMessage(for: mapped), anchor: requestAnchor)
                } else {
                    hud.hide()
                }
                recordLatency(
                    trace: trace,
                    trigger: trigger,
                    path: "error",
                    cacheHit: false,
                    tries: 0,
                    textLength: target.text.utf16.count,
                    settings: settingsSnapshot
                )
                return
            }
            guard !Task.isCancelled, isCurrent(generation) else { return }
            trace.mark(.responseEnd)
            replacement = computed
        }

        let trimmedReplacement = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedOriginal = target.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isNoChange = trimmedReplacement.isEmpty
            || trimmedReplacement == trimmedOriginal
        if let cacheKey, !cacheHit {
            correctionCache.set(isNoChange ? target.text : replacement, for: cacheKey)
        }
        if isNoChange {
            markProcessedNoChange(context: context, checkedEnd: target.replaceRange.end)
            finishWorking(generation: generation)
            hud.hide()
            recordLatency(
                trace: trace,
                trigger: trigger,
                path: cacheHit ? "cache" : "noChange",
                cacheHit: cacheHit,
                tries: 0,
                textLength: target.text.utf16.count,
                settings: settingsSnapshot
            )
            return
        }

        var nowContext: FocusedElementContext?
        var plan: ReplacementPlan?
        var revalidateAttempts = 0
        revalidateLoop: while true {
            guard !Task.isCancelled, isCurrent(generation) else { return }
            guard let candidate = accessibility.readFocusedContext() else { break }
            let validation = validator.validate(
                original: target,
                at: context.snapshot,
                now: candidate.snapshot,
                replacement: replacement
            )
            switch validation {
            case .success(let validated):
                nowContext = candidate
                plan = validated
                break revalidateLoop
            case .failure(.composing):
                if revalidateAttempts >= 33 {
                    break revalidateLoop
                }
                revalidateAttempts += 1
                try? await Task.sleep(nanoseconds: 30_000_000)
            case .failure(_):
                finishWorking(generation: generation)
                hud.hide()
                recordLatency(
                    trace: trace,
                    trigger: trigger,
                    path: "stale",
                    cacheHit: cacheHit,
                    tries: 0,
                    textLength: target.text.utf16.count,
                    settings: settingsSnapshot
                )
                return
            }
        }
        guard let nowContext, let plan else {
            finishWorking(generation: generation)
            hud.hide()
            recordLatency(
                trace: trace,
                trigger: trigger,
                path: "stale",
                cacheHit: cacheHit,
                tries: 0,
                textLength: target.text.utf16.count,
                settings: settingsSnapshot
            )
            return
        }
        trace.mark(.revalidated)

        let outcome = await textReplacer.replace(
            plan,
            with: replacement,
            in: nowContext.element,
            clipboardFallbackEnabled: settingsSnapshot.clipboardFallbackEnabled
        )
        guard !Task.isCancelled, isCurrent(generation) else { return }
        trace.mark(.applied)

        switch outcome {
        case .replaced(let report):
            let correctedRange = UTF16Range(
                location: plan.range.location,
                length: replacement.utf16.count
            )
            undoHistory.record(
                original: target.text,
                corrected: replacement,
                bundleID: nowContext.snapshot.bundleID,
                range: correctedRange,
                elementToken: nowContext.snapshot.elementToken
            )
            lastCorrectedBundleID = nowContext.snapshot.bundleID
            refreshUndoAvailability()

            recentOutputs.append(
                replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            if recentOutputs.count > 8 {
                recentOutputs.removeFirst(recentOutputs.count - 8)
            }
            let postValue = splice(
                nowContext.snapshot.value,
                range: plan.range,
                replacement: replacement
            )
            boundaryTracker.record(
                elementToken: nowContext.snapshot.elementToken,
                bundleID: nowContext.snapshot.bundleID,
                pid: nowContext.snapshot.pid,
                value: postValue,
                checkedEnd: plan.range.location + replacement.utf16.count
            )
            if report.caretVerified {
                trace.mark(.caretVerified)
            }
            let expectedCaret = plan.range.location + replacement.utf16.count
            let refreshed = accessibility.readFocusedContext()
            let anchorElement = refreshed?.element ?? nowContext.element
            let anchorCaret = refreshed.map { $0.snapshot.caret } ?? expectedCaret
            let doneAnchor = accessibility.hudAnchor(
                element: anchorElement,
                caret: anchorCaret,
                sentenceStart: plan.range.location
            )
            finishWorking(generation: generation)
            hud.showDone(translate: translate, anchor: doneAnchor)
            recordLatency(
                trace: trace,
                trigger: trigger,
                path: report.path.rawValue,
                cacheHit: cacheHit,
                tries: report.verifyAttempts,
                textLength: target.text.utf16.count,
                settings: settingsSnapshot
            )
        case .failed(.unverified):
            finishWorking(generation: generation)
            hud.showError("적용 여부 확인 불가 – ↩로 되돌리기", anchor: requestAnchor)
            recordLatency(
                trace: trace,
                trigger: trigger,
                path: "unverified",
                cacheHit: cacheHit,
                tries: 0,
                textLength: target.text.utf16.count,
                settings: settingsSnapshot
            )
        case .failed(.notWritable):
            finishWorking(generation: generation)
            hud.showError("입력칸에 쓸 수 없음", anchor: requestAnchor)
            recordLatency(
                trace: trace,
                trigger: trigger,
                path: "notWritable",
                cacheHit: cacheHit,
                tries: 0,
                textLength: target.text.utf16.count,
                settings: settingsSnapshot
            )
        }
    }

    private func performUndo() async {
        guard let current = accessibility.readFocusedContext() else {
            refreshUndoAvailability()
            return
        }
        guard !current.snapshot.hasMarkedText else {
            return
        }
        guard let record = undoHistory.latest(for: current.snapshot.bundleID) else {
            refreshUndoAvailability()
            return
        }

        let plan: ReplacementPlan
        switch undoHistory.reversePlan(for: record, current: current.snapshot) {
        case .success(let reversedPlan):
            plan = reversedPlan
        case .failure(_):
            refreshUndoAvailability()
            return
        }

        let outcome = await textReplacer.replace(
            plan,
            with: record.original,
            in: current.element,
            clipboardFallbackEnabled: settings.clipboardFallbackEnabled
        )
        switch outcome {
        case .replaced(_):
            undoHistory.consume(record)
            refreshUndoAvailability()
            recentOutputs.removeAll()
            boundaryTracker.reset()
            let expectedCaret = plan.range.location + record.original.utf16.count
            let refreshed = accessibility.readFocusedContext()
            let anchorElement = refreshed?.element ?? current.element
            let anchorCaret = refreshed.map { $0.snapshot.caret } ?? expectedCaret
            let anchor = accessibility.hudAnchor(
                element: anchorElement,
                caret: anchorCaret,
                sentenceStart: plan.range.location
            )
            hud.showRestored(anchor: anchor)
        case .failed(.unverified):
            let anchor = accessibility.hudAnchor(
                element: current.element,
                caret: plan.range.location + record.original.utf16.count,
                sentenceStart: plan.range.location
            )
            hud.showError("적용 여부 확인 불가 – ↩로 되돌리기", anchor: anchor)
        case .failed(.notWritable):
            let anchor = accessibility.hudAnchor(
                element: current.element,
                caret: plan.range.location + record.original.utf16.count,
                sentenceStart: plan.range.location
            )
            hud.showError("입력칸에 쓸 수 없음", anchor: anchor)
        }
    }

    private func hudMessage(for error: UserFacingError) -> String {
        switch error {
        case .timeout:
            return "요청 시간 초과"
        case .offline:
            return "인터넷 연결 없음"
        case .missingKey, .invalidKey:
            return "API 키를 확인하세요"
        case .rateLimited:
            return "요청이 많아요. 잠시 후 다시"
        case .server:
            return "AI 서버 오류"
        case .network:
            return "네트워크 오류"
        case .unknown(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "교정 실패" : trimmed
        }
    }
}
