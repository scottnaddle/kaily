import AppKit
import SwiftUI
import HAIlyMacCore
import HangulKeyboardCore

@MainActor
struct MenuBarPopoverView: View {
    @EnvironmentObject private var orchestrator: AssistOrchestrator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("haily.mac.ui.advancedExpanded") private var advancedExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: HailyTheme.sectionSpacing) {
            header

            if !orchestrator.permissions.missingPermissions.isEmpty {
                permissionBanner
                    .transition(.opacity)
            }

            modeSection
            engineRow
            hudPositionRow
            KeyCardView()
                .disabled(!orchestrator.settings.enabled)
                .opacity(orchestrator.settings.enabled ? 1 : 0.5)

            Divider()

            quickActions

            Divider()

            footer
        }
        .padding(HailyTheme.popoverPadding)
        .frame(width: HailyTheme.popoverWidth)
        .animation(HailyTheme.animation(reduceMotion: reduceMotion), value: orchestrator.permissions)
        .animation(HailyTheme.animation(reduceMotion: reduceMotion), value: orchestrator.settings.enabled)
        .animation(HailyTheme.animation(reduceMotion: reduceMotion), value: orchestrator.settings.mode)
        .onAppear {
            orchestrator.recheckPermissions(showSpinner: false)
            orchestrator.refreshKeyStatus()
            orchestrator.refreshUndoAvailability()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("HAIly")
                .font(.headline)

            Text(badge.text)
                .font(.caption2.bold())
                .foregroundStyle(badge.foreground)
                .frame(width: HailyTheme.badgeWidth, height: HailyTheme.badgeHeight)
                .background(badge.background, in: Capsule())
                .accessibilityLabel("상태: \(badge.text)")

            Spacer(minLength: 4)

            Toggle("", isOn: enabledBinding)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .accessibilityLabel("HAIly 켜기")
        }
    }

    private var badge: (text: String, foreground: Color, background: Color) {
        if orchestrator.isBusy {
            return ("교정 중", .accentColor, Color.accentColor.opacity(0.18))
        }
        if !orchestrator.settings.enabled {
            return ("꺼짐", .secondary, HailyTheme.cardFill)
        }
        if !orchestrator.permissions.hasAllPermissions {
            return ("권한 필요", .orange, Color.orange.opacity(0.18))
        }
        return ("활성", .green, Color.green.opacity(0.18))
    }

    private var permissionBanner: some View {
        let missing = orchestrator.permissions.missingPermissions
        let title: String
        if missing.count > 1 {
            title = "손쉬운 사용 · 입력 모니터링 권한이 필요해요"
        } else {
            title = "\(missing.first?.displayName ?? "손쉬운 사용") 권한이 필요해요"
        }

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text("다른 앱의 입력칸을 읽고 고치려면 필요합니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    ForEach(missing, id: \.rawValue) { permission in
                        Button("\(permission.displayName) 열기") {
                            orchestrator.openSettings(for: permission)
                        }
                        .font(.caption)
                        .buttonStyle(HailySecondaryButtonStyle())
                        .accessibilityLabel("\(permission.displayName) 설정 열기")
                    }

                    HStack(spacing: 4) {
                        ZStack {
                            ProgressView()
                                .controlSize(.mini)
                                .opacity(orchestrator.isCheckingPermissions ? 1 : 0)
                        }
                        .frame(width: 12, height: 12)

                        Button("다시 확인") {
                            orchestrator.recheckPermissions(showSpinner: true)
                        }
                        .font(.caption)
                        .buttonStyle(HailySecondaryButtonStyle())
                        .accessibilityLabel("권한 다시 확인")
                    }
                }
            }
        }
        .padding(10)
        .background(
            HailyTheme.warnFill,
            in: RoundedRectangle(cornerRadius: HailyTheme.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: HailyTheme.cardRadius, style: .continuous)
                .strokeBorder(HailyTheme.warnStroke, lineWidth: 0.5)
        )
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("모드", selection: modeBinding) {
                Text("자동 교정").tag(MacAssistMode.autoCorrect)
                Text("번역").tag(MacAssistMode.translate)
                Text("끔").tag(MacAssistMode.off)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .accessibilityLabel("동작 모드")

            languageChipsContainer
        }
        .disabled(!orchestrator.settings.enabled)
        .opacity(orchestrator.settings.enabled ? 1 : 0.5)
    }

    private var languageChipsContainer: some View {
        let show = orchestrator.settings.mode == .translate
        let languages: [TranslationLanguage] = [.english, .japanese, .chinese]

        return HStack(spacing: 6) {
            ForEach(languages, id: \.rawValue) { language in
                languageChip(language)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: show ? HailyTheme.chipHeight : 0, alignment: .top)
        .clipped()
        .opacity(show ? 1 : 0)
        .allowsHitTesting(show)
        .accessibilityHidden(!show)
        .animation(HailyTheme.animation(reduceMotion: reduceMotion), value: show)
    }

    private func languageChip(_ language: TranslationLanguage) -> some View {
        let selected = orchestrator.settings.targetLanguage == language
        return Button {
            orchestrator.setTargetLanguage(language)
        } label: {
            HStack(spacing: 3) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                }
                Text(language.displayName)
                    .font(.caption)
            }
            .padding(.horizontal, 8)
            .frame(height: HailyTheme.chipHeight)
            .background(
                selected ? HailyTheme.selectedChipFill : HailyTheme.cardFill,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        selected ? Color.clear : HailyTheme.cardStroke,
                        lineWidth: 0.5
                    )
            )
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
        }
        .buttonStyle(HailyPressButtonStyle())
        .accessibilityLabel("\(language.displayName)\(selected ? ", 선택됨" : "")")
    }

    private var hudPositionRow: some View {
        HStack(spacing: 6) {
            Text("팝업 위치")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 56, alignment: .leading)

            Picker("팝업 위치", selection: hudPositionBinding) {
                Text("문장 위(기본)").tag(HUDPositionPreference.aboveSentence)
                Text("화면 오른쪽 위").tag(HUDPositionPreference.screenTopRight)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("팝업 위치")
        }
    }

    private var engineRow: some View {
        HStack(spacing: 6) {
            Text("AI 엔진")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 56, alignment: .leading)

            HStack(spacing: 4) {
                ForEach(MacSettings.supportedProviders, id: \.rawValue) { provider in
                    engineChip(provider)
                }
            }
        }
        .disabled(!orchestrator.settings.enabled)
        .opacity(orchestrator.settings.enabled ? 1 : 0.5)
    }

    private func engineChip(_ provider: CorrectionProvider) -> some View {
        let selected = orchestrator.settings.provider == provider
        let configured = orchestrator.isKeyConfigured(provider)
        return Button {
            orchestrator.setProvider(provider)
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(configured ? HailyTheme.okDot : Color.clear)
                    .frame(width: HailyTheme.okDotSize, height: HailyTheme.okDotSize)

                Text(provider.shortName)
                    .font(.caption)
            }
            .padding(.horizontal, 7)
            .frame(height: HailyTheme.chipHeight)
            .background(
                selected ? HailyTheme.selectedChipFill : HailyTheme.cardFill,
                in: RoundedRectangle(cornerRadius: HailyTheme.chipRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: HailyTheme.chipRadius, style: .continuous)
                    .strokeBorder(
                        selected ? Color.clear : HailyTheme.cardStroke,
                        lineWidth: 0.5
                    )
            )
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
        }
        .buttonStyle(HailyPressButtonStyle())
        .accessibilityLabel(
            "\(provider.shortName), \(configured ? "API 키 설정됨" : "API 키 미설정")"
        )
    }

    private var quickActions: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    orchestrator.triggerManualCorrection()
                } label: {
                    HStack(spacing: 4) {
                        Label("지금 교정", systemImage: "sparkles")
                        Spacer(minLength: 2)
                        Text(orchestrator.settings.correctHotKey.display)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(-1)
                    }
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(HailyPrimaryButtonStyle())
                .disabled(
                    !orchestrator.settings.enabled
                        || orchestrator.settings.mode == .off
                        || !orchestrator.permissions.isAccessibilityTrusted
                        || orchestrator.isBusy
                )
                .accessibilityLabel("지금 교정")
                .help("현재 문장을 지금 교정합니다 (\(orchestrator.settings.correctHotKey.display))")

                Button {
                    orchestrator.undoLast()
                } label: {
                    HStack(spacing: 4) {
                        Text("↩ 원문")
                        Spacer(minLength: 2)
                        Text(orchestrator.settings.undoHotKey.display)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(-1)
                    }
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(HailySecondaryButtonStyle())
                .disabled(!orchestrator.undoAvailable)
                .accessibilityLabel("원문으로 되돌리기")
                .help(
                    orchestrator.undoAvailable
                        ? "마지막 교정을 되돌립니다 (\(orchestrator.settings.undoHotKey.display))"
                        : "되돌릴 교정이 없어요"
                )
            }

            advancedSettings
        }
    }

    private var advancedSettings: some View {
        DisclosureGroup("고급 설정", isExpanded: $advancedExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    "AX 미지원 앱에서 클립보드 붙여넣기 사용",
                    isOn: clipboardFallbackBinding
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.caption)
                .accessibilityLabel("클립보드 대체 입력 사용")

                Text("AX 쓰기가 안 되는 앱에서 붙여넣기로 교체합니다. 기존 클립보드는 복원돼요.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle(
                    "마침표 없이도 교정",
                    isOn: noPunctuationBinding
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.caption)
                .accessibilityLabel("마침표 없이도 교정")

                Text("종결어미 뒤 Space나 잠시 멈추면 교정합니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ExcludedAppsSection()
            }
            .padding(.top, 6)
        }
        .font(.caption.weight(.medium))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(versionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    NSApp.terminate(nil)
                } label: {
                    HStack(spacing: 4) {
                        Text("종료")
                        Text("⌘Q")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                }
                .buttonStyle(HailySecondaryButtonStyle())
                .keyboardShortcut("q", modifiers: .command)
                .accessibilityLabel("종료")
            }

            #if DEBUG
            if let latencySummary = orchestrator.recentLatencySummary {
                Text(latencySummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            #endif
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { orchestrator.settings.enabled },
            set: { orchestrator.setEnabled($0) }
        )
    }

    private var modeBinding: Binding<MacAssistMode> {
        Binding(
            get: { orchestrator.settings.mode },
            set: { orchestrator.setMode($0) }
        )
    }

    private var clipboardFallbackBinding: Binding<Bool> {
        Binding(
            get: { orchestrator.settings.clipboardFallbackEnabled },
            set: { orchestrator.setClipboardFallbackEnabled($0) }
        )
    }

    private var noPunctuationBinding: Binding<Bool> {
        Binding(
            get: { orchestrator.settings.noPunctuationTriggerEnabled },
            set: { orchestrator.setNoPunctuationTriggerEnabled($0) }
        )
    }

    private var hudPositionBinding: Binding<HUDPositionPreference> {
        Binding(
            get: { orchestrator.settings.hudPosition },
            set: { orchestrator.setHUDPosition($0) }
        )
    }

    private var versionText: String {
        let shortVersion = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "0.0"
        let buildVersion = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion"
        ) as? String ?? "0"
        return "v\(shortVersion) (\(buildVersion))"
    }
}

@MainActor
private struct KeyCardView: View {
    @EnvironmentObject private var orchestrator: AssistOrchestrator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draftKey = ""
    @State private var isEditingKey = false
    @State private var showDeleteConfirm = false

    private var provider: CorrectionProvider {
        orchestrator.settings.provider
    }

    private var masked: String? {
        orchestrator.keyMask(for: provider)
    }

    private var testState: ConnectionTestState {
        orchestrator.connectionTestProvider == provider
            ? orchestrator.connectionTestState
            : .idle
    }

    private var isTesting: Bool {
        testState == .testing
    }

    private var testFailureMessage: String? {
        if case .failure(let message) = testState {
            return message
        }
        return nil
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            HStack(spacing: 6) {
                Image(systemName: "key.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                keyField

                Spacer(minLength: 2)

                Button {
                    pasteFromClipboard()
                } label: {
                    Text("붙여넣기")
                        .font(.caption)
                        .fixedSize()
                }
                .buttonStyle(HailySecondaryButtonStyle())
                .accessibilityLabel("클립보드에서 API 키 붙여넣기")

                if masked != nil {
                    Button {
                        showDeleteConfirm = true
                    } label: {
                        Text("삭제")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize()
                    }
                    .buttonStyle(HailySecondaryButtonStyle())
                    .accessibilityLabel("API 키 삭제")
                    .popover(isPresented: $showDeleteConfirm, arrowEdge: .bottom) {
                        deleteConfirmation
                    }
                }

                testButton
            }
            .padding(.horizontal, 10)
            .frame(height: HailyTheme.keyCardHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hailyCard(radius: HailyTheme.cardRadius)
            .help(testFailureMessage ?? orchestrator.keyErrorMessage ?? "")

            if let failure = testFailureMessage {
                Text(failure)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 12)
                    .offset(y: 9)
                    .transition(.opacity)
            }
        }
        .onChange(of: orchestrator.settings.provider) { _, _ in
            draftKey = ""
            isEditingKey = false
            showDeleteConfirm = false
        }
        .animation(HailyTheme.animation(reduceMotion: reduceMotion), value: testState)
    }

    @ViewBuilder
    private var keyField: some View {
        if isEditingKey {
            SecureField("키 입력", text: $draftKey)
                .textFieldStyle(.plain)
                .font(.caption.monospaced())
                .onSubmit {
                    commitDraft()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if let masked {
            Button {
                beginEditing()
            } label: {
                Text(masked)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("눌러서 API 키 변경")
            .accessibilityLabel("저장된 API 키 \(masked), 눌러서 변경")
        } else {
            Button {
                beginEditing()
            } label: {
                Text("키 입력")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("API 키 입력")
        }
    }

    private var testButton: some View {
        Button {
            orchestrator.testConnection()
        } label: {
            HStack(spacing: 4) {
                statusIndicator
                Text("연결 테스트")
                    .font(.caption)
                    .fixedSize()
            }
        }
        .buttonStyle(HailySecondaryButtonStyle())
        .disabled(isTesting)
        .help(testFailureMessage ?? "선택한 엔진으로 연결을 확인합니다")
        .accessibilityLabel("연결 테스트")
    }

    @ViewBuilder
    private var statusIndicator: some View {
        ZStack {
            switch testState {
            case .testing:
                ProgressView()
                    .controlSize(.mini)
            case .success:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .failure(_):
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
            case .idle:
                Color.clear
            }
        }
        .font(.caption)
        .frame(width: 14, height: 14)
    }

    private var deleteConfirmation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("키를 삭제할까요?")
                .font(.callout.weight(.semibold))

            Text("\(provider.shortName) API 키가 키체인에서 삭제됩니다.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Spacer()

                Button {
                    showDeleteConfirm = false
                } label: {
                    Text("취소")
                        .font(.caption)
                }
                .buttonStyle(HailySecondaryButtonStyle())

                Button {
                    orchestrator.deleteAPIKey(for: provider)
                    draftKey = ""
                    isEditingKey = false
                    showDeleteConfirm = false
                } label: {
                    Text("삭제")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(HailySecondaryButtonStyle())
            }
        }
        .padding(12)
        .frame(width: 210)
    }

    private func beginEditing() {
        draftKey = ""
        isEditingKey = true
    }

    private func commitDraft() {
        let raw = draftKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        if orchestrator.saveAPIKey(raw, for: provider) {
            draftKey = ""
            isEditingKey = false
        }
    }

    private func pasteFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty else {
            return
        }
        if orchestrator.saveAPIKey(raw, for: provider) {
            draftKey = ""
            isEditingKey = false
        }
    }
}

@MainActor
private struct ExcludedAppsSection: View {
    @EnvironmentObject private var orchestrator: AssistOrchestrator
    @State private var customBundleID = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("제외 앱")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(orchestrator.allExcludedBundleIDs.count)개")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(orchestrator.allExcludedBundleIDs, id: \.self) { bundleID in
                        HStack(spacing: 4) {
                            Text(bundleID)
                                .font(.caption.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)

                            Spacer(minLength: 4)

                            if orchestrator.isDefaultExcluded(bundleID) {
                                Text("기본")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Button {
                                    orchestrator.removeExcludedBundleID(bundleID)
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(HailyPressButtonStyle())
                                .help("제외 목록에서 삭제")
                                .accessibilityLabel("\(bundleID) 제외 해제")
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 110)

            HStack(spacing: 6) {
                TextField("제외할 번들 ID", text: $customBundleID)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(.caption)
                    .onSubmit {
                        addCustom()
                    }

                Button {
                    addCustom()
                } label: {
                    Text("추가")
                        .font(.caption)
                }
                .buttonStyle(HailySecondaryButtonStyle())
            }

            HStack(spacing: 6) {
                Button {
                    orchestrator.addFrontmostAppToExcluded()
                } label: {
                    Text("현재 앱 추가")
                        .font(.caption)
                }
                .buttonStyle(HailySecondaryButtonStyle())
                .accessibilityLabel("현재 앱을 제외 목록에 추가")

                Spacer()
            }
        }
    }

    private func addCustom() {
        let trimmed = customBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        orchestrator.addExcludedBundleID(trimmed)
        customBundleID = ""
    }
}
