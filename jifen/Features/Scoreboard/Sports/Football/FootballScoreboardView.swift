//
//  FootballScoreboardView.swift
//  jifen
//
//  Football scoreboard view
//

import LinkCore
import LinkSync
import RecordCore
import ScoreCore
import SwiftUI
import UIKit
import Combine

struct FootballScoreboardView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PhoneWatchLinkService.self) private var watchLinkService
    @Environment(\.scoreboardEntryHintPending) private var entryHintPending
    @ScaledMetric(relativeTo: .body) private var stoppageButtonFontSize: CGFloat = 17
    var onNavigationBack: (() -> Void)? = nil
    var collaborative: CoScoringS1Bridge? = nil
    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var isFiveAside = false
    @State private var controller: BaseScoreboardController
    @State private var showFootballReport = false
    @State private var viewModel: FootballViewModel
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var showGameOverDialog: Bool = false
    @State private var showFinishedRecordDetail = false
    @State private var recordID: String
    @State private var appliedMatchGeneration: UInt64?
    @State private var appliedMatchRevision: UInt64?
    @State private var registersParticipantOwner: Bool
    @State private var showPostRegulationDialog = false
    @State private var halfToConfirm: Int?
    @State private var showStoppageSettings = false
    @State private var lastOutcomeSignature: String? = nil
    /// 首次组合时对齐到当前计数，之后只对新鲜的新事件震动一次。
    @State private var clockHapticLatch: FootballClockHapticLatch?
    @AppStorage("football_auto_buzzer_enabled") private var footballAutoBuzzer = false
    @AppStorage("futsal_auto_buzzer_enabled") private var futsalAutoBuzzer = true
    @State private var didApplyInitialSetup = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var watchSessionId: UUID?
    @State private var detachedLinkedFinishedRecordID: String?
    /// 最后一次收到的联动权威动作历史（会话清空后仍用于转独立重建时间线）。
    @State private var lastLinkedDetailedActions: [DetailedScoreAction] = []
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    init(
        onNavigationBack: (() -> Void)? = nil,
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        isFiveAside: Bool = false,
        collaborative: CoScoringS1Bridge? = nil
    ) {
        self.collaborative = collaborative
        self.onNavigationBack = onNavigationBack
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.isFiveAside = isFiveAside
        let controller = BaseScoreboardController.football(
            gameType: isFiveAside ? .football5v5 : .football
        )
        _controller = State(initialValue: controller)
        _viewModel = State(initialValue: FootballViewModel(
            controller: controller,
            gameType: isFiveAside ? .football5v5 : .football,
            halfLengthSeconds: initialSetup?.footballHalfLengthSeconds ?? (isFiveAside ? 20 * 60 : 45 * 60)
        ))
        _recordID = State(initialValue: ScoreboardRecordIdentity.initial(
            prefix: (isFiveAside ? GameType.football5v5 : GameType.football).canonicalScoreboardIdentifier,
            resuming: initialResumeSessionId
        ))
        _registersParticipantOwner = State(initialValue: initialResumeSessionId == nil)
        _watchSessionId = State(initialValue: initialSetup?.linkedWatchSessionId)
    }

    @State private var viewportWidth: CGFloat = 720
    private var veryCompactBoard: Bool { viewportWidth < 460 }
    private var compactBoard: Bool { viewportWidth < 720 }
    private var wideBoard: Bool { viewportWidth >= 1024 }

    var body: some View {
        boardWithLink
        .allowsHitTesting(viewModel.pendingEntry == nil)
        .accessibilityHidden(viewModel.pendingEntry != nil)
        .overlay {
            if let entry = viewModel.pendingEntry {
                FootballEventEditor(entry: entry, names: footballNames,
                    scores: [viewModel.leftTeam.score, viewModel.rightTeam.score],
                    report: viewModel.reportForEntry(entry), five: isFiveAside, first: viewModel.sidesSwapped ? 1 : 0,
                    join: { viewModel.joinFootballPlayer($0, player: $1) }, close: { viewModel.pendingEntry = nil },
                    save: { viewModel.submit(entry, event: $0, left: $1) }).id(entry.id)
            }
        }
        .sheet(isPresented: $showFootballReport) {
            FootballReportSheet(names: footballNames, scores: [viewModel.leftTeam.score, viewModel.rightTeam.score],
                report: viewModel.footballReport,
                                five: isFiveAside, half: viewModel.clockPeriodLengthSeconds)
        }
        .onChange(of: viewModel.persistenceRevision) { _, _ in
            guard collaborative == nil, watchSessionId == nil, !viewModel.gameFinished, !suppressExitSnapshot else { return }
            viewModel.saveGameRecordInRealTime(recordID: recordID)
            // Editing the scorer or the assist changes the event history without changing either score.
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewportWidth = $0 }
        .scoreboardRoomInvitation(
            enabled: collaborative == nil && watchSessionId == nil && !viewModel.gameFinished,
            capture: {
                let clock = viewModel.roomInvitationClock(at: CoScoringBoardInvitation.milliseconds(Date()))
                return .line(game: isFiveAside ? .football5v5 : .football, state: viewModel.sessionState,
                             controller: controller, recordID: recordID,
                             footballClock: FootballRoomClock.invitation(clock), stoppage: clock.stoppageHistory)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private var autoBuzzer: Bool {
        get { isFiveAside ? futsalAutoBuzzer : footballAutoBuzzer }
        nonmutating set {
            if isFiveAside { futsalAutoBuzzer = newValue } else { footballAutoBuzzer = newValue }
        }
    }

    private var boardContent: some View {
        ZStack {
        ScoreboardTemplate(
            config: TemplateConfig(
                gameType: isFiveAside ? .football5v5 : .football,
                controller: controller,
                viewModel: viewModel,
                scoreFontSize: 120,
                nameType: ScoreboardCommonNamePolicy.nameType(for: .football),
                contentOverlayProvider: { _, _ in
                    AnyView(footballClockOverlay.scoreboardEntryControls(opening: entryHintPending, reservesSpace: true))
                },
                showSettleMatch: true,
                onEndGame: { showMatchEndDialog = true },
                extraMenuItemsProvider: {
                    // 对齐安卓 S1DualSideScoreRouteScreen 的足球菜单项。
                    var items: [ScoreboardMenuItem] = []
                    if collaborative == nil && watchSessionId == nil {
                        items.append(ScoreboardMenuItem(title: NSLocalizedString("fb_report", comment: ""),
                            action: "fb_report", group: .match, icon: "chart.bar"))
                    }
                    if canControlClock {
                        items.append(ScoreboardMenuItem(
                            title: NSLocalizedString("basketball_auto_buzzer", value: "自动蜂鸣", comment: ""),
                            action: "footballAutoBuzzer", group: .tools,
                            icon: autoBuzzer ? "bell.fill" : "bell.slash",
                            activeColor: autoBuzzer ? Theme.primary : nil
                        ))
                        if viewModel.allowsStoppageTime {
                            items.append(ScoreboardMenuItem(
                                title: NSLocalizedString("football_injury_title", value: "伤停补时", comment: ""),
                                action: "footballInjury", group: .match,
                                icon: "clock.badge.plus", placeAtEnd: true
                            ))
                        }
                        if firstHalfEnded {
                            items.append(ScoreboardMenuItem(
                                title: NSLocalizedString("football_switch_half", value: "进入下半场", comment: ""),
                                action: "footballSwitchHalf",
                                group: .tools,
                                icon: "forward.end"
                            ))
                        }
                        if regulationEndedTied {
                            items.append(ScoreboardMenuItem(
                                title: NSLocalizedString("football_post_regulation_action", value: "赛后处理", comment: ""),
                                action: "footballPostRegulation",
                                group: .match,
                                customText: "ET",
                                sortOrder: 10,
                                placeAtEnd: true
                            ))
                        }
                    }
                    items.append(contentsOf: WatchLinkMenuSupport.extraItems(
                        entryEnabled: AppFeatureFlags.watchLinkEntryEnabled,
                        sessionId: watchSessionId
                    ))
                    return items
                },
                onMenuAction: { action in
                    switch action {
                    case "fb_report": showFootballReport = true
                    case "footballAutoBuzzer":
                        guard !scoringLocked else { return }
                        autoBuzzer.toggle()
                    case "footballInjury":
                        guard canControlClock else { return }
                        showStoppageSettings = true
                    case "footballSwitchHalf":
                        requestHalfSwitch(1)
                    case "footballPostRegulation":
                        guard canControlClock else { return }
                        showPostRegulationDialog = true
                    case "resync":
                        watchLinkService.requestScoreResync()
                    case "endLink":
                        if let id = watchSessionId {
                            let update = watchLinkService.latestRemoteSnapshot.flatMap { $0.sessionId == id ? $0 : nil }
                            if let update { applyLinkedUpdate(update) }
                            detachedLinkedFinishedRecordID = viewModel.gameFinished ? watchLinkService.finishedRecordId : nil
                            watchLinkService.leaveSession(id)
                            watchSessionId = nil
                            viewModel.continueStandaloneFromLink(actions: update?.detailedActions ?? lastLinkedDetailedActions)
                        }
                    default:
                        break
                    }
                },
                scoringEnabledProvider: { !scoringLocked },
                externalStateEnricher: { compact in
                    let report = viewModel.footballReport
                    var value = ScoreboardDisplayState.enriched(
                        compact: compact,
                        layoutKind: .twoSide,
                        sportState: [
                            "clockStage": .integer(viewModel.clockStage),
                            "clockStageTitle": .string(clockStageTitle),
                            "footballTeam0Goals": .stringRows(recentGoals(0, report).map { goalParts($0, editing: false) }),
                            "footballTeam1Goals": .stringRows(recentGoals(1, report).map { goalParts($0, editing: false) })
                        ],
                        clock: ScoreboardDisplayClock(
                            elapsedMilliseconds: viewModel.clockDisplayElapsedMilliseconds,
                            isRunning: viewModel.clockIsRunning,
                            anchorWallClockMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000),
                            label: clockStageTitle,
                            footballHalf: viewModel.clockStage,
                            footballHalfLengthMs: Int64(viewModel.clockPeriodLengthSeconds) * 1_000,
                            footballInjuryTargetMs: Int64(viewModel.clockStoppageSeconds) * 1_000,
                            injuryTimeText: footballInjuryTimeText
                        )
                    )
                    let multipliers = value.appearance.fontSizeMultipliers
                    value.appearance = .init(snapshot: .current(
                        styleID: ScoreboardStyleID(gameType: isFiveAside ? .football5v5 : .football)
                    ))
                    value.appearance.fontSizeMultipliers = multipliers
                    return value
                }
            ),
            showsReset: watchSessionId == nil,
            matchOverlay: watchSessionId == nil && collaborative == nil && !viewModel.gameFinished
                ? AnyView(footballActionOverlay.allowsHitTesting(!showGameOverDialog)) : nil,
            kickoffOverlay: showKickoffCard
                ? AnyView(footballKickoffCard.scoreboardEntryControls(opening: entryHintPending)) : nil,
            onBack: {
                if let id = watchSessionId {
                    watchLinkService.leaveSessionIfMatchFinished(id)
                }
                if let onNavigationBack = onNavigationBack {
                    onNavigationBack()
                } else {
                    dismiss()
                }
            }
            )

            if showGameOverDialog {
                GameOverDialog(
                    winnerName: viewModel.getWinnerName(),
                    gameType: isFiveAside ? .football5v5 : .football,
                    leftName: viewModel.leftTeam.name,
                    rightName: viewModel.rightTeam.name,
                    leftScore: viewModel.leftTeam.score,
                    rightScore: viewModel.rightTeam.score,
                    newGameLabel: scoringLocked
                        ? NSLocalizedString("game_over_new_game_on_watch", value: "再来一场\n（请在手表端操作）", comment: "")
                        : nil,
                    newGameDisabled: scoringLocked,
                    endedEarly: viewModel.earlyFinishRequested,
                    shareRecordId: recordID,
                    onNewGame: {
                        guard !scoringLocked else { return }
                        startNewMatch()
                    },
                    onRecords: {
                        if watchSessionId == nil {
                            viewModel.saveGameRecordInRealTime(
                                recordID: recordID,
                                isGameFinished: viewModel.gameFinished
                            )
                        }
                        showFinishedRecordDetail = true
                    },
                    onShare: {
                        ScoreboardShareSupport.present(
                            text: "\(viewModel.leftTeam.name) \(viewModel.leftTeam.score) - \(viewModel.rightTeam.score) \(viewModel.rightTeam.name)"
                        )
                    },
                    onExit: {
                        if let id = watchSessionId {
                            watchLinkService.leaveSessionIfMatchFinished(id)
                        }
                        if watchSessionId == nil {
                            viewModel.saveGameRecordInRealTime(
                                recordID: recordID,
                                isGameFinished: viewModel.gameFinished
                            )
                        }
                        performScoreboardExit(
                            onNavigationBack: onNavigationBack,
                            dismiss: dismiss
                        )
                    }
                )
            }

            if showPostRegulationDialog {
                postRegulationDialog
            }

            if showStoppageSettings {
                stoppageSettingsPanel
            }

            if let stage = halfToConfirm, canSwitchHalf(stage) {
                switchHalfConfirmDialog(stage: stage)
            }

            if let toastMessage {
                VStack {
                    Spacer()
                    Text(toastMessage)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.padding)
                        .padding(.vertical, Theme.Inset.control)
                        .background(Color.black.opacity(0.8), in: Capsule())
                        .padding(.bottom, Theme.Inset.panel)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .animation(.easeInOut(duration: 0.2), value: showPostRegulationDialog)
        .animation(.easeInOut(duration: 0.2), value: halfToConfirm)
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: isFiveAside ? .football5v5 : .football),
            hasProgress: viewModel.hasMatchProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
        .scoreboardRecordDetailCover(
            isPresented: $showFinishedRecordDetail,
            recordID: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId)
                ?? detachedLinkedFinishedRecordID ?? recordID
        )
        .navigationTitle(isFiveAside ? GameType.football5v5.displayName : NSLocalizedString("game_football", comment: "Football"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(.landscape)
        .task(id: footballClockLoopActive) {
            // 仅在前台且比赛钟运行中按秒结算与同步；暂停、终场或退后台时不空转也不广播快照。
            guard footballClockLoopActive else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, footballClockLoopActive else { break }
                // 先处理时钟到期（并记录一次性触觉事件），再统一发布一次快照，确保广播的是到期后的最新状态。
                viewModel.tickClock()
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                refreshFootballOutcomePrompt()
            }
        }
        .onChange(of: viewModel.clockFeedback) { _, feedback in
            respondToClockFeedback(feedback)
        }
        .onChange(of: viewModel.clockRevision) { _, _ in
            if let stage = halfToConfirm, !canSwitchHalf(stage) { halfToConfirm = nil }
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
    }

    private var boardWithLifecycle: some View {
        boardContent
        .registerParticipantSetupOnAppear(recordID: recordID, selections: registersParticipantOwner ? [:] : nil)
        .onAppear {
            viewModel.controller = controller
            if clockHapticLatch == nil {
                clockHapticLatch = FootballClockHapticLatch(feedback: viewModel.clockFeedback)
            }
            if let setup = initialSetup, !didApplyInitialSetup {
                viewModel.leftTeam.name = setup.team1Name.isEmpty
                    ? NSLocalizedString("team_home", comment: "")
                    : setup.team1Name
                viewModel.rightTeam.name = setup.team2Name.isEmpty
                    ? NSLocalizedString("team_away", comment: "")
                    : setup.team2Name
                viewModel.resetClock(halfLengthSeconds: setup.footballHalfLengthSeconds)
                didApplyInitialSetup = true
                onSetupConsumed?()
            }
            if let collaborative {
                collaborative.attach(football: viewModel)
            } else if let watchSessionId {
                viewModel.submitLinkedIntent = { intent in
                    submitLinkedFootballIntent(intent, sessionId: watchSessionId)
                }
                if let update = watchLinkService.attachPage(sessionId: watchSessionId) {
                    applyLinkedUpdate(update)
                } else if let checkpoint = try? watchLinkService.prepareIntentMatch(),
                          checkpoint.handle.sessionId == watchSessionId,
                          case .football(let state) = checkpoint.state.current {
                    applyConfirmedLinkedState(state, generation: checkpoint.handle.matchGeneration, revision: checkpoint.committedRevision)
                }
            } else {
                restoreResumeIfNeeded()
            }
            refreshFootballOutcomePrompt()
        }
        .onChange(of: viewModel.gameFinished) { _, newValue in
            guard newValue else { return }
            showGameOverDialog = true
            if watchSessionId == nil {
                viewModel.saveGameRecordInRealTime(recordID: recordID, isGameFinished: true)
            }
        }
        .onChange(of: watchLinkService.latestRemoteSnapshot) { _, update in
            if let update { applyLinkedUpdate(update) }
        }
        .onChange(of: watchLinkService.activeSessionId, initial: true) { _, sessionId in
            // 手表主动结束联动后手机收到 .sessionLeft，service 已 clearSession：
            // latestRemoteSnapshot/mergedDetailedActions 此时已清空，必须使用本页
            // 留存的最后一份权威动作历史转独立模式，避免以空数组覆盖时间线。
            guard let watchSessionId, sessionId != watchSessionId else { return }
            let update = watchLinkService.latestRemoteSnapshot.flatMap { $0.sessionId == watchSessionId ? $0 : nil }
            if let update { applyLinkedUpdate(update) }
            // 仅在会话已整体清空（sessionId == nil）时才收养终局记录 ID，
            // 避免误读可能已经开局的下一场会话。
            detachedLinkedFinishedRecordID = sessionId == nil && viewModel.gameFinished
                ? watchLinkService.finishedRecordId : nil
            self.watchSessionId = nil
            viewModel.continueStandaloneFromLink(actions: update?.detailedActions ?? lastLinkedDetailedActions)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                if !viewModel.gameFinished {
                    viewModel.tickClock()
                    LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                    refreshFootballOutcomePrompt()
                }
            } else if watchSessionId == nil {
                viewModel.saveGameRecordInRealTime(recordID: recordID, isGameFinished: viewModel.gameFinished)
            }
        }
        .onDisappear {
            viewModel.submitLinkedIntent = nil
            if let watchSessionId {
                watchLinkService.detachPage(sessionId: watchSessionId)
            } else if !suppressExitSnapshot {
                viewModel.saveGameRecordInRealTime(recordID: recordID, isGameFinished: viewModel.gameFinished)
            }
        }
    }

    private var boardWithLink: some View {
        boardWithLifecycle
    }

    /// 足球进入补时（中等）/ 半场到点（强烈）各响一次。
    /// 计数只在实时走表时递增，旧事件（如回到前台后的补算）只推进闩锁、不补震。
    private func respondToClockFeedback(_ feedback: FootballClockFeedback) {
        var latch = clockHapticLatch ?? FootballClockHapticLatch(feedback: feedback)
        let decision = latch.consume(
            feedback,
            nowEpochMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000)
        )
        clockHapticLatch = latch
        guard decision.any else { return }
        if decision.injuryTimeEntry {
            VibrationManager.shared.vibrateMedium()
        }
        if decision.periodEnd {
            VibrationManager.shared.vibrateHeavy()
            if autoBuzzer && canControlClock { _ = SoundManager.shared.playSound("buzzer") }
        }
    }

    private func playSignal(_ whistle: Bool) {
        guard !viewModel.gameFinished, canControlClock else { return }
        if whistle && viewModel.clockIsRunning { viewModel.toggleClock() }
        _ = SoundManager.shared.playSound(whistle ? "whistle" : "buzzer")
        if whistle {
            VibrationManager.shared.vibrateLight()
        } else {
            VibrationManager.shared.vibrateHeavy()
        }
    }

    @discardableResult
    private func advancePeriod() -> Bool {
        guard canControlClock else { return false }
        let advanced = viewModel.advanceClockStage()
        if advanced {
            VibrationManager.shared.vibrateMedium()
            if !isFiveAside { _ = SoundManager.shared.playSound("whistle") }
        }
        return advanced
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            toastMessage = nil
        }
    }

    private var footballInjuryTimeText: String {
        let seconds = max(
            0,
            viewModel.clockElapsedSeconds - viewModel.clockPeriodLengthSeconds
        )
        return seconds > 0 ? String(format: "+%02d:%02d", seconds / 60, seconds % 60) : ""
    }

    private var canControlClock: Bool {
        !scoringLocked && (collaborative?.canControlFootballClock ?? true)
    }

    private var scoringLocked: Bool {
        watchSessionId != nil
            && !watchLinkService.canEditLinkedMatch
    }

    private func submitLinkedFootballIntent(_ input: LinkedScoreboardIntent, sessionId: UUID) -> Bool {
        guard sessionId == watchSessionId, !scoringLocked else { return false }
        do {
            let checkpoint = try watchLinkService.prepareIntentMatch()
            guard checkpoint.handle.sessionId == sessionId, case .football(let before) = checkpoint.state.current else { return false }
            let intent: LinkedScoreboardIntent
            switch input {
            case .undo:
                guard let target = checkpoint.state.latestFootballScoreUndoTargetId else { return false }
                intent = .undo(targetOpId: target)
            case .football(.setNames(let left, let right)):
                // A local name edit preserves the other team's latest confirmed name.
                switch viewModel.editState.editingSide {
                case .some(.left): intent = .football(.setNames(left: left, right: before.rightName))
                case .some(.right): intent = .football(.setNames(left: before.leftName, right: right))
                case .none: intent = input
                }
            default:
                intent = input
            }
            let result = try watchLinkService.submitLocalIntent(intent, sessionId: sessionId)
            if let update = watchLinkService.latestRemoteSnapshot { applyLinkedUpdate(update) }
            if result.outcome == .accepted {
                controller.performVibration(type: .light)
                return true
            }
        } catch {
            showLinkedScoreSubmissionFailure()
        }
        return false
    }

    private func applyLinkedUpdate(_ update: PhoneWatchLinkService.LinkedSnapshotUpdate) {
        guard update.sessionId == watchSessionId, let state = update.snapshot.footballState else { return }
        applyConfirmedLinkedState(
            state,
            generation: update.matchGeneration,
            revision: update.revision,
            detailedActions: update.detailedActions
        )
    }

    private func applyConfirmedLinkedState(
        _ state: FootballMatchState,
        generation: UInt64,
        revision: UInt64,
        detailedActions: [DetailedScoreAction]? = nil
    ) {
        var transitionedGeneration = false
        if let appliedMatchGeneration {
            guard generation >= appliedMatchGeneration else { return }
            if generation == appliedMatchGeneration, let appliedMatchRevision, revision <= appliedMatchRevision { return }
            if generation > appliedMatchGeneration {
                let previousRecordID = recordID
                controller.beginNewMatch()
                let gameType: GameType = isFiveAside ? .football5v5 : .football
                recordID = ScoreboardRecordIdentity.next(prefix: gameType.canonicalScoreboardIdentifier)
                ParticipantIdentityStore.shared.copySelections(from: previousRecordID, to: recordID)
                detachedLinkedFinishedRecordID = nil
                transitionedGeneration = true
            }
        }
        appliedMatchGeneration = generation
        appliedMatchRevision = revision
        // 通过 generation/revision 校验后再记录最后一份权威动作历史，
        // 避免过期快照或新局切换时的清零覆盖本次权威动作。
        if let detailedActions {
            lastLinkedDetailedActions = detailedActions
        } else if transitionedGeneration {
            lastLinkedDetailedActions = []
        }
        let stageChanged = viewModel.clockStage != state.timer.stage
        viewModel.applyLinkedState(state)
        showGameOverDialog = state.finished
        if stageChanged || state.finished {
            halfToConfirm = nil
            showMatchEndDialog = false
        }
        if state.finished {
            showPostRegulationDialog = false
            showStoppageSettings = false
        }
        refreshFootballOutcomePrompt()
    }

    private func showLinkedScoreSubmissionFailure() {
        showToast(NSLocalizedString("scoreboard_save_failed", value: "保存失败，请稍后重试", comment: "Scoreboard persistence failed"))
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        collaborative != nil || watchSessionId != nil || scoringLocked
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            guard canControlClock else { return }
            if matchEndLinkedLocked || completionHintVisible {
                viewModel.clearEarlyFinishRequest()
            } else {
                viewModel.requestEarlyFinish()
            }
            VibrationManager.shared.vibrateHeavy()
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
        guard watchSessionId == nil, let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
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
                showToast(UserFacingError.message(for: error))
            }
        }
    }

    /// 结束并丢弃：阻止退出时写回快照并清除草稿，不生成正式记录。
    private func discardMatchAndExit() {
        guard watchSessionId == nil, let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        suppressExitSnapshot = true
        Task { @MainActor in
            do {
                try await MatchEndSession.discard(sessionID: sessionID)
            } catch {
                suppressExitSnapshot = false
                showToast(UserFacingError.message(for: error))
                return
            }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }

    private func startNewMatch() {
        guard !scoringLocked else { return }
        viewModel.clearEarlyFinishRequest()
        if let watchSessionId {
            do {
                let current = try watchLinkService.prepareIntentMatch()
                try watchLinkService.startNextIntentMatch(sessionId: watchSessionId)
                guard let update = watchLinkService.latestRemoteSnapshot,
                      update.sessionId == watchSessionId,
                      update.matchGeneration > current.handle.matchGeneration else {
                    showLinkedScoreSubmissionFailure()
                    return
                }
                applyLinkedUpdate(update)
            } catch {
                showLinkedScoreSubmissionFailure()
            }
            return
        }
        viewModel.saveGameRecordInRealTime(recordID: recordID, isGameFinished: true)

        let freshState = viewModel.makeFreshMatchState()
        controller.beginNewMatch()
        recordID = ScoreboardRecordIdentity.next(prefix: (isFiveAside ? GameType.football5v5 : GameType.football).canonicalScoreboardIdentifier)
        try? ParticipantIdentityStore.shared.registerRecord(recordID)
        viewModel.restoreSession(state: freshState, history: [])
        viewModel.resetClock()
        detachedLinkedFinishedRecordID = nil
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
           let resumeState = try? JSONDecoder().decode(FootballResumeStateV2.self, from: data) {
            controller.gameActions = resumeState.lineScore.intentTimeline
            viewModel.restoreFootballSession(resumeState)
            return
        } else if let data = record.stateSnapshot,
                  let resumeState = try? JSONDecoder().decode(LineScoreResumeState.self, from: data) {
            controller.gameActions = resumeState.intentTimeline
            viewModel.restoreLegacyFootballSession(resumeState)
            return
        }

        viewModel.leftTeam.name = record.team1Name
        viewModel.rightTeam.name = record.team2Name
        viewModel.leftTeam.score = record.team1FinalScore
        viewModel.rightTeam.score = record.team2FinalScore
        viewModel.restoreLegacyFootballSession()
    }

    /// 对齐安卓 FootballClockPanel：上半场结束/加时上半场结束/常规时间平局时用持久决策卡片替换时钟胶囊，
    /// 其余情况显示时钟胶囊（整半场跑满时追加红色完成提示）。
    private var footballNames: [String] { [viewModel.leftTeam.name, viewModel.rightTeam.name] }

    private func recentGoals(_ side: Int, _ report: FootballReport) -> [DetailedScoreAction] {
        Array(report.events.lazy.reversed().filter {
            $0.team == (side == 0 ? .team1 : .team2) && $0.footballEvent?.kind.scores == true
        }.prefix(3))
    }

    private func goalParts(_ entry: DetailedScoreAction, editing: Bool) -> [String] {
        let minute = FootballGoalMinute.label(isFiveAside: isFiveAside, halfLengthSeconds: viewModel.clockPeriodLengthSeconds,
                                             period: entry.footballPeriod, elapsedSeconds: entry.footballElapsedSeconds)
        var parts = [minute ?? ""]
        let play = entry.footballEvent
        if let play, play.kind == .own { parts.append(play.kind.title) }
        if let p = play?.player { parts.append(p.label) }
        else if editing && play?.kind == .goal { parts.append(NSLocalizedString("fb_add", comment: "")) }
        let assist = play?.assist.map { NSLocalizedString("fb_assist", comment: "") + " " + $0.label }
        return [parts.filter { !$0.isEmpty }.joined(separator: "  "), assist ?? ""]
    }

    private func goalRows(_ side: Int, report: FootballReport, band: FootballGoalBand) -> some View {
        let recent = recentGoals(side, report).prefix(band.rows)
        return VStack(spacing: 0) {
            ForEach(Array(recent.enumerated()), id: \.offset) { offset, action in
                Button {
                    viewModel.openEntry(left: side == 0, kind: action.footballEvent?.kind ?? .goal, target: action)
                } label: {
                    Text(goalParts(action, editing: true).filter { !$0.isEmpty }.joined(separator: "  "))
                        .font(.system(size: band.line * 0.66, weight: .medium))
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.82)
                        .frame(maxWidth: band.width).frame(height: band.line).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("football_goal_\(side)_\(offset)")
            }
        }.frame(width: band.width, height: band.line * CGFloat(band.rows), alignment: .top)
    }

    @ViewBuilder
    private func penalty(_ side: Int, report: FootballReport) -> some View {
        let now = (viewModel.clockStage - 1) * viewModel.clockPeriodLengthSeconds * 1000 + Int(viewModel.clockDisplayElapsedMilliseconds)
        let remaining = report.until[side].filter { $0 > now }.map { end in
            let seconds = (end - now + 999) / 1000
            return String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
        if !remaining.isEmpty {
            Text(remaining.joined(separator: "\n")).font(.system(size: 14, weight: .bold).monospacedDigit())
                .multilineTextAlignment(.center).foregroundStyle(.white)
                .padding(.horizontal, Theme.Inset.row).padding(.vertical, Theme.xs).background(.black.opacity(0.42), in: Capsule())
                .accessibilityIdentifier("football_penalty_\(side)")
        }
    }

    private var footballActionOverlay: some View {
        let report = viewModel.footballReport
        let first = viewModel.sidesSwapped ? 1 : 0
        return GeometryReader { geo in
            let stacked = geo.size.width < geo.size.height
            let height = stacked ? geo.size.height / 2 : geo.size.height
            let width = stacked ? geo.size.width : geo.size.width / 2
            let band = FootballGoalBand(width: width, height: height, stacked: stacked)
            let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            ZStack(alignment: .bottom) {
                layout {
                    ForEach([first, 1-first], id: \.self) { side in
                        let left = side == first
                        ZStack(alignment: .top) {
                            goalRows(side, report: report, band: band)
                                .offset(x: left ? band.shift : -band.shift, y: band.top)
                            if isFiveAside {
                                penalty(side, report: report)
                                    .padding(.horizontal, Theme.Inset.small)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: left ? .leading : .trailing)
                                    .allowsHitTesting(false)
                            }
                        }.frame(width: width, height: height, alignment: .top)
                    }
                }
                if canControlClock && viewportWidth >= 550 {
                    HStack {
                        footballSignalButton(whistle: false)
                        Spacer()
                        footballSignalButton(whistle: true)
                    }.padding(.horizontal, Theme.Inset.footballAction).frame(height: 48)
                    .padding(.bottom, geo.size.height < 355 ? Theme.Inset.row : Theme.Inset.panelBottom)
                        .scoreboardEntryControls(opening: entryHintPending)
                }
                Button { viewModel.openEntry(left: first == 0, kind: .yellow) } label: {
                    HStack(spacing: 10) {
                        HStack(spacing: 1) {
                            RoundedRectangle(cornerRadius: 2).fill(.yellow).frame(width: 12, height: 18).rotationEffect(.degrees(-12))
                            RoundedRectangle(cornerRadius: 2).fill(.red).frame(width: 12, height: 18).rotationEffect(.degrees(12))
                        }
                        Text("fb_cards").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    }.padding(.horizontal, Theme.Inset.header).frame(height: 48).background(Theme.Football.cardButton.opacity(0.82), in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("football_cards")
                    .padding(.bottom, geo.size.height < 355 ? Theme.Inset.row : Theme.Inset.panelBottom)
                .accessibilityValue("\(report.yellow[0])/\(report.red[0]) · \(report.yellow[1])/\(report.red[1])")
                    .scoreboardEntryControls(opening: entryHintPending)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }.ignoresSafeArea(.container)
    }

    private var keepSignalsAtClock: Bool {
        viewportWidth < 550 || watchSessionId != nil || collaborative != nil
    }

    private var showKickoffCard: Bool {
        viewModel.awaitsKickoff && canControlClock && !viewModel.clockPeriodCompleted &&
            !viewModel.gameFinished && watchSessionId == nil && collaborative == nil
    }

    private func toggleFootballClock() {
        guard canControlClock, !viewModel.clockPeriodCompleted, !viewModel.gameFinished else { return }
        let kickoff = viewModel.awaitsKickoff
        guard viewModel.toggleClock() else { return }
        VibrationManager.shared.vibrateMedium()
        if kickoff { _ = SoundManager.shared.playSound("whistle") }
    }

    private var footballKickoffCard: some View {
        let title = NSLocalizedString("football_kickoff_start_clock", comment: "Start the football clock at kickoff")
        let clock = viewModel.formattedClock()
        return HStack(spacing: 6) {
            if keepSignalsAtClock { footballSignalButton(whistle: false) }
            Button(action: toggleFootballClock) {
                VStack(spacing: Theme.sm) {
                    HStack(spacing: Theme.sm) {
                        Text(clockStageBadge)
                            .font(.system(size: 13, weight: .heavy))
                            .padding(.horizontal, Theme.Inset.chip).padding(.vertical, Theme.Inset.mini)
                            .background(clockStageAccent, in: RoundedRectangle(cornerRadius: 6))
                        Text(clock)
                            .font(.system(size: wideBoard ? 26 : 22, weight: .heavy))
                            .monospacedDigit()
                    }.frame(minHeight: wideBoard ? 40 : 32)
                    Label(title, systemImage: "play.fill")
                        .font(.system(size: wideBoard ? 20 : 17, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, Theme.spacing)
                        .frame(width: wideBoard ? 200 : 150, height: wideBoard ? 56 : 46)
                        .background(Theme.primary, in: Capsule())
                }
                .foregroundStyle(.white)
                .padding(wideBoard ? Theme.padding : Theme.spacing)
                .background(Theme.Football.controlPanel.opacity(0.86), in: RoundedRectangle(cornerRadius: wideBoard ? 28 : 24))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title) \(clockStageTitle) \(clock)")
            .accessibilityIdentifier("football_timer_toggle")
            if keepSignalsAtClock { footballSignalButton(whistle: true) }
        }
        .allowsHitTesting(!showGameOverDialog)
    }

    private var footballClockOverlay: some View {
        VStack {
            HStack(spacing: veryCompactBoard ? 6 : 12) {
                Spacer(minLength: 0)
                if firstHalfEnded {
                    footballBreakCard(
                        title: NSLocalizedString("football_first_half_over", value: "上半场结束", comment: ""),
                        titleColor: .white,
                        background: Theme.Football.prompt.opacity(0.92),
                        buttonTitle: NSLocalizedString("football_switch_half", value: "进入下半场", comment: "")
                    ) {
                        requestHalfSwitch(1)
                    }
                } else if extraTimeFirstHalfEnded {
                    footballBreakCard(
                        title: NSLocalizedString("football_extra_time_first_over", value: "加时赛上半场结束", comment: ""),
                        titleColor: Theme.Football.extraTimeTitle,
                        background: Theme.Football.extraTime.opacity(0.12),
                        buttonTitle: NSLocalizedString("football_switch_extra_time_half", value: "进入加时赛下半场", comment: "")
                    ) {
                        requestHalfSwitch(3)
                    }
                } else if regulationEndedTied {
                    footballBreakCard(
                        title: NSLocalizedString("football_enter_extra_time_title", value: "常规时间结束", comment: ""),
                        titleColor: Theme.Football.secondHalfTitle,
                        background: Theme.Football.secondHalf.opacity(0.12),
                        buttonTitle: NSLocalizedString("football_post_regulation_action", value: "赛后处理", comment: "")
                    ) {
                        guard canControlClock else { return }
                        showPostRegulationDialog = true
                    }
                } else {
                    if canControlClock && !viewModel.gameFinished && keepSignalsAtClock {
                        footballSignalButton(whistle: false)
                    }
                    footballClockCapsule
                    if canControlClock && !viewModel.gameFinished && keepSignalsAtClock {
                        footballSignalButton(whistle: true)
                    }
                }
                Spacer(minLength: 0)
            }
            if completionHintVisible {
                Text(completedPeriodTitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.Football.warning)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Theme.xs)
                if canFinishAtFullTime {
                    Button(NSLocalizedString("menu_end_game", value: "结束比赛", comment: "")) {
                        VibrationManager.shared.vibrateLight()
                        showMatchEndDialog = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.Football.action)
                    .foregroundStyle(.white)
                    .disabled(scoringLocked)
                    .accessibilityIdentifier("football_finish_at_full_time")
                }
            }
        }
        .padding(.top, Theme.spacing)
        .padding(.horizontal, compactBoard ? Theme.spacing : Theme.Inset.controls)
        .allowsHitTesting(!showGameOverDialog)
    }

    /// 对齐安卓 HalftimeBreakCard / ExtraTimeBreakCard / PostRegulationDecisionCard：
    /// 14dp 圆角、横向 18 纵向 12 内边距、纵向 8 间距，14pt heavy 标题 + 主色胶囊按钮。
    private func footballBreakCard(
        title: String,
        titleColor: Color,
        background: Color,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: wideBoard ? 18 : 14, weight: .heavy))
                .foregroundColor(titleColor)
            if canControlClock {
                Button {
                    VibrationManager.shared.vibrateLight()
                    action()
                } label: {
                    Text(buttonTitle)
                        .font(.system(size: wideBoard ? 18 : 14, weight: .semibold))
                        .foregroundColor(Theme.textOnPrimary)
                        .padding(.horizontal, Theme.Inset.block)
                        .frame(height: wideBoard ? 48 : 36)
                        .background(Capsule().fill(Theme.Football.action))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, compactBoard ? Theme.Inset.control : Theme.Inset.large)
        .padding(.vertical, compactBoard ? Theme.Inset.small : Theme.spacing)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(background))
    }

    private var footballClockLoopActive: Bool {
        scenePhase == .active && viewModel.clockIsRunning && !viewModel.gameFinished
    }

    /// 计时条保持固定，手动停表时在胶囊背景内短促扫光提示。
    @ViewBuilder
    private var footballClockCapsule: some View {
        if isFiveAside && footballClockLoopActive {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                clockCapsule(text: viewModel.formattedClock())
            }
        } else {
            clockCapsule(text: viewModel.formattedClock())
        }
    }

    private func footballSignalButton(whistle: Bool) -> some View {
        let buttonSize: CGFloat = veryCompactBoard ? 36 : 44
        let iconSize: CGFloat = veryCompactBoard ? 22 : 26
        return Button { playSignal(whistle) } label: {
            Image(whistle ? "icon_3d_whistle" : "icon_3d_buzzer")
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)
                .frame(width: buttonSize, height: buttonSize)
                .background(Color.black.opacity(0.42), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(whistle ? NSLocalizedString("menu_whistle", comment: "")
                                    : NSLocalizedString("long_whistle", comment: ""))
        .accessibilityIdentifier(whistle ? "football_whistle_button" : "football_buzzer_button")
    }

    private func clockCapsule(text: String) -> some View {
        let canToggle = !viewModel.clockPeriodCompleted
            && !viewModel.gameFinished && canControlClock
        let showPauseSweep = canToggle && !viewModel.clockIsRunning && !viewModel.awaitsKickoff && !reduceMotion
        let capsule = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return HStack(spacing: veryCompactBoard ? 6 : 10) {
            Text(clockStageBadge)
                .font(.system(size: veryCompactBoard ? 11 : 13, weight: .heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, veryCompactBoard ? Theme.Inset.small : Theme.sm)
                .padding(.vertical, Theme.Inset.tight)
                .background(clockStageAccent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            Text(text)
                .font(.system(size: veryCompactBoard ? 18 : 22, weight: .heavy))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.white)

            if !isFiveAside, viewModel.clockStoppageElapsedSeconds > 0 {
                Text(viewModel.formattedStoppageClock())
                    .font(.system(size: veryCompactBoard ? 13 : 16, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(Theme.Football.notice)
            }

            if canToggle {
                Image(systemName: viewModel.clockIsRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: veryCompactBoard ? 13 : 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.leading, veryCompactBoard ? 0 : Theme.Inset.tight)
            }
        }
        .padding(.horizontal, veryCompactBoard ? Theme.Inset.control : Theme.Inset.field)
        .padding(.vertical, veryCompactBoard ? Theme.Inset.small : Theme.sm)
        .background {
            capsule.fill(Color.black.opacity(0.42))
                .overlay {
                    if showPauseSweep {
                        FootballPauseSweep().clipShape(capsule)
                    }
                }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if canToggle { toggleFootballClock() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(clockStageTitle) \(text)")
        .accessibilityAddTraits(canToggle ? [.isButton] : [])
        .accessibilityIdentifier("football_timer_toggle")
    }

    /// 对齐安卓 CompactClockCapsule 的阶段徽标与强调色。
    private var clockStageBadge: String {
        switch viewModel.clockStage {
        case 1: return "1H"
        case 2: return "2H"
        case 3: return "ET1"
        default: return "ET2"
        }
    }

    private var clockStageAccent: Color {
        switch viewModel.clockStage {
        case 1: return Theme.Football.firstHalf
        case 2: return Theme.Football.secondHalf
        case 3: return Theme.Football.extraTime
        default: return Theme.Football.penalties
        }
    }

    private var clockStageTitle: String {
        switch viewModel.clockStage {
        case 1: return NSLocalizedString("football_first_half", value: "上半场", comment: "")
        case 2: return NSLocalizedString("football_second_half", value: "下半场", comment: "")
        case 3: return NSLocalizedString("football_extra_time_first", value: "加时上半场", comment: "")
        default: return NSLocalizedString("football_extra_time_second", value: "加时下半场", comment: "")
        }
    }

    // MARK: - 对齐安卓 FootballClockPanel 的阶段判定

    private var firstHalfEnded: Bool {
        !viewModel.gameFinished && viewModel.clockStage == 1 && viewModel.clockPeriodCompleted
    }

    private var extraTimeFirstHalfEnded: Bool {
        !viewModel.gameFinished && viewModel.clockStage == 3 && viewModel.clockPeriodCompleted
    }

    /// 常规时间（下半场）跑满且打平：需要用户决策进入加时还是以平局结束。
    private var regulationEndedTied: Bool {
        !isFiveAside && !viewModel.gameFinished
            && viewModel.clockStage == 2
            && viewModel.clockPeriodCompleted
            && viewModel.leftTeam.score == viewModel.rightTeam.score
    }

    /// 胶囊分支下整半场跑满的红色提示（上半场/加时上半场由决策卡片接管）。
    private var completionHintVisible: Bool {
        !viewModel.gameFinished && viewModel.clockPeriodCompleted
            && !firstHalfEnded && !extraTimeFirstHalfEnded && !regulationEndedTied
    }

    private var canFinishAtFullTime: Bool {
        canControlClock && isFiveAside && viewModel.clockStage == 2 && completionHintVisible
    }

    private var completedPeriodTitle: String {
        if viewModel.clockStage == 4 {
            return NSLocalizedString("football_extra_time_finished", value: "加时赛结束", comment: "")
        }
        if viewModel.allowsStoppageTime && viewModel.clockStoppageSeconds > 0 {
            return NSLocalizedString("football_injury_finished", value: "补时结束", comment: "")
        }
        return NSLocalizedString("football_second_half_over", value: "下半场结束", comment: "")
    }

    private func canSwitchHalf(_ stage: Int) -> Bool {
        !viewModel.gameFinished && canControlClock && viewModel.clockStage == stage && viewModel.clockPeriodCompleted
    }

    private func requestHalfSwitch(_ stage: Int) {
        guard canSwitchHalf(stage) else { return }
        halfToConfirm = stage
    }

    /// 对齐安卓 S1DualSideScoreRouteScreen 的 outcome 弹窗签名触发：
    /// 进入“常规时间打平待决策”状态时自动弹出；比分变化（重新打平）后再次弹出。
    private func refreshFootballOutcomePrompt() {
        guard !showGameOverDialog, canControlClock else { return }
        guard regulationEndedTied else {
            if showPostRegulationDialog {
                showPostRegulationDialog = false
            }
            lastOutcomeSignature = nil
            return
        }
        let signature = "\(viewModel.clockStage):\(viewModel.leftTeam.score):\(viewModel.rightTeam.score)"
        if lastOutcomeSignature != signature {
            lastOutcomeSignature = signature
            showPostRegulationDialog = true
        }
    }

    // MARK: - 决策弹窗（复刻安卓 AlertDialog 文案 + 项目自定义深卡样式）

    private var postRegulationDialog: some View {
        CustomConfirmDialog(
            title: NSLocalizedString("football_enter_extra_time_title", value: "常规时间结束", comment: ""),
            message: String(
                format: NSLocalizedString(
                    "football_enter_extra_time_message",
                    value: "常规时间及补时结束，比分为 %1$d–%2$d。是否进入上下半场各 15 分钟的加时赛？",
                    comment: ""
                ),
                viewModel.leftTeam.score,
                viewModel.rightTeam.score
            ),
            confirmText: NSLocalizedString("football_enter_extra_time", value: "进入加时赛", comment: ""),
            cancelText: NSLocalizedString("football_end_as_draw", value: "以平局结束", comment: ""),
            confirmColor: Theme.primary,
            confirmForeground: Theme.textOnPrimary,
            onConfirm: {
                if advancePeriod() {
                    showPostRegulationDialog = false
                }
            },
            onCancel: {
                showPostRegulationDialog = false
                VibrationManager.shared.vibrateHeavy()
                viewModel.clearEarlyFinishRequest()
                viewModel.endGame()
            },
            onDismiss: {
                showPostRegulationDialog = false
            }
        )
    }

    private var stoppageSettingsPanel: some View {
        ZStack {
            Theme.scoreboardDialogScrim.ignoresSafeArea()
                .onTapGesture { showStoppageSettings = false }
            ViewThatFits(in: .vertical) {
                stoppageControls
                ScrollView { stoppageControls }
            }
            .frame(maxWidth: 440)
            .foregroundStyle(.white)
            .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 20))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("football_stoppage_settings")
        }
    }

    private var stoppageControls: some View {
        VStack(spacing: compactBoard ? 12 : 20) {
            HStack {
                Text(NSLocalizedString("football_injury_title", value: "伤停补时", comment: ""))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, Theme.Inset.leadingIcon)
                ScoreboardDialogCloseButton(
                    action: { showStoppageSettings = false },
                    accessibilityIdentifier: "football_stoppage_close"
                )
            }
            Text("+\(viewModel.clockStoppageSeconds / 60):\(String(format: "%02d", viewModel.clockStoppageSeconds % 60))")
                .font(.system(size: 32, weight: .bold)).monospacedDigit()
            HStack(spacing: compactBoard ? 6 : 12) {
                ForEach([15, 30, 60, 90], id: \.self) { seconds in
                    Button {
                        VibrationManager.shared.vibrateLight()
                        viewModel.addStoppage(seconds)
                    } label: {
                        AddValueLabel(
                            value: "\(seconds) \(NSLocalizedString("seconds_short", value: "秒", comment: ""))",
                            numberFontSize: veryCompactBoard ? min(stoppageButtonFontSize, 14) : stoppageButtonFontSize
                        )
                        .font(.system(size: veryCompactBoard ? min(stoppageButtonFontSize, 14) : stoppageButtonFontSize))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("football_stoppage_add_\(seconds)")
                }
            }
            HStack {
                Button(NSLocalizedString("football_undo_stoppage", value: "撤销最近一次补时", comment: "")) {
                    VibrationManager.shared.vibrateLight()
                    viewModel.undoLastStoppage()
                }.disabled(!viewModel.canUndoLastStoppage)
                    .accessibilityIdentifier("football_stoppage_undo")
                Spacer()
            }
        }
        .padding(compactBoard ? Theme.spacing : Theme.lg)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func switchHalfConfirmDialog(stage: Int) -> some View {
        CustomConfirmDialog(
            title: stage == 1
                ? NSLocalizedString("football_switch_half_title", value: "进入下半场？", comment: "")
                : NSLocalizedString("football_switch_extra_time_half", value: "进入加时赛下半场", comment: ""),
            message: stage == 1
                ? NSLocalizedString("football_switch_half_message", value: "上半场将暂停，且不能切回。", comment: "")
                : "",
            confirmText: NSLocalizedString("confirm", value: "确认", comment: ""),
            cancelText: NSLocalizedString("cancel", value: "取消", comment: ""),
            confirmColor: Theme.primary,
            confirmForeground: Theme.textOnPrimary,
            onConfirm: {
                halfToConfirm = nil
                if canSwitchHalf(stage) { advancePeriod() }
            },
            onDismiss: {
                halfToConfirm = nil
            }
        )
    }
}

private struct FootballPauseSweep: View {
    @State private var sweepPhase: CGFloat = -1
    @State private var sweeping = false
    private let duration: TimeInterval = 1.35

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.primary.opacity(0.42), lineWidth: 1)
                if sweeping {
                    LinearGradient(colors: [.clear, Theme.primary.opacity(0.52), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .offset(x: geometry.size.width * sweepPhase)
                }
            }
        }
        .task {
            sweeping = true
            for _ in 0..<2 {
                guard !Task.isCancelled else { return }
                sweepPhase = -1
                withAnimation(.linear(duration: duration)) {
                    sweepPhase = 1
                }
                try? await Task.sleep(for: .milliseconds(Int(duration * 1_000)))
            }
            sweeping = false
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

struct FootballScoreboardView_Previews: PreviewProvider {
    static var previews: some View {
        FootballScoreboardView()
    }
}
