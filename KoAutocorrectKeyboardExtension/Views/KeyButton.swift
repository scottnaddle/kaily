import Foundation
import SwiftUI

enum KeyboardPalette {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 43 / 255, green: 43 / 255, blue: 45 / 255)
            : Color(red: 209 / 255, green: 211 / 255, blue: 217 / 255)
    }

    static func letter(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 67 / 255, green: 67 / 255, blue: 67 / 255)
            : Color.white
    }

    static func function(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 67 / 255, green: 67 / 255, blue: 67 / 255)
            : Color(red: 171 / 255, green: 176 / 255, blue: 186 / 255)
    }

    static func shadow(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.black
            : Color(red: 137 / 255, green: 138 / 255, blue: 141 / 255)
    }

    static func keyPreviewFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 146 / 255, green: 146 / 255, blue: 150 / 255)
            : Color.white
    }

    static func keyPreviewText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : .black
    }
}

struct KeyButton: View, Equatable {
    private static let jamoNames: [String: String] = [
        "ㅂ": "비읍", "ㅃ": "쌍비읍",
        "ㅈ": "지읒", "ㅉ": "쌍지읒",
        "ㄷ": "디귿", "ㄸ": "쌍디귿",
        "ㄱ": "기역", "ㄲ": "쌍기역",
        "ㅅ": "시옷", "ㅆ": "쌍시옷",
        "ㅛ": "요", "ㅕ": "여", "ㅑ": "야",
        "ㅐ": "애", "ㅒ": "얘", "ㅔ": "에", "ㅖ": "예",
        "ㅁ": "미음", "ㄴ": "니은", "ㅇ": "이응",
        "ㄹ": "리을", "ㅎ": "히읗",
        "ㅗ": "오", "ㅓ": "어", "ㅏ": "아", "ㅣ": "이",
        "ㅋ": "키읔", "ㅌ": "티읕", "ㅊ": "치읓", "ㅍ": "피읖",
        "ㅠ": "유", "ㅜ": "우", "ㅡ": "으"
    ]

    let key: KeyDefinition
    let colorScheme: ColorScheme
    var isActive: Bool = false
    var isPrimaryAction: Bool = false
    var isTrackpadActive: Bool = false
    var isCompact: Bool = false

    nonisolated static func == (lhs: KeyButton, rhs: KeyButton) -> Bool {
        lhs.key == rhs.key
            && lhs.colorScheme == rhs.colorScheme
            && lhs.isActive == rhs.isActive
            && lhs.isPrimaryAction == rhs.isPrimaryAction
            && lhs.isTrackpadActive == rhs.isTrackpadActive
            && lhs.isCompact == rhs.isCompact
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(shadowColor)
                .offset(y: 1)
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(backgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .fill(pressOverlayColor)
                )
            labelView
                .padding(.horizontal, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(Text(accessibilityLabelText))
        .accessibilityAddTraits(.isButton)
    }

    private var isFunctionKey: Bool {
        switch key.kind {
        case .character, .space:
            return false
        case .shift, .backspace, .modeSwitch, .globe, .returnKey:
            return true
        }
    }

    private var backgroundColor: Color {
        if isPrimaryAction {
            return Color.accentColor
        }
        if isFunctionKey {
            return KeyboardPalette.function(colorScheme)
        }
        return KeyboardPalette.letter(colorScheme)
    }

    private var pressOverlayColor: Color {
        guard isTrackpadActive else { return .clear }
        return Color.accentColor.opacity(colorScheme == .dark ? 0.35 : 0.22)
    }

    private var shadowColor: Color {
        KeyboardPalette.shadow(colorScheme).opacity(colorScheme == .dark ? 0.35 : 0.6)
    }

    private var textColor: Color {
        if isPrimaryAction {
            return .white
        }
        if key.kind == .shift && isActive {
            return .accentColor
        }
        return colorScheme == .dark ? .white : .black
    }

    private var labelFontSize: CGFloat {
        switch key.kind {
        case .character:
            return isCompact ? 22 : 24
        case .space, .shift, .backspace, .modeSwitch, .globe, .returnKey:
            return isCompact ? 17 : 18
        }
    }

    @ViewBuilder
    private var labelView: some View {
        switch key.kind {
        case .shift:
            Image(systemName: key.label == "⇪" ? "capslock.fill" : (isActive ? "shift.fill" : "shift"))
                .font(.system(size: isCompact ? 19 : 20, weight: .medium))
                .foregroundStyle(textColor)
        case .backspace:
            Image(systemName: "delete.left")
                .font(.system(size: isCompact ? 19 : 20, weight: .medium))
                .foregroundStyle(textColor)
        case .globe:
            Image(systemName: "globe")
                .font(.system(size: isCompact ? 19 : 20, weight: .medium))
                .foregroundStyle(textColor)
        default:
            Text(key.label)
                .font(.system(
                    size: labelFontSize,
                    weight: (isPrimaryAction || key.kind == .modeSwitch) ? .medium : .regular
                ))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
    }

    private var accessibilityLabelText: String {
        switch key.kind {
        case .character:
            if let first = key.label.first.map({ String($0) }),
               let jamoName = Self.jamoNames[first] {
                return jamoName
            }
            return key.label
        case .shift:
            return "쉬프트"
        case .backspace:
            return "삭제"
        case .modeSwitch:
            return key.label
        case .globe:
            return "키보드 전환"
        case .space:
            return "공백"
        case .returnKey:
            return key.label
        }
    }
}
