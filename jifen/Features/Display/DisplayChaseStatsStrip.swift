import SwiftUI

extension ScoreboardDisplayState {
    /// 对齐安卓 buildNineBallChaseStats：优先 chasePlayerCounts[玩家]，2 人局回退 left/right。
    func displayChaseCounts(playerIndex: Int) -> [Int] {
        guard let sportState = sportState else { return [] }
        func displayOrder(_ counts: [Int]) -> [Int] {
            guard let version = sportInt("chaseRuleVersion"), (2...3).contains(version) else { return counts }
            var indices = [0, 1, 2, 3, 6, 5]
            if version == 3 {
                if case .string("tournament")? = sportState["chaseRuleFamily"] { indices = [0, 1, 3, 5] }
                else if case .boolean(false)? = sportState["chaseHandoffEnabled"] { indices = [0, 1, 2, 3, 5] }
            }
            return indices.map { counts.indices.contains($0) ? counts[$0] : 0 }
        }
        if case .integersArrays(let rows)? = sportState["chasePlayerCounts"] {
            if rows.indices.contains(playerIndex) { return displayOrder(rows[playerIndex]) }
        }
        let fallbackKey = playerIndex == 0 ? "chaseLeftCounts" : "chaseRightCounts"
        if case .integers(let counts)? = sportState[fallbackKey] {
            return displayOrder(counts)
        }
        return []
    }

    /// v2 追分才返回本局开球人（逻辑玩家索引）；旧版对局与缺失字段一律无标记。
    func displayChaseBreakerIndex() -> Int? {
        guard let version = sportInt("chaseRuleVersion"), (2...3).contains(version) else { return nil }
        let breaker = sportInt("chaseBreakerPlayer") ?? 0
        return breaker >= 0 ? breaker : nil
    }
}

extension ScoreboardExternalLiveView {
    /// Display order is 大金/小金/黄金9/普胜/让杆/犯规. Stored v2 handoff counts keep index 6.
    static func displayChaseChalkLabel(forIndex index: Int, categoryCount: Int = 6) -> String {
        let indices = categoryCount == 4 ? [0, 1, 3, 5] : categoryCount == 5 ? [0, 1, 2, 3, 5] : [0, 1, 2, 3, 4, 5]
        guard indices.indices.contains(index) else { return "" }
        let index = indices[index]
        let keys = [
            "chase_chalk_big",
            "chase_chalk_small",
            "chase_chalk_golden",
            "chase_chalk_normal",
            "chase_chalk_ball_in_hand",
            "chase_chalk_foul"
        ]
        guard keys.indices.contains(index) else { return "" }
        let values = ["大", "小", "九", "胜", "让", "犯"]
        return NSLocalizedString(keys[index], value: values[index], comment: "")
    }
}

/// 本局开球球杆标记（投屏/同步端）：v2 追分每个面板预留同一图标位，仅开球人一侧显示。
struct DisplayBreakerCueMark: View {
    let visible: Bool
    let height: CGFloat
    let color: Color

    var body: some View {
        Image("ic_snooker_cue")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: height, height: height)
            .foregroundStyle(color)
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(true)
    }
}

/// 追分粉笔条（对齐安卓 ChaseStatsStrip：黑 28% 底、SpaceEvenly 六列、
/// 标签白 72% 10*scale、数值白 Bold 15*scale，用比分字体）。
struct DisplayChaseStatsStrip: View {
    /// 双方和多人两种版式共用追分带高度。同步显示端保留原始高度。
    static func height(viewport: CGSize, projection: ScoreboardExternalProjection) -> CGFloat {
        guard projection.isLocalProjection else { return 54 }
        let uiScale = (min(viewport.width, viewport.height) / 360).displayClamped(1.5, 2)
        return (54 * uiScale).displayClamped(54, 92)
    }

    let stats: [Int]
    let bandHeight: CGFloat
    var fontCode: String = ""
    var scoreboardLabels: [String] = []

    var body: some View {
        let scale = (bandHeight / 54).displayClamped(1, 2)
        return HStack(spacing: 0) {
            ForEach(stats.indices, id: \.self) { index in
                VStack(spacing: 0) {
                    Text(ScoreboardExternalLiveView.displayChaseChalkLabel(forIndex: index, categoryCount: stats.count))
                        .font(.system(size: (scoreboardLabels.isEmpty ? 10 : 12) * scale))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("\(stats[index])")
                        .font(displayScoreFont(size: 15 * scale))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(scoreboardLabels.indices.contains(index) ? scoreboardLabels[index]
                    : ScoreboardExternalLiveView.displayChaseChalkLabel(forIndex: index, categoryCount: stats.count)))
                .accessibilityValue(String(stats[index]))
            }
        }
        .padding(.horizontal, 6 * scale)
        .padding(.vertical, 5 * scale)
        .frame(height: bandHeight)
        .frame(maxWidth: .infinity)
        .background(scoreboardLabels.isEmpty ? Color.black.opacity(0.28) : BilliardsScoreboardPalette.dock)
        .clipped()
    }

    private func displayScoreFont(size: CGFloat) -> Font {
        guard !fontCode.isEmpty, let font = ScoreboardFont(displayCode: fontCode) else {
            return .system(size: size, weight: .bold)
        }
        return font.swiftUIFont(size: size, weight: .bold)
    }
}
