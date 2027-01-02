import CoreImage
import Foundation
import StoreKit
import UIKit
#if targetEnvironment(simulator)
import StoreKitTest
#endif
import XCTest
@testable import jifen

final class WeekendMembershipTests: XCTestCase {
    private func date(_ value: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: value))
    }

    func testShanghaiWeekendAndOncePerWeekAcrossYearBoundary() throws {
        let thursday = try date("2026-12-31T15:59:59Z")
        let friday = try date("2026-12-31T16:00:00Z")
        let sunday = try date("2027-01-03T15:59:59Z")
        let monday = try date("2027-01-03T16:00:00Z")
        let nextFriday = try date("2027-01-08T00:00:00Z")

        XCTAssertFalse(WeekendMembershipSchedule.canPresent(at: thursday, lastShownAt: nil))
        XCTAssertTrue(WeekendMembershipSchedule.canPresent(at: friday, lastShownAt: nil))
        XCTAssertTrue(WeekendMembershipSchedule.isActive(at: sunday))
        XCTAssertFalse(WeekendMembershipSchedule.isActive(at: monday))
        XCTAssertFalse(WeekendMembershipSchedule.canPresent(at: sunday, lastShownAt: friday))
        XCTAssertFalse(WeekendMembershipSchedule.canPresent(at: friday, lastShownAt: nextFriday))
        XCTAssertTrue(WeekendMembershipSchedule.canPresent(at: nextFriday, lastShownAt: sunday))
    }

    @MainActor
    func testNewYearOfferWindowPriceAndWeekendExclusion() throws {
        let before = try date("2026-12-24T14:59:59Z")
        let start = try date("2026-12-24T15:00:00Z")
        let lastDay = try date("2027-01-03T14:59:59Z")
        let end = try date("2027-01-03T15:00:00Z")
        XCTAssertFalse(NewYearLifetimeOffer.isWithinWindow(at: before, storefront: "CHN"))
        XCTAssertTrue(NewYearLifetimeOffer.isWithinWindow(at: start, storefront: "CHN"))
        XCTAssertTrue(NewYearLifetimeOffer.isWithinWindow(at: lastDay, storefront: "CHN"))
        XCTAssertFalse(NewYearLifetimeOffer.isWithinWindow(at: end, storefront: "CHN"))
        let window = try XCTUnwrap(NewYearLifetimeOffer.rates["CHN"]).window
        XCTAssertEqual(window, start..<end)
        let quote = NewYearOfferPrice(storefront: "CHN", displayName: "Lifetime", current: "¥20", regular: "¥48", window: window)
        XCTAssertTrue(quote.remaining(at: start, locale: Locale(identifier: "en")).contains("10 days"))
        XCTAssertEqual(quote.remaining(at: lastDay, locale: .current), NSLocalizedString("new_year_last_day", comment: ""))
        let lifetime = StoreKitPurchaseManager.lifetimeProductID
        XCTAssertTrue(NewYearLifetimeOffer.priceEligible(
            productID: lifetime, storefront: "CHN", currencyCode: "CNY", price: 20
        ))
        for price: Decimal in [0, 20.27, 24, 47.99, 48] {
            XCTAssertFalse(NewYearLifetimeOffer.priceEligible(
                productID: lifetime, storefront: "CHN", currencyCode: "CNY", price: price
            ))
        }
        for store in ["USA", "HKG", "TWN", nil] {
            XCTAssertFalse(NewYearLifetimeOffer.priceEligible(
                productID: lifetime, storefront: store, currencyCode: "CNY", price: 20
            ))
        }
        XCTAssertFalse(NewYearLifetimeOffer.priceEligible(
            productID: lifetime, storefront: "CHN", currencyCode: "USD", price: 20
        ))
        XCTAssertFalse(NewYearLifetimeOffer.priceEligible(
            productID: StoreKitPurchaseManager.monthlyProductID, storefront: "CHN", currencyCode: "CNY", price: 20
        ))
        // 跨年窗口覆盖的周末由跨年活动占用，周末活动不展示；活动结束后恢复。
        let fridayInWindow = try date("2026-12-25T02:00:00Z")
        let sundayInWindow = try date("2027-01-03T02:00:00Z")
        let nextFriday = try date("2027-01-08T02:00:00Z")
        XCTAssertTrue(NewYearLifetimeOffer.isWithinWindow(at: fridayInWindow, storefront: "CHN"))
        XCTAssertTrue(WeekendMembershipSchedule.isActive(at: fridayInWindow))
        XCTAssertTrue(NewYearLifetimeOffer.isWithinWindow(at: sundayInWindow, storefront: "CHN"))
        XCTAssertTrue(WeekendMembershipSchedule.isActive(at: sundayInWindow))
        XCTAssertFalse(NewYearLifetimeOffer.isWithinWindow(at: nextFriday, storefront: "CHN"))
        XCTAssertTrue(WeekendMembershipSchedule.isActive(at: nextFriday))
    }

    @MainActor
    func testNewYearStorefrontPricingAndReleaseTimes() throws {
        let rates = NewYearLifetimeOffer.rates
        let sku = StoreKitPurchaseManager.lifetimeProductID
        XCTAssertEqual(rates.count, 175)
        for (store, rate) in rates {
            XCTAssertEqual(rate.window.upperBound.timeIntervalSince(rate.window.lowerBound), 10 * 86_400)
            XCTAssertTrue(NewYearLifetimeOffer.priceEligible(
                productID: sku, storefront: store, currencyCode: rate.currency, price: rate.offer
            ), store)
            XCTAssertFalse(NewYearLifetimeOffer.priceEligible(
                productID: sku, storefront: store, currencyCode: rate.currency, price: rate.regular
            ), store)
            XCTAssertFalse(NewYearLifetimeOffer.priceEligible(
                productID: sku, storefront: store, currencyCode: "XXX", price: rate.offer
            ), store)
        }
        let offers: [(String, String, Decimal)] = [
            ("TWN", "TWD", 99), ("JPN", "JPY", 500), ("KOR", "KRW", 5000),
            ("USA", "USD", Decimal(349) / 100), ("FRA", "EUR", Decimal(399) / 100), ("DEU", "EUR", Decimal(399) / 100),
            ("ESP", "EUR", Decimal(399) / 100), ("PRT", "EUR", Decimal(399) / 100), ("MEX", "MXN", 74), ("BRA", "BRL", Decimal(249) / 10)
        ]
        for (store, currency, amount) in offers {
            XCTAssertTrue(NewYearLifetimeOffer.priceEligible(
                productID: sku, storefront: store, currencyCode: currency, price: amount
            ), store)
        }
        XCTAssertFalse(NewYearLifetimeOffer.priceEligible(productID: sku, storefront: "JPN", currencyCode: "JPY", price: 550))
        XCTAssertFalse(NewYearLifetimeOffer.priceEligible(productID: sku, storefront: nil, currencyCode: "USD", price: Decimal(349) / 100))
        let midnight = try date("2026-12-25T00:00:00Z")
        XCTAssertTrue(NewYearLifetimeOffer.isWithinWindow(at: midnight, storefront: "DEU"))
        XCTAssertFalse(NewYearLifetimeOffer.isWithinWindow(at: midnight, storefront: "USA"))
        XCTAssertTrue(NewYearLifetimeOffer.isWithinWindow(at: try date("2026-12-25T04:00:00Z"), storefront: "USA"))
        XCTAssertFalse(NewYearLifetimeOffer.isWithinWindow(at: try date("2027-01-04T04:00:00Z"), storefront: "USA"))
        XCTAssertFalse(NewYearLifetimeOffer.isWithinWindow(at: midnight, storefront: nil))
    }

    func testNewYearAutomaticSheetPrecedesBannerAndDoesNotRepeatOnRelaunch() {
        XCTAssertEqual(NewYearHomePlacement.resolve(available: true, presented: false, seen: false), .automatic)
        XCTAssertEqual(NewYearHomePlacement.resolve(available: true, presented: true, seen: false), .hidden)
        XCTAssertEqual(NewYearHomePlacement.resolve(available: true, presented: true, seen: true), .hidden)
        XCTAssertEqual(NewYearHomePlacement.resolve(available: true, presented: false, seen: true), .banner)
    }

    func testNewYearNoPresentationOrBannerWhenQuoteOrEligibilityIsLost() {
        for seen in [false, true] {
            for presented in [false, true] {
                XCTAssertEqual(NewYearHomePlacement.resolve(available: false, presented: presented, seen: seen), .hidden)
            }
        }
    }

    func testStoreKitQuotesRespectMainlandStorefrontAndDoNotConvertForeignPrices() {
        XCTAssertTrue(MembershipStoreQuote.isMainlandPromotion(storefront: "CHN", currency: "CNY"))
        XCTAssertFalse(MembershipStoreQuote.isMainlandPromotion(storefront: "CHN", currency: "USD"))
        XCTAssertFalse(MembershipStoreQuote.isMainlandPromotion(storefront: "USA", currency: "USD"))
        XCTAssertFalse(MembershipStoreQuote.isMainlandPromotion(storefront: nil, currency: "CNY"))
        func valid(_ store: String?, _ currency: String, _ display: String, price: Decimal = 48) -> Bool {
            MembershipStoreQuote.isValid(storefront: store, currency: currency, price: price, displayPrice: display)
        }
        XCTAssertTrue(valid("CHN", "CNY", "¥48.00"))
        XCTAssertTrue(valid("CHN", "CNY", "CN¥20", price: 20))
        XCTAssertFalse(valid("CHN", "USD", "$6.99"))
        XCTAssertFalse(valid("CHN", "CNY", "US$6.99"))
        XCTAssertFalse(valid("CHN", "CNY", "USD 6.99"))
        XCTAssertFalse(valid("CHN", "CNY", " "))
        XCTAssertFalse(valid("CHN", "CNY", "¥0", price: 0))
        XCTAssertFalse(valid(nil, "USD", "$6.99"))
        XCTAssertTrue(valid("USA", "USD", "$6.99", price: 6.99))
        XCTAssertTrue(valid("HKG", "HKD", "HK$48"))
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testMainlandLifetimeQuoteFromStoreKit() async throws {
        try await checkQuote(storefront: "CHN", locale: "zh_CN")
    }

    @MainActor
    func testOverseasLifetimeQuotesFromStoreKit() async throws {
        for (store, locale) in [("USA", "en_US"), ("FRA", "fr_FR"), ("TWN", "zh_TW"),
                                ("JPN", "ja_JP"), ("KOR", "ko_KR"), ("BRA", "pt_BR"), ("MEX", "es_MX"),
                                ("DEU", "de_DE"), ("ESP", "es_ES"), ("PRT", "pt_PT"), ("CAN", "fr_CA"),
                                ("SAU", "ar_SA"), ("RUS", "ru_RU"), ("DNK", "da_DK")] {
            try await checkQuote(storefront: store, locale: locale)
        }
    }

    @MainActor
    private func simulatedStore(storefront: String, locale: String) throws -> SKTestSession {
        let rate = try XCTUnwrap(NewYearLifetimeOffer.rates[storefront])
        // Keep this local to the test. Never attach a test store to the shipping scheme.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".storekit")
        let sku = StoreKitPurchaseManager.lifetimeProductID
        let config = """
        {
          "identifier": "\(UUID().uuidString)",
          "products": [{
            "displayPrice": "\(rate.offer)", "familyShareable": false, "internalID": "10001",
            "localizations": [{"description": "Test", "displayName": "Fixture-\(storefront)", "locale": "\(locale)"}],
            "productID": "\(sku)", "referenceName": "Fixture-\(storefront)", "type": "NonConsumable"
          }],
          "nonRenewingSubscriptions": [], "subscriptionGroups": [],
          "settings": {"_locale": "\(locale)", "_storefront": "\(storefront)"},
          "version": {"major": 3, "minor": 0}
        }
        """
        try Data(config.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = try SKTestSession(contentsOf: file)
        store.storefront = storefront
        store.locale = Locale(identifier: locale)
        return store
    }

    private enum StoreFixtureError: Error {
        case wrongStore(expected: String, observed: String?)
        case unexpectedProduct(expected: String, observed: String)
    }

    // Storefront.current may still describe the previous session even when the
    // new catalog is ready. Never combine that result with a different store.
    @MainActor
    private func simulatedProduct(in storefront: String) async throws -> Product {
        let sku = StoreKitPurchaseManager.lifetimeProductID
        var country = await Storefront.current?.countryCode
        for _ in 0..<30 where country != storefront {
            try await Task.sleep(for: .milliseconds(100))
            country = await Storefront.current?.countryCode
        }
        guard country == storefront else {
            throw StoreFixtureError.wrongStore(expected: storefront, observed: country)
        }
        let products = try await Product.products(for: [sku])
        let product = try XCTUnwrap(products.first)
        let after = await Storefront.current?.countryCode
        guard after == storefront else {
            throw StoreFixtureError.wrongStore(expected: storefront, observed: after)
        }
        let marker = "Fixture-\(storefront)"
        guard product.displayName == marker else {
            throw StoreFixtureError.unexpectedProduct(expected: marker, observed: product.displayName)
        }
        return product
    }

    @MainActor
    func testSimulatedStorefrontTransitionRejectsPreviousQuote() async throws {
        let previous: Product
        do {
            let usa = try simulatedStore(storefront: "USA", locale: "en_US")
            defer { usa.resetToDefaultState() }
            previous = try await simulatedProduct(in: "USA")
        }
        let china = try simulatedStore(storefront: "CHN", locale: "zh_CN")
        defer { china.resetToDefaultState() }
        let fresh = try await simulatedProduct(in: "CHN")
        XCTAssertEqual(fresh.priceFormatStyle.currencyCode, "CNY")
        let stale = try await MembershipStoreQuote.currentProduct(matching: previous, quotedStorefront: "USA")
        XCTAssertNil(stale)
        XCTAssertNil(NewYearLifetimeOffer.price(for: previous, storefront: "CHN", at: try date("2026-12-26T00:00:00Z")))
    }

    @MainActor
    private func checkQuote(storefront: String, locale: String) async throws {
        let rate = try XCTUnwrap(NewYearLifetimeOffer.rates[storefront])
        let store = try simulatedStore(storefront: storefront, locale: locale)
        defer { store.resetToDefaultState() }
        let product = try await simulatedProduct(in: storefront)
        let country = await Storefront.current?.countryCode
        XCTAssertEqual(country, storefront)
        XCTAssertEqual(product.priceFormatStyle.currencyCode, rate.currency)
        XCTAssertEqual(product.price, rate.offer)
        XCTAssertTrue(MembershipStoreQuote.isValid(product, storefront: country))
        XCTAssertTrue(NewYearLifetimeOffer.priceEligible(
            productID: product.id, storefront: country, currencyCode: product.priceFormatStyle.currencyCode, price: product.price
        ))
        let quote = try XCTUnwrap(NewYearLifetimeOffer.price(
            for: product, storefront: country, at: try date("2026-12-26T00:00:00Z")
        ))
        XCTAssertEqual(quote.displayName, product.displayName)
        XCTAssertEqual(quote.current, product.displayPrice)
        XCTAssertEqual(quote.regular, rate.regular.formatted(product.priceFormatStyle))
        XCTAssertNotEqual(quote.current, quote.regular)
        XCTAssertTrue(quote.buyLabel.contains(product.displayPrice))
        let switched = try await MembershipStoreQuote.currentProduct(matching: product, quotedStorefront: storefront == "USA" ? "CAN" : "USA")
        XCTAssertNil(switched)
        let verified = try await MembershipStoreQuote.currentProduct(matching: product)
        XCTAssertEqual(verified?.displayPrice, product.displayPrice)
        XCTContext.runActivity(named: "StoreKit \(storefront) ∙ \(product.displayPrice) ∙ \(quote.regular)") { _ in }
    }
    #endif

    func testOfferingWindowAcceptsJSONIntegersAndFoundationNumbers() throws {
        let start = try date("2026-11-27T09:00:00+08:00")
        let end = start.addingTimeInterval(3600)
        let integers: [String: Any] = [
            "weekend_membership": true,
            "starts_at": Int(start.timeIntervalSince1970),
            "ends_at": Int(end.timeIntervalSince1970)
        ]
        XCTAssertFalse(WeekendMembershipSchedule.isOfferingEnabled(integers, at: start.addingTimeInterval(-1)))
        XCTAssertTrue(WeekendMembershipSchedule.isOfferingEnabled(integers, at: start))
        XCTAssertFalse(WeekendMembershipSchedule.isOfferingEnabled(integers, at: end))

        let fractional: [String: Any] = [
            "weekend_membership": NSNumber(value: true),
            "starts_at": NSNumber(value: start.timeIntervalSince1970 - 0.5),
            "ends_at": end.timeIntervalSince1970 + 0.5
        ]
        XCTAssertTrue(WeekendMembershipSchedule.isOfferingEnabled(fractional, at: end))
    }

    func testOfferingRejectsMalformedWindowAndRequiresWeekendFlag() throws {
        let now = try date("2026-11-27T09:00:00+08:00")
        let monday = try date("2026-11-30T09:00:00+08:00")
        XCTAssertTrue(WeekendMembershipSchedule.isOfferingEnabled(["weekend_membership": true], at: now))
        XCTAssertFalse(WeekendMembershipSchedule.isOfferingEnabled(["weekend_membership": true], at: monday))
        XCTAssertFalse(WeekendMembershipSchedule.isOfferingEnabled([:], at: now))
        XCTAssertFalse(WeekendMembershipSchedule.isOfferingEnabled(["weekend_membership": 1], at: now))
        XCTAssertFalse(WeekendMembershipSchedule.isOfferingEnabled(
            ["weekend_membership": true, "starts_at": 0], at: now
        ))
        for start: Any in [true, "0", Double.nan, Double.infinity, NSNull(), now.timeIntervalSince1970 + 5] {
            XCTAssertFalse(WeekendMembershipSchedule.isOfferingEnabled(
                ["weekend_membership": true, "starts_at": start, "ends_at": now.timeIntervalSince1970 + 4], at: now
            ))
        }
    }

    func testOfferingRequiresOneLifetimePackageForTheExpectedProduct() {
        func isValid(paywall: Bool = true, count: Int = 1, product: String? = "lifetime") -> Bool {
            WeekendMembershipSchedule.matchesPaywall(
                hasPaywall: paywall, packageCount: count, lifetimeProductID: product, expectedProductID: "lifetime"
            )
        }
        XCTAssertTrue(isValid())
        XCTAssertFalse(isValid(paywall: false))
        XCTAssertFalse(isValid(count: 0))
        XCTAssertFalse(isValid(count: 2))
        XCTAssertFalse(isValid(product: nil))
        XCTAssertFalse(isValid(product: "monthly"))
    }

    @MainActor
    func testPublicSDKKeyValidationAndReleaseRejectsTestStore() {
        typealias Configuration = RevenueCatMembership.Configuration
        XCTAssertEqual(Configuration(key: " appl_example123 ", allowsTestStore: false)?.mode, .appStore)
        XCTAssertEqual(Configuration(key: "test_example123", allowsTestStore: true)?.mode, .testStore)
        XCTAssertNil(Configuration(key: "test_example123", allowsTestStore: false))
        for key in [nil, "", "appl_", "appl_***", "sk_example123", "$(JIFEN_REVENUECAT_SDK_KEY)"] {
            XCTAssertNil(Configuration(key: key, allowsTestStore: true))
        }
    }
}

@MainActor
final class LifetimePosterTests: XCTestCase {
    private final class RecordingSink: AnalyticsSink {
        private(set) var events: [(name: String, attributes: [String: Any])] = []
        func track(event: String, attributes: [String: Any]) {
            events.append((event, attributes))
        }
    }

    override func tearDown() {
        AppAnalytics.restoreProductionSink()
        super.tearDown()
    }

    private func date(_ value: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: value))
    }

    func testBeijingCampaignWindowLastDaysAndOtherTimeZones() throws {
        let before = try date("2026-12-24T15:59:59Z")
        let start = try date("2026-12-24T16:00:00Z") // 2026-12-25 00:00 +08
        let lastThree = try date("2026-12-31T16:00:00Z") // 2027-01-01 00:00 +08
        let tonight = try date("2027-01-02T16:00:00Z") // 2027-01-03 00:00 +08
        let end = try date("2027-01-03T16:00:00Z") // 2027-01-04 00:00 +08
        XCTAssertFalse(LifetimeMemberCampaign.isNewYearWindow(before))
        XCTAssertTrue(LifetimeMemberCampaign.isNewYearWindow(start))
        XCTAssertTrue(LifetimeMemberCampaign.isNewYearWindow(lastThree))
        XCTAssertTrue(LifetimeMemberCampaign.isNewYearWindow(tonight))
        XCTAssertFalse(LifetimeMemberCampaign.isNewYearWindow(end))
        XCTAssertEqual(LifetimeMemberCampaign.daysRemaining(lastThree), 3)
        XCTAssertEqual(LifetimeMemberCampaign.daysRemaining(tonight), 1)
        XCTAssertEqual(LifetimeMemberCampaign.bannerDeadline(days: 3), "仅剩 3 天")
        XCTAssertEqual(LifetimeMemberCampaign.bannerDeadline(days: 1), "今晚结束")
        XCTAssertEqual(LifetimeMemberCampaign.bannerDeadline(days: 4), "1 月 3 日结束")
        // 2026-12-24 07:59:59 in UTC-8 is 15:59:59Z, before Beijing midnight; one second
        // later the same west-coast clock date is already 12-25 in Beijing.
        let westCoastBefore = try date("2026-12-24T07:59:59-08:00")
        XCTAssertFalse(LifetimeMemberCampaign.isNewYearWindow(westCoastBefore))
        XCTAssertTrue(LifetimeMemberCampaign.isNewYearWindow(try date("2026-12-24T08:00:00-08:00")))
        XCTAssertEqual(LifetimeMemberCampaign.daysRemaining(try date("2026-12-25T00:00:00+08:00")), 10)
    }

    func testSimplifiedChinesePresentationGate() {
        for language in ["zh", "zh-Hans", "zh_CN", "zh-CN", "zh-SG"] {
            XCTAssertTrue(LifetimeMemberCampaign.supportsPresentation(language: language), language)
        }
        for language in ["zh-Hant", "zh_TW", "zh-HK", "zh-MO", "zh-Hant-TW", "en", "ja", "fr-CA"] {
            XCTAssertFalse(LifetimeMemberCampaign.supportsPresentation(language: language), language)
        }
    }

    func testReceiptOnlyForConfirmedNewLifetimePurchase() {
        XCTAssertTrue(LifetimeReceiptPolicy.shouldShowReceipt(
            outcome: .purchased(productID: StoreKitPurchaseManager.lifetimeProductID, isNewOrder: true),
            presentationEnabled: true
        ))
        for outcome in [
            LifetimePurchaseOutcome.purchased(productID: StoreKitPurchaseManager.lifetimeProductID, isNewOrder: false),
            .purchased(productID: StoreKitPurchaseManager.monthlyProductID, isNewOrder: true),
            .restored, .alreadyMember, .cancelled, .pending, .failed
        ] {
            XCTAssertFalse(LifetimeReceiptPolicy.shouldShowReceipt(outcome: outcome, presentationEnabled: true), "\(outcome)")
        }
        XCTAssertFalse(LifetimeReceiptPolicy.shouldShowReceipt(
            outcome: .purchased(productID: StoreKitPurchaseManager.lifetimeProductID, isNewOrder: true),
            presentationEnabled: false
        ))
        XCTAssertTrue(LifetimeMemberCampaign.isNewYearReceiptShare(source: "vip_checkout", offer: true, now: LifetimeMemberCampaign.newYearStart))
        XCTAssertTrue(LifetimeMemberCampaign.isNewYearReceiptShare(source: "guide_checkout", offer: true, now: LifetimeMemberCampaign.newYearStart))
        XCTAssertTrue(LifetimeMemberCampaign.isNewYearReceiptShare(source: "weekend_checkout", offer: true, now: LifetimeMemberCampaign.newYearStart))
        for source in ["member_center", "me_tab", "card"] {
            XCTAssertFalse(LifetimeMemberCampaign.isNewYearReceiptShare(source: source, offer: true, now: LifetimeMemberCampaign.newYearStart))
        }
        XCTAssertFalse(LifetimeMemberCampaign.isNewYearReceiptShare(source: "vip_checkout", offer: false, now: LifetimeMemberCampaign.newYearStart))
        XCTAssertFalse(LifetimeMemberCampaign.isNewYearReceiptShare(source: "vip_checkout", offer: true, now: LifetimeMemberCampaign.newYearEnd))
    }

    func testPromoPosterUsesConfirmedQuotePriceAndExpiresForReconfirmation() throws {
        let now = try date("2026-12-26T00:00:00Z")
        // iOS's shipped App Store quote is ¥20.00 while the HarmonyOS artwork bakes in
        // ¥20.27. The poster repaints the price row from the quote, so any positive
        // display price is allowed and never the legacy artwork number.
        XCTAssertEqual(LifetimeMemberCampaign.newYearArtworkPrice, "¥20.27")
        XCTAssertTrue(LifetimeMemberCampaign.hasNewYearDiscount(price: "¥20.00"))
        XCTAssertTrue(LifetimeMemberCampaign.hasNewYearDiscount(price: "¥20.27"))
        XCTAssertFalse(LifetimeMemberCampaign.hasNewYearDiscount(price: "¥48"))
        XCTAssertEqual(LifetimeMemberCampaign.displayAmount("¥20.00"), 20)
        XCTAssertEqual(LifetimeMemberCampaign.displayAmount("$19.99"), 19.99)
        XCTAssertEqual(LifetimeMemberCampaign.displayAmount("¥2,980"), 2980)
        XCTAssertEqual(LifetimeMemberCampaign.displayAmount("$1,234.56"), 1234.56)
        XCTAssertNil(LifetimeMemberCampaign.displayAmount(""))
        XCTAssertNil(LifetimeMemberCampaign.displayAmount("¥0.00"))
        XCTAssertTrue(LifetimeReceiptPolicy.allowsPromoPoster(confirmed: true, displayedPrice: "¥20.00", now: now))
        XCTAssertTrue(LifetimeReceiptPolicy.allowsPromoPoster(confirmed: true, displayedPrice: "¥20.27", now: now))
        XCTAssertFalse(LifetimeReceiptPolicy.allowsPromoPoster(confirmed: true, displayedPrice: "", now: now))
        XCTAssertFalse(LifetimeReceiptPolicy.allowsPromoPoster(confirmed: false, displayedPrice: "¥20.00", now: now))
        XCTAssertFalse(LifetimeReceiptPolicy.allowsPromoPoster(confirmed: true, displayedPrice: "¥20.00", now: LifetimeMemberCampaign.newYearEnd))
        let validUntil = try XCTUnwrap(LifetimeReceiptPolicy.promoValidity(confirmedAt: now, now: now))
        XCTAssertEqual(validUntil.timeIntervalSince(now), 60, accuracy: 0.001)
        XCTAssertFalse(LifetimeReceiptPolicy.isQuoteExpired(validUntil: validUntil, now: now.addingTimeInterval(59)))
        XCTAssertTrue(LifetimeReceiptPolicy.isQuoteExpired(validUntil: validUntil, now: now.addingTimeInterval(60)))
        XCTAssertTrue(LifetimeReceiptPolicy.isQuoteExpired(validUntil: nil, now: now))
        XCTAssertNil(LifetimeReceiptPolicy.promoValidity(confirmedAt: LifetimeMemberCampaign.newYearEnd, now: LifetimeMemberCampaign.newYearEnd))
        let nearEnd = LifetimeMemberCampaign.newYearEnd.addingTimeInterval(-10)
        XCTAssertEqual(try XCTUnwrap(LifetimeReceiptPolicy.promoValidity(confirmedAt: nearEnd, now: nearEnd)),
                       LifetimeMemberCampaign.newYearEnd)
        XCTAssertEqual(LifetimeSaveDecision.resolve(status: .allowed), .save)
        XCTAssertEqual(LifetimeSaveDecision.resolve(status: .notDetermined), .requestPermission)
        XCTAssertEqual(LifetimeSaveDecision.resolve(status: .denied), .permissionDenied)
    }

    func testShippedPriceConfigurationStillRejectsOldAnomaly() throws {
        let rate = try XCTUnwrap(NewYearLifetimeOffer.rates["CHN"])
        XCTAssertEqual(rate.offer, 20)
        XCTAssertEqual(rate.regular, 48)
        let sku = StoreKitPurchaseManager.lifetimeProductID
        XCTAssertTrue(NewYearLifetimeOffer.priceEligible(productID: sku, storefront: "CHN", currencyCode: "CNY", price: 20))
        XCTAssertFalse(NewYearLifetimeOffer.priceEligible(productID: sku, storefront: "CHN", currencyCode: "CNY", price: 20.27))
        let now = try date("2026-12-26T00:00:00Z")
        // The quote eligibility still rejects the old 20.27 anomaly, while the promo
        // poster accepts the real ¥20.00 quote because its price row is repainted.
        XCTAssertTrue(LifetimeReceiptPolicy.allowsPromoPoster(confirmed: true, displayedPrice: "¥20.00", now: now))
    }

    func testDailyPosterBeforeHistoryLoads() async {
        let sample = ScoreboardRecordSummary(id: "cold", gameType: .tennis, timestamp: 1,
                                            team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 0)
        let model = ScoreboardRecordsViewModel(summaryLoader: { [sample] }, notificationCenter: NotificationCenter())
        let rows = await model.finishedSummariesForPoster()
        XCTAssertEqual(LifetimePosterPolicy.recentGames(from: rows), [.tennis])
    }

    func testDailyPosterProjectRankingCompletionHeadlineAndScores() {
        let ranked = LifetimePosterPolicy.projects(games: [.pingpong, .badminton, .pingpong, .tennis])
        XCTAssertEqual(ranked.map(\.game), [.pingpong, .badminton])
        XCTAssertEqual(ranked.map(\.count), [2, 1])
        // Equal frequency prefers the most recent appearance.
        XCTAssertEqual(LifetimePosterPolicy.projects(games: [.tennis, .pingpong]).map(\.game), [.tennis, .pingpong])
        // Singles and doubles share one artwork; the most played variant supplies the score.
        let grouped = LifetimePosterPolicy.projects(games: [.billiards, .eightBall, .eightBall])
        XCTAssertEqual(grouped.count, 1)
        XCTAssertEqual(grouped[0].game, .eightBall)
        XCTAssertEqual(grouped[0].count, 3)
        // Completion fills empty slots from home/default with two different icons.
        let completed = LifetimePosterPolicy.complete(ranked: [], home: [.pingpong, .pingpong])
        XCTAssertEqual(completed.count, 2)
        XCTAssertNotEqual(completed[0].assetName, completed[1].assetName)
        XCTAssertEqual(completed[0].game, .pingpong)
        XCTAssertEqual(completed[1].game, .basketball)
        XCTAssertEqual(LifetimePosterPolicy.complete(ranked: ranked, home: [.pingpong]).count, 2)
        XCTAssertEqual(LifetimePosterPolicy.headline(picks: ranked), "记录每一场精彩对决")
        XCTAssertEqual(LifetimePosterPolicy.headline(picks: completed), "记录每一场精彩对决")
        let cardHistory = [LifetimePosterProject(game: .guandan, assetName: "icon_3d_playing_cards", count: 2, first: 0)]
        XCTAssertEqual(LifetimePosterPolicy.headline(picks: cardHistory), "打球、打牌，都能记分")
        let historyPlusCardFallback = [
            LifetimePosterProject(game: .football, assetName: "icon_3d_football", count: 1, first: 0),
            LifetimePosterProject(game: .guandan, assetName: "icon_3d_playing_cards", count: 0, first: 1)
        ]
        XCTAssertEqual(LifetimePosterPolicy.headline(picks: historyPlusCardFallback), "记录每一场精彩对决")
        XCTAssertEqual(LifetimePosterPolicy.sampleScore(for: .basketball), ["86", "82"])
        XCTAssertEqual(LifetimePosterPolicy.sampleScore(for: .football), ["3", "2"])
        XCTAssertEqual(LifetimePosterPolicy.sampleScore(for: .tennis), ["6", "4"])
        XCTAssertEqual(LifetimePosterPolicy.sampleScore(for: .nineBall), ["9", "6"])
        XCTAssertEqual(LifetimePosterPolicy.sampleScore(for: .guandan), ["K", "9"])
        XCTAssertEqual(LifetimePosterPolicy.sampleScore(for: .badminton), ["21", "18"])
        let records = [
            ScoreboardRecordSummary(id: "old", gameType: .pingpong, timestamp: 1, team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 0),
            ScoreboardRecordSummary(id: "new", gameType: .badminton, timestamp: 3, team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 0),
            ScoreboardRecordSummary(id: "mid", gameType: .badminton, timestamp: 2, team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 0)
        ]
        XCTAssertEqual(LifetimePosterPolicy.recentGames(from: records), [.badminton, .badminton, .pingpong])
        let tied = ScoreboardRecordSummary(id: "z", gameType: .tennis, timestamp: 3, team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 0)
        XCTAssertEqual(LifetimePosterPolicy.recentGames(from: records + [tied], limit: 1), [.tennis])
        let config = QuickStartConfig(primarySport: .tennis, secondarySport: .volleyball, tertiarySport: .basketball)
        let picks = LifetimePosterPolicy.picks(records: [], config: config, isWide: false)
        XCTAssertEqual(picks.map(\.game), [.tennis, .volleyball])
    }

    func testPosterQRLinksDecodeForDailyAndPromoExports() throws {
        XCTAssertEqual(LifetimePosterPolicy.posterQRURL(promo: false),
                       "https://jifenqi.com/download?utm_source=ios&utm_medium=qr&utm_campaign=vip_daily")
        XCTAssertEqual(LifetimePosterPolicy.posterQRURL(promo: true),
                       "https://jifenqi.com/download?utm_source=ios&utm_medium=qr&utm_campaign=vip_ny2027")
        let picks = [
            LifetimePosterProject(game: .basketball, assetName: "icon_3d_basketball", count: 2, first: 0),
            LifetimePosterProject(game: .badminton, assetName: "icon_3d_badminton", count: 1, first: 1)
        ]
        let daily = try XCTUnwrap(LifetimePosterRenderer.renderDaily(picks: picks))
        let promo = try XCTUnwrap(LifetimePosterRenderer.renderNewYear(price: "¥20.00", regular: "¥48.00"))
        if let directory = ProcessInfo.processInfo.environment["JIFEN_B_SHARE_EXPORT_DIR"], !directory.isEmpty {
            let root = URL(fileURLWithPath: directory, isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            for (name, image) in [("daily", daily), ("new-year", promo)] {
                try XCTUnwrap(image.pngData()).write(to: root.appendingPathComponent("poster-\(name).png"))
            }
        }
        XCTAssertEqual(daily.size, CGSize(width: 1240, height: 1804))
        XCTAssertEqual(promo.size, CGSize(width: 1240, height: 1788))
        // The repainted price row follows the quote, not the baked-in HarmonyOS ¥20.27.
        let otherPrice = try XCTUnwrap(LifetimePosterRenderer.renderNewYear(price: "¥10.00", regular: "¥48.00"))
        XCTAssertNotEqual(promo.pngData(), otherPrice.pngData())
        if let raw = UIImage(named: "vip_new_year_poster") {
            XCTAssertNotEqual(promo.pngData(), raw.pngData())
            let rendered = try XCTUnwrap(promo.cgImage)
            let original = try XCTUnwrap(raw.cgImage)
            let region = CGRect(x: 300, y: 1070, width: 640, height: 140)
            XCTAssertNotEqual(pixelBytes(rendered, region: region), pixelBytes(original, region: region))
        }
        for (image, promo, expected) in [
            (daily, false, LifetimePosterPolicy.posterQRURL(promo: false)),
            (promo, true, LifetimePosterPolicy.posterQRURL(promo: true))
        ] {
            for width: CGFloat in [720, 1080, 1240] {
                let data = try XCTUnwrap(LifetimePosterRenderer.jpeg(image, width: width, quality: 0.8))
                let compressed = try XCTUnwrap(UIImage(data: data))
                let decoded = try decodeQR(compressed)
                XCTAssertEqual(decoded, expected, "promo=\(promo) width=\(width)")
                XCTAssertFalse(decoded?.contains("ui-test") == true)
                XCTAssertFalse(decoded?.contains("JF2027") == true)
            }
        }
        // Retry/render failure policy: missing picks still renders the template with defaults.
        let fallback = try XCTUnwrap(LifetimePosterRenderer.renderDaily(picks: []))
        XCTAssertEqual(fallback.size, CGSize(width: 1240, height: 1804))
    }

    func testLifetimeShareAnalyticsContractAndImpressionDedup() {
        let sink = RecordingSink()
        AppAnalytics.installSinkForTesting(sink)
        LifetimeShareAnalytics.track(source: "member_center", promo: false, result: .entryView)
        LifetimeShareAnalytics.track(source: "weekend_checkout", promo: true, result: .receiptView)
        LifetimeShareAnalytics.track(source: "vip_checkout", promo: false, result: .posterView)
        LifetimeShareAnalytics.track(source: "vip_checkout", promo: false, result: .saved)
        LifetimeShareAnalytics.track(source: "vip_checkout", promo: false, result: .sharePanel)
        LifetimeShareAnalytics.track(source: "vip_checkout", promo: false, result: .saveFailed)
        LifetimeShareAnalytics.track(source: "vip_checkout", promo: false, result: .shareFailed)
        XCTAssertEqual(sink.events.count, 7)
        for event in sink.events {
            XCTAssertEqual(event.name, "select_content")
            XCTAssertEqual(event.attributes["content_type"] as? String, "lifetime_share")
            XCTAssertNotNil(event.attributes["source_page"])
            XCTAssertNotNil(event.attributes["item_id"])
            XCTAssertNotNil(event.attributes["result"])
            XCTAssertEqual(event.attributes.count, 4)
        }
        XCTAssertEqual(sink.events[0].attributes["item_id"] as? String, "daily")
        XCTAssertEqual(sink.events[1].attributes["item_id"] as? String, "new-year-2027")
        XCTAssertEqual(sink.events[1].attributes["source_page"] as? String, "weekend_checkout")
        let impression = LifetimeShareImpression()
        XCTAssertTrue(impression.consume("entry"))
        XCTAssertFalse(impression.consume("entry"))
        XCTAssertTrue(impression.consume("poster"))
    }

    private func pixelBytes(_ image: CGImage, region: CGRect) -> Data? {
        guard let cropped = image.cropping(to: region) else { return nil }
        let width = cropped.width
        let height = cropped.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Data(buffer)
    }

    private func decodeQR(_ image: UIImage) throws -> String? {
        guard let cgImage = image.cgImage else { return nil }
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let features = detector.features(in: CIImage(cgImage: cgImage))
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
    }
}
