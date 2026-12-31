import HangulKeyboardCore
import SwiftUI
import UIKit

struct SettingsView: View {
    private static let connectionTestSentence = "오늘 점싱 머먹지 너무 배고프다"

    private enum ConnectionTestOutcome {
        case success(provider: CorrectionProvider, corrected: String, milliseconds: Int)
        case failure(provider: CorrectionProvider, message: String)
    }

    private let store: SharedSettingsStore
    private let keyStore: any APIKeyStoring
    private let consentStore: AIConsentStore

    @State private var settings: SharedSettings
    @State private var availability: CorrectorAvailability
    @State private var appleAvailability: CorrectorAvailability = .unsupportedOS
    @State private var activeProvider: CorrectionProvider
    @State private var isDemoMode: Bool

    @State private var geminiKeyInput = ""
    @State private var openAIKeyInput = ""
    @State private var claudeKeyInput = ""
    @State private var geminiKeyStatus = ""
    @State private var openAIKeyStatus = ""
    @State private var claudeKeyStatus = ""
    @State private var keyMessage: String?

    @State private var consentStatus: AIConsentStatus
    @State private var showsConsentSheet = false
    @State private var showRevokeConfirmation = false

    @State private var isTestingConnection = false
    @State private var connectionOutcome: ConnectionTestOutcome?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    private var readiness: AIReadiness {
        let provider = settings.selectedProvider
        let hasKey: Bool
        if isDemoMode {
            hasKey = true
        } else if provider == .appleIntelligence {
            hasKey = true
        } else {
            hasKey = APIKeyResolver.resolveKey(for: provider, keyStore: keyStore) != nil
        }
        return AIReadiness.evaluate(
            provider: provider,
            consent: consentStatus,
            hasKey: hasKey,
            appleAvailability: appleAvailability,
            demoActive: isDemoMode
        )
    }

    init(
        store: SharedSettingsStore = SharedSettingsStore(),
        keyStore: any APIKeyStoring = KeychainAPIKeyStore()
    ) {
        self.store = store
        self.keyStore = keyStore
        let consent = AIConsentStore()
        self.consentStore = consent
        let loaded = store.load()
        _settings = State(initialValue: loaded)
        _activeProvider = State(initialValue: loaded.selectedProvider)
        _availability = State(
            initialValue: SentenceCorrectorFactory.makeDefault(
                settingsStore: store,
                keyStore: keyStore
            ).availability
        )
        _isDemoMode = State(initialValue: ReviewDemoCode.isActive(keyStore: keyStore))
        _consentStatus = State(initialValue: consent.status())
    }

    var body: some View {
        NavigationStack {
            List {
                if readiness == .consentRequired {
                    consentBannerSection
                }

                Section("교정 상태") {
                    AvailabilityBadge(availability: availability, provider: activeProvider)
                    if isDemoMode {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(.green)
                            Text(ReviewDemoCode.statusText)
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }

                Section {
                    engineChipRow
                } header: {
                    Text("교정 엔진 선택")
                } footer: {
                    Text("선택한 엔진: \(settings.selectedProvider.displayName)")
                }

                selectedProviderSection
                connectionTestSection

                Section {
                    Picker("자동 모드", selection: autoAssistModeBinding) {
                        Text("자동 교정").tag(AutoAssistMode.correct)
                        Text("자동 번역").tag(AutoAssistMode.translate)
                        Text("끔").tag(AutoAssistMode.off)
                    }
                    .pickerStyle(.segmented)

                    if settings.autoAssistMode == .translate {
                        Picker("번역 대상 언어", selection: $settings.autoTranslateLanguage) {
                            ForEach(TranslationLanguage.allCases, id: \.self) { language in
                                Text("\(language.emoji) \(language.displayName)").tag(language)
                            }
                        }
                    }

                    Toggle("문장 부호에서 실행 (. ? !)", isOn: $settings.triggerOnPunctuation)
                        .disabled(settings.autoAssistMode == .off)
                    Toggle("엔터에서 실행", isOn: $settings.triggerOnReturn)
                        .disabled(settings.autoAssistMode == .off)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("디바운스")
                            Spacer()
                            Text("\(settings.debounceMilliseconds)ms")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: debounceBinding, in: 0...1000, step: 10)
                    }
                } header: {
                    Text("자동 모드 설정")
                } footer: {
                    Text("자동 교정과 자동 번역은 동시에 켜지지 않습니다. 번역 모드에서는 문장이 끝나는 즉시 입력창의 문장이 번역문으로 바뀌며, 상단의 '↩ 원문'으로 되돌릴 수 있습니다. 수동 교정은 키보드의 AI 버튼으로 언제든 가능합니다.")
                }

                PersonalizationSettingsSection()
                consentSection
                infoSection

                if !Self.isAppGroupAvailable {
                    Section {
                        Label {
                            Text("무료(Personal Team) 빌드에서는 앱과 키보드가 설정을 자동으로 공유하지 못할 수 있습니다. 키보드 상단의 ⚙️ 버튼을 누르면 키보드 안에서 엔진을 바꾸고 클립보드의 API 키를 바로 저장할 수 있습니다.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "info.circle")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("설정")
            .onAppear {
                refreshAll()
            }
            .onChange(of: settings) { _, newValue in
                store.save(newValue)
                refreshStatus()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    refreshAll()
                }
            }
            .sheet(isPresented: $showsConsentSheet) {
                AIConsentView(provider: settings.selectedProvider) { granted in
                    handleConsentDecision(granted)
                }
            }
            .confirmationDialog(
                "AI 전송 동의를 철회할까요?",
                isPresented: $showRevokeConfirmation,
                titleVisibility: .visible
            ) {
                Button("동의 철회", role: .destructive) {
                    consentStore.decline()
                    consentStatus = consentStore.status()
                    refreshStatus()
                }
                Button("취소", role: .cancel) {}
            }
            .animation(AppMotion.chrome(reduceMotion: reduceMotion), value: settings.autoAssistMode)
        }
    }

    private var consentBannerSection: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("AI 전송에 동의하지 않았어요")
                        .font(.subheadline.weight(.semibold))
                    Text("AI 교정·번역·편집을 사용하려면 아래 'AI 전송 동의'에서 동의해 주세요. 기본 키보드 입력과 기기 내 Apple Intelligence 교정은 계속 사용할 수 있습니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: - Provider sections

    @ViewBuilder
    private var selectedProviderSection: some View {
        switch settings.selectedProvider {
        case .gemini:
            keySection(
                provider: .gemini,
                input: $geminiKeyInput,
                status: geminiKeyStatus,
                model: $settings.geminiModel,
                presets: SharedSettings.geminiModelPresets
            )
        case .openai:
            keySection(
                provider: .openai,
                input: $openAIKeyInput,
                status: openAIKeyStatus,
                model: $settings.openAIModel,
                presets: SharedSettings.openAIModelPresets
            )
        case .claude:
            keySection(
                provider: .claude,
                input: $claudeKeyInput,
                status: claudeKeyStatus,
                model: $settings.claudeModel,
                presets: SharedSettings.claudeModelPresets
            )
        case .appleIntelligence:
            appleSection
        case .managedProxy:
            EmptyView()
        }
    }

    private var appleSection: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("상태")
                Spacer(minLength: 8)
                Text(KeyboardSettingsPresentation.appleStatusLine(availability: appleAvailability))
                    .font(.subheadline)
                    .foregroundStyle(appleAvailability == .available ? Color.secondary : Color.orange)
                    .multilineTextAlignment(.trailing)
            }
        } header: {
            Text("Apple Intelligence")
        } footer: {
            Text("지원 기기와 iOS 26 이상에서 기기 안에서 문장을 교정합니다. API 키와 AI 전송 동의가 필요하지 않습니다.")
        }
    }

    private func keySection(
        provider: CorrectionProvider,
        input: Binding<String>,
        status: String,
        model: Binding<String>,
        presets: [String]
    ) -> some View {
        Section {
            if readiness == .missingKey(provider) {
                APIKeyGuideSection(provider: provider)
            }
            keyStatusRow(status: displayedKeyStatus(provider: provider, storedStatus: status))
            SecureField("\(provider.shortName) API 키 입력", text: input)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            keyButtons(
                input: input.wrappedValue,
                provider: provider,
                hasSavedKey: isDemoMode || keyStore.readKey(for: provider) != nil
            )
            modelRow(
                title: "모델",
                model: model,
                presets: presets
            )
        } header: {
            Text("\(provider.vendorDisplayName) API 설정")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let url = provider.apiKeyConsoleURL,
                   let name = provider.apiKeyConsoleName {
                    Link("\(name)에서 발급", destination: url)
                        .font(.footnote)
                }
                if let keyMessage {
                    Text(keyMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }

    // MARK: - Engine chips

    private var engineChipRow: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 76), spacing: 8, alignment: .leading)],
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(CorrectionProvider.selectableProviders, id: \.self) { provider in
                let isSelected = settings.selectedProvider == provider
                Button {
                    settings.selectedProvider = provider
                } label: {
                    HStack(spacing: 5) {
                        Text(provider.shortName)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if isProviderConfigured(provider) {
                            Circle()
                                .fill(Color.green.opacity(0.9))
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(
                        Capsule()
                            .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08))
                    )
                }
                .buttonStyle(AppPressButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityValue(isProviderConfigured(provider) ? "준비됨" : "미설정")
            }
        }
        .padding(.vertical, 2)
    }

    private func isProviderConfigured(_ provider: CorrectionProvider) -> Bool {
        if isDemoMode {
            return true
        }
        switch provider {
        case .gemini:
            return geminiKeyStatus != "미설정" && !geminiKeyStatus.isEmpty
        case .openai:
            return openAIKeyStatus != "미설정" && !openAIKeyStatus.isEmpty
        case .claude:
            return claudeKeyStatus != "미설정" && !claudeKeyStatus.isEmpty
        case .managedProxy:
            return false
        case .appleIntelligence:
            return appleAvailability == .available
        }
    }

    private func displayedKeyStatus(
        provider: CorrectionProvider,
        storedStatus: String
    ) -> String {
        if isDemoMode {
            return ReviewDemoCode.statusText
        }
        return storedStatus
    }

    private func keyStatusRow(status: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("현재 키")
            Spacer(minLength: 8)
            Text(status)
                .font(.subheadline.monospaced())
                .foregroundStyle(status == "미설정" ? Color.orange : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.middle)
                .multilineTextAlignment(.trailing)
        }
    }

    private func keyButtons(input: String, provider: CorrectionProvider, hasSavedKey: Bool) -> some View {
        HStack(spacing: 12) {
            Button("저장") {
                saveKey(input, for: provider)
            }
            .buttonStyle(.borderedProminent)
            .disabled(normalizedAPIKeyValue(input) == nil)
            .fixedSize(horizontal: true, vertical: false)

            Button("삭제", role: .destructive) {
                deleteKey(for: provider)
            }
            .buttonStyle(.bordered)
            .disabled(!hasSavedKey)
            .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
        }
    }

    private func modelRow(title: String, model: Binding<String>, presets: [String]) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .fixedSize(horizontal: true, vertical: false)
            TextField("모델 이름", text: model)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.subheadline.monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Menu {
                ForEach(presets, id: \.self) { preset in
                    Button {
                        model.wrappedValue = preset
                    } label: {
                        if model.wrappedValue == preset {
                            Label(preset, systemImage: "checkmark")
                        } else {
                            Text(preset)
                        }
                    }
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
            }
        }
    }

    // MARK: - Connection test

    private var connectionTestSection: some View {
        Section {
            Button {
                Task { @MainActor in
                    await runConnectionTest()
                }
            } label: {
                HStack {
                    if isTestingConnection {
                        ProgressView()
                    } else {
                        Image(systemName: "bolt.horizontal.circle")
                    }
                    Text(isTestingConnection ? "테스트 중..." : "연결 테스트")
                }
            }
            .disabled(isTestingConnection || readiness == .consentRequired)

            if readiness == .consentRequired {
                Text("AI 전송에 동의해야 연결 테스트를 사용할 수 있습니다.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            LabeledContent("테스트 문장") {
                Text(Self.connectionTestSentence)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .font(.footnote)

            if let connectionOutcome {
                switch connectionOutcome {
                case .success(let provider, let corrected, let milliseconds):
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(provider.displayName) 연결 성공 · \(milliseconds)ms")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                        Text(corrected)
                            .font(.body)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .failure(let provider, let message):
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(provider.displayName) 연결 실패")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } header: {
            Text("실시간 연결 테스트")
        } footer: {
            Text("현재 선택한 엔진(\(settings.selectedProvider.displayName))으로 테스트 문장을 교정해 봅니다.")
        }
    }

    // MARK: - Consent

    private var consentSection: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("상태")
                Spacer(minLength: 8)
                Text(consentStatusText)
                    .font(.subheadline)
                    .foregroundStyle(consentStatusColor)
                    .multilineTextAlignment(.trailing)
            }
            switch consentStatus {
            case .granted(_):
                Button("동의 철회", role: .destructive) {
                    showRevokeConfirmation = true
                }
            case .undecided, .declined:
                Button("동의하기") {
                    showsConsentSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
        } header: {
            Text("AI 전송 동의")
        } footer: {
            Text("동의하지 않아도 기본 키보드 입력과 기기 내 Apple Intelligence 교정(지원 기기)은 사용할 수 있습니다. 설정에서 언제든지 변경할 수 있습니다.")
        }
    }

    private var consentStatusText: String {
        switch consentStatus {
        case .undecided:
            return "아직 선택하지 않음"
        case .declined:
            return "동의 안 함"
        case .granted(let date):
            let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
            let year = components.year ?? 0
            let month = components.month ?? 0
            let day = components.day ?? 0
            return "동의함 · \(year). \(month). \(day)."
        }
    }

    private var consentStatusColor: Color {
        switch consentStatus {
        case .granted(_):
            return .green
        case .undecided:
            return .orange
        case .declined:
            return .red
        }
    }

    // MARK: - Info

    private var infoSection: some View {
        Section {
            Link("개인정보 처리방침", destination: LegalLinks.privacyPolicy)
            Link("이용약관", destination: LegalLinks.termsOfUse)
            Link("지원", destination: LegalLinks.support)
            LabeledContent("버전") {
                Text(Self.versionText)
            }
        } header: {
            Text("정보")
        }
    }

    private static var versionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        switch (short, build) {
        case let (short?, build?):
            return "\(short) (\(build))"
        case let (short?, nil):
            return short
        case let (nil, build?):
            return build
        default:
            return "-"
        }
    }

    // MARK: - Actions

    private func saveKey(_ input: String, for provider: CorrectionProvider) {
        guard let key = normalizedAPIKeyValue(input) else {
            keyMessage = "API 키를 입력해 주세요."
            return
        }
        do {
            if ReviewDemoCode.matches(key) {
                guard let demoCode = ReviewDemoCode.normalizedCode(key) else {
                    keyMessage = "API 키를 입력해 주세요."
                    return
                }
                try keyStore.saveKey(demoCode, for: .managedProxy)
                keyMessage = ReviewDemoCode.statusText
            } else {
                try keyStore.saveKey(key, for: provider)
                if ReviewDemoCode.isActive(keyStore: keyStore) {
                    try keyStore.deleteKey(for: .managedProxy)
                }
                keyMessage = "\(provider.shortName) 키를 저장했습니다."
            }
            geminiKeyInput = ""
            openAIKeyInput = ""
            claudeKeyInput = ""
        } catch {
            keyMessage = error.localizedDescription
        }
        refreshStatus()
    }

    private func deleteKey(for provider: CorrectionProvider) {
        do {
            if isDemoMode {
                try keyStore.deleteKey(for: .managedProxy)
                try? keyStore.deleteKey(for: provider)
                keyMessage = "심사용 데모 코드를 삭제했습니다."
            } else {
                try keyStore.deleteKey(for: provider)
                keyMessage = "\(provider.shortName) 키를 삭제했습니다."
            }
        } catch {
            keyMessage = error.localizedDescription
        }
        refreshStatus()
    }

    private func handleConsentDecision(_ granted: Bool) {
        showsConsentSheet = false
        if granted {
            consentStore.grant()
        } else {
            consentStore.decline()
            if appleAvailability == .available {
                settings.selectedProvider = .appleIntelligence
            }
        }
        consentStatus = consentStore.status()
        refreshStatus()
    }

    private func refreshAll() {
        settings = store.load()
        refreshStatus()
    }

    private func refreshStatus() {
        geminiKeyStatus = APIKeyResolver.statusText(for: .gemini, keyStore: keyStore)
        openAIKeyStatus = APIKeyResolver.statusText(for: .openai, keyStore: keyStore)
        claudeKeyStatus = APIKeyResolver.statusText(for: .claude, keyStore: keyStore)
        isDemoMode = ReviewDemoCode.isActive(keyStore: keyStore)
        appleAvailability = SentenceCorrectorFactory.appleIntelligenceAvailability()
        consentStatus = consentStore.status()
        activeProvider = store.load().selectedProvider
        availability = SentenceCorrectorFactory.makeDefault(
            settingsStore: store,
            keyStore: keyStore
        ).availability
    }

    @MainActor
    private func runConnectionTest() async {
        store.save(settings)
        let provider = settings.selectedProvider
        let corrector = SentenceCorrectorFactory.makeDefault(settingsStore: store, keyStore: keyStore)
        isTestingConnection = true
        connectionOutcome = nil
        defer { isTestingConnection = false }

        let availability = corrector.availability
        guard availability == .available else {
            connectionOutcome = .failure(
                provider: provider,
                message: Self.message(for: availability)
            )
            return
        }

        let start = ContinuousClock.now
        do {
            let corrected = try await corrector.correct(Self.connectionTestSentence)
            let elapsed = ContinuousClock.now - start
            connectionOutcome = .success(
                provider: provider,
                corrected: corrected,
                milliseconds: Self.milliseconds(elapsed)
            )
        } catch {
            let elapsed = ContinuousClock.now - start
            connectionOutcome = .failure(
                provider: provider,
                message: "\(error.localizedDescription) (\(Self.milliseconds(elapsed))ms)"
            )
        }
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        let components = duration.components
        let ms = Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
        return Int(ms.rounded())
    }

    private static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroup.identifier
        ) != nil
    }

    private static func message(for availability: CorrectorAvailability) -> String {
        switch availability {
        case .available:
            return ""
        case .deviceNotEligible:
            return "이 기기는 교정 기능을 지원하지 않습니다."
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence가 활성화되어 있지 않습니다."
        case .modelNotReady:
            return "언어 모델을 준비 중입니다."
        case .unsupportedOS:
            return "지원되지 않는 OS 버전입니다."
        case .unavailable(let reason):
            return reason.isEmpty ? "교정 기능을 사용할 수 없습니다." : reason
        }
    }

    private var debounceBinding: Binding<Double> {
        Binding(
            get: { Double(settings.debounceMilliseconds) },
            set: { newValue in
                settings.debounceMilliseconds = SharedSettings.clampDebounce(Int(newValue.rounded()))
            }
        )
    }

    private var autoAssistModeBinding: Binding<AutoAssistMode> {
        Binding(
            get: { settings.autoAssistMode },
            set: { newValue in
                settings.autoAssistMode = newValue
                settings.autoCorrectEnabled = newValue == .correct
            }
        )
    }
}
