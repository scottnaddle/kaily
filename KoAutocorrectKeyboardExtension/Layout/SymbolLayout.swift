import CoreGraphics

enum SymbolLayout {
    private static let numberRow1 = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    private static let numberRow2 = ["-", "/", ":", ";", "(", ")", "₩", "&", "@", "\""]
    private static let punctuationRow = [".", ",", "?", "!", "'"]

    private static let symbolRow1 = ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]
    private static let symbolRow2 = ["_", "\\", "|", "~", "<", ">", "$", "€", "£", "·"]

    static func rows(
        for mode: KeyboardMode,
        lastLetterMode: KeyboardMode,
        needsInputModeSwitchKey: Bool,
        returnKeyLabel: String
    ) -> [[KeyDefinition]] {
        switch mode {
        case .symbols:
            return symbolPage(
                lastLetterMode: lastLetterMode,
                needsInputModeSwitchKey: needsInputModeSwitchKey,
                returnKeyLabel: returnKeyLabel
            )
        default:
            return numberPage(
                lastLetterMode: lastLetterMode,
                needsInputModeSwitchKey: needsInputModeSwitchKey,
                returnKeyLabel: returnKeyLabel
            )
        }
    }

    private static func numberPage(
        lastLetterMode: KeyboardMode,
        needsInputModeSwitchKey: Bool,
        returnKeyLabel: String
    ) -> [[KeyDefinition]] {
        let firstRow = characterRow(numberRow1)
        let secondRow = characterRow(numberRow2)

        var thirdRow: [KeyDefinition] = [
            KeyDefinition(
                kind: .modeSwitch,
                label: "#+=",
                widthMultiplier: 1.4
            )
        ]
        thirdRow.append(contentsOf: characterRow(punctuationRow))
        thirdRow.append(
            KeyDefinition(
                kind: .backspace,
                label: "⌫",
                widthMultiplier: 1.4
            )
        )

        return [
            firstRow,
            secondRow,
            thirdRow,
            bottomRow(
                lastLetterMode: lastLetterMode,
                needsInputModeSwitchKey: needsInputModeSwitchKey,
                returnKeyLabel: returnKeyLabel
            )
        ]
    }

    private static func symbolPage(
        lastLetterMode: KeyboardMode,
        needsInputModeSwitchKey: Bool,
        returnKeyLabel: String
    ) -> [[KeyDefinition]] {
        let firstRow = characterRow(symbolRow1)
        let secondRow = characterRow(symbolRow2)

        var thirdRow: [KeyDefinition] = [
            KeyDefinition(
                kind: .modeSwitch,
                label: "123",
                widthMultiplier: 1.4
            )
        ]
        thirdRow.append(contentsOf: characterRow(punctuationRow))
        thirdRow.append(
            KeyDefinition(
                kind: .backspace,
                label: "⌫",
                widthMultiplier: 1.4
            )
        )

        return [
            firstRow,
            secondRow,
            thirdRow,
            bottomRow(
                lastLetterMode: lastLetterMode,
                needsInputModeSwitchKey: needsInputModeSwitchKey,
                returnKeyLabel: returnKeyLabel
            )
        ]
    }

    private static func characterRow(_ labels: [String]) -> [KeyDefinition] {
        labels.compactMap { label in
            guard let character = label.first, label.count == 1 else { return nil }
            return KeyDefinition(
                kind: .character,
                label: label,
                shiftedLabel: label,
                asciiInput: character,
                widthMultiplier: 1.0
            )
        }
    }

    private static func bottomRow(
        lastLetterMode: KeyboardMode,
        needsInputModeSwitchKey: Bool,
        returnKeyLabel: String
    ) -> [KeyDefinition] {
        var row: [KeyDefinition] = [
            KeyDefinition(
                kind: .modeSwitch,
                label: lastLetterMode == .hangul ? "한글" : "ABC",
                widthMultiplier: 1.2
            )
        ]
        if needsInputModeSwitchKey {
            row.append(
                KeyDefinition(
                    kind: .globe,
                    label: "🌐",
                    widthMultiplier: 1.0
                )
            )
        }
        row.append(
            KeyDefinition(
                kind: .space,
                label: "space",
                widthMultiplier: 4.5
            )
        )
        row.append(
            KeyDefinition(
                kind: .returnKey,
                label: returnKeyLabel,
                widthMultiplier: 1.6
            )
        )
        return row
    }
}
