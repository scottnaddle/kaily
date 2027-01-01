import HangulKeyboardCore
import SwiftUI
import UIKit

struct PlaygroundView: View {
    private let sampleSentences = [
        "오늘 날씨가 너무 조아서 산책을 갔다",
        "회의가 몇시 인지 알려주세여",
        "그거 됬어? 아직 않됬으면 말해줘",
        "감사합니닼 좋은 하루 되세요"
    ]

    private enum CorrectionOutcome {
        case success(original: String, corrected: String)
        case unavailable(String)
        case failure(String)
    }

    @State private var text = ""
    @State private var outcome: CorrectionOutcome?
    @State private var isCorrecting = false
    @State private var activeProvider: CorrectionProvider = SentenceCorrectorFactory.activeProvider
    @FocusState private var editorFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    editorSection
                    chipsSection
                    hint
                    runButton
                    outcomeSection
                }
                .padding(16)
            }
            .navigationTitle("테스트 플레이그라운드")
            .onAppear {
                editorFocused = true
                activeProvider = SentenceCorrectorFactory.activeProvider
            }
        }
    }

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("입력")
                    .font(.headline)
                Spacer()
                Button("초기화") {
                    text = ""
                    outcome = nil
                }
                .font(.subheadline)
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .focused($editorFocused)
                    .frame(minHeight: 160)
                    .padding(8)
                    .scrollContentBackground(.hidden)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemBackground))
                    )
                if text.isEmpty {
                    Text("여기에 입력하거나 아래 예문을 눌러 보세요")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
            )
        }
    }

    private var chipsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("예문")
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(sampleSentences, id: \.self) { sentence in
                        Button {
                            insert(sentence)
                        } label: {
                            Text(sentence)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(Color.accentColor.opacity(0.12))
                                )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                UIPasteboard.general.string = sentence
                            } label: {
                                Label("복사", systemImage: "doc.on.doc")
                            }
                        }
                    }
                }
            }
        }
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("현재 교정 엔진: \(activeProvider.displayName)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("'KAILY' 키보드로 전환 후 문장 끝에 . 을 입력하세요")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var runButton: some View {
        Button {
            Task { @MainActor in
                await runCorrection()
            }
        } label: {
            HStack(spacing: 8) {
                if isCorrecting {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "wand.and.stars")
                }
                Text(isCorrecting ? "교정 중..." : "직접 교정 테스트")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .foregroundStyle(.white)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.accentColor.opacity(isCorrecting ? 0.6 : 1))
            )
        }
        .buttonStyle(.plain)
        .disabled(isCorrecting || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @ViewBuilder
    private var outcomeSection: some View {
        if let outcome {
            switch outcome {
            case .success(let original, let corrected):
                VStack(alignment: .leading, spacing: 10) {
                    resultCard(title: "원본", content: original, isAccent: false)
                    resultCard(title: "교정 결과", content: corrected, isAccent: true)
                    if original == corrected {
                        Text("변경할 내용이 없습니다.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            case .unavailable(let message):
                messageCard(title: "교정 기능을 사용할 수 없습니다", message: message, color: .orange)
            case .failure(let message):
                messageCard(title: "교정에 실패했습니다", message: message, color: .red)
            }
        }
    }

    private func resultCard(title: String, content: String, isAccent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isAccent ? Color.accentColor : Color.secondary)
            Text(content)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isAccent ? Color.accentColor.opacity(0.08) : Color(uiColor: .secondarySystemBackground))
        )
    }

    private func messageCard(title: String, message: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }

    private func insert(_ sentence: String) {
        if text.isEmpty {
            text = sentence
        } else if text.last?.isWhitespace == true {
            text += sentence
        } else {
            text += " " + sentence
        }
        outcome = nil
        editorFocused = true
    }

    @MainActor
    private func runCorrection() async {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        outcome = nil
        isCorrecting = true
        defer { isCorrecting = false }

        activeProvider = SentenceCorrectorFactory.activeProvider
        let corrector = SentenceCorrectorFactory.makeDefault()
        let availability = corrector.availability
        guard availability == .available else {
            outcome = .unavailable(Self.message(for: availability))
            return
        }

        do {
            let corrected = try await corrector.correct(input)
            outcome = .success(original: input, corrected: corrected)
        } catch let error as CorrectionError {
            outcome = .unavailable(error.errorDescription ?? "교정 기능을 사용할 수 없습니다.")
        } catch {
            outcome = .failure(error.localizedDescription)
        }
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
}
