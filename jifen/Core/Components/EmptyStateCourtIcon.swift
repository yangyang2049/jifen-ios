import SwiftUI

struct EmptyStateCourtIcon: View {
    var size: CGFloat = 56
    var color: Color = Theme.textSecondary

    var body: some View {
        Image("EmptyStateCourt")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundColor(color)
            .accessibilityHidden(true)
    }
}
