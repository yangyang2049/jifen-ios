import ScoreCore
import SwiftUI

struct BasketballEditTeamPanel: View {
    @Binding var team: BasketballTeamValues
    let color: Color
    let controlColor: Color
    let typography: ScoreboardTypographyPreference
    let layout: BasketballBoardLayout
    let screenSide: MatchSide
    let timeoutLimit: Int

    private enum Metric: String { case score, fouls, timeouts }
    private var isLeftSide: Bool { screenSide == .left }
    private var safeWidth: CGFloat { max(1, layout.panelSize.width - layout.outerInset - 16) }
    private var compact: Bool { safeWidth < 248 }

    private var resolvedTypography: ScoreboardTypographyResult {
        ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .basketball,
                containerSize: layout.panelSize,
                nameText: team.name,
                scoreText: "\(team.score)",
                secondaryText: "",
                preference: typography,
                horizontalPadding: 0,
                nameAvailableWidth: safeWidth,
                scoreAvailableWidth: safeWidth,
                reservedHeight: 48,
                isLargeScreen: Theme.usesPadLayout
            )
        )
    }

    var body: some View {
        ZStack {
            color

            VStack(spacing: 18) {
                ScoreboardNameEditorField(
                    placeholder: NSLocalizedString("setup_team_name", value: "队伍名称", comment: ""),
                    text: $team.name,
                    nameType: ScoreboardCommonNamePolicy.nameType(for: .basketball),
                    scoreboardFont: typography.font,
                    textColor: controlColor,
                    accessibilityIdentifier: "basketball_edit_\(screenSide.rawValue)_name"
                )
                .padding(.horizontal, Theme.padding)

                HStack(spacing: 16) {
                    adjustButton(.score, value: $team.score, delta: -1)
                    Text("\(team.score)")
                        .font(typography.font.swiftUIFont(
                            size: ScoreboardLayoutMetrics.editMainScoreFontSize(
                                regularSize: resolvedTypography.scoreFontSize
                            )
                        ))
                        .monospacedDigit()
                        .minimumScaleFactor(0.45)
                        .lineLimit(1)
                    adjustButton(.score, value: $team.score, delta: 1)
                }

                HStack(spacing: compact ? 6 : 12) {
                    metricAdjust(
                        .fouls, label: NSLocalizedString("basketball_fouls", value: "犯规", comment: ""),
                        value: $team.fouls
                    )
                    metricAdjust(
                        .timeouts, label: NSLocalizedString("basketball_timeout", value: "暂停", comment: ""),
                        value: $team.timeouts
                    )
                }
                .padding(.horizontal, Theme.xs)
                .padding(.bottom, max(Theme.Inset.control, layout.bottomInset))
            }
            .padding(isLeftSide ? .leading : .trailing, layout.outerInset)
            .padding(isLeftSide ? .trailing : .leading, Theme.sm)
            .foregroundStyle(controlColor)
            .offset(y: max(0, ScoreboardLayoutMetrics.editContentVerticalOffset(panelHeight: layout.panelSize.height) - layout.bottomInset))
        }
    }

    private func metricAdjust(_ metric: Metric, label: String, value: Binding<Int>) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(controlColor.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 4) {
                adjustButton(metric, value: value, delta: -1)
                Text("\(value.wrappedValue)")
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .frame(minWidth: compact ? 30 : 34)
                adjustButton(metric, value: value, delta: 1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func adjustButton(_ metric: Metric, value: Binding<Int>, delta: Int) -> some View {
        let main = metric == .score
        let limit = switch metric {
        case .score: 999
        case .fouls: 99
        case .timeouts: timeoutLimit
        }
        let enabled = delta > 0 ? value.wrappedValue < limit : value.wrappedValue > 0
        let icon = delta > 0 ? "plus" : "minus"
        return Button {
            VibrationManager.shared.vibrateLight()
            value.wrappedValue += delta
        } label: {
            Image(systemName: icon)
                .font(.system(size: main ? 20 : 14, weight: .bold))
                .foregroundStyle(controlColor.opacity(enabled ? 0.8 : 0.3))
                .frame(width: main ? 50 : (compact ? 34 : 38), height: main ? 50 : 38)
                .background(Circle().fill(controlColor.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier("basketball_edit_\(screenSide.rawValue)_\(metric.rawValue)_\(icon)")
    }
}
