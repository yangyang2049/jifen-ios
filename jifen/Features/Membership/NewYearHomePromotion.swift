import StoreKit
import SwiftUI

/// Keep StoreKit and account checks outside the sheet. No presentation is consumed on a failed lookup.
struct NewYearHomePromotion: View {
    let homeAvailable: Bool
    @Binding var isPresenting: Bool
    @Environment(SessionStore.self) private var session
    @State private var manager = StoreKitPurchaseManager.shared
    @State private var quote: NewYearLifetimeOffer.Quote?
    @State private var checkoutActive = false
    @State private var completed = false

    private var eligible: Bool {
        guard session.canReceiveMembershipOffer, !completed else { return false }
        switch manager.state {
        case .pending, .purchasing, .loading: return false
        default: return true
        }
    }

    var body: some View {
        NewYearOfferPresenter(
            homeAvailable: homeAvailable, isPresenting: $isPresenting,
            price: eligible || checkoutActive ? quote?.price : nil,
            signedIn: session.isAuthenticated, checkout: { await checkout($0) }
        )
        .modifier(MembershipQuoteRefresh(enabled: homeAvailable && eligible && !checkoutActive) { store in
            if store != quote?.price.storefront { quote = nil }
            guard NewYearLifetimeOffer.isWithinWindow(at: .now, storefront: store), AppFeatureFlags.accountFeaturesEnabled else {
                quote = nil
                return
            }
            let account = session.user?.id
            await manager.refreshLocalEntitlement()
            guard !Task.isCancelled, eligible else { return }
            if session.isAuthenticated {
                guard await session.reloadProfile() else {
                    if !Task.isCancelled { quote = nil }
                    return
                }
            }
            guard !Task.isCancelled, eligible, account == session.user?.id else { return }
            let refreshed = await NewYearLifetimeOffer.loadQuote(storefront: store)
            guard !Task.isCancelled, eligible, account == session.user?.id else { return }
            quote = refreshed
        })
        .onChange(of: session.user?.id) { _, _ in
            quote = nil
            completed = false
        }
        .onChange(of: eligible) { _, allowed in
            if !allowed && !checkoutActive { quote = nil }
        }
    }

    private func checkout(_ action: NewYearCheckout) async -> String? {
        guard !checkoutActive, eligible, let quote else { return nil }
        checkoutActive = true
        defer { checkoutActive = false }
        switch action {
        case .restore:
            await manager.restorePurchases()
        case .purchase:
            let storefront = await StoreKit.Storefront.current?.countryCode
            guard eligible, NewYearLifetimeOffer.price(for: quote.product, storefront: storefront) == quote.price else {
                self.quote = nil
                return nil
            }
            await manager.purchase(quote.product, quotedStorefront: quote.price.storefront)
        }
        if session.isVIP || (action == .purchase && manager.state == .succeeded) {
            completed = true
            self.quote = nil
            return nil
        }
        if manager.state == .cancelled { return nil }
        if action == .restore && manager.state == .succeeded {
            return NSLocalizedString("weekend_membership_restore_empty", value: "未找到可恢复的终身会员购买", comment: "")
        }
        return manager.message
    }
}
