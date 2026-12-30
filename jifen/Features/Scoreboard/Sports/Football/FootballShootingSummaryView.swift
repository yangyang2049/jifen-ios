import ScoreCore
import SwiftUI

/// 足球射门训练结算面板：未进/进球两栏 + 射门数与进球率，自由模式附四类分项表。
/// 对齐鸿蒙 `FootballShootingSummaryDialog.ets`；固定深色外观，不拦截底层分区以外的操作。
struct FootballShootingSummaryView: View {
    let counts: FootballShootingTrainingCounts
    let mode: FootballShootingMode

    var onRestart: () -> Void
    var onRecords: () -> Void
    var onShare: () -> Void
    var onExit: () -> Void

    private var missLabel: String {
        NSLocalizedString("football_shooting_miss", value: "未进", comment: "")
    }

    private var madeLabel: String {
        NSLocalizedString("football_shooting_made", value: "进球", comment: "")
    }

    private var rateText: String {
        "\(counts.percentage)%"
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView(.vertical, showsIndicators: false) {
                content
            }
        }
        .frame(maxWidth: 480)
        .background(Theme.scoreboardDialogSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(Theme.lg)
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: Theme.md) {
                Text(NSLocalizedString(
                    "football_shooting_summary_title",
                    value: "训练统计",
                    comment: ""
                ))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .center)

                HStack(spacing: Theme.sm) {
                    summaryCell(
                        value: "\(counts.totalMiss)",
                        label: missLabel,
                        background: Color(hex: "#B93B3B")
                    )
                    summaryCell(
                        value: "\(counts.totalMade)",
                        label: madeLabel,
                        background: Color(hex: "#2F9E4F")
                    )
                }

                HStack(spacing: Theme.lg) {
                    metric(
                        label: NSLocalizedString("football_shooting_summary_shots", value: "射门", comment: ""),
                        value: "\(counts.totalShots)"
                    )
                    metric(
                        label: NSLocalizedString("football_shooting_summary_rate", value: "进球率", comment: ""),
                        value: rateText
                    )
                }

                if mode.isFree {
                    breakdownTable
                }

                VStack(spacing: Theme.sm) {
                    HStack(spacing: Theme.sm) {
                        secondaryButton(
                            title: NSLocalizedString("football_shooting_summary_records", value: "查看记录", comment: ""),
                            action: onRecords
                        )
                        secondaryButton(
                            title: NSLocalizedString("football_shooting_summary_share", value: "分享", comment: ""),
                            action: onShare
                        )
                    }
                    HStack(spacing: Theme.sm) {
                        secondaryButton(
                            title: NSLocalizedString("football_shooting_summary_exit", value: "退出", comment: ""),
                            action: onExit
                        )
                        Button(action: onRestart) {
                            Text(NSLocalizedString("football_shooting_summary_restart", value: "再练一次", comment: ""))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Theme.primary)
                        }
                        .buttonStyle(.plain)
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(Theme.lg)
    }

    private func summaryCell(value: String, label: String, background: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.spacing)
        .background(background, in: RoundedRectangle(cornerRadius: 12))
    }

    private func metric(label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.6))
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
        }
    }

    private var breakdownTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(NSLocalizedString("football_shooting_summary_type", value: "类型", comment: ""))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(NSLocalizedString("football_shooting_summary_shots_col", value: "射门", comment: ""))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity)
                Text(NSLocalizedString("football_shooting_summary_goals_col", value: "进球", comment: ""))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity)
                Text(NSLocalizedString("football_shooting_summary_rate_col", value: "进球率", comment: ""))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, Theme.sm)
            .overlay(Rectangle().fill(.white.opacity(0.08)).frame(height: 1), alignment: .bottom)

            ForEach(FootballShootingCategory.fixedOrder, id: \.self) { category in
                let shots = counts.categoryShots(category)
                let made = counts.categoryMade(category)
                let rateText = shots > 0 ? "\(counts.categoryPercentage(category))%" : "—"
                HStack(spacing: 6) {
                    Text(categoryLabel(category))
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineLimit(1)
                    Text("\(shots)")
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                    Text("\(made)")
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                    Text(rateText)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                }
                .padding(.vertical, Theme.sm)
                .overlay(Rectangle().fill(.white.opacity(0.08)).frame(height: 1), alignment: .bottom)
            }
        }
    }

    private func secondaryButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Theme.scoreboardDialogControl, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func categoryLabel(_ category: FootballShootingCategory) -> String {
        let mapped: FootballShootingMode
        switch category {
        case .penalty: mapped = .penalty
        case .freeKick: mapped = .freeKick
        case .inside: mapped = .inside
        case .outside: mapped = .outside
        }
        return FootballShootingModeDisplay.label(for: mapped)
    }
}
