import ScoreCore
import SwiftUI

/// Only the name layout varies by sport. Points and sets always use the same adjustment actions.
struct RallyEditPanel: View {
    let side: MatchSide
    let size: CGSize
    let style: RallyPanelStyle
    let score: Int
    let sets: Int
    let slots: RallyDoublesDisplayState?
    let foosball: Bool
    let flashSlots: Set<Int>
    @Binding var draft: RallyNameDraft
    let commitNames: () -> Void
    let rename: (Int, String) -> Void
    let adjustPoints: (Int) -> Void
    let adjustSets: (Int) -> Void

    private var isLeft: Bool { side == .left }
    private var palette: ScoreboardPalette { style.appearance.palette }
    private var compact: Bool { slots != nil && !foosball }

    var body: some View {
        if let slots, compact {
            CourtDoublesEditPanel(
                slots: (slots.topPlayerIndex, slots.bottomPlayerIndex),
                size: size, spacing: Theme.usesPadLayout ? 10 : 4
            ) { slot in
                playerField(slot: slot)
                    .frame(height: ScoreboardLayoutMetrics.scoreboardNameEditorHeight(screenWidth: size.width * 2))
                    .background {
                        if flashSlots.contains(slot) {
                            RallyDoublesPanel.flashColor
                        }
                    }
            } scores: { _ in
                scoreRows(typography: typography, spacing: Theme.usesPadLayout ? 10 : 5)
            }
        } else {
            let metrics = typography
            VStack(spacing: 0) {
                names
                    .padding(.horizontal, Theme.padding)
                Spacer().frame(height: metrics.nameToScoreSpacing)
                scoreRows(
                    typography: metrics,
                    spacing: ScoreboardLayoutMetrics.mainToSetSpacing(halfViewportHeight: size.height)
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: ScoreboardLayoutMetrics.editContentVerticalOffset(panelHeight: size.height))
        }
    }

    private var typography: ScoreboardTypographyResult {
        let name: String
        if let slots, foosball {
            name = [draft.players[slots.topPlayerIndex], draft.players[slots.bottomPlayerIndex]]
                .max(by: { $0.count < $1.count }) ?? ""
        } else {
            name = compact ? "" : (isLeft ? draft.left : draft.right)
        }
        return style.typography(
            name: name, score: "\(score)", secondary: "\(sets)", size: size,
            reservedHeight: compact ? 0 : (foosball ? 48 : 32)
        )
    }

    @ViewBuilder
    private var names: some View {
        if let slots, foosball {
            VStack(spacing: 6) {
                playerField(slot: slots.topPlayerIndex)
                playerField(slot: slots.bottomPlayerIndex)
            }
        } else if style.gameType == .beachVolleyball {
            let start = isLeft ? 0 : 2
            VStack(spacing: 4) {
                ForEach(start..<(start + 2), id: \.self) { index in
                    ScoreboardNameEditorField(
                        placeholder: DefaultParticipantNames.doublesMembers[index],
                        text: $draft.players[index],
                        nameType: .player,
                        scoreboardFont: style.preference.font,
                        textColor: palette.control,
                        onSubmit: commitNames,
                        onSelection: { _ in commitNames() },
                        accessibilityIdentifier: "beach_volleyball_player_\(index)_editor"
                    )
                }
            }
        } else {
            let type = ScoreboardCommonNamePolicy.rallyNameType(for: style.gameType)
            ScoreboardNameEditorField(
                placeholder: type == .player
                    ? NSLocalizedString("setup_player_name", value: "选手名称", comment: "")
                    : NSLocalizedString("team_name", value: "队名", comment: ""),
                text: isLeft ? $draft.left : $draft.right,
                nameType: type,
                scoreboardFont: style.preference.font,
                textColor: palette.control,
                onSubmit: commitNames,
                onSelection: { _ in commitNames() },
                accessibilityIdentifier: isLeft ? "rally_left_name_editor" : "rally_right_name_editor"
            )
        }
    }

    private func playerField(slot: Int) -> some View {
        CourtDoublesNameField(
            slot: slot,
            names: $draft.players,
            font: style.preference.font,
            color: palette.control,
            identifier: foosball
                ? "foosball_doubles_player_\(slot)_editor"
                : "rally_doubles_player_\(slot)_editor",
            onRename: rename
        )
    }

    private func scoreRows(typography: ScoreboardTypographyResult, spacing: CGFloat) -> some View {
        let large = Theme.usesPadLayout
        let mainSize = compact
            ? ScoreboardLayoutMetrics.doublesEditMainScoreFontSize(regularSize: typography.scoreFontSize, isLargeScreen: large)
            : ScoreboardLayoutMetrics.editMainScoreFontSize(regularSize: typography.scoreFontSize)
        let setSize = compact
            ? ScoreboardLayoutMetrics.doublesEditSecondaryScoreFontSize(regularSize: typography.secondaryFontSize, isLargeScreen: large)
            : typography.secondaryFontSize
        let controlSize = compact ? ScoreboardLayoutMetrics.doublesEditControlSize(isLargeScreen: large) : 50

        return VStack(spacing: spacing) {
            editAdjustRow(
                value: score, fontSize: mainSize, useSecondaryColor: false,
                controlSize: controlSize,
                spacing: compact ? (large ? 20 : 10) : 16,
                valueMinWidth: compact ? (large ? 72 : 48) : 0,
                adjust: adjustPoints
            )
            editAdjustRow(
                value: sets, fontSize: setSize, useSecondaryColor: true,
                controlSize: controlSize,
                spacing: compact ? (large ? 18 : 8) : 16,
                valueMinWidth: compact ? (large ? 40 : 28) : 0,
                adjust: adjustSets
            )
        }
    }

    private func editAdjustRow(
        value: Int, fontSize: CGFloat, useSecondaryColor: Bool,
        controlSize: CGFloat, spacing: CGFloat, valueMinWidth: CGFloat,
        adjust: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: spacing) {
            editCircleButton(systemName: "minus", enabled: value > 0, size: controlSize) { adjust(-1) }
            Text("\(value)")
                .font(style.preference.font.swiftUIFont(size: fontSize))
                .monospacedDigit()
                .foregroundStyle(useSecondaryColor ? palette.secondary : palette.foreground)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .frame(minWidth: valueMinWidth)
            editCircleButton(systemName: "plus", enabled: true, size: controlSize) { adjust(1) }
        }
    }

    private func editCircleButton(
        systemName: String,
        enabled: Bool,
        size: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            // 对齐安卓 ScoreEditAdjustRows：编辑面板 ± 按钮轻震反馈。
            VibrationManager.shared.vibrateLight()
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: Swift.min(20, size * 0.4), weight: .bold))
                .foregroundStyle(enabled ? palette.foreground.opacity(0.75) : palette.foreground.opacity(0.3))
                .frame(width: size, height: size)
                // 对齐安卓 ScoreEditAdjustRows：按钮底色用主题控制色（白底主题为深色）。
                .background(Circle().fill(palette.control.opacity(0.12)))
        }
        .disabled(!enabled)
        .buttonStyle(.plain)
    }
}
