import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HangulKeyboardCore
import HAIlyMacCore

func makeSnapshot(
    value: String,
    selectionLocation: Int? = nil,
    selectionLength: Int = 0,
    markedRange: UTF16Range? = nil,
    bundleID: String? = "com.example.Editor",
    pid: Int32 = 123,
    role: String? = "AXTextArea",
    subrole: String? = nil,
    elementToken: Int = 1
) -> FocusedTextSnapshot {
    let location = selectionLocation ?? value.utf16.count
    return FocusedTextSnapshot(
        bundleID: bundleID,
        pid: pid,
        role: role,
        subrole: subrole,
        value: value,
        selection: UTF16Range(location: location, length: selectionLength),
        markedRange: markedRange,
        elementToken: elementToken
    )
}

func utf16Offset(of substring: String, in value: String) -> Int? {
    guard let range = value.range(of: substring) else { return nil }
    return value[..<range.lowerBound].utf16.count
}

func utf16Range(of substring: String, in value: String) -> UTF16Range? {
    guard let range = value.range(of: substring) else { return nil }
    let location = value[..<range.lowerBound].utf16.count
    let length = value[range].utf16.count
    return UTF16Range(location: location, length: length)
}

final class RequestCaptureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var captured: URLRequest?

    var request: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    func set(_ request: URLRequest) {
        lock.lock()
        captured = request
        lock.unlock()
    }
}

final class MutableClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date = Date(timeIntervalSince1970: 1_000_000)) {
        self.current = date
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

func makeIsolatedDefaults(prefix: String) -> (defaults: UserDefaults, suiteName: String) {
    let suiteName = "HAIlyMacCoreTests.\(prefix).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
}

func makeHTTPResponse(
    for request: URLRequest,
    status: Int = 200
) -> HTTPURLResponse {
    let url = request.url ?? URL(string: "https://example.invalid")!
    return HTTPURLResponse(
        url: url,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

func makeGeminiResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "candidates": [
            ["content": ["parts": [["text": text]]]]
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

func makeOpenAIResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "choices": [
            ["message": ["role": "assistant", "content": text]]
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

func makeClaudeResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "content": [["type": "text", "text": text]]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

func makeStubTransport(
    status: Int = 200,
    data: Data = Data(),
    capture: RequestCaptureBox? = nil
) -> MacTransport {
    return { request in
        capture?.set(request)
        return (data, makeHTTPResponse(for: request, status: status))
    }
}

func makeFailingTransport(_ error: URLError, capture: RequestCaptureBox? = nil) -> MacTransport {
    let code = error.code
    return { request in
        capture?.set(request)
        throw URLError(code)
    }
}
