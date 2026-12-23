//
//  BoxingScoreboardView.swift
//  jifen
//
//  拳击计分板：总分 + 胜回合数，通过「回合结束」弹窗输入本回合双方分数。
//

import ScoreCore
import SwiftUI

struct BoxingScoreboardView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var scenePhase
    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var onNavigationBack: (() -> Void)? = nil
    @State private var controller: BaseScoreboardController
    @State private var viewModel: BoxingViewModel
    @State private var typographySession = ScoreboardTypographySession(
        styleID: ScoreboardStyleID(gameType: .boxing)
    )
    @State private var scoreboardSize: CGSize = .zero
    @State private var showRoundDialog: Bool = false
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var showFinishedRecordDetail = false
    @State private var roundLeftPoints: Int = 10
    @State private var roundRightPoints: Int = 10
    @State private var roundFrame: CoScoreProjectState?
    private let room: NativeRoomProjectBridge?
    @State private var recordID: String
    @State private var initialParticipantSelections: [String: ParticipantSelection]?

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
        let controller = BaseScoreboardController.boxing()
        _controller = State(initialValue: controller)
        _viewModel = State(initialValue: BoxingViewModel(controller: controller))
        _recordID = State(initialValue: ScoreboardRecordIdentity.initial(
            prefix: GameType.boxing.canonicalScoreboardIdentifier,
            resuming: initialResumeSessionId
        ))
        _initialParticipantSelections = State(initialValue: initialResumeSessionId == nil
            ? (initialSetup?.participantSelections ?? [:]) : nil)
    }

    private var boxingBoard: some View {
        let roomTap: ((Bool) -> Void)? = room == nil ? nil : { _ in openRoundDialog(vibrate: false) }
        return ScoreboardTemplate(
        config: TemplateConfig(
            gameType: .boxing,
            controller: controller,
            viewModel: viewModel,
            nameType: ScoreboardCommonNamePolicy.nameType(for: .boxing),
            scoreTextProvider: { _, team in "\(team.score)" },
            contentOverlayProvider: { _, _ in AnyView(roundControlsOverlay) },
            showEndGame: true,
            showsUndo: room == nil,
            showsExchangeSides: room == nil,
            onEndGame: { showMatchEndDialog = true },
            scoringEnabledProvider: { room?.readOnly != true },
            syncSportStateProvider: {
                [
                    "boxingCurrentRound": .integer(viewModel.currentRound),
                    "boxingMaxRounds": .integer(viewModel.maxRounds)
                ]
            },
            onScorePanelTap: roomTap
        ),
        typographySession: typographySession,
        onBack: {
            if room == nil {
                viewModel.saveGameRecordInRealTime(recordID: recordID, isGameFinished: viewModel.gameFinished)
            }
            if let onNavigationBack {
                onNavigationBack()
            } else {
                dismiss()
            }
        }
    )
    }

    var body: some View {
        boxingContent
        .observeSpecialtyRoom(room, onUpdate: updateRoom)
        .scoreboardRoomInvitation(
            enabled: room == nil && !viewModel.gameFinished,
            capture: captureRoomInvitation,
            onLeaveBoard: onNavigationBack
        )
    }

    private func captureRoomInvitation() -> CoScoringBoardInvitation? {
        let rules = BoxingRoomRules()
        let startedAt = Int(CoScoringBoardInvitation.milliseconds(controller.gameStartTime))
        let checkpoint = rules.boardSeed(viewModel.matchState, startedAt: startedAt,
                                         actions: CoScoringBoardInvitation.controllerActions(controller, game: .boxing))
        return .specialty(rules, root: checkpoint, recordID: recordID)
    }

    private func updateRoom(_ root: RoomFields) {
        let rules = BoxingRoomRules()
        guard let match = rules.match(root) else { return }
        if showRoundDialog, let room, let frame = roundFrame,
           let adapter = room.adapter as? NativeSpecialtyAdapter, let previous = adapter.data(frame),
           rules.revisionKey(previous, action: .boxing(left: 0, right: 0)) != rules.revisionKey(root, action: .boxing(left: 0, right: 0)) {
            showRoundDialog = false
        }
        viewModel.apply(match)
    }

    private var boxingContent: some View {
        ZStack {
            boxingBoard

            if showGameOverDialog, room == nil {
                GameOverDialog(
                    winnerName: viewModel.getWinnerName(),
                    gameType: .boxing,
                    leftName: viewModel.leftTeam.name,
                    rightName: viewModel.rightTeam.name,
                    leftScore: viewModel.leftTeam.score,
                    rightScore: viewModel.rightTeam.score,
                    endedEarly: viewModel.earlyFinishRequested,
                    shareRecordId: recordID,
                    onNewGame: {
                        startNewMatch()
                    },
                    onRecords: {
                        viewModel.saveGameRecordInRealTime(
                            recordID: recordID,
                            isGameFinished: viewModel.gameFinished
                        )
                        showFinishedRecordDetail = true
                    },
                    onShare: {
                        ScoreboardShareSupport.present(
                            text: "\(viewModel.leftTeam.name) \(viewModel.leftTeam.score) - \(viewModel.rightTeam.score) \(viewModel.rightTeam.name)"
                        )
                    },
                    onExit: {
                        viewModel.saveGameRecordInRealTime(
                            recordID: recordID,
                            isGameFinished: viewModel.gameFinished
                        )
                        performScoreboardExit(
                            onNavigationBack: onNavigationBack,
                            dismiss: dismiss
                        )
                    }
                )
            }

            if showRoundDialog {
                BoxingRoundDialog(
                    leftTeamName: boxingName(onScreen: .left),
                    rightTeamName: boxingName(onScreen: .right),
                    leftScore: $roundLeftPoints,
                    rightScore: $roundRightPoints,
                    onConfirm: {
                        VibrationManager.shared.vibrateMedium()
                        if let room {
                            room.submitSpecialty(.boxing(left: roundLeftPoints, right: roundRightPoints), from: roundFrame)
                        } else if viewModel.sidesSwapped {
                            viewModel.addRoundScore(leftPoints: roundRightPoints, rightPoints: roundLeftPoints)
                        } else {
                            viewModel.addRoundScore(leftPoints: roundLeftPoints, rightPoints: roundRightPoints)
                        }
                        showRoundDialog = false
                    },
                    onCancel: {
                        showRoundDialog = false
                    }
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .boxing),
            hasProgress: viewModel.hasMatchProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
        .animation(.easeInOut(duration: 0.2), value: showRoundDialog)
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
        .navigationTitle(NSLocalizedString("game_boxing", comment: "Boxing"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(.landscape)
        .registerParticipantSetupOnAppear(recordID: recordID, selections: initialParticipantSelections)
        .onAppear {
            viewModel.controller = controller
            if let room { viewModel.roomAction = { room.submitSpecialty($0) } }
            guard room == nil else { return }
            if let setup = initialSetup {
                if !setup.team1Name.isEmpty { viewModel.leftTeam.name = setup.team1Name }
                if !setup.team2Name.isEmpty { viewModel.rightTeam.name = setup.team2Name }
                viewModel.setMaxRounds(setup.maxRounds ?? 3)
                onSetupConsumed?()
            }
            restoreResumeIfNeeded()
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            scoreboardSize = size
        }
        .onChange(of: viewModel.gameFinished) { _, finished in
            if finished, room == nil {
                showGameOverDialog = true
                viewModel.saveGameRecordInRealTime(recordID: recordID, isGameFinished: true)
            }
        }
        .onChange(of: viewModel.persistenceRevision) { _, _ in
            guard room == nil else { return }
            viewModel.saveGameRecordInRealTime(
                recordID: recordID,
                isGameFinished: viewModel.gameFinished
            )
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, room == nil, !suppressExitSnapshot {
                viewModel.saveGameRecordInRealTime(
                    recordID: recordID,
                    isGameFinished: viewModel.gameFinished
                )
            }
        }
        .onDisappear {
            guard room == nil else { return }
            if !suppressExitSnapshot {
                viewModel.saveGameRecordInRealTime(
                    recordID: recordID,
                    isGameFinished: viewModel.gameFinished
                )
            }
        }

    }

    private var roundControlsOverlay: some View {
        Group {
            if !showRoundDialog && !showGameOverDialog {
                VStack(spacing: 0) {
                    roundTitle
                        .padding(.top, ScoreboardConstants.buttonPadding + 4)
                    Spacer()
                    centerAddRoundButton
                        .padding(.bottom, ScoreboardConstants.buttonPadding)
                }
            }
        }
    }

    private var roundTitle: some View {
        let text = String(
            format: NSLocalizedString("boxing_round_progress", value: "%d / %d", comment: "Round N of max"),
            viewModel.currentRound,
            viewModel.maxRounds
        )
        let typography = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .standard,
                containerSize: CGSize(
                    width: max(120, scoreboardSize.width * 0.32),
                    height: max(1, scoreboardSize.height)
                ),
                nameText: "",
                scoreText: "",
                secondaryText: text,
                preference: typographySession.effectivePreference,
                horizontalPadding: 16,
                secondaryBaseScale: 0.32,
                isLargeScreen: Theme.usesPadLayout
            )
        )
        return Text(text)
            .font(typographySession.effectivePreference.font.swiftUIFont(
                size: typography.secondaryFontSize,
                weight: .bold
            ))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.2))
            .cornerRadius(12)
    }

    private var centerAddRoundButton: some View {
        Button(action: { openRoundDialog() }) {
            Image(systemName: "plus")
                .font(.system(size: 32, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 64, height: 64)
                .background(Color.black.opacity(0.2))
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NSLocalizedString("boxing_end_round", value: "结束回合", comment: ""))
        .accessibilityIdentifier("boxing_add_round")
        .disabled(viewModel.gameFinished)
        .opacity(viewModel.gameFinished ? 0.45 : 1)
    }

    private func openRoundDialog(vibrate: Bool = true) {
        guard !viewModel.gameFinished, room?.readOnly != true else { return }
        roundFrame = room?.projected
        roundLeftPoints = 10
        roundRightPoints = 10
        showRoundDialog = true
        if vibrate { controller.performVibration(type: .light) }
    }

    private func boxingName(onScreen side: MatchSide) -> String {
        let logicalSide = TeamScreenLayout(sidesSwapped: viewModel.sidesSwapped).engineSide(onScreen: side)
        return logicalSide == .left ? viewModel.leftTeam.name : viewModel.rightTeam.name
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        room != nil
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            if matchEndLinkedLocked {
                viewModel.clearEarlyFinishRequest()
            } else {
                viewModel.requestEarlyFinish()
            }
            viewModel.endGame()
        case .pause:
            pauseMatchAndExit()
        case .discard:
            discardMatchAndExit()
        case .saveCompleted:
            break
        }
    }

    /// 保存进度并退出：先落盘草稿并隐藏首页入口，再退出页面。
    private func pauseMatchAndExit() {
        guard room == nil,
              let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        viewModel.clearEarlyFinishRequest()
        viewModel.saveGameRecordInRealTime(recordID: recordID, isGameFinished: false)
        Task { @MainActor in
            do {
                try await MatchEndSession.pause(sessionID: sessionID)
                suppressExitSnapshot = true
                performScoreboardExit(
                    onNavigationBack: onNavigationBack,
                    dismiss: dismiss
                )
            } catch {
                // 未切换页面，留在本场继续操作。
            }
        }
    }

    /// 结束并丢弃：阻止退出时写回快照并清除草稿，不生成正式记录。
    private func discardMatchAndExit() {
        guard room == nil,
              let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        suppressExitSnapshot = true
        Task { @MainActor in
            do {
                try await MatchEndSession.discard(sessionID: sessionID)
            } catch {
                suppressExitSnapshot = false
                return
            }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }

    private func startNewMatch() {
        let previousIdentityRecord = recordID
        viewModel.saveGameRecordInRealTime(recordID: recordID, isGameFinished: true)
        controller.beginNewMatch()
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.boxing.canonicalScoreboardIdentifier)
        ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: recordID)
        viewModel.startNewMatch()
        roundLeftPoints = 10
        roundRightPoints = 10
        showRoundDialog = false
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
        recordID = record.id

        if let data = record.stateSnapshot,
           let resumeState = try? JSONDecoder().decode(BoxingResumeState.self, from: data) {
            controller.gameActions = resumeState.intentTimeline
            viewModel.restoreSession(resumeState)
            return
        }

        viewModel.restoreLegacyMatch(
            leftName: record.team1Name,
            rightName: record.team2Name,
            leftScore: record.team1FinalScore,
            rightScore: record.team2FinalScore,
            leftSets: (record.extraData?["leftSets"]?.value as? Int) ?? record.team1SetScore ?? 0,
            rightSets: (record.extraData?["rightSets"]?.value as? Int) ?? record.team2SetScore ?? 0,
            currentRound: (record.extraData?["currentRound"]?.value as? Int) ?? 1,
            maxRounds: (record.extraData?["maxRounds"]?.value as? Int) ?? 3
        )
    }
}

private struct BoxingRoundDialog: View {
    let leftTeamName: String
    let rightTeamName: String
    @Binding var leftScore: Int
    @Binding var rightScore: Int
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private let scoreTopRow = [10, 9, 8]
    private let scoreBottomRow = [7, 6]

    var body: some View {
        GeometryReader { proxy in
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: 480,
                padPreferredWidth: 560
            )
            let scoreButtonSize = ScoreboardLayoutMetrics.fittedGridItemSize(
                containerWidth: dialogWidth / 2,
                columns: 3,
                spacing: 6,
                horizontalPadding: 4,
                preferredSize: 56,
                minimumSize: ScoreboardConstants.minimumTouchTarget
            )

            ZStack {
            Theme.scoreboardDialogScrim
                .ignoresSafeArea()
                .onTapGesture { onCancel() }

            VStack(spacing: 0) {
                ZStack {
                    Text(NSLocalizedString("boxing_end_round", value: "回合结束", comment: ""))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 12)
                .frame(height: 48)

                HStack(spacing: 0) {
                    teamScoreSelector(
                        name: leftTeamName.isEmpty ? NSLocalizedString("scoreboard_team_red", value: "红方", comment: "Red") : leftTeamName,
                        selected: $leftScore,
                        buttonSize: scoreButtonSize
                    )
                    .frame(maxWidth: .infinity)

                    teamScoreSelector(
                        name: rightTeamName.isEmpty ? NSLocalizedString("scoreboard_team_blue", value: "蓝方", comment: "Blue") : rightTeamName,
                        selected: $rightScore,
                        buttonSize: scoreButtonSize
                    )
                    .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity)

                HStack(spacing: 12) {
                    actionButton(
                        title: NSLocalizedString("cancel", comment: "Cancel"),
                        background: Color.white.opacity(0.1),
                        action: onCancel
                    )
                    actionButton(
                        title: NSLocalizedString("confirm", comment: "Confirm"),
                        background: Color(hex: "00C853"),
                        action: onConfirm
                    )
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .frame(width: dialogWidth, height: 320)
            .background(Theme.scoreboardDialogSurface)
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
            )
            .cornerRadius(20)
            .shadow(color: Color.black.opacity(0.35), radius: 32, x: 0, y: 12)
            .onTapGesture { }
        }
        }
    }

    @ViewBuilder
    private func teamScoreSelector(name: String, selected: Binding<Int>, buttonSize: CGFloat) -> some View {
        VStack(spacing: 8) {
            Text(name)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(scoreTopRow, id: \.self) { value in
                        scoreButton(value: value, selected: selected, size: buttonSize)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(scoreBottomRow, id: \.self) { value in
                        scoreButton(value: value, selected: selected, size: buttonSize)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func scoreButton(value: Int, selected: Binding<Int>, size: CGFloat) -> some View {
        Button {
            VibrationManager.shared.vibrateLight()
            selected.wrappedValue = value
        } label: {
            Text("\(value)")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .frame(width: size, height: size)
                .background(selected.wrappedValue == value ? Color(hex: "00C853") : Color.white.opacity(0.1))
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func actionButton(title: String, background: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(background)
                .clipShape(Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack {
        BoxingScoreboardView()
    }
}
