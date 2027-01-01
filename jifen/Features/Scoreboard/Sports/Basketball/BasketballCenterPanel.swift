import ScoreCore
import SwiftUI

struct BasketballCenterPanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let store: BasketballSessionStore
    let typography: ScoreboardTypographyPreference
    let timeoutPlayPulseGeneration: Int

    private var state: BasketballMatchState { store.state }

    @State private var showPeriodPicker = false
    @State private var shotClockBlinkPhase = true
    @State private var shotClockExpiredLabelHeight: CGFloat = 20.5
    @State private var clockControlPulseScale: CGFloat = 1
    @State private var pulseTask: Task<Void, Never>?

    private let centerBG = Theme.Basketball.center
    private let actionAccent = Theme.primary
    private let overtimePurple = Theme.Basketball.overtime
    private let shotYellow = Theme.Basketball.warning
    private let shotExpired = Theme.Basketball.expired

    var body: some View {
        ZStack(alignment: .top) {
            GeometryReader { proxy in
                // 对齐鸿蒙：横屏等矮屏（视口高度 < 480）进攻复位键改成铺满底部的无圆角方形键。
                let compactShotReset = proxy.size.height > 0 && proxy.size.height < 480
                let resolvedTypography = ScoreboardTypographyResolver.resolve(
                    ScoreboardTypographyLayoutContext(
                        profile: .basketball,
                        containerSize: proxy.size,
                        nameText: periodTitle,
                        scoreText: BasketballClockDisplay.game(state.gameTimeMs),
                        secondaryText: BasketballClockDisplay.shot(state.displayedShotClockMs),
                        preference: typography,
                        horizontalPadding: 12,
                        reservedHeight: proxy.size.height * 0.42,
                        scoreBaseScale: 0.72,
                        nameBaseScale: 0.72,
                        secondaryBaseScale: 0.72,
                        isLargeScreen: Theme.usesPadLayout
                    )
                )
                if compactShotReset {
                    let upperHeight = max(0, proxy.size.height - compactLowerHeight(typography: resolvedTypography, width: proxy.size.width))
                    VStack(spacing: 0) {
                        upperZone(
                            typography: resolvedTypography,
                            controlSize: min(88, max(44, upperHeight - 154))
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        lowerZone(typography: resolvedTypography, compactWidth: proxy.size.width)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    let upperHeight = proxy.size.height * 2 / 3
                    VStack(spacing: 0) {
                        upperZone(
                            typography: resolvedTypography,
                            controlSize: min(88, max(44, upperHeight - 154))
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: upperHeight, alignment: .top)
                        lowerZone(typography: resolvedTypography)
                            .frame(maxWidth: .infinity)
                            .frame(height: max(0, proxy.size.height - upperHeight))
                    }
                }
            }
            .background(centerBG)

            if showPeriodPicker {
                periodPickerOverlay
            }
        }
        .onChange(of: state.timeoutActiveSide) { _, activeSide in
            if activeSide != nil { showPeriodPicker = false }
        }
    }

    private func upperZone(typography: ScoreboardTypographyResult, controlSize: CGFloat) -> some View {
        let title = Text(periodTitle)
            .font(typographyPreferenceFont(size: min(20, max(16, typography.nameFontSize * 0.62))))
            .foregroundStyle(.white)
        return VStack(spacing: 14) {
            if BasketballMatchEngine.hasPeriods(state) {
                Button {
                    VibrationManager.shared.vibrateLight()
                    showPeriodPicker.toggle()
                } label: {
                    HStack(spacing: 4) {
                        title
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .rotationEffect(.degrees(showPeriodPicker ? 180 : 0))
                    }
                    .frame(height: ScoreboardConstants.minimumTouchTarget)
                    .padding(.horizontal, Theme.Inset.control)
                    .background(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 0,
                            bottomLeadingRadius: 12,
                            bottomTrailingRadius: 12,
                            topTrailingRadius: 0,
                            style: .continuous
                        )
                        .fill(Color.white.opacity(0.08))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("basketball_period_picker")
                .disabled(state.timeoutActiveSide != nil)
                .opacity(state.timeoutActiveSide == nil ? 1 : 0.45)
            } else {
                title
                    .frame(height: 40)
            }

            if showsGameClock {
                Text(BasketballClockDisplay.game(state.gameTimeMs))
                    .font(typographyPreferenceFont(size: typography.scoreFontSize))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.5, perform: resetGameClock)
                    .accessibilityIdentifier("basketball_game_clock")
            }

            Group {
                if let title = periodActionTitle {
                    periodActionButton(title: title)
                } else if !state.finished {
                    Button(action: toggleClock) {
                        Image(systemName: state.gameRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: controlSize * 0.45, weight: .bold))
                            .foregroundStyle(Theme.textOnPrimary)
                            .frame(width: controlSize, height: controlSize)
                            .background(Circle().fill(state.gameRunning ? Theme.Basketball.clockPause : Theme.Basketball.clockStart))
                    }
                    .buttonStyle(.plain)
                    .scaleEffect(clockControlPulseScale)
                    .accessibilityIdentifier("basketball_clock_toggle")
                    .accessibilityLabel(NSLocalizedString(
                        state.gameRunning ? "pause" : "resume",
                        comment: "Basketball clock control"
                    ))
                    .onAppear { updateClockControlPulse() }
                    .onChange(of: state.gameRunning) { _, _ in updateClockControlPulse() }
                    .onChange(of: timeoutPlayPulseGeneration) { _, _ in pulseClockControlOnce() }
                    .onChange(of: reduceMotion) { _, _ in updateClockControlPulse() }
                }
            }
            .frame(height: controlSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func lowerZone(typography: ScoreboardTypographyResult, compactWidth: CGFloat? = nil) -> some View {
        let compact = compactWidth != nil
        return VStack(spacing: compact ? 4 : (Theme.usesPadLayout ? 14 : 10)) {
            Text("\(BasketballClockDisplay.shot(state.displayedShotClockMs))″")
                .font(typographyPreferenceFont(size: max(18, typography.secondaryFontSize * 0.56)))
                .monospacedDigit()
                .foregroundStyle(shotClockLocked ? Color.white.opacity(0.45) : shotClockExpired ? shotExpired : shotYellow)
                .opacity(shotClockExpired && !shotClockBlinkPhase ? 0.25 : 1)
                .accessibilityIdentifier("basketball_shot_clock")
                // 对齐鸿蒙 buildShotClockExpirationLabel：过期徽标以 overlay + 向上位移悬浮在
                // 进攻秒数上方，不参与 VStack 布局、不改变进攻秒数尺寸与位置，且不会被裁剪。
                .overlay(alignment: .top) {
                    if shotClockExpired {
                        shotClockExpiredLabel
                            .fixedSize(horizontal: true, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { geometry in
                                ceil(geometry.size.height)
                            } action: { height in
                                shotClockExpiredLabelHeight = height
                            }
                            .offset(y: -(shotClockExpiredLabelHeight + 4))
                    }
                }
                .task(id: shotClockExpired && !reduceMotion) {
                    shotClockBlinkPhase = true
                    guard shotClockExpired, !reduceMotion else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled else { return }
                        shotClockBlinkPhase.toggle()
                    }
                }

            if let compactWidth {
                // 矮屏：无圆角方形复位键铺满底部整宽，5v5 两键平分、中间 1pt 分隔。
                HStack(spacing: 0) {
                    compactShotResetButton(shotOptions.first ?? 24)
                    if shotOptions.count > 1 {
                        Rectangle()
                            .fill(centerBG)
                            .frame(width: 1)
                        compactShotResetButton(shotOptions[1])
                    }
                }
                .frame(height: compactWidth / 2)
            } else {
                HStack(spacing: Theme.usesPadLayout ? 12 : 10) {
                    ForEach(shotOptions, id: \.self) { seconds in
                        Button {
                            VibrationManager.shared.vibrateLight()
                            store.send(.resetShotClock(seconds: seconds))
                        } label: {
                            Text("\(seconds)")
                                .font(.system(size: Theme.usesPadLayout ? 18 : 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(
                                    width: shotButtonWidth,
                                    height: Theme.usesPadLayout ? 56 : ScoreboardConstants.minimumTouchTarget
                                )
                                .background(Capsule().fill(Color.white.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .disabled(shotClockLocked)
                        .opacity(shotClockLocked ? 0.45 : 1)
                        .accessibilityIdentifier("basketball_shot_reset_\(seconds)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity, alignment: .center)
    }

    /// 矮屏布局下进攻时钟复位区的固有高度：进攻秒数行 + 4pt 间距 + 2:1 宽高比的复位键行。
    private func compactLowerHeight(typography: ScoreboardTypographyResult, width: CGFloat) -> CGFloat {
        let shotClockSize = max(18, typography.secondaryFontSize * 0.56)
        return (shotClockSize * 1.2).rounded(.up) + 4 + width / 2
    }

    private func compactShotResetButton(_ seconds: Int) -> some View {
        Button {
            VibrationManager.shared.vibrateLight()
            store.send(.resetShotClock(seconds: seconds))
        } label: {
            Text("\(seconds)")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(0.10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(shotClockLocked)
        .opacity(shotClockLocked ? 0.45 : 1)
        .accessibilityIdentifier("basketball_shot_reset_\(seconds)")
    }

    private var periodPickerOverlay: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { showPeriodPicker = false }

                VStack(spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(1...4, id: \.self) { period in
                            periodChoice("Q\(period)", selected: state.currentPeriod == period && !state.isOvertime, accent: actionAccent) {
                                VibrationManager.shared.vibrateSelection()
                                store.send(.selectPeriod(period))
                            }
                        }
                    }

                    periodChoice("OT", selected: state.isOvertime, accent: overtimePurple) {
                        VibrationManager.shared.vibrateMedium()
                        store.send(.enterOvertime)
                    }
                }
                .disabled(state.timeoutActiveSide != nil)
                .padding(Theme.spacing)
                .frame(width: max(0, proxy.size.width - 16))
                .background(RoundedRectangle(cornerRadius: 12).fill(centerBG))
                .padding(.top, periodPickerTopPadding)
            }
        }
    }

    private func periodChoice(_ title: String, selected: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button {
            action()
            showPeriodPicker = false
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(selected ? .white : .white.opacity(0.85))
                .frame(maxWidth: .infinity, minHeight: ScoreboardConstants.minimumTouchTarget)
                .background(RoundedRectangle(cornerRadius: 8).fill(selected ? accent : Color.white.opacity(0.12)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func typographyPreferenceFont(size: CGFloat) -> Font {
        typography.font.swiftUIFont(size: size, weight: .bold)
    }

    /// The period chip is the visual anchor: top trigger row + 8pt gap (chip is flush with the panel top).
    private var periodPickerTopPadding: CGFloat {
        ScoreboardConstants.minimumTouchTarget + 8
    }

    private func resetGameClock() {
        VibrationManager.shared.vibrateMedium()
        store.send(.resetGameClock)
    }

    private func toggleClock() {
        VibrationManager.shared.vibrateMedium()
        if state.timeoutActiveSide != nil {
            store.send(.endTimeout, recordsUndo: false)
        } else {
            store.send(.setClockRunning(!state.gameRunning))
        }
    }

    private func periodActionButton(title: String) -> some View {
        Button {
            VibrationManager.shared.vibrateMedium()
            store.send(.advanceToNextPeriod)
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(width: 92, height: ScoreboardConstants.minimumTouchTarget)
                .background(Capsule().fill(actionAccent))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("basketball_period_advance")
        .disabled(state.timeoutActiveSide != nil)
        .opacity(state.timeoutActiveSide == nil ? 1 : 0.45)
    }

    private var periodActionTitle: String? {
        guard state.canAdvancePeriod, !state.finished else { return nil }
        if state.gameMode == .fiveVFive && !state.isOvertime && state.currentPeriod < 4 {
            return NSLocalizedString("basketball_next_period", value: "Next Period", comment: "")
        }
        if state.leftScore != state.rightScore {
            return NSLocalizedString("menu_end_game", value: "End Game", comment: "")
        }
        return state.isOvertime
            ? NSLocalizedString("basketball_extra_overtime", value: "Extra OT", comment: "")
            : NSLocalizedString("basketball_enter_overtime", value: "Overtime", comment: "")
    }

    private var shotClockLocked: Bool { state.periodEnded || state.finished }
    /// 对齐安卓 `shouldShowBasketballShotClockExpiration`：开钟前进攻钟为 0 不显示「进攻时间到」。
    private var shotClockExpired: Bool {
        !shotClockLocked && store.basketballClockStarted && state.shotTimeSeconds == 0
    }

    private var shotClockExpiredLabel: some View {
        Text(NSLocalizedString(
            "basketball_shot_clock_expired",
            value: "进攻时间到",
            comment: "Basketball shot clock expired"
        ))
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Theme.Basketball.expiredText)
        .lineLimit(1)
        .padding(.horizontal, Theme.sm)
        .padding(.vertical, Theme.Inset.mini)
        .background(Theme.Basketball.expiredSurface, in: Capsule())
        .accessibilityIdentifier("basketball_shot_clock_expired")
    }

    /// 三人篮球加时只显示 12 秒进攻钟。
    private var showsGameClock: Bool {
        !(state.gameMode == .threeXThree && state.isOvertime)
    }

    private var periodTitle: String {
        if state.isOvertime { return "OT" }
        return state.gameMode == .threeXThree ? "3x3" : "Q\(state.currentPeriod)"
    }

    private var shotOptions: [Int] {
        state.gameMode.shotResetOptions
    }

    private var shotButtonWidth: CGFloat {
        if Theme.usesPadLayout {
            return shotOptions.count == 1 ? 96 : 68
        }
        return shotOptions.count == 1 ? 72 : 52
    }

    /// Matches HarmonyOS power optimization: when the game clock stops, briefly
    /// invite a tap with 3 gentle pulses instead of running an infinite animation.
    private func updateClockControlPulse() {
        pulseTask?.cancel()
        pulseTask = nil
        guard !state.gameRunning, !reduceMotion else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                clockControlPulseScale = 1
            }
            return
        }

        clockControlPulseScale = 1
        let halfCycle = 0.9
        // 6 次半程（3 次完整放大+缩小）自动回到 1.0，并用可取消 Task 防止连点竞态。
        withAnimation(.easeInOut(duration: halfCycle).repeatCount(6, autoreverses: true)) {
            clockControlPulseScale = 1.12
        }
        pulseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(halfCycle * 6 * 1000)))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                clockControlPulseScale = 1
            }
        }
    }

    private func pulseClockControlOnce() {
        pulseTask?.cancel()
        pulseTask = nil
        guard !reduceMotion else {
            clockControlPulseScale = 1
            return
        }
        withAnimation(.easeOut(duration: 0.12)) {
            clockControlPulseScale = 1.15
        }
        pulseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            updateClockControlPulse()
        }
    }
}
