import Foundation
import SwiftUI

// MARK: - 双打台球投屏投影数据

/// 对齐鸿蒙 DisplayPoolDoublesProjection：仅承载投屏端只读渲染所需字段。
struct PoolDoublesDisplayProjection: Equatable {
    var names: [String]
    var scores: [Int]
    var flipped: Bool
    var target: Int
    var rack: Int
    var shooter: Int
    var waiting: Int
    var solid: Int
    var trackBalls: Bool
    var potted: [Int]
    var opening: Bool
    var free: Bool
    var behind: Bool
    var start: Int64
    var end: Int64
    var winner: Int

    /// 从 ScoreboardDisplayState.sportState 读取：仅当 gameType 为 eight_ball 且 pairNames 为 4 个字符串时返回。
    static func read(from state: ScoreboardDisplayState) -> PoolDoublesDisplayProjection? {
        guard state.gameType == "eight_ball" else { return nil }
        guard let namesValue = state.sportState?["pairNames"],
              case .strings(let names) = namesValue,
              names.count == 4 else { return nil }

        let sport = state.sportState ?? [:]

        func integer(_ key: String, fallback: Int) -> Int {
            guard let value = sport[key] else { return fallback }
            switch value {
            case .integer(let number): return number
            case .double(let number): return Int(number)
            case .string(let text): return Int(text) ?? fallback
            default: return fallback
            }
        }
        func flag(_ key: String) -> Bool {
            guard let value = sport[key] else { return false }
            switch value {
            case .boolean(let value): return value
            case .string(let text): return text == "true"
            case .integer(let number): return number != 0
            default: return false
            }
        }
        func integers(_ key: String) -> [Int] {
            guard let value = sport[key], case .integers(let list) = value else { return [] }
            return list
        }

        let scores: [Int] = [0, 1].map { side in
            state.teams.first(where: { $0.id == "team_\(side)" })?.score ?? 0
        }

        return PoolDoublesDisplayProjection(
            names: names,
            scores: scores,
            flipped: flag("pairFlipped"),
            target: integer("pairTarget", fallback: 1),
            rack: integer("pairRack", fallback: 1),
            shooter: integer("pairShooter", fallback: -1),
            waiting: integer("pairWaiting", fallback: -1),
            solid: integer("pairSolid", fallback: -1),
            trackBalls: flag("pairTrackBalls"),
            potted: integers("pairPotted"),
            opening: flag("pairOpening"),
            free: flag("pairFree"),
            behind: flag("pairBehind"),
            start: Int64(integer("pairStart", fallback: 0)),
            end: Int64(integer("pairEnd", fallback: -1)),
            winner: integer("pairWinner", fallback: -1)
        )
    }
}

// MARK: - 双打台球投屏视图

/// 全屏投屏视图：横屏左右两队、竖屏上下两队；flipped 仅交换显示侧，座位号不变。
struct PoolDoublesProjectionView: View {
    let model: PoolDoublesDisplayProjection

    private static let teamColors: [Color] = [
        Color(hex: "C62D32"),
        Color(hex: "077BEB")
    ]
    private static let shooterFill = Color(hex: "FFE56D")

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= proxy.size.height
            let unit = min(proxy.size.width, proxy.size.height)
            let teamWidth = wide ? proxy.size.width / 2 : proxy.size.width
            let teamHeight = wide ? proxy.size.height : proxy.size.height / 2
            let sides: [Int] = model.flipped ? [1, 0] : [0, 1]

            ZStack(alignment: .top) {
                Group {
                    if wide {
                        HStack(spacing: 0) {
                            teamView(side: sides[0], wide: wide, unit: unit,
                                     teamWidth: teamWidth, teamHeight: teamHeight)
                            teamView(side: sides[1], wide: wide, unit: unit,
                                     teamWidth: teamWidth, teamHeight: teamHeight)
                        }
                    } else {
                        VStack(spacing: 0) {
                            teamView(side: sides[0], wide: wide, unit: unit,
                                     teamWidth: teamWidth, teamHeight: teamHeight)
                            teamView(side: sides[1], wide: wide, unit: unit,
                                     teamWidth: teamWidth, teamHeight: teamHeight)
                        }
                    }
                }
                headerView(unit: unit)
            }
            .background(Color.black)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    // MARK: 队伍

    private func teamView(side: Int, wide: Bool, unit: CGFloat,
                          teamWidth: CGFloat, teamHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                playerView(seat: side * 2, side: side, unit: unit,
                           teamWidth: teamWidth, teamHeight: teamHeight)
                playerView(seat: side * 2 + 1, side: side, unit: unit,
                           teamWidth: teamWidth, teamHeight: teamHeight)
            }
            .frame(height: wide ? teamHeight * 0.18 : teamHeight * 0.22)

            scoreView(side: side, teamWidth: teamWidth, teamHeight: teamHeight, unit: unit)

            groupView(side: side, wide: wide, unit: unit,
                      teamWidth: teamWidth, teamHeight: teamHeight)
        }
        .padding(.top, unit * (wide ? 0.10 : (side == (model.flipped ? 1 : 0) ? 0.12 : 0.02)))
        .frame(width: teamWidth, height: teamHeight)
        .background(Self.teamColors[side])
    }

    // MARK: 球员

    private func playerView(seat: Int, side: Int, unit: CGFloat,
                            teamWidth: CGFloat, teamHeight: CGFloat) -> some View {
        let isShooter = seat == model.shooter
        let isWaiting = seat == model.waiting
        let nameSize = min(teamWidth * 0.084, teamHeight * 0.085)
        let waitingSize = unit * 0.024
        let cueSize = unit * 0.045
        let name = model.names.indices.contains(seat) ? model.names[seat] : ""

        return VStack(spacing: unit * 0.009) {
            HStack(spacing: unit * 0.012) {
                if isShooter {
                    Image("ic_snooker_cue")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: cueSize, height: cueSize)
                        .foregroundStyle(Color.black)
                        .accessibilityHidden(true)
                }
                Text(name)
                    .font(.system(size: nameSize, weight: .bold))
                    .foregroundStyle(isShooter ? Color.black : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .truncationMode(.tail)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity)

            if isWaiting {
                Text(NSLocalizedString("pair_h_waiting", value: "Next up", comment: "").uppercased())
                    .font(.system(size: waitingSize, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, unit * 0.016)
        .frame(maxHeight: .infinity)
        .background(isShooter ? Self.shooterFill : Color.black.opacity(0.19))
    }

    // MARK: 比分与自由球

    private func scoreView(side: Int, teamWidth: CGFloat, teamHeight: CGFloat, unit: CGFloat) -> some View {
        let score = model.scores.indices.contains(side) ? model.scores[side] : 0
        let scoreSize = min(teamWidth * 0.45, teamHeight * 0.38)
        let freeSize = unit * 0.035
        let freeActive = model.free && model.shooter >= 0 && model.shooter / 2 == side

        return ZStack(alignment: .top) {
            Text("\(score)")
                .font(.system(size: scoreSize, weight: .bold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            if freeActive {
                Text(NSLocalizedString(
                    model.behind ? "pair_behind_status" : "trio_free_ball",
                    value: model.behind ? "Behind the head string" : "Ball in hand",
                    comment: ""))
                    .font(.system(size: freeSize))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.26))
                    .clipShape(Capsule())
                    .padding(.top, unit * 0.008)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 组别与球组

    private func groupView(side: Int, wide: Bool, unit: CGFloat,
                           teamWidth: CGFloat, teamHeight: CGFloat) -> some View {
        let groupTextSize = unit * 0.037
        let sampleBallSize = unit * 0.050
        let maxWidthBallSize = max(12, (teamWidth - unit * 0.10) / 8.8)
        let ballSize = min(teamWidth * 0.095, teamHeight * 0.12, maxWidthBallSize)

        return VStack(spacing: unit * 0.012) {
            HStack(spacing: unit * 0.012) {
                if !model.trackBalls && model.solid >= 0 {
                    PoolDoublesProjectionBall(
                        value: model.solid == side ? 1 : 9,
                        diameter: sampleBallSize)
                }
                Text(groupText(side))
                    .font(.system(size: groupTextSize, weight: .medium))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)

            if model.trackBalls && model.solid >= 0 {
                HStack(spacing: ballSize * 0.10) {
                    ForEach(ballValues(side), id: \.self) { ball in
                        PoolDoublesProjectionBall(value: ball, diameter: ballSize)
                            .overlay(
                                Circle()
                                    .stroke(Color(hex: "FFE56D"),
                                            lineWidth: ball == 8 && rackReady(side) ? 2 : 0)
                            )
                    }
                }
            }
        }
        .padding(.horizontal, unit * 0.025)
        .padding(.vertical, unit * 0.018)
        .background(Color.black.opacity(0.26))
        .clipShape(RoundedRectangle(cornerRadius: unit * 0.035))
        .padding(.horizontal, unit * 0.025)
        .padding(.bottom, unit * 0.035)
    }

    private func groupText(_ side: Int) -> String {
        if model.solid >= 0 {
            return model.solid == side
                ? NSLocalizedString("trio_solid", value: "Solids", comment: "")
                : NSLocalizedString("trio_stripe", value: "Stripes", comment: "")
        }
        if model.opening && model.shooter >= 0 && model.shooter / 2 == side {
            return NSLocalizedString("rotation_break", value: "Break", comment: "")
        }
        return NSLocalizedString("pair_open", value: "Open table", comment: "")
    }

    /// 已进球以负值保留球号；8 号球单独追加。
    private func ballValues(_ side: Int) -> [Int] {
        let first = model.solid == side ? 1 : 9
        var values: [Int] = (0..<7).map { index in
            let number = first + index
            return model.potted.contains(number) ? -number : number
        }
        values.append(8)
        return values
    }

    private func rackReady(_ side: Int) -> Bool {
        ballValues(side).prefix(7).allSatisfy { $0 < 0 }
    }

    // MARK: 顶部浮层（结果 / 目标局 + 计时）

    private func headerView(unit: CGFloat) -> some View {
        let fontSize = max(16, unit * 0.036)

        return TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = elapsedText(now: context.date)
            HStack(spacing: fontSize * 0.65) {
                Text(headerLabel)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .truncationMode(.tail)

                if !elapsed.isEmpty {
                    Divider()
                        .frame(height: fontSize)
                        .background(Color.white.opacity(0.44))
                    Text(elapsed)
                        .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, fontSize * 0.8)
            .padding(.vertical, fontSize * 0.35)
            .background(Color.black.opacity(0.63))
            .clipShape(RoundedRectangle(cornerRadius: fontSize * 1.5))
            .frame(maxWidth: unit * 0.94)
            .padding(.top, fontSize * 0.6)
            .allowsHitTesting(false)
        }
    }

    private var headerLabel: String {
        if model.end >= 0 {
            if model.winner >= 0 {
                let pair = (0..<2).compactMap { index -> String in
                    let seat = model.winner * 2 + index
                    return model.names.indices.contains(seat) ? model.names[seat] : ""
                }
                .joined(separator: " / ")
                return String(
                    format: NSLocalizedString("douniu_result_win", value: "%1$@ wins", comment: ""),
                    pair)
            }
            return NSLocalizedString("douniu_result_early", value: "Ended early", comment: "")
        }
        let target = String(
            format: NSLocalizedString("pair_target", value: "Race to %1$d", comment: ""),
            model.target)
        let frame = String(
            format: NSLocalizedString("pair_h_frame", value: "Rack %1$d", comment: ""),
            model.rack)
        return target + " · " + frame
    }

    private func elapsedText(now: Date) -> String {
        guard model.start > 0 else { return "" }
        let endMs = model.end >= 0 ? model.end : Int64(now.timeIntervalSince1970 * 1000)
        let elapsedMs = max(0, endMs - model.start)
        return ScoreboardMatchClockSession.formatElapsed(Double(elapsedMs) / 1000)
    }
}

// MARK: - 数字球（风格对齐 ThreePoolBoardView）

private struct PoolDoublesProjectionBall: View {
    let value: Int
    let diameter: CGFloat

    private static let palette: [Color] = [
        Color(hex: "FFBC12"), Color(hex: "2255BB"), Color(hex: "ED3228"), Color(hex: "803DB6"),
        Color(hex: "FF7620"), Color(hex: "078454"), Color(hex: "911E2D"), Color(hex: "121318")
    ]

    private var absolute: Int { abs(value) }
    private var isStripe: Bool { absolute > 8 }
    private var color: Color { Self.palette[(absolute - 1) % 8] }
    private var isPotted: Bool { value < 0 }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                if isStripe {
                    ZStack {
                        Color.white
                        color.frame(height: diameter * 0.65)
                    }
                } else {
                    color
                }
                Circle()
                    .fill(Color.white)
                    .frame(width: diameter * 0.66, height: diameter * 0.66)
                Text("\(absolute)")
                    .font(.system(size: diameter * 0.43, weight: .bold))
                    .foregroundStyle(Color(hex: "15171A"))
                Capsule()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: diameter * 0.28, height: diameter * 0.1)
                    .rotationEffect(.degrees(-22))
                    .offset(x: -diameter * 0.16, y: -diameter * 0.32)
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.33), lineWidth: 1))
            .saturation(isPotted ? 0.46 : 1)
            .brightness(isPotted ? -0.15 : 0)

            if isPotted {
                // 对齐鸿蒙 ic_pool_potted_check.svg：绿勾 + 半透明黑描边，压在球右下角且不被球裁切。
                let checkSize = diameter * 0.49
                ZStack {
                    PoolDoublesPottedCheck()
                        .stroke(Color.black.opacity(0.35),
                                style: StrokeStyle(lineWidth: checkSize * 6.4 / 24, lineCap: .round, lineJoin: .round))
                    PoolDoublesPottedCheck()
                        .stroke(Color(hex: "35F18F"),
                                style: StrokeStyle(lineWidth: checkSize * 4.8 / 24, lineCap: .round, lineJoin: .round))
                }
                .frame(width: checkSize, height: checkSize)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityLabel("\(absolute)")
    }
}

private struct PoolDoublesPottedCheck: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        var path = Path()
        path.move(to: CGPoint(x: 4 * scale, y: 12.6 * scale))
        path.addLine(to: CGPoint(x: 9.2 * scale, y: 17.6 * scale))
        path.addLine(to: CGPoint(x: 20 * scale, y: 6.5 * scale))
        return path
    }
}
