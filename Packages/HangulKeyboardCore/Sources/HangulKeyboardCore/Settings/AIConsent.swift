import Foundation

public enum AIConsentStatus: Equatable, Sendable {
    case undecided
    case granted(Date)
    case declined(Date)
}

public protocol AIConsentChecking: Sendable {
    var isNetworkAIAllowed: Bool { get }
}

public final class AIConsentStore: AIConsentChecking, @unchecked Sendable {
    public static let decisionKey = "aiConsent.decision"
    public static let versionKey = "aiConsent.version"
    public static let decidedAtKey = "aiConsent.decidedAt"
    public static let currentVersion = 1

    public static let grantedDecision = "granted"
    public static let declinedDecision = "declined"

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init() {
        self.defaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func status() -> AIConsentStatus {
        lock.lock()
        defer { lock.unlock() }
        return statusLocked()
    }

    public func grant(now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        defaults.set(Self.grantedDecision, forKey: Self.decisionKey)
        defaults.set(Self.currentVersion, forKey: Self.versionKey)
        defaults.set(now.timeIntervalSince1970, forKey: Self.decidedAtKey)
    }

    public func decline(now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        defaults.set(Self.declinedDecision, forKey: Self.decisionKey)
        defaults.set(Self.currentVersion, forKey: Self.versionKey)
        defaults.set(now.timeIntervalSince1970, forKey: Self.decidedAtKey)
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Self.decisionKey)
        defaults.removeObject(forKey: Self.versionKey)
        defaults.removeObject(forKey: Self.decidedAtKey)
    }

    public var needsPrompt: Bool {
        status() == .undecided
    }

    public var isNetworkAIAllowed: Bool {
        if case .granted = status() {
            return true
        }
        return false
    }

    private func statusLocked() -> AIConsentStatus {
        let version = defaults.integer(forKey: Self.versionKey)
        guard version >= Self.currentVersion else {
            return .undecided
        }
        let decision = defaults.string(forKey: Self.decisionKey)
        let timestamp = defaults.double(forKey: Self.decidedAtKey)
        let date = timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : Date.distantPast
        switch decision {
        case Self.grantedDecision:
            return .granted(date)
        case Self.declinedDecision:
            return .declined(date)
        default:
            return .undecided
        }
    }
}

public enum AIConsentCopy {
    public static let title = "입력한 문장은 이렇게 처리돼요"
    public static let blockedShort = "AI 전송 미동의 · KAILY 앱에서 설정"

    public static func bullets(selected: CorrectionProvider) -> [String] {
        let provider = selected.sendsTextOffDevice ? selected : .gemini
        let vendor = provider.vendorDisplayName
        return [
            "AI 교정·번역·편집을 사용하면 키보드로 입력한 문장이 이 기기에서 **\(vendor)**(으)로 전송됩니다. 일반 API 키를 사용하면 이 기기에서 선택한 AI 제공사로 직접 전송됩니다.",
            "전송된 문장은 \(vendor)의 개인정보 처리방침과 API 이용약관에 따라 처리되며, 일반 API 키를 사용하는 경우 사용자 본인의 API 키로 호출됩니다.",
            "KAILY는 입력한 문장을 수집하거나 서버에 저장하지 않습니다. 다만 심사용 데모 코드를 사용하는 경우에는 문장이 KAILY 서버를 거쳐 선택한 AI 제공자로 전달되고 KAILY 서버의 키로 호출되며, KAILY는 문장을 저장하지 않습니다. (개인화 기능을 켜면 최근 문장 일부가 이 기기 안에만 저장됩니다.)",
            "설정에서 제공자를 Google Gemini · OpenAI · Anthropic Claude 중 다른 것으로 바꾸면 해당 제공자로 직접 전송됩니다.",
            "동의하지 않아도 키보드 입력과 기기 내 Apple Intelligence 교정(지원 기기)은 사용할 수 있습니다. 설정 > AI 전송 동의에서 언제든 변경할 수 있습니다."
        ]
    }
}
