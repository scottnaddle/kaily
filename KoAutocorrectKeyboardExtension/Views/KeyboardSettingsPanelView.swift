import HangulKeyboardCore
import SwiftUI
import UIKit

/// Compact AI settings panel shown in place of the key grid inside the keyboard extension.
struct KeyboardSettingsPanelView: View {
    @ObservedObject var state: KeyboardState
    var isLandscape: Bool = false
    let onSelectProvider: @MainActor (CorrectionProvider) -> Void
    let onSaveClipboardKey: @MainActor (CorrectionProvider) -> Void
    let onDeleteKey: @MainActor () -> Void
    var onSelectAutoAssistMode: @MainActor (AutoAssistMode) -> Void = { _ in }
    var onSelectAutoTranslateLanguage: @MainActor (TranslationLanguage) -> Void = { _ in }
    let onClose: @MainActor () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            panelContent
        }
        .scrollBounceBehavior(.basedOnSize)
        .hideScrollEdgeEffectsIfAvailable()
        .background(KeyboardPalette.background(colorScheme))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var panelContent: some View {
        VStack(alignment: .leading, spacing: isLandscape ? 3 : 7) {
            header
            autoModeSection
            engineSection
            selectedEngineCard
            feedbackLine
        }
        .padding(.horizontal, 10)
        .padding(.top, isLandscape ? 2 : 5)
        .padding(.bottom, isLandscape ? 3 : 6)
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(KeyboardMotion.chrome(reduceMotion: reduceMotion), value: state.autoAssistMode)
        .animation(KeyboardMotion.chrome(reduceMotion: reduceMotion), value: state.selectedProvider)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label("AI 설정", systemImage: "gearshape")
                .font(.system(size: isLandscape ? 13 : 14, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onClose()
            } label: {
                Text("완료")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(height: isLandscape ? 24 : 26)
                    .background(Capsule().fill(Color.accentColor))
            }
            .buttonStyle(KeyboardPressButtonStyle())
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("완료")
        }
    }

    private var autoModeSection: some View {
        VStack(alignment: .leading, spacing: isLandscape ? 2 : 4) {
            sectionLabel("자동 모드")
            HStack(spacing: 4) {
                autoModeChip(.correct, title: "자동 교정")
                autoModeChip(
                    .translate,
                    title: KeyboardSettingsPresentation.translateSegmentTitle(
                        language: state.autoTranslateLanguage
                    )
                )
                autoModeChip(.off, title: "끔")
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )

            if KeyboardSettingsPresentation.showsLanguageChips(for: state.autoAssistMode) {
                languageChipRow
                    .transition(KeyboardMotion.chipTransition(reduceMotion: reduceMotion))
            }
        }
    }

    private func autoModeChip(_ mode: AutoAssistMode, title: String) -> some View {
        let isSelected = state.autoAssistMode == mode
        return Button {
            onSelectAutoAssistMode(mode)
        } label: {
            Text(title)
                .font(.system(size: isLandscape ? 12 : 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(height: isLandscape ? 20 : 24)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
                )
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var languageChipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(TranslationLanguage.allCases, id: \.self) { language in
                    let isSelected = state.autoTranslateLanguage == language
                    Button {
                        onSelectAutoTranslateLanguage(language)
                    } label: {
                        Text(KeyboardSettingsPresentation.languageChipTitle(language: language))
                            .font(.system(size: isLandscape ? 11 : 12, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(height: isLandscape ? 20 : 24)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                            )
                    }
                    .buttonStyle(KeyboardPressButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var engineSection: some View {
        VStack(alignment: .leading, spacing: isLandscape ? 2 : 4) {
            sectionLabel("AI 엔진")
            HStack(spacing: 3) {
                ForEach(CorrectionProvider.selectableProviders, id: \.self) { provider in
                    providerChip(provider)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
        }
    }

    private func providerChip(_ provider: CorrectionProvider) -> some View {
        let isSelected = state.selectedProvider == provider
        let isReady = KeyboardSettingsPresentation.showsReadyIndicator(
            provider: provider,
            keyStatus: state.keyStatus(for: provider),
            appleAvailability: state.appleAvailability
        )
        return Button {
            onSelectProvider(provider)
        } label: {
            HStack(spacing: 3) {
                Text(provider.shortName)
                    .font(.system(size: isLandscape ? 11 : 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if isReady {
                    Circle()
                        .fill(Color.green.opacity(isSelected ? 0.95 : 0.85))
                        .frame(width: 5.5, height: 5.5)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .frame(height: isLandscape ? 20 : 24)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
            )
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .accessibilityLabel(provider.shortName)
        .accessibilityValue(isReady ? "준비됨" : "미설정")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var selectedEngineCard: some View {
        if state.isDemoMode {
            demoStatusCard
        } else if state.selectedProvider == .appleIntelligence {
            appleStatusCard
        } else {
            credentialCard
        }
    }

    private var demoStatusCard: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.green.opacity(0.9))
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(ReviewDemoCode.statusText)
                .font(.system(size: isLandscape ? 11 : 12, weight: .medium))
                .foregroundStyle(Color.primary)
                .lineLimit(isLandscape ? 1 : 2)
                .minimumScaleFactor(0.75)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            deleteButton
        }
        .padding(.horizontal, 8)
        .frame(minHeight: isLandscape ? 24 : 32)
        .background(cardBackground)
    }

    private var appleStatusCard: some View {
        HStack(spacing: 6) {
            if state.appleAvailability == .available {
                Circle()
                    .fill(Color.green.opacity(0.9))
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }
            Text(KeyboardSettingsPresentation.appleStatusLine(availability: state.appleAvailability))
                .font(.system(size: isLandscape ? 11 : 12, weight: .medium))
                .foregroundStyle(state.appleAvailability == .available ? Color.primary : Color.orange)
                .lineLimit(isLandscape ? 1 : 2)
                .minimumScaleFactor(0.75)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: isLandscape ? 24 : 32)
        .background(cardBackground)
    }

    private var credentialCard: some View {
        let provider = state.selectedProvider
        let status = state.keyStatus(for: provider)
        let isConfigured = KeyboardSettingsPresentation.isCredentialConfigured(status)
        let showsDelete = KeyboardSettingsPresentation.showsDeleteButton(
            provider: provider,
            status: status
        )

        return HStack(spacing: 6) {
            if isConfigured {
                Circle()
                    .fill(Color.green.opacity(0.9))
                    .frame(width: 6, height: 6)
                    .layoutPriority(1)
                    .accessibilityHidden(true)
            }
            credentialStatusText(
                provider: provider,
                status: status,
                isConfigured: isConfigured
            )
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .layoutPriority(0)

            pasteButton(for: provider)
            if showsDelete {
                deleteButton
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: isLandscape ? 24 : 32)
        .background(cardBackground)
    }

    @ViewBuilder
    private func credentialStatusText(
        provider: CorrectionProvider,
        status: String,
        isConfigured: Bool
    ) -> some View {
        if provider.sendsTextOffDevice, state.aiReadiness == .consentRequired {
            Text(AIConsentCopy.blockedShort)
                .font(.system(size: isLandscape ? 11 : 12, weight: .medium))
                .foregroundStyle(Color.orange)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.tail)
        } else if provider == .managedProxy {
            Text(KeyboardSettingsPresentation.unsetStatus)
                .font(.system(size: isLandscape ? 11 : 12, weight: .medium))
                .foregroundStyle(Color.orange)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.tail)
        } else {
            HStack(spacing: 6) {
                Text(KeyboardSettingsPresentation.credentialTitle(for: provider))
                    .font(.system(size: isLandscape ? 11 : 12, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                Text(KeyboardSettingsPresentation.credentialStatusLabel(from: status))
                    .font(.system(size: 11, design: isConfigured ? .monospaced : .default))
                    .foregroundStyle(isConfigured ? Color.secondary : Color.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .truncationMode(.middle)
                    .layoutPriority(0)
            }
        }
    }

    private func pasteButton(for provider: CorrectionProvider) -> some View {
        Button {
            onSaveClipboardKey(provider)
        } label: {
            Text("붙여넣기")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    Capsule()
                        .fill(Color.accentColor.opacity(0.12))
                )
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .accessibilityLabel("붙여넣기")
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            onDeleteKey()
        } label: {
            Text("삭제")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.red)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    Capsule()
                        .fill(Color.red.opacity(0.12))
                )
        }
        .buttonStyle(KeyboardPressButtonStyle())
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .accessibilityLabel("삭제")
    }

    @ViewBuilder
    private var feedbackLine: some View {
        if let message = feedbackMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(state.settingsMessage == nil ? Color.secondary : Color.accentColor)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var feedbackMessage: String? {
        if let message = state.settingsMessage {
            return message
        }
        if !state.isFullAccessEnabled, state.selectedProvider.apiKeyAccount != nil {
            return "클립보드 키 저장은 전체 접근 허용이 필요합니다"
        }
        return nil
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.primary.opacity(0.06))
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: isLandscape ? 10 : 11, weight: .semibold))
            .foregroundStyle(.secondary)
    }
}

private extension View {
    @ViewBuilder
    func hideScrollEdgeEffectsIfAvailable() -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}
