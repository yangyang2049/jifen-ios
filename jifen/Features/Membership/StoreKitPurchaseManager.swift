import Foundation
import Observation
import StoreKit

@MainActor
protocol PurchaseProviding: AnyObject {
    var products: [Product] { get }
    func loadProducts() async
    func purchase(_ product: Product) async
    func restorePurchases() async
}

nonisolated enum PurchaseFlowState: Equatable {
    case idle
    case loading
    case purchasing(String)
    case pending
    case succeeded
    case cancelled
    case failed(String)
}

/// Store prices belong to the App Store account. The device language is not a currency source.
nonisolated enum MembershipStoreQuote {
    static func isMainlandPromotion(storefront: String?, currency: String?) -> Bool {
        storefront == "CHN" && currency == "CNY"
    }

    static func isValid(storefront: String?, currency: String, price: Decimal, displayPrice: String) -> Bool {
        guard let storefront, !storefront.isEmpty, !currency.isEmpty, price > 0,
              !displayPrice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if storefront == "CHN" {
            return currency == "CNY" && !displayPrice.contains("$") && !displayPrice.contains("USD")
        }
        return true
    }

    static func isValid(_ product: Product, storefront: String?) -> Bool {
        isValid(storefront: storefront, currency: product.priceFormatStyle.currencyCode,
                price: product.price, displayPrice: product.displayPrice)
    }

    static func currentProduct(matching quote: Product, quotedStorefront: String? = nil) async throws -> Product? {
        let storefront = await StoreKit.Storefront.current?.countryCode
        guard quotedStorefront == nil || quotedStorefront == storefront,
              isValid(quote, storefront: storefront),
              let current = try await Product.products(for: [quote.id]).first(where: { $0.id == quote.id }),
              await StoreKit.Storefront.current?.countryCode == storefront,
              isValid(current, storefront: storefront),
              current.price == quote.price,
              current.priceFormatStyle.currencyCode == quote.priceFormatStyle.currencyCode else { return nil }
        return current
    }
}

/// Keeps the time-sensitive part of local StoreKit entitlement evaluation
/// deterministic and unit-testable. `Transaction.currentEntitlements` is the
/// source of truth, while this policy prevents a cached snapshot from granting
/// access after its known expiration date.
nonisolated enum LocalStoreEntitlementPolicy {
    struct Snapshot: Equatable, Sendable {
        let isActive: Bool
        /// nil with `isActive` means a lifetime purchase.
        let expirationDate: Date?
    }

    /// Combines every verified local entitlement (monthly, yearly, lifetime).
    /// Any lifetime purchase wins; otherwise the furthest expiry is kept.
    static func combined(_ expirations: [Date?]) -> Snapshot {
        guard !expirations.isEmpty else { return Snapshot(isActive: false, expirationDate: nil) }
        if expirations.contains(where: { $0 == nil }) {
            return Snapshot(isActive: true, expirationDate: nil)
        }
        return Snapshot(isActive: true, expirationDate: expirations.compactMap { $0 }.max())
    }

    static func isActive(
        hasEntitlementSnapshot: Bool,
        expirationDate: Date?,
        now: Date = Date()
    ) -> Bool {
        guard hasEntitlementSnapshot else { return false }
        guard let expirationDate else { return true }
        return expirationDate > now
    }

    static func effectiveAccessExpiration(
        transactionExpiration: Date,
        isInGracePeriod: Bool,
        gracePeriodExpiration: Date?
    ) -> Date {
        guard isInGracePeriod, let gracePeriodExpiration else {
            return transactionExpiration
        }
        return gracePeriodExpiration
    }
}

/// Coalesces concurrent StoreKit delivery paths for the same transaction.
/// Every caller awaits the authoritative acknowledgement instead of treating
/// "already processing" as an immediate success.
@MainActor
final class PurchaseTransactionGate {
    private var inFlight: [UInt64: Task<Void, Error>] = [:]

    func perform(
        transactionID: UInt64,
        operation: @escaping @MainActor @Sendable () async throws -> Void
    ) async throws {
        if let existing = inFlight[transactionID] {
            try await existing.value
            return
        }

        let task = Task { @MainActor in
            try await operation()
        }
        inFlight[transactionID] = task
        defer { inFlight.removeValue(forKey: transactionID) }
        try await task.value
    }
}

@MainActor
@Observable
final class StoreKitPurchaseManager: PurchaseProviding {
    static let shared = StoreKitPurchaseManager()

    static let monthlyProductID = "iscoreboard_monthly_vip"
    static let lifetimeProductID = "iscoreboard_lifetime_vip"
    static let productIDs = [monthlyProductID, lifetimeProductID]

    // 年卡停售后仍需识别未过期交易、恢复购买和补验。
    static let entitlementProductIDs = Set(productIDs + ["iscoreboard_yearly_vip"])

    private(set) var products: [Product] = []
    private(set) var productStorefront: String?
    private(set) var didLoadProducts = false
    private(set) var state: PurchaseFlowState = .idle
    var message: String?

    /// 未登录时的会员状态：直接来自本机 Apple ID 的 StoreKit 权益（Guideline 5.1.1(v)，
    /// 购买不要求注册账号；登录后可把权益同步到账号，见 retryPendingServerAcknowledgements）。
    private var hasLocalEntitlementSnapshot = false
    /// Access deadline may differ from the transaction expiration while an
    /// auto-renewable subscription is in Apple's billing grace period.
    private var localEntitlementAccessExpirationDate: Date?
    var hasLocalEntitlement: Bool {
        LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: hasLocalEntitlementSnapshot,
            expirationDate: localEntitlementAccessExpirationDate
        )
    }
    /// 本地权益到期时间；nil 表示永久有效（终身买断）。
    private(set) var localEntitlementExpirationDate: Date?
    /// 本机 Apple ID 当前权益的续费事实（月卡 / 旧年卡 / 终身 / 已取消 / 未知），供注销页只读展示。
    private(set) var localRenewalFacts = LocalStoreRenewalFacts()

    private let client: APIClient
    private let tokenStore: AuthTokenStore
    private let transactionGate = PurchaseTransactionGate()
    private var updatesTask: Task<Void, Never>?
    private var entitlementExpirationTask: Task<Void, Never>?

    init(client: APIClient = .shared, tokenStore: AuthTokenStore = .shared) {
        self.client = client
        self.tokenStore = tokenStore
        updatesTask = Task { [weak self] in await self?.listenForTransactions() }
        Task { [weak self] in await self?.refreshLocalEntitlement() }
    }

    func loadProducts() async {
        switch state {
        case .loading, .purchasing, .pending: return
        default: break
        }
        state = .loading
        didLoadProducts = false
        products = []
        productStorefront = nil
        message = nil
        do {
            let storefront = await StoreKit.Storefront.current?.countryCode
            let values = try await Product.products(for: Self.productIDs)
            if await StoreKit.Storefront.current?.countryCode == storefront {
                productStorefront = storefront
                products = values.filter { MembershipStoreQuote.isValid($0, storefront: storefront) }
                    .sorted { productOrder($0.id) < productOrder($1.id) }
            }
            didLoadProducts = true
            state = .idle
            if products.isEmpty {
                message = NSLocalizedString("membership_store_unavailable", value: "Apple 内购暂不可用", comment: "")
            }
            #if STAGING
            await retryStagingCurrentEntitlements()
            #else
            await retryPendingServerAcknowledgements()
            #endif
        } catch {
            didLoadProducts = true
            fail(error)
        }
    }

    /// Replays saved transactions and scans current Apple entitlements as soon
    /// as an account becomes available, even if the purchase or offer-code
    /// redemption happened outside this app before login.
    func sessionDidAuthenticate() async {
        #if STAGING
        await retryStagingCurrentEntitlements()
        #else
        await retryPendingServerAcknowledgements()
        #endif
    }

    func purchase(_ quote: Product) async {
        await purchase(quote, quotedStorefront: nil)
    }

    func purchase(_ quote: Product, quotedStorefront: String?) async {
        guard Self.productIDs.contains(quote.id) else {
            fail(NSLocalizedString("membership_load_empty", value: "暂时无法购买，请稍后再试", comment: ""))
            return
        }
        // Never replace an expired promotion or a cached paywall price with a different charge.
        let account = SessionStore.shared.user?.id
        state = .purchasing(quote.id)
        guard let product = try? await MembershipStoreQuote.currentProduct(matching: quote, quotedStorefront: quotedStorefront) else {
            state = .idle
            if !Task.isCancelled { await loadProducts() }
            fail(NSLocalizedString("membership_load_empty", value: "暂时无法购买，请稍后再试", comment: ""))
            return
        }
        guard !Task.isCancelled, SessionStore.shared.user?.id == account, !SessionStore.shared.isVIP else {
            fail(NSLocalizedString("membership_load_empty", value: "暂时无法购买，请稍后再试", comment: ""))
            return
        }
        let revenueCatIdentity = RevenueCatMembership.identity(for: .shared)
        AppAnalytics.trackPurchaseFlow(.started, flow: "purchase", itemID: product.id)
        // Guideline 5.1.1(v)：不允许把注册/登录作为购买前提。未登录时直接走 StoreKit，
        // 权益由 Apple ID 提供；交易 JWS 暂存本地，登录后补验并同步到账号。
        guard SessionStore.shared.isAuthenticated else {
            await purchaseWithoutAccount(product, revenueCatIdentity: revenueCatIdentity)
            return
        }
        state = .purchasing(product.id)
        message = nil
        do {
            let token: AccountTokenResponse = try await client.request(
                "/api/payments/apple-iap/account-token",
                requiresAuth: true
            )
            guard let accountToken = UUID(uuidString: token.appAccountToken) else {
                throw PurchaseError.invalidAccountToken
            }
            let result = try await product.purchase(options: [.appAccountToken(accountToken)])
            switch result {
            case .success(let verification):
                let transaction = try verified(verification)
                AppAnalytics.trackVerifiedStoreKitPurchase(transaction)
                RevenueCatMembership.record(result, for: revenueCatIdentity)
                try await acknowledgeAndFinish(
                    transaction,
                    signedTransactionInfo: verification.jwsRepresentation
                )
                await SessionStore.shared.reloadProfile()
                FirstRunPolicy.confirmPurchase(productID: transaction.productID, date: transaction.purchaseDate)
                state = .succeeded
                message = NSLocalizedString("membership_purchase_success", value: "购买成功，会员状态已更新", comment: "")
            case .pending:
                state = .pending
                AppAnalytics.trackPurchaseFlow(.pending, flow: "purchase", itemID: product.id)
                message = NSLocalizedString("membership_purchase_pending", value: "购买正在等待确认，确认后会自动更新", comment: "")
            case .userCancelled:
                state = .cancelled
                AppAnalytics.trackPurchaseFlow(.cancelled, flow: "purchase", itemID: product.id)
            @unknown default:
                throw PurchaseError.unknownResult
            }
        } catch {
            AppAnalytics.trackPurchaseFlow(.failed, flow: "purchase", itemID: product.id)
            fail(error)
        }
    }

    func offerCodeRedemptionWillPresent() {
        message = nil
        AppAnalytics.trackPurchaseFlow(.started, flow: "offer_code_redeem")
    }

    /// iOS 26 and earlier report only whether the system redemption sheet was
    /// presented successfully. The actual redemption arrives through
    /// `Transaction.updates`; scan current entitlements as a durable fallback
    /// in case the transaction completed while the app was transitioning.
    func offerCodeRedemptionSheetDidClose(_ result: Result<Void, any Error>) async {
        switch result {
        case .success:
            await reconcileCurrentEntitlementsAfterOfferCodeSheet()
        case .failure(let error):
            AppAnalytics.trackPurchaseFlow(.failed, flow: "offer_code_redeem")
            fail(error)
        }
    }

    /// iOS 27 returns the redeemed transaction from the sheet directly. It is
    /// still coalesced with `Transaction.updates` so the server sees one
    /// authoritative acknowledgement even if both delivery paths fire.
    @available(iOS 27.0, *)
    func completeOfferCodeRedemption(
        _ result: Result<VerificationResult<Transaction>, any Error>
    ) async {
        switch result {
        case .success(let verification):
            do {
                let transaction = try verified(verification)
                try await acknowledgeAndFinish(
                    transaction,
                    signedTransactionInfo: verification.jwsRepresentation
                )
                await finishSuccessfulTransaction(transaction)
            } catch {
                AppAnalytics.trackPurchaseFlow(.failed, flow: "offer_code_redeem")
                fail(error)
            }
        case .failure(let error):
            AppAnalytics.trackPurchaseFlow(.failed, flow: "offer_code_redeem")
            fail(error)
        }
    }

    /// 未登录购买：不经过业务服务端（无 appAccountToken、不做服务端验证），
    /// 会员权益由 Apple ID 的 StoreKit 交易直接提供。
    private func purchaseWithoutAccount(
        _ product: Product,
        revenueCatIdentity: RevenueCatMembership.Identity
    ) async {
        state = .purchasing(product.id)
        message = nil
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try verified(verification)
                AppAnalytics.trackVerifiedStoreKitPurchase(transaction)
                RevenueCatMembership.record(result, for: revenueCatIdentity)
                try await storePendingJWSAndFinish(
                    transaction,
                    signedTransactionInfo: verification.jwsRepresentation
                )
                await refreshLocalEntitlement()
                FirstRunPolicy.confirmPurchase(productID: transaction.productID, date: transaction.purchaseDate)
                state = .succeeded
                message = NSLocalizedString(
                    "membership_purchase_success_signed_out",
                    value: "购买成功，会员已在本机生效；登录后可同步到你的其他设备",
                    comment: ""
                )
            case .pending:
                state = .pending
                AppAnalytics.trackPurchaseFlow(.pending, flow: "purchase", itemID: product.id)
                message = NSLocalizedString("membership_purchase_pending", value: "购买正在等待确认，确认后会自动更新", comment: "")
            case .userCancelled:
                state = .cancelled
                AppAnalytics.trackPurchaseFlow(.cancelled, flow: "purchase", itemID: product.id)
            @unknown default:
                throw PurchaseError.unknownResult
            }
        } catch {
            AppAnalytics.trackPurchaseFlow(.failed, flow: "purchase", itemID: product.id)
            fail(error)
        }
    }

    /// 记录待补验的交易 JWS 并立即结束交易：未登录时不与服务端交互，
    /// 登录后由 retryPendingServerAcknowledgements 补验，把权益同步到账号。
    private func storePendingJWSAndFinish(
        _ transaction: Transaction,
        signedTransactionInfo: String
    ) async throws {
        try await storePendingJWS(signedTransactionInfo)
        await transaction.finish()
    }

    /// Persists a signed transaction independently of StoreKit's unfinished
    /// queue. Restored transactions may already be finished, but their JWS is
    /// still required to attach the Apple entitlement to a later login.
    private func storePendingJWS(_ signedTransactionInfo: String) async throws {
        var pending = await tokenStore.pendingIapTransactions()
        if !pending.contains(signedTransactionInfo) {
            pending.append(signedTransactionInfo)
            try await tokenStore.setPendingIapTransactions(pending)
        }
    }

    /// 从 StoreKit currentEntitlements 重算未登录状态下的本地会员权益。
    func refreshLocalEntitlement() async {
        var expirations: [Date?] = []
        var renewalItems: [LocalStoreEntitlementItem] = []
        var latestAccessExpiration: Date?
        var needsStatusRetry = false
        let now = Date()
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  Self.entitlementProductIDs.contains(transaction.productID)
            else { continue }
            // currentEntitlements itself is authoritative and also includes
            // subscriptions in billing grace period. Their transaction expiry
            // can already be in the past, so resolve the grace deadline before
            // applying any date-based cache guard.
            guard let expiration = transaction.expirationDate else {
                expirations.append(nil)
                renewalItems.append(LocalStoreEntitlementItem(
                    productID: transaction.productID,
                    accessExpiration: nil,
                    autoRenew: nil
                ))
                continue
            }
            let accessExpiration = await effectiveAccessExpirationDate(
                for: transaction,
                transactionExpiration: expiration
            )
            expirations.append(accessExpiration)
            let autoRenewState = await localAutoRenewState(for: transaction)
            renewalItems.append(LocalStoreEntitlementItem(
                productID: transaction.productID,
                accessExpiration: accessExpiration,
                autoRenew: autoRenewState
            ))
            if accessExpiration > now {
                if latestAccessExpiration == nil || accessExpiration > latestAccessExpiration! {
                    latestAccessExpiration = accessExpiration
                }
            } else {
                // StoreKit still emitted this transaction as an entitlement,
                // but status metadata wasn't fresh enough to expose a future
                // grace deadline. Trust StoreKit and retry shortly.
                needsStatusRetry = true
            }
        }
        let snapshot = LocalStoreEntitlementPolicy.combined(expirations)
        let permanent = snapshot.isActive && snapshot.expirationDate == nil
        hasLocalEntitlementSnapshot = snapshot.isActive
        localEntitlementExpirationDate = snapshot.expirationDate
        localRenewalFacts = LocalStoreRenewalFacts.combine(renewalItems, now: now)
        localEntitlementAccessExpirationDate = (permanent || needsStatusRetry)
            ? nil
            : latestAccessExpiration
        let refreshDate = needsStatusRetry
            ? now.addingTimeInterval(60)
            : latestAccessExpiration
        scheduleEntitlementRefresh(at: permanent ? nil : refreshDate)
    }

    private func effectiveAccessExpirationDate(
        for transaction: Transaction,
        transactionExpiration: Date
    ) async -> Date {
        guard transactionExpiration <= Date(),
              let status = await transaction.subscriptionStatus,
              case .verified(let renewalInfo) = status.renewalInfo
        else { return transactionExpiration }
        return LocalStoreEntitlementPolicy.effectiveAccessExpiration(
            transactionExpiration: transactionExpiration,
            isInGracePeriod: status.state == .inGracePeriod,
            gracePeriodExpiration: renewalInfo.gracePeriodExpirationDate
        )
    }

    /// StoreKit 2 `renewalInfo.willAutoRenew`：仅返回明确布尔值，读取失败为 nil（未知）。
    private func localAutoRenewState(for transaction: Transaction) async -> Bool? {
        guard let status = await transaction.subscriptionStatus,
              case .verified(let renewalInfo) = status.renewalInfo
        else { return nil }
        if status.state == .revoked { return false }
        return renewalInfo.willAutoRenew
    }

    private func scheduleEntitlementRefresh(at expirationDate: Date?) {
        entitlementExpirationTask?.cancel()
        entitlementExpirationTask = nil
        guard let expirationDate else { return }
        let delay = expirationDate.timeIntervalSinceNow
        guard delay > 0 else { return }
        entitlementExpirationTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard let self else { return }
            // Revoke the cached snapshot before asking StoreKit again, so even
            // a delayed StoreKit sequence cannot expose expired UI state.
            self.hasLocalEntitlementSnapshot = false
            self.localRenewalFacts = LocalStoreRenewalFacts()
            await self.refreshLocalEntitlement()
        }
    }

    func restorePurchases() async {
        let revenueCatIdentity = RevenueCatMembership.identity(for: .shared)
        AppAnalytics.trackPurchaseFlow(.started, flow: "restore")
        state = .loading
        message = nil
        do {
            try await AppStore.sync()
            if SessionStore.shared.isAuthenticated {
                for await result in Transaction.currentEntitlements {
                    guard case .verified(let transaction) = result,
                          Self.entitlementProductIDs.contains(transaction.productID)
                    else { continue }
                    try await acknowledgeAndFinish(
                        transaction,
                        signedTransactionInfo: result.jwsRepresentation
                    )
                }
                await SessionStore.shared.reloadProfile()
            } else {
                // 未登录恢复必须遍历 currentEntitlements：已完成的历史交易不会再出现在
                // Transaction.unfinished，但仍需保存其 JWS，供登录后关联业务账号。
                for await result in Transaction.currentEntitlements {
                    guard case .verified(let transaction) = result,
                          Self.entitlementProductIDs.contains(transaction.productID)
                    else { continue }
                    try await storePendingJWS(result.jwsRepresentation)
                    // 对仍未 finish 的有效交易也及时结束；对已结束交易重复调用是幂等的。
                    await transaction.finish()
                }
            }
            await refreshLocalEntitlement()
            state = .succeeded
            AppAnalytics.trackPurchaseFlow(.success, flow: "restore")
            message = NSLocalizedString("membership_restore_done", value: "恢复购买完成", comment: "")
            if hasLocalEntitlement {
                RevenueCatMembership.syncRestoredPurchases(for: revenueCatIdentity)
            }
        } catch StoreKitError.userCancelled {
            state = .cancelled
            AppAnalytics.trackPurchaseFlow(.cancelled, flow: "restore")
        } catch {
            AppAnalytics.trackPurchaseFlow(.failed, flow: "restore")
            fail(error)
        }
    }

    private func listenForTransactions() async {
        for await result in Transaction.updates {
            do {
                let transaction = try verified(result)
                try await acknowledgeAndFinish(
                    transaction,
                    signedTransactionInfo: result.jwsRepresentation
                )
                await finishSuccessfulTransaction(transaction)
            } catch {
                fail(error)
            }
        }
    }

    private func finishSuccessfulTransaction(_ transaction: Transaction) async {
        await refreshLocalEntitlement()
        if SessionStore.shared.isAuthenticated {
            await SessionStore.shared.reloadProfile()
        }
        if transaction.revocationDate == nil, !transaction.isUpgraded,
           transaction.expirationDate.map({ $0 > Date() }) ?? true {
            FirstRunPolicy.confirmPurchase(productID: transaction.productID, date: transaction.purchaseDate)
        }
        state = .succeeded
        if transaction.offer?.type == .code {
            AppAnalytics.trackPurchaseFlow(
                .success,
                flow: "offer_code_redeem",
                itemID: transaction.productID
            )
            message = SessionStore.shared.isAuthenticated
                ? NSLocalizedString(
                    "membership_redeem_success",
                    value: "兑换成功，会员状态已更新",
                    comment: ""
                )
                : NSLocalizedString(
                    "membership_redeem_success_signed_out",
                    value: "兑换成功，会员已在本机生效；登录后可同步到你的其他设备",
                    comment: ""
                )
        } else {
            message = SessionStore.shared.isAuthenticated
                ? NSLocalizedString(
                    "membership_purchase_success",
                    value: "购买成功，会员状态已更新",
                    comment: ""
                )
                : NSLocalizedString(
                    "membership_purchase_success_signed_out",
                    value: "购买成功，会员已在本机生效；登录后可同步到你的其他设备",
                    comment: ""
                )
        }
    }

    private func reconcileCurrentEntitlementsAfterOfferCodeSheet() async {
        var didProcess = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  Self.entitlementProductIDs.contains(transaction.productID)
            else { continue }
            do {
                try await acknowledgeAndFinish(
                    transaction,
                    signedTransactionInfo: result.jwsRepresentation
                )
                didProcess = true
            } catch {
                // Keep the StoreKit transaction/current entitlement available
                // for the launch, foreground, and sign-in retry paths.
            }
        }
        await refreshLocalEntitlement()
        if didProcess, SessionStore.shared.isAuthenticated {
            await SessionStore.shared.reloadProfile()
        }
    }

    private func acknowledgeAndFinish(
        _ transaction: Transaction,
        signedTransactionInfo: String
    ) async throws {
        guard Self.entitlementProductIDs.contains(transaction.productID) else { return }
        try await transactionGate.perform(transactionID: transaction.id) { [self] in
            try await performAcknowledgement(
                transaction,
                signedTransactionInfo: signedTransactionInfo
            )
        }
    }

    private func performAcknowledgement(
        _ transaction: Transaction,
        signedTransactionInfo: String
    ) async throws {
        guard SessionStore.shared.isAuthenticated else {
            // 未登录（Guideline 5.1.1(v)）：所有环境都先保留 JWS；正式环境登录后
            // 走 verify，Staging 登录后则可从 currentEntitlements 取回交易 ID 授权。
            try await storePendingJWSAndFinish(transaction, signedTransactionInfo: signedTransactionInfo)
            await refreshLocalEntitlement()
            return
        }
        #if STAGING
        guard let stagingToken = await tokenStore.stagingToken(), !stagingToken.isEmpty else {
            throw AppleAuthError.stagingTokenRequired
        }
        struct Body: Encodable, Sendable { let productId: String; let transactionId: String }
        let _: IapAcknowledgeResponse = try await client.request(
            "/api/testing/ios/apple-iap/grant",
            method: .post,
            body: Body(productId: transaction.productID, transactionId: String(transaction.id)),
            requiresAuth: true,
            headers: ["X-IOS-Staging-Token": stagingToken]
        )
        #else
        var pending = await tokenStore.pendingIapTransactions()
        if !pending.contains(signedTransactionInfo) {
            pending.append(signedTransactionInfo)
            try await tokenStore.setPendingIapTransactions(pending)
        }
        try await verifyWithServer(signedTransactionInfo)
        pending.removeAll { $0 == signedTransactionInfo }
        try await tokenStore.setPendingIapTransactions(pending)
        #endif
        await transaction.finish()
    }

    #if STAGING
    private func retryStagingCurrentEntitlements() async {
        guard SessionStore.shared.isAuthenticated else { return }
        var pending = Set(await tokenStore.pendingIapTransactions())
        var didAck = false
        // Signed-out purchases and restores are finished after their JWS is
        // persisted, so retry from currentEntitlements rather than unfinished.
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  Self.entitlementProductIDs.contains(transaction.productID)
            else { continue }
            do {
                try await acknowledgeAndFinish(
                    transaction,
                    signedTransactionInfo: result.jwsRepresentation
                )
                pending.remove(result.jwsRepresentation)
                didAck = true
            } catch {
                // Keep the saved JWS marker so a later authenticated launch retries.
            }
        }
        try? await tokenStore.setPendingIapTransactions(Array(pending))
        if didAck {
            await SessionStore.shared.reloadProfile()
        }
    }
    #endif

    #if !STAGING
    private func verifyWithServer(_ signedTransactionInfo: String) async throws {
        struct Body: Encodable, Sendable { let signedTransactionInfo: String }
        let _: IapAcknowledgeResponse = try await client.request(
            "/api/payments/apple-iap/verify",
            method: .post,
            body: Body(signedTransactionInfo: signedTransactionInfo),
            requiresAuth: true
        )
    }

    private func retryPendingServerAcknowledgements() async {
        guard SessionStore.shared.isAuthenticated else { return }
        var remaining = Set(await tokenStore.pendingIapTransactions())
        var didVerify = false
        var attempted = Set<String>()
        for await result in Transaction.unfinished {
            guard case .verified(let transaction) = result,
                  Self.entitlementProductIDs.contains(transaction.productID)
            else { continue }
            let value = result.jwsRepresentation
            guard remaining.contains(value) else { continue }
            attempted.insert(value)
            do {
                try await verifyWithServer(value)
                await transaction.finish()
                remaining.remove(value)
                didVerify = true
            } catch {
                // Keep the JWS so the next launch can retry without finishing the transaction.
            }
        }
        for value in Array(remaining) {
            guard attempted.insert(value).inserted else { continue }
            do {
                try await verifyWithServer(value)
                remaining.remove(value)
                didVerify = true
            } catch {
                // Still not acknowledged by the business server.
            }
        }
        // Finished purchases and App Store offer-code redemptions may never
        // enter the local pending queue. currentEntitlements is the durable
        // StoreKit source for those transactions, including lifetime access.
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  Self.entitlementProductIDs.contains(transaction.productID)
            else { continue }
            let value = result.jwsRepresentation
            guard attempted.insert(value).inserted else { continue }
            do {
                try await verifyWithServer(value)
                await transaction.finish()
                remaining.remove(value)
                didVerify = true
            } catch {
                // StoreKit will expose the entitlement again on the next
                // authenticated launch, so a transient failure is retried.
            }
        }
        try? await tokenStore.setPendingIapTransactions(Array(remaining))
        // 整批补验只刷新一次会员状态，避免逐笔 verify 后各请求一次 /api/auth/me。
        if didVerify {
            await SessionStore.shared.reloadProfile()
        }
    }
    #endif

    private func verified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let value): return value
        case .unverified: throw PurchaseError.unverified
        }
    }

    private func productOrder(_ id: String) -> Int {
        Self.productIDs.firstIndex(of: id) ?? Int.max
    }

    private func fail(_ error: Error) {
        switch error as? StoreKitError {
        case .systemError(let underlying):
            fail(UserFacingError.genericFailure(for: underlying).localizedDescription)
        case .unknown:
            fail(UserFacingError.genericFailure(for: error).localizedDescription)
        case .networkError(let underlying):
            fail(UserFacingError.message(for: underlying))
        default:
            fail(UserFacingError.message(for: error))
        }
    }

    private func fail(_ value: String) {
        state = .failed(value)
        message = value
    }
}

nonisolated private struct AccountTokenResponse: Decodable, Sendable { let appAccountToken: String }
nonisolated private struct IapAcknowledgeResponse: Decodable, Sendable { let success: Bool }

nonisolated private enum PurchaseError: LocalizedError {
    case invalidAccountToken
    case unverified
    case unknownResult

    var errorDescription: String? {
        switch self {
        case .invalidAccountToken: NSLocalizedString("membership_account_token_invalid", value: "购买账户标识无效", comment: "")
        case .unverified: NSLocalizedString("membership_unverified", value: "Apple 无法验证这笔交易", comment: "")
        case .unknownResult: NSLocalizedString("membership_unknown_result", value: "未知购买结果", comment: "")
        }
    }
}
