import LinkCore
import ScoreCore
import SwiftUI

func nineBallText(_ key: String, _ fallback: String) -> String {
    NSLocalizedString(key, value: fallback, comment: "Nine-ball rules")
}

enum NineBallShotAccess {
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: "nine_ball_local") ?? .standard
    }
    static func remaining() -> Int {
        if defaults.object(forKey: "remaining") != nil { return min(3, max(0, defaults.integer(forKey: "remaining"))) }
        return 3
    }
    static var hasUsedTracking: Bool { defaults.bool(forKey: "used") }
    static func lastSize() -> Int {
        let size = defaults.integer(forKey: "size")
        return [4, 6, 9].contains(size) ? size : 9
    }
    @MainActor static func initial(preset: Int?) -> Int? {
        if !SessionStore.shared.isVIP && remaining() == 0 { return nil }
        if let preset { return preset }
        return defaults.bool(forKey: "enabled") ? lastSize() : nil
    }
    /// Called once on a new folk match; returns nil when the free quota is exhausted.
    @MainActor static func start(requested: Int?) -> Int? {
        let size = requested.flatMap { [4, 6, 9].contains($0) ? $0 : nil }
        defaults.set(size != nil, forKey: "enabled")
        if let size {
            if !SessionStore.shared.isVIP {
                let left = remaining()
                if left == 0 { return nil }
                defaults.set(left - 1, forKey: "remaining")
            }
            defaults.set(size, forKey: "size")
            defaults.set(true, forKey: "used")
        }
        return size
    }
}

extension NineBallFolkBreakRule {
    var title: String {
        switch self {
        case .winner: nineBallText("nine_ball_winner_breaks", "Winner breaks")
        case .next: nineBallText("nine_ball_next_seat_breaks", "Next seat after winner breaks")
        case .goldOnly: nineBallText("nine_ball_gold_retains_break", "Big gold / golden 9 winner breaks again")
        }
    }
}

struct NineBallFolkBreakPicker: View {
    @Binding var selection: NineBallFolkBreakRule

    var body: some View {
        HStack {
            Text(nineBallText("nine_ball_break_rule", "Break order"))
            Spacer()
            Picker("", selection: $selection) {
                ForEach(NineBallFolkBreakRule.allCases, id: \.self) { rule in
                    Text(rule.title).tag(rule)
                }
            }.pickerStyle(.menu).tint(Theme.accentForeground)
                .accessibilityIdentifier("nine_ball_folk_break_rule")
        }
    }
}

enum NineBallPointField: String, CaseIterable, Identifiable {
    case bigGold, smallGold, goldenNine, normalWin, ballInHand, foul, thirdFoul
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bigGold: nineBallText("nine_ball_big_gold", "Big gold")
        case .smallGold: nineBallText("nine_ball_small_gold", "Small gold")
        case .goldenNine: nineBallText("nine_ball_golden_nine", "Golden 9")
        case .normalWin: nineBallText("nine_ball_normal_win", "Normal win")
        case .ballInHand: nineBallText("nine_ball_ball_in_hand", "Ball in hand")
        case .foul: nineBallText("nine_ball_foul", "Foul")
        case .thirdFoul: nineBallText("nine_ball_third_foul", "Third-foul loss")
        }
    }
    var keyPath: WritableKeyPath<NineBallChaseConfig, Int> {
        switch self {
        case .bigGold: \.bigGold
        case .smallGold: \.smallGold
        case .goldenNine: \.goldenNine
        case .normalWin: \.normalWin
        case .ballInHand: \.ballInHand
        case .foul: \.foul
        case .thirdFoul: \.thirdFoul
        }
    }
}
private struct NineBallFieldScrollTarget: Equatable {
    let fieldID: String?
    let viewportHeight: CGFloat
}

struct NineBallSetupDialogView: View {
    @Environment(PhoneWatchLinkService.self) private var watchLinkService
    var initialSetup: SportsSetupResult? = nil
    var maxDialogHeight: CGFloat = 680
    var onConfirm: (SportsSetupResult) -> Void
    var onCancel: (() -> Void)?
    var groupSelection: GroupSetupSelection? = nil
    var memory: SetupChoices? = nil
    var isRoomSetup = false
    private var allowsShotTracking: Bool {
        family == .folk && groupSelection == nil && !isRoomSetup
    }

    @State private var counts: [NineBallSetupFamily: Int] = [:]
    @State private var family: NineBallSetupFamily = .folk
    @State private var classic = NineBallSetupFamily.classic.preset()
    @State private var folk = NineBallSetupFamily.folk.preset()
    @State private var tournament = NineBallChaseConfig(ruleFamily: .tournament)
    @State private var showPenaltySettings = false
    @State private var sampleBall = 9
    @State private var lastShotSize = NineBallShotAccess.lastSize()
    @State private var shotTrialRemaining = NineBallShotAccess.remaining()
    @State private var showShotTrialUpgrade = false
    @State private var playerCount = 2
    @State private var playerNames = DefaultParticipantNames.nineBallPlayerNames
    @State private var folkBreaker = 0
    @State private var tournamentBreaker = 0
    @State private var activeNameIndex: Int?
    @State private var participantSelections: [String: ParticipantSelection] = [:]
    @State private var expanded = false
    @State private var showRules = false
    @State private var pointDrafts: [String: String] = [:]
    @State private var numericRevision = 0
    @State private var customRacksText = ""
    @State private var customRacksActive = false
    @State private var error = ""
    @State private var initialized = false
    @State private var isSendingSetupToWatch = false
    @State private var showWatchOpeningBreaker = false
    @State private var setupSendErrorText = ""
    @State private var showExitWhileSendingConfirm = false
    @State private var showWatchNotForegroundAlert = false
    @State private var showHandoffDoubleHelp = false
    @FocusState private var focusedInput: String?

    private var supportsWatchProject: Bool { true }

    private var canStartOnWatch: Bool {
        groupSelection == nil
            // Classic (ruleVersion 1) has no Watch mirror; keep it on the phone.
            && !family.isClassic
            && AppFeatureFlags.watchLinkEntryEnabled
            && AppFeatureFlags.isWatchLinkSupportedOnCurrentDevice
            && supportsWatchProject
    }

    private var isFolk: Bool { family == .folk }
    private var choosesBreakerInSetup: Bool { groupSelection != nil || isRoomSetup }
    private var count: Int { family.allowsThreeOrFourPlayers ? playerCount : 2 }
    private var config: NineBallChaseConfig {
        switch family {
        case .classic: classic
        case .folk: folk
        case .tournament: tournament
        }
    }
    private var configBinding: Binding<NineBallChaseConfig> {
        switch family {
        case .classic: $classic
        case .folk: $folk
        case .tournament: $tournament
        }
    }
    private var breaker: Binding<Int> {
        switch family {
        case .classic: .constant(0)
        case .folk: $folkBreaker
        case .tournament: $tournamentBreaker
        }
    }
    private var fields: [NineBallPointField] { family.pointFields }
    /// Groups keep their two sanctioned families; classic is a personal preset only.
    private var visibleFamilies: [NineBallSetupFamily] {
        groupSelection == nil ? NineBallSetupFamily.allCases : [.folk, .tournament]
    }
    private var modified: Bool {
        config != family.restoringPreset(config)
            || (family == .folk && choosesBreakerInSetup && breaker.wrappedValue != 0)
            || !pointInputsValid
    }
    private var canStart: Bool { inputsValid && groupSelection?.ready(Array(0..<count)) != false }
    private var pointInputsValid: Bool {
        fields.allSatisfy { field in
            let value = pointDrafts[draftKey(field)] ?? String(config[keyPath: field.keyPath])
            return Int(value).map { (1...99).contains($0) } ?? false
        }
    }
    private var inputsValid: Bool {
        pointInputsValid && (family != .tournament || !customRacksActive || Int(customRacksText).map { (1...99).contains($0) } ?? false)
    }
    private func draftKey(_ field: NineBallPointField) -> String { family.rawValue + field.rawValue }
    var body: some View {
        AdaptiveSetupDialogLayout(maxHeight: maxDialogHeight) {
            ZStack {
                SetupDialogHeaderTitle(
                    gameType: .nineBall,
                    title: nineBallText("nine_ball_rules_title", "Chase"),
                    horizontalPadding: 48
                )
                HStack {
                    Spacer()
                    Button { focusedInput = nil; showRules = true } label: {
                        Image(systemName: "questionmark.circle").foregroundStyle(Theme.textSecondary)
                            .frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel(nineBallText("nine_ball_rules_help", "Format guide"))
                        .accessibilityIdentifier("nine_ball_setup_help")
                }.padding(.horizontal, Theme.sm)
            }.frame(height: SetupDialogHeaderMetrics.height)
        } content: { maxContentHeight in
            ScrollViewReader { scrollProxy in
            AdaptiveSetupDialogScrollView(maxHeight: maxContentHeight) {
                VStack(spacing: 18) {
                    groupSelection?.projectRow
                    HStack(spacing: 0) {
                        ForEach(visibleFamilies) { option in
                            Button {
                                counts[family] = playerCount
                                family = option
                                playerCount = counts[option] ?? playerCount
                            } label: {
                                Text(option.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(family == option ? Color.white : Theme.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background(family == option ? Theme.primary : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(family == option ? .isSelected : [])
                        }
                    }
                    .padding(3)
                    .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("nine_ball_family")
                    if family.isClassic {
                        Text(nineBallText("nine_ball_classic_setup_note", "Scorer gains; opponent’s score stays unchanged"))
                            .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .accessibilityIdentifier("nine_ball_classic_note")
                    }
                    if family.allowsThreeOrFourPlayers {
                        HStack(spacing: 8) {
                            ForEach(2...4, id: \.self) { n in
                                let selected = playerCount == n
                                Button { playerCount = n } label: {
                                    Text(String.localizedStringWithFormat(NSLocalizedString("players_count_format", value: "%d players", comment: ""), n))
                                        .font(.system(size: 14, weight: selected ? .medium : .regular))
                                        .foregroundStyle(selected ? Theme.textOnPrimary : Theme.textPrimary)
                                        .lineLimit(2)
                                        .padding(.horizontal, Theme.sm)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(selected ? Theme.primary : Theme.dialogControlBackground,
                                                    in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .accessibilityIdentifier("nine_ball_player_count_\(n)")
                            }
                        }
                    }
                    VStack(spacing: 8) {
                        ForEach(0..<count, id: \.self) { index in
                            if let groupSelection {
                                GroupSetupSeatField(selection: groupSelection, indices: Array(0..<count), index: index, label: String(index + 1))
                            } else {
                                InlineCommonNameTextField(placeholder: playerLabel(index), text: nameBinding(index),
                                    onChevronTap: { focusedInput = nil; activeNameIndex = index }, leadingLabel: String(index + 1))
                            }
                        }
                    }
                    if groupSelection == nil { ParticipantDuplicateNamesHint(names: Array(playerNames.prefix(count))) }
                    if allowsShotTracking {
                        shotSettingCard
                    }
                    if family == .tournament {
                        openingBreakerRow
                        tournamentRacksBlock
                        HStack {
                            Text(nineBallText("nine_ball_break_rule", "Break order")); Spacer()
                            Picker("", selection: $tournament.breakRule) {
                                Text(nineBallText("nine_ball_winner_breaks", "Winner breaks")).tag(NineBallBreakRule.winner)
                                Text(nineBallText("nine_ball_alternate_breaks", "Alternate breaks")).tag(NineBallBreakRule.alternate)
                            }.pickerStyle(.menu).tint(Theme.accentForeground)
                        }
                    }
                    VStack(spacing: 0) {
                        Divider()
                        HStack(spacing: 12) {
                            Text(isFolk
                                 ? nineBallText("nine_ball_points_break", "Points & break")
                                 : nineBallText("nine_ball_chase_points", "Event points"))
                                .font(.system(size: 14)).foregroundStyle(Theme.textPrimary)
                            Spacer(minLength: 4)
                            if modified {
                                Button(family == .tournament ? nineBallText("nine_ball_restore_points", "Reset points")
                                       : nineBallText("nine_ball_restore_preset", "Restore preset"), action: restore)
                                    .font(.system(size: 11)).foregroundStyle(Theme.accentForeground)
                                    .accessibilityIdentifier("nine_ball_restore_preset")
                            }
                            Button { focusedInput = nil; expanded.toggle() } label: {
                                HStack(spacing: 6) {
                                    Text(expanded ? nineBallText("nine_ball_collapse", "Collapse") : nineBallText("nine_ball_adjust", "Adjust"))
                                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 10))
                                }.font(.system(size: 11)).foregroundStyle(Theme.textSecondary).frame(minHeight: 44)
                            }.buttonStyle(.plain).accessibilityIdentifier("nine_ball_adjust")
                                .accessibilityValue(expanded ? "expanded" : "collapsed")
                        }
                        if expanded {
                            adjustments.padding(.top, 2)
                        } else {
                            Text(pointSummary)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 10)
                                .accessibilityIdentifier("nine_ball_point_summary")
                        }
                    }
                }
                .disabled(isSendingSetupToWatch)
                .padding(.horizontal, 20)
                .padding(.top, SetupDialogHeaderMetrics.contentTopPadding)
                .padding(.bottom, Theme.padding)
            }
            .task(id: NineBallFieldScrollTarget(fieldID: focusedInput, viewportHeight: maxContentHeight)) {
                guard let fieldID = focusedInput else { return }
                // Re-run after keyboard resizing as well as initial focus.
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard focusedInput == fieldID else { return }
                withAnimation(.easeOut(duration: 0.2)) { scrollProxy.scrollTo(fieldID, anchor: .center) }
            }
            }
        } actions: {
            VStack(spacing: 8) {
                // 分值 / 局数被清空或越界时「开始」会置灰（保留未完成的输入，不静默纠正）：
                // 把原因写在按钮上方，避免出现点不动的灰键。复用既有键，不新增 47 语种文案。
                if !inputsValid {
                    Text(NSLocalizedString("score_custom_adjust_invalid_value", comment: "Invalid value hint"))
                        .font(.system(size: 12)).foregroundStyle(Theme.destructiveText)
                }
                if let message = groupSelection?.error
                    ?? (error.isEmpty ? nil : error)
                    ?? (setupSendErrorText.isEmpty ? nil : setupSendErrorText) {
                    Text(message).font(.system(size: 12)).foregroundStyle(Theme.destructiveText)
                }
                HStack(spacing: 12) {
                    Button { requestCancel() } label: {
                        Text(NSLocalizedString("cancel", comment: "")).foregroundStyle(Theme.textPrimary)
                            .frame(width: 100, height: 44).background(Theme.dialogControlBackground).clipShape(Capsule())
                    }.disabled(groupSelection?.busy == true)
                    if canStartOnWatch {
                        // 与 SportsSetupDialogView 一致的 ⌚ 分体按钮：握手等待期间停用并显示进度。
                        HStack(spacing: 0) {
                            startButton.clipShape(UnevenRoundedRectangle(
                                topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 0, topTrailingRadius: 0
                            ))
                            Button {
                                focusedInput = nil
                                if choosesBreakerInSetup {
                                    Task { await confirm(startOnWatch: true) }
                                } else {
                                    showWatchOpeningBreaker = true
                                }
                            } label: {
                                Group {
                                    if isSendingSetupToWatch {
                                        ProgressView().tint(.white)
                                    } else {
                                        Image(systemName: "applewatch").font(.system(size: 20, weight: .semibold))
                                    }
                                }
                                .frame(width: 50, height: 44)
                                .foregroundStyle(canStart ? Theme.textOnPrimary : Theme.textSecondary)
                                .background(canStart ? Theme.primary.opacity(0.78) : Theme.dialogControlBackground)
                            }
                            .buttonStyle(.plain)
                            .disabled(!canStart || isSendingSetupToWatch)
                            .accessibilityIdentifier("sports_setup_watch_start")
                            .accessibilityLabel(NSLocalizedString("linked_score_start_on_watch", value: "在手表开始", comment: "Start scoreboard on watch"))
                            .clipShape(UnevenRoundedRectangle(
                                topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 22, topTrailingRadius: 22
                            ))
                            .linkedScoreWatchStartGuide(isEligible: canStartOnWatch, dismissWhen: isSendingSetupToWatch || showWatchOpeningBreaker)
                        }
                        .frame(maxWidth: .infinity)
                        .clipShape(Capsule())
                    } else {
                        startButton.clipShape(Capsule())
                    }
                }.font(.system(size: 16))
            }
            .buttonStyle(.plain).padding(.horizontal, 20).padding(.vertical, Theme.padding)
            .alert(
                NSLocalizedString("linked_score_watch_not_foreground_title", value: "请打开手表 App", comment: ""),
                isPresented: $showWatchNotForegroundAlert
            ) {
                Button(NSLocalizedString("got_it", value: "知道了", comment: ""), role: .cancel) {}
            } message: {
                Text(PhoneWatchLinkService.InteractiveStartError.watchAppNotForeground.localizedDescription)
            }
            .alert(
                NSLocalizedString("linked_score_setup_exit_title", value: "退出同步计分？", comment: ""),
                isPresented: $showExitWhileSendingConfirm
            ) {
                Button(NSLocalizedString("linked_score_setup_exit_confirm", value: "退出", comment: ""), role: .destructive) {
                    cancelWatchStart()
                    onCancel?()
                }
                Button(NSLocalizedString("cancel", comment: "Cancel button"), role: .cancel) {}
            } message: {
                Text(NSLocalizedString(
                    "linked_score_setup_exit_message",
                    value: "现在正在等待手表确认。退出后将取消本次同步计分。",
                    comment: ""
                ))
            }
        }
        .allowsHitTesting(!showWatchOpeningBreaker)
        .accessibilityHidden(showWatchOpeningBreaker)
        .overlay {
            if showWatchOpeningBreaker {
                NineBallOpeningBreakerDialog(
                    names: (0..<count).map(resolvedName),
                    breaker: 0,
                    onCancel: { showWatchOpeningBreaker = false }
                ) { player in
                    showWatchOpeningBreaker = false
                    Task { await confirm(startOnWatch: true, selectedOpeningBreaker: player) }
                }
            }
        }
        .sheet(isPresented: $showRules) {
            NavigationStack {
                NineBallRulesView(folk: folk, tournament: tournament,
                                 classic: groupSelection == nil ? classic : nil)
            }
        }
        .sheet(isPresented: $showPenaltySettings) {
            NineBallPenaltySettingsDialog(
                classic: family.isClassic,
                playerCount: count,
                goldenNine: config.goldenNine,
                normalWin: config.normalWin,
                rules: config.penaltyRules ?? .default,
                onSave: { rules in
                    configBinding.wrappedValue.penaltyRules = rules.normalized
                    showPenaltySettings = false
                },
                onCancel: { showPenaltySettings = false }
            )
        }
        .sheet(isPresented: $showShotTrialUpgrade) {
            MembershipView()
        }
        .onChange(of: SessionStore.shared.isVIP) { _, vip in
            if vip && showShotTrialUpgrade {
                folk.shotBallCount = lastShotSize
            } else if !vip && NineBallShotAccess.remaining() == 0 {
                folk.shotBallCount = nil
            }
        }
        .onAppear { shotTrialRemaining = NineBallShotAccess.remaining() }
        .onChange(of: family) { _, _ in shotTrialRemaining = NineBallShotAccess.remaining() }
        .sheet(isPresented: Binding(get: { activeNameIndex != nil }, set: { if !$0 { activeNameIndex = nil } })) {
            if let index = activeNameIndex {
                CommonNameSelectorDialog(nameType: .player,
                    unavailablePeople: Set(validParticipantSelections.filter { $0.key != "player:\(index)" }.values.compactMap(\.personRef)),
                    onParticipantSelect: { selection in
                        if selection.personRef != nil { participantSelections["player:\(index)"] = selection }
                        else { participantSelections.removeValue(forKey: "player:\(index)") }
                    }) { value in
                    playerNames[index] = value; activeNameIndex = nil
                }
            }
        }
        .onAppear(perform: applyInitialSetup)
        .onDisappear(perform: cancelWatchStart)
        .onChange(of: playerCount) { _, count in if isFolk { folkBreaker = min(folkBreaker, count - 1) } }
        .onChange(of: count) { _, count in
            if let groupSelection {
                for index in count..<4 { groupSelection.ids.wrappedValue[index] = "" }
            }
        }
        .onChange(of: family) { _, _ in focusedInput = nil; error = "" }
        .onChange(of: focusedInput) { _, input in
            if input == "racks", !customRacksActive {
                customRacksActive = true; customRacksText = String(tournament.totalRacks)
            }        }
    }

    private var startButton: some View {
        Button {
            focusedInput = nil
            Task { await confirm() }
        } label: {
            Text(NSLocalizedString("start_game", comment: "")).fontWeight(.medium).foregroundStyle(Theme.textOnPrimary)
                .frame(maxWidth: .infinity).frame(height: 44).background(Theme.primary)
        }
        .disabled(!canStart || isSendingSetupToWatch)
        .opacity(canStart && !isSendingSetupToWatch ? 1 : 0.4)
        .accessibilityIdentifier("nine_ball_setup_start")
    }

    private var pointSummary: AttributedString {
        var summary = AttributedString()
        for (index, field) in family.summaryFields.enumerated() {
            if index > 0 { summary.append(AttributedString(" · ")) }
            summary.append(AttributedString(field.title + "\u{00a0}"))
            let raw = pointDrafts[draftKey(field)] ?? String(config[keyPath: field.keyPath])
            let number = Int(raw).flatMap { (1...99).contains($0) ? String($0) : nil }
            var value = AttributedString(number ?? "—")
            value.font = Font.system(size: 13, weight: .bold)
            summary.append(value)
        }
        return summary
    }

    @ViewBuilder
    private var openingBreakerRow: some View {
        if choosesBreakerInSetup {
            HStack {
                Text(nineBallText("nine_ball_first_breaker", "First break"))
                Spacer()
                Picker("", selection: breaker) {
                    ForEach(0..<count, id: \.self) { Text(resolvedName($0)).tag($0) }
                }.pickerStyle(.menu).tint(Theme.accentForeground)
            }
        }
    }

    private var folkBreakSettings: some View {
        VStack(spacing: 10) {
            Divider()
            openingBreakerRow
            NineBallFolkBreakPicker(selection: $folk.effectiveFolkBreakRule)
            Toggle(nineBallText("nine_ball_handoff_enabled", "Allow handoff"), isOn: $folk.handoffEnabled)
            if folk.handoffEnabled && groupSelection == nil {
                HStack(spacing: 6) {
                    Text(nineBallText("nine_ball_handoff_double_enabled", "让杆翻倍"))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                    Button {
                        focusedInput = nil
                        showHandoffDoubleHelp = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary.opacity(0.8))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nine_ball_handoff_double_help")
                    .popover(isPresented: $showHandoffDoubleHelp) {
                        nineBallHandoffDoubleHelpPopover
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { folk.handoffDoubleEnabled ?? false },
                        set: { folk.handoffDoubleEnabled = $0 }
                    ))
                    .labelsHidden()
                    .accessibilityIdentifier("nine_ball_handoff_double_toggle")
                }
                .padding(.leading, 16)
            }
        }
    }

    private var adjustments: some View {
        VStack(spacing: 10) {
            if isFolk {
                HStack {
                    Text(nineBallText("nine_ball_point_scheme", "Point scheme")).font(.system(size: 13))
                    Spacer()
                    Picker("", selection: Binding(get: { folk.pointScheme }, set: { scheme in
                        numericRevision += 1; focusedInput = nil
                        let base = NineBallChaseConfig.preset(scheme)
                        folk.pointScheme = scheme; folk.bigGold = base.bigGold; folk.smallGold = base.smallGold
                        folk.goldenNine = base.goldenNine; folk.normalWin = base.normalWin; folk.foul = base.foul
                        pointDrafts = pointDrafts.filter { !$0.key.hasPrefix("folk") }
                    })) { ForEach(NineBallPointScheme.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).frame(maxWidth: 170)
                }
            }
            ForEach(fields) { field in
                pointRow(field)
                if field == .smallGold && isFolk && count > 2 {
                    Toggle(nineBallText("nine_ball_small_gold_all_pay", "Small gold: all opponents pay"), isOn: $folk.smallGoldAllPay)
                        .accessibilityIdentifier("nine_ball_small_gold_all_pay_toggle")
                }
            }
            if family != .tournament {
                NineBallPenaltySettingRow {
                    focusedInput = nil
                    showPenaltySettings = true
                }
            }
            if isFolk { folkBreakSettings }
        }.font(.system(size: 14)).foregroundStyle(Theme.textPrimary).tint(Theme.primary)
    }

    private var tournamentRacksBlock: some View {
        VStack(alignment: .center, spacing: 8) {
            HStack(spacing: 6) {
                Text(nineBallText("nine_ball_total_racks", "Total racks"))
                // 与五人制足球「半场时长」的问号一致：点开是锚在问号旁的气泡，而不是居中弹窗。
                SystemHelpButton(
                    title: nineBallText("nine_ball_total_racks", "Total racks"),
                    message: nineBallText("nine_ball_racks_hint", "Total racks, not a race to wins. Ties go to extra racks."),
                    iconFontSize: 13,
                    accessibilityIdentifier: "nine_ball_racks_help"
                )
            }
            .frame(maxWidth: .infinity)
            SetupNumberChoicesLayout(layoutDirection: .leftToRight) {
                ForEach([1, 5, 10, 20], id: \.self) { n in
                    Button { focusedInput = nil; customRacksActive = false; customRacksText = ""; tournament.totalRacks = n } label: {
                        Text(String(n)).frame(width: 44, height: 44)
                            .background(!customRacksActive && tournament.totalRacks == n ? Theme.primary.opacity(0.15) : Theme.dialogControlBackground)
                            .foregroundStyle(!customRacksActive && tournament.totalRacks == n ? Theme.accentForeground : Theme.textPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }.accessibilityIdentifier("nine_ball_racks_\(n)")
                }
                TextField(NSLocalizedString("custom", comment: ""), text: Binding(get: { customRacksText }, set: { text in
                    guard focusedInput == "racks" else { return }
                    customRacksText = String(text.filter(\.isNumber).prefix(2))
                    if let value = Int(customRacksText), (1...99).contains(value) { tournament.totalRacks = value }
                })).keyboardType(.numberPad).multilineTextAlignment(.center)
                    .focused($focusedInput, equals: "racks").frame(width: 64, height: 44)
                    .background(Theme.dialogControlBackground).clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(!customRacksActive ? Color.clear : Theme.primary, lineWidth: 1))
                    .accessibilityIdentifier("nine_ball_custom_racks").id("racks")
            }.frame(maxWidth: .infinity)
        }
    }

    private var shotSettingCard: some View {
        let vip = SessionStore.shared.isVIP
        let remaining = shotTrialRemaining
        let enabled = folk.shotBallCount != nil
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { enabled }, set: { on in
                sampleBall = 9
                if !on {
                    lastShotSize = folk.shotBallCount ?? lastShotSize
                    folk.shotBallCount = nil
                } else if vip || remaining > 0 {
                    folk.shotBallCount = lastShotSize
                } else {
                    showShotTrialUpgrade = true
                }
            })) {
                NineBallWrappingLayout(spacing: 6) {
                    Text(nineBallText("nine_ball_shot_mode", "Shot tracking"))
                        .font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.textPrimary)
                    Text(nineBallText("nshot_member", "VIP"))
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(hex: "765117"))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(hex: "FFE3A2"), in: Capsule())
                    if !vip {
                        Text(SnookerTitleQuota.text(remaining: remaining))
                            .font(.system(size: 13))
                            .foregroundStyle(remaining == 0 ? Theme.textSecondary : remaining == 1 ? Color.orange : Theme.accentForeground)
                    }
                }
            }
            .tint(Theme.primary)
            .frame(minHeight: 40)
            .accessibilityIdentifier("nine_ball_shot_enabled")
            if !vip && remaining == 3 && !NineBallShotAccess.hasUsedTracking {
                shotExample
            }
            if enabled {
                HStack(spacing: 0) {
                    ForEach([4, 6, 9], id: \.self) { option in
                        let selected = folk.shotBallCount == option
                        Button {
                            sampleBall = 9
                            lastShotSize = option
                            folk.shotBallCount = option
                        } label: {
                            Text(shotSizeTitle(option))
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(selected ? Color.white : Theme.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(selected ? Theme.primary : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("nine_ball_shot_size_\(option)")
                    }
                }
                .padding(3)
                .background(Theme.dialogSurfaceBackground, in: Capsule())
                if !vip && remaining == 1 {
                    Text(nineBallText("nshot_trial_final_start", "This match will use your last free trial."))
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
            } else if !vip && remaining == 0 {
                Text(nineBallText("nine_shot_log_trial_message", "Get VIP to keep logging shots. Scorekeeping is still free."))
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 7).padding(.bottom, 10)
        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nine_ball_shot_setting")
    }

    private func sampleOwnerDot(_ number: Int) -> some View {
        Circle().fill(Color(hex: number <= 2 ? "ED4751" : "1875EA")).frame(width: 7, height: 7)
    }

    private var shotExample: some View {
        let balls = NineBallShotRules.numbers(size: folk.shotBallCount ?? 9)
        let selected = balls.contains(sampleBall) ? sampleBall : 9
        // The opener pots 1 and 2, then misses on shot 3.
        let index = balls.firstIndex(of: selected) ?? 0
        let shot = index < 2 ? index + 1 : index + 2
        let owner = resolvedName(selected <= 2 ? 0 : 1)
        return VStack(alignment: .leading, spacing: 6) {
            Text(nineBallText("nshot_trial_hint", "Tap a ball to see who pocketed it and on which shot."))
                .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            GeometryReader { proxy in
                let diameter = min(25, max(14, floor(proxy.size.width / CGFloat(balls.count)) - 3))
                HStack(spacing: 0) {
                    ForEach(balls, id: \.self) { ball in
                        Button { sampleBall = ball } label: {
                            VStack(spacing: 4) {
                                ThreePoolNumberBall(value: ball, diameter: diameter, prefix: "nine_sample_ball")
                                    .allowsHitTesting(false)
                                    .overlay(Circle().stroke(Color.black.opacity(ball == 9 ? 0.32 : 0), lineWidth: 0.8))
                                sampleOwnerDot(ball)
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(ball == selected ? Theme.primary.opacity(0.18) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(format: nineBallText("trio_numbered_ball", "Ball %1$d"), ball))
                        .accessibilityValue(resolvedName(ball <= 2 ? 0 : 1))
                        .accessibilityAddTraits(selected == ball ? .isSelected : [])
                        .accessibilityIdentifier("nine_sample_\(ball)")
                    }
                }
            }.frame(height: 46)
            HStack(spacing: 5) {
                sampleOwnerDot(selected)
                Text(owner).lineLimit(1)
                Text(String(format: nineBallText("nshot_trial_event", "· Shot %1$d · Ball %2$d pocketed"), shot, selected))
                    .layoutPriority(1).lineLimit(2).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(nineBallText("nshot_sample", "Example")).font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(.system(size: 13)).foregroundStyle(Theme.textPrimary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("nine_sample_event")
        }
    }

    private func pointRow(_ field: NineBallPointField) -> some View {
        let revision = numericRevision
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(field.title)
                if field == .thirdFoul { Text(nineBallText("nine_ball_third_hint", "Ends the rack; no additional foul or win points."))
                    .font(.system(size: 10)).foregroundStyle(Theme.textSecondary) }
            }
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                Button { step(field, -1) } label: { Image(systemName: "minus").frame(width: 37, height: 40).foregroundStyle(Theme.textSecondary) }
                    .disabled(config[keyPath: field.keyPath] <= 1).accessibilityLabel("− \(field.title)")
                Divider().frame(height: 22)
                TextField("", text: Binding(get: { pointDrafts[draftKey(field)] ?? String(config[keyPath: field.keyPath]) }, set: { value in
                    guard numericRevision == revision, focusedInput == draftKey(field) else { return }
                    let raw = String(value.filter(\.isNumber).prefix(2)); pointDrafts[draftKey(field)] = raw
                    if let n = Int(raw), (1...99).contains(n) { configBinding.wrappedValue[keyPath: field.keyPath] = n }
                })).keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit().frame(width: 43, height: 40)
                    .focused($focusedInput, equals: draftKey(field)).accessibilityLabel(field.title)
                    .accessibilityIdentifier("nine_ball_points_\(field.rawValue)")
                Divider().frame(height: 22)
                Button { step(field, 1) } label: { Image(systemName: "plus").frame(width: 37, height: 40).foregroundStyle(Theme.textSecondary) }
                    .disabled(config[keyPath: field.keyPath] >= 99).accessibilityLabel("+ \(field.title)")
            }.font(.system(size: 15)).background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous)).fixedSize()
        }.frame(minHeight: 44).buttonStyle(.plain).id(draftKey(field))
    }
    private func step(_ field: NineBallPointField, _ delta: Int) {
        let value = min(99, max(1, config[keyPath: field.keyPath] + delta))
        configBinding.wrappedValue[keyPath: field.keyPath] = value; pointDrafts[draftKey(field)] = String(value)
    }
    private func restore() {
        numericRevision += 1
        focusedInput = nil
        configBinding.wrappedValue = family.restoringPreset(config)
        pointDrafts = pointDrafts.filter { !$0.key.hasPrefix(family.rawValue) }
        if family == .folk { breaker.wrappedValue = 0 }
        error = ""
    }
    private func playerLabel(_ index: Int) -> String {
        DefaultParticipantNames.nineBallPlayerNames[index]
    }
    private func resolvedName(_ index: Int) -> String {
        let value = (groupSelection?.name(at: index) ?? playerNames[index]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? playerLabel(index) : value
    }
    private func nameBinding(_ index: Int) -> Binding<String> { Binding(get: { playerNames[index] }, set: {
        if $0 != participantSelections["player:\(index)"]?.name { participantSelections.removeValue(forKey: "player:\(index)") }
        playerNames[index] = $0
    }) }
    private var validParticipantSelections: [String: ParticipantSelection] {
        participantSelections.filter { key, value in
            guard let index = Int(key.replacingOccurrences(of: "player:", with: "")), index < count, playerNames.indices.contains(index) else { return false }
            return value.personRef != nil && value.name == playerNames[index]
        }
    }

    private func requestCancel() {
        if isSendingSetupToWatch {
            showExitWhileSendingConfirm = true
        } else {
            onCancel?()
        }
    }

    private func cancelWatchStart() {
        guard isSendingSetupToWatch else { return }
        isSendingSetupToWatch = false
        watchLinkService.cancelPendingSetupHandshake()
    }

    private func shotSizeTitle(_ size: Int) -> String {
        nineBallText("nine_ball_shot_size_\(size)", "\(size)-ball")
    }
    private func applyInitialSetup() {
        guard !initialized else { return }; initialized = true
        if initialSetup == nil, let memory {
            for option in visibleFamilies {
                guard let saved = memory.read(option.rawValue) else { continue }
                restore(saved, includeNames: false)
            }
        }
        if let setup = initialSetup ?? memory?.read() {
            restore(setup, includeNames: initialSetup != nil)
        }
    }

    private var nineBallHandoffDoubleHelpPopover: some View {
        let base = max(1, folk.normalWin)
        return VStack(alignment: .leading, spacing: 10) {
            Text(nineBallText("nine_ball_handoff_double_help_title", "让杆翻倍"))
                .font(.system(size: 16, weight: .semibold))
            Text(nineBallText(
                count == 2
                    ? "nine_ball_handoff_double_help_two"
                    : "nine_ball_handoff_double_help_multi",
                count == 2
                    ? "接杆选手直接获胜时，让杆人按当前规则双倍支付；中途换手后按普通规则结算。"
                    : "接杆选手直接获胜时，让杆人按获胜类型的应付总额双倍独付；中途换手后按普通规则结算。"
            ))
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            Text(String.localizedStringWithFormat(
                nineBallText("nine_ball_handoff_double_help_example",
                             "例：普胜 %1$d 分，直接获胜后让杆人支付 %2$d 分。"),
                base, base * 2
            ))
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color(hex: "F5C451"))
        }
        .padding(18)
        .frame(maxWidth: 340)
        .presentationDetents([.height(230)])
    }

    private func restore(_ setup: SportsSetupResult, includeNames: Bool) {
        guard case let .nineBall(names, setupConfig) = setup.billiardsConfiguration(for: .nineBall) else { return }
        var config = setupConfig
        family = NineBallSetupFamily.family(forRuleVersion: setup.nineBallRuleVersion, ruleFamily: config.ruleFamily)
        if family == .tournament { config.penaltyRules = nil }
        else if config.penaltyRules == nil { config.penaltyRules = .default }
        if !allowsShotTracking { config.shotBallCount = nil }
        switch family {
        case .classic:
            classic = config
        case .folk:
            folk = config; folkBreaker = setup.nineBallBreakerPlayer ?? 0
        case .tournament:
            tournament = config; tournamentBreaker = min(1, max(0, setup.nineBallBreakerPlayer ?? 0))
            if ![1, 5, 10, 20].contains(config.totalRacks) { customRacksActive = true; customRacksText = String(config.totalRacks) }
        }
        playerCount = min(4, max(2, names.count))
        counts[family] = playerCount
        if isFolk { folkBreaker = min(playerCount - 1, max(0, folkBreaker)) }
        guard includeNames else { return }
        for (index, name) in names.prefix(4).enumerated() { playerNames[index] = name }
        participantSelections = setup.participantSelections ?? [:]
    }
    @MainActor private func confirm(startOnWatch: Bool = false, selectedOpeningBreaker: Int? = nil) async {
        guard canStart, !isSendingSetupToWatch else { return }
        let names = (0..<count).map(resolvedName)
        guard !ParticipantIdentityRules.containsDuplicatePerson(Array(validParticipantSelections.values)) else { error = identityText("already_playing", "你已在其他位置参赛"); return }
        var shotSize: Int?
        if allowsShotTracking, folk.shotBallCount != nil {
            guard let started = NineBallShotAccess.start(requested: folk.shotBallCount) else {
                error = nineBallText("nine_shot_log_trial_message", "开通会员可继续使用逐杆记录。只记分仍可免费开赛。")
                showShotTrialUpgrade = true
                shotTrialRemaining = NineBallShotAccess.remaining()
                return
            }
            shotSize = started
            shotTrialRemaining = NineBallShotAccess.remaining()
        }
        var result = SportsSetupResult(team1Name: names[0], team2Name: names[1], team3Name: names.count > 2 ? names[2] : nil,
            team4Name: names.count > 3 ? names[3] : nil, nineBallBigGold: config.bigGold, nineBallSmallGold: config.smallGold,
            nineBallGoldenNine: config.goldenNine, nineBallNormalWin: config.normalWin, nineBallBallInHand: config.ballInHand, nineBallFoul: config.foul,
            nineBallBreakerPlayer: family.isClassic ? 0 : (selectedOpeningBreaker ?? (choosesBreakerInSetup ? breaker.wrappedValue : nil)),
            nineBallSmallGoldAllPay: isFolk && count > 2 && config.smallGoldAllPay,
            nineBallGoldRetainsBreak: config.goldRetainsBreak, nineBallFolkBreakRule: config.folkBreakRule?.rawValue, nineBallRuleFamily: family.ruleFamily.rawValue, nineBallPointScheme: config.pointScheme.rawValue,
            nineBallHandoffEnabled: config.handoffEnabled,
            nineBallHandoffDoubleEnabled: isFolk && groupSelection == nil ? config.handoffDoubleEnabled : nil,
            nineBallThirdFoul: config.thirdFoul, nineBallBreakRule: config.breakRule.rawValue,
            nineBallTotalRacks: config.totalRacks,
            nineBallPenaltyRules: family == .tournament ? nil : (config.penaltyRules ?? .default).normalized,
            nineBallShotBallCount: shotSize,
            nineBallRuleVersion: family.ruleVersion, playerCount: count, playerNames: names)
        result.participantSelections = validParticipantSelections.isEmpty ? nil : validParticipantSelections

        if startOnWatch {
            guard canStartOnWatch else {
                setupSendErrorText = PhoneWatchLinkService.InteractiveStartError.watchUnavailable.localizedDescription
                return
            }
            isSendingSetupToWatch = true
            setupSendErrorText = ""
            do {
                result.linkedWatchSessionId = try await SportsSetupWatchSessionLauncher.start(
                    gameType: .nineBall,
                    config: result,
                    using: watchLinkService
                )
                guard isSendingSetupToWatch else { return }
                result.startOnWatch = true
            } catch {
                guard isSendingSetupToWatch else { return }
                isSendingSetupToWatch = false
                if let startError = error as? PhoneWatchLinkService.InteractiveStartError,
                   case .watchAppNotForeground = startError {
                    setupSendErrorText = ""
                    showWatchNotForegroundAlert = true
                } else {
                    setupSendErrorText = error.localizedDescription
                }
                return
            }
        }
        if groupSelection == nil {
            for (index, name) in names.enumerated() where name != playerLabel(index) {
                await CommonNamesManager.shared.saveNameIfNeeded(name, .player)
            }
        }
        guard !startOnWatch || isSendingSetupToWatch else { return }
        isSendingSetupToWatch = false
        onConfirm(result)
    }
}

struct NineBallWrappingLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        positions(width: proposal.width ?? 320, subviews: subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = positions(width: bounds.width, subviews: subviews)
        for (index, point) in layout.points.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                proposal: ProposedViewSize(width: bounds.width, height: nil)
            )
        }
    }
    private func positions(width: CGFloat, subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        var points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width, height: y + rowHeight), points)
    }
}
