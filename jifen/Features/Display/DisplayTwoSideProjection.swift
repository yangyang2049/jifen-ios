import ScoreCore
import SwiftUI

nonisolated enum ScoreboardExternalSecondaryRowPolicy {
    static func shouldShow(
        secondaryText: String,
        gameType: String,
        eightBallHandicapRacks: Int,
        eightBallHandicapBeneficiary: String?,
        eightBallBallHandicapMethod: String? = nil
    ) -> Bool {
        if !secondaryText.isEmpty { return true }
        guard gameType == "eight_ball" else { return false }
        let hasRackHandicap = eightBallHandicapRacks > 0
            && ["team1", "team2", "team_0", "team_1"].contains(eightBallHandicapBeneficiary ?? "")
        let hasBallHandicap = !(eightBallBallHandicapMethod ?? "").isEmpty
        return hasRackHandicap || hasBallHandicap
    }
}

private let displayCenteredNameTypes: Set<String> = ["three_basketball", "boxing", "guandan", "shengji"]

// MARK: - two_side 渲染模型（对齐安卓 DisplayTwoSideModel 构建逻辑）

enum DisplayTwoSideStatMode {
    case tennis
    case label
    case largeSets
    case none
}

struct DisplayTwoSideSideModel {
    var name: String
    var scoreText: String
    var secondaryText: String
    var setsText: String
    var gamesText: String
    var showSecondary: Bool
    var showSets: Bool
    var showGames: Bool
    var panelHex: String
    var textHex: String
    /// 主分文字色（逐元素，默认回滚 textHex）。
    var mainHex: String
    /// 盘/局分文字色（逐元素，默认回滚 textHex）。
    var secondaryHex: String
    /// 九球追分统计（对齐安卓 buildSurfaceSide.chaseStats，空 = 不渲染追分带）。
    var chaseStats: [Int]
    /// v2 追分为每个面板预留姓名左侧球杆图标位，切换开球人不移动姓名。
    var reservesBreakerMark = false
    var showsBreakerMark = false
    var setsHex: String? = nil
    var gamesHex: String? = nil
}

struct DisplayTwoSideRenderModel {
    var left: DisplayTwoSideSideModel
    var right: DisplayTwoSideSideModel
    var statMode: DisplayTwoSideStatMode
    var scoreFontSize: CGFloat
    var nameFontSize: CGFloat
    var setsFontSize: CGFloat
    var gamesFontSize: CGFloat
    var tennisSetsFontSize: CGFloat
    var labelStatFontSize: CGFloat
    var nameScoreGap: CGFloat
    var mainScoreSecondaryGap: CGFloat
    var panelTopPadding: CGFloat
    var panelEdgeInset: CGFloat
    var nameMaxLines: Int
    var nameHorizontalPadding: CGFloat
    var tennisContentGap: CGFloat
    var tennisMainScoreWidth: CGFloat
    var tennisSetScoreBoxSize: CGFloat
    var serverShowLeft: Bool
    var serverShowRight: Bool
    var arrowSize: CGFloat
    // 顶部浮层（对齐安卓 SportInfoBadge / BasketballFoulStrip / 标题带）。
    var snookerRoster: SnookerDisplayRoster?
    var rosterHeight: CGFloat
    var titleBandHeight: CGFloat
    var contentTopInset: CGFloat
    /// 底部浮层预留（对齐安卓 contentBottomInset：本机投屏时面板整体上移，避免角分压在篮球时钟/追分带上）。
    var contentBottomInset: CGFloat
    var overlaySecondaryFontSize: CGFloat
    var overlayChromeScale: CGFloat
    var floatingEdgeInset: CGFloat
    var sportInfoTopInset: CGFloat
    var bottomSportInfoMaxWidth: CGFloat?
    var sportInfoText: String
    var sportInfoSegments: DisplaySportInfoSegments?
    var sportInfoTargetRacks: Int?
    var basketballFoulVisible: Bool
    var basketballFoulLeftText: String
    var basketballFoulRightText: String
    var basketballFoulLabelSize: CGFloat
    var basketballFoulCountSize: CGFloat
    var basketballFoulTopInset: CGFloat
    var basketballClockVisible: Bool
    /// 篮球时钟条时间字号倍率（对齐安卓 surface.twoSide.secondaryScoreScale）。
    var basketballClockScoreScale: CGFloat
    /// 九球追分带高度（对齐安卓 chaseStatsBandHeight：54 * 本机投屏 UI 缩放，54~92）。
    var chaseStatsBandHeight: CGFloat
    var chaseTable: DisplayChaseTable? = nil
}

struct DisplayChaseTable {
    let balls: [Int]
    let owners: [Int]
    let diameter: CGFloat
    var height: CGFloat { diameter + 16 }

    init?(state: ScoreboardDisplayState, projection: ScoreboardExternalProjection, viewport: CGSize) {
        guard projection.isLocalProjection, state.gameType == "nine_ball",
              case .integers(let values)? = state.sportState?["chaseTableBalls"],
              let rack = NineBallShotTable.start(values.count),
              values.allSatisfy({ (-9...9).contains($0) }), values.map({ abs($0) }) == rack.numbers else { return nil }
        balls = values
        if case .integers(let seats)? = state.sportState?["chaseTableOwners"] { owners = seats }
        else { owners = [] }
        diameter = max(12, min(56, (viewport.width - 24) / CGFloat(values.count) - 8, viewport.height * 0.11))
    }

    func owner(of value: Int) -> Int? {
        guard (-9 ... -1).contains(value), owners.indices.contains(-value - 1) else { return nil }
        let seat = owners[-value - 1]
        return seat == 0 || seat == 1 ? seat : nil
    }
}

/// 顶部信息条三段式（对齐安卓 DisplaySportInfoSegmentsModel，斯诺克局数用）。
struct DisplaySportInfoSegments {
    var leading: String
    var center: String
    var trailing: String
}

extension DisplayPanelProjection {
    func twoSideModel(for template: ScoreboardExternalTemplate, viewport: CGSize) -> DisplayTwoSideRenderModel? {
        switch template {
        case .twoSide, .cardTwoTeam, .cardTwoSeat, .trainingCounter, .teamCourt:
            buildTwoSideModel(viewport: viewport)
        default:
            // 投篮训练自带分区版式；旧接收端把未知 layoutKind 降级成 two_side，
            // 那时才会走 buildTwoSideModel 里的分项文案。
            nil
        }
    }

    // MARK: two_side 模型构建（对齐安卓 DisplaySurfaceAdapter.buildTwoSide）

    private func buildTwoSideModel(viewport: CGSize) -> DisplayTwoSideRenderModel {
        let gameType = state.gameType
        let isTennisFamily = tennisFamily
        let isSnooker = gameType == "snooker"
        let roster = SnookerDisplayRoster(state)
        let panelScale = DisplayPanelScale(viewport: viewport, projection: projection, gameType: gameType)
        let chrome = panelScale.chrome
        let secondaryScale = panelScale.secondary
        let isTablet = panelScale.isTablet
        let isPhone = !isTablet

        let left = buildTwoSideSide(isLeft: true, gameType: gameType)
        let right = buildTwoSideSide(isLeft: false, gameType: gameType)
        let sides = [left, right]

        let statMode: DisplayTwoSideStatMode = {
            if isTennisFamily { return .tennis }
            if gameType == "guandan" || gameType == "shengji" { return .label }
            if left.showSets || right.showSets { return .largeSets }
            return .none
        }()

        let tokens = DisplayTypographyResolver.twoSideTokens(
            width: viewport.width,
            height: viewport.height,
            isPhone: isPhone
        )

        // 字号倍率：投屏与同步显示端同样应用；投屏端另有基线放大与上限放宽。
        let multipliers = state.appearance.fontSizeMultipliers
        let mainMultiplier = panelScale.multiplier(multipliers?["mainScore"])
        let nameMultiplier = panelScale.multiplier(multipliers?["teamName"] ?? multipliers?["playerName"])
        let secondaryMultiplier = panelScale.multiplier(multipliers?["setScore"] ?? multipliers?["gameScore"] ?? multipliers?["setGameScore"])

        let projectedScoreFontSize: CGFloat = {
            let ceiling: (CGFloat) -> CGFloat = { maximum in
                DisplayTypographyResolver.projectionCeiling(
                    maximum, isLocalProjection: projection.isLocalProjection
                )
            }
            switch statMode {
            case .tennis: return (tokens.score * 0.78 * mainMultiplier).displayClamped(56, ceiling(320))
            case .label: return (tokens.score * mainMultiplier).displayClamped(56, ceiling(480))
            default: return (tokens.score * mainMultiplier).displayClamped(48, ceiling(480))
            }
        }()
        let tennisNameScale: CGFloat = statMode == .tennis ? 1.16 : 1
        let centered = displayCenteredNameTypes.contains(gameType)
        let projectedNameFontSize: CGFloat = {
            let base = centered
                ? tokens.name * 1.08
                : tokens.name
            let projectionNameScale = projection.isLocalProjection
                ? DisplayTypographyResolver.singlesNameScale(for: viewport)
                : 1
            return (
                base * tennisNameScale * nameMultiplier * chrome * panelScale.synchronizedName * projectionNameScale * panelScale.baseFont
            ).displayClamped(18, DisplayTypographyResolver.projectionCeiling(96, isLocalProjection: projection.isLocalProjection))
        }()
        let projectedSetsFontSize = panelScale.secondarySize(tokens.sets, multiplier: secondaryMultiplier)
        let gamesMultiplier = panelScale.multiplier(multipliers?["gameScore"] ?? Double(secondaryMultiplier))
        let projectedGamesFontSize = panelScale.secondarySize(tokens.games, multiplier: gamesMultiplier)
        let projectedTennisSetsFontSize = panelScale.secondarySize(tokens.tennisSets, multiplier: secondaryMultiplier)
        let projectedLabelStatFontSize = (tokens.labelStat * secondaryScale * panelScale.baseFont).displayClamped(
            14,
            DisplayTypographyResolver.projectionCeiling(96, isLocalProjection: projection.isLocalProjection)
        )

        // The synchronized receiver is a button-free copy of the phone
        // scoreboard. Use the same measured typography resolver and profiles;
        // basketball keeps its dedicated receiver presentation by design.
        let usesPhoneTypography = !projection.isLocalProjection
            && gameType != "basketball"
            && gameType != "three_basketball"
        let phoneSecondaryMultiplier = panelScale.multiplier(
            multipliers?["setGameScore"] ?? multipliers?["setScore"] ?? multipliers?["gameScore"]
        )
        let phoneTypography: ScoreboardTypographyResult? = {
            guard usesPhoneTypography else { return nil }
            let profile: ScoreboardTypographyProfile
            if isTennisFamily {
                profile = .tennis
            } else if needsSets {
                profile = .rally
            } else if ["eight_ball", "nine_ball", "snooker", "guandan", "shengji"].contains(gameType) {
                profile = .twoSide
            } else {
                profile = .standard
            }
            let preference = ScoreboardTypographyPreference(
                font: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default,
                scoreMultiplier: state.appearance.fontSizeMultipliers?["mainScore"] ?? 1,
                nameMultiplier: state.appearance.fontSizeMultipliers?["teamName"]
                    ?? state.appearance.fontSizeMultipliers?["playerName"] ?? 1,
                secondaryMultiplier: Double(phoneSecondaryMultiplier)
            )
            let panelSize = CGSize(width: viewport.width / 2, height: viewport.height)
            @MainActor
            func resolve(_ side: DisplayTwoSideSideModel) -> ScoreboardTypographyResult {
                let secondary = [side.secondaryText, side.gamesText, side.setsText]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                return ScoreboardTypographyResolver.resolve(
                    ScoreboardTypographyLayoutContext(
                        profile: profile,
                        containerSize: panelSize,
                        nameText: side.name,
                        scoreText: side.scoreText,
                        secondaryText: secondary,
                        preference: preference,
                        horizontalPadding: 20,
                        secondaryIsInline: isTennisFamily,
                        isLargeScreen: isTablet
                    )
                )
            }
            let leftTypography = resolve(left)
            let rightTypography = resolve(right)
            return ScoreboardTypographyResult(
                nameFontSize: min(leftTypography.nameFontSize, rightTypography.nameFontSize),
                scoreFontSize: min(leftTypography.scoreFontSize, rightTypography.scoreFontSize),
                secondaryFontSize: min(leftTypography.secondaryFontSize, rightTypography.secondaryFontSize),
                nameToScoreSpacing: min(leftTypography.nameToScoreSpacing, rightTypography.nameToScoreSpacing),
                mainToSecondarySpacing: min(leftTypography.mainToSecondarySpacing, rightTypography.mainToSecondarySpacing)
            )
        }()
        let baseScoreFontSize = (phoneTypography?.scoreFontSize ?? projectedScoreFontSize) * (isSnooker ? 1.45 : 1)
        let baseNameFontSize = phoneTypography?.nameFontSize ?? projectedNameFontSize
        let baseSetsFontSize = phoneTypography.map { $0.secondaryFontSize * secondaryMultiplier / phoneSecondaryMultiplier } ?? projectedSetsFontSize
        let baseGamesFontSize = phoneTypography.map { $0.secondaryFontSize * gamesMultiplier / phoneSecondaryMultiplier } ?? projectedGamesFontSize
        let baseTennisSetsFontSize = phoneTypography.map { $0.secondaryFontSize * secondaryMultiplier / phoneSecondaryMultiplier } ?? projectedTennisSetsFontSize
        let baseLabelStatFontSize = phoneTypography?.secondaryFontSize ?? projectedLabelStatFontSize

        // 顶部标题带（对齐安卓 titleBandHeight：仅斯诺克且真实比赛抬头非空时预留，
        // 其余项目名一律不渲染、不预留）。
        let matchTitle = (state.matchTitle ?? "").trimmingCharacters(in: .whitespaces)
        let hasMatchTitle = !matchTitle.isEmpty
        let chromeAll = DisplayTypographyResolver.chromeScale(for: viewport)
        let titleIsLarge = isTablet || chromeAll > 1
        let titleBandHeight: CGFloat = {
            guard isSnooker, hasMatchTitle else { return 0 }
            if projection.isLocalProjection {
                return (titleIsLarge ? 64 : 52) * chromeAll
            }
            return (titleIsLarge ? 64 : 56) * chromeAll
        }()
        let baseNameScoreGap: CGFloat = isSnooker ? 0 :
            (phoneTypography?.nameToScoreSpacing ?? (baseScoreFontSize * 0.24).displayClamped(24, 60))
        let baseMainScoreSecondaryGap: CGFloat = isSnooker ? 0 : 8

        // 垂直预算（对齐安卓 availableHeight/verticalScale）。
        let matchTimeScale = projection.isLocalProjection
            ? (min(viewport.width, viewport.height) / 360).displayClamped(1.5, 2)
            : chrome
        let chromeGap = 8 * chrome

        let matchClockTopInset: CGFloat = projection.isLocalProjection
            ? titleBandHeight + 12 * chrome + 12 * (chrome - 1)
            : titleBandHeight + 12 * chromeAll
        let rosterHeight: CGFloat = roster == nil ? 0 : (hasMatchTitle ? 38 : 46) * chromeAll
        var nextTopInset = titleBandHeight + rosterHeight
        if state.clock?.visible == true && !state.isFootballDisplay {
            nextTopInset = matchClockTopInset + 40 * matchTimeScale + chromeGap
        }

        // 顶部信息条（对齐安卓 SportInfoBadge：篮球节次/拳击回合/斯诺克局数/黑八目标）。
        // 对齐安卓 hasRealtimeBasketballClock：篮球实时时钟存在时，节次改由底部 BasketballClockPill 承载。
        var sportInfo = buildSportInfoBadge(gameType: gameType)
        if hasRealtimeBasketballClock {
            sportInfo.text = ""
        }
        let overlayFontSize = isSnooker
            ? max(18 * chrome.displayClamped(1, 1.5), tokens.meta * secondaryScale)
            : tokens.meta * secondaryScale
        // 射箭进度浮在两侧局分之间，队员名单仍使用完整的顶部空间。
        let bottomSportInfoMaxWidth: CGFloat? = gameType == "archery_dual" && !sportInfo.text.isEmpty
            ? viewport.width * 0.36 : nil
        let hasSportInfo = (!sportInfo.text.isEmpty || sportInfo.segments != nil || sportInfo.targetRacks != nil)
            && !isSnooker && bottomSportInfoMaxWidth == nil
        let sportInfoTopInset = hasSportInfo ? max(nextTopInset, titleBandHeight + 12 * chrome) : 0
        if hasSportInfo && gameType != "nine_ball" {
            let sportInfoHeight = max(tokens.meta * secondaryScale * 1.2, 18 * chrome) + 14 * chrome
            nextTopInset = sportInfoTopInset + sportInfoHeight + chromeGap
        }

        // 篮球犯规条（对齐安卓 BasketballFoulStrip）。
        let foulStrip = buildBasketballFoulStrip(gameType: gameType, chrome: chrome, secondaryScale: secondaryScale, tokens: tokens)
        let floatingEdgeInset = 16 * chrome + 12 * (chrome - 1)
        let basketballFoulTopInset = foulStrip.visible ? max(nextTopInset, floatingEdgeInset) : 0
        if foulStrip.visible {
            let foulHeight = max(foulStrip.labelSize, foulStrip.countSize) * 1.2 + 16 * chrome
            nextTopInset = basketballFoulTopInset + foulHeight + chromeGap
        }

        // 斯诺克局分条浮在两侧名称之间，只有比赛抬头占用顶部高度。
        let modelBasketballFoulTopInset = basketballFoulTopInset
        // 篮球的犯规和暂停都在中线，左右各自可用更多高度，避免两层浮条挤小比分。
        let basketball = hasRealtimeBasketballClock && viewport.width >= viewport.height
        let contentTopInset = basketball ? viewport.height * 0.18 : nextTopInset

        // 投屏与只读访客页都要为底部统计预留高度（contentBottomInset =
        // max(九球追分带与本机球列, 篮球时钟条预留)）。
        let chaseStatsBandHeight = gameType == "nine_ball" && sides.contains(where: { !$0.chaseStats.isEmpty })
            ? DisplayChaseStatsStrip.height(viewport: viewport, projection: projection)
            : 0
        let basketballClockReserve: CGFloat = {
            guard hasRealtimeBasketballClock else { return 0 }
            let c = chrome.displayClamped(1, 1.5)
            let s = secondaryScale.displayClamped(1, 2)
            let clockRow = 21 * s * 1.2 + 20 * c
            let pauseRow = 42 * c
            let edge = 16 * c + 12 * (c - 1)
            return clockRow + pauseRow + edge + 8 * c
        }()
        let chaseTable = DisplayChaseTable(state: state, projection: projection, viewport: viewport)
        let chaseReserve = chaseStatsBandHeight + (chaseTable?.height ?? 0)
        let contentBottomInset = basketball ? viewport.height * 0.29 : max(chaseReserve, basketballClockReserve)

        let availableHeight = max(
            viewport.height - contentTopInset - contentBottomInset - 16 * chrome,
            1
        )
        let baseScoreLineHeight = baseScoreFontSize * (isSnooker ? 0.94 : 1.02)
        let baseNameLineHeight = roster == nil ? baseNameFontSize * 1.2 : 0
        let anyShowSecondary = sides.contains { $0.showSecondary }
        let baseSecondaryHeight: CGFloat = {
            if isSnooker && anyShowSecondary {
                let baseCap: CGFloat = baseScoreFontSize >= 220 ? 48 : 42
                let enlarged = min(baseLabelStatFontSize * 1.32, baseCap * secondaryScale.displayClamped(1, 2))
                return max(enlarged, baseSetsFontSize) * 1.08 + baseMainScoreSecondaryGap
            }
            return anyShowSecondary ? baseLabelStatFontSize * 1.12 : 0
        }()
        let anyShowStats = sides.contains { $0.showSets || $0.showGames }
        let baseSetHeight: CGFloat = anyShowStats
            ? baseSetsFontSize * 1.1 + (baseSetsFontSize * 0.24).displayClamped(8, 20)
            : 0
        let baseVerticalContentHeight: CGFloat = {
            if statMode == .tennis {
                let statsHeight: CGFloat = {
                    guard sides.contains(where: { $0.showGames || $0.showSets }) else { return 0 }
                    let setPart: CGFloat = sides.contains { $0.showSets }
                        ? (baseGamesFontSize * 0.28).displayClamped(8, 18)
                            + DisplayTypographyResolver.tennisSetScoreBoxSize(fontSize: baseTennisSetsFontSize)
                        : 0
                    return baseGamesFontSize * 1.1 + setPart
                }()
                return baseNameLineHeight + tokens.panelTopPadding + max(baseScoreLineHeight, statsHeight) + 16 * chrome
            }
            return baseNameLineHeight + baseNameScoreGap + baseScoreLineHeight + baseSecondaryHeight + baseSetHeight
        }()
        let verticalScale = baseVerticalContentHeight > availableHeight
            ? (availableHeight / baseVerticalContentHeight).displayClamped(0.25, 1)
            : 1

        // 网球横向预算（对齐安卓 resolveTennisProjectionContentScale）。
        let baseTennisGap = min(32 * chrome, viewport.width * 0.025)
        let horizontalScale: CGFloat = {
            guard statMode == .tennis else { return 1 }
            let availableWidth = max(viewport.width / 2 - 24 - min(tokens.panelEdgeInset, viewport.width * 0.02), 1)
            return resolveTennisContentScale(
                availableWidth: availableWidth,
                scoreFontSize: baseScoreFontSize,
                gamesFontSize: baseGamesFontSize,
                setsFontSize: baseTennisSetsFontSize,
                showGames: sides.contains { $0.showGames },
                showSets: sides.contains { $0.showSets },
                baseGap: baseTennisGap
            )
        }()
        let contentScale = min(verticalScale, horizontalScale)

        // Center the floating frame strip on the name row, without reserving another row.
        let modelSportInfoTopInset: CGFloat
        if roster != nil {
            modelSportInfoTopInset = contentTopInset + 6 * chromeAll
        } else if (isSnooker && sportInfo.segments != nil) || (gameType == "nine_ball" && hasSportInfo) {
            // Nine-ball uses a natural Text line, unlike snooker's fixed score frame.
            let scoreLine = gameType == "nine_ball" ? baseScoreFontSize * 1.2 : baseScoreLineHeight
            let belowName = (baseVerticalContentHeight - baseNameLineHeight - baseScoreLineHeight + scoreLine) * verticalScale
            let nameCenter = contentTopInset + (viewport.height - contentTopInset - chaseReserve - belowName) / 2
            let halfBadge = gameType == "nine_ball" ? overlayFontSize * 0.6 + 7 * chrome : overlayFontSize * 0.9
            modelSportInfoTopInset = max(titleBandHeight + 4, nameCenter - halfBadge)
        } else {
            modelSportInfoTopInset = sportInfoTopInset
        }
        let namePadding = (isSnooker && sportInfo.segments != nil) || (gameType == "nine_ball" && hasSportInfo)
            ? min(viewport.width * 0.145, overlayFontSize * 4.9)
            : (projection.isLocalProjection ? (16 * chrome).displayClamped(16, 24) : 16)
        // 双行、三行共用投屏可用高度，扣除计时与统计栏后统一计算两边的字号。
        let h = max(1, viewport.height - contentTopInset - contentBottomInset)
        let landscape = viewport.height > 0 && viewport.width >= viewport.height
        let standard = landscape && !isTennisFamily && !isSnooker
            && !sides.contains(where: { $0.showSecondary })
        let threeRows = sides.contains { $0.showSets }
        let main = (basketball ? viewport.height * 0.39 : h * 0.42) * mainMultiplier
        let name = (basketball ? viewport.height * 0.075 : h * 0.092) * nameMultiplier
        let sub = h * 0.17 * secondaryMultiplier
        let gap = basketball ? viewport.height * 0.03 : h * (threeRows ? 0.044 : 0.065)
        let totalHeight = name * 1.2 + main * 1.06 + gap + (threeRows ? sub * 1.12 : 0)
        let digits = CGFloat(max(1, left.scoreText.count, right.scoreText.count))
        let fit = min(1, h * (basketball ? 1 : 0.90) / totalHeight, max(1, viewport.width / 2 - 32) / (main * 0.7 * digits))
        let tennis = landscape && isTennisFamily
        let tennisSets = tennis ? h * 0.104 * secondaryMultiplier : baseTennisSetsFontSize * contentScale
        let projectedMain = roster != nil && landscape
            ? min(baseScoreFontSize * contentScale, viewport.height * 0.48 * mainMultiplier)
            : baseScoreFontSize * contentScale
        return DisplayTwoSideRenderModel(
            left: left,
            right: right,
            statMode: statMode,
            scoreFontSize: standard ? main * fit : projectedMain,
            nameFontSize: standard ? name * fit : (tennis ? name : baseNameFontSize * verticalScale),
            setsFontSize: standard ? sub * fit : baseSetsFontSize * contentScale,
            gamesFontSize: tennis ? h * 0.116 * secondaryMultiplier : baseGamesFontSize * contentScale,
            tennisSetsFontSize: tennisSets,
            labelStatFontSize: baseLabelStatFontSize * contentScale,
            nameScoreGap: standard ? gap * fit : baseNameScoreGap * contentScale,
            mainScoreSecondaryGap: baseMainScoreSecondaryGap * contentScale,
            panelTopPadding: tokens.panelTopPadding,
            panelEdgeInset: min(tokens.panelEdgeInset, viewport.width * 0.02),
            nameMaxLines: 1,
            nameHorizontalPadding: namePadding,
            tennisContentGap: baseTennisGap * contentScale,
            tennisMainScoreWidth: DisplayTypographyResolver.tennisMainScoreWidth(
                fontSize: baseScoreFontSize * contentScale
            ),
            tennisSetScoreBoxSize: tennis ? tennisSets * 1.52 : DisplayTypographyResolver.tennisSetScoreBoxSize(fontSize: tennisSets),
            serverShowLeft: false,
            serverShowRight: false,
            arrowSize: 0,
            snookerRoster: roster,
            rosterHeight: rosterHeight,
            titleBandHeight: titleBandHeight,
            contentTopInset: contentTopInset,
            contentBottomInset: contentBottomInset,
            overlaySecondaryFontSize: overlayFontSize,
            overlayChromeScale: chrome.displayClamped(1, 1.5),
            floatingEdgeInset: floatingEdgeInset,
            sportInfoTopInset: modelSportInfoTopInset,
            bottomSportInfoMaxWidth: bottomSportInfoMaxWidth,
            sportInfoText: sportInfo.text,
            sportInfoSegments: sportInfo.segments,
            sportInfoTargetRacks: sportInfo.targetRacks,
            basketballFoulVisible: foulStrip.visible,
            basketballFoulLeftText: foulStrip.leftText,
            basketballFoulRightText: foulStrip.rightText,
            basketballFoulLabelSize: foulStrip.labelSize,
            basketballFoulCountSize: foulStrip.countSize,
            basketballFoulTopInset: modelBasketballFoulTopInset,
            basketballClockVisible: hasRealtimeBasketballClock,
            basketballClockScoreScale: secondaryScale,
            chaseStatsBandHeight: chaseStatsBandHeight, chaseTable: chaseTable
        ).applyingServerIndicator(
            state: state,
            arrowSize: DisplayServeIndicatorSizing.size(in: viewport)
        )
    }

    /// 二分逼近（安卓 resolveTennisProjectionContentScale）。
    private func resolveTennisContentScale(
        availableWidth: CGFloat,
        scoreFontSize: CGFloat,
        gamesFontSize: CGFloat,
        setsFontSize: CGFloat,
        showGames: Bool,
        showSets: Bool,
        baseGap: CGFloat
    ) -> CGFloat {
        func groupWidth(_ scale: CGFloat) -> CGFloat {
            let mainWidth = DisplayTypographyResolver.tennisMainScoreWidth(
                fontSize: scoreFontSize * scale
            )
            guard showGames || showSets else { return mainWidth }
            let setBox: CGFloat = showSets
                ? DisplayTypographyResolver.tennisSetScoreBoxSize(fontSize: setsFontSize * scale)
                : 0
            let gamesWidth: CGFloat = showGames ? (gamesFontSize * scale * 1.16).displayClamped(56, 180) : 0
            return mainWidth + baseGap * scale + max(setBox, gamesWidth)
        }
        guard availableWidth > 0 else { return 0.25 }
        if groupWidth(1) <= availableWidth { return 1 }
        var low: CGFloat = 0.25
        var high: CGFloat = 1
        for _ in 0..<20 {
            let candidate = (low + high) / 2
            if groupWidth(candidate) <= availableWidth {
                low = candidate
            } else {
                high = candidate
            }
        }
        return low
    }

    /// 单侧面板内容（对齐安卓 buildSurfaceSide）。
    private func buildTwoSideSide(isLeft: Bool, gameType: String) -> DisplayTwoSideSideModel {
        let isLogicalTeam0 = state.displaysTeamZero(onLeft: isLeft)
        let team = state.teams.first(where: { $0.id == (isLogicalTeam0 ? "team_0" : "team_1") })
        let panelHex = isLeft ? state.appearance.leftPanelHex : state.appearance.rightPanelHex
        let slot = state.appearance.style?.slot(for: team?.id, fallback: isLeft ? "side_left" : "side_right") ?? (isLeft ? "side_left" : "side_right")
        let textHex = state.appearance.style?.renderColor("teamName", slot: slot) ?? (isLeft ? state.appearance.leftTextHex : state.appearance.rightTextHex)
        let mainHex = state.appearance.style?.renderColor("mainScore", slot: slot) ?? (isLeft ? state.appearance.leftMainTextHex : state.appearance.rightMainTextHex)
        let secondaryHex = isLeft ? state.appearance.leftSecondaryTextHex : state.appearance.rightSecondaryTextHex

        var secondaryText = ""
        switch gameType {
        case "snooker":
            secondaryText = "\(sportNumber(isLogicalTeam0 ? "snookerLeftBreak" : "snookerRightBreak"))"
        case "guandan":
            let failCount = sportNumber(isLogicalTeam0 ? "guandanLeftAFailCount" : "guandanRightAFailCount")
            if failCount > 0 {
                secondaryText = String(
                    format: NSLocalizedString("display_guandan_pass_a", value: "过A %d", comment: ""),
                    failCount
                )
            } else if sportBool("guandanTripleAEnabled") {
                secondaryText = NSLocalizedString("display_guandan_triple_a", value: "三A", comment: "")
            }
        case "basketball_training":
            // 与手机端六格同口径：team_0=未中、team_1=命中。固定模式标出记录分值，
            // 自由模式在总数下方给出该侧 1/2/3 分的分项计数。
            if state.sportString("trainingMode") == "free" {
                let suffix = isLogicalTeam0 ? "Miss" : "Made"
                secondaryText = String(
                    format: NSLocalizedString("display_training_point_counts", value: "1分 %d · 2分 %d · 3分 %d", comment: ""),
                    sportNumber("trainingOne\(suffix)"),
                    sportNumber("trainingTwo\(suffix)"),
                    sportNumber("trainingThree\(suffix)")
                )
            } else {
                let points = sportNumber("trainingPoints")
                if points > 0 {
                    secondaryText = String.localizedStringWithFormat(
                        NSLocalizedString("display_training_fixed_points", value: "%d 分球", comment: ""),
                        points
                    )
                }
            }
        case "football_shooting_training":
            // 旧接收端把未知 layoutKind 降级成 two_side 时的兜底副文案：固定模式给类别与命中率，自由模式给总进球率。
            let mode = FootballShootingMode(rawValue: state.sportString("shootingMode") ?? "") ?? .penalty
            let counts = FootballShootingSportState.counts { state.sportInt($0) }
            if let category = mode.fixedCategory {
                secondaryText = "\(FootballShootingModeDisplay.label(for: mode)) · \(counts.categoryPercentage(category))%"
            } else {
                secondaryText = "\(FootballShootingModeDisplay.label(for: .free)) · \(counts.percentage)%"
            }
        case "eight_ball":
            let handicap = sportNumber("eightBallHandicapRacks")
            var secondaryParts: [String] = []
            if handicap > 0 {
                let beneficiary = state.sportString("eightBallHandicapBeneficiary")
                let belongsToSide: Bool = {
                    switch beneficiary {
                    case "team1", "team_0": return isLogicalTeam0
                    case "team2", "team_1": return !isLogicalTeam0
                    default: return false
                    }
                }()
                if belongsToSide { secondaryParts.append("+\(handicap)") }
            }
            let ballConfig = EightBallBallHandicapNormalizer.normalize([
                "beneficiary": state.sportString("eightBallBallHandicapBeneficiary") ?? "",
                "method": state.sportString("eightBallBallHandicapMethod") ?? "",
                "count": sportNumber("eightBallBallHandicapCount"),
                "picker": state.sportString("eightBallBallHandicapPicker") ?? ""
            ])
            if let ball = ballConfig {
                let ballBelongs = (ball.beneficiary == .team1) == isLogicalTeam0
                if ballBelongs {
                    secondaryParts.append(EightBallBallHandicapPresenter.badge(config: ball))
                }
            }
            secondaryText = secondaryParts.joined(separator: " · ")
        default:
            break
        }
        let (showSets, showGames) = secondaryVisibility(for: team)
        let rawSets = team?.sets ?? 0
        let rawGames = team?.games ?? 0

        // 九球追分计数（对齐安卓 buildNineBallChaseStats：twoSide 用逻辑玩家索引）。
        var chaseStats: [Int] = []
        var reservesBreakerMark = false
        var showsBreakerMark = false
        if gameType == "nine_ball" {
            chaseStats = state.displayChaseCounts(playerIndex: isLogicalTeam0 ? 0 : 1)
            if let chaseBreaker = state.displayChaseBreakerIndex() {
                reservesBreakerMark = true
                showsBreakerMark = chaseBreaker == (isLogicalTeam0 ? 0 : 1)
            }
        }

        let isBoardSeatGame = ["xiangqi", "go", "chess", "checkers"].contains(gameType)
        let scoreText = isBoardSeatGame
            ? (state.sportString(isLeft ? "leftClock" : "rightClock").flatMap { $0.isEmpty ? nil : $0 } ?? "—")
            : mainScore(isLeft: isLeft, isLogicalTeam0: isLogicalTeam0, team: team)
        var teamName = team?.name ?? ""
        if state.layoutKind == .teamCourt, case .strings(let roster) = state.sportState?["teamCourtPlayers"] {
            let names = roster.dropFirst(isLogicalTeam0 ? 0 : 3).prefix(3).filter { !$0.isEmpty }
            if !names.isEmpty { teamName = names.joined(separator: " / ") }
        } else if gameType == "foosball_doubles" {
            let names = (state.players ?? []).filter { $0.teamID == team?.id && !$0.name.isEmpty }
                .sorted { $0.order < $1.order }.map(\.name)
            if names.count == 2 { teamName = names.joined(separator: " / ") }
        }

        return DisplayTwoSideSideModel(
            name: teamName,
            scoreText: scoreText,
            secondaryText: secondaryText,
            setsText: "\(rawSets)",
            gamesText: "\(rawGames)",
            // 黑 8 让球时，非受让侧也保留同高第三行，避免两侧主分纵向错位。
            showSecondary: ScoreboardExternalSecondaryRowPolicy.shouldShow(
                secondaryText: secondaryText,
                gameType: gameType,
                eightBallHandicapRacks: sportNumber("eightBallHandicapRacks"),
                eightBallHandicapBeneficiary: state.sportString("eightBallHandicapBeneficiary"),
                eightBallBallHandicapMethod: state.sportString("eightBallBallHandicapMethod")
            ),
            showSets: gameType != "snooker" && showSets,
            showGames: showGames,
            panelHex: state.appearance.style?.panelColor(slot: slot) ?? team?.color ?? panelHex,
            textHex: textHex,
            mainHex: mainHex,
            secondaryHex: secondaryHex,
            chaseStats: chaseStats,
            reservesBreakerMark: reservesBreakerMark,
            showsBreakerMark: showsBreakerMark,
            setsHex: state.appearance.style?.renderColor("setScore", slot: slot),
            gamesHex: state.appearance.style?.renderColor("gameScore", slot: slot)
        )
    }

    private func sportNumber(_ key: String) -> Int {
        state.sportInt(key) ?? 0
    }

    private func sportBool(_ key: String) -> Bool {
        state.sportBoolValue(key) == true
    }

    /// 旧快照没有运行锚点时仍在底部显示静态时间。
    private var hasRealtimeBasketballClock: Bool {
        guard state.gameType == "basketball" || state.gameType == "three_basketball" else { return false }
        return (state.sportInt("basketballGameTime") ?? -1) >= 0 &&
            (state.sportInt("basketballShotTime") ?? -1) >= 0
    }

    /// 顶部信息条文案（对齐安卓 buildSportInfoBadge）。
    private func buildSportInfoBadge(gameType: String)
        -> (text: String, segments: DisplaySportInfoSegments?, targetRacks: Int?) {
        switch gameType {
        case "basketball":
            let period = max(1, sportNumber("basketballCurrentPeriod"))
            if sportBool("basketballIsOT") {
                return (period > 4 ? "OT\(period - 4)" : "OT", nil, nil)
            }
            return (String(format: NSLocalizedString("display_basketball_period", value: "第 %d 节", comment: ""), period), nil, nil)
        case "three_basketball":
            return ("", nil, nil)
        case "archery_dual":
            guard let left = state.sportInt("archeryArrowsLeftThisSet"),
                  let right = state.sportInt("archeryArrowsRightThisSet"),
                  let limit = state.sportInt("archeryArrowsPerSet"), limit > 0 else { return ("", nil, nil) }
            let tie = state.teams.first?.sets ?? 5
            let shootOff = limit == 1 && state.teams.count == 2 && [4, 5].contains(tie) && state.teams.allSatisfy { $0.sets == tie }
            return (ArcheryDisplayProgress.text(set: sportNumber("currentSet"), leftArrows: left,
                rightArrows: right, arrowsPerSet: limit, shootOff: shootOff, regulationSets: tie), nil, nil)
        case "boxing":
            if state.result?.ended == true, let method = state.sportString("boxingOutcomeMethod")?.uppercased(),
               ["KO", "TKO"].contains(method), let id = state.sportString("boxingOutcomeWinner"),
               let team = state.teams.first(where: { $0.id == id }) {
                let text = NSLocalizedString("display_sport_info_boxing_ko_win", value: "{name} {method} 获胜", comment: "")
                    .replacingOccurrences(of: "{name}", with: team.name)
                    .replacingOccurrences(of: "{method}", with: method)
                return (text, nil, nil)
            }
            let round = max(1, sportNumber("boxingCurrentRound"))
            let maxRounds = sportNumber("boxingMaxRounds")
            if maxRounds > 0 {
                return (String(
                    format: NSLocalizedString("boxing_round_progress", value: "第 %d/%d 回合", comment: ""),
                    round, maxRounds
                ), nil, nil)
            }
            return (String(format: NSLocalizedString("boxing_round_n", value: "第 %d 回合", comment: ""), round), nil, nil)
        case "guandan", "shengji":
            let current = sportNumber("currentSet")
            guard current > 1 else { return ("", nil, nil) }
            let leftID = state.displaysTeamZero(onLeft: true) ? "team_0" : "team_1"
            let rightID = leftID == "team_0" ? "team_1" : "team_0"
            return ("", DisplaySportInfoSegments(
                leading: "\(state.teams.first(where: { $0.id == leftID })?.sets ?? 0)",
                center: "\(current)",
                trailing: "\(state.teams.first(where: { $0.id == rightID })?.sets ?? 0)"
            ), nil)
        case "snooker":
            let maxFrames = sportNumber("snookerMaxFrames")
            guard maxFrames > 1 else { return ("", nil, nil) }
            let current = min(max(1, sportNumber("currentSet")), maxFrames)
            let leftTeamID = state.displaysTeamZero(onLeft: true) ? "team_0" : "team_1"
            let rightTeamID = leftTeamID == "team_0" ? "team_1" : "team_0"
            let leftFrames = state.teams.first(where: { $0.id == leftTeamID })?.sets ?? 0
            let rightFrames = state.teams.first(where: { $0.id == rightTeamID })?.sets ?? 0
            return ("", DisplaySportInfoSegments(
                leading: "\(leftFrames)",
                center: "\(current)/\(maxFrames)",
                trailing: "\(rightFrames)"
            ), nil)
        case "nine_ball":
            let rack = sportNumber("chaseRoundNumber")
            let version = sportNumber("chaseRuleVersion")
            guard (2...3).contains(version), rack > 0, state.result?.ended != true else { return ("", nil, nil) }
            let tournament = version == 3 && state.sportString("chaseRuleFamily") == "tournament"
            return (NineBallChaseText.rackLabel(rack, total: tournament ? sportNumber("chaseTotalRacks") : 0), nil, nil)
        case "eight_ball":
            let racks = sportNumber("eightBallTargetRacks")
            if racks > 0 { return ("", nil, racks) }
            return ("", nil, nil)
        default:
            return ("", nil, nil)
        }
    }

    /// 篮球犯规条（对齐安卓 buildBasketballFoulStrip）。
    private func buildBasketballFoulStrip(
        gameType: String,
        chrome: CGFloat,
        secondaryScale: CGFloat,
        tokens: DisplayTypographyTokens
    ) -> (visible: Bool, leftText: String, rightText: String, labelSize: CGFloat, countSize: CGFloat) {
        guard gameType == "basketball" || gameType == "three_basketball" else {
            return (false, "0", "0", 0, 0)
        }
        let logicalLeftFouls = sportNumber("basketballLeftFouls")
        let logicalRightFouls = sportNumber("basketballRightFouls")
        let team0OnLeft = state.sportString("team0ScreenSide") != "right"
        return (
            true,
            (team0OnLeft ? logicalLeftFouls : logicalRightFouls).description,
            (team0OnLeft ? logicalRightFouls : logicalLeftFouls).description,
            (tokens.meta * chrome).displayClamped(12, 30),
            (tokens.badge * secondaryScale).displayClamped(14, 48)
        )
    }
}

private extension DisplayTwoSideRenderModel {
    /// 发球指示（对齐安卓 buildTwoSideServerIndicator）。
    func applyingServerIndicator(state: ScoreboardDisplayState, arrowSize: CGFloat) -> DisplayTwoSideRenderModel {
        var model = self
        model.arrowSize = arrowSize
        guard state.supportsTwoSideServer, state.result?.ended != true, state.appearance.style?.serverIndicatorHidden != true else {
            model.serverShowLeft = false
            model.serverShowRight = false
            return model
        }
        let servingSide = state.projectedServingSide
        model.serverShowLeft = servingSide == "left"
        model.serverShowRight = servingSide == "right"
        return model
    }
}
