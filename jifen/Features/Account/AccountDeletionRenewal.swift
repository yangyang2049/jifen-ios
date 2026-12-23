import Foundation
import StoreKit
import UIKit

/// 账号注销页：注销前自动续费风险的纯逻辑判定（无 SwiftUI / StoreKit 依赖，便于定向测试）。
///
/// 数据来源：
/// - membership：/api/auth/me 的账号会员主档（billingCycle / expiresAt / status / purchaseChannel /
///   可选的 autoRenew）。有效会员只代表权益存在，不能直接推断已开通自动续费。
/// - lookup：GET /api/payments/subscription/status 返回的账号自动续费事实（只读）。
/// - localStore：本机 Apple ID 的 StoreKit 当前权益（含已停售旧年卡、月卡、终身）。
///
/// 判定原则：
/// 1. 只有拿到明确的自动续费事实（lookup.autoRenew / membership.autoRenew / StoreKit willAutoRenew）
///    才展示确定的开/关；拿不到时用「状态未知」中性提醒，不虚构已开通。
/// 2. 终身 / 无会员本身不续费，不误报续费风险；若本机 Apple 订阅仍有效则按订阅风险展示。
/// 3. 注销账号不会取消任何渠道的订阅，只给出对应渠道的查看/取消指引，不把打开管理页当成已取消。
nonisolated enum AccountRenewalChannel: String, Equatable, Sendable {
    case appleIAP = "apple_iap"
    case huaweiIAP = "huawei_iap"
    case wechat
    case googlePlay = "google_play"
    case other
    case unknown
}

nonisolated enum AccountDeletionRenewalKind: String, Equatable, Sendable {
    case autoRenewOn = "auto_renew_on"
    case autoRenewOff = "auto_renew_off"
    case lifetimeNoRenewal = "lifetime_no_renewal"
    case noMembership = "no_membership"
    case unknown
}

nonisolated enum AccountDeletionRenewalDialogReminder: String, Equatable, Sendable {
    case on
    case unknown
    case none
}

nonisolated enum AccountDeletionRenewalLookupOutcome: String, Equatable, Sendable {
    case ok
    case failed
    case skipped
}

nonisolated struct AccountDeletionMembershipSource: Equatable, Sendable {
    var activeEntitlement: Bool
    var hasMembershipRecord: Bool
    var billingCycle: String?
    var expiresAt: String?
    var status: String?
    var identitySummary: String?
    var purchaseChannel: String?
    var autoRenew: Bool?

    init(
        activeEntitlement: Bool,
        hasMembershipRecord: Bool,
        billingCycle: String? = nil,
        expiresAt: String? = nil,
        status: String? = nil,
        identitySummary: String? = nil,
        purchaseChannel: String? = nil,
        autoRenew: Bool? = nil
    ) {
        self.activeEntitlement = activeEntitlement
        self.hasMembershipRecord = hasMembershipRecord
        self.billingCycle = billingCycle
        self.expiresAt = expiresAt
        self.status = status
        self.identitySummary = identitySummary
        self.purchaseChannel = purchaseChannel
        self.autoRenew = autoRenew
    }
}

nonisolated struct AccountSubscriptionStatusFacts: Equatable, Sendable {
    var outcome: AccountDeletionRenewalLookupOutcome
    var autoRenew: Bool?
    var active: Bool?
    var billingCycle: String?
    var currentPeriodEnd: String?

    init(
        outcome: AccountDeletionRenewalLookupOutcome,
        autoRenew: Bool? = nil,
        active: Bool? = nil,
        billingCycle: String? = nil,
        currentPeriodEnd: String? = nil
    ) {
        self.outcome = outcome
        self.autoRenew = autoRenew
        self.active = active
        self.billingCycle = billingCycle
        self.currentPeriodEnd = currentPeriodEnd
    }
}

/// 本机 StoreKit 当前有效权益的单一交易事实。
nonisolated enum StoreSubscriptionProductID {
    static let monthly = "iscoreboard_monthly_vip"
    static let yearly = "iscoreboard_yearly_vip"
    static let lifetime = "iscoreboard_lifetime_vip"
}

nonisolated struct LocalStoreEntitlementItem: Equatable, Sendable {
    var productID: String
    /// nil 仅用于买断型（终身）交易。
    var accessExpiration: Date?
    /// true = 仍会续费；false = 已取消自动续费；nil = StoreKit 未给出明确状态。
    var autoRenew: Bool?

    init(productID: String, accessExpiration: Date?, autoRenew: Bool?) {
        self.productID = productID
        self.accessExpiration = accessExpiration
        self.autoRenew = autoRenew
    }
}

nonisolated struct LocalStoreRenewalFacts: Equatable, Sendable {
    var active: Bool
    var lifetime: Bool
    var billingCycle: String?
    var expiresAt: Date?
    var autoRenew: Bool?

    init(
        active: Bool = false,
        lifetime: Bool = false,
        billingCycle: String? = nil,
        expiresAt: Date? = nil,
        autoRenew: Bool? = nil
    ) {
        self.active = active
        self.lifetime = lifetime
        self.billingCycle = billingCycle
        self.expiresAt = expiresAt
        self.autoRenew = autoRenew
    }

    /// 合并本机多项 StoreKit 权益。仍然存在的周期订阅优先于终身（可能仍在扣费）；
    /// 周期订阅中只要有一项明确仍续费就按续费中处理，否则任一未知即未知，全部已取消才算已取消。
    static func combine(_ items: [LocalStoreEntitlementItem], now: Date = Date()) -> LocalStoreRenewalFacts {
        let subscriptions = items.filter { item in
            guard !isLifetimeProduct(item) else { return false }
            guard let expiration = item.accessExpiration else { return false }
            return expiration > now
        }
        if !subscriptions.isEmpty {
            guard let selected = subscriptions.max(by: { ($0.accessExpiration ?? .distantFuture) < ($1.accessExpiration ?? .distantFuture) }) else {
                return LocalStoreRenewalFacts()
            }
            let autoRenew: Bool?
            if subscriptions.contains(where: { $0.autoRenew == true }) {
                autoRenew = true
            } else if subscriptions.contains(where: { $0.autoRenew == nil }) {
                autoRenew = nil
            } else {
                autoRenew = false
            }
            return LocalStoreRenewalFacts(
                active: true,
                lifetime: false,
                billingCycle: billingCycle(forProductID: selected.productID),
                expiresAt: subscriptions.compactMap(\.accessExpiration).max(),
                autoRenew: autoRenew
            )
        }
        let hasLifetime = items.contains { item in
            isLifetimeProduct(item) && item.accessExpiration == nil
        }
        if hasLifetime {
            return LocalStoreRenewalFacts(active: true, lifetime: true, billingCycle: "lifetime", expiresAt: nil, autoRenew: nil)
        }
        return LocalStoreRenewalFacts()
    }

    private static func isLifetimeProduct(_ item: LocalStoreEntitlementItem) -> Bool {
        item.productID == StoreSubscriptionProductID.lifetime || AccountDeletionRenewalPolicy.isLifetimeRenewalCycle(item.productID)
    }

    private static func billingCycle(forProductID productID: String) -> String {
        if productID == StoreSubscriptionProductID.monthly { return "monthly" }
        if productID == StoreSubscriptionProductID.yearly { return "yearly" }
        if productID == StoreSubscriptionProductID.lifetime { return "lifetime" }
        return productID
    }
}

nonisolated struct AccountDeletionRenewalFacts: Equatable, Sendable {
    var membership: AccountDeletionMembershipSource
    var lookup: AccountSubscriptionStatusFacts
    var localStore: LocalStoreRenewalFacts?
}

nonisolated struct AccountDeletionRenewalDecision: Equatable, Sendable {
    var kind: AccountDeletionRenewalKind
    var showNotice: Bool
    var channel: AccountRenewalChannel
    /// 是否展示「管理订阅」入口（Apple 渠道或渠道未知 / 本机 Apple 订阅）
    var showManageAction: Bool
    /// 是否展示对应渠道的官方取消指引链接
    var showSupportLink: Bool
    var multipleSubscriptions: Bool
    var localSubscriptionInvolved: Bool
    var dialogReminder: AccountDeletionRenewalDialogReminder
    var expiresAt: Date?
}

nonisolated enum AccountDeletionRenewalPolicy {
    private enum InternalKind: Int {
        case none = 0
        case lifetime = 1
        case off = 2
        case unknown = 3
        case on = 4
    }

    private static let lifetimeMarkers = ["lifetime", "life_time", "permanent", "permant", "forever", "终身", "永久"]

    static func isLifetimeRenewalCycle(_ cycle: String?) -> Bool {
        let normalized = (cycle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        return lifetimeMarkers.contains { normalized.contains($0) }
    }

    static func normalizeChannel(_ raw: String?) -> AccountRenewalChannel {
        let normalized = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return .unknown }
        switch normalized {
        case "apple_iap", "apple", "app_store", "appstore", "ios", "ios_iap":
            return .appleIAP
        case "huawei_iap", "huawei", "harmonyos_iap", "harmonyos":
            return .huaweiIAP
        case "wechat", "wechat_pay", "wxpay":
            return .wechat
        case "google_play", "google", "play":
            return .googlePlay
        case "system", "unknown":
            return .unknown
        default:
            return .other
        }
    }

    static func membershipSource(from user: AppUser?, profileUnavailable: Bool) -> AccountDeletionMembershipSource {
        guard let user else {
            // 资料读取失败时不能推断为无会员，按中性未知处理。
            return AccountDeletionMembershipSource(activeEntitlement: profileUnavailable, hasMembershipRecord: false)
        }
        let membership = user.membership
        return AccountDeletionMembershipSource(
            activeEntitlement: user.isVIP,
            hasMembershipRecord: membership != nil,
            billingCycle: membership?.billingCycle,
            expiresAt: membership?.expiresAt,
            status: membership?.status,
            identitySummary: membership?.identitySummary,
            purchaseChannel: membership?.purchaseChannel,
            autoRenew: membership?.autoRenew
        )
    }

    static func evaluate(_ facts: AccountDeletionRenewalFacts) -> AccountDeletionRenewalDecision {
        let accountKind = resolveAccountKind(facts.membership, lookup: facts.lookup)
        let localKind = resolveLocalKind(facts.localStore)
        let accountSubscriptionActive = isSubscriptionActive(accountKind)
        let localSubscriptionActive = isSubscriptionActive(localKind)

        var mergedKind = accountKind
        if severity(localKind) > severity(mergedKind) {
            mergedKind = localKind
        }

        let localDrivesPrimary = localSubscriptionActive
            && (!accountSubscriptionActive || severity(localKind) > severity(accountKind))
        let accountChannel = normalizeChannel(facts.membership.purchaseChannel)
        let channel: AccountRenewalChannel
        if localDrivesPrimary {
            channel = .appleIAP
        } else if mergedKind == .lifetime, facts.localStore?.lifetime == true,
                  accountKind == .none || accountChannel == .unknown {
            channel = .appleIAP
        } else {
            channel = accountChannel
        }

        let kind = publicKind(mergedKind)
        let showNotice = kind != .noMembership
        let actionRelevant = kind == .autoRenewOn || kind == .unknown
        let showManageAction = actionRelevant && (channel == .appleIAP || channel == .unknown || localSubscriptionActive)
        let showSupportLink = actionRelevant && AccountSubscriptionManagementLinks.supportsGuide(for: channel)

        let dialogReminder: AccountDeletionRenewalDialogReminder
        switch kind {
        case .autoRenewOn: dialogReminder = .on
        case .unknown: dialogReminder = .unknown
        default: dialogReminder = .none
        }

        var expiresAt: Date?
        if kind == .autoRenewOff {
            if localDrivesPrimary {
                expiresAt = facts.localStore?.expiresAt
            } else if facts.lookup.outcome == .ok, let end = facts.lookup.currentPeriodEnd {
                expiresAt = APIDateParser.date(from: end)
            } else if let raw = facts.membership.expiresAt {
                expiresAt = APIDateParser.date(from: raw)
            }
        }

        return AccountDeletionRenewalDecision(
            kind: kind,
            showNotice: showNotice,
            channel: channel,
            showManageAction: showManageAction,
            showSupportLink: showSupportLink,
            multipleSubscriptions: accountSubscriptionActive && localSubscriptionActive,
            localSubscriptionInvolved: localSubscriptionActive,
            dialogReminder: dialogReminder,
            expiresAt: expiresAt
        )
    }

    private static func resolveExplicitAutoRenew(
        membership: AccountDeletionMembershipSource,
        lookup: AccountSubscriptionStatusFacts
    ) -> Bool? {
        if lookup.outcome == .ok, let autoRenew = lookup.autoRenew {
            return autoRenew
        }
        return membership.autoRenew
    }

    private static func isLifetimeMembershipSource(_ membership: AccountDeletionMembershipSource) -> Bool {
        guard membership.activeEntitlement, membership.hasMembershipRecord else { return false }
        if isLifetimeRenewalCycle(membership.billingCycle) || isLifetimeRenewalCycle(membership.identitySummary) {
            return true
        }
        // 与会员页/鸿蒙一致：有效会员主档 expiresAt 为 null 表示终身有效。
        return membership.expiresAt == nil
    }

    private static func resolveAccountKind(
        _ membership: AccountDeletionMembershipSource,
        lookup: AccountSubscriptionStatusFacts
    ) -> InternalKind {
        let lifetime = isLifetimeMembershipSource(membership)
        let isSubscriptionMember = membership.activeEntitlement && membership.hasMembershipRecord && !lifetime
        let lookupLifetime = lookup.outcome == .ok
            && lookup.active != false
            && isLifetimeRenewalCycle(lookup.billingCycle)
        let lookupCycle = lookup.billingCycle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lookupActiveSubscription = lookup.outcome == .ok
            && !lookupLifetime
            && (lookup.active == true
                || (lookup.active != false
                    && !lookupCycle.isEmpty
                    && !isLifetimeRenewalCycle(lookupCycle)))
        let explicit = resolveExplicitAutoRenew(membership: membership, lookup: lookup)

        if explicit == true {
            return .on
        }
        if explicit == false {
            if lookupLifetime { return .lifetime }
            if isSubscriptionMember || lookupActiveSubscription { return .off }
            if lifetime { return .lifetime }
            // 旧版仅 role/plan 的会员没有续费事实，保持中性。
            if membership.activeEntitlement { return .unknown }
            return .none
        }
        if isSubscriptionMember { return .unknown }
        if lifetime { return .lifetime }
        if membership.activeEntitlement { return .unknown }
        return .none
    }

    private static func resolveLocalKind(_ local: LocalStoreRenewalFacts?) -> InternalKind {
        guard let local, local.active else { return .none }
        if local.lifetime { return .lifetime }
        if local.autoRenew == true { return .on }
        if local.autoRenew == false { return .off }
        return .unknown
    }

    private static func isSubscriptionActive(_ kind: InternalKind) -> Bool {
        kind == .on || kind == .unknown || kind == .off
    }

    private static func severity(_ kind: InternalKind) -> Int { kind.rawValue }

    private static func publicKind(_ kind: InternalKind) -> AccountDeletionRenewalKind {
        switch kind {
        case .on: return .autoRenewOn
        case .unknown: return .unknown
        case .off: return .autoRenewOff
        case .lifetime: return .lifetimeNoRenewal
        case .none: return .noMembership
        }
    }
}

/// 官方订阅管理入口与各渠道取消指引链接（Apple / 华为 / Google Play 官方页面）。
nonisolated enum AccountSubscriptionManagementLinks {
    static let manageSubscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!
    static let appleSupportZH = "https://support.apple.com/zh-cn/118428"
    static let appleSupportZHTW = "https://support.apple.com/zh-tw/118428"
    static let appleSupportEN = "https://support.apple.com/en-us/118428"
    static let huaweiSupportZH = "https://consumer.huawei.com/cn/support/content/zh-cn00729195/"
    static let huaweiSupportEN = "https://consumer.huawei.com/en/support/content/en-us00729195/"
    static let googlePlaySupport = "https://support.google.com/googleplay/answer/7011419"

    static func supportsGuide(for channel: AccountRenewalChannel) -> Bool {
        switch channel {
        case .appleIAP, .huaweiIAP, .googlePlay: return true
        case .wechat, .other, .unknown: return false
        }
    }

    static func guideURL(for channel: AccountRenewalChannel, language: String?) -> URL? {
        switch channel {
        case .appleIAP:
            let lower = (language ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.contains("hant") || lower.contains("tw") || lower.contains("hk") || lower.contains("mo") {
                return URL(string: appleSupportZHTW)
            }
            if lower.hasPrefix("zh") {
                return URL(string: appleSupportZH)
            }
            return URL(string: appleSupportEN)
        case .huaweiIAP:
            let lower = (language ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return URL(string: lower.hasPrefix("zh") ? huaweiSupportZH : huaweiSupportEN)
        case .googlePlay:
            return URL(string: googlePlaySupport)
        case .wechat, .other, .unknown:
            return nil
        }
    }

    static func preferredLanguageCode() -> String {
        Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"
    }
}

/// Apple 订阅管理入口：优先系统 App Store 订阅管理页，失败时回退到官方网页入口。
@MainActor
enum SubscriptionManagementLauncher {
    static func openManageSubscriptions() async -> Bool {
        if let scene = activeWindowScene() {
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                return true
            } catch {
                // 系统管理页打不开时回退到 Apple 官方订阅管理页。
            }
        }
        return await open(AccountSubscriptionManagementLinks.manageSubscriptionsURL)
    }

    static func open(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            UIApplication.shared.open(url, options: [:]) { success in
                continuation.resume(returning: success)
            }
        }
    }

    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

/// GET /api/payments/subscription/status（只读，与鸿蒙共用契约）。
/// 查询失败、超时或缺少 autoRenew 一律返回 failed，由页面按「状态未知」中性提醒。
nonisolated enum AccountSubscriptionStatusLookup {
    private struct Payload: Decodable, Sendable {
        var productId: String?
        var billingCycle: String?
        var autoRenew: Bool?
        var planTier: String?
        var subscriptionStatus: String?
        var currentPeriodEnd: String?
        var benefits: [String]?
    }

    private struct Response: Decodable, Sendable {
        var success: Bool?
        var data: Payload?
        // 兼容直接返回 payload 的网关形态
        var productId: String?
        var billingCycle: String?
        var autoRenew: Bool?
        var planTier: String?
        var subscriptionStatus: String?
        var currentPeriodEnd: String?
        var benefits: [String]?
    }

    private static func facts(from response: Response) -> AccountSubscriptionStatusFacts {
        let payload = response.data ?? Payload(
            productId: response.productId,
            billingCycle: response.billingCycle,
            autoRenew: response.autoRenew,
            planTier: response.planTier,
            subscriptionStatus: response.subscriptionStatus,
            currentPeriodEnd: response.currentPeriodEnd,
            benefits: response.benefits
        )
        if response.success == false {
            return AccountSubscriptionStatusFacts(outcome: .failed)
        }
        guard let autoRenew = payload.autoRenew else {
            return AccountSubscriptionStatusFacts(outcome: .failed)
        }
        let normalizedStatus = (payload.subscriptionStatus ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let active: Bool? = normalizedStatus.isEmpty ? nil : (normalizedStatus == "active")
        return AccountSubscriptionStatusFacts(
            outcome: .ok,
            autoRenew: autoRenew,
            active: active,
            billingCycle: payload.billingCycle,
            currentPeriodEnd: payload.currentPeriodEnd
        )
    }

    static func decode(_ data: Data) -> AccountSubscriptionStatusFacts {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            return AccountSubscriptionStatusFacts(outcome: .failed)
        }
        return facts(from: response)
    }

    static func fetch(client: APIClient = .shared) async -> AccountSubscriptionStatusFacts {
        let eligibility: (authenticated: Bool, simulated: Bool) = await MainActor.run {
            let session = SessionStore.shared
            return (session.state == .authenticated && session.user != nil, session.isSimulatedUITestSession)
        }
        guard eligibility.authenticated, !eligibility.simulated else {
            return AccountSubscriptionStatusFacts(outcome: .skipped)
        }
        do {
            let response: Response = try await client.request(
                "/api/payments/subscription/status",
                requiresAuth: true,
                timeout: 8,
                retries: 0
            )
            return facts(from: response)
        } catch {
            return AccountSubscriptionStatusFacts(outcome: .failed)
        }
    }
}