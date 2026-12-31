import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HangulKeyboardCore

public enum UserFacingError: Equatable, Sendable {
    case timeout
    case offline
    case network
    case missingKey
    case invalidKey
    case rateLimited
    case server
    case unknown(String)

    public var message: String {
        switch self {
        case .timeout:
            return "응답이 늦어 교정을 건너뛰었어요 (15초 초과)"
        case .offline:
            return "인터넷 연결을 확인해 주세요"
        case .network:
            return "네트워크 오류로 교정하지 못했어요"
        case .missingKey:
            return "API 키가 없어요 · 메뉴에서 설정"
        case .invalidKey:
            return "API 키가 올바르지 않아요"
        case .rateLimited:
            return "요청 한도/할당량을 초과했어요 · 잠시 후 다시"
        case .server:
            return "AI 서버 오류예요 · 잠시 후 다시"
        case .unknown(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "교정에 실패했어요" : trimmed
        }
    }
}

public enum CorrectionErrorMapper {
    public static func map(
        _ error: Error,
        diagnostics: TransportDiagnostics? = nil
    ) -> UserFacingError? {
        if error is CancellationError {
            return nil
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return nil
        }

        if let correctionError = error as? CorrectionError,
           case .unavailable = correctionError {
            return .missingKey
        }

        let errorMessage: String?
        if let correctionError = error as? CorrectionError {
            errorMessage = correctionError.errorDescription
        } else {
            errorMessage = error.localizedDescription
        }

        if let diagnostics {
            if let code = diagnostics.lastURLErrorCode {
                if let mapped = mapURLErrorCode(code) {
                    return mapped
                }
                if code == .cancelled {
                    return nil
                }
            }
            if let status = diagnostics.lastHTTPStatus {
                if let mapped = mapHTTPStatus(
                    status,
                    responseBody: diagnostics.lastResponseBody,
                    errorMessage: errorMessage
                ) {
                    return mapped
                }
            }
        }

        if let urlError = error as? URLError {
            if let mapped = mapURLErrorCode(urlError.code) {
                return mapped
            }
            if urlError.code == .cancelled {
                return nil
            }
        }

        if let correctionError = error as? CorrectionError {
            switch correctionError {
            case .unavailable:
                return .missingKey
            case .emptyInput:
                return .unknown("교정할 문장이 없어요")
            case .invalidResponse(let reason):
                return .unknown(reason)
            case .generationFailed(let message):
                if message.contains("API_KEY_INVALID") {
                    return .invalidKey
                }
                if let status = httpStatus(in: message) {
                    if let mapped = mapHTTPStatus(
                        status,
                        responseBody: diagnostics?.lastResponseBody,
                        errorMessage: message
                    ) {
                        return mapped
                    }
                }
                if message.contains("네트워크 오류") {
                    return .network
                }
                return .unknown(message)
            }
        }

        let message = errorMessage ?? "교정에 실패했어요"
        return .unknown(message)
    }

    private static func mapURLErrorCode(_ code: URLError.Code) -> UserFacingError? {
        switch code {
        case .cancelled:
            return nil
        case .timedOut:
            return .timeout
        case .notConnectedToInternet,
             .networkConnectionLost,
             .dataNotAllowed,
             .internationalRoamingOff:
            return .offline
        default:
            return .network
        }
    }

    private static func mapHTTPStatus(
        _ status: Int,
        responseBody: String?,
        errorMessage: String?
    ) -> UserFacingError? {
        switch status {
        case 401, 403:
            return .invalidKey
        case 429:
            return .rateLimited
        case 500...599:
            return .server
        case 400:
            let haystack = [responseBody, errorMessage]
                .compactMap { $0 }
                .joined(separator: "\n")
            if haystack.contains("API_KEY_INVALID") {
                return .invalidKey
            }
            return nil
        default:
            return nil
        }
    }

    private static func httpStatus(in message: String) -> Int? {
        guard let match = message.range(
            of: #"HTTP (\d{3})"#,
            options: .regularExpression
        ) else {
            return nil
        }
        let matched = String(message[match])
        guard let digits = matched.range(of: #"\d{3}"#, options: .regularExpression) else {
            return nil
        }
        return Int(String(matched[digits]))
    }
}
