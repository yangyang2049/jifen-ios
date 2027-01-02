import ScoreCore
import SwiftUI

struct RallyPanelStyle {
    let gameType: ScoreCore.GameType
    let appearance: ScoreboardAppearanceSnapshot
    let preference: ScoreboardTypographyPreference

    func typography(
        name: String,
        score: String,
        secondary: String,
        size: CGSize,
        reservedHeight: CGFloat = 0,
        secondaryIsInline: Bool = false,
        referenceHeight: CGFloat? = nil
    ) -> ScoreboardTypographyResult {
        return ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: size,
                nameText: name,
                scoreText: score,
                secondaryText: secondary,
                preference: preference,
                horizontalPadding: 16,
                reservedHeight: reservedHeight,
                secondaryIsInline: secondaryIsInline,
                referenceHeight: referenceHeight,
                isLargeScreen: Theme.usesPadLayout
            )
        )
    }
}
