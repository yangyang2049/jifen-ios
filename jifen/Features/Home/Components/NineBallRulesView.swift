import ScoreCore
import SwiftUI

struct NineBallRulesView: View {
    var folk: NineBallChaseConfig = .preset()
    var tournament = NineBallChaseConfig(ruleFamily: .tournament)
    /// Classic (ruleVersion 1) point values for the legacy guide.
    var classic: NineBallChaseConfig? = NineBallChaseConfig(goldenNine: 8)
    /// When opened from a board, the other formats show example values.
    var activeMatchFamily: NineBallSetupFamily? = nil
    var setupFamily: NineBallSetupFamily? = nil
    var isGroupSetup = false
    @Environment(\.dismiss) private var dismiss
    @State private var feedback = false

    var body: some View {
        ScrollView {
            // 对齐鸿蒙 BilliardsRulesHelpPanel：分组 16、组内 10；标题带上下留白，小节标题上留白。
            VStack(alignment: .leading, spacing: Theme.padding) {
                if isGroupSetup {
                    groupSummary
                    helpDivider
                }
                ForEach(Array(orderedFamilies.enumerated()), id: \.offset) { index, family in
                    if index > 0 { helpDivider }
                    guide(for: family)
                }
                helpDivider
                ruleGroup(nineBallText("nine_ball_help_differences", "Differences"), id: "compare") {
                    comparisonRow(nineBallText("nine_ball_folk", "Casual chase"), nineBallText("nine_ball_tournament", "Tournament points"), heading: true)
                    helpDivider
                    comparisonRow(nineBallText("nine_ball_compare_transfer", "Winner gains; payers lose the same amount."), nineBallText("nine_ball_compare_accumulate", "Scorer gains; opponent’s score stays unchanged."))
                    helpDivider
                    comparisonRow(nineBallText("nine_ball_compare_golden", "Separate golden 9; default small gold paid by the breaker."), nineBallText("nine_ball_compare_small", "Legal 9 on the break is small gold; no payer."))
                    helpDivider
                    comparisonRow(nineBallText("nine_ball_compare_folk_foul", "No automatic three-foul loss; optional handoff."), nineBallText("nine_ball_compare_event_foul", "Third foul loses the rack; legal safeties; no handoff."))
                    helpDivider
                    comparisonRow(nineBallText("nine_ball_compare_folk_players", "2–4 individual players"), nineBallText("nine_ball_compare_event_players", "Two-player singles"))
                    paragraph("nine_ball_help_same_points", "The same point numbers do not imply the same rules. Check point transfers versus accumulation, golden 9, fouls and break order.")
                }
            }
            .padding(.top, Theme.Inset.tight)
            .padding(.bottom, Theme.sm)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.bottom, Theme.padding)
        .background(Theme.backgroundColor)
        .navigationTitle(nineBallText("nine_ball_rules_help", "Format guide"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(NSLocalizedString("done", comment: "")) { dismiss() }.tint(Theme.accentForeground) } }
        .navigationDestination(isPresented: $feedback) {
            // 标签随语言切换，避免英文环境下反馈标题仍是中文（沿用 GroupViews 的做法）。
            FeedbackListView(initiallyCreate: true,
                             initialCreateTitle: "#\(nineBallText("nine_ball_rules_title", "Chase"))# ")
        }
        .presentationDetents([.large])
    }
    private var orderedFamilies: [NineBallSetupFamily] {
        let families = NineBallSetupFamily.allCases.filter { !$0.isClassic || classic != nil }
        guard let setupFamily, families.contains(setupFamily) else { return families }
        return [setupFamily] + families.filter { $0 != setupFamily }
    }

    private var groupSummary: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            ForEach(orderedFamilies) { family in
                let players = family == .folk
                    ? nineBallText("nine_ball_compare_folk_players", "2–4 individual players")
                    : nineBallText("nine_ball_compare_event_players", "Two-player singles")
                Text(family.title + " · " + players).font(SetupTokens.systemRowStrong).foregroundStyle(Theme.textPrimary)
                Text(nineBallText("nine_ball_adjust", "Adjust") + " · " + family.pointFields.map(\.title).joined(separator: " / "))
                    .font(SetupTokens.systemDetail)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityIdentifier("nine_ball_group_summary")
    }

    @ViewBuilder
    private func guide(for family: NineBallSetupFamily) -> some View {
        switch family {
        case .classic:
            if let classic {
                ruleGroup(nineBallText("nine_ball_legacy_rules", "Classic"), id: "classic") {
                    paragraph("nine_ball_compare_accumulate", "Scorer gains; opponent’s score stays unchanged.")
                    presetNotice(for: .classic)
                    scores(classic, fields: NineBallSetupFamily.classic.summaryFields)
                    if let rules = classic.penaltyRules {
                        item("nine_ball_penalty_title", "Penalty", penaltyDescription(rules, goldenNine: classic.goldenNine, normalWin: classic.normalWin, classic: true))
                    }
                    paragraph("nine_ball_help_agreement", "These are app presets, not a national standard. Agree on the rules with everyone before starting.")
                }
            }
        case .folk:
            ruleGroup(nineBallText("nine_ball_folk", "Casual chase"), id: "folk") {
                paragraph("nine_ball_help_folk_intro", "Points transfer between players: the winner gains what the others pay. 14710 and 1357 use the same casual rules in this app, with different point values.")
                presetNotice(for: .folk)
                scores(folk, fields: NineBallSetupFamily.folk.summaryFields)
                if let rules = folk.folkRules?.normalized {
                    if rules.enabled {
                        item("nine_ball_folk_rewards", "指定球得分", folkRewardRuleText(rules))
                    }
                    if rules.enabled || rules.hasLimit {
                        item("nine_ball_folk_end", "结束条件", folkLimitRuleText(rules))
                    }
                }
                item("nine_ball_help_wins", "Big gold, small gold and normal wins", String.localizedStringWithFormat(nineBallText("nine_ball_help_folk_wins", "Big gold: the breaker clears the rack; every opponent pays %1$d. Small gold: a qualifying clearance after taking over; the payer pays %2$d. Normal win: one payer pays %3$d, initially the winner’s previous seat. Players confirm the actual payer."), folk.bigGold, folk.smallGold, folk.normalWin))
                paragraph(folk.smallGoldAllPay ? "nine_ball_help_all_pay" : "nine_ball_help_breaker_pay", folk.smallGoldAllPay ? "Small gold: every other player pays." : "Small gold: only this rack’s breaker pays; other players are unchanged.")
                item("nine_ball_golden_nine", "Golden 9", String.localizedStringWithFormat(nineBallText("nine_ball_help_golden", "A legal 9 on the break or a legal combination into the 9 is a separate golden-9 result in this preset. Each opponent pays %d. Its value is configured separately from the four scheme numbers."), folk.goldenNine))
                item("nine_ball_help_fouls_handoff", "Fouls & handoff", String.localizedStringWithFormat(nineBallText("nine_ball_help_folk_fouls", "A foul transfers %d from the offender to the next seat, who receives ball in hand. No extra ball-in-hand points. A handoff selects another player to continue without scoring or ending the rack. This casual preset does not track three-foul losses."), folk.foul))
                paragraph(folk.handoffEnabled ? "nine_ball_help_handoff_on" : "nine_ball_help_handoff_off", folk.handoffEnabled ? "Handoff is enabled." : "Handoff is disabled.")
                if let rules = folk.penaltyRules {
                    item("nine_ball_penalty_title", "Penalty", penaltyDescription(rules, goldenNine: folk.goldenNine, normalWin: folk.normalWin, classic: false))
                }
                if let size = folk.shotBallCount {
                    Text(String.localizedStringWithFormat(
                        nineBallText("nine_ball_shot_mode_hint", "Shot tracking uses a %d-ball rack and records every pot, miss and foul."), size
                    ))
                    .font(SetupTokens.label)
                    .lineSpacing(Theme.xs)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                switch folk.effectiveFolkBreakRule {
                case .winner:
                    item("nine_ball_help_next_break", "Next break", NineBallFolkBreakRule.winner.title)
                case .next:
                    item("nine_ball_help_next_break", "Next break", nineBallText("nine_ball_help_folk_break_next", "After any winning result, the next seat after the winner breaks."))
                case .goldOnly:
                    item("nine_ball_help_next_break", "Next break", nineBallText("nine_ball_help_folk_break_retain", "After a normal win or small gold, the next seat after the winner breaks. After big gold or golden 9, the winner breaks again."))
                }
                paragraph("nine_ball_help_agreement", "These are app presets, not a national standard. Agree on the rules with everyone before starting.")
            }
        case .tournament:
            ruleGroup(nineBallText("nine_ball_tournament", "Tournament points"), id: "tournament") {
                paragraph("nine_ball_help_tournament_intro", "Two players accumulate points independently. Scoring does not deduct points from the opponent. Losing a rack does not mean losing the match.")
                presetNotice(for: .tournament)
                scores(tournament, fields: NineBallSetupFamily.tournament.summaryFields)
                item("nine_ball_help_wins", "Big gold, small gold and normal wins", String.localizedStringWithFormat(nineBallText("nine_ball_help_event_wins", "Big gold (%1$d): the breaker runs out. Small gold (%2$d): includes a legal 9 on the break, all nine object balls pocketed on the break, or a continuous break-and-combination into the 9 after potting on the break. Away from the break, a runout from a table still containing the 1 and 9 qualifies; a combination during that runout does not. Other legal wins score %3$d."), tournament.bigGold, tournament.smallGold, tournament.normalWin))
                item("nine_ball_help_break_nine", "9 on the break", nineBallText("nine_ball_help_event_nine", "A legal 9 on the break scores small gold. There is no separate golden-9 category. If the break also contains a foul, spot the 9 and apply the foul; the opponent has ball in hand."))
                item("nine_ball_third_foul", "Third-foul loss", String.localizedStringWithFormat(nineBallText("nine_ball_help_event_fouls", "For each player, count fouls within the same rack, not necessarily consecutively. The first two give the opponent %1$d each. The third gives %2$d and loses the rack. Do not add another foul or normal-win award. Three fouls therefore award %3$d in total. Clear both counts at the next rack."), tournament.foul, tournament.thirdFoul, 2 * tournament.foul + tournament.thirdFoul))
                item("nine_ball_help_defense_break", "Safety & break order", nineBallText("nine_ball_help_event_defense", "Legal safeties are allowed and do not score separately. There is no casual handoff action. A third-foul loss gives the rack to the opponent."))
                paragraph(tournament.breakRule == .winner ? "nine_ball_winner_breaks" : "nine_ball_alternate_breaks", tournament.breakRule == .winner ? "Winner breaks" : "Alternate breaks")
                item("nine_ball_total_racks", "Total racks", String.localizedStringWithFormat(nineBallText("nine_ball_help_event_racks", "Play %d total racks, not a race to that many wins. Higher points win; ties continue into extra racks. After a rack, finish early only if the trailing player cannot tie even using the remaining racks’ maximum points, including foul awards and custom values."), tournament.totalRacks))
                item("nine_ball_help_source", "Rule reference", nineBallText("nine_ball_help_source_body", "This scoring example references the Duya Legends Chinese Nine-ball Standard Rules dated 16 October 2025. Break order, rack count and supplements depend on the event."))
            }
        }
    }

    private var helpDivider: some View {
        Rectangle()
            .fill(Theme.textSecondary.opacity(0.14))
            .frame(height: SetupTokens.dividerHeight)
            .padding(.vertical, Theme.xs)
    }
    private func ruleGroup<Content: View>(_ title: String, id: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SetupTokens.controlInset) {
            HStack(alignment: .center, spacing: Theme.Inset.row) {
                RoundedRectangle(cornerRadius: SetupTokens.tight, style: .continuous)
                    .fill(Theme.accentColor)
                    .frame(width: Theme.xs, height: Theme.Inset.panelBottom)
                Text(title)
                    .font(SetupTokens.rulesHeading)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, Theme.Inset.small)
            .padding(.bottom, Theme.Inset.tight)
            content()
            if AppFeatureFlags.feedbackEntryEnabled {
                helpDivider
                Button { feedback = true } label: {
                    HStack {
                        Text(nineBallText("nine_ball_feedback_prompt", "Found a problem or have an idea?")).foregroundStyle(Theme.textSecondary)
                        Spacer(minLength: 8)
                        Text(nineBallText("nine_ball_feedback_action", "Send feedback")).foregroundStyle(Theme.accentForeground)
                        Image(systemName: "chevron.right").foregroundStyle(Theme.accentForeground)
                    }.font(SetupTokens.row).frame(minHeight: SetupDialogFieldMetrics.numberSize)
                }.buttonStyle(.plain).accessibilityIdentifier("nine_ball_feedback_\(id)")
            }
        }.accessibilityIdentifier("nine_ball_help_\(id)")
    }
    @ViewBuilder private func presetNotice(for family: NineBallSetupFamily) -> some View {
        if let activeMatchFamily, activeMatchFamily != family {
            paragraph("nine_ball_help_preset_values", "Preset example; values are not from the current match.")
        }
    }
    private func paragraph(_ key: String, _ fallback: String) -> some View {
        Text(nineBallText(key, fallback))
            .font(SetupTokens.label)
            .lineSpacing(Theme.xs)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
    private func item(_ key: String, _ fallback: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: SetupTokens.controlInset) {
            Text(nineBallText(key, fallback))
                .font(SetupTokens.rulesSubheading)
                .foregroundStyle(Theme.accentForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Inset.control)
            Text(text)
                .font(SetupTokens.label)
                .lineSpacing(Theme.xs)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    private func scores(_ config: NineBallChaseConfig, fields: [NineBallPointField]) -> some View {
        HStack(alignment: .top, spacing: Theme.xs) {
            ForEach(fields) { field in
                VStack(spacing: SetupTokens.compact) {
                    Text(String(config[keyPath: field.keyPath])).font(SetupTokens.exampleScore).foregroundStyle(Theme.textPrimary).monospacedDigit()
                    Text(field.title)
                        .font(SetupTokens.micro)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(SetupTokens.labelFit)
                }.frame(maxWidth: .infinity)
            }
        }.padding(Theme.Inset.control)
            .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }
    private func penaltyDescription(_ rules: NineBallPenaltyRules, goldenNine: Int, normalWin: Int, classic: Bool) -> String {
        var parts = [NineBallPenaltyStrings.enabled]
        if rules.black {
            let amount = rules.blackAmount(goldenNine: goldenNine, normalWin: normalWin)
            parts.append("\(NineBallPenaltyStrings.black) \(amount)")
            parts.append(NineBallPenaltyStrings.receiverTitle(rules.receiver))
        } else {
            parts.append("\(NineBallPenaltyStrings.black) \(NineBallPenaltyStrings.disabled)")
        }
        if !classic {
            if rules.blackGold {
                parts.append("\(NineBallPenaltyStrings.gold) \(rules.goldAmount(normalWin: normalWin))")
                parts.append(NineBallPenaltyStrings.receiverTitle(rules.blackGoldReceiver))
            } else {
                parts.append("\(NineBallPenaltyStrings.gold) \(NineBallPenaltyStrings.disabled)")
            }
        }
        let presets = NineBallPenaltyPresetStore.shared.load(classic: classic).map(\.name)
        if !presets.isEmpty { parts.append(presets.joined(separator: " / ")) }
        return parts.joined(separator: " · ")
    }
    /// 指定球得分规则说明：奖励球与分值、支付方式、开球计分与逐杆/简易计分差异。
    private func folkRewardRuleText(_ rules: NineBallFolkRules) -> String {
        let balls = rules.rewardNumbers(size: NineBallShotRules.normalizedSize(folk.shotBallCount))
        let detail = balls.map { "\($0) +\(rules.point(for: $0))" }.joined(separator: " · ")
        var parts: [String] = [String(
            format: nineBallText("nine_ball_folk_rules_balls_format", "指定球 %@：每颗球每局只奖一次，犯规不奖。"),
            detail
        )]
        parts.append(rules.allPay
            ? nineBallText("nine_ball_folk_rules_allpay", "奖励由其余每人按分值支付。")
            : nineBallText("nine_ball_folk_rules_prevpay", "奖励由上家按分值支付。"))
        if folk.shotBallCount != nil {
            parts.append(rules.opening
                ? nineBallText("nine_ball_folk_rules_opening", "开球打进指定球也有奖励。")
                : nineBallText("nine_ball_folk_rules_no_opening", "开球打进指定球不奖励。"))
        } else {
            parts.append(nineBallText("nine_ball_folk_quick_note", "每颗球每局只记一次。9 号球奖励随胜局自动计入。"))
        }
        return parts.joined()
    }

    /// 结束条件说明：目标净分 / 总盘数，均未设置时为不限、手动结束比赛。
    private func folkLimitRuleText(_ rules: NineBallFolkRules) -> String {
        var parts: [String] = []
        if rules.target > 0 {
            parts.append(String(format: nineBallText("nine_ball_folk_target_format", "目标 %d 分"), rules.target))
        }
        if rules.rackLimit > 0 {
            parts.append(String(format: nineBallText("nine_ball_folk_racks_format", "%d 局"), rules.rackLimit))
        }
        if rules.timeLimitMinutes > 0 {
            parts.append(String(format: nineBallText("nine_ball_folk_time_format", "%d 分钟"), rules.timeLimitMinutes))
        }
        guard !parts.isEmpty else {
            return nineBallText("nine_ball_folk_hint_free", "不限，需手动结束比赛。")
        }
        return String(
            format: nineBallText("nine_ball_folk_rules_end_format", "达到任一上限即结束（%@）。每局结束后核对累计净分和总局数。"),
            parts.joined(separator: " · ")
        )
    }

    private func comparisonRow(_ left: String, _ right: String, heading: Bool = false) -> some View {
        HStack(alignment: .top, spacing: Theme.spacing) {
            Text(left).frame(maxWidth: .infinity, alignment: .leading)
            Text(right).frame(maxWidth: .infinity, alignment: .leading)
        }.font(heading ? SetupTokens.rulesSubheading : SetupTokens.label).foregroundStyle(heading ? Theme.textPrimary : Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
