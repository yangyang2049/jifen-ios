import ScoreCore
import SwiftUI

/// 匹克球「计分方式」的控件形态。
enum PickleballScoringControl {
    /// 本机 Setup：一个开关。
    case toggle
    /// 小组活动开赛（定稿）：发球方得分／每球得分两枚并列选项。
    case choices
}

struct SportsSetupSettingsSection: View {
    let gameType: GameType
    @Binding var draft: SportsSetupDraft
    /// 小组活动开赛复用同一套赛制/内联控件，但不渲染本机「比赛功能」卡片。
    var showsMatchFeatures = true
    /// 仅本机非小组/非协作房间的黑八抢局可开启单打逐杆记录。
    var allowsRaceShotTracking = true
    var allowsSnookerRedSelection = true
    /// 匹克球「计分方式」的呈现：本机 Setup 用开关，小组活动开赛按定稿用两枚并列选项。
    var pickleballScoringControl: PickleballScoringControl = .toggle
    var onCustomFieldFocus: (String?) -> Void = { _ in }
    @State private var pairBonusText = ""
    @State private var completionModeExpanded = false
    @State private var requestedCustomField: CustomField?
    @State private var customFieldSelections: [CustomField: TextSelection] = [:]
    @FocusState private var focusedCustomField: CustomField?
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(SessionStore.self) private var session: SessionStore?
    @State private var snookerTitleRemaining = MatchTitleAccess.remaining()
    @State private var showSnookerTitleTrialGate = false
    private let numberChipSize = SetupDialogFieldMetrics.numberSize
    private let customInputWidth: CGFloat = SetupTokens.numberInput
    private let numberChipCornerRadius: CGFloat = Theme.cornerRadius

    private enum CustomField: String, Hashable {
        case sets
        case pairBonus
        case points
        case foosballScoreCap
        case pickleballTarget
        case basketballPeriod
        case basketballOvertime
        case douniuTarget
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.padding) {
            buildSettingsSection()
            // 「比赛功能」区：对齐安卓功能卡片矩阵，所有计分项目统一渲染。
            if showsMatchFeatures {
                SportsSetupMatchFeaturesSection(gameType: gameType, draft: $draft)
            }
            if gameType == .eightBall, draft.billiardsMode == "race", showsMatchFeatures, allowsRaceShotTracking {
                EightBallTrackingSetupRow(enabled: $draft.raceTrackBalls, identifier: "race_track_balls")
            }
            if gameType == .eightBall,
               draft.billiardsMode == "doubles"
                || (draft.billiardsMode == "race" && showsMatchFeatures && allowsRaceShotTracking && draft.raceTrackBalls) {
                Toggle(isOn: $draft.pairCallBlack) {
                    HStack(spacing: SetupTokens.compact) {
                        Text(NSLocalizedString("pair_call_black", comment: ""))
                            .setupFieldLabel()
                        SystemHelpButton(
                            title: NSLocalizedString("pair_call_black", comment: ""),
                            message: NSLocalizedString("pair_call_black_hint", comment: ""),
                            iconFontSize: SetupDialogFieldMetrics.labelSize,
                            accessibilityIdentifier: "pair_call_black_help"
                        )
                    }
                }
                .tint(Theme.primary)
                .trailingSwitchClearance()
                .accessibilityIdentifier("pair_call_black")
            }
            if gameType == .eightBall, draft.billiardsMode == "doubles" {
                pairClearanceBonusSection(available: true)
                EightBallTrackingSetupRow(enabled: $draft.pairTrackBalls, identifier: "pair_track_balls")
            } else if gameType == .eightBall, draft.billiardsMode == "race", showsMatchFeatures, allowsRaceShotTracking {
                pairClearanceBonusSection(available: draft.raceTrackBalls)
            }
        }
        .onChange(of: focusedCustomField) { oldField, newField in
            if let oldField, oldField != newField, requestedCustomField == oldField {
                requestedCustomField = nil
            }
            if let newField {
                requestedCustomField = newField
                let text = customFieldText(newField)
                customFieldSelections[newField] = TextSelection(range: text.startIndex..<text.endIndex)
            } else if let oldField {
                customFieldSelections[oldField] = nil
            }
            onCustomFieldFocus(newField.map { "setup_custom_\($0.rawValue)" })
        }
    }

    private func pairClearanceBonusSection(available: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Toggle(isOn: Binding(
                get: { available && draft.pairClearanceBonusEnabled },
                set: { if available { draft.pairClearanceBonusEnabled = $0 } }
            )) {
                HStack(spacing: SetupTokens.compact) {
                    Text(NSLocalizedString("pair_clearance_bonus", value: "Run-out rewards", comment: ""))
                        .setupFieldLabel()
                    SystemHelpButton(
                        title: NSLocalizedString("pair_clearance_bonus", value: "Run-out rewards", comment: ""),
                        message: NSLocalizedString(
                            "pair_clearance_bonus_hint",
                            value: "Each rack earns only the points for that type of win. Set regular wins to 0 to count only run-out rewards. Points do not affect the rack score or who wins the match.",
                            comment: ""
                        ),
                        iconFontSize: SetupDialogFieldMetrics.labelSize,
                        accessibilityIdentifier: "pair_clearance_bonus_help"
                    )
                }
            }
            .tint(Theme.primary)
            .disabled(!available)
            .trailingSwitchClearance()
            .accessibilityIdentifier("pair_clearance_bonus")

            if !available {
                Text(NSLocalizedString(
                    "pair_clearance_requires_tracking",
                    value: "Enable shot tracking to set run-out rewards.",
                    comment: ""
                ))
                .font(SetupTokens.caption)
                .foregroundStyle(Theme.textSecondary)
            } else if draft.pairClearanceBonusEnabled {
                VStack(spacing: SetupTokens.small) {
                    PairPointField(key: "pair_regular_points", value: $draft.pairNormalWinPoints)
                    PairPointField(key: "pair_break_run_points", value: $draft.pairBreakRunMultiplier)
                    PairPointField(key: "pair_table_run_points", value: $draft.pairTableRunMultiplier)
                    Text(NSLocalizedString("pair_clearance_bonus_hint", comment: ""))
                        .font(SetupTokens.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("pair_clearance_options")
            }
        }
        .accessibilityIdentifier("pair_clearance_section")
    }

    private func focusRequestedCustomField(_ field: CustomField) async {
        guard requestedCustomField == field else { return }
        // Start after this field is mounted, including cells in lazy grids.
        do {
            try await Task.sleep(for: .milliseconds(100))
        } catch {
            return
        }
        guard !Task.isCancelled, requestedCustomField == field else { return }
        focusedCustomField = field
    }

    private func dismissCustomFocus() {
        requestedCustomField = nil
        focusedCustomField = nil
        customFieldSelections = [:]
    }

    private func isEditingCustomField(_ field: CustomField) -> Bool {
        requestedCustomField == field || focusedCustomField == field
    }

    private func customFieldText(_ field: CustomField) -> String {
        switch field {
        case .sets: draft.customMaxSetsText
        case .pairBonus: pairBonusText
        case .points: draft.customPointsText
        case .foosballScoreCap: draft.customFoosballScoreCapText
        case .pickleballTarget: draft.customPickleballTargetText
        case .basketballPeriod: draft.basketballPeriodText
        case .basketballOvertime: draft.basketballOvertimeText
        case .douniuTarget: draft.douniuCustomTargetText
        }
    }

    private func isCustomValueActive(_ field: CustomField) -> Bool {
        isEditingCustomField(field) || !customFieldText(field).isEmpty
    }

    private func customTextSelection(_ field: CustomField) -> Binding<TextSelection?> {
        Binding(
            get: { customFieldSelections[field] },
            set: { customFieldSelections[field] = $0 }
        )
    }

    private func getChipBackgroundColor(selected: Bool) -> Color {
        return selected ? Theme.primary : Theme.dialogControlBackground
    }

    private func shouldShowSettings() -> Bool {
        return gameType == .basketball ||
               gameType == .douniu ||
               gameType == .boxing ||
               gameType == .pingpong ||
               gameType == .tennis ||
               gameType == .softTennis ||
               gameType == .padel ||
               gameType == .badminton ||
               gameType == .shuttlecock ||
               gameType == .squash ||
               gameType == .volleyball ||
               gameType == .beachVolleyball ||
               gameType == .airVolleyball ||
               gameType == .pickleball ||
               gameType == .foosball ||
               gameType == .eightBall ||
               gameType == .snooker
               || gameType == .football5v5
    }

    @ViewBuilder
    private func buildSettingsSection() -> some View {
        if shouldShowSettings() {
            VStack(alignment: .leading, spacing: Theme.padding) {
                if gameType == .basketball {
                    buildBasketballSettings()
                } else if gameType == .douniu {
                    buildDouniuSettings()
                } else if gameType == .boxing {
                    buildBoxingSettings()
                } else if gameType == .pingpong {
                    buildMatchCompletionSection(useTennisWording: false)
                    buildPointsPerSetSection()
                } else if gameType == .tennis {
                    buildTennisSettings()
                } else if gameType == .softTennis {
                    buildSoftTennisSettings()
                } else if gameType == .padel {
                    buildPadelSettings()
                } else if gameType == .badminton {
                    buildMatchCompletionSection(useTennisWording: false)
                    buildPointsPerSetSection()
                } else if gameType == .pickleball {
                    buildPickleballSettings()
                } else if gameType == .shuttlecock {
                    buildPointsPerSetSection()
                } else if gameType == .squash {
                    buildMatchCompletionSection(useTennisWording: false)
                } else if gameType == .volleyball || gameType == .beachVolleyball || gameType == .airVolleyball {
                    // 比赛功能（自动换边/显示时间）由底部功能区统一渲染。
                } else if gameType == .foosball {
                    buildFoosballSettings()
                } else if gameType == .snooker {
                    buildSnookerSettings()
                } else if gameType == .eightBall {
                    buildEightBallSettings()
                } else if gameType == .football5v5 {
                    buildFootballSettings()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 对齐安卓 FootballHalfLengthSetup：居中布局，「−/＋」分列时长值左右两侧。
    @ViewBuilder
    private func buildFootballSettings() -> some View {
        let minutes = draft.footballHalfLengthSeconds / 60
        VStack(spacing: Theme.sm) {
            HStack(spacing: SetupTokens.small) {
                Text(NSLocalizedString("football_half_length", value: "半场时长", comment: "Football half length"))
                    .setupFieldLabel()
                SystemHelpButton(
                    title: NSLocalizedString("football_half_length", value: "半场时长", comment: "Football half length"),
                    message: NSLocalizedString(
                        "football_setup_hint",
                        value: "默认每半场 20 分钟；进入比赛后，点击顶部计时器开始或暂停。",
                        comment: "5x5 football timer setup hint"
                    ),
                    iconFontSize: SetupDialogFieldMetrics.labelSize,
                    accessibilityIdentifier: "football_half_length_help"
                )
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: Theme.spacing) {
                footballHalfLengthStepButton(
                    systemImage: "minus",
                    isDisabled: minutes <= 1,
                    action: { draft.footballHalfLengthSeconds = min(90, max(1, minutes - 1)) * 60 }
                )
                Text(String(
                    format: NSLocalizedString("minutes_format", value: "%d 分钟", comment: "Minutes"),
                    minutes
                ))
                .font(SetupTokens.largeSymbol)
                .foregroundStyle(Theme.textPrimary)
                footballHalfLengthStepButton(
                    systemImage: "plus",
                    isDisabled: minutes >= 90,
                    action: { draft.footballHalfLengthSeconds = min(90, max(1, minutes + 1)) * 60 }
                )
            }
            .accessibilityValue("\(minutes)")
        }
        .frame(maxWidth: .infinity)
    }

    /// 对齐安卓 HalfLengthStepButton：36pt 圆形按钮，边界处禁用并降透明度。
    private func footballHalfLengthStepButton(
        systemImage: String,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(SetupTokens.primaryAction)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: SetupTokens.compactControl, height: SetupTokens.compactControl)
                .background(Theme.dialogControlBackground)
                .clipShape(Circle())
                .opacity(isDisabled ? SetupTokens.disabled : 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    @ViewBuilder
    private func buildBasketballSettings() -> some View {
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(NSLocalizedString("basketball_rule_set_label", value: "规则", comment: "Basketball rules"))
                .settingsLabelStyle()
            chipRow(options: ["fiba", "nba", "custom"], selection: $draft.basketballRuleSet) { value in
                value == "custom" ? NSLocalizedString("custom", comment: "") : value.uppercased()
            }
            if draft.basketballRuleSet != "custom" {
                Text(draft.basketballRuleSet == "nba"
                     ? NSLocalizedString("basketball_rule_nba_summary", value: "NBA：每节 12 分钟，常规赛 7 次暂停。", comment: "")
                     : NSLocalizedString("basketball_rule_fiba_summary", value: "FIBA：每节 10 分钟，上下半场分别计算暂停。", comment: ""))
                .font(SetupTokens.detail)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
            }
        }
        if draft.basketballRuleSet == "custom" {
            VStack(alignment: .leading, spacing: Theme.sm) {
                Text(NSLocalizedString("basketball_period_minutes", value: "每节时长（分钟）", comment: ""))
                    .settingsLabelStyle()
                SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                    ForEach([10, 12, 15, 20], id: \.self) { value in
                        numberChip(value, selection: $draft.basketballPeriodMinutes, customField: .basketballPeriod) {
                            draft.basketballPeriodMinutes = value; draft.basketballPeriodText = ""; requestedCustomField = nil
                        }
                    }
                    customNumberChip(selection: $draft.basketballPeriodMinutes, text: $draft.basketballPeriodText, maxValue: 99, field: .basketballPeriod)
                }
            }
            VStack(alignment: .leading, spacing: Theme.sm) {
                Text(NSLocalizedString("basketball_overtime_minutes", value: "加时时长（分钟）", comment: ""))
                    .settingsLabelStyle()
                SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                    ForEach([3, 5, 10], id: \.self) { value in
                        numberChip(value, selection: $draft.basketballOvertimeMinutes, customField: .basketballOvertime) {
                            draft.basketballOvertimeMinutes = value; draft.basketballOvertimeText = ""; requestedCustomField = nil
                        }
                    }
                    customNumberChip(selection: $draft.basketballOvertimeMinutes, text: $draft.basketballOvertimeText, maxValue: 99, field: .basketballOvertime)
                }
            }
        }
    }

    @ViewBuilder
    private func buildBoxingSettings() -> some View {
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(NSLocalizedString("boxing_rounds", value: "回合数", comment: "Boxing rounds"))
                .settingsLabelStyle()
            SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                ForEach([3, 8, 10, 12], id: \.self) { rounds in
                    numberChip(rounds, selection: $draft.selectedMaxSets, customField: .sets) {
                        draft.customMaxSetsText = ""
                    }
                }
                customNumberChip(selection: $draft.selectedMaxSets, text: $draft.customMaxSetsText, maxValue: 99, field: .sets)
            }
        }
    }

    @ViewBuilder
    private func buildTennisSettings() -> some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            HStack(spacing: SetupTokens.small) {
                ForEach(["regular", "tiebreak_7", "tiebreak_10"], id: \.self) { format in
                    let selected = format == "regular"
                        ? draft.tennisSetScoringMode == "regular"
                        : draft.tennisSetScoringMode == "tiebreak_only" && draft.matchTieBreakPoints == (format == "tiebreak_10" ? 10 : 7)
                    Button {
                        if format == "regular" {
                            draft.tennisSetScoringMode = "regular"
                        } else {
                            draft.tennisSetScoringMode = "tiebreak_only"
                            draft.matchTieBreakPoints = format == "tiebreak_10" ? 10 : 7
                        }
                    } label: {
                        Text(tennisFormatOptionText(format))
                            .setupChoiceText(selected: selected)
                            .lineLimit(1)
                            .minimumScaleFactor(SetupTokens.numberFit)
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupDialogFieldMetrics.choiceHeight)
                            .background(getChipBackgroundColor(selected: selected))
                            .clipShape(RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        if draft.tennisSetScoringMode == "regular" {
            buildMatchCompletionSection(useTennisWording: true)
            VStack(alignment: .leading, spacing: Theme.sm) {
                HStack(spacing: Theme.sm) {
                    ForEach(SportsSetupDraft.tennisGamesPerSetPresets, id: \.self) { games in
                        Button {
                            draft.tennisGamesPerSet = games
                        } label: {
                            Text(NSLocalizedString(games == 4 ? "tennis_games_per_set_4" : "tennis_games_per_set_6", value: games == 4 ? "四局制" : "六局制", comment: ""))
                                .setupChoiceText(selected: draft.tennisGamesPerSet == games)
                                .frame(maxWidth: .infinity)
                                .frame(height: SetupDialogFieldMetrics.choiceHeight)
                                .background(getChipBackgroundColor(selected: draft.tennisGamesPerSet == games))
                                .clipShape(RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if draft.tennisGamesPerSet == 4 {
                    Text(NSLocalizedString("tennis_short_set_help", value: "先胜 4 局且领先 2 局；4:4 时进行抢七决胜局", comment: "Short tennis set explanation"))
                        .font(SetupTokens.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: Theme.sm) {
                HStack(spacing: Theme.sm) {
                    ForEach(SportsSetupDraft.tennisTieBreakPresets, id: \.self) { points in
                        Button {
                            draft.regularTieBreakPoints = points
                        } label: {
                            Text(tennisTiebreakOptionText(points))
                                .setupChoiceText(selected: draft.regularTieBreakPoints == points)
                                .frame(maxWidth: .infinity)
                                .frame(height: SetupDialogFieldMetrics.choiceHeight)
                                .background(getChipBackgroundColor(selected: draft.regularTieBreakPoints == points))
                                .clipShape(RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            VStack(alignment: .leading, spacing: Theme.sm) {
                chipRow(options: ["advantage", "no_ad"], selection: $draft.tennisDeuceMode) { value in
                    value == "no_ad"
                        ? NSLocalizedString("tennis_deuce_option_no_ad", value: "无占先", comment: "")
                        : NSLocalizedString("tennis_deuce_option_advantage", value: "占先", comment: "")
                }
            }
        }
    }

    @ViewBuilder
    private func buildSoftTennisSettings() -> some View {
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(NSLocalizedString("soft_tennis_match_games", value: "整场局数", comment: "Soft tennis total match games"))
                .settingsLabelStyle()
            SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                ForEach([7, 9], id: \.self) { games in
                    numberChip(games, selection: $draft.softTennisMatchGames)
                }
            }
        }
    }

    @ViewBuilder
    private func buildPadelSettings() -> some View {
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(NSLocalizedString("padel_deuce_mode", value: "平分规则", comment: "Padel deuce mode"))
                .settingsLabelStyle()
            SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                ForEach(PadelDeuceMode.allCases, id: \.self) { mode in
                    let selected = draft.padelDeuceMode == mode
                    HStack(spacing: 0) {
                        Button {
                            draft.padelDeuceMode = mode
                        } label: {
                            Text(padelModeTitle(mode))
                                .setupChoiceText(selected: selected)
                                .padding(.leading, Theme.spacing)
                                .padding(.trailing, mode == .starPoint ? SetupTokens.small : Theme.spacing)
                                .frame(minWidth: SetupTokens.numberInput, minHeight: SetupDialogFieldMetrics.choiceHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        if mode == .starPoint {
                            SystemHelpButton(
                                title: padelModeTitle(mode),
                                message: NSLocalizedString("padel_star_point_help", comment: ""),
                                iconFontSize: SetupDialogFieldMetrics.labelSize,
                                iconColor: selected ? Theme.textOnPrimary : Theme.textSecondary,
                                accessibilityIdentifier: "padel_star_point_help"
                            )
                            .padding(.trailing, SetupTokens.small)
                        }
                    }
                    .background(getChipBackgroundColor(selected: selected))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous))
                }
            }
        }
    }

    private func padelModeTitle(_ mode: PadelDeuceMode) -> String {
        switch mode {
        case .advantage: return NSLocalizedString("padel_advantage", value: "占先", comment: "")
        case .goldenPoint: return NSLocalizedString("padel_golden_point", value: "黄金分", comment: "")
        case .starPoint: return NSLocalizedString("padel_star_point", value: "星星分", comment: "")
        }
    }

    @ViewBuilder
    private func buildDouniuSettings() -> some View {
        VStack(spacing: Theme.sm) {
            Text(NSLocalizedString("douniu_target_label", comment: "")).settingsLabelStyle()
            customNumberChipGrid(
                presets: DouniuRules.targetPresets(mode: DouniuRules.normalizeMode(draft.douniuMode)),
                selection: $draft.douniuTarget,
                text: $draft.douniuCustomTargetText,
                maxValue: 999,
                minimumValue: 1,
                field: .douniuTarget
            )
        }
        VStack(spacing: Theme.sm) {
            Text(NSLocalizedString("douniu_scoring_label", comment: "")).settingsLabelStyle()
            Picker("", selection: $draft.douniuScoringSystem) {
                Text(NSLocalizedString("douniu_scoring_1_2", comment: "")).tag(DouniuScoringSystem.oneTwo.rawValue)
                Text(NSLocalizedString("douniu_scoring_2_3", comment: "")).tag(DouniuScoringSystem.twoThree.rawValue)
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private func buildPointsPerSetSection() -> some View {
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(NSLocalizedString("points_per_set", value: "每局分数", comment: "Points per set"))
                .settingsLabelStyle()
            customNumberChipGrid(
                presets: pointPresets,
                selection: $draft.selectedPointsPerSet,
                text: $draft.customPointsText,
                maxValue: 999,
                field: .points
            )
        }
    }

    @ViewBuilder
    private func buildPickleballSettings() -> some View {
        buildMatchCompletionSection(useTennisWording: false)
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(NSLocalizedString("pickleball_target_score", value: "目标分", comment: ""))
                .settingsLabelStyle()
            // 安卓 3.4：目标分放开到 1–99。保留 11/15/21 快捷档位，
            // 其余整数走同文件已有的自定义数值输入（铅笔 chip → 数字键盘）。
            customNumberChipGrid(
                presets: SportsSetupDraft.pickleballTargetPresets,
                selection: $draft.pickleballTargetScore,
                text: $draft.customPickleballTargetText,
                maxValue: RallyRuleSet.pickleballTargetScoreRange.upperBound,
                minimumValue: RallyRuleSet.pickleballTargetScoreRange.lowerBound,
                field: .pickleballTarget
            )
        }
        .onChange(of: draft.pickleballTargetScore) { _, target in
            // 封顶分（scoreCap）只在目标分 11 时保留，其余目标分继续置 nil。
            if target != 11 { draft.pickleballScoreCap = nil }
        }
        if draft.pickleballTargetScore == 11 {
            VStack(alignment: .leading, spacing: Theme.sm) {
                Text(NSLocalizedString("pickleball_score_cap", value: "最高分上限", comment: ""))
                    .settingsLabelStyle()
                SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                    optionalNumberChip(nil, label: NSLocalizedString("pickleball_no_cap", value: "无", comment: ""), selection: $draft.pickleballScoreCap)
                    optionalNumberChip(13, label: "13", selection: $draft.pickleballScoreCap)
                    optionalNumberChip(15, label: "15", selection: $draft.pickleballScoreCap)
                }
            }
        }
        if pickleballScoringControl == .choices {
            pickleballScoringChoices()
        } else {
            settingsToggle("pickleball_rally_scoring", fallback: "每球得分", value: $draft.pickleballUseRallyScoring)
        }
    }

    /// 定稿的「发球方得分／每球得分」两枚选项；状态与本机 Setup 的开关同源。
    private func pickleballScoringChoices() -> some View {
        HStack(spacing: Theme.sm) {
            ForEach([false, true], id: \.self) { rally in
                let selected = draft.pickleballUseRallyScoring == rally
                Button {
                    dismissCustomFocus()
                    draft.pickleballUseRallyScoring = rally
                } label: {
                    Text(rally
                         ? NSLocalizedString("pickleball_rally_scoring", value: "每球得分", comment: "Rally scoring")
                         : GroupMatchSetupBridge.serverScoringText)
                        .setupChoiceText(selected: selected)
                        .lineLimit(1)
                        .minimumScaleFactor(SetupTokens.labelFit)
                        .frame(maxWidth: .infinity)
                        .frame(height: SetupDialogFieldMetrics.choiceHeight)
                        .background(getChipBackgroundColor(selected: selected))
                        .clipShape(RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier(rally ? "setup_pickleball_rally_scoring" : "setup_pickleball_server_scoring")
            }
        }
    }

    @ViewBuilder
    private func buildFoosballSettings() -> some View {
        buildMatchCompletionSection(useTennisWording: false)
        buildPointsPerSetSection()
        settingsToggle("foosball_final_win_by_two", fallback: "决胜局净胜 2 分", value: $draft.foosballWinByTwo)
        if draft.foosballWinByTwo {
            VStack(alignment: .leading, spacing: Theme.sm) {
                Text(NSLocalizedString("foosball_final_score_cap", value: "决胜局最高分上限", comment: ""))
                    .settingsLabelStyle()
                SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                    Button {
                        dismissCustomFocus()
                        draft.foosballScoreCap = nil
                        draft.customFoosballScoreCapText = ""
                    } label: {
                        Text(NSLocalizedString("pickleball_no_cap", value: "无", comment: ""))
                            .setupChoiceText(selected: draft.foosballScoreCap == nil && !isCustomValueActive(.foosballScoreCap))
                            .padding(.horizontal, Theme.sm)
                            .frame(minWidth: numberChipSize, minHeight: numberChipSize)
                            .background(getChipBackgroundColor(selected: draft.foosballScoreCap == nil && !isCustomValueActive(.foosballScoreCap)))
                            .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    ForEach([8, 10], id: \.self) { value in
                        Button {
                            dismissCustomFocus()
                            draft.foosballScoreCap = value
                            draft.customFoosballScoreCapText = ""
                        } label: {
                            Text("\(value)")
                                .setupChoiceText(selected: draft.foosballScoreCap == value && !isCustomValueActive(.foosballScoreCap))
                                .frame(width: numberChipSize, height: numberChipSize)
                                .background(getChipBackgroundColor(selected: draft.foosballScoreCap == value && !isCustomValueActive(.foosballScoreCap)))
                                .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    customOptionalNumberChip(
                        selection: $draft.foosballScoreCap,
                        text: $draft.customFoosballScoreCapText,
                        maxValue: 99
                    )
                }
                // 封顶分越界不再红字拦截：开赛时由 SetupInputCorrection.scoreCap 夹到
                // [每局分数, 99]，与安卓一致。
            }
        }
    }

    @ViewBuilder
    private func buildEightBallSettings() -> some View {
        if draft.billiardsMode != "race" && draft.billiardsMode != "doubles" {
            EmptyView()
        } else {
            let isPair = draft.billiardsMode == "doubles"
        // 反馈 cmwwtql5d0dlxv5idphmd6zqg：档位按台球口语叫「抢局」，数字即 race-to 目标
        // （引擎 finished = points >= targetPoints，本来就是先赢 N 局获胜）。
        // 档位只显示纯数字，几局几胜/让局上限等解释收进问号说明，外文界面无需翻译「抢」字。
        VStack(alignment: .leading, spacing: Theme.sm) {
            HStack(spacing: SetupTokens.small) {
                Text(NSLocalizedString("eight_ball_race_to", value: "抢局", comment: "Eight-ball race target label"))
                    .setupFieldLabel()
                SystemHelpButton(
                    title: NSLocalizedString("eight_ball_race_to", value: "抢局", comment: "Eight-ball race target label"),
                    message: [
                        NSLocalizedString("eight_ball_race_help_detail", comment: ""),
                        NSLocalizedString("eight_ball_single_no_handicap", comment: "")
                    ].joined(separator: "\n\n"),
                    iconFontSize: SetupDialogFieldMetrics.labelSize,
                    accessibilityIdentifier: "eight_ball_race_help"
                )
            }
            .frame(maxWidth: .infinity)
            customNumberChipGrid(
                presets: SportsSetupDraft.eightBallRacePresets,
                selection: $draft.selectedMaxSets,
                text: $draft.customMaxSetsText,
                maxValue: 99,
                field: .sets
            )
        }
        let offersHandicapChoice = !isPair && showsMatchFeatures && allowsRaceShotTracking
        if offersHandicapChoice {
            handicapSelector
        }
        if draft.selectedMaxSets > 1 && (!offersHandicapChoice || draft.handicapChoice.includesRacks) {
            VStack(alignment: .leading, spacing: Theme.sm) {
                handicapHeading(
                    NSLocalizedString("eight_ball_handicap", value: "让局", comment: ""),
                    helpKey: "eight_ball_handicap_help"
                )
                chipRow(options: offersHandicapChoice ? ["team2", "team1"] : ["team2", "none", "team1"], selection: $draft.eightBallHandicapMode) { value in
                    switch value {
                    case "team2":
                        return isPair
                            ? NSLocalizedString("pair_red_gives", value: "红让蓝", comment: "")
                            : NSLocalizedString("eight_ball_left_lets_right", value: "左让右", comment: "")
                    case "team1":
                        return isPair
                            ? NSLocalizedString("pair_blue_gives", value: "蓝让红", comment: "")
                            : NSLocalizedString("eight_ball_right_lets_left", value: "右让左", comment: "")
                    default:
                        return NSLocalizedString("eight_ball_handicap_none", value: "不让", comment: "Start without a handicap")
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                if draft.eightBallHandicapMode != "none" {
                    Text(NSLocalizedString("billiards_group_handicap", value: "让局数", comment: ""))
                        .settingsLabelStyle()
                    if isPair {
                        customNumberChipGrid(
                            presets: Array(1...min(5, draft.selectedMaxSets - 1)),
                            selection: $draft.eightBallHandicapRacks,
                            text: $pairBonusText,
                            maxValue: draft.selectedMaxSets - 1,
                            minimumValue: 1,
                            field: .pairBonus
                        )
                        .onChange(of: draft.selectedMaxSets, initial: true) { _, target in
                            let racks = max(1, min(draft.eightBallHandicapRacks, target - 1))
                            draft.eightBallHandicapRacks = racks
                            pairBonusText = racks > 5 ? String(racks) : ""
                        }
                    } else {
                        SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                            ForEach(Array(1..<draft.selectedMaxSets), id: \.self) { racks in
                                numberChip(racks, selection: $draft.eightBallHandicapRacks)
                            }
                        }
                        .onAppear {
                            draft.eightBallHandicapRacks = min(max(1, draft.eightBallHandicapRacks), draft.selectedMaxSets - 1)
                        }
                    }
                }
            }
        }
        if !isPair && (!offersHandicapChoice || draft.handicapChoice.includesBalls) {
            buildEightBallBallHandicapSettings(hasSelector: offersHandicapChoice)
        }
        if isPair {
            if draft.selectedMaxSets > 1 {
                pairBreakOrder(selection: $draft.pairWinnerBreak)
            }
        }
        }
    }

    private var handicapSelector: some View {
        VStack(spacing: Theme.sm) {
            handicapHeading(NSLocalizedString("eight_handicap_title", comment: ""), helpKey: "eight_handicap_help")
            HStack(spacing: 0) {
                ForEach(SportsSetupDraft.HandicapChoice.allCases, id: \.self) { choice in
                    let selected = draft.handicapChoice == choice
                    let unavailable = choice.includesRacks && draft.selectedMaxSets <= 1
                    Button {
                        dismissCustomFocus()
                        draft.selectHandicap(choice)
                    } label: {
                        Text(NSLocalizedString("eight_handicap_" + choice.rawValue, comment: ""))
                            .setupChoiceText(selected: selected, idle: Theme.textSecondary)
                            .lineLimit(2)
                            .minimumScaleFactor(SetupTokens.tightFit)
                            .frame(maxWidth: .infinity, minHeight: SetupDialogFieldMetrics.choiceHeight)
                            .background(selected ? Theme.primary : Theme.transparent, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(unavailable)
                    .opacity(unavailable ? SetupTokens.unavailable : 1)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("eight_handicap_" + choice.rawValue)
                }
            }
            .padding(SetupTokens.mini)
            .background(getChipBackgroundColor(selected: false), in: Capsule())
        }
    }

    private func handicapHeading(_ title: String, helpKey: String) -> some View {
        HStack(spacing: SetupTokens.small) {
            Text(title)
                .setupFieldLabel()
                .multilineTextAlignment(.center)
            SystemHelpButton(
                title: title,
                message: NSLocalizedString(helpKey, comment: "Eight-ball handicap rules"),
                iconFontSize: SetupDialogFieldMetrics.labelSize,
                accessibilityIdentifier: helpKey
            )
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func buildEightBallBallHandicapSettings(hasSelector: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            handicapHeading(
                NSLocalizedString("eight_ball_ball_handicap", value: "让球", comment: "Eight-ball ball handicap label"),
                helpKey: "eight_ball_ball_handicap_help"
            )
            chipRow(options: hasSelector ? ["team2", "team1"] : ["team2", "none", "team1"],
                    selection: $draft.eightBallBallHandicapBeneficiary) { value in
                if value == "none" { return NSLocalizedString("eight_ball_handicap_none", comment: "") }
                return value == "team2"
                    ? NSLocalizedString("eight_ball_ball_handicap_left_lets_right", value: "左让右", comment: "")
                    : NSLocalizedString("eight_ball_ball_handicap_right_lets_left", value: "右让左", comment: "")
            }
            .environment(\.layoutDirection, .leftToRight)

            if draft.eightBallBallHandicapBeneficiary != "none" {
                Text(NSLocalizedString("eight_ball_ball_handicap_method", value: "让球方式", comment: "")).settingsLabelStyle()
                chipRow(options: ["front", "back", "front_back"], selection: $draft.eightBallBallHandicapMethod) { value in
                    switch value {
                    case "front":
                        return NSLocalizedString("eight_ball_ball_handicap_method_front", value: "前让", comment: "")
                    case "back":
                        return NSLocalizedString("eight_ball_ball_handicap_method_back", value: "后让", comment: "")
                    default:
                        return NSLocalizedString("eight_ball_ball_handicap_method_front_back", value: "前一后一", comment: "")
                    }
                }
                .environment(\.layoutDirection, .leftToRight)

                if draft.eightBallBallHandicapMethod != "front_back" {
                    Text(NSLocalizedString("eight_ball_ball_handicap_count", value: "让球数", comment: "")).settingsLabelStyle()
                    SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                        ForEach([1, 2, 3], id: \.self) { count in
                            numberChip(count, selection: $draft.eightBallBallHandicapCount)
                        }
                    }
                }

                if draft.eightBallBallHandicapMethod != "back" {
                    Text(NSLocalizedString("eight_ball_ball_handicap_picker", value: "谁挑球", comment: "")).settingsLabelStyle()
                    let names = EightBallBallHandicapPresenter.resolveRoleNames(
                        beneficiary: draft.eightBallBallHandicapBeneficiary == "team1" ? .team1 : .team2,
                        team1Name: draft.team1Name,
                        team2Name: draft.team2Name
                    )
                    chipRow(options: ["beneficiary", "giver"], selection: $draft.eightBallBallHandicapPicker) { value in
                        value == "giver"
                            ? String(format: NSLocalizedString("eight_ball_ball_handicap_picker_giver", value: "让球方（%1$@）", comment: ""), names.giver)
                            : String(format: NSLocalizedString("eight_ball_ball_handicap_picker_beneficiary", value: "被让方（%1$@）", comment: ""), names.beneficiary)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }

                if let preview = eightBallBallHandicapPreviewText {
                    Text(preview)
                        .font(SetupTokens.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 当前表单态归一化后的让球配置；未开启或非法时为 nil。
    private var eightBallBallHandicapConfig: EightBallBallHandicap? {
        EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: draft.eightBallBallHandicapBeneficiary,
            methodRaw: draft.eightBallBallHandicapMethod,
            count: draft.eightBallBallHandicapCount,
            pickerRaw: draft.eightBallBallHandicapPicker
        )
    }

    private var eightBallBallHandicapPreviewText: String? {
        guard let config = eightBallBallHandicapConfig else { return nil }
        return EightBallBallHandicapPresenter.preview(
            config: config,
            team1Name: draft.team1Name,
            team2Name: draft.team2Name
        )
    }

    private func pairBreakOrder(selection: Binding<Bool>, snooker: Bool = false) -> some View {
        let alternate = snooker ? NSLocalizedString("three_pool_alternate_breaks", comment: "")
                                : NSLocalizedString("nine_ball_alternate_breaks", comment: "")
        let winner = NSLocalizedString("nine_ball_winner_breaks", comment: "")
        return Menu {
            Picker(NSLocalizedString("nine_ball_break_order", comment: ""), selection: selection) {
                Text(alternate).tag(false)
                Text(winner).tag(true)
            }
        } label: {
            HStack(spacing: SetupTokens.small) {
                Text(NSLocalizedString("nine_ball_break_order", comment: "")).setupFieldLabel()
                Spacer(minLength: 8)
                Text(selection.wrappedValue ? winner : alternate)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                Image(systemName: "chevron.forward").foregroundStyle(Theme.textSecondary)
            }
            .font(SetupTokens.label)
            .foregroundStyle(Theme.textPrimary)
            .frame(minHeight: SetupDialogFieldMetrics.choiceHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(snooker ? "snooker_break_order" : "pair_break_order")
        .accessibilityValue(selection.wrappedValue ? winner : alternate)
    }

    @ViewBuilder
    private func buildSnookerSettings() -> some View {
        let primaryPresets = [1, 3, 5, 7]
        let titleVip = session?.isVIP ?? false
        let titleAvailable = titleVip || snookerTitleRemaining > 0
        VStack(alignment: .leading, spacing: draft.isSingles ? 12 : 8) {
            VStack(alignment: .leading, spacing: Theme.sm) {
                Text(NSLocalizedString("snooker_frames", value: "局数", comment: "")).settingsLabelStyle()
                customNumberChipGrid(
                    presets: primaryPresets,
                    selection: $draft.selectedMaxSets,
                    text: $draft.customMaxSetsText,
                    maxValue: 99,
                    field: .sets
                )
            }
            if allowsSnookerRedSelection {
                VStack(alignment: .leading, spacing: Theme.sm) {
                    Text(NSLocalizedString("snooker_reds", comment: "")).settingsLabelStyle()
                    SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                        ForEach([6, 10, 15], id: \.self) { count in
                            numberChip(count, selection: $draft.snookerInitialReds)
                                .accessibilityIdentifier("snooker_setup_reds_\(count)")
                        }
                    }
                }
            }
            if !draft.isSingles && draft.correctedMaxSets(for: .snooker) > 1 {
                pairBreakOrder(selection: $draft.snookerWinnerBreaks, snooker: true)
            }
            // 对齐安卓 TrialFeatureSwitchRow / 鸿蒙 SnookerTitleSetting：
            // 比赛抬头 3 场限免，会员不限；限免用尽时开关保持关闭并弹升级入口。
            Toggle(isOn: Binding(
                get: { draft.matchTitleEnabled && titleAvailable },
                set: { toggleSnookerTitle($0) }
            )) {
                HStack(spacing: SetupTokens.small) {
                    Text(NSLocalizedString("match_title", value: "比赛抬头", comment: ""))
                        .setupFieldLabel()
                    SetupMembershipBadge()
                    if !titleVip {
                        Text(SnookerTitleQuota.text(remaining: snookerTitleRemaining))
                            .font(SetupTokens.detail)
                            .foregroundStyle(SnookerTitleQuota.color(remaining: snookerTitleRemaining))
                            .accessibilityIdentifier("setup_snooker_match_title_quota")
                    }
                }
            }
            .tint(Theme.primary)
            .trailingSwitchClearance()
            .accessibilityIdentifier("setup_snooker_match_title_switch")
            if draft.matchTitleEnabled && titleAvailable {
                TextField(
                    NSLocalizedString("match_title_placeholder", value: "例如：2026 城市公开赛", comment: "Snooker match title placeholder"),
                    text: Binding(
                        get: { draft.matchTitle },
                        set: { draft.matchTitle = ScoreboardMatchTitlePolicy.limitInput($0) }
                    )
                )
                .font(SetupTokens.input)
                .foregroundStyle(Theme.textPrimary)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("setup_snooker_match_title_input")
            }
        }
        .onAppear { refreshSnookerTitleQuota() }
        .onChange(of: session?.isVIP ?? false) { _, _ in refreshSnookerTitleQuota() }
        .matchTitleTrialGate(isPresented: $showSnookerTitleTrialGate) { granted in
            snookerTitleRemaining = MatchTitleAccess.remaining()
            draft.matchTitleEnabled = granted
        }
    }

    private func refreshSnookerTitleQuota() {
        snookerTitleRemaining = MatchTitleAccess.remaining()
        let isVip = session?.isVIP ?? false
        if !isVip && snookerTitleRemaining == 0 {
            draft.matchTitleEnabled = false
        }
    }

    private func toggleSnookerTitle(_ enabled: Bool) {
        snookerTitleRemaining = MatchTitleAccess.remaining()
        guard enabled else {
            draft.matchTitleEnabled = false
            return
        }
        if (session?.isVIP ?? false) || snookerTitleRemaining > 0 {
            draft.matchTitleEnabled = true
        } else {
            showSnookerTitleTrialGate = true
        }
    }

    @ViewBuilder
    private func buildSetCountSettings(title: String, presets: [Int]) -> some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Text(title).settingsLabelStyle()
            customNumberChipGrid(
                presets: presets,
                selection: $draft.selectedMaxSets,
                text: $draft.customMaxSetsText,
                maxValue: 99,
                field: .sets
            )
        }
    }

    /// Keep input fields mounted when the keyboard changes the scroll viewport.
    private func customNumberChipGrid(
        presets: [Int],
        selection: Binding<Int>,
        text: Binding<String>,
        maxValue: Int,
        minimumValue: Int = 0,
        field: CustomField
    ) -> some View {
        SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
            ForEach(presets, id: \.self) { value in
                numberChip(value, selection: selection, customField: field) {
                    text.wrappedValue = ""
                }
            }
            customNumberChip(
                selection: selection,
                text: text,
                maxValue: maxValue,
                minimumValue: minimumValue,
                field: field
            )
        }
    }

    private var pointPresets: [Int] {
        draft.pointPresets(for: gameType)
    }

    private func chipRow(
        options: [String],
        selection: Binding<String>,
        label: @escaping (String) -> String
    ) -> some View {
        HStack(spacing: Theme.sm) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection.wrappedValue = option
                } label: {
                    Text(label(option))
                        .setupChoiceText(selected: selection.wrappedValue == option)
                        .frame(maxWidth: .infinity)
                        .frame(height: SetupDialogFieldMetrics.choiceHeight)
                        .background(getChipBackgroundColor(selected: selection.wrappedValue == option))
                        .clipShape(RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func numberChip(
        _ value: Int,
        selection: Binding<Int>,
        customField: CustomField? = nil,
        onSelect: @escaping () -> Void = {}
    ) -> some View {
        let isSelected = selection.wrappedValue == value
            && !(customField.map { isCustomValueActive($0) } ?? false)
        return Button {
            dismissCustomFocus()
            selection.wrappedValue = value
            onSelect()
        } label: {
            Text("\(value)")
                .setupChoiceText(selected: isSelected)
                .frame(width: numberChipSize, height: numberChipSize)
                .background(getChipBackgroundColor(selected: isSelected))
                .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func customNumberChip(
        selection: Binding<Int>,
        text: Binding<String>,
        maxValue: Int,
        minimumValue: Int = 0,
        field: CustomField
    ) -> some View {
        if !text.wrappedValue.isEmpty || isEditingCustomField(field) {
            TextField(NSLocalizedString("custom", value: "自定义", comment: ""), text: Binding(
                get: { text.wrappedValue },
                set: { rawValue in
                    guard requestedCustomField == field else { return }
                    let limit = String(maxValue).count
                    let sanitized = normalizedDecimalDigits(rawValue, limit: limit)
                    let value = max(minimumValue, min(maxValue, Int(sanitized) ?? 0))
                    text.wrappedValue = (field == .pairBonus || field == .douniuTarget) && !sanitized.isEmpty ? String(value) : sanitized
                    selection.wrappedValue = field == .douniuTarget && sanitized.isEmpty
                        ? DouniuRules.defaultTarget(mode: DouniuRules.normalizeMode(draft.douniuMode))
                        : value
                }
            ), selection: customTextSelection(field))
            .keyboardType(.numberPad)
            .focused($focusedCustomField, equals: field)
            .task(id: requestedCustomField) { await focusRequestedCustomField(field) }
            .multilineTextAlignment(.center)
            .font(SetupTokens.label)
            .foregroundStyle(Theme.textPrimary)
            .frame(width: customInputWidth, height: numberChipSize)
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
            .accessibilityIdentifier("setup_custom_\(field.rawValue)_field")
            .id("setup_custom_\(field.rawValue)")
        } else {
            Button {
                text.wrappedValue = selection.wrappedValue > 0
                    ? String(selection.wrappedValue)
                    : String(max(1, minimumValue))
                requestedCustomField = field
            } label: {
                Image(systemName: "pencil")
                    .font(SetupTokens.rowTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: numberChipSize, height: numberChipSize)
                    .background(Theme.dialogControlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("custom", value: "自定义", comment: ""))
            .accessibilityIdentifier("setup_custom_\(field.rawValue)_button")
        }
    }

    private func optionalNumberChip(
        _ value: Int?,
        label: String,
        selection: Binding<Int?>
    ) -> some View {
        Button {
            dismissCustomFocus()
            selection.wrappedValue = value
        } label: {
            Text(label)
                .setupChoiceText(selected: selection.wrappedValue == value)
                .padding(.horizontal, value == nil ? Theme.sm : 0)
                .frame(minWidth: numberChipSize, minHeight: numberChipSize)
                .background(getChipBackgroundColor(selected: selection.wrappedValue == value))
                .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection.wrappedValue == value ? .isSelected : [])
    }

    @ViewBuilder
    private func customOptionalNumberChip(
        selection: Binding<Int?>,
        text: Binding<String>,
        maxValue: Int
    ) -> some View {
        let isCustomActive = isEditingCustomField(.foosballScoreCap) || !text.wrappedValue.isEmpty
            || (selection.wrappedValue != nil && selection.wrappedValue != 8 && selection.wrappedValue != 10)
        if isCustomActive {
            TextField(NSLocalizedString("custom", value: "自定义", comment: ""), text: Binding(
                get: { text.wrappedValue },
                set: { rawValue in
                    guard requestedCustomField == .foosballScoreCap else { return }
                    let limit = String(maxValue).count
                    let sanitized = normalizedDecimalDigits(rawValue, limit: limit)
                    text.wrappedValue = sanitized
                    if let value = Int(sanitized), value >= 1 {
                        selection.wrappedValue = min(maxValue, value)
                    } else {
                        selection.wrappedValue = nil
                    }
                }
            ), selection: customTextSelection(.foosballScoreCap))
            .keyboardType(.numberPad)
            .focused($focusedCustomField, equals: .foosballScoreCap)
            .task(id: requestedCustomField) { await focusRequestedCustomField(.foosballScoreCap) }
            .multilineTextAlignment(.center)
            .font(SetupTokens.label)
            .foregroundStyle(Theme.textPrimary)
            .frame(width: customInputWidth, height: numberChipSize)
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
            .accessibilityIdentifier("setup_custom_foosballScoreCap_field")
            .id("setup_custom_foosballScoreCap")
        } else {
            Button {
                let seed = selection.wrappedValue ?? 12
                text.wrappedValue = String(seed)
                selection.wrappedValue = seed
                requestedCustomField = .foosballScoreCap
            } label: {
                Image(systemName: "pencil")
                    .font(SetupTokens.rowTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: numberChipSize, height: numberChipSize)
                    .background(Theme.dialogControlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("custom", value: "自定义", comment: ""))
            .accessibilityIdentifier("setup_custom_foosballScoreCap_button")
        }
    }

    private func settingsToggle(_ key: String, fallback: String, value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            Text(NSLocalizedString(key, value: fallback, comment: ""))
                .setupFieldLabel()
        }
        .tint(Theme.primary)
        .trailingSwitchClearance()
    }

    private var matchCompletionPresets: [Int] {
        draft.matchCompletionPresets(for: gameType)
    }

    /// Presets used by the currently visible “局数/盘数” chips (not only classic best-of).
    private var frameCountPresets: [Int] {
        draft.frameCountPresets(for: gameType)
    }

    @ViewBuilder
    private func buildMatchCompletionSection(useTennisWording: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Button(action: { completionModeExpanded.toggle() }) {
                HStack(spacing: Theme.xs) {
                    Text(useTennisWording
                         ? NSLocalizedString("match_completion_sets_tennis", value: "盘数", comment: "")
                         : NSLocalizedString("match_completion_sets", value: "局数", comment: ""))
                    Text("·")
                    Text(matchCompletionModeTitle(draft.matchCompletionMode))
                    Image(systemName: completionModeExpanded ? "chevron.up" : "chevron.down")
                        .font(SetupTokens.detailEmphasis)
                        .foregroundColor(Theme.textSecondary)
                }
                .setupFieldLabel()
                .frame(maxWidth: .infinity, minHeight: SetupDialogFieldMetrics.choiceHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("match_completion_mode_selector")
            .popover(isPresented: $completionModeExpanded, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                VStack(spacing: Theme.sm) {
                    ForEach(MatchCompletionMode.allCases, id: \.self) { mode in
                        Button(action: {
                            draft.matchCompletionMode = mode
                            draft.syncPickleballTargetForSets(gameType: gameType)
                            completionModeExpanded = false
                        }) {
                            VStack(spacing: Theme.xs) {
                                Text(matchCompletionModeTitle(mode))
                                    .font(mode == draft.matchCompletionMode ? SetupTokens.inputEmphasis : SetupTokens.input)
                                    .foregroundStyle(mode == draft.matchCompletionMode ? Theme.textOnPrimary : Theme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .multilineTextAlignment(.center)
                                Text(matchCompletionModeDescription(mode, useTennisWording: useTennisWording))
                                    .font(SetupTokens.caption)
                                    .foregroundStyle(mode == draft.matchCompletionMode ? SetupTokens.detailOnAccent : Theme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupTokens.largeRow)
                            .padding(.horizontal, SetupTokens.fieldInset)
                            .background(mode == draft.matchCompletionMode ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.spacing)
                .padding(.vertical, SetupTokens.controlInset)
                .frame(width: useTennisWording ? SetupTokens.tennisOptionsWidth : SetupTokens.matchOptionsWidth)
                .presentationCompactAdaptation(.popover)
            }

            SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                ForEach(matchCompletionPresets, id: \.self) { sets in
                    let isSelected = draft.selectedMaxSets == sets && !isCustomValueActive(.sets)
                    Button(action: {
                        dismissCustomFocus()
                        draft.selectMatchCompletionPreset(sets, gameType: gameType)
                    }) {
                        Text("\(sets)")
                            .setupChoiceText(selected: isSelected)
                            .frame(width: numberChipSize, height: numberChipSize)
                            .background(getChipBackgroundColor(selected: isSelected))
                            .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("setup_match_sets_\(sets)")
                }

                if !matchCompletionPresets.contains(draft.selectedMaxSets) || isCustomValueActive(.sets) {
                    TextField(NSLocalizedString("custom", value: "自定义", comment: ""), text: Binding(
                        get: { draft.customMaxSetsText },
                        set: { rawValue in
                            // A removed editor can send its final value after a preset is selected.
                            guard requestedCustomField == .sets else { return }
                            let sanitized = normalizedDecimalDigits(rawValue, limit: 2)
                            draft.customMaxSetsText = sanitized
                            draft.selectedMaxSets = Int(sanitized) ?? 0
                            draft.syncPickleballTargetForSets(gameType: gameType)
                        }
                    ), selection: customTextSelection(.sets))
                    .keyboardType(.numberPad)
                    .focused($focusedCustomField, equals: .sets)
                    .task(id: requestedCustomField) { await focusRequestedCustomField(.sets) }
                    .multilineTextAlignment(.center)
                    .font(SetupTokens.label)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: customInputWidth, height: numberChipSize)
                    .background(Theme.dialogControlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
                    .accessibilityIdentifier("custom_max_sets_field")
                    .id("setup_custom_sets")
                } else {
                    Button(action: {
                        draft.customMaxSetsText = String(max(1, draft.selectedMaxSets))
                        requestedCustomField = .sets
                    }) {
                        Image(systemName: "pencil")
                            .font(SetupTokens.rowTitle)
                            .foregroundColor(Theme.textPrimary)
                            .frame(width: numberChipSize, height: numberChipSize)
                            .background(Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: numberChipCornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("custom", value: "自定义", comment: ""))
                    .accessibilityIdentifier("custom_match_sets_button")
                }
            }

            // 偶数局不再红字拦截：开赛时自动 +1，并提示实际使用的局数（安卓 setup_auto_odd_sets）。
        }
    }

    private func matchCompletionModeTitle(_ mode: MatchCompletionMode) -> String {
        mode == .playAll
            ? NSLocalizedString("match_completion_play_all", value: "打满", comment: "")
            : NSLocalizedString("match_completion_classic", value: "经典", comment: "")
    }

    private func matchCompletionModeDescription(_ mode: MatchCompletionMode, useTennisWording: Bool) -> String {
        switch (mode, useTennisWording) {
        case (.bestOf, false):
            return NSLocalizedString("match_completion_classic_description", value: "如五局三胜，提前决出胜负", comment: "")
        case (.playAll, false):
            return NSLocalizedString("match_completion_play_all_description", value: "如五局全部打完，可能出现平局", comment: "")
        case (.bestOf, true):
            return NSLocalizedString("match_completion_classic_tennis_description", value: "如五盘三胜，提前决出胜负", comment: "")
        case (.playAll, true):
            return NSLocalizedString("match_completion_play_all_tennis_description", value: "如五盘全部打完，可能出现平局", comment: "")
        }
    }
    private var usesPlayerCommonNames: Bool {
        ScoreboardCommonNamePolicy.nameType(for: gameType) == .player
    }

    private func pingpongSetOptionText(_ sets: Int) -> String {
        switch sets {
        case 3:
            return NSLocalizedString("pingpong_set_option_best_of_3", comment: "")
        case 5:
            return NSLocalizedString("pingpong_set_option_best_of_5", comment: "")
        case 7:
            return NSLocalizedString("pingpong_set_option_best_of_7", comment: "")
        default:
            return "Best of \(sets)"
        }
    }

    private func tennisSetOptionText(_ sets: Int) -> String {
        switch sets {
        case 3:
            return NSLocalizedString("tennis_set_option_best_of_3", comment: "")
        case 5:
            return NSLocalizedString("tennis_set_option_best_of_5", comment: "")
        default:
            return "Best of \(sets)"
        }
    }

    private func tennisTiebreakOptionText(_ points: Int) -> String {
        switch points {
        case 7:
            return NSLocalizedString("tennis_tiebreak_option_7", value: "抢七", comment: "")
        case 10:
            return NSLocalizedString("tennis_tiebreak_option_10", value: "抢十", comment: "")
        default:
            return "\(points)"
        }
    }

    private func tennisFormatOptionText(_ format: String) -> String {
        switch format {
        case "tiebreak_7":
            return NSLocalizedString("tennis_scoring_mode_tiebreak_7", value: "抢七赛", comment: "")
        case "tiebreak_10":
            return NSLocalizedString("tennis_scoring_mode_tiebreak_10", value: "抢十赛", comment: "")
        default:
            return NSLocalizedString("tennis_scoring_mode_regular", value: "标准赛制", comment: "")
        }
    }
    
}

/// Wrap fixed-size choices without remounting the focused input when rows change.
struct SetupNumberChoicesLayout: Layout {
    var layoutDirection: LayoutDirection
    private let spacing: CGFloat = Theme.sm

    private func rows(for sizes: [CGSize], width: CGFloat) -> [[Int]] {
        var rows: [[Int]] = []
        var row: [Int] = []
        var rowWidth: CGFloat = 0
        for index in sizes.indices {
            let nextWidth = rowWidth + (row.isEmpty ? 0 : spacing) + sizes[index].width
            if !row.isEmpty && nextWidth > width {
                rows.append(row)
                row = []
                rowWidth = 0
            }
            rowWidth += (row.isEmpty ? 0 : spacing) + sizes[index].width
            row.append(index)
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let idealWidth = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(sizes.count - 1)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? idealWidth
        let rows = rows(for: sizes, width: width)
        let height = rows.reduce(CGFloat.zero) { height, row in
            height + (row.map { sizes[$0].height }.max() ?? 0)
        } + spacing * CGFloat(rows.count - 1)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for row in rows(for: sizes, width: bounds.width) {
            let rowWidth = row.reduce(CGFloat.zero) { $0 + sizes[$1].width } + spacing * CGFloat(row.count - 1)
            let rowHeight = row.map { sizes[$0].height }.max() ?? 0
            var x = (bounds.width - rowWidth) / 2
            for index in row {
                let size = sizes[index]
                let originX = layoutDirection == .rightToLeft
                    ? bounds.maxX - x - size.width
                    : bounds.minX + x
                subviews[index].place(
                    at: CGPoint(x: originX, y: y + (rowHeight - size.height) / 2),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += rowHeight + spacing
        }
    }
}

private struct PairPointField: View {
    let key: String
    @Binding var value: Double
    @State private var editing: String?
    @FocusState private var focused: Bool

    var body: some View {
        let title = NSLocalizedString(key, comment: "")
        HStack(spacing: Theme.sm) {
            Text(title).setupFieldLabel()
            Spacer(minLength: 8)
            TextField(PoolDoubles.pointText(value), text: Binding(
                get: { editing ?? PoolDoubles.pointText(value) },
                set: { raw in
                    guard let normalized = PoolDoubles.pointInput(raw) else { return }
                    editing = raw
                    if let points = Double(normalized) { value = points }
                }
            ))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .font(SetupTokens.row)
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, Theme.spacing)
            .frame(width: SetupTokens.wideInput, height: SetupDialogFieldMetrics.choiceHeight)
            .background(Theme.dialogControlBackground, in: Capsule())
            .focused($focused)
            .onChange(of: focused) { _, active in if !active { editing = nil } }
            .accessibilityLabel(title)
            .accessibilityIdentifier(key)
        }
        .padding(.leading, Theme.spacing)
    }
}
