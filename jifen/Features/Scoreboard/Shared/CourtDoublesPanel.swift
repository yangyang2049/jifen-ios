import SwiftUI

/// Each sport supplies the two logical slots in screen order. Neither layout reorders players.
struct CourtDoublesPlayPanel<Name: View, Score: View>: View {
    let slots: (top: Int, bottom: Int)
    let height: CGFloat
    @ViewBuilder let name: (Int, CGFloat) -> Name
    @ViewBuilder let score: (CGFloat) -> Score

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                name(slots.top, height / 3)
                Spacer(minLength: 0)
                name(slots.bottom, height / 3)
            }
            score(ScoreboardLayoutMetrics.doublesScoreRegionHeight(panelHeight: height))
        }
    }
}

/// The two fields stay above the score controls even when the keyboard changes the viewport.
struct CourtDoublesEditPanel<Field: View, Scores: View>: View {
    let slots: (top: Int, bottom: Int)
    let size: CGSize
    let spacing: CGFloat
    @ViewBuilder let field: (Int) -> Field
    @ViewBuilder let scores: (_ namesHeight: CGFloat) -> Scores

    var body: some View {
        let width = size.width * 2
        let namesHeight = ScoreboardLayoutMetrics.doublesEditNamesRegionHeight(
            isLargeScreen: Theme.usesPadLayout && width >= 720, screenWidth: width
        )
        VStack(spacing: 0) {
            VStack(spacing: spacing) {
                field(slots.top)
                field(slots.bottom)
            }
            .padding(.horizontal, Theme.usesPadLayout ? 12 : 8)
            .padding(.top, Theme.usesPadLayout ? 12 : 6)
            .frame(height: namesHeight, alignment: .top)

            scores(namesHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, ScoreboardLayoutMetrics.nameTopPadding(panelHeight: size.height, isEditMode: true))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Rally publishes each nonempty change. Tennis keeps its edits local until Done.
struct CourtDoublesNameField: View {
    let slot: Int
    @Binding var names: [String]
    let font: ScoreboardFont
    let color: Color
    let identifier: String
    var onRename: ((Int, String) -> Void)?

    var body: some View {
        ScoreboardNameEditorField(
            placeholder: NSLocalizedString("multi_score_player_default", value: "玩家", comment: ""),
            text: Binding(
                get: { names.indices.contains(slot) ? names[slot] : "" },
                set: { value in
                    guard names.indices.contains(slot) else { return }
                    names[slot] = value
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { onRename?(slot, trimmed) }
                }
            ),
            nameType: .player,
            scoreboardFont: font,
            textColor: color,
            accessibilityIdentifier: identifier
        )
    }
}
