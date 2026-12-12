//
//  SimpleScoreboardView.swift
//  jifen
//
//  简单计分：左右两队；对齐鸿蒙/安卓 SimpleScore（草稿、结束比赛、自定义加减分）。
//

import ScoreCore
import SwiftUI

struct SimpleScoreboardView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.scoreboardMatchClockSession) private var matchClockSession
    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var onNavigationBack: (() -> Void)? = nil
    var collaborative: CoScoringS1Bridge? = nil

    @State private var controller: BaseScoreboardController
    @State private var viewModel: LineScoreViewModel
    @State private var responsiveScoreFontSize: CGFloat = ScoreboardConstants.baseMainScoreFontSize
    @State private var customAdjustEnabled: Bool
    @State private var adjustTargetIsLeft: Bool?
    @State private var showGameOverDialog = false
    @State private var showFinishedRecordDetail = false
    /// 菜单开关类操作（时间显示）不收起菜单，用一次性 toast 反馈当前状态。
    @State private var matchTimeToast: String?
    @State private var recordID: String
    @State private var registersParticipantOwner: Bool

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
        let c = BaseScoreboardController.simpleScore()
        _controller = State(initialValue: c)
        _viewModel = State(initialValue: LineScoreViewModel(
            controller: c,
            rules: .freeCounter,
            defaultNames: DefaultParticipantNames.resolve(for: .simpleScore)
        ))
        _recordID = State(initialValue: ScoreboardRecordIdentity.initial(
            prefix: GameType.simpleScore.canonicalScoreboardIdentifier,
            resuming: initialResumeSessionId
        ))
        let enabled = initialSetup?.multiScoreCustomAdjustEnabled
            ?? PreferencesManager.shared.simpleScoreCustomAdjustEnabled
        _customAdjustEnabled = State(initialValue: enabled)
        _registersParticipantOwner = State(initialValue: initialResumeSessionId == nil)
    }

    var body: some View {
        ZStack {
            ScoreboardTemplate(
                config: TemplateConfig(
                    gameType: .simpleScore,
                    controller: controller,
                    viewModel: viewModel,
                    scoreFontSize: responsiveScoreFontSize,
                    nameType: ScoreboardCommonNamePolicy.nameType(for: .simpleScore),
                    scoreTextProvider: { _, team in "\(team.score)" },
                    onEditModeChange: { editing in
                        if editing { adjustTargetIsLeft = nil }
                    },
                    showEndGame: collaborative == nil,
                    showSettleMatch: collaborative == nil,
                    showsLocalMutatingChrome: collaborative == nil,
                    extraMenuItemsProvider: { [matchClockSession] in
                        // 对齐安卓 S1DualSideScoreRouteScreen supportsMatchTime：简单计分提供
                        // "显示/隐藏比赛时间"菜单项。
                        let visible = matchClockSession?.isVisible
                            ?? PreferencesManager.shared.scoreboardMatchTimeVisible(for: .simpleScore)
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
                    },
                    onMenuAction: { [matchClockSession] action in
                        guard action == "toggleMatchTime", let session = matchClockSession else { return }
                        // 菜单保持打开（keepDialogOpen）：就地切换 + toast 提示当前状态。
                        session.isVisible.toggle()
                        PreferencesManager.shared.setScoreboardMatchTimeVisible(
                            session.isVisible,
                            for: .simpleScore
                        )
                        showMatchTimeToast(session.isVisible)
                    },
                    onScorePanelTap: (collaborative == nil && customAdjustEnabled)
                        ? { isLeft in
                            guard !viewModel.gameFinished else { return }
                            adjustTargetIsLeft = isLeft
                        }
                        : nil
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

            if let isLeft = adjustTargetIsLeft {
                ScoreCustomAdjustPanel(
                    targetName: isLeft ? viewModel.leftTeam.name : viewModel.rightTeam.name,
                    currentScore: isLeft ? viewModel.leftTeam.score : viewModel.rightTeam.score,
                    onDismiss: { adjustTargetIsLeft = nil },
                    onAdjust: { delta in
                        viewModel.adjustScore(isLeft: isLeft, delta: delta)
                        if collaborative == nil { LocalScoreboardSyncCoordinator.shared.publishSnapshot() }
                    }
                )
            }

            if showGameOverDialog {
                GameOverDialog(
                    participantAvatarMap: controller.participantAvatars,
                    winnerName: winnerName,
                    gameType: .simpleScore,
                    leftName: viewModel.leftTeam.name,
                    rightName: viewModel.rightTeam.name,
                    leftScore: viewModel.leftTeam.score,
                    rightScore: viewModel.rightTeam.score,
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
        .animation(.easeInOut(duration: 0.2), value: adjustTargetIsLeft)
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
        .navigationTitle(NSLocalizedString("game_simple_score", comment: "Simple Score"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(.landscape)
        .overlay(alignment: .bottom) {
            if let matchTimeToast {
                ToastView(message: matchTimeToast)
                    .padding(.bottom, 96)
                    .allowsHitTesting(false)
            }
        }
        .registerParticipantSetupOnAppear(recordID: recordID, selections: registersParticipantOwner ? [:] : nil)
        .onAppear {
            if let setup = initialSetup {
                if !setup.team1Name.isEmpty { viewModel.leftTeam.name = setup.team1Name }
                if !setup.team2Name.isEmpty { viewModel.rightTeam.name = setup.team2Name }
                viewModel.applyParticipantAvatars(from: setup, isDoubles: false)
                controller.setParticipantAvatars(viewModel.participantAvatarSnapshot(isDoubles: false))
                if let flag = setup.multiScoreCustomAdjustEnabled {
                    customAdjustEnabled = flag
                }
                onSetupConsumed?()
            }
            restoreResumeIfNeeded()
            bindMatchClock()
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
        .onChange(of: matchClockSession?.isVisible) { _, _ in
            saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
        }
        .onDisappear {
            saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
        }
        .scoreboardRoomInvitation(
            enabled: collaborative == nil && !viewModel.gameFinished,
            capture: {
                .line(game: .simpleScore, state: viewModel.sessionState, controller: controller, recordID: recordID,
                      showMatchTime: matchClockSession?.isVisible ?? false)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private var winnerName: String {
        guard viewModel.gameFinished else { return "" }
        if viewModel.leftTeam.score > viewModel.rightTeam.score { return viewModel.leftTeam.name }
        if viewModel.rightTeam.score > viewModel.leftTeam.score { return viewModel.rightTeam.name }
        return ""
    }

    private func calculateResponsiveScoreFontSize(containerShortSide: CGFloat) -> CGFloat {
        ScoreboardLayoutMetrics.mainScoreFontSize(halfViewportHeight: containerShortSide)
    }

    private func startNewMatch() {
        guard collaborative == nil else { return }
        saveGameRecordInRealTime(isGameFinished: true)

        let freshState = viewModel.makeFreshMatchState()
        controller.beginNewMatch()
        recordID = ScoreboardRecordIdentity.next(
            prefix: GameType.simpleScore.canonicalScoreboardIdentifier
        )
        try? ParticipantIdentityStore.shared.registerRecord(recordID)
        matchClockSession?.reset(startedAt: controller.gameStartTime)
        viewModel.restoreSession(state: freshState, history: [])
        adjustTargetIsLeft = nil
        showGameOverDialog = false
        if collaborative == nil { LocalScoreboardSyncCoordinator.shared.publishSnapshot() }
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
        matchClockSession.bind(
            startedAt: controller.gameStartTime,
            isVisible: visible
        )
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
            if let flag = record.extraData?["multiScoreCustomAdjustEnabled"]?.value as? Bool {
                customAdjustEnabled = flag
            }
            return
        }

        viewModel.leftTeam.name = record.team1Name
        viewModel.rightTeam.name = record.team2Name
        viewModel.leftTeam.score = record.team1FinalScore
        viewModel.rightTeam.score = record.team2FinalScore

        if let flag = record.extraData?["multiScoreCustomAdjustEnabled"]?.value as? Bool {
            customAdjustEnabled = flag
        }
    }

    private func saveGameRecordInRealTime(isGameFinished: Bool = false) {
        // Collaborative sessions own the authoritative record; local writes
        // would duplicate every score event and fight the room checkpoint.
        guard collaborative == nil else { return }
        let finished = isGameFinished || viewModel.gameFinished
        let hasProgress = !controller.getGameActions().isEmpty
            || viewModel.leftTeam.score != 0
            || viewModel.rightTeam.score != 0
            || finished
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
            extraData: [
                "multiScoreCustomAdjustEnabled": customAdjustEnabled,
                "showMatchTime": matchClockSession?.isVisible ?? false
            ],
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: ScoreCore.GameType.simpleScore.rawValue,
                "minimumScore": LineScoreRuleSet.freeCounter.minimum,
                "maximumScore": LineScoreRuleSet.freeCounter.maximum,
                "showMatchTime": matchClockSession?.isVisible ?? false
            ],
            snapshot: resumeState,
            snapshotErrorLabel: "simple score"
        )
    }
}

#Preview {
    NavigationStack {
        SimpleScoreboardView()
    }
}
