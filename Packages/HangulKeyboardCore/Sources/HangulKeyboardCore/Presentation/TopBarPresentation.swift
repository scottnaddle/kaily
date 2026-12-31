import Foundation

public enum TopBarMiddleSlot: Equatable, Sendable {
    case undo
    case translatedUndo(String)
    case translating(String)
    case status(String)
    case empty
}

public enum TopBarAIShortTap: Equatable, Sendable {
    case closeEditor
    case correct
    case translate
    case openEditor
    case none
}

/// Layout decisions for the unified keyboard TopBar.
public enum TopBarPresentation: Sendable {
    public static let translatingStatus = "번역 중…"
    public static let translateIdleHint = "문장 끝에서 자동 번역"
    public static let correctIdleHint = "문장 끝에서 자동 교정"

    public static func translatedStatus(language: TranslationLanguage) -> String {
        "\(language.emoji) 번역됨"
    }

    public static func idleHint(
        mode: AutoAssistMode,
        isFullAccessEnabled: Bool,
        readiness: AIReadiness = .ready
    ) -> String {
        if !isFullAccessEnabled {
            return "전체 접근을 허용하면 설정이 동기화됩니다"
        }
        if let hint = readiness.keyboardHint {
            return hint
        }
        switch mode {
        case .correct:
            return correctIdleHint
        case .translate:
            return translateIdleHint
        case .off:
            return "수동 교정은 AI 버튼으로 실행"
        }
    }

    public static func middleSlot(
        canUndo: Bool,
        isTranslating: Bool,
        translatedStatus: String?,
        statusPreview: String
    ) -> TopBarMiddleSlot {
        if canUndo {
            if let translatedStatus, !translatedStatus.isEmpty {
                return .translatedUndo(translatedStatus)
            }
            return .undo
        }
        if isTranslating {
            return .translating(translatingStatus)
        }
        let trimmed = statusPreview.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return .status(trimmed)
        }
        return .empty
    }

    public static func aiShortTap(
        isAIEditorPresented: Bool,
        isUnavailable: Bool,
        isCorrecting: Bool,
        autoAssistMode: AutoAssistMode = .correct,
        isTranslating: Bool = false
    ) -> TopBarAIShortTap {
        if isAIEditorPresented {
            return .closeEditor
        }
        if isUnavailable {
            return .openEditor
        }
        if isCorrecting || isTranslating {
            return .none
        }
        if autoAssistMode == .translate {
            return .translate
        }
        return .correct
    }
}
