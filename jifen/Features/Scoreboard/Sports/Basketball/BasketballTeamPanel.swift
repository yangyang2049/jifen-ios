import ScoreCore
import SwiftUI

enum BasketballTeamPanelStatsLayout {
    static let maxDisplayedFoulDots = 10
    static let foulDotsPerRow = 5
    static let foulDotSize: CGFloat = 8
    static let foulDotHorizontalSpacing: CGFloat = 6
    static let foulDotRowSpacing: CGFloat = 4

    /// Aligns the timeout chip bottom edge with the 20pt bottom floating buttons
    /// (`back`, `buzzer`, `whistle`, `menu`) while preserving landscape home-indicator clearance.
    static let timeoutBottomPadding: CGFloat = ScoreboardConstants.buttonPadding

    /// Keeps the foul row cleanly above the 48pt bottom floating buttons (`20 + 48 = 68pt`)
    /// so 3x3's `"犯规 10"` + 2x5 dots + `"BONUS"/"DBL"` never collides on compact SE (`667x375`).
    static func foulBottomPadding(usesPadLayout: Bool) -> CGFloat {
        usesPadLayout ? 80 : 74
    }

    static func scoreButtonRowBottomPadding(usesPadLayout: Bool) -> CGFloat {
        foulBottomPadding(usesPadLayout: usesPadLayout) + (usesPadLayout ? 40 : 34)
    }

    static func foulDotRows(limit: Int, perRow: Int = foulDotsPerRow) -> [[Int]] {
        let clamped = max(0, min(limit, maxDisplayedFoulDots))
        let strideSize = max(1, perRow)
        return stride(from: 0, to: clamped, by: strideSize).map { start in
            Array(start ..< min(start + strideSize, clamped))
        }
    }
}

/// 两侧只依赖这些比赛状态，不把每 50ms 变化的主钟和进攻钟传入球队面板。
struct BasketballPanelStatus: Equatable {
    let points: [Int]
    let foulDisplayLimit: Int
    let bonusThreshold: Int
    let doubleBonusThreshold: Int
    let periodEnded: Bool
    let timeoutActiveSide: MatchSide?
    let timeoutRemainingSeconds: Int
    let timeoutDurationSeconds: Int

    init(_ state: BasketballMatchState) {
        points = BasketballMatchEngine.scoringButtons(state)
        foulDisplayLimit = BasketballMatchEngine.foulDisplayLimit(state)
        bonusThreshold = BasketballMatchEngine.bonusThreshold(state)
        doubleBonusThreshold = BasketballMatchEngine.doubleBonusThreshold(state)
        periodEnded = state.periodEnded || state.finished
        timeoutActiveSide = state.timeoutActiveSide
        timeoutRemainingSeconds = state.timeoutRemainingSeconds
        timeoutDurationSeconds = BasketballMatchEngine.timeoutDurationSeconds(state)
    }

    func bonusLabel(fouls: Int) -> String? {
        if doubleBonusThreshold > 0, fouls >= doubleBonusThreshold { return "DBL" }
        if fouls >= bonusThreshold { return "BONUS" }
        return nil
    }
}

struct BasketballTeamPanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let team: BasketballTeamValues
    let status: BasketballPanelStatus
    let color: Color
    let controlColor: Color
    let appearance: ScoreboardAppearanceSnapshot
    let isLeftSide: Bool
    let typography: ScoreboardTypographyPreference
    let panelSize: CGSize
    let layout: BasketballTeamPanelLayoutMetrics
    let showSignalButton: Bool
    let isSignalPlaying: Bool
    let showSignalHint: Bool
    let onScore: (Int) -> Void
    let onFoul: () -> Void
    let onRemoveFoul: () -> Void
    let onTimeout: () -> Void
    let onRestoreTimeout: () -> Void
    let onTimeoutResumeHint: () -> Void
    let onSignalTap: () -> Void

    @State private var timeoutPendingConfirmation = false

    private let bonusYellow = Theme.Basketball.warning

    private var resolvedTypography: ScoreboardTypographyResult {
        ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .basketball,
                containerSize: panelSize,
                nameText: team.name,
                scoreText: "\(team.score)",
                secondaryText: "\(team.fouls) \(team.timeouts)",
                preference: typography,
                horizontalPadding: 0,
                nameAvailableWidth: layout.nameContentWidth,
                scoreAvailableWidth: layout.scoreContentWidth,
                reservedHeight: layout.scoreReservedHeight,
                isLargeScreen: Theme.usesPadLayout
            )
        )
    }

    private var timeoutLocked: Bool { status.timeoutActiveSide != nil }
    private var isActiveTimeoutSide: Bool { status.timeoutActiveSide == team.logicalSide }

    private var timeoutTone: Color {
        guard isActiveTimeoutSide else { return controlColor.opacity(team.timeouts > 0 ? 0.9 : 0.5) }
        if status.timeoutRemainingSeconds == 0 { return Theme.Basketball.expired }
        if status.timeoutRemainingSeconds <= Int(Double(status.timeoutDurationSeconds) * 0.2) {
            return Theme.Basketball.timeoutWarning
        }
        return controlColor.opacity(0.9)
    }

    var body: some View {
        let sizes = resolvedTypography
        ZStack {
            color

            if layout.scoreButtonsInRow {
                VStack(spacing: 0) {
                    mainScore(fontSize: sizes.scoreFontSize).frame(maxHeight: .infinity)
                    scoreButtons
                }
                .padding(.top, ScoreboardLayoutMetrics.nameTopPadding(panelHeight: panelSize.height) + Theme.Inset.leadingIcon)
                .padding(.bottom, BasketballTeamPanelStatsLayout.scoreButtonRowBottomPadding(usesPadLayout: Theme.usesPadLayout))
            } else {
                HStack(spacing: 0) {
                    if isLeftSide {
                        scoreButtons.padding(.leading, layout.outerPadding)
                    }
                    mainScore(fontSize: sizes.scoreFontSize)
                    if !isLeftSide {
                        scoreButtons.padding(.trailing, layout.outerPadding)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            VStack {
                Text(team.name)
                    .font(appearance.nameFont(
                        size: sizes.nameFontSize,
                        weight: .bold
                    ))
                    .foregroundStyle(appearance.elementForeground(.teamName, slotKey: team.styleSlot))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, ScoreboardLayoutMetrics.nameTopPadding(panelHeight: panelSize.height))
                    .frame(maxWidth: .infinity)
                    .padding(isLeftSide ? .leading : .trailing, layout.nameOuterPadding)
                    .padding(isLeftSide ? .trailing : .leading, BasketballTeamPanelLayoutMetrics.contentPadding)
                Spacer()
            }

            VStack {
                Spacer()
                foulRow(fontSize: sizes.secondaryFontSize)
                    .padding(.horizontal, Theme.sm)
                    .padding(.bottom, BasketballTeamPanelStatsLayout.foulBottomPadding(usesPadLayout: Theme.usesPadLayout))
            }

            VStack {
                Spacer()
                timeoutChip(fontSize: sizes.secondaryFontSize)
                    .padding(.leading, isLeftSide ? Theme.Inset.controls : Theme.Inset.basketballInner)
                    .padding(.trailing, isLeftSide ? Theme.Inset.basketballInner : Theme.Inset.controls)
                    .padding(.bottom, BasketballTeamPanelStatsLayout.timeoutBottomPadding)
            }

            if showSignalButton {
                VStack {
                    Spacer()
                    HStack {
                        if isLeftSide { Spacer() }
                        signalControl
                            .padding(isLeftSide ? .trailing : .leading, Theme.Inset.field)
                            .padding(.bottom, ScoreboardConstants.buttonPadding)
                        if !isLeftSide { Spacer() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: team.logicalSide) { _, _ in
            timeoutPendingConfirmation = false
        }
        .onChange(of: status.timeoutActiveSide) { _, _ in
            timeoutPendingConfirmation = false
        }
        .onChange(of: status.periodEnded) { _, ended in
            if ended { timeoutPendingConfirmation = false }
        }
        .task(id: timeoutPendingConfirmation) {
            guard timeoutPendingConfirmation else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            timeoutPendingConfirmation = false
        }
    }

    private func mainScore(fontSize: CGFloat) -> some View {
        Text("\(team.score)")
            .font(typography.font.swiftUIFont(
                size: fontSize
                    * ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: "\(team.score)")
            ))
            .monospacedDigit()
            .foregroundStyle(appearance.elementForeground(.mainScore, slotKey: team.styleSlot))
            .accessibilityIdentifier(isLeftSide ? "basketball_score_left" : "basketball_score_right")
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .padding(.horizontal, BasketballTeamPanelLayoutMetrics.contentPadding)
            .frame(maxWidth: .infinity)
    }

    private var scoreButtons: some View {
        let stack = layout.scoreButtonsInRow
            ? AnyLayout(HStackLayout(spacing: layout.scoreButtonSpacing))
            : AnyLayout(VStackLayout(spacing: layout.scoreButtonSpacing))
        return stack {
            ForEach(status.points, id: \.self) { point in
                Button(action: { onScore(point) }) {
                    AddValueLabel(value: "\(point)", numberFontSize: layout.scoreButtonFontSize)
                        .font(.system(size: layout.scoreButtonFontSize, weight: .bold))
                        .foregroundStyle(controlColor)
                        .frame(width: layout.scoreButtonSize, height: layout.scoreButtonSize)
                        .background(Circle().fill(controlColor.opacity(0.14)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("basketball_add_\(isLeftSide ? "left" : "right")_\(point)")
            }
        }
        .disabled(timeoutLocked)
        .opacity(timeoutLocked ? 0.45 : 1)
    }

    private func foulRow(fontSize: CGFloat) -> some View {
        HStack(spacing: 8) {
            Text(team.foulLabel)
                .font(typography.font.swiftUIFont(
                    size: min(18, max(12, fontSize * 0.35)),
                    weight: .semibold
                ))
                .foregroundStyle(controlColor)

            VStack(alignment: .leading, spacing: BasketballTeamPanelStatsLayout.foulDotRowSpacing) {
                ForEach(
                    Array(BasketballTeamPanelStatsLayout.foulDotRows(limit: status.foulDisplayLimit).enumerated()),
                    id: \.offset
                ) { _, row in
                    HStack(spacing: BasketballTeamPanelStatsLayout.foulDotHorizontalSpacing) {
                        ForEach(row, id: \.self) { index in
                            Circle()
                                .fill(index < team.fouls ? controlColor : controlColor.opacity(0.25))
                                .frame(
                                    width: BasketballTeamPanelStatsLayout.foulDotSize,
                                    height: BasketballTeamPanelStatsLayout.foulDotSize
                                )
                        }
                    }
                }
            }

            if let label = status.bonusLabel(fouls: team.fouls) {
                Text(label)
                    .font(typography.font.swiftUIFont(
                        size: min(16, max(11, fontSize * 0.34)),
                        weight: .bold
                    ))
                    .foregroundStyle(bonusYellow)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(isLeftSide ? "basketball_left_foul_row" : "basketball_right_foul_row")
        .accessibilityValue("\(team.fouls)")
        .gesture(
            LongPressGesture(minimumDuration: 0.35)
                .onEnded { _ in onRemoveFoul() }
                .exclusively(
                    before: TapGesture()
                        .onEnded { onFoul() }
                )
        )
        .allowsHitTesting(!timeoutLocked)
        .opacity(timeoutLocked ? 0.45 : 1)
    }

    private func timeoutChip(fontSize: CGFloat) -> some View {
        Group {
            if isActiveTimeoutSide {
                HStack(spacing: 6) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text(String(format: "%d:%02d", status.timeoutRemainingSeconds / 60, status.timeoutRemainingSeconds % 60))
                        .font(typography.font.swiftUIFont(size: 19, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            } else {
                Text(timeoutPendingConfirmation
                    ? NSLocalizedString("basketball_timeout_confirm", value: "确认暂停", comment: "Basketball timeout confirmation")
                    : team.timeoutLabel
                )
                .font(typography.font.swiftUIFont(
                    size: min(16, max(12, fontSize * 0.3)),
                    weight: .semibold
                ))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
        .foregroundStyle(timeoutTone)
        .padding(.horizontal, Theme.Inset.control)
        .padding(.vertical, Theme.Inset.compact)
        .background(
            Capsule().fill(
                isActiveTimeoutSide || timeoutPendingConfirmation
                    ? timeoutTone.opacity(0.16)
                    : controlColor.opacity(0.14)
            )
        )
        .contentShape(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(isLeftSide ? "basketball_timeout_left" : "basketball_timeout_right")
        .gesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in
                    guard status.timeoutActiveSide == nil else {
                        onTimeoutResumeHint()
                        return
                    }
                    timeoutPendingConfirmation = false
                    VibrationManager.shared.vibrateLight()
                    onRestoreTimeout()
                }
                .exclusively(
                    before: TapGesture().onEnded {
                        if status.timeoutActiveSide != nil {
                            onTimeoutResumeHint()
                        } else if timeoutPendingConfirmation {
                            timeoutPendingConfirmation = false
                            onTimeout()
                        } else if team.timeouts > 0 {
                            VibrationManager.shared.vibrateLight()
                            timeoutPendingConfirmation = true
                        }
                    }
                )
        )
        .allowsHitTesting(!status.periodEnded)
        .disabled(status.periodEnded)
        .opacity(status.periodEnded ? 0.45 : 1)
    }

    private var signalControl: some View {
        let soundAsset = isLeftSide ? "icon_3d_buzzer" : "icon_3d_whistle"
        let iconSize: CGFloat = isLeftSide ? 26 : 28
        let label = isLeftSide
            ? NSLocalizedString("long_whistle", comment: "Buzzer")
            : NSLocalizedString("menu_whistle", comment: "Whistle")
        let accessibilityID = isLeftSide ? "basketball_buzzer_button" : "basketball_whistle_button"

        return Button(action: onSignalTap) {
            Image(soundAsset)
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(
                    Circle()
                        .fill(isSignalPlaying ? Theme.Basketball.signalActive : Theme.Chrome.control)
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSignalPlaying ? Theme.Basketball.signalBorder : Color.white.opacity(0.18),
                            lineWidth: isSignalPlaying ? 1.5 : 1
                        )
                )
                .scaleEffect(isSignalPlaying && !reduceMotion ? 1.06 : 1.0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isSignalPlaying)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(accessibilityID)
        .accessibilityAddTraits(isSignalPlaying ? .isSelected : [])
        .overlay(alignment: isLeftSide ? .topTrailing : .topLeading) {
            signalHintBubble(label: label)
                .alignmentGuide(.top) { dimensions in dimensions[.bottom] + 6 }
                .opacity(showSignalHint ? 1 : 0)
                .offset(y: showSignalHint ? 0 : 4)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func signalHintBubble(label: String) -> some View {
        let bubbleSurface = Theme.Basketball.center.opacity(0.86)
        return VStack(alignment: isLeftSide ? .trailing : .leading, spacing: 0) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, Theme.sm)
                .padding(.vertical, Theme.Inset.mini)
                .frame(minWidth: ScoreboardConstants.buttonSize)
                .background(
                    Capsule()
                        .fill(bubbleSurface)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                )

            SignalHintPointer()
                .fill(bubbleSurface)
                .frame(width: 8, height: 4)
                .padding(isLeftSide ? .trailing : .leading, ScoreboardConstants.buttonSize / 2 - Theme.xs)
        }
        .fixedSize()
        .shadow(color: .black.opacity(0.32), radius: 6, y: 2)
    }
}

private struct SignalHintPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
