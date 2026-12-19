import SwiftUI

enum NewYearCheckout { case purchase, restore }

nonisolated enum NewYearHomePlacement: Equatable {
    case hidden, automatic, banner

    static func resolve(available: Bool, presented: Bool, seen: Bool) -> Self {
        guard available, !presented else { return .hidden }
        return seen ? .banner : .automatic
    }
}

/// The automatic sheet and banner share one presentation host. Keep the banner out of
/// the view hierarchy until the sheet's dismissal animation has actually finished.
struct NewYearOfferPresenter: View {
    let homeAvailable: Bool
    @Binding var isPresenting: Bool
    let price: NewYearOfferPrice?
    let signedIn: Bool
    let checkout: @MainActor @Sendable (NewYearCheckout) async -> String?
    @AppStorage("new_year_2027_popup_shown") private var seen = false
    @State private var showSheet = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let valid = price?.window.contains(context.date) == true
            let placement = NewYearHomePlacement.resolve(
                available: homeAvailable && valid, presented: isPresenting, seen: seen
            )
            VStack(spacing: 0) {
                if placement == .banner, let price {
                    Button(action: present) {
                        NewYearMembershipLabel(home: true, price: price, date: context.date)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("new_year_2027_banner")
                }
            }
            .onChange(of: placement, initial: true) { _, next in
                if next == .automatic { present() }
            }
            .onChange(of: price?.storefront) { previous, current in
                if previous != nil && previous != current { showSheet = false }
            }
            .onChange(of: valid) { _, available in
                if !available { showSheet = false }
            }
        }
        .sheet(isPresented: $showSheet, onDismiss: { isPresenting = false }) {
            if let price {
                NewYearOfferSheet(price: price, signedIn: signedIn, checkout: { await checkout($0) })
                    .onAppear { seen = true }
            }
        }
    }

    private func present() {
        guard !isPresenting, homeAvailable, price != nil else { return }
        isPresenting = true
        showSheet = true
    }
}
