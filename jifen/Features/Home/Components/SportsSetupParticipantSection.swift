import ScoreCore
import SwiftUI

struct SportsSetupParticipantSection: View {
    let gameType: GameType
    let defaultTeam1Name: String
    let defaultTeam2Name: String
    @Binding var draft: SportsSetupDraft
    var groupSelection: GroupSetupSelection? = nil
    var allowsSnookerDoubles = false
    var allowsArcheryFormats = true

    @State private var activeNameInputTarget: NameInputTarget?
    @State private var showingSnookerRules = false

    private enum NameInputTarget: String, Identifiable {
        case team1
        case team2
        case team1Player1
        case team1Player2
        case team2Player1
        case team2Player2
        case team1Player3
        case team2Player3

        var id: String { rawValue }
        var seatKey: String {
            switch self {
            case .team1: return "side:0"
            case .team2: return "side:1"
            case .team1Player1: return "side:0:player:0"
            case .team1Player2: return "side:0:player:1"
            case .team1Player3: return "side:0:player:2"
            case .team2Player1: return "side:1:player:0"
            case .team2Player2: return "side:1:player:1"
            case .team2Player3: return "side:1:player:2"
            }
        }
    }

    var body: some View {
        VStack(spacing: snookerDoubles ? 6 : 20) {
            if gameType == .archery, allowsArcheryFormats, groupSelection == nil {
                archeryFormatSection
            }
            if gameType == .shuttlecock {
                shuttlecockFormatSection
            }
            if supportsSinglesDoubles {
                singlesDoublesSection
            }

            if let groupSelection {
                let indices = usesDoublesPlayerInputs ? [0, 1, 2, 3] : [0, 2]
                HStack(alignment: .top, spacing: Theme.sm) {
                    VStack(spacing: Theme.sm) {
                        GroupSetupSeatField(selection: groupSelection, indices: indices, index: 0, label: "A1")
                        if usesDoublesPlayerInputs {
                            GroupSetupSeatField(selection: groupSelection, indices: indices, index: 1, label: "A2")
                        }
                    }
                    VStack(spacing: Theme.sm) {
                        GroupSetupSeatField(selection: groupSelection, indices: indices, index: 2, label: "B1")
                        if usesDoublesPlayerInputs {
                            GroupSetupSeatField(selection: groupSelection, indices: indices, index: 3, label: "B2")
                        }
                    }
                }
            } else if usesTeamPlayerInputs {
                shuttlecockTeamInputs
            } else if usesDoublesPlayerInputs {
                if snookerDoubles {
                    snookerRuleMenu
                    if !draft.snookerRandomTeams { snookerTeamHeading }
                }
                doublesNameInputs
                if snookerDoubles { snookerGroupingButton }
            } else {
                primaryNameInput
            }

            if groupSelection == nil { ParticipantDuplicateNamesHint(names: participantNamesForWarning) }

            if showsServingSideSelector && !snookerDoubles {
                servingSideSection
            }
        }
        .sheet(item: $activeNameInputTarget) { target in
            CommonNameSelectorDialog(nameType: nameType(for: target),
                unavailablePeople: Set(draft.validParticipantSelections(gameType: gameType).filter { $0.key != target.seatKey }.values.compactMap(\.personRef)),
                onParticipantSelect: ((gameType == .shuttlecock || gameType == .archery) && draft.competitionFormat == .team) ? nil : { selection in
                    if selection.personRef != nil { draft.participantSelections[target.seatKey] = selection }
                    else { draft.participantSelections.removeValue(forKey: target.seatKey) }
                }) { name in
                applySelectedName(name, to: target)
                activeNameInputTarget = nil
            }
        }
        .onChange(of: draft) { _, _ in
            let valid = draft.validParticipantSelections(gameType: gameType)
            if draft.participantSelections != valid { draft.participantSelections = valid }
        }
    }

    private var supportsSinglesDoubles: Bool {
        (gameType == .snooker && allowsSnookerDoubles) || [.pingpong, .badminton, .tennis, .softTennis, .pickleball, .foosball].contains(gameType)
    }

    private var usesDoublesPlayerInputs: Bool {
        gameType == .padel || gameType == .beachVolleyball
            || (supportsSinglesDoubles && !draft.isSingles)
            || ((gameType == .shuttlecock || gameType == .archery) && [.doubles, .mixedDoubles].contains(draft.competitionFormat))
    }

    private var usesTeamPlayerInputs: Bool {
        (gameType == .shuttlecock || gameType == .archery) && draft.competitionFormat == .team
    }

    private var participantNamesForWarning: [String] {
        guard PersonalRecordAdapter.supportsPerson(gameType), !usesTeamPlayerInputs else { return [] }
        if usesDoublesPlayerInputs {
            return [draft.team1Player1Name, draft.team1Player2Name, draft.team2Player1Name, draft.team2Player2Name]
        }
        return [draft.team1Name, draft.team2Name]
    }

    private var archeryFormatSection: some View {
        let rules = ArcheryMatchRules.forFormat(draft.competitionFormat)
        return VStack(spacing: Theme.sm) {
            Picker("", selection: Binding(
                get: { draft.competitionFormat },
                set: {
                    draft.competitionFormat = $0
                    draft.isSingles = $0 == .singles
                }
            )) {
                Text(NSLocalizedString("archery_mode_singles", value: "1V1", comment: "")).tag(CompetitionFormat.singles)
                Text(NSLocalizedString("archery_mode_mixed_doubles", value: "2V2", comment: "")).tag(CompetitionFormat.mixedDoubles)
                Text(NSLocalizedString("archery_mode_team", value: "3V3", comment: "")).tag(CompetitionFormat.team)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("archery_format_picker")
            HStack(spacing: SetupTokens.small) {
                if draft.competitionFormat == .mixedDoubles { Text("competition_format_mixed_doubles") }
                if draft.competitionFormat == .team { Text("competition_format_team") }
                Label(String(rules.normalArrowsPerSet), systemImage: "figure.archery")
                Text(verbatim: "·")
                Text(String(format: NSLocalizedString("eight_ball_target_format", comment: ""), rules.setPointsToWin))
            }
            .font(SetupTokens.systemRow)
            .foregroundStyle(Theme.textSecondary)
        }
    }

    private var shuttlecockFormatSection: some View {
        Picker("", selection: Binding(
            get: { draft.competitionFormat },
            set: {
                draft.competitionFormat = $0
                draft.isSingles = $0 == .singles
            }
        )) {
            Text(NSLocalizedString("competition_format_singles", value: "单打", comment: ""))
                .tag(CompetitionFormat.singles)
            Text(NSLocalizedString("competition_format_doubles", value: "双打", comment: ""))
                .tag(CompetitionFormat.doubles)
            Text(NSLocalizedString("competition_format_mixed_doubles", value: "混双", comment: ""))
                .tag(CompetitionFormat.mixedDoubles)
            Text(NSLocalizedString("competition_format_team", value: "团队赛", comment: ""))
                .tag(CompetitionFormat.team)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("competition_format_picker")
    }

    /// 对齐安卓 SportsSetupComponents.kt DoublesNameInputs：团队赛每边仅 3 名队员输入，
    /// 无单独队名输入，队名由 3 个队员名自动拼接（SportsSetupDraft.buildCompetitionTeamName）。
    private var shuttlecockTeamInputs: some View {
        let defaults = DefaultParticipantNames.shuttlecockTeamMembers
        return HStack(alignment: .top, spacing: Theme.sm) {
            VStack(spacing: Theme.sm) {
                InlineCommonNameTextField(placeholder: defaults[0], text: $draft.team1Player1Name, onChevronTap: { activeNameInputTarget = .team1Player1 })
                InlineCommonNameTextField(placeholder: defaults[1], text: $draft.team1Player2Name, onChevronTap: { activeNameInputTarget = .team1Player2 })
                InlineCommonNameTextField(placeholder: defaults[2], text: $draft.team1Player3Name, onChevronTap: { activeNameInputTarget = .team1Player3 })
            }
            .frame(maxWidth: .infinity)

            Text(NSLocalizedString("vs_separator", value: " vs ", comment: ""))
                .font(SetupTokens.selectedChoice)
                .foregroundColor(Theme.textSecondary)
                .padding(.top, Theme.spacing)

            VStack(spacing: Theme.sm) {
                InlineCommonNameTextField(placeholder: defaults[3], text: $draft.team2Player1Name, onChevronTap: { activeNameInputTarget = .team2Player1 })
                InlineCommonNameTextField(placeholder: defaults[4], text: $draft.team2Player2Name, onChevronTap: { activeNameInputTarget = .team2Player2 })
                InlineCommonNameTextField(placeholder: defaults[5], text: $draft.team2Player3Name, onChevronTap: { activeNameInputTarget = .team2Player3 })
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var showsServingSideSelector: Bool {
        [
            .pingpong, .badminton, .shuttlecock, .squash, .tennis, .softTennis, .padel, .pickleball, .volleyball,
            .beachVolleyball, .airVolleyball, .foosball, .snooker, .archery
        ].contains(gameType)
    }

    private var singlesDoublesSection: some View {
        Picker("", selection: $draft.isSingles) {
            Text(singlesModeLabel)
                .tag(true)
                .accessibilityIdentifier("singles_option")
            Text(doublesModeLabel)
                .tag(false)
                .accessibilityIdentifier("doubles_option")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("singles_doubles_picker")
        .accessibilityValue(draft.isSingles ? singlesModeLabel : doublesModeLabel)
    }

    private var primaryNameInput: some View {
        HStack(spacing: Theme.sm) {
            InlineCommonNameTextField(
                placeholder: defaultTeam1Name,
                text: $draft.team1Name,
                onChevronTap: { activeNameInputTarget = .team1 },
                pickerTitle: nameType(for: .team1).pickerTitle()
            )
            .frame(maxWidth: .infinity)

            Text(NSLocalizedString("vs_separator", value: " vs ", comment: ""))
                .font(SetupTokens.selectedChoice)
                .foregroundColor(Theme.textSecondary)

            InlineCommonNameTextField(
                placeholder: defaultTeam2Name,
                text: $draft.team2Name,
                onChevronTap: { activeNameInputTarget = .team2 },
                pickerTitle: nameType(for: .team2).pickerTitle()
            )
            .frame(maxWidth: .infinity)
        }
    }

    private var snookerDoubles: Bool {
        gameType == .snooker && usesDoublesPlayerInputs
    }

    private var snookerRuleMenu: some View {
        let visit = NSLocalizedString("snooker_by_visit", comment: "")
        let shot = NSLocalizedString("snooker_by_shot", comment: "")
        let current = draft.snookerByShot ? shot : visit
        return Button { showingSnookerRules.toggle() } label: {
            HStack(spacing: SetupTokens.compact) {
                Text(current)
                Image(systemName: "chevron.down").font(SetupTokens.systemCaption)
            }
            .font(SetupTokens.row)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: SetupTokens.accessory)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("snooker_doubles_rule_button")
        .accessibilityValue(current)
        .popover(isPresented: $showingSnookerRules, arrowEdge: .top) {
            let options = VStack(spacing: SetupTokens.small) {
                snookerRuleOption(title: visit, byShot: false)
                snookerRuleOption(title: shot, byShot: true)
            }
            .padding(Theme.sm)
            ViewThatFits(in: .vertical) {
                options.fixedSize(horizontal: false, vertical: true)
                ScrollView { options }
            }
            .frame(width: SetupTokens.rulesWidth)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func snookerRuleOption(title: String, byShot: Bool) -> some View {
        let selected = draft.snookerByShot == byShot
        let hint = byShot ? NSLocalizedString("pair_shot_description", comment: "")
                          : NSLocalizedString("pair_visit_description", comment: "")
        return Button {
            draft.snookerByShot = byShot
            showingSnookerRules = false
        } label: {
            VStack(spacing: SetupTokens.compact) {
                Text(title).font(SetupTokens.rowTitle)
                    .foregroundStyle(selected ? Theme.textOnPrimary : Theme.textPrimary)
                Text(hint).font(SetupTokens.detail)
                    .foregroundStyle(selected ? Theme.textOnPrimary : Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(Theme.sm)
            .background(selected ? Theme.primary : Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .accessibilityIdentifier(byShot ? "snooker_by_shot" : "snooker_by_visit")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var snookerTeamHeading: some View {
        HStack(spacing: Theme.sm) {
            ForEach(0..<2, id: \.self) { side in
                HStack(spacing: SetupTokens.small) {
                    Circle().fill(side == 0 ? SetupTokens.teamRed : SetupTokens.teamBlue).frame(width: SetupTokens.sideDot, height: SetupTokens.sideDot)
                    Text(PairDoublesDerive.teamName(side))
                        .font(SetupTokens.detailSelected)
                        .foregroundStyle(Theme.textPrimary)
                }
                .frame(maxWidth: .infinity)
                if side == 0 { Text(verbatim: "VS").font(SetupTokens.selectedChoice).foregroundStyle(Theme.textSecondary) }
            }
        }
    }

    private var snookerGroupingButton: some View {
        let enabled = draft.snookerRandomTeams
        return DoublesRandomGroupingButton(enabled: enabled, identifier: "snooker_pair_random") {
            draft.snookerRandomTeams.toggle()
        }
        .onChange(of: enabled, initial: true) { _, isEnabled in
            if isEnabled { draft.clearUnassignedSnookerNames() }
        }
    }

    private var doublesNameInputs: some View {
        let placeholders = snookerDoubles ? (0..<4).map { draft.snookerDefaultName(at: $0) }
                                          : DefaultParticipantNames.doublesMembers
        return HStack(spacing: Theme.sm) {
            VStack(spacing: Theme.sm) {
                InlineCommonNameTextField(
                    placeholder: placeholders[0],
                    text: $draft.team1Player1Name,
                    onChevronTap: { activeNameInputTarget = .team1Player1 }
                )
                InlineCommonNameTextField(
                    placeholder: placeholders[1],
                    text: $draft.team1Player2Name,
                    onChevronTap: { activeNameInputTarget = .team1Player2 }
                )
            }
            .frame(maxWidth: .infinity)

            if !snookerDoubles || !draft.snookerRandomTeams {
                Text(NSLocalizedString("vs_separator", value: " vs ", comment: ""))
                    .font(SetupTokens.selectedChoice)
                    .foregroundColor(Theme.textSecondary)
            }

            VStack(spacing: Theme.sm) {
                InlineCommonNameTextField(
                    placeholder: placeholders[2],
                    text: $draft.team2Player1Name,
                    onChevronTap: { activeNameInputTarget = .team2Player1 }
                )
                InlineCommonNameTextField(
                    placeholder: placeholders[3],
                    text: $draft.team2Player2Name,
                    onChevronTap: { activeNameInputTarget = .team2Player2 }
                )
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var servingSideSection: some View {
        HStack {
            servingSideButton(.left)
            Text(servingSideTitle).settingsLabelStyle()
            servingSideButton(.right)
        }
        .padding(.vertical, Theme.xs)
    }

    // 网球双打/板式网球/软式网球双打的首接发已改到开赛前的场地站位确认面板（球场图上换位）确认，
    // 不再在第一层 Setup 平铺。

    private var servingSideTitle: String {
        switch gameType {
        case .snooker:
            return NSLocalizedString("setup_opening_break_side", value: "首局开球方", comment: "First-frame breaker")
        case .archery:
            return NSLocalizedString("setup_first_shooter", value: "首发选手", comment: "First archer")
        case .foosball:
            return NSLocalizedString("setup_foosball_kickoff_side", value: "开球方", comment: "Opening foosball side")
        default:
            return NSLocalizedString("setup_serving_side", value: "发球方", comment: "Opening serving side")
        }
    }

    private func servingSideButton(_ side: MatchSide) -> some View {
        let isSelected = side == draft.servingSide
        return Button {
            draft.servingSide = side
        } label: {
            Group {
                if gameType == .archery {
                    ArcheryBowAndArrowPixelShape()
                } else if gameType == .foosball {
                    Image(systemName: "soccerball")
                        .font(SetupTokens.largeValue)
                } else {
                    Image(servingIconAssetName)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                }
            }
            .foregroundStyle(isSelected ? Theme.accentForeground : Theme.textSecondary)
            .frame(width: SetupTokens.smallBadge, height: SetupTokens.smallBadge)
            .frame(width: SetupTokens.smallControl, height: SetupTokens.smallControl)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(servingSideAccessibilityLabel(side))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func servingSideAccessibilityLabel(_ side: MatchSide) -> String {
        switch gameType {
        case .foosball:
            return side == .left
                ? NSLocalizedString("setup_foosball_kickoff_left", value: "左侧开球", comment: "")
                : NSLocalizedString("setup_foosball_kickoff_right", value: "右侧开球", comment: "")
        case .snooker:
            return side == .left
                ? NSLocalizedString("setup_snooker_break_left", value: "左侧首局开球", comment: "")
                : NSLocalizedString("setup_snooker_break_right", value: "右侧首局开球", comment: "")
        case .archery:
            return side == .left
                ? NSLocalizedString("setup_archery_shooter_left", value: "左侧选手先射", comment: "")
                : NSLocalizedString("setup_archery_shooter_right", value: "右侧选手先射", comment: "")
        default:
            return side == .left
                ? NSLocalizedString("setup_serving_left", value: "左侧发球", comment: "")
                : NSLocalizedString("setup_serving_right", value: "右侧发球", comment: "")
        }
    }

    private var servingIconAssetName: String {
        switch gameType {
        case .pingpong: return "ic_pingpong_serve"
        case .pickleball: return "ic_pickleball_serve"
        case .badminton, .shuttlecock, .squash: return "ic_badminton_serve"
        case .tennis, .softTennis, .padel: return "ic_tennis_serve"
        case .volleyball, .beachVolleyball, .airVolleyball: return "ic_volleyball_serve"
        case .snooker: return "ic_snooker_cue"
        default: return "ic_pingpong_serve"
        }
    }

    private var singlesModeLabel: String {
        gameType == .foosball
            ? NSLocalizedString("foosball_mode_1v1", value: "1V1", comment: "")
            : NSLocalizedString("singles", value: "单打", comment: "")
    }

    private var doublesModeLabel: String {
        if gameType == .snooker { return NSLocalizedString("doubles", comment: "") + " 2V2" }
        return gameType == .foosball
            ? NSLocalizedString("foosball_mode_2v2", value: "2V2", comment: "")
            : NSLocalizedString("doubles", value: "双打", comment: "")
    }

    private func nameType(for target: NameInputTarget) -> NameType {
        switch target {
        case .team1, .team2:
            return supportsSinglesDoubles || ScoreboardCommonNamePolicy.nameType(for: gameType) == .player
                ? .player
                : .team
        case .team1Player1, .team1Player2, .team1Player3, .team2Player1, .team2Player2, .team2Player3:
            return .player
        }
    }

    private func applySelectedName(_ value: String, to target: NameInputTarget) {
        switch target {
        case .team1: draft.team1Name = value
        case .team2: draft.team2Name = value
        case .team1Player1: draft.team1Player1Name = value
        case .team1Player2: draft.team1Player2Name = value
        case .team2Player1: draft.team2Player1Name = value
        case .team2Player2: draft.team2Player2Name = value
        case .team1Player3: draft.team1Player3Name = value
        case .team2Player3: draft.team2Player3Name = value
        }
    }
}

/// Equal display names may represent different people. Keep the match available
/// while making the display and spoken-score ambiguity visible before starting.
struct ParticipantDuplicateNamesHint: View {
    let names: [String]

    private var containsDuplicateNames: Bool {
        let normalized = names.map(ParticipantIdentityRules.normalizedName).filter { !$0.isEmpty }
        return Set(normalized).count != normalized.count
    }

    var body: some View {
        if containsDuplicateNames {
            Text(identityText("duplicate_names_hint", "Players share a name. Add a distinguishing name to make the scoreboard and voice calls clearer."))
                .font(SetupTokens.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("participant_duplicate_names_hint")
        }
    }
}

/// 1:1 复刻安卓 ic_archery_bow_and_arrow.xml：72×72 视口内的像素风弓箭，
/// 由 162 条 1 单位高的横条组成，随前景色渲染（选中高亮 / 未选中置灰）。
private struct ArcheryBowAndArrowPixelShape: Shape {
    static let pixelRows: [(x: Int, y: Int, width: Int)] = [
        (4, 4, 4), (4, 5, 4), (4, 6, 6), (62, 6, 4), (4, 7, 10), (59, 7, 7),
        (5, 8, 21), (56, 8, 10), (6, 9, 25), (53, 9, 13), (8, 10, 26), (50, 10, 16),
        (9, 11, 27), (49, 11, 16), (11, 12, 27), (49, 12, 16), (11, 13, 28), (50, 13, 15),
        (11, 14, 29), (52, 14, 12), (11, 15, 6), (21, 15, 20), (52, 15, 12), (12, 16, 6),
        (24, 16, 18), (51, 16, 13), (12, 17, 6), (26, 17, 17), (50, 17, 13), (12, 18, 6),
        (28, 18, 15), (49, 18, 14), (12, 19, 6), (29, 19, 13), (48, 19, 9), (58, 19, 5),
        (12, 20, 6), (30, 20, 11), (47, 20, 9), (58, 20, 4), (12, 21, 7), (31, 21, 9),
        (46, 21, 9), (58, 21, 4), (13, 22, 6), (32, 22, 7), (45, 22, 9), (59, 22, 2),
        (13, 23, 6), (33, 23, 5), (44, 23, 9), (13, 24, 6), (33, 24, 4), (43, 24, 9),
        (13, 25, 6), (34, 25, 2), (42, 25, 9), (13, 26, 7), (34, 26, 1), (41, 26, 9),
        (14, 27, 6), (40, 27, 9), (14, 28, 6), (39, 28, 9), (14, 29, 6), (38, 29, 9),
        (53, 29, 2), (14, 30, 6), (37, 30, 9), (52, 30, 4), (14, 31, 6), (36, 31, 9),
        (51, 31, 6), (15, 32, 6), (35, 32, 9), (50, 32, 8), (15, 33, 6), (34, 33, 9),
        (49, 33, 10), (15, 34, 6), (33, 34, 9), (48, 34, 12), (15, 35, 6), (32, 35, 9),
        (47, 35, 13), (15, 36, 6), (31, 36, 9), (46, 36, 15), (15, 37, 7), (30, 37, 9),
        (45, 37, 16), (16, 38, 6), (29, 38, 9), (47, 38, 15), (16, 39, 6), (28, 39, 9),
        (49, 39, 13), (16, 40, 5), (27, 40, 9), (50, 40, 12), (16, 41, 4), (26, 41, 9),
        (51, 41, 12), (16, 42, 3), (25, 42, 9), (52, 42, 11), (17, 43, 1), (24, 43, 9),
        (53, 43, 10), (23, 44, 9), (54, 44, 9), (22, 45, 9), (54, 45, 9), (21, 46, 9),
        (55, 46, 9), (20, 47, 9), (55, 47, 9), (19, 48, 9), (56, 48, 8), (18, 49, 9),
        (56, 49, 8), (17, 50, 9), (32, 50, 3), (56, 50, 8), (10, 51, 15), (31, 51, 9),
        (57, 51, 7), (9, 52, 15), (30, 52, 15), (57, 52, 7), (8, 53, 15), (29, 53, 22),
        (57, 53, 7), (7, 54, 15), (28, 54, 28), (57, 54, 7), (6, 55, 15), (29, 55, 35),
        (5, 56, 16), (34, 56, 30), (4, 57, 17), (40, 57, 24), (5, 58, 16), (45, 58, 20),
        (13, 59, 8), (51, 59, 14), (13, 60, 8), (56, 60, 9), (13, 61, 8), (60, 61, 5),
        (13, 62, 7), (60, 62, 6), (13, 63, 6), (61, 63, 5), (13, 64, 5), (62, 64, 6),
        (13, 65, 4), (62, 65, 6), (13, 66, 3), (63, 66, 5), (14, 67, 1), (64, 67, 4)
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let scaleX = rect.width / 72
        let scaleY = rect.height / 72
        for row in Self.pixelRows {
            path.addRect(CGRect(
                x: rect.minX + CGFloat(row.x) * scaleX,
                y: rect.minY + CGFloat(row.y) * scaleY,
                width: CGFloat(row.width) * scaleX,
                height: scaleY
            ))
        }
        return path
    }
}

struct SnookerOpeningPicker: View {
    let names: [String]
    let index: Int
    @Binding var second: Bool

    var body: some View {
        Picker("", selection: $second) {
            Text(names[index]).tag(false)
            Text(names[index + 1]).tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

struct DoublesRandomGroupingButton: View {
    let enabled: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(enabled ? NSLocalizedString("pair_random_enabled", comment: "") : NSLocalizedString("pair_enable_random", comment: ""))
                .font(enabled ? SetupTokens.detailSelected : SetupTokens.detail)
                .foregroundStyle(enabled ? Theme.textOnPrimary : Theme.textSecondary)
                .padding(.horizontal, Theme.padding)
                .frame(minHeight: SetupTokens.smallControl)
                .background(enabled ? Theme.primary : Theme.dialogControlBackground, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(enabled ? .isSelected : [])
        .accessibilityHint(NSLocalizedString("pair_draw_hint", comment: ""))
    }
}
