import StoreKit
import SwiftUI

/// A quote stays tied to the storefront that provided it, even when two stores use the same currency.
struct NewYearOfferPrice: Equatable {
    let storefront: String
    let displayName: String
    let current: String
    let regular: String
    let window: Range<Date>

    var buyLabel: String {
        String(format: NSLocalizedString("new_year_buy", comment: ""), current)
    }

    func remaining(at date: Date, locale: Locale) -> String {
        let days = Int(ceil(window.upperBound.timeIntervalSince(date) / 86_400))
        guard days > 1 else { return NSLocalizedString("new_year_last_day", comment: "") }
        let duration = Duration.seconds(days * 86_400).formatted(
            .units(allowed: [.days], width: .wide).locale(locale)
        )
        return String(format: NSLocalizedString("new_year_remaining", comment: ""), duration)
    }
}

@MainActor
enum NewYearLifetimeOffer {
    static let red = Color(red: 211 / 255, green: 47 / 255, blue: 47 / 255)

    // Apple publishes a reference instant per date and an hour offset per storefront.
    // These two winter dates share the same offset. Never derive this from the phone's time zone.
    static let firstDay = ISO8601DateFormatter().date(from: "2026-12-25T04:00:00Z")!
    private static let end = ISO8601DateFormatter().date(from: "2027-01-04T04:00:00Z")!

    static let lastDay = end.addingTimeInterval(-86_400)

    struct Rate: Decodable {
        let currency: String
        let regular: Decimal
        let offer: Decimal
        let offsetHours: Int

        var window: Range<Date> {
            let offset = TimeInterval(offsetHours * 3600)
            return firstDay.addingTimeInterval(offset)..<end.addingTimeInterval(offset)
        }
    }

    // App Store Connect readback, 2026-12-20. Only for eligibility and the previous price.
    // The charge and every current price label come from the same StoreKit product.
    static let rates: [String: Rate] = {
        guard let url = Bundle.main.url(forResource: "NewYear2027Prices", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rates = try? JSONDecoder().decode([String: Rate].self, from: data) else { return [:] }
        return rates
    }()

    static func isWithinWindow(at date: Date, storefront: String?) -> Bool {
        guard let storefront else { return false }
        return rates[storefront]?.window.contains(date) == true
    }

    static func priceEligible(productID: String, storefront: String?, currencyCode: String, price: Decimal) -> Bool {
        guard productID == StoreKitPurchaseManager.lifetimeProductID,
              let storefront, let rate = rates[storefront] else { return false }
        return rate.currency == currencyCode && rate.offer == price && price > 0 && price * 2 <= rate.regular
    }

    static func price(for product: Product, storefront: String?, at date: Date = .now) -> NewYearOfferPrice? {
        guard let storefront, let rate = rates[storefront], rate.window.contains(date),
              MembershipStoreQuote.isValid(product, storefront: storefront),
              priceEligible(productID: product.id, storefront: storefront,
                            currencyCode: product.priceFormatStyle.currencyCode, price: product.price) else { return nil }
        return NewYearOfferPrice(storefront: storefront, displayName: product.displayName, current: product.displayPrice,
                                 regular: rate.regular.formatted(product.priceFormatStyle), window: rate.window)
    }

    struct Quote {
        let product: Product
        let price: NewYearOfferPrice
    }

    static func loadQuote(storefront: String?) async -> Quote? {
        guard let storefront, AppFeatureFlags.accountFeaturesEnabled, AppStore.canMakePayments,
              isWithinWindow(at: .now, storefront: storefront),
              let product = try? await Product.products(for: [StoreKitPurchaseManager.lifetimeProductID]).first,
              await StoreKit.Storefront.current?.countryCode == storefront, !Task.isCancelled,
              let price = price(for: product, storefront: storefront) else { return nil }
        return Quote(product: product, price: price)
    }
}

/// Observe storefront changes separately so a new store cancels the previous store's time boundaries.
struct MembershipQuoteRefresh: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @State private var storefrontUpdate = 0
    let enabled: Bool
    let refresh: @MainActor (String?) async -> Void

    func body(content: Content) -> some View {
        let active = enabled && phase == .active
        content
            .task(id: active ? storefrontUpdate : nil) {
                guard active else { return }
                let store = await StoreKit.Storefront.current?.countryCode
                guard !Task.isCancelled else { return }
                let range = store.flatMap { NewYearLifetimeOffer.rates[$0]?.window }
                let boundaries = range.map { [$0.lowerBound, $0.upperBound].filter { $0 > .now } } ?? []
                await refresh(store)
                for date in boundaries {
                    do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow))) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    await refresh(store)
                }
            }
            .task(id: active) {
                guard active else { return }
                for await _ in StoreKit.Storefront.updates {
                    guard !Task.isCancelled else { return }
                    storefrontUpdate += 1
                }
            }
    }
}
