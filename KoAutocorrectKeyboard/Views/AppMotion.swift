import SwiftUI

enum AppMotion {
    static let snappy = Animation.snappy(duration: 0.24, extraBounce: 0)

    static func chrome(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.16) : snappy
    }
}

struct AppPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        AppPressButton(configuration: configuration)
    }
}

private struct AppPressButton: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect((!reduceMotion && configuration.isPressed) ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(
                reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.16, extraBounce: 0),
                value: configuration.isPressed
            )
    }
}
