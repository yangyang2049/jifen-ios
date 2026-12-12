import SwiftUI

struct WatchToolsTabView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                NavigationLink(value: WatchNavigationRoute.tool(.flipCoin)) {
                    WatchPillRow(
                        icon: "🪙",
                        iconAsset: WatchCatalogIconAssets.tool("flip_coin"),
                        title: NSLocalizedString("tool_flip_coin", comment: "Flip Coin")
                    )
                }
                .buttonStyle(.plain)

                NavigationLink(value: WatchNavigationRoute.tool(.randomNumber)) {
                    WatchPillRow(
                        icon: "🎲",
                        iconAsset: WatchCatalogIconAssets.tool("dice"),
                        title: NSLocalizedString("tool_random_number", comment: "Random Number")
                    )
                }
                .buttonStyle(.plain)

                NavigationLink(value: WatchNavigationRoute.tool(.tenSecondChallenge)) {
                    WatchPillRow(
                        icon: "⏱️",
                        iconAsset: WatchCatalogIconAssets.tool("ten_second"),
                        title: NSLocalizedString("tool_ten_second", comment: "Stop the Clock")
                    )
                }
                .buttonStyle(.plain)

                NavigationLink(value: WatchNavigationRoute.tool(.counter)) {
                    WatchPillRow(
                        icon: "➕",
                        iconAsset: WatchCatalogIconAssets.tool("simple_score"),
                        title: NSLocalizedString("game_counter", comment: "Counter")
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, WatchLayout.pageHorizontalPadding)
            .padding(.bottom, 12)
        }
        .background(WatchTheme.background)
        .navigationTitle(NSLocalizedString("tab_tools", comment: "Tools"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
