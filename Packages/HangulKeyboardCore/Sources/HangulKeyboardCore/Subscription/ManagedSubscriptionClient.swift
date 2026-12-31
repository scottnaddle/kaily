#if HAILY_SUBSCRIPTIONS
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias ManagedSubscriptionTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

public enum ManagedSubscriptionClientError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL
    case invalidResponse
    case httpStatus(Int, String)
    case decodingFailed
    case missingToken

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "간편구독 서버 주소를 확인할 수 없습니다."
        case .invalidResponse:
            return "간편구독 응답을 해석할 수 없습니다."
        case .httpStatus(_, let message):
            return message
        case .decodingFailed:
            return "간편구독 응답을 해석할 수 없습니다."
        case .missingToken:
            return "간편구독 토큰이 설정되지 않았습니다."
        }
    }
}

public struct ManagedAuthResponse: Equatable, Sendable {
    public var token: String
    public var plan: String
    public var expiresAt: Date?
    public var dailyLimit: Int
    public var monthlyLimit: Int
}

public final class ManagedSubscriptionClient: Sendable {
    private static let defaultTransport: ManagedSubscriptionTransport = { request in
        try await URLSession.shared.data(for: request)
    }

    private let settingsStore: SharedSettingsStore
    private let keyStore: any APIKeyStoring
    private let transport: ManagedSubscriptionTransport
    private let timeout: TimeInterval

    public init(
        settingsStore: SharedSettingsStore = SharedSettingsStore(),
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        transport: ManagedSubscriptionTransport? = nil,
        timeout: TimeInterval = 15
    ) {
        self.settingsStore = settingsStore
        self.keyStore = keyStore
        self.transport = transport ?? Self.defaultTransport
        self.timeout = timeout
    }

    public func startFreeTrial() async throws -> ManagedUsageSnapshot {
        let deviceId = settingsStore.managedDeviceID()
        let payload = try JSONSerialization.data(withJSONObject: ["deviceId": deviceId])
        let data = try await send(path: "/v1/auth/trial", method: "POST", body: payload, authorized: false)
        let auth = try decodeAuth(data)
        try persist(auth: auth)
        return try await refreshUsage()
    }

    public func activateAppleSubscription(signedTransactionInfo: String) async throws -> ManagedUsageSnapshot {
        let payload = try JSONSerialization.data(
            withJSONObject: ["signedTransactionInfo": signedTransactionInfo]
        )
        let data = try await send(path: "/v1/auth/apple", method: "POST", body: payload, authorized: false)
        let auth = try decodeAuth(data)
        try persist(auth: auth)
        return try await refreshUsage()
    }

    @discardableResult
    public func refreshUsage() async throws -> ManagedUsageSnapshot {
        guard normalizedAPIKeyValue(keyStore.readKey(for: .managedProxy)) != nil else {
            throw ManagedSubscriptionClientError.missingToken
        }
        let data = try await send(path: "/v1/usage", method: "GET", body: nil, authorized: true)
        let snapshot = try decodeUsage(data)
        settingsStore.saveManagedUsageSnapshot(snapshot)
        return snapshot
    }

    public func cachedSnapshot() -> ManagedUsageSnapshot? {
        settingsStore.loadManagedUsageSnapshot()
    }

    private func persist(auth: ManagedAuthResponse) throws {
        try keyStore.saveKey(auth.token, for: .managedProxy)
        let snapshot = ManagedUsageSnapshot(
            plan: auth.plan,
            expiresAt: auth.expiresAt,
            dailyUsed: 0,
            dailyLimit: auth.dailyLimit,
            monthlyUsed: 0,
            monthlyLimit: auth.monthlyLimit
        )
        settingsStore.saveManagedUsageSnapshot(snapshot)
    }

    private func send(
        path: String,
        method: String,
        body: Data?,
        authorized: Bool
    ) async throws -> Data {
        let base = settingsStore.load().managedProxyBaseURL
        guard let url = URL(string: base + path) else {
            throw ManagedSubscriptionClientError.invalidURL
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if authorized {
            guard let token = normalizedAPIKeyValue(keyStore.readKey(for: .managedProxy)) else {
                throw ManagedSubscriptionClientError.missingToken
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            throw ManagedSubscriptionClientError.httpStatus(0, "네트워크 오류로 간편구독 요청에 실패했습니다.")
        }
        guard let http = response as? HTTPURLResponse else {
            throw ManagedSubscriptionClientError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = Self.localizedErrorMessage(
                status: http.statusCode,
                serverMessage: Self.errorMessage(from: data)
            )
            throw ManagedSubscriptionClientError.httpStatus(http.statusCode, message)
        }
        return data
    }

    private func decodeAuth(_ data: Data) throws -> ManagedAuthResponse {
        guard
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let token = object["token"] as? String,
            let plan = object["plan"] as? String
        else {
            throw ManagedSubscriptionClientError.decodingFailed
        }
        let limits = object["limits"] as? [String: Any]
        return ManagedAuthResponse(
            token: token,
            plan: plan,
            expiresAt: Self.parseDate(object["expiresAt"]),
            dailyLimit: Self.intValue(limits?["daily"]) ?? 0,
            monthlyLimit: Self.intValue(limits?["monthly"]) ?? 0
        )
    }

    private func decodeUsage(_ data: Data) throws -> ManagedUsageSnapshot {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ManagedSubscriptionClientError.decodingFailed
        }
        let daily = object["daily"] as? [String: Any]
        let monthly = object["monthly"] as? [String: Any]
        return ManagedUsageSnapshot(
            plan: (object["plan"] as? String) ?? "none",
            expiresAt: Self.parseDate(object["expiresAt"]),
            dailyUsed: Self.intValue(daily?["used"]) ?? Self.intValue(object["dailyUsed"]) ?? 0,
            dailyLimit: Self.intValue(daily?["limit"]) ?? Self.intValue(object["dailyLimit"]) ?? 0,
            monthlyUsed: Self.intValue(monthly?["used"]) ?? Self.intValue(object["monthlyUsed"]) ?? 0,
            monthlyLimit: Self.intValue(monthly?["limit"]) ?? Self.intValue(object["monthlyLimit"]) ?? 0
        )
    }

    private static func errorMessage(from data: Data) -> String? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = object["error"] as? String,
            !error.isEmpty
        else {
            return nil
        }
        return error
    }

    private static func localizedErrorMessage(status: Int, serverMessage: String?) -> String {
        if let serverMessage, serverMessage != "Not found" {
            return serverMessage
        }
        if status == 404 {
            return "간편구독 서버가 아직 체험/구독 인증을 지원하지 않습니다. 잠시 후 다시 시도해 주세요."
        }
        return "간편구독 요청에 실패했습니다. (HTTP \(status))"
    }

    private static func parseDate(_ raw: Any?) -> Date? {
        guard let raw else { return nil }
        if let string = raw as? String {
            let withFractional = ISO8601DateFormatter()
            withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFractional.date(from: string) {
                return date
            }
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            return plain.date(from: string)
        }
        if let number = raw as? NSNumber {
            let value = number.doubleValue
            if value > 1_000_000_000_000 {
                return Date(timeIntervalSince1970: value / 1000)
            }
            return Date(timeIntervalSince1970: value)
        }
        return nil
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let value = raw as? NSNumber { return value.intValue }
        return nil
    }
}

#endif
