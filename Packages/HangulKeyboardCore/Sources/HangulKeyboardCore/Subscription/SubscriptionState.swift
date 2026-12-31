#if HAILY_SUBSCRIPTIONS
import Foundation

public enum ManagedSubscriptionStatus: String, Codable, Sendable, Equatable {
    case none
    case trial
    case pro
    case expired

    public var badgeText: String {
        switch self {
        case .none:
            return "미구독"
        case .trial:
            return "7일 무료체험"
        case .pro:
            return "Pro 구독 중"
        case .expired:
            return "만료됨"
        }
    }
}

public struct ManagedUsageSnapshot: Codable, Equatable, Sendable {
    public var plan: String
    public var expiresAt: Date?
    public var dailyUsed: Int
    public var dailyLimit: Int
    public var monthlyUsed: Int
    public var monthlyLimit: Int

    public init(
        plan: String,
        expiresAt: Date? = nil,
        dailyUsed: Int = 0,
        dailyLimit: Int = 0,
        monthlyUsed: Int = 0,
        monthlyLimit: Int = 0
    ) {
        self.plan = plan
        self.expiresAt = expiresAt
        self.dailyUsed = dailyUsed
        self.dailyLimit = dailyLimit
        self.monthlyUsed = monthlyUsed
        self.monthlyLimit = monthlyLimit
    }

    public var status: ManagedSubscriptionStatus {
        let normalized = plan.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let expiresAt, expiresAt <= Date() {
            return .expired
        }
        switch normalized {
        case "trial":
            return .trial
        case "pro":
            return .pro
        case "expired":
            return .expired
        default:
            return .none
        }
    }

    public var daysRemaining: Int? {
        guard let expiresAt else { return nil }
        let remaining = expiresAt.timeIntervalSinceNow
        if remaining <= 0 { return 0 }
        return max(1, Int(ceil(remaining / 86_400)))
    }

    public var summaryText: String {
        switch status {
        case .none:
            return "미구독"
        case .expired:
            return "만료됨"
        case .trial:
            let days = daysRemaining ?? ManagedSubscriptionPlan.trialDays
            return "7일 무료체험 D-\(days) · \(dailyUsed)/\(dailyLimit)"
        case .pro:
            return "Pro 구독 중 · \(dailyUsed)/\(dailyLimit) · 월 \(monthlyUsed)/\(monthlyLimit)"
        }
    }

    public var compactKeyboardStatus: String {
        switch status {
        case .trial:
            let days = daysRemaining ?? ManagedSubscriptionPlan.trialDays
            return "간편구독 · 체험 D-\(days) · \(dailyUsed)/\(dailyLimit)"
        case .pro:
            return "간편구독 · Pro · \(dailyUsed)/\(dailyLimit)"
        case .expired:
            return "간편구독 · 만료됨"
        case .none:
            return "간편구독 · 미설정 (앱에서 7일 무료체험)"
        }
    }
}

#endif
