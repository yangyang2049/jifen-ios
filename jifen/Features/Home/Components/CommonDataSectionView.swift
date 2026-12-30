import SwiftUI

struct CommonDataSectionView: View {
    let contentWidth: CGFloat
    let edge: CGFloat
    let onPlayersTapped: () -> Void
    let onTeamsTapped: () -> Void
    let onPlacesTapped: () -> Void

    private struct Entry {
        let id: String
        let title: String
        let subtitle: String
        let symbol: String
        let tint: Color
        let action: () -> Void
    }

    private var entries: [Entry] {
        [
            Entry(id: "home_players", title: NameType.player.managementTitle,
                  subtitle: NSLocalizedString("home_common_players_desc", comment: ""),
                  symbol: "person", tint: Theme.Profile.players, action: onPlayersTapped),
            Entry(id: "home_teams", title: NameType.team.managementTitle,
                  subtitle: NSLocalizedString("home_common_teams_desc", comment: ""),
                  symbol: "person.3", tint: Theme.accentColor, action: onTeamsTapped),
            Entry(id: "home_places", title: NSLocalizedString("home_common_places_title", comment: ""),
                  subtitle: NSLocalizedString("home_common_places_desc", comment: ""),
                  symbol: "mappin.and.ellipse", tint: Theme.Profile.places, action: onPlacesTapped)
        ]
    }

    private struct Metrics {
        let wide: Bool
        let stacked: Bool
        let width: CGFloat
        let inset: CGFloat
        let badge: CGFloat
        let gap: CGFloat
        let titleFont: UIFont
        let subtitleFont: UIFont

        init(contentWidth: CGFloat, edge: CGFloat, entries: [Entry]) {
            let small = contentWidth < 328
            let title = UIFont.systemFont(ofSize: small ? 16 : 17, weight: .semibold)
            let subtitle = UIFont.systemFont(ofSize: small ? 11 : 12)
            titleFont = title
            subtitleFont = subtitle
            let longest = entries.reduce(CGFloat.zero) { current, entry in
                max(current, (entry.title as NSString).size(withAttributes: [.font: title]).width,
                    (entry.subtitle as NSString).size(withAttributes: [.font: subtitle]).width)
            }
            // A narrow tablet column scrolls within its own bounds, without borrowing the gutter.
            wide = contentWidth >= 468
            let available = max(0, contentWidth + edge - 20)
            let limit = wide ? (contentWidth - 24) / 3 : available / 2.15
            let horizontalBadge: CGFloat = small ? 40 : (contentWidth < 348 ? 42 : 48)
            gap = small ? 6 : (contentWidth < 348 ? 8 : 10)
            let horizontal = longest + horizontalBadge + gap
            stacked = ceil(horizontal + (wide ? 32 : 24)) > limit
            badge = stacked ? 48 : horizontalBadge
            let intrinsic = stacked ? longest : horizontal
            inset = wide || ceil(intrinsic + 32) <= available / 2.2 ? 16 : 12
            width = wide ? limit : max(114, available / 2.5, min(limit, ceil(intrinsic + inset * 2)))
        }
    }

    var body: some View {
        let items = entries
        let metrics = Metrics(contentWidth: contentWidth, edge: edge, entries: items)
        let row = HStack(spacing: metrics.wide ? 12 : 10) {
            ForEach(items, id: \.id) { item in
                card(item, metrics)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        if metrics.wide {
            row
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                row.padding(.horizontal, edge)
            }
            .padding(.horizontal, -edge)
            .accessibilityIdentifier("home_data_scroll")
        }
    }

    private func card(_ item: Entry, _ metrics: Metrics) -> some View {
        Button(action: item.action) {
            let layout = metrics.stacked ? AnyLayout(VStackLayout(spacing: 6))
                                         : AnyLayout(HStackLayout(spacing: metrics.gap))
            layout {
                // Bound the symbol itself. The three-person glyph is much wider than its point size.
                let symbolWidth = item.symbol == "person.3" ? metrics.badge - 12 : metrics.badge * 0.56
                Image(systemName: item.symbol)
                    .resizable()
                    .scaledToFit()
                    .frame(width: symbolWidth, height: metrics.badge * 0.6)
                    .frame(width: metrics.badge, height: metrics.badge)
                    .background(Theme.tintedFill(item.tint, lightAlpha: 0.14, darkAlpha: 0.30))
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .foregroundColor(item.tint)
                    .accessibilityHidden(true)
                VStack(alignment: metrics.stacked ? .center : .leading, spacing: 2) {
                    Text(item.title)
                        .font(Font(metrics.titleFont))
                        .foregroundColor(Theme.homeNeutralCardTextPrimary)
                    Text(item.subtitle)
                        .font(Font(metrics.subtitleFont))
                        .foregroundColor(Theme.homeNeutralCardTextSecondary)
                }
                .multilineTextAlignment(metrics.stacked ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, metrics.inset)
            .padding(.vertical, Theme.spacing)
            .frame(width: metrics.width, alignment: metrics.stacked ? .center : .leading)
            .frame(minHeight: metrics.stacked ? 122 : 86, maxHeight: .infinity)
            .background(Theme.homeNeutralCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(item.id)
    }
}
