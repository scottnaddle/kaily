import Combine
import HangulKeyboardCore
import SwiftUI
import UIKit

@MainActor
final class KeyboardViewController: UIInputViewController {
    private let composer = HangulComposer()
    private let settingsStore = SharedSettingsStore()
    private let keyStore: any APIKeyStoring = KeychainAPIKeyStore()
    private let consentStore = AIConsentStore()
    private let state = KeyboardState()
    private let aiEditorModel = AIEditorModel()
    private var coordinator: CorrectionCoordinator?
    private var autoTranslate: AutoTranslateController?
    private var translateUndoObservation: AnyCancellable?
    private var hostingController: UIHostingController<KeyboardView>?
    private let preview = KeyPreviewModel()
    private let keyGrid = MultitouchKeyGridView()
    private var keyGridTopConstraint: NSLayoutConstraint?
    private var stateObservation: AnyCancellable?
    private var needsKeyGridSync = false
    private var heightConstraint: NSLayoutConstraint?
    private var lastContext: String?
    private let lightImpactFeedback = UIImpactFeedbackGenerator(style: .light)
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private var isInternalEdit = false
    private var lastSpaceTap: Date?
    private var lastSpaceWasPlainInsertion = false
    private var trackpad = CursorTrackpad()
    private var lastSpaceDragTranslation: CGFloat = 0
    private var isTrackpadModeActive = false
    private var shiftFingerDown = false
    private var typedWhileShiftHeld = false

    override func loadView() {
        super.loadView()
        let keyboardInputView = KeyboardInputView(
            frame: view.bounds,
            inputViewStyle: .keyboard
        )
        view = keyboardInputView
        inputView = keyboardInputView
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        LegacyProviderMigration.runIfNeeded(
            settingsStore: settingsStore,
            keyStore: keyStore,
            appleAvailability: SentenceCorrectorFactory.appleIntelligenceAvailability()
        )

        let adapter = UIKitTextDocumentProxyAdapter(
            proxy: textDocumentProxy,
            willPerformEdit: { [weak self] in
                self?.isInternalEdit = true
            },
            didPerformEdit: { [weak self] in
                self?.isInternalEdit = false
                self?.syncLastContext()
            }
        )
        let coordinator = CorrectionCoordinator(proxy: adapter, settingsStore: settingsStore)
        self.coordinator = coordinator
        let autoTranslate = AutoTranslateController(
            proxy: adapter,
            settingsStore: settingsStore,
            isFullAccessEnabled: hasFullAccess
        )
        self.autoTranslate = autoTranslate
        translateUndoObservation = autoTranslate.$undoEntry
            .compactMap { $0 }
            .sink { [weak self] entry in
                self?.coordinator?.adoptUndo(entry)
            }

        let rootView = KeyboardView(
            state: state,
            coordinator: coordinator,
            autoTranslate: autoTranslate,
            aiEditorModel: aiEditorModel,
            onKey: { [weak self] key in
                self?.handleKey(key)
            },
            onGlobeTap: { [weak self] in
                self?.handleGlobeTap()
            },
            onGlobeLongPress: { [weak self] in
                self?.handleGlobeLongPress()
            },
            onUndo: { [weak self] in
                self?.handleUndo()
            },
            onCorrect: { [weak self] in
                self?.handleManualCorrection()
            },
            onToggleAuto: { [weak self] in
                self?.cycleAutoAssistMode()
            },
            onKeyLongPress: { [weak self] key in
                self?.handleKeyLongPress(key)
            },
            onSpacePressBegan: { [weak self] in
                self?.handleSpacePressBegan()
            },
            onSpaceLongPress: { [weak self] in
                self?.enterTrackpadMode()
            },
            onSpaceDragChanged: { [weak self] translation in
                self?.handleSpaceDragChanged(translation: translation)
            },
            onSpacePressEnded: { [weak self] in
                self?.handleSpacePressEnded()
            },
            onBackspaceRepeatBegan: { [weak self] in
                self?.handleBackspaceRepeatBegan()
            },
            onBackspaceRepeat: { [weak self] accelerated in
                self?.handleBackspaceRepeat(accelerated: accelerated)
            },
            onShiftPressBegan: { [weak self] in
                self?.shiftFingerDown = true
                self?.typedWhileShiftHeld = false
            },
            onShiftPressEnded: { [weak self] in
                self?.endShiftHold()
            },
            onToggleSettings: { [weak self] in
                self?.toggleSettingsPanel()
            },
            onToggleAIEditor: { [weak self] in
                self?.toggleAIEditor()
            },
            onAIEditorClose: { [weak self] in
                guard let self else { return }
                self.closeAIEditor()
                self.performLightImpactHaptic()
            },
            onAIEditorRetry: { [weak self] in
                self?.aiEditorModel.retry()
            },
            onAIEditorApply: { [weak self] in
                self?.applyAIEditor()
            },
            onSelectProvider: { [weak self] provider in
                self?.selectProvider(provider)
            },
            onSaveClipboardKey: { [weak self] provider in
                self?.saveClipboardKey(for: provider)
            },
            onDeleteKey: { [weak self] in
                self?.deleteSelectedProviderKey()
            },
            onSelectAutoAssistMode: { [weak self] mode in
                self?.selectAutoAssistMode(mode)
            },
            onSelectAutoTranslateLanguage: { [weak self] language in
                self?.selectAutoTranslateLanguage(language)
            },
            preview: preview
        )

        let hosting = UIHostingController(rootView: rootView)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        hosting.view.backgroundColor = .clear
        addChild(hosting)
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hosting.didMove(toParent: self)
        hostingController = hosting

        // The touch grid is a plain UIKit sibling above the hosting view, not a
        // SwiftUI overlay. As a SwiftUI UIViewRepresentable overlay it never
        // received touches, and the SwiftUI keys underneath have hit testing
        // disabled, so the keyboard ignored every key press.
        installKeyGrid()

        let constraint = view.heightAnchor.constraint(equalToConstant: 280)
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        heightConstraint = constraint
    }


    private func installKeyGrid() {
        keyGrid.translatesAutoresizingMaskIntoConstraints = false
        keyGrid.isMultipleTouchEnabled = true
        keyGrid.isOpaque = false
        // Nearly transparent, but not fully clear, so hit testing always lands here.
        keyGrid.backgroundColor = UIColor(white: 0, alpha: 0.001)
        view.addSubview(keyGrid)
        let top = keyGrid.topAnchor.constraint(equalTo: view.topAnchor, constant: 44)
        keyGridTopConstraint = top
        NSLayoutConstraint.activate([
            keyGrid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyGrid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyGrid.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            top
        ])

        keyGrid.onKey = { [weak self] key in
            self?.handleKey(key)
        }
        keyGrid.onKeyLongPress = { [weak self] key in
            self?.handleKeyLongPress(key)
        }
        keyGrid.onGlobeLongPress = { [weak self] in
            self?.handleGlobeLongPress()
        }
        keyGrid.onPreviewBegan = { [weak self] key, previewID in
            self?.preview.show(keyID: previewID, label: key.label)
        }
        keyGrid.onPreviewEnded = { [weak self] previewID in
            self?.preview.hide(keyID: previewID)
        }
        keyGrid.onPreviewVariant = { [weak self] label in
            self?.preview.showVariant(label: label)
        }
        keyGrid.onShiftPressBegan = { [weak self] in
            self?.shiftFingerDown = true
            self?.typedWhileShiftHeld = false
        }
        keyGrid.onShiftPressEnded = { [weak self] in
            self?.endShiftHold()
        }
        keyGrid.onSpacePressBegan = { [weak self] in
            self?.handleSpacePressBegan()
        }
        keyGrid.onSpaceLongPress = { [weak self] in
            self?.enterTrackpadMode()
        }
        keyGrid.onSpaceDragChanged = { [weak self] translation in
            self?.handleSpaceDragChanged(translation: translation)
        }
        keyGrid.onSpacePressEnded = { [weak self] in
            self?.handleSpacePressEnded()
        }
        keyGrid.onBackspaceRepeatBegan = { [weak self] in
            self?.handleBackspaceRepeatBegan()
        }
        keyGrid.onBackspaceRepeat = { [weak self] accelerated in
            self?.handleBackspaceRepeat(accelerated: accelerated)
        }
        keyGrid.longPressVariantLabel = { [weak self] key in
            self?.longPressVariantLabel(for: key)
        }

        stateObservation = state.objectWillChange.sink { [weak self] _ in
            if Thread.isMainThread {
                self?.scheduleKeyGridSync()
            } else {
                DispatchQueue.main.async {
                    self?.scheduleKeyGridSync()
                }
            }
        }
        syncKeyGrid()
    }

    private func scheduleKeyGridSync() {
        guard !needsKeyGridSync else { return }
        needsKeyGridSync = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.needsKeyGridSync = false
            self.syncKeyGrid()
        }
    }

    private func syncKeyGrid() {
        let landscape = traitCollection.verticalSizeClass == .compact
        let toolbarHeight: CGFloat = landscape ? 36 : 44
        let gridHeight: CGFloat = landscape ? 176 : 236
        let horizontalGap: CGFloat = landscape ? 4 : 6
        let verticalGap: CGFloat = landscape ? 7 : 11
        let topInset: CGFloat = landscape ? 2 : 8
        let bottomInset: CGFloat = landscape ? 3 : 5
        let rowHeight = (gridHeight - topInset - bottomInset - verticalGap * 3) / 4
        if keyGridTopConstraint?.constant != toolbarHeight {
            keyGridTopConstraint?.constant = toolbarHeight
        }
        // Settings and AI editor panels replace the keys and must receive their own touches.
        let panelOpen = state.isSettingsPresented || state.isAIEditorPresented
        keyGrid.isUserInteractionEnabled = !panelOpen
        keyGrid.isHidden = panelOpen

        let rows = KeyboardLayout.rows(
            mode: state.mode,
            shift: state.shift,
            lastLetterMode: state.lastLetterMode,
            needsInputModeSwitchKey: state.needsInputModeSwitchKey,
            returnKeyLabel: state.returnKeyLabel
        )
        let scheme: ColorScheme = traitCollection.userInterfaceStyle == .dark ? .dark : .light
        keyGrid.update(
            rows: rows,
            geometry: KeyGridGeometry(
                horizontalPadding: 3,
                topInset: topInset,
                rowHeight: rowHeight,
                verticalGap: verticalGap,
                horizontalGap: horizontalGap
            ),
            colorScheme: scheme
        )
    }

    private func longPressVariantLabel(for key: KeyDefinition) -> String? {
        guard key.kind == .character else { return nil }
        switch state.mode {
        case .hangul:
            guard let shifted = key.shiftedLabel, shifted != key.label else { return nil }
            return shifted
        case .numbers, .symbols:
            return key.label == "." ? "…" : nil
        case .english:
            return nil
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        coordinator?.pruneExpiredContext()
        syncSettings()
        syncTraits()
        syncLastContext()
        if state.isSettingsPresented {
            refreshProviderKeyStatuses()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        lightImpactFeedback.prepare()
        selectionFeedback.prepare()
        MultitouchKeyGridView.prepareFeedback()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if state.isAIEditorPresented {
            closeAIEditor()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let targetHeight: CGFloat = traitCollection.verticalSizeClass == .compact ? 212 : 280
        if heightConstraint?.constant != targetHeight {
            heightConstraint?.constant = targetHeight
        }
        syncTraits()
        syncKeyGrid()
    }

    override func textWillChange(_ textInput: (any UITextInput)?) {
        super.textWillChange(textInput)
        guard !isInternalEdit else { return }
        composer.reset()
        resetDoubleSpaceTracking()
        coordinator?.notifyExternalContextChange()
        autoTranslate?.notifyExternalContextChange()
        updateAutoCapitalizationIfNeeded()
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        guard !isInternalEdit else { return }
        if state.isAIEditorPresented, coordinator?.isSensitiveInput == true {
            closeAIEditor()
        }
        let currentContext = textDocumentProxy.documentContextBeforeInput
        guard currentContext != lastContext else { return }
        if state.isAIEditorPresented {
            closeAIEditor()
        }
        composer.reset()
        resetDoubleSpaceTracking()
        coordinator?.notifyExternalContextChange()
        autoTranslate?.notifyExternalContextChange()
        lastContext = currentContext
        syncTraits()
        updateAutoCapitalizationIfNeeded(contextBeforeInput: currentContext)
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        guard !isInternalEdit else { return }
        if state.isAIEditorPresented, coordinator?.isSensitiveInput == true {
            closeAIEditor()
        }
        let currentContext = textDocumentProxy.documentContextBeforeInput
        guard currentContext != lastContext else { return }
        if state.isAIEditorPresented {
            closeAIEditor()
        }
        composer.reset()
        resetDoubleSpaceTracking()
        coordinator?.notifyExternalContextChange()
        autoTranslate?.notifyExternalContextChange()
        lastContext = currentContext
        updateAutoCapitalizationIfNeeded(contextBeforeInput: currentContext)
    }

    private func syncSettings() {
        let settings = settingsStore.load()
        if state.autoCorrectEnabled != settings.autoCorrectEnabled {
            state.autoCorrectEnabled = settings.autoCorrectEnabled
        }
        if state.autoAssistMode != settings.autoAssistMode {
            state.autoAssistMode = settings.autoAssistMode
        }
        if state.autoTranslateLanguage != settings.autoTranslateLanguage {
            state.autoTranslateLanguage = settings.autoTranslateLanguage
        }
        refreshSelectedProvider(settings.selectedProvider)
        coordinator?.refreshSettings()
        coordinator?.reloadCorrector()
        autoTranslate?.isFullAccessEnabled = hasFullAccess
        autoTranslate?.refreshSettings()
        autoTranslate?.reloadTransformer()
        refreshProviderKeyStatuses()
    }

    private func refreshProviderState() {
        refreshSelectedProvider()
        refreshProviderKeyStatuses()
    }

    private func refreshSelectedProvider(_ provider: CorrectionProvider? = nil) {
        let selected = provider ?? settingsStore.load().selectedProvider
        if state.selectedProvider != selected {
            state.selectedProvider = selected
        }
    }

    private func refreshProviderKeyStatuses() {
        let geminiStatus = APIKeyResolver.statusText(
            for: .gemini,
            keyStore: keyStore,
            bundledLabel: "기본 키"
        )
        if state.geminiKeyStatus != geminiStatus {
            state.geminiKeyStatus = geminiStatus
        }
        let openAIStatus = APIKeyResolver.statusText(
            for: .openai,
            keyStore: keyStore,
            bundledLabel: "기본 키"
        )
        if state.openAIKeyStatus != openAIStatus {
            state.openAIKeyStatus = openAIStatus
        }
        let claudeStatus = APIKeyResolver.statusText(
            for: .claude,
            keyStore: keyStore,
            bundledLabel: "기본 키"
        )
        if state.claudeKeyStatus != claudeStatus {
            state.claudeKeyStatus = claudeStatus
        }
        let demoMode = ReviewDemoCode.isActive(keyStore: keyStore)
        if state.isDemoMode != demoMode {
            state.isDemoMode = demoMode
        }
        let appleAvailability = SentenceCorrectorFactory.appleIntelligenceAvailability()
        if state.appleAvailability != appleAvailability {
            state.appleAvailability = appleAvailability
        }
        refreshAIReadiness()
    }

    private func refreshAIReadiness() {
        let selected = settingsStore.load().selectedProvider
        let demoMode = state.isDemoMode
        let hasKey: Bool
        if demoMode {
            hasKey = true
        } else if selected == .appleIntelligence {
            hasKey = true
        } else {
            hasKey = APIKeyResolver.resolveKey(for: selected, keyStore: keyStore) != nil
        }
        let readiness = AIReadiness.evaluate(
            provider: demoMode ? .managedProxy : selected,
            consent: consentStore.status(),
            hasKey: hasKey,
            appleAvailability: state.appleAvailability,
            demoActive: demoMode
        )
        if state.aiReadiness != readiness {
            state.aiReadiness = readiness
        }
    }

    private func toggleSettingsPanel() {
        if state.isSettingsPresented {
            state.isSettingsPresented = false
            state.settingsMessage = nil
        } else {
            if state.isAIEditorPresented {
                aiEditorModel.close()
                state.isAIEditorPresented = false
            }
            state.isSettingsPresented = true
            state.settingsMessage = nil
            refreshProviderState()
        }
    }

    private func toggleAIEditor() {
        if state.isAIEditorPresented {
            closeAIEditor()
            performLightImpactHaptic()
            return
        }
        if state.isSettingsPresented {
            state.isSettingsPresented = false
            state.settingsMessage = nil
        }
        flushComposer()
        coordinator?.cancel()
        autoTranslate?.cancel()
        state.isAIEditorPresented = true
        if !hasFullAccess {
            aiEditorModel.openBlocked(message: "AI 편집기는 전체 접근을 허용해야 사용할 수 있어요")
        } else if coordinator?.isSensitiveInput == true {
            aiEditorModel.openBlocked(message: "보안 입력창에서는 AI 편집기를 사용할 수 없어요")
        } else if let hint = state.aiReadiness.keyboardHint {
            aiEditorModel.openBlocked(message: hint)
        } else if let target = coordinator?.aiEditorTarget() {
            let hints = coordinator?.aiEditorHints()
            let transformer = coordinator?.makeAIEditorTransformer()
                ?? UnavailableSentenceCorrector(availability: .unsupportedOS)
            aiEditorModel.open(target: target, hints: hints, transformer: transformer)
        } else {
            aiEditorModel.openBlocked(message: "편집할 문장이 없어요. 먼저 문장을 입력해 주세요.")
        }
        performLightImpactHaptic()
    }

    private func closeAIEditor() {
        aiEditorModel.close()
        state.isAIEditorPresented = false
    }

    private func applyAIEditor() {
        guard let target = aiEditorModel.target,
              case let .result(transformed) = aiEditorModel.phase else {
            return
        }
        let applied = coordinator?.applyAIEditorResult(
            target: target,
            transformed: transformed
        ) ?? false
        if applied {
            closeAIEditor()
            performLightImpactHaptic()
        } else {
            aiEditorModel.showMessage("입력 내용이 바뀌어서 적용하지 않았어요")
        }
    }

    private func selectProvider(_ provider: CorrectionProvider) {
        settingsStore.setSelectedProvider(provider)
        coordinator?.reloadCorrector()
        refreshProviderState()
        state.settingsMessage = "\(provider.displayName) 선택됨"
        performLightImpactHaptic()
    }

    private func saveClipboardKey(for provider: CorrectionProvider) {
        guard hasFullAccess else {
            state.settingsMessage = "전체 접근을 허용해야 클립보드를 읽을 수 있습니다"
            return
        }
        guard let raw = UIPasteboard.general.string else {
            state.settingsMessage = "클립보드에 텍스트가 없습니다"
            return
        }
        let candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else {
            state.settingsMessage = "클립보드가 비어 있습니다"
            return
        }
        guard !candidate.contains(where: { $0.isWhitespace }), candidate.count >= 8 else {
            state.settingsMessage = "클립보드 내용이 API 키 형식이 아닙니다"
            return
        }
        do {
            if ReviewDemoCode.matches(candidate) {
                guard let demoCode = ReviewDemoCode.normalizedCode(candidate) else {
                    state.settingsMessage = "클립보드 내용이 API 키 형식이 아닙니다"
                    return
                }
                try keyStore.saveKey(demoCode, for: .managedProxy)
                coordinator?.reloadCorrector()
                refreshProviderState()
                state.settingsMessage = ReviewDemoCode.statusText
            } else {
                try keyStore.saveKey(candidate, for: provider)
                if ReviewDemoCode.isActive(keyStore: keyStore) {
                    try keyStore.deleteKey(for: .managedProxy)
                }
                coordinator?.reloadCorrector()
                refreshProviderState()
                state.settingsMessage = "\(provider.shortName) 키 저장됨"
            }
            performLightImpactHaptic()
        } catch {
            state.settingsMessage = error.localizedDescription
        }
    }

    private func deleteSelectedProviderKey() {
        let provider = settingsStore.load().selectedProvider
        if ReviewDemoCode.isActive(keyStore: keyStore) {
            do {
                try keyStore.deleteKey(for: .managedProxy)
                try? keyStore.deleteKey(for: provider)
                coordinator?.reloadCorrector()
                refreshProviderState()
                state.settingsMessage = "심사용 데모 코드 삭제됨"
                performLightImpactHaptic()
            } catch {
                state.settingsMessage = error.localizedDescription
            }
            return
        }
        guard provider.apiKeyAccount != nil else {
            state.settingsMessage = "Apple은 저장된 API 키가 없습니다"
            return
        }
        do {
            try keyStore.deleteKey(for: provider)
            coordinator?.reloadCorrector()
            refreshProviderState()
            state.settingsMessage = "\(provider.shortName) 키 삭제됨"
            performLightImpactHaptic()
        } catch {
            state.settingsMessage = error.localizedDescription
        }
    }

    private func syncTraits() {
        let switchKey = needsInputModeSwitchKey
        if state.needsInputModeSwitchKey != switchKey {
            state.needsInputModeSwitchKey = switchKey
        }
        if state.isFullAccessEnabled != hasFullAccess {
            state.isFullAccessEnabled = hasFullAccess
        }
        autoTranslate?.isFullAccessEnabled = hasFullAccess
        if state.isAIEditorPresented, coordinator?.isSensitiveInput == true {
            closeAIEditor()
        }
        let presentation = returnPresentation(for: currentReturnKeyType())
        if state.returnKeyLabel != presentation.label {
            state.returnKeyLabel = presentation.label
        }
        if state.returnKeyIsBlue != presentation.isBlue {
            state.returnKeyIsBlue = presentation.isBlue
        }
        updateAutoCapitalizationIfNeeded()
    }

    private func syncLastContext() {
        lastContext = textDocumentProxy.documentContextBeforeInput
    }

    private func resetDoubleSpaceTracking() {
        lastSpaceTap = nil
        lastSpaceWasPlainInsertion = false
    }

    private func performLightImpactHaptic() {
        lightImpactFeedback.prepare()
        lightImpactFeedback.impactOccurred()
    }

    private func performInternalEdit(_ operation: () -> Void) {
        isInternalEdit = true
        operation()
        isInternalEdit = false
        syncLastContext()
    }

    private func applyComposerDelta(_ delta: ComposerDelta) {
        guard delta.deleteCount > 0 || !delta.insertText.isEmpty else { return }
        performInternalEdit {
            if delta.deleteCount > 0 {
                for _ in 0..<delta.deleteCount {
                    textDocumentProxy.deleteBackward()
                }
            }
            if !delta.insertText.isEmpty {
                textDocumentProxy.insertText(delta.insertText)
            }
        }
    }

    private func flushComposer() {
        let delta = composer.flush()
        applyComposerDelta(delta)
    }

    private func handleKey(_ key: KeyDefinition) {
        switch key.kind {
        case .character:
            handleCharacter(key)
        case .shift:
            handleShiftTap()
        case .backspace:
            handleBackspace()
        case .modeSwitch:
            handleModeSwitch(key)
        case .globe:
            handleGlobeTap()
        case .space:
            handleSpace()
        case .returnKey:
            handleReturn()
        }
    }

    private func handleCharacter(_ key: KeyDefinition) {
        guard let input = key.asciiInput else { return }
        let text = String(input)
        resetDoubleSpaceTracking()

        switch state.mode {
        case .hangul:
            let delta = composer.process(input)
            applyComposerDelta(delta)
            notifyAssistKeystroke(text)
            advanceShiftIfNeeded()
        case .english:
            performInternalEdit {
                textDocumentProxy.insertText(text)
            }
            notifyAssistKeystroke(text)
            advanceShiftIfNeeded()
            updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)
        case .numbers, .symbols:
            performInternalEdit {
                textDocumentProxy.insertText(text)
            }
            notifyAssistKeystroke(text)
        }
    }

    private func handleKeyLongPress(_ key: KeyDefinition) {
        guard key.kind == .character else { return }

        if state.mode == .hangul,
           let shifted = key.shiftedLabel,
           shifted != key.label,
           let input = key.asciiInput {
            let uppercased = String(input).uppercased()
            guard let variantInput = uppercased.first else { return }
            if let undoDelta = composer.backspace() {
                applyComposerDelta(undoDelta)
            }
            let delta = composer.process(variantInput)
            applyComposerDelta(delta)
            notifyAssistKeystroke(String(variantInput))
            advanceShiftIfNeeded()
            resetDoubleSpaceTracking()
            performLightImpactHaptic()
            return
        }

        if (state.mode == .numbers || state.mode == .symbols), key.label == "." {
            // The base "." is committed on touch-down, and autocorrect may run
            // before the long press. Only replace it if it is still there.
            guard textDocumentProxy.documentContextBeforeInput?.hasSuffix(".") == true else { return }
            performInternalEdit {
                textDocumentProxy.deleteBackward()
                textDocumentProxy.insertText("…")
            }
            notifyAssistKeystroke("…")
            resetDoubleSpaceTracking()
            updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)
            performLightImpactHaptic()
        }
    }

    private func handleShiftTap() {
        let transition = ShiftBehavior.nextState(
            current: state.shift,
            lastShiftTap: state.lastShiftTap,
            now: Date()
        )
        state.shift = transition.state
        state.lastShiftTap = transition.lastShiftTap
        resetDoubleSpaceTracking()
    }

    private func advanceShiftIfNeeded() {
        if shiftFingerDown {
            typedWhileShiftHeld = true
            return
        }
        if state.shift == .once {
            state.shift = .off
            state.lastShiftTap = nil
        }
    }

    private func endShiftHold() {
        shiftFingerDown = false
        if typedWhileShiftHeld, state.shift == .once {
            state.shift = .off
            state.lastShiftTap = nil
        }
        typedWhileShiftHeld = false
    }

    private func handleBackspace() {
        if let delta = composer.backspace() {
            applyComposerDelta(delta)
        } else {
            performInternalEdit {
                textDocumentProxy.deleteBackward()
            }
        }
        notifyAssistKeystroke("")
        resetDoubleSpaceTracking()
        updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)
    }

    private func handleBackspaceRepeatBegan() {
        flushComposer()
        resetDoubleSpaceTracking()
    }

    private func handleBackspaceRepeat(accelerated: Bool) {
        if accelerated {
            let count = BackwardDeletion.wordDeleteCount(
                contextBeforeInput: textDocumentProxy.documentContextBeforeInput
            )
            guard count > 0 else {
                notifyAssistKeystroke("")
                return
            }
            performInternalEdit {
                for _ in 0..<count {
                    textDocumentProxy.deleteBackward()
                }
            }
        } else if let delta = composer.backspace() {
            applyComposerDelta(delta)
        } else {
            performInternalEdit {
                textDocumentProxy.deleteBackward()
            }
        }
        notifyAssistKeystroke("")
        updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)
    }

    private func handleModeSwitch(_ key: KeyDefinition) {
        flushComposer()
        resetDoubleSpaceTracking()

        switch state.mode {
        case .hangul, .english:
            if key.label == "123" {
                state.mode = .numbers
            } else if key.label == "한/A" {
                toggleLetterMode()
            }
        case .numbers:
            if key.label == "#+=" {
                state.mode = .symbols
            } else {
                returnToLastLetterMode()
            }
        case .symbols:
            if key.label == "123" {
                state.mode = .numbers
            } else {
                returnToLastLetterMode()
            }
        }

        if state.shift != .locked {
            state.shift = .off
            state.lastShiftTap = nil
        }
        updateAutoCapitalizationIfNeeded()
    }

    private func toggleLetterMode() {
        if state.mode == .hangul {
            state.mode = .english
            state.lastLetterMode = .english
        } else {
            state.mode = .hangul
            state.lastLetterMode = .hangul
        }
    }

    private func returnToLastLetterMode() {
        state.mode = state.lastLetterMode == .english ? .english : .hangul
    }

    private func handleSpace() {
        let wasNonLetterMode = !state.mode.isLetterMode
        flushComposer()

        let now = Date()
        if DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: textDocumentProxy.documentContextBeforeInput,
            lastSpaceTap: lastSpaceTap,
            now: now,
            lastSpaceWasPlainInsertion: lastSpaceWasPlainInsertion
        ) {
            performInternalEdit {
                textDocumentProxy.deleteBackward()
                textDocumentProxy.insertText(". ")
            }
            notifyAssistKeystroke(".")
            resetDoubleSpaceTracking()
            if wasNonLetterMode {
                returnToLastLetterMode()
            }
            updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)
            return
        }

        performInternalEdit {
            textDocumentProxy.insertText(" ")
        }
        notifyAssistKeystroke(" ")
        lastSpaceTap = now
        lastSpaceWasPlainInsertion = true
        if wasNonLetterMode {
            returnToLastLetterMode()
        }
        updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)
    }

    private func handleReturn() {
        let wasNonLetterMode = !state.mode.isLetterMode
        flushComposer()
        performInternalEdit {
            textDocumentProxy.insertText("\n")
        }
        notifyAssistKeystroke("\n")
        if state.shift == .once {
            state.shift = .off
            state.lastShiftTap = nil
        }
        resetDoubleSpaceTracking()
        if wasNonLetterMode {
            returnToLastLetterMode()
        }
        updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)
    }

    private func handleSpacePressBegan() {
        trackpad = CursorTrackpad()
        lastSpaceDragTranslation = 0
        isTrackpadModeActive = false
        if state.isTrackpadActive {
            state.isTrackpadActive = false
        }
    }

    private func enterTrackpadMode() {
        guard !isTrackpadModeActive else { return }
        isTrackpadModeActive = true
        state.isTrackpadActive = true
        flushComposer()
        composer.reset()
        resetDoubleSpaceTracking()
        trackpad = CursorTrackpad()
        performLightImpactHaptic()
    }

    private func handleSpaceDragChanged(translation: CGSize) {
        let currentX = translation.width
        let deltaX = currentX - lastSpaceDragTranslation
        lastSpaceDragTranslation = currentX

        guard isTrackpadModeActive else { return }

        let steps = trackpad.consume(translationX: deltaX)
        guard steps != 0 else { return }

        performInternalEdit {
            textDocumentProxy.adjustTextPosition(byCharacterOffset: steps)
        }
        composer.reset()
        resetDoubleSpaceTracking()
        coordinator?.notifyExternalContextChange()
        autoTranslate?.notifyExternalContextChange()
        updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)

        selectionFeedback.prepare()
        for _ in 0..<abs(steps) {
            selectionFeedback.selectionChanged()
        }
    }

    private func handleSpacePressEnded() {
        isTrackpadModeActive = false
        if state.isTrackpadActive {
            state.isTrackpadActive = false
        }
        trackpad = CursorTrackpad()
        lastSpaceDragTranslation = 0
    }

    private func handleUndo() {
        composer.reset()
        coordinator?.undo()
        autoTranslate?.acknowledgeUndo()
        resetDoubleSpaceTracking()
        updateAutoCapitalizationIfNeeded(contextBeforeInput: lastContext)
    }

    private func handleManualCorrection() {
        flushComposer()
        resetDoubleSpaceTracking()
        guard hasFullAccess else {
            coordinator?.reportUnavailable("AI 기능은 전체 접근을 허용해야 사용할 수 있어요")
            return
        }
        if state.autoAssistMode == .translate {
            coordinator?.cancel()
            coordinator?.discardUndo()
            autoTranslate?.requestManualTranslation()
        } else {
            coordinator?.requestManualCorrection()
        }
    }

    private func notifyAssistKeystroke(_ text: String) {
        guard hasFullAccess else {
            coordinator?.cancel()
            autoTranslate?.cancel()
            return
        }
        coordinator?.handleKeystroke(text)
        autoTranslate?.handleKeystroke(text)
    }

    private func cycleAutoAssistMode() {
        let next = settingsStore.cycleAutoAssistMode()
        state.autoAssistMode = next
        state.autoCorrectEnabled = next == .correct
        state.autoTranslateLanguage = settingsStore.load().autoTranslateLanguage
        coordinator?.refreshSettings()
        autoTranslate?.refreshSettings()
        if next != .correct {
            coordinator?.cancel()
        }
        if next != .translate {
            autoTranslate?.cancel()
        }
        performLightImpactHaptic()
    }

    private func selectAutoAssistMode(_ mode: AutoAssistMode) {
        settingsStore.setAutoAssistMode(mode)
        state.autoAssistMode = mode
        state.autoCorrectEnabled = mode == .correct
        coordinator?.refreshSettings()
        autoTranslate?.refreshSettings()
        if mode != .correct {
            coordinator?.cancel()
        }
        if mode != .translate {
            autoTranslate?.cancel()
        }
        performLightImpactHaptic()
    }

    private func selectAutoTranslateLanguage(_ language: TranslationLanguage) {
        settingsStore.setAutoTranslateLanguage(language)
        state.autoTranslateLanguage = language
        autoTranslate?.refreshSettings()
        autoTranslate?.cancel()
        performLightImpactHaptic()
    }

    private func handleGlobeTap() {
        resetDoubleSpaceTracking()
        advanceToNextInputMode()
    }

    private func handleGlobeLongPress() {
        resetDoubleSpaceTracking()
        handleInputModeList(from: view, with: UIEvent())
    }

    private func updateAutoCapitalizationIfNeeded() {
        updateAutoCapitalizationIfNeeded(
            contextBeforeInput: textDocumentProxy.documentContextBeforeInput
        )
    }

    private func updateAutoCapitalizationIfNeeded(contextBeforeInput: String?) {
        guard state.mode == .english else { return }
        let mode = autoCapitalizationMode()
        let shouldCapitalize = AutoCapitalization.shouldCapitalize(
            contextBeforeInput: contextBeforeInput,
            mode: mode
        )
        guard shouldCapitalize else { return }
        if state.shift == .off {
            state.shift = .once
        }
    }

    private func autoCapitalizationMode() -> AutoCapitalizationMode {
        guard let type = textDocumentProxy.autocapitalizationType else {
            return .sentences
        }
        switch type {
        case .none:
            return .none
        case .words:
            return .words
        case .sentences:
            return .sentences
        case .allCharacters:
            return .allCharacters
        @unknown default:
            return .sentences
        }
    }

    private func currentReturnKeyType() -> UIReturnKeyType {
        resolvedReturnKeyType(textDocumentProxy.returnKeyType)
    }

    private func resolvedReturnKeyType(_ type: UIReturnKeyType) -> UIReturnKeyType {
        type
    }

    private func resolvedReturnKeyType(_ type: UIReturnKeyType?) -> UIReturnKeyType {
        type ?? .default
    }

    private func returnPresentation(for type: UIReturnKeyType) -> (label: String, isBlue: Bool) {
        switch type {
        case .done:
            return ("완료", false)
        case .go:
            return ("이동", true)
        case .google:
            return ("검색", true)
        case .join:
            return ("가입", false)
        case .next:
            return ("다음", false)
        case .route:
            return ("길찾기", false)
        case .search:
            return ("검색", true)
        case .send:
            return ("보내기", true)
        case .yahoo:
            return ("검색", true)
        case .emergencyCall:
            return ("긴급", false)
        case .continue:
            return ("계속", false)
        case .default:
            return ("리턴", false)
        @unknown default:
            return ("리턴", false)
        }
    }
}
