import ScoreCore
import SwiftUI

// MARK: - two_side 渲染（对齐安卓 DisplayTwoSideSurface / TwoSidePanel / TennisSideContent）

struct SnookerRosterBottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct DisplayTwoSideSurface: View {
    let state: ScoreboardDisplayState
    let model: DisplayTwoSideRenderModel
    let projection: ScoreboardExternalProjection
    @Environment(\.courtScoreInsets) private var courtInsets

    @State private var basketballReceiptMs: Int64 = 0

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                panel(side: model.left, isLeft: true)
                panel(side: model.right, isLeft: false)
            }
            // 发球指示三角（对齐安卓 TwoSideServerIndicator）。
            serverIndicator
            // 顶部信息条（对齐安卓 SportInfoBadge：篮球节次/拳击回合/斯诺克局数/黑八目标）。
            if state.gameType == "snooker" {
                if let roster = model.snookerRoster {
                    let size = model.rosterHeight * 0.42
                    SnookerPlayerStrip(roster: roster, height: model.rosterHeight,
                                       font: ScoreboardNameFont.font(code: state.appearance.style?.nameFontCode,
                                            inherited: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default, size: size),
                                       leftInk: Color(hex: model.left.textHex), rightInk: Color(hex: model.right.textHex))
                        .padding(.top, model.titleBandHeight)
                        .preference(key: SnookerRosterBottomKey.self, value: model.titleBandHeight + model.rosterHeight)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                snookerInlineFrameInfo
            } else {
                sportInfoBadge
            }
            // 篮球犯规条（对齐安卓 BasketballFoulStrip）。
            basketballFoulStrip
            // 篮球时钟条（对齐安卓 BasketballClockPill：底部居中）。
            basketballClockPill
            if let table = model.chaseTable {
                chaseTableStrip(table)
                    .padding(.bottom, model.chaseStatsBandHeight)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: basketballClockRevision) {
            basketballReceiptMs = Int64(ProcessInfo.processInfo.systemUptime * 1_000)
        }
        .onAppear {
            basketballReceiptMs = Int64(ProcessInfo.processInfo.systemUptime * 1_000)
        }
    }

    private func chaseTableStrip(_ table: DisplayChaseTable) -> some View {
        let sides = [model.left, model.right]
        let names = sides.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
        func badge(_ seat: Int) -> String {
            if let first = names[seat].first, first != names[1 - seat].first { return String(first) }
            if let last = names[seat].last, last != names[1 - seat].last { return String(last) }
            return String(seat + 1)
        }
        return HStack(spacing: 8) {
            ForEach(table.balls, id: \.self) { value in
                let owner = table.owner(of: value)
                BilliardsNumberBall(value: value, diameter: table.diameter,
                                    ownerLabel: owner.map(badge) ?? "",
                                    ownerColor: owner.map { Color(hex: sides[$0].panelHex) } ?? .clear,
                                    prefix: "nine_ball_cast_ball")
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity)
        .frame(height: table.height)
        .background(Theme.Billiards.rail)
    }

    @ViewBuilder
    private var sportInfoBadge: some View {
        let atBottom = model.bottomSportInfoMaxWidth != nil
        let topPadding = model.sportInfoTopInset > 0
            ? model.sportInfoTopInset
            : (model.titleBandHeight > 0
                ? model.titleBandHeight + 8 * model.overlayChromeScale
                : max(model.panelTopPadding, 30 * model.overlayChromeScale))
        if !model.sportInfoText.isEmpty || model.sportInfoSegments != nil || model.sportInfoTargetRacks != nil {
            Group {
                if let segments = model.sportInfoSegments {
                    HStack(spacing: 8 * model.overlayChromeScale) {
                        Text(segments.leading)
                            .fontWeight(.bold)
                        Text(segments.center)
                            .font(.system(size: model.overlaySecondaryFontSize * 0.72, weight: .medium))
                            .foregroundStyle(.white.opacity(0.64))
                        Text(segments.trailing)
                            .fontWeight(.bold)
                    }
                    .font(.system(size: model.overlaySecondaryFontSize, weight: .bold))
                } else if let racks = model.sportInfoTargetRacks {
                    HStack(spacing: 6 * model.overlayChromeScale) {
                        Image(systemName: "scope")
                            .font(.system(size: model.overlaySecondaryFontSize * 1.15, weight: .medium))
                        Text("\(racks)")
                            .font(.system(size: model.overlaySecondaryFontSize * 0.96, weight: .bold))
                        if !model.sportInfoText.isEmpty {
                            Text(model.sportInfoText)
                                .font(.system(size: model.overlaySecondaryFontSize * 0.88, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.82))
                        }
                    }
                } else {
                    Text(model.sportInfoText)
                        .textCase(state.gameType == "nine_ball" ? pairBoardLabelCase : nil)
                        .font(.system(size: model.overlaySecondaryFontSize, weight: .semibold))
                }
            }
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(atBottom ? 0.5 : 1)
            .padding(.horizontal, Theme.Inset.field * model.overlayChromeScale)
            .padding(.vertical, Theme.Inset.chip * model.overlayChromeScale)
            .background(.black.opacity(state.gameType == "nine_ball" ? 0.63 : 0.32),
                        in: RoundedRectangle(cornerRadius: state.gameType == "nine_ball" ? 100 : 14 * model.overlayChromeScale))
            .frame(maxWidth: model.bottomSportInfoMaxWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: atBottom ? .bottom : .top)
            .padding(atBottom ? .bottom : .top, atBottom ? model.floatingEdgeInset : topPadding)
        }
    }

    @ViewBuilder
    private var snookerInlineFrameInfo: some View {
        if let segments = model.sportInfoSegments {
            let size = model.overlaySecondaryFontSize
            HStack(spacing: 0) {
                Text(segments.leading).frame(minWidth: size * 2.4)
                SnookerFrameProgress(text: segments.center, size: size)
                    .font(.system(size: size * 0.8, weight: .semibold))
                Text(segments.trailing).frame(minWidth: size * 2.4)
            }
            .environment(\.layoutDirection, .leftToRight)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, size * 0.5)
            .frame(height: size * 1.8)
            .background(SnookerFrameProgress.backgroundColor, in: Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, model.sportInfoTopInset)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var basketballFoulStrip: some View {
        if model.basketballFoulVisible {
            HStack(spacing: 18 * model.overlayChromeScale) {
                Text(model.basketballFoulLeftText)
                    .font(.system(size: model.basketballFoulCountSize, weight: .bold))
                Text(NSLocalizedString("display_basketball_foul", value: "犯规", comment: ""))
                    .font(.system(size: model.basketballFoulLabelSize))
                    .foregroundStyle(.white.opacity(0.72))
                Text(model.basketballFoulRightText)
                    .font(.system(size: model.basketballFoulCountSize, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.padding * model.overlayChromeScale)
            .padding(.vertical, Theme.sm * model.overlayChromeScale)
            .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 14 * model.overlayChromeScale))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, model.basketballFoulTopInset > 0 ? model.basketballFoulTopInset : model.floatingEdgeInset)
        }
    }

    // MARK: 篮球时钟条（对齐安卓 BasketballClockPill：底部居中，节次 | 比赛时间 | 进攻时间）

    private var basketballClockRevision: Int {
        state.sportInt("basketballClockRevision") ?? 0
    }

    /// 对齐安卓 readBasketballClockAnchor。
    private var basketballClockAnchor: (
        gameMs: Int, shotMs: Int, gameRunning: Bool, shotRunning: Bool, clockStarted: Bool
    )? {
        guard state.gameType == "basketball" || state.gameType == "three_basketball" else { return nil }
        guard let game = state.sportInt("basketballGameTime"), game >= 0,
              let shot = state.sportInt("basketballShotTime"), shot >= 0 else { return nil }
        guard let gameRunning = state.sportBoolValue("basketballGameRunning"),
              let shotRunning = state.sportBoolValue("basketballShotRunning"),
              state.sportInt("basketballClockRevision") != nil else {
            return (game * 1_000, shot * 1_000, false, false, state.sportBoolValue("basketballTimeoutActive") == true)
        }
        return (state.sportInt("basketballGameTimeMs") ?? game * 1_000,
                state.sportInt("basketballShotTimeMs") ?? shot * 1_000,
                gameRunning, shotRunning, state.sportBoolValue("basketballClockStarted") ?? true)
    }

    /// 对齐安卓 projectBasketballRemaining：按锚点接收时刻投影毫秒余量。
    private func projectedBasketballRemaining(_ anchorMs: Int, running: Bool, nowMs: Int64) -> Int {
        guard running, basketballReceiptMs > 0, nowMs > basketballReceiptMs else { return max(0, anchorMs) }
        return max(0, anchorMs - Int(nowMs - basketballReceiptMs))
    }

    /// 对齐安卓 formatBasketballPeriod：OT 加时、3x3 常规阶段无节次文案。
    private var basketballPeriodText: String {
        let isOT = state.sportBoolValue("basketballIsOT") == true
        if isOT { return "OT" }
        if state.gameType == "three_basketball" { return "" }
        let period = max(1, state.sportInt("basketballCurrentPeriod") ?? 1)
        return "Q\(min(period, 4))"
    }

    @ViewBuilder
    private var basketballClockPill: some View {
        if let anchor = basketballClockAnchor {
            let chrome = model.overlayChromeScale
            let scoreScale = model.basketballClockScoreScale.displayClamped(1, 2)
            let periodText = basketballPeriodText
            let digits = periodText.prefix(while: { $0.isNumber })
            let suffix = periodText.dropFirst(digits.count)
            let showGameTime = state.gameType != "three_basketball"
                || state.sportBoolValue("basketballIsOT") != true
            TimelineView(.periodic(from: .now, by: 0.05)) { _ in
                let nowMs = Int64(ProcessInfo.processInfo.systemUptime * 1_000)
                let gameRemaining = projectedBasketballRemaining(
                    anchor.gameMs, running: anchor.gameRunning, nowMs: nowMs
                )
                let shotRemaining = projectedBasketballRemaining(
                    anchor.shotMs, running: anchor.shotRunning, nowMs: nowMs
                )
                let urgent = shotRemaining <= 5_000
                let pulse: CGFloat = (1...5_000).contains(shotRemaining) && anchor.shotRunning
                    ? 1 + 0.035 * CGFloat(abs(sin(Double(nowMs) / 320.0)))
                    : 1
                let teamTimeout = state.sportBoolValue("basketballTimeoutActive") == true
                let clockStopped = !anchor.gameRunning && (showGameTime ? gameRemaining > 0 : !anchor.shotRunning)
                let showClockStatus = anchor.clockStarted && state.result?.ended != true && (teamTimeout || clockStopped)
                // 对齐安卓 shouldShowBasketballShotClockExpiration：开钟后进攻时间归零且未结束/未节末。
                let shotClockExpired = shotRemaining == 0 && anchor.clockStarted
                    && state.result?.ended != true && !(showGameTime && gameRemaining == 0)
                VStack(spacing: 6 * chrome) {
                    if shotClockExpired {
                        Text(NSLocalizedString(
                            "basketball_shot_clock_expired",
                            value: "进攻时间到",
                            comment: "Basketball shot clock expired"
                        ))
                        .font(.system(size: 14 * chrome, weight: .medium))
                        .foregroundStyle(Theme.Basketball.expiredText)
                        .lineLimit(1)
                        .padding(.horizontal, Theme.sm * chrome)
                        .padding(.vertical, Theme.Inset.mini * chrome)
                        .background(Theme.Basketball.expiredSurface, in: Capsule())
                        .accessibilityIdentifier("display_basketball_shot_clock_expired")
                    }
                    if showClockStatus {
                        basketballClockStatusPill(chrome: chrome, teamTimeout: teamTimeout)
                    }
                    HStack(spacing: 12 * chrome) {
                        if !periodText.isEmpty {
                            if digits.isEmpty {
                                Text(periodText)
                                    .font(scoreFont(size: 16 * scoreScale))
                                    .foregroundStyle(.white.opacity(0.86))
                            } else {
                                // 数字与单位基线对齐（安卓 alignByBaseline）。
                                HStack(alignment: .firstTextBaseline, spacing: 1 * chrome) {
                                    Text(String(digits))
                                        .font(scoreFont(size: 20 * scoreScale))
                                        .foregroundStyle(.white.opacity(0.86))
                                    Text(String(suffix))
                                        .font(scoreFont(size: 13 * chrome))
                                        .foregroundStyle(.white.opacity(0.86))
                                }
                            }
                            Text("|")
                                .font(scoreFont(size: 16 * chrome))
                                .foregroundStyle(.white.opacity(0.32))
                        }
                        if showGameTime {
                            Text(BasketballClockDisplay.game(gameRemaining))
                                .font(scoreFont(size: 21 * scoreScale))
                                .foregroundStyle(.white)
                                .monospacedDigit()
                            Text("|")
                                .font(scoreFont(size: 16 * chrome))
                                .foregroundStyle(.white.opacity(0.32))
                        }
                        Text(BasketballClockDisplay.shot(shotRemaining))
                            .font(scoreFont(size: 21 * scoreScale))
                            .foregroundStyle(
                                urgent
                                    ? Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)
                                    : Color(red: 0xFD / 255, green: 0xE0 / 255, blue: 0x47 / 255)
                            )
                            .scaleEffect(pulse)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, Theme.Inset.large * chrome)
                    .padding(.vertical, Theme.Inset.control * chrome)
                    .background(
                        Color(red: 0x0A / 255, green: 0x0C / 255, blue: 0x12 / 255).opacity(0.82),
                        in: RoundedRectangle(cornerRadius: 24 * chrome, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 24 * chrome, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, model.floatingEdgeInset)
            }
        }
    }

    /// 时钟状态标签：已开赛且未结束时，球队暂停或停表显示在时间条上方
    /// （对齐安卓 BasketballClockPill / 鸿蒙 3.6.1 的深色文字标签，不再用红色暂停条）。
    private func basketballClockStatusPill(chrome: CGFloat, teamTimeout: Bool) -> some View {
        Text(teamTimeout
             ? NSLocalizedString("display_basketball_clock_pause", value: "Timeout", comment: "")
             : NSLocalizedString("display_basketball_clock_stopped", value: "Clock stopped", comment: ""))
            .font(.system(size: 14 * chrome, weight: .medium))
            .foregroundStyle(.white.opacity(0.88))
            .lineLimit(1)
            .padding(.horizontal, Theme.sm * chrome)
            .padding(.vertical, Theme.Inset.mini * chrome)
            .background(
                Color.black.opacity(0xB3 / 255.0),
                in: RoundedRectangle(cornerRadius: 8 * chrome, style: .continuous)
            )
    }

    private func panel(side: DisplayTwoSideSideModel, isLeft: Bool) -> some View {
        let edgeInset = model.panelEdgeInset
        let edge = EdgeInsets(
            top: model.contentTopInset,
            leading: isLeft ? edgeInset : 0,
            bottom: model.contentBottomInset,
            trailing: isLeft ? 0 : edgeInset
        )
        return Group {
            if state.isFootballDisplay {
                FootballProjectionPanel(state: state, model: model, side: side, left: isLeft,
                                        scoreFont: scoreFont(size: model.scoreFontSize))
            } else if model.statMode == .tennis {
                tennisPanel(side: side, isLeft: isLeft)
            } else {
                standardPanel(side: side, isLeft: isLeft)
            }
        }
        .padding(edge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: side.panelHex))
        .overlay(alignment: .bottom) {
            // 九球追分带（对齐安卓 ChaseStatsStrip：面板底部整宽，黑 28% 底）。
            if !side.chaseStats.isEmpty {
                DisplayChaseStatsStrip(
                    stats: side.chaseStats,
                    bandHeight: model.chaseStatsBandHeight,
                    fontCode: state.appearance.fontCode
                )
                .preference(key: PoolBallRowInsetKey.self, value: model.chaseStatsBandHeight + 8)
            }
        }
    }

    /// 常规面板：名称 → 主分 → 次级信息 → 局分 pill（对齐安卓 TwoSidePanel 非 TENNIS 分支）。
    private func standardPanel(side: DisplayTwoSideSideModel, isLeft: Bool) -> some View {
        let slot: ScoreboardStyleSlotKeyV2 = isLeft ? .sideLeft : .sideRight
        let isSnooker = state.gameType == "snooker"
        let arrowInset = isSnooker && (model.serverShowLeft || model.serverShowRight)
            ? model.arrowSize + 4 : 0
        // 双打名单下方的局分条独立于比赛标题，在主分行内给它留足高度。
        let frameClearance: CGFloat = model.snookerRoster != nil && model.sportInfoSegments != nil
            ? model.overlaySecondaryFontSize * 1.8 : 0
        return VStack(spacing: 0) {
            if model.snookerRoster == nil {
                HStack(spacing: model.nameFontSize * 0.3) {
                    if side.reservesBreakerMark {
                        DisplayBreakerCueMark(
                            visible: side.showsBreakerMark,
                            height: model.nameFontSize * 1.05,
                            color: Color(hex: side.textHex)
                        )
                    }
                    Text(side.name)
                        .font(ScoreboardNameFont.font(code: state.appearance.style?.nameFontCode, inherited: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default, size: model.nameFontSize))
                        .lineSpacing(max(0, model.nameFontSize * 1.2 - model.nameFontSize))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color(hex: side.textHex))
                        .styleElementSelectable(.teamName, slotKey: slot)
                        .lineLimit(model.nameMaxLines)
                        .minimumScaleFactor(isSnooker ? 0.32 : 0.5)
                }
                .padding(.horizontal, max(model.nameHorizontalPadding, Theme.padding))
                .frame(height: isSnooker ? model.nameFontSize * 1.2 : nil)
                Spacer().frame(height: model.nameScoreGap)
            }
            Text(side.scoreText)
                .font(scoreFont(size: model.scoreFontSize))
                .sharedScoreSize(model.scoreFontSize)
                .foregroundStyle(Color(hex: side.mainHex))
                .styleElementSelectable(.mainScore, slotKey: slot)
                .lineLimit(1)
                // 缩放长比分时固定两侧行高，给中线击球指示留出空间。
                .courtScore(left: isLeft, enabled: state.gameType == "pingpong" || state.gameType == "badminton",
                            insets: courtInsets)
                .padding(.horizontal, arrowInset)
                // 标准双栏固定行高。为字体自带的上下留白留出测量空间，避免单行比分被二次缩小。
                .padding(.vertical, isSnooker ? -model.scoreFontSize * 0.12
                         : (side.showSecondary ? 0 : -model.scoreFontSize * 0.08))
                .padding(.top, frameClearance)
                .frame(height: isSnooker ? model.scoreFontSize * 0.94 : model.scoreFontSize * 1.06)
            if side.showSecondary {
                if model.mainScoreSecondaryGap > 0 {
                    Spacer().frame(height: model.mainScoreSecondaryGap)
                }
                secondaryScore(side: side, isLeft: isLeft)
            }
            if side.showSets {
                Spacer().frame(height: model.setsFontSize * 0.08)
                Text(side.setsText)
                    .font(scoreFont(size: model.setsFontSize))
                    .foregroundStyle(Color(hex: side.setsHex ?? side.secondaryHex).opacity(DisplayScoreInk.secondaryOpacity))
                    .styleElementSelectable(.setScore, slotKey: slot)
                    .lineLimit(1)
                    .padding(.horizontal, Theme.xs)
            }
        }
        .padding(.horizontal, max(0, Theme.padding - model.panelEdgeInset) + model.panelEdgeInset * 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func secondaryScore(side: DisplayTwoSideSideModel, isLeft: Bool) -> some View {
        let color = Color(hex: side.secondaryHex)
        Text(ScoreAdditionTypography.attributedLabel(
            side.secondaryText.isEmpty ? "0" : side.secondaryText,
            numberFontSize: snookerSecondaryFontSize
        ))
            .font(scoreFont(size: snookerSecondaryFontSize))
            .foregroundStyle(side.secondaryText.isEmpty ? Color.clear : color.opacity(DisplayScoreInk.secondaryOpacity))
            .styleElementSelectable(.setScore, slotKey: isLeft ? .sideLeft : .sideRight)
            .lineLimit(1)
    }

    /// 网球系面板：名称置顶，主分与局分/盘分同行（对齐安卓 TennisSideContent）。
    private func tennisPanel(side: DisplayTwoSideSideModel, isLeft: Bool) -> some View {
        let chrome = model.overlayChromeScale
        let nameTopPadding = max(model.panelTopPadding, 18 * chrome)
        let showMeta = side.showGames || side.showSets
        let gamesWidth = (model.gamesFontSize * 1.16).displayClamped(56, 180)
        let columnWidth = max(gamesWidth, side.showSets ? model.tennisSetScoreBoxSize : 0)
        return GeometryReader { proxy in
            let statsHeight = (side.showGames ? model.gamesFontSize * 1.2 : 0)
                + (side.showSets ? model.tennisSetScoreBoxSize : 0)
                + (side.showGames && side.showSets ? (model.gamesFontSize * 0.28).displayClamped(8, 18) : 0)
            let centerHeight = max(model.scoreFontSize * 1.2, statsHeight)
            let nameHeight = max(1, (proxy.size.height - centerHeight) / 2 - nameTopPadding - 8 * chrome)
            let fittedNameFont = min(model.nameFontSize, max(12, nameHeight / (CGFloat(model.nameMaxLines) * 1.2)))
            ZStack {
                Text(side.name)
                    .font(ScoreboardNameFont.font(code: state.appearance.style?.nameFontCode, inherited: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default, size: fittedNameFont))
                    .foregroundStyle(Color(hex: side.textHex))
                    .styleElementSelectable(.teamName, slotKey: isLeft ? .sideLeft : .sideRight)
                    .lineLimit(model.nameMaxLines)
                    .minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, max(model.nameHorizontalPadding, Theme.padding))
                    .frame(height: nameHeight, alignment: .top)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, nameTopPadding)
                // 按整组居中，给中线发球箭头和外侧边界分别留白。主分与局盘分之间用固定间隔。
                let sideInset = showMeta ? max(proxy.size.width * 0.09, model.arrowSize + proxy.size.width * 0.015) : 0
                let gap = showMeta ? min(proxy.size.width * 0.09, model.tennisContentGap) : 0
                let mainWidth = max(1, proxy.size.width - sideInset * 2 - (showMeta ? columnWidth + gap : 0))
                HStack(spacing: gap) {
                    if !isLeft && showMeta {
                        tennisStatsColumn(side: side, isLeft: false, columnWidth: columnWidth)
                    }
                    tennisMainScore(side: side, isLeft: isLeft, width: min(model.tennisMainScoreWidth, mainWidth))
                    if isLeft && showMeta {
                        tennisStatsColumn(side: side, isLeft: true, columnWidth: columnWidth)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if side.showSecondary {
                Text(side.secondaryText)
                    .font(scoreFont(size: model.labelStatFontSize))
                    .foregroundStyle(Color(hex: side.secondaryHex).opacity(DisplayScoreInk.secondaryOpacity))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, Theme.Inset.panel)
            }
            }
        }
    }

    private func tennisMainScore(side: DisplayTwoSideSideModel, isLeft: Bool, width: CGFloat) -> some View {
        Text(side.scoreText)
            .font(scoreFont(size: model.scoreFontSize))
            .sharedScoreSize(model.scoreFontSize)
            .foregroundStyle(Color(hex: side.mainHex))
            .styleElementSelectable(.mainScore, slotKey: isLeft ? .sideLeft : .sideRight)
            .lineLimit(1)
            .frame(width: width)
    }

    private func tennisStatsColumn(side: DisplayTwoSideSideModel, isLeft: Bool, columnWidth: CGFloat) -> some View {
        VStack(spacing: (model.gamesFontSize * 0.28).displayClamped(8, 18)) {
            if side.showGames {
                Text(side.gamesText)
                    .font(scoreFont(size: model.gamesFontSize))
                    .foregroundStyle(Color(hex: side.gamesHex ?? side.secondaryHex).opacity(DisplayScoreInk.secondaryOpacity))
                    .styleElementSelectable(.gameScore, slotKey: isLeft ? .sideLeft : .sideRight)
                    .lineLimit(1)
            }
            if side.showSets {
                Text(side.setsText)
                    .font(scoreFont(size: model.tennisSetsFontSize))
                    .foregroundStyle(Color(hex: side.setsHex ?? side.secondaryHex).opacity(DisplayScoreInk.secondaryOpacity))
                    .styleElementSelectable(.setScore, slotKey: isLeft ? .sideLeft : .sideRight)
                    .lineLimit(1)
                    .frame(
                        width: model.tennisSetScoreBoxSize,
                        height: model.tennisSetScoreBoxSize
                    )
                    .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: model.tennisSetScoreBoxSize >= 88 ? 14 : 10))
            }
        }
        .frame(width: columnWidth)
    }

    /// 斯诺克单杆字号（对齐安卓 snookerBreakFontSize）。
    private var snookerSecondaryFontSize: CGFloat {
        let baseCap: CGFloat = model.scoreFontSize >= 220 ? 48 : 42
        let enlarged = min(model.labelStatFontSize * 1.32, baseCap)
        return max(enlarged, model.setsFontSize)
    }

    private var serverIndicator: some View {
        HStack(spacing: 0) {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .trailing) {
                    if model.serverShowLeft {
                        DisplayServeIndicator(pointLeft: true, state: state)
                            .frame(width: model.arrowSize, height: model.arrowSize)
                    }
                }
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .leading) {
                    if model.serverShowRight {
                        DisplayServeIndicator(pointLeft: false, state: state)
                            .frame(width: model.arrowSize, height: model.arrowSize)
                    }
                }
        }
    }

    private func scoreFont(size: CGFloat) -> Font {
        (ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default)
            .swiftUIFont(size: size, weight: .bold)
    }
}
