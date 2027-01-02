import SwiftUI

/// Pure six-player team presentation shared by the phone scoreboard and the
/// synchronized receiver. Interaction remains owned by the phone panel.
struct TeamCourtScoreboardPanel: View {
    let names: [String]
    let fallbackName: String
    let scoreText: String
    let setsText: String
    let panelSize: CGSize
    let preference: ScoreboardTypographyPreference
    let panelColor: Color
    let nameColor: Color
    let scoreColor: Color
    let setsColor: Color
    var nameFontCode: String? = nil
    var styleSlotKey: ScoreboardStyleSlotKeyV2? = nil
    var topContentInset: CGFloat = 0

    var body: some View {
        let contentSize = CGSize(width: panelSize.width, height: max(1, panelSize.height - topContentInset))
        let visibleNames = names.isEmpty ? [fallbackName] : names
        let longestName = visibleNames.max(by: { $0.count < $1.count }) ?? ""
        let firstPass = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: contentSize,
                nameText: longestName,
                scoreText: scoreText,
                secondaryText: setsText,
                preference: preference,
                horizontalPadding: 16,
                isLargeScreen: min(panelSize.width, panelSize.height) >= 600
            )
        )
        let extraNameHeight = CGFloat(max(0, visibleNames.count - 1)) * (firstPass.nameFontSize * 1.2 + 6)
        let typography = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: contentSize,
                nameText: longestName,
                scoreText: scoreText,
                secondaryText: setsText,
                preference: preference,
                horizontalPadding: 16,
                reservedHeight: extraNameHeight,
                isLargeScreen: min(panelSize.width, panelSize.height) >= 600
            )
        )
        return VStack(spacing: 0) {
            VStack(spacing: 6) {
                ForEach(Array(visibleNames.enumerated()), id: \.offset) { _, name in
                    Text(name)
                        .font(ScoreboardNameFont.font(code: nameFontCode, inherited: preference.font, size: typography.nameFontSize, weight: .bold))
                        .foregroundStyle(nameColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .styleElementSelectable(.playerName, slotKey: styleSlotKey)
            Spacer().frame(height: typography.nameToScoreSpacing)
            Text(scoreText)
                .font(preference.font.swiftUIFont(size: typography.linkedScoreSize))
                .sharedScoreSize(typography.linkedScoreSize)
                .foregroundStyle(scoreColor)
                .monospacedDigit()
                .lineLimit(1)
                .styleElementSelectable(.mainScore, slotKey: styleSlotKey)
            Spacer().frame(height: ScoreboardLayoutMetrics.mainToSetSpacing(halfViewportHeight: panelSize.height))
            Text(setsText)
                .font(preference.font.swiftUIFont(size: typography.secondaryFontSize))
                .foregroundStyle(setsColor)
                .monospacedDigit()
                .styleElementSelectable(.setScore, slotKey: styleSlotKey)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.top, topContentInset)
        .frame(width: panelSize.width, height: panelSize.height)
        .background(panelColor)
    }
}
