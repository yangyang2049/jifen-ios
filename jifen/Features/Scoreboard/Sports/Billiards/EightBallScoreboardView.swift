import LinkCore
import OSLog
import RecordCore
import ScoreCore
import SessionCore
import SwiftUI
import UIKit

struct EightBallScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PhoneWatchLinkService.self) private var watchLinkService
    let initialSetup: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)?
    var onNavigationBack: (() -> Void)?
    var room: NativeRoomProjectBridge?

    @State private var sessionStore: BilliardsSessionStore<EightBallReducer>
    @State private var actionLog: [String] = []
    @State private var detailedActions: [DetailedScoreAction] = []
    @State private var actionCount = 0
    @State private var startedAt: Date
    @State private var recordID: String
    @State private var initialParticipantSelections: [String: ParticipantSelection]?
    @State private var leftName: String
    @State private var rightName: String
    @State private var showGameOverDialog = false
    @State private var showFinishedRecordDetail = false
    @State private var showPersistenceError = false
    @State private var watchSessionId: UUID?
    @State private var manualFinishRequested = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var isStartingNewMatch = false
    @State private var scoreboardEditing = false
    @State private var overflowToastMessage: String?
    @State private var introducedRecord: String?
    @State private var handicapIntro: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var typographyPreference = PreferencesManager.shared.scoreboardTypography(
        for: ScoreboardStyleID(gameType: .eightBall)
    )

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

        let defaults = DefaultParticipantNames.resolve(for: .eightBall)
        var left = initialSetup?.team1Name.nonEmpty ?? defaults.left
        var right = initialSetup?.team2Name.nonEmpty ?? defaults.right
        let target: Int
        let handicap: Int
        let beneficiary: MatchSide?
        let ballHandicap: EightBallBallHandicap?
        if case let .some(.eightBall(targetRacks, handicapRacks, projectedBeneficiary, ball)) = initialSetup?.billiardsConfiguration(for: .eightBall) {
            target = targetRacks
            handicap = handicapRacks
            beneficiary = projectedBeneficiary
            ballHandicap = ball
        } else {
            target = 9
            handicap = 0
            beneficiary = nil
            ballHandicap = nil
        }
        var initial = EightBallState.initial(
            targetPoints: target,
            handicapRacks: handicap,
            handicapBeneficiary: beneficiary,
            ballHandicap: ballHandicap
        )
        var start = Date()
        var id = UUID().uuidString
        var actions = 0
        var restoredHistory: [EightBallState] = []
        var restoredActionLog: [String] = []
        var restoredDetailedActions: [DetailedScoreAction] = []
        var showFinished = false
        var resumeBundle: BilliardsSessionStore<EightBallReducer>.ResumeBundle?

        if let initialResumeSessionId,
           let sessionId = UUID(uuidString: initialResumeSessionId),
           let bundle = BilliardsSessionStore<EightBallReducer>.decodeResumeBundle(sessionId: sessionId) {
            resumeBundle = bundle
            initial = bundle.currentSession.state
            start = bundle.currentSession.metadata.extras["startedAtEpochMilliseconds"]
                .flatMap(Int64.init)
                .map { Date(timeIntervalSince1970: TimeInterval($0) / 1_000) } ?? start
            id = bundle.currentSession.metadata.extras["recordID"] ?? initialResumeSessionId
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

        let store = resumeBundle.map {
            BilliardsSessionStore(resumeBundle: $0, reducer: EightBallReducer())
        } ?? BilliardsSessionStore(
            gameType: .eightBall,
            state: initial,
            reducer: EightBallReducer(),
            participants: [
                .init(id: TeamID.team0.rawValue, name: left, role: "team"),
                .init(id: TeamID.team1.rawValue, name: right, role: "team")
            ],
            startedAt: start,
            recordID: id,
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
        _showGameOverDialog = State(initialValue: showFinished)
        _initialParticipantSelections = State(initialValue: initialResumeSessionId == nil ? (initialSetup?.participantSelections ?? [:]) : nil)
        _watchSessionId = State(initialValue: initialSetup?.linkedWatchSessionId)
    }

    private var state: EightBallState { sessionStore.state }

    private var linkedMatch: BilliardsWatchLink? {
        watchSessionId.map { BilliardsWatchLink(sessionId: $0, service: watchLinkService) }
    }

    private var scoringLocked: Bool {
        watchSessionId != nil
            && !watchLinkService.canEditLinkedMatch
    }

    var body: some View {
        eightBallContent
        .scoreboardRecordDetailCover(
            isPresented: $showFinishedRecordDetail,
            recordID: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId) ?? recordID
        )
        .registerParticipantSetupOnAppear(recordID: recordID, selections: initialParticipantSelections)
        .onAppear {
            onSetupConsumed?()
            if room == nil { registerSync() }
            if let watchSessionId,
               let update = watchLinkService.attachPage(sessionId: watchSessionId) {
                applyAuthoritativeEightBall(update)
            }
        }
        .task(id: recordID) {
            handicapIntro = nil
            guard introducedRecord != recordID, initialResumeSessionId == nil || introducedRecord != nil else {
                introducedRecord = recordID
                return
            }
            introducedRecord = recordID
            guard state.handicapRacks > 0, let side = state.handicapBeneficiary, !state.finished else { return }
            let name = side == .left ? leftName : rightName
            let label = String(format: NSLocalizedString("eight_ball_handicap_racks_format", comment: ""), state.handicapRacks)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.38)) { handicapIntro = name + "  " + label }
            do { try await Task.sleep(for: .milliseconds(2100)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeIn(duration: 0.48)) { handicapIntro = nil }
        }
        .observeSpecialtyRoom(room) { root in
            let rules = CueRoomRules(game: "eight_ball")
            guard let match = rules.eightBallMatch(root), let labels = rules.labels(root) else { return }
            sessionStore.installRoomProjection(match)
            leftName = labels.left
            rightName = labels.right
        }
        .onChange(of: state.finished) { _, finished in
            guard room == nil else { return }
            if finished {
                showGameOverDialog = true
            }
        }
        .onChange(of: state) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: sessionStore.persistenceFailureSignal) { _, signal in
            if signal > 0 { showPersistenceError = true }
        }
        .onChange(of: watchLinkService.latestRemoteSnapshot) { previous, update in
            guard let watchSessionId, let update, update.sessionId == watchSessionId,
                  let remote = update.snapshot.eightBallState else { return }
            if update.beginsMatch(after: previous) {
                let previousRecordID = recordID
                startedAt = Date()
                recordID = ScoreboardRecordIdentity.next(prefix: GameType.eightBall.canonicalScoreboardIdentifier)
                sessionStore = sessionStore.makeLinkedMatchStore(state: remote, startedAt: startedAt, recordID: recordID)
                ParticipantIdentityStore.shared.copySelections(from: previousRecordID, to: recordID)
                actionCount = 0
                actionLog.removeAll()
                scoreboardEditing = false
            }
            applyAuthoritativeEightBall(update)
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
            LocalScoreboardSyncCoordinator.shared.unregisterHost()
            let skipSave = watchSessionId != nil
            if let watchSessionId { watchLinkService.detachPage(sessionId: watchSessionId) }
            if !skipSave, !suppressExitSnapshot {
                sessionStore.flush {
                    _ = saveRecord()
                }
            }
        }
        .alert(
            NSLocalizedString("common_places_save_failed", value: "保存失败", comment: ""),
            isPresented: $showPersistenceError
        ) {
            Button(NSLocalizedString("confirm", value: "确定", comment: ""), role: .cancel) { }
        } message: {
            Text(NSLocalizedString("scoreboard_save_failed", value: "保存失败，请稍后重试", comment: ""))
        }
        .scoreboardRoomInvitation(
            enabled: watchSessionId == nil && !state.finished,
            capture: {
                let rules = CueRoomRules(game: "eight_ball")
                let checkpoint = rules.boardSeed(state, left: leftName, right: rightName,
                                                 startedAt: Int(CoScoringBoardInvitation.milliseconds(startedAt)),
                                                 actions: CoScoringBoardActionRows.encode(detailedActions))
                return .specialty(rules, root: checkpoint, recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private var eightBallContent: some View {
        ZStack {
            eightBallScaffold

            if showGameOverDialog {
                GameOverDialog(
                    winnerName: finishedWinnerName,
                    gameType: .eightBall,
                    leftName: leftName,
                    rightName: rightName,
                    leftScore: state.leftPoints,
                    rightScore: state.rightPoints,
                    newGameLabel: scoringLocked ? TwoSideScoreboardText.linkedNewGameOnWatch : nil,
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
                        ScoreboardShareSupport.present(text: "\(leftName) \(state.leftPoints) - \(state.rightPoints) \(rightName)")
                    },
                    onExit: exit
                )
            }

            if let handicapIntro, !state.finished {
                Text(handicapIntro)
                    .font(.headline).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .padding(.horizontal, Theme.Inset.block).padding(.vertical, Theme.spacing)
                    .background(.black.opacity(0.68), in: Capsule())
                    .padding(.horizontal, Theme.lg)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 16)))
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("eight_ball_handicap_intro")
            }
            if let overflowToastMessage {
                VStack {
                    Spacer()
                    ToastView(message: overflowToastMessage)
                        .padding(.bottom, Theme.Inset.controls)
                }
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndKind,
            hasProgress: sessionStore.hasMatchProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
    }

    private var eightBallScaffold: some View {
        let undoAction: (() -> Bool)? = room == nil ? { scoringLocked ? false : undo() } : nil
        return TwoSideScoreboardScaffold(
            gameType: .eightBall,
            leftName: displayName(onScreen: .left),
            rightName: displayName(onScreen: .right),
            leftScore: "\(logical(.left))",
            rightScore: "\(logical(.right))",
            leftDetail: nil,
            rightDetail: nil,
            finished: state.finished,
            onLeftTap: {
                guard !scoringLocked else {
                    showToastMessage(NSLocalizedString("linked_score_watch_control_readonly_toast", value: "手表计分中，手机暂不能计分", comment: ""))
                    return
                }
                send(.addRack(screenSide(.left)))
            },
            onRightTap: {
                guard !scoringLocked else {
                    showToastMessage(NSLocalizedString("linked_score_watch_control_readonly_toast", value: "手表计分中，手机暂不能计分", comment: ""))
                    return
                }
                send(.addRack(screenSide(.right)))
            },
            onUndo: undoAction,
            onReset: {
                guard !scoringLocked else { return }
                if linkedMatch != nil {
                    showToastMessage(BilliardsWatchLink.resetUnavailableMessage)
                } else {
                    send(.reset)
                }
            },
            onExchange: { guard !scoringLocked else { return }; send(.exchangeSides) },
            onBack: exit,
            showEndGame: true,
            onEndGame: { guard !scoringLocked else { return }; showMatchEndDialog = true },
            onEditCommit: { left, right, leftScore, rightScore in
                guard !scoringLocked else { return }
                applyEditNames(left: left, right: right)
            },
            nameType: ScoreboardCommonNamePolicy.nameType(for: .eightBall),
            editingEnabled: !scoringLocked,
            scoringEnabled: !scoringLocked,
            onEditAdjust: { isLeft, delta in
                guard !scoringLocked else { return }
                adjustScore(onScreen: isLeft ? .left : .right, delta: delta)
            },
            onPanelSwipe: { isLeft, delta in
                // 对齐安卓上滑加分/下滑减分（scoreboardPanelSwipeGestures）。
                guard !scoringLocked, !state.finished else { return }
                VibrationManager.shared.vibrateLight()
                if delta > 0 {
                    send(.addRack(screenSide(isLeft ? .left : .right)))
                } else {
                    adjustScore(onScreen: isLeft ? .left : .right, delta: -1)
                }
            },
            onDoubleTapSubtract: { isLeft in
                // 对齐安卓 subtractRack：终局后不再减；减分下限由 canAdjustRacks 守住（含让杆）。
                guard !scoringLocked else {
                    showToastMessage(NSLocalizedString("linked_score_watch_control_readonly_toast", value: "手表计分中，手机暂不能计分", comment: ""))
                    return
                }
                guard !state.finished else { return }
                adjustScore(onScreen: isLeft ? .left : .right, delta: -1)
            },
            extraMenuItems: WatchLinkMenuSupport.extraItems(
                entryEnabled: room == nil && AppFeatureFlags.watchLinkEntryEnabled,
                sessionId: watchSessionId
            ),
            onMenuAction: handleWatchMenu,
            panelAccessory: { isLeft in
                AnyView(
                    Group {
                        if state.handicapRacks > 0, let beneficiary = state.handicapBeneficiary {
                            let isBeneficiary = beneficiary == screenSide(isLeft ? .left : .right)
                            Text(ScoreAdditionTypography.attributedLabel(
                                "+\(state.handicapRacks)", numberFontSize: 28
                            ))
                                .font(typographyPreference.font.swiftUIFont(
                                    size: 28,
                                    weight: .bold
                                ))
                                .foregroundStyle(ScoreboardAppearanceSnapshot.current().theme.palette.foreground.opacity(0.6))
                                // Keep the same row height on both halves when a handicap is active.
                                .opacity(isBeneficiary ? 1 : 0)
                                .accessibilityHidden(!isBeneficiary)
                                .accessibilityIdentifier(isLeft ? "eight_ball_left_handicap" : "eight_ball_right_handicap")
                        }
                        if let ball = state.ballHandicap {
                            let ballIsBeneficiary = ball.beneficiary.matchSide == screenSide(isLeft ? .left : .right)
                            Text(EightBallBallHandicapPresenter.badge(config: ball))
                                .font(typographyPreference.font.swiftUIFont(size: 14, weight: .medium))
                                .foregroundStyle(ScoreboardAppearanceSnapshot.current().theme.palette.foreground.opacity(0.6))
                                .lineLimit(1)
                                .opacity(ballIsBeneficiary ? 1 : 0)
                                .accessibilityHidden(!ballIsBeneficiary)
                                .accessibilityIdentifier(isLeft ? "eight_ball_left_ball_handicap" : "eight_ball_right_ball_handicap")
                        }
                    }
                )
            },
            topCenter: { preference, containerSize, _ in
                AnyView(Group {
                    if state.targetPoints > 1 {
                        eightBallTargetPill(preference: preference, containerSize: containerSize)
                    }
                })
            },
            onEditModeChange: { scoreboardEditing = $0 },
            onTypographyChange: { preference in
                typographyPreference = preference
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            },
            sidesSwapped: state.sidesSwapped
        ) { _, _ in
            EmptyView()
        }
    }

    private func handleWatchMenu(_ action: String) {
        switch action {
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
    }

    private func showToastMessage(_ message: String) {
        overflowToastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if overflowToastMessage == message {
                overflowToastMessage = nil
            }
        }
    }

    private var finishedWinnerName: String {
        if state.leftPoints > state.rightPoints { return leftName }
        if state.rightPoints > state.leftPoints { return rightName }
        return ""
    }

    private func eightBallTargetPill(
        preference: ScoreboardTypographyPreference,
        containerSize: CGSize
    ) -> some View {
        let target = String(format: NSLocalizedString("eight_ball_target_format", comment: ""), state.targetPoints)
        let fontSize = twoSideSecondarySize(
            text: target,
            preference: preference,
            containerSize: containerSize,
            baseScale: 0.32
        )
        return HStack(spacing: Theme.xs) {
            Text("eight_ball_target_short").textCase(pairBoardLabelCase)
                .font(preference.font.swiftUIFont(size: Theme.usesPadLayout ? Theme.fontH4 : Theme.fontBody2, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
            Text(String(state.targetPoints))
                .font(preference.font.swiftUIFont(size: max(Theme.fontH3, fontSize), weight: .bold))
                .foregroundStyle(.white)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .padding(.horizontal, Theme.sm)
        .frame(minWidth: Theme.usesPadLayout ? 100 : 76, minHeight: Theme.usesPadLayout ? 60 : 44)
        .background(Color.black)
        .overlay(alignment: .top) { Theme.primary.frame(height: Theme.xs) }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: Theme.sm, bottomTrailingRadius: Theme.sm))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(target)
        .accessibilityValue(String(state.targetPoints))
        .accessibilityIdentifier("eight_ball_target")
    }

    private func twoSideSecondarySize(
        text: String,
        preference: ScoreboardTypographyPreference,
        containerSize: CGSize,
        baseScale: CGFloat
    ) -> CGFloat {
        ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .twoSide,
                containerSize: CGSize(
                    width: max(132, min(320, containerSize.width * 0.32)),
                    height: containerSize.height
                ),
                nameText: "",
                scoreText: "",
                secondaryText: text,
                preference: preference,
                horizontalPadding: 12,
                secondaryBaseScale: baseScale,
                isLargeScreen: Theme.usesPadLayout
            )
        ).secondaryFontSize
    }

    private func logical(_ screen: MatchSide) -> Int {
        let side = screenSide(screen)
        return side == .left ? state.leftPoints : state.rightPoints
    }
    private func screenSide(_ screen: MatchSide) -> MatchSide {
        TeamScreenLayout(sidesSwapped: state.sidesSwapped).engineSide(onScreen: screen)
    }
    private func displayName(onScreen screen: MatchSide) -> String {
        screenSide(screen) == .left ? leftName : rightName
    }
    private func send(_ intent: EightBallIntent) {
        if let room {
            let action: SpecialtyAction
            switch intent {
            case .addRack(let side): action = .sport("rack", side == .left ? 0 : 1, 1)
            case .applyPot(let side, let ball): action = .sport("pot_ball", side == .left ? 0 : 1, ball)
            case .exchangeSides: action = .sport("exchange", 0, 0)
            case .reset: action = .sport("reset", 0, 0)
            case .finishMatch: action = .sport("finish", 0, 0)
            case .adminAdjust: return
            }
            room.submitSpecialty(action)
            return
        }
        guard !scoringLocked else { return }
        sessionStore.send(
            intent,
            linked: linkedMatch,
            completion: { _, next, _ in
                projectAcceptedEightBallIntent(intent, next: next)
            },
            afterFinalized: { _, next, _ in
                if next.finished { _ = saveRecord() }
            }
        )
    }

    private func projectAcceptedEightBallIntent(_ intent: EightBallIntent, next: EightBallState) {
        if linkedMatch != nil {
            readLinkedRecordContext()
        } else {
            actionCount += 1
            actionLog.append(ReducerScoreboardRecordPersistence.snapshot(
                code: String(describing: intent),
                scores: [next.leftPoints, next.rightPoints]
            ))
            appendEightBallAction(intent)
            persistRecordContext()
        }
        if next.finished {
            if case .finishMatch = intent {} else { manualFinishRequested = false }
            showGameOverDialog = true
        }
    }
    private func markFinished() {
        guard !scoringLocked, !state.finished else { return }
        manualFinishRequested = true
        send(.finishMatch)
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        room != nil || watchSessionId != nil || scoringLocked
    }

    private var matchEndKind: MatchEndKind {
        matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .eightBall)
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            if matchEndLinkedLocked {
                sessionStore.clearEarlyFinishRequest()
            } else {
                sessionStore.requestEarlyFinish()
            }
            markFinished()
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
                    showToastMessage(UserFacingError.message(for: error))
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
                showToastMessage(UserFacingError.message(for: error))
                return
            }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }
    private func applyEditNames(left: String, right: String) {
        guard !scoringLocked else { return }
        if linkedMatch != nil {
            if left != displayName(onScreen: .left) || right != displayName(onScreen: .right) {
                showToastMessage(BilliardsWatchLink.renameUnavailableMessage)
            }
            return
        }
        if let room {
            for (screen, name) in [(MatchSide.left, left), (.right, right)] where name != displayName(onScreen: screen) {
                room.submitSpecialty(.rename(seat: screenSide(screen) == .left ? 0 : 1, name: name))
            }
            return
        }
        let screenEdits: [(MatchSide, String)] = [(.left, left), (.right, right)]
        for (screen, name) in screenEdits where !name.isEmpty {
            if screenSide(screen) == .left {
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
        actionLog.append(ReducerScoreboardRecordPersistence.snapshot(code: "edit_names", scores: [state.leftPoints, state.rightPoints]))
        detailedActions.append(DetailedScoreAction(
            type: .stateChanged,
            epochMilliseconds: ReducerScoreboardRecordPersistence.nowMilliseconds(),
            scores: [state.leftPoints, state.rightPoints],
            operationCode: "eight_ball_edit_names"
        ))
        persistRecordContext()
    }

    private func adjustScore(onScreen screen: MatchSide, delta: Int) {
        let side = screenSide(screen)
        if let room {
            room.submitSpecialty(.score(seat: side == .left ? 0 : 1, delta: delta))
            return
        }
        guard state.canAdjustRacks(side: side, delta: delta) else {
            if delta > 0 {
                showOverflowToast(NSLocalizedString("scoreboard_set_score_overflow", value: "局分超限", comment: ""))
            }
            return
        }
        sessionStore.sendDerived(
            { current in
                let authoritativeSide = TeamScreenLayout(sidesSwapped: current.sidesSwapped)
                    .engineSide(onScreen: screen)
                guard current.canAdjustRacks(side: authoritativeSide, delta: delta) else { return nil }
                let left = current.leftPoints + (authoritativeSide == .left ? delta : 0)
                let right = current.rightPoints + (authoritativeSide == .right ? delta : 0)
                return .adminAdjust(left: left, right: right)
            },
            linked: linkedMatch,
            completion: { intent, _, next, _ in
                projectAcceptedEightBallIntent(intent, next: next)
            },
            afterFinalized: { _, _, next, _ in
                if next.finished { _ = saveRecord() }
            }
        )
        showGameOverDialog = false
    }

    private func showOverflowToast(_ message: String) {
        overflowToastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if overflowToastMessage == message { overflowToastMessage = nil }
        }
    }
    private func undo() -> Bool {
        guard room == nil else { return false }
        guard !scoringLocked else { return false }
        return sessionStore.undo(linked: linkedMatch) { success, restored in
            guard success else { return }
            actionLog = sessionStore.recordContext.actionLog
            detailedActions = sessionStore.recordContext.detailedActions
            actionCount = sessionStore.recordContext.actionCount
            showGameOverDialog = restored.finished
        }
    }

    private func appendEightBallAction(_ intent: EightBallIntent) {
        let type: DetailedScoreActionType
        let team: RecordTeam?
        let code: String
        let gameNumber: Int?
        switch intent {
        case .addRack(let side):
            type = .scoreChanged
            team = side == .left ? .team1 : .team2
            code = "eight_ball_rack"
            gameNumber = max(1, state.leftPoints + state.rightPoints)
        case .applyPot(let side, let ball):
            type = .scoreChanged
            team = side == .left ? .team1 : .team2
            code = "eight_ball_pot_\(ball)"
            gameNumber = nil
        case .adminAdjust:
            type = .stateChanged; team = nil; code = "eight_ball_edit"; gameNumber = nil
        case .exchangeSides:
            type = .sideChanged; team = nil; code = "exchange_side"; gameNumber = nil
        case .reset:
            type = .reset; team = nil; code = "reset"; gameNumber = nil
        case .finishMatch:
            type = .matchFinished; team = nil; code = "finish"; gameNumber = nil
        }
        detailedActions.append(DetailedScoreAction(
            type: type,
            epochMilliseconds: ReducerScoreboardRecordPersistence.nowMilliseconds(),
            team: team,
            scores: [state.leftPoints, state.rightPoints],
            gameNumber: gameNumber,
            operationCode: code
        ))
    }

    private func persistRecordContext() {
        sessionStore.updateRecordContext(
            actionLog: actionLog,
            detailedActions: detailedActions,
            actionCount: actionCount
        )
    }
    private func exit() {
        if room != nil, let onNavigationBack {
            onNavigationBack()
            return
        }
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
            case .addLeft: send(.addRack(screenSide(.left)))
            case .addRight: send(.addRack(screenSide(.right)))
            case .subtractLeft, .subtractRight, .undo: _ = undo()
            case .exchangeSides: send(.exchangeSides)
            case .requestSnapshot: break
            }
        }
    }

    private func applyAuthoritativeEightBall(_ update: PhoneWatchLinkService.LinkedSnapshotUpdate) {
        let installed = sessionStore.installLinkedUpdate(update)
        readLinkedRecordContext()
        guard installed else { return }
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
                showToastMessage(error.localizedDescription)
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
            let freshState = EightBallState.initial(
                targetPoints: state.targetPoints,
                handicapRacks: state.handicapRacks,
                handicapBeneficiary: state.handicapBeneficiary,
                ballHandicap: state.ballHandicap
            )
            let freshStore = BilliardsSessionStore(
                gameType: .eightBall,
                state: freshState,
                reducer: EightBallReducer(),
                participants: [
                    .init(id: TeamID.team0.rawValue, name: leftName, role: "team"),
                    .init(id: TeamID.team1.rawValue, name: rightName, role: "team")
                ],
                startedAt: newStartedAt,
                recordID: newRecordID
            )
            freshStore.persistSnapshot { freshSaved in
                isStartingNewMatch = false
                guard freshSaved else { return }
                sessionStore = freshStore
                startedAt = newStartedAt
                recordID = newRecordID
                ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: newRecordID)
                actionCount = 0
                actionLog.removeAll()
                detailedActions.removeAll()
                manualFinishRequested = false
                scoreboardEditing = false
                showGameOverDialog = false
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
        }
    }
    private func syncSnapshot() -> LocalScoreboardDisplayState {
        var snapshot = LocalScoreboardDisplayState(
            gameID: GameType.eightBall.canonicalScoreboardIdentifier, title: GameType.eightBall.displayName,
              leftName: displayName(onScreen: .left), rightName: displayName(onScreen: .right),
              leftScore: "\(logical(.left))", rightScore: "\(logical(.right))",
              leftDetail: nil, rightDetail: nil,
              themeID: ScoreboardAppearanceSnapshot.current().theme.rawValue,
              fontID: typographyPreference.font.rawValue,
              scoreMultiplier: typographyPreference.scoreMultiplier,
              nameMultiplier: typographyPreference.nameMultiplier,
              secondaryMultiplier: typographyPreference.secondaryMultiplier,
              finished: state.finished, revision: 0)
        // 显示端顶部目标数/让局信息（对齐安卓 eight_ball sportState 键）。
        snapshot.externalState = ScoreboardDisplayState.enriched(
            compact: snapshot,
            layoutKind: .twoSide,
            sportState: [
                "team0ScreenSide": .string(state.sidesSwapped ? "right" : "left"),
                "eightBallTargetRacks": .integer(state.targetPoints),
                "eightBallHandicapRacks": .integer(state.handicapRacks),
                "eightBallHandicapBeneficiary": .string(
                    state.handicapBeneficiary == .left ? "team_0" : (state.handicapBeneficiary == .right ? "team_1" : "none")
                ),
                "eightBallBallHandicapBeneficiary": .string(state.ballHandicap?.beneficiary.rawValue ?? "none"),
                "eightBallBallHandicapMethod": .string(state.ballHandicap?.method.rawValue ?? ""),
                "eightBallBallHandicapCount": .integer(state.ballHandicap?.count ?? 0),
                "eightBallBallHandicapPicker": .string(state.ballHandicap?.picker?.rawValue ?? "")
            ]
        )
        return snapshot
    }
    @discardableResult
    private func saveRecord() -> Bool {
        guard room == nil else { return true }
        if watchSessionId != nil { return true }
        if state.finished, sessionStore.hasCommittedFinishedRecord {
            return true
        }
        let earlyFinish = sessionStore.earlyFinishRequested && state.finished && watchSessionId == nil && room == nil
        let success = ReducerScoreboardRecordPersistence.saveRecord(
            id: recordID, gameType: .eightBall, startedAt: startedAt,
            leftName: leftName, rightName: rightName,
            left: state.leftPoints, right: state.rightPoints,
            actionCount: actionCount, actions: actionLog, detailedActions: detailedActions, undoStates: sessionStore.undoStates, finished: state.finished, snapshot: state,
            sessionSnapshotData: sessionStore.encodedResumeBundle,
            extra: earlyFinish ? [MatchEndSession.endedEarlyKey: true] : [:],
            projectConfiguration: [
                "maxSets": state.targetPoints,
                "eightBallHandicapRacks": state.handicapRacks,
                "eightBallHandicapBeneficiary": state.handicapBeneficiary == .left ? "team1" : (state.handicapBeneficiary == .right ? "team2" : "none"),
                "eightBallBallHandicapBeneficiary": state.ballHandicap?.beneficiary.rawValue ?? "none",
                "eightBallBallHandicapMethod": state.ballHandicap?.method.rawValue ?? "",
                "eightBallBallHandicapCount": state.ballHandicap?.count ?? 0,
                "eightBallBallHandicapPicker": state.ballHandicap?.picker?.rawValue ?? ""
            ],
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
