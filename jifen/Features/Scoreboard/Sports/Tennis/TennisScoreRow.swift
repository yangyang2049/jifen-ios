import ScoreCore
import SwiftUI

enum TennisScoreboardLayerZIndex {
    static let chrome: Double = 2
    static let tieBreak: Double = 3
    static let gameOver: Double = 50
    static let menu: Double = 60
    static let officialBreak: Double = 100
    static let toast: Double = 110
}

enum TennisTieBreakIndicatorLayout {
    static func topCenter(
        viewportSize: CGSize,
        safeAreaTop: CGFloat
    ) -> CGPoint {
        CGPoint(
            x: viewportSize.width / 2,
            y: max(safeAreaTop, ScoreboardConstants.buttonPadding)
                + ScoreboardConstants.buttonSize / 2
        )
    }
}

struct TennisTieBreakIndicator: View {
    let targetPoints: Int

    var body: some View {
        Text(targetPoints == 10
            ? NSLocalizedString("tennis_tiebreak_option_10", value: "抢十", comment: "")
            : NSLocalizedString("tennis_tiebreak_option_7", value: "抢七", comment: ""))
            .font(.system(size: Theme.usesPadLayout ? 14 : 12, weight: .semibold))
            .padding(.horizontal, Theme.usesPadLayout ? 12 : 10)
            .padding(.vertical, Theme.usesPadLayout ? 7 : 6)
            .background(Capsule().fill(Color(white: 0.34)))
            .foregroundStyle(.white)
            .allowsHitTesting(false)
            .accessibilityIdentifier("tennis_tiebreak_indicator")
    }
}

/// Read-only presentation. The game and set totals may be held at the prior game during a transition.
struct TennisScoreRow: View {
    let screenSide: MatchSide
    let side: MatchSide
    let height: CGFloat
    let panelSize: CGSize
    let points: String
    let games: Int
    let sets: Int
    let hasInlineSecondary: Bool
    let usesDoublesLayout: Bool
    let showsSets: Bool
    let typography: ScoreboardTypographyResult
    let typographyPreference: ScoreboardTypographyPreference
    let appearance: ScoreboardAppearanceSnapshot

    var body: some View {
        if !hasInlineSecondary {
            mainScore
                .frame(maxWidth: .infinity)
                .frame(height: height)
        } else {
            let spacing = usesDoublesLayout ? 0 : min(typography.mainToSecondarySpacing, panelSize.width * 0.04)
            HStack(spacing: spacing) {
                if screenSide == .left {
                    outerScore
                    innerScore
                } else {
                    innerScore
                    outerScore
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
        }
    }

    @ViewBuilder
    private var outerScore: some View {
        if usesDoublesLayout {
            mainScore.frame(maxWidth: .infinity)
        } else {
            let width = min(
                ScoreboardLayoutMetrics.tennisMainScoreColumnWidth(fontSize: typography.scoreFontSize),
                panelSize.width * 0.46
            )
            mainScore.frame(width: width)
        }
    }

    @ViewBuilder
    private var innerScore: some View {
        if usesDoublesLayout {
            innerScoreColumn
                .frame(width: ScoreboardLayoutMetrics.doublesSecondaryColumnWidth(halfViewportWidth: panelSize.width))
        } else {
            let clearance = ScoreboardLayoutMetrics.tennisCenterLineClearance(halfViewportSize: panelSize)
            innerScoreColumn.padding(screenSide == .left ? .trailing : .leading, clearance)
        }
    }

    private var mainScore: some View {
        // 对齐鸿蒙：主分最小缩到 12pt，避免小屏或长文案被裁切。
        let minimumScale = min(0.5, 12 / max(1, typography.scoreFontSize))
        return Text(points)
            .accessibilityIdentifier(side == .left ? "tennis_score_left" : "tennis_score_right")
            .font(typographyPreference.font.swiftUIFont(size: typography.scoreFontSize, weight: .bold))
            .foregroundStyle(mainScoreColor)
            .monospacedDigit()
            .minimumScaleFactor(minimumScale)
            .lineLimit(1)
    }

    /// 网球双打局分、盘分框与间距一起等比缩放，单独显示局分时不为隐藏的盘分留位（对齐鸿蒙 doublesTennisStatsScale）。
    static func doublesStatsScale(
        rowHeight: CGFloat,
        gameLineHeight: CGFloat,
        setBoxSize: CGFloat,
        gap: CGFloat,
        showsSets: Bool
    ) -> CGFloat {
        let contentHeight = max(0, rowHeight - 8)
        let total = gameLineHeight + (showsSets ? setBoxSize + gap : 0)
        return total > 0 ? min(1, contentHeight / total) : 1
    }

    /// 主比分色：V2 元素配置优先；未配置保持旧全局前景色。
    private var mainScoreColor: Color {
        let slotKey: ScoreboardStyleSlotKeyV2 = side == .left ? .sideLeft : .sideRight
        if appearance.hasElementColor(.mainScore, slotKey: slotKey) {
            return appearance.elementForeground(.mainScore, slotKey: slotKey)
        }
        return appearance.palette.foreground
    }

    private var innerScoreColumn: some View {
        let usesPadLayout = Theme.usesPadLayout
        // 安卓基准：局分 = halfPanelSecondaryScoreSp（与羽毛球辅分同公式）；
        // 盘分 = 主分 × 0.32，盒子 = 盘分 × 1.45（Pad 1.36）。
        let preferredGameSize = typography.secondaryFontSize / max(0.01, typographyPreference.secondaryMultiplier)
            * typographyPreference.multiplier(for: usesDoublesLayout ? .setGameScore : .gameScore)
        let preferredSetSize = (typography.scoreFontSize * 0.32 / max(0.01, typographyPreference.scoreMultiplier)
            * typographyPreference.multiplier(for: usesDoublesLayout ? ScoreboardStyleElementKeyV2.setGameScore : .setScore)).rounded()
        let preferredSetBoxSize = max(
            usesPadLayout ? 76 : 54,
            min(preferredSetSize * (usesPadLayout ? 1.36 : 1.45), usesPadLayout ? 126 : 92)
        )
        let preferredSpacing: CGFloat = usesPadLayout ? 40 : 8
        let statsScale: CGFloat = usesDoublesLayout
            ? Self.doublesStatsScale(
                rowHeight: height,
                gameLineHeight: preferredGameSize * 1.02,
                setBoxSize: preferredSetBoxSize,
                gap: preferredSpacing,
                showsSets: showsSets
            )
            : 1
        let gameSize = preferredGameSize * statsScale
        let setSize = preferredSetSize * statsScale
        let setBoxSize = preferredSetBoxSize * statsScale
        let columnSpacing = preferredSpacing * statsScale
        let setBoxRadius = usesPadLayout
            ? min(setBoxSize * 0.3, 28)
            : min(setBoxSize * 0.15, 24)

        // 元素级取色：V2 配置优先；未配置保持旧 secondary（70% 透明）。
        func elementColor(_ element: ScoreboardStyleElementKeyV2) -> Color {
            let slotKey: ScoreboardStyleSlotKeyV2 = side == .left ? .sideLeft : .sideRight
            return appearance.hasElementColor(element, slotKey: slotKey)
                ? appearance.elementForeground(element, slotKey: slotKey)
                : appearance.palette.secondary
        }

        return VStack(spacing: columnSpacing) {
            Text("\(games)")
                .font(typographyPreference.font.swiftUIFont(size: gameSize, weight: .bold))
                .foregroundStyle(elementColor(.gameScore))
                .monospacedDigit()
                .lineLimit(1)

            if showsSets {
                Text("\(sets)")
                    .font(typographyPreference.font.swiftUIFont(size: setSize, weight: .bold))
                    .foregroundStyle(elementColor(.setScore))
                    .styleElementSelectable(usesDoublesLayout ? .setGameScore : .setScore, slotKey: side == .left ? .sideLeft : .sideRight)
                    .monospacedDigit()
                    .frame(width: setBoxSize, height: setBoxSize)
                    .background(Color.black.opacity(0.16))
                    .clipShape(RoundedRectangle(cornerRadius: setBoxRadius, style: .continuous))
            }
        }
        .foregroundStyle(appearance.palette.secondary)
        .frame(width: setBoxSize)
    }
}
