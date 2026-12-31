import AppKit
import Combine
import SwiftUI

enum FloatingHUDContent: Equatable {
    case working(translate: Bool)
    case done(translate: Bool)
    case restored
    case error(String)
}

@MainActor
final class HUDViewModel: ObservableObject {
    @Published var content: FloatingHUDContent = .working(translate: false)
    @Published var isPresented: Bool = false

    var onUndo: (() -> Void)?
    var onHoverChange: ((Bool) -> Void)?
    var onUndoButtonFrameChange: ((CGRect) -> Void)?
}

private enum HUDCoordinateSpace {
    static let content = "HUDContent"
}

private struct HUDUndoButtonFramePreferenceKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

@MainActor
struct FloatingHUDView: View {
    @ObservedObject var model: HUDViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: 8) {
            leadingGlyph
                .frame(width: 14, height: 14)

            Text(message)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .truncationMode(.tail)

            if isDone {
                Divider()
                    .frame(height: 14)
                Button {
                    model.onUndo?()
                } label: {
                    Text("↩ 원문")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(Color.accentColor.opacity(0.18), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(HailyPressButtonStyle())
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: HUDUndoButtonFramePreferenceKey.self,
                            value: proxy.frame(in: .named(HUDCoordinateSpace.content))
                        )
                    }
                )
                .accessibilityLabel("원문으로 되돌리기")
                .help("원문으로 되돌리기 (⌃⌥Z)")

                Text("⌃⌥Z")
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 120, maxWidth: 360, minHeight: 32)
        .background(backgroundView)
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .scaleEffect(reduceMotion ? 1 : (model.isPresented ? 1 : 0.96))
        .offset(y: reduceMotion ? 0 : (model.isPresented ? 0 : 4))
        .opacity(model.isPresented ? 1 : 0)
        .animation(HailyTheme.spring(reduceMotion: reduceMotion), value: model.isPresented)
        .animation(HailyTheme.spring(reduceMotion: reduceMotion), value: model.content)
        .coordinateSpace(name: HUDCoordinateSpace.content)
        .onPreferenceChange(HUDUndoButtonFramePreferenceKey.self) { frame in
            model.onUndoButtonFrameChange?(frame)
        }
        .onHover { hovering in
            model.onHoverChange?(hovering)
        }
    }

    @ViewBuilder
    private var leadingGlyph: some View {
        switch model.content {
        case .working(_):
            ProgressView()
                .controlSize(.mini)
        case .done(_):
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .restored:
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .foregroundStyle(.secondary)
        case .error(_):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    private var message: String {
        switch model.content {
        case .working(let translate):
            return translate ? "번역 중…" : "교정 중…"
        case .done(let translate):
            return translate ? "번역됨" : "교정됨"
        case .restored:
            return "원문으로 복원됨"
        case .error(let message):
            return message
        }
    }

    private var isDone: Bool {
        if case .done(_) = model.content {
            return true
        }
        return false
    }

    @ViewBuilder
    private var backgroundView: some View {
        if reduceTransparency {
            Capsule()
                .fill(Color(nsColor: .windowBackgroundColor))
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
        }
    }
}
