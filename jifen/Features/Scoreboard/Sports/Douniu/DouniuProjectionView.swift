import SwiftUI

/// 斗牛专用投屏板（只读展示，无任何交互按钮）。
/// 视觉与判定对齐 HOS `DouniuProjectionView.ets` / `ProjectionMatchHeader.ets`。
struct DouniuProjectionView: View {
    let model: DouniuProjectionModel
    var projection: ScoreboardExternalProjection = .localProjection

    init(model: DouniuProjectionModel, projection: ScoreboardExternalProjection = .localProjection) {
        self.model = model
        self.projection = projection
    }

    // MARK: - 文案

    private var headerLabel: String {
        if model.end >= 0 {
            if model.winner > 0 {
                let winnerName = name(at: model.winner)
                return String(
                    format: NSLocalizedString("douniu_result_win", value: "%@ 获胜", comment: "斗牛：胜利结果"),
                    winnerName
                )
            }
            return NSLocalizedString("douniu_result_early", value: "提前结束", comment: "斗牛：提前结束")
        }
        if Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true {
            let target = "先到 \(model.target) 分"
            return model.wheel ? target + " · \(model.ballCount) 球" : target
        }
        let target = String(
            format: NSLocalizedString("douniu_target_capsule", value: "目标 %d 分", comment: "斗牛：目标分"),
            model.target
        )
        guard model.wheel else { return target }
        let balls = String(
            format: NSLocalizedString("douniu_ball_count", value: "球数 %d", comment: "斗牛：轮台球数"),
            model.ballCount
        )
        return target + " · " + balls
    }

    private func roleLabel(attack: Bool) -> String {
        attack
            ? NSLocalizedString("douniu_role_attack", value: "攻方", comment: "斗牛：攻方")
            : NSLocalizedString("douniu_role_defense", value: "守方", comment: "斗牛：守方")
    }

    private func benchRoleLabel(index: Int) -> String {
        index == 0
            ? NSLocalizedString("douniu_role_next", value: "下一位", comment: "斗牛：轮休队首")
            : NSLocalizedString("douniu_role_bench", value: "替补", comment: "斗牛：轮休席")
    }

    // MARK: - 取值

    private func name(at playerId: Int) -> String {
        guard playerId - 1 >= 0, playerId - 1 < model.names.count else { return "" }
        return model.names[playerId - 1]
    }

    private func score(at playerId: Int) -> Int {
        guard playerId - 1 >= 0, playerId - 1 < model.scores.count else { return 0 }
        return model.scores[playerId - 1]
    }

    private func elapsedMilliseconds(now: Date) -> Int64 {
        guard model.showTime, model.start > 0 else { return -1 }
        let reference = model.end >= 0 ? model.end : Int64(now.timeIntervalSince1970 * 1_000)
        return max(0, reference - model.start)
    }

    // MARK: - 主体

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            GeometryReader { proxy in
                let wide = proxy.size.width >= proxy.size.height
                let unit = min(proxy.size.width, proxy.size.height)
                let activeWidth = proxy.size.width / (wide ? 2 : 1)
                let activeHeight = proxy.size.height * (model.wheel ? 0.74 : 1) / (wide ? 1 : 2)

                ZStack(alignment: .top) {
                    Color.black.ignoresSafeArea()

                    VStack(spacing: 0) {
                        if wide {
                            HStack(spacing: 0) {
                                seat(
                                    id: model.wheel ? model.defender : 1,
                                    attack: !model.wheel,
                                    wide: wide,
                                    activeWidth: activeWidth,
                                    activeHeight: activeHeight,
                                    unit: unit
                                )
                                seat(
                                    id: model.wheel ? model.attacker : 2,
                                    attack: model.wheel,
                                    wide: wide,
                                    activeWidth: activeWidth,
                                    activeHeight: activeHeight,
                                    unit: unit
                                )
                            }
                        } else {
                            VStack(spacing: 0) {
                                seat(
                                    id: model.wheel ? model.attacker : 1,
                                    attack: true,
                                    wide: wide,
                                    activeWidth: activeWidth,
                                    activeHeight: activeHeight,
                                    unit: unit
                                )
                                seat(
                                    id: model.wheel ? model.defender : 2,
                                    attack: false,
                                    wide: wide,
                                    activeWidth: activeWidth,
                                    activeHeight: activeHeight,
                                    unit: unit
                                )
                            }
                        }

                        if model.wheel {
                            HStack(spacing: 0) {
                                ForEach(Array(model.queue.enumerated()), id: \.offset) { entry in
                                    benchSeat(id: entry.element, index: entry.offset, unit: unit)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: proxy.size.height * 0.26)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    header(unit: unit, now: context.date)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douniu_cast_board")
    }

    // MARK: - 头部胶囊

    private func header(unit: CGFloat, now: Date) -> some View {
        let elapsed = elapsedMilliseconds(now: now)
        let fontSize = max(16, unit * 0.036)
        return HStack(spacing: fontSize * 0.65) {
            Text(headerLabel)
                .font(.system(size: fontSize, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .truncationMode(.tail)

            if elapsed >= 0 {
                Divider()
                    .frame(height: fontSize)
                    .background(Color.white.opacity(0.44))
                Text(ScoreboardMatchClockSession.formatElapsed(Double(elapsed) / 1_000))
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, fontSize * 0.8)
        .padding(.vertical, fontSize * 0.35)
        .background(Color.black.opacity(0.63), in: Capsule())
        .frame(maxWidth: unit * 0.94)
        .padding(.top, max(Theme.xs, unit * 0.02))
    }

    // MARK: - 主区席位

    private func seat(
        id: Int,
        attack: Bool,
        wide: Bool,
        activeWidth: CGFloat,
        activeHeight: CGFloat,
        unit: CGFloat
    ) -> some View {
        let showRole = model.wheel && model.end < 0
        let nameFont = min(activeWidth * 0.105, activeHeight * 0.115)
        let scoreFont = min(activeWidth * 0.43, activeHeight * (wide ? 0.46 : 0.39))
        let topPadding = unit * (wide ? 0.055 : attack ? 0.135 : 0.025)

        return VStack(spacing: unit * (wide ? 0.022 : 0.012)) {
            if showRole {
                Text(roleLabel(attack: attack).uppercased())
                    .font(.system(size: DouniuSeatStyle.roleSize(CGSize(width: activeWidth * (wide ? 2 : 1), height: activeHeight * (wide ? 1 : 2) / 0.74)), weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, unit * 0.025)
                    .padding(.vertical, Theme.Inset.compact)
                    .background(Color.black.opacity(0.26), in: RoundedRectangle(cornerRadius: unit * 0.04))
                    .accessibilityIdentifier("douniu_cast_role_\(id)")
            }

            Text(name(at: id))
                .font(.system(size: nameFont, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: activeWidth * 0.9)

            Text(String(score(at: id)))
                .font(.system(size: scoreFont, weight: .bold))
                .sharedScoreSize(scoreFont)
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: activeWidth * 0.94)
                .accessibilityIdentifier("douniu_cast_score_\(id)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, topPadding)
        .background(DouniuSeatStyle.color(attack ? 0 : 1))
        .accessibilityIdentifier("douniu_cast_player_\(id)")
    }

    // MARK: - 轮休条

    private func benchSeat(id: Int, index: Int, unit: CGFloat) -> some View {
        let showRole = model.end < 0
        return GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let cornerWidth = min(width * 0.28, unit * 0.15)
            let inset = min(width * 0.05, unit * 0.018)
            let narrow = width < unit * 0.5
            VStack(spacing: height * 0.045) {
                Text(name(at: id))
                    .font(.system(size: height * 0.21, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .padding(.horizontal, showRole && !narrow ? cornerWidth + inset : inset)
                Text(String(score(at: id)))
                    .font(.system(size: height * 0.39, weight: .bold))
                    .sharedScoreSize(height * 0.39, tier: .bench)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .accessibilityIdentifier("douniu_cast_score_\(id)")
            }
            .padding(.top, showRole && narrow ? height * 0.18 : 0)
            .frame(width: width, height: height)
            .overlay(alignment: .topLeading) {
                if showRole {
                    Text(benchRoleLabel(index: index).uppercased())
                        .font(.system(size: unit * 0.032, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: narrow ? width - 2 * inset : cornerWidth, alignment: .leading)
                        .padding(inset)
                }
            }
        }
        .background {
            DouniuSeatStyle.color(index == 0 ? 2 : 3)
        }
        .accessibilityIdentifier("douniu_cast_bench_\(id)")
    }
}
