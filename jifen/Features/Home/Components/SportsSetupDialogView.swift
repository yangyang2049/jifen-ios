import LinkCore
import ScoreCore
import SwiftUI

private struct SetupFieldScrollTarget: Equatable {
    let fieldID: String?
    let viewportHeight: CGFloat
}


extension View {
    /// 「在手表开始」的首次使用引导：延迟出现、定时收起、只提示一次。
    /// 通用 Setup 弹层与投篮训练弹层共用同一份实现，避免两处逻辑各自漂移。
    ///   - isEligible: 当前是否允许手表主控（决定是否尝试弹出）。
    ///   - dismissWhen: 变为 true 时立刻收起（例如已经发起握手）。
    func linkedScoreWatchStartGuide(isEligible: Bool, dismissWhen: Bool = false) -> some View {
        modifier(
            LinkedScoreWatchStartGuideModifier(
                isEligible: isEligible,
                dismissWhen: dismissWhen
            )
        )
    }
}

private struct LinkedScoreWatchStartGuideModifier: ViewModifier {
    let isEligible: Bool
    let dismissWhen: Bool

    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .popover(
                isPresented: $isVisible,
                attachmentAnchor: .rect(.bounds),
                arrowEdge: .bottom
            ) {
                LinkedScoreWatchStartGuidePopover { hide() }
            }
            .onChange(of: dismissWhen) { _, shouldDismiss in
                if shouldDismiss { hide() }
            }
            .task(id: isEligible) { await presentIfNeeded() }
    }

    private func hide() {
        isVisible = false
        PreferencesManager.shared.linkedScoreWatchStartGuideShown = true
    }

    @MainActor
    private func presentIfNeeded() async {
        guard !isVisible else { return }
        guard isEligible, !PreferencesManager.shared.linkedScoreWatchStartGuideShown else { return }
        do {
            try await Task.sleep(for: LinkedScoreWatchStartGuidePolicy.showDelay)
        } catch {
            return
        }
        guard !Task.isCancelled,
              isEligible,
              !PreferencesManager.shared.linkedScoreWatchStartGuideShown else { return }

        PreferencesManager.shared.linkedScoreWatchStartGuideShown = true
        isVisible = true

        do {
            try await Task.sleep(for: LinkedScoreWatchStartGuidePolicy.visibleDuration)
        } catch {
            return
        }
        isVisible = false
    }
}
enum LinkedScoreWatchStartGuidePolicy {
    static let showDelay: Duration = .milliseconds(120)
    static let visibleDuration: Duration = .milliseconds(4_800)
}

struct LinkedScoreWatchStartGuidePopover: View {
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            HStack(spacing: SetupTokens.small) {
                Image(systemName: "applewatch")
                    .font(SetupTokens.selectedChoice)
                    .foregroundStyle(Theme.textPrimary)

                Text(NSLocalizedString(
                    "linked_score_shared_mode",
                    value: "Score on both devices",
                    comment: ""
                ))
                .font(SetupTokens.detailEmphasis)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)

                Spacer(minLength: 6)

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(SetupTokens.smallMark)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: SetupTokens.badge, height: SetupTokens.badge)
                        .background(Theme.dialogControlBackground)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .frame(width: SetupDialogFieldMetrics.numberSize, height: SetupDialogFieldMetrics.numberSize)
                .contentShape(Rectangle())
                .accessibilityLabel(NSLocalizedString("close", value: "关闭", comment: ""))
                .accessibilityIdentifier("linked_score_watch_start_guide_close")
            }

            Text(NSLocalizedString(
                "linked_score_shared_start_guide_message",
                value: "Tap the watch button. Once accepted, you can score on either device.",
                comment: ""
            ))
            .font(SetupTokens.caption)
            .lineSpacing(SetupTokens.mini)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.spacing)
        .frame(width: SetupTokens.detailWidth, alignment: .leading)
        .presentationCompactAdaptation(.popover)
    }}

// MARK: - SportsSetupDialogView

struct SportsSetupDialogView: View {
    @Environment(PhoneWatchLinkService.self) private var watchLinkService

    var gameType: GameType
    var defaultTeam1Name: String
    var defaultTeam2Name: String
    var initialMaxSets: Int?
    var initialPointsPerSet: Int?
    var initialTieBreakPoints: Int?
    var initialSetup: SportsSetupResult? = nil
    /// 整张 Setup 卡片的可用高度；标题、内容和操作区会分别测量。
    var showParticipants = true
    var maxDialogHeight: CGFloat = SetupTokens.maxHeight
    var onConfirm: ((SportsSetupResult) -> Void)?
    var onCancel: (() -> Void)?
    var groupSelection: GroupSetupSelection? = nil

    var memory: SetupChoices? = nil
    var isRoomSetup = false
    private var allowsThreePlayerModes: Bool {
        gameType == .eightBall && groupSelection == nil && !isRoomSetup
    }

    @State private var loadedMode: String?
    @State private var draft = SportsSetupDraft()
    @State private var isSendingSetupToWatch = false
    @State private var setupSendErrorText = ""
    @State private var focusedSetupFieldID: String?
    @State private var setupToastMessage: String?
    @State private var setupToastDismissTask: Task<Void, Never>?
    @State private var showExitWhileSendingConfirm = false
    @State private var showWatchNotForegroundAlert = false
    @State private var watchOpeningCourt: BadmintonOpeningCourt?
    @State private var groupOpeningCourt: BadmintonOpeningCourt?
    /// 网球家族双打（网球/板式/软式网球）开赛前的场地站位与首接发确认。
    @State private var tennisOpeningCourt: BadmintonOpeningCourt?
    @State private var showEightBallRulesHelp = false

    // Managers
    private let commonNamesManager = CommonNamesManager.shared

    var body: some View {
        AdaptiveSetupDialogLayout(maxHeight: maxDialogHeight) {
            setupHeader
        } content: { maxContentHeight in
            ScrollViewReader { scrollProxy in
                AdaptiveSetupDialogScrollView(maxHeight: maxContentHeight) {
                    VStack(spacing: gameType == .snooker && !draft.isSingles ? 12 : 20) {
                        groupSelection?.projectRow
                        if showParticipants {
                        if gameType == .douniu {
                            DouniuSetupSection(draft: $draft)
                        } else if allowsThreePlayerModes {
                            ThreePoolSetupSection(draft: $draft) { random in
                                showSetupToast(NSLocalizedString(random ? "pair_draw_hint" : "pair_manual", comment: ""))
                            }
                        } else {
                            SportsSetupParticipantSection(
                                gameType: gameType,
                                defaultTeam1Name: defaultTeam1Name,
                                defaultTeam2Name: defaultTeam2Name,
                                draft: $draft,
                                groupSelection: groupSelection,
                                allowsSnookerDoubles: shouldShowSinglesDoublesAtTop(),
                                allowsArcheryFormats: !isRoomSetup
                            )
                        }
                        if gameType == .billiards, groupSelection == nil {
                            Text(NSLocalizedString(
                                "rotation_free_help",
                                value: "可以自由记录分数或局数",
                                comment: "Plain billiards free scoring or racks helper"
                            ))
                            .settingsLabelStyle()
                        }
                        }

                        SportsSetupSettingsSection(
                            gameType: gameType, draft: $draft,
                            allowsRaceShotTracking: allowsThreePlayerModes,
                            allowsSnookerRedSelection: groupSelection == nil && !isRoomSetup,
                            pickleballScoringControl: groupSelection == nil ? .toggle : .choices
                        ) {
                            focusedSetupFieldID = $0
                        }
                    }
                    .disabled(isSendingSetupToWatch)
                    .padding(.horizontal, SetupTokens.blockGap)
                    .padding(.top, SetupDialogHeaderMetrics.contentTopPadding)
                    .padding(.bottom, Theme.md)
                }
                .task(id: SetupFieldScrollTarget(fieldID: focusedSetupFieldID, viewportHeight: maxContentHeight)) {
                    guard let fieldID = focusedSetupFieldID else { return }
                    // A keyboard resize can finish after the initial focus request.
                    // Restart when the viewport changes so the editor stays inside it.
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
            buildDialogActions()
        }
        .overlay(alignment: .bottom) {
            if let setupToastMessage {
                ToastView(message: setupToastMessage)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .modifier(VoiceMediaVolumeHint(
            isEnabled: draft.voiceAnnouncement && VoiceCallNoteFamily(gameType: gameType) != nil && SportsVoiceSupport.isSupported,
            sportsOnlyWhenLow: true
        ))
        .animation(.easeInOut(duration: 0.2), value: setupToastMessage)
        .onAppear {
            initializeView()
        }
        .onDisappear(perform: cancelWatchStart)
        .fullScreenCover(isPresented: Binding(
            get: { watchOpeningCourt != nil },
            set: { if !$0 { watchOpeningCourt = nil } }
        )) {
            if let court = watchOpeningCourt, let sport = watchOpeningCourtSport {
                ZStack {
                    Theme.black.ignoresSafeArea()
                    BadmintonOpeningCourtDialog(
                        sport: sport,
                        rallyScoring: gameType == .pickleball ? draft.pickleballUseRallyScoring : false,
                        nextGame: false,
                        playerNames: watchOpeningCourtNames,
                        servingTeam0: draft.servingSide == .left,
                        redTeamName: draft.team1Name.isEmpty ? defaultTeam1Name : draft.team1Name,
                        blueTeamName: draft.team2Name.isEmpty ? defaultTeam2Name : draft.team2Name,
                        court: Binding(
                            get: { watchOpeningCourt ?? court },
                            set: { watchOpeningCourt = $0 }
                        ),
                        onBack: { watchOpeningCourt = nil },
                        onConfirm: { finishWatchOpeningCourt() }
                    )
                }
                .presentationBackground(.clear)
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { groupOpeningCourt != nil },
            set: { if !$0 { groupOpeningCourt = nil } }
        )) {
            if let court = groupOpeningCourt, let sport = groupOpeningCourtSport {
                ZStack {
                    Theme.black.ignoresSafeArea()
                    BadmintonOpeningCourtDialog(
                        sport: sport,
                        rallyScoring: gameType == .pickleball ? draft.pickleballUseRallyScoring : false,
                        nextGame: false,
                        playerNames: groupOpeningCourtNames,
                        servingTeam0: draft.servingSide != .right,
                        redTeamName: groupOpeningCourtTeams.red,
                        blueTeamName: groupOpeningCourtTeams.blue,
                        court: Binding(
                            get: { groupOpeningCourt ?? court },
                            set: { groupOpeningCourt = $0 }
                        ),
                        onBack: { groupOpeningCourt = nil },
                        onConfirm: { finishGroupOpeningCourt() }
                    )
                }
                .presentationBackground(.clear)
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { tennisOpeningCourt != nil },
            set: { if !$0 { tennisOpeningCourt = nil } }
        )) {
            if let court = tennisOpeningCourt {
                ZStack {
                    Theme.black.ignoresSafeArea()
                    BadmintonOpeningCourtDialog(
                        sport: .tennisDoubles,
                        rallyScoring: false,
                        nextGame: false,
                        playerNames: watchOpeningCourtNames,
                        servingTeam0: draft.servingSide == .left,
                        redTeamName: draft.team1Name.isEmpty ? defaultTeam1Name : draft.team1Name,
                        blueTeamName: draft.team2Name.isEmpty ? defaultTeam2Name : draft.team2Name,
                        court: Binding(
                            get: { tennisOpeningCourt ?? court },
                            set: { tennisOpeningCourt = $0 }
                        ),
                        onBack: { tennisOpeningCourt = nil },
                        onConfirm: { finishTennisOpeningCourt() }
                    )
                }
                .presentationBackground(.clear)
            }
        }
        .sheet(isPresented: $showEightBallRulesHelp) {
            NavigationStack {
                EightBallRulesHelpView(
                    mode: draft.billiardsMode,
                    winnerStays: draft.billiardsRotationWinnerStays,
                    entrantBreaks: draft.billiardsRotationEntrantBreaks,
                    deductMiss: draft.threeEightDeductMiss,
                    five: draft.threeEightFive,
                    raceOnly: !allowsThreePlayerModes,
                    rabbitLengthHint: PoolRabbitSetupSection.lengthHint(for: draft.rabbitConfig),
                    runOutPoints: draft.threeEightRunOutPoints,
                    nextRunOutPoints: draft.threeEightNextRunOutPoints
                )
            }
        }
        .onChange(of: draft.isSingles) { _, newValue in
            guard shouldShowSinglesDoublesAtTop() else { return }
            if gameType != .shuttlecock { restoreMode(newValue ? "singles" : "doubles") }
            if newValue {
                draft.applyDefaultsWhenSwitchingToSingles(gameType: gameType)
            } else {
                draft.applyDefaultsWhenSwitchingToDoubles(
                    gameType: gameType,
                    configuredLeftName: defaultTeam1Name,
                    configuredRightName: defaultTeam2Name
                )
            }
        }
        .onChange(of: draft.competitionFormat) { _, format in
            if gameType == .shuttlecock { restoreMode(format.rawValue) }
        }
        .onChange(of: draft.matchCompletionMode) { _, newMode in
            if newMode == .bestOf, draft.selectedMaxSets.isMultiple(of: 2) {
                draft.selectedMaxSets = min(99, draft.selectedMaxSets + 1)
            }
            draft.customMaxSetsText = draft.frameCountPresets(for: gameType).contains(draft.selectedMaxSets) ? "" : (
                draft.selectedMaxSets > 0 ? String(draft.selectedMaxSets) : ""
            )
        }
        .onChange(of: draft.selectedMaxSets) { _, newValue in
            if gameType == .eightBall {
                if newValue <= 1 {
                    guard !isPairMode && (!allowsThreePlayerModes || draft.billiardsMode != "race") else { return }
                    draft.eightBallHandicapMode = "none"
                    draft.eightBallHandicapRacks = 0
                } else if draft.eightBallHandicapMode != "none" {
                    draft.eightBallHandicapRacks = min(max(1, draft.eightBallHandicapRacks), newValue - 1)
                }
            }
        }
    }

    @ViewBuilder
    private func buildDialogActions() -> some View {
        VStack(spacing: SetupTokens.controlInset) {
            if let error = groupSelection?.error ?? threePoolDuplicateNamesError ?? (setupSendErrorText.isEmpty ? nil : setupSendErrorText) {
                Text(error)
                    .font(SetupTokens.caption)
                    .foregroundStyle(Theme.destructiveText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            } else if gameType == .snooker && !draft.isSingles && groupSelection == nil && !isRoomSetup
                        && AppFeatureFlags.watchLinkEntryEnabled
                        && AppFeatureFlags.isWatchLinkSupportedOnCurrentDevice
                        && watchLinkService.connectivityStatus.isPaired {
                Text(NSLocalizedString(
                    "snooker_linked_doubles_limit",
                    value: "手表联动仅同步斯诺克单打状态，2V2 请使用本机四人计分。",
                    comment: ""
                ))
                .font(SetupTokens.caption)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: Theme.spacing) {
                Button(action: requestCancelDialog) {
                    Text(NSLocalizedString("cancel", comment: "Cancel button"))
                        .font(SetupDialogActionMetrics.cancelFont)
                        .foregroundColor(Theme.textPrimary)
                        .frame(width: SetupTokens.cancelWidth, height: SetupDialogActionMetrics.height)
                        .background(Theme.dialogControlBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain).disabled(groupSelection?.busy == true)

                if canStartOnWatch {
                    HStack(spacing: 0) {
                        startButton(startOnWatch: false)
                            .clipShape(UnevenRoundedRectangle(
                                topLeadingRadius: Theme.xl,
                                bottomLeadingRadius: Theme.xl,
                                bottomTrailingRadius: 0,
                                topTrailingRadius: 0
                            ))

                        Button {
                            requestWatchStart()
                        } label: {
                            Group {
                                if isSendingSetupToWatch {
                                    ProgressView()
                                        .tint(Theme.textOnPrimary)
                                } else {
                                    Image(systemName: "applewatch")
                                        .font(SetupTokens.largeTitle)
                                }
                            }
                            .frame(width: SetupTokens.toolWidth, height: SetupDialogFieldMetrics.numberSize)
                            .foregroundStyle(isStartBlocked ? Theme.textSecondary : Theme.textOnPrimary)
                            .background(isStartBlocked ? Theme.dialogControlBackground : SetupTokens.startFill)
                        }
                        .buttonStyle(.plain)
                        .disabled(isStartBlocked || isSendingSetupToWatch)
                        .accessibilityIdentifier("sports_setup_watch_start")
                        .clipShape(UnevenRoundedRectangle(
                            topLeadingRadius: 0,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: Theme.xl,
                            topTrailingRadius: Theme.xl
                        ))
                        .accessibilityLabel(NSLocalizedString(
                            "linked_score_start_on_watch",
                            value: "在手表开始",
                            comment: "Start scoreboard on watch"
                        ))
                        .linkedScoreWatchStartGuide(
                            isEligible: canStartOnWatch,
                            dismissWhen: isSendingSetupToWatch
                        )
                    }
                    .frame(maxWidth: .infinity)
                    .clipShape(Capsule())
                } else {
                    startButton(startOnWatch: false)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, SetupTokens.blockGap)
        .padding(.top, SetupTokens.blockGap)
        .padding(.bottom, Theme.lg)
        .alert(
            NSLocalizedString(
                "linked_score_watch_not_foreground_title",
                value: "请打开手表 App",
                comment: ""
            ),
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


    private var watchOpeningCourtSport: ScoreCore.GameType? {
        switch gameType {
        case .badminton: return .badmintonDoubles
        case .pingpong: return .pingpongDoubles
        case .pickleball: return .pickleballDoubles
        // 网球家族双打共用网球场地确认面板。
        case .tennis, .softTennis, .padel: return .tennisDoubles
        default: return nil
        }
    }

    private var requiresWatchOpeningCourt: Bool {
        watchOpeningCourtSport != nil && !draft.isSingles
    }

    /// 网球家族双打（本机开赛）也先确认站位：发球方与各队首接发。
    private var requiresTennisOpeningCourt: Bool {
        groupSelection == nil && SportsSetupDraft.usesFourPlayerServeRotation(
            gameType: gameType,
            isSingles: draft.isSingles
        )
    }

    /// 小组双打的羽毛球 / 乒乓球 / 匹克球与安卓一致：开赛前先确认站位。
    private var groupOpeningCourtSport: ScoreCore.GameType? {
        GroupDoublesOpening.sport(for: gameType, isSingles: draft.isSingles, inGroup: groupSelection != nil)
    }

    private var requiresGroupOpeningCourt: Bool { groupOpeningCourtSport != nil }

    private var groupOpeningCourtNames: [String] {
        GroupDoublesOpening.slotNames(
            seats: (0..<4).map { groupSelection?.name(at: $0) ?? "" },
            defaults: DefaultParticipantNames.doublesMembers
        )
    }

    private var groupOpeningCourtTeams: (red: String, blue: String) {
        let names = groupOpeningCourtNames
        return ([names[0], names[2]].joined(separator: " / "), [names[1], names[3]].joined(separator: " / "))
    }

    private func requestStart(startOnWatch: Bool) {
        guard !isStartBlocked else { return }
        if !startOnWatch, requiresGroupOpeningCourt, groupSelection?.ready(groupSeatIndices) == true {
            groupOpeningCourt = .initial
        } else if !startOnWatch, requiresTennisOpeningCourt {
            tennisOpeningCourt = .initial
        } else {
            Task { await confirmSetup(startOnWatch: startOnWatch) }
        }
    }

    private func finishTennisOpeningCourt() {
        guard let court = tennisOpeningCourt else { return }
        tennisOpeningCourt = nil
        Task { await confirmSetup(openingCourt: court) }
    }

    private func finishGroupOpeningCourt() {
        guard let court = groupOpeningCourt else { return }
        groupOpeningCourt = nil
        Task { await confirmSetup(openingCourt: court) }
    }

    private var watchOpeningCourtNames: [String] {
        let defaults = DefaultParticipantNames.doublesMembers
        func resolved(_ raw: String, _ index: Int) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? defaults[index] : trimmed
        }
        return [
            resolved(draft.team1Player1Name, 0),
            resolved(draft.team2Player1Name, 2),
            resolved(draft.team1Player2Name, 1),
            resolved(draft.team2Player2Name, 3)
        ]
    }

    private func requestWatchStart() {
        guard !isStartBlocked, !isSendingSetupToWatch else { return }
        if requiresWatchOpeningCourt {
            watchOpeningCourt = .initial
        } else {
            watchOpeningCourt = nil
            Task { await confirmSetup(startOnWatch: true) }
        }
    }

    private func finishWatchOpeningCourt() {
        guard let court = watchOpeningCourt else { return }
        watchOpeningCourt = nil
        Task { await confirmSetup(startOnWatch: true, openingCourt: court) }
    }

    private func startButton(startOnWatch: Bool) -> some View {
        Button {
            requestStart(startOnWatch: startOnWatch)
        } label: {
            Text(requiresTennisOpeningCourt
                 ? NSLocalizedString("doubles_setup_next", value: "Next", comment: "")
                 : NSLocalizedString("start_game", comment: "Start Game button"))
                .font(SetupDialogActionMetrics.confirmFont)
                .foregroundStyle(isStartBlocked ? Theme.textSecondary : Theme.textOnPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: SetupDialogActionMetrics.height)
                .background(isStartBlocked ? Theme.dialogControlBackground : Theme.primary)
        }
        .buttonStyle(.plain)
        .disabled(isStartBlocked || isSendingSetupToWatch)
        .opacity(isSendingSetupToWatch ? SetupTokens.busy : 1)
        .accessibilityIdentifier("sports_setup_start")
    }

    private var isStartBlockedByGroup: Bool { groupSelection?.ready(groupSeatIndices) == false }

    private var isPairMode: Bool {
        allowsThreePlayerModes && draft.billiardsMode == "doubles"
    }

    private var isThreePoolMode: Bool {
        allowsThreePlayerModes
            && (draft.billiardsMode == "rotation" || draft.billiardsMode == "three")
    }

    private var hasDuplicateThreePoolNames: Bool {
        guard isThreePoolMode else { return false }
        return Set(draft.resolvedThreePoolNames).count < 3
    }

    private var threePoolDuplicateNamesError: String? {
        guard hasDuplicateThreePoolNames else { return nil }
        return NSLocalizedString(
            "three_pool_names_must_be_distinct",
            value: "名称不能重复",
            comment: "Three-player names must be distinct"
        )
    }

    private var isStartBlocked: Bool { isStartBlockedByGroup || hasDuplicateThreePoolNames }

    private var groupSeatIndices: [Int] { shouldUseDoublesPlayerInputs() ? [0, 1, 2, 3] : [0, 2] }

    private func requestCancelDialog() {
        if isSendingSetupToWatch {
            showExitWhileSendingConfirm = true
        } else {
            onCancel?()
        }
    }

    private func cancelDialog() {
        onCancel?()
    }

    private func cancelWatchStart() {
        guard isSendingSetupToWatch else { return }
        isSendingSetupToWatch = false
        watchLinkService.cancelPendingSetupHandshake()
    }

    private func restoreMode(_ mode: String) {
        guard mode != loadedMode,
              let saved = SetupChoices.memoryChoice(initialSetup: initialSetup, memory: memory, mode: mode) else { return }
        loadedMode = mode
        draft.applyRules(gameType: gameType, setup: saved)
    }

    private func initializeView() {
        guard loadedMode == nil else { return }
        draft.initialize(
            gameType: gameType,
            initialSetup: initialSetup,
            initialMaxSets: initialMaxSets,
            initialPointsPerSet: initialPointsPerSet,
            initialTieBreakPoints: initialTieBreakPoints
        )
        if let saved = SetupChoices.memoryChoice(initialSetup: initialSetup, memory: memory) {
            draft.isSingles = saved.isSingles ?? draft.isSingles
            draft.competitionFormat = saved.competitionFormat ?? (draft.isSingles ? .singles : .doubles)
            if !draft.isSingles && gameType != .shuttlecock { draft.applyDefaultDoublesMembers() }
            draft.applyRules(gameType: gameType, setup: saved)
        }
        if gameType == .snooker && !shouldShowSinglesDoublesAtTop() {
            draft.isSingles = true
            draft.snookerInitialReds = 15
        }
        if gameType == .archery {
            if isRoomSetup || groupSelection != nil || draft.competitionFormat == .doubles {
                draft.competitionFormat = .singles
            }
            draft.isSingles = draft.competitionFormat == .singles
        }
        if !allowsThreePlayerModes && gameType == .eightBall { draft.setBilliardsMode("race") }
        if !allowsThreePlayerModes { draft.raceTrackBalls = false }
        loadedMode = gameType == .shuttlecock ? draft.competitionFormat.rawValue : (draft.isSingles ? "singles" : "doubles")
        setupSendErrorText = ""
    }

    /// 黑八的个人、小组和房间设置共用玩法入口，按当前支持的玩法展示说明。
    private var isEightBallSetup: Bool {
        gameType == .eightBall
    }

    @ViewBuilder
    private var setupHeader: some View {
        if isEightBallSetup {
            ZStack {
                SetupDialogHeaderTitle(
                    gameType: gameType,
                    title: getProjectTitle(),
                    horizontalPadding: SetupTokens.titleInset,
                    titleAccessibilityIdentifier: "sports_setup_title"
                )
                HStack {
                    Spacer()
                    Button {
                        focusedSetupFieldID = nil
                        showEightBallRulesHelp = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(SetupTokens.icon)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: SetupDialogFieldMetrics.numberSize, height: SetupDialogFieldMetrics.numberSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString(
                        "rotation_help",
                        value: "玩法说明",
                        comment: "Eight-ball setup rules help"
                    ))
                    .accessibilityIdentifier("rotation_setup_help")
                }
                .padding(.horizontal, Theme.sm)
            }
            .frame(height: SetupDialogHeaderMetrics.height)
        } else {
            SetupDialogHeaderTitle(
                gameType: gameType,
                title: getProjectTitle(),
                titleAccessibilityIdentifier: "sports_setup_title"
            )
        }
    }

    private func getProjectTitle() -> String {
        if isEightBallSetup && groupSelection == nil {
            return NSLocalizedString("trio_black", value: "黑八", comment: "Eight-ball setup title")
        }
        return gameType.displayName
    }

    private func shouldShowSinglesDoublesAtTop() -> Bool {
        if gameType == .snooker { return !isRoomSetup && groupSelection == nil }
        return gameType == .pingpong || gameType == .badminton || gameType == .tennis || gameType == .softTennis || gameType == .shuttlecock || gameType == .pickleball || gameType == .foosball
    }

    private func shouldUseDoublesPlayerInputs() -> Bool {
        if gameType == .padel || gameType == .beachVolleyball { return true }
        if gameType == .shuttlecock || gameType == .archery {
            return [.doubles, .mixedDoubles].contains(draft.competitionFormat)
        }
        return shouldShowSinglesDoublesAtTop() && !draft.isSingles
    }

    private var supportsWatchProject: Bool {
        AppFeatureFlags.isWatchLinkSupportedSetup(
            gameType: gameType,
            isSingles: shouldShowSinglesDoublesAtTop() ? draft.isSingles : nil,
            competitionFormat: gameType == .shuttlecock ? draft.competitionFormat : nil
        )
    }

    private var canStartOnWatch: Bool {
        groupSelection == nil
            && !isThreePoolMode
            && !(gameType == .snooker && (!draft.isSingles || draft.snookerInitialReds != 15))
            && !isPairMode
            && !(gameType == .eightBall && (draft.billiardsMode == "rabbit" || draft.raceTrackBalls))
            && AppFeatureFlags.watchLinkEntryEnabled
            && AppFeatureFlags.isWatchLinkSupportedOnCurrentDevice
            && supportsWatchProject
    }

    private func confirmSetup(
        startOnWatch: Bool = false,
        openingCourt: BadmintonOpeningCourt? = nil
    ) async {
        guard !isSendingSetupToWatch else { return }
        // 对齐安卓：数值类约束（局数/每局分数/封顶分/让局）在 makeResult 里静默夹到合法区间，
        // 个人项目允许不同选手同名，并在表单内提示；同一身份占多个席位仍需拦截。
        if let correction = draft.oddSetsCorrectionApplied(for: gameType) {
            showSetupToast(String(
                format: NSLocalizedString(
                    "setup_auto_odd_sets",
                    value: "Only odd numbers are allowed — using %d",
                    comment: "Setup odd-set autocorrection notice"
                ),
                correction.corrected
            ))        }
        var finalConfig = draft.makeResult(
            gameType: gameType,
            usesDoublesPlayerInputs: shouldUseDoublesPlayerInputs()
        )
        if let openingCourt {
            if SportsSetupDraft.usesFourPlayerServeRotation(gameType: gameType, isSingles: draft.isSingles) {
                // 网球家族在第二面板确认的是各队首接发（红/蓝换位 = 槽位 0↔2、1↔3）。
                finalConfig.team0FirstReceiverSlotIndex = openingCourt.redSwapped ? 2 : 0
                finalConfig.team1FirstReceiverSlotIndex = openingCourt.blueSwapped ? 3 : 1
                finalConfig.doublesOpeningCourt = nil
            } else {
                finalConfig.doublesOpeningCourt = openingCourt
            }
        }

        if let groupSelection {
            guard groupSelection.ready(groupSeatIndices) else { return }
            let names = groupSeatIndices.map { groupSelection.name(at: $0) }
            let doubles = names.count == 4
            finalConfig.team1Name = doubles ? names.prefix(2).joined(separator: " / ") : names[0]
            finalConfig.team2Name = doubles ? names.suffix(2).joined(separator: " / ") : names[1]
            finalConfig.team1Player1Name = doubles ? names[0] : nil
            finalConfig.team1Player2Name = doubles ? names[1] : nil
            finalConfig.team2Player1Name = doubles ? names[2] : nil
            finalConfig.team2Player2Name = doubles ? names[3] : nil
            finalConfig.participantSelections = nil
            if let base = initialSetup?.groupMatchRules {
                finalConfig.groupMatchRules = GroupMatchSetupBridge.rules(from: draft, sport: base.sport, base: base)
            }
            onConfirm?(finalConfig)
            return
        }

        if isThreePoolMode, Set(finalConfig.threePoolNames).count < 3 {
            setupSendErrorText = ""
            return
        }
        if ParticipantIdentityRules.containsDuplicatePerson(Array((finalConfig.participantSelections ?? [:]).values)) {
            setupSendErrorText = identityText("already_playing", "你已在其他位置参赛")
            return
        }
        if !PersonalRecordAdapter.supportsPerson(gameType) && finalConfig.team1Name == finalConfig.team2Name && !finalConfig.team1Name.isEmpty {
            setupSendErrorText = NSLocalizedString(
                "duplicate_names_warning",
                value: "双方名称不能相同",
                comment: "Duplicate names warning"
            )
            return
        }

        if startOnWatch {
            guard canStartOnWatch else {
                setupSendErrorText = PhoneWatchLinkService.InteractiveStartError.watchUnavailable.localizedDescription
                return
            }
            isSendingSetupToWatch = true
            setupSendErrorText = ""
            do {
                finalConfig.linkedWatchSessionId = try await SportsSetupWatchSessionLauncher.start(
                    gameType: gameType,
                    config: finalConfig,
                    using: watchLinkService
                )
                guard isSendingSetupToWatch else { return }
                finalConfig.startOnWatch = true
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

        if let config = finalConfig.rabbitConfig {
            for name in draft.rabbitNames.prefix(config.playerCount) {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { await commonNamesManager.saveNameIfNeeded(trimmed, .player) }
            }
        } else if gameType == .archery, let names = finalConfig.archeryPlayers {
            for name in names where !name.isEmpty {
                await commonNamesManager.saveNameIfNeeded(name, .player)
            }
        } else if shouldUseDoublesPlayerInputs() || (gameType == .shuttlecock && draft.competitionFormat == .team) {
            let playerNames = [
                draft.team1Player1Name,
                draft.team1Player2Name,
                draft.team1Player3Name,
                draft.team2Player1Name,
                draft.team2Player2Name,
                draft.team2Player3Name,
            ]
            for name in playerNames {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    await commonNamesManager.saveNameIfNeeded(trimmed, .player)
                }
            }
        } else if shouldShowSinglesDoublesAtTop() {
            if !finalConfig.team1Name.isEmpty && finalConfig.team1Name != defaultTeam1Name {
                await commonNamesManager.saveNameIfNeeded(finalConfig.team1Name, .player)
            }
            if !finalConfig.team2Name.isEmpty && finalConfig.team2Name != defaultTeam2Name {
                await commonNamesManager.saveNameIfNeeded(finalConfig.team2Name, .player)
            }
        } else {
            let nameKind = ScoreboardCommonNamePolicy.nameType(for: gameType)
            let threePoolDefaults = DefaultParticipantNames.threePoolPlayerNames
            let isThreePool = gameType == .eightBall && draft.billiardsMode != "race"
            if !finalConfig.team1Name.isEmpty && finalConfig.team1Name != defaultTeam1Name,
               !(isThreePool && threePoolDefaults.contains(finalConfig.team1Name)) {
                await commonNamesManager.saveNameIfNeeded(finalConfig.team1Name, nameKind)
            }
            if !finalConfig.team2Name.isEmpty && finalConfig.team2Name != defaultTeam2Name,
               !(isThreePool && threePoolDefaults.contains(finalConfig.team2Name)) {
                await commonNamesManager.saveNameIfNeeded(finalConfig.team2Name, nameKind)
            }
            if isThreePool,
               let third = finalConfig.team3Name?.trimmingCharacters(in: .whitespacesAndNewlines),
               !third.isEmpty, !threePoolDefaults.contains(third) {
                await commonNamesManager.saveNameIfNeeded(third, nameKind)
            }
        }

        guard !startOnWatch || isSendingSetupToWatch else { return }
        if ScoreboardMatchTimePolicy.includesSportsSetupValue(
            for: gameType,
            isSingles: draft.isSingles
        ) {
            PreferencesManager.shared.setScoreboardMatchTimeVisible(
                draft.showMatchTime,
                for: gameType
            )
        }

        if gameType == .basketball {
            PreferencesManager.shared.basketballRuleSet = draft.basketballRuleSet
            PreferencesManager.shared.basketballPeriodSeconds = max(1, min(99, draft.basketballPeriodMinutes)) * 60
            PreferencesManager.shared.basketballOvertimeSeconds = max(1, min(99, draft.basketballOvertimeMinutes)) * 60
        }
        if gameType == .eightBall && allowsThreePlayerModes {
            if draft.billiardsMode == "race" {
                PreferencesManager.shared.eightBallRaceTrackBalls = draft.raceTrackBalls
            } else if draft.billiardsMode == "doubles" {
                PreferencesManager.shared.eightBallPairTrackBalls = draft.pairTrackBalls
            }
        }
        isSendingSetupToWatch = false
        onConfirm?(finalConfig)
    }

    /// Toast 与页面内其他一次性提示保持一致：2 秒后自动消失，新提示覆盖旧提示。
    private func showSetupToast(_ message: String) {
        setupToastDismissTask?.cancel()
        setupToastMessage = message
        setupToastDismissTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard !Task.isCancelled else { return }
            setupToastMessage = nil
        }
    }

    private var supportsMatchCompletionMode: Bool {
        gameType == .pingpong || gameType == .badminton || gameType == .tennis ||
            gameType == .pickleball || gameType == .foosball
    }
}
