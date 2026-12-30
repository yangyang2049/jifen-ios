import ScoreCore
import SwiftUI

/// 黑八「抓兔子」开赛设置区（对齐鸿蒙 `PoolRabbitSettingsSection.ets`）。
/// 3/4/5 人、局数、球号显示（暗看/公开）、赢法（清完即胜/清完抓兔）以及下拉细则行。
struct PoolRabbitSetupSection: View {
    @Binding var draft: SportsSetupDraft
    @Binding var activeNameIndex: Int?

    private var config: RabbitConfig { draft.rabbitConfig }

    var body: some View {
        VStack(spacing: Theme.padding) {
            playerCountSection
            nameFieldsSection
            matchLengthSection
            viewModeSection
            rulesSection
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rabbit_settings")
    }

    // MARK: - 人数

    private var playerCountSection: some View {
        VStack(spacing: Theme.sm) {
            HStack(spacing: Theme.sm) {
                choiceChip(
                    title: rabbitText("rabbit_players_3", "3P"),
                    selected: config.playerCount == 3,
                    id: "rabbit_count_3"
                ) { draft.setRabbitPlayerCount(3) }
                choiceChip(
                    title: rabbitText("rabbit_players_4", "4P"),
                    selected: config.playerCount == 4,
                    id: "rabbit_count_4"
                ) { draft.setRabbitPlayerCount(4) }
                choiceChip(
                    title: rabbitText("rabbit_players_5", "5P"),
                    selected: config.playerCount == 5,
                    id: "rabbit_count_5"
                ) { draft.setRabbitPlayerCount(5) }
            }
            if config.playerCount == 4 {
                Text(rabbitText("rabbit_four_neutral_hint", "With 4 players, 3 neutral balls are revealed and removed before the break; 3 balls per player."))
                    .font(SetupTokens.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 玩家名

    private var nameFieldsSection: some View {
        VStack(spacing: Theme.sm) {
            ForEach(0..<config.playerCount, id: \.self) { index in
                InlineCommonNameTextField(
                    placeholder: rabbitTextFormat("rabbit_player_placeholder", "Player %d", index + 1),
                    text: Binding(
                        get: { draft.rabbitName(at: index) },
                        set: { draft.setRabbitName($0, at: index) }
                    ),
                    onChevronTap: { activeNameIndex = 200 + index },
                    leadingLabel: String(index + 1)
                )
                .accessibilityIdentifier("rabbit_name_\(index)")
            }
        }
    }

    // MARK: - 局数

    static func lengthHint(for config: RabbitConfig) -> String {
        if config.matchLength == .single {
            return rabbitText("rabbit_length_single_hint", "Random breaker. Single rack is ideal for a quick try.")
        }
        let total = PoolRabbit.totalRacks(for: config)
        let perPlayer = config.matchLength == .twoRounds ? 2 : 1
        return rabbitTextFormat("rabbit_length_rotate_hint", "%1$d racks total, %2$d break(s) per player; first breaker random, then rotate.", total, perPlayer)
    }

    private var matchLengthSection: some View {
        VStack(spacing: Theme.sm) {
            sectionHeader(
                title: rabbitText("rabbit_match_length", "Racks"),
                help: Self.lengthHint(for: config),
                helpId: "rabbit_length_help"
            )
            HStack(spacing: Theme.sm) {
                choiceChip(
                    title: rabbitText("rabbit_length_single", "Single"),
                    selected: config.matchLength == .single,
                    id: "rabbit_length_single"
                ) { draft.rabbitConfig.matchLength = .single }
                choiceChip(
                    title: rabbitTextFormat("rabbit_length_one", "%d racks", config.playerCount),
                    selected: config.matchLength == .oneRound,
                    id: "rabbit_length_one_round"
                ) { draft.rabbitConfig.matchLength = .oneRound }
                choiceChip(
                    title: rabbitTextFormat("rabbit_length_two", "%d racks", config.playerCount * 2),
                    selected: config.matchLength == .twoRounds,
                    id: "rabbit_length_two_rounds"
                ) { draft.rabbitConfig.matchLength = .twoRounds }
            }
        }
    }

    // MARK: - 球号显示

    private var viewModeHelp: String {
        let dark = "\(rabbitText("rabbit_view_dark", "Private")): \(rabbitText("rabbit_view_dark_hint", "Single device. Pick your smallest 3 balls as your secret key."))"
        let open = "\(rabbitText("rabbit_view_open", "Open")): \(rabbitText("rabbit_view_open_hint", "All ball numbers remain visible."))"
        return "\(dark)\n\(open)"
    }

    private var viewModeSection: some View {
        VStack(spacing: Theme.sm) {
            sectionHeader(
                title: rabbitText("rabbit_view_mode", "Ball visibility"),
                help: viewModeHelp,
                helpId: "rabbit_view_help"
            )
            HStack(spacing: Theme.sm) {
                choiceChip(
                    title: rabbitText("rabbit_view_dark", "Private"),
                    selected: config.viewMode == .dark,
                    id: "rabbit_view_dark"
                ) { draft.rabbitConfig.viewMode = .dark }
                choiceChip(
                    title: rabbitText("rabbit_view_open", "Open"),
                    selected: config.viewMode == .open,
                    id: "rabbit_view_open"
                ) { draft.rabbitConfig.viewMode = .open }
            }
        }
    }

    // MARK: - 规则设置

    private var winModeHelp: String {
        let rec = rabbitText("rabbit_recommended", "Recommended")
        let own = "\(rabbitText("rabbit_win_own", "Clear to win")) (\(rec)): \(rabbitText("rabbit_win_own_hint", "First player to clear their own balls wins the rack."))"
        let chase = "\(rabbitText("rabbit_win_chase", "Rabbit chase")): \(rabbitText("rabbit_win_chase_hint", "After clearing your own balls, pot opponents' balls to score."))"
        return "\(own)\n\(chase)"
    }

    private var ownRuleHelp: String {
        let rec = rabbitText("rabbit_recommended", "Recommended")
        let any = "\(rabbitText("rabbit_own_any", "Anyone's pot counts")) (\(rec)): \(rabbitText("rabbit_own_any_hint", "Any potted ball is cleared for its owner."))"
        let own = "\(rabbitText("rabbit_own_self", "Own pots only")): \(rabbitText("rabbit_own_self_hint", "Only your own potted balls count; others are spotted back."))"
        return "\(any)\n\(own)"
    }

    private var rulesSection: some View {
        VStack(spacing: SetupTokens.controlInset) {
            sectionHeader(
                title: rabbitText("rabbit_win_mode", "Win mode"),
                help: winModeHelp,
                helpId: "rabbit_win_help"
            )
            HStack(spacing: Theme.sm) {
                choiceChip(
                    title: rabbitText("rabbit_win_own", "Clear to win"),
                    selected: config.winMode == .own,
                    id: "rabbit_win_own"
                ) { draft.rabbitConfig.winMode = .own }
                choiceChip(
                    title: rabbitText("rabbit_win_chase", "Rabbit chase"),
                    selected: config.winMode == .chase,
                    id: "rabbit_win_chase"
                ) { draft.rabbitConfig.winMode = .chase }
            }

            dropdownRow(
                title: rabbitText("rabbit_own_mode", "Ball ownership"),
                help: ownRuleHelp,
                currentLabel: config.ownRule == .self
                    ? rabbitText("rabbit_own_self", "Own pots only")
                    : rabbitText("rabbit_own_any", "Anyone's pot counts"),
                id: "rabbit_own_mode"
            ) {
                menuItem(rabbitText("rabbit_own_any", "Anyone's pot counts"), selected: config.ownRule == .any) {
                    draft.rabbitConfig.ownRule = .any
                }
                menuItem(rabbitText("rabbit_own_self", "Own pots only"), selected: config.ownRule == .self) {
                    draft.rabbitConfig.ownRule = .self
                }
            }

            dropdownRow(
                title: rabbitText("rabbit_wrong_rule", "Wrong ball"),
                help: rabbitText("rabbit_wrong_rule_hint", "Penalty when only opponent balls are potted before clearing your own."),
                currentLabel: wrongRuleLabel(config.wrongRule),
                id: "rabbit_wrong_rule"
            ) {
                ForEach(RabbitWrongRule.allCases, id: \.self) { rule in
                    menuItem(wrongRuleLabel(rule), selected: config.wrongRule == rule) {
                        draft.rabbitConfig.wrongRule = rule
                    }
                }
            }

            dropdownRow(
                title: rabbitText("rabbit_foul_penalty", "Foul penalty"),
                help: rabbitText("rabbit_foul_penalty_hint", "Penalty applied on a foul."),
                currentLabel: foulPenaltyLabel(config.foulPenalty),
                id: "rabbit_foul_penalty"
            ) {
                ForEach(RabbitFoulPenalty.allCases, id: \.self) { pen in
                    menuItem(foulPenaltyLabel(pen), selected: config.foulPenalty == pen) {
                        draft.rabbitConfig.foulPenalty = pen
                    }
                }
            }

            if config.winMode == .chase {
                dropdownRow(
                    title: rabbitText("rabbit_chase_score", "Capture scoring"),
                    help: rabbitText("rabbit_chase_score_hint", "Choose whether captured players lose a point."),
                    currentLabel: config.netZero
                        ? rabbitText("rabbit_net_on", "+1 / -1")
                        : rabbitText("rabbit_net_off", "+1 per capture"),
                    id: "rabbit_chase_score"
                ) {
                    menuItem(rabbitText("rabbit_net_off", "+1 per capture"), selected: !config.netZero) {
                        draft.rabbitConfig.netZero = false
                    }
                    menuItem(rabbitText("rabbit_net_on", "+1 / -1"), selected: config.netZero) {
                        draft.rabbitConfig.netZero = true
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func wrongRuleLabel(_ rule: RabbitWrongRule) -> String {
        switch rule {
        case .foul: return rabbitText("rabbit_wrong_foul", "Apply foul penalty")
        case .pay: return rabbitText("rabbit_wrong_pay", "Spot back 1 own ball")
        case .none: return rabbitText("rabbit_wrong_none", "Switch turn only")
        }
    }

    private func foulPenaltyLabel(_ pen: RabbitFoulPenalty) -> String {
        switch pen {
        case .ball: return rabbitText("rabbit_pen_ball", "Ball in hand")
        case .skip: return rabbitText("rabbit_pen_skip", "Skip next turn")
        case .card: return rabbitText("rabbit_pen_card", "Penalty card (-1)")
        case .none: return rabbitText("rabbit_pen_none", "Switch turn only")
        }
    }

    private func sectionHeader(title: String, help: String, helpId: String) -> some View {
        HStack(spacing: SetupTokens.compact) {
            Text(title)
                .setupFieldLabel()
            SystemHelpButton(title: title, message: help, iconFontSize: SetupDialogFieldMetrics.labelSize, accessibilityIdentifier: helpId)
        }
        .frame(maxWidth: .infinity)
    }

    private func choiceChip(title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .setupChoiceText(selected: selected)
                .lineLimit(1)
                .minimumScaleFactor(SetupTokens.labelFit)
                .frame(maxWidth: .infinity)
                .frame(height: SetupDialogFieldMetrics.choiceHeight)
                .background(selected ? Theme.primary : Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func dropdownRow<MenuContent: View>(
        title: String,
        help: String,
        currentLabel: String,
        id: String,
        @ViewBuilder menuContent: () -> MenuContent
    ) -> some View {
        HStack(spacing: SetupTokens.small) {
            HStack(spacing: Theme.xs) {
                Text(title)
                    .setupFieldLabel()
                    .lineLimit(1)
                SystemHelpButton(title: title, message: help, iconFontSize: SetupDialogFieldMetrics.labelSize, accessibilityIdentifier: "\(id)_help")
            }
            Spacer(minLength: 8)
            Menu {
                menuContent()
            } label: {
                HStack(spacing: Theme.xs) {
                    Text(currentLabel)
                        .font(SetupTokens.label)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(SetupTokens.captionEmphasis)
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(minHeight: SetupTokens.compactControl)
                .padding(.leading, Theme.sm)
                .padding(.trailing, Theme.xs)
            }
            .accessibilityIdentifier(id)
        }
    }

    @ViewBuilder
    private func menuItem(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if selected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}
