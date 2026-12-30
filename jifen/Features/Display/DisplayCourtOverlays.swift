import ScoreCore
import SwiftUI

/// 团体、双边与双打投屏共用发球样式和编辑入口，位置由各自面板决定。
struct DisplayServeIndicator: View {
    let pointLeft: Bool
    let state: ScoreboardDisplayState

    var body: some View {
        let style = state.appearance.style
        GeometryReader { proxy in
            ScoreboardServeSymbol(
                direction: pointLeft ? .left : .right,
                size: min(proxy.size.width, proxy.size.height),
                color: Color(hex: ScoreboardDisplayStyle.renderHex(style?.serverIndicatorColor ?? "#30D158")),
                styleCode: style?.serverIndicatorStyle ?? "arrow",
                gameType: state.gameType
            )
        }
        .styleServerSelectable(hidden: style?.serverIndicatorHidden == true)
    }
}

extension ScoreboardExternalProjection {
    func markerScale(viewport: CGSize) -> CGFloat {
        isLocalProjection ? (min(viewport.width, viewport.height) / 360).displayClamped(1.5, 2) * 0.8 : 1
    }
}

struct ScoreboardExternalKeyPointBadgeLayer: View {
    let state: ScoreboardDisplayState
    let projection: ScoreboardExternalProjection
    let viewport: CGSize
    let doublesModel: DisplayDoublesRenderModel?
    let twoSideModel: DisplayTwoSideRenderModel?

    var body: some View {
        if let keyPoint = state.keyPoint, state.result?.ended != true {
            let isLeft = keyPoint.side == "left"
            let scale = projection.markerScale(viewport: viewport)
            let badgeWidth = 56 * scale
            let triangleSize = doublesModel?.arrowSize ?? twoSideModel?.arrowSize ?? 0
            let doublesTopRow: Bool? = if let doublesModel,
                                                  doublesModel.serverVisible, doublesModel.serverHasRow,
                                                  doublesModel.serverPointLeft == isLeft {
                doublesModel.serverTopRow
            } else {
                nil
            }
            ScoreboardKeyPointBadge(kind: keyPoint.kind, gameType: state.gameType, scale: scale)
                .position(
                    x: ScoreboardServeGeometry.keyPointBadgeCenterX(
                        width: viewport.width,
                        isLeftSide: isLeft,
                        innerGap: 12 * scale,
                        badgeHalfWidth: badgeWidth / 2
                    ),
                    y: badgeCenterY(
                        doublesTopRow: doublesTopRow,
                        triangleSize: triangleSize,
                        scale: scale
                    )
                )
                .allowsHitTesting(false)
                .accessibilityIdentifier("external_key_point_badge")
        }
    }

    private func badgeCenterY(
        doublesTopRow: Bool?,
        triangleSize: CGFloat,
        scale: CGFloat
    ) -> CGFloat {
        if state.gameType == "foosball", let model = twoSideModel {
            // 桌上足球的局点/赛点属于局分区域，放在主分与底部局分之间。
            return min(
                viewport.height - 40 * scale,
                viewport.height / 2 + model.scoreFontSize * 0.50
            )
        }
        if doublesModel != nil && doublesTopRow == nil {
            return viewport.height / 2
        }
        return ScoreboardServeGeometry.keyPointBadgeCenterY(
            height: viewport.height,
            doublesTopRow: doublesTopRow,
            largeWindow: min(viewport.width, viewport.height) >= 600,
            triangleSize: triangleSize
        )
    }

}

/// 乒乓球和羽毛球共享中央标记的几何，牌面内容按各自协议读取。
struct DisplayCourtMarkerLayer: View {
    enum Sport { case tableTennis, badminton }

    let frames: [Bool: CGRect]
    let sport: Sport
    let state: ScoreboardDisplayState
    let projection: ScoreboardExternalProjection

    var body: some View {
        GeometryReader { proxy in
            let scale = min(1.5, projection.markerScale(viewport: proxy.size))
            RallyAdministrativeMarkers(frames: frames, scale: scale) { side, _ in
                cards(screenLeft: side == .left, scale: scale)
            }
        }
        .accessibilityIdentifier(sport == .tableTennis ? "external_table_tennis_cards" : "external_badminton_cards")
    }

    @ViewBuilder
    private func cards(screenLeft: Bool, scale: CGFloat) -> some View {
        let teamZero = state.displaysTeamZero(onLeft: screenLeft)
        let alignment: Alignment = screenLeft ? .leading : .trailing
        switch sport {
        case .tableTennis:
            let prefix = teamZero ? "tableTennisTeam0" : "tableTennisTeam1"
            let status = TableTennisAdministrativeMarkerStatus(
                timeoutUsed: state.sportBoolValue("\(prefix)TimeoutUsed") ?? false,
                hasYellowCard: state.sportBoolValue("\(prefix)Yellow") ?? false,
                redCardCount: state.sportInt("\(prefix)RedCount") ?? 0
            )
            TableTennisAdministrativeCards(status: status, alignment: alignment, scale: scale)
        case .badminton:
            let prefix = teamZero ? "badmintonTeam0" : "badmintonTeam1"
            let status = BadmintonMisconductMarkerStatus(
                yellowCount: state.sportInt("\(prefix)YellowCount") ?? 0,
                redCount: state.sportInt("\(prefix)RedCount") ?? 0,
                disqualified: state.sportBoolValue("\(prefix)Disqualified") ?? false
            )
            BadmintonMisconductCards(status: status, alignment: alignment, scale: scale)
        }
    }
}
