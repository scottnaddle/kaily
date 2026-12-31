import CoreGraphics
import HangulKeyboardCore

enum HangulLayout {
    private struct ShiftedEntry {
        let label: String
        let shiftedLabel: String
        let ascii: Character
        let shiftedAscii: Character
    }

    private static let row1: [ShiftedEntry] = [
        ShiftedEntry(label: "ㅂ", shiftedLabel: "ㅃ", ascii: "q", shiftedAscii: "Q"),
        ShiftedEntry(label: "ㅈ", shiftedLabel: "ㅉ", ascii: "w", shiftedAscii: "W"),
        ShiftedEntry(label: "ㄷ", shiftedLabel: "ㄸ", ascii: "e", shiftedAscii: "E"),
        ShiftedEntry(label: "ㄱ", shiftedLabel: "ㄲ", ascii: "r", shiftedAscii: "R"),
        ShiftedEntry(label: "ㅅ", shiftedLabel: "ㅆ", ascii: "t", shiftedAscii: "T"),
        ShiftedEntry(label: "ㅛ", shiftedLabel: "ㅛ", ascii: "y", shiftedAscii: "y"),
        ShiftedEntry(label: "ㅕ", shiftedLabel: "ㅕ", ascii: "u", shiftedAscii: "u"),
        ShiftedEntry(label: "ㅑ", shiftedLabel: "ㅑ", ascii: "i", shiftedAscii: "i"),
        ShiftedEntry(label: "ㅐ", shiftedLabel: "ㅒ", ascii: "o", shiftedAscii: "O"),
        ShiftedEntry(label: "ㅔ", shiftedLabel: "ㅖ", ascii: "p", shiftedAscii: "P")
    ]

    private static let row2: [(label: String, ascii: Character)] = [
        ("ㅁ", "a"),
        ("ㄴ", "s"),
        ("ㅇ", "d"),
        ("ㄹ", "f"),
        ("ㅎ", "g"),
        ("ㅗ", "h"),
        ("ㅓ", "j"),
        ("ㅏ", "k"),
        ("ㅣ", "l")
    ]

    private static let row3: [(label: String, ascii: Character)] = [
        ("ㅋ", "z"),
        ("ㅌ", "x"),
        ("ㅊ", "c"),
        ("ㅍ", "v"),
        ("ㅠ", "b"),
        ("ㅜ", "n"),
        ("ㅡ", "m")
    ]

    static func rows(
        shift: ShiftState,
        needsInputModeSwitchKey: Bool,
        returnKeyLabel: String
    ) -> [[KeyDefinition]] {
        let shifted = shift.isActive

        let firstRow = row1.map { entry in
            KeyDefinition(
                kind: .character,
                label: shifted ? entry.shiftedLabel : entry.label,
                shiftedLabel: entry.shiftedLabel,
                asciiInput: shifted ? entry.shiftedAscii : entry.ascii,
                widthMultiplier: 1.0
            )
        }

        let secondRow = row2.map { entry in
            KeyDefinition(
                kind: .character,
                label: entry.label,
                shiftedLabel: entry.label,
                asciiInput: entry.ascii,
                widthMultiplier: 1.0
            )
        }

        var thirdRow: [KeyDefinition] = [
            KeyDefinition(
                kind: .shift,
                label: shift == .locked ? "⇪" : "⇧",
                widthMultiplier: 1.4
            )
        ]
        thirdRow.append(contentsOf: row3.map { entry in
            KeyDefinition(
                kind: .character,
                label: entry.label,
                shiftedLabel: entry.label,
                asciiInput: entry.ascii,
                widthMultiplier: 1.0
            )
        })
        thirdRow.append(
            KeyDefinition(
                kind: .backspace,
                label: "⌫",
                widthMultiplier: 1.4
            )
        )

        var fourthRow: [KeyDefinition] = [
            KeyDefinition(
                kind: .modeSwitch,
                label: "123",
                widthMultiplier: 1.2
            )
        ]
        if needsInputModeSwitchKey {
            fourthRow.append(
                KeyDefinition(
                    kind: .globe,
                    label: "🌐",
                    widthMultiplier: 1.0
                )
            )
        } else {
            fourthRow.append(
                KeyDefinition(
                    kind: .modeSwitch,
                    label: "한/A",
                    widthMultiplier: 1.0
                )
            )
        }
        fourthRow.append(
            KeyDefinition(
                kind: .space,
                label: "한글",
                widthMultiplier: 4.5
            )
        )
        fourthRow.append(
            KeyDefinition(
                kind: .returnKey,
                label: returnKeyLabel,
                widthMultiplier: 1.6
            )
        )

        return [firstRow, secondRow, thirdRow, fourthRow]
    }
}
