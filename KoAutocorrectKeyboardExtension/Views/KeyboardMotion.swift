import SwiftUI

/// Shared keyboard chrome motion: interruptible, critically damped, Reduce Motion aware.
enum KeyboardMotion {
    static let snappy = Animation.snappy(duration: 0.24, extraBounce: 0)
    static let press = Animation.snappy(duration: 0.16, extraBounce: 0)
    static let interactive = Animation.interactiveSpring(response: 0.24, dampingFraction: 1.0)

    static func chrome(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.16) : snappy
    }

    static func press(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.12) : press
    }

    static func panelTransition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
            removal: .opacity
        )
    }

    static func chipTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top))
    }

    static func undoTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .leading))
    }
}

struct KeyboardPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        KeyboardPressButton(configuration: configuration)
    }
}

private struct KeyboardPressButton: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect((!reduceMotion && configuration.isPressed) ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(KeyboardMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
