import ScoreCore
import SwiftUI

/// 三人台球 Setup 配置段：玩法模式（抢局 / 车轮战 / 三人特色）、三人黑八分组/收局/犯规/清台奖励/开球，
/// 车轮战留台/开球规则。对齐 Android `BilliardsModes.kt` / `BilliardsSetupComponents.kt`
/// 与 Harmony `BilliardsThreePlayerSection.ets`。
struct ThreePoolSetupSection: View {
    @Binding var draft: SportsSetupDraft
    @State private var showBonus = false
    @State private var showAllocationHelp = false
    @State private var lastThreeMode = "rotation"
    private var inThree: Bool { mode == "rotation" || mode == "three" }
    @State private var activeNameIndex: Int?
    @State private var showingPairRules = false

    private var mode: String { draft.billiardsMode }

    var body: some View {
        VStack(spacing: 16) {
            modeSegment
            if inThree { familySegment }
            if mode != "race" { namesSection }
            if mode == "rotation" { rotationRulesSection }
            else if mode == "three" { threeRulesSection }
        }
        .sheet(isPresented: Binding(
            get: { activeNameIndex != nil },
            set: { if !$0 { activeNameIndex = nil } }
        )) {
            if let index = activeNameIndex {
                CommonNameSelectorDialog(nameType: .player) { name in
                    if index >= 100 {
                        doublesNameBinding(index - 100).wrappedValue = name
                    } else {
                        threePoolNameBinding(index).wrappedValue = name
                    }
                    activeNameIndex = nil
                }
            }
        }
    }

    // MARK: - 玩法模式

    private var modeSegment: some View {
        segmentedControl([
            ("race", NSLocalizedString("eight_ball_mode_race", value: "抢局", comment: "Eight-ball race label")),
            ("three", NSLocalizedString("trio_mode_title", value: "三人", comment: "Three-player pool mode label")),
            ("doubles", NSLocalizedString("pair_title", value: "2V2", comment: "Doubles mode label"))
        ], selected: inThree ? "three" : mode, primary: true) { value in
            if inThree { lastThreeMode = mode }
            draft.setBilliardsMode(value == "three" ? lastThreeMode : value)
        }
    }

    private func segmentedControl(
        _ options: [(id: String, title: String)],
        selected: String,
        primary: Bool = false,
        onSelect: @escaping (String) -> Void
    ) -> some View {
        HStack(spacing: primary ? 0 : 8) {
            ForEach(options, id: \.id) { option in
                let isSelected = option.id == selected
                Button {
                    onSelect(option.id)
                } label: {
                    Text(option.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSelected ? Color.white : Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(isSelected ? Theme.primary : Theme.dialogControlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: primary ? 20 : 10))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(primary ? 4 : 0)
        .background(primary ? Theme.dialogControlBackground : Color.clear, in: Capsule())
    }

    /// 三人特色下的计分族切换：分组五球 / 花色计分。
    private var familySegment: some View {
        segmentedControl([
            ("rotation", NSLocalizedString("rotation_title_short", value: "车轮战", comment: "Rotation mode label")),
            ("five", NSLocalizedString("trio_five", value: "分组五球", comment: "Five-ball group rule")),
            ("suit", NSLocalizedString("trio_suits", value: "花色计分", comment: "Suit scoring rule"))
        ], selected: mode == "rotation" ? "rotation" : (draft.threeEightFive ? "five" : "suit")) { value in
            draft.setBilliardsMode(value == "rotation" ? "rotation" : "three")
            if value != "rotation" { draft.threeEightFive = value == "five" }
            showBonus = false
        }
    }

    // MARK: - 玩家名

    @ViewBuilder
    private var namesSection: some View {
        let defaults = DefaultParticipantNames.resolve(for: .eightBall)
        let threeDefaults = DefaultParticipantNames.threePoolPlayerNames
        if mode == "race" {
            HStack(spacing: Theme.sm) {
                nameField(defaults.left, text: $draft.team1Name)
                Text(NSLocalizedString("vs_separator", value: " vs ", comment: "Versus separator"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
                nameField(defaults.right, text: $draft.team2Name)
            }
        } else if mode == "doubles" {
            doublesNamesSection
        } else {
            VStack(spacing: 8) {
                ForEach(0..<threeDefaults.count, id: \.self) { index in
                    InlineCommonNameTextField(
                        placeholder: threeDefaults[index],
                        text: threePoolNameBinding(index),
                        onChevronTap: { activeNameIndex = index },
                        leadingLabel: String(index + 1)
                    )
                }
            }
        }
    }

    // MARK: - 黑八 2V2 双打

    private var doublesNamesSection: some View {
        VStack(spacing: 10) {
            Button { showingPairRules.toggle() } label: {
                HStack(spacing: 5) {
                    Text(pairRuleTitle(visit: draft.pairByVisit))
                    Image(systemName: "chevron.down").font(.caption)
                }
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pair_rule_button")
            .popover(isPresented: $showingPairRules, arrowEdge: .top) {
                ScrollView {
                    VStack(spacing: 6) {
                        pairRuleOption(visit: false)
                        pairRuleOption(visit: true)
                    }
                    .padding(8)
                }
                .frame(width: 280, height: 206)
                .presentationCompactAdaptation(.popover)
            }
            HStack(spacing: 8) {
                groupingButton(random: false)
                groupingButton(random: true)
            }
            if draft.pairRandomTeams {
                Text(NSLocalizedString("pair_draw_hint", value: "先填写四人姓名，进入计分页后抽签分组", comment: "Random grouping hint"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 12) {
                    teamHeading(NSLocalizedString("red_team", value: "红队", comment: ""), color: Color(hex: "C62828"))
                    teamHeading(NSLocalizedString("blue_team", value: "蓝队", comment: ""), color: Color(hex: "007AFF"))
                }
            }
            VStack(spacing: 8) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 12) {
                        doublesNameField(row)
                        doublesNameField(row + 2)
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func doublesNameField(_ index: Int) -> some View {
        InlineCommonNameTextField(
            placeholder: doublesPlaceholder(index),
            text: doublesNameBinding(index),
            onChevronTap: { activeNameIndex = 100 + index }
        )
        .frame(maxWidth: .infinity)
    }

    private func groupingButton(random: Bool) -> some View {
        let selected = draft.pairRandomTeams == random
        return Button {
            guard !selected else { return }
            // The model stores teammates together. The two-column form numbers seats by row.
            for index in 0..<4 {
                let field = doublesNameBinding(index)
                if field.wrappedValue == doublesPlaceholder(index) {
                    field.wrappedValue = ""
                }
            }
            draft.pairRandomTeams = random
        } label: {
            Text(random ? NSLocalizedString("pair_random", comment: "") : NSLocalizedString("pair_manual", comment: ""))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? .white : Theme.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(selected ? Theme.primary : Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(random ? "pair_random" : "pair_manual")
    }

    private func pairRuleTitle(visit: Bool) -> String {
        visit ? NSLocalizedString("pair_visit", comment: "") : NSLocalizedString("pair_shot", comment: "")
    }

    private func pairRuleOption(visit: Bool) -> some View {
        let selected = draft.pairByVisit == visit
        return Button {
            draft.pairByVisit = visit
            showingPairRules = false
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(pairRuleTitle(visit: visit))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                Text(visit ? NSLocalizedString("pair_visit_description", comment: "") : NSLocalizedString("pair_shot_description", comment: ""))
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Color.white : Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(selected ? Theme.primary : Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(visit ? "pair_by_visit" : "pair_by_shot")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func teamHeading(_ title: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }

    private func doublesPlaceholder(_ index: Int) -> String {
        draft.pairDefaultName(at: index)
    }

    private func doublesNameBinding(_ index: Int) -> Binding<String> {
        switch index {
        case 0: return $draft.team1Player1Name
        case 1: return $draft.team1Player2Name
        case 2: return $draft.team2Player1Name
        default: return $draft.team2Player2Name
        }
    }

    private func threePoolNameBinding(_ index: Int) -> Binding<String> {
        switch index {
        case 0: return $draft.team1Name
        case 1: return $draft.team2Name
        default: return $draft.team3Name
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
            menuRow(
                NSLocalizedString("rotation_stay_rule", value: "留台规则", comment: "Rotation stay rule title"),
                selection: $draft.billiardsRotationWinnerStays,
                options: [
                    (true, NSLocalizedString("rotation_win_stays", value: "赢家留台", comment: "Winner stays")),
                    (false, NSLocalizedString("rotation_loss_stays", value: "输家留台", comment: "Loser stays"))
                ],
                identifier: "rotation_stay"
            )
            menuRow(
                NSLocalizedString("rotation_break_rule", value: "后续开球", comment: "Rotation break rule title"),
                selection: $draft.billiardsRotationEntrantBreaks,
                options: [
                    (true, NSLocalizedString("rotation_new_breaks", value: "新上场者开球", comment: "New player breaks")),
                    (false, NSLocalizedString("rotation_stay_breaks", value: "留台者开球", comment: "Stayer breaks"))
                ],
                identifier: "rotation_break"
            )
        }
    }

    // MARK: - 三人黑八规则

    private var threeRulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(threeHint).settingsLabelStyle()

            if draft.threeEightFive {
                fiveGroupingRow
                menuRow(
                    NSLocalizedString("trio_end_rule", value: "收局方式", comment: "Three-eight finish rule title"),
                    selection: $draft.threeEightPlayForSecond,
                    options: [
                        (false, NSLocalizedString("trio_only", value: "只决第一", comment: "Play for first only")),
                        (true, NSLocalizedString("trio_second", value: "继续争第二", comment: "Play for second"))
                    ],
                    identifier: "trio_end_rule"
                )
                if draft.threeEightPlayForSecond {
                    awardRow
                }
                menuRow(
                    NSLocalizedString("trio_foul", value: "犯规", comment: "Foul rule title"),
                    selection: $draft.threeEightReturnBall,
                    options: [
                        (false, NSLocalizedString("trio_pass", value: "只换手", comment: "Pass turn only")),
                        (true, NSLocalizedString("trio_return", value: "退一球", comment: "Respot one ball"))
                    ],
                    identifier: "trio_foul"
                )
            } else {
                bonusSection
                missPenaltyRow
            }

            menuRow(
                NSLocalizedString("rotation_break_rule", value: "后续开球", comment: "Break rule title"),
                selection: $draft.threeEightWinnerBreaks,
                options: [
                    (true, NSLocalizedString("trio_winner", value: "胜者开球", comment: "Winner breaks")),
                    (false, NSLocalizedString("trio_cycle", value: "轮流开球", comment: "Break in order"))
                ],
                identifier: "trio_break"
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
        let title = NSLocalizedString("trio_allocation", value: "分组方式", comment: "Grouping title")
        return VStack(spacing: 8) {
            Button { showAllocationHelp = true } label: {
                Label(title, systemImage: "questionmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(minHeight: 32)
            }
            .buttonStyle(.plain)
            .alert(title, isPresented: $showAllocationHelp) {
                Button(NSLocalizedString("ok", comment: ""), role: .cancel) {}
            } message: {
                Text(NSLocalizedString("trio_allocation_help", comment: "Five-ball group options"))
            }
            segmentedControl([
                ("random", NSLocalizedString("trio_random", comment: "Random draw")),
                ("firstPot", NSLocalizedString("trio_first_pot", comment: "First pot sets group")),
                ("seat", NSLocalizedString("trio_seat", comment: "Group by seat"))
            ], selected: allocation, onSelect: selectAllocation)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trio_allocation")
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
        .accessibilityIdentifier("trio_deduct_miss")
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
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("trio_bonus_settings")

            if showBonus {
                ClearanceStepperRow(
                    label: NSLocalizedString("pool_help_clear", value: "一杆清台", comment: "First runout"),
                    value: $draft.threeEightRunOutPoints,
                    identifier: "trio_first_points"
                )
                ClearanceStepperRow(
                    label: NSLocalizedString("pool_help_next_clear", value: "接续清", comment: "Next runout"),
                    value: $draft.threeEightNextRunOutPoints,
                    identifier: "trio_next_points"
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

    // MARK: - 通用紧凑选项行

    private func menuRow<Value: Hashable>(
        _ title: String,
        selection: Binding<Value>,
        options: [(Value, String)],
        identifier: String
    ) -> some View {
        let selectedTitle = options.first(where: { $0.0 == selection.wrappedValue })?.1 ?? ""
        return Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    selection.wrappedValue = option.0
                } label: {
                    if option.0 == selection.wrappedValue {
                        Label(option.1, systemImage: "checkmark")
                    } else {
                        Text(option.1)
                    }
                }
            }
        } label: {
            HStack(spacing: Theme.xs) {
                Text(title)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: Theme.sm)
                Text(selectedTitle)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.forward")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// 清台奖励数字行：加减步进并支持直接输入 0...99（0 表示关闭对应奖励）。
private struct ClearanceStepperRow: View {
    let label: String
    @Binding var value: Int
    let identifier: String
    @FocusState private var focused: Bool
    @State private var text: String

    init(label: String, value: Binding<Int>, identifier: String) {
        self.label = label
        self._value = value
        self.identifier = identifier
        self._text = State(initialValue: String(value.wrappedValue))
    }

    var body: some View {
        HStack(spacing: Theme.sm) {
            Text(label)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: Theme.sm)
            HStack(spacing: Theme.xs) {
                stepButton(systemImage: "minus", isDisabled: value <= 0) {
                    setValue(max(0, value - 1))
                }
                .accessibilityLabel("\(label) −")
                .accessibilityIdentifier("\(identifier)_minus")
                TextField("", text: $text)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .monospacedDigit()
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 32)
                    .focused($focused)
                    .onChange(of: text) { _, newValue in
                        let digits = String(newValue.filter(\.isNumber).prefix(2))
                        if digits != newValue {
                            text = digits
                            return
                        }
                        let clamped = min(ThreeEightRules.maxClearancePoints, max(0, Int(digits) ?? 0))
                        if value != clamped {
                            value = clamped
                        }
                        if !focused, digits != String(clamped) {
                            text = String(clamped)
                        }
                    }
                    .onChange(of: value) { _, newValue in
                        if !focused || Int(text) != newValue {
                            text = String(newValue)
                        }
                    }
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused {
                            text = String(value)
                        }
                    }
                    .accessibilityLabel(label)
                    .accessibilityIdentifier("\(identifier)_input")
                stepButton(systemImage: "plus", isDisabled: value >= ThreeEightRules.maxClearancePoints) {
                    setValue(min(ThreeEightRules.maxClearancePoints, value + 1))
                }
                .accessibilityLabel("\(label) +")
                .accessibilityIdentifier("\(identifier)_plus")
            }
            .padding(Theme.xs)
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.sm))
        }
    }

    private func setValue(_ newValue: Int) {
        value = newValue
        text = String(newValue)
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
}

struct PairTrackingSetupRow: View {
    @Binding var draft: SportsSetupDraft

    private var doublesTrackAvailable: Bool {
        PairDoublesShotAccess.canUse()
    }

    private var doublesTrackHint: String? {
        if SessionStore.shared.isVIP { return nil }
        let left = PairDoublesShotAccess.remaining()
        if left <= 0 {
            return NSLocalizedString(
                "nine_shot_log_trial_message",
                value: "开通会员可继续使用逐杆记录。只记分仍可免费开赛。",
                comment: "Shot tracking trial exhausted"
            )
        }
        return String(
            format: NSLocalizedString("pair_track_trial_left", value: "免费体验剩余 %d 次", comment: "Shot tracking free trials left"),
            left
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $draft.pairTrackBalls) {
                HStack(spacing: 6) {
                    Text(NSLocalizedString("nine_ball_shot_mode", value: "逐杆记录", comment: ""))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text(NSLocalizedString("nshot_member", value: "VIP", comment: ""))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(hex: "765117"))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(hex: "FFE3A2"), in: Capsule())
                }
            }
            .tint(Theme.primary)
            .disabled(!doublesTrackAvailable)
            .accessibilityIdentifier("pair_track_balls")
            Text(NSLocalizedString("pair_track_hint", value: "选择球号，一杆可记多球", comment: ""))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            if let hint = doublesTrackHint {
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(doublesTrackAvailable ? Theme.accentForeground : Theme.textSecondary)
                    .accessibilityIdentifier("pair_track_quota_hint")
                if draft.pairTrackBalls && PairDoublesShotAccess.remaining() == 1 {
                    Text(NSLocalizedString("nshot_trial_final_start", comment: ""))
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 7).padding(.bottom, 10)
        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 16))
        .onAppear { if !doublesTrackAvailable { draft.pairTrackBalls = false } }
    }
}
