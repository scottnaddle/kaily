import CoreGraphics
import Foundation
import HangulKeyboardCore

enum KeyKind: Equatable, Sendable {
    case character
    case shift
    case backspace
    case modeSwitch
    case globe
    case space
    case returnKey
}

struct KeyDefinition: Identifiable, Equatable, Sendable {
    let id: String
    let kind: KeyKind
    let label: String
    let shiftedLabel: String?
    let asciiInput: Character?
    let widthMultiplier: CGFloat

    init(
        id: String? = nil,
        kind: KeyKind,
        label: String,
        shiftedLabel: String? = nil,
        asciiInput: Character? = nil,
        widthMultiplier: CGFloat = 1.0
    ) {
        self.id = id ?? "\(kind)-\(label)-\(asciiInput.map(String.init) ?? "")"
        self.kind = kind
        self.label = label
        self.shiftedLabel = shiftedLabel
        self.asciiInput = asciiInput
        self.widthMultiplier = widthMultiplier
    }
}

extension KeyKind {
    var rowGeometryKind: KeyboardRowKeyKind {
        switch self {
        case .character:
            return .character
        case .shift:
            return .shift
        case .backspace:
            return .backspace
        case .modeSwitch:
            return .modeSwitch
        case .globe:
            return .globe
        case .space:
            return .space
        case .returnKey:
            return .returnKey
        }
    }
}

extension KeyDefinition {
    var rowGeometryDescriptor: KeyboardRowKeyDescriptor {
        KeyboardRowKeyDescriptor(
            kind: kind.rowGeometryKind,
            widthMultiplier: Double(widthMultiplier)
        )
    }
}
