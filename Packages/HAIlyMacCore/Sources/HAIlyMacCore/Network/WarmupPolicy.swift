import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HangulKeyboardCore

public enum WarmupPolicy {
    public static let minimumInterval: TimeInterval = 45
    public static let activityWindow: TimeInterval = 120

    public static func shouldWarm(
        now: Date,
        lastWarm: Date?,
        lastRequest: Date?,
        lastKeyActivity: Date?
    ) -> Bool {
        if let lastRequest,
           now.timeIntervalSince(lastRequest) < minimumInterval {
            return false
        }
        if let lastWarm {
            guard now.timeIntervalSince(lastWarm) >= minimumInterval else {
                return false
            }
            guard let lastKeyActivity,
                  now.timeIntervalSince(lastKeyActivity) <= activityWindow else {
                return false
            }
            return true
        }
        return true
    }

    public static func host(for provider: CorrectionProvider) -> String? {
        switch provider {
        case .gemini:
            return "generativelanguage.googleapis.com"
        case .openai:
            return "api.openai.com"
        case .claude:
            return "api.anthropic.com"
        case .managedProxy, .appleIntelligence:
            return nil
        }
    }

    public static func warmURL(for provider: CorrectionProvider) -> URL? {
        guard let host = host(for: provider) else { return nil }
        return URL(string: "https://\(host)/")
    }
}

public enum ConnectionWarmer {
    public static func warm(
        provider: CorrectionProvider,
        using session: MacNetworkSession = .shared
    ) async {
        guard let url = WarmupPolicy.warmURL(for: provider) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        _ = try? await session.data(for: request)
    }
}
