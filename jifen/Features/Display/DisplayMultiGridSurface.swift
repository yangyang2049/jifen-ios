import SwiftUI

/// 对齐安卓 DisplayMultiGridSurface + MultiGridTile：
/// 固定深底 #111827、无幻影标题带、seamless 网格无间距/外边距、
/// winner 3pt #FBBF24 描边 + 左上 ★、姓名固定顶部、主分独立居中、字号按实际格宽派生。
///
/// 多人计分板超过 9 人时按 `MultiScoreDisplayPaging` 分屏：卡片铺满画面，
/// 底部只有悬浮圆点（跨设备接收端另有自己的左右箭头），编号沿用完整名单的全局席位，
/// 末页保留同样格子尺寸的空位；3–9 人与其它项目继续走原布局。
struct DisplayMultiGridSurface: View {
    let state: ScoreboardDisplayState
    let viewport: CGSize
    let cardStyle: Bool
    var projection: ScoreboardExternalProjection = .localProjection
    /// 多人计分分页锚点（全局玩家下标）；只有超过 9 人的多人计分板才会用到。
    var anchorPlayer: Int = 0
    /// 接收端翻页回调；nil 表示本机投屏（大屏只有悬浮圆点，不提供箭头）。
    var onPage: ((Int) -> Void)? = nil

    private var uniformBackground: String? {
        guard state.gameType == "multi_scoreboard",
              let panels = state.appearance.style?.panels.filter({ $0.slotKey.hasPrefix("player_") }),
              let first = panels.first,
              panels.allSatisfy({ $0.backgroundColor == first.backgroundColor }) else { return nil }
        return ScoreboardDisplayStyle.renderHex(first.backgroundColor)
    }

    private var gridForeground: Color {
        Color(hex: state.appearance.style?.renderColor("mainScore", slot: "player_0") ?? "FFFFFF")
    }

    var body: some View {
        let players = LegacyExternalLayouts.resolvedPlayers(state)
        let unoGame = state.gameType == "uno" ? state.sportInt("currentSet") ?? 0 : 0
        let unoFinished = unoGame > 1 && state.result?.ended == true
        let unoWins: [Int] = {
            guard unoGame > 1, !unoFinished, case .integers(let wins)? = state.sportState?["unoGameWins"] else {
                return []
            }
            return wins
        }()
        let mahjong = state.gameType == "mahjong"
        let roundNumber = mahjong ? state.sportInt("mahjongHandNumber") ?? 0 : state.gameType == "multi_scoreboard" ? state.sportInt("multiScoreCurrentRound") ?? 0 : 0
        let roundDeltas: [Int] = {
            let deltas = mahjong
                ? (state.sportState?["mahjongCurrentHandDeltas"] ?? state.sportState?["mahjongLastDeltas"])
                : state.sportState?["multiScoreRoundDeltas"]
            guard roundNumber > 0, case .integers(let values)? = deltas else { return [] }
            return values
        }()
        let headerHeight: CGFloat = !mahjong && (unoGame > 1 || roundNumber > 0) ? 42 : 0
        // 多人计分超过 9 人时先切出当前屏，网格铺满画面；3–9 人保持原布局。
        let pagedGrid = Self.pagedGrid(
            state: state,
            players: players,
            viewport: viewport,
            projection: projection,
            cardStyle: cardStyle,
            anchorPlayer: anchorPlayer
        )
        let layoutRows = pagedGrid.map { Self.rows(of: $0) } ?? Self.layoutRows(
            state: state,
            players: players,
            cardStyle: cardStyle,
            viewport: viewport,
            projection: projection
        )
        let seamless = mahjong || Self.isSeamless(gameType: state.gameType, count: players.count)
        let gap: CGFloat = seamless ? 0 : 4
        let outer: CGFloat = seamless ? 0 : 4
        let rowCount = max(1, layoutRows.count)
        let cellHeight = max(1, (viewport.height - headerHeight - outer * 2 - gap * CGFloat(rowCount - 1)) / CGFloat(rowCount))
        // 九球追分带高度（对齐安卓 chaseStatsBandHeight，格内容高度 = 格高 - 追分带）。
        let chaseStatsBandHeight = state.gameType == "nine_ball" && (3...4).contains(players.count)
            && players.contains(where: { !state.displayChaseCounts(playerIndex: $0.order).isEmpty })
            ? DisplayChaseStatsStrip.height(viewport: viewport, projection: projection)
            : 0
        // v2 追分：每个格预留姓名左侧球杆图标位，仅本局开球人格显示。
        let gridChaseBreaker = state.gameType == "nine_ball" ? state.displayChaseBreakerIndex() : nil
        let winnerID = (state.result?.ended ?? false) ? state.result?.winnerID : nil
        let manualEnd = state.result?.manualEnd ?? false
        // 同步端沿用本机单行名称；电视端保留大屏 chrome 内边距。
        let isLocal = projection.isLocalProjection
        let chrome = DisplayTypographyResolver.chromeScale(for: viewport).displayClamped(1, 1.5)
        let nameMaxLines = 1
        let nameHorizontalPadding: CGFloat = isLocal ? (16 * chrome).displayClamped(16, 24) : 12
        // 对齐安卓 pagingContentInset：多屏才为底部圆点/箭头让出垂直空间，
        // 圆点不再压住数字；单屏（含 3–9 人）不加任何预留。
        let pageInset: CGFloat = (pagedGrid?.page.pageCount ?? 1) > 1
            ? (isLocal ? 20 * chrome : 48)
            : 0
        let contentCellHeight = max(1, cellHeight - pageInset)
        // 分页时整屏共用一档字号：按完整名单里最长姓名/最宽分数派生，
        // 与当前屏装的是谁无关，翻页看不到字号跳动。
        let sizingText: (name: String, score: String)? = pagedGrid.map { _ in
            let longestName = players.map(\.name).max(by: { $0.count < $1.count }) ?? ""
            let widestScore = players.map { "\($0.score ?? 0)" }.max(by: { $0.count < $1.count }) ?? "0"
            return (name: longestName, score: widestScore)
        }
        let seatUnit: CGFloat = mahjong ? mahjongUnit(players, rows: layoutRows, cellHeight: cellHeight,
            deltas: roundDeltas) : 0
        func hasSeat(_ key: String, _ order: Int) -> Bool {
            guard case .integers(let indexes)? = state.sportState?[key] else { return false }
            return indexes.contains(order)
        }
        let placeholderMark = pagedGrid == nil ? "—" : ""
        let singleRow = rowCount == 1 && (3...4).contains(players.count) && viewport.width >= viewport.height &&
            ["multi_scoreboard", "nine_ball", "doudizhu", "uno"].contains(state.gameType)
        let nameScale = CGFloat(typographyPreference.nameMultiplier) / max(0.01, CGFloat(projectionBaseScale))
        let scoreScale = CGFloat(typographyPreference.scoreMultiplier)

        return ZStack {
            Color(hex: uniformBackground ?? "111827")
            VStack(spacing: gap) {
                ForEach(Array(layoutRows.enumerated()), id: \.offset) { rowIndex, row in
                    let columnCount = max(1, row.count)
                    let cellWidth = max(1, (viewport.width - outer * 2 - gap * CGFloat(columnCount - 1)) / CGFloat(columnCount))
                    HStack(spacing: gap) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, playerIndex in
                            Group {
                                if let index = playerIndex, players.indices.contains(index) {
                                    let player = players[index]
                                    let typography = resolvedTypography(
                                        player: player,
                                        cellSize: CGSize(width: cellWidth, height: contentCellHeight),
                                        chaseStatsBandHeight: chaseStatsBandHeight,
                                        sizingText: sizingText
                                    )
                                    let slot = LegacyExternalLayouts.colorSlot(index: index, state: state)
                                    let styleSlot = state.appearance.style?.panels.first(where: { $0.participantId == player.id })?.slotKey
                                        ?? (state.gameType == "doudizhu" ? ["side_left", "side_center", "side_right"][index % 3] : "player_\(index)")
                                    let panelHex = state.appearance.style?.panelColor(slot: styleSlot)
                                    let scoreHex = state.appearance.style?.renderColor("mainScore", slot: styleSlot)
                                    let nameHex = state.appearance.style?.renderColor("playerName", slot: styleSlot)
                                        ?? state.appearance.style?.renderColor("teamName", slot: styleSlot)
                                    Self.GridTile(
                                        name: player.name,
                                        score: player.score ?? 0,
                                        mahjongUnit: mahjong ? seatUnit : nil,
                                        hasWon: mahjong && hasSeat("mahjongHandWinnerIndexes", player.order),
                                        selfDraw: mahjong && hasSeat("mahjongHandSelfDrawIndexes", player.order),
                                        gameWins: unoWins.indices.contains(player.order) ? unoWins[player.order] : nil,
                                        roundDelta: roundDeltas.indices.contains(player.order) ? roundDeltas[player.order] : nil,
                                        chaseStats: state.displayChaseCounts(playerIndex: index),
                                        chaseStatsBandHeight: chaseStatsBandHeight,
                                        bottomContentInset: rowIndex == rowCount - 1 ? pageInset : 0,
                                        // 编号用完整名单的全局席位：末页仍显示 46–50 号。
                                        seatNumber: pagedGrid == nil ? nil : index + 1,
                                        reservesBreakerMark: gridChaseBreaker != nil,
                                        showsBreakerMark: gridChaseBreaker == index,
                                        fontCode: state.appearance.fontCode,
                                        nameMaxLines: nameMaxLines,
                                        nameHorizontalPadding: nameHorizontalPadding,
                                        singleRow: singleRow,
                                        nameFont: singleRow ? min(cellHeight * 0.078, cellWidth * 0.16) * nameScale : typography.nameFontSize,
                                        scoreFont: Self.tileScoreCeiling(singleRow: singleRow, cellHeight: cellHeight, scoreScale: scoreScale, typography: typography),
                                        panelColor: Color(hex: panelHex ?? player.color ?? slot.panel),
                                        textColor: Color(hex: scoreHex ?? "#FFFFFF"),
                                        nameColor: Color(hex: nameHex ?? "#FFFFFF"),
                                        isWinner: !mahjong && !manualEnd && winnerID != nil && winnerID == player.id
                                    )
                                } else {
                                    Self.GridTile(
                                        name: "",
                                        score: 0,
                                        chaseStats: [],
                                        chaseStatsBandHeight: chaseStatsBandHeight,
                                        bottomContentInset: rowIndex == rowCount - 1 ? pageInset : 0,
                                        fontCode: state.appearance.fontCode,
                                        nameMaxLines: nameMaxLines,
                                        nameHorizontalPadding: nameHorizontalPadding,
                                        nameFont: 24,
                                        scoreFont: 48,
                                        panelColor: Color(hex: uniformBackground ?? "1F2937"),
                                        textColor: gridForeground.opacity(0.6),
                                        placeholder: true,
                                        placeholderMark: placeholderMark,
                                        isWinner: false
                                    )
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay {
                                if uniformBackground != nil {
                                    Rectangle().strokeBorder(gridForeground.opacity(0.1), lineWidth: 0.5)
                                        .allowsHitTesting(false)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(outer)
            .padding(.top, headerHeight)

            if mahjong {
                let round = state.sportString("mahjongRoundLabel").flatMap { $0.isEmpty ? nil : $0 + " · " } ?? ""
                let handText = String(
                    format: NSLocalizedString("mahjong_hand_number_format", value: "第 %d 手", comment: ""),
                    max(1, roundNumber)
                )
                Text(round + handText)
                    .font(.system(size: seatUnit * 0.095, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, seatUnit * 0.082)
                    .padding(.vertical, seatUnit * 0.026)
                    .background(.black.opacity(0.46), in: Capsule())
                    .padding(.top, cellHeight * 0.024)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if roundNumber > 0 {
                Text(MultiRoundText.title(roundNumber))
                    .font(.headline).foregroundStyle(gridForeground)
                    .frame(height: headerHeight)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else if unoGame > 1 {
                let round = String(
                    format: NSLocalizedString("uno_series_round_format", value: "第 %d 局", comment: ""),
                    unoGame
                )
                let winsLabel = NSLocalizedString("card_series_wins", value: "胜局", comment: "")
                Text(unoFinished ? "\(round) · \(winsLabel)" : round)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(height: headerHeight)
                    .frame(maxHeight: .infinity, alignment: .top)
            }

            // 底部只有悬浮圆点：没有底栏、范围文字、数字页码或操作箭头；单屏隐藏。
            if let pagedGrid, pagedGrid.page.pageCount > 1 {
                MultiScoreDisplayPageIndicatorView(
                    page: pagedGrid.page,
                    scale: chrome,
                    foreground: uniformBackground == nil ? .white : gridForeground,
                    onPage: onPage
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 4 * chrome)
                .allowsHitTesting(onPage != nil)
            }

            if state.gameType == "uno", let target = state.sportInt("unoTargetScore"), target > 0 {
                unoTargetBadge(target: target)
            }
        }
    }

    static func tileScoreCeiling(
        singleRow: Bool,
        cellHeight: CGFloat,
        scoreScale: CGFloat,
        typography: ScoreboardTypographyResult
    ) -> CGFloat {
        singleRow ? cellHeight * 0.28 * scoreScale : typography.linkedScoreSize
    }

    /// 投屏端名称与次级文字按投影基线放大；主分维持原算法（对齐安卓/鸿蒙）。
    private var projectionBaseScale: Double {
        Double(DisplayTypographyResolver.projectionBaseFontScale(isLocalProjection: projection.isLocalProjection))
    }

    private var typographyPreference: ScoreboardTypographyPreference {
        let multipliers = state.appearance.fontSizeMultipliers ?? [:]
        let base = projectionBaseScale
        return ScoreboardTypographyPreference(
            font: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default,
            scoreMultiplier: multipliers["mainScore"] ?? 1,
            nameMultiplier: (multipliers["playerName"] ?? multipliers["teamName"] ?? 1) * base,
            secondaryMultiplier: (multipliers["setGameScore"] ?? multipliers["setScore"] ?? multipliers["gameScore"] ?? 1) * base
        )
    }

    private func resolvedTypography(
        player: ScoreboardDisplayPlayer,
        cellSize: CGSize,
        chaseStatsBandHeight: CGFloat,
        sizingText: (name: String, score: String)? = nil
    ) -> ScoreboardTypographyResult {
        let profile: ScoreboardTypographyProfile
        let horizontalPadding: CGFloat
        let reservedHeight: CGFloat
        let scoreBaseScale: CGFloat
        switch state.gameType {
        case "doudizhu":
            profile = .doudizhu
            horizontalPadding = 16
            reservedHeight = 32
            scoreBaseScale = 0.85
        case "nine_ball":
            profile = .nineBall
            let compact = cellSize.height < 300 || cellSize.width < 230
            horizontalPadding = compact ? 8 : 14
            reservedHeight = compact ? 48 : 58
            scoreBaseScale = 1
        case "uno":
            profile = .uno
            horizontalPadding = 12
            reservedHeight = 44
            scoreBaseScale = 1
        default:
            profile = .multi
            horizontalPadding = 12
            reservedHeight = 20
            scoreBaseScale = 1
        }
        let detail = state.gameType == "nine_ball"
            ? state.displayChaseCounts(playerIndex: player.order).map(String.init).joined(separator: " ")
            : ""
        return ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: profile,
                containerSize: cellSize,
                nameText: sizingText?.name ?? player.name,
                scoreText: sizingText?.score ?? "\(player.score ?? 0)",
                secondaryText: detail,
                preference: typographyPreference,
                horizontalPadding: horizontalPadding,
                reservedHeight: reservedHeight + chaseStatsBandHeight,
                scoreBaseScale: scoreBaseScale,
                isLargeScreen: min(viewport.width, viewport.height) >= 600
            )
        )
    }

    /// 多人计分分页：只有超过 9 人才切屏；本机投屏恒按 5 列 15 人（大屏），
    /// 接收端横屏 15 / 竖屏 9，用接收端自己的窗口方向而不是发送手机的 orientation。
    private static func pagedGrid(
        state: ScoreboardDisplayState,
        players: [ScoreboardDisplayPlayer],
        viewport: CGSize,
        projection: ScoreboardExternalProjection,
        cardStyle: Bool,
        anchorPlayer: Int
    ) -> MultiScoreDisplayGrid? {
        guard MultiScoreDisplayPaging.usesPaging(
            gameType: state.gameType,
            playerCount: players.count,
            cardStyle: cardStyle
        ) else { return nil }
        let landscape = projection.isLocalProjection || viewport.width >= viewport.height
        return MultiScoreDisplayPaging.grid(
            playerCount: players.count,
            landscape: landscape,
            anchorPlayer: anchorPlayer
        )
    }

    /// 分页网格的行优先席位（nil 为空位），行数固定，末页不会被拉大。
    private static func rows(of grid: MultiScoreDisplayGrid) -> [[Int?]] {
        stride(from: 0, to: grid.seats.count, by: grid.columns).map { start in
            Array(grid.seats[start ..< min(start + grid.columns, grid.seats.count)])
        }
    }

    private func unoTargetBadge(target: Int) -> some View {
        let text = String(
            format: NSLocalizedString("uno_target_badge", value: "目标 %d", comment: ""),
            target
        )
        let size = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .uno,
                containerSize: CGSize(width: min(viewport.width * 0.5, 320), height: max(80, viewport.height * 0.22)),
                nameText: "",
                scoreText: "",
                secondaryText: text,
                preference: typographyPreference,
                horizontalPadding: 20,
                isLargeScreen: min(viewport.width, viewport.height) >= 600
            )
        ).secondaryFontSize
        return VStack {
            Spacer()
            Text(text)
                .font(typographyPreference.font.swiftUIFont(size: max(13, size * 0.45), weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.DisplayGrid.statusInset)
                .padding(.vertical, Theme.sm)
                .background(Capsule().fill(Theme.DisplayGrid.statusBackground))
                .padding(.bottom, ScoreboardConstants.buttonPadding)
        }
        .allowsHitTesting(false)
    }

    private static func layoutRows(
        state: ScoreboardDisplayState,
        players: [ScoreboardDisplayPlayer],
        cardStyle: Bool,
        viewport: CGSize,
        projection: ScoreboardExternalProjection
    ) -> [[Int?]] {
        if cardStyle {
            return [Array(players.indices).map(Optional.some)]
        }
        if state.gameType == "multi_scoreboard" || state.gameType == "uno" {
            return ScoreboardPlayerGridLayout.multiRows(
                playerCount: players.count,
                // 手机横竖屏偏好不能改变电视端布局；投屏按实际宽高决定。
                usesWideLayout: projection.isLocalProjection
                    ? viewport.width >= viewport.height
                    : state.orientation == .landscape
            )
        }
        if state.gameType == "nine_ball" {
            return ScoreboardPlayerGridLayout.nineBallRows(
                playerCount: players.count,
                containerSize: viewport,
                forceWide: players.count == 2
                    ? (projection.isLocalProjection ? true : state.orientation == .landscape)
                    : nil
            ).map { $0.map(Optional.some) }
        }
        let columns = max(1, state.sportInt("multiGridColumns") ?? (players.count <= 4 ? 2 : 3))
        return stride(from: 0, to: players.count, by: columns).map { start in
            let end = min(start + columns, players.count)
            return Array(start..<end).map(Optional.some)
        }
    }

    private static func isSeamless(gameType: String?, count: Int) -> Bool {
        switch gameType {
        case "multi_scoreboard", "uno", "doudizhu": return true
        case "nine_ball": return count >= 3 && count <= 4
        default: return false
        }
    }

    /// Fit every seat to one common size before drawing any of the text.
    private func mahjongUnit(_ players: [ScoreboardDisplayPlayer], rows: [[Int?]], cellHeight: CGFloat,
                             deltas: [Int]) -> CGFloat {
        let width = viewport.width / CGFloat(max(1, rows.map(\.count).max() ?? 1))
        let base = min(width, cellHeight * 0.56)
        let multipliers = state.appearance.fontSizeMultipliers ?? [:]
        let custom = ScoreboardFont(displayCode: state.appearance.fontCode)?.postScriptName
        func fit(_ text: String, _ factor: CGFloat) -> CGFloat {
            let size = base * factor
            let font = custom.flatMap { UIFont(name: $0, size: size) }
                ?? UIFont.boldSystemFont(ofSize: size)
            let measured = (text as NSString).size(withAttributes: [.font: font]).width
            return width * 0.88 / max(measured, 1)
        }
        let preferences = ["mainScore", "playerName", "teamName", "setGameScore", "setScore"]
            .compactMap { multipliers[$0] }.min() ?? 1
        var ratio = min(1, CGFloat(preferences))
        for player in players {
            let delta = deltas.indices.contains(player.order) ? deltas[player.order] : 0
            ratio = min(ratio, fit(player.name, 0.155), fit(String(player.score ?? 0), 0.46),
                        fit(delta > 0 ? "+\(delta)" : String(delta), 0.16))
        }
        return base * max(0.01, ratio)
    }

    private struct GridTile: View {
        let name: String
        let score: Int
        var mahjongUnit: CGFloat? = nil
        var hasWon = false
        var selfDraw = false
        var gameWins: Int? = nil
        var roundDelta: Int? = nil
        var chaseStats: [Int] = []
        var chaseStatsBandHeight: CGFloat = 0
        /// 底栏圆点/箭头占位：只有分页且位于末行时非 0，让文本避让圆点。
        var bottomContentInset: CGFloat = 0
        /// 分页时的全局席位编号；nil 表示不分页（不显示编号）。
        var seatNumber: Int? = nil
        var reservesBreakerMark = false
        var showsBreakerMark = false
        var fontCode: String = ""
        var nameMaxLines: Int = 1
        var nameHorizontalPadding: CGFloat = 0
        var singleRow = false
        let nameFont: CGFloat
        let scoreFont: CGFloat
        let panelColor: Color
        let textColor: Color
        var nameColor: Color = .white
        var placeholder = false
        /// 占位符文案：分页末页的空位保持空白，3–9 人原布局仍显示「—」。
        var placeholderMark: String = "—"
        var isWinner = false

        var body: some View {
            ZStack {
                panelColor
                if isWinner {
                    RoundedRectangle(cornerRadius: 0).strokeBorder(Theme.DisplayGrid.winner, lineWidth: 3)
                }
                if placeholder {
                    if !placeholderMark.isEmpty {
                        Text(placeholderMark)
                            .font(.system(size: scoreFont * 0.7, weight: .bold))
                            .foregroundStyle(textColor)
                    }
                } else if let unit = mahjongUnit {
                    GeometryReader { proxy in
                        let w = proxy.size.width
                        let h = proxy.size.height
                        let delta = roundDelta ?? 0
                        ZStack {
                            Text(name)
                                .font(scoreDisplayFont(size: unit * 0.155))
                                .position(x: w * 0.5, y: h * 0.20)
                            Text(String(score))
                                .font(scoreDisplayFont(size: unit * 0.46))
                                .sharedScoreSize(unit * 0.46)
                                .foregroundStyle(textColor)
                                .position(x: w * 0.5, y: h * 0.50)
                            Text(delta > 0 ? "+\(delta)" : String(delta))
                                .font(scoreDisplayFont(size: unit * 0.16))
                                .foregroundStyle(textColor.opacity(0.92))
                                .position(x: w * 0.5, y: h * 0.80)
                            if hasWon {
                                let seal = unit * 0.195
                            Color.black.opacity(0.32)
                            Image(selfDraw ? "mahjong_self_draw_seal" : "mahjong_hu_seal")
                                .resizable().scaledToFit()
                                .frame(width: seal * (selfDraw ? 1.65 : 1), height: seal)
                                .accessibilityLabel(Text(NSLocalizedString(
                                    selfDraw ? "mahjong_seal_self_draw" : "mahjong_seal_hu",
                                    value: selfDraw ? "自摸" : "胡",
                                    comment: ""
                                )))
                                    .rotationEffect(.degrees(-9))
                                    .position(x: w * 0.78, y: h * 0.32)
                            }
                        }
                        .lineLimit(1)
                        .foregroundStyle(nameColor)
                    }
                } else if !chaseStats.isEmpty {
                    // 九球 3-4 人：姓名与主分作为一个整体，在追分条上方居中。
                    GeometryReader { proxy in
                        let availableHeight = max(1, proxy.size.height - chaseStatsBandHeight - bottomContentInset)
                        centeredParticipantContent(availableHeight: availableHeight)
                            .frame(maxWidth: .infinity)
                            .frame(height: availableHeight)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    DisplayChaseStatsStrip(
                        stats: chaseStats,
                        bandHeight: chaseStatsBandHeight,
                        fontCode: fontCode
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                } else {
                    GeometryReader { proxy in
                        let availableHeight = max(1, proxy.size.height - bottomContentInset)
                        centeredParticipantContent(availableHeight: availableHeight)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.bottom, bottomContentInset)
                    }
                }
                if let seatNumber {
                    Text("\(seatNumber)")
                        .font(scoreDisplayFont(size: max(10, nameFont * 0.34), weight: .semibold))
                        .foregroundStyle(nameColor.opacity(0.65))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(Theme.sm)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                if isWinner {
                    Text("★")
                        .font(.system(size: max(scoreFont * 0.28, 18), weight: .bold))
                        .foregroundStyle(Theme.DisplayGrid.winner)
                        .padding(Theme.sm)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .clipped()
        }

        private func centeredParticipantContent(availableHeight: CGFloat) -> some View {
            let requestedNameHeight = nameFont * 1.2 * CGFloat(nameMaxLines)
            let requestedGap = singleRow ? availableHeight * 0.059 : (nameFont * 0.28).displayClamped(8, 22)
            let requestedScoreHeight = scoreFont * 1.02
            let winsHeight = gameWins == nil && roundDelta == nil ? 0 : nameFont * 0.75 + requestedGap
            let requestedHeight = requestedNameHeight + requestedGap + requestedScoreHeight + winsHeight
            let contentScale = min(1, max(0.35, availableHeight / max(requestedHeight, 1)))
            let fittedName = max(12, nameFont * contentScale)
            let fittedScore = max(24, scoreFont * contentScale)

            return VStack(spacing: requestedGap * contentScale) {
                HStack(spacing: fittedName * 0.3) {
                    if reservesBreakerMark {
                        DisplayBreakerCueMark(visible: showsBreakerMark, height: fittedName * 1.05, color: nameColor)
                    }
                    Text(name)
                        .font(scoreDisplayFont(size: fittedName, weight: .bold))
                        .foregroundStyle(nameColor)
                        .lineLimit(nameMaxLines)
                        .minimumScaleFactor(0.5)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, max(8, nameHorizontalPadding))
                Text("\(score)")
                    .font(scoreDisplayFont(size: fittedScore))
                    .sharedScoreSize(fittedScore)
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .padding(.horizontal, Theme.sm)
                if let roundDelta {
                    Text(MultiRoundText.signed(roundDelta))
                        .font(scoreDisplayFont(size: max(12, fittedName * 0.65), weight: .semibold))
                        .foregroundStyle(nameColor)
                        .lineLimit(1).minimumScaleFactor(0.6)
                } else if let gameWins {
                    Text(String(
                        format: NSLocalizedString("card_series_wins_format", value: "%d 胜", comment: ""),
                        gameWins
                    ))
                    .font(scoreDisplayFont(size: max(12, fittedName * 0.6), weight: .medium))
                    .foregroundStyle(nameColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
            }
        }

        private func scoreDisplayFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
            guard !fontCode.isEmpty, let font = ScoreboardFont(displayCode: fontCode) else {
                return .system(size: size, weight: weight)
            }
            return font.swiftUIFont(size: size, weight: weight)
        }
    }
}

/// 多人计分分页指示器（对齐安卓 MultiScoreDisplayPageIndicator）：
/// 没有底栏、范围文字或数字页码；本机投屏只有悬浮圆点，跨设备接收端额外
/// 提供接收端自己的左右箭头翻页。单屏（pageCount == 1）整体隐藏。
private struct MultiScoreDisplayPageIndicatorView: View {
    let page: MultiScoreDisplayPage
    var scale: CGFloat = 1
    var foreground: Color = .white
    /// 翻页回调：参数是目标屏首位的全局锚点玩家下标（越界按钮已禁用）。
    var onPage: ((Int) -> Void)? = nil

    private var description: String {
        String(
            format: NSLocalizedString(
                "multi_score_display_page_description",
                value: "Display page %d of %d, players %d to %d",
                comment: ""
            ),
            page.page + 1,
            page.pageCount,
            page.start + 1,
            page.start + page.count
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            if onPage != nil {
                previousButton
            }
            HStack(spacing: 0) {
                ForEach(0..<page.pageCount, id: \.self) { index in
                    Circle()
                        .fill(foreground.opacity(index == page.page ? 1 : 0.45))
                        .frame(width: (index == page.page ? 7 : 4) * scale,
                               height: (index == page.page ? 7 : 4) * scale)
                        .frame(width: (onPage == nil ? 16 : 12) * scale)
                        .accessibilityIdentifier("multi_score_display_dot_\(index)")
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(description)
            if onPage != nil {
                nextButton
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("multi_score_display_pager")
    }

    /// 48pt 圆形热区；不可用（首页/末页）时淡显并禁用。
    private var previousButton: some View {
        Button {
            onPage?((page.page - 1) * page.capacity)
        } label: {
            pagerIcon(systemName: "chevron.left", enabled: page.page > 0)
        }
        .disabled(page.page <= 0)
        .accessibilityLabel(NSLocalizedString(
            "multi_score_display_previous",
            value: "Previous display page",
            comment: ""
        ))
        .accessibilityIdentifier("multi_score_display_previous")
    }

    private var nextButton: some View {
        Button {
            onPage?((page.page + 1) * page.capacity)
        } label: {
            pagerIcon(systemName: "chevron.right", enabled: page.page + 1 < page.pageCount)
        }
        .disabled(page.page + 1 >= page.pageCount)
        .accessibilityLabel(NSLocalizedString(
            "multi_score_display_next",
            value: "Next display page",
            comment: ""
        ))
        .accessibilityIdentifier("multi_score_display_next")
    }

    private func pagerIcon(systemName: String, enabled: Bool) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 20 * scale, weight: .semibold))
            .foregroundStyle(foreground.opacity(enabled ? 1 : 0.3))
            .frame(width: 48, height: 48)
            .contentShape(Circle())
    }
}

/// multiGrid 玩家解析与配色槽位（对齐安卓 buildGridPlayer 的槽位回退）。
private enum LegacyExternalLayouts {
    fileprivate static func resolvedPlayers(_ state: ScoreboardDisplayState) -> [ScoreboardDisplayPlayer] {
        if let players = state.players, !players.isEmpty { return players.sorted { $0.order < $1.order } }
        return state.teams.map {
            ScoreboardDisplayPlayer(id: $0.id, name: $0.name, score: $0.score, order: $0.order, color: $0.color)
        }
    }

    fileprivate static func colorSlot(index: Int, state: ScoreboardDisplayState) -> (panel: String, text: String) {
        switch index % 3 {
        case 0: (state.appearance.leftPanelHex, state.appearance.leftTextHex)
        case 1: (state.appearance.centerPanelHex, state.appearance.centerTextHex)
        default: (state.appearance.rightPanelHex, state.appearance.rightTextHex)
        }
    }
}
