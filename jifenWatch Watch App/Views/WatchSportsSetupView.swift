import LinkCore
import ScoreCore
import SwiftUI

/// Setup 选项尺寸：与鸿蒙手表（36×36 / r10）、iOS 手机（44×44 / r12）同属「圆角方块」语言，
/// 数字与文字选项共用同一高度，文字选项按内容加宽。
private enum SetupChipMetrics {
    static let side: CGFloat = 36
    static let minimumHitSide: CGFloat = 44
    static let cornerRadius: CGFloat = 10
}

/// 自定义数字弹层的请求：记下范围、初始值与回写动作，确认时写回对应草稿字段。
private struct WatchKeypadField: Identifiable {
    let id = UUID()
    let minValue: Int
    let maxValue: Int
    let requiresOdd: Bool
    let initialValue: Int?
    let apply: (Int) -> Void
}

struct WatchSportsSetupView: View {
    @Environment(WatchLinkService.self) private var linkService

    let onStart: (WatchScoreboardLaunchConfig) -> Void

    @State private var draft: WatchSportsSetupDraft
    @State private var namesExpanded: Bool
    @State private var selectedNameIndex: Int?
    @State private var toastMessage: String?
    @State private var keypadField: WatchKeypadField?

    init(
        sport: WatchSetupSport,
        playerCount: Int? = nil,
        onStart: @escaping (WatchScoreboardLaunchConfig) -> Void
    ) {
        let initialDraft = WatchSportsSetupDraft(sport: sport, playerCount: playerCount)
        _draft = State(initialValue: initialDraft)
        _namesExpanded = State(initialValue: sport.namesInitiallyExpanded)
        self.onStart = onStart
    }

    var body: some View {
        ZStack {
            WatchTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: WatchLayout.isCompactScreen ? 8 : 10) {
                    rulesSections
                    servingSideSection
                    namesSection
                }
                .padding(.horizontal, WatchLayout.pageHorizontalPadding)
                .padding(.top, 6)
                .padding(.bottom, formBottomPadding)
            }
            .offset(y: -10)
            .ignoresSafeArea(.container, edges: .bottom)

            VStack {
                Spacer()
                startButton
                    .padding(.horizontal, WatchLayout.pageHorizontalPadding)
                    .padding(.bottom, 6)
                    .offset(y: 28)
            }

            if let index = selectedNameIndex {
                commonNamePicker(for: index)
            }

            if let field = keypadField {
                WatchNumberKeypad(
                    minValue: field.minValue,
                    maxValue: field.maxValue,
                    requiresOdd: field.requiresOdd,
                    initialValue: field.initialValue,
                    onConfirm: { value in
                        field.apply(value)
                        keypadField = nil
                    },
                    onClose: { keypadField = nil }
                )
            }

            if let toastMessage {
                VStack {
                    Spacer()
                    WatchToastView(message: toastMessage)
                        .padding(.bottom, 62)
                }
                .transition(.opacity)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(selectedNameIndex != nil || keypadField != nil)
    }

    /// 悬浮「开始」：watchOS 26 起用系统 Liquid Glass 主按钮样式（旧系统回退实色胶囊）。
    @ViewBuilder
    private var startButton: some View {
        if #available(watchOS 26.0, *) {
            Button(action: start) {
                startButtonLabel(.white)
            }
            .buttonStyle(.glassProminent)
            .tint(WatchTheme.accent.opacity(0.7))
        } else {
            Button(action: start) {
                startButtonLabel(.white)
                    .background(WatchTheme.accent)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func startButtonLabel(_ color: Color) -> some View {
        Text(NSLocalizedString("watch_setup_start", value: "开始", comment: ""))
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
    }

    /// Keeps the final form control scrollable above the overlaid start button.
    private var formBottomPadding: CGFloat {
        WatchLayout.isCompactScreen ? 72 : 80
    }

    @ViewBuilder
    private var rulesSections: some View {
        switch draft.sport {
        case .badminton, .badmintonDoubles:
            integerSection(
                title: NSLocalizedString("watch_setup_sets", value: "局数", comment: ""),
                values: [1, 3, 5],
                selection: $draft.maxSets,
                customRange: WatchSportsSetupDraft.customRuleRange,
                requiresOdd: true
            )
            integerSection(
                title: NSLocalizedString("watch_setup_points_per_set", value: "每局分数", comment: ""),
                values: [11, 15, 21],
                selection: $draft.pointsPerSet,
                customRange: WatchSportsSetupDraft.extendedPointsRange
            )
        case .pingpong, .pingpongDoubles:
            integerSection(
                title: NSLocalizedString("watch_setup_sets", value: "局数", comment: ""),
                values: [1, 3, 5, 7],
                selection: $draft.maxSets,
                customRange: WatchSportsSetupDraft.customRuleRange,
                requiresOdd: true
            )
            integerSection(
                title: NSLocalizedString("watch_setup_points_per_set", value: "每局分数", comment: ""),
                values: draft.pingpongPointOptions,
                selection: $draft.pointsPerSet,
                customRange: WatchSportsSetupDraft.extendedPointsRange
            )
            if draft.pointsPerSet == 21 {
                Toggle(NSLocalizedString("ping_pong_serve_every_five", comment: ""), isOn: $draft.pingPongServeEveryFive)
            }
        case .shuttlecock:
            stringSection(
                title: setupModeTitle,
                values: CompetitionFormat.allCases.map { ($0.rawValue, competitionFormatLabel($0)) },
                selection: Binding(
                    get: { draft.shuttlecockFormat.rawValue },
                    set: { if let format = CompetitionFormat(rawValue: $0) { draft.shuttlecockFormat = format } }
                )
            )
            integerSection(
                title: NSLocalizedString("watch_setup_sets", value: "局数", comment: ""),
                values: [1, 3, 5],
                selection: $draft.maxSets,
                customRange: WatchSportsSetupDraft.customRuleRange,
                requiresOdd: true
            )
            integerSection(
                title: NSLocalizedString("watch_setup_points_per_set", value: "每局分数", comment: ""),
                values: [11, 15, 21],
                selection: $draft.pointsPerSet,
                customRange: WatchSportsSetupDraft.extendedPointsRange
            )
        case .squash:
            integerSection(
                title: NSLocalizedString("watch_setup_sets", value: "局数", comment: ""),
                values: [1, 3, 5, 7],
                selection: $draft.maxSets,
                customRange: WatchSportsSetupDraft.customRuleRange,
                requiresOdd: true
            )
        case .foosball:
            stringSection(
                title: setupModeTitle,
                values: [("singles", "1 × 1"), ("doubles", "2 × 2")],
                selection: Binding(
                    get: { draft.foosballDoubles ? "doubles" : "singles" },
                    set: { draft.foosballDoubles = $0 == "doubles" }
                )
            )
            integerSection(
                title: NSLocalizedString("watch_setup_sets", value: "局数", comment: ""),
                values: [1, 3, 5, 7],
                selection: $draft.maxSets,
                customRange: WatchSportsSetupDraft.customRuleRange,
                requiresOdd: true
            )
            integerSection(
                title: NSLocalizedString("watch_setup_points_per_set", value: "每局分数", comment: ""),
                values: [5, 7, 8],
                selection: $draft.pointsPerSet,
                customRange: WatchSportsSetupDraft.customRuleRange
            )
            // 对齐手机：净胜 2 分只作用于决胜局，开启后才可设封顶分。
            toggleSection(
                title: NSLocalizedString("watch_setup_win_by_two", value: "决胜局净胜 2 分", comment: ""),
                isOn: $draft.foosballWinByTwo
            )
            .onChange(of: draft.foosballWinByTwo) { _, enabled in
                // 开启净胜 2 分且尚未选择封顶时立即落默认值，避免高亮
                // 与实际 nil 状态不符（nil 在 mapper 里表示不封顶）。
                if enabled, draft.foosballScoreCap == nil || (draft.foosballScoreCap ?? 0) < draft.pointsPerSet {
                    draft.foosballScoreCap = min(99, max(1, draft.pointsPerSet) + 2)
                }
            }
            .onChange(of: draft.pointsPerSet) { _, points in
                guard draft.foosballWinByTwo else { return }
                let minimumCap = min(99, max(1, points))
                if let cap = draft.foosballScoreCap {
                    if cap < minimumCap {
                        draft.foosballScoreCap = min(99, max(1, points) + 2)
                    }
                } else {
                    draft.foosballScoreCap = min(99, max(1, points) + 2)
                }
            }
            if draft.foosballWinByTwo {
                integerSection(
                    title: NSLocalizedString("watch_setup_score_cap", value: "封顶分", comment: ""),
                    values: scoreCapOptions,
                    selection: Binding(
                        get: { draft.foosballScoreCap ?? min(99, max(1, draft.pointsPerSet) + 2) },
                        set: { draft.foosballScoreCap = $0 }
                    ),
                    customRange: min(99, max(1, draft.pointsPerSet))...99
                )
            }
        case .tennis, .tennisDoubles:
            integerSection(
                title: NSLocalizedString("tennis_set_count_label", value: "盘数", comment: ""),
                values: [1, 3, 5],
                selection: $draft.maxSets,
                customRange: WatchSportsSetupDraft.customRuleRange,
                requiresOdd: true
            )
            integerSection(
                title: NSLocalizedString("tennis_games_per_set_label", value: "每盘局数", comment: ""),
                values: [4, 6],
                selection: $draft.tennisGamesPerSet
            )
            stringSection(
                title: NSLocalizedString("watch_setup_tennis_deuce", value: "平分规则", comment: ""),
                values: [
                    ("advantage", NSLocalizedString("watch_setup_tennis_advantage", value: "占先", comment: "")),
                    ("no_ad", NSLocalizedString("watch_setup_tennis_no_ad", value: "无占先", comment: ""))
                ],
                selection: $draft.tennisDeuceMode
            )
        case .pickleball, .pickleballDoubles:
            integerSection(
                title: NSLocalizedString("watch_setup_sets", value: "局数", comment: ""),
                values: [1, 3, 5],
                selection: $draft.maxSets,
                customRange: WatchSportsSetupDraft.customRuleRange,
                requiresOdd: true
            )
            integerSection(
                title: NSLocalizedString("watch_setup_target_score", value: "目标分", comment: ""),
                values: [11, 15, 21],
                selection: $draft.pickleballTargetScore,
                customRange: WatchSportsSetupDraft.customRuleRange
            )
            toggleSection(
                title: NSLocalizedString("watch_setup_rally_scoring", value: "每球得分", comment: ""),
                isOn: $draft.pickleballUseRallyScoring
            )
        case .eightBall:
            integerSection(
                title: NSLocalizedString("watch_setup_race_racks", value: "抢局", comment: ""),
                values: WatchSportsSetupDraft.eightBallRackOptions,
                selection: Binding(
                    get: { draft.eightBallTargetRacks },
                    set: {
                        draft.eightBallTargetRacks = $0
                        draft.normalizeEightBallHandicap()
                    }
                ),
                customRange: WatchSportsSetupDraft.customRuleRange
            )
            // 与手机端一致：档位只显示纯数字，含义用一句例子说明，不做整表枚举。
            Text(NSLocalizedString(
                "watch_setup_race_racks_help",
                value: "选 3 = 抢3：先赢 3 局",
                comment: ""
            ))
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            if draft.eightBallTargetRacks > 1 {
                handicapBeneficiarySection
                if draft.eightBallHandicapBeneficiary != .none {
                    integerSection(
                        title: NSLocalizedString("watch_setup_handicap_racks", value: "让局数", comment: ""),
                        values: Array(1...WatchSportsSetupDraft.maxEightBallHandicap(for: draft.eightBallTargetRacks)),
                        selection: Binding(
                            get: { max(1, draft.eightBallHandicapRacks) },
                            set: { draft.eightBallHandicapRacks = $0 }
                        )
                    )
                }
            }
        case .snooker:
            integerSection(
                title: NSLocalizedString("watch_setup_frames", value: "局数", comment: ""),
                values: WatchSportsSetupDraft.snookerFrameOptions,
                selection: Binding(
                    get: { draft.maxSets },
                    set: { draft.maxSets = $0 }
                ),
                customRange: WatchSportsSetupDraft.customRuleRange,
                requiresOdd: true
            )
        case .football, .football5v5:
            integerSection(
                title: NSLocalizedString("watch_setup_half_length", value: "半场时长（分钟）", comment: ""),
                values: WatchSportsSetupDraft.footballHalfLengthOptions(for: draft.sport),
                selection: $draft.footballHalfLengthMinutes,
                customRange: WatchSportsSetupDraft.footballHalfLengthRange
            )
        case .archery, .nineBall, .volleyball, .beachVolleyball, .airVolleyball:
            EmptyView()
        }
    }

    private var handicapBeneficiarySection: some View {
        VStack(spacing: 4) {
            sectionTitle(NSLocalizedString("watch_setup_handicap", value: "让局", comment: ""))
            adaptiveOptionRow {
                handicapChip(
                    .none,
                    label: NSLocalizedString("watch_setup_handicap_none", value: "不让局", comment: "")
                )
                handicapChip(
                    .team2,
                    label: NSLocalizedString("watch_setup_handicap_red_gives_blue", value: "红让蓝", comment: "")
                )
                handicapChip(
                    .team1,
                    label: NSLocalizedString("watch_setup_handicap_blue_gives_red", value: "蓝让红", comment: "")
                )
            }
        }
    }

    private func handicapChip(
        _ value: WatchEightBallHandicapBeneficiary,
        label: String
    ) -> some View {
        setupChip(
            label: label,
            selected: draft.eightBallHandicapBeneficiary == value,
            minimumWidth: 72,
            fontSize: 11
        ) {
            draft.eightBallHandicapBeneficiary = value
            draft.normalizeEightBallHandicap()
        }
    }

    private var namesSection: some View {
        VStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    namesExpanded.toggle()
                }
            } label: {
                HStack {
                    Spacer().frame(width: 20)
                    Text(namesSectionTitle)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(WatchTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WatchTheme.secondaryText)
                        .rotationEffect(.degrees(namesExpanded ? 90 : 0))
                        .frame(width: 20)
                }
                .frame(height: 32)
                .padding(.horizontal, 12)
                .background(WatchTheme.listItemBackground)
                .clipShape(RoundedRectangle(cornerRadius: SetupChipMetrics.cornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)

            if namesExpanded {
                ForEach(0..<visibleNameCount, id: \.self) { index in
                    nameInputRow(index: index)
                }
            }
        }
    }

    private var namesSectionTitle: String {
        if draft.sport.usesTeamNames {
            return NSLocalizedString("watch_setup_teams", value: "队伍", comment: "")
        }
        return draft.sport == .archery
            ? NSLocalizedString("watch_setup_archers", value: "射手", comment: "")
            : NSLocalizedString("watch_setup_players", value: "选手", comment: "")
    }

    private var commonNamePickerTitle: String {
        draft.sport.usesTeamNames
            ? NSLocalizedString("watch_common_names_teams", value: "队伍", comment: "")
            : NSLocalizedString("watch_common_names_select_player", value: "选择选手", comment: "")
    }

    private var visibleNameCount: Int {
        draft.visiblePlayerCount
    }

    private func nameInputRow(index: Int) -> some View {
        let slot = draft.visibleNameIndices[index]
        return HStack(spacing: 4) {
            TextFieldLink(
                prompt: Text(namePlaceholder(index: index)),
                label: {
                    Text(
                        draft.playerNames[slot].isEmpty
                            ? namePlaceholder(index: index)
                            : draft.playerNames[slot]
                    )
                    .font(.system(size: 13))
                    .foregroundStyle(
                        draft.playerNames[slot].isEmpty
                            ? WatchTheme.secondaryText
                            : WatchTheme.primaryText
                    )
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                },
                onSubmit: {
                    draft.playerNames[slot] = String($0.prefix(24))
                }
            )
            .buttonStyle(.plain)
            .padding(.leading, 12)
            .frame(maxWidth: .infinity)

            Button {
                selectedNameIndex = index
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WatchTheme.secondaryText)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(commonNamePickerTitle)
        }
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(WatchTheme.listItemBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func namePlaceholder(index: Int) -> String {
        WatchDefaultTeamNames.setupParticipantName(for: draft.sport, index: index, playerCount: draft.visiblePlayerCount)
    }

    private func integerSection(
        title: String,
        values: [Int],
        selection: Binding<Int>,
        customRange: ClosedRange<Int>? = nil,
        requiresOdd: Bool = false
    ) -> some View {
        VStack(spacing: 4) {
            sectionTitle(title)
            adaptiveOptionRow(height: SetupChipMetrics.minimumHitSide) {
                ForEach(values, id: \.self) { value in
                    numberChip(
                        value,
                        selected: selection.wrappedValue == value
                    ) {
                        selection.wrappedValue = value
                    }
                }
                if let customRange {
                    customNumberChip(
                        value: selection.wrappedValue,
                        presets: values,
                        title: title
                    ) {
                        let isCustom = WatchNumberKeypadRules.isCustomActive(
                            value: selection.wrappedValue,
                            presets: values
                        )
                        keypadField = WatchKeypadField(
                            minValue: customRange.lowerBound,
                            maxValue: customRange.upperBound,
                            requiresOdd: requiresOdd,
                            initialValue: isCustom ? selection.wrappedValue : nil,
                            apply: { selection.wrappedValue = $0 }
                        )
                    }
                }
            }
        }
    }

    /// 末位铅笔方格：没选自定义时只给图标，选中后直接把自定义值显示在格子上（对齐鸿蒙手表）。
    private func customNumberChip(
        value: Int,
        presets: [Int],
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        let active = WatchNumberKeypadRules.isCustomActive(value: value, presets: presets)
        return Button(action: action) {
            Group {
                if active {
                    Text("\(value)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    Image(systemName: "pencil")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WatchTheme.primaryText.opacity(0.85))
                }
            }
            .frame(width: SetupChipMetrics.side, height: SetupChipMetrics.side)
            .background(active ? WatchTheme.accent : Color.white.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: SetupChipMetrics.cornerRadius, style: .continuous))
            .frame(width: SetupChipMetrics.minimumHitSide, height: SetupChipMetrics.minimumHitSide)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("watch_setup_custom_number")
        .accessibilityLabel(title)
        .accessibilityValue(active ? "\(value)" : "")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// 封顶分候选：每局分数 +2 起，最多到 99（对齐手机 5...99 的合法区间）。
    /// 必须去重：每局 9/11/13 时 15 会与 base+6 重复，ForEach(id: \.) 撞 ID。
    private var scoreCapOptions: [Int] {
        let base = min(99, max(1, draft.pointsPerSet))
        var seen = Set<Int>()
        return [min(99, base + 2), min(99, base + 4), min(99, base + 6), 15]
            .filter { $0 >= base && $0 <= 99 }
            .filter { seen.insert($0).inserted }
    }

    /// 发球/开球方：仅对球拍/抢分制项目有意义（足球核心状态无开球方字段；
    /// 壁球按需保留或各自有专门入口，不展示无效占位控件）。
    @ViewBuilder
    private var servingSideSection: some View {
        if supportsServingSide {
            stringSection(
                title: NSLocalizedString("watch_setup_serving_side", value: "发球方", comment: ""),
                values: [
                    ("left", leftSideLabel),
                    ("right", rightSideLabel)
                ],
                selection: $draft.servingSide
            )
        }
    }

    private var supportsServingSide: Bool {
        switch draft.sport {
        case .badminton, .badmintonDoubles, .pingpong, .pingpongDoubles,
             .tennis, .tennisDoubles, .pickleball, .pickleballDoubles,
             .shuttlecock, .squash, .foosball, .volleyball, .beachVolleyball, .airVolleyball:
            return true
        default:
            return false
        }
    }

    private var leftSideLabel: String {
        draft.sport.isFootball
            ? NSLocalizedString("team_home", value: "主队", comment: "")
            : NSLocalizedString("watch_setup_side_left", value: "红方", comment: "")
    }

    private var rightSideLabel: String {
        draft.sport.isFootball
            ? NSLocalizedString("team_away", value: "客队", comment: "")
            : NSLocalizedString("watch_setup_side_right", value: "蓝方", comment: "")
    }

    private var setupModeTitle: String {
        NSLocalizedString("schedule_match_mode", tableName: "WatchSportNames", value: "Match Mode", comment: "")
    }

    private func competitionFormatLabel(_ format: CompetitionFormat) -> String {
        switch format {
        case .singles: NSLocalizedString("competition_format_singles", tableName: "WatchSportNames", value: "Singles", comment: "")
        case .doubles: NSLocalizedString("competition_format_doubles", tableName: "WatchSportNames", value: "Doubles", comment: "")
        case .mixedDoubles: NSLocalizedString("competition_format_mixed_doubles", tableName: "WatchSportNames", value: "Mixed Doubles", comment: "")
        case .team: NSLocalizedString("competition_format_team", tableName: "WatchSportNames", value: "Team", comment: "")
        }
    }

    private func stringSection(
        title: String,
        values: [(String, String)],
        selection: Binding<String>
    ) -> some View {
        VStack(spacing: 4) {
            sectionTitle(title)
            adaptiveOptionRow {
                ForEach(values, id: \.0) { value, label in
                    setupChip(
                        label: label,
                        selected: selection.wrappedValue == value,
                        minimumWidth: 72
                    ) {
                        selection.wrappedValue = value
                    }
                }
            }
        }
    }

    private func adaptiveOptionRow<Content: View>(
        height: CGFloat = SetupChipMetrics.side,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    content()
                }
                .padding(.horizontal, 3)
                .frame(minWidth: proxy.size.width, alignment: .center)
            }
        }
        .frame(height: height)
    }

    private func toggleSection(title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(WatchTheme.primaryText)
                    .lineLimit(1)
                Spacer()
                Capsule()
                    .fill(isOn.wrappedValue ? WatchTheme.accent : Color.white.opacity(0.12))
                    .frame(width: 42, height: 24)
                    .overlay(alignment: isOn.wrappedValue ? .trailing : .leading) {
                        Circle()
                            .fill(isOn.wrappedValue ? Color.white : WatchTheme.secondaryText)
                            .frame(width: 18, height: 18)
                            .padding(3)
                    }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(WatchTheme.listItemBackground)
            .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.pillRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(WatchTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
    }

    private func setupChip(
        label: String,
        selected: Bool,
        minimumWidth: CGFloat = SetupChipMetrics.side,
        fontSize: CGFloat = 13,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: fontSize, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : WatchTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 11)
                .frame(minWidth: minimumWidth)
                .frame(height: SetupChipMetrics.side)
                .background(selected ? WatchTheme.accent : Color.white.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: SetupChipMetrics.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 数值方格：对齐鸿蒙手表 36×36、圆角 10（鸿蒙手机 40×40 / r12、iOS 手机 44×44 / r12 同族），
    /// 不再用胶囊，避免数字被拉成长条。
    private func numberChip(
        _ value: Int,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text("\(value)")
                .font(.system(size: 14, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : WatchTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: SetupChipMetrics.side, height: SetupChipMetrics.side)
                .background(selected ? WatchTheme.accent : Color.white.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: SetupChipMetrics.cornerRadius, style: .continuous))
                .frame(width: SetupChipMetrics.minimumHitSide, height: SetupChipMetrics.minimumHitSide)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func commonNamePicker(for index: Int) -> some View {
        let compact = WatchLayout.isCompactScreen
        let usesTeamNames = draft.sport.usesTeamNames
        return ZStack {
            WatchTheme.fullScreenOverlayScrim
                .ignoresSafeArea()
                .onTapGesture { selectedNameIndex = nil }

            VStack(spacing: 0) {
                WatchDialogHeader(
                    title: commonNamePickerTitle,
                    onClose: { selectedNameIndex = nil }
                )
                .padding(.bottom, compact ? 10 : 12)

                let names = usesTeamNames
                    ? WatchCommonNamesStore.shared.teams
                    : WatchCommonNamesStore.shared.players
                if names.isEmpty {
                    Text(NSLocalizedString("watch_common_names_empty", value: "暂无常用名称", comment: ""))
                        .font(.system(size: 13))
                        .foregroundStyle(WatchTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: compact ? 76 : 104)
                } else {
                    ScrollView {
                        VStack(spacing: compact ? 6 : 8) {
                            ForEach(names, id: \.self) { name in
                                Button {
                                    draft.playerNames[draft.visibleNameIndices[index]] = String(name.prefix(24))
                                    selectedNameIndex = nil
                                } label: {
                                    Text(name)
                                        .font(.system(size: compact ? 13 : 14, weight: .medium))
                                        .foregroundStyle(WatchTheme.primaryText)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 12)
                                        .frame(height: compact ? 38 : 42)
                                        .background(WatchTheme.subtleFill)
                                        .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.nestedRowRadius, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: compact ? 104 : 138)
                }
            }
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.top, compact ? 10 : 12)
            .padding(.bottom, compact ? 10 : 14)
            .frame(maxWidth: .infinity)
            .background(WatchTheme.listItemBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, WatchLayout.pageHorizontalPadding)
            .padding(.top, compact ? 26 : 32)
            .padding(.bottom, compact ? 6 : 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    private func start() {
        let enteredNames = draft.enteredPlayerNames
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !draft.namesAreValid(whenExpanded: namesExpanded) {
            showToast(
                NSLocalizedString(
                    "watch_setup_name_missing",
                    value: "请填完所有名称，或全部留空",
                    comment: ""
                )
            )
            return
        }

        draft.normalizeEightBallHandicap()
        draft.persistRules()
        linkService.recordCommonNameUsage(enteredNames, type: draft.sport.usesTeamNames ? .team : .player)
        onStart(WatchScoreboardLaunchConfig(draft: draft))
    }

    private func showToast(_ message: String) {
        withAnimation { toastMessage = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation { toastMessage = nil }
        }
    }
}
