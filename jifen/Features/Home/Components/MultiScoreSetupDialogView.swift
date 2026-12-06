import ScoreCore
import SwiftUI

/// 多人 / 卡牌 / 简单计分开局设置，对齐鸿蒙 CasualGameSetupDialog。
struct MultiScoreSetupDialogView: View {
    enum LayoutMode {
        case multiScore
        case doudizhu
        case uno
        case twoTeam
    }

    var gameType: GameType = .multiScoreboard
    var titleEmoji: String
    var titleKey: String
    var titleFallback: String
    var maxDialogHeight: CGFloat = 680
    var onConfirm: ((SportsSetupResult) -> Void)?
    var onCancel: (() -> Void)?

    @State private var selectedPlayerCount: Int
    @State private var playerCountDraftValid = true
    @State private var playerNames: [String]
    @State private var participantSelections: [String: ParticipantSelection] = [:]
    @State private var participantAvatars: [String: AvatarRef] = [:]
    @State private var manuallyEditedAvatarSeats: Set<String> = []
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
    @State private var activeCommonNameIndex: Int? = nil
    @State private var activeTeamNameTarget: TeamNameTarget? = nil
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
        defaultPlayerCount: Int = 4,
        initialPlayerNames: [String] = [],
        defaultTeam1Name: String = "",
        defaultTeam2Name: String = "",
        initialTargetScore: Int = 500,
        initialSetup: SportsSetupResult? = nil,
        titleEmoji: String = "👥",
        titleKey: String = "game_multi_scoreboard",
        titleFallback: String = "多人计分",
        maxDialogHeight: CGFloat = 680,
        onConfirm: ((SportsSetupResult) -> Void)? = nil,
        onCancel: (() -> Void)? = nil
    ) {
        self.gameType = gameType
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

        _selectedPlayerCount = State(initialValue: safeCount)
        _participantSelections = State(initialValue: initialSetup?.participantSelections ?? [:])
        _participantAvatars = State(initialValue: AvatarRef.sanitizeMap(initialSetup?.participantAvatars))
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
                return PreferencesManager.shared.multiScoreboardCustomAdjustEnabled
            case .twoTeam where gameType == .simpleScore:
                return PreferencesManager.shared.simpleScoreCustomAdjustEnabled
            default:
                return false
            }
        }()
        _customAdjustEnabled = State(initialValue: initialCustomAdjust)
        _boardStyle = State(initialValue: PreferencesManager.shared.multiScoreboardStyle)
        _unoBoardStyle = State(initialValue: PreferencesManager.shared.unoScoreboardStyle)
        _showMatchTime = State(initialValue: ScoreboardMatchTimePolicy.includesCasualSetupValue(for: gameType)
            ? (initialSetup?.showMatchTime
                ?? PreferencesManager.shared.scoreboardMatchTimeVisible(for: gameType))
            : false)
        _guandanTripleA = State(initialValue: initialSetup?.guandanTripleA ?? PreferencesManager.shared.guandanSetupTripleA)
        _guandanPassACondition = State(initialValue: initialSetup?.guandanPassACondition ?? PreferencesManager.shared.guandanSetupPassACondition)
        _guandanFallbackRank = State(initialValue: initialSetup?.guandanTripleAFallbackRank ?? PreferencesManager.shared.guandanSetupTripleAFallbackRank)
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
            HStack(spacing: 6) {
                AppCatalogIcon(gameType: gameType, fallbackEmoji: titleEmoji, size: 20)
                Text(NSLocalizedString(titleKey, value: titleFallback, comment: ""))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(Theme.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .padding(.horizontal, Theme.md)
        } content: { maxContentHeight in
            AdaptiveSetupDialogScrollView(
                maxHeight: maxContentHeight,
                // Multi-player forms can grow substantially; keep this independent of the shared default.
                bottomClearance: 88
            ) {
                VStack(alignment: .leading, spacing: Theme.md) {
                    switch layoutMode {
                    case .twoTeam:
                        twoTeamNameInputs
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
                            // 3～9 快捷项 + 自定义输入（3～50），对齐安卓 MultiScoreCountSelector。
                            MultiScoreCountSelector(playerCount: selectedPlayerCount, onValidationChange: { valid in
                                playerCountDraftValid = valid
                            }) { count in
                                selectedPlayerCount = MultiScoreCapacity.normalized(count)
                            }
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
                        }
                    }
                }
                .padding(.horizontal, Theme.lg)
                .padding(.vertical, Theme.md)
            }
        } actions: {
            VStack(spacing: Theme.sm) {
                if layoutMode == .multiScore {
                    customAdjustToggle
                        .frame(minHeight: 44)
                }
                if layoutMode == .multiScore || layoutMode == .uno {
                    boardStyleRow
                }

                HStack(spacing: Theme.md) {
                    Button(action: { onCancel?() }) {
                        Text(NSLocalizedString("cancel", comment: "Cancel button"))
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textPrimary)
                            .frame(width: 100, height: 44)
                            .background(Theme.dialogControlBackground)
                            .cornerRadius(.infinity)
                    }
                    .buttonStyle(.plain)

                    Button(action: confirmSetup) {
                        Text(NSLocalizedString("start_game", comment: "Start Game button"))
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(canConfirmSetup ? Theme.textOnPrimary : Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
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
        .sheet(isPresented: $showBoardStylePicker) {
            MultiScoreboardStylePicker(style: activeBoardStyle)
        }
        .sheet(isPresented: Binding(
            get: { activeCommonNameIndex != nil },
            set: { if !$0 { activeCommonNameIndex = nil } }
        )) {
            if let index = activeCommonNameIndex {
                CommonNameSelectorDialog(nameType: .player,
                    unavailablePeople: Set(validParticipantSelections.filter { $0.key != "player:\(index)" }.values.compactMap(\.personRef)),
                    onParticipantSelect: { selection in
                        if selection.personRef != nil { participantSelections["player:\(index)"] = selection }
                        else { participantSelections.removeValue(forKey: "player:\(index)") }
                    },
                    onAvatarSelect: { avatar in
                        let seat = AvatarSeatKeys.player(index)
                        manuallyEditedAvatarSeats.remove(seat)
                        if let clean = avatar?.normalized() { participantAvatars[seat] = clean }
                        else { participantAvatars.removeValue(forKey: seat) }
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
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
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
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button {
                showBulkNames = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "text.append")
                        .font(.system(size: 13, weight: .medium))
                    Text(NSLocalizedString("multi_score_bulk_names", value: "批量填写", comment: ""))
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundColor(Theme.primary)
                .frame(minWidth: 88, minHeight: 44, alignment: .trailing)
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
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: Theme.sm)
                if style.mode == .solid {
                    Circle()
                        .fill(Color(hex: style.solidColor.hex))
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(Theme.textSecondary.opacity(0.3), lineWidth: 0.5))
                        .accessibilityHidden(true)
                }
                Text(style.mode.title)
                    .foregroundStyle(Theme.textSecondary)
                Image(systemName: "chevron.forward")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(.system(size: 14))
            .frame(minHeight: 44)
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
            HStack(spacing: 10) {
                ForEach(Array(playerCountRange), id: \.self) { count in
                    Button(action: { selectedPlayerCount = count }) {
                        Text(playerCountText(count))
                            .font(.system(size: 15, weight: selectedPlayerCount == count ? .semibold : .medium))
                            .foregroundColor(selectedPlayerCount == count ? Theme.textOnPrimary : Theme.textPrimary)
                            .frame(minWidth: 80, minHeight: 44)
                            .background(selectedPlayerCount == count ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                InlineCommonNameTextField(
                    placeholder: playerLabel(index),
                    text: bindingForPlayerName(index),
                    onChevronTap: { activeCommonNameIndex = index },
                    leadingLabel: (layoutMode == .multiScore || layoutMode == .uno) ? String(index + 1) : nil,
                    avatar: participantAvatars[AvatarSeatKeys.player(index)],
                    isTeamAvatar: false,
                    onAvatarChange: { avatar in
                        let seat = AvatarSeatKeys.player(index)
                        manuallyEditedAvatarSeats.insert(seat)
                        if let clean = avatar?.normalized() { participantAvatars[seat] = clean }
                        else { participantAvatars.removeValue(forKey: seat) }
                        let name = playerNames.indices.contains(index) ? playerNames[index] : ""
                        Task { @MainActor in
                            _ = CommonNamesManager.shared.setAvatar(name: name, type: .player, avatar: avatar)
                        }
                    },
                    onNameEdited: { value in
                        let seat = AvatarSeatKeys.player(index)
                        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           !manuallyEditedAvatarSeats.contains(seat) {
                            participantAvatars.removeValue(forKey: seat)
                        }
                    }
                )
            }
        }
    }

    private var twoTeamNameInputs: some View {
        HStack(spacing: Theme.sm) {
            InlineCommonNameTextField(
                placeholder: Self.defaultTwoTeamName(isTeam1: true, gameType: gameType),
                text: $team1Name,
                onChevronTap: { activeTeamNameTarget = .team1 }
            )
            .frame(maxWidth: .infinity)

            Text(NSLocalizedString("vs_separator", value: " vs ", comment: ""))
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Theme.textSecondary)

            InlineCommonNameTextField(
                placeholder: Self.defaultTwoTeamName(isTeam1: false, gameType: gameType),
                text: $team2Name,
                onChevronTap: { activeTeamNameTarget = .team2 }
            )
            .frame(maxWidth: .infinity)
        }
    }

    /// 对齐安卓 CardGameSetupDialog.CustomAdjustSetupOption：标题 + "?"帮助 + 右侧 Toggle，无副标题。
    private var customAdjustToggle: some View {
        HStack(spacing: 6) {
            Text(NSLocalizedString("score_custom_adjust_label", value: "自定义加减分", comment: ""))
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
            SystemHelpButton(
                title: NSLocalizedString("score_custom_adjust_help_title", value: "计分方式说明", comment: ""),
                message: NSLocalizedString(
                    "score_custom_adjust_help",
                    value: "自定义模式：点按格子打开加减分面板，可输入任意分值。\n\n传统模式：点按格子加 1 分；开启“双击减分”后，双击减 1 分。\n\n两种模式均支持负数，长按格子可编辑名称和分数。",
                    comment: ""
                ),
                iconFontSize: 14,
                accessibilityIdentifier: "custom_adjust_setup_help"
            )
            Spacer()
            Toggle("", isOn: $customAdjustEnabled)
                .labelsHidden()
                .tint(Theme.primary)
                .accessibilityLabel(NSLocalizedString("score_custom_adjust_label", value: "自定义加减分", comment: ""))
                .accessibilityIdentifier("multi_score_custom_adjust_toggle")
        }
    }

    private var matchTimeToggle: some View {
        Toggle(isOn: $showMatchTime) {
            Text(NSLocalizedString("show_match_time", value: "显示时间", comment: ""))
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
        }
        .tint(Theme.primary)
        .accessibilityIdentifier("casual_setup_show_match_time")
    }

    private var guandanSettingsSection: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Text(NSLocalizedString("guandan_pass_a_condition_section", value: "过 A 条件", comment: ""))
                .settingsLabelStyle()

            HStack(spacing: 8) {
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
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
            }
            .tint(Theme.primary)

            if guandanTripleA {
                Text(NSLocalizedString("guandan_triple_a_fallback_section", value: "三 A 不过回退到", comment: ""))
                    .settingsLabelStyle()
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                    spacing: 8
                ) {
                    ForEach(Array(guandanRankOrder.dropLast()), id: \.self) { rank in
                        Button {
                            guandanFallbackRank = rank
                        } label: {
                            Text(rank)
                                .font(.system(size: 14, weight: guandanFallbackRank == rank ? .medium : .regular))
                                .foregroundStyle(guandanFallbackRank == rank ? Theme.textOnPrimary : Theme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(guandanFallbackRank == rank ? Theme.primary : Theme.dialogControlBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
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
                .font(.system(size: 13, weight: guandanPassACondition == id ? .medium : .regular))
                .foregroundStyle(guandanPassACondition == id ? Theme.textOnPrimary : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(guandanPassACondition == id ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var unoTargetScoreSection: some View {
        VStack(alignment: .leading, spacing: 8) {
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
                    } label: {
                        Text(String(score))
                            .font(.system(size: 14, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? Theme.textOnPrimary : Theme.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(isSelected ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                }
                .multilineTextAlignment(.center)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 64, height: 44)
                .background(Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("uno_custom_target_score_field")
        } else {
            Button {
                unoCustomTargetSelected = true
                unoCustomTargetScoreText = String(UnoTargetScorePolicy.normalized(unoTargetScore))
                unoCustomTargetRequested = true
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(Theme.dialogControlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                PreferencesManager.shared.guandanSetupTripleA = guandanTripleA
                PreferencesManager.shared.guandanSetupPassACondition = guandanPassACondition
                PreferencesManager.shared.guandanSetupTripleAFallbackRank = guandanFallbackRank
                result.guandanTripleA = guandanTripleA
                result.guandanPassACondition = guandanPassACondition
                result.guandanTripleAFallbackRank = guandanTripleA ? guandanFallbackRank : "2"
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
            let avatars = (0..<selectedPlayerCount).reduce(into: [String: AvatarRef]()) { map, index in
                if let avatar = participantAvatars[AvatarSeatKeys.player(index)]?.normalized() {
                    map[AvatarSeatKeys.player(index)] = avatar
                }
            }
            result.participantAvatars = avatars.isEmpty ? nil : avatars
            if layoutMode == .multiScore {
                PreferencesManager.shared.multiScoreboardPlayerCount = selectedPlayerCount
                PreferencesManager.shared.multiScoreboardCustomAdjustEnabled = customAdjustEnabled
                PreferencesManager.shared.multiScoreboardStyle = boardStyle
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
