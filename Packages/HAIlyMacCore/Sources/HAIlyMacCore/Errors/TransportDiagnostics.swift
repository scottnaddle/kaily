import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias MacTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

public final class TransportDiagnostics: @unchecked Sendable {
    private let lock = NSLock()
    private var urlErrorCode: URLError.Code?
    private var httpStatus: Int?
    private var responseBody: String?

    public init(
        lastURLErrorCode: URLError.Code? = nil,
        lastHTTPStatus: Int? = nil
    ) {
        self.urlErrorCode = lastURLErrorCode
        self.httpStatus = lastHTTPStatus
        self.responseBody = nil
    }

    public var lastURLErrorCode: URLError.Code? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return urlErrorCode
        }
        set {
            lock.lock()
            urlErrorCode = newValue
            lock.unlock()
        }
    }

    public var lastHTTPStatus: Int? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return httpStatus
        }
        set {
            lock.lock()
            httpStatus = newValue
            lock.unlock()
        }
    }

    public var lastResponseBody: String? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return responseBody
        }
        set {
            lock.lock()
            responseBody = newValue
            lock.unlock()
        }
    }

    public func reset() {
        lock.lock()
        urlErrorCode = nil
        httpStatus = nil
        responseBody = nil
        lock.unlock()
    }

    public func recordURLError(_ code: URLError.Code) {
        lock.lock()
        urlErrorCode = code
        lock.unlock()
    }

    public func recordHTTPStatus(_ status: Int) {
        lock.lock()
        httpStatus = status
        lock.unlock()
    }

    public func recordResponseBody(_ body: String?) {
        lock.lock()
        responseBody = body
        lock.unlock()
    }
}

public func diagnosingTransport(
    _ diagnostics: TransportDiagnostics,
    base: @escaping MacTransport
) -> MacTransport {
    return { request in
        diagnostics.reset()
        do {
            let (data, response) = try await base(request)
            if let httpResponse = response as? HTTPURLResponse {
                diagnostics.recordHTTPStatus(httpResponse.statusCode)
                if !(200..<300).contains(httpResponse.statusCode),
                   let body = String(data: data, encoding: .utf8) {
                    diagnostics.recordResponseBody(body)
                }
            }
            return (data, response)
        } catch let urlError as URLError {
            diagnostics.recordURLError(urlError.code)
            throw urlError
        } catch {
            throw error
        }
    }
}

public func diagnosingTransport(_ diagnostics: TransportDiagnostics) -> MacTransport {
    diagnosingTransport(diagnostics, base: { request in
        try await URLSession.shared.data(for: request)
    })
}

public final class ObservingTransport: @unchecked Sendable {
    public static let defaultBase: MacTransport = { request in
        try await URLSession.shared.data(for: request)
    }

    public let diagnostics: TransportDiagnostics
    private let wrapped: MacTransport

    public init(
        diagnostics: TransportDiagnostics = TransportDiagnostics(),
        base: @escaping MacTransport = ObservingTransport.defaultBase
    ) {
        self.diagnostics = diagnostics
        self.wrapped = diagnosingTransport(diagnostics, base: base)
    }

    public convenience init(
        diagnostics: TransportDiagnostics,
        transport: @escaping MacTransport
    ) {
        self.init(diagnostics: diagnostics, base: transport)
    }

    public var transport: MacTransport {
        wrapped
    }

    public var closure: MacTransport {
        wrapped
    }

    public func callAsFunction(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await wrapped(request)
    }
}
