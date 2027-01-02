import SwiftUI

enum ScoreboardExternalTemplate: String, Equatable {
    case twoSide
    case doublesCourt
    case teamCourt
    case multiGrid
    case cardTwoTeam
    case cardThreePlayer
    case cardTwoSeat
    case trainingCounter
    case shotTrainingGrid
    case poolDoubles
    /// 足球射门训练：固定模式未进/进球两区，自由模式四类八格。
    case footballShootingGrid

    static func resolve(state: ScoreboardDisplayState) -> Self {
        // 黑八 2V2 以 pairNames 四人为准识别，旧接收端降级 layoutKind 时也能回落到专属版式。
        if state.gameType == "eight_ball", PoolDoublesDisplayProjection.read(from: state) != nil {
            return .poolDoubles
        }
        if ["xiangqi", "go", "chess", "checkers"].contains(state.gameType) { return .cardTwoSeat }
        if state.gameType == "foosball_doubles" { return .twoSide }
        switch state.layoutKind {
        case .twoSide: return .twoSide
        case .poolDoubles: return .twoSide
        case .doublesCourt: return .doublesCourt
        case .teamCourt: return .teamCourt
        case .multiGrid: return .multiGrid
        case .trainingCounter: return .trainingCounter
        case .shotTrainingGrid: return .shotTrainingGrid
        case .footballShootingGrid: return .footballShootingGrid
        case .boardCard:
            switch state.gameType {
            case "guandan", "shengji": return .cardTwoTeam
            case "doudizhu": return .cardThreePlayer
            default: return (state.players?.count ?? 0) >= 3 ? .cardThreePlayer : .cardTwoTeam
            }
        }
    }
}

/// 投屏上下文：本机扩展屏 / 跨设备同步显示端。
/// 对齐安卓 DisplaySurfaceBuildOptions.isLocalProjection：两者的字号缩放、名称缩放
/// 与倍率应用规则均不同（安卓 DisplayTypographyResolver 注释）。
enum ScoreboardExternalProjection {
    case localProjection
    case synchronizedDisplay

    var isLocalProjection: Bool { self == .localProjection }
}

struct ScoreboardExternalDisplayRootView: View {
    @ObservedObject private var outputs = ScoreboardDisplayOutputs.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let state = outputs.displayState {
                // 本地投屏的当前屏由手机端分页控件经 DisplayOutputs 传入：大屏本身
                // 只有悬浮圆点，不提供箭头，也不改变手机端自己的每页 9/10 人分页。
                ScoreboardExternalLiveView(
                    state: state,
                    multiScoreAnchorPlayer: outputs.localMultiScoreAnchorPlayer
                )
                .id("\(state.gameType)-\(state.layoutKind.rawValue)")
            } else {
                ScoreboardExternalWaitingView()
            }

            if outputs.controllerAway, outputs.displayState != nil {
                controllerAwayOverlay
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("external_display_root")
    }

    private var controllerAwayOverlay: some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: "iphone.slash")
                Text(NSLocalizedString("cast_controller_away", value: "控制端暂离", comment: ""))
                    .fontWeight(.semibold)
            }
            .font(.system(size: 24))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(.black.opacity(0.72), in: Capsule())
            .padding(.top, Theme.lg)
            Spacer()
        }
    }
}

/// 「投屏已就绪」等待面板（对齐安卓 CastScoreboardPresentation.ProjectionWaiting）：
/// APP 图标 + 标题/副标题 + 日期 + 横排翻页时钟（含秒）。
private struct ScoreboardExternalWaitingView: View {
    private static func projectionDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy.MM.dd · EEEE"
        return formatter.string(from: date)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            GeometryReader { proxy in
                let scale = max(0.85, min(1.8, proxy.size.width / 1280))
                let isLandscape = proxy.size.width > proxy.size.height
                let horizontalPadding: CGFloat = 32 * scale
                let availableWidth = max(proxy.size.width - horizontalPadding * 2, 1)
                let digitPairGap: CGFloat = 6 * scale
                let groupGap: CGFloat = 28 * scale
                let fixedGapWidth = digitPairGap * 3 + groupGap * 2
                let baseCardWidth: CGFloat = (isLandscape ? 148 : 96) * scale
                let fittedCardWidth = max((availableWidth - fixedGapWidth) / 6, 40)
                let cardWidth = min(baseCardWidth, fittedCardWidth)
                let cardHeight = cardWidth * 1.5
                let iconSize = min(96 * scale, 128)

                VStack(spacing: 0) {
                    Spacer()
                    // 图标 + 标题 相对整体中心略微上移（对齐安卓 offset(y = -16*scale)）。
                    VStack(spacing: 0) {
                        AppLogoImage(size: iconSize)
                        Text(NSLocalizedString("cast_ready_title", value: "投屏已就绪", comment: ""))
                            .font(.system(size: 38 * scale, weight: .medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.top, 12 * scale)
                        Text(NSLocalizedString("cast_ready_message", value: "请在控制端打开一个计分板", comment: ""))
                            .font(.system(size: 16 * scale, weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24 * scale)
                            .padding(.top, 6 * scale)
                    }
                    .offset(y: -16 * scale)
                    Text(Self.projectionDate(context.date))
                        .font(.system(size: 16 * scale, weight: .medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.top, 72 * scale)
                    Color.clear.frame(height: 24 * scale)
                    // 横排翻页时钟（含时分秒，对齐安卓 FlipClockFace）。
                    FlipClockFace(
                        date: context.date,
                        cardWidth: cardWidth,
                        cardHeight: cardHeight,
                        digitGap: digitPairGap,
                        groupGap: groupGap,
                        showShadow: true,
                        hideCenterSeam: false
                    )
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: "071017"))
            }
        }
        .accessibilityIdentifier("external_display_waiting")
    }
}

/// 直播态外接屏视图；同时被投屏（外部显示器）与跨设备同步显示端（RemoteDisplayView）复用。
struct ScoreboardExternalLiveView: View {
    @State private var courtFrames: [Bool: CGRect] = [:]
    @State private var footballClockSize: CGSize = .zero
    let state: ScoreboardDisplayState
    var projection: ScoreboardExternalProjection = .localProjection
    var animateIdleClock: Bool = true
    /// 多人计分分页锚点（全局玩家下标）：本机投屏由手机端分页控件给出，
    /// 跨设备接收端由接收端自己的箭头给出；不进入 wire 协议。
    var multiScoreAnchorPlayer: Int = 0
    /// 接收端分页回调（目标屏的锚点玩家）。为本机投屏时为 nil：大屏只有圆点。
    var onMultiScorePage: ((Int) -> Void)? = nil

    /// 休息时间条是否允许出现：接收端 left/disconnected 时由外层连接横幅接管，置 false。
    var restBarEnabled: Bool = true

    var onExit: (() -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            let template = ScoreboardExternalTemplate.resolve(state: state)
            let panels = DisplayPanelProjection(state: state, projection: projection)
            let twoSideModel = panels.twoSideModel(for: template, viewport: proxy.size)
            let doublesModel = template == .doublesCourt ? panels.buildDoublesModel(viewport: proxy.size) : nil
            let usesPhoto = state.appearance.style?.themeCode == "event_background"
                && ScoreboardPhotoProjects.supported.contains(state.gameType) && template != .teamCourt
            ZStack {
                Color(hex: state.appearance.backgroundHex)
                if usesPhoto {
                    photoScene
                } else {
                    templateBody(template, viewport: proxy.size, twoSideModel: twoSideModel, doublesModel: doublesModel)
                }

                if !usesPhoto {
                    ScoreboardExternalKeyPointBadgeLayer(
                        state: state,
                        projection: projection,
                        viewport: proxy.size,
                        doublesModel: doublesModel,
                        twoSideModel: twoSideModel
                    )
                }

                if (state.gameType == "pingpong" || state.gameType == "pingpong_doubles") && !usesPhoto {
                    DisplayCourtMarkerLayer(frames: courtFrames, sport: .tableTennis, state: state, projection: projection)
                }

                if state.gameType == "badminton" || state.gameType == "badminton_doubles" {
                    DisplayCourtMarkerLayer(frames: courtFrames, sport: .badminton, state: state, projection: projection)
                }

                snookerMatchTitleOverlay(viewport: proxy.size)

                if !usesPhoto || state.isFootballDisplay { topChrome }

                if let rest = state.rest, showsRestBar(twoSideModel: twoSideModel) {
                    ScoreboardExternalRestBar(
                        rest: rest,
                        viewport: proxy.size,
                        projection: projection,
                        bottomReserve: twoSideModel?.contentBottomInset ?? 0
                    )
                }
                if state.result?.ended == true, template != .cardTwoSeat, template != .shotTrainingGrid, template != .footballShootingGrid {
                    resultOverlay(viewport: proxy.size)
                }
            }
            .scoreSizeGroup()
            .environment(\.courtScoreInsets, CourtScoreInsets(scale: projection.markerScale(viewport: proxy.size)))
            .onPreferenceChange(CourtScoreFrames.self) { courtFrames = $0 }
            .environment(\.footballProjectionClock, state.isFootballDisplay && state.clock?.visible == true ? footballClockSize : .zero)
            .clipped()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("external_display_live_\(state.layoutKind.rawValue)")
    }

    /// 休息时间条优先级（对齐安卓 DisplayScoreboardView）：完赛隐藏、篮球钟占住底部时钟区时
    /// 隐藏、连接状态横幅（left/disconnected）优先。
    private func showsRestBar(twoSideModel: DisplayTwoSideRenderModel?) -> Bool {
        guard restBarEnabled else { return false }
        guard state.result?.ended != true else { return false }
        return twoSideModel?.basketballClockVisible != true
    }

    private var photoScene: some View {
        return ScoreboardPhotoScene(left: ScoreboardPhotoProjection.team(state, visualIndex: 0), right: ScoreboardPhotoProjection.team(state, visualIndex: 1), title: state.matchTitle,
            backdrop: state.appearance.style?.backdrop ?? ScoreboardBackdrop(),
            servingLeft: ScoreboardPhotoProjection.servingLeft(state),
            servingColor: Color(hex: ScoreboardDisplayStyle.renderHex(state.appearance.style?.serverIndicatorColor ?? "#30D158")),
            receiverLeft: ScoreboardPhotoProjection.receiverLeft(state),
            receiverColor: Color(hex: RallyReceiverIndicator.colorHex(
                serverIndicatorStyle: state.appearance.style?.serverIndicatorStyle,
                serverIndicatorColorHex: ScoreboardDisplayStyle.renderHex(state.appearance.style?.serverIndicatorColor ?? "#30D158")
            )),
            indicatorStyle: state.appearance.style?.serverIndicatorStyle ?? "arrow", gameType: state.gameType, clock: !state.isFootballDisplay && state.clock?.visible == true ? state.clock : nil,
            externalDisplay: true, externalClockOnTop: state.isFootballDisplay && state.clock?.visible == true,
            projectionGoals: state.isFootballDisplay ? [state.footballGoals(left: true), state.footballGoals(left: false)] : [])
    }

    // MARK: 斯诺克比赛抬头带（对齐安卓 DisplayMatchTitle：仅斯诺克且抬头非空时渲染）

    @ViewBuilder
    private func snookerMatchTitleOverlay(viewport: CGSize) -> some View {
        let matchTitle = (state.matchTitle ?? "").trimmingCharacters(in: .whitespaces)
        if state.gameType == "snooker", !matchTitle.isEmpty {
            let chromeAll = DisplayTypographyResolver.chromeScale(for: viewport)
            let isLarge = min(viewport.width, viewport.height) >= 600 || chromeAll > 1
            let isLocal = projection.isLocalProjection
            let multiplier = CGFloat(state.appearance.fontSizeMultipliers?["matchTitle"] ?? 1)
            let maximumSize: CGFloat = isLocal
                ? (isLarge ? 36 : 32)
                : ((isLarge ? 24 : 18) * chromeAll * multiplier)
                    .displayClamped((isLarge ? 14 : 12) * chromeAll, 54)
            let minimumSize: CGFloat = isLocal
                ? (isLarge ? 24 : 22)
                : (isLarge ? 14 : 12) * chromeAll
            let bandHeight: CGFloat = isLocal
                ? (isLarge ? 64 : 52) * chromeAll
                : (isLarge ? 64 : 56) * chromeAll
            let titleColor = Color(hex: state.appearance.style?.renderColor("matchTitle", slot: "side_center") ?? state.appearance.style?.renderColor("matchTitle", slot: "side_left") ?? "#FFFFFF")
            let isTrial = state.matchTitleTrial == true
            let badgeFontSize = min(max(maximumSize * 0.5, 10), 24)
            let badgeGap = min(max(maximumSize * 0.32, 6), 12)
            HStack(spacing: isTrial ? badgeGap : 0) {
                Text(matchTitle)
                    .font(displayFont(size: maximumSize, weight: .medium))
                    .minimumScaleFactor(minimumSize / max(maximumSize, 1))
                    .lineLimit(1)
                    .foregroundStyle(titleColor)
                    .layoutPriority(1)
                if isTrial {
                    Text(NSLocalizedString("snooker_match_title_free_badge", value: "限免", comment: ""))
                        .textCase(pairBoardLabelCase)
                        .font(displayFont(size: badgeFontSize, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, badgeFontSize * 0.55)
                        .padding(.vertical, max(1, badgeFontSize * 0.08))
                        .background(Color(hex: "FF6B35"), in: Capsule())
                        .accessibilityLabel(Text(NSLocalizedString("snooker_match_title_free_badge_desc", value: "免费试用中", comment: "")))
                        .accessibilityIdentifier("external_display_match_title_free_badge")
                }
            }
            .frame(height: bandHeight)
            .padding(.horizontal, (isLarge ? 64 : 32) * chromeAll)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
        }
    }

    // MARK: 顶部浮层（标题/计时/进攻计时）

    private var topChrome: some View {
        GeometryReader { proxy in
            let chrome = DisplayTypographyResolver.chromeScale(for: proxy.size).displayClamped(1, 1.5)
            // 比赛时钟距顶（对齐安卓 matchClockTopInset = 12*scale + 12*(scale-1)）。
            // 顶部不渲染项目名标题带：matchTitle 只承载用户设置的真实比赛抬头，
            // 当前仅斯诺克渲染；其他项目未设置时 wire 会省略该字段。
            let clockTopInset = 12 * chrome + 12 * (chrome - 1)
            ZStack(alignment: .top) {
                if let clock = state.clock, clock.visible {
                    ScoreboardExternalClockView(
                        clock: clock,
                        fontCode: state.appearance.fontCode,
                        timeScale: projection.isLocalProjection
                            ? (min(proxy.size.width, proxy.size.height) / 360).displayClamped(1.5, 2)
                            : DisplayTypographyResolver.chromeScale(for: proxy.size),
                        animateIdleClock: animateIdleClock,
                        footballCountsDown: state.gameType == "football_5v5",
                        footballUnit: state.isFootballDisplay ? min(proxy.size.width, proxy.size.height) : nil
                    )
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                        if state.isFootballDisplay { footballClockSize = size }
                    }
                    .padding(.top, state.isFootballDisplay ? 0 : clockTopInset)
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
        }
    }

    @ViewBuilder
    private func templateBody(
        _ template: ScoreboardExternalTemplate,
        viewport: CGSize,
        twoSideModel: DisplayTwoSideRenderModel?,
        doublesModel: DisplayDoublesRenderModel?
    ) -> some View {
        // 对齐安卓 DisplaySurfaceHost：CARD_TWO_SEAT / TRAINING_COUNTER 均复用 TwoSideSurface。
        switch template {
        case .twoSide, .cardTwoTeam, .cardTwoSeat, .trainingCounter, .teamCourt:
            if let twoSideModel {
                DisplayTwoSideSurface(state: state, model: twoSideModel, projection: projection)
            }
        case .doublesCourt:
            if let doublesModel {
                DisplayDoublesCourtSurface(state: state, model: doublesModel, projection: projection)
            }
        case .multiGrid:
            if state.gameType == "douniu" {
                DouniuProjectionView(
                    model: DouniuDisplayProjection.model(from: state),
                    projection: projection
                )
                .allowsHitTesting(false)
            } else if state.gameType == "eight_ball", let players = state.players, players.count == 3,
               let rack = state.sportInt("rotationRack"),
               let bench = state.sportInt("rotationBench"), players.indices.contains(bench),
               let breaker = state.sportInt("rotationBreaker"), players.indices.contains(breaker),
               let start = state.sportInt("rotationStart"), start >= 0 {
                let seats = players.sorted { $0.order < $1.order }
                ThreePoolBoardView<EmptyView>.rotation(
                    names: seats.map(\.name), scores: seats.map { $0.score ?? 0 },
                    bench: bench, breaker: breaker, rack: rack, start: Int64(start),
                    end: state.sportInt("rotationEnd").map { Int64($0) },
                    winner: state.sportInt("rotationWinner"),
                    rematch: state.sportBoolValue("rotationRematch") == true
                )
                .allowsHitTesting(false)
            } else {
                DisplayMultiGridSurface(
                    state: state,
                    viewport: viewport,
                    cardStyle: false,
                    projection: projection,
                    anchorPlayer: multiScoreAnchorPlayer,
                    onPage: onMultiScorePage
                )
            }
        case .cardThreePlayer:
            DisplayMultiGridSurface(state: state, viewport: viewport, cardStyle: true, projection: projection)
        case .shotTrainingGrid:
            DisplayShotTrainingSurface(state: state, viewport: viewport)
        case .poolDoubles:
            if let model = PoolDoublesDisplayProjection.read(from: state) {
                PoolDoublesProjectionView(model: model)
                    .allowsHitTesting(false)
            }
        case .footballShootingGrid:
            DisplayFootballShootingSurface(state: state, viewport: viewport)
        }
    }

    // MARK: 结束遮罩

    private func resultOverlay(viewport: CGSize) -> some View {
        let isBoxing = state.gameType == GameType.boxing.rawValue
        let baseScale = DisplayTypographyResolver.chromeScale(for: viewport)
        // 拳击多一行项目名。同步显示还要给退出按钮留位，避免遮住顶部的判胜提示。
        let exitReserve: CGFloat = onExit == nil ? 0 : 64
        let chrome = isBoxing ? ((viewport.height - exitReserve) / 360).displayClamped(0.7, baseScale) : baseScale
        let method = state.sportString("boxingOutcomeMethod")?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let knockout = isBoxing && state.result?.ended == true && state.result?.manualEnd != true
            && (method == "KO" || method == "TKO")
        let knockoutID = knockout ? state.sportString("boxingOutcomeWinner") : nil
        let winnerID = state.teams.first(where: { $0.id == knockoutID })?.id ?? state.result?.winnerID
        let winnerName = state.teams.first(where: { $0.id == winnerID })?.name
        let leftTeamID = state.displaysTeamZero(onLeft: true) ? "team_0" : "team_1"
        let rightTeamID = state.displaysTeamZero(onLeft: false) ? "team_0" : "team_1"
        let leftTeam = state.teams.first(where: { $0.id == leftTeamID })
        let rightTeam = state.teams.first(where: { $0.id == rightTeamID })
        return VStack(spacing: (isBoxing ? Theme.sm : 10) * chrome) {
            Text(NSLocalizedString("cast_match_finished", value: "比赛结束", comment: ""))
                .font(displayFont(size: 32 * chrome, weight: .bold))
            if isBoxing {
                HStack(spacing: Theme.sm * chrome) {
                    AppCatalogIcon(gameType: .boxing, size: 24 * chrome)
                    Text(GameType.boxing.displayName)
                        .font(displayFont(size: 20 * chrome, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            if state.gameType != "uno", let leftTeam, let rightTeam {
                HStack(spacing: 28 * chrome) {
                    resultSide(
                        name: leftTeam.name,
                        isWinner: leftTeam.id == winnerID,
                        score: ScoreboardExternalResultScorePresentation.score(
                            forTeamID: leftTeamID,
                            visualIndex: 0,
                            state: state
                        ),
                        chrome: chrome
                    )
                    Text(":")
                        .font(displayFont(size: 30 * chrome, weight: .bold))
                        .foregroundStyle(.white.opacity(0.55))
                    resultSide(
                        name: rightTeam.name,
                        isWinner: rightTeam.id == winnerID,
                        score: ScoreboardExternalResultScorePresentation.score(
                            forTeamID: rightTeamID,
                            visualIndex: 1,
                            state: state
                        ),
                        chrome: chrome
                    )
                }
                .padding(.vertical, 6 * chrome)
            }
            Text(winnerName.map {
                String(format: NSLocalizedString("cast_winner_format", value: "%@ 获胜", comment: ""), $0 + (knockoutID == winnerID && knockout ? " " + (method ?? "") : ""))
            } ?? NSLocalizedString("cast_result_draw", value: "比赛结果已确认", comment: ""))
                .font(displayFont(size: 30 * chrome, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.55)
                .foregroundStyle(winnerName == nil ? .white.opacity(0.78) : Color(hex: "22C55E"))
            if let onExit {
                Button(action: onExit) {
                    Text(NSLocalizedString("display_exit", value: "退出显示", comment: ""))
                        .font(.system(size: 18 * chrome, weight: .semibold))
                        .padding(.horizontal, Theme.lg).padding(.vertical, Theme.spacing)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("display_result_exit")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 30 * chrome * 1.6)
        .padding(.vertical, (isBoxing ? Theme.padding : 30) * chrome)
        .background(Color(hex: "1C1C1E"), in: RoundedRectangle(cornerRadius: 22 * chrome))
        .shadow(color: .black.opacity(0.4), radius: 24)
    }

    private func resultSide(name: String, isWinner: Bool, score: String, chrome: CGFloat) -> some View {
        VStack(spacing: 4 * chrome) {
            Text(name)
                .font(displayFont(size: 18 * chrome, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(score)
                .font(displayFont(size: 40 * chrome, weight: .bold))
                .foregroundStyle(isWinner ? Color(hex: "22C55E") : .white)
                .monospacedDigit()
        }
        .frame(minWidth: 112 * chrome)
    }

    private func displayFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        (ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default)
            .swiftUIFont(size: size, weight: weight)
    }
}
