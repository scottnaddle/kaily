import SwiftUI

enum HailyTheme {
    static let popoverWidth: CGFloat = 320
    static let popoverPadding: CGFloat = 12
    static let sectionSpacing: CGFloat = 10
    static let rowSpacing: CGFloat = 6
    static let cardRadius: CGFloat = 10
    static let chipRadius: CGFloat = 7
    static let controlHeight: CGFloat = 24
    static let chipHeight: CGFloat = 24
    static let keyCardHeight: CGFloat = 36
    static let okDotSize: CGFloat = 6
    static let badgeWidth: CGFloat = 60
    static let badgeHeight: CGFloat = 18
    static let pressScale: CGFloat = 0.97
    static let pressOpacity: Double = 0.85

    static var spring: Animation {
        .snappy(duration: 0.22, extraBounce: 0)
    }

    static func spring(reduceMotion: Bool) -> Animation {
        reduceMotion ? .linear(duration: 0.12) : spring
    }

    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .linear(duration: 0.12) : spring
    }

    static var cardFill: Color {
        Color.primary.opacity(0.05)
    }

    static var cardStroke: Color {
        Color.primary.opacity(0.08)
    }

    static var warnFill: Color {
        Color.orange.opacity(0.12)
    }

    static var warnStroke: Color {
        Color.orange.opacity(0.35)
    }

    static var selectedChipFill: Color {
        Color.accentColor.opacity(0.18)
    }

    static var okDot: Color {
        Color.green
    }
}

struct HailyCardModifier: ViewModifier {
    var radius: CGFloat = HailyTheme.cardRadius

    func body(content: Content) -> some View {
        content
            .background(
                HailyTheme.cardFill,
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(HailyTheme.cardStroke, lineWidth: 0.5)
            )
    }
}

extension View {
    func hailyCard(radius: CGFloat = HailyTheme.cardRadius) -> some View {
        modifier(HailyCardModifier(radius: radius))
    }
}

struct HailyPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? HailyTheme.pressScale : 1))
            .opacity(configuration.isPressed ? HailyTheme.pressOpacity : 1)
            .animation(pressAnimation, value: configuration.isPressed)
    }

    private var pressAnimation: Animation {
        reduceMotion
            ? .linear(duration: 0.12)
            : .snappy(duration: 0.12, extraBounce: 0)
    }
}

struct HailyPrimaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        return configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .frame(height: HailyTheme.controlHeight)
            .background(
                Color.accentColor,
                in: RoundedRectangle(cornerRadius: HailyTheme.chipRadius, style: .continuous)
            )
            .opacity(isEnabled ? (pressed ? HailyTheme.pressOpacity : 1) : 0.4)
            .scaleEffect(reduceMotion ? 1 : (pressed ? HailyTheme.pressScale : 1))
            .animation(pressAnimation, value: configuration.isPressed)
    }

    private var pressAnimation: Animation {
        reduceMotion
            ? .linear(duration: 0.12)
            : .snappy(duration: 0.12, extraBounce: 0)
    }
}

struct HailySecondaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        return configuration.label
            .padding(.horizontal, 7)
            .frame(height: HailyTheme.controlHeight)
            .background(
                HailyTheme.cardFill,
                in: RoundedRectangle(cornerRadius: HailyTheme.chipRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: HailyTheme.chipRadius, style: .continuous)
                    .strokeBorder(HailyTheme.cardStroke, lineWidth: 0.5)
            )
            .opacity(isEnabled ? (pressed ? HailyTheme.pressOpacity : 1) : 0.4)
            .scaleEffect(reduceMotion ? 1 : (pressed ? HailyTheme.pressScale : 1))
            .animation(pressAnimation, value: configuration.isPressed)
    }

    private var pressAnimation: Animation {
        reduceMotion
            ? .linear(duration: 0.12)
            : .snappy(duration: 0.12, extraBounce: 0)
    }
}
