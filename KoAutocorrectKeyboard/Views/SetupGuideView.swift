import Foundation
import SwiftUI
import UIKit

struct SetupGuideView: View {
    private let steps: [(title: String, detail: String)] = [
        (
            "키보드 설정으로 이동",
            "설정 > 일반 > 키보드 > 키보드로 이동합니다."
        ),
        (
            "새로운 키보드 추가",
            "새로운 키보드 추가 > 'HAILY'를 선택합니다."
        ),
        (
            "전체 접근 허용 및 키보드 선택",
            "전체 접근 허용을 켜고, 입력할 때 🌐 키를 길게 눌러 'HAILY' 키보드를 선택합니다."
        )
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("키보드 설정 가이드")
                            .font(.title2.weight(.bold))
                        Text("HAILY 키보드를 iPhone에 추가하는 방법입니다.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 14) {
                        ForEach(steps.indices, id: \.self) { index in
                            let step = steps[index]
                            HStack(alignment: .top, spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(Color.accentColor))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(step.title)
                                        .font(.subheadline.weight(.semibold))
                                    Text(step.detail)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(uiColor: .secondarySystemBackground))
                            )
                        }
                    }

                    Button(action: openSystemSettings) {
                        Label("설정 열기", systemImage: "gear")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .foregroundStyle(.white)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.accentColor)
                            )
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("참고")
                            .font(.subheadline.weight(.semibold))
                        Text("전체 접근은 선택한 AI 제공사(Gemini, OpenAI 또는 Claude)와 직접 연결하고, 앱과 키보드 설정을 공유하며, 햅틱 피드백을 사용하는 데 필요합니다. 전체 접근을 허용하지 않아도 기본 키보드 입력은 사용할 수 있지만 AI 기능은 꺼집니다. API 키나 동의가 없으면 AI 교정·번역은 동작하지 않으며, 지원 기기에서는 기기 내 Apple Intelligence 교정을 사용할 수 있습니다.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(uiColor: .tertiarySystemBackground))
                    )
                }
                .padding(16)
            }
            .navigationTitle("설정 가이드")
        }
    }

    @MainActor
    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
