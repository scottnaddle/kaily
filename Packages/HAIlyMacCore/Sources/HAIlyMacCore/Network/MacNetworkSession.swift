import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct NetworkMetricsSnapshot: Equatable, Sendable {
    public let reusedConnection: Bool?
    public let networkProtocolName: String?
    public let dnsDuration: TimeInterval?
    public let connectDuration: TimeInterval?
    public let tlsDuration: TimeInterval?
    public let requestToFirstByte: TimeInterval?
    public let transferDuration: TimeInterval?

    public init(
        reusedConnection: Bool? = nil,
        networkProtocolName: String? = nil,
        dnsDuration: TimeInterval? = nil,
        connectDuration: TimeInterval? = nil,
        tlsDuration: TimeInterval? = nil,
        requestToFirstByte: TimeInterval? = nil,
        transferDuration: TimeInterval? = nil
    ) {
        self.reusedConnection = reusedConnection
        self.networkProtocolName = networkProtocolName
        self.dnsDuration = dnsDuration
        self.connectDuration = connectDuration
        self.tlsDuration = tlsDuration
        self.requestToFirstByte = requestToFirstByte
        self.transferDuration = transferDuration
    }
}

private final class TaskMetricsCollector: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onMetrics: @Sendable (NetworkMetricsSnapshot?) -> Void

    init(onMetrics: @escaping @Sendable (NetworkMetricsSnapshot?) -> Void) {
        self.onMetrics = onMetrics
        super.init()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didFinishCollecting metrics: URLSessionTaskMetrics
    ) {
        guard let transaction = metrics.transactionMetrics.last else {
            onMetrics(nil)
            return
        }
        onMetrics(
            NetworkMetricsSnapshot(
                reusedConnection: transaction.isReusedConnection,
                networkProtocolName: transaction.networkProtocolName,
                dnsDuration: Self.duration(
                    from: transaction.domainLookupStartDate,
                    to: transaction.domainLookupEndDate
                ),
                connectDuration: Self.duration(
                    from: transaction.connectStartDate,
                    to: transaction.connectEndDate
                ),
                tlsDuration: Self.duration(
                    from: transaction.secureConnectionStartDate,
                    to: transaction.secureConnectionEndDate
                ),
                requestToFirstByte: Self.duration(
                    from: transaction.requestStartDate,
                    to: transaction.responseStartDate
                ),
                transferDuration: Self.duration(
                    from: transaction.requestStartDate,
                    to: transaction.responseEndDate
                )
            )
        )
    }

    private static func duration(from start: Date?, to end: Date?) -> TimeInterval? {
        guard let start, let end else { return nil }
        return end.timeIntervalSince(start)
    }
}

public final class MacNetworkSession: @unchecked Sendable {
    public static let shared = MacNetworkSession()

    private let session: URLSession
    private let lock = NSLock()
    private var metricsSnapshot: NetworkMetricsSnapshot?

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.httpShouldSetCookies = false
        #if canImport(Darwin)
        configuration.waitsForConnectivity = false
        #endif
        session = URLSession(configuration: configuration)
    }

    public var lastMetrics: NetworkMetricsSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return metricsSnapshot
    }

    public var transport: MacTransport {
        { request in
            try await MacNetworkSession.shared.data(for: request)
        }
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let collector = TaskMetricsCollector { [weak self] snapshot in
            guard let self else { return }
            self.lock.lock()
            self.metricsSnapshot = snapshot
            self.lock.unlock()
        }
        return try await session.data(for: request, delegate: collector)
    }
}
