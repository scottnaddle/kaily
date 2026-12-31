import Foundation
import HangulKeyboardCore

enum KeyboardMode: Equatable, Sendable {
    case hangul
    case english
    case numbers
    case symbols

    var isLetterMode: Bool {
        self == .hangul || self == .english
    }
}

enum KeyboardLayout {
    static func rows(
        mode: KeyboardMode,
        shift: ShiftState,
        lastLetterMode: KeyboardMode,
        needsInputModeSwitchKey: Bool,
        returnKeyLabel: String
    ) -> [[KeyDefinition]] {
        switch mode {
        case .hangul:
            return HangulLayout.rows(
                shift: shift,
                needsInputModeSwitchKey: needsInputModeSwitchKey,
                returnKeyLabel: returnKeyLabel
            )
        case .english:
            return QwertyLayout.rows(
                shift: shift,
                needsInputModeSwitchKey: needsInputModeSwitchKey,
                returnKeyLabel: returnKeyLabel
            )
        case .numbers, .symbols:
            return SymbolLayout.rows(
                for: mode,
                lastLetterMode: lastLetterMode,
                needsInputModeSwitchKey: needsInputModeSwitchKey,
                returnKeyLabel: returnKeyLabel
            )
        }
    }
}
