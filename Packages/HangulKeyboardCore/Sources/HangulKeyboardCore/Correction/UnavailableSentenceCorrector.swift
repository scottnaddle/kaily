import Foundation

public struct UnavailableSentenceCorrector: SentenceCorrector, TextTransforming {
    public let availability: CorrectorAvailability

    public init(availability: CorrectorAvailability = .unsupportedOS) {
        self.availability = availability
    }

    public func correct(_ sentence: String) async throws -> String {
        throw unavailableError()
    }

    public func transform(_ request: TextTransformRequest) async throws -> String {
        throw unavailableError()
    }

    private func unavailableError() -> CorrectionError {
        switch availability {
        case .available:
            return .unavailable("교정 기능을 사용할 수 없습니다.")
        case .deviceNotEligible:
            return .unavailable("이 기기는 교정 기능을 지원하지 않습니다.")
        case .appleIntelligenceNotEnabled:
            return .unavailable("Apple Intelligence가 활성화되어 있지 않습니다.")
        case .modelNotReady:
            return .unavailable("언어 모델을 준비 중입니다.")
        case .unsupportedOS:
            return .unavailable("지원되지 않는 OS 버전입니다.")
        case .unavailable(let reason):
            return .unavailable(reason.isEmpty ? "교정 기능을 사용할 수 없습니다." : reason)
        }
    }
}
