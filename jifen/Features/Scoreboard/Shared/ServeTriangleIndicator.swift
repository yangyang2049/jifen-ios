import SwiftUI

enum ScoreboardServeGeometry {
    static func centerLineDirection(isLeftServing: Bool) -> ServeTriangleDirection {
        isLeftServing ? .left : .right
    }

    static func centerLineOffsetX(isLeftServing: Bool, triangleSize: CGFloat) -> CGFloat {
        (isLeftServing ? -1 : 1) * triangleSize / 2
    }

    static func doublesAnchorY(height: CGFloat, topRow: Bool) -> CGFloat {
        height * (topRow ? 1 / 6 : 5 / 6)
    }

    static func keyPointBadgeHorizontalOffset(
        innerGap: CGFloat = 12,
        badgeHalfWidth: CGFloat = 28
    ) -> CGFloat {
        innerGap + badgeHalfWidth
    }

    static func keyPointBadgeCenterX(
        width: CGFloat,
        isLeftSide: Bool,
        innerGap: CGFloat = 12,
        badgeHalfWidth: CGFloat = 28
    ) -> CGFloat {
        let offset = keyPointBadgeHorizontalOffset(
            innerGap: innerGap,
            badgeHalfWidth: badgeHalfWidth
        )
        return width / 2 + (isLeftSide ? -offset : offset)
    }

    // Keep both scores clear of the badge before either side reaches set point.
    // On narrow courts sacrifice outer whitespace first, then scale the score.
    static func volleyballScoreArea(halfWidth: CGFloat, triangleSize: CGFloat) -> (panelInset: CGFloat, scoreWidth: CGFloat) {
        let inner = max(keyPointBadgeHorizontalOffset() + 28, triangleSize) + 6
        let outer = min(inner, max(6, halfWidth / 2 - inner))
        return (inner - outer, max(1, halfWidth - inner - outer))
    }

    static func keyPointBadgeCenterY(
        height: CGFloat,
        doublesTopRow: Bool?,
        largeWindow: Bool,
        triangleSize: CGFloat
    ) -> CGFloat {
        if let doublesTopRow {
            let anchorY = doublesAnchorY(height: height, topRow: doublesTopRow)
            let gap: CGFloat = 8
            let badgeHalfHeight: CGFloat = 14
            if doublesTopRow {
                // Indicator at top → badge below it (toward court center)
                return anchorY + triangleSize / 2 + gap + badgeHalfHeight
            } else {
                // Indicator at bottom → badge above it (toward court center)
                return anchorY - triangleSize / 2 - gap - badgeHalfHeight
            }
        }
        let triangleCenterY = height / 2
        let gap: CGFloat = largeWindow ? 14 : 10
        let badgeHalfHeight: CGFloat = 14
        return triangleCenterY - triangleSize / 2 - gap - badgeHalfHeight
    }

    static func tableTennisCardsCenterY(
        height: CGFloat,
        keyPointVisible: Bool,
        scale: CGFloat = 1
    ) -> CGFloat {
        // 行政牌始终位于发球标识上方；关键分牌出现时再上移一档，
        // 避免黄/红牌、GP/MP 与中心发球箭头挤在一起。
        height / 2 - (keyPointVisible ? 104 : 72) * scale
    }
}

enum ServeTriangleDirection: Equatable {
    case top
    case bottom
    case left
    case right
}

struct ServeTriangleIndicator: View {
    let direction: ServeTriangleDirection
    let triangleSize: CGFloat
    var color: Color = Color(hex: "30D158")

    var body: some View {
        ServeTriangleShape(direction: direction)
            .fill(color)
            .frame(width: triangleSize, height: triangleSize)
    }
}

/// 发球指示：箭头整体在发球方一侧，贴中心线。红队发球→箭头在红区右缘贴中线；蓝队发球→箭头在蓝区左缘贴中线。
struct CenterLineServeIndicator: View {
    @Environment(\.scoreboardServerIndicatorStyle) private var inheritedStyle
    @Environment(\.scoreboardServerIndicatorGame) private var inheritedGame
    let isLeftServing: Bool
    let triangleSize: CGFloat
    var color: Color = Color(hex: "30D158")
    var styleCode: String? = nil
    var gameType: String? = nil

    var body: some View {
        ScoreboardServeSymbol(
            direction: ScoreboardServeGeometry.centerLineDirection(isLeftServing: isLeftServing),
            size: triangleSize,
            color: color, styleCode: styleCode ?? inheritedStyle, gameType: gameType ?? inheritedGame
        )
        // 红队发球：箭头在左半区，右缘贴中线 → 整体左移 half。蓝队发球：箭头在右半区，左缘贴中线 → 整体右移 half。
        .offset(x: ScoreboardServeGeometry.centerLineOffsetX(
            isLeftServing: isLeftServing,
            triangleSize: triangleSize
        ))
        .allowsHitTesting(false)
    }
}

private struct ServeTriangleShape: Shape {
    let direction: ServeTriangleDirection

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height

        switch direction {
        case .top:
            path.move(to: CGPoint(x: w / 2, y: 0))
            path.addLine(to: CGPoint(x: w, y: h))
            path.addLine(to: CGPoint(x: 0, y: h))
        case .bottom:
            path.move(to: CGPoint(x: w / 2, y: h))
            path.addLine(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: w, y: 0))
        case .left:
            path.move(to: CGPoint(x: 0, y: h / 2))
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: w, y: h))
        case .right:
            path.move(to: CGPoint(x: w, y: h / 2))
            path.addLine(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 0, y: h))
        }

        path.closeSubpath()
        return path
    }
}


struct ScoreboardServeSymbol: View {
    var direction: ServeTriangleDirection
    var size: CGFloat
    var color: Color
    var styleCode: String = "arrow"
    var gameType: String = "pingpong"
    private var asset: String {
        if gameType.contains("badminton") || ["shuttlecock", "squash"].contains(gameType) { return "ic_badminton_indicator" }
        if gameType.contains("tennis") || ["padel", "soft_tennis"].contains(gameType) { return "ic_tennis_serve" }
        if gameType.contains("volleyball") { return "ic_volleyball_serve" }
        if gameType.contains("pickleball") { return "ic_pickleball_serve" }
        if gameType.contains("foosball") { return "ic_foosball_serve" }
        if gameType.contains("archery") { return "ic_archery_indicator" }
        if gameType == "snooker" { return "ic_snooker_cue" }
        return "ic_pingpong_ball_indicator"
    }
    var body: some View {
        Group {
            if styleCode == "sport" {
                Image(asset).renderingMode(.template).resizable().scaledToFit().foregroundStyle(color)
            } else {
                ServeTriangleShape(direction: direction).fill(color)
            }
        }.frame(width: size, height: size)
    }
}


private struct ScoreboardServerIndicatorStyleKey: EnvironmentKey { static let defaultValue = "arrow" }
private struct ScoreboardServerIndicatorGameKey: EnvironmentKey { static let defaultValue = "pingpong" }
extension EnvironmentValues {
    var scoreboardServerIndicatorStyle: String {
        get { self[ScoreboardServerIndicatorStyleKey.self] }
        set { self[ScoreboardServerIndicatorStyleKey.self] = newValue }
    }
    var scoreboardServerIndicatorGame: String {
        get { self[ScoreboardServerIndicatorGameKey.self] }
        set { self[ScoreboardServerIndicatorGameKey.self] = newValue }
    }
}
