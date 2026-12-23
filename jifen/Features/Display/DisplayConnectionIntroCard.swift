import SwiftUI

struct DisplayConnectionIntroCard<Details: View>: View {
    let title: String
    let overview: String
    let expandTitle: String
    let collapseTitle: String
    @Binding var expanded: Bool
    var icon: String? = nil
    var toggleIdentifier = "display_connection_intro_toggle"
    @ViewBuilder let details: () -> Details

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    if let icon {
                        Image(icon)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 22, height: 22)
                            .foregroundStyle(Theme.accentForeground)
                            .accessibilityHidden(true)
                    }
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 0)
                    Text(expanded ? collapseTitle : expandTitle)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.accentForeground)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.accentForeground)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(toggleIdentifier)

            Text(overview)
                .font(.system(size: 13))
                .lineSpacing(4)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("display_connection_intro_overview")

            if expanded {
                details()
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(20)
        .background(Theme.appCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
