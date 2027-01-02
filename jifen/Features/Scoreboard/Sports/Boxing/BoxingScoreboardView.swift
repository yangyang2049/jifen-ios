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
    @State private var deciding = false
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
        return ScoreboardTemplate(
        config: TemplateConfig(
            gameType: .boxing,
            controller: controller,
            viewModel: viewModel,
            nameType: ScoreboardCommonNamePolicy.nameType(for: .boxing),
            scoreTextProvider: { _, team in "\(team.score)" },
            contentOverlayProvider: { controlsBlocked, _ in
                AnyView(roundControlsOverlay(controlsBlocked: controlsBlocked))
            },
            showEndGame: true,
            showsUndo: room == nil,
            showsExchangeSides: room == nil,
            onEndGame: { showMatchEndDialog = true },
            scoringEnabledProvider: { room?.readOnly != true },
            syncSportStateProvider: {
                var sport: [String: ScoreboardDisplayValue] = [
                    "boxingCurrentRound": .integer(viewModel.currentRound),
                    "boxingMaxRounds": .integer(viewModel.maxRounds),
                    "resultScoreLevel": .string("score")
                ]
                if let outcome = viewModel.outcome {
                    // Compact display teams use the current screen order.
                    let screenLeft = (outcome.winner == .left) != viewModel.sidesSwapped
                    sport["boxingOutcomeWinner"] = .string(screenLeft ? "team_0" : "team_1")
                    sport["boxingOutcomeMethod"] = .string(outcome.method.rawValue)
                    sport["boxingOutcomeRound"] = .integer(outcome.round)
                }
                return sport
            },
                onScorePanelTap: { _ in openRoundDialog(vibrate: false) }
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
                    winnerIndices: viewModel.outcome.map { Set([$0.winner == .left ? 0 : 1]) },
                    resultNote: viewModel.decisionNote,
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
                    deciding: deciding,
                    onDecision: room == nil ? { side, method in
                        viewModel.stop(winnerOnScreen: side, method: method)
                        showRoundDialog = false
                    } : nil,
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
        .scoreboardRecordDetailCover(isPresented: $showFinishedRecordDetail, recordID: recordID)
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

    private func roundControlsOverlay(controlsBlocked: Bool) -> some View {
        Group {
            if !showRoundDialog && !showGameOverDialog && !showMatchEndDialog {
                VStack(spacing: 0) {
                    roundTitle
                        .padding(.top, ScoreboardConstants.buttonPadding + Theme.xs)
                    Spacer()
                    if !controlsBlocked && room == nil && !viewModel.gameFinished {
                        Button { openRoundDialog(decision: true) } label: {
                            Text(verbatim: "KO / TKO")
                                .font(.system(size: Theme.fontBody1, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, Theme.xl)
                                .frame(height: BoxingPanel.actionHeight)
                                .background(Theme.Chrome.control, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("boxing_ko_entry")
                        .padding(.bottom, ScoreboardConstants.buttonPadding)
                    }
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
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, Theme.Inset.small)
            .background(Color.black.opacity(0.2))
            .cornerRadius(12)
    }

    private func openRoundDialog(vibrate: Bool = true, decision: Bool = false) {
        guard !viewModel.gameFinished, room?.readOnly != true else { return }
        deciding = decision && room == nil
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

        let legacyOutcome = BoxingResumeState.legacyOutcome(
            metadata: record.extraData?["boxingOutcome"]?.value as? [String: Any],
            actions: record.actions
        )
        viewModel.restoreLegacyMatch(
            leftName: record.team1Name,
            rightName: record.team2Name,
            leftScore: record.team1FinalScore,
            rightScore: record.team2FinalScore,
            leftSets: (record.extraData?["leftSets"]?.value as? Int) ?? record.team1SetScore ?? 0,
            rightSets: (record.extraData?["rightSets"]?.value as? Int) ?? record.team2SetScore ?? 0,
            currentRound: legacyOutcome?.round ?? (record.extraData?["currentRound"]?.value as? Int) ?? 1,
            maxRounds: max((record.extraData?["maxRounds"]?.value as? Int) ?? 3, legacyOutcome?.round ?? 1),
            sidesSwapped: (record.extraData?["sidesSwapped"]?.value as? Bool) ?? false,
            finished: legacyOutcome != nil,
            outcome: legacyOutcome
        )
    }
}

private enum BoxingPanel {
    static let actionHeight: CGFloat = 48
    static let choiceHeight: CGFloat = 44
    static let labelWidth: CGFloat = 76
    static let scoreGap: CGFloat = 6
    static let width: CGFloat = 480
    static let height: CGFloat = 264
}

struct BoxingRoundDialog: View {
    let leftTeamName: String
    let rightTeamName: String
    @Binding var leftScore: Int
    @Binding var rightScore: Int
    var deciding = false
    var onDecision: ((MatchSide, BoxingMethod) -> Void)?
    @State private var winner: MatchSide?
    @State private var method: BoxingMethod?
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private let scoreTopRow = [10, 9, 8]
    private let scoreBottomRow = [7, 6]

    var body: some View {
        GeometryReader { proxy in
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: BoxingPanel.width,
                padPreferredWidth: BoxingPanel.width
            )
            let scoreButtonSize = (dialogWidth / 2 - Theme.padding) * 0.30

            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { onCancel() }

                VStack(spacing: 0) {
                    ZStack(alignment: .trailing) {
                        Text(deciding ? "KO / TKO" : NSLocalizedString("boxing_select_score_title", value: "选择回合得分", comment: ""))
                            .font(.system(size: Theme.fontH5, weight: .medium)).foregroundColor(.white)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, Theme.Inset.widePanel).frame(maxWidth: .infinity)
                        Button(action: onCancel) {
                            Image(systemName: "xmark").foregroundColor(.white)
                                .frame(width: 36, height: 36).background(.white.opacity(0.1), in: Circle())
                        }.buttonStyle(.plain).accessibilityLabel(Text(NSLocalizedString("close", comment: "")))
                    }.padding(.horizontal, Theme.spacing).frame(height: BoxingPanel.actionHeight)

                    ViewThatFits(in: .vertical) {
                        controls(size: scoreButtonSize)
                        ScrollView { controls(size: scoreButtonSize) }
                    }

                    HStack(spacing: Theme.spacing) {
                        actionButton(title: NSLocalizedString("cancel", comment: ""), background: .white.opacity(0.1), action: onCancel)
                        let decisionIncomplete = deciding && (winner == nil || method == nil)
                        actionButton(title: NSLocalizedString(deciding ? "finish_game" : "confirm", comment: ""),
                                     background: Theme.primary) {
                            if deciding {
                                if let winner, let method { onDecision?(winner, method) }
                            } else { onConfirm() }
                        }
                        .disabled(decisionIncomplete)
                        .opacity(decisionIncomplete ? 0.4 : 1)
                        .accessibilityIdentifier("boxing_confirm")
                    }.padding(.horizontal, Theme.Inset.large).padding(.bottom, Theme.padding)
                }
                .frame(width: dialogWidth)
                .frame(maxHeight: min(BoxingPanel.height, max(1, proxy.size.height - Theme.spacing * 2)), alignment: .center)
                .background(Theme.scoreboardDialogSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.dialogCornerRadius)
                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                )
                .cornerRadius(Theme.dialogCornerRadius)
                .shadow(color: Theme.Chrome.shadow, radius: 32, x: 0, y: 12)
                .onTapGesture { }
            }
        }
    }

    @ViewBuilder
    private func controls(size: CGFloat) -> some View {
        if deciding {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                HStack(spacing: Theme.spacing) {
                    Text(NSLocalizedString("boxing_ko_winner_label", comment: ""))
                        .frame(width: BoxingPanel.labelWidth, alignment: .leading)
                    choice(leftTeamName, winner == .left) { winner = .left }
                    choice(rightTeamName, winner == .right) { winner = .right }
                }
                HStack(spacing: Theme.spacing) {
                    Text(NSLocalizedString("boxing_ko_method_label", comment: ""))
                        .frame(width: BoxingPanel.labelWidth, alignment: .leading)
                    choice("KO", method == .ko) { method = .ko }
                    choice("TKO", method == .tko) { method = .tko }
                }
                Text(NSLocalizedString("boxing_ko_method_hint", comment: ""))
                    .font(.system(size: Theme.fontCaption)).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: Theme.fontBody2)).foregroundStyle(.white.opacity(0.7))
            .padding(.horizontal, Theme.Inset.large).padding(.top, Theme.sm).padding(.bottom, Theme.padding)
        } else {
            HStack(spacing: 0) {
                teamScoreSelector(name: leftTeamName, selected: $leftScore, buttonSize: size).frame(maxWidth: .infinity)
                teamScoreSelector(name: rightTeamName, selected: $rightScore, buttonSize: size).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Theme.spacing).padding(.top, Theme.xs).padding(.bottom, Theme.padding)
        }
    }

    private func choice(_ text: String, _ selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: Theme.fontBody1, weight: .bold)).foregroundColor(.white)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, Theme.Inset.control)
                .frame(maxWidth: .infinity).frame(height: BoxingPanel.choiceHeight)
                .background(selected ? Theme.primary : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func teamScoreSelector(name: String, selected: Binding<Int>, buttonSize: CGFloat) -> some View {
        VStack(spacing: Theme.sm) {
            Text(name)
                .font(.system(size: Theme.fontBody2, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            VStack(spacing: BoxingPanel.scoreGap) {
                HStack(spacing: BoxingPanel.scoreGap) {
                    ForEach(scoreTopRow, id: \.self) { value in
                        scoreButton(value: value, selected: selected, size: buttonSize)
                    }
                }
                HStack(spacing: BoxingPanel.scoreGap) {
                    ForEach(scoreBottomRow, id: \.self) { value in
                        scoreButton(value: value, selected: selected, size: buttonSize)
                    }
                }
            }
        }
        .padding(.horizontal, Theme.xs)
    }

    private func scoreButton(value: Int, selected: Binding<Int>, size: CGFloat) -> some View {
        Button {
            VibrationManager.shared.vibrateLight()
            selected.wrappedValue = value
        } label: {
            Text("\(value)")
                .font(.system(size: Theme.fontH4, weight: .bold))
                .foregroundColor(.white)
                .frame(width: size, height: BoxingPanel.actionHeight)
                .background(selected.wrappedValue == value ? Theme.primary : Color.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func actionButton(title: String, background: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: Theme.fontBody1, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: BoxingPanel.actionHeight)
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
