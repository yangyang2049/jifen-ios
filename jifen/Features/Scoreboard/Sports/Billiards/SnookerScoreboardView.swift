import LinkCore
import OSLog
import RecordCore
import ScoreCore
import SessionCore
import SwiftUI
import UIKit

func snookerNormalizedRecordCode(_ raw: String) -> String {
    (raw.split(separator: "|", omittingEmptySubsequences: false)[safe: 2].map(String.init) ?? raw)
        .lowercased()
}

func snookerFoulRecordTeam(fouler: MatchSide) -> RecordTeam {
    fouler == .left ? .team1 : .team2
}

struct SnookerScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PhoneWatchLinkService.self) private var watchLinkService
    @Environment(\.scoreboardEntryPresentation) private var entryPresentation
    @Environment(SessionStore.self) private var session
    let initialSetup: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)?
    var onNavigationBack: (() -> Void)?
    var room: NativeRoomProjectBridge?
    @State private var sessionStore: BilliardsSessionStore<SnookerReducer>
    @State private var openingDraft: SportsSetupDraft?
    @State private var actionLog: [String] = []
    @State private var detailedActions: [DetailedScoreAction] = []
    @State private var actionCount = 0
    @State private var startedAt: Date
    @State private var recordID: String
    @State private var initialParticipantSelections: [String: ParticipantSelection]?
    @State private var leftName: String
    @State private var rightName: String
    @State private var matchTitle: String?
    @State private var matchTitleDraft: String
    /// 比赛抬头限免态：none / trial / pending_room / vip / restored。
    @State private var titleAccess: String
    @State private var showTitleTrialGate = false
    @State private var pendingTitleDraft: String?
    @State private var didAuthorizeInitialTitle = false
    @State private var titleNotice: String?
    @State private var titleNoticeTask: Task<Void, Never>?
    @State private var showFoulPanel = false
    @State private var showSettlePanel = false
    @State private var showRecordPanel = false
    @State private var foulSwitchTurn = true
    @State private var foulReds = 0
    @State private var restorePosition = false
    @State private var wrongOrder = false
    @State private var correctingShooter = false
    @State private var confirmRerack = false
    @State private var editingPlayers = false
    @State private var playerDraft = [String](repeating: "", count: 4)
    @State private var settleWinner: MatchSide = .left
    @State private var showGameOverDialog = false
    @State private var showFinishedRecordDetail = false
    @State private var showPersistenceError = false
    @State private var watchSessionId: UUID?
    @State private var linkedActionNotice: String?
    @State private var manualFinishRequested = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var scoreboardEditing = false
    @State private var isStartingNewMatch = false
    @State private var terminalFrameHold = ScoreboardTerminalHold<SnookerState>()
    @State private var typographyPreference = PreferencesManager.shared.scoreboardTypography(
        for: ScoreboardStyleID(gameType: .snooker)
    )
    // 对齐安卓 SnookerScoreScreen：点分数面板后底栏上下抖动提示。
    @State private var bottomBarAttentionTrigger = 0
    @State private var bottomBarShakeOffset: CGFloat = 0
    @State private var bottomBarShakeTask: Task<Void, Never>?

    private let balls: [(points: Int, color: Color, label: String)] = [
        (1, Theme.Snooker.red, "1"),
        (2, Theme.Snooker.yellow, "2"),
        (3, Theme.Snooker.green, "3"),
        (4, Theme.Snooker.brown, "4"),
        (5, Theme.Snooker.blue, "5"),
        (6, Theme.Snooker.pink, "6"),
        (7, Theme.Snooker.black, "7")
    ]

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil,
        room: NativeRoomProjectBridge? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack
        self.room = room

        let defaults = DefaultParticipantNames.resolve(for: .snooker)
        var left = initialSetup?.team1Name.nonEmpty ?? defaults.left
        var right = initialSetup?.team2Name.nonEmpty ?? defaults.right
        var title = ScoreboardMatchTitlePolicy.sanitize(initialSetup?.matchTitle)
        let maxFrames: Int
        let firstBreaker: MatchSide
        if case let .some(.snooker(projectedFrames, projectedBreaker)) = initialSetup?.billiardsConfiguration(for: .snooker) {
            maxFrames = projectedFrames
            firstBreaker = projectedBreaker
        } else {
            maxFrames = 1
            firstBreaker = .left
        }
        var initial = SnookerState.initial(striker: firstBreaker, maxFrames: maxFrames,
                                           initialReds: initialSetup?.snookerInitialReds ?? 15)
        if room == nil, let pair = initialSetup?.snookerPair(firstBreaker: firstBreaker) {
            initial.doubles = pair
            left = pair.names.prefix(2).joined(separator: " / ")
            right = pair.names.suffix(2).joined(separator: " / ")
        }
        #if DEBUG
        if MarketingScreenshotFixture.isRequested("snooker") {
            initial.leftScore = 38
            initial.rightScore = 28
            initial.rightBreak = 28
            initial.striker = .right
            initial.redBallsRemaining = 6
        }
        #endif
        var start = Date()
        var id = UUID().uuidString
        var actions = 0
        var restoredHistory: [SnookerState] = []
        var restoredActionLog: [String] = []
        var restoredDetailedActions: [DetailedScoreAction] = []
        var showFinished = false
        var resumeBundle: BilliardsSessionStore<SnookerReducer>.ResumeBundle?
        var restoredTitleAccess = MatchTitleAccessState.none.rawValue

        if let initialResumeSessionId,
           let sessionId = UUID(uuidString: initialResumeSessionId),
           let bundle = BilliardsSessionStore<SnookerReducer>.decodeResumeBundle(sessionId: sessionId) {
            resumeBundle = bundle
            initial = bundle.currentSession.state
            start = bundle.currentSession.metadata.extras["startedAtEpochMilliseconds"]
                .flatMap(Int64.init)
                .map { Date(timeIntervalSince1970: TimeInterval($0) / 1_000) } ?? start
            id = bundle.currentSession.metadata.extras["recordID"] ?? initialResumeSessionId
            title = ScoreboardMatchTitlePolicy.sanitize(
                bundle.currentSession.metadata.title
                    ?? bundle.currentSession.metadata.extras["matchTitle"]
                    ?? title
            )
            restoredTitleAccess = bundle.currentSession.metadata.extras["snookerTitleAccess"]
                ?? (title == nil ? MatchTitleAccessState.none.rawValue : MatchTitleAccessState.restored.rawValue)
            let recordContext = ScoreSessionRecordContext.decode(bundle.auxiliaryPayload)
            restoredActionLog = recordContext?.actionLog ?? []
            restoredDetailedActions = recordContext?.detailedActions ?? []
            actions = recordContext?.actionCount ?? bundle.timeline.count
            restoredHistory = bundle.undoFrames.map(\.session.state)
            if bundle.currentSession.participants.count >= 2 {
                left = bundle.currentSession.participants[0].name
                right = bundle.currentSession.participants[1].name
            }
            showFinished = initial.finished
        }

        if resumeBundle == nil, initial.doubles != nil, let initialSetup {
            var draft = SportsSetupDraft()
            draft.initialize(gameType: .snooker, initialSetup: initialSetup, initialMaxSets: maxFrames,
                             initialPointsPerSet: nil, initialTieBreakPoints: nil)
            _openingDraft = State(initialValue: draft)
        }

        let store = resumeBundle.map {
            BilliardsSessionStore(resumeBundle: $0, reducer: SnookerReducer())
        } ?? BilliardsSessionStore(
            gameType: .snooker,
            state: initial,
            reducer: SnookerReducer(),
            participants: [
                .init(id: TeamID.team0.rawValue, name: left, role: "team"),
                .init(id: TeamID.team1.rawValue, name: right, role: "team")
            ],
            startedAt: start,
            recordID: id,
            metadataTitle: title,
            metadataTitleAccess: restoredTitleAccess,
            restoredUndoStates: restoredHistory
        )
        _sessionStore = State(initialValue: store)
        _startedAt = State(initialValue: start)
        _recordID = State(initialValue: id)
        _actionCount = State(initialValue: actions)
        _actionLog = State(initialValue: restoredActionLog)
        _detailedActions = State(initialValue: restoredDetailedActions)
        _leftName = State(initialValue: left)
        _rightName = State(initialValue: right)
        _matchTitle = State(initialValue: title)
        _matchTitleDraft = State(initialValue: title ?? "")
        _titleAccess = State(initialValue: restoredTitleAccess)
        _showGameOverDialog = State(initialValue: showFinished)
        _initialParticipantSelections = State(initialValue: initialResumeSessionId == nil ? (initialSetup?.participantSelections ?? [:]) : nil)
        _watchSessionId = State(initialValue: initialSetup?.linkedWatchSessionId)
    }

    private var state: SnookerState { sessionStore.state }
    private var displayedState: SnookerState { terminalFrameHold.value ?? state }
    /// 入口统一先展示首次使用说明，关闭后才放行开局弹窗。
    private var entryOpeningPopupsAllowed: Bool { entryPresentation?.openingPopupsAllowed ?? true }

    private var linkScoringLocked: Bool {
        watchSessionId != nil
            && !watchLinkService.canEditLinkedMatch
    }

    private var linkedMatch: BilliardsWatchLink? {
        watchSessionId.map { BilliardsWatchLink(sessionId: $0, service: watchLinkService) }
    }

    private var scoringLocked: Bool {
        openingDraft != nil || terminalFrameHold.value != nil || state.frameCompletePending || linkScoringLocked
    }

    var body: some View {
        snookerContent
        .disabled(openingDraft != nil)
        .accessibilityHidden(openingDraft != nil)
        .overlay {
            if let draft = openingDraft {
                // 入口统一先展示首次使用说明，关闭后再弹随机分组/开球选人。
                if entryOpeningPopupsAllowed {
                    openingPanel(draft)
                }
            } else {
                Color.clear.allowsHitTesting(false)
                    .registerParticipantSetupOnAppear(recordID: recordID, selections: initialParticipantSelections)
                    .onAppear {
                        if room == nil { registerSync() }
                        authorizeInitialTitleIfNeeded()
                    }
            }
        }
        .scoreboardRecordDetailCover(
            isPresented: $showFinishedRecordDetail,
            recordID: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId) ?? recordID
        )
        .onAppear {
            onSetupConsumed?()
            if let watchSessionId,
               let update = watchLinkService.attachPage(sessionId: watchSessionId) {
                applyAuthoritativeSnooker(update)
            }
        }
        .observeSpecialtyRoom(room) { root in
            let rules = CueRoomRules(game: "snooker")
            guard let match = rules.snookerMatch(root), let labels = rules.labels(root) else { return }
            if match.currentFrame != state.currentFrame || match.striker != state.striker {
                showFoulPanel = false
                showSettlePanel = false
            }
            sessionStore.installRoomProjection(match)
            leftName = labels.left
            rightName = labels.right
            matchTitle = labels.title
            actionLog = rules.snookerHistoryRows(root).map { row in
                ReducerScoreboardRecordPersistence.snapshot(
                    code: row["description"]?.stringValue ?? "",
                    scores: (1...2).compactMap { row["team\($0)Score"]?.roomInt },
                    setScores: (1...2).compactMap { row["team\($0)SetScore"]?.roomInt }
                )
            }
        }
        .onChange(of: state.finished) { _, finished in
            guard room == nil else { return }
            if finished, terminalFrameHold.value == nil {
                showGameOverDialog = true
            }
        }
        .onChange(of: state) { _, _ in
            if terminalFrameHold.value == nil {
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
        }
        .onChange(of: sessionStore.persistenceFailureSignal) { _, signal in
            if signal > 0 { showPersistenceError = true }
        }
        .onChange(of: bottomBarAttentionTrigger) { _, trigger in
            guard trigger > 0 else { return }
            runBottomBarShake()
        }

        .onChange(of: watchLinkService.latestRemoteSnapshot) { previous, update in
            guard let watchSessionId, let update, update.sessionId == watchSessionId,
                  let remote = update.snapshot.snookerState else { return }
            if update.beginsMatch(after: previous) {
                let previousRecordID = recordID
                startedAt = Date()
                recordID = ScoreboardRecordIdentity.next(prefix: GameType.snooker.canonicalScoreboardIdentifier)
                sessionStore = sessionStore.makeLinkedMatchStore(state: remote, startedAt: startedAt, recordID: recordID)
                ParticipantIdentityStore.shared.copySelections(from: previousRecordID, to: recordID)
                actionCount = 0
                actionLog.removeAll()
                showRecordPanel = false
                foulSwitchTurn = true
                settleWinner = remote.striker
                scoreboardEditing = false
            }
            applyAuthoritativeSnooker(update)
        }
        .onChange(of: watchLinkService.activeSessionId, initial: true) { _, sessionId in
            // 手表主动结束联动后手机收到 .sessionLeft，service 已 clearSession；
            // 本页必须同步解除联动，否则永久锁定只读且退出跳过本地保存。
            guard let watchSessionId, sessionId != watchSessionId else { return }
            // 仅在会话已整体清空（sessionId == nil）且本场已完赛时才收养终局记录 ID，
            // 避免误读可能已经开局的下一场会话。
            if sessionId == nil, state.finished, let linkedRecordId = watchLinkService.finishedRecordId {
                recordID = linkedRecordId
                sessionStore.markFinishedRecordCommitted()
            }
            sessionStore.leaveLinkedMatch()
            self.watchSessionId = nil
        }
        .onDisappear {
            cancelTerminalFramePresentation()
            bottomBarShakeTask?.cancel()
            titleNoticeTask?.cancel()
            if room == nil { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
            let skipSave = watchSessionId != nil
            if let watchSessionId { watchLinkService.detachPage(sessionId: watchSessionId) }
            if openingDraft == nil, !skipSave, !suppressExitSnapshot {
                sessionStore.flush {
                    _ = saveRecord()
                }
            }
        }
        .alert(
            linkedActionNotice ?? "",
            isPresented: Binding(
                get: { linkedActionNotice != nil },
                set: { if !$0 { linkedActionNotice = nil } }
            )
        ) {
            Button(NSLocalizedString("confirm", value: "确定", comment: ""), role: .cancel) { }
        }
        .sheet(isPresented: $showSettlePanel) { settleSheet }
        .sheet(isPresented: $showRecordPanel) { snookerRecordSheet }
        .alert(
            NSLocalizedString("common_places_save_failed", value: "保存失败", comment: ""),
            isPresented: $showPersistenceError
        ) {
            Button(NSLocalizedString("confirm", value: "确定", comment: ""), role: .cancel) { }
        } message: {
            Text(NSLocalizedString("scoreboard_save_failed", value: "保存失败，请稍后重试", comment: ""))
        }
        .matchTitleTrialGate(isPresented: $showTitleTrialGate) { granted in
            guard granted, let pending = pendingTitleDraft else { return }
            pendingTitleDraft = nil
            matchTitleDraft = pending
            commitMatchTitle()
        }
        .scoreboardRoomInvitation(
            enabled: state.doubles == nil && state.initialReds == 15 && watchSessionId == nil && !state.finished,
            capture: {
                let rules = CueRoomRules(game: "snooker")
                let checkpoint = rules.boardSeed(state, left: leftName, right: rightName, title: matchTitle,
                                                 startedAt: Int(CoScoringBoardInvitation.milliseconds(startedAt)),
                                                 actions: CoScoringBoardActionRows.encode(detailedActions))
                return .specialty(rules, root: checkpoint, recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndKind,
            hasProgress: sessionStore.hasMatchProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            setScoreLeft: state.maxFrames > 1 ? snookerValue(onScreen: .left, left: state.leftFrames, right: state.rightFrames) : nil,
            setScoreRight: state.maxFrames > 1 ? snookerValue(onScreen: .right, left: state.leftFrames, right: state.rightFrames) : nil,
            onChoice: handleMatchEndChoice
        )
    }

    @ViewBuilder
    private func openingPanel(_ draft: SportsSetupDraft) -> some View {
        if draft.snookerRandomTeams {
            PairDoublesTeamsDrawPopup(names: draft.snookerNames, onCancel: cancelOpening) { red, blue in
                openingDraft?.applySnookerTeams(red: red, blue: blue)
            }
        } else {
            // The grid is row-major (A, C, B, D), while scoring seats are grouped by team.
            NineBallOpeningBreakerDialog(
                names: pairOpeningBreakerSeats.map { draft.snookerNames[$0] },
                breaker: pairOpeningBreakerSeats.firstIndex(of: draft.snookerOpeningSeat) ?? 0,
                showTeams: true, onCancel: cancelOpening
            ) { index in
                startDoubles(seat: pairOpeningBreakerSeats[index])
            }
        }
    }

    private func cancelOpening() {
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    private func startDoubles(seat: Int) {
        guard var draft = openingDraft, !draft.snookerRandomTeams else { return }
        draft.selectSnookerBreaker(seat: seat)
        let setup = draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: true)
        guard let pair = setup.snookerPair(firstBreaker: draft.servingSide) else { return }
        var initial = SnookerState.initial(striker: draft.servingSide, maxFrames: state.maxFrames,
                                          initialReds: state.initialReds)
        initial.doubles = pair
        leftName = setup.team1Name
        rightName = setup.team2Name
        initialParticipantSelections = draft.participantSelections
        startedAt = Date()
        // Seed the session before its first action so undo and resume retain the drawn teams and breaker.
        sessionStore = BilliardsSessionStore(
            gameType: .snooker, state: initial, reducer: SnookerReducer(),
            participants: [
                .init(id: TeamID.team0.rawValue, name: leftName, role: "team"),
                .init(id: TeamID.team1.rawValue, name: rightName, role: "team")
            ],
            startedAt: startedAt, recordID: recordID, metadataTitle: matchTitle, metadataTitleAccess: titleAccess
        )
        openingDraft = nil
    }

    private var snookerContent: some View {
        ZStack {
            snookerScaffold

            if showFoulPanel {
                snookerFoulOverlay
                    .zIndex(30)
            }

            if showGameOverDialog {
                GameOverDialog(
                    winnerName: finishedWinnerName,
                    gameType: .snooker,
                    leftName: leftName,
                    rightName: rightName,
                    leftScore: state.maxFrames > 1 ? state.leftFrames : state.leftScore,
                    rightScore: state.maxFrames > 1 ? state.rightFrames : state.rightScore,
                    winnerIndices: state.doubles == nil || state.leftFrames == state.rightFrames ? nil :
                        [state.leftFrames > state.rightFrames ? 0 : 1],
                    newGameLabel: restartNewGameLabel,
                    newGameDisabled: scoringLocked || isStartingNewMatch,
                    endedEarly: sessionStore.earlyFinishRequested,
                    shareRecordId: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId) ?? recordID,
                    onNewGame: {
                        startNewMatch()
                    },
                    onRecords: {
                        if !scoringLocked, !saveRecord() { return }
                        showFinishedRecordDetail = true
                    },
                    onShare: {
                        let left = state.maxFrames > 1 ? state.leftFrames : state.leftScore
                        let right = state.maxFrames > 1 ? state.rightFrames : state.rightScore
                        let scoreLine = "\(leftName) \(left) - \(right) \(rightName)"
                        ScoreboardShareSupport.present(
                            text: [matchTitle, scoreLine].compactMap { $0 }.joined(separator: "\n")
                        )
                    },
                    onExit: exit
                )
                .overlay(alignment: .topLeading) {
                    if state.doubles != nil && !sessionStore.earlyFinishRequested {
                        doublesUndoButton.padding(Theme.Inset.control)
                    }
                }
            }

            if !state.finished, state.frameCompletePending, let winner = state.pendingFrameWinner {
                snookerFrameResultOverlay(winner: winner)
                    .zIndex(50)
            }

            if let pair = state.doubles, !state.finished, terminalFrameHold.value == nil,
               pair.choosingBlack || pair.choosingOpeners || correctingShooter {
                SnookerPlayerOverlay(
                    pair: pair,
                    currentTurn: state.striker,
                    sidesSwapped: state.sidesSwapped,
                    cancel: {
                        if correctingShooter { correctingShooter = false } else { _ = undo() }
                    },
                    select: { command in
                        correctingShooter = false
                        send(.doubles(command))
                    }
                ).zIndex(55)
            }
            if let titleNotice {
                ToastView(message: titleNotice)
                    .zIndex(60)
                    .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $editingPlayers) { doublesNameEditor }
        .alert(NSLocalizedString("snooker_rerack", comment: ""), isPresented: $confirmRerack) {
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("confirm", comment: ""), role: .destructive) { send(.doubles(.rerack)) }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .animation(.easeInOut(duration: 0.2), value: showFoulPanel)
    }

    private var doublesUndoButton: some View {
        Button { _ = undo() } label: {
            Label(NSLocalizedString("undo", comment: ""), systemImage: "arrow.uturn.backward")
                .font(.subheadline.bold()).foregroundStyle(.white)
                .padding(Theme.Inset.control).background(.black.opacity(0.7), in: Capsule())
        }.buttonStyle(.plain)
    }

    private func snookerFrameResultOverlay(winner: MatchSide) -> some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Text(String.localizedStringWithFormat(
                    NSLocalizedString("snooker_frame_result_title", value: "第 %d 局结束", comment: ""),
                    state.currentFrame
                ))
                .font(.headline.bold())

                Text("\(leftName) \(state.leftScore) : \(state.rightScore) \(rightName)")
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)

                Text(String.localizedStringWithFormat(
                    NSLocalizedString("snooker_frame_winner_label", value: "本局胜方：%@", comment: ""),
                    winner == .left ? leftName : rightName
                ))
                .font(.subheadline)
                .foregroundStyle(BilliardsScoreboardPalette.secondaryText)

                Text(String.localizedStringWithFormat(
                    NSLocalizedString("snooker_frame_result_frames", value: "局分 %d : %d", comment: ""),
                    state.leftFrames,
                    state.rightFrames
                ))
                .font(.footnote)
                .foregroundStyle(BilliardsScoreboardPalette.secondaryText)

                if let pair = state.doubles {
                    snookerDoublesFrameSummary(pair)
                }

                Button {
                    VibrationManager.shared.vibrateMedium()
                    confirmPendingFrame()
                } label: {
                    Text(NSLocalizedString("snooker_next_frame", value: "下一局", comment: ""))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.textOnPrimary)
                .disabled(linkScoringLocked)
                .accessibilityIdentifier("snooker_next_frame_button")

                // 局末直接结束比赛，不必先进入下一局（对齐安卓 89e979c0）。
                Button {
                    VibrationManager.shared.vibrateHeavy()
                    showMatchEndDialog = true
                } label: {
                    Text(NSLocalizedString("menu_end_game", value: "结束比赛", comment: ""))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.destructiveText)
                .environment(\.colorScheme, .dark)
                .disabled(linkScoringLocked)
                .accessibilityIdentifier("snooker_finish_match_button")
            }
            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
            .padding(Theme.Inset.action)
            .frame(maxWidth: 420)
            .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, Theme.lg)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("snooker_frame_result_dialog")
            .overlay(alignment: .topLeading) {
                if state.doubles != nil { doublesUndoButton.padding(Theme.xs) }
            }
        }
    }

    private func snookerDoublesFrameSummary(_ pair: SnookerDoubles) -> some View {
        // 单局结算卡只展示本局统计；整场累计保存在 personalPoints/highestBreak/teamHighBreaks 供记录落盘。
        let teamHigh = pair.frameTeamHighBreaks
        let framePoints = pair.framePoints
        let frameHighest = pair.frameHighestBreak
        let orderedTeams = state.sidesSwapped ? [1, 0] : [0, 1]
        return HStack(alignment: .top, spacing: 10) {
            ForEach(orderedTeams, id: \.self) { team in
                let p0 = team * 2
                let p1 = team * 2 + 1
                let line: String = if pair.byShot {
                    NSLocalizedString(
                        "snooker_byshot_player_points",
                        value: "个人得分 {0}/{1} · 团队最高 {2}",
                        comment: ""
                    )
                    .replacingOccurrences(of: "{0}", with: String(framePoints[p0]))
                    .replacingOccurrences(of: "{1}", with: String(framePoints[p1]))
                    .replacingOccurrences(of: "{2}", with: String(teamHigh[team]))
                } else {
                    NSLocalizedString(
                        "snooker_byvisit_personal_team_high",
                        value: "个人最高 {0}/{1} · 队内 {2}",
                        comment: ""
                    )
                    .replacingOccurrences(of: "{0}", with: String(frameHighest[p0]))
                    .replacingOccurrences(of: "{1}", with: String(frameHighest[p1]))
                    .replacingOccurrences(of: "{2}", with: String(teamHigh[team]))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(team == 0 ? leftName : rightName)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text("\(pair.names[p0]) / \(pair.names[p1])")
                        .font(.caption2)
                        .foregroundStyle(BilliardsScoreboardPalette.secondaryText)
                        .lineLimit(1)
                    Text(line)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(BilliardsScoreboardPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.sm)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private var doublesNameEditor: some View {
        NavigationStack {
            Form {
                ForEach(0..<4, id: \.self) { seat in
                    HStack {
                        Text((seat < 2 ? "A" : "B") + String(seat % 2 + 1)).foregroundStyle(.secondary)
                        TextField("", text: $playerDraft[seat])
                    }
                }
            }
            .navigationTitle(NSLocalizedString("common_names_edit_title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("cancel", comment: "")) { editingPlayers = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("save", comment: "")) {
                        if playerDraft != state.doubles?.names { send(.doubles(.rename(playerDraft))) }
                        editingPlayers = false
                    }.disabled(playerDraft.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
            }
        }
    }

    private func syncDoublesNames(_ pair: SnookerDoubles) {
        leftName = pair.names.prefix(2).joined(separator: " / ")
        rightName = pair.names.suffix(2).joined(separator: " / ")
        sessionStore.updateParticipants([
            .init(id: TeamID.team0.rawValue, name: leftName, role: "team"),
            .init(id: TeamID.team1.rawValue, name: rightName, role: "team")
        ])
    }

    private var doublesMenu: [ScoreboardMenuItem] {
        guard state.doubles != nil else { return [] }
        return [
            .init(title: NSLocalizedString("snooker_correct_players", value: "校正击球人", comment: ""), action: "correctShooter", group: .match, icon: "person.2"),
            .init(title: NSLocalizedString("snooker_rerack", comment: ""), action: "rerack", group: .match, icon: "circle.hexagongrid")
        ]
    }

    private var snookerScaffold: some View {
        let undoAction: (() -> Bool)? = { undo() }
        return TwoSideScoreboardScaffold(
            gameType: .snooker,
            leftName: snookerName(onScreen: .left),
            rightName: snookerName(onScreen: .right),
            leftScore: "\(snookerValue(onScreen: .left, left: displayedState.leftScore, right: displayedState.rightScore))",
            rightScore: "\(snookerValue(onScreen: .right, left: displayedState.leftScore, right: displayedState.rightScore))",
            leftDetail: "\(snookerValue(onScreen: .left, left: displayedState.leftBreak, right: displayedState.rightBreak))",
            rightDetail: "\(snookerValue(onScreen: .right, left: displayedState.leftBreak, right: displayedState.rightBreak))",
            // 手机端当杆分数与大分数同行（外侧、底端对齐）；平板端保持在大分数下方。
            inlineSecondaryScore: !Theme.usesPadLayout,
            finished: displayedState.finished || terminalFrameHold.value != nil,
            // 对齐安卓 panelAttentionCallbacks.onTap：点击分数面板时底栏抖动提示。
            onLeftTap: { bottomBarAttentionTrigger += 1 },
            onRightTap: { bottomBarAttentionTrigger += 1 },
            onUndo: undoAction,
            onReset: { resetMatch() },
            // Android 3.1 removes the generic side-exchange action for snooker.
            onExchange: nil,
            onBack: exit,
            showEndGame: true,
            onEndGame: {
                guard !scoringLocked else { return }
                showMatchEndDialog = true
            },
            onEditCommit: { left, right, leftScore, rightScore in
                guard !scoringLocked else { return }
                applyEditNames(left: left, right: right)
            },
            nameType: ScoreboardCommonNamePolicy.nameType(for: .snooker),
            editingEnabled: !scoringLocked,
            nameEditingEnabled: state.doubles == nil,
            scoringEnabled: !linkScoringLocked,
            onEditAdjust: { isLeft, delta in
                guard !scoringLocked else { return }
                adjustSnookerScore(side: snookerLogicalSide(onScreen: isLeft ? .left : .right), delta: delta)
            },
            extraMenuItems: [
                ScoreboardMenuItem(
                    title: NSLocalizedString("record", value: "记录", comment: ""),
                    action: "frameRecord",
                    group: .match,
                    icon: "list.bullet.rectangle"
                ),
                ScoreboardMenuItem(
                    title: NSLocalizedString("snooker_settle_frame", value: "结算本局", comment: ""),
                    action: "settleFrame",
                    group: .match,
                    icon: "flag"
                )
            ] + doublesMenu + WatchLinkMenuSupport.extraItems(
                entryEnabled: room == nil && state.doubles == nil && state.initialReds == 15 && AppFeatureFlags.watchLinkEntryEnabled,
                sessionId: watchSessionId
            ),
            onMenuAction: { action in
                switch action {
                case "correctShooter": correctingShooter = true
                case "rerack": confirmRerack = true
                case "frameRecord":
                    showRecordPanel = true
                case "settleFrame":
                    guard !scoringLocked else { return }
                    settleWinner = state.leftScore >= state.rightScore ? .left : .right
                    showSettlePanel = true
                case "resync":
                    watchLinkService.requestScoreResync()
                case "endLink":
                    if let id = watchSessionId {
                        if let linkedRecordId = watchLinkService.finishedRecordId {
                            recordID = linkedRecordId
                            sessionStore.markFinishedRecordCommitted()
                        }
                        sessionStore.leaveLinkedMatch()
                        watchLinkService.leaveSession(id)
                        watchSessionId = nil
                    }
                default:
                    break
                }
            },
            seamOverlay: { indicatorColor in
                AnyView(
                    GeometryReader { geo in
                        let indicatorSize = ScoreboardLayoutMetrics.serveIndicatorSize(
                            halfViewportSize: CGSize(width: geo.size.width / 2, height: geo.size.height)
                        )
                        CenterLineServeIndicator(
                            isLeftServing: snookerLogicalSide(onScreen: .left) == displayedState.striker,
                            triangleSize: indicatorSize,
                            color: indicatorColor
                        )
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                    .allowsHitTesting(false)
                )
            },
            bottomBar: { _ in AnyView(snookerBottomBar()) },
            // During replay the previous board is still mounted beneath the
            // record cover. Remove its floating rails just as during opening.
            openingPending: showFinishedRecordDetail || showGameOverDialog || openingDraft != nil
                || state.doubles?.choosingOpeners == true || state.doubles?.choosingBlack == true,
            panelContentBottomInset: Theme.usesPadLayout ? 112 : 86,
            rosterHeight: rosterBandHeight,
            topCenter: { preference, containerSize, appearance in
                AnyView(snookerTopCenter(preference: preference, containerSize: containerSize, appearance: appearance))
            },
            topCenterEditable: scoreboardEditing,
            onEditModeChange: { editing in
                if editing {
                    matchTitleDraft = matchTitle ?? ""
                } else {
                    commitMatchTitle()
                }
                scoreboardEditing = editing
            },
            onTypographyChange: { preference in
                typographyPreference = preference
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            },
            sidesSwapped: displayedState.sidesSwapped
        ) { _, _ in
            EmptyView()
        }
    }

    private var snookerScreenLayout: TeamScreenLayout {
        TeamScreenLayout(sidesSwapped: displayedState.sidesSwapped)
    }

    private func snookerLogicalSide(onScreen screen: MatchSide) -> MatchSide {
        snookerScreenLayout.engineSide(onScreen: screen)
    }

    private var playerCellHeight: CGFloat {
        if matchTitle != nil { return Theme.usesPadLayout ? 44 : 38 }
        return Theme.usesPadLayout ? 54 : 46
    }

    private var rosterBandHeight: CGFloat {
        guard displayedState.doubles != nil else { return 0 }
        return playerCellHeight + (matchTitle == nil ? 0 : (Theme.usesPadLayout ? 40 : 32))
    }

    private func doublesRoster(_ pair: SnookerDoubles, appearance: ScoreboardAppearanceSnapshot) -> some View {
        let roster = SnookerDisplayRoster(pair: pair, state: displayedState,
                                           draft: openingDraft?.snookerNames, correcting: correctingShooter)
        let size: CGFloat = Theme.usesPadLayout ? (matchTitle == nil ? 25 : 21) : (matchTitle == nil ? 19 : 17)
        return SnookerPlayerStrip(roster: roster, height: playerCellHeight,
                                   font: appearance.nameFont(size: size, weight: .bold),
                                   leftInk: appearance.theme.palette.foreground,
                                   rightInk: appearance.theme.palette.foreground)
    }

    private func snookerName(onScreen screen: MatchSide) -> String {
        let side = snookerLogicalSide(onScreen: screen)
        guard let pair = displayedState.doubles, !displayedState.finished else { return side == .left ? leftName : rightName }
        let marker = side == displayedState.striker ? "▶ " : "▷ "
        let start = side == .left ? 0 : 2
        return [start, start + 1].map { seat in
            (seat == pair.seat(side) ? marker : "") + String(pair.names[seat].prefix(12))
        }.joined(separator: " / ")
    }

    private func snookerValue(onScreen screen: MatchSide, left: Int, right: Int) -> Int {
        snookerLogicalSide(onScreen: screen) == .left ? left : right
    }

    /// 完赛弹窗「再来一场」文案：带抬头且非会员时提示本场将消耗 1 次限免或只记分。
    private var restartNewGameLabel: String? {
        if scoringLocked { return TwoSideScoreboardText.linkedNewGameOnWatch }
        guard matchTitle != nil, !session.isVIP, room == nil else { return nil }
        return MatchTitleAccess.remaining() > 0
            ? NSLocalizedString("nshot_restart_trial", value: "再来一场 · 用 1 次限免", comment: "")
            : NSLocalizedString("nshot_restart_plain", value: "再来一场 · 只记分", comment: "")
    }

    private var finishedWinnerName: String {
        if state.leftFrames > state.rightFrames { return leftName }
        if state.rightFrames > state.leftFrames { return rightName }
        if state.leftScore > state.rightScore { return leftName }
        if state.rightScore > state.leftScore { return rightName }
        return ""
    }

    private func framePill(
        preference: ScoreboardTypographyPreference,
        containerSize: CGSize
    ) -> some View {
        let screenLeftFrames = snookerValue(onScreen: .left, left: displayedState.leftFrames, right: displayedState.rightFrames)
        let screenRightFrames = snookerValue(onScreen: .right, left: displayedState.leftFrames, right: displayedState.rightFrames)
        let progress = "\(displayedState.currentFrame)/\(displayedState.maxFrames)"
        let detail = "\(screenLeftFrames) | \(progress) | \(screenRightFrames)"
        let secondarySize = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .twoSide,
                containerSize: CGSize(
                    width: max(150, min(360, containerSize.width * 0.38)),
                    height: containerSize.height
                ),
                nameText: "",
                scoreText: "",
                secondaryText: detail,
                preference: preference,
                horizontalPadding: 12,
                secondaryBaseScale: 0.3,
                isLargeScreen: Theme.usesPadLayout
            )
        ).secondaryFontSize
        return Group {
            if displayedState.maxFrames > 1 {
                HStack(spacing: 0) {
                    Text(String(screenLeftFrames)).frame(width: 42)
                    SnookerFrameProgress(text: progress, size: secondarySize)
                        .font(preference.font.swiftUIFont(size: max(8, secondarySize * 0.78), weight: .semibold))
                    Text(String(screenRightFrames)).frame(width: 42)
                }
                .environment(\.layoutDirection, .leftToRight)
                .font(preference.font.swiftUIFont(size: secondarySize, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.Inset.control)
                .frame(height: max(34, secondarySize * 1.7))
                .background(Capsule().fill(SnookerFrameProgress.backgroundColor))
                .accessibilityIdentifier("snooker_frame_status")
                .accessibilityValue("\(displayedState.leftFrames)|\(displayedState.currentFrame)|\(displayedState.maxFrames)|\(displayedState.rightFrames)")
            }
        }
    }

    @ViewBuilder
    private func snookerTopCenter(
        preference: ScoreboardTypographyPreference,
        containerSize: CGSize,
        appearance: ScoreboardAppearanceSnapshot
    ) -> some View {
        VStack(spacing: 6) {
            if scoreboardEditing {
                TextField(
                    NSLocalizedString("match_title_placeholder", value: "例如：2026 城市公开赛", comment: ""),
                    text: Binding(
                        get: { matchTitleDraft },
                        set: { matchTitleDraft = ScoreboardMatchTitlePolicy.limitInput($0) }
                    )
                )
                .font(preference.font.swiftUIFont(size: Theme.usesPadLayout ? 18 : 15, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.Inset.control)
                .frame(width: max(150, min(360, containerSize.width * 0.44)), height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.3)))
                .accessibilityIdentifier("snooker_match_title_editor")
                if let pair = state.doubles {
                    Button {
                        playerDraft = pair.names
                        editingPlayers = true
                    } label: {
                        Label(NSLocalizedString("common_names_edit_title", comment: ""), systemImage: "person.2")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, Theme.Inset.field)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(Color.black.opacity(0.3)))
                    }
                    .disabled(scoringLocked)
                    .accessibilityIdentifier("snooker_edit_players")
                }
            } else if let matchTitle {
                let titleFontSize: CGFloat = Theme.usesPadLayout ? 20 : 16
                if titleAccess == MatchTitleAccessState.trial.rawValue {
                    HStack(spacing: max(6, min(12, titleFontSize * 0.32))) {
                        Text(matchTitle)
                            .font(preference.font.swiftUIFont(size: titleFontSize, weight: .bold))
                            .foregroundStyle(matchTitleColor(appearance))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityIdentifier("snooker_match_title")
                        MatchTitleFreeBadge(titleFontSize: titleFontSize)
                    }
                } else {
                    Text(matchTitle)
                        .font(preference.font.swiftUIFont(size: titleFontSize, weight: .bold))
                        .foregroundStyle(matchTitleColor(appearance))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier("snooker_match_title")
                }
            }
            if let pair = displayedState.doubles, !scoreboardEditing {
                doublesRoster(pair, appearance: appearance)
            }
            if !scoreboardEditing { framePill(preference: preference, containerSize: containerSize) }
        }
    }

    /// matchTitle 全局元素色：V2 已配置（.sideCenter 槽）时取元素色，否则保持白色。
    private func matchTitleColor(_ appearance: ScoreboardAppearanceSnapshot) -> Color {
        Color(hex: appearance.styleProfileV2.resolvedMatchTitleTextHex())
    }

    private func commitMatchTitle() {
        let normalized = ScoreboardMatchTitlePolicy.sanitize(matchTitleDraft)
        guard normalized != matchTitle else { return }
        if room != nil {
            commitRoomTitle(normalized)
            return
        }
        let isVip = session.isVIP
        let nextAccess = MatchTitleAccess.authorize(title: normalized, currentAccess: titleAccess, isVip: isVip)
        if normalized != nil && nextAccess == MatchTitleAccessState.none.rawValue {
            pendingTitleDraft = normalized
            matchTitleDraft = matchTitle ?? ""
            showTitleTrialGate = true
            return
        }
        titleAccess = nextAccess
        matchTitle = normalized
        matchTitleDraft = normalized ?? ""
        sessionStore.updateMetadataTitle(normalized, titleAccess: nextAccess)
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    /// 房间内只有首次确认新增抬头且未结算过该场次时才扣减额度（对齐鸿蒙 `commitRoomTitle`）。
    private func commitRoomTitle(_ normalized: String?) {
        guard let room, !room.readOnly else { return }
        let matchId = room.matchID
        let revision = room.startRevision
        let isVip = session.isVIP
        let existing = (matchTitle?.isEmpty == false) || MatchTitleAccess.roomTitleGranted(matchId: matchId, revision: revision)
        if normalized != nil && !existing && !isVip && MatchTitleAccess.remaining() == 0 {
            pendingTitleDraft = normalized
            matchTitleDraft = matchTitle ?? ""
            showTitleTrialGate = true
            return
        }
        guard room.submitSpecialty(.roomTitle(normalized)) else {
            matchTitleDraft = matchTitle ?? ""
            return
        }
        let grantedTitle = normalized ?? matchTitle
        let granted = MatchTitleAccess.confirmRoomTitle(
            matchId: matchId,
            revision: revision,
            title: grantedTitle,
            existing: existing,
            isVip: isVip
        )
        if granted != MatchTitleAccessState.none.rawValue {
            titleAccess = granted
        }
        matchTitleDraft = normalized ?? ""
    }

    /// 本地新开赛：首次为非空抬头扣减一次限免；额度耗尽时清除抬头并提示本场只计分。
    private func authorizeInitialTitleIfNeeded() {
        guard !didAuthorizeInitialTitle else { return }
        didAuthorizeInitialTitle = true
        guard room == nil, initialResumeSessionId == nil else { return }
        let requested = ScoreboardMatchTitlePolicy.sanitize(matchTitle)
        guard requested != nil else {
            titleAccess = MatchTitleAccessState.none.rawValue
            return
        }
        let access = MatchTitleAccess.authorize(title: requested, currentAccess: MatchTitleAccessState.none.rawValue, isVip: session.isVIP)
        titleAccess = access
        if access == MatchTitleAccessState.none.rawValue {
            matchTitle = nil
            matchTitleDraft = ""
            sessionStore.updateMetadataTitle(nil, titleAccess: MatchTitleAccessState.none.rawValue)
            showTitleNotice(NSLocalizedString("match_title_trial_plain", value: "比赛抬头不可用，本场只计分", comment: ""))
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        } else {
            sessionStore.updateMetadataTitle(matchTitle, titleAccess: access)
        }
    }

    private func showTitleNotice(_ message: String) {
        titleNoticeTask?.cancel()
        titleNotice = message
        titleNoticeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            titleNotice = nil
        }
    }

    private func snookerBottomBar() -> some View {
        snookerBottomBarControls(
            controlSize: Theme.usesPadLayout ? 50 : 44,
            spacing: Theme.usesPadLayout ? 8 : 6,
            control: .white
        )
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, Theme.usesPadLayout ? Theme.Inset.control : Theme.sm)
        .padding(.bottom, Theme.padding)
        .offset(y: bottomBarShakeOffset)
    }

    /// 对齐安卓 SnookerBottomBar 的 attentionShake：垂直方向 2 轮衰减抖动，
    /// 每轮 -amp(50ms) → +amp(100ms) → 0(50ms)，振幅 0.75 → 0.585，
    /// 位移手机 5pt / 平板 6pt。
    private func runBottomBarShake() {
        bottomBarShakeTask?.cancel()
        bottomBarShakeOffset = 0
        let distance: CGFloat = Theme.usesPadLayout ? 6 : 5
        let amplitudes: [CGFloat] = [0.75, 0.585]
        bottomBarShakeTask = Task { @MainActor in
            for amplitude in amplitudes {
                withAnimation(.easeInOut(duration: 0.05)) { bottomBarShakeOffset = -amplitude * distance }
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.1)) { bottomBarShakeOffset = amplitude * distance }
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.05)) { bottomBarShakeOffset = 0 }
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard !Task.isCancelled else { return }
            }
        }
    }

    private func snookerBottomBarControls(
        controlSize: CGFloat,
        spacing: CGFloat,
        control: Color
    ) -> some View {
        HStack(spacing: spacing) {
            ForEach(balls, id: \.points) { ball in
                let legal = displayedState.canPot(ball.points)
                Button {
                    guard legal, !scoringLocked else { return }
                    VibrationManager.shared.vibrateLight()
                    send(.potBall(points: ball.points))
                } label: {
                    Group {
                        if ball.points == 1 {
                            HStack(spacing: 0) {
                                Text("x")
                                    .font(typographyPreference.font.swiftUIFont(
                                        size: snookerControlFontSize(text: "x", baseScale: 0.18),
                                        weight: .bold
                                    ))
                                Text("\(displayedState.redBallsRemaining)")
                                    .font(typographyPreference.font.swiftUIFont(
                                        size: snookerControlFontSize(text: "\(displayedState.redBallsRemaining)", baseScale: 0.3),
                                        weight: .bold
                                    ))
                            }
                        } else {
                            Text(ball.label)
                                .font(typographyPreference.font.swiftUIFont(
                                    size: snookerControlFontSize(text: ball.label, baseScale: 0.34),
                                    weight: .bold
                                ))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: controlSize, height: controlSize)
                    .background(Circle().fill(ball.color))
                    .overlay(Circle().strokeBorder(control, lineWidth: 1))
                    .opacity(legal ? 1 : 0.45)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("snooker_ball_\(ball.points)")
                .disabled(scoringLocked || !legal)
            }
            Rectangle()
                .fill(control.opacity(0.24))
                .frame(width: 1, height: Theme.usesPadLayout ? 36 : 28)
                .accessibilityHidden(true)
            Button {
                guard !scoringLocked else { return }
                VibrationManager.shared.vibrateLight()
                foulSwitchTurn = true
                foulReds = 0
                wrongOrder = false
                restorePosition = false
                showFoulPanel = true
            } label: {
                Text(NSLocalizedString("chase_chalk_foul", comment: "Compact billiards foul label"))
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(control)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .frame(width: controlSize, height: controlSize)
                    .background(Circle().fill(control.opacity(0.14)))
                    .overlay(Circle().strokeBorder(control.opacity(0.24), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("snooker_foul_button", comment: ""))
            .accessibilityIdentifier("snooker_foul_button")
            .disabled(scoringLocked || displayedState.finished)
            Button {
                guard !scoringLocked else { return }
                VibrationManager.shared.vibrateLight()
                send(.handover)
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(control)
                    .frame(width: controlSize, height: controlSize)
                    .background(Circle().fill(control.opacity(0.14)))
                    .overlay(Circle().strokeBorder(control.opacity(0.24), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("snooker_handover", comment: ""))
            .accessibilityIdentifier("snooker_handover")
            .disabled(scoringLocked || displayedState.finished)
        }
    }

    private func snookerControlFontSize(text: String, baseScale: CGFloat) -> CGFloat {
        ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .twoSide,
                containerSize: CGSize(width: 50, height: 50),
                nameText: "",
                scoreText: "",
                secondaryText: text,
                preference: typographyPreference,
                horizontalPadding: 4,
                secondaryBaseScale: baseScale,
                isLargeScreen: Theme.usesPadLayout
            )
        ).secondaryFontSize
    }

    private var snookerFoulOverlay: some View {
        GeometryReader { proxy in
            let panelWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: 320,
                padPreferredWidth: 420
            )
            let compact = proxy.size.height < 430
            let extra = displayedState.nextBallStage == .color
            let special = extra ? "extraRed" : "free"
            let specialPoints = (1...6).first { displayedState.canPot($0, special: special) }

            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { dismissFoulPanel() }

                VStack(spacing: 0) {
                    Text(compact ? snookerFoulCurrentSideText : NSLocalizedString("snooker_foul_row_title", comment: ""))
                        .font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .padding(.horizontal, Theme.Inset.snookerAction).frame(maxWidth: .infinity).frame(height: 54)
                    BilliardsPanelContent(maxHeight: max(100, proxy.size.height - 86)) {
                        VStack(spacing: compact ? 2 : 12) {
                            if !compact {
                                Text(snookerFoulCurrentSideText)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .lineLimit(1).minimumScaleFactor(0.75).frame(height: 28)
                            }
                            HStack(spacing: 0) {
                                snookerFoulTurnButton(
                                    NSLocalizedString("snooker_foul_switch_turn", value: "换手", comment: ""),
                                    switchTurn: true
                                )
                                snookerFoulTurnButton(
                                    NSLocalizedString("snooker_foul_continue", value: "犯规方继续", comment: ""),
                                    switchTurn: false
                                )
                            }
                            .padding(Theme.xs)
                            .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
                            if displayedState.doubles != nil {
                                Toggle(NSLocalizedString("snooker_order_error", value: "打错顺序", comment: ""), isOn: $wrongOrder)
                                    .font(.subheadline).foregroundStyle(.white)
                                    .trailingSwitchClearance()
                                if wrongOrder {
                                    Text(NSLocalizedString(
                                        "snooker_order_error_hint",
                                        value: "由实际击球人判罚，对方获罚分；搭档失去该次机会；要求重打仍由实际犯规人进行。",
                                        comment: ""
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.75))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                }
                                if !foulSwitchTurn && displayedState.nextBallStage != .black {
                                    Toggle(NSLocalizedString("snooker_restore", comment: ""), isOn: $restorePosition)
                                        .font(.subheadline).foregroundStyle(.white)
                                        .trailingSwitchClearance()
                                }
                            }
                            HStack(spacing: 8) {
                                ForEach(displayedState.nextBallStage == .black ? [7] : [4, 5, 6, 7], id: \.self) { points in
                                    snookerFoulPointButton(points)
                                }
                            }
                            .frame(height: 56)
                            if displayedState.redBallsRemaining > 0 {
                                HStack(spacing: 8) {
                                    Circle().fill(.red).frame(width: 12, height: 12)
                                    Text(NSLocalizedString("snooker_foul_reds", comment: ""))
                                        .font(.system(size: 14)).lineLimit(2).minimumScaleFactor(0.75)
                                    Spacer(minLength: 0)
                                    redStep(-1)
                                    Text(String(foulReds)).bold().monospacedDigit().frame(width: 28)
                                        .accessibilityIdentifier("snooker_foul_reds")
                                    redStep(1)
                                }
                                .frame(minHeight: 48).foregroundStyle(.white)
                            }
                            if let points = specialPoints {
                                Button {
                                    guard !scoringLocked else { return }
                                    dismissFoulPanel()
                                    VibrationManager.shared.vibrateLight()
                                    send(.potBallAsSide(side: displayedState.striker, points: points, special: special))
                                } label: {
                                    let title = extra
                                        ? NSLocalizedString("snooker_extra_red", comment: "")
                                        : NSLocalizedString("snooker_free_ball", comment: "")
                                    Text("\(title) +\(points)")
                                        .font(.system(size: 14, weight: .medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity, minHeight: 36)
                                        .foregroundStyle(.white)
                                        .background(Capsule().fill(Color.white.opacity(0.14)))
                                }
                                .buttonStyle(.plain)
                                .disabled(foulReds > 0)
                                .opacity(foulReds > 0 ? 0.4 : 1)
                                .accessibilityIdentifier("snooker_special_pot")
                            }
                        }
                        .padding(.horizontal, Theme.padding)
                    }
                }
                .padding(.bottom, Theme.spacing)
                .frame(width: panelWidth)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.scoreboardDialogSurface)
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    ScoreboardDialogCloseButton(
                        action: dismissFoulPanel,
                        accessibilityIdentifier: "snooker_foul_close"
                    )
                    .padding([.top, .trailing], Theme.Inset.control)
                }
                .onTapGesture {}
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
    }

    private func redStep(_ delta: Int) -> some View {
        let enabled = (0...displayedState.redBallsRemaining).contains(foulReds + delta)
        return Button {
            foulReds += delta
        } label: {
            Image(systemName: delta > 0 ? "plus" : "minus")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35)
        .accessibilityIdentifier(delta > 0 ? "snooker_red_increment" : "snooker_red_decrement")
    }

    private var snookerFoulCurrentSideText: String {
        let name = state.striker == .left ? leftName : rightName
        return name + " " + NSLocalizedString("snooker_foul_button", comment: "")
    }

    private func snookerFoulTurnButton(_ title: String, switchTurn: Bool) -> some View {
        let selected = foulSwitchTurn == switchTurn
        return Button {
            VibrationManager.shared.vibrateLight()
            foulSwitchTurn = switchTurn
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.68))
                .frame(maxWidth: .infinity)
                .frame(height: ScoreboardConstants.minimumTouchTarget)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(selected ? Theme.primary : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private func snookerFoulPointButton(_ points: Int) -> some View {
        Button {
            guard LocalScoreboardMutationPolicy.allowsMutation(
                isEditing: scoreboardEditing,
                finished: state.finished,
                scoringLocked: scoringLocked
            ) else { return }
            VibrationManager.shared.vibrateLight()
            if state.doubles != nil {
                send(.doubles(.foul(points: points, reds: foulReds, switchTurn: foulSwitchTurn,
                                    originalPosition: !foulSwitchTurn && restorePosition, wrongOrder: wrongOrder)))
            } else {
                send(.foul(pointsToOpponent: points, switchTurn: foulSwitchTurn, redsPocketed: foulReds == 0 ? nil : foulReds))
            }
            dismissFoulPanel()
        } label: {
            VStack(spacing: 3) {
                Text("+\(points)").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                HStack(spacing: 3) {
                    ForEach(points == 4 ? [1, 2, 3, 4] : [points], id: \.self) { ball in
                        let colors: [Color] = [.red, .yellow, .green, .brown, .blue, .pink, .black]
                        Circle().fill(colors[ball - 1]).frame(width: 6, height: 6)
                            .overlay(Circle().stroke(.white.opacity(0.24), lineWidth: 0.5))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("+\(points) \(snookerFoulBallLabel(points))")
            .background(Theme.Billiards.foul.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("snooker_foul_\(points)")
    }

    private func snookerFoulBallLabel(_ points: Int) -> String {
        switch points {
        case 5:
            NSLocalizedString("snooker_foul_label_5", value: "蓝", comment: "")
        case 6:
            NSLocalizedString("snooker_foul_label_6", value: "粉", comment: "")
        case 7:
            NSLocalizedString("snooker_foul_label_7", value: "黑", comment: "")
        default:
            NSLocalizedString("snooker_foul_label_4", value: "红/黄/绿/棕", comment: "")
        }
    }

    private func dismissFoulPanel() {
        showFoulPanel = false
    }

    private var settleSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(NSLocalizedString("snooker_concede_manual", value: "认输 / 人工判胜", comment: "")).font(.headline)
                Text(NSLocalizedString("snooker_settle_frame_title", value: "选择本局胜方", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("", selection: $settleWinner) {
                    Text(leftName).tag(MatchSide.left)
                    Text(rightName).tag(MatchSide.right)
                }
                .pickerStyle(.segmented)
                Button(NSLocalizedString("snooker_settle_frame", value: "结算本局", comment: "")) {
                    guard !scoringLocked else { return }
                    VibrationManager.shared.vibrateMedium()
                    settleCurrentFrame(winner: settleWinner)
                    showSettlePanel = false
                }
                .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.textOnPrimary)
                Spacer()
            }
            .padding(Theme.lg)
            .navigationTitle(NSLocalizedString("snooker_settle_frame", value: "结算本局", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ModalCloseButton { showSettlePanel = false }
                        .font(.system(size: 17, weight: .semibold))
                }
            }
        }
        .environment(\.font, .body)
        .presentationDetents([.height(260)])
    }

    private var snookerRecordSheet: some View {
        NavigationStack {
            Group {
                if actionLog.isEmpty {
                    ContentUnavailableView(
                        NSLocalizedString("record_empty", value: "暂无记录", comment: ""),
                        systemImage: "list.bullet.rectangle"
                    )
                } else {
                    List(Array(actionLog.enumerated()).reversed(), id: \.offset) { _, raw in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(snookerRecordTitle(raw))
                                .font(.body.weight(.medium))
                            Text(snookerRecordScore(raw))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(NSLocalizedString("record", value: "记录", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ModalCloseButton { showRecordPanel = false }
                }
            }
        }
        .environment(\.font, .body)
        .presentationDetents([.medium, .large])
    }

    private func snookerRecordTitle(_ raw: String) -> String {
        let code = snookerNormalizedRecordCode(raw)
        if code.contains("potball") || code.hasPrefix("snooker_pot") {
            return NSLocalizedString("snooker_record_pot", value: "进球", comment: "")
        }
        if code.contains("foul") { return NSLocalizedString("snooker_foul_button", value: "犯规", comment: "") }
        if code.contains("handover") { return NSLocalizedString("snooker_handover", value: "交杆", comment: "") }
        if code.contains("settleframe") { return NSLocalizedString("snooker_settle_frame", value: "结算本局", comment: "") }
        if code == "undo" { return NSLocalizedString("undone", value: "已撤销", comment: "") }
        if code == "reset" { return NSLocalizedString("has_been_reset", value: "已重置", comment: "") }
        if code.contains("rerack") { return NSLocalizedString("snooker_record_rerack", value: "重摆本局", comment: "") }
        if code.contains("chooseblack") { return NSLocalizedString("snooker_deciding_black", value: "争黑", comment: "") }
        if code.contains("chooseopeners") { return NSLocalizedString("snooker_next_frame_starters", value: "下一局开球与首位", comment: "") }
        if code.contains("correct") { return NSLocalizedString("snooker_correct_players", value: "校正击球人", comment: "") }
        if code.contains("doubles") { return NSLocalizedString("snooker_correct_players", value: "校正击球人", comment: "") }
        if code.contains("admincorrect") || code == "snooker_edit_names" { return NSLocalizedString("edit", value: "编辑", comment: "") }
        return code.replacingOccurrences(of: "_", with: " ")
    }

    private func snookerRecordScore(_ raw: String) -> String {
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
        let scores = parts[safe: 3].map(String.init) ?? ""
        let frames = parts[safe: 4].map(String.init) ?? ""
        return frames.isEmpty ? scores : "\(scores)  ·  \(frames)"
    }

    private func send(_ intent: SnookerIntent) {
        if let room {
            if let action = CueRoomRules.snookerAction(intent) { room.submitSpecialty(action) }
            return
        }
        guard !linkScoringLocked, terminalFrameHold.value == nil,
              !state.frameCompletePending || intent == .finishMatch else { return }
        sessionStore.send(
            intent,
            linked: linkedMatch,
            completion: { previous, next, _ in
                projectAcceptedSnookerIntent(intent, previous: previous, next: next)
            },
            afterFinalized: { _, next, _ in
                if next.finished { _ = saveRecord() }
            }
        )
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        room != nil || watchSessionId != nil || linkScoringLocked
    }

    private var matchEndKind: MatchEndKind {
        matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .snooker)
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            if matchEndLinkedLocked {
                sessionStore.clearEarlyFinishRequest()
            } else {
                sessionStore.requestEarlyFinish()
            }
            manualFinishRequested = true
            send(.finishMatch)
        case .pause:
            pauseMatchAndExit()
        case .discard:
            discardMatchAndExit()
        case .saveCompleted:
            break
        }
    }

    /// 保存进度并退出：先等待本板最新快照落盘并隐藏首页入口，再退出页面。
    private func pauseMatchAndExit() {
        sessionStore.persistSnapshot { success in
            guard success else { return }
            Task { @MainActor in
                do {
                    try await MatchEndSession.pause(sessionID: sessionStore.sessionId)
                    suppressExitSnapshot = true
                    performScoreboardExit(
                        onNavigationBack: onNavigationBack,
                        dismiss: dismiss
                    )
                } catch {
                    showPersistenceError = true
                }
            }
        }
    }

    /// 结束并丢弃：停止快照写回并清除草稿，不生成正式记录。
    private func discardMatchAndExit() {
        suppressExitSnapshot = true
        Task { @MainActor in
            await sessionStore.prepareForDiscard()
            do {
                try await MatchEndSession.discard(sessionID: sessionStore.sessionId)
            } catch {
                suppressExitSnapshot = false
                sessionStore.cancelDiscardPreparation()
                showPersistenceError = true
                return
            }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }

    private func projectAcceptedSnookerIntent(
        _ intent: SnookerIntent,
        previous: SnookerState,
        next: SnookerState
    ) {
        if linkedMatch != nil {
            readLinkedRecordContext()
            if next.finished { showGameOverDialog = true }
            return
        }
        if let pair = next.doubles, pair.names != previous.doubles?.names { syncDoublesNames(pair) }
        actionCount += 1
        actionLog.append(ReducerScoreboardRecordPersistence.snapshot(
            code: intent.isPlayerRename ? "snooker_edit_names" : String(describing: intent),
            scores: [next.leftScore, next.rightScore],
            setScores: [next.leftFrames, next.rightFrames]
        ))
        appendSnookerAction(intent, previousState: previous)
        if case .settleFrame = intent {
            // The manual settlement already captured the previous frame score.
        } else if next.leftFrames != previous.leftFrames || next.rightFrames != previous.rightFrames {
            let winner: MatchSide = next.leftFrames > previous.leftFrames ? .left : .right
            detailedActions.append(snookerDetailedAction(
                type: .setFinished,
                team: winner == .left ? .team1 : .team2,
                code: "snooker_auto_settle_frame",
                setNumber: previous.currentFrame,
                scores: [next.leftScore, next.rightScore],
                setScores: [next.leftFrames, next.rightFrames]
            ))
        }
        persistRecordContext()
        if next.finished { showGameOverDialog = true }
    }

    private func confirmPendingFrame() {
        if room != nil {
            send(.confirmNextFrame)
            return
        }
        guard state.frameCompletePending, !linkScoringLocked else { return }
        sessionStore.send(.confirmNextFrame, linked: linkedMatch, completion: { _, next, _ in
            if linkedMatch != nil {
                readLinkedRecordContext()
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                return
            }
            actionCount += 1
            actionLog.append(ReducerScoreboardRecordPersistence.snapshot(
                code: String(describing: SnookerIntent.confirmNextFrame),
                scores: [next.leftScore, next.rightScore],
                setScores: [next.leftFrames, next.rightFrames]
            ))
            persistRecordContext()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        })
    }

    private func settleCurrentFrame(winner: MatchSide) {
        if room != nil {
            send(.settleFrame(winner: winner))
            return
        }
        guard !scoringLocked else { return }
        sessionStore.send(
            .settleFrame(winner: winner),
            linked: linkedMatch,
            completion: { previous, next, _ in
                if linkedMatch != nil {
                    readLinkedRecordContext()
                } else {
                    actionCount += 1
                    actionLog.append(ReducerScoreboardRecordPersistence.snapshot(
                        code: String(describing: SnookerIntent.settleFrame(winner: winner)),
                        scores: [previous.leftScore, previous.rightScore],
                        setScores: [next.leftFrames, next.rightFrames]
                    ))
                    appendSnookerAction(.settleFrame(winner: winner), previousState: previous)
                    persistRecordContext()
                }
                if next.frameCompletePending {
                    LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                } else {
                    // The held terminal frame must be the exact authoritative
                    // pre-settlement state, including any point queued just before
                    // the settlement tap.
                    terminalFrameHold.begin(previous) {
                        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                        if state.finished { showGameOverDialog = true }
                    }
                }
            },
            afterFinalized: { _, next, _ in
                if next.finished { _ = saveRecord() }
            }
        )
    }

    private func cancelTerminalFramePresentation() {
        terminalFrameHold.cancel()
    }

    private func undo() -> Bool {
        if let room {
            guard let adapter = room.adapter as? NativeSpecialtyAdapter,
                  let root = adapter.data(room.projected),
                  let match = CueRoomRules(game: "snooker").snookerMatch(root),
                  !match.finished,
                  let version = root["session"]?["version"]?.roomInt,
                  let timeline = root["session"]?["intentTimeline"]?.arrayValue,
                  !timeline.isEmpty else { return false }
            return room.submitSpecialty(.snookerUndo(expectedVersion: version))
        }
        guard !linkScoringLocked,
              (!state.frameCompletePending || state.doubles != nil),
              (!state.finished || (linkedMatch == nil && (terminalFrameHold.value != nil || state.doubles != nil))) else { return false }
        cancelTerminalFramePresentation()
        let oldNames = state.doubles?.names
        return sessionStore.undo(linked: linkedMatch) { success, restored in
            guard success else { return }
            if let pair = restored.doubles, pair.names != oldNames { syncDoublesNames(pair) }
            actionLog = sessionStore.recordContext.actionLog
            detailedActions = sessionStore.recordContext.detailedActions
            actionCount = sessionStore.recordContext.actionCount
            showGameOverDialog = restored.finished
        }
    }
    private func exit() {
        if room != nil, let onNavigationBack {
            onNavigationBack()
            return
        }
        cancelTerminalFramePresentation()
        if let id = watchSessionId {
            watchLinkService.leaveSessionIfMatchFinished(id)
        }
        let skipSave = watchSessionId != nil || suppressExitSnapshot
        sessionStore.flush {
            if !skipSave { _ = saveRecord() }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }
    private func registerSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(snapshot: syncSnapshot) { intent in
            guard LocalScoreboardMutationPolicy.allowsMutation(
                isEditing: scoreboardEditing,
                finished: state.finished,
                scoringLocked: scoringLocked
            ) else { return }
            switch intent {
            case .addLeft: send(.potBallAsSide(side: snookerLogicalSide(onScreen: .left), points: 1))
            case .addRight: send(.potBallAsSide(side: snookerLogicalSide(onScreen: .right), points: 1))
            case .subtractLeft, .subtractRight, .undo: _ = undo()
            case .exchangeSides: send(.exchangeSides)
            default: break
            }
        }
    }
    private func syncSnapshot() -> LocalScoreboardDisplayState {
        let display = displayedState
        var snapshot = LocalScoreboardDisplayState(
            gameID: GameType.snooker.canonicalScoreboardIdentifier,
            // 显示端顶部只承载用户设置的真实比赛抬头；未设置时留空隐藏标题带。
            title: matchTitle ?? "",
            leftName: snookerName(onScreen: .left),
            rightName: snookerName(onScreen: .right),
            leftScore: "\(snookerValue(onScreen: .left, left: display.leftScore, right: display.rightScore))",
            rightScore: "\(snookerValue(onScreen: .right, left: display.leftScore, right: display.rightScore))",
            leftDetail: String.localizedStringWithFormat(NSLocalizedString("sync_sets_format", value: "%d 局", comment: ""), snookerValue(onScreen: .left, left: display.leftFrames, right: display.rightFrames)),
            rightDetail: String.localizedStringWithFormat(NSLocalizedString("sync_sets_format", value: "%d 局", comment: ""), snookerValue(onScreen: .right, left: display.leftFrames, right: display.rightFrames)),
            themeID: ScoreboardAppearanceSnapshot.current().theme.rawValue,
            fontID: typographyPreference.font.rawValue,
            scoreMultiplier: typographyPreference.scoreMultiplier,
            nameMultiplier: typographyPreference.nameMultiplier,
            secondaryMultiplier: typographyPreference.secondaryMultiplier,
            finished: display.finished,
            revision: 0,
            leftSets: snookerValue(onScreen: .left, left: display.leftFrames, right: display.rightFrames),
            rightSets: snookerValue(onScreen: .right, left: display.leftFrames, right: display.rightFrames)
        )
        snapshot.matchTitleTrial = matchTitle != nil && titleAccess == MatchTitleAccessState.trial.rawValue
        // 显示端顶部信息条/单杆分（对齐安卓 snooker sportState 键，逻辑侧口径）。
        var sport: [String: ScoreboardDisplayValue] = [
            "snookerLeftBreak": .integer(display.leftBreak),
            "snookerRightBreak": .integer(display.rightBreak),
            "snookerMaxFrames": .integer(display.maxFrames),
            "currentSet": .integer(display.currentFrame),
            "team0ScreenSide": .string(display.sidesSwapped ? "right" : "left"),
            "servingTeam": .string(display.striker == .left ? "team_0" : "team_1")
        ]
        if let pair = display.doubles {
            SnookerDisplayRoster(pair: pair, state: display).write(to: &sport)
        }
        snapshot.externalState = ScoreboardDisplayState.enriched(compact: snapshot, layoutKind: .twoSide, sportState: sport)
        return snapshot
    }
    private func resetMatch() {
        if room != nil {
            send(.reset)
            return
        }
        guard !linkScoringLocked else { return }
        if linkedMatch != nil {
            linkedActionNotice = BilliardsWatchLink.resetUnavailableMessage
            return
        }
        cancelTerminalFramePresentation()
        var resetState = SnookerState.initial(
            striker: state.firstBreaker,
            maxFrames: state.maxFrames,
            initialReds: state.initialReds
        )
        resetState.doubles = state.doubles?.restarting(breaker: state.firstBreaker)
        sessionStore.resetRuntime(to: resetState) { _ in
            actionLog = sessionStore.recordContext.actionLog
            detailedActions = sessionStore.recordContext.detailedActions
            actionCount = sessionStore.recordContext.actionCount
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        foulSwitchTurn = true
        showSettlePanel = false
        showFoulPanel = false
        showGameOverDialog = false
        manualFinishRequested = false
    }
    private func applyEditNames(left: String, right: String) {
        guard state.doubles == nil else { return }
        if let room {
            for (screen, name) in [(MatchSide.left, left), (.right, right)] where name != snookerName(onScreen: screen) {
                room.submitSpecialty(.rename(seat: snookerLogicalSide(onScreen: screen) == .left ? 0 : 1, name: name))
            }
            return
        }
        guard !scoringLocked else { return }
        if linkedMatch != nil {
            if left != snookerName(onScreen: .left) || right != snookerName(onScreen: .right) {
                linkedActionNotice = BilliardsWatchLink.renameUnavailableMessage
            }
            return
        }
        for (screen, name) in [(MatchSide.left, left), (.right, right)] where !name.isEmpty {
            if snookerLogicalSide(onScreen: screen) == .left {
                leftName = name
            } else {
                rightName = name
            }
        }
        sessionStore.updateParticipants([
            .init(id: TeamID.team0.rawValue, name: leftName, role: "team"),
            .init(id: TeamID.team1.rawValue, name: rightName, role: "team")
        ])
        actionCount += 1
        actionLog.append(ReducerScoreboardRecordPersistence.snapshot(code: "edit_names", scores: [state.leftScore, state.rightScore], setScores: [state.leftFrames, state.rightFrames]))
        detailedActions.append(snookerDetailedAction(type: .stateChanged, code: "snooker_edit_names"))
        persistRecordContext()
    }

    private func adjustSnookerScore(side: MatchSide, delta: Int) {
        guard delta != 0, !scoringLocked else { return }
        if let room {
            room.submitSpecialty(.score(seat: side == .left ? 0 : 1, delta: delta))
            return
        }
        sessionStore.sendDerived(
            { current in
                let left = max(0, current.leftScore + (side == .left ? delta : 0))
                let right = max(0, current.rightScore + (side == .right ? delta : 0))
                guard left != current.leftScore || right != current.rightScore else { return nil }
                return .adminCorrect(left: left, right: right, striker: current.striker)
            },
            linked: linkedMatch,
            completion: { intent, previous, next, _ in
                projectAcceptedSnookerIntent(intent, previous: previous, next: next)
            },
            afterFinalized: { _, _, next, _ in
                if next.finished { _ = saveRecord() }
            }
        )
        showGameOverDialog = false
    }

    private func appendSnookerAction(_ intent: SnookerIntent, previousState: SnookerState) {
        let type: DetailedScoreActionType
        let team: RecordTeam?
        let delta: Int?
        let code: String
        var recordedScores: [Int]?
        var recordedSetScores: [Int]?
        switch intent {
        case .potBall(let points):
            type = .scoreChanged
            team = previousState.striker == .left ? .team1 : .team2
            delta = points
            code = "snooker_pot_\(points)"
        case .potBallAsSide(let side, let points, _):
            type = .scoreChanged
            team = side == .left ? .team1 : .team2
            delta = points
            code = "snooker_pot_\(points)"
        case .doubles(.foul(let rawPoints, _, let switchTurn, _, _)), .foul(let rawPoints, let switchTurn, _):
            let points = previousState.foulPoints(rawPoints)
            type = .foul; team = snookerFoulRecordTeam(fouler: previousState.striker); delta = points
            code = "snooker_foul_\(points)_\(switchTurn ? "switch" : "continue")"
        case .foulFromSide(let side, let rawPoints, let switchTurn, _):
            let points = previousState.foulPoints(rawPoints)
            type = .foul; team = snookerFoulRecordTeam(fouler: side); delta = points
            code = "snooker_foul_\(points)_\(switchTurn ? "switch" : "continue")"
        case .miss:
            type = .serveChanged; team = state.striker == .left ? .team1 : .team2; delta = nil; code = "snooker_miss"
        case .missFromPanel(let side):
            type = .serveChanged; team = side == .left ? .team2 : .team1; delta = nil; code = "snooker_miss"
        case .handover:
            type = .serveChanged; team = state.striker == .left ? .team1 : .team2; delta = nil; code = "snooker_handover"
        case .handoverFromPanel(let side):
            type = .serveChanged; team = side == .left ? .team2 : .team1; delta = nil; code = "snooker_handover"
        case .settleFrame(let winner):
            type = .setFinished; team = winner == .left ? .team1 : .team2; delta = nil; code = "snooker_settle_frame"
            recordedScores = [previousState.leftScore, previousState.rightScore]
            recordedSetScores = [state.leftFrames, state.rightFrames]
        case .doubles, .adminCorrect:
            type = .stateChanged; team = nil; delta = nil; code = "snooker_edit"
        case .finishMatch:
            type = .matchFinished; team = nil; delta = nil; code = "finish"
        case .reset:
            type = .reset; team = nil; delta = nil; code = "reset"
        case .confirmStriker(let side):
            type = .serveChanged; team = side == .left ? .team1 : .team2; delta = nil; code = "snooker_striker"
        case .confirmNextFrame:
            return
        case .exchangeSides:
            type = .sideChanged; team = nil; delta = nil; code = "exchange_side"
        }
        detailedActions.append(snookerDetailedAction(
            type: type,
            team: team,
            delta: delta,
            code: code,
            setNumber: previousState.currentFrame,
            scores: recordedScores,
            setScores: recordedSetScores
        ))
    }

    private func persistRecordContext() {
        sessionStore.updateRecordContext(
            actionLog: actionLog,
            detailedActions: detailedActions,
            actionCount: actionCount
        )
    }

    private func snookerDetailedAction(
        type: DetailedScoreActionType,
        team: RecordTeam? = nil,
        delta: Int? = nil,
        code: String,
        setNumber: Int? = nil,
        scores: [Int]? = nil,
        setScores: [Int]? = nil
    ) -> DetailedScoreAction {
        var participants: [ParticipantScoreSnapshot] = []
        if let pair = state.doubles, let actor = pair.lastShooter,
           type == .scoreChanged || type == .foul || code == "snooker_handover" || code == "snooker_miss" {
            participants = [.init(id: "snooker_\(actor)", name: pair.names[actor], score: pair.personalPoints[actor], role: "striker")]
        }
        return DetailedScoreAction(
            type: type,
            epochMilliseconds: ReducerScoreboardRecordPersistence.nowMilliseconds(),
            team: team,
            scores: scores ?? [state.leftScore, state.rightScore],
            setScores: setScores ?? [state.leftFrames, state.rightFrames],
            setNumber: setNumber ?? state.currentFrame,
            scoreChange: delta,
            winner: type == .setFinished ? team : nil,
            participants: participants,
            operationCode: code,
            summary: "reds=\(state.redBallsRemaining);stage=\(state.nextBallStage.rawValue);striker=\(state.striker.rawValue)"
        )
    }

    private func applyAuthoritativeSnooker(_ update: PhoneWatchLinkService.LinkedSnapshotUpdate) {
        let installed = sessionStore.installLinkedUpdate(update)
        readLinkedRecordContext()
        guard installed else { return }
        cancelTerminalFramePresentation()
        showFoulPanel = false
        showSettlePanel = false
        showGameOverDialog = state.finished
        manualFinishRequested = false
    }

    private func readLinkedRecordContext() {
        let context = sessionStore.recordContext
        actionLog = context.actionLog
        detailedActions = context.detailedActions
        actionCount = context.actionCount
    }

    private func startNewMatch() {
        let previousIdentityRecord = recordID
        guard !scoringLocked, !isStartingNewMatch else { return }
        if let watchSessionId {
            do {
                try watchLinkService.startNextIntentMatch(sessionId: watchSessionId)
            } catch {
                linkedActionNotice = error.localizedDescription
            }
            return
        }
        isStartingNewMatch = true
        let finishedStore = sessionStore
        finishedStore.persistSnapshot { persisted in
            guard persisted, saveRecord() else {
                isStartingNewMatch = false
                return
            }
            let newStartedAt = Date()
            let newRecordID = UUID().uuidString
            do {try GroupBilliardsPersistence.shared.inheritSource(from:previousIdentityRecord,to:newRecordID)} catch {ScoreboardPersistenceFailureReporter.report(error,context:"Group rematch source");isStartingNewMatch=false;return}
            // 再来一场重新结算抬头限免：用尽时本场只计分。
            let requestedTitle = matchTitle
            var nextTitle = requestedTitle
            var nextTitleAccess = titleAccess
            var titleExhausted = false
            if requestedTitle != nil {
                let access = MatchTitleAccess.authorize(
                    title: requestedTitle,
                    currentAccess: MatchTitleAccessState.none.rawValue,
                    isVip: session.isVIP
                )
                if access == MatchTitleAccessState.none.rawValue {
                    nextTitle = nil
                    nextTitleAccess = MatchTitleAccessState.none.rawValue
                    titleExhausted = true
                } else {
                    nextTitleAccess = access
                }
            }
            var freshState = SnookerState.initial(
                striker: state.firstBreaker,
                maxFrames: state.maxFrames,
                initialReds: state.initialReds
            )
            freshState.doubles = state.doubles?.restarting(breaker: state.firstBreaker)
            let freshStore = BilliardsSessionStore(
                gameType: .snooker,
                state: freshState,
                reducer: SnookerReducer(),
                participants: [
                    .init(id: TeamID.team0.rawValue, name: leftName, role: "team"),
                    .init(id: TeamID.team1.rawValue, name: rightName, role: "team")
                ],
                startedAt: newStartedAt,
                recordID: newRecordID,
                metadataTitle: nextTitle,
                metadataTitleAccess: nextTitleAccess
            )
            freshStore.persistSnapshot { freshSaved in
                isStartingNewMatch = false
                guard freshSaved else { return }
                sessionStore = freshStore
                startedAt = newStartedAt
                recordID = newRecordID
                matchTitle = nextTitle
                matchTitleDraft = nextTitle ?? ""
                titleAccess = nextTitleAccess
                if titleExhausted {
                    showTitleNotice(NSLocalizedString("match_title_trial_plain", value: "比赛抬头不可用，本场只计分", comment: ""))
                }
                ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: newRecordID)
                actionCount = 0
                actionLog.removeAll()
                detailedActions.removeAll()
                showFoulPanel = false
                showSettlePanel = false
                showRecordPanel = false
                foulSwitchTurn = true
                settleWinner = freshState.striker
                scoreboardEditing = false
                manualFinishRequested = false
                showGameOverDialog = false
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
        }
    }
    @discardableResult
    private func saveRecord() -> Bool {
        guard room == nil else { return true }
        if watchSessionId != nil { return true }
        if state.finished, sessionStore.hasCommittedFinishedRecord {
            return true
        }
        var projectConfiguration = ScoreboardRecordConfiguration.snooker(state: state)
        if let matchTitle {
            projectConfiguration["matchTitle"] = matchTitle
        }
        if titleAccess != MatchTitleAccessState.none.rawValue {
            projectConfiguration["snookerTitleAccess"] = titleAccess
        }
        let earlyFinish = sessionStore.earlyFinishRequested && state.finished && watchSessionId == nil && room == nil
        let success = ReducerScoreboardRecordPersistence.saveRecord(
            id: recordID, gameType: .snooker, startedAt: startedAt,
            leftName: leftName, rightName: rightName,
            left: state.leftScore, right: state.rightScore,
            leftSets: state.leftFrames, rightSets: state.rightFrames,
            winnerIdentity: state.doubles != nil && state.leftFrames != state.rightFrames && !earlyFinish
                ? .team(state.leftFrames > state.rightFrames ? .team0 : .team1) : nil,
            actionCount: actionCount, actions: actionLog, detailedActions: detailedActions, undoStates: sessionStore.undoStates, finished: state.finished, snapshot: state,
            sessionSnapshotData: sessionStore.encodedResumeBundle,
            extra: earlyFinish ? [MatchEndSession.endedEarlyKey: true] : [:],
            projectConfiguration: projectConfiguration,
            finishedSessionId: sessionStore.sessionId,
            finishedCommitCoordinator: sessionStore.finishedCommitCoordinator,
            replaceCommittedFinishedRecord: sessionStore.shouldReplaceCommittedFinishedRecord
        )
        if success, state.finished, actionCount > 0 {
            sessionStore.markFinishedRecordCommitted()
        }
        if !success { showPersistenceError = true }
        return success
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private extension Array {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}

private struct SnookerPlayerOverlay: View {
    let pair: SnookerDoubles
    let currentTurn: MatchSide
    let sidesSwapped: Bool
    let cancel: () -> Void
    let select: (SnookerDoublesCommand) -> Void
    @State private var leftSecond: Bool?
    @State private var rightSecond: Bool?
    @State private var blackTeam: Int?
    @State private var selectedSeat: Int?

    private var orderedTeams: [Int] {
        sidesSwapped ? [1, 0] : [0, 1]
    }

    private var effectiveSelectedSeat: Int {
        selectedSeat ?? pair.seat(currentTurn)
    }

    private var title: String {
        if pair.choosingOpeners {
            return NSLocalizedString("snooker_next_frame_starters", value: "下一局开球与首位", comment: "")
        }
        if pair.choosingBlack {
            return NSLocalizedString("snooker_deciding_black", value: "争黑", comment: "")
        }
        return NSLocalizedString("snooker_correct_players", value: "校正击球人", comment: "")
    }

    private var subtitle: String? {
        if pair.choosingOpeners {
            let breakerTeam = pair.frameBreaker == .left
                ? "\(pair.names[0]) / \(pair.names[1])"
                : "\(pair.names[2]) / \(pair.names[3])"
            return NSLocalizedString("snooker_next_frame_opens", value: "下一局开球", comment: "") + "：" + breakerTeam
        }
        if pair.choosingBlack {
            return NSLocalizedString(
                "snooker_deciding_black_hint",
                value: "现场抽签后录入先打队，再由该队选择任一队员先打。",
                comment: ""
            )
        }
        return NSLocalizedString(
            "snooker_correct_hint",
            value: "记分员误录可纠正，不罚分；选择后确认。",
            comment: ""
        )
    }

    var body: some View {
        ZStack {
            Theme.scoreboardDialogScrim.ignoresSafeArea()
            VStack(spacing: 14) {
                Text(title).font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if pair.choosingOpeners {
                    SnookerOpeningPicker(names: pair.names, index: 0, second: Binding(
                        get: { leftSecond ?? (pair.first[0] == 1) }, set: { leftSecond = $0 }))
                    SnookerOpeningPicker(names: pair.names, index: 2, second: Binding(
                        get: { rightSecond ?? (pair.first[1] == 3) }, set: { rightSecond = $0 }))
                    Button {
                        select(.chooseOpeners(leftSecond: leftSecond ?? (pair.first[0] == 1),
                                              rightSecond: rightSecond ?? (pair.first[1] == 3)))
                    } label: {
                        Text(NSLocalizedString("confirm", comment: "")).foregroundStyle(.white).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(.green)
                } else if pair.choosingBlack {
                    if let team = blackTeam {
                        Text(NSLocalizedString("snooker_deciding_pick_player", value: "选择先打队员", comment: ""))
                            .font(.subheadline.weight(.medium))
                        HStack {
                            playerButton(team * 2)
                            playerButton(team * 2 + 1)
                        }
                        Button(NSLocalizedString("back", value: "返回", comment: "")) {
                            blackTeam = nil
                        }
                        .font(.footnote)
                    } else {
                        Text(NSLocalizedString("snooker_deciding_pick_team", value: "选择先打队", comment: ""))
                            .font(.subheadline.weight(.medium))
                        HStack {
                            ForEach(orderedTeams, id: \.self) { team in
                                Button {
                                    blackTeam = team
                                } label: {
                                    Text("\(pair.names[team * 2]) / \(pair.names[team * 2 + 1])")
                                        .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity, minHeight: 40)
                                }.buttonStyle(.bordered)
                            }
                        }
                    }
                } else {
                    ForEach(0..<2, id: \.self) { offset in
                        HStack {
                            ForEach(orderedTeams, id: \.self) { team in
                                playerButton(team * 2 + offset)
                            }
                        }
                    }
                    Button {
                        select(.correct(effectiveSelectedSeat))
                    } label: {
                        Text(NSLocalizedString("confirm", comment: ""))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
                Button(pair.choosingOpeners || pair.choosingBlack ? NSLocalizedString("undo", comment: "") :
                        NSLocalizedString("cancel", comment: ""), action: cancel)
            }
            .padding(Theme.Inset.block)
            .frame(maxWidth: 380)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal)
        }
    }

    private func playerButton(_ seat: Int) -> some View {
        let isSelected = !pair.choosingBlack && effectiveSelectedSeat == seat
        return Button {
            if pair.choosingBlack {
                select(.chooseBlack(seat))
            } else {
                selectedSeat = seat
            }
        } label: {
            Text((seat < 2 ? "A" : "B") + String(seat % 2 + 1) + " · " + pair.names[seat])
                .foregroundStyle(isSelected ? .white : .primary)
                .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.borderedProminent)
        .tint(isSelected ? .green : Color.secondary.opacity(0.22))
    }
}


private extension SnookerIntent {
    var isPlayerRename: Bool {
        if case .doubles(.rename) = self { return true }
        return false
    }
}


struct SnookerFrameProgress: View {
    static let backgroundColor = Color.black.opacity(0.63)

    let text: String
    let size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.55) {
            separator
            Text(verbatim: text).monospacedDigit().fixedSize()
            separator
        }
    }

    private var separator: some View {
        Rectangle()
            .fill(.white.opacity(0.55))
            .frame(width: max(1, size * 0.045), height: size * 0.9)
            .accessibilityHidden(true)
    }
}


/// Seats always use logical team order. Only the view maps them to screen positions.
struct SnookerDisplayRoster {
    let names: [String]
    let shooter: Int?
    let waiting: Int?
    let swapped: Bool

    init(pair: SnookerDoubles, state: SnookerState, draft: [String]? = nil, correcting: Bool = false) {
        names = draft ?? pair.names
        swapped = state.sidesSwapped
        let playing = draft == nil && !correcting && !state.finished && !state.frameCompletePending
            && !pair.choosingBlack && !pair.choosingOpeners
        shooter = playing ? pair.seat(state.striker) : nil
        waiting = playing ? pair.seat(state.striker.opposite) : nil
    }

    func write(to sport: inout [String: ScoreboardDisplayValue]) {
        sport["snookerDoublesPlayers"] = .strings(names)
        if let shooter {
            sport["snookerDoublesStrikerId"] = .integer(shooter)
            sport["snookerDoublesStrikerName"] = .string(names[shooter])
        }
        if let waiting { sport["snookerDoublesWaitingId"] = .integer(waiting) }
    }

    init?(_ state: ScoreboardDisplayState) {
        guard state.gameType == "snooker",
              case .strings(let players) = state.sportState?["snookerDoublesPlayers"],
              players.count == 4 else { return nil }
        names = players
        swapped = !state.displaysTeamZero(onLeft: true)
        guard state.result?.ended != true, let active = state.sportInt("snookerDoublesStrikerId"),
              players.indices.contains(active) else {
            shooter = nil
            waiting = nil
            return
        }
        shooter = active
        waiting = state.sportInt("snookerDoublesWaitingId").flatMap {
            players.indices.contains($0) && $0 / 2 != active / 2 ? $0 : nil
        }
    }
}

struct SnookerPlayerStrip: View {
    let roster: SnookerDisplayRoster
    let height: CGFloat
    let font: Font
    let leftInk: Color
    let rightInk: Color

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { slot in
                let seat = roster.swapped ? (slot + 2) % 4 : slot
                BilliardsPlayerCell(
                    name: roster.names[seat], active: roster.shooter == seat, waiting: roster.waiting == seat,
                    identifier: "snooker_player_\(seat)", font: font,
                    compact: height <= 42, ink: slot < 2 ? leftInk : rightInk
                )
            }
        }
        .frame(height: height)
    }
}
