import CoreGraphics
import HangulKeyboardCore

enum QwertyLayout {
    private static let row1 = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    private static let row2 = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    private static let row3 = ["z", "x", "c", "v", "b", "n", "m"]

    static func rows(
        shift: ShiftState,
        needsInputModeSwitchKey: Bool,
        returnKeyLabel: String
    ) -> [[KeyDefinition]] {
        let uppercase = shift.isActive

        let firstRow = row1.map { letter in
            letterKey(letter, uppercase: uppercase)
        }

        let secondRow = row2.map { letter in
            letterKey(letter, uppercase: uppercase)
        }

        var thirdRow: [KeyDefinition] = [
            KeyDefinition(
                kind: .shift,
                label: shift == .locked ? "⇪" : "⇧",
                widthMultiplier: 1.4
            )
        ]
        thirdRow.append(contentsOf: row3.map { letter in
            letterKey(letter, uppercase: uppercase)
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
                label: "space",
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

    private static func letterKey(_ letter: String, uppercase: Bool) -> KeyDefinition {
        let lower = letter.lowercased()
        let upper = letter.uppercased()
        let label = uppercase ? upper : lower
        let input = Character(uppercase ? upper : lower)
        return KeyDefinition(
            kind: .character,
            label: label,
            shiftedLabel: upper,
            asciiInput: input,
            widthMultiplier: 1.0
        )
    }
}
