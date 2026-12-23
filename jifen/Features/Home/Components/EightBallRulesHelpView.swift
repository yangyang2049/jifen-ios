import SwiftUI

/// 黑八 Setup 玩法说明：对齐 Android `BilliardsModes.kt` 的 `EightBallRulesDialog`。
/// 只读取打开说明时的 Setup 快照，不修改任何配置；关闭后回到原 Setup 数据。
struct EightBallRulesHelpView: View {
    var mode: String
    var winnerStays: Bool
    var entrantBreaks: Bool
    var deductMiss: Bool
    var five: Bool
    var raceOnly: Bool = false

    @Environment(\.dismiss) private var dismiss

    private var sections: [String] {
        if raceOnly { return ["race"] }
        let all = ["race", "rotation", "three", "doubles"]
        return [mode] + all.filter { $0 != mode }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                    if index > 0 { Divider() }
                    sectionContent(section)
                }
                if !raceOnly {
                    Divider()
                    Text(text("trio_suggest", "规则找茬、提建议、提新玩法"))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
        }
        .background(Theme.backgroundColor)
        .navigationTitle(text("rotation_help", "玩法说明"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(NSLocalizedString("done", comment: "Close rules help")) { dismiss() }
                    .tint(Theme.accentForeground)
                    .accessibilityIdentifier("rotation_guide_close")
            }
        }
        .accessibilityIdentifier("rotation_guide")
        .presentationDetents([.large])
    }

    @ViewBuilder
    private func sectionContent(_ section: String) -> some View {
        switch section {
        case "race":
            raceGuide
        case "rotation":
            rotationGuide
        case "doubles":
            doublesGuide
        default:
            threeGuide
        }
    }

    // MARK: - 黑八 2V2

    private var doublesGuide: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(text("pair_title", "2V2"))
            paragraph(text("pair_guide", "一人一杆，进球后换队友。一人一轮，进球后继续击球。两种玩法未进都换队，球权回来时由队友接打。"))
            subtitle(text("pair_rule", "双打规则"))
            paragraph(text("pair_help", "开球进球不定组，下一次合法进球时选全色或花色。开球犯规通常给对方线后自由球。打黑八前请确认已清完本组。"))
            paragraph(text("pair_call_black_hint", "开启后，清完本方花色球，在击打黑八前先指定袋口。黑八入袋时需确认是否打进指定袋，进错袋本局判负。"))
            paragraph(text("pair_tips", "黄色标出持杆人。点比分记进球，下滑记未进换手。可在右下角菜单撤销或更正持杆人。"))
        }
        .accessibilityIdentifier("pool_help_doubles")
    }

    // MARK: - 抢局

    private var raceGuide: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(text("eight_ball_mode_race", "抢局"))
            paragraph(text(
                "pool_help_race_body",
                "每局结束后，点获胜方的比分加 1 局。谁先达到赛前设定的胜局数，谁就获胜，比赛自动结束。"
            ))
            subtitle(text("pool_help_race_example", "抢 3 举例"))
            paragraph(text(
                "pool_help_race_example_body",
                "不让局时，五局三胜。打到 3 比 0 或 3 比 1 就结束，不用打满五局。打到 2 比 2 时，下一局决胜。"
            ))
            subtitle(text("eight_ball_handicap", "让局"))
            paragraph(text(
                "eight_ball_handicap_help",
                "不让时，双方从 0 比 0 开始。选择让局后，被让的一方带着相应的胜局数开局。让局数必须小于抢局数。\n\n例如，抢 3 时选「左让右」并让 1 局，开局比分为 0 比 1。左方要赢 3 局，右方再赢 2 局就能获胜。"
            ))
        }
        .accessibilityIdentifier("pool_help_race")
    }

    // MARK: - 车轮战

    private var rotationGuide: some View {
        let summary = [
            text(winnerStays ? "rotation_win_stays" : "rotation_loss_stays", winnerStays ? "赢家留台" : "输家留台"),
            text(entrantBreaks ? "rotation_new_breaks" : "rotation_stay_breaks", entrantBreaks ? "新上场者开球" : "留台者开球")
        ].joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 10) {
            heading(text("rotation_title", "三人车轮战"))
            Text(text("rotation_first", "首局　1 号开球 · 2 号上场 · 3 号轮休"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            paragraph(text(
                "rotation_guide",
                "每局两人上场，一人轮休。轮休者的分栏变暗。每局结束，点赢家的分数记 1 胜。"
            ))
            Divider()
            heading(text("rotation_rules", "轮换规则"))
            Text(summary)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            paragraph(text(
                "rotation_guide_next",
                "上一局轮休的人上场，与留台者对打。如两人想继续对局，可在局末弹窗切换「继续对局」，由本局负方开球，轮休者继续等待。"
            ))
            Divider()
            heading(text("rotation_records", "本场记录"))
            paragraph(text(
                "rotation_guide_records",
                "点顶部局次或从右下角菜单查看总计和逐局流水。整场按胜局数排名，轮休不计入出场次数。"
            ))
        }
        .accessibilityIdentifier("pool_help_rotation")
    }

    // MARK: - 三人特色

    private var threeGuide: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(text("trio_mode_title", "三人"))
            if five {
                fiveGuide
                Divider()
                suitGuide
            } else {
                suitGuide
                Divider()
                fiveGuide
            }
        }
        .accessibilityIdentifier("pool_help_three")
    }

    private var fiveGuide: some View {
        VStack(alignment: .leading, spacing: 10) {
            subtitle(text("trio_five", "分组五球"))
            paragraph(text(
                "trio_random_guide",
                "每局打乱 1–15 号球，按球员分成三组。点持杆人名下的球号记进球，已进球会变暗。犯规退球时，选择一颗已进球摆回。"
            ))
            paragraph(text("trio_seat_hint", "1 号打 1–5，2 号打 6–10，3 号打 11–15"))
            paragraph(text(
                "trio_five_guide",
                "每人打自己组的 5 颗，顺序不限。8 号算普通球。进球继续，未进或犯规换手。"
            ))
            paragraph(text(
                "trio_ranking_guide",
                "第一名清完后退出本局，下一位清完的人得第二。按名次给 2 / 1 / 0 或 3 / 1 / 0 分。提前结束只计已确定的名次，同分并列。"
            ))
        }
        .accessibilityIdentifier("pool_help_five")
    }

    private var suitGuide: some View {
        VStack(alignment: .leading, spacing: 10) {
            subtitle(text("trio_suits", "花色计分"))
            rule(text("pool_help_first", "首球定色"), text(
                "trio_suit_guide",
                "开局没进就换人。谁先进球，谁选花色，确认后记 1 分。"
            ))
            rule(text("pool_help_turn", "换手换色"), text(
                "pool_help_turn_body",
                "进球加 1 分，继续打同色。未进或普通犯规，换手换色。白球落袋可选自由球，由下一人先选色再打，之后按新花色轮换。"
            ))
            rule(text("pool_help_penalty", "扣分"), text(
                deductMiss ? "pool_help_miss_cost" : "pool_help_miss_free",
                deductMiss
                    ? "未进球扣 1 分。普通犯规和自由球都可选不扣分、扣 1 分或扣 2 分，分别记住上次选择。"
                    : "未进球不扣分。普通犯规和自由球都可选不扣分、扣 1 分或扣 2 分，分别记住上次选择。"
            ))
            rule(text("trio_black", "黑八"), text(
                "pool_help_black",
                "定色后才能点「黑八」。当前花色没打完时，会先提醒你，可取消或继续记录。"
            ))
            rule(text("pool_help_clear", "一杆清台"), text(
                "pool_help_clear_body",
                "本局首位进球者当杆连进同色 7 颗，再打进黑八。首球前的空杆不影响奖励。"
            ))
            rule(text("pool_help_next_clear", "接续清"), text(
                "pool_help_next_body",
                "首位进球者换手后，只有紧接着上场的人当杆清完另一色 7 颗并打进黑八，才可获得。"
            ))
            rule(text("pool_help_win", "胜负"), text(
                "pool_help_win_body",
                "黑八进袋后结算，本局得分最高者获胜。整场按累计得分排名。"
            ))
        }
        .accessibilityIdentifier("pool_help_suits")
    }

    // MARK: - 样式

    private func heading(_ title: String) -> some View {
        HStack(alignment: .center, spacing: 9) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Theme.primary)
                .frame(width: 4, height: 17)
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func subtitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func paragraph(_ content: String) -> some View {
        Text(content)
            .font(.system(size: 13))
            .lineSpacing(3)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func rule(_ label: String, _ content: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            paragraph(content)
        }
    }

    private func text(_ key: String, _ fallback: String) -> String {
        NSLocalizedString(key, value: fallback, comment: "")
    }
}
