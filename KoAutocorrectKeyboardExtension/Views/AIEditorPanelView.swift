import HangulKeyboardCore
import SwiftUI
import UIKit

struct AIEditorPanelView: View {
    @ObservedObject var model: AIEditorModel
    let isLandscape: Bool
    let onClose: @MainActor () -> Void
    let onRetry: @MainActor () -> Void
    let onApply: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied = false
    @State private var copyResetTask: Task<Void, Never>?

    private var topRowHeight: CGFloat {
        isLandscape ? 32 : 36
    }

    private var controlStripHeight: CGFloat {
        isLandscape ? 30 : 34
    }

    private var bottomBarHeight: CGFloat {
        isLandscape ? 36 : 40
    }

    private var previewFontSize: CGFloat {
        isLandscape ? 14 : 15
    }

    private var previewMinHeight: CGFloat {
        isLandscape ? 36 : 76
    }

    private var previewVerticalPadding: CGFloat {
        isLandscape ? 4 : 8
    }

    private var previewHintFontSize: CGFloat {
        isLandscape ? 9 : 10
    }

    private var previewOriginalFontSize: CGFloat {
        isLandscape ? 11 : 12
    }

    private var showsPreviewHint: Bool {
        model.phase != .loading
    }

    private var previewHeaderHeight: CGFloat {
        if isLandscape {
            return (!model.originalText.isEmpty || showsPreviewHint) ? 14 : 0
        }
        var height: CGFloat = 0
        if showsPreviewHint {
            height += 12
        }
        if !model.originalText.isEmpty {
            if height > 0 {
                height += 4
            }
            height += 15
        }
        return height
    }

    private var canApply: Bool {
        if case .result = model.phase {
            return true
        }
        return false
    }

    private var resultText: String? {
        if case let .result(text) = model.phase {
            return text
        }
        return nil
    }

    private var canCopy: Bool {
        resultText != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            topRow
                .frame(height: topRowHeight)

            controlStrip
                .frame(height: controlStripHeight)

            previewArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomBar
                .frame(height: bottomBarHeight)
        }
        .padding(.horizontal, 8)
        .padding(.top, isLandscape ? 1 : 2)
        .padding(.bottom, isLandscape ? 1 : 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .animation(KeyboardMotion.chrome(reduceMotion: reduceMotion), value: model.tab)
        .onChange(of: model.phase) { _, _ in
            copyResetTask?.cancel()
            copyResetTask = nil
            copied = false
        }
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
            copied = false
        }
    }

    private var circularButtonSize: CGFloat {
        isLandscape ? 28 : 30
    }

    private var circularTapSize: CGFloat {
        isLandscape ? 32 : 36
    }

    private var topRow: some View {
        ZStack {
            HStack {
                circularButton(
                    systemName: "keyboard.chevron.compact.down",
                    accessibilityLabel: "키보드로 돌아가기"
                ) {
                    onClose()
                }

                Spacer(minLength: 4)

                circularButton(
                    systemName: "arrow.clockwise",
                    accessibilityLabel: "다시 시도"
                ) {
                    onRetry()
                }
            }

            tabPill
                .padding(.horizontal, circularTapSize + 4)
        }
    }

    private func circularButton(
        systemName: String,
        accessibilityLabel: String,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: isLandscape ? 12 : 13, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: circularButtonSize, height: circularButtonSize)
                .background(
                    Circle()
                        .fill(Color.primary.opacity(0.08))
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
                .frame(width: circularTapSize, height: circularTapSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .accessibilityLabel(accessibilityLabel)
    }

    private var tabPill: some View {
        HStack(spacing: 2) {
            ForEach(AIEditorTab.allCases, id: \.self) { tab in
                let isSelected = model.tab == tab
                Button {
                    model.tab = tab
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: tab.iconName)
                            .font(.system(size: isLandscape ? 9 : 10, weight: .semibold))
                        Text(tab.displayName)
                            .font(.system(size: isLandscape ? 11 : 12, weight: .semibold))
                    }
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, isLandscape ? 7 : 9)
                    .frame(height: isLandscape ? 24 : 26)
                    .background(
                        Capsule()
                            .fill(isSelected ? Color.accentColor : Color.clear)
                            .shadow(
                                color: Color.black.opacity(isSelected ? 0.16 : 0),
                                radius: 2,
                                x: 0,
                                y: 1
                            )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(KeyboardPressButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private var controlStrip: some View {
        HStack(spacing: 6) {
            if model.tab == .correct {
                Spacer(minLength: 0)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if model.tab == .style {
                            ForEach(StylePreset.allCases, id: \.self) { preset in
                                chip(
                                    emoji: preset.emoji,
                                    title: preset.displayName,
                                    isSelected: model.style == preset
                                ) {
                                    model.style = preset
                                }
                            }
                        } else {
                            ForEach(TranslationLanguage.allCases, id: \.self) { language in
                                chip(
                                    emoji: language.emoji,
                                    title: language.displayName,
                                    isSelected: model.language == language
                                ) {
                                    model.language = language
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .transition(KeyboardMotion.chipTransition(reduceMotion: reduceMotion))
            }

            emojiToggle
                .layoutPriority(1)
        }
    }

    private var emojiToggle: some View {
        Button {
            model.emojify.toggle()
        } label: {
            HStack(spacing: 3) {
                Text("✨")
                    .font(.system(size: isLandscape ? 10 : 11))
                    .accessibilityHidden(true)
                Text("이모지")
                    .font(.system(size: isLandscape ? 11 : 12, weight: model.emojify ? .semibold : .regular))
                Image(systemName: model.emojify ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: isLandscape ? 10 : 11))
            }
            .foregroundStyle(model.emojify ? Color.accentColor : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, isLandscape ? 8 : 10)
            .frame(height: isLandscape ? 24 : 26)
            .background(
                Capsule()
                    .fill(model.emojify ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        model.emojify
                            ? Color.accentColor
                            : Color.primary.opacity(0.08),
                        lineWidth: model.emojify ? 1 : 0.5
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .layoutPriority(1)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("이모지 추가")
        .accessibilityAddTraits(model.emojify ? .isSelected : [])
    }

    private func chip(
        emoji: String,
        title: String,
        isSelected: Bool,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 3) {
                Text(emoji)
                    .font(.system(size: isLandscape ? 10 : 11))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: isLandscape ? 11 : 12, weight: isSelected ? .semibold : .regular))
            }
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, isLandscape ? 8 : 10)
            .frame(height: isLandscape ? 24 : 26)
            .background(
                Capsule()
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected
                            ? Color.accentColor
                            : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 1 : 0.5
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var previewHeader: some View {
        if isLandscape {
            HStack(spacing: 6) {
                if !model.originalText.isEmpty {
                    Text(model.originalText)
                        .font(.system(size: previewOriginalFontSize))
                        .foregroundStyle(Color.secondary.opacity(0.75))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Spacer(minLength: 0)
                }
                if showsPreviewHint {
                    Text("탭하여 키보드로")
                        .font(.system(size: previewHintFontSize, weight: .medium))
                        .foregroundStyle(Color.secondary.opacity(0.75))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(height: 14)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if showsPreviewHint {
                    Text("탭하여 키보드로")
                        .font(.system(size: previewHintFontSize, weight: .medium))
                        .foregroundStyle(Color.secondary.opacity(0.75))
                        .lineLimit(1)
                        .frame(height: 12)
                }
                if !model.originalText.isEmpty {
                    Text(model.originalText)
                        .font(.system(size: previewOriginalFontSize))
                        .foregroundStyle(Color.secondary.opacity(0.75))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 15, alignment: .leading)
                }
            }
        }
    }

    private var previewArea: some View {
        GeometryReader { proxy in
            let headerHeight = previewHeaderHeight
            let headerSpacing: CGFloat = headerHeight > 0 ? 4 : 0
            let stateHeight = max(
                0,
                proxy.size.height - previewVerticalPadding * 2 - headerHeight - headerSpacing
            )

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    if headerHeight > 0 {
                        previewHeader
                    }

                    switch model.phase {
                    case .idle:
                        Text("변환 준비 중…")
                            .font(.system(size: previewFontSize - 1))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: stateHeight, alignment: .center)
                    case .loading:
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("변환 중…")
                                .font(.system(size: previewFontSize - 1))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: stateHeight, alignment: .center)
                    case .result(let text):
                        Text(text)
                            .font(.system(size: previewFontSize))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    case .message(let message):
                        Text(message)
                            .font(.system(size: previewFontSize - 1))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: stateHeight, alignment: .center)
                    }
                }
                .padding(previewVerticalPadding)
                .frame(
                    maxWidth: .infinity,
                    minHeight: max(previewMinHeight, proxy.size.height),
                    alignment: .topLeading
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    onClose()
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.vertical, isLandscape ? 2 : 3)
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Button {
                model.remember.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: model.remember ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: isLandscape ? 12 : 13))
                    Text("설정 기억")
                        .font(.system(size: isLandscape ? 11 : 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(model.remember ? Color.accentColor : Color.secondary)
                .padding(.horizontal, 8)
                .frame(height: isLandscape ? 28 : 30)
                .background(
                    Capsule()
                        .fill((model.remember ? Color.accentColor : Color.secondary).opacity(0.10))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
                .contentShape(Capsule())
            }
            .buttonStyle(KeyboardPressButtonStyle())
            .layoutPriority(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("설정 기억")

            Spacer(minLength: 4)

            copyButton

            Button {
                onApply()
            } label: {
                Text("적용")
                    .font(.system(size: isLandscape ? 12 : 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 16)
                    .frame(height: isLandscape ? 28 : 30)
                    .background(
                        Capsule()
                            .fill(Color.accentColor.opacity(canApply ? 1 : 0.35))
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(KeyboardPressButtonStyle())
            .disabled(!canApply)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("적용")
        }
    }

    private var copyButton: some View {
        Button {
            copyResult()
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: isLandscape ? 12 : 13, weight: .semibold))
                .foregroundStyle(copied ? Color.green : Color.primary)
                .frame(width: circularButtonSize, height: circularButtonSize)
                .background(
                    Circle()
                        .fill(Color.primary.opacity(0.08))
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
                .frame(width: circularTapSize, height: circularTapSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .disabled(!canCopy)
        .opacity(canCopy ? 1 : 0.4)
        .accessibilityLabel(copied ? "복사됨" : "복사")
    }

    private func copyResult() {
        guard let text = resultText else { return }
        UIPasteboard.general.string = text
        copyResetTask?.cancel()
        copied = true
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
