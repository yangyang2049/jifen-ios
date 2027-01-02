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
    static func remaining(in defaults: UserDefaults? = nil) -> Int {
        let store = defaults ?? Self.defaults
        if store.object(forKey: "remaining") != nil { return min(3, max(0, store.integer(forKey: "remaining"))) }
        return 3
    }
    static var hasUsedTracking: Bool { defaults.bool(forKey: "used") }
    static func lastSize(in defaults: UserDefaults? = nil) -> Int {
        let store = defaults ?? Self.defaults
        let size = store.integer(forKey: "size")
        return [4, 6, 9].contains(size) ? size : 9
    }
    /// 按真实会员状态与剩余试次校验逐杆球数（仅校验，不扣减次数）。
    static func validatedSize(
        requested: Int?,
        allowsShotTracking: Bool,
        isVIP: Bool,
        remaining: Int
    ) -> Int? {
        guard allowsShotTracking else { return nil }
        let size = requested.flatMap { [4, 6, 9].contains($0) ? $0 : nil }
        if size != nil, !isVIP, remaining <= 0 { return nil }
        return size
    }
    /// 按真实权益修正配置中的 `shotBallCount`，保留指定球、叠分等其余规则不变。
    static func reconciled(
        _ config: NineBallChaseConfig,
        allowsShotTracking: Bool,
        isVIP: Bool,
        remaining: Int
    ) -> NineBallChaseConfig {
        var next = config
        next.shotBallCount = validatedSize(
            requested: config.shotBallCount,
            allowsShotTracking: allowsShotTracking,
            isVIP: isVIP,
            remaining: remaining
        )
        return next
    }
    @MainActor static func initial(
        preset: Int?,
        isVIP: Bool? = nil,
        in defaults: UserDefaults? = nil
    ) -> Int? {
        let vip = isVIP ?? SessionStore.shared.isVIP
        let store = defaults ?? Self.defaults
        let left = remaining(in: store)
        if !vip && left == 0 { return nil }
        if let preset {
            return validatedSize(requested: preset, allowsShotTracking: true, isVIP: vip, remaining: left)
        }
        return store.bool(forKey: "enabled") ? lastSize(in: store) : nil
    }
    /// 校验并返回归一化后的逐杆球数，不扣减免费次数；用于握手/开局前预检。
    @MainActor static func resolve(
        requested: Int?,
        isVIP: Bool? = nil,
        in defaults: UserDefaults? = nil
    ) -> Int? {
        let vip = isVIP ?? SessionStore.shared.isVIP
        return validatedSize(
            requested: requested,
            allowsShotTracking: true,
            isVIP: vip,
            remaining: remaining(in: defaults)
        )
    }
    /// 真正开局时再落盘记忆并扣减免费次数，避免手表握手失败/取消时提前消耗额度。
    @MainActor @discardableResult static func commit(
        requested: Int?,
        isVIP: Bool? = nil,
        in defaults: UserDefaults? = nil
    ) -> Int? {
        let vip = isVIP ?? SessionStore.shared.isVIP
        let store = defaults ?? Self.defaults
        let size = requested.flatMap { [4, 6, 9].contains($0) ? $0 : nil }
        if let size {
            if !vip {
                let left = remaining(in: store)
                if left == 0 {
                    store.set(false, forKey: "enabled")
                    return nil
                }
                store.set(left - 1, forKey: "remaining")
            }
            store.set(true, forKey: "enabled")
            store.set(size, forKey: "size")
            store.set(true, forKey: "used")
        } else {
            store.set(false, forKey: "enabled")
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
            Text(nineBallText("nine_ball_break_rule", "Break order")).setupFieldLabel()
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
    var maxDialogHeight: CGFloat = SetupTokens.maxHeight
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
    @State private var showFolkRewards = false
    @State private var showFolkEnd = false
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
    @FocusState private var focusedInput: String?
    @State private var focusedNameFieldID: String?

    private var activeSetupFieldID: String? { focusedInput ?? focusedNameFieldID }

    private var supportsWatchProject: Bool { true }

    private var canStartOnWatch: Bool {
        groupSelection == nil
            // Classic (ruleVersion 1) has no Watch mirror; keep it on the phone.
            && !family.isClassic
            // 逐杆模式与指定球得分无手表面板，且指定球规则按设计仅本机计分。
            && (family != .folk || SportsSetupWatchSessionLauncher.nineBallSupportsWatchLink(folk))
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
    private var folkRulesValid: Bool {
        guard isFolk, !choosesBreakerInSetup,
              let rules = folk.folkRules?.normalized, rules.enabled else { return true }
        return !rules.rewardNumbers(size: NineBallShotRules.normalizedSize(folk.shotBallCount)).isEmpty
    }
    private var inputsValid: Bool {
        pointInputsValid && folkRulesValid
            && (family != .tournament || !customRacksActive || Int(customRacksText).map { (1...99).contains($0) } ?? false)
    }
    private func draftKey(_ field: NineBallPointField) -> String { family.rawValue + field.rawValue }
    var body: some View {
        AdaptiveSetupDialogLayout(maxHeight: maxDialogHeight) {
            ZStack {
                SetupDialogHeaderTitle(
                    gameType: .nineBall,
                    title: nineBallText("nine_ball_rules_title", "Chase"),
                    horizontalPadding: SetupTokens.titleInset
                )
                HStack {
                    Spacer()
                    Button { focusedInput = nil; showRules = true } label: {
                        Image(systemName: "questionmark.circle").foregroundStyle(Theme.textSecondary)
                            .frame(width: SetupDialogFieldMetrics.numberSize, height: SetupDialogFieldMetrics.numberSize)
                    }.buttonStyle(.plain).accessibilityLabel(nineBallText("nine_ball_rules_help", "Format guide"))
                        .accessibilityIdentifier("nine_ball_setup_help")
                }.padding(.horizontal, Theme.sm)
            }.frame(height: SetupDialogHeaderMetrics.height)
        } content: { maxContentHeight in
            ScrollViewReader { scrollProxy in
            SetupDialogForm(maxHeight: maxContentHeight) {
                VStack(spacing: SetupTokens.largeInset) {
                    groupSelection?.projectRow
                    HStack(spacing: 0) {
                        ForEach(visibleFamilies) { option in
                            Button {
                                counts[family] = playerCount
                                family = option
                                playerCount = counts[option] ?? playerCount
                            } label: {
                                Text(option.title)
                                    .font(SetupTokens.detailEmphasis)
                                    .foregroundStyle(family == option ? Theme.textOnPrimary : Theme.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(SetupTokens.compactFit)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: SetupTokens.compactControl)
                                    .background(family == option ? Theme.primary : Theme.transparent, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(family == option ? .isSelected : [])
                        }
                    }
                    .padding(SetupTokens.mini)
                    .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("nine_ball_family")
                    if family.isClassic {
                        Text(nineBallText("nine_ball_classic_setup_note", "Scorer gains; opponent’s score stays unchanged"))
                            .font(SetupTokens.detail).foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .accessibilityIdentifier("nine_ball_classic_note")
                    }
                    if family.allowsThreeOrFourPlayers {
                        HStack(spacing: Theme.sm) {
                            ForEach(2...4, id: \.self) { n in
                                let selected = playerCount == n
                                Button { playerCount = n } label: {
                                    Text(String.localizedStringWithFormat(NSLocalizedString("players_count_format", value: "%d players", comment: ""), n))
                                        .setupChoiceText(selected: selected)
                                        .lineLimit(2)
                                        .padding(.horizontal, Theme.sm)
                                        .frame(maxWidth: .infinity, minHeight: SetupDialogFieldMetrics.numberSize)
                                        .background(selected ? Theme.primary : Theme.dialogControlBackground,
                                                    in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .accessibilityIdentifier("nine_ball_player_count_\(n)")
                            }
                        }
                    }
                    VStack(spacing: Theme.sm) {
                        ForEach(0..<count, id: \.self) { index in
                            if let groupSelection {
                                GroupSetupSeatField(selection: groupSelection, indices: Array(0..<count), index: index, label: String(index + 1))
                            } else {
                                InlineCommonNameTextField(placeholder: playerLabel(index), text: nameBinding(index),
                                    onChevronTap: { focusedInput = nil; activeNameIndex = index }, leadingLabel: String(index + 1),
                                    onFocusChange: { focused in
                                        let id = "nine_ball_player_name_\(index)"
                                        if focused { focusedNameFieldID = id }
                                        else if focusedNameFieldID == id { focusedNameFieldID = nil }
                                    })
                                .id("nine_ball_player_name_\(index)")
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
                            Text(nineBallText("nine_ball_break_rule", "Break order"))
                                .setupFieldLabel()
                            Spacer()
                            Picker("", selection: $tournament.breakRule) {
                                Text(nineBallText("nine_ball_winner_breaks", "Winner breaks")).tag(NineBallBreakRule.winner)
                                Text(nineBallText("nine_ball_alternate_breaks", "Alternate breaks")).tag(NineBallBreakRule.alternate)
                            }.pickerStyle(.menu).tint(Theme.accentForeground)
                        }
                    }
                    VStack(spacing: 0) {
                        if !allowsShotTracking {
                            Divider()
                        }
                        HStack(spacing: Theme.spacing) {
                            Text(isFolk
                                 ? nineBallText("nine_ball_points_break", "Points & break")
                                 : nineBallText("nine_ball_chase_points", "Event points"))
                                .setupFieldLabel()
                            Spacer(minLength: 4)
                            if modified {
                                Button(family == .tournament ? nineBallText("nine_ball_restore_points", "Reset points")
                                       : nineBallText("nine_ball_restore_preset", "Restore preset"), action: restore)
                                    .font(SetupTokens.smallNote).foregroundStyle(Theme.accentForeground)
                                    .accessibilityIdentifier("nine_ball_restore_preset")
                            }
                            Button { focusedInput = nil; expanded.toggle() } label: {
                                HStack(spacing: SetupTokens.small) {
                                    Text(expanded ? nineBallText("nine_ball_collapse", "Collapse") : nineBallText("nine_ball_adjust", "Adjust"))
                                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(SetupTokens.micro)
                                }.font(SetupTokens.smallNote).foregroundStyle(Theme.textSecondary).frame(minHeight: SetupDialogFieldMetrics.numberSize)
                            }.buttonStyle(.plain).accessibilityIdentifier("nine_ball_adjust")
                                .accessibilityValue(expanded ? "expanded" : "collapsed")
                        }
                        if expanded {
                            adjustments.padding(.top, SetupTokens.tight)
                        } else {
                            Text(pointSummary)
                                .font(SetupTokens.detail)
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(SetupTokens.labelFit)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.top, Theme.sm)
                                .padding(.bottom, isFolk ? SetupTokens.tight : SetupTokens.controlInset)
                                .accessibilityIdentifier("nine_ball_point_summary")
                        }
                    }
                    if isFolk {
                        folkBreakSettings
                        if allowsShotTracking {
                            VStack(spacing: 0) {
                                folkRewardCard
                                folkEndCard
                            }
                        }
                    }
                }
                .disabled(isSendingSetupToWatch)
                .padding(.horizontal, SetupTokens.blockGap)
            }
            .task(id: NineBallFieldScrollTarget(fieldID: activeSetupFieldID, viewportHeight: maxContentHeight)) {
                guard let fieldID = activeSetupFieldID else { return }
                // Re-run after keyboard resizing as well as initial focus.
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard activeSetupFieldID == fieldID else { return }
                withAnimation(.easeOut(duration: 0.2)) { scrollProxy.scrollTo(fieldID, anchor: .center) }
            }
            }
        } actions: {
            VStack(spacing: Theme.sm) {
                // 分值 / 局数被清空或越界时「开始」会置灰（保留未完成的输入，不静默纠正）：
                // 把原因写在按钮上方，避免出现点不动的灰键。复用既有键，不新增 47 语种文案。
                if !inputsValid {
                    Text(NSLocalizedString("score_custom_adjust_invalid_value", comment: "Invalid value hint"))
                        .font(SetupTokens.caption).foregroundStyle(Theme.destructiveText)
                }
                if let message = groupSelection?.error
                    ?? (error.isEmpty ? nil : error)
                    ?? (setupSendErrorText.isEmpty ? nil : setupSendErrorText) {
                    Text(message).font(SetupTokens.caption).foregroundStyle(Theme.destructiveText)
                }
                HStack(spacing: Theme.spacing) {
                    Button { requestCancel() } label: {
                        Text(NSLocalizedString("cancel", comment: "")).font(SetupDialogActionMetrics.cancelFont).foregroundStyle(Theme.textPrimary)
                            .frame(width: SetupTokens.cancelWidth, height: SetupDialogActionMetrics.height).background(Theme.dialogControlBackground).clipShape(Capsule())
                    }.disabled(groupSelection?.busy == true)
                    if canStartOnWatch {
                        // 与 SportsSetupDialogView 一致的 ⌚ 分体按钮：握手等待期间停用并显示进度。
                        HStack(spacing: 0) {
                            startButton.clipShape(UnevenRoundedRectangle(
                                topLeadingRadius: Theme.xl, bottomLeadingRadius: Theme.xl, bottomTrailingRadius: 0, topTrailingRadius: 0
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
                                        ProgressView().tint(Theme.textOnPrimary)
                                    } else {
                                        Image(systemName: "applewatch").font(SetupTokens.largeTitle)
                                    }
                                }
                                .frame(width: SetupTokens.toolWidth, height: SetupDialogActionMetrics.height)
                                .foregroundStyle(canStart ? Theme.textOnPrimary : Theme.textSecondary)
                                .background(canStart ? SetupTokens.startFill : Theme.dialogControlBackground)
                            }
                            .buttonStyle(.plain)
                            .disabled(!canStart || isSendingSetupToWatch)
                            .accessibilityIdentifier("sports_setup_watch_start")
                            .accessibilityLabel(NSLocalizedString("linked_score_start_on_watch", value: "在手表开始", comment: "Start scoreboard on watch"))
                            .clipShape(UnevenRoundedRectangle(
                                topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: Theme.xl, topTrailingRadius: Theme.xl
                            ))
                            .linkedScoreWatchStartGuide(isEligible: canStartOnWatch, dismissWhen: isSendingSetupToWatch || showWatchOpeningBreaker)
                        }
                        .frame(maxWidth: .infinity)
                        .clipShape(Capsule())
                    } else {
                        startButton.clipShape(Capsule())
                    }
                }.font(SetupDialogActionMetrics.cancelFont)
            }
            .buttonStyle(.plain).padding(.horizontal, SetupTokens.blockGap).padding(.vertical, Theme.padding)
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
                                 classic: groupSelection == nil ? classic : nil,
                                 setupFamily: family, isGroupSetup: groupSelection != nil)
            }
        }
        .sheet(isPresented: $showFolkRewards) {
            NineBallFolkRewardDialog(
                rules: folk.folkRules?.normalized ?? .disabledDefault,
                numbers: folkRewardNumbersForSetup(),
                playerCount: count,
                shotTrackingEnabled: folk.shotBallCount != nil,
                onSave: { rules in
                    folk.folkRules = rules.normalized
                    showFolkRewards = false
                },
                onCancel: { showFolkRewards = false }
            )
        }
        .sheet(isPresented: $showFolkEnd) {
            NineBallFolkEndDialog(
                rules: folk.folkRules?.normalized ?? .disabledDefault,
                onSave: { rules in
                    var next = (folk.folkRules ?? .disabledDefault).normalized
                    next.rackLimit = rules.rackLimit
                    next.target = rules.target
                    next.timeLimitMinutes = rules.timeLimitMinutes
                    next.timeFinishCurrentRack = rules.timeFinishCurrentRack
                    folk.folkRules = next.normalized
                    showFolkEnd = false
                },
                onCancel: { showFolkEnd = false }
            )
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
            let remaining = NineBallShotAccess.remaining()
            shotTrialRemaining = remaining
            let personalFolkAllowed = groupSelection == nil && !isRoomSetup
            if vip && showShotTrialUpgrade {
                if personalFolkAllowed {
                    folk.shotBallCount = lastShotSize
                }
            } else {
                folk = NineBallShotAccess.reconciled(
                    folk,
                    allowsShotTracking: personalFolkAllowed,
                    isVIP: vip,
                    remaining: remaining
                )
            }
            if classic.shotBallCount != nil { classic.shotBallCount = nil }
            if tournament.shotBallCount != nil { tournament.shotBallCount = nil }
        }
        .onChange(of: showShotTrialUpgrade) { _, presented in
            if !presented { syncShotTrackingAccess() }
        }
        .onAppear(perform: syncShotTrackingAccess)
        .onChange(of: family) { _, _ in syncShotTrackingAccess() }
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
            Text(NSLocalizedString("start_game", comment: "")).font(SetupDialogActionMetrics.confirmFont).foregroundStyle(Theme.textOnPrimary)
                .frame(maxWidth: .infinity).frame(height: SetupDialogActionMetrics.height).background(Theme.primary)
        }
        .disabled(!canStart || isSendingSetupToWatch)
        .opacity(canStart && !isSendingSetupToWatch ? 1 : SetupTokens.disabled)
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
            value.font = SetupTokens.detailStrong
            summary.append(value)
        }
        return summary
    }

    @ViewBuilder
    private var openingBreakerRow: some View {
        if choosesBreakerInSetup {
            HStack {
                Text(nineBallText("nine_ball_first_breaker", "First break")).setupFieldLabel()
                Spacer()
                Picker("", selection: breaker) {
                    ForEach(0..<count, id: \.self) { Text(resolvedName($0)).tag($0) }
                }.pickerStyle(.menu).tint(Theme.accentForeground)
            }
        }
    }

    private var folkBreakSettings: some View {
        VStack(spacing: SetupTokens.controlInset) {
            Divider()
                .padding(.top, Theme.spacing)
                .padding(.bottom, SetupTokens.tight)
            openingBreakerRow
            NineBallFolkBreakPicker(selection: $folk.effectiveFolkBreakRule)
            Toggle(nineBallText("nine_ball_handoff_enabled", "Allow handoff"), isOn: $folk.handoffEnabled)
                .setupFieldLabel()
                .tint(Theme.primary)
                .trailingSwitchClearance()
            if folk.handoffEnabled && groupSelection == nil {
                HStack(spacing: SetupTokens.small) {
                    RoundedRectangle(cornerRadius: SetupTokens.lineRadius)
                        .fill(Theme.divider)
                        .frame(width: SetupTokens.indicatorWidth, height: SetupTokens.indicatorHeight)
                        .padding(.leading, Theme.spacing)
                    Text(nineBallText("nine_ball_handoff_double_enabled", "让杆翻倍"))
                        .setupFieldLabel()
                    SystemHelpButton(
                        title: nineBallText("nine_ball_handoff_double_help_title", "Double handoff"),
                        message: handoffDoubleHelp,
                        iconFontSize: SetupDialogFieldMetrics.labelSize,
                        accessibilityIdentifier: "nine_ball_handoff_double_help",
                        onOpen: { focusedInput = nil }
                    )
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { folk.handoffDoubleEnabled ?? false },
                        set: { folk.handoffDoubleEnabled = $0 }
                    ))
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityIdentifier("nine_ball_handoff_double_toggle")
                }
                .trailingSwitchClearance()
            }
        }
    }

    private var adjustments: some View {
        VStack(spacing: SetupTokens.controlInset) {
            if isFolk {
                HStack {
                    Text(nineBallText("nine_ball_point_scheme", "Point scheme")).setupFieldLabel()
                    Spacer()
                    Picker("", selection: Binding(get: { folk.pointScheme }, set: { scheme in
                        numericRevision += 1; focusedInput = nil
                        let base = NineBallChaseConfig.preset(scheme)
                        folk.pointScheme = scheme; folk.bigGold = base.bigGold; folk.smallGold = base.smallGold
                        folk.goldenNine = base.goldenNine; folk.normalWin = base.normalWin; folk.foul = base.foul
                        pointDrafts = pointDrafts.filter { !$0.key.hasPrefix("folk") }
                    })) { ForEach(NineBallPointScheme.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).frame(maxWidth: SetupTokens.pickerWidth)
                }
            }
            ForEach(fields) { field in
                pointRow(field)
                if field == .smallGold && isFolk && count > 2 {
                    Toggle(nineBallText("nine_ball_small_gold_all_pay", "Small gold: all opponents pay"), isOn: $folk.smallGoldAllPay)
                        .setupFieldLabel()
                        .trailingSwitchClearance()
                        .accessibilityIdentifier("nine_ball_small_gold_all_pay_toggle")
                }
            }
            if family != .tournament {
                NineBallPenaltySettingRow {
                    focusedInput = nil
                    showPenaltySettings = true
                }
            }
        }.tint(Theme.primary)
    }

    private var tournamentRacksBlock: some View {
        VStack(alignment: .center, spacing: Theme.sm) {
            HStack(spacing: SetupTokens.small) {
                Text(nineBallText("nine_ball_total_racks", "Total racks")).setupFieldLabel()
                // 与五人制足球「半场时长」的问号一致：点开是锚在问号旁的气泡，而不是居中弹窗。
                SystemHelpButton(
                    title: nineBallText("nine_ball_total_racks", "Total racks"),
                    message: nineBallText("nine_ball_racks_hint", "Total racks, not a race to wins. Ties go to extra racks."),
                    iconFontSize: SetupDialogFieldMetrics.labelSize,
                    accessibilityIdentifier: "nine_ball_racks_help"
                )
            }
            .frame(maxWidth: .infinity)
            SetupNumberChoicesLayout(layoutDirection: .leftToRight) {
                ForEach([1, 5, 10, 20], id: \.self) { n in
                    let selected = !customRacksActive && tournament.totalRacks == n
                    Button { focusedInput = nil; customRacksActive = false; customRacksText = ""; tournament.totalRacks = n } label: {
                        Text(String(n))
                            .setupChoiceText(selected: selected)
                            .frame(width: SetupDialogFieldMetrics.numberSize, height: SetupDialogFieldMetrics.numberSize)
                            .background(selected ? Theme.primary : Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("nine_ball_racks_\(n)")
                }
                TextField(NSLocalizedString("custom", comment: ""), text: Binding(get: { customRacksText }, set: { text in
                    guard focusedInput == "racks" else { return }
                    customRacksText = String(text.filter(\.isNumber).prefix(2))
                    if let value = Int(customRacksText), (1...99).contains(value) { tournament.totalRacks = value }
                })).keyboardType(.numberPad).multilineTextAlignment(.center)
                    .font(SetupTokens.label).foregroundStyle(Theme.textPrimary)
                    .focused($focusedInput, equals: "racks").frame(width: SetupTokens.numberInput, height: SetupDialogFieldMetrics.numberSize)
                    .background(Theme.dialogControlBackground).clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(!customRacksActive ? Theme.transparent : Theme.primary, lineWidth: SetupTokens.border))
                    .accessibilityIdentifier("nine_ball_custom_racks").id("racks")
            }.frame(maxWidth: .infinity)
        }
    }

    private var shotSettingCard: some View {
        let vip = SessionStore.shared.isVIP
        let remaining = shotTrialRemaining
        let enabled = folk.shotBallCount != nil
        return VStack(alignment: .leading, spacing: SetupTokens.small) {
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
                NineBallWrappingLayout(spacing: SetupTokens.small) {
                    Text(nineBallText("nine_ball_shot_mode", "Shot tracking"))
                        .setupFieldLabel()
                    SetupMembershipBadge()
                    if !vip {
                        Text(SnookerTitleQuota.text(remaining: remaining))
                            .font(SetupTokens.detail)
                            .foregroundStyle(SnookerTitleQuota.color(remaining: remaining))
                    }
                }
            }
            .tint(Theme.primary)
            .trailingSwitchClearance()
            .frame(minHeight: SetupDialogFieldMetrics.choiceHeight)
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
                                .setupChoiceText(selected: selected, idle: Theme.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: SetupTokens.smallControl)
                                .background(selected ? Theme.primary : Theme.transparent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("nine_ball_shot_size_\(option)")
                    }
                }
                .padding(SetupTokens.mini)
                .background(Theme.dialogSurfaceBackground, in: Capsule())
                if !vip && remaining == 1 {
                    Text(nineBallText("nshot_trial_final_start", "This match will use your last free trial."))
                        .font(SetupTokens.caption).foregroundStyle(Theme.textSecondary)
                }
            } else if !vip && remaining == 0 {
                Text(nineBallText("nine_shot_log_trial_message", "Get VIP to keep logging shots. Scorekeeping is still free."))
                    .font(SetupTokens.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.top, SetupDialogHeaderMetrics.iconTitleSpacing).padding(.bottom, SetupTokens.controlInset)
        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: Theme.panelCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nine_ball_shot_setting")
    }

    private func folkRewardNumbersForSetup() -> [Int] {
        if let size = NineBallShotRules.normalizedSize(folk.shotBallCount) {
            return NineBallShotRules.numbers(size: size)
        }
        return Array(1...9)
    }

    private var folkRewardCard: some View {
        let rules = folk.folkRules?.normalized ?? .disabledDefault
        let detail = folkRewardNumbersForSetup()
            .filter { rules.point(for: $0) > 0 }
            .map { "\($0) +\(rules.point(for: $0))" }
            .joined(separator: " · ")
        let value: String
        if rules.enabled {
            value = detail.isEmpty
                ? NSLocalizedString("nine_ball_folk_none", value: "未选择奖励球", comment: "")
                : detail
        } else {
            value = NSLocalizedString("nine_ball_folk_off", value: "已关闭", comment: "")
        }
        return Button {
            focusedInput = nil
            showFolkRewards = true
        } label: {
            HStack(spacing: Theme.sm) {
                Text(NSLocalizedString("nine_ball_folk_rewards", value: "指定球得分", comment: ""))
                    .setupFieldLabel()
                Spacer(minLength: 8)
                Text(value)
                    .font(SetupTokens.detail).foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).minimumScaleFactor(SetupTokens.compactFit)
                Image(systemName: "chevron.right").font(SetupTokens.chevron)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(minHeight: SetupTokens.participantIndex)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nine_ball_folk_reward_setting")
    }

    /// 结束条件摘要：目标净分 / 总盘数，均未设置时为「不限」。
    static func folkLimitSummary(_ rules: NineBallFolkRules) -> String {
        var parts: [String] = []
        if rules.target > 0 {
            parts.append(String(format: NSLocalizedString("nine_ball_folk_target_format", value: "目标 %d 分", comment: ""), rules.target))
        }
        if rules.rackLimit > 0 {
            parts.append(String(format: NSLocalizedString("nine_ball_folk_racks_format", value: "%d 局", comment: ""), rules.rackLimit))
        }
        if rules.timeLimitMinutes > 0 {
            parts.append(String(format: NSLocalizedString("nine_ball_folk_time_format", value: "%d 分钟", comment: ""), rules.timeLimitMinutes))
        }
        return parts.isEmpty
            ? NSLocalizedString("nine_ball_folk_limit_none", value: "不限", comment: "")
            : parts.joined(separator: " · ")
    }

    private var folkEndCard: some View {
        let rules = folk.folkRules?.normalized ?? .disabledDefault
        return Button {
            focusedInput = nil
            showFolkEnd = true
        } label: {
            HStack(spacing: Theme.sm) {
                Text(NSLocalizedString("nine_ball_folk_end", value: "结束条件", comment: ""))
                    .setupFieldLabel()
                Spacer(minLength: 8)
                Text(Self.folkLimitSummary(rules))
                    .font(SetupTokens.detail).foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).minimumScaleFactor(SetupTokens.compactFit)
                Image(systemName: "chevron.right").font(SetupTokens.chevron)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(minHeight: SetupTokens.participantIndex)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nine_ball_folk_end_setting")
    }

    private func sampleOwnerDot(_ number: Int) -> some View {
        Circle().fill(number <= 2 ? SetupTokens.ballRed : SetupTokens.ballBlue).frame(width: SetupTokens.teamDot, height: SetupTokens.teamDot)
    }

    private var shotExample: some View {
        let balls = NineBallShotRules.numbers(size: folk.shotBallCount ?? 9)
        let selected = balls.contains(sampleBall) ? sampleBall : 9
        // The opener pots 1 and 2, then misses on shot 3.
        let index = balls.firstIndex(of: selected) ?? 0
        let shot = index < 2 ? index + 1 : index + 2
        let owner = resolvedName(selected <= 2 ? 0 : 1)
        return VStack(alignment: .leading, spacing: SetupTokens.small) {
            Text(nineBallText("nshot_trial_hint", "Tap a ball to see who pocketed it and on which shot."))
                .font(SetupTokens.caption).foregroundStyle(Theme.textSecondary)
            GeometryReader { proxy in
                let diameter = min(25, max(14, floor(proxy.size.width / CGFloat(balls.count)) - 3))
                HStack(spacing: 0) {
                    ForEach(balls, id: \.self) { ball in
                        Button { sampleBall = ball } label: {
                            VStack(spacing: Theme.xs) {
                                ThreePoolNumberBall(value: ball, diameter: diameter, prefix: "nine_sample_ball")
                                    .allowsHitTesting(false)
                                    .overlay(Circle().stroke(ball == 9 ? SetupTokens.nineOutline : Theme.transparent, lineWidth: SetupTokens.outline))
                                sampleOwnerDot(ball)
                            }
                            .frame(maxWidth: .infinity, minHeight: SetupTokens.tallField)
                            .background(ball == selected ? SetupTokens.ballFill : Theme.transparent,
                                        in: RoundedRectangle(cornerRadius: SetupTokens.stepRadius))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(format: nineBallText("trio_numbered_ball", "Ball %1$d"), ball))
                        .accessibilityValue(resolvedName(ball <= 2 ? 0 : 1))
                        .accessibilityAddTraits(selected == ball ? .isSelected : [])
                        .accessibilityIdentifier("nine_sample_\(ball)")
                    }
                }
            }.frame(height: SetupTokens.tallField)
            HStack(spacing: SetupTokens.compact) {
                sampleOwnerDot(selected)
                Text(owner).lineLimit(1)
                Text(String(format: nineBallText("nshot_trial_event", "· Shot %1$d · Ball %2$d pocketed"), shot, selected))
                    .layoutPriority(1).lineLimit(2).minimumScaleFactor(SetupTokens.labelFit)
                Spacer(minLength: 0)
                Text(nineBallText("nshot_sample", "Example")).font(SetupTokens.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(SetupTokens.detail).foregroundStyle(Theme.textPrimary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("nine_sample_event")
        }
    }

    private func pointRow(_ field: NineBallPointField) -> some View {
        let revision = numericRevision
        return HStack(spacing: Theme.spacing) {
            Text(field.title)
                .setupFieldLabel()
                .fixedSize(horizontal: false, vertical: true)
            if field == .thirdFoul {
                SystemHelpButton(
                    title: field.title,
                    message: nineBallText("nine_ball_third_hint", "Ends the rack without extra foul or win points."),
                    iconFontSize: SetupDialogFieldMetrics.labelSize,
                    accessibilityIdentifier: "nine_ball_third_help",
                    onOpen: { focusedInput = nil }
                )
            }
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                Button { step(field, -1) } label: { Image(systemName: "minus").frame(width: SetupTokens.stepperWidth, height: SetupDialogFieldMetrics.choiceHeight).foregroundStyle(Theme.textSecondary) }
                    .disabled(config[keyPath: field.keyPath] <= 1).accessibilityLabel("− \(field.title)")
                Divider().frame(height: SetupTokens.compactBadge)
                TextField("", text: Binding(get: { pointDrafts[draftKey(field)] ?? String(config[keyPath: field.keyPath]) }, set: { value in
                    guard numericRevision == revision, focusedInput == draftKey(field) else { return }
                    let raw = String(value.filter(\.isNumber).prefix(2)); pointDrafts[draftKey(field)] = raw
                    if let n = Int(raw), (1...99).contains(n) { configBinding.wrappedValue[keyPath: field.keyPath] = n }
                })).keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit().frame(width: SetupTokens.scoreStepWidth, height: SetupDialogFieldMetrics.choiceHeight)
                    .foregroundStyle(Theme.textPrimary)
                    .focused($focusedInput, equals: draftKey(field)).accessibilityLabel(field.title)
                    .accessibilityIdentifier("nine_ball_points_\(field.rawValue)")
                Divider().frame(height: SetupTokens.compactBadge)
                Button { step(field, 1) } label: { Image(systemName: "plus").frame(width: SetupTokens.stepperWidth, height: SetupDialogFieldMetrics.choiceHeight).foregroundStyle(Theme.textSecondary) }
                    .disabled(config[keyPath: field.keyPath] >= 99).accessibilityLabel("+ \(field.title)")
            }.font(SetupTokens.row).background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous)).fixedSize()
        }.frame(minHeight: SetupDialogFieldMetrics.numberSize).buttonStyle(.plain).id(draftKey(field))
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
    private func syncShotTrackingAccess() {
        let remaining = NineBallShotAccess.remaining()
        shotTrialRemaining = remaining
        folk = NineBallShotAccess.reconciled(
            folk,
            allowsShotTracking: groupSelection == nil && !isRoomSetup,
            isVIP: SessionStore.shared.isVIP,
            remaining: remaining
        )
        if classic.shotBallCount != nil { classic.shotBallCount = nil }
        if tournament.shotBallCount != nil { tournament.shotBallCount = nil }
        if folk.shotBallCount == nil,
           error == nineBallText("nine_shot_log_trial_message", "开通会员可继续使用逐杆记录。只记分仍可免费开赛。") {
            error = ""
        }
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
        syncShotTrackingAccess()
    }

    private var handoffDoubleHelp: String {
        let base = max(1, folk.normalWin)
        let rule = NSLocalizedString(
            count == 2 ? "nine_ball_handoff_double_help_two" : "nine_ball_handoff_double_help_multi",
            comment: ""
        )
        let example = String.localizedStringWithFormat(
            NSLocalizedString("nine_ball_handoff_double_help_example", comment: ""), base, base * 2
        )
        return rule + "\n\n" + example
    }

    private func restore(_ setup: SportsSetupResult, includeNames: Bool) {
        guard case let .nineBall(names, setupConfig) = setup.billiardsConfiguration(for: .nineBall) else { return }
        var config = setupConfig
        family = NineBallSetupFamily.family(forRuleVersion: setup.nineBallRuleVersion, ruleFamily: config.ruleFamily)
        if family == .tournament { config.penaltyRules = nil }
        else if config.penaltyRules == nil { config.penaltyRules = .default }
        let remaining = NineBallShotAccess.remaining()
        shotTrialRemaining = remaining
        config = NineBallShotAccess.reconciled(
            config,
            allowsShotTracking: allowsShotTracking,
            isVIP: SessionStore.shared.isVIP,
            remaining: remaining
        )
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
            guard let started = NineBallShotAccess.resolve(requested: folk.shotBallCount) else {
                error = nineBallText("nine_shot_log_trial_message", "开通会员可继续使用逐杆记录。只记分仍可免费开赛。")
                showShotTrialUpgrade = true
                shotTrialRemaining = NineBallShotAccess.remaining()
                return
            }
            shotSize = started
        }
        let selectedFolkRules: NineBallFolkRules? = isFolk && !choosesBreakerInSetup
            ? (config.folkRules ?? .disabledDefault).normalized
            : nil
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
            nineBallFolkRules: selectedFolkRules,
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
        if allowsShotTracking {
            _ = NineBallShotAccess.commit(requested: shotSize)
            shotTrialRemaining = NineBallShotAccess.remaining()
        }
        onConfirm(result)
    }
}

struct NineBallFolkRewardDialog: View {
    let numbers: [Int]
    let playerCount: Int
    let shotTrackingEnabled: Bool
    let onSave: (NineBallFolkRules) -> Void
    let onCancel: () -> Void

    @State private var draft: NineBallFolkRules

    init(
        rules: NineBallFolkRules,
        numbers: [Int],
        playerCount: Int,
        shotTrackingEnabled: Bool,
        onSave: @escaping (NineBallFolkRules) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.numbers = numbers
        self.playerCount = playerCount
        self.shotTrackingEnabled = shotTrackingEnabled
        self.onSave = onSave
        self.onCancel = onCancel
        _draft = State(initialValue: rules.normalized)
    }

    private var selectedBalls: [Int] {
        numbers.filter { draft.point(for: $0) > 0 }
    }

    private var isValid: Bool {
        !draft.enabled || !selectedBalls.isEmpty
    }

    private func toggle(_ ball: Int) {
        draft.points[ball - 1] = draft.point(for: ball) > 0 ? 0 : 2
    }

    private func setPoint(_ ball: Int, _ value: Int) {
        draft.points[ball - 1] = min(99, max(0, value))
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Theme.sm), count: 5)

    var body: some View {
        let rewardTitle = NSLocalizedString("nine_ball_folk_rewards", value: "指定球得分", comment: "")
        let rewardNote = NSLocalizedString(
            shotTrackingEnabled ? "nine_ball_folk_shot_note" : "nine_ball_folk_quick_note",
            value: shotTrackingEnabled
                ? "仅指定球有奖励，每颗球每局只奖一次。开启后，开球打进指定球也算，关闭后开球不奖励。犯规不奖，同杆打进 9 号球奖励照算。"
                : "简易计分时点击指定球按钮计分；9 号球随胜局自动计入。",
            comment: ""
        )
        return VStack(alignment: .leading, spacing: SetupTokens.fieldInset) {
            SetupDialogSecondaryTitle(title: rewardTitle)
                .padding(.horizontal, SetupTokens.controlColumn)
                .overlay(alignment: .trailing) {
                    SystemHelpButton(
                        title: rewardTitle,
                        message: rewardNote,
                        accessibilityIdentifier: "nine_ball_folk_reward_help"
                    )
                }
            ScrollView {
                VStack(alignment: .leading, spacing: SetupTokens.fieldInset) {
                    HStack(spacing: Theme.sm) {
                        Text(NSLocalizedString("nine_ball_folk_enable", value: "开启指定球得分", comment: ""))
                            .setupFieldLabel()
                        Spacer(minLength: 8)
                        Toggle("", isOn: $draft.enabled)
                            .labelsHidden()
                            .tint(Theme.primary)
                            .fixedSize()
                            .accessibilityIdentifier("nine_ball_folk_reward_enabled")
                    }
                    .padding(.trailing, Theme.xs)
                    if draft.enabled {
                        HStack(spacing: SetupTokens.small) {
                            Text(NSLocalizedString("nine_ball_folk_choose", value: "选择奖励球，可多选", comment: ""))
                                .font(SetupTokens.detail)
                                .foregroundStyle(Theme.textSecondary)
                            Spacer(minLength: 4)
                            Button(nineBallText("nine_ball_restore_preset", "Restore preset")) {
                                draft.points = NineBallFolkRules.defaultPoints
                            }
                            .font(SetupTokens.detail)
                            .foregroundStyle(Theme.accentForeground)
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("nine_ball_folk_restore")
                        }
                        LazyVGrid(columns: columns, spacing: SetupTokens.controlInset) {
                            ForEach(numbers, id: \.self) { ball in
                                let points = draft.point(for: ball)
                                Button {
                                    toggle(ball)
                                } label: {
                                    VStack(spacing: Theme.xs) {
                                        ThreePoolNumberBall(value: ball, diameter: 34, prefix: "nine_folk_ball")
                                            .allowsHitTesting(false)
                                            .overlay {
                                                if ball == 9 {
                                                    Circle()
                                                        .strokeBorder(SetupTokens.ballStroke, lineWidth: SetupTokens.ballOutline)
                                                }
                                            }
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(points > 0 ? Theme.primary : Theme.transparent, lineWidth: SetupTokens.selectionBorder)
                                                    .padding(-SetupTokens.mini)
                                            )
                                        Text(points > 0 ? "+\(points)" : " ")
                                            .font(SetupTokens.chevron)
                                            .foregroundStyle(Theme.accentForeground)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: SetupTokens.ballHeight)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(points > 0 ? .isSelected : [])
                                .accessibilityLabel(String(format: nineBallText("trio_numbered_ball", "Ball %1$d"), ball))
                                .accessibilityValue("+\(points)")
                                .accessibilityIdentifier("nine_ball_folk_ball_\(ball)")
                            }
                        }
                        if !selectedBalls.isEmpty {
                            VStack(spacing: Theme.sm) {
                                ForEach(selectedBalls, id: \.self) { ball in
                                    HStack(spacing: Theme.sm) {
                                        Text(String(format: nineBallText("trio_numbered_ball", "Ball %1$d"), ball))
                                            .font(SetupTokens.label).foregroundStyle(Theme.textPrimary)
                                        Spacer()
                                        HStack(spacing: 0) {
                                            Button {
                                                setPoint(ball, max(1, draft.point(for: ball)) - 1)
                                            } label: {
                                                Image(systemName: "minus")
                                                    .font(SetupTokens.selectedChoice)
                                                    .frame(width: SetupTokens.compactControl, height: SetupTokens.inlineControl)
                                                    .foregroundStyle(draft.point(for: ball) > 1 ? Theme.textPrimary : SetupTokens.disabledText)
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(draft.point(for: ball) <= 1)
                                            .accessibilityLabel("−")
                                            Text("+\(draft.point(for: ball))")
                                                .font(SetupTokens.rowTitle)
                                                .monospacedDigit()
                                                .foregroundStyle(Theme.textPrimary)
                                                .frame(width: SetupTokens.participantIndex, height: SetupTokens.inlineControl)
                                                .accessibilityIdentifier("nine_ball_folk_ball_points_\(ball)")
                                            Button {
                                                setPoint(ball, draft.point(for: ball) + 1)
                                            } label: {
                                                Image(systemName: "plus")
                                                    .font(SetupTokens.selectedChoice)
                                                    .frame(width: SetupTokens.compactControl, height: SetupTokens.inlineControl)
                                                    .foregroundStyle(draft.point(for: ball) < 99 ? Theme.textPrimary : SetupTokens.disabledText)
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(draft.point(for: ball) >= 99)
                                            .accessibilityLabel("+")
                                        }
                                        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                                    }
                                    .padding(.horizontal, SetupTokens.controlInset).frame(minHeight: SetupDialogFieldMetrics.choiceHeight)
                                }
                            }
                        }
                        if playerCount > 2 {
                            Text(NSLocalizedString("nine_ball_folk_payer", value: "支付方式", comment: ""))
                                .font(SetupTokens.detail).foregroundStyle(Theme.textSecondary)
                            HStack(spacing: Theme.sm) {
                                payerButton(allPay: false, title: NSLocalizedString("nine_ball_folk_payer_prev", value: "上家付", comment: ""))
                                payerButton(allPay: true, title: NSLocalizedString("nine_ball_folk_payer_all", value: "全员付", comment: ""))
                            }
                        }
                        if shotTrackingEnabled {
                            HStack(spacing: Theme.sm) {
                                Text(NSLocalizedString("nine_ball_folk_opening", value: "开球打进指定球也奖励", comment: ""))
                                    .setupFieldLabel()
                                Spacer(minLength: 8)
                                Toggle("", isOn: $draft.opening)
                                    .labelsHidden()
                                    .tint(Theme.primary)
                                    .fixedSize()
                                    .accessibilityIdentifier("nine_ball_folk_opening")
                            }
                            .padding(.trailing, Theme.xs)
                        }
                        Text(rewardNote)
                            .font(SetupTokens.detail)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .frame(maxHeight: SetupTokens.extendedList)
            if !isValid {
                Text(NSLocalizedString("nine_ball_folk_need_ball", value: "请至少选择一颗奖励球", comment: ""))
                    .font(SetupTokens.detail).foregroundStyle(Theme.destructiveText)
            }
            GeometryReader { geo in
                HStack(spacing: Theme.spacing) {
                    Button(action: onCancel) {
                        Text(NSLocalizedString("cancel", comment: ""))
                            .font(SetupDialogActionMetrics.cancelFont).foregroundStyle(Theme.textPrimary)
                            .frame(width: (geo.size.width - SetupDialogActionMetrics.spacing) / 3, height: SetupDialogActionMetrics.height)
                            .background(Theme.dialogControlBackground, in: Capsule())
                    }.buttonStyle(.plain)
                    Button {
                        onSave(draft.normalized)
                    } label: {
                        Text(NSLocalizedString("save", comment: ""))
                            .font(SetupDialogActionMetrics.confirmFont).foregroundStyle(Theme.textOnPrimary)
                            .frame(maxWidth: .infinity, minHeight: SetupDialogActionMetrics.height)
                            .background(Theme.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isValid)
                    .opacity(isValid ? 1 : SetupTokens.disabled)
                    .accessibilityIdentifier("nine_ball_folk_reward_save")
                }
            }
            .frame(height: SetupDialogActionMetrics.height)
        }
        .padding(.horizontal, SetupTokens.blockGap).padding(.bottom, SetupTokens.largeInset)
        .background(Theme.homeDialogBackground.ignoresSafeArea())
        .compactSetupSheet(height: draft.enabled ? SetupTokens.optionsHeight : SetupTokens.collapsedOptionsHeight)
    }

    private func payerButton(allPay: Bool, title: String) -> some View {
        let selected = draft.allPay == allPay
        let shape = RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous)
        return Button {
            draft.allPay = allPay
        } label: {
            Text(title)
                .font(selected ? SetupTokens.detailSelected : SetupTokens.detail)
                .foregroundStyle(selected ? Theme.textOnPrimary : Theme.textPrimary)
                .frame(maxWidth: .infinity, minHeight: SetupDialogFieldMetrics.choiceHeight)
                .background(selected ? Theme.primary : Theme.dialogControlBackground, in: shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(allPay ? "nine_ball_folk_payer_all" : "nine_ball_folk_payer_prev")
    }
}

/// 结束条件（1:1 对齐鸿蒙 NineFolkDialog rewards=false）：
/// 不限 / 按积分 / 按局数 / 按时间四个模式可叠加，选项为圆角矩形，底部实时预览。
struct NineBallFolkEndDialog: View {
    let onSave: (NineBallFolkRules) -> Void
    let onCancel: () -> Void

    private enum Field: Hashable { case score, racks, time }

    @State private var draft: NineBallFolkRules
    @State private var scoreOn: Bool
    @State private var racksOn: Bool
    @State private var timeOn: Bool
    @State private var customScore = false
    @State private var customRacks = false
    @State private var customTime = false
    @State private var scoreText: String
    @State private var racksText: String
    @State private var timeText: String
    @FocusState private var focusedField: Field?

    private static let scorePresets = [10, 30, 50, 100]
    private static let rackPresets = [5, 10, 15, 20]
    private static let timePresets = [30, 60, 90, 120]

    init(rules: NineBallFolkRules, onSave: @escaping (NineBallFolkRules) -> Void, onCancel: @escaping () -> Void) {
        let normalized = rules.normalized
        self.onSave = onSave
        self.onCancel = onCancel
        _draft = State(initialValue: normalized)
        _scoreOn = State(initialValue: normalized.target > 0)
        _racksOn = State(initialValue: normalized.rackLimit > 0)
        _timeOn = State(initialValue: normalized.timeLimitMinutes > 0)
        _customScore = State(initialValue: normalized.target > 0 && !Self.scorePresets.contains(normalized.target))
        _customRacks = State(initialValue: normalized.rackLimit > 0 && !Self.rackPresets.contains(normalized.rackLimit))
        _customTime = State(initialValue: normalized.timeLimitMinutes > 0 && !Self.timePresets.contains(normalized.timeLimitMinutes))
        _scoreText = State(initialValue: normalized.target > 0 ? String(normalized.target) : "")
        _racksText = State(initialValue: normalized.rackLimit > 0 ? String(normalized.rackLimit) : "")
        _timeText = State(initialValue: normalized.timeLimitMinutes > 0 ? String(normalized.timeLimitMinutes) : "")
    }

    private var isNoneSelected: Bool { !scoreOn && !racksOn && !timeOn }

    private var isValid: Bool {
        (!scoreOn || draft.target > 0) &&
            (!racksOn || draft.rackLimit > 0) &&
            (!timeOn || draft.timeLimitMinutes > 0)
    }

    private var sheetHeight: CGFloat {
        let blocks = (scoreOn ? SetupTokens.ruleBlock : 0) + (racksOn ? SetupTokens.ruleBlock : 0) + (timeOn ? SetupTokens.ruleBlock * 2 : 0)
        let multiExtra: CGFloat = [scoreOn, racksOn, timeOn].filter { $0 }.count > 1 ? SetupTokens.blockGap : 0
        return min(SetupTokens.rulesLimit, SetupTokens.rulesBase + blocks + multiExtra)
    }

    private var previewText: String {
        var parts: [String] = []
        if scoreOn, draft.target > 0 {
            parts.append(String(format: NSLocalizedString("nine_ball_folk_preview_score", value: "任一人净分 ≥ %d 分", comment: ""), draft.target))
        }
        if racksOn, draft.rackLimit > 0 {
            parts.append(String(format: NSLocalizedString("nine_ball_folk_preview_racks", value: "打满 %d 局", comment: ""), draft.rackLimit))
        }
        if timeOn, draft.timeLimitMinutes > 0 {
            let key = draft.timeFinishCurrentRack ? "nine_ball_folk_preview_time_rack" : "nine_ball_folk_preview_time_now"
            let fallback = draft.timeFinishCurrentRack ? "用时满 %d 分钟（打完当前局）" : "用时满 %d 分钟（立即结束）"
            parts.append(String(format: NSLocalizedString(key, value: fallback, comment: ""), draft.timeLimitMinutes))
        }
        guard !parts.isEmpty else {
            return NSLocalizedString("nine_ball_folk_preview_none", value: "不设完赛上限，打完后手动结束比赛。", comment: "")
        }
        if parts.count == 1 {
            return String(format: NSLocalizedString("nine_ball_folk_preview_single", value: "达到 %@ 即完赛。", comment: ""), parts[0])
        }
        return String(format: NSLocalizedString("nine_ball_folk_preview_multi", value: "满足任一条件即完赛：%@。", comment: ""), parts.joined(separator: " / "))
    }

    var body: some View {
        let endTitle = NSLocalizedString("nine_ball_folk_end", value: "结束条件", comment: "")
        let endHelp = NSLocalizedString(
            "nine_ball_folk_end_help",
            value: "可单独启用或同时叠加多个条件，满足任一条件即自动完赛：\n• 不限：不设上限，打完后手动结束\n• 按积分：任一选手净分达到目标分\n• 按局数：累计打满设定局数\n• 按时间：到点后可选择打完当前局或立即结束",
            comment: ""
        )
        return VStack(spacing: Theme.spacing) {
            SetupDialogSecondaryTitle(title: endTitle)
                .padding(.horizontal, SetupTokens.controlColumn)
                .overlay(alignment: .trailing) {
                    SystemHelpButton(
                        title: endTitle,
                        message: endHelp,
                        accessibilityIdentifier: "nine_ball_folk_end_help"
                    )
                }
            ScrollView {
                VStack(spacing: Theme.spacing) {
                    HStack(spacing: SetupTokens.small) {
                        modeButton(NSLocalizedString("nine_ball_folk_mode_none", value: "不限", comment: ""), active: isNoneSelected, id: "nine_ball_folk_mode_none") {
                            clearAllLimits()
                        }
                        modeButton(NSLocalizedString("nine_ball_folk_by_score", value: "按积分", comment: ""), active: scoreOn, id: "nine_ball_folk_mode_score") {
                            toggleScore()
                        }
                        modeButton(NSLocalizedString("nine_ball_folk_by_racks", value: "按局数", comment: ""), active: racksOn, id: "nine_ball_folk_mode_racks") {
                            toggleRacks()
                        }
                        modeButton(NSLocalizedString("nine_ball_folk_by_time", value: "按时间", comment: ""), active: timeOn, id: "nine_ball_folk_mode_time") {
                            toggleTime()
                        }
                    }
                    if scoreOn { scoreLimitBlock }
                    if racksOn { racksLimitBlock }
                    if timeOn { timeLimitBlock }
                    Text(previewText)
                        .font(SetupTokens.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.spacing)
                        .padding(.vertical, SetupTokens.controlInset)
                        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                        .accessibilityIdentifier("nine_ball_folk_end_preview")
                }
            }
            GeometryReader { geo in
                HStack(spacing: Theme.spacing) {
                    Button(action: onCancel) {
                        Text(NSLocalizedString("cancel", comment: ""))
                            .font(SetupDialogActionMetrics.cancelFont).foregroundStyle(Theme.textPrimary)
                            .frame(width: (geo.size.width - SetupDialogActionMetrics.spacing) / 3, height: SetupDialogActionMetrics.height)
                            .background(Theme.dialogControlBackground, in: Capsule())
                    }.buttonStyle(.plain)
                    Button {
                        onSave(draft.normalized)
                    } label: {
                        Text(NSLocalizedString("save", comment: ""))
                            .font(SetupDialogActionMetrics.confirmFont).foregroundStyle(Theme.textOnPrimary)
                            .frame(maxWidth: .infinity, minHeight: SetupDialogActionMetrics.height)
                            .background(Theme.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isValid)
                    .opacity(isValid ? 1 : SetupTokens.disabled)
                    .accessibilityIdentifier("nine_ball_folk_end_save")
                }
            }
            .frame(height: SetupDialogActionMetrics.height)
            .padding(.bottom, SetupTokens.tight)
        }
        .padding(.horizontal, SetupTokens.blockGap).padding(.bottom, Theme.padding)
        .background(Theme.homeDialogBackground.ignoresSafeArea())
        .compactSetupSheet(height: sheetHeight)
    }

    private func clearAllLimits() {
        focusedField = nil
        scoreOn = false
        racksOn = false
        timeOn = false
        customScore = false
        customRacks = false
        customTime = false
        scoreText = ""
        racksText = ""
        timeText = ""
        draft.target = 0
        draft.rackLimit = 0
        draft.timeLimitMinutes = 0
    }

    private func toggleScore() {
        focusedField = nil
        if scoreOn {
            scoreOn = false
            customScore = false
            scoreText = ""
            draft.target = 0
        } else {
            scoreOn = true
            customScore = false
            draft.target = 30
            scoreText = "30"
        }
    }

    private func toggleRacks() {
        focusedField = nil
        if racksOn {
            racksOn = false
            customRacks = false
            racksText = ""
            draft.rackLimit = 0
        } else {
            racksOn = true
            customRacks = false
            draft.rackLimit = 10
            racksText = "10"
        }
    }

    private func toggleTime() {
        focusedField = nil
        if timeOn {
            timeOn = false
            customTime = false
            timeText = ""
            draft.timeLimitMinutes = 0
        } else {
            timeOn = true
            customTime = false
            draft.timeLimitMinutes = 60
            timeText = "60"
            draft.timeFinishCurrentRack = true
        }
    }

    private func option(_ title: String, active: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .setupChoiceText(selected: active)
                .lineLimit(1)
                .minimumScaleFactor(SetupTokens.labelFit)
                .frame(maxWidth: .infinity, minHeight: SetupDialogFieldMetrics.choiceHeight)
                .background(active ? Theme.primary : Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func caption(_ title: String) -> some View {
        Text(title)
            .settingsLabelStyle()
    }

    private func customChip(placeholder: String, text: Binding<String>, active: Bool, field: Field, id: String, label: String, onActivate: @escaping () -> Void, onChange: @escaping (String) -> Void) -> some View {
        TextField(placeholder, text: Binding(
            get: { active ? text.wrappedValue : "" },
            set: { raw in
                let digits = String(raw.filter(\.isNumber).prefix(3))
                if !active { onActivate() }
                text.wrappedValue = digits
                onChange(digits)
            }
        ))
        .keyboardType(.numberPad)
        .multilineTextAlignment(.center)
        .setupChoiceText(selected: active)
        .frame(width: SetupTokens.inlineValue, height: SetupTokens.inlineControl)
        .background(active ? Theme.primary : Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
        .focused($focusedField, equals: field)
        .simultaneousGesture(TapGesture().onEnded {
            if !active {
                onActivate()
                focusedField = field
            }
        })
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private var scoreLimitBlock: some View {
        VStack(spacing: Theme.sm) {
            caption(NSLocalizedString("nine_ball_folk_target", value: "目标积分", comment: ""))
            HStack(spacing: SetupTokens.small) {
                ForEach(Self.scorePresets, id: \.self) { value in
                    option(String(value), active: !customScore && draft.target == value, id: "nine_ball_folk_target_\(value)") {
                        focusedField = nil
                        customScore = false
                        scoreText = String(value)
                        draft.target = value
                    }
                }
                customChip(
                    placeholder: "1-999", text: $scoreText, active: customScore, field: .score,
                    id: "nine_ball_folk_target_custom",
                    label: NSLocalizedString("nine_ball_folk_target", value: "目标积分", comment: ""),
                    onActivate: {
                        customScore = true
                        scoreText = ""
                        draft.target = 0
                    },
                    onChange: { digits in
                        customScore = true
                        draft.target = min(999, max(0, Int(digits) ?? 0))
                    }
                )
            }
        }
    }

    private var racksLimitBlock: some View {
        VStack(spacing: Theme.sm) {
            caption(NSLocalizedString("nine_ball_total_racks", value: "比赛局数", comment: ""))
            HStack(spacing: SetupTokens.small) {
                ForEach(Self.rackPresets, id: \.self) { value in
                    option(String(value), active: !customRacks && draft.rackLimit == value, id: "nine_ball_folk_racks_\(value)") {
                        focusedField = nil
                        customRacks = false
                        racksText = String(value)
                        draft.rackLimit = value
                    }
                }
                customChip(
                    placeholder: "1-999", text: $racksText, active: customRacks, field: .racks,
                    id: "nine_ball_folk_racks_custom",
                    label: NSLocalizedString("nine_ball_total_racks", value: "比赛局数", comment: ""),
                    onActivate: {
                        customRacks = true
                        racksText = ""
                        draft.rackLimit = 0
                    },
                    onChange: { digits in
                        customRacks = true
                        draft.rackLimit = min(999, max(0, Int(digits) ?? 0))
                    }
                )
            }
        }
    }

    private var timeLimitBlock: some View {
        VStack(spacing: Theme.sm) {
            caption(NSLocalizedString("nine_ball_folk_time_limit", value: "比赛时长", comment: ""))
            HStack(spacing: SetupTokens.small) {
                ForEach(Self.timePresets, id: \.self) { value in
                    option(String(value), active: !customTime && draft.timeLimitMinutes == value, id: "nine_ball_folk_time_\(value)") {
                        focusedField = nil
                        customTime = false
                        timeText = String(value)
                        draft.timeLimitMinutes = value
                    }
                }
                customChip(
                    placeholder: "1-360", text: $timeText, active: customTime, field: .time,
                    id: "nine_ball_folk_time_custom",
                    label: NSLocalizedString("nine_ball_folk_time_limit", value: "比赛时长", comment: ""),
                    onActivate: {
                        customTime = true
                        timeText = ""
                        draft.timeLimitMinutes = 0
                    },
                    onChange: { digits in
                        customTime = true
                        draft.timeLimitMinutes = min(360, max(0, Int(digits) ?? 0))
                    }
                )
            }
            caption(NSLocalizedString("nine_ball_folk_time_up_mode", value: "到点处理", comment: ""))
                .padding(.top, Theme.xs)
            HStack(spacing: SetupTokens.small) {
                option(NSLocalizedString("nine_ball_folk_time_finish_rack", value: "打完当前局", comment: ""),
                       active: draft.timeFinishCurrentRack, id: "nine_ball_folk_time_finish_rack") {
                    draft.timeFinishCurrentRack = true
                }
                option(NSLocalizedString("nine_ball_folk_time_immediate", value: "立即结束", comment: ""),
                       active: !draft.timeFinishCurrentRack, id: "nine_ball_folk_time_immediate") {
                    draft.timeFinishCurrentRack = false
                }
            }
        }
    }

    private func modeButton(_ title: String, active: Bool, id: String, action: @escaping () -> Void) -> some View {
        option(title, active: active, id: id, action: action)
    }
}

struct NineBallWrappingLayout: Layout {
    var spacing: CGFloat = Theme.sm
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
