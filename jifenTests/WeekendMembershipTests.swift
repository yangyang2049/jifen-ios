import Foundation
import StoreKit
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
        let quote = NewYearOfferPrice(storefront: "CHN", current: "¥20", regular: "¥48", window: window)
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
    private func checkQuote(storefront: String, locale: String) async throws {
        let rate = try XCTUnwrap(NewYearLifetimeOffer.rates[storefront])
        // Keep this local to the test. Never attach a test store to the shipping scheme.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".storekit")
        let sku = StoreKitPurchaseManager.lifetimeProductID
        let config = """
        {
          "identifier": "\(UUID().uuidString)",
          "products": [{
            "displayPrice": "\(rate.offer)", "familyShareable": false, "internalID": "10001",
            "localizations": [{"description": "Test", "displayName": "Lifetime", "locale": "en_US"}],
            "productID": "\(sku)", "referenceName": "Lifetime", "type": "NonConsumable"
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
        defer { store.resetToDefaultState() }
        let products = try await Product.products(for: [sku])
        let product = try XCTUnwrap(products.first)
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
