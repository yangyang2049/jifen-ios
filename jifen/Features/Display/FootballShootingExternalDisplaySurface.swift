import Foundation
import SwiftUI
import ScoreCore

/// 足球射门训练外接屏投屏版式（对齐鸿蒙 `FootballShootingGridDisplayHost`）。
///
/// - 固定模式（点球 / 任意球 / 禁区内 / 禁区外）：左右两区，左未进红 `#B93B3B`、右进球绿 `#2F9E4F`；
///   左大数字取 `displayScore(forVisualIndex: 0)`，右取 `visualIndex 1`，标签取 `team_0` / `team_1` 名称。
/// - 自由模式：上下两行（上红未进、下绿进球），每行四列对应 `.fixedOrder` 四类，格间 1px 半透明白线；
///   类别徽标压在上下交界线（白底、`#242428` 字），徽标层不响应点击。
/// - 顶部居中半透明黑底模式徽标；底部居中统计胶囊（总射门数 │ 进球率%）。不渲染任何本机操作按钮。
struct DisplayFootballShootingSurface: View {
    let state: ScoreboardDisplayState
    let viewport: CGSize

    // MARK: - 状态解析

    var mode: FootballShootingMode {
        FootballShootingMode(rawValue: state.sportString(FootballShootingSportState.mode) ?? "") ?? .penalty
    }

    var counts: FootballShootingTrainingCounts {
        FootballShootingSportState.counts(from: { state.sportInt($0) })
    }

    /// 展示窗口可能是扩展屏（1080p）或手机横屏，统一按短边缩放浮层间距。
    var chrome: CGFloat {
        DisplayTypographyResolver.chromeScale(for: viewport)
    }

    // MARK: - 字号（随 viewport 短边 / chromeScale 缩放）

    func clampedFont(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(value, low), high)
    }

    var scoreFontSize: CGFloat {
        clampedFont(min(viewport.height * 0.30, viewport.width * 0.15), 44, 220)
    }

    var cellFontSize: CGFloat {
        clampedFont(min(viewport.height * 0.24, viewport.width * 0.10), 30, 170)
    }

    var labelFontSize: CGFloat {
        clampedFont(viewport.height * 0.05, 16, 46)
    }

    var badgeFontSize: CGFloat {
        clampedFont(viewport.height * 0.045, 15, 40)
    }

    var pillLabelFontSize: CGFloat {
        clampedFont(viewport.height * 0.032, 12, 24)
    }

    var pillValueFontSize: CGFloat {
        clampedFont(viewport.height * 0.04, 15, 30)
    }

    var body: some View {
        ZStack {
            if mode.isFree {
                VStack(spacing: 0) {
                    freeZone(made: false)
                    freeZone(made: true)
                }
                freeCategoryBadges
            } else {
                HStack(spacing: 0) {
                    fixedPanel(made: false)
                    fixedPanel(made: true)
                }
            }

            topBadge
            statsPill
        }
    }

    // MARK: - 固定模式：左右两区

    func fixedPanel(made: Bool) -> some View {
        let category = mode.fixedCategory ?? .penalty
        let count = counts.count(category: category, made: made)
        let scoreText = sideScore(made: made, fallbackCount: count)
        let label = sideLabel(made: made)

        return ZStack {
            Color(hex: made ? "#2F9E4F" : "#B93B3B")
            VStack(spacing: 8 * chrome) {
                Text(scoreText)
                    .font(.system(size: scoreFontSize, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.3)
                    .lineLimit(1)
                    .padding(.horizontal, 12 * chrome)
                Text(label)
                    .font(.system(size: labelFontSize, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 左未进 visualIndex 0 / 右进球 visualIndex 1；展示分为 0 时回退该类别计数。
    func sideScore(made: Bool, fallbackCount: Int) -> String {
        let text = state.displayScore(forVisualIndex: made ? 1 : 0)
        return text == "0" ? "\(fallbackCount)" : text
    }

    func sideLabel(made: Bool) -> String {
        let teamID = made ? "team_1" : "team_0"
        let fallback = NSLocalizedString(
            made ? "football_shooting_made" : "football_shooting_miss",
            value: made ? "进球" : "未进",
            comment: "Football shooting result side"
        )
        return state.teams.first(where: { $0.id == teamID })?.name ?? fallback
    }

    // MARK: - 自由模式：上下两行四列

    func freeZone(made: Bool) -> some View {
        ZStack {
            Color(hex: made ? "#2F9E4F" : "#B93B3B")
            HStack(spacing: 0) {
                ForEach(Array(FootballShootingCategory.fixedOrder.enumerated()), id: \.element.id) { index, category in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 1)
                    }
                    Text("\(counts.count(category: category, made: made))")
                        .font(.system(size: cellFontSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 四个类别徽标压在上下两块色区的交界处；整层不响应点击。
    var freeCategoryBadges: some View {
        HStack(spacing: 0) {
            ForEach(FootballShootingCategory.fixedOrder, id: \.id) { category in
                Text(categoryLabel(category))
                    .font(.system(size: badgeFontSize, weight: .bold))
                    .foregroundStyle(Color(hex: "#242428"))
                    .padding(.horizontal, 10 * chrome)
                    .padding(.vertical, 5 * chrome)
                    .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 8 * chrome))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .allowsHitTesting(false)
    }

    func categoryLabel(_ category: FootballShootingCategory) -> String {
        let mode: FootballShootingMode
        switch category {
        case .penalty: mode = .penalty
        case .freeKick: mode = .freeKick
        case .inside: mode = .inside
        case .outside: mode = .outside
        }
        return FootballShootingModeDisplay.label(for: mode)
    }

    // MARK: - 顶部模式徽标

    var topBadge: some View {
        let text = modeTitle
        return Group {
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: labelFontSize * 0.9, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14 * chrome)
                    .padding(.vertical, 7 * chrome)
                    .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 14 * chrome))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 14 * chrome)
                    .allowsHitTesting(false)
            }
        }
    }

    /// 对齐鸿蒙 `modeTitle()`：自由模式进行中不显示顶部模式文字；仅结束时提示“已结束”。
    var modeTitle: String {
        if mode.isFree {
            return state.result?.ended == true
                ? NSLocalizedString(
                    "football_shooting_display_ended",
                    value: "已结束",
                    comment: "Football shooting ended"
                )
                : ""
        }
        var segments: [String] = [FootballShootingModeDisplay.label(for: mode)]
        if state.result?.ended == true {
            segments.append(NSLocalizedString(
                "football_shooting_display_ended",
                value: "已结束",
                comment: "Football shooting ended"
            ))
        }
        return segments.joined(separator: " · ")
    }

    // MARK: - 底部统计胶囊

    var statsPill: some View {
        HStack(spacing: 12 * chrome) {
            statSegment(
                label: NSLocalizedString("football_shooting_stat_shots", value: "射门", comment: "Football shooting total shots"),
                value: "\(counts.totalShots)"
            )
            Rectangle()
                .fill(Color.white.opacity(0.22))
                .frame(width: 1, height: pillValueFontSize * 1.6)
            statSegment(
                label: NSLocalizedString("football_shooting_stat_rate", value: "进球率", comment: "Football shooting goal rate"),
                value: "\(counts.percentage)%"
            )
        }
        .padding(.horizontal, 18 * chrome)
        .padding(.vertical, 8 * chrome)
        .background(
            Color(red: 16 / 255, green: 16 / 255, blue: 18 / 255).opacity(0.72),
            in: RoundedRectangle(cornerRadius: 12 * chrome)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 18 * chrome)
        .allowsHitTesting(false)
    }

    func statSegment(label: String, value: String) -> some View {
        HStack(spacing: 6 * chrome) {
            Text(label)
                .font(.system(size: pillLabelFontSize, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Text(value)
                .font(.system(size: pillValueFontSize, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}
