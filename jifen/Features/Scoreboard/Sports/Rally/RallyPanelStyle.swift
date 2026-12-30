import ScoreCore
import SwiftUI

struct RallyPanelStyle {
    let gameType: ScoreCore.GameType
    let appearance: ScoreboardAppearanceSnapshot
    let preference: ScoreboardTypographyPreference

    private var usesThreeDigitMainScoreCompaction: Bool {
        switch gameType {
        case .pingpong, .pingpongDoubles,
             .badminton, .badmintonDoubles,
             .pickleball, .pickleballDoubles,
             .volleyball, .beachVolleyball, .airVolleyball,
             .foosball, .foosballDoubles:
            true
        default:
            false
        }
    }

    func typography(
        name: String,
        score: String,
        secondary: String,
        size: CGSize,
        reservedHeight: CGFloat = 0,
        secondaryIsInline: Bool = false,
        referenceHeight: CGFloat? = nil
    ) -> ScoreboardTypographyResult {
        let contentScale = usesThreeDigitMainScoreCompaction
            ? ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: score)
            : 1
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
                scoreBaseScale: contentScale,
                secondaryIsInline: secondaryIsInline,
                referenceHeight: referenceHeight,
                isLargeScreen: Theme.usesPadLayout
            )
        )
    }
}
