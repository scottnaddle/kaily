import HangulKeyboardCore
import SwiftUI

struct AIConsentView: View {
    let provider: CorrectionProvider
    let onDecision: (Bool) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(AIConsentCopy.title)
                        .font(.title2.weight(.bold))

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(AIConsentCopy.bullets(selected: provider).enumerated()), id: \.offset) { _, bullet in
                            HStack(alignment: .top, spacing: 8) {
                                Text("•")
                                    .font(.body.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                                Text(LocalizedStringKey(bullet))
                                    .font(.body)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Link("개인정보 처리방침", destination: LegalLinks.privacyPolicy)
                        Link("이용약관", destination: LegalLinks.termsOfUse)
                        Link("지원", destination: LegalLinks.support)
                    }
                    .font(.subheadline.weight(.semibold))

                    VStack(spacing: 10) {
                        Button {
                            onDecision(true)
                        } label: {
                            Text("동의")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            onDecision(false)
                        } label: {
                            Text("동의 안 함")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.top, 4)
                }
                .padding(20)
            }
            .navigationTitle("AI 전송 동의")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }
}
