import LinkCore
import OSLog
import RecordCore
import ScoreCore
import SessionCore
import SwiftUI
import UIKit

func shengjiDetailedAction(
    for intent: ShengjiTierIntent,
    resultingState state: ShengjiTierState,
    epochMilliseconds: Int64,
    roundNumber: Int
) -> DetailedScoreAction {
    func recordTeam(_ side: MatchSide?) -> RecordTeam? {
        guard let side else { return nil }
        return side == .left ? .team1 : .team2
    }
    let scores = [state.leftIndex, state.rightIndex]

    switch intent {
    case .addLevels(let side, let delta):
        return .init(type: .scoreChanged, epochMilliseconds: epochMilliseconds, team: recordTeam(side), scores: scores, scoreChange: delta, operationCode: "shengji_levels_added")
    case .subtractLevels(let side, let delta):
        return .init(type: .scoreChanged, epochMilliseconds: epochMilliseconds, team: recordTeam(side), scores: scores, scoreChange: -delta, operationCode: "shengji_levels_subtracted")
    case .claimDealer(let side):
        return .init(type: .stateChanged, epochMilliseconds: epochMilliseconds, team: recordTeam(side), scores: scores, operationCode: "shengji_dealer_claimed")
    case .resolveRound(let winner, let delta):
        let team = recordTeam(winner)
        return .init(type: .roundFinished, epochMilliseconds: epochMilliseconds, team: team, scores: scores, roundNumber: roundNumber, scoreChange: delta, winner: team, operationCode: "shengji_round_finished")
    case .adminCorrect:
        return .init(type: .stateChanged, epochMilliseconds: epochMilliseconds, scores: scores, operationCode: "shengji_admin_corrected")
    case .exchangeSides:
        return .init(type: .sideChanged, epochMilliseconds: epochMilliseconds, scores: scores, operationCode: "shengji_sides_exchanged")
    case .reset:
        return .init(type: .reset, epochMilliseconds: epochMilliseconds, scores: scores, operationCode: "shengji_reset")
    case .finish:
        return .init(type: .matchFinished, epochMilliseconds: epochMilliseconds, scores: scores, winner: recordTeam(state.winnerSide), operationCode: "shengji_match_finished")
    }
}

struct ShengjiScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scoreboardMatchClockSession) private var matchClockSession
    let initialSetup: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)?
    var room: NativeRoomProjectBridge?
    var onNavigationBack: (() -> Void)?
    @State private var state: ShengjiTierState
    @State private var history: [ShengjiTierState] = []
    @State private var actionLog: [String] = []
    @State private var detailedActions: [DetailedScoreAction] = []
    @State private var actionCount = 0
    @State private var startedAt: Date
    @State private var recordID: String
    @State private var registersParticipantOwner: Bool
    @State private var leftName: String
    @State private var rightName: String
    @State private var showFinishedRecordDetail = false
    /// 菜单开关类操作（时间显示）不收起菜单，用一次性 toast 反馈当前状态。
    @State private var matchTimeToast: String?
    @State private var scoreboardEditing = false
    @State private var showGameOverDialog = false
    @State private var showPersistenceError = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var completedRounds: [CardRound] = []
    @State private var pendingPassWinner: MatchSide?
    @State private var showSeriesRoundDialog = false
    @State private var seriesDialogPassed = false
    @State private var seriesFinalized = false
    @State private var seriesAwardByRank = false
    @State private var typographyPreference = PreferencesManager.shared.scoreboardTypography(
        for: ScoreboardStyleID(gameType: .shengji)
    )
    private let reducer = ShengjiTierReducer()
    private let levels = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]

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

        let defaults = DefaultParticipantNames.resolve(for: .shengji)
        var left = initialSetup?.team1Name.nonEmpty ?? defaults.left
        var right = initialSetup?.team2Name.nonEmpty ?? defaults.right
        var initial = ShengjiTierState()
        var start = Date()
        var id = ScoreboardRecordIdentity.next(prefix: GameType.shengji.canonicalScoreboardIdentifier)
        var actions = 0
        var restoredHistory: [ShengjiTierState] = []
        var restoredActionLog: [String] = []
        var restoredDetailedActions: [DetailedScoreAction] = []
        var restoredRounds: [CardRound] = []
        var restoredPendingPass: MatchSide?
        var restoredFinalized = false
        var restoredAward = false
        var showSeriesDialog = false

        if let initialResumeSessionId,
           let resume = ReducerScoreboardRecordPersistence.loadResume(recordId: initialResumeSessionId, as: ShengjiTierState.self) {
            initial = resume.state
            start = resume.record.startTime
            id = resume.record.id
            restoredHistory = Array(resume.undoStates.suffix(80))
            restoredActionLog = resume.intentTimeline
            restoredDetailedActions = resume.detailedActions
            actions = max(max(resume.record.totalScoreChanges, restoredHistory.count), 1)
            left = resume.record.team1Name
            right = resume.record.team2Name
            restoredRounds = CardSeriesRules.completedRounds(
                CardSeriesRecordCodec.decodeExtra(resume.record.extraData?["cardRounds"]),
                pending: CardSeriesRecordCodec.decodePendingSide(resume.record.extraData?["cardPendingPass"])
            )
            restoredPendingPass = CardSeriesRecordCodec.decodePendingSide(resume.record.extraData?["cardPendingPass"]).map {
                $0 == .team1 ? .left : .right
            }
            restoredFinalized = (resume.record.extraData?["cardSeriesFinalized"]?.value as? Bool) ?? initial.finished
            restoredAward = (resume.record.extraData?["cardSeriesAward"]?.value as? Bool) ?? false
            if initial.finished, !restoredFinalized, restoredPendingPass != nil {
                showSeriesDialog = true
            }
        }

        _state = State(initialValue: initial)
        _history = State(initialValue: restoredHistory)
        _actionLog = State(initialValue: restoredActionLog)
        _detailedActions = State(initialValue: restoredDetailedActions)
        _showGameOverDialog = State(initialValue: initial.finished && restoredFinalized)
        _completedRounds = State(initialValue: restoredRounds)
        _pendingPassWinner = State(initialValue: restoredPendingPass)
        _showSeriesRoundDialog = State(initialValue: showSeriesDialog)
        _seriesDialogPassed = State(initialValue: showSeriesDialog)
        _seriesFinalized = State(initialValue: restoredFinalized)
        _seriesAwardByRank = State(initialValue: restoredAward)
        _startedAt = State(initialValue: start)
        _recordID = State(initialValue: id)
        _actionCount = State(initialValue: actions)
        _leftName = State(initialValue: left)
        _rightName = State(initialValue: right)
        _registersParticipantOwner = State(initialValue: initialResumeSessionId == nil)
    }

    var body: some View {
        shengjiContent
        .cloudSyncSharingEntryOverlay()
        .overlay(alignment: .bottom) {
            if let matchTimeToast {
                ToastView(message: matchTimeToast)
                    .padding(.bottom, 96)
                    .allowsHitTesting(false)
            }
        }
        .fullScreenCover(isPresented: $showFinishedRecordDetail) {
            finishedRecordDetailPage
        }
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndKind,
            hasProgress: matchEndHasProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
        .registerParticipantSetupOnAppear(recordID: recordID, selections: registersParticipantOwner ? [:] : nil)
        .onAppear {
            onSetupConsumed?()
            if room == nil { registerSync() }
            bindMatchClock()
        }
        .overlay {
            if let room { RoomSeriesChoiceView(room: room, manualEnd: $showSeriesRoundDialog) }
        }
        .observeSpecialtyRoom(room) { root in
            let rules = CardRoomRules(game: "shengji")
            guard let match = rules.shengjiMatch(root), let board = rules.project(root) else { return }
            state = match
            completedRounds = RoomCardProgress.read(root)?.cardRounds ?? []
            seriesFinalized = root["game"]?["status"]?.stringValue == "FINISHED"
            leftName = board.names[0]
            rightName = board.names[1]
            if let timestamp = root["settings"]?["startedAt"]?.roomInt {
                let started = Date(timeIntervalSince1970: Double(timestamp) / 1_000)
                if started != startedAt {
                    startedAt = started
                    matchClockSession?.reset(startedAt: started)
                }
            }
        }
        .onChange(of: state) { _, _ in LocalScoreboardSyncCoordinator.shared.publishSnapshot() }
        .onChange(of: matchClockSession?.isVisible) { _, _ in _ = saveRecord() }
        .onDisappear {
            if room == nil { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
            if !suppressExitSnapshot { saveRecord() }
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
            enabled: !state.finished,
            capture: {
                let rules = CardRoomRules(game: "shengji")
                let roundCount = detailedActions.filter { $0.type == .roundFinished }.count
                let checkpoint = rules.boardSeed(state, left: leftName, right: rightName,
                                                 startedAt: Int(CoScoringBoardInvitation.milliseconds(startedAt)),
                                                 roundCount: roundCount, actions: CoScoringBoardActionRows.encode(detailedActions),
                                                 showMatchTime: matchClockSession?.isVisible ?? false)
                let progress = RoomCardProgress(revision: 0, cardRounds: completedRounds)
                return .specialty(rules, root: progress.writing(to: checkpoint, revision: 0), recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private var shengjiContent: some View {
        ZStack {
            shengjiScaffold

            if room == nil && showSeriesRoundDialog {
                shengjiSeriesRoundDialog
            }
            if showGameOverDialog {
                let finalRounds = seriesRounds(award: seriesAwardByRank)
                let finalWins = CardSeriesRules.wins(finalRounds)
                let hasSeriesScore = finalRounds.count > 1 && finalWins.left + finalWins.right > 0
                let finalSide: MatchSide? = hasSeriesScore
                    ? finalWins.winner.map { $0 == .team1 ? .left : .right }
                    : state.winnerSide
                let winnerName: String = switch finalSide {
                case .left: leftName
                case .right: rightName
                case nil: ""
                }
                let winnerIndices: Set<Int> = switch finalSide {
                case .left: [0]
                case .right: [1]
                case nil: []
                }
                let leftScoreText = hasSeriesScore ? String(finalWins.left) : level(state.leftIndex)
                let rightScoreText = hasSeriesScore ? String(finalWins.right) : level(state.rightIndex)
                GameOverDialog(
                    winnerName: winnerName,
                    gameType: .shengji,
                    resultText: "\(leftScoreText) - \(rightScoreText)",
                    leftName: leftName,
                    rightName: rightName,
                    leftScoreText: leftScoreText,
                    rightScoreText: rightScoreText,
                    winnerIndices: winnerIndices,
                    shareRecordId: recordID,
                    onNewGame: {
                        startNewMatch()
                    },
                    onRecords: {
                        saveRecord()
                        showFinishedRecordDetail = true
                    },
                    onShare: {
                        ScoreboardShareSupport.present(text: "\(leftName) \(leftScoreText) - \(rightScoreText) \(rightName)")
                    },
                    onExit: exit
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
    }

    private var finishedRecordDetailPage: some View {
        NavigationStack {
            ScoreboardRecordDetailPage(recordId: recordID)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        ModalCloseButton { showFinishedRecordDetail = false }
                    }
                }
        }
    }

    private var shengjiScaffold: some View {
        let undoAction: (() -> Bool)? = room == nil ? { undo() } : nil
        let exchangeAction: (() -> Void)? = room == nil ? { send(.exchangeSides) } : nil
        let roomScores = room != nil && seriesFinalized ? CardSeriesRules.seriesScore(completedRounds) : nil
        return TwoSideScoreboardScaffold(
            gameType: .shengji,
            leftName: shengjiName(onScreen: .left),
            rightName: shengjiName(onScreen: .right),
            leftScore: roomScores?[0] ?? level(shengjiValue(onScreen: .left, left: state.leftIndex, right: state.rightIndex)),
            rightScore: roomScores?[1] ?? level(shengjiValue(onScreen: .right, left: state.leftIndex, right: state.rightIndex)),
            leftDetail: nil,
            rightDetail: nil,
            finished: state.finished || seriesFinalized,
            onLeftTap: {},
            onRightTap: {},
            onUndo: undoAction,
            onReset: resetMatch,
            onExchange: exchangeAction,
            onBack: exit,
            showEndGame: room == nil || (room?.isHost == true && !seriesFinalized),
            onEndGame: finishMatch,
            onEditCommit: applyEdit,
            nameEditingEnabled: room == nil,
            resetEnabled: room == nil,
            onEditAdjust: { isLeft, delta in
                let side = shengjiLogicalSide(onScreen: isLeft ? .left : .right)
                if delta < 0 {
                    send(.subtractLevels(side: side, delta: abs(delta)))
                } else {
                    send(.addLevels(side: side, delta: delta))
                }
            },
            onPanelSwipe: { isLeft, delta in
                // 对齐其他记分板的上滑加分/下滑减分：上滑升一级、下滑降一级。
                // 编辑态与终局由骨架的 panelSwipeGesture 统一挡住。
                let side = shengjiLogicalSide(onScreen: isLeft ? .left : .right)
                VibrationManager.shared.vibrateLight()
                if delta > 0 {
                    send(.addLevels(side: side, delta: 1))
                } else {
                    send(.subtractLevels(side: side, delta: 1))
                }
            },
            extraMenuItems: shengjiMatchClockMenuItems,
            onMenuAction: { action in
                guard action == "toggleMatchTime" else { return }
                toggleMatchClockVisibility()
            },
            seamOverlay: state.dealer == nil ? nil : { indicatorColor in
                AnyView(
                    GeometryReader { geo in
                        let indicatorSize = ScoreboardLayoutMetrics.serveIndicatorSize(
                            halfViewportSize: CGSize(width: geo.size.width / 2, height: geo.size.height)
                        )
                        CenterLineServeIndicator(
                            isLeftServing: state.dealer == shengjiLogicalSide(onScreen: .left),
                            triangleSize: indicatorSize,
                            color: indicatorColor
                        )
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                    .allowsHitTesting(false)
                )
            },
            panelAccessory: { isLeft in
                AnyView(shengjiPanelActions(side: shengjiLogicalSide(onScreen: isLeft ? .left : .right)))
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

    private var shengjiScreenLayout: TeamScreenLayout {
        TeamScreenLayout(sidesSwapped: state.sidesSwapped)
    }

    private func shengjiLogicalSide(onScreen screen: MatchSide) -> MatchSide {
        shengjiScreenLayout.engineSide(onScreen: screen)
    }

    private func shengjiName(onScreen screen: MatchSide) -> String {
        shengjiLogicalSide(onScreen: screen) == .left ? leftName : rightName
    }

    private func shengjiValue(onScreen screen: MatchSide, left: Int, right: Int) -> Int {
        shengjiLogicalSide(onScreen: screen) == .left ? left : right
    }

    @ViewBuilder
    private func shengjiPanelActions(side: MatchSide) -> some View {
        if !seriesFinalized && state.dealer == nil {
            scoreboardCardActionButton(
                NSLocalizedString("shengji_claim_dealer", value: "抢庄", comment: ""),
                width: Theme.usesPadLayout ? 104 : 88
            ) {
                VibrationManager.shared.vibrateMedium()
                send(.claimDealer(side))
            }
            .accessibilityIdentifier(side == .left ? "ui_test_shengji_left_banker" : "ui_test_shengji_right_banker")
        } else if !state.finished && !seriesFinalized {
            // Keep the two outer corners free for Back and Menu, even after swapping sides.
            let outer: Edge.Set = side == shengjiLogicalSide(onScreen: .left) ? .leading : .trailing
            ViewThatFits(in: .horizontal) {
                roundActions(side: side, compact: false).padding(.horizontal, 76)
                roundActions(side: side, compact: false).padding(outer, 76)
                roundActions(side: side, compact: true).padding(outer, 76)
            }
        }
    }

    private func roundActions(side: MatchSide, compact: Bool) -> some View {
        HStack(spacing: compact ? 6 : 12) {
            if state.dealer != side {
                scoreboardCardActionButton(
                    NSLocalizedString("shengji_take_dealer", value: "上台", comment: ""),
                    width: compact ? 56 : (Theme.usesPadLayout ? 96 : 80)
                ) {
                    VibrationManager.shared.vibrateMedium()
                    send(.resolveRound(winner: side, delta: 0))
                }
            }
            ForEach([1, 2, 3], id: \.self) { step in
                scoreboardCardActionButton("\(step)", isAddition: true, width: compact ? 44 : nil) {
                    VibrationManager.shared.vibrateMedium()
                    send(.resolveRound(winner: side, delta: step))
                }
            }
        }
    }

    /// 级牌文案：升到 A 继续打 A；已「过A」（index 超出级牌链，即 cap + 1）显示「过A」。
    /// 与安卓 ShengjiScoreScreen.levelLabel / 鸿蒙 ShengjiScore.getLevelText 同口径。
    private func level(_ index: Int) -> String {
        if index > levels.count - 1 {
            return NSLocalizedString("shengji_pass_a", value: "过A", comment: "")
        }
        return levels[min(max(0, index), levels.count - 1)]
    }
    private func send(_ intent: ShengjiTierIntent) {
        if let room {
            let action: SpecialtyAction
            switch intent {
            case .claimDealer(let side): action = .sport("dealer", side == .left ? 0 : 1, 0)
            case .resolveRound(let side, let delta): action = .sport("settle", side == .left ? 0 : 1, delta)
            case .addLevels(let side, let delta): action = .score(seat: side == .left ? 0 : 1, delta: delta)
            case .subtractLevels(let side, let delta): action = .score(seat: side == .left ? 0 : 1, delta: -delta)
            default: return
            }
            room.submitSpecialty(action)
            return
        }
        let timestamp = ReducerScoreboardRecordPersistence.nowMilliseconds()
        let result = reducer.reduce(state: state, intent: intent, at: timestamp)
        guard result.accepted else { return }
        history.append(state)
        if history.count > 80 { history.removeFirst(history.count - 80) }
        let wasFinished = state.finished
        state = result.state
        actionCount += 1
        actionLog.append(ReducerScoreboardRecordPersistence.snapshot(code: String(describing: intent), scores: [state.leftIndex, state.rightIndex]))
        appendDetailedAction(shengjiDetailedAction(
            for: intent,
            resultingState: state,
            epochMilliseconds: timestamp,
            roundNumber: nextDetailedRoundNumber
        ))
        if state.finished, !wasFinished {
            if room == nil, let pass = seriesPassMatchSide {
                pendingPassWinner = pass
                seriesDialogPassed = true
                seriesFinalized = false
                showSeriesRoundDialog = true
                showGameOverDialog = false
            } else {
                seriesFinalized = true
                showGameOverDialog = true
            }
            saveRecord()
        }
    }
    private func undo() -> Bool {
        guard let previous = history.popLast() else { return false }
        state = previous
        actionCount = max(0, actionCount - 1)
        actionLog.append(ReducerScoreboardRecordPersistence.snapshot(code: "undo", scores: [state.leftIndex, state.rightIndex]))
        appendDetailedAction(DetailedScoreAction(
            type: .undo,
            epochMilliseconds: ReducerScoreboardRecordPersistence.nowMilliseconds(),
            scores: [state.leftIndex, state.rightIndex],
            operationCode: "shengji_undo"
        ))
        showSeriesRoundDialog = false
        seriesDialogPassed = false
        pendingPassWinner = nil
        seriesFinalized = false
        seriesAwardByRank = false
        showGameOverDialog = false
        saveRecord()
        return true
    }
    private func resetMatch() {
        send(.reset)
        showGameOverDialog = false
        completedRounds = []
        pendingPassWinner = nil
        showSeriesRoundDialog = false
        seriesDialogPassed = false
        seriesFinalized = false
        seriesAwardByRank = false
        saveRecord()
    }
    private func startNewMatch() {
        saveRecord()
        state = ShengjiTierState(maxTierIndex: state.maxTierIndex)
        history.removeAll()
        actionLog.removeAll()
        detailedActions.removeAll()
        actionCount = 0
        startedAt = Date()
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.shengji.canonicalScoreboardIdentifier)
        try? ParticipantIdentityStore.shared.registerRecord(recordID)
        matchClockSession?.reset(startedAt: startedAt)
        showGameOverDialog = false
        completedRounds = []
        pendingPassWinner = nil
        showSeriesRoundDialog = false
        seriesDialogPassed = false
        seriesFinalized = false
        seriesAwardByRank = false
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func bindMatchClock() {
        guard let matchClockSession else { return }
        var visible = initialSetup?.showMatchTime ?? matchClockSession.isVisible
        if let recordId = initialResumeSessionId,
           let record = ManualResumeSessionStore.load(recordID: recordId),
           let restored = scoreboardBool(
               record.projectConfiguration?["showMatchTime"]
                   ?? record.extraData?["showMatchTime"]
           ) {
            visible = restored
        }
        matchClockSession.bind(startedAt: startedAt, isVisible: visible)
    }

    /// 对齐安卓 ShengjiScoreScreen 的 toggleMatchTime 菜单项。
    private var shengjiMatchClockMenuItems: [ScoreboardMenuItem] {
        let visible = matchClockSession?.isVisible
            ?? PreferencesManager.shared.scoreboardMatchTimeVisible(for: .shengji)
        return [
            ScoreboardMenuItem(
                // 开关类卡片恒定文案，状态交给颜色（对齐安卓 contentColor / 鸿蒙 activeColor）。
                title: NSLocalizedString("scoreboard_match_time_menu", value: "时间显示", comment: ""),
                action: "toggleMatchTime",
                group: .tools,
                icon: "clock",
                keepDialogOpen: true,
                activeColor: visible ? Theme.primary : nil
            )
        ]
    }

    private func toggleMatchClockVisibility() {
        guard let session = matchClockSession else { return }
        session.isVisible.toggle()
        PreferencesManager.shared.setScoreboardMatchTimeVisible(session.isVisible, for: .shengji)
        showMatchTimeToast(session.isVisible)
    }

    /// 菜单保持打开，用 toast 说明时间显示已被切换。
    private func showMatchTimeToast(_ visible: Bool) {
        let message = NSLocalizedString(
            visible ? "scoreboard_match_time_shown_toast" : "scoreboard_match_time_hidden_toast",
            value: visible ? "已显示比赛时间" : "已隐藏比赛时间",
            comment: ""
        )
        matchTimeToast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if matchTimeToast == message { matchTimeToast = nil }
        }
    }

    private var seriesPassMatchSide: MatchSide? {
        if let pendingPassWinner { return pendingPassWinner }
        guard state.finished else { return nil }
        if state.leftIndex > state.maxTierIndex { return .left }
        if state.rightIndex > state.maxTierIndex { return .right }
        return nil
    }

    private var seriesPassCardSide: CardSeriesSide? {
        seriesPassMatchSide.map { $0 == .left ? .team1 : .team2 }
    }

    private func seriesRounds(award: Bool) -> [CardRound] {
        let from = CardSeriesRules.roundStart(completedRounds)
        let metrics = CardSeriesActionMetricsReader.metrics(actions: detailedActions, from: from)
        return CardSeriesRules.rounds(
            completed: completedRounds,
            from: from,
            actionCount: metrics.actionCount,
            lastActionIsGameEnd: metrics.lastActionIsGameEnd,
            hands: metrics.hands,
            played: metrics.played,
            left: state.leftIndex,
            right: state.rightIndex,
            passed: seriesPassCardSide,
            award: award
        )
    }

    private var shengjiSeriesRoundDialog: some View {
        let passed = seriesDialogPassed
        let rounds = seriesRounds(award: false)
        let awardRounds = seriesRounds(award: true)
        let wins = CardSeriesRules.wins(rounds)
        let awardWins = CardSeriesRules.wins(awardRounds)
        let leaderSide: MatchSide? = {
            if passed { return seriesPassMatchSide }
            if state.leftIndex == state.rightIndex { return nil }
            return state.leftIndex > state.rightIndex ? .left : .right
        }()
        let leaderName: String = leaderSide == .left ? leftName : leaderSide == .right ? rightName : ""
        let title = passed
            ? String(format: NSLocalizedString("card_series_ended_format", value: "第 %d 局结束", comment: ""), completedRounds.count + 1)
            : NSLocalizedString("card_series_end", value: "结束系列赛", comment: "")
        return CardSeriesRoundDialog(
            title: title,
            passed: passed,
            empty: rounds.isEmpty,
            undoable: !history.isEmpty,
            ranks: "\(leftName) \(level(state.leftIndex)) · \(rightName) \(level(state.rightIndex))",
            leader: leaderName,
            showWins: passed ? rounds.count > 1 : awardRounds.count > 1,
            winLine: "\(wins.left) - \(wins.right)",
            agreedLine: "\(awardWins.left) - \(awardWins.right)",
            onNext: { nextSeriesRound() },
            onKeep: { showSeriesRoundDialog = false },
            onUndo: {
                showSeriesRoundDialog = false
                seriesDialogPassed = false
                pendingPassWinner = nil
                seriesFinalized = false
                _ = undo()
            },
            onFinish: { award in completeShengjiSeriesFinish(award: passed ? false : award) },
            onCancel: { showSeriesRoundDialog = false }
        )
    }

    private func nextSeriesRound() {
        guard seriesPassMatchSide != nil else { return }
        completedRounds = seriesRounds(award: false)
        showSeriesRoundDialog = false
        seriesDialogPassed = false
        pendingPassWinner = nil
        seriesFinalized = false
        seriesAwardByRank = false
        state = ShengjiTierState(maxTierIndex: state.maxTierIndex)
        history.removeAll()
        showGameOverDialog = false
        matchClockSession?.reset(startedAt: startedAt)
        saveRecord()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func completeShengjiSeriesFinish(award: Bool) {
        showSeriesRoundDialog = false
        if !state.finished {
            let timestamp = ReducerScoreboardRecordPersistence.nowMilliseconds()
            let before = state
            let result = reducer.reduce(state: state, intent: .finish, at: timestamp)
            guard result.accepted else { return }
            history.append(before)
            if history.count > 80 { history.removeFirst(history.count - 80) }
            state = result.state
            actionCount += 1
            actionLog.append(ReducerScoreboardRecordPersistence.snapshot(
                code: "finish",
                scores: [state.leftIndex, state.rightIndex]
            ))
            appendDetailedAction(shengjiDetailedAction(
                for: .finish,
                resultingState: state,
                epochMilliseconds: timestamp,
                roundNumber: nextDetailedRoundNumber
            ))
        }
        seriesFinalized = true
        seriesAwardByRank = seriesDialogPassed ? false : award
        seriesDialogPassed = false
        showGameOverDialog = true
        saveRecord()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func finishMatch() {
        guard !seriesFinalized else { return }
        guard !state.finished else { return }
        showMatchEndDialog = true
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool { room != nil }

    private var matchEndKind: MatchEndKind {
        matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .shengji)
    }

    private var matchEndHasProgress: Bool {
        actionCount > 0 || !completedRounds.isEmpty || state.dealer != nil
            || state.leftIndex != 0 || state.rightIndex != 0
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            // 既有系列赛结算：沿用局末确认弹窗，自然完赛路径不变。
            pendingPassWinner = nil
            seriesDialogPassed = false
            showSeriesRoundDialog = true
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
        guard saveRecord() else { return }
        Task { @MainActor in
            do {
                guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
                try await MatchEndSession.pause(sessionID: sessionID)
                suppressExitSnapshot = true
                exit()
            } catch {
                showPersistenceError = true
            }
        }
    }

    /// 结束并丢弃：停止快照写回并清除草稿，不生成正式记录。
    private func discardMatchAndExit() {
        suppressExitSnapshot = true
        Task { @MainActor in
            do {
                guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
                try await MatchEndSession.discard(sessionID: sessionID)
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            } catch {
                suppressExitSnapshot = false
                showPersistenceError = true
            }
        }
    }
    private func applyEdit(left: String, right: String, leftScore: String, rightScore: String) {
        guard room == nil else { return }
        let previousState = state
        let previousLeftName = leftName
        let previousRightName = rightName
        // 打A规则：编辑框里可以填「过A」（= cap + 1），否则只能改到 A。
        let passALabel = NSLocalizedString("shengji_pass_a", value: "过A", comment: "")
        func editIndex(_ text: String, fallback: Int) -> Int {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.compare(passALabel, options: .caseInsensitive) == .orderedSame {
                return levels.count
            }
            return levels.firstIndex(of: trimmed.uppercased()) ?? fallback
        }
        let screenLeftIndex = editIndex(leftScore, fallback: shengjiValue(onScreen: .left, left: state.leftIndex, right: state.rightIndex))
        let screenRightIndex = editIndex(rightScore, fallback: shengjiValue(onScreen: .right, left: state.leftIndex, right: state.rightIndex))
        let leftIdentityOnScreenLeft = shengjiLogicalSide(onScreen: .left) == .left
        let nextLeftIndex = leftIdentityOnScreenLeft ? screenLeftIndex : screenRightIndex
        let nextRightIndex = leftIdentityOnScreenLeft ? screenRightIndex : screenLeftIndex
        let result = reducer.reduce(
            state: state,
            intent: .adminCorrect(left: nextLeftIndex, right: nextRightIndex),
            at: ReducerScoreboardRecordPersistence.nowMilliseconds()
        )
        guard result.accepted else { return }
        let next = result.state

        let screenLeftName = left.isEmpty ? shengjiName(onScreen: .left) : left
        let screenRightName = right.isEmpty ? shengjiName(onScreen: .right) : right
        let nextLeftName = leftIdentityOnScreenLeft ? screenLeftName : screenRightName
        let nextRightName = leftIdentityOnScreenLeft ? screenRightName : screenLeftName
        let stateChanged = next != previousState
        let namesChanged = nextLeftName != previousLeftName || nextRightName != previousRightName
        guard stateChanged || namesChanged else { return }

        if stateChanged {
            history.append(previousState)
            if history.count > 80 { history.removeFirst(history.count - 80) }
        }
        state = next
        leftName = nextLeftName
        rightName = nextRightName
        actionCount += 1
        actionLog.append(ReducerScoreboardRecordPersistence.snapshot(
            code: "adminCorrect",
            scores: [state.leftIndex, state.rightIndex]
        ))
        appendDetailedAction(shengjiDetailedAction(
            for: .adminCorrect(left: nextLeftIndex, right: nextRightIndex),
            resultingState: state,
            epochMilliseconds: ReducerScoreboardRecordPersistence.nowMilliseconds(),
            roundNumber: nextDetailedRoundNumber
        ))
    }
    private func exit() {
        if !suppressExitSnapshot { saveRecord() }
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }
    private func registerSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(snapshot: syncSnapshot) { intent in
            guard LocalScoreboardMutationPolicy.allowsMutation(
                isEditing: scoreboardEditing,
                finished: state.finished,
                scoringLocked: false
            ) else { return }
            switch intent {
            case .addLeft:
                let side = shengjiLogicalSide(onScreen: .left)
                if state.dealer == nil { send(.claimDealer(side)) }
                else { send(.resolveRound(winner: side, delta: 1)) }
            case .addRight:
                let side = shengjiLogicalSide(onScreen: .right)
                if state.dealer == nil { send(.claimDealer(side)) }
                else { send(.resolveRound(winner: side, delta: 1)) }
            case .subtractLeft: send(.subtractLevels(side: shengjiLogicalSide(onScreen: .left), delta: 1))
            case .subtractRight: send(.subtractLevels(side: shengjiLogicalSide(onScreen: .right), delta: 1))
            case .undo: _ = undo()
            case .exchangeSides: send(.exchangeSides)
            default: break
            }
        }
    }
    private func syncSnapshot() -> LocalScoreboardDisplayState {
        let rounds = completedRounds.isEmpty && !seriesFinalized
            ? [] : seriesRounds(award: seriesFinalized && seriesAwardByRank)
        let wins = CardSeriesRules.wins(rounds)
        let leftWins = state.sidesSwapped ? wins.right : wins.left
        let rightWins = state.sidesSwapped ? wins.left : wins.right
        let hasWins = rounds.isEmpty == false
        var compact = LocalScoreboardDisplayState(
            gameID: GameType.shengji.canonicalScoreboardIdentifier,
            title: "",
            leftName: shengjiName(onScreen: .left),
            rightName: shengjiName(onScreen: .right),
            leftScore: level(shengjiValue(onScreen: .left, left: state.leftIndex, right: state.rightIndex)),
            rightScore: level(shengjiValue(onScreen: .right, left: state.leftIndex, right: state.rightIndex)),
            leftDetail: hasWins ? String(format: NSLocalizedString("card_series_wins_format", value: "%d 胜", comment: ""), leftWins) : nil,
            rightDetail: hasWins ? String(format: NSLocalizedString("card_series_wins_format", value: "%d 胜", comment: ""), rightWins) : nil,
            themeID: ScoreboardAppearanceSnapshot.current().theme.rawValue,
            fontID: typographyPreference.font.rawValue,
            scoreMultiplier: typographyPreference.scoreMultiplier,
            nameMultiplier: typographyPreference.nameMultiplier,
            secondaryMultiplier: typographyPreference.secondaryMultiplier,
            finished: state.finished && (room != nil || seriesFinalized),
            revision: 0
        )
        compact.leftSets = hasWins ? leftWins : nil
        compact.rightSets = hasWins ? rightWins : nil
        let roundNumber = seriesFinalized ? max(1, rounds.count) : completedRounds.count + 1
        var sportState: [String: ScoreboardDisplayValue] = [
            "team0ScreenSide": .string(state.sidesSwapped ? "right" : "left"),
            "shengjiRedRank": .string(level(state.leftIndex)),
            "shengjiBlueRank": .string(level(state.rightIndex)),
            "currentSet": .integer(roundNumber),
            "resultScoreLevel": .string(roundNumber > 1 ? "sets" : "score")
        ]
        if let dealer = state.dealer {
            sportState["shengjiBankerTeam"] = .string(dealer == .left ? "team_0" : "team_1")
        }
        compact.externalState = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .boardCard,
            sportState: sportState,
            visualScores: (
                shengjiValue(onScreen: .left, left: state.leftIndex, right: state.rightIndex),
                shengjiValue(onScreen: .right, left: state.leftIndex, right: state.rightIndex)
            )
        )
        return compact
    }
    @discardableResult
    private func saveRecord() -> Bool {
        guard room == nil else { return true }
        let finished = state.finished && seriesFinalized
        let savedRounds = seriesRounds(award: seriesFinalized ? seriesAwardByRank : false)
        let savedWins = CardSeriesRules.wins(savedRounds)
        let hasSeriesScore = savedRounds.count > 1 && savedWins.left + savedWins.right > 0
        let pendingSide: String? = seriesFinalized ? nil : seriesPassCardSide.map { $0 == .team1 ? "TEAM1" : "TEAM2" }
        var extra: [String: Any] = [
            "showMatchTime": matchClockSession?.isVisible ?? false,
            "cardRounds": CardSeriesRecordCodec.encodeRounds(savedRounds),
            "cardSeriesAward": seriesAwardByRank,
            "cardSeriesFinalized": seriesFinalized
        ]
        if let pendingSide { extra["cardPendingPass"] = pendingSide }
        let success = ReducerScoreboardRecordPersistence.saveRecord(
            id: recordID, gameType: .shengji, startedAt: startedAt,
            leftName: leftName, rightName: rightName,
            left: hasSeriesScore ? savedWins.left : state.leftIndex,
            right: hasSeriesScore ? savedWins.right : state.rightIndex,
            actionCount: actionCount,
            actions: actionLog,
            detailedActions: detailedActions,
            undoStates: Array(history.suffix(80)),
            finished: finished,
            snapshot: state,
            extra: extra,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: ScoreCore.GameType.shengji.rawValue,
                "showMatchTime": matchClockSession?.isVisible ?? false
            ]
        )
        if !success { showPersistenceError = true }
        return success
    }

    private var nextDetailedRoundNumber: Int {
        (detailedActions.compactMap(\.roundNumber).max() ?? 0) + 1
    }

    private func appendDetailedAction(_ action: DetailedScoreAction) {
        if detailedActions.isEmpty {
            switch action.type {
            case .matchStarted:
                break
            default:
                detailedActions.append(DetailedScoreAction(
                    type: .matchStarted,
                    epochMilliseconds: Int64(startedAt.timeIntervalSince1970 * 1_000),
                    scores: [0, 0],
                    operationCode: "shengji_match_started"
                ))
            }
        }
        detailedActions.append(action)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
