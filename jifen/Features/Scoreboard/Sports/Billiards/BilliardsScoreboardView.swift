//
//  BilliardsScoreboardView.swift
//  jifen
//
//  台球：左右半区 +1，对齐鸿蒙/安卓 S1 线分（0…9999、草稿、结束比赛）。
//

import SwiftUI
import RecordCore
import ScoreCore

enum BilliardsScoreboardPalette {
    static let dock = Color(hex: "181818")
    static let secondaryText = Color(hex: "C7C7CC")
}

enum BilliardsRecordIdentity {
    static func initial(resuming recordID: String?) -> String {
        recordID ?? UUID().uuidString
    }

    static func next() -> String {
        UUID().uuidString
    }
}

struct BilliardsScoreboardView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var scenePhase
    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var onNavigationBack: (() -> Void)? = nil
    var collaborative: CoScoringS1Bridge? = nil

    @State private var controller: BaseScoreboardController
    @State private var viewModel: LineScoreViewModel
    @State private var responsiveScoreFontSize: CGFloat = ScoreboardConstants.baseMainScoreFontSize
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var earlyFinishRequested = false
    @State private var showFinishedRecordDetail = false
    @State private var recordID: String
    @State private var initialParticipantSelections: [String: ParticipantSelection]?

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil,
        collaborative: CoScoringS1Bridge? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack
        self.collaborative = collaborative
        let c = BaseScoreboardController.billiards()
        _controller = State(initialValue: c)
        _viewModel = State(initialValue: LineScoreViewModel(
            controller: c,
            rules: .nonNegative,
            defaultNames: DefaultParticipantNames.resolve(for: .billiards)
        ))
        _recordID = State(initialValue: BilliardsRecordIdentity.initial(resuming: initialResumeSessionId))
        _initialParticipantSelections = State(initialValue: initialResumeSessionId == nil ? (initialSetup?.participantSelections ?? [:]) : nil)
    }

    var body: some View {
        ZStack {
            ScoreboardTemplate(
                config: TemplateConfig(
                    gameType: .billiards,
                    controller: controller,
                    viewModel: viewModel,
                    scoreFontSize: responsiveScoreFontSize,
                    nameType: ScoreboardCommonNamePolicy.nameType(for: .billiards),
                    scoreTextProvider: { _, team in "\(team.score)" },
                    showEndGame: collaborative == nil,
                    showSettleMatch: collaborative == nil,
                    showsLocalMutatingChrome: collaborative == nil,
                    onEndGame: {
                        guard collaborative == nil else { return }
                        showMatchEndDialog = true
                    }
                ),
                onBack: {
                    saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
                    if let onNavigationBack {
                        onNavigationBack()
                    } else {
                        dismiss()
                    }
                }
            )

            if showGameOverDialog {
                GameOverDialog(
                    winnerName: winnerName,
                    gameType: .billiards,
                    leftName: viewModel.leftTeam.name,
                    rightName: viewModel.rightTeam.name,
                    leftScore: viewModel.leftTeam.score,
                    rightScore: viewModel.rightTeam.score,
                    endedEarly: earlyFinishRequested,
                    shareRecordId: recordID,
                    onNewGame: {
                        startNewMatch()
                    },
                    onRecords: {
                        saveGameRecordInRealTime(isGameFinished: true)
                        showFinishedRecordDetail = true
                    },
                    onShare: {
                        ScoreboardShareSupport.present(
                            text: "\(viewModel.leftTeam.name) \(viewModel.leftTeam.score) - \(viewModel.rightTeam.score) \(viewModel.rightTeam.name)"
                        )
                    },
                    onExit: {
                        saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
                        performScoreboardExit(
                            onNavigationBack: onNavigationBack,
                            dismiss: dismiss
                        )
                    }
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .fullScreenCover(isPresented: $showFinishedRecordDetail) {
            NavigationStack {
                ScoreboardRecordDetailPage(recordId: recordID)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ModalCloseButton { showFinishedRecordDetail = false }
                        }
                    }
            }
        }
        .navigationTitle(NSLocalizedString("game_billiards", comment: "Billiards"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(.landscape)
        .registerParticipantSetupOnAppear(recordID: recordID, selections: initialParticipantSelections)
        .onAppear {
            if let setup = initialSetup {
                if !setup.team1Name.isEmpty { viewModel.leftTeam.name = setup.team1Name }
                if !setup.team2Name.isEmpty { viewModel.rightTeam.name = setup.team2Name }
                onSetupConsumed?()
            }
            restoreResumeIfNeeded()
            if let collaborative {
                collaborative.attach(lineViewModel: viewModel)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            min(proxy.size.width, proxy.size.height)
        } action: { shortSide in
            responsiveScoreFontSize = calculateResponsiveScoreFontSize(containerShortSide: shortSide)
        }
        .onChange(of: viewModel.gameFinished) { _, finished in
            if finished {
                showGameOverDialog = true
                saveGameRecordInRealTime(isGameFinished: true)
            }
        }
        .onChange(of: viewModel.persistenceRevision) { _, _ in
            saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
            }
        }
        .onDisappear {
            saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
        }
        .scoreboardRoomInvitation(
            enabled: collaborative == nil && !viewModel.gameFinished,
            capture: {
                .line(game: .billiards, state: viewModel.sessionState, controller: controller, recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndKind,
            hasProgress: hasMatchProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
    }

    private var winnerName: String {
        guard viewModel.gameFinished else { return "" }
        if viewModel.leftTeam.score > viewModel.rightTeam.score { return viewModel.leftTeam.name }
        if viewModel.rightTeam.score > viewModel.leftTeam.score { return viewModel.rightTeam.name }
        return ""
    }

    private var matchEndLinkedLocked: Bool { collaborative != nil }

    private var matchEndKind: MatchEndKind {
        matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .billiards)
    }

    private var hasMatchProgress: Bool {
        !controller.getGameActions().isEmpty
            || viewModel.leftTeam.score != 0
            || viewModel.rightTeam.score != 0
            || viewModel.gameFinished
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            earlyFinishRequested = matchEndKind == .target
            viewModel.endGame()
        case .pause:
            pauseMatchAndExit()
        case .discard:
            discardMatchAndExit()
        case .saveCompleted:
            break
        }
    }

    /// 保存进度并退出：先落盘最新草稿并隐藏首页入口，再退出页面。
    private func pauseMatchAndExit() {
        saveGameRecordInRealTime(isGameFinished: false)
        guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else {
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            return
        }
        Task { @MainActor in
            do {
                try await MatchEndSession.pause(sessionID: sessionID)
                suppressExitSnapshot = true
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            } catch {
                // 保留在页面，下一次快照写回时重试
            }
        }
    }

    /// 结束并丢弃：停止草稿写回并清除会话，不生成正式记录。
    private func discardMatchAndExit() {
        suppressExitSnapshot = true
        guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else {
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            return
        }
        Task { @MainActor in
            do {
                try await MatchEndSession.discard(sessionID: sessionID)
            } catch {
                suppressExitSnapshot = false
                return
            }
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
        }
    }

    private func calculateResponsiveScoreFontSize(containerShortSide: CGFloat) -> CGFloat {
        ScoreboardLayoutMetrics.mainScoreFontSize(halfViewportHeight: containerShortSide)
    }

    private func startNewMatch() {
        guard collaborative == nil else { return }
        let previousIdentityRecord = recordID
        // Preserve the completed match before switching identity. A new match
        // must not reuse the resumed/timestamp-derived record or its undo log.
        saveGameRecordInRealTime(isGameFinished: true)

        let freshState = viewModel.makeFreshMatchState()
        // 先做可能抛错的 source 继承，再切换控制器/记录身份：失败时保持原局状态，
        // 不再出现「控制器已重置但 recordID 回滚」的半应用状态（与另外三个台球视图一致）。
        let nextRecordID = BilliardsRecordIdentity.next()
        do {try GroupBilliardsPersistence.shared.inheritSource(from:previousIdentityRecord,to:nextRecordID)} catch {ScoreboardPersistenceFailureReporter.report(error,context:"Group rematch source");return}
        recordID = nextRecordID
        controller.beginNewMatch()
        ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: recordID)
        viewModel.restoreSession(state: freshState, history: [])
        showGameOverDialog = false
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func restoreResumeIfNeeded() {
        guard let recordId = initialResumeSessionId,
              let record = ManualResumeSessionStore.load(recordID: recordId) else {
            return
        }

        controller.gameStartTime = record.startTime
        controller.gameActions = record.actions
        controller.gameRecordSaved = false

        if let data = record.stateSnapshot,
           let resumeState = try? JSONDecoder().decode(LineScoreResumeState.self, from: data) {
            controller.gameActions = resumeState.intentTimeline
            viewModel.restoreSession(resumeState)
            return
        }

        viewModel.leftTeam.name = record.team1Name
        viewModel.rightTeam.name = record.team2Name
        viewModel.leftTeam.score = record.team1FinalScore
        viewModel.rightTeam.score = record.team2FinalScore
    }

    private func saveGameRecordInRealTime(isGameFinished: Bool = false) {
        guard collaborative == nil, !suppressExitSnapshot else { return }
        let finished = isGameFinished || viewModel.gameFinished
        let hasProgress = !controller.getGameActions().isEmpty
            || viewModel.leftTeam.score != 0
            || viewModel.rightTeam.score != 0
            || finished
        var extraData: [String: Any] = [
            "schemaVersion": ScoreboardRecord.currentSchemaVersion,
            "canonicalGameType": GameType.billiards.canonicalScoreboardIdentifier
        ]
        if earlyFinishRequested, finished {
            extraData[MatchEndSession.endedEarlyKey] = true
        }
        let resumeState = LineScoreResumeState(
            state: viewModel.sessionState,
            undoHistory: viewModel.resumeHistory,
            intentTimeline: controller.getGameActions()
        )
        controller.saveRealtimeRecord(
            id: recordID,
            hasProgress: hasProgress,
            isFinished: finished,
            team1Name: viewModel.leftTeam.name,
            team2Name: viewModel.rightTeam.name,
            team1FinalScore: viewModel.leftTeam.score,
            team2FinalScore: viewModel.rightTeam.score,
            extraData: extraData,
            projectConfiguration: [
                "minimumScore": 0,
                "maximumScore": 9_999
            ],
            snapshot: resumeState,
            snapshotErrorLabel: "billiards"
        )
    }
}

#Preview {
    NavigationStack {
        BilliardsScoreboardView()
    }
}
