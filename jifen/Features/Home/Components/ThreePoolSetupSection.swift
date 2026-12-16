import SwiftUI

/// 个人本机黑八的三人玩法入口：抢局 / 车轮战 / 三人黑八。
/// 房间、小组与协同暂不显示本区块。
struct ThreePoolSetupSection: View {
    @Binding var draft: SportsSetupDraft

    var body: some View {
        VStack(spacing: 16) {
            modeSection
            namesSection
            if draft.billiardsMode == "rotation" {
                rotationRulesSection
            } else if draft.billiardsMode == "three" {
                threeEightRulesSection
            }
        }
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("three_pool_mode_title", value: "玩法", comment: "Three-player pool mode title"))
                .settingsLabelStyle()
            HStack(spacing: Theme.sm) {
                modeChip("race", NSLocalizedString("three_pool_mode_race", value: "抢局", comment: ""))
                modeChip("rotation", NSLocalizedString("three_pool_mode_rotation", value: "车轮战", comment: ""))
                modeChip("three", NSLocalizedString("three_pool_mode_three", value: "三人黑八", comment: ""))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func modeChip(_ value: String, _ title: String) -> some View {
        let selected = draft.billiardsMode == value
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

    private var namesSection: some View {
        let defaults = DefaultParticipantNames.resolve(for: .eightBall)
        let thirdPlaceholder = DefaultParticipantNames.numberedPlayer(3)
        return VStack(alignment: .leading, spacing: 8) {
            if draft.billiardsMode == "race" {
                HStack(spacing: Theme.sm) {
                    nameField(defaults.left, text: $draft.team1Name)
                    Text(NSLocalizedString("vs_separator", value: " vs ", comment: ""))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.textSecondary)
                    nameField(defaults.right, text: $draft.team2Name)
                }
            } else {
                HStack(spacing: Theme.sm) {
                    nameField(defaults.left, text: $draft.team1Name)
                    nameField(defaults.right, text: $draft.team2Name)
                    nameField(thirdPlaceholder, text: $draft.team3Name)
                }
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

    private var rotationRulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            optionRow(
                title: NSLocalizedString("three_pool_rotation_stay_title", value: "留台规则", comment: ""),
                options: [
                    (true, NSLocalizedString("three_pool_winner_stays", value: "赢家留台", comment: "")),
                    (false, NSLocalizedString("three_pool_loser_stays", value: "输家留台", comment: ""))
                ],
                selection: $draft.billiardsRotationWinnerStays
            )
            optionRow(
                title: NSLocalizedString("three_pool_rotation_break_title", value: "开球规则", comment: ""),
                options: [
                    (true, NSLocalizedString("three_pool_entrant_breaks", value: "新上场者开球", comment: "")),
                    (false, NSLocalizedString("three_pool_stayer_breaks", value: "留台者开球", comment: ""))
                ],
                selection: $draft.billiardsRotationEntrantBreaks
            )
        }
    }

    private var threeEightRulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            optionRow(
                title: NSLocalizedString("three_pool_scoring_title", value: "计分方式", comment: ""),
                options: [
                    (true, NSLocalizedString("three_pool_five_ball", value: "分组五球", comment: "")),
                    (false, NSLocalizedString("three_pool_suit", value: "花色计分", comment: ""))
                ],
                selection: $draft.threeEightFive
            )
            if draft.threeEightFive {
                optionRow(
                    title: NSLocalizedString("three_pool_grouping_title", value: "分组方式", comment: ""),
                    options: [
                        (true, NSLocalizedString("three_pool_random_groups", value: "随机分组", comment: "")),
                        (false, NSLocalizedString("three_pool_assign_by_seat", value: "按顺序分组", comment: ""))
                    ],
                    selection: Binding(
                        get: { draft.threeEightRandomGroups },
                        set: { value in
                            draft.threeEightRandomGroups = value
                            if value { draft.threeEightAssignBySeat = false }
                        }
                    )
                )
                optionRow(
                    title: NSLocalizedString("three_pool_rank_title", value: "名次规则", comment: ""),
                    options: [
                        (false, NSLocalizedString("three_pool_play_for_first", value: "只决第一", comment: "")),
                        (true, NSLocalizedString("three_pool_play_for_second", value: "决出第二", comment: ""))
                    ],
                    selection: $draft.threeEightPlayForSecond
                )
                if draft.threeEightPlayForSecond {
                    valueRow(
                        title: NSLocalizedString("three_pool_first_points", value: "第一名积分", comment: ""),
                        options: [2, 3],
                        selection: $draft.threeEightFirstPoints
                    )
                }
                optionRow(
                    title: NSLocalizedString("three_pool_foul_title", value: "犯规处理", comment: ""),
                    options: [
                        (false, NSLocalizedString("three_pool_foul_no_deduct", value: "只换手", comment: "")),
                        (true, NSLocalizedString("three_pool_return_ball", value: "退一球", comment: ""))
                    ],
                    selection: $draft.threeEightReturnBall
                )
            } else {
                optionRow(
                    title: NSLocalizedString("three_pool_miss_title", value: "空杆处理", comment: ""),
                    options: [
                        (false, NSLocalizedString("three_pool_miss_no_deduct", value: "不扣分", comment: "")),
                        (true, NSLocalizedString("three_pool_deduct_miss", value: "未进扣一分", comment: ""))
                    ],
                    selection: $draft.threeEightDeductMiss
                )
                valueRow(
                    title: NSLocalizedString("three_pool_run_out_points", value: "清台奖励", comment: ""),
                    options: [0, 3, 5, 7],
                    selection: $draft.threeEightRunOutPoints
                )
                valueRow(
                    title: NSLocalizedString("three_pool_next_run_out_points", value: "轮换清台奖励", comment: ""),
                    options: [0, 2, 3, 5],
                    selection: $draft.threeEightNextRunOutPoints
                )
            }
            optionRow(
                title: NSLocalizedString("three_pool_break_rule_title", value: "开球轮换", comment: ""),
                options: [
                    (true, NSLocalizedString("three_pool_winner_breaks", value: "胜者开球", comment: "")),
                    (false, NSLocalizedString("three_pool_alternate_breaks", value: "轮流开球", comment: ""))
                ],
                selection: $draft.threeEightWinnerBreaks
            )
        }
    }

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

    private func valueRow(title: String, options: [Int], selection: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).settingsLabelStyle()
            HStack(spacing: Theme.sm) {
                ForEach(options, id: \.self) { option in
                    optionChip(String(option), selected: selection.wrappedValue == option) {
                        selection.wrappedValue = option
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
