import SwiftUI

// MARK: - doubles 渲染模型与视图（对齐安卓 DisplayDoublesCourtSurface + Rally/TennisDoublesScoreboardBody）

private struct DisplayDoublesSideRenderModel {
    var topName: String
    var bottomName: String
    var scoreText: String
    var setsText: String
    var gamesText: String
    var showSets: Bool
    var showGames: Bool
    var panelHex: String
    var textHex: String
    /// 主分文字色（逐元素，默认回滚 textHex）。
    var mainHex: String
    /// 盘/局分文字色（逐元素，默认回滚 textHex）。
    var setsHex: String? = nil
    var gamesHex: String? = nil
    var secondaryHex: String
}

struct DisplayDoublesRenderModel {
    fileprivate var left: DisplayDoublesSideRenderModel
    fileprivate var right: DisplayDoublesSideRenderModel
    var useTennisLayout: Bool
    var serverVisible: Bool
    var serverPointLeft: Bool
    var serverTopRow: Bool
    var serverHasRow: Bool
    var receiverVisible: Bool = false
    var receiverLeft: Bool = true
    var receiverTopRow: Bool = true
    var scoreFontSize: CGFloat
    var scoreLineHeight: CGFloat
    var nameFontSize: CGFloat
    var nameLineHeight: CGFloat
    var gamesFontSize: CGFloat
    var setsFontSize: CGFloat
    var arrowSize: CGFloat
    var nameMaxLines: Int
    var nameHorizontalPadding: CGFloat
    var nameCenterGutter: CGFloat
    var mainSecondarySpacing: CGFloat
    var isTablet: Bool

    // 姓名行和发球标记必须基于同一组纵向权重。
    fileprivate var nameRowWeight: CGFloat {
        useTennisLayout ? (isTablet ? 0.72 : 0.70) : (isTablet ? 0.72 : 1)
    }

    fileprivate var scoreSpacerWeight: CGFloat {
        useTennisLayout ? (isTablet ? 1.72 : 1.80) : (isTablet ? 1.56 : 1)
    }

    fileprivate var serveIndicatorOffsetFraction: CGFloat {
        return (nameRowWeight + scoreSpacerWeight) / (2 * (2 * nameRowWeight + scoreSpacerWeight))
    }
}

extension DisplayPanelProjection {
    // MARK: doubles 模型构建（对齐安卓 DisplaySurfaceAdapter.buildDoubles）

    func buildDoublesModel(viewport: CGSize) -> DisplayDoublesRenderModel {
        let gameType = state.gameType
        let tennisDoubles = tennisFamily
        let panelScale = DisplayPanelScale(viewport: viewport, projection: projection, gameType: gameType)
        let isTablet = panelScale.isTablet
        let chrome = panelScale.chrome
        let nameScale = projection.isLocalProjection
            ? DisplayTypographyResolver.doublesNameScale(for: viewport)
            : 1

        let tokens = DisplayTypographyResolver.doublesTokens(
            width: viewport.width,
            height: viewport.height,
            tennisDoubles: tennisDoubles
        )
        let multipliers = state.appearance.fontSizeMultipliers
        let scoreMultiplier = panelScale.multiplier(multipliers?["mainScore"])
        let nameMultiplier = panelScale.multiplier(multipliers?["playerName"] ?? multipliers?["teamName"])
        let secondaryMultiplier = panelScale.multiplier(multipliers?["setGameScore"] ?? multipliers?["setScore"])
        let projectedScoreFontSize = (tokens.score * scoreMultiplier).displayClamped(
            48,
            DisplayTypographyResolver.projectionCeiling(360, isLocalProjection: projection.isLocalProjection)
        )
        let projectedNameFontSize = (tokens.name * nameMultiplier * nameScale * panelScale.synchronizedName * panelScale.baseFont)
            .displayClamped(
                24,
                DisplayTypographyResolver.projectionCeiling(80, isLocalProjection: projection.isLocalProjection)
            )
        let projectedGamesFontSize = panelScale.secondarySize(tokens.games, multiplier: secondaryMultiplier)
        let projectedSetsFontSize = panelScale.secondarySize(tokens.sets, multiplier: secondaryMultiplier)

        let left = buildDoublesSide(isLeft: true)
        let right = buildDoublesSide(isLeft: false)
        let phoneTypography: (score: CGFloat, name: CGFloat, secondary: CGFloat)? = {
            guard !projection.isLocalProjection else { return nil }
            let preference = ScoreboardTypographyPreference(
                font: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default,
                scoreMultiplier: state.appearance.fontSizeMultipliers?["mainScore"] ?? 1,
                nameMultiplier: state.appearance.fontSizeMultipliers?["playerName"]
                    ?? state.appearance.fontSizeMultipliers?["teamName"] ?? 1,
                secondaryMultiplier: state.appearance.fontSizeMultipliers?["setGameScore"]
                    ?? state.appearance.fontSizeMultipliers?["setScore"] ?? 1
            )
            let halfSize = CGSize(width: viewport.width / 2, height: viewport.height)
            let longestName = [left.topName, left.bottomName, right.topName, right.bottomName]
                .max(by: { $0.count < $1.count }) ?? ""
            let name = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: tennisDoubles ? .tennis : .rally,
                    containerSize: halfSize,
                    nameText: longestName,
                    scoreText: "",
                    preference: preference,
                    horizontalPadding: 8,
                    isLargeScreen: isTablet
                )
            ).nameFontSize
            let scoreRegion = CGSize(
                width: halfSize.width,
                height: ScoreboardLayoutMetrics.doublesScoreRegionHeight(panelHeight: halfSize.height)
            )
            @MainActor
            func resolveScore(_ side: DisplayDoublesSideRenderModel) -> ScoreboardTypographyResult {
                ScoreboardTypographyResolver.resolve(
                    ScoreboardTypographyLayoutContext(
                        profile: tennisDoubles ? .tennis : .rally,
                        containerSize: scoreRegion,
                        nameText: "",
                        scoreText: side.scoreText,
                        secondaryText: side.setsText,
                        preference: preference,
                        horizontalPadding: 8,
                        secondaryIsInline: true,
                        referenceHeight: halfSize.height,
                        isLargeScreen: isTablet
                    )
                )
            }
            let leftScore = resolveScore(left)
            let rightScore = resolveScore(right)
            return (
                min(leftScore.scoreFontSize, rightScore.scoreFontSize),
                name,
                ScoreboardLayoutMetrics.doublesSecondaryScoreFontSize(
                    regularSize: min(leftScore.secondaryFontSize, rightScore.secondaryFontSize)
                )
            )
        }()
        let wide = viewport.width >= viewport.height && viewport.height > 0
        let scoreFontSize = wide ? viewport.height * 0.335 * scoreMultiplier : (phoneTypography?.score ?? projectedScoreFontSize)
        let nameFontSize = wide ? viewport.height * 0.083 * nameMultiplier : (phoneTypography?.name ?? projectedNameFontSize)
        let gamesFontSize = wide && tennisDoubles ? viewport.height * 0.132 * secondaryMultiplier : (phoneTypography?.secondary ?? projectedGamesFontSize)
        let setsFontSize = wide ? viewport.height * (tennisDoubles ? 0.114 : 0.145) * secondaryMultiplier : (phoneTypography?.secondary ?? projectedSetsFontSize)

        // 发球指示（对齐安卓 doublesServerPlayer + DoublesServeIndicator）。
        let server = state.projectedDoublesServer

        // 接发人标记（对齐鸿蒙 DisplayState.receiverSlotIndex + receiverIndicatorHidden）。
        let receiverTarget = RallyReceiverIndicator.screenTarget(from: state)

        return DisplayDoublesRenderModel(
            left: left,
            right: right,
            useTennisLayout: tennisDoubles,
            serverVisible: server != nil,
            serverPointLeft: server?.left ?? false,
            serverTopRow: server?.top ?? false,
            serverHasRow: server?.top != nil,
            receiverVisible: receiverTarget != nil,
            receiverLeft: receiverTarget?.isLeft ?? true,
            receiverTopRow: receiverTarget?.topRow ?? true,
            scoreFontSize: scoreFontSize,
            scoreLineHeight: max(scoreFontSize * 1.02, scoreFontSize),
            nameFontSize: nameFontSize,
            nameLineHeight: max(nameFontSize * 1.2, nameFontSize),
            gamesFontSize: gamesFontSize,
            setsFontSize: setsFontSize,
            arrowSize: DisplayServeIndicatorSizing.size(in: viewport),
            nameMaxLines: 1,
            nameHorizontalPadding: projection.isLocalProjection ? (16 * chrome).displayClamped(16, 24) : 8,
            nameCenterGutter: max(DisplayServeIndicatorSizing.size(in: viewport), projection.isLocalProjection ? (tokens.badge + 12 * chrome) / 2 : 8),
            mainSecondarySpacing: projection.isLocalProjection ? min(64 * chrome, 96) : 32,
            isTablet: isTablet
        )
    }

    private func buildDoublesSide(isLeft: Bool) -> DisplayDoublesSideRenderModel {
        let isLogicalTeam0 = state.displaysTeamZero(onLeft: isLeft)
        let teamID = isLogicalTeam0 ? "team_0" : "team_1"
        let team = state.teams.first(where: { $0.id == teamID })
        let players = state.players?.filter { $0.teamID == teamID }.sorted { $0.order < $1.order } ?? []
        let teamNameParts = (team?.name ?? "").components(separatedBy: CharacterSet(charactersIn: "/、&"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
        func name(for slot: String) -> String {
            if let player = players.first(where: { $0.isTopOnDisplay(isLeft: isLeft) == (slot == "top") }), !player.name.isEmpty {
                return player.name
            }
            if players.count >= 2 {
                return slot == "top" ? players[0].name : players[1].name
            }
            return slot == "top" ? (teamNameParts.first ?? "") : (teamNameParts.dropFirst().first ?? "")
        }

        let (showSets, showGames) = secondaryVisibility(for: team)

        let styleSlot = state.appearance.style?.slot(for: team?.id, fallback: isLeft ? "side_left" : "side_right") ?? (isLeft ? "side_left" : "side_right")
        let secondaryKey = "setGameScore"
        return DisplayDoublesSideRenderModel(
            topName: name(for: "top"),
            bottomName: name(for: "bottom"),
            scoreText: mainScore(isLeft: isLeft, isLogicalTeam0: isLogicalTeam0, team: team),
            setsText: "\(team?.sets ?? 0)",
            gamesText: "\(team?.games ?? 0)",
            showSets: showSets,
            showGames: showGames,
            panelHex: state.appearance.style?.panelColor(slot: styleSlot) ?? team?.color ?? (isLeft ? state.appearance.leftPanelHex : state.appearance.rightPanelHex),
            textHex: state.appearance.style?.renderColor("playerName", slot: styleSlot) ?? (isLeft ? state.appearance.leftTextHex : state.appearance.rightTextHex),
            mainHex: state.appearance.style?.renderColor("mainScore", slot: styleSlot) ?? (isLeft ? state.appearance.leftMainTextHex : state.appearance.rightMainTextHex),
            setsHex: state.appearance.style?.renderColor(secondaryKey, slot: styleSlot),
            gamesHex: state.appearance.style?.renderColor("setGameScore", slot: styleSlot),
            secondaryHex: state.appearance.style?.renderColor(secondaryKey, slot: styleSlot)
                ?? (isLeft ? state.appearance.leftSecondaryTextHex : state.appearance.rightSecondaryTextHex)
        )
    }
}

struct DisplayDoublesCourtSurface: View {
    let state: ScoreboardDisplayState
    let model: DisplayDoublesRenderModel
    let projection: ScoreboardExternalProjection
    @Environment(\.courtScoreInsets) private var courtInsets

    var body: some View {
        GeometryReader { proxy in
            let scoreGap: CGFloat = model.isTablet ? 18 : 12
            let nameRowWeight = model.nameRowWeight
            let scoreSpacerWeight = model.scoreSpacerWeight
            ZStack {
                // 背景双面板。
                HStack(spacing: 0) {
                    Color(hex: model.left.panelHex)
                    Color(hex: model.right.panelHex)
                }
                // 上下名称行 + 中部留白。
                VStack(spacing: 0) {
                    nameRow(
                        leftName: model.left.topName,
                        leftTextHex: model.left.textHex,
                        rightName: model.right.topName,
                        rightTextHex: model.right.textHex,
                        receiverOnLeft: model.receiverVisible && model.receiverLeft && model.receiverTopRow,
                        receiverOnRight: model.receiverVisible && !model.receiverLeft && model.receiverTopRow
                    )
                        .padding(.horizontal, Theme.sm)
                        .padding(.vertical, scoreGap)
                        .frame(height: proxy.size.height * nameRowWeight / (nameRowWeight * 2 + scoreSpacerWeight))
                    Color.clear
                        .frame(height: proxy.size.height * scoreSpacerWeight / (nameRowWeight * 2 + scoreSpacerWeight))
                    nameRow(
                        leftName: model.left.bottomName,
                        leftTextHex: model.left.textHex,
                        rightName: model.right.bottomName,
                        rightTextHex: model.right.textHex,
                        receiverOnLeft: model.receiverVisible && model.receiverLeft && !model.receiverTopRow,
                        receiverOnRight: model.receiverVisible && !model.receiverLeft && !model.receiverTopRow
                    )
                        .padding(.horizontal, Theme.sm)
                        .padding(.vertical, scoreGap)
                        .frame(height: proxy.size.height * nameRowWeight / (nameRowWeight * 2 + scoreSpacerWeight))
                }
                // 中部比分浮层（60% 高度）。
                HStack(spacing: 0) {
                    scoreCluster(side: model.left, isLeft: true)
                    scoreCluster(side: model.right, isLeft: false)
                }
                .frame(height: proxy.size.height * 0.60)
                .frame(maxWidth: .infinity)
                // 发球指示三角。
                serverIndicator(proxy: proxy)
            }
        }
    }

    private func nameRow(
        leftName: String,
        leftTextHex: String,
        rightName: String,
        rightTextHex: String,
        receiverOnLeft: Bool,
        receiverOnRight: Bool
    ) -> some View {
        HStack(spacing: 0) {
            doublesPlayerName(leftName, textHex: leftTextHex, slot: .sideLeft, showsReceiver: receiverOnLeft)
                .padding(.trailing, model.nameCenterGutter)
            doublesPlayerName(rightName, textHex: rightTextHex, slot: .sideRight, showsReceiver: receiverOnRight)
                .padding(.leading, model.nameCenterGutter)
        }
    }

    private var receiverMarkerColor: Color {
        Color(hex: RallyReceiverIndicator.colorHex(
            serverIndicatorStyle: state.appearance.style?.serverIndicatorStyle,
            serverIndicatorColorHex: ScoreboardDisplayStyle.renderHex(state.appearance.style?.serverIndicatorColor ?? "#30D158")
        ))
    }

    private func doublesPlayerName(_ name: String, textHex: String, slot: ScoreboardStyleSlotKeyV2, showsReceiver: Bool) -> some View {
        // 对齐鸿蒙 DoublesCourtScoreboardView.buildPlayerNameCell：接发拍叠在整格姓名单元
        // 靠中线一侧的上角，向下偏移一个姓名行高；不是贴在姓名 Text 自身边框上。
        ZStack(alignment: slot == .sideLeft ? Alignment.topTrailing : Alignment.topLeading) {
            Text(name)
                .font(ScoreboardNameFont.font(code: state.appearance.style?.nameFontCode, inherited: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default, size: model.nameFontSize))
                .foregroundStyle(Color(hex: textHex))
                .styleElementSelectable(.playerName, slotKey: slot)
                .lineLimit(model.nameMaxLines)
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            if showsReceiver {
                ReceiverPaddleIndicator(size: max(14, (model.nameFontSize * 0.62).rounded()), color: receiverMarkerColor)
                    .offset(x: slot == .sideLeft ? -6 : 6, y: model.nameFontSize)
                    .accessibilityIdentifier("external_display_receiver_marker_\(slot == .sideLeft ? "left" : "right")")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 比分簇（对齐安卓 DoublesRallyScoreCluster / DoublesTennisScoreCluster）。
    @ViewBuilder
    private func scoreCluster(side: DisplayDoublesSideRenderModel, isLeft: Bool) -> some View {
        Group {
            if model.useTennisLayout {
                GeometryReader { proxy in
                    tennisCluster(side: side, isLeft: isLeft, availableWidth: proxy.size.width)
                        .frame(maxHeight: .infinity)
                }
            } else {
                GeometryReader { proxy in
                    let hasCards = ["pingpong_doubles", "badminton_doubles"].contains(state.gameType)
                    rallyCluster(side: side, isLeft: isLeft,
                                 availableWidth: hasCards ? courtInsets.available(proxy.size.width) : proxy.size.width)
                        .courtScore(left: isLeft, enabled: hasCards, insets: courtInsets)
                        .frame(maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Theme.sm)
    }

    private func rallyCluster(side: DisplayDoublesSideRenderModel, isLeft: Bool, availableWidth: CGFloat) -> some View {
        let main = Text(side.scoreText)
            .font(scoreFont(size: model.scoreFontSize))
            .sharedScoreSize(model.scoreFontSize)
            .foregroundStyle(Color(hex: side.mainHex))
            .styleElementSelectable(.mainScore, slotKey: isLeft ? .sideLeft : .sideRight)
            .lineLimit(1)
            .frame(width: side.showSets ? availableWidth * 0.65 : availableWidth)
        let sets = Text(side.showSets ? side.setsText : "")
            .font(scoreFont(size: min(model.setsFontSize, availableWidth * 0.23)))
            .foregroundStyle(Color(hex: side.secondaryHex).opacity(side.setsHex == nil ? DisplayScoreInk.secondaryOpacity : 1))
            .styleElementSelectable(.setGameScore, slotKey: isLeft ? .sideLeft : .sideRight)
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .frame(width: availableWidth * 0.27)
        return Group {
            if side.showSets {
                HStack(spacing: min(model.mainSecondarySpacing, availableWidth * 0.06)) {
                    if isLeft { main } else { sets }
                    if isLeft { sets } else { main }
                }
            } else {
                main
            }
        }
    }

    private func tennisCluster(side: DisplayDoublesSideRenderModel, isLeft: Bool, availableWidth: CGFloat) -> some View {
        let centerGap = availableWidth * 0.08
        let innerGroupWidth = availableWidth * 0.24
        let verticalGap = model.gamesFontSize * 0.26
        let boxSize = min(innerGroupWidth, model.setsFontSize * 1.55)
        let stats = VStack(spacing: verticalGap) {
            Text(side.gamesText)
                .font(scoreFont(size: model.gamesFontSize))
                .foregroundStyle(Color(hex: side.gamesHex ?? side.secondaryHex).opacity(side.gamesHex == nil ? DisplayScoreInk.secondaryOpacity : 1))
                .lineLimit(1)
                .minimumScaleFactor(0.3)
            if side.showSets {
                Text(side.setsText)
                    .font(scoreFont(size: model.setsFontSize))
                    .foregroundStyle(Color(hex: side.setsHex ?? side.secondaryHex).opacity(side.setsHex == nil ? DisplayScoreInk.secondaryOpacity : 1))
                    .styleElementSelectable(.setScore, slotKey: isLeft ? .sideLeft : .sideRight)
                    .lineLimit(1)
                .minimumScaleFactor(0.3)
                    .frame(width: boxSize, height: boxSize)
                    .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: model.isTablet ? 14 : 10))
            }
        }
        .frame(width: innerGroupWidth)
        let main = Text(side.scoreText)
            .font(scoreFont(size: model.scoreFontSize))
            .sharedScoreSize(model.scoreFontSize)
            .foregroundStyle(Color(hex: side.mainHex))
            .styleElementSelectable(.mainScore, slotKey: isLeft ? .sideLeft : .sideRight)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
        return HStack(spacing: 0) {
            if isLeft {
                main
                Spacer(minLength: min(model.mainSecondarySpacing, availableWidth * 0.04))
                stats
                Spacer(minLength: centerGap)
            } else {
                Spacer(minLength: centerGap)
                stats
                Spacer(minLength: min(model.mainSecondarySpacing, availableWidth * 0.04))
                main
            }
        }
    }

    private func serverIndicator(proxy: GeometryProxy) -> some View {
        let triangleSize = model.arrowSize
        let xOffset: CGFloat = model.serverPointLeft ? -triangleSize / 2 : triangleSize / 2
        let yOffset = model.serverHasRow ? proxy.size.height * model.serveIndicatorOffsetFraction * (model.serverTopRow ? -1 : 1) : 0
        return Group {
            if model.serverVisible {
                DisplayServeIndicator(pointLeft: model.serverPointLeft, state: state)
                    .frame(width: triangleSize, height: triangleSize)
                    .offset(x: xOffset, y: yOffset)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scoreFont(size: CGFloat) -> Font {
        (ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default)
            .swiftUIFont(size: size, weight: .bold)
    }
}
