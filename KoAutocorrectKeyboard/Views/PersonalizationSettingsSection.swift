import HangulKeyboardCore
import SwiftUI

struct PersonalizationSettingsSection: View {
    private let store: PersonalizationStore
    @State private var profile: PersonalizationProfile
    @State private var newWord = ""
    @State private var showResetConfirmation = false
    @State private var addMessage: String?
    @Environment(\.scenePhase) private var scenePhase

    init(store: PersonalizationStore = PersonalizationStore()) {
        self.store = store
        _profile = State(initialValue: store.load())
    }

    var body: some View {
        Section {
            Toggle("맥락·개인화 기억 사용", isOn: enabledBinding)

            Picker("말투", selection: toneBinding) {
                ForEach(TonePreference.allCases, id: \.self) { tone in
                    Text(tone.displayName).tag(tone)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!profile.enabled)

            HStack {
                TextField("보호할 단어 추가", text: $newWord)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("추가") {
                    if store.addManualWord(newWord) {
                        newWord = ""
                        addMessage = nil
                        reload()
                    } else {
                        addMessage = "추가할 수 없어요. 2~30자 단어인지, 이미 있는지 확인해 주세요."
                    }
                }
                .buttonStyle(.borderless)
                .disabled(newWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let addMessage {
                Text(addMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            ForEach(profile.words, id: \.text) { word in
                HStack {
                    Text(word.text)
                    Spacer()
                    Text(word.source == .manual ? "직접 추가" : "학습됨")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in
                let words = offsets.map { profile.words[$0].text }
                for word in words {
                    store.removeWord(word)
                }
                reload()
            }

            Button("기억 초기화", role: .destructive) {
                showResetConfirmation = true
            }
        } header: {
            Text("맥락 기억 · 개인화")
        } footer: {
            Text("기기 안에만 저장되며 비밀번호·보안 입력창은 자동 제외됩니다. 교정할 때만 선택한 AI로 전달됩니다.")
        }
        .onAppear {
            reload()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                reload()
            }
        }
        .confirmationDialog(
            "기억한 최근 문장과 개인 단어장을 모두 지울까요?",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("기억 초기화", role: .destructive) {
                store.reset()
                reload()
            }
            Button("취소", role: .cancel) {}
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { profile.enabled },
            set: { newValue in
                store.setEnabled(newValue)
                reload()
            }
        )
    }

    private var toneBinding: Binding<TonePreference> {
        Binding(
            get: { profile.tone },
            set: { newValue in
                store.setTone(newValue)
                reload()
            }
        )
    }

    private func reload() {
        profile = store.load()
    }
}
