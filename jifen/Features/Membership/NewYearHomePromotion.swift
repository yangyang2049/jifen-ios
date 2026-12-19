import StoreKit
import SwiftUI

/// Keep StoreKit and account checks outside the sheet. No presentation is consumed on a failed lookup.
struct NewYearHomePromotion: View {
    let homeAvailable: Bool
    @Binding var isPresenting: Bool
    @Environment(SessionStore.self) private var session
    @State private var manager = StoreKitPurchaseManager.shared
    @State private var product: Product?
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
            price: eligible || checkoutActive ? product?.displayPrice : nil,
            signedIn: session.isAuthenticated, checkout: { await checkout($0) }
        )
        .modifier(MembershipQuoteRefresh(enabled: homeAvailable && eligible && !checkoutActive) {
            guard NewYearLifetimeOffer.available(at: .now), AppFeatureFlags.accountFeaturesEnabled else {
                product = nil
                return
            }
            let account = session.user?.id
            await manager.refreshLocalEntitlement()
            guard !Task.isCancelled, eligible else { return }
            if session.isAuthenticated {
                guard await session.reloadProfile() else {
                    if !Task.isCancelled { product = nil }
                    return
                }
            }
            guard !Task.isCancelled, eligible, account == session.user?.id else { return }
            let quote = await NewYearLifetimeOffer.loadProduct()
            guard !Task.isCancelled, eligible, account == session.user?.id else { return }
            product = quote
        })
        .onChange(of: session.user?.id) { _, _ in
            product = nil
            completed = false
        }
        .onChange(of: eligible) { _, allowed in
            if !allowed && !checkoutActive { product = nil }
        }
    }

    private func checkout(_ action: NewYearCheckout) async -> String? {
        guard !checkoutActive, eligible, let product else { return nil }
        checkoutActive = true
        defer { checkoutActive = false }
        switch action {
        case .restore:
            await manager.restorePurchases()
        case .purchase:
            let storefront = await StoreKit.Storefront.current?.countryCode
            guard eligible, NewYearLifetimeOffer.matches(product, storefront: storefront) else {
                self.product = nil
                return nil
            }
            await manager.purchase(product)
        }
        if session.isVIP || (action == .purchase && manager.state == .succeeded) {
            completed = true
            self.product = nil
            return nil
        }
        if manager.state == .cancelled { return nil }
        if action == .restore && manager.state == .succeeded {
            return NSLocalizedString("weekend_membership_restore_empty", value: "未找到可恢复的终身会员购买", comment: "")
        }
        return manager.message
    }
}
