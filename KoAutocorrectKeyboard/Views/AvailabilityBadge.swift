import HangulKeyboardCore
import SwiftUI

struct AvailabilityBadge: View {
    let availability: CorrectorAvailability
    let provider: CorrectionProvider

    init(
        availability: CorrectorAvailability? = nil,
        provider: CorrectionProvider? = nil
    ) {
        let store = SharedSettingsStore()
        let resolvedProvider = provider ?? SentenceCorrectorFactory.activeProvider(settingsStore: store)
        self.provider = resolvedProvider
        self.availability = availability ?? SentenceCorrectorFactory.makeDefault(settingsStore: store).availability
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(dotColor)
                .frame(width: 10, height: 10)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var dotColor: Color {
        switch availability {
        case .available:
            return .green
        case .deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady:
            return .orange
        case .unsupportedOS:
            return .gray
        case .unavailable:
            return .red
        }
    }

    private var title: String {
        switch availability {
        case .available:
            switch provider {
            case .gemini:
                return "Gemini 교정 사용 가능"
            case .openai:
                return "GPT 교정 사용 가능"
            case .claude:
                return "Claude 교정 사용 가능"
            case .managedProxy:
                return "지원 종료된 엔진"
            case .appleIntelligence:
                return "Apple Intelligence 사용 가능"
            }
        case .deviceNotEligible:
            return "기기 미지원"
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence 꺼짐"
        case .modelNotReady:
            return "모델 준비 중"
        case .unsupportedOS:
            return "지원되지 않는 OS"
        case .unavailable:
            switch provider {
            case .gemini, .openai, .claude:
                return "\(provider.shortName) 교정 사용 불가"
            case .managedProxy:
                return "지원 종료된 엔진"
            case .appleIntelligence:
                return "교정 기능 사용 불가"
            }
        }
    }

    private var explanation: String {
        switch availability {
        case .available:
            switch provider {
            case .gemini:
                return "Gemini API로 문장 자동 교정을 사용할 수 있습니다."
            case .openai:
                return "OpenAI (GPT) API로 문장 자동 교정을 사용할 수 있습니다."
            case .claude:
                return "Claude API로 문장 자동 교정을 사용할 수 있습니다."
            case .managedProxy:
                return "이 버전에서는 지원하지 않는 엔진입니다."
            case .appleIntelligence:
                return "이 기기에서 문장 자동 교정을 사용할 수 있습니다."
            }
        case .deviceNotEligible:
            return "이 기기는 Apple Intelligence 교정 기능을 지원하지 않습니다."
        case .appleIntelligenceNotEnabled:
            return "설정 > Apple Intelligence에서 기능을 활성화해 주세요."
        case .modelNotReady:
            return "언어 모델을 준비하고 있습니다. 잠시 후 다시 시도해 주세요."
        case .unsupportedOS:
            return "교정 기능은 iOS 26 이상에서 사용할 수 있습니다."
        case .unavailable(let reason):
            return reason.isEmpty ? "교정 기능을 사용할 수 없습니다." : reason
        }
    }
}
