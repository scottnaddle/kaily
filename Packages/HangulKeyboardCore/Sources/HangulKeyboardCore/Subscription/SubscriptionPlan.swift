#if HAILY_SUBSCRIPTIONS
import Foundation

public enum ManagedSubscriptionPlan: String, CaseIterable, Sendable, Equatable {
    case monthly
    case yearly

    public static let trialDays = 7
    public static let trialDailyLimit = 50
    public static let trialMonthlyLimit = 350
    public static let proDailyLimit = 150
    public static let proMonthlyLimit = 3000

    public static let monthlyProductID = "com.moodlelab.koautocorrectkeyboard.pro.monthly"
    public static let yearlyProductID = "com.moodlelab.koautocorrectkeyboard.pro.yearly"

    public var productID: String {
        switch self {
        case .monthly:
            return Self.monthlyProductID
        case .yearly:
            return Self.yearlyProductID
        }
    }

    public var usdPriceText: String {
        switch self {
        case .monthly:
            return "$1.99"
        case .yearly:
            return "$14.99"
        }
    }

    public var krwPriceText: String {
        switch self {
        case .monthly:
            return "₩2,900"
        case .yearly:
            return "₩22,000"
        }
    }

    public var periodText: String {
        switch self {
        case .monthly:
            return "월"
        case .yearly:
            return "년"
        }
    }

    public var displayPrice: String {
        "\(usdPriceText) / \(krwPriceText)"
    }

    public static var pricingSummary: String {
        "월 $1.99 (₩2,900) · 연 $14.99 (₩22,000) · 7일 무료체험 · 일 150회 / 월 3,000회"
    }

    public static func plan(forProductID productID: String) -> ManagedSubscriptionPlan? {
        switch productID {
        case monthlyProductID:
            return .monthly
        case yearlyProductID:
            return .yearly
        default:
            return nil
        }
    }
}

#endif
