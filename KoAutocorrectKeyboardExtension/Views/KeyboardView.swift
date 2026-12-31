import Combine
import Foundation
import HangulKeyboardCore
import SwiftUI

@MainActor
final class KeyboardState: ObservableObject {
    @Published var mode: KeyboardMode = .hangul
    @Published var lastLetterMode: KeyboardMode = .hangul
    @Published var shift: ShiftState = .off
    @Published var needsInputModeSwitchKey: Bool = true
    @Published var returnKeyLabel: String = "리턴"
    @Published var returnKeyIsBlue: Bool = false
    @Published var autoCorrectEnabled: Bool = true
    @Published var autoAssistMode: AutoAssistMode = .correct
    @Published var autoTranslateLanguage: TranslationLanguage = .english
    @Published var isFullAccessEnabled: Bool = true
    @Published var isTrackpadActive: Bool = false
    @Published var isSettingsPresented: Bool = false
    @Published var isAIEditorPresented: Bool = false
    @Published var selectedProvider: CorrectionProvider = .gemini
    @Published var geminiKeyStatus: String = "미설정"
    @Published var openAIKeyStatus: String = "미설정"
    @Published var claudeKeyStatus: String = "미설정"
    @Published var appleAvailability: CorrectorAvailability = .unsupportedOS
    @Published var aiReadiness: AIReadiness = .ready
    @Published var isDemoMode: Bool = false
    @Published var settingsMessage: String?

    var lastShiftTap: Date?

    func keyStatus(for provider: CorrectionProvider) -> String {
        switch provider {
        case .gemini:
            return geminiKeyStatus
        case .openai:
            return openAIKeyStatus
        case .claude:
            return claudeKeyStatus
        case .managedProxy:
            return KeyboardSettingsPresentation.unsetStatus
        case .appleIntelligence:
            return appleAvailability == .available ? "사용 가능" : "미설정"
        }
    }
}

private enum KeyboardPanelKind: Equatable {
    case keys
    case settings
    case editor
}

private struct KeyBoundsPreferenceKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }

    static func reduce(
        value: inout [String: Anchor<CGRect>],
        nextValue: () -> [String: Anchor<CGRect>]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct KeyboardView: View {
    private static let previewSize = CGSize(width: 44, height: 56)
    private static let previewMargin: CGFloat = 2

    @ObservedObject var state: KeyboardState
    /// Not observed here: only TopBarView observes the coordinator, so correction
    /// status changes no longer re-render the whole key grid on every keystroke.
    let coordinator: CorrectionCoordinator
    let autoTranslate: AutoTranslateController
    let aiEditorModel: AIEditorModel
    let onKey: @MainActor (KeyDefinition) -> Void
    let onGlobeTap: @MainActor () -> Void
    let onGlobeLongPress: @MainActor () -> Void
    let onUndo: @MainActor () -> Void
    let onCorrect: @MainActor () -> Void
    let onToggleAuto: @MainActor () -> Void
    let onKeyLongPress: @MainActor (KeyDefinition) -> Void
    let onSpacePressBegan: @MainActor () -> Void
    let onSpaceLongPress: @MainActor () -> Void
    let onSpaceDragChanged: @MainActor (CGSize) -> Void
    let onSpacePressEnded: @MainActor () -> Void
    let onBackspaceRepeatBegan: @MainActor () -> Void
    let onBackspaceRepeat: @MainActor (Bool) -> Void
    var onShiftPressBegan: @MainActor () -> Void = {}
    var onShiftPressEnded: @MainActor () -> Void = {}
    var onToggleSettings: @MainActor () -> Void = {}
    var onToggleAIEditor: @MainActor () -> Void = {}
    var onAIEditorClose: @MainActor () -> Void = {}
    var onAIEditorRetry: @MainActor () -> Void = {}
    var onAIEditorApply: @MainActor () -> Void = {}
    var onSelectProvider: @MainActor (CorrectionProvider) -> Void = { _ in }
    var onSaveClipboardKey: @MainActor (CorrectionProvider) -> Void = { _ in }
    var onDeleteKey: @MainActor () -> Void = {}
    var onSelectAutoAssistMode: @MainActor (AutoAssistMode) -> Void = { _ in }
    var onSelectAutoTranslateLanguage: @MainActor (TranslationLanguage) -> Void = { _ in }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Held in @State (not observed) so preview changes only redraw the preview overlay,
    /// not the key grid.
    /// Owned by the view controller, which also owns the UIKit touch grid.
    let preview: KeyPreviewModel

    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    private var toolbarHeight: CGFloat {
        isLandscape ? 36 : 44
    }

    private var gridHeight: CGFloat {
        isLandscape ? 176 : 236
    }

    private var toolbarTopPadding: CGFloat {
        0
    }

    private var rows: [[KeyDefinition]] {
        KeyboardLayout.rows(
            mode: state.mode,
            shift: state.shift,
            lastLetterMode: state.lastLetterMode,
            needsInputModeSwitchKey: state.needsInputModeSwitchKey,
            returnKeyLabel: state.returnKeyLabel
        )
    }

    private var panelKind: KeyboardPanelKind {
        if state.isSettingsPresented {
            return .settings
        }
        if state.isAIEditorPresented {
            return .editor
        }
        return .keys
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBarView(
                coordinator: coordinator,
                autoTranslate: autoTranslate,
                autoAssistMode: state.autoAssistMode,
                autoTranslateLanguage: state.autoTranslateLanguage,
                isFullAccessEnabled: state.isFullAccessEnabled,
                onUndo: onUndo,
                onCorrect: onCorrect,
                onToggleAuto: onToggleAuto,
                activeProvider: state.selectedProvider,
                aiReadiness: state.aiReadiness,
                isSettingsPresented: state.isSettingsPresented,
                isAIEditorPresented: state.isAIEditorPresented,
                onToggleSettings: onToggleSettings,
                onToggleAIEditor: onToggleAIEditor
            )
            .padding(.top, toolbarTopPadding)
            .frame(height: toolbarHeight)

            Group {
                switch panelKind {
                case .settings:
                    KeyboardSettingsPanelView(
                        state: state,
                        isLandscape: isLandscape,
                        onSelectProvider: onSelectProvider,
                        onSaveClipboardKey: onSaveClipboardKey,
                        onDeleteKey: onDeleteKey,
                        onSelectAutoAssistMode: onSelectAutoAssistMode,
                        onSelectAutoTranslateLanguage: onSelectAutoTranslateLanguage,
                        onClose: onToggleSettings
                    )
                    .frame(height: gridHeight)
                    .transition(KeyboardMotion.panelTransition(reduceMotion: reduceMotion))
                case .editor:
                    AIEditorPanelView(
                        model: aiEditorModel,
                        isLandscape: isLandscape,
                        onClose: onAIEditorClose,
                        onRetry: onAIEditorRetry,
                        onApply: onAIEditorApply
                    )
                    .frame(height: gridHeight)
                    .transition(KeyboardMotion.panelTransition(reduceMotion: reduceMotion))
                case .keys:
                    KeyGridView(
                        rows: rows,
                        colorScheme: colorScheme,
                        shiftActive: state.shift.isActive,
                        returnKeyIsBlue: state.returnKeyIsBlue,
                        isTrackpadActive: state.isTrackpadActive,
                        isLandscape: isLandscape
                    )
                    .equatable()
                    .transition(KeyboardMotion.panelTransition(reduceMotion: reduceMotion))
                }
            }
            .animation(KeyboardMotion.chrome(reduceMotion: reduceMotion), value: panelKind)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.container, edges: .top)
        .overlayPreferenceValue(KeyBoundsPreferenceKey.self) { anchors in
            KeyPreviewOverlay(
                model: preview,
                anchors: anchors,
                previewX: previewX,
                previewY: previewY
            )
            .transaction { $0.animation = nil }
            .allowsHitTesting(false)
        }
    }

    private func longPressVariantLabel(for key: KeyDefinition) -> String? {
        guard key.kind == .character else { return nil }
        switch state.mode {
        case .hangul:
            guard let shifted = key.shiftedLabel, shifted != key.label else { return nil }
            return shifted
        case .numbers, .symbols:
            return key.label == "." ? "…" : nil
        case .english:
            return nil
        }
    }

    @MainActor
    private func beginPreview(for key: KeyDefinition, previewID: String) {
        preview.show(keyID: previewID, label: key.label)
    }

    private func endPreview(previewID: String) {
        preview.hide(keyID: previewID)
    }

    private func previewX(keyMidX: CGFloat, containerWidth: CGFloat) -> CGFloat {
        let halfWidth = Self.previewSize.width / 2
        let minimum = halfWidth + Self.previewMargin
        let maximum = max(minimum, containerWidth - halfWidth - Self.previewMargin)
        return min(max(keyMidX, minimum), maximum)
    }

    private func previewY(keyMinY: CGFloat) -> CGFloat {
        let halfHeight = Self.previewSize.height / 2
        let preferred = keyMinY - halfHeight - 4
        return max(halfHeight + Self.previewMargin, preferred)
    }

    @MainActor
    private func handleKey(_ key: KeyDefinition) {
        switch key.kind {
        case .globe:
            onGlobeTap()
        default:
            onKey(key)
        }
    }
}

private struct KeyGridSlot: Identifiable {
    let id: String
    let key: KeyDefinition
}

private struct KeyGridView: View, Equatable {
    let rows: [[KeyDefinition]]
    let colorScheme: ColorScheme
    let shiftActive: Bool
    let returnKeyIsBlue: Bool
    let isTrackpadActive: Bool
    let isLandscape: Bool

    private var gridHeight: CGFloat {
        isLandscape ? 176 : 236
    }

    private var horizontalGap: CGFloat {
        isLandscape ? 4 : 6
    }

    private var verticalGap: CGFloat {
        isLandscape ? 7 : 11
    }

    private var topInset: CGFloat {
        isLandscape ? 2 : 8
    }

    private var bottomInset: CGFloat {
        isLandscape ? 3 : 5
    }

    private var rowHeight: CGFloat {
        (gridHeight - topInset - bottomInset - verticalGap * 3) / 4
    }

    nonisolated static func == (lhs: KeyGridView, rhs: KeyGridView) -> Bool {
        lhs.rows == rhs.rows
            && lhs.colorScheme == rhs.colorScheme
            && lhs.shiftActive == rhs.shiftActive
            && lhs.returnKeyIsBlue == rhs.returnKeyIsBlue
            && lhs.isTrackpadActive == rhs.isTrackpadActive
            && lhs.isLandscape == rhs.isLandscape
    }

    var body: some View {
        VStack(spacing: verticalGap) {
            ForEach(rows.indices, id: \.self) { index in
                rowView(rows[index], rowIndex: index)
                    .frame(height: rowHeight)
            }
        }
        .padding(.horizontal, 3)
        .padding(.top, topInset)
        .frame(height: gridHeight, alignment: .top)
    }

    private func rowView(_ keys: [KeyDefinition], rowIndex: Int) -> some View {
        let slots = keys.indices.map { keyIndex in
            KeyGridSlot(
                id: "\(rowIndex)-\(keyIndex)",
                key: keys[keyIndex]
            )
        }
        return GeometryReader { geometry in
            let frames = KeyboardRowGeometry.frames(
                rowWidth: Double(geometry.size.width),
                horizontalGap: Double(horizontalGap),
                keys: keys.map(\.rowGeometryDescriptor)
            )
            ZStack(alignment: .topLeading) {
                ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                    let key = slot.key
                    let frame = frames.indices.contains(index)
                        ? frames[index]
                        : KeyboardRowKeyFrame(x: 0, width: 0)
                    KeyButton(
                        key: key,
                        colorScheme: colorScheme,
                        isActive: key.kind == .shift && shiftActive,
                        isPrimaryAction: key.kind == .returnKey && returnKeyIsBlue,
                        isTrackpadActive: key.kind == .space && isTrackpadActive,
                        isCompact: isLandscape
                    )
                    .equatable()
                    .frame(width: CGFloat(frame.width), height: geometry.size.height)
                    .anchorPreference(
                        key: KeyBoundsPreferenceKey.self,
                        value: .bounds
                    ) { [slot.id: $0] }
                    .padding(.leading, CGFloat(frame.x))
                    .allowsHitTesting(false)
                }
            }
            .frame(
                width: geometry.size.width,
                height: geometry.size.height,
                alignment: .topLeading
            )
        }
    }
}

private struct KeyPreviewView: View {
    let label: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(label)
            .font(.system(size: 32, weight: .regular))
            .foregroundStyle(KeyboardPalette.keyPreviewText(colorScheme))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: 44, height: 56)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(KeyboardPalette.keyPreviewFill(colorScheme))
                    .shadow(
                        color: KeyboardPalette.shadow(colorScheme)
                            .opacity(colorScheme == .dark ? 0.5 : 0.85),
                        radius: 3,
                        x: 0,
                        y: 2
                    )
            )
    }
}

/// Key preview state. Observed only by the preview overlay.
@MainActor
final class KeyPreviewModel: ObservableObject {
    @Published private(set) var keyID: String?
    @Published private(set) var label: String?

    func show(keyID: String, label: String) {
        self.keyID = keyID
        self.label = label
    }

    /// Long-press variant: keep the current key, swap the displayed label.
    func showVariant(label: String) {
        self.label = label
    }

    func hide(keyID: String) {
        guard self.keyID == keyID else { return }
        self.keyID = nil
        self.label = nil
    }
}

private struct KeyPreviewOverlay: View {
    @ObservedObject var model: KeyPreviewModel
    let anchors: [String: Anchor<CGRect>]
    let previewX: (CGFloat, CGFloat) -> CGFloat
    let previewY: (CGFloat) -> CGFloat

    var body: some View {
        GeometryReader { geometry in
            if let keyID = model.keyID,
               let label = model.label,
               let anchor = anchors[keyID] {
                let rect = geometry[anchor]
                KeyPreviewView(label: label)
                    .position(
                        x: previewX(rect.midX, geometry.size.width),
                        y: previewY(rect.minY)
                    )
            }
        }
    }
}
