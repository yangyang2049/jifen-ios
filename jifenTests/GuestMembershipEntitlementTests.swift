import XCTest
@testable import jifen

final class GuestMembershipEntitlementTests: XCTestCase {
    func testCommunityFollowsAppLanguageRegardlessOfRegion() {
        for language in ["zh-Hans", "zh-Hant", "zh-Hant-HK", "zh-SG"] {
            XCTAssertTrue(VipCommunityAvailability.supports(language), language)
        }
        for language in ["en-CN", "en-US", "ja", "es", "fr", "Base"] {
            XCTAssertFalse(VipCommunityAvailability.supports(language), language)
        }
        XCTAssertFalse(VipCommunityAvailability.supports(nil))
    }

    @MainActor
    func testAnnualMembershipCanBeRestoredButIsNotForSale() {
        XCTAssertEqual(StoreKitPurchaseManager.productIDs, ["iscoreboard_monthly_vip", "iscoreboard_lifetime_vip"])
        XCTAssertEqual(StoreKitPurchaseManager.entitlementProductIDs,
                       Set(StoreKitPurchaseManager.productIDs + ["iscoreboard_yearly_vip"]))
    }

    func testGuestMonthlyAndYearlyEntitlementsKeepVerifiedExpiryOffline() {
        let expiry = Date(timeIntervalSince1970: 2_000_000_000)
        let snapshot = LocalStoreEntitlementPolicy.combined([expiry])
        XCTAssertTrue(snapshot.isActive)
        XCTAssertEqual(snapshot.expirationDate, expiry)
        XCTAssertTrue(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: snapshot.isActive,
            expirationDate: snapshot.expirationDate,
            now: expiry.addingTimeInterval(-1)
        ))
        XCTAssertFalse(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: snapshot.isActive,
            expirationDate: snapshot.expirationDate,
            now: expiry.addingTimeInterval(1)
        ))
    }

    func testGuestLifetimeEntitlementStaysActiveWithoutExpiry() {
        let snapshot = LocalStoreEntitlementPolicy.combined([nil])
        XCTAssertTrue(snapshot.isActive)
        XCTAssertNil(snapshot.expirationDate)
        XCTAssertTrue(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: snapshot.isActive,
            expirationDate: snapshot.expirationDate,
            now: Date(timeIntervalSince1970: 4_000_000_000)
        ))
    }

    func testMultipleGuestCyclesKeepFurthestExpiryAndLifetimeWins() {
        let short = Date(timeIntervalSince1970: 2_000_000_000)
        let long = Date(timeIntervalSince1970: 3_000_000_000)
        let combined = LocalStoreEntitlementPolicy.combined([short, long, short])
        XCTAssertTrue(combined.isActive)
        XCTAssertEqual(combined.expirationDate, long)

        let withLifetime = LocalStoreEntitlementPolicy.combined([short, nil, long])
        XCTAssertTrue(withLifetime.isActive)
        XCTAssertNil(withLifetime.expirationDate)
    }

    func testVerifiedInactiveOrPrepayCredentialAloneDoesNotGrantGuestVip() {
        let empty = LocalStoreEntitlementPolicy.combined([])
        XCTAssertFalse(empty.isActive)
        XCTAssertNil(empty.expirationDate)
        // A pending JWS credential is not an entitlement snapshot.
        XCTAssertFalse(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: false,
            expirationDate: Date(timeIntervalSince1970: 3_000_000_000),
            now: Date(timeIntervalSince1970: 1_000)
        ))
    }

    func testTemporaryServerFailureKeepsLocalGuestMembershipAndServerIsNotDowngraded() {
        // Login before binding, or a failed server refresh, leaves local StoreKit access in place.
        XCTAssertEqual(
            MembershipSummarySourcePolicy.resolve(
                hasActiveServerMembership: false,
                hasLocalEntitlement: true
            ),
            .localStore
        )
        // An active account membership (lifetime or a longer term) stays authoritative
        // over an unbound guest monthly purchase.
        XCTAssertEqual(
            MembershipSummarySourcePolicy.resolve(
                hasActiveServerMembership: true,
                hasLocalEntitlement: true
            ),
            .server
        )
    }

    func testGuestSubscriptionGracePeriodKeepsAccessUntilGraceDeadline() {
        let transactionExpiration = Date(timeIntervalSince1970: 1_000)
        let graceDeadline = Date(timeIntervalSince1970: 2_000)
        let accessDeadline = LocalStoreEntitlementPolicy.effectiveAccessExpiration(
            transactionExpiration: transactionExpiration,
            isInGracePeriod: true,
            gracePeriodExpiration: graceDeadline
        )
        XCTAssertEqual(accessDeadline, graceDeadline)
        let snapshot = LocalStoreEntitlementPolicy.combined([accessDeadline])
        XCTAssertTrue(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: snapshot.isActive,
            expirationDate: snapshot.expirationDate,
            now: Date(timeIntervalSince1970: 1_500)
        ))
    }
}
