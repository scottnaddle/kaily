import HangulKeyboardCore
import SwiftUI

@main
struct KoAutocorrectKeyboardApp: App {
    init() {
        Self.runReinstallCleanupIfNeeded()
        LegacyProviderMigration.runIfNeeded(
            settingsStore: SharedSettingsStore(),
            keyStore: KeychainAPIKeyStore(),
            appleAvailability: SentenceCorrectorFactory.appleIntelligenceAvailability()
        )
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
    }

    /// Standard UserDefaults is deleted with the app, while Keychain items survive
    /// reinstalls. Clear shared credentials only on a true fresh install, not when an
    /// existing install is upgrading and still has App Group settings.
    private static func runReinstallCleanupIfNeeded() {
        ReinstallCleanup.runIfNeeded(
            standardDefaults: .standard,
            appGroupDefaults: UserDefaults(suiteName: AppGroup.identifier) ?? .standard,
            appGroupSuiteName: AppGroup.identifier,
            deleteAllStoredCredentials: {
                KeychainAPIKeyStore().deleteAllStoredCredentials()
            }
        )
    }
}

private struct RootTabView: View {
    private let consentStore = AIConsentStore()
    @State private var showsConsent: Bool
    @State private var showDeclinedAlert = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        _showsConsent = State(initialValue: AIConsentStore().needsPrompt)
    }

    var body: some View {
        TabView {
            SettingsView()
                .tabItem {
                    Label("설정", systemImage: "gearshape")
                }
            PlaygroundView()
                .tabItem {
                    Label("테스트", systemImage: "keyboard")
                }
            SetupGuideView()
                .tabItem {
                    Label("가이드", systemImage: "list.number")
                }
        }
        .fullScreenCover(isPresented: $showsConsent) {
            AIConsentView(
                provider: SharedSettingsStore().load().selectedProvider
            ) { granted in
                handleConsentDecision(granted)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, consentStore.needsPrompt {
                showsConsent = true
            }
        }
        .alert("기기 내 교정으로 전환했어요", isPresented: $showDeclinedAlert) {
            Button("확인", role: .cancel) {}
        } message: {
            Text("AI 전송에 동의하지 않아 Apple Intelligence 교정을 선택했어요. 지원 기기에서만 사용할 수 있습니다.")
        }
    }

    private func handleConsentDecision(_ granted: Bool) {
        showsConsent = false
        if granted {
            consentStore.grant()
        } else {
            consentStore.decline()
            if SentenceCorrectorFactory.appleIntelligenceAvailability() == .available {
                SharedSettingsStore().setSelectedProvider(.appleIntelligence)
                showDeclinedAlert = true
            }
        }
    }
}
