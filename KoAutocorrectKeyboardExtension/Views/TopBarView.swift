import HangulKeyboardCore
import SwiftUI

struct TopBarView: View {
    private struct StatusPresentation {
        let dotColor: Color
        let preview: String
        let previewIsDimmed: Bool
        let isUnavailable: Bool
    }

    @ObservedObject var coordinator: CorrectionCoordinator
    @ObservedObject var autoTranslate: AutoTranslateController
    let autoAssistMode: AutoAssistMode
    let autoTranslateLanguage: TranslationLanguage
    let isFullAccessEnabled: Bool
    let onUndo: @MainActor () -> Void
    let onCorrect: @MainActor () -> Void
    let onToggleAuto: @MainActor () -> Void
    var activeProvider: CorrectionProvider = .gemini
    var aiReadiness: AIReadiness = .ready
    var isSettingsPresented: Bool = false
    var isAIEditorPresented: Bool = false
    var onToggleSettings: @MainActor () -> Void = {}
    var onToggleAIEditor: @MainActor () -> Void = {}

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var portraitFontSize: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var landscapeFontSize: CGFloat = 13
    @State private var pulse = false
    @State private var aiButtonPressed = false
    @State private var aiButtonDidLongPress = false

    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    private var toolbarFontSize: CGFloat {
        min(isLandscape ? landscapeFontSize : portraitFontSize, isLandscape ? 16 : 17)
    }

    private var capsuleHeight: CGFloat {
        isLandscape ? 28 : 30
    }

    private var chromeAnimation: Animation {
        KeyboardMotion.chrome(reduceMotion: reduceMotion)
    }

    private var middleSlotValue: TopBarMiddleSlot {
        TopBarPresentation.middleSlot(
            canUndo: coordinator.canUndo,
            isTranslating: autoTranslate.isTranslating,
            translatedStatus: translatedMiddleStatus,
            statusPreview: presentation.preview
        )
    }

    var body: some View {
        HStack(spacing: 6) {
            modeBadge
            middleSlot
            aiEditorButton
            settingsButton
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .animation(chromeAnimation, value: coordinator.canUndo)
        .animation(chromeAnimation, value: autoAssistMode)
        .animation(chromeAnimation, value: autoTranslate.status)
        .animation(chromeAnimation, value: coordinator.status)
        .task(id: isAssistBusy) {
            await updatePulse()
        }
    }

    @MainActor
    private func updatePulse() async {
        if isAssistBusy, !reduceMotion {
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.55)) {
                    pulse.toggle()
                }
                try? await Task.sleep(for: .milliseconds(550))
            }
        } else {
            pulse = false
        }
    }

    private var isCorrecting: Bool {
        switch coordinator.status {
        case .waiting, .correcting:
            return true
        default:
            return false
        }
    }

    private var isAssistBusy: Bool {
        isCorrecting || autoTranslate.isTranslating
    }

    private var modeBadge: some View {
        Button {
            onToggleAuto()
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(modeBadgeDotColor)
                    .frame(width: 6, height: 6)
                    .opacity(isAssistBusy && !reduceMotion ? (pulse ? 0.35 : 1) : 1)
                Text(autoAssistMode.compactToolbarLabel(language: autoTranslateLanguage))
                    .font(.system(size: toolbarFontSize, weight: .semibold))
                    .foregroundStyle(modeBadgeForeground)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 7)
            .frame(height: capsuleHeight)
            .background(
                Capsule()
                    .fill(modeBadgeDotColor.opacity(autoAssistMode == .off ? 0.08 : 0.14))
            )
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .layoutPriority(2)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(autoAssistMode.accessibilityLabel)
        .accessibilityValue(autoAssistMode == .translate ? autoTranslateLanguage.displayName : "")
        .accessibilityHint("탭하여 자동 교정, 자동 번역, 끔을 전환")
    }

    private var modeBadgeDotColor: Color {
        if isAssistBusy {
            return presentation.dotColor == .gray ? Color.blue : presentation.dotColor
        }
        if presentation.isUnavailable {
            return .orange
        }
        if case .failed = coordinator.status {
            return .red
        }
        if case .failed = autoTranslate.status {
            return .red
        }
        if case .corrected = coordinator.status {
            return .green
        }
        if case .translated = autoTranslate.status {
            return .green
        }
        switch autoAssistMode {
        case .correct:
            return Color.green.opacity(0.85)
        case .translate:
            return Color.accentColor
        case .off:
            return Color.secondary.opacity(0.5)
        }
    }

    private var modeBadgeForeground: Color {
        switch autoAssistMode {
        case .correct:
            return Color.green.opacity(0.95)
        case .translate:
            return Color.accentColor
        case .off:
            return Color.secondary
        }
    }

    @ViewBuilder
    private var middleSlot: some View {
        Group {
            switch middleSlotValue {
            case .undo:
                undoChip
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(KeyboardMotion.undoTransition(reduceMotion: reduceMotion))
            case .translatedUndo(let status):
                HStack(spacing: 6) {
                    Text(status)
                        .font(.system(size: toolbarFontSize, weight: .medium))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .truncationMode(.tail)
                    undoChip
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(KeyboardMotion.undoTransition(reduceMotion: reduceMotion))
            case .translating(let label):
                Text(label)
                    .font(.system(size: toolbarFontSize, weight: .medium))
                    .foregroundStyle(Color.secondary.opacity(pulse && !reduceMotion ? 0.4 : 0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .status(let text):
                Text(text)
                    .font(.system(size: toolbarFontSize))
                    .foregroundStyle(
                        presentation.previewIsDimmed
                            ? Color.secondary.opacity(0.65)
                            : Color.secondary
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .empty:
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .layoutPriority(0)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private var translatedMiddleStatus: String? {
        guard coordinator.canUndo else { return nil }
        if case let .translated(language) = autoTranslate.status {
            return TopBarPresentation.translatedStatus(language: language)
        }
        return nil
    }

    private var undoChip: some View {
        Button {
            onUndo()
        } label: {
            Text("↩ 원문")
                .font(.system(size: toolbarFontSize, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .frame(height: capsuleHeight)
                .background(
                    Capsule()
                        .fill(Color.accentColor.opacity(0.12))
                )
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .layoutPriority(1)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(isAIEditorPresented)
        .opacity(isAIEditorPresented ? 0.45 : 1)
        .accessibilityLabel("원문 되돌리기")
    }

    private var aiEditorButton: some View {
        HStack(spacing: 2) {
            Image(systemName: "sparkles")
            Text("AI")
        }
        .font(.system(size: toolbarFontSize, weight: .semibold))
        .foregroundStyle(aiButtonForeground)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 7)
        .frame(height: capsuleHeight)
        .background(
            Capsule()
                .fill(aiButtonFill)
        )
        .opacity(aiButtonOpacity)
        .scaleEffect((aiButtonPressed && !reduceMotion) ? 0.97 : 1)
        .contentShape(Capsule())
        .onTapGesture {
            if aiButtonDidLongPress {
                aiButtonDidLongPress = false
                return
            }
            handleAIShortTap()
        }
        .onLongPressGesture(minimumDuration: 0.35, pressing: { pressing in
            withAnimation(KeyboardMotion.press(reduceMotion: reduceMotion)) {
                aiButtonPressed = pressing
            }
            if !pressing, aiButtonDidLongPress {
                DispatchQueue.main.async {
                    aiButtonDidLongPress = false
                }
            }
        }, perform: {
            aiButtonDidLongPress = true
            onToggleAIEditor()
        })
        .layoutPriority(2)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("AI")
        .accessibilityValue(isAIEditorPresented ? "편집기 열림" : "편집기 닫힘")
        .accessibilityHint(aiButtonAccessibilityHint)
        .accessibilityAction {
            handleAIShortTap()
        }
        .accessibilityAction(named: "AI 편집기") {
            onToggleAIEditor()
        }
    }

    private var aiButtonHighlighted: Bool {
        isAIEditorPresented || isCorrecting || autoTranslate.isTranslating
    }

    private var aiButtonLooksDisabled: Bool {
        presentation.isUnavailable && !isAIEditorPresented && !isAssistBusy
    }

    private var aiButtonForeground: Color {
        if aiButtonHighlighted {
            return .white
        }
        if aiButtonLooksDisabled {
            return Color.secondary.opacity(0.55)
        }
        return Color.accentColor
    }

    private var aiButtonFill: Color {
        if aiButtonHighlighted {
            return Color.accentColor
        }
        if aiButtonLooksDisabled {
            return Color.secondary.opacity(0.08)
        }
        return Color.accentColor.opacity(0.12)
    }

    private var aiButtonOpacity: Double {
        if aiButtonLooksDisabled {
            return 0.7
        }
        return aiButtonPressed ? 0.82 : 1
    }

    private var aiButtonAccessibilityHint: String {
        if isAIEditorPresented {
            return "탭하여 키보드로 돌아가기"
        }
        if presentation.isUnavailable {
            return "탭하거나 길게 눌러 AI 편집기 열기"
        }
        if autoAssistMode == .translate {
            return "탭하여 바로 번역, 길게 눌러 AI 편집기 열기"
        }
        return "탭하여 바로 교정, 길게 눌러 AI 편집기 열기"
    }

    private func handleAIShortTap() {
        switch TopBarPresentation.aiShortTap(
            isAIEditorPresented: isAIEditorPresented,
            isUnavailable: presentation.isUnavailable,
            isCorrecting: isCorrecting,
            autoAssistMode: autoAssistMode,
            isTranslating: autoTranslate.isTranslating
        ) {
        case .closeEditor:
            onToggleAIEditor()
        case .correct, .translate:
            onCorrect()
        case .openEditor:
            onToggleAIEditor()
        case .none:
            break
        }
    }

    private var settingsButton: some View {
        TopBarSettingsButton(
            isSettingsPresented: isSettingsPresented,
            isLandscape: isLandscape,
            reduceMotion: reduceMotion,
            onTap: onToggleSettings
        )
        .frame(
            width: isLandscape ? 40 : 48,
            height: isLandscape ? 36 : 44
        )
        .layoutPriority(2)
        .fixedSize()
    }

    private var presentation: StatusPresentation {
        if autoAssistMode == .translate {
            switch autoTranslate.status {
            case .translating:
                return StatusPresentation(
                    dotColor: .blue,
                    preview: "",
                    previewIsDimmed: true,
                    isUnavailable: false
                )
            case .translated:
                return StatusPresentation(
                    dotColor: .green,
                    preview: "",
                    previewIsDimmed: false,
                    isUnavailable: false
                )
            case .skipped:
                return StatusPresentation(
                    dotColor: .gray,
                    preview: "번역할 내용이 없습니다",
                    previewIsDimmed: false,
                    isUnavailable: false
                )
            case .unavailable(let reason):
                return StatusPresentation(
                    dotColor: .orange,
                    preview: reason.isEmpty ? "번역 기능을 사용할 수 없습니다" : reason,
                    previewIsDimmed: false,
                    isUnavailable: true
                )
            case .failed(let reason):
                return StatusPresentation(
                    dotColor: .red,
                    preview: reason,
                    previewIsDimmed: false,
                    isUnavailable: false
                )
            case .idle:
                break
            }
        }

        switch coordinator.status {
        case .idle:
            return StatusPresentation(
                dotColor: .gray,
                preview: TopBarPresentation.idleHint(
                    mode: autoAssistMode,
                    isFullAccessEnabled: isFullAccessEnabled,
                    readiness: aiReadiness
                ),
                previewIsDimmed: false,
                isUnavailable: false
            )
        case .waiting:
            return StatusPresentation(
                dotColor: .blue,
                preview: "문장을 확인하는 중입니다",
                previewIsDimmed: true,
                isUnavailable: false
            )
        case .correcting:
            return StatusPresentation(
                dotColor: .blue,
                preview: "문장을 교정하고 있습니다",
                previewIsDimmed: true,
                isUnavailable: false
            )
        case .corrected:
            return StatusPresentation(
                dotColor: .green,
                preview: "",
                previewIsDimmed: false,
                isUnavailable: false
            )
        case .unchanged:
            return StatusPresentation(
                dotColor: .gray,
                preview: "교정할 내용이 없습니다",
                previewIsDimmed: false,
                isUnavailable: false
            )
        case .unavailable(let reason):
            return StatusPresentation(
                dotColor: .orange,
                preview: reason.isEmpty ? "교정 기능을 사용할 수 없습니다" : reason,
                previewIsDimmed: false,
                isUnavailable: true
            )
        case .failed(let reason):
            return StatusPresentation(
                dotColor: .red,
                preview: reason,
                previewIsDimmed: false,
                isUnavailable: false
            )
        }
    }
}
