import XCTest
@testable import jifen

final class AccountDeletionRenewalTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var futureDate: Date { now.addingTimeInterval(30 * 24 * 3600) }
    private var futureISO: String { ISO8601DateFormatter().string(from: futureDate) }

    private func facts(
        membership: AccountDeletionMembershipSource = AccountDeletionMembershipSource(
            activeEntitlement: false,
            hasMembershipRecord: false
        ),
        lookup: AccountSubscriptionStatusFacts = AccountSubscriptionStatusFacts(outcome: .skipped),
        local: LocalStoreRenewalFacts? = nil
    ) -> AccountDeletionRenewalFacts {
        AccountDeletionRenewalFacts(membership: membership, lookup: lookup, localStore: local)
    }

    // MARK: - 账号会员 + 服务端订阅事实

    func testLegacyYearlyWithoutExplicitAutoRenewIsUnknownNeutralReminder() {
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "yearly",
                expiresAt: futureISO,
                status: "active",
                purchaseChannel: "apple_iap"
            ),
            lookup: AccountSubscriptionStatusFacts(outcome: .failed)
        ))
        XCTAssertEqual(decision.kind, .unknown)
        XCTAssertTrue(decision.showNotice)
        XCTAssertEqual(decision.channel, .appleIAP)
        XCTAssertTrue(decision.showManageAction)
        XCTAssertTrue(decision.showSupportLink)
        XCTAssertEqual(decision.dialogReminder, .unknown)
        XCTAssertNil(decision.expiresAt)
    }

    func testMonthlyAutoRenewOnFromLookupShowsActiveReminder() {
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "monthly",
                expiresAt: futureISO,
                status: "active",
                purchaseChannel: "apple_iap"
            ),
            lookup: AccountSubscriptionStatusFacts(
                outcome: .ok,
                autoRenew: true,
                active: true,
                billingCycle: "monthly",
                currentPeriodEnd: futureISO
            )
        ))
        XCTAssertEqual(decision.kind, .autoRenewOn)
        XCTAssertTrue(decision.showManageAction)
        XCTAssertTrue(decision.showSupportLink)
        XCTAssertEqual(decision.dialogReminder, .on)
        XCTAssertNil(decision.expiresAt)
    }

    func testCancelledSubscriptionKeepsAccessUntilExpiryWithoutActions() {
        let end = "2027-02-01T00:00:00.000Z"
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "monthly",
                expiresAt: futureISO,
                status: "active",
                purchaseChannel: "apple_iap"
            ),
            lookup: AccountSubscriptionStatusFacts(
                outcome: .ok,
                autoRenew: false,
                active: true,
                billingCycle: "monthly",
                currentPeriodEnd: end
            )
        ))
        XCTAssertEqual(decision.kind, .autoRenewOff)
        XCTAssertEqual(decision.expiresAt, APIDateParser.date(from: end))
        XCTAssertFalse(decision.showManageAction)
        XCTAssertFalse(decision.showSupportLink)
        XCTAssertEqual(decision.dialogReminder, .none)
    }

    func testMembershipAutoRenewFalseFallsBackToMembershipExpiryDate() {
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "yearly",
                expiresAt: futureISO,
                status: "cancelled",
                purchaseChannel: "apple_iap",
                autoRenew: false
            ),
            lookup: AccountSubscriptionStatusFacts(outcome: .failed)
        ))
        XCTAssertEqual(decision.kind, .autoRenewOff)
        XCTAssertEqual(decision.expiresAt, APIDateParser.date(from: futureISO))
        XCTAssertEqual(decision.dialogReminder, .none)
    }

    func testInactiveCancelledMembershipDoesNotReportRenewalRisk() {
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: false,
                hasMembershipRecord: true,
                billingCycle: "monthly",
                expiresAt: "2026-01-01T00:00:00.000Z",
                status: "cancelled",
                purchaseChannel: "apple_iap",
                autoRenew: false
            ),
            lookup: AccountSubscriptionStatusFacts(outcome: .ok, autoRenew: false, active: false, billingCycle: "monthly")
        ))
        XCTAssertEqual(decision.kind, .noMembership)
        XCTAssertFalse(decision.showNotice)
        XCTAssertEqual(decision.dialogReminder, .none)
        XCTAssertFalse(decision.showManageAction)
        XCTAssertFalse(decision.showSupportLink)
    }

    func testLifetimeAccountHasNoRenewalToCancel() {
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "lifetime",
                expiresAt: nil,
                status: "active",
                identitySummary: "终身会员",
                purchaseChannel: "apple_iap"
            ),
            lookup: AccountSubscriptionStatusFacts(outcome: .failed)
        ))
        XCTAssertEqual(decision.kind, .lifetimeNoRenewal)
        XCTAssertTrue(decision.showNotice)
        XCTAssertFalse(decision.showManageAction)
        XCTAssertFalse(decision.showSupportLink)
        XCTAssertEqual(decision.dialogReminder, .none)
    }

    func testLegacyRoleOnlyVIPWithoutMembershipRecordStaysUnknown() {
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(activeEntitlement: true, hasMembershipRecord: false),
            lookup: AccountSubscriptionStatusFacts(outcome: .skipped)
        ))
        XCTAssertEqual(decision.kind, .unknown)
        XCTAssertEqual(decision.channel, .unknown)
        XCTAssertTrue(decision.showManageAction)
        XCTAssertFalse(decision.showSupportLink)
        XCTAssertEqual(decision.dialogReminder, .unknown)
    }

    func testNoMembershipAndFailedLookupShowsNoRenewalNotice() {
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            lookup: AccountSubscriptionStatusFacts(outcome: .failed)
        ))
        XCTAssertEqual(decision.kind, .noMembership)
        XCTAssertFalse(decision.showNotice)
        XCTAssertEqual(decision.dialogReminder, .none)
        XCTAssertFalse(decision.showManageAction)
        XCTAssertFalse(decision.showSupportLink)
    }

    // MARK: - 渠道与取消指引

    func testChannelSpecificCancellationGuidanceAndManageEntry() {
        let huawei = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "monthly",
                expiresAt: futureISO,
                status: "active",
                purchaseChannel: "huawei_iap"
            ),
            lookup: AccountSubscriptionStatusFacts(outcome: .ok, autoRenew: true, active: true)
        ))
        XCTAssertEqual(huawei.kind, .autoRenewOn)
        XCTAssertEqual(huawei.channel, .huaweiIAP)
        XCTAssertFalse(huawei.showManageAction)
        XCTAssertTrue(huawei.showSupportLink)
        XCTAssertEqual(
            AccountSubscriptionManagementLinks.guideURL(for: huawei.channel, language: "zh-Hans")?.absoluteString,
            AccountSubscriptionManagementLinks.huaweiSupportZH
        )

        let wechat = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "monthly",
                expiresAt: futureISO,
                status: "active",
                purchaseChannel: "wechat_pay"
            ),
            lookup: AccountSubscriptionStatusFacts(outcome: .ok, autoRenew: true, active: true)
        ))
        XCTAssertEqual(wechat.channel, .wechat)
        XCTAssertFalse(wechat.showManageAction)
        XCTAssertFalse(wechat.showSupportLink)

        let google = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "monthly",
                expiresAt: futureISO,
                status: "active",
                purchaseChannel: "google_play"
            ),
            lookup: AccountSubscriptionStatusFacts(outcome: .ok, autoRenew: true, active: true)
        ))
        XCTAssertEqual(google.channel, .googlePlay)
        XCTAssertFalse(google.showManageAction)
        XCTAssertTrue(google.showSupportLink)
        XCTAssertEqual(
            AccountSubscriptionManagementLinks.guideURL(for: google.channel, language: "en")?.absoluteString,
            AccountSubscriptionManagementLinks.googlePlaySupport
        )
    }

    func testOfficialLinksPreserveAppleAndHuaweiLocales() {
        XCTAssertEqual(AccountSubscriptionManagementLinks.manageSubscriptionsURL.absoluteString, "https://apps.apple.com/account/subscriptions")
        XCTAssertEqual(
            AccountSubscriptionManagementLinks.guideURL(for: .appleIAP, language: "zh-Hans")?.absoluteString,
            AccountSubscriptionManagementLinks.appleSupportZH
        )
        XCTAssertEqual(
            AccountSubscriptionManagementLinks.guideURL(for: .appleIAP, language: "zh-Hant")?.absoluteString,
            AccountSubscriptionManagementLinks.appleSupportZHTW
        )
        XCTAssertEqual(
            AccountSubscriptionManagementLinks.guideURL(for: .appleIAP, language: "en")?.absoluteString,
            AccountSubscriptionManagementLinks.appleSupportEN
        )
        XCTAssertEqual(
            AccountSubscriptionManagementLinks.guideURL(for: .huaweiIAP, language: "en-US")?.absoluteString,
            AccountSubscriptionManagementLinks.huaweiSupportEN
        )
        XCTAssertNil(AccountSubscriptionManagementLinks.guideURL(for: .wechat, language: "zh-Hans"))
        XCTAssertNil(AccountSubscriptionManagementLinks.guideURL(for: .other, language: "en"))
        XCTAssertNil(AccountSubscriptionManagementLinks.guideURL(for: .unknown, language: "en"))
    }

    // MARK: - 本机 StoreKit 权益（月卡 / 旧年卡 / 终身 / 已取消 / 未知）

    func testLocalStoreCombineSupportsLegacyYearlyMonthlyLifetimeAndCancelled() {
        let activeYearly = LocalStoreEntitlementItem(
            productID: StoreSubscriptionProductID.yearly,
            accessExpiration: futureDate,
            autoRenew: true
        )
        let expiredMonthly = LocalStoreEntitlementItem(
            productID: StoreSubscriptionProductID.monthly,
            accessExpiration: now.addingTimeInterval(-60),
            autoRenew: true
        )
        let yearly = LocalStoreRenewalFacts.combine([activeYearly, expiredMonthly], now: now)
        XCTAssertEqual(yearly.active, true)
        XCTAssertEqual(yearly.lifetime, false)
        XCTAssertEqual(yearly.billingCycle, "yearly")
        XCTAssertEqual(yearly.autoRenew, true)
        XCTAssertEqual(yearly.expiresAt, futureDate)

        let monthlyCancelled = LocalStoreRenewalFacts.combine([
            LocalStoreEntitlementItem(productID: StoreSubscriptionProductID.monthly, accessExpiration: futureDate, autoRenew: false)
        ], now: now)
        XCTAssertEqual(monthlyCancelled.active, true)
        XCTAssertEqual(monthlyCancelled.billingCycle, "monthly")
        XCTAssertEqual(monthlyCancelled.autoRenew, false)
        XCTAssertEqual(monthlyCancelled.expiresAt, futureDate)

        let unknown = LocalStoreRenewalFacts.combine([
            LocalStoreEntitlementItem(productID: StoreSubscriptionProductID.yearly, accessExpiration: futureDate, autoRenew: nil)
        ], now: now)
        XCTAssertEqual(unknown.active, true)
        XCTAssertNil(unknown.autoRenew)

        let lifetime = LocalStoreRenewalFacts.combine([
            LocalStoreEntitlementItem(productID: StoreSubscriptionProductID.lifetime, accessExpiration: nil, autoRenew: nil)
        ], now: now)
        XCTAssertEqual(lifetime.active, true)
        XCTAssertEqual(lifetime.lifetime, true)
        XCTAssertEqual(lifetime.billingCycle, "lifetime")
        XCTAssertNil(lifetime.autoRenew)

        let none = LocalStoreRenewalFacts.combine([expiredMonthly], now: now)
        XCTAssertFalse(none.active)
        XCTAssertEqual(none, LocalStoreRenewalFacts())
    }

    func testLocalStoreSubscriptionDrivesPrimaryReminderWhenAccountHasNoMembership() {
        let local = LocalStoreRenewalFacts(
            active: true,
            lifetime: false,
            billingCycle: "yearly",
            expiresAt: futureDate,
            autoRenew: true
        )
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(local: local))
        XCTAssertEqual(decision.kind, .autoRenewOn)
        XCTAssertEqual(decision.channel, .appleIAP)
        XCTAssertTrue(decision.showManageAction)
        XCTAssertTrue(decision.showSupportLink)
        XCTAssertTrue(decision.localSubscriptionInvolved)
        XCTAssertFalse(decision.multipleSubscriptions)
        XCTAssertEqual(decision.dialogReminder, .on)
    }

    func testLocalStoreCancelledAndUnknownAndLifetimeStates() {
        let cancelledDate = futureDate
        let cancelled = AccountDeletionRenewalPolicy.evaluate(facts(local: LocalStoreRenewalFacts(
            active: true,
            lifetime: false,
            billingCycle: "monthly",
            expiresAt: cancelledDate,
            autoRenew: false
        )))
        XCTAssertEqual(cancelled.kind, .autoRenewOff)
        XCTAssertEqual(cancelled.expiresAt, cancelledDate)
        XCTAssertFalse(cancelled.showManageAction)
        XCTAssertEqual(cancelled.dialogReminder, .none)

        let unknown = AccountDeletionRenewalPolicy.evaluate(facts(local: LocalStoreRenewalFacts(
            active: true,
            lifetime: false,
            billingCycle: "monthly",
            expiresAt: futureDate,
            autoRenew: nil
        )))
        XCTAssertEqual(unknown.kind, .unknown)
        XCTAssertTrue(unknown.showManageAction)
        XCTAssertEqual(unknown.dialogReminder, .unknown)

        let lifetime = AccountDeletionRenewalPolicy.evaluate(facts(local: LocalStoreRenewalFacts(
            active: true,
            lifetime: true,
            billingCycle: "lifetime",
            expiresAt: nil,
            autoRenew: nil
        )))
        XCTAssertEqual(lifetime.kind, .lifetimeNoRenewal)
        XCTAssertEqual(lifetime.channel, .appleIAP)
        XCTAssertFalse(lifetime.showManageAction)
        XCTAssertEqual(lifetime.dialogReminder, .none)
    }

    func testAccountLifetimePlusLocalRenewingSubscriptionRaisesRenewalRisk() {
        let decision = AccountDeletionRenewalPolicy.evaluate(facts(
            membership: AccountDeletionMembershipSource(
                activeEntitlement: true,
                hasMembershipRecord: true,
                billingCycle: "lifetime",
                expiresAt: nil,
                status: "active",
                purchaseChannel: "apple_iap"
            ),
            local: LocalStoreRenewalFacts(
                active: true,
                lifetime: false,
                billingCycle: "monthly",
                expiresAt: futureDate,
                autoRenew: true
            )
        ))
        XCTAssertEqual(decision.kind, .autoRenewOn)
        XCTAssertEqual(decision.channel, .appleIAP)
        // 终身会员不是周期订阅，不算多渠道订阅并存；但本机 Apple 续费仍必须提示。
        XCTAssertFalse(decision.multipleSubscriptions)
        XCTAssertTrue(decision.localSubscriptionInvolved)
        XCTAssertTrue(decision.showManageAction)
        XCTAssertEqual(decision.dialogReminder, .on)
    }

    // MARK: - 账号会员接口兼容与订阅状态接口解码

    func testAppMembershipDecodingKeepsLegacyPayloadWithoutAutoRenew() throws {
        let legacy = """
        {"memberNo":"1","displayCode":"V-1","numberLabel":"NO.1","tier":"vip","billingCycle":"yearly","purchaseChannel":"apple_iap","purchasedAt":"2026-01-01","status":"active","expiresAt":"2027-01-01T00:00:00.000Z","identitySummary":"旧年卡"}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppMembership.self, from: legacy)
        XCTAssertNil(decoded.autoRenew)
        XCTAssertTrue(decoded.isActive)
        XCTAssertFalse(decoded.isLifetime)

        let withFact = """
        {"memberNo":"1","displayCode":"V-1","numberLabel":"NO.1","tier":"vip","billingCycle":"monthly","purchaseChannel":"apple_iap","purchasedAt":"2026-01-01","status":"active","expiresAt":null,"identitySummary":"月卡","autoRenew":false}
        """.data(using: .utf8)!
        let decodedFact = try JSONDecoder().decode(AppMembership.self, from: withFact)
        XCTAssertEqual(decodedFact.autoRenew, false)
    }

    func testSubscriptionStatusLookupDecodingRequiresExplicitAutoRenew() {
        let envelope = #"{"success":true,"data":{"productId":"p","billingCycle":"monthly","autoRenew":true,"subscriptionStatus":"active","currentPeriodEnd":"2027-02-01T00:00:00.000Z"}}"#
        let ok = AccountSubscriptionStatusLookup.decode(envelope.data(using: .utf8)!)
        XCTAssertEqual(ok.outcome, .ok)
        XCTAssertEqual(ok.autoRenew, true)
        XCTAssertEqual(ok.active, true)
        XCTAssertEqual(ok.billingCycle, "monthly")
        XCTAssertEqual(ok.currentPeriodEnd, "2027-02-01T00:00:00.000Z")

        let missing = #"{"success":true,"data":{"billingCycle":"monthly"}}"#
        XCTAssertEqual(AccountSubscriptionStatusLookup.decode(missing.data(using: .utf8)!).outcome, .failed)

        let rejected = #"{"success":false,"data":{"autoRenew":true}}"#
        XCTAssertEqual(AccountSubscriptionStatusLookup.decode(rejected.data(using: .utf8)!).outcome, .failed)

        let malformed = "not-json".data(using: .utf8)!
        XCTAssertEqual(AccountSubscriptionStatusLookup.decode(malformed).outcome, .failed)
    }

    // MARK: - 两档商品与旧年卡权益保留

    @MainActor
    func testTwoPurchaseTiersAndLegacyYearlyEntitlementStayRecognized() {
        XCTAssertEqual(StoreKitPurchaseManager.productIDs, [
            StoreKitPurchaseManager.monthlyProductID,
            StoreKitPurchaseManager.lifetimeProductID
        ])
        XCTAssertEqual(StoreKitPurchaseManager.productIDs.count, 2)
        XCTAssertEqual(StoreSubscriptionProductID.monthly, StoreKitPurchaseManager.monthlyProductID)
        XCTAssertEqual(StoreSubscriptionProductID.lifetime, StoreKitPurchaseManager.lifetimeProductID)
        XCTAssertTrue(StoreKitPurchaseManager.entitlementProductIDs.contains("iscoreboard_yearly_vip"))
        XCTAssertTrue(StoreKitPurchaseManager.entitlementProductIDs.isSuperset(of: StoreKitPurchaseManager.productIDs))
    }
}