#if HAILY_SUBSCRIPTIONS
import Foundation
import HangulKeyboardCore
import StoreKit

@MainActor
final class StoreKitSubscriptionManager: ObservableObject {
    static let productsUnavailableMessage = "앱스토어 결제 심사 준비 중 · 7일 무료체험 먼저 시작 가능"
    private static let fallbackErrorMessage = "결제를 완료하지 못했습니다. 잠시 후 다시 시도해 주세요."

    @Published private(set) var products: [Product] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRestoring = false
    @Published private(set) var activeProductID: String?
    @Published var lastMessage: String?
    @Published private(set) var lastMessageIsError = false

    private let client: ManagedSubscriptionClient
    private var updatesTask: Task<Void, Never>?

    init(client: ManagedSubscriptionClient = ManagedSubscriptionClient()) {
        self.client = client
        updatesTask = Task { [weak self] in
            await self?.refreshEntitlements()
            await self?.listenForTransactions()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    var hasStoreProducts: Bool {
        !products.isEmpty
    }

    var hasActiveEntitlement: Bool {
        activeProductID != nil
    }

    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            products = try await Product.products(for: [
                ManagedSubscriptionPlan.monthlyProductID,
                ManagedSubscriptionPlan.yearlyProductID
            ]).sorted { $0.id < $1.id }
            if products.isEmpty {
                setMessage(Self.productsUnavailableMessage, isError: true)
            } else if lastMessage == Self.productsUnavailableMessage {
                setMessage(nil, isError: false)
            }
        } catch {
            products = []
            setMessage(Self.productsUnavailableMessage, isError: true)
        }
    }

    func refreshEntitlements() async {
        var activeID: String?
        for await entitlement in Transaction.currentEntitlements {
            guard let transaction = try? checkVerified(entitlement),
                  ManagedSubscriptionPlan.plan(forProductID: transaction.productID) != nil,
                  transaction.revocationDate == nil
            else {
                continue
            }
            if let expirationDate = transaction.expirationDate, expirationDate <= Date() {
                continue
            }
            activeID = transaction.productID
            break
        }
        if activeProductID != activeID {
            activeProductID = activeID
        }
    }

    func purchase(_ plan: ManagedSubscriptionPlan) async -> Bool {
        guard !isPurchasing, !isRestoring else { return false }
        isPurchasing = true
        defer { isPurchasing = false }

        if products.isEmpty {
            await loadProducts()
        }
        guard let product = products.first(where: { $0.id == plan.productID }) else {
            setMessage(Self.productsUnavailableMessage, isError: true)
            return false
        }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                try await activate(jws: verification.jwsRepresentation)
                await transaction.finish()
                await refreshEntitlements()
                setMessage("Pro 구독이 활성화되었습니다.", isError: false)
                return true
            case .userCancelled:
                setMessage("결제가 취소되었습니다.", isError: false)
                return false
            case .pending:
                setMessage("결제 승인 대기 중입니다.", isError: false)
                return false
            @unknown default:
                setMessage(Self.fallbackErrorMessage, isError: true)
                return false
            }
        } catch {
            let message = Self.userFacingMessage(for: error)
            setMessage(message.text, isError: message.isError)
            return false
        }
    }

    func restorePurchases() async -> Bool {
        guard !isPurchasing, !isRestoring else { return false }
        isRestoring = true
        defer { isRestoring = false }

        do {
            try await AppStore.sync()
            var restored = false
            for await entitlement in Transaction.currentEntitlements {
                let transaction = try checkVerified(entitlement)
                guard ManagedSubscriptionPlan.plan(forProductID: transaction.productID) != nil else {
                    continue
                }
                try await activate(jws: entitlement.jwsRepresentation)
                await transaction.finish()
                restored = true
            }
            await refreshEntitlements()
            setMessage(
                restored ? "구독을 복원했습니다." : "복원할 구독이 없습니다.",
                isError: false
            )
            return restored
        } catch {
            let message = Self.userFacingMessage(for: error)
            setMessage(message.text, isError: message.isError)
            return false
        }
    }

    private func listenForTransactions() async {
        for await update in Transaction.updates {
            do {
                let transaction = try checkVerified(update)
                if ManagedSubscriptionPlan.plan(forProductID: transaction.productID) != nil {
                    try await activate(jws: update.jwsRepresentation)
                }
                await transaction.finish()
                await refreshEntitlements()
            } catch {
                let message = Self.userFacingMessage(for: error)
                setMessage(message.text, isError: message.isError)
            }
        }
    }

    private func activate(jws: String) async throws {
        _ = try await client.activateAppleSubscription(signedTransactionInfo: jws)
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw ManagedSubscriptionClientError.httpStatus(401, "앱스토어 구독 정보를 확인할 수 없습니다.")
        case .verified(let value):
            return value
        }
    }

    private func setMessage(_ message: String?, isError: Bool) {
        lastMessage = message
        lastMessageIsError = isError
    }

    private static func userFacingMessage(for error: Error) -> (text: String, isError: Bool) {
        if let storeKitError = error as? StoreKitError {
            switch storeKitError {
            case .networkError:
                return ("네트워크 연결을 확인해 주세요.", true)
            case .userCancelled:
                return ("결제가 취소되었습니다.", false)
            case .systemError:
                return ("App Store 시스템 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.", true)
            case .notAvailableInStorefront:
                return ("이 App Store 계정에서는 구독을 구매할 수 없습니다.", true)
            case .notEntitled:
                return ("구독 권한을 확인할 수 없습니다. 구독 복원을 시도해 주세요.", true)
            case .unknown:
                return (fallbackErrorMessage, true)
            @unknown default:
                return (fallbackErrorMessage, true)
            }
        }
        if let clientError = error as? ManagedSubscriptionClientError {
            switch clientError {
            case .httpStatus(_, let message):
                return (message, true)
            case .invalidURL, .invalidResponse, .decodingFailed, .missingToken:
                return (clientError.errorDescription ?? fallbackErrorMessage, true)
            }
        }
        return (fallbackErrorMessage, true)
    }
}

#endif
