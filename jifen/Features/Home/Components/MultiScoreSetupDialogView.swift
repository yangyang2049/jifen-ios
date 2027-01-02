import ScoreCore
import SwiftUI

private struct MultiSetupFieldScrollTarget: Equatable {
    let fieldID: String?
    let viewportHeight: CGFloat
}

/// 多人 / 卡牌 / 简单计分开局设置，对齐鸿蒙 CasualGameSetupDialog。
struct MultiScoreSetupDialogView: View {
    enum LayoutMode {
        case multiScore
        case doudizhu
        case uno
        case twoTeam
    }

    var gameType: GameType = .multiScoreboard
    var allowsDirectStart: Bool
    let isRoomSetup: Bool
    @State private var scoringMode: MultiScoreMode
    @AppStorage("multi_round_usage_hint_v1_shown") private var roundHelpSeen = false
    @State private var showRoundHelp = false
    @State private var alternativeMode: MultiRoundOptions
    var titleEmoji: String
    var titleKey: String
    var titleFallback: String
    var maxDialogHeight: CGFloat = SetupTokens.maxHeight
    var onConfirm: ((SportsSetupResult) -> Void)?
    var onCancel: (() -> Void)?

    @State private var selectedPlayerCount: Int
    @State private var playerCountDraftValid = true
    @State private var playerNames: [String]
    @State private var participantSelections: [String: ParticipantSelection] = [:]
    @State private var team1Name: String
    @State private var team2Name: String
    @State private var unoTargetScore: Int
    @State private var unoCustomTargetScoreText: String
    @State private var unoCustomTargetSelected: Bool
    @State private var unoCustomTargetRequested = false
    @State private var unoCustomTargetSelection: TextSelection?
    @FocusState private var unoCustomTargetFocused: Bool
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var customAdjustEnabled: Bool
    @State private var showMatchTime: Bool
    @State private var guandanTripleA: Bool
    @State private var guandanPassACondition: String
    @State private var guandanFallbackRank: String
    @State private var guandanTripleALose: Bool
    @State private var guandanCustomFallbackExpanded: Bool
    @State private var activeCommonNameIndex: Int? = nil
    @State private var activeTeamNameTarget: TeamNameTarget? = nil
    @State private var focusedSetupFieldID: String?
    @State private var showBulkNames = false
    /// 多人计分与 UNO 的「彩色 / 纯色」样式分开保存、分开使用。
    @State private var boardStyle: MultiScoreboardStyle
    @State private var unoBoardStyle: MultiScoreboardStyle
    @State private var showBoardStylePicker = false

    private enum TeamNameTarget: String, Identifiable {
        case team1
        case team2
        var id: String { rawValue }
    }

    private let commonNamesManager = CommonNamesManager.shared

    private var layoutMode: LayoutMode {
        switch gameType {
        case .doudizhu: return .doudizhu
        case .uno: return .uno
        case .guandan, .shengji, .simpleScore: return .twoTeam
        default: return .multiScore
        }
    }

    private static let unoTargetScoreFieldID = "setup_uno_target_score"

    private func updateFieldFocus(_ id: String, focused: Bool) {
        if focused {
            focusedSetupFieldID = id
        } else if focusedSetupFieldID == id {
            focusedSetupFieldID = nil
        }
    }

    private var playerCountRange: ClosedRange<Int> {
        switch layoutMode {
        case .uno: return 2...10
        case .multiScore: return MultiScoreCapacity.minPlayers...MultiScoreCapacity.maxPlayers
        case .doudizhu: return 3...4
        case .twoTeam: return 2...2
        }
    }

    init(
        gameType: GameType = .multiScoreboard,
        isRoomSetup: Bool = false,
        defaultPlayerCount: Int = 4,
        initialPlayerNames: [String] = [],
        defaultTeam1Name: String = "",
        defaultTeam2Name: String = "",
        initialTargetScore: Int = 500,
        initialSetup: SportsSetupResult? = nil,
        allowsDirectStart: Bool = false,
        titleEmoji: String = "👥",
        titleKey: String = "game_multi_scoreboard",
        titleFallback: String = "多人计分",
        maxDialogHeight: CGFloat = SetupTokens.maxHeight,
        onConfirm: ((SportsSetupResult) -> Void)? = nil,
        onCancel: (() -> Void)? = nil
    ) {
        self.gameType = gameType
        self.isRoomSetup = isRoomSetup
        let preferences = PreferencesManager.shared
        let scoringMode = MultiScoreMode.initial(setup: initialSetup, isRoom: isRoomSetup || gameType != .multiScoreboard,
                                                 preferred: preferences.multiScoreMode)
        let rounds = preferences.multiRoundOptions
        let free = MultiRoundOptions(count: preferences.multiScoreboardPlayerCount,
                                     style: preferences.multiScoreboardStyle,
                                     customAdjust: preferences.multiScoreboardCustomAdjustEnabled)
        _scoringMode = State(initialValue: scoringMode)
        _alternativeMode = State(initialValue: scoringMode == .rounds ? free : rounds)
        self.allowsDirectStart = allowsDirectStart
        self.titleEmoji = titleEmoji
        self.titleKey = titleKey
        self.titleFallback = titleFallback
        self.maxDialogHeight = maxDialogHeight
        self.onConfirm = onConfirm
        self.onCancel = onCancel

        let mode: LayoutMode = {
            switch gameType {
            case .doudizhu: return .doudizhu
            case .uno: return .uno
            case .guandan, .shengji, .simpleScore: return .twoTeam
            default: return .multiScore
            }
        }()
        let range: ClosedRange<Int> = {
            switch mode {
            case .uno: return 2...10
            case .multiScore: return MultiScoreCapacity.minPlayers...MultiScoreCapacity.maxPlayers
            case .doudizhu: return 3...4
            case .twoTeam: return 2...2
            }
        }()
        let safeCount: Int = {
            switch mode {
            case .doudizhu:
                return range.contains(defaultPlayerCount) ? defaultPlayerCount : 3
            case .twoTeam: return 2
            case .uno:
                return range.contains(defaultPlayerCount) ? defaultPlayerCount : 4
            case .multiScore:
                return range.contains(defaultPlayerCount) ? defaultPlayerCount : 4
            }
        }()

        _selectedPlayerCount = State(initialValue: scoringMode == .rounds && initialSetup == nil ? rounds.count : safeCount)
        _participantSelections = State(initialValue: initialSetup?.participantSelections ?? [:])
        let resolvedNames: [String] = {
            if mode == .doudizhu && initialPlayerNames.isEmpty {
                return Self.defaultDoudizhuNames()
            }
            return Self.normalizePlayerNames(
                initialPlayerNames,
                capacity: mode == .multiScore ? MultiScoreCapacity.maxPlayers : 10
            )
        }()
        _playerNames = State(initialValue: resolvedNames)
        _team1Name = State(initialValue: defaultTeam1Name.isEmpty
            ? Self.defaultTwoTeamName(isTeam1: true, gameType: gameType)
            : defaultTeam1Name)
        _team2Name = State(initialValue: defaultTeam2Name.isEmpty
            ? Self.defaultTwoTeamName(isTeam1: false, gameType: gameType)
            : defaultTeam2Name)
        let initialUnoTarget = UnoTargetScorePolicy.initialSelection(for: initialTargetScore)
        _unoTargetScore = State(initialValue: initialUnoTarget.targetScore)
        _unoCustomTargetScoreText = State(initialValue: initialUnoTarget.customText)
        _unoCustomTargetSelected = State(initialValue: !initialUnoTarget.customText.isEmpty)
        let initialCustomAdjust: Bool = initialSetup?.multiScoreCustomAdjustEnabled ?? {
            switch mode {
            case .multiScore:
                return scoringMode == .rounds ? rounds.customAdjust : free.customAdjust
            case .twoTeam where gameType == .simpleScore:
                return PreferencesManager.shared.simpleScoreCustomAdjustEnabled
            default:
                return false
            }
        }()
        _customAdjustEnabled = State(initialValue: initialCustomAdjust)
        _boardStyle = State(initialValue: scoringMode == .rounds ? rounds.style : free.style)
        _unoBoardStyle = State(initialValue: PreferencesManager.shared.unoScoreboardStyle)
        _showMatchTime = State(initialValue: ScoreboardMatchTimePolicy.includesCasualSetupValue(for: gameType)
            ? (initialSetup?.showMatchTime
                ?? PreferencesManager.shared.scoreboardMatchTimeVisible(for: gameType))
            : false)
        let resolvedFallback = initialSetup?.guandanTripleAFallbackRank
            ?? PreferencesManager.shared.guandanSetupTripleAFallbackRank
        let resolvedFailAction = initialSetup?.guandanTripleAFailAction
            ?? PreferencesManager.shared.guandanSetupTripleAFailAction
        _guandanTripleA = State(initialValue: initialSetup?.guandanTripleA ?? PreferencesManager.shared.guandanSetupTripleA)
        _guandanPassACondition = State(initialValue: initialSetup?.guandanPassACondition ?? PreferencesManager.shared.guandanSetupPassACondition)
        _guandanFallbackRank = State(initialValue: resolvedFallback)
        _guandanTripleALose = State(initialValue: resolvedFailAction == "lose")
        _guandanCustomFallbackExpanded = State(
            initialValue: resolvedFailAction != "lose" && resolvedFallback != "2" && resolvedFallback != "J"
        )
    }

    private func switchMode(to next: MultiScoreMode) {
        guard next != scoringMode else { return }
        let previous = MultiRoundOptions(count: selectedPlayerCount, style: boardStyle, customAdjust: customAdjustEnabled)
        selectedPlayerCount = alternativeMode.count
        boardStyle = alternativeMode.style
        customAdjustEnabled = alternativeMode.customAdjust
        playerCountDraftValid = true
        alternativeMode = previous
        scoringMode = next
        showRoundHelp = next == .rounds && !roundHelpSeen
    }

    private static func defaultDoudizhuNames() -> [String] {
        [
            NSLocalizedString("doudizhu_player_adam", value: "刘备", comment: ""),
            NSLocalizedString("doudizhu_player_bob", value: "关羽", comment: ""),
            NSLocalizedString("doudizhu_player_chris", value: "张飞", comment: ""),
            NSLocalizedString("doudizhu_player_david", value: "诸葛亮", comment: ""),
        ]
    }

    private static func defaultTwoTeamName(isTeam1: Bool, gameType: GameType) -> String {
        let defaults = DefaultParticipantNames.resolve(for: gameType)
        return isTeam1 ? defaults.left : defaults.right
    }

    var body: some View {
        AdaptiveSetupDialogLayout(maxHeight: maxDialogHeight) {
            SetupDialogHeaderTitle(
                gameType: gameType,
                fallbackEmoji: titleEmoji,
                title: NSLocalizedString(titleKey, value: titleFallback, comment: "")
            )
        } content: { maxContentHeight in
            ScrollViewReader { scrollProxy in
                SetupDialogForm(maxHeight: maxContentHeight) {
                    VStack(alignment: .leading, spacing: Theme.md) {
                        switch layoutMode {
                        case .twoTeam:
                            twoTeamNameInputs
                            if allowsDirectStart && (gameType == .guandan || gameType == .shengji) {
                                RankCardLaunchToggle(game: gameType)
                            }
                            if gameType == .simpleScore {
                                customAdjustToggle
                            }
                            if gameType == .guandan {
                                guandanSettingsSection
                            }
                            if ScoreboardMatchTimePolicy.includesCasualSetupValue(for: gameType) {
                                matchTimeToggle
                            }
                        case .multiScore, .uno, .doudizhu:
                            if layoutMode == .doudizhu {
                                doudizhuPlayerCountSegment
                            } else if layoutMode == .multiScore {
                                if !isRoomSetup {
                                    Picker("", selection: Binding(get: { scoringMode }, set: switchMode)) {
                                        Text(NSLocalizedString("multi_mode_free", comment: "")).tag(MultiScoreMode.continuous)
                                        Text(NSLocalizedString("multi_mode_round", comment: "")).tag(MultiScoreMode.rounds)
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.segmented)
                                    .accessibilityIdentifier("multi_score_mode")
                                }
                                // 3～9 快捷项 + 自定义输入（3～50），对齐安卓 MultiScoreCountSelector。
                                MultiScoreCountSelector(playerCount: selectedPlayerCount, onValidationChange: { valid in
                                    playerCountDraftValid = valid
                                }) { count in
                                    selectedPlayerCount = MultiScoreCapacity.normalized(count)
                                }
                                .id(scoringMode)
                            } else {
                                playerCountChips
                            }
                            if layoutMode == .multiScore {
                                bulkNamesEntry
                            }
                            playerNameFields
                            ParticipantDuplicateNamesHint(names: Array(playerNames.prefix(selectedPlayerCount)))
                            if layoutMode == .uno {
                                unoTargetScoreSection
                                    .id(Self.unoTargetScoreFieldID)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.lg)
                }
                .task(id: MultiSetupFieldScrollTarget(fieldID: focusedSetupFieldID, viewportHeight: maxContentHeight)) {
                    guard let fieldID = focusedSetupFieldID else { return }
                    // A keyboard resize can finish after the initial focus request.
                    // Restart when the viewport changes so the focused row stays fully visible.
                    do {
                        try await Task.sleep(for: .milliseconds(350))
                    } catch {
                        return
                    }
                    guard focusedSetupFieldID == fieldID else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        scrollProxy.scrollTo(fieldID, anchor: .center)
                    }
                }
            }
        } actions: {
            VStack(spacing: Theme.sm) {
                if layoutMode == .multiScore {
                    customAdjustToggle
                        .frame(minHeight: SetupDialogFieldMetrics.numberSize)
                }
                if layoutMode == .multiScore || layoutMode == .uno {
                    boardStyleRow
                }

                HStack(spacing: Theme.md) {
                    Button(action: { onCancel?() }) {
                        Text(NSLocalizedString("cancel", comment: "Cancel button"))
                            .font(SetupDialogActionMetrics.cancelFont)
                            .foregroundColor(Theme.textPrimary)
                            .frame(width: SetupTokens.cancelWidth, height: SetupDialogActionMetrics.height)
                            .background(Theme.dialogControlBackground)
                            .cornerRadius(.infinity)
                    }
                    .buttonStyle(.plain)

                    Button(action: confirmSetup) {
                        Text(NSLocalizedString("start_game", comment: "Start Game button"))
                            .font(SetupDialogActionMetrics.confirmFont)
                            .foregroundColor(canConfirmSetup ? Theme.textOnPrimary : Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupDialogActionMetrics.height)
                            .background(canConfirmSetup ? Theme.primary : Theme.dialogControlBackground)
                            .cornerRadius(.infinity)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canConfirmSetup)
                }
            }
            .padding(.horizontal, Theme.lg)
            .padding(.top, Theme.sm)
            .padding(.bottom, Theme.md)
            .background(Theme.dialogSurfaceBackground)
        }
        .alert(NSLocalizedString("multi_mode_round", comment: ""), isPresented: $showRoundHelp) {
            Button(NSLocalizedString("got_it", comment: "")) { roundHelpSeen = true }
        } message: {
            Text(NSLocalizedString("multi_round_help", comment: ""))
        }
        .sheet(isPresented: $showBoardStylePicker) {
            MultiScoreboardStylePicker(
                style: activeBoardStyle,
                previewLayout: .forGameType(gameType)
            )
        }
        .sheet(isPresented: Binding(
            get: { activeCommonNameIndex != nil },
            set: { if !$0 { activeCommonNameIndex = nil } }
        )) {
            if let index = activeCommonNameIndex {
                CommonNameSelectorDialog(nameType: .player,
                    useCardPlayerLabel: gameType == .doudizhu || gameType == .uno,
                    unavailablePeople: Set(validParticipantSelections.filter { $0.key != "player:\(index)" }.values.compactMap(\.personRef)),
                    onParticipantSelect: { selection in
                        if selection.personRef != nil { participantSelections["player:\(index)"] = selection }
                        else { participantSelections.removeValue(forKey: "player:\(index)") }
                    }) { name in
                    if playerNames.indices.contains(index) {
                    playerNames[index] = name
                    }
                    activeCommonNameIndex = nil
                }
            }
        }
        .sheet(isPresented: $showBulkNames) {
            MultiScoreBulkNamesDialog(
                playerCount: selectedPlayerCount,
                onApply: { names in
                    applyBulkNames(names)
                    showBulkNames = false
                },
                onDismiss: { showBulkNames = false }
            )
        }
        .sheet(item: $activeTeamNameTarget) { target in
            CommonNameSelectorDialog(nameType: .team) { name in
                switch target {
                case .team1: team1Name = name
                case .team2: team2Name = name
                }
                activeTeamNameTarget = nil
            }
        }
    }

    private var bulkNamesEntry: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(NSLocalizedString("multi_score_player_names", value: "玩家姓名", comment: ""))
                .setupFieldLabel()
            Spacer()
            Button {
                showBulkNames = true
            } label: {
                HStack(spacing: SetupTokens.small) {
                    Image(systemName: "text.append")
                        .font(SetupTokens.detailSelected)
                    Text(NSLocalizedString("multi_score_bulk_names", value: "批量填写", comment: ""))
                        .font(SetupTokens.selectedChoice)
                }
                .foregroundColor(Theme.accentForeground)
                .frame(minWidth: SetupTokens.valueWidth, minHeight: SetupDialogFieldMetrics.numberSize, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("setup_multi_bulk_entry")
        }
    }

    /// 当前弹窗对应的那份样式：多人计分用 multi 偏好，UNO 用 UNO 偏好。
    private var activeBoardStyle: Binding<MultiScoreboardStyle> {
        layoutMode == .uno ? $unoBoardStyle : $boardStyle
    }

    private var boardStyleRow: some View {
        let style = activeBoardStyle.wrappedValue
        return Button { showBoardStylePicker = true } label: {
            HStack(spacing: Theme.sm) {
                Text(NSLocalizedString("multi_score_style", comment: "Scoreboard style"))
                    .setupFieldLabel()
                Spacer(minLength: Theme.sm)
                if style.mode == .solid {
                    Circle()
                        .fill(Color(hex: style.solidColor.hex))
                        .frame(width: SetupTokens.accessoryIcon, height: SetupTokens.accessoryIcon)
                        .overlay(Circle().strokeBorder(SetupTokens.subtleBorder, lineWidth: SetupTokens.hairline))
                        .accessibilityHidden(true)
                }
                Text(style.mode.title)
                    .foregroundStyle(Theme.textSecondary)
                Image(systemName: "chevron.forward")
                    .font(SetupTokens.captionSelected)
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(SetupTokens.label)
            .frame(minHeight: SetupDialogFieldMetrics.numberSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("setup_multi_style")
    }

    /// 按顺序替换、保留未覆盖姓名；超过当前人数时扩充人数（与安卓一致）。
    private func applyBulkNames(_ names: [String]) {
        guard !names.isEmpty else { return }
        let targetCount = max(selectedPlayerCount, min(MultiScoreCapacity.maxPlayers, names.count))
        var next = normalizeNamesToCapacity(playerNames, capacity: max(targetCount, MultiScoreCapacity.minPlayers))
        for (index, name) in names.enumerated() where index < next.count {
            next[index] = name
        }
        playerNames = next
        selectedPlayerCount = targetCount
        // 姓名被批量覆盖，取消对应的身份绑定，避免身份与姓名不一致。
        for index in names.indices {
            participantSelections.removeValue(forKey: "player:\(index)")
        }
    }

    private func normalizeNamesToCapacity(_ names: [String], capacity: Int) -> [String] {
        var result = names
        if result.count < capacity {
            for index in result.count ..< capacity {
                result.append(DefaultParticipantNames.numberedPlayer(index + 1))
            }
        }
        return result
    }

    private var playerCountChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: SetupTokens.controlInset) {
                ForEach(Array(playerCountRange), id: \.self) { count in
                    Button(action: { selectedPlayerCount = count }) {
                        Text(playerCountText(count))
                            .setupChoiceText(selected: selectedPlayerCount == count)
                            .frame(minWidth: SetupTokens.compactInput, minHeight: SetupDialogFieldMetrics.numberSize)
                            .background(selectedPlayerCount == count ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("setup_player_count_\(count)")
                    .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                }
            }
        }
    }

    /// 斗地主只有 3/4 人两档：用分段选择器，对齐安卓 SingleChoiceSegmentedButtonRow
    /// 与鸿蒙 CasualGameSetupDialog 的 SinglesDoublesCapsule（同单双打形态）。
    private var doudizhuPlayerCountSegment: some View {
        Picker("", selection: $selectedPlayerCount) {
            ForEach(Array(playerCountRange), id: \.self) { count in
                Text(playerCountText(count))
                    .tag(count)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("doudizhu_player_count_picker")
    }

    private var playerNameFields: some View {
        VStack(spacing: Theme.sm) {
            ForEach(0..<selectedPlayerCount, id: \.self) { index in
                let fieldID = "setup_multi_player_\(index)"
                InlineCommonNameTextField(
                    placeholder: playerLabel(index),
                    text: bindingForPlayerName(index),
                    onChevronTap: { activeCommonNameIndex = index },
                    pickerTitle: NameType.player.pickerTitle(useCardPlayerLabel: gameType == .doudizhu || gameType == .uno),
                    leadingLabel: (layoutMode == .multiScore || layoutMode == .uno) ? String(index + 1) : nil,
                    onFocusChange: { focused in updateFieldFocus(fieldID, focused: focused) }
                )
                .accessibilityIdentifier(fieldID)
                .id(fieldID)
            }
        }
    }

    private var twoTeamNameInputs: some View {
        HStack(spacing: Theme.sm) {
            InlineCommonNameTextField(
                placeholder: Self.defaultTwoTeamName(isTeam1: true, gameType: gameType),
                text: $team1Name,
                onChevronTap: { activeTeamNameTarget = .team1 },
                pickerTitle: NameType.team.pickerTitle(),
                onFocusChange: { focused in updateFieldFocus("setup_multi_team1", focused: focused) }
            )
            .frame(maxWidth: .infinity)
            .id("setup_multi_team1")

            Text(NSLocalizedString("vs_separator", value: " vs ", comment: ""))
                .font(SetupTokens.selectedChoice)
                .foregroundColor(Theme.textSecondary)

            InlineCommonNameTextField(
                placeholder: Self.defaultTwoTeamName(isTeam1: false, gameType: gameType),
                text: $team2Name,
                onChevronTap: { activeTeamNameTarget = .team2 },
                pickerTitle: NameType.team.pickerTitle(),
                onFocusChange: { focused in updateFieldFocus("setup_multi_team2", focused: focused) }
            )
            .frame(maxWidth: .infinity)
            .id("setup_multi_team2")
        }
    }

    /// 对齐安卓 CardGameSetupDialog.CustomAdjustSetupOption：标题 + "?"帮助 + 右侧 Toggle，无副标题。
    private var customAdjustToggle: some View {
        HStack(spacing: SetupTokens.small) {
            Text(NSLocalizedString("score_custom_adjust_label", value: "自定义加减分", comment: ""))
                .setupFieldLabel()
            SystemHelpButton(
                title: NSLocalizedString("score_custom_adjust_help_title", value: "计分方式说明", comment: ""),
                message: scoringMode == .rounds
                    ? NSLocalizedString("multi_round_help", comment: "") + "\n\n" + NSLocalizedString("score_custom_adjust_help", comment: "")
                    : NSLocalizedString("score_custom_adjust_help", comment: ""),
                iconFontSize: SetupDialogFieldMetrics.labelSize,
                accessibilityIdentifier: "custom_adjust_setup_help"
            )
            Spacer()
            Toggle("", isOn: $customAdjustEnabled)
                .labelsHidden()
                .tint(Theme.primary)
                .fixedSize()
                .trailingSwitchClearance()
                .accessibilityLabel(NSLocalizedString("score_custom_adjust_label", value: "自定义加减分", comment: ""))
                .accessibilityIdentifier("multi_score_custom_adjust_toggle")
        }
    }

    private var matchTimeToggle: some View {
        Toggle(isOn: $showMatchTime) {
            Text(NSLocalizedString("show_match_time", value: "显示时间", comment: ""))
                .setupFieldLabel()
        }
        .tint(Theme.primary)
        .trailingSwitchClearance()
        .accessibilityIdentifier("casual_setup_show_match_time")
    }

    private var guandanSettingsSection: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            HStack(spacing: SetupTokens.small) {
                Text(NSLocalizedString("guandan_pass_a_condition_section", value: "过 A 条件", comment: ""))
                    .settingsLabelStyle()
                SystemHelpButton(
                    title: NSLocalizedString("guandan_pass_a_condition_section", value: "过 A 条件", comment: ""),
                    message: NSLocalizedString(
                        "guandan_pass_a_help",
                        value: "本方须拿到头游。选择「不能末游」时，队友须为二游或三游。选择「双上」时，队友须为二游。",
                        comment: ""
                    ),
                    iconFontSize: SetupDialogFieldMetrics.labelSize,
                    accessibilityIdentifier: "guandan_pass_a_help"
                )
            }

            HStack(spacing: Theme.sm) {
                guandanPassChip(
                    id: "not_last",
                    title: NSLocalizedString("guandan_pass_a_not_last", value: "不能末游（+2/3）", comment: "")
                )
                guandanPassChip(
                    id: "double_up",
                    title: NSLocalizedString("guandan_pass_a_double_up", value: "双上（+3）", comment: "")
                )
            }

            Toggle(isOn: $guandanTripleA) {
                Text(NSLocalizedString("guandan_triple_a_toggle_label", value: "三 A", comment: ""))
                    .setupFieldLabel()
            }
            .tint(Theme.primary)
            .trailingSwitchClearance()
            .accessibilityIdentifier("guandan_triple_a_toggle")
            Text(NSLocalizedString(
                "guandan_triple_a_help",
                value: "开启后，本方有三次过 A 机会。第三次仍未通过时，按所选规则退回指定等级或判负。",
                comment: ""
            ))
            .font(SetupTokens.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

            if guandanTripleA {
                let isCustomSelected = !guandanTripleALose
                    && (guandanCustomFallbackExpanded || (guandanFallbackRank != "2" && guandanFallbackRank != "J"))
                let customChipLabel = (!guandanTripleALose && guandanFallbackRank != "2" && guandanFallbackRank != "J")
                    ? guandanFallbackRank
                    : NSLocalizedString("custom", value: "自定义", comment: "")
                Text(NSLocalizedString("guandan_triple_a_fallback_section", value: "三 A 不过", comment: ""))
                    .settingsLabelStyle()
                HStack(spacing: Theme.sm) {
                    ForEach(["2", "J"], id: \.self) { rank in
                        let selected = !guandanTripleALose && !guandanCustomFallbackExpanded && guandanFallbackRank == rank
                        Button {
                            guandanTripleALose = false
                            guandanCustomFallbackExpanded = false
                            guandanFallbackRank = rank
                        } label: {
                            Text(rank)
                                .setupChoiceText(selected: selected)
                                .frame(maxWidth: .infinity)
                                .frame(height: SetupTokens.compactControl)
                                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                                .clipShape(RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("guandan_triple_a_fallback_\(rank)")
                    }
                    Button {
                        guandanTripleALose = true
                        guandanCustomFallbackExpanded = false
                    } label: {
                        Text(NSLocalizedString("guandan_triple_a_lose_option", value: "判负", comment: ""))
                            .setupChoiceText(selected: guandanTripleALose)
                            .lineLimit(1)
                            .minimumScaleFactor(SetupTokens.labelFit)
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupTokens.compactControl)
                            .background(guandanTripleALose ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("guandan_triple_a_lose_option")
                    Button {
                        guandanTripleALose = false
                        guandanCustomFallbackExpanded.toggle()
                    } label: {
                        Text(customChipLabel)
                            .setupChoiceText(selected: isCustomSelected)
                            .lineLimit(1)
                            .minimumScaleFactor(SetupTokens.labelFit)
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupTokens.compactControl)
                            .background(isCustomSelected ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("guandan_triple_a_fallback_custom")
                }
                if !guandanTripleALose && guandanCustomFallbackExpanded {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: Theme.sm), count: 4),
                        spacing: Theme.sm
                    ) {
                        ForEach(Array(guandanRankOrder.dropLast()), id: \.self) { rank in
                            let selected = guandanFallbackRank == rank
                            Button {
                                guandanTripleALose = false
                                guandanFallbackRank = rank
                                if rank == "2" || rank == "J" {
                                    guandanCustomFallbackExpanded = false
                                }
                            } label: {
                                Text(rank)
                                    .setupChoiceText(selected: selected)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: SetupTokens.compactControl)
                                    .background(selected ? Theme.primary : Theme.dialogControlBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("guandan_triple_a_custom_rank_\(rank)")
                        }
                    }
                }
            }
        }
    }

    private func guandanPassChip(id: String, title: String) -> some View {
        Button {
            guandanPassACondition = id
        } label: {
            Text(title)
                .font(guandanPassACondition == id ? SetupTokens.detailSelected : SetupTokens.detail)
                .foregroundStyle(guandanPassACondition == id ? Theme.textOnPrimary : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: SetupDialogFieldMetrics.choiceHeight)
                .background(guandanPassACondition == id ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var unoTargetScoreSection: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Text(NSLocalizedString("uno_target_score", value: "目标分", comment: ""))
                .settingsLabelStyle()
            SetupNumberChoicesLayout(layoutDirection: layoutDirection) {
                ForEach(UnoTargetScorePolicy.presets, id: \.self) { score in
                    let isSelected = !unoCustomTargetSelected && unoTargetScore == score
                    Button {
                        unoCustomTargetSelected = false
                        unoCustomTargetRequested = false
                        unoCustomTargetFocused = false
                        unoCustomTargetSelection = nil
                        unoTargetScore = score
                        unoCustomTargetScoreText = ""
                        if focusedSetupFieldID == Self.unoTargetScoreFieldID {
                            focusedSetupFieldID = nil
                        }
                    } label: {
                        Text(String(score))
                            .setupChoiceText(selected: isSelected)
                            .frame(width: SetupDialogFieldMetrics.numberSize, height: SetupDialogFieldMetrics.numberSize)
                            .background(isSelected ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("uno_target_score_preset_\(score)")
                }

                unoCustomTargetScoreChip
            }
        }
    }

    @ViewBuilder
    private var unoCustomTargetScoreChip: some View {
        if unoCustomTargetSelected {
            TextField(
                NSLocalizedString("custom", value: "自定义", comment: ""),
                text: Binding(
                    get: { unoCustomTargetScoreText },
                    set: { rawValue in
                        // A removed editor can send its final value after a preset is selected.
                        guard unoCustomTargetSelected else { return }
                        let sanitized = UnoTargetScorePolicy.sanitizedInput(rawValue)
                        unoCustomTargetScoreText = sanitized
                        unoTargetScore = UnoTargetScorePolicy.customValue(from: sanitized) ?? 0
                    }
                ),
                selection: $unoCustomTargetSelection
            )
                .keyboardType(.numberPad)
                .focused($unoCustomTargetFocused)
                .task(id: unoCustomTargetRequested) {
                    guard unoCustomTargetRequested else { return }
                    do {
                        try await Task.sleep(for: .milliseconds(100))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled, unoCustomTargetRequested else { return }
                    unoCustomTargetFocused = true
                }
                .onChange(of: unoCustomTargetFocused) { _, focused in
                    if focused {
                        unoCustomTargetSelection = TextSelection(
                            range: unoCustomTargetScoreText.startIndex..<unoCustomTargetScoreText.endIndex
                        )
                    } else {
                        unoCustomTargetRequested = false
                    }
                    updateFieldFocus(Self.unoTargetScoreFieldID, focused: focused)
                }
                .multilineTextAlignment(.center)
                .font(SetupTokens.label)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: SetupTokens.numberInput, height: SetupDialogFieldMetrics.numberSize)
                .background(Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                .accessibilityIdentifier("uno_custom_target_score_field")
        } else {
            Button {
                unoCustomTargetSelected = true
                unoCustomTargetScoreText = String(UnoTargetScorePolicy.normalized(unoTargetScore))
                unoCustomTargetRequested = true
            } label: {
                Image(systemName: "pencil")
                    .font(SetupTokens.rowTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: SetupDialogFieldMetrics.numberSize, height: SetupDialogFieldMetrics.numberSize)
                    .background(Theme.dialogControlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("custom", value: "自定义", comment: ""))
            .accessibilityIdentifier("uno_custom_target_score_button")
        }
    }

    private var canConfirmSetup: Bool {
        (layoutMode != .multiScore || playerCountDraftValid)
            && (layoutMode != .uno || UnoTargetScorePolicy.allowedRange.contains(unoTargetScore))
            && !ParticipantIdentityRules.containsDuplicatePerson(Array(validParticipantSelections.values))
    }

    private var validParticipantSelections: [String: ParticipantSelection] {
        guard layoutMode != .twoTeam else { return [:] }
        return participantSelections.filter { key, selection in
            guard let index = Int(key.replacingOccurrences(of: "player:", with: "")), index < selectedPlayerCount,
                  playerNames.indices.contains(index) else { return false }
            return selection.personRef != nil && selection.name == playerNames[index]
        }
    }

    static func normalizePlayerNames(_ names: [String], capacity: Int) -> [String] {
        var result = names
        // 商店源图要真实玩家名：见 DefaultParticipantNames.uiTestParticipantNames
        for (index, name) in DefaultParticipantNames.uiTestParticipantNames.enumerated() {
            if index < result.count { result[index] = name } else { result.append(name) }
        }
        if result.count < capacity {
            for i in result.count..<capacity {
                result.append(DefaultParticipantNames.numberedPlayer(i + 1))
            }
        }
        if result.count > capacity {
            result = Array(result.prefix(capacity))
        }
        return result
    }

    private func playerCountText(_ count: Int) -> String {
        String.localizedStringWithFormat(
            NSLocalizedString("players_count_format", value: "%d人", comment: "Player count format"),
            count
        )
    }

    private func playerLabel(_ index: Int) -> String {
        DefaultParticipantNames.numberedPlayer(index + 1)
    }

    private func bindingForPlayerName(_ index: Int) -> Binding<String> {
        Binding(
            get: { playerNames.indices.contains(index) ? playerNames[index] : "" },
            set: { newValue in
                guard playerNames.indices.contains(index) else { return }
                if newValue != participantSelections["player:\(index)"]?.name { participantSelections.removeValue(forKey: "player:\(index)") }
                playerNames[index] = newValue
            }
        )
    }

    private func confirmSetup() {
        guard canConfirmSetup else { return }

        switch layoutMode {
        case .twoTeam:
            let fallback1 = Self.defaultTwoTeamName(isTeam1: true, gameType: gameType)
            let fallback2 = Self.defaultTwoTeamName(isTeam1: false, gameType: gameType)
            let t1 = team1Name.trimmingCharacters(in: .whitespacesAndNewlines)
            let t2 = team2Name.trimmingCharacters(in: .whitespacesAndNewlines)
            let final1 = t1.isEmpty ? fallback1 : t1
            let final2 = t2.isEmpty ? fallback2 : t2
            Task {
                await commonNamesManager.saveNameIfNeeded(final1, .team)
                await commonNamesManager.saveNameIfNeeded(final2, .team)
            }
            var result = SportsSetupResult(team1Name: final1, team2Name: final2)
            if gameType == .simpleScore {
                PreferencesManager.shared.simpleScoreCustomAdjustEnabled = customAdjustEnabled
                result.multiScoreCustomAdjustEnabled = customAdjustEnabled
            }
            if gameType == .guandan {
                let failAction = (guandanTripleA && guandanTripleALose) ? "lose" : "fallback"
                PreferencesManager.shared.guandanSetupTripleA = guandanTripleA
                PreferencesManager.shared.guandanSetupPassACondition = guandanPassACondition
                PreferencesManager.shared.guandanSetupTripleAFallbackRank = guandanFallbackRank
                if guandanTripleA {
                    PreferencesManager.shared.guandanSetupTripleAFailAction = failAction
                }
                result.guandanTripleA = guandanTripleA
                result.guandanPassACondition = guandanPassACondition
                result.guandanTripleAFallbackRank = guandanTripleA ? guandanFallbackRank : "2"
                result.guandanTripleAFailAction = failAction
            }
            if ScoreboardMatchTimePolicy.includesCasualSetupValue(for: gameType) {
                result.showMatchTime = showMatchTime
                PreferencesManager.shared.setScoreboardMatchTimeVisible(
                    showMatchTime,
                    for: gameType
                )
            }
            onConfirm?(result)
        case .multiScore, .doudizhu, .uno:
            let doudizhuDefaults = Self.defaultDoudizhuNames()
            let finalNames = Array(playerNames.prefix(selectedPlayerCount)).enumerated().map { idx, raw in
                let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
                if layoutMode == .doudizhu, idx < doudizhuDefaults.count {
                    return doudizhuDefaults[idx]
                }
                return DefaultParticipantNames.numberedPlayer(idx + 1)
            }
            let team1 = finalNames.first ?? DefaultParticipantNames.numberedPlayer(1)
            let team2 = finalNames.count > 1 ? finalNames[1] : ""
            var result = SportsSetupResult(
                team1Name: team1,
                team2Name: team2,
                playerCount: selectedPlayerCount,
                playerNames: finalNames
            )
            result.participantSelections = validParticipantSelections.isEmpty ? nil : validParticipantSelections
            if layoutMode == .multiScore {
                let preferences = PreferencesManager.shared
                if !isRoomSetup { preferences.multiScoreMode = scoringMode }
                if scoringMode == .rounds {
                    preferences.multiRoundOptions = .init(count: selectedPlayerCount, style: boardStyle, customAdjust: customAdjustEnabled)
                } else {
                    preferences.multiScoreboardPlayerCount = selectedPlayerCount
                    preferences.multiScoreboardCustomAdjustEnabled = customAdjustEnabled
                    preferences.multiScoreboardStyle = boardStyle
                }
                result.multiScoreMode = scoringMode
                result.multiScoreCustomAdjustEnabled = customAdjustEnabled
            }
            if layoutMode == .uno {
                let targetScore = UnoTargetScorePolicy.normalized(unoTargetScore)
                PreferencesManager.shared.unoPlayerCount = selectedPlayerCount
                PreferencesManager.shared.unoTargetScore = targetScore
                PreferencesManager.shared.unoScoreboardStyle = unoBoardStyle
                result.targetScore = targetScore
            }
            Task {
                for name in finalNames {
                    await commonNamesManager.saveNameIfNeeded(name, .player)
                }
            }
            onConfirm?(result)
        }
    }
}

#Preview {
    MultiScoreSetupDialogView()
}
