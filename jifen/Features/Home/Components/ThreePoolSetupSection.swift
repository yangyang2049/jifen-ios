import ScoreCore
import SwiftUI

/// 三人台球 Setup 配置段：玩法模式（抢局 / 车轮战 / 三人特色）、三人黑八分组/收局/犯规/清台奖励/开球，
/// 车轮战留台/开球规则。对齐 Android `BilliardsModes.kt` / `BilliardsSetupComponents.kt`
/// 与 Harmony `BilliardsThreePlayerSection.ets`。
struct ThreePoolSetupSection: View {
    @Binding var draft: SportsSetupDraft
    @State private var showBonus = false

    private var mode: String { draft.billiardsMode }

    var body: some View {
        VStack(spacing: 16) {
            modeSegment
            if mode == "three" { familySegment }
            if mode != "race" { namesSection }
            if mode == "rotation" { rotationRulesSection }
            else if mode == "three" { threeRulesSection }
        }
    }

    // MARK: - 玩法模式

    private var modeSegment: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("trio_mode_title", value: "三人特色", comment: "Three-player pool mode title"))
                .settingsLabelStyle()
            HStack(spacing: Theme.sm) {
                modeChip("race", NSLocalizedString("eight_ball_mode_race", value: "抢局", comment: "Eight-ball race label"))
                modeChip("rotation", NSLocalizedString("rotation_title_short", value: "车轮战", comment: "Rotation mode label"))
                modeChip("three", NSLocalizedString("trio_mode_title", value: "三人特色", comment: "Three-player pool mode label"))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func modeChip(_ value: String, _ title: String) -> some View {
        let selected = mode == value
        return Button {
            draft.billiardsMode = value
        } label: {
            Text(title)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: Theme.sm))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 三人特色下的计分族切换：分组五球 / 花色计分。
    private var familySegment: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: Theme.sm) {
                familyChip(true, NSLocalizedString("trio_five", value: "分组五球", comment: "Five-ball group rule"))
                familyChip(false, NSLocalizedString("trio_suits", value: "花色计分", comment: "Suit scoring rule"))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func familyChip(_ five: Bool, _ title: String) -> some View {
        let selected = draft.threeEightFive == five
        return Button {
            draft.threeEightFive = five
            showBonus = false
        } label: {
            Text(title)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: Theme.sm))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - 玩家名

    private var namesSection: some View {
        let defaults = DefaultParticipantNames.resolve(for: .eightBall)
        let thirdPlaceholder = DefaultParticipantNames.numberedPlayer(3)
        return HStack(spacing: Theme.sm) {
            if mode == "race" {
                nameField(defaults.left, text: $draft.team1Name)
                Text(NSLocalizedString("vs_separator", value: " vs ", comment: "Versus separator"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
                nameField(defaults.right, text: $draft.team2Name)
            } else {
                nameField(defaults.left, text: $draft.team1Name)
                nameField(defaults.right, text: $draft.team2Name)
                nameField(thirdPlaceholder, text: $draft.team3Name)
            }
        }
    }

    private func nameField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            .foregroundColor(Theme.textPrimary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.sm)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Theme.dialogControlBackground)
            .cornerRadius(Theme.sm)
    }

    // MARK: - 车轮战规则

    private var rotationRulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(NSLocalizedString("rotation_first", value: "首局　1 号开球 · 2 号上场 · 3 号轮休", comment: "Rotation first lineup hint"))
                .settingsLabelStyle()
            optionRow(
                title: NSLocalizedString("rotation_stay_rule", value: "留台规则", comment: "Rotation stay rule title"),
                options: [
                    (true, NSLocalizedString("rotation_win_stays", value: "赢家留台", comment: "Winner stays")),
                    (false, NSLocalizedString("rotation_loss_stays", value: "输家留台", comment: "Loser stays"))
                ],
                selection: $draft.billiardsRotationWinnerStays
            )
            optionRow(
                title: NSLocalizedString("rotation_break_rule", value: "后续开球", comment: "Rotation break rule title"),
                options: [
                    (true, NSLocalizedString("rotation_new_breaks", value: "新上场者开球", comment: "New player breaks")),
                    (false, NSLocalizedString("rotation_stay_breaks", value: "留台者开球", comment: "Stayer breaks"))
                ],
                selection: $draft.billiardsRotationEntrantBreaks
            )
        }
    }

    // MARK: - 三人黑八规则

    private var threeRulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(threeHint).settingsLabelStyle()

            if draft.threeEightFive {
                fiveGroupingRow
                optionRow(
                    title: NSLocalizedString("trio_end_rule", value: "收局方式", comment: "Three-eight finish rule title"),
                    options: [
                        (false, NSLocalizedString("trio_only", value: "只决第一", comment: "Play for first only")),
                        (true, NSLocalizedString("trio_second", value: "继续争第二", comment: "Play for second"))
                    ],
                    selection: $draft.threeEightPlayForSecond
                )
                if draft.threeEightPlayForSecond {
                    awardRow
                }
                optionRow(
                    title: NSLocalizedString("trio_foul", value: "犯规", comment: "Foul rule title"),
                    options: [
                        (false, NSLocalizedString("trio_pass", value: "只换手", comment: "Pass turn only")),
                        (true, NSLocalizedString("trio_return", value: "退一球", comment: "Respot one ball"))
                    ],
                    selection: $draft.threeEightReturnBall
                )
            } else {
                missPenaltyRow
                bonusSection
            }

            optionRow(
                title: NSLocalizedString("rotation_break_rule", value: "后续开球", comment: "Break rule title"),
                options: [
                    (true, NSLocalizedString("trio_winner", value: "胜者开球", comment: "Winner breaks")),
                    (false, NSLocalizedString("trio_cycle", value: "轮流开球", comment: "Break in order"))
                ],
                selection: $draft.threeEightWinnerBreaks
            )
        }
    }

    /// 当前分组方式对应的说明文字。
    private var threeHint: String {
        if !draft.threeEightFive {
            return NSLocalizedString("trio_suit_hint", value: "首球定色，换手换色", comment: "Suit rule hint")
        }
        if draft.threeEightRandomGroups {
            return NSLocalizedString("trio_random_hint", value: "每局公开抽球，每人 5 颗，球号不重复", comment: "Random draw hint")
        }
        if draft.threeEightAssignBySeat {
            return NSLocalizedString("trio_seat_hint", value: "1 号打 1–5，2 号打 6–10，3 号打 11–15", comment: "Seat grouping hint")
        }
        return NSLocalizedString("trio_five_hint", value: "先打进自己组的 5 颗获胜", comment: "Five-ball win hint")
    }

    /// 分组方式：随机分组 / 首球定组 / 按顺序分组。
    private var allocation: String {
        if draft.threeEightRandomGroups { return "random" }
        if draft.threeEightAssignBySeat { return "seat" }
        return "firstPot"
    }

    private func selectAllocation(_ value: String) {
        draft.threeEightRandomGroups = value == "random"
        draft.threeEightAssignBySeat = value == "seat"
    }

    private var fiveGroupingRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(NSLocalizedString("trio_allocation", value: "分组方式", comment: "Grouping title"))
                .settingsLabelStyle()
            HStack(spacing: Theme.sm) {
                allocationChip("random", NSLocalizedString("trio_random", value: "随机分组", comment: "Random draw"))
                allocationChip("firstPot", NSLocalizedString("trio_first_pot", value: "首球定组", comment: "First pot sets group"))
                allocationChip("seat", NSLocalizedString("trio_seat", value: "按顺序分组", comment: "Group by seat"))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func allocationChip(_ value: String, _ title: String) -> some View {
        let selected = allocation == value
        return Button {
            selectAllocation(value)
        } label: {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: Theme.sm))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 名次积分：2 / 1 / 0 或 3 / 1 / 0。
    private var awardRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(NSLocalizedString("trio_award", value: "名次积分", comment: "Rank points title"))
                .settingsLabelStyle()
            HStack(spacing: Theme.sm) {
                awardChip(2, NSLocalizedString("trio_two", value: "2 / 1 / 0", comment: "2/1/0 points"))
                awardChip(3, NSLocalizedString("trio_three", value: "3 / 1 / 0", comment: "3/1/0 points"))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func awardChip(_ points: Int, _ title: String) -> some View {
        let selected = draft.threeEightFirstPoints == points
        return Button {
            draft.threeEightFirstPoints = points
        } label: {
            Text(title)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: Theme.sm))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 未进球扣 1 分（花色计分）。
    private var missPenaltyRow: some View {
        Toggle(isOn: $draft.threeEightDeductMiss) {
            Text(NSLocalizedString("trio_deduct_miss", value: "未进球扣 1 分", comment: "Deduct a point on a miss"))
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
        }
        .tint(Theme.primary)
    }

    /// 清台奖励：可展开的两项步进器（一杆清台 / 接续清）。
    private var bonusSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                showBonus.toggle()
            } label: {
                HStack(spacing: Theme.sm) {
                    Text(NSLocalizedString("trio_clearance", value: "清台奖励", comment: "Clearance bonus title"))
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(bonusSummary)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .rotationEffect(.degrees(showBonus ? 90 : 0))
                }
            }
            .buttonStyle(.plain)

            if showBonus {
                stepperRow(
                    label: NSLocalizedString("pool_help_clear", value: "一杆清台", comment: "First runout"),
                    value: $draft.threeEightRunOutPoints
                )
                stepperRow(
                    label: NSLocalizedString("pool_help_next_clear", value: "接续清", comment: "Next runout"),
                    value: $draft.threeEightNextRunOutPoints
                )
                Text(NSLocalizedString("trio_bonus_hint", value: "设为 0 分可关闭对应奖励", comment: "Set a bonus to 0 to turn it off"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var bonusSummary: String {
        String(
            format: NSLocalizedString("trio_bonus_summary", value: "一杆 +%1$d · 接续 +%2$d", comment: "Clearance bonus summary"),
            draft.threeEightRunOutPoints,
            draft.threeEightNextRunOutPoints
        )
    }

    private func stepperRow(label: String, value: Binding<Int>) -> some View {
        HStack(spacing: Theme.sm) {
            Text(label)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            HStack(spacing: Theme.xs) {
                stepButton(systemImage: "minus", isDisabled: value.wrappedValue <= 0) {
                    value.wrappedValue = max(0, value.wrappedValue - 1)
                }
                Text(String(value.wrappedValue))
                    .font(.system(size: 16, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                    .frame(minWidth: 36)
                stepButton(systemImage: "plus", isDisabled: value.wrappedValue >= ThreeEightRules.maxClearancePoints) {
                    value.wrappedValue = min(ThreeEightRules.maxClearancePoints, value.wrappedValue + 1)
                }
            }
            .padding(4)
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.sm))
        }
    }

    private func stepButton(systemImage: String, isDisabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 32, height: 32)
                .background(Theme.dialogControlBackground)
                .clipShape(Circle())
                .opacity(isDisabled ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    // MARK: - 通用选项行

    private func optionRow(title: String, options: [(Bool, String)], selection: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).settingsLabelStyle()
            HStack(spacing: Theme.sm) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    optionChip(option.1, selected: selection.wrappedValue == option.0) {
                        selection.wrappedValue = option.0
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func optionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: Theme.sm))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
