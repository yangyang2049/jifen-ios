import LinkCore
import LinkSync
import ScoreCore
import SessionCore
import SwiftUI
import UIKit

private struct RallyTerminalSetPresentation: Equatable {
    let leftPoints: Int
    let rightPoints: Int
    let leftSets: Int
    let rightSets: Int
    let sidesSwapped: Bool
}

struct RallyScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isCoScoringBoard) private var isCoScoringBoard
    @Environment(\.scoreboardUsageHintCoordinator) private var usageHintCoordinator
    @Environment(\.scoreboardEntryHintPending) private var entryHintPending
    @Environment(\.scoreboardEntryPresentation) private var entryPresentation
    @Environment(\.scoreboardMatchClockSession) private var matchClockSession
    @Environment(PhoneWatchLinkService.self) private var watchLinkService

    let gameType: ScoreCore.GameType
    /// 本页是否需要在 0:0 计分板上先做一次开赛站位确认。
    /// 只有本机新建的羽毛球、匹克球和乒乓球双打成立：续赛、手表联动、小组已有比赛与单打都不弹。
    let openingCourtEligible: Bool
    let onNavigationBack: (() -> Void)?
    let onPresented: () -> Void
    let usageHintCoordinatorOverride: ScoreboardUsageHintCoordinator?
    /// 开赛站位确认完成（或本来不需要确认）。
    let onOpeningCourtConfirmed: (() -> Void)?
    /// 确认前「返回设置」改成单打：交回启动入口用同一链路开一局单打。
    let onSetupReplaced: ((SportsSetupResult) -> Void)?
    @State private var voiceAnnouncementEnabled: Bool
    @State private var store: RallySessionStore
    @State private var initialParticipantSelections: [String: ParticipantSelection]?
    @State private var watchSessionId: UUID?
    @State private var detachedLinkedFinishedRecordID: String?
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var toastMessage: String?
    @State private var appearance = ScoreboardAppearanceSnapshot.current()
    @State private var typographySession: ScoreboardTypographySession
    @State private var preferences = PreferencesManager.shared
    @State private var showDisplaySettings = false
    @State private var styleEditorEntry = ScoreboardStyleEditorEntry()
    @State private var photoTitle = ""
    @State private var photoTitleDraft = ""
    @State private var showMenu = false
    @State private var immersiveChrome = ScoreboardImmersiveChromeController()
    @State private var exitGuard = ScoreboardDoubleBackExitGuard()
    @State private var isEditMode = false
    @State private var editNames = RallyNameDraft()
    @State private var pendingDoublesFlash: PendingDoublesFlash?
    @State private var flashSlots: Set<Int> = []
    @State private var flashActive = false
    @State private var flashTask: Task<Void, Never>?
    @State private var courtFrames: [Bool: CGRect] = [:]
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var showFinishedRecordDetail = false
    @State private var didSpeakOpeningAnnouncement = false
    @State private var openingAnnouncementTask: Task<Void, Never>?
    @State private var isStartingNewMatch = false
    @State private var terminalHold = ScoreboardTerminalHold<RallyTerminalSetPresentation>()
    @State private var officialBreakSession = OfficialBreakSession()
    @State private var pendingTimeout: TeamID?
    @State private var showPingPongPauseDialog = false
    @State private var showPingPongCardsDialog = false
    @State private var pingPongPenaltySelectedSide: MatchSide?
    @State private var showPingPongPenaltyConfirmation = false
    @State private var showBadmintonMisconductDialog = false
    @State private var badmintonMisconductSide: MatchSide?
    @State private var badmintonMisconductKind: BadmintonMisconductKind?
    @State private var showBadmintonDisqualifyConfirmation = false
    @State private var doubleTapController = ScoreboardDoubleTapSubtractController<MatchSide>()
    /// 非 nil 表示站位确认弹窗正在显示；值就是尚未确认的预览。
    @State private var openingCourt: BadmintonOpeningCourt?
    @State private var nextGameAlternate = false

    private var openingSetupSport: GameType {
        GameType(scoreCoreGameType: store.gameType) ?? .badminton
    }

    private var pendingPingPongOpening: PingPongDoublesRotationState? {
        guard store.gameType == .pingpongDoubles, !store.collaborativeMode, watchSessionId == nil,
              !store.state.finished, store.state.leftPoints == 0, store.state.rightPoints == 0,
              case .pingPong(let rotation) = store.state.doubles?.rotation,
              rotation.confirmedOpeningOrder == true, rotation.pendingGameOpening != nil else { return nil }
        return rotation
    }
    /// 「返回」到设置时用于预填的表单值（四名队员、首发队、赛制、语音）。
    @State private var openingSetupResult: SportsSetupResult?
    @State private var openingSetupItem: ScoreboardSetupItem?

    init(
        leftName: String,
        rightName: String,
        gameType: ScoreCore.GameType,
        rules: RallyRuleSet,
        participants: [SessionParticipant]? = nil,
        competitionFormat: CompetitionFormat? = nil,
        competitionPlayerNames: [String]? = nil,
        participantSelections: [String: ParticipantSelection] = [:],
        openingServer: MatchSide = .left,
        voiceAnnouncementEnabled: Bool = false,
        showMatchTimeEnabled: Bool = false,
        collaborativeStore: RallySessionStore? = nil,
        initialWatchSessionId: UUID? = nil,
        initialResumeSessionId: String? = nil,
        initialSetup: SportsSetupResult? = nil,
        onNavigationBack: (() -> Void)? = nil,
        onPresented: @escaping () -> Void = {},
        usageHintCoordinatorOverride: ScoreboardUsageHintCoordinator? = nil,
        onOpeningCourtConfirmed: (() -> Void)? = nil,
        onSetupReplaced: ((SportsSetupResult) -> Void)? = nil
    ) {
        self.onNavigationBack = onNavigationBack
        self.onPresented = onPresented
        self.usageHintCoordinatorOverride = usageHintCoordinatorOverride
        self.onOpeningCourtConfirmed = onOpeningCourtConfirmed
        self.onSetupReplaced = onSetupReplaced
        _watchSessionId = State(initialValue: initialWatchSessionId)
        // Setup 已确认首局站位时直接开赛不再重复弹窗；未确认的直达入口仍保留板内回退。
        let openingEligible = DoublesOpeningCourtPolicy.requiresInBoardSetOneOpeningCourt(
            gameType: gameType,
            collaborative: collaborativeStore != nil,
            resuming: initialResumeSessionId != nil,
            watchLinked: initialWatchSessionId != nil,
            confirmedOpeningCourt: initialSetup?.doublesOpeningCourt
        )
        self.openingCourtEligible = openingEligible
        _openingCourt = State(initialValue: openingEligible ? .initial : nil)
        _openingSetupResult = State(initialValue: initialSetup)

        if let collaborativeStore {
            self.gameType = collaborativeStore.gameType
            _store = State(initialValue: collaborativeStore)
            _initialParticipantSelections = State(initialValue: nil)
            _voiceAnnouncementEnabled = State(initialValue: collaborativeStore.voiceAnnouncementEnabled)
            _showGameOverDialog = State(initialValue: false)
            _officialBreakSession = State(initialValue: OfficialBreakSession(state: collaborativeStore.state.officialBreakState))
            _didSpeakOpeningAnnouncement = State(initialValue: true)
        } else if let initialResumeSessionId,
           let sessionId = UUID(uuidString: initialResumeSessionId),
           let restoredStore = RallySessionStore(restoring: sessionId) {
            self.gameType = restoredStore.gameType
            _store = State(initialValue: restoredStore)
            _initialParticipantSelections = State(initialValue: nil)
            _voiceAnnouncementEnabled = State(initialValue: restoredStore.voiceAnnouncementEnabled)
            _showGameOverDialog = State(initialValue: restoredStore.state.finished)
            _officialBreakSession = State(initialValue: OfficialBreakSession(state: restoredStore.state.officialBreakState))
            _didSpeakOpeningAnnouncement = State(initialValue: true)
        } else {
            self.gameType = gameType
            let newStore = RallySessionStore(
                leftName: leftName,
                rightName: rightName,
                gameType: gameType,
                rules: rules,
                participants: participants,
                competitionFormat: competitionFormat,
                competitionPlayerNames: competitionPlayerNames,
                openingServer: openingServer,
                voiceAnnouncementEnabled: voiceAnnouncementEnabled,
                showMatchTimeEnabled: showMatchTimeEnabled,
                openingCourt: initialSetup?.doublesOpeningCourt
            )
            _store = State(initialValue: newStore)
            _initialParticipantSelections = State(initialValue: participantSelections)
            _voiceAnnouncementEnabled = State(initialValue: voiceAnnouncementEnabled)
            _officialBreakSession = State(initialValue: OfficialBreakSession())
        }
        _typographySession = State(initialValue: ScoreboardTypographySession(
            styleID: ScoreboardStyleID(scoreCoreGameType: self.gameType)
        ))
    }

    /// 对齐安卓 S1DualSideScoreRouteScreen：只有「单击 = 1 分」的 Rally 项目才把双击映射成减 1 分，
    /// 其余项目双击等价于两次加分。判定复用使用说明的双击减分清单（两者在 Rally 承载的项目上一致）。
    private var onePointDoubleTapEnabled: Bool {
        appearance.doubleTapSubtract
            && !scoringLocked
            && !showMenu
            && !showDisplaySettings
            && ScoreboardUsageHintHelper.supportsDoubleTapSubtract(gameType)
    }

    private func commitPointWon(_ side: MatchSide) {
        guard !isStyleEditing, !isEditMode, !store.state.finished else { return }
        handlePointWon(side)
    }

    /// 对齐安卓 ScoreboardDoubleTapSubtractHandler：挂起窗口内同侧第二次点击 = 减 1 分，
    /// 异侧点击则先把挂起的这一次结算掉，再为新的半区重新挂起。
    private func handlePanelTap(_ side: MatchSide) {
        guard !isStyleEditing, !isEditMode, !openingCourtLocked, !store.state.finished else { return }
        doubleTapController.handleTap(
            side: side,
            enabled: onePointDoubleTapEnabled,
            onCommit: { target in commitPointWon(target) },
            onSubtract: { target in
                VibrationManager.shared.vibrateLight()
                dispatch(.adjustPoints(side: target, delta: -1))
            }
        )
    }

    private func cancelPendingTap() {
        doubleTapController.cancel()
    }

    private func isScoreTouchAllowed(location: CGPoint, panelSize: CGSize) -> Bool {
        ScoreboardTouchGuard.isAllowed(
            location: location,
            panelSize: panelSize,
            gameType: gameType,
            enabled: appearance.touchGuard
        )
    }

    private var isDoubles: Bool { store.state.doubles != nil }
    private var teamCourtRoster: [String]? {
        RallyDisplayProjectionResolver.teamCourtRoster(gameType: gameType, state: store.state)
    }
    private var needsFoosballEnds: Bool {
        !store.collaborativeMode && watchSessionId == nil && !store.state.finished &&
            store.state.foosballEnds == .pending && terminalSetPresentation == nil &&
            officialBreakSession.state == nil && !showMenu
    }

    private var isFoosballDoubles: Bool {
        guard let doubles = store.state.doubles else { return false }
        if case .foosball = doubles.rotation { return true }
        return gameType == .foosballDoubles
    }
    private var terminalSetPresentation: RallyTerminalSetPresentation? { terminalHold.value }
    private var linkScoringLocked: Bool {
        watchSessionId != nil
            && !watchLinkService.canEditLinkedMatch
    }
    /// 站位确认弹窗期间锁定一切计分、手势、快捷键与辅助功能计分动作。
    private var openingCourtLocked: Bool { openingCourt != nil }
    /// 入口统一先展示首次使用说明，关闭后才放行站位确认等开局弹窗。
    private var entryOpeningPopupsAllowed: Bool { entryPresentation?.openingPopupsAllowed ?? true }
    private var openingControlsBlocked: Bool {
        let waitsForGuide = [.badmintonDoubles, .pingpongDoubles, .foosball, .foosballDoubles].contains(gameType)
        return openingCourtLocked || needsFoosballEnds || pendingPingPongOpening != nil ||
            (waitsForGuide && entryHintPending)
    }
    private var volleyballWritable: Bool {
        VolleyballTimeouts.supports(gameType) && watchSessionId == nil && !store.state.finished &&
            terminalSetPresentation == nil && (!store.collaborativeMode || store.collaborativeWritable)
    }

    private var timeoutFooterHeight: CGFloat {
        guard volleyballWritable, !isStyleEditing, store.volleyballRest == nil else { return 0 }
        return isEditMode ? 54 : 64
    }

    private var scoringLocked: Bool {
        openingCourtLocked || needsFoosballEnds || pendingPingPongOpening != nil || terminalSetPresentation != nil || linkScoringLocked || officialBreakSession.inputFrozen || store.volleyballRest != nil
            || (store.collaborativeMode && !store.collaborativeWritable)
    }
    private var openingCourtNames: [String] { store.state.doubles?.playerNames ?? [] }
    private var palette: ScoreboardPalette { appearance.palette }

    /// 乒乓球双打接发人球拍标记：发球指示可见是总开关，完赛/终局过渡隐藏，自身开关再控制。
    private var receiverIndicatorVisible: Bool {
        RallyReceiverIndicator.isVisible(
            gameType: ScoreboardStyleID(scoreCoreGameType: gameType).rawValue,
            ended: store.state.finished || terminalSetPresentation != nil,
            serverIndicatorHidden: appearance.styleProfileV2.serverIndicatorHidden,
            receiverIndicatorHidden: appearance.styleProfileV2.receiverIndicatorHidden
        )
    }

    private var receiverIndicatorColor: Color {
        if appearance.styleProfileV2.serverIndicatorStyle == "sport" {
            return Color(hex: RallyReceiverIndicator.colorHex(serverIndicatorStyle: "sport", serverIndicatorColorHex: nil))
        }
        return appearance.serverIndicatorColor
    }
    private var activeUsageHintCoordinator: ScoreboardUsageHintCoordinator? {
        usageHintCoordinator ?? usageHintCoordinatorOverride
    }
    private var linkedNewGameLabel: String {
        NSLocalizedString(
            "game_over_new_game_on_watch",
            value: "再来一场\n（请在手表端操作）",
            comment: ""
        )
    }

    /// Legacy foosball sessions keep their previous no-indicator behavior.
    private var showsServeIndicator: Bool {
        switch gameType {
        case .foosball, .foosballDoubles:
            return store.state.rules.servingModel == .concedingSideServes
        default: return true
        }
    }

    private var photoTitleKey: String { "scoreboard_match_title_" + typographySession.styleID.rawValue }
    private var canEditPhotoTitle: Bool {
        gameType == .pingpong || gameType == .pingpongDoubles || appearance.styleProfileV2.isPhotoTheme
    }

    private var menuLongPress: some Gesture {
        LongPressGesture(minimumDuration: 0.55)
            .onEnded { _ in
                guard !isStyleEditing, !isEditMode, !openingCourtLocked, store.volleyballRest == nil else { return }
                VibrationManager.shared.vibrateMedium()
                showMenu = true
                revealImmersiveChrome()
            }
    }

    var body: some View {
        GeometryReader { proxy in
            let halfSize = CGSize(width: proxy.size.width / 2, height: proxy.size.height)
            let serveIndicatorSize = ScoreboardLayoutMetrics.serveIndicatorSize(halfViewportSize: halfSize)
            let courtOffset = -timeoutFooterHeight / 2
            ZStack {
                palette.background.ignoresSafeArea()

                if appearance.styleProfileV2.isPhotoTheme, !isEditMode,
                   RallyDisplayProjectionResolver.teamCourtRoster(gameType: gameType, state: store.state) == nil {
                    photoScene(clock: matchClockSession.flatMap { $0.isVisible ? $0.externalDisplayClock : nil })
                        .simultaneousGesture(menuLongPress, isEnabled: VolleyballTimeouts.supports(gameType))
                        .allowsHitTesting(!openingCourtLocked)
                        .accessibilityHidden(openingCourtLocked)
                } else {
                    HStack(spacing: 0) {
                        scoreboardHalf(screenSide: .left, size: halfSize)
                        scoreboardHalf(screenSide: .right, size: halfSize)
                    }
                    .simultaneousGesture(menuLongPress, isEnabled: VolleyballTimeouts.supports(gameType))
                    .allowsHitTesting(!openingCourtLocked)
                    .accessibilityHidden(openingCourtLocked)
                }

                if isEditMode && canEditPhotoTitle {
                    ScoreboardPhotoTitleField(title: $photoTitleDraft).padding(.top, 8)
                        .frame(maxHeight: .infinity, alignment: .top)
                }

                if !appearance.styleProfileV2.isPhotoTheme && !appearance.styleProfileV2.serverIndicatorHidden && !isEditMode && !store.state.finished && showsServeIndicator && terminalSetPresentation == nil {
                    serveIndicatorOverlay(size: proxy.size, triangleSize: serveIndicatorSize)
                        .offset(y: courtOffset)
                }

                if !appearance.styleProfileV2.isPhotoTheme && !isEditMode && !isStyleEditing && !showDisplaySettings && !store.state.finished && terminalSetPresentation == nil {
                    ScoreboardKeyPointBadgeLayer(
                        status: KeyPointResolver.rally(state: store.state),
                        gameType: gameType,
                        sidesSwapped: store.state.sidesSwapped,
                        doublesTopRow: keyPointDoublesTopRow,
                        serveIndicatorSize: serveIndicatorSize
                    )
                    .offset(y: courtOffset)
                }

                if !appearance.styleProfileV2.isPhotoTheme && !isEditMode && !isStyleEditing && !showDisplaySettings && [.pingpong, .pingpongDoubles].contains(gameType) {
                    pingPongAdministrativeMarkerOverlay
                }

                if !isEditMode && !isStyleEditing && !showDisplaySettings && isBadmintonGame {
                    badmintonMisconductMarkerOverlay
                }

                if shouldShowChrome && store.volleyballRest == nil {
                    if volleyballWritable && !showMenu && !showDisplaySettings && !isStyleEditing {
                        VolleyballTimeoutControls(store: store, editing: isEditMode, onInteraction: {
                            cancelPendingTap()
                            revealImmersiveChrome()
                        }, pending: $pendingTimeout)
                        .scoreboardEntryControls(opening: openingControlsBlocked)
                    }
                    chromeOverlay
                        .scoreboardEntryControls(opening: openingControlsBlocked)
                }

                if appearance.immersiveMode && !immersiveChrome.chromeVisible && !isEditMode && !openingControlsBlocked {
                    ImmersiveCornerRevealZones(onReveal: revealImmersiveChrome)
                }

                MenuDialog(
                    isVisible: showMenu,
                    onClose: {
                        menuConfirm.clear()
                        showMenu = false
                    },
                    onMenuItemClick: handleMenuAction,
                    onUsageHint: { activeUsageHintCoordinator?.presentFromMenu() },
                    showEndGame: !isSpecialtyRallyRoom,
                    items: menuItems,
                    analyticsGameType: GameType(scoreCoreGameType: store.gameType) ?? .simpleScore,
                    voiceAnnouncementEnabled: voiceAnnouncementEnabled
                )

                if let rest = store.volleyballRest, let event = store.volleyballTimeouts.active(in: store.state.currentSet) {
                    VolleyballTimeoutCard(store: store, event: event, rest: rest, writable: volleyballWritable) {
                        showToast(NSLocalizedString("volleyball_timeout_expired", comment: ""))
                    }
                    .id(event.startedAt)
                    .zIndex(100)
                } else if officialBreakSupported, officialBreakSession.state != nil {
                    OfficialBreakOverlay(
                        session: $officialBreakSession,
                        isReadOnly: linkScoringLocked,
                        onComplete: completeOfficialBreak,
                        onCancel: cancelOfficialBreak,
                        onVoiceCue: speakOfficialBreakCue
                    )
                    .zIndex(100)
                }

                if entryOpeningPopupsAllowed && needsFoosballEnds {
                    CustomConfirmDialog(
                        title: NSLocalizedString("auto_change_sides", comment: ""),
                        message: NSLocalizedString("foosball_change_ends_prompt", comment: ""),
                        confirmText: NSLocalizedString("yes", comment: ""),
                        cancelText: NSLocalizedString("no", comment: ""),
                        confirmColor: Theme.primary,
                        confirmForeground: .white,
                        onConfirm: { store.send(.chooseFoosballEnds(alternate: true)) },
                        onCancel: { store.send(.chooseFoosballEnds(alternate: false)) },
                        onDismiss: {}
                    )
                    .environment(\.colorScheme, .dark)
                    .accessibilityAddTraits(.isModal)
                    .zIndex(90)
                }

                if isBadmintonGame, showBadmintonMisconductDialog {
                    BadmintonMisconductDialog(
                        leftName: store.state.leftName,
                        rightName: store.state.rightName,
                        selectedSide: $badmintonMisconductSide,
                        selectedKind: $badmintonMisconductKind,
                        onClose: closeBadmintonMisconduct,
                        onConfirm: confirmBadmintonMisconduct
                    )
                    .zIndex(90)
                }

                if showPingPongCardsDialog {
                    TableTennisCardsDialog(
                        leftName: store.state.leftName,
                        rightName: store.state.rightName,
                        leftColor: appearance.palette.left,
                        rightColor: appearance.palette.right,
                        leftStatus: store.state.pingPongAdministrativeStatus(for: .left),
                        rightStatus: store.state.pingPongAdministrativeStatus(for: .right),
                        leftStage: store.state.pingPongPenaltyStage(for: .left),
                        rightStage: store.state.pingPongPenaltyStage(for: .right),
                        actionDescription: pingPongPenaltyActionDescription,
                        onClose: { showPingPongCardsDialog = false },
                        onConfirm: selectPingPongPenaltySide
                    )
                    .zIndex(90)
                }

                if showPingPongPauseDialog {
                    TableTennisPauseDialog(
                        leftName: store.state.leftName,
                        rightName: store.state.rightName,
                        regularUsedLeft: !pingPongTimeoutAvailable(side: .left),
                        regularUsedRight: !pingPongTimeoutAvailable(side: .right),
                        onClose: { showPingPongPauseDialog = false },
                        onSelect: { side, type in
                            showPingPongPauseDialog = false
                            VibrationManager.shared.vibrateMedium()
                            dispatch(.pingPongAdministrativeAction(type: type, side: side))
                        }
                    )
                    .zIndex(90)
                }

                if showGameOverDialog {
                    let displayScores = RallyFinishedScorePresentation.scores(for: store.state)
                    GameOverDialog(
                        winnerName: finishedWinnerName,
                        gameType: GameType(scoreCoreGameType: store.gameType) ?? .simpleScore,
                        leftName: store.state.leftName,
                        rightName: store.state.rightName,
                        leftScore: displayScores.left,
                        rightScore: displayScores.right,
                        newGameLabel: GroupLocalPersistence.shared.context(sessionID: store.sessionId.uuidString) == nil ? nil : (scoringLocked ? linkedNewGameLabel : groupText("return_group", "Return to group")),
                        newGameDisabled: scoringLocked || isStartingNewMatch,
                        endedEarly: store.earlyFinishRequested,
                        shareRecordId: store.sessionId.uuidString,
                        onNewGame: {
                            startNewMatch()
                        },
                        onRecords: {
                            store.persistSnapshot { success in
                                guard success else { return }
                                showFinishedRecordDetail = true
                            }
                        },
                        onShare: {
                            shareFinishedMatch()
                        },
                        onExit: {
                            store.persistSnapshot { success in
                                guard success else { return }
                                if let id = watchSessionId {
                                    watchLinkService.leaveSessionIfMatchFinished(id)
                                }
                                performScoreboardExit(
                                    onNavigationBack: onNavigationBack,
                                    dismiss: dismiss
                                )
                            }
                        }
                    )
                }

                if entryOpeningPopupsAllowed, let court = openingCourt {
                    BadmintonOpeningCourtDialog(
                        sport: store.gameType, rallyScoring: store.state.rules.useRallyScoring, nextGame: false,
                        playerNames: openingCourtNames,
                        servingTeam0: store.state.servingSide == .left,
                        redTeamName: store.state.leftName,
                        blueTeamName: store.state.rightName,
                        court: Binding(
                            get: { openingCourt ?? court },
                            set: { openingCourt = $0 }
                        ),
                        onBack: { returnToOpeningSetup() },
                        onConfirm: { confirmOpeningCourt() }
                    )
                    .zIndex(120)
                } else if entryOpeningPopupsAllowed, let rotation = pendingPingPongOpening, officialBreakSession.state == nil,
                          terminalSetPresentation == nil {
                    nextGameOrder(rotation)
                        .zIndex(120)
                }

                if let toastMessage {
                    VStack {
                        Spacer()
                        ToastView(message: toastMessage)
                            .padding(.bottom, 40)
                    }
                    .allowsHitTesting(false)
                    .zIndex(110)
                }
            }
            .onPreferenceChange(CourtScoreFrames.self) { courtFrames = $0 }
            .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
            .matchEndDialog(
                isPresented: $showMatchEndDialog,
                kind: matchEndKind,
                hasProgress: matchEndHasProgress,
                canPause: !matchEndLinkedLocked,
                canDiscard: !matchEndLinkedLocked,
                message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
                setScoreLeft: matchEndScreenSetScores?.left,
                setScoreRight: matchEndScreenSetScores?.right,
                onChoice: handleMatchEndChoice
            )
        }
        .ignoresSafeArea()
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(.landscape)
        .modifier(VoiceMediaVolumeHint(
            isEnabled: voiceAnnouncementEnabled && SportsVoiceSupport.isSupported && !store.state.finished,
            sportsOnlyWhenLow: true
        ))
        .scoreboardRecordDetailCover(
            isPresented: $showFinishedRecordDetail,
            recordID: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId)
                ?? detachedLinkedFinishedRecordID ?? store.sessionId.uuidString
        )
        // Long-pressing a volleyball timeout refunds it. Only the score surface opens the menu there.
        .simultaneousGesture(menuLongPress, isEnabled: !VolleyballTimeouts.supports(gameType))
        .registerParticipantSetupOnAppear(recordID: store.sessionId.uuidString, selections: initialParticipantSelections)
        .keepsScreenAwake(appearance.keepScreenOn)
        .onAppear {
            activeUsageHintCoordinator?.usePingPongTarget(store.state.rules.target(for: store.state.currentSet), everyFive: store.state.rules.usesFivePointService)
            onPresented()
            ScoreVoiceAnnouncer.shared.beginSession(store.sessionId)
            if voiceAnnouncementEnabled && !store.state.finished { ScoreVoiceAnnouncer.shared.checkSessionVoice() }
            typographySession.switchStyleID(ScoreboardStyleID(scoreCoreGameType: gameType))
            appearance = .current(styleID: ScoreboardStyleID(scoreCoreGameType: gameType))
            photoTitle = UserDefaults.standard.string(forKey: photoTitleKey) ?? ""
            // 未确认站位前不注册投屏/联动宿主：确认后才把 0:0 板对外发布。
            if !openingCourtLocked && !store.collaborativeMode { registerScoreboardSync() }
            if let watchSessionId {
                store.isManagedByLink = true
                if let update = watchLinkService.attachPage(sessionId: watchSessionId) {
                    applyLinkedUpdate(update)
                }
            }
            revealImmersiveChrome()
            if store.state.finished {
                showGameOverDialog = true
            }
            if let savedBreak = store.state.officialBreakState {
                officialBreakSession = CourtBreakRestoration.restore(savedBreak)
            }
            // 开场语音与比赛计时都要等用户确认站位后才启动。
            if !openingCourtLocked {
                speakOpeningAnnouncementIfNeeded()
                bindMatchClock()
            }
        }
        .onChange(of: preferences.scoreboardRevision) { _, _ in
            appearance = .current(styleID: ScoreboardStyleID(scoreCoreGameType: gameType))
            // 对齐安卓 LaunchedEffect(onePointDoubleTapEnabled)：开关关掉时立刻丢掉挂起的单击。
            if !onePointDoubleTapEnabled { cancelPendingTap() }
            revealImmersiveChrome()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: onePointDoubleTapEnabled) { _, _ in cancelPendingTap() }
        .onChange(of: store.volleyballTimeouts) { _, _ in
            pendingTimeout = nil
            cancelPendingTap()
            if !store.collaborativeMode { publishCurrentRallyState() }
        }
        .onChange(of: store.state) { _, _ in
            pendingTimeout = nil
            if terminalSetPresentation == nil {
                publishCurrentRallyState()
            }
        }
        .onChange(of: watchLinkService.latestRemoteSnapshot) { previous, update in
            guard let update else { return }
            applyLinkedUpdate(update, startsNewMatch: update.beginsMatch(after: previous))
        }
        .onChange(of: watchLinkService.activeSessionId, initial: true) { _, sessionId in
            // 手表主动结束联动后手机收到 .sessionLeft，service 已 clearSession（连带
            // latestRemoteSnapshot/mergedDetailedActions）；store 已保留最后权威投影，
            // 直接转独立模式，否则永久只读且退出跳过本地保存。
            guard let watchSessionId, sessionId != watchSessionId else { return }
            if let update = watchLinkService.latestRemoteSnapshot { applyLinkedUpdate(update) }
            // 仅在会话已整体清空（sessionId == nil）时才收养终局记录 ID，
            // 避免误读可能已经开局的下一场会话。
            detachedLinkedFinishedRecordID = sessionId == nil && store.state.finished
                ? watchLinkService.finishedRecordId : nil
            self.watchSessionId = nil
            store.continueStandaloneFromLink()
        }
        .onChange(of: showMenu) { _, isOpen in
            if !isOpen { menuConfirm.clear() }
            updateImmersiveForBlocking()
        }
        .onChange(of: store.persistenceFailureSignal) { _, signal in
            guard signal > 0 else { return }
            showToast(NSLocalizedString(
                "scoreboard_save_failed",
                value: "保存失败，请稍后重试",
                comment: "Scoreboard persistence failed"
            ))
        }
        .onChange(of: showDisplaySettings) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: needsFoosballEnds) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showPingPongPauseDialog) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showPingPongCardsDialog) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showPingPongPenaltyConfirmation) { _, _ in updateImmersiveForBlocking() }
        .scoreboardStyleEditorEntry(
            styleEditorEntry,
            typographySession: typographySession,
            onEditingChange: { _ in updateImmersiveForBlocking() }
        )
        .onChange(of: typographySession.effectivePreference) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: isEditMode) { _, editing in
            pendingTimeout = nil
            if editing { cancelPendingTap() }
            if canEditPhotoTitle {
                if editing { photoTitleDraft = photoTitle }
                else {
                    photoTitle = ScoreboardMatchTitlePolicy.sanitize(photoTitleDraft) ?? ""
                    UserDefaults.standard.set(photoTitle, forKey: photoTitleKey)
                }
            }
            updateImmersiveForBlocking()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onDisappear {
            ScoreVoiceAnnouncer.shared.stop()
            cancelPendingTap()
            cancelPendingOpeningAnnouncement()
            flashTask?.cancel()
            cancelTerminalSetPresentation()
            if !store.collaborativeMode { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
            if let watchSessionId {
                watchLinkService.detachPage(sessionId: watchSessionId)
            } else if !openingCourtLocked, !suppressExitSnapshot {
                // 未确认的站位不写草稿：不留 0:0 空记录。
                store.persistSnapshot()
            }
        }
        .scoreboardDisplaySettingsOverlay(
            isPresented: $showDisplaySettings,
            session: typographySession,
            metrics: ScoreboardTypographyProfile.rally.adjustableMetrics
        )
        // 站位确认前「返回」：原地重新打开本机运动设置，预填当前输入。
        .overlay {
            CenteredSetupDialogPresenter(
                item: $openingSetupItem,
                allowsBackdropDismiss: false
            ) { _, _, maxDialogHeight in
                scoreboardSetupDialog(
                    for: openingSetupSport,
                    initialSetup: openingSetupResult,
                    maxDialogHeight: maxDialogHeight,
                    onConfirm: { setup in
                        openingSetupItem = nil
                        applyOpeningCourtSetup(setup)
                    },
                    onCancel: {
                        openingSetupItem = nil
                        exitAfterOpeningCourtReturn()
                    }
                )
            }
        }
        .confirmationDialog(
            pingPongPenaltyConfirmationTitle,
            isPresented: $showPingPongPenaltyConfirmation,
            titleVisibility: .visible
        ) {
            Button(pingPongPenaltyConfirmButtonTitle, role: pingPongPenaltyConfirmationRole) {
                confirmPingPongPenalty()
            }
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {
                pingPongPenaltySelectedSide = nil
            }
        }
        .confirmationDialog(
            badmintonDisqualifyConfirmTitle,
            isPresented: $showBadmintonDisqualifyConfirmation,
            titleVisibility: .visible
        ) {
            // 取消资格二次确认（对齐安卓 tt_forfeit_confirm_*）。
            Button(NSLocalizedString("tt_forfeit_confirm_button", value: "确认判负", comment: ""), role: .destructive) {
                confirmBadmintonDisqualify()
            }
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
        } message: {
            Text(badmintonDisqualifyConfirmMessage)
        }
        .scoreboardRoomInvitation(
            enabled: !store.collaborativeMode && watchSessionId == nil && !store.state.finished,
            capture: {
                .rally(store, showMatchTime: matchClockSession?.isVisible ?? false)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    // MARK: - Opening court

    /// 站位确认前「返回」：回到现有比赛设置，预填四名队员、首发队、赛制与语音。
    private func returnToOpeningSetup() {
        guard openingCourtLocked else { return }
        openingSetupResult = openingCourtPrefillSetup
        openingSetupItem = ScoreboardSetupItem(gameType: openingSetupSport)
    }

    /// 返回设置期间取消：不写任何比赛，直接回到入口。
    private func exitAfterOpeningCourtReturn() {
        openingCourt = nil
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    /// 把当前草稿还原成设置表单值（四名队员按槽位 0/2/1/3 拆回两队）。
    private var openingCourtPrefillSetup: SportsSetupResult {
        let names = openingCourtNames
        var setup = openingSetupResult
            ?? SportsSetupResult(team1Name: store.state.leftName, team2Name: store.state.rightName)
        setup.isSingles = false
        setup.competitionFormat = .doubles
        setup.team1Name = store.state.leftName
        setup.team2Name = store.state.rightName
        setup.team1Player1Name = names.indices.contains(0) ? names[0] : nil
        setup.team1Player2Name = names.indices.contains(2) ? names[2] : nil
        setup.team2Player1Name = names.indices.contains(1) ? names[1] : nil
        setup.team2Player2Name = names.indices.contains(3) ? names[3] : nil
        setup.maxSets = store.state.rules.maxSets
        setup.pointsPerSet = store.state.rules.pointsToWinSet
        setup.autoChangeSides = store.state.rules.autoChangeSides
        setup.pingPongServeEveryFive = store.state.rules.usesFivePointService ? true : nil
        setup.servingSide = store.state.servingSide == .left
            ? MatchSide.left.rawValue
            : MatchSide.right.rawValue
        setup.voiceAnnouncement = voiceAnnouncementEnabled
        return setup
    }

    /// 返回设置后重新确认：用新输入替换尚未落盘的草稿，再回到站位确认。
    ///
    /// 会话 ID 不变：组赛的记录 ID、参与者身份与赛后统计归属都挂在这个 ID 上。
    private func applyOpeningCourtSetup(_ setup: SportsSetupResult) {
        guard openingCourtLocked else { return }
        if setup.isSingles == true {
            // 双打页不能就地切成单打：交回启动入口，用同一开赛链路开一局单打并保留设置。
            guard let onSetupReplaced else {
                // 没有可用的替换入口（记录回放等只读场景）：不写任何比赛，退回入口。
                exitAfterOpeningCourtReturn()
                return
            }
            onSetupReplaced(setup)
            return
        }
        let fallback = DefaultParticipantNames.resolve(for: openingSetupSport, isSingles: false)
        let openingServer: MatchSide = setup.servingSide == MatchSide.right.rawValue ? .right : .left
        let nextState = RallyMatchEngine.initial(
            leftName: resolvedScoreboardSetupName(setup.team1Name, fallback: fallback.left),
            rightName: resolvedScoreboardSetupName(setup.team2Name, fallback: fallback.right),
            rules: gameType == .pingpongDoubles ? setup.pingPongRules :
                (gameType == .pickleballDoubles ? setup.pickleballRules : setup.badmintonRules),
            openingServer: openingServer,
            doubles: RallySessionStore.doublesState(
                for: gameType, participants: doublesParticipants(setup), openingServer: openingServer
            )
        )
        guard store.replaceOpeningDraft(
            state: nextState,
            voiceAnnouncementEnabled: setup.voiceAnnouncement == true
        ) else { return }
        voiceAnnouncementEnabled = store.voiceAnnouncementEnabled
        openingSetupResult = setup
        initialParticipantSelections = setup.participantSelections
        openingSetupItem = nil
        // 改人之后身份台账仍挂在同一会话 ID 下，按新选择覆盖登记。
        if let selections = setup.participantSelections, !selections.isEmpty {
            do {
                try ParticipantIdentityStore.shared.registerRecord(
                    store.sessionId.uuidString,
                    selections: selections
                )
            } catch {
                ScoreboardPersistenceFailureReporter.report(error, context: "Opening court setup identity")
            }
        }
        syncEditNamesFromState()
        if let confirmedCourt = setup.doublesOpeningCourt {
            openingCourt = confirmedCourt
            confirmOpeningCourt()
        } else {
            openingCourt = .initial
        }
    }

    /// 下一局只改发球人，接发人跟随上一局的配对。
    private func nextGameOrder(_ rotation: PingPongDoublesRotationState) -> some View {
        let s = rotation.openingServerSlotIndex
        let r = rotation.openingReceiverSlotIndex
        let preview = BadmintonOpeningCourt(
            redSwapped: (s == 2 || r == 2) != nextGameAlternate,
            blueSwapped: (s == 3 || r == 3) != nextGameAlternate,
            endsSwapped: store.state.sidesSwapped
        )
        return BadmintonOpeningCourtDialog(
            sport: store.gameType, rallyScoring: false, nextGame: true,
            playerNames: openingCourtNames, servingTeam0: s.isMultiple(of: 2),
            redTeamName: store.state.leftName, blueTeamName: store.state.rightName,
            court: Binding(get: { preview }, set: { _ in nextGameAlternate.toggle() }),
            onBack: {},
            onConfirm: {
                sendScoreboardIntent(.confirmPingPongDoublesOpening(
                    serverSlot: nextGameAlternate ? doublesPartnerSlot(s) : s, receiverSlot: nil
                ))
                nextGameAlternate = false
            }
        )
    }

    private func confirmOpeningCourt() {
        guard let court = openingCourt else { return }
        // 先落闸再落库：双击确认只能开一场。
        openingCourt = nil
        openingSetupItem = nil
        guard store.beginOpeningPlay(with: court) else { return }
        registerScoreboardSync()
        bindMatchClock()
        speakOpeningAnnouncementIfNeeded()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        revealImmersiveChrome()
        // 首次使用说明由启动入口按原策略在确认之后再判断，避免两个遮罩同时出现。
        onOpeningCourtConfirmed?()
    }

    // MARK: - Court panels

    private var panelStyle: RallyPanelStyle {
        RallyPanelStyle(gameType: gameType, appearance: appearance, preference: typographyPreference)
    }

    private var doublesCourt: RallyDoublesCourt? {
        guard let doubles = store.state.doubles else { return nil }
        return RallyDoublesCourt(
            doubles: doubles, layout: screenLayout,
            servingSide: store.state.servingSide, collaborative: store.collaborativeMode
        )
    }

    private func scoreboardHalf(screenSide: MatchSide, size: CGSize) -> some View {
        let side = logicalSide(forScreen: screenSide)
        let isLeft = side == .left
        let flashing = flashActive ? flashSlots : []
        let resting = store.volleyballRest != nil || (officialBreakSupported && officialBreakSession.state != nil)
        let breakInset = resting ? OfficialBreakPanel.inset(halfWidth: size.width) : 0
        let markerCourt = gameType == .pingpong || isBadmintonGame
        let protectCenter = [.volleyball, .airVolleyball, .beachVolleyball].contains(gameType)
            && !isEditMode && !store.state.finished && breakInset == 0
        let scoreArea = protectCenter ? ScoreboardServeGeometry.volleyballScoreArea(
            halfWidth: size.width, triangleSize: ScoreboardLayoutMetrics.serveIndicatorSize(halfViewportSize: size)
        ) : nil
        let inset: CGFloat = scoreArea?.panelInset ?? (markerCourt ? 0 : breakInset)
        let available = CGSize(width: size.width - inset, height: max(1, size.height - timeoutFooterHeight))
        return Group {
            if let roster = teamCourtRoster, !isEditMode {
                teamCourtHalf(side: side, roster: roster, size: size)
            } else {
                ZStack {
                    isLeft ? palette.left : palette.right
                    if isEditMode {
                        RallyEditPanel(
                            side: side, size: available, style: panelStyle,
                            score: isLeft ? store.state.leftPoints : store.state.rightPoints,
                            sets: isLeft ? store.state.leftSets : store.state.rightSets,
                            slots: doublesCourt?.slots(on: screenSide, editing: true),
                            foosball: isFoosballDoubles, flashSlots: flashing, draft: $editNames,
                            commitNames: commitNamesIfNeeded,
                            rename: { slot, name in dispatch(.setDoublesPlayerName(slot: slot, name: name)) },
                            adjustPoints: { adjustPointsInEdit(side: side, delta: $0) },
                            adjustSets: { adjustSetsInEdit(side: side, delta: $0) }
                        )
                        .padding(.top, canEditPhotoTitle ? 52 : 0)
                        .padding(.bottom, timeoutFooterHeight)
                    } else if let court = doublesCourt, !isFoosballDoubles {
                        RallyDoublesPanel(
                            court: court, screenSide: screenSide, size: size, style: panelStyle,
                            hasCards: gameType == .pingpongDoubles || isBadmintonGame,
                            breakInset: breakInset,
                            score: displayedPoints(for: side), sets: displayedSets(for: side),
                            flashSlots: flashing,
                            receiverColor: receiverIndicatorVisible ? receiverIndicatorColor : nil,
                            openingCourtLocked: openingCourtLocked
                        )
                    } else {
                        singlesPlayContent(side: side, size: available, scoreWidthLimit: scoreArea?.scoreWidth, breakInset: breakInset)
                            .padding(.bottom, timeoutFooterHeight)
                            .padding(screenSide == .left ? .trailing : .leading, inset)
                    }
                }
                .foregroundStyle(palette.foreground(for: isLeft ? .team0 : .team1))
                .frame(width: size.width, height: size.height)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture(count: 1)
                .onEnded { value in
                    guard isScoreTouchAllowed(location: value.location, panelSize: size) else { return }
                    handlePanelTap(side)
                }
        )
        .scoreboardPanelSwipeGesture(
            enabled: !isStyleEditing && !isEditMode && !openingCourtLocked,
            onSwipeStart: { cancelPendingTap() },
            onUndo: { performUndo() },
            onSwipeUp: {
                guard !store.state.finished else { return }
                handlePointWon(side)
            },
            onSwipeDown: {
                guard !store.state.finished else { return }
                let points = side == .left ? store.state.leftPoints : store.state.rightPoints
                guard points > 0 else { return }
                VibrationManager.shared.vibrateLight()
                dispatch(.adjustPoints(side: side, delta: -1))
            }
        )
    }

    private func teamCourtHalf(side: MatchSide, roster: [String], size: CGSize) -> some View {
        let logicalIndex = side == .left ? 0 : 1
        let names = Array(roster.dropFirst(logicalIndex * 3).prefix(3))
        let slotKey: ScoreboardStyleSlotKeyV2 = side == .left ? .sideLeft : .sideRight
        let panel = side == .left ? palette.left : palette.right
        let fallback = side == .left ? store.state.leftName : store.state.rightName
        let score = side == .left ? store.state.leftPoints : store.state.rightPoints
        let sets = side == .left ? store.state.leftSets : store.state.rightSets

        return TeamCourtScoreboardPanel(
            names: names,
            fallbackName: fallback,
            scoreText: "\(score)",
            setsText: "\(sets)",
            panelSize: size,
            preference: typographyPreference,
            panelColor: panel,
            nameColor: appearance.elementForeground(.playerName, slotKey: slotKey),
            scoreColor: appearance.elementForeground(.mainScore, slotKey: slotKey),
            setsColor: setsColor(slotKey: slotKey),
            nameFontCode: appearance.styleProfileV2.nameFontCode,
            styleSlotKey: slotKey,
            topContentInset: isStyleEditing ? ScoreboardStyleEditOverlayView.topControlsReservedHeight : 0
        )
    }

    /// 照片主题场景直接使用当前比赛计时会话，不再依赖全局投屏输出单例。
    private func photoScene(clock: ScoreboardDisplayClock?) -> some View {
        func team(_ screenSide: MatchSide) -> ScoreboardPhotoScene.Team {
            let side = logicalSide(forScreen: screenSide)
            let left = side == .left
            let name: String
            if let doubles = store.state.doubles {
                let slots = left ? [0, 2] : [1, 3]
                name = slots.compactMap { doubles.playerName(at: $0) }.joined(separator: " / ")
            } else { name = scoreboardDisplayName(for: side) }
            let keyPoint = KeyPointResolver.rally(state: store.state)
            let badge: String? = keyPoint?.side == side ? (keyPoint?.kind == .match ? "match" : keyPoint?.kind == .set ? "set" : "game") : nil
            let slot: ScoreboardStyleSlotKeyV2 = left ? .sideLeft : .sideRight
            let doubles = store.state.doubles != nil
            return .init(name: name, score: "\(displayedPoints(for: side))", sets: "\(displayedSets(for: side))", color: left ? palette.left : palette.right,
                nameColor: Color(hex: appearance.styleProfileV2.resolvedElementTextHex(doubles ? .playerName : .teamName, slotKey: slot)),
                scoreColor: Color(hex: appearance.styleProfileV2.resolvedElementTextHex(.mainScore, slotKey: slot)),
                setsColor: Color(hex: appearance.styleProfileV2.resolvedElementTextHex(doubles ? .setGameScore : .setScore, slotKey: slot)),
                markers: pingPongMarkerStatus(forScreen: screenSide), badgeKind: store.state.finished ? nil : badge)
        }
        let receiverLeft: Bool? = {
            guard receiverIndicatorVisible, gameType == .pingpongDoubles,
                  let doubles = store.state.doubles else { return nil }
            let receiverSide: MatchSide = isTeam0DoublesSlot(doubles.receiverSlotIndex) ? .left : .right
            return logicalSide(forScreen: .left) == receiverSide
        }()
        return ScoreboardPhotoScene(left: team(.left), right: team(.right), title: photoTitle,
            backdrop: appearance.styleProfileV2.backdrop ?? ScoreboardBackdrop(),
            servingLeft: appearance.styleProfileV2.serverIndicatorHidden || store.state.finished ? nil : logicalSide(forScreen: .left) == store.state.servingSide,
            servingColor: appearance.serverIndicatorColor,
            receiverLeft: receiverLeft,
            receiverColor: receiverIndicatorColor,
            indicatorStyle: appearance.styleProfileV2.serverIndicatorStyle ?? "arrow", gameType: ScoreboardStyleID(scoreCoreGameType: gameType).rawValue, clock: clock,
            onTap: { screenLeft in handlePanelTap(logicalSide(forScreen: screenLeft ? .left : .right)) },
            onSubtract: { screenLeft in
                guard !scoringLocked, !store.state.finished else { return }
                let side = logicalSide(forScreen: screenLeft ? .left : .right)
                guard (side == .left ? store.state.leftPoints : store.state.rightPoints) > 0 else { return }
                VibrationManager.shared.vibrateLight()
                dispatch(.adjustPoints(side: side, delta: -1))
            }, onUndo: { guard !scoringLocked else { return }; performUndo() }, touchGuard: appearance.touchGuard)
    }

    private func singlesPlayContent(side: MatchSide, size: CGSize, scoreWidthLimit: CGFloat?, breakInset: CGFloat) -> some View {
        let name = scoreboardDisplayName(for: side)
        let score = displayedPoints(for: side)
        let sets = displayedSets(for: side)
        let typography = panelStyle.typography(
            name: name,
            score: "\(score)",
            secondary: "\(sets)",
            size: size
        )
        let mainSize = typography.linkedScoreSize
        let setSize = typography.secondaryFontSize
        let nameSize = typography.nameFontSize
        let nameToMain = typography.nameToScoreSpacing
        let mainToSet = ScoreboardLayoutMetrics.mainToSetSpacing(halfViewportHeight: size.height)
        // 元素级取色（V2 槽位配置优先；未配置时回落面板级解析色）。
        let slotKey: ScoreboardStyleSlotKeyV2 = side == .left ? .sideLeft : .sideRight
        let nameElement: ScoreboardStyleElementKeyV2 = isFoosballDoubles ? .playerName : .teamName

        return VStack(spacing: 0) {
            Text(name)
                .font(appearance.nameFont(size: nameSize, weight: .bold))
                .foregroundStyle(appearance.elementForeground(nameElement, slotKey: slotKey))
                .styleElementSelectable(nameElement, slotKey: slotKey)
                .lineLimit(isFoosballDoubles ? 2 : 1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
            Spacer().frame(height: nameToMain)
            Text("\(score)")
                .font(typographyPreference.font.swiftUIFont(size: mainSize))
                .sharedScoreSize(mainSize)
                .foregroundStyle(appearance.elementForeground(.mainScore, slotKey: slotKey))
                .monospacedDigit()
                .lineLimit(1)
                .courtScore(left: logicalSide(forScreen: .left) == side, enabled: gameType == .pingpong || isBadmintonGame,
                             insets: .init(breakInset: breakInset))
                .frame(maxWidth: scoreWidthLimit)
                .accessibilityIdentifier("rally_score_\(side == .left ? "left" : "right")")
            Spacer().frame(height: mainToSet)
            Text("\(sets)")
                .font(typographyPreference.font.swiftUIFont(size: setSize))
                .foregroundStyle(setsColor(slotKey: slotKey))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 局分色：V2 配置优先；未配置保持旧默认（面板解析色 70% 透明）。
    private func setsColor(slotKey: ScoreboardStyleSlotKeyV2, element: ScoreboardStyleElementKeyV2 = .setScore) -> Color {
        if appearance.hasElementColor(element, slotKey: slotKey) {
            return appearance.elementForeground(element, slotKey: slotKey)
        }
        return palette.foreground(for: slotKey.legacySlot == .team0 ? .team0 : .team1).opacity(0.7)
    }

    private func scoreboardDisplayName(for side: MatchSide) -> String {
        guard isFoosballDoubles, let doubles = store.state.doubles else {
            return side == .left ? store.state.leftName : store.state.rightName
        }
        let slots = side == .left ? [0, 2] : [1, 3]
        return slots.compactMap { doubles.playerName(at: $0)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "/")
    }

    private func syncEditNamesFromState() {
        editNames = RallyNameDraft(state: store.state, gameType: gameType)
    }

    private func commitNamesIfNeeded() {
        guard let intent = editNames.commitIntent(state: store.state, gameType: gameType) else { return }
        dispatch(intent)
    }

    // MARK: - Doubles flash

    private struct PendingDoublesFlash {
        let previousDoubles: RallyDoublesState
    }

    private func handlePointWon(_ side: MatchSide) {
        guard !openingCourtLocked else { return }
        guard !scoringLocked else {
            if linkScoringLocked {
                showToast(NSLocalizedString("linked_score_watch_control_readonly_toast", value: "手表计分中，手机暂不能计分", comment: ""))
            }
            return
        }
        // 仅羽毛球/匹克球双打有位置轮转，发球方得分时高亮该队两人以提示换位；
        // 乒乓球、桌上足球双打无轮转，不闪烁。
        if let doubles = store.state.doubles,
           gameType == .badmintonDoubles || gameType == .pickleballDoubles {
            pendingDoublesFlash = PendingDoublesFlash(previousDoubles: doubles)
        }
        VibrationManager.shared.vibrateLight()
        dispatch(.pointWon(side), onApplied: processPendingDoublesFlash)
        revealImmersiveChrome()
    }

    private func processPendingDoublesFlash() {
        guard let pending = pendingDoublesFlash else { return }
        pendingDoublesFlash = nil
        let slots = RallyDoublesFlashResolver.slots(
            previous: pending.previousDoubles,
            current: store.state.doubles
        )
        guard !slots.isEmpty else { return }
        runDoublesFlash(slots: slots)
    }

    private func runDoublesFlash(slots: Set<Int>) {
        flashTask?.cancel()
        flashTask = Task { @MainActor in
            flashSlots = slots
            flashActive = false
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            for step in 0..<4 {
                flashActive = step.isMultiple(of: 2)
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
            }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            flashActive = false
            flashSlots = []
        }
    }

    // MARK: - Serve indicator

    private var keyPointDoublesTopRow: Bool? {
        guard showsServeIndicator, !isFoosballDoubles else { return nil }
        return doublesCourt?.serverIsTop
    }

    private func serveIndicatorOverlay(size: CGSize, triangleSize: CGFloat) -> some View {
        let y = keyPointDoublesTopRow.map {
            ScoreboardServeGeometry.doublesAnchorY(height: size.height, topRow: $0)
        } ?? size.height / 2
        return CenterLineServeIndicator(
            isLeftServing: store.state.servingSide == logicalSide(forScreen: .left),
            triangleSize: triangleSize,
            color: appearance.serverIndicatorColor,
            styleCode: appearance.styleProfileV2.serverIndicatorStyle ?? "arrow",
            gameType: ScoreboardStyleID(scoreCoreGameType: gameType).rawValue
        )
        .position(x: size.width / 2, y: y)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("rally_serving_indicator")
        .accessibilityValue(store.state.servingSide == logicalSide(forScreen: .left) ? "left" : "right")
    }

    // MARK: - Chrome

    private var isSpecialtyRallyRoom: Bool {
        store.collaborativeMode && [.pickleball, .pickleballDoubles, .foosball, .foosballDoubles].contains(gameType)
    }

    private var chromeOverlay: some View {
        ZStack {
            if isEditMode {
                ScoreboardEditDoneButton {
                    commitNamesIfNeeded()
                    isEditMode = false
                    VibrationManager.shared.vibrateMedium()
                }
            }
            if !isEditMode {
                VStack {
                    Spacer()
                    HStack {
                        chromeButton(systemName: "chevron.left", action: requestBack)
                            .padding(.leading, ScoreboardConstants.buttonPadding)
                            .padding(.bottom, ScoreboardConstants.buttonPadding)
                        Spacer()
                        if showsVolleyballWhistle {
                            Button {
                                VibrationManager.shared.vibrateMedium()
                                SoundManager.shared.playSound("whistle")
                                revealImmersiveChrome()
                            } label: {
                                Image("icon_3d_whistle")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 24, height: 24)
                                    .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                                    .background(Circle().fill(palette.chrome))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(NSLocalizedString("menu_whistle", comment: "Whistle")))
                            .accessibilityIdentifier("volleyball_whistle_button")
                            .padding(.bottom, ScoreboardConstants.buttonPadding)
                        }
                        chromeButton(systemName: "line.3.horizontal") {
                            VibrationManager.shared.vibrateMedium()
                            showMenu = true
                        }
                        .modifier(ScoreboardMenuVoiceStatus(
                            isEnabled: voiceAnnouncementEnabled
                                && VoiceAnnouncementSupport.isSupported(gameType)
                                && SportsVoiceSupport.isSupported
                        ))
                        .padding(.trailing, ScoreboardConstants.buttonPadding)
                        .padding(.bottom, ScoreboardConstants.buttonPadding)
                    }
                }
            }
        }
        .allowsHitTesting(true)
    }

    private var showsVolleyballWhistle: Bool {
        !store.state.finished && !linkScoringLocked && !isEditMode
            && [.volleyball, .beachVolleyball, .airVolleyball].contains(gameType)
    }

    private func chromeButton(
        systemName: String,
        background: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            action()
            revealImmersiveChrome()
        }) {
            Image(systemName: systemName)
                .font(.system(size: ScoreboardConstants.buttonIconSize))
                .foregroundColor(.white)
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(Circle().fill(background ?? palette.chrome))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(scoreboardChromeAccessibilityID(systemName))
        .modifier(ScoreboardBackButtonAccessibility(isBack: systemName == "chevron.left"))
    }

    private func scoreboardChromeAccessibilityID(_ systemName: String) -> String {
        switch systemName {
        case "chevron.left": ScoreboardConstants.backButtonAccessibilityID
        case "line.3.horizontal": "scoreboard_menu_button"
        default: "scoreboard_chrome_\(systemName.replacingOccurrences(of: ".", with: "_"))"
        }
    }

    /// 对齐安卓 S1DualSideScoreRouteScreen.supportsMatchTime：Rally 类项目中仅
    /// 乒乓球单打/毽球/壁球/排球/沙滩排球/气排球提供"显示/隐藏比赛时间"菜单项。
    private static func supportsMatchClockToggle(_ gameType: GameType) -> Bool {
        [.pingpong, .shuttlecock, .squash, .volleyball, .beachVolleyball, .airVolleyball]
            .contains(gameType)
    }

    private var menuItems: [ScoreboardMenuItem] {
        var extras: [ScoreboardMenuItem] = store.collaborativeMode || linkScoringLocked ? [] : [.editScore]
        extras.append(contentsOf: WatchLinkMenuSupport.extraItems(
            entryEnabled: AppFeatureFlags.watchLinkEntryEnabled,
            sessionId: watchSessionId
        ))
        if VoiceAnnouncementSupport.isSupported(gameType) {
            extras.append(
                ScoreboardMenuItem(
                    title: voiceAnnouncementEnabled
                        ? NSLocalizedString("voice_announcement_on", value: "语音：开", comment: "")
                        : NSLocalizedString("voice_announcement_off", value: "语音：关", comment: ""),
                    action: "voiceAnnouncement",
                    group: .sync,
                    icon: voiceAnnouncementEnabled ? "speaker.wave.2" : "speaker.slash",
                    keepDialogOpen: true
                )
            )
        }
        // 对齐安卓 S1DualSideScoreRouteScreen supportsMatchTime：乒乓球(单打)/毽球/壁球/三种排球
        // 的"显示/隐藏比赛时间"菜单项（双打不支持，与安卓一致）。
        if Self.supportsMatchClockToggle(appGameType) {
            let visible = matchClockSession?.isVisible ?? store.showMatchTimeEnabled
            extras.append(
                ScoreboardMenuItem(
                    // 开关类卡片恒定文案，状态交给颜色（对齐安卓 contentColor / 鸿蒙 activeColor）。
                    title: NSLocalizedString("scoreboard_match_time_menu", value: "时间显示", comment: ""),
                    action: "toggleMatchTime",
                    group: .sync,
                    icon: "clock",
                    keepDialogOpen: true,
                    activeColor: visible ? Theme.primary : nil
                )
            )
        }
        if gameType == .pingpongDoubles {
            let receiverShown = !appearance.styleProfileV2.serverIndicatorHidden
                && !appearance.styleProfileV2.receiverIndicatorHidden
            extras.append(
                ScoreboardMenuItem(
                    title: NSLocalizedString("scoreboard_style_receiver_indicator", value: "接发人标记", comment: ""),
                    action: "toggleReceiverIndicator",
                    group: .match,
                    iconAsset: receiverShown ? "ic_pingpong_paddle_menu_active" : "ic_pingpong_paddle_menu",
                    keepDialogOpen: true,
                    sortOrder: 40,
                    placeAtEnd: true
                )
            )
        }
        if [.pingpong, .pingpongDoubles].contains(gameType) {
            extras.append(contentsOf: pingPongAdministrativeMenuItems)
        }
        if isBadmintonGame {
            extras.append(contentsOf: badmintonAdministrativeMenuItems)
        }
        return ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: !isSpecialtyRallyRoom,
            showExchangeSide: store.collaborativeMode || watchSessionId != nil ||
                store.state.foosballEnds == nil || store.state.foosballEnds == .firstGame,
            showWhistle: !showsVolleyballWhistle,
            showScreenshot: true,
            showDisplaySettings: true,
            showSettleMatch: !store.collaborativeMode && (gameType == .foosball || gameType == .foosballDoubles),
            resetConfirming: menuConfirm.resetConfirming,
            exchangeConfirming: menuConfirm.exchangeConfirming,
            finishConfirming: menuConfirm.finishConfirming,
            settleConfirming: menuConfirm.settleConfirming,
            scoringEnabled: !linkScoringLocked,
            extraItems: extras
        ).filter { item in
            if store.collaborativeMode, ["undo", "reset"].contains(item.action) { return false }
            return watchSessionId == nil || item.action != "reset"
        }
    }

    private func handleMenuAction(_ action: String) {
        if linkScoringLocked,
           !ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked(action) {
            showToast(NSLocalizedString("linked_score_phone_follower", value: "当前由手表计分", comment: ""))
            return
        }
        menuConfirm.prepareForMenuTap(action)
        switch action {
        case "edit":
            guard !store.collaborativeMode, !isEditMode else { return }
            showMenu = false
            syncEditNamesFromState()
            isEditMode = true
        case "undo":
            performUndo()
        case ScoreboardMenuActionID.exchangeSide.rawValue:
            if menuConfirm.armOrConfirm(.exchangeSide) {
                dispatch(.exchangeSides)
            } else {
                showToast(ScoreboardMenuConfirmAction.exchangeSide.localizedToast)
            }
        case "reset":
            guard watchSessionId == nil else { return }
            if menuConfirm.armOrConfirm(.reset) {
                cancelTerminalSetPresentation()
                showGameOverDialog = false
                dispatch(.reset)
                showToast(NSLocalizedString("has_been_reset", value: "已重置", comment: ""))
                showMenu = false
            } else {
                showToast(ScoreboardMenuConfirmAction.reset.localizedToast)
            }
        case "endGame":
            showMenu = false
            showMatchEndDialog = true
        case "settleMatch":
            if menuConfirm.armOrConfirm(.settleMatch) {
                finishMatch()
                showMenu = false
            } else {
                showToast(ScoreboardMenuConfirmAction.settleMatch.localizedToast)
            }
        case "displaySettings":
            showMenu = false
            // 白名单项目打开新样式编辑器（对齐安卓 useStyleEditLabel 分叉）。
            if !styleEditorEntry.handleDisplaySettings(
                styleID: typographySession.styleID,
                typographySession: typographySession
            ) {
                showDisplaySettings = true
            }
        case "usageHint":
            showMenu = false
            activeUsageHintCoordinator?.presentFromMenu()
        case "voiceAnnouncement":
            guard SportsVoiceSupport.isSupported else { return }
            if !voiceAnnouncementEnabled, !ScoreVoiceAnnouncer.shared.prepareToEnable() { return }
            voiceAnnouncementEnabled.toggle()
            store.setVoiceAnnouncementEnabled(voiceAnnouncementEnabled)
            if voiceAnnouncementEnabled {
                speakOpeningAnnouncementIfNeeded()
            } else {
                cancelPendingOpeningAnnouncement()
                ScoreVoiceAnnouncer.shared.stop()
            }
        case "pingpongPause":
            showPingPongPauseDialog = true
        case "pingpongCards":
            showPingPongCardsDialog = true
        case "bd_cards":
            // 对齐安卓：休息/医疗中断期间不弹出判罚面板。
            guard officialBreakSession.state == nil else { break }
            badmintonMisconductSide = nil
            badmintonMisconductKind = nil
            showBadmintonMisconductDialog = true
        case "bd_medical":
            // 医疗中断 = 无时限正计时（从 00:00 起、不自动结束），只能手动「继续」恢复。
            guard officialBreakSession.state == nil else { break }
            startOfficialBreak(
                sport: .badminton,
                kind: .medical,
                durationSeconds: 0,
                afterAction: .none,
                title: NSLocalizedString("medical_break", value: "医疗中断", comment: ""),
                requiresPreference: false,
                countUp: true
            )
        case "toggleMatchTime":
            guard let session = matchClockSession else { break }
            // 菜单保持打开（keepDialogOpen）：就地切换 + toast 提示当前状态。
            session.isVisible.toggle()
            PreferencesManager.shared.setScoreboardMatchTimeVisible(session.isVisible, for: appGameType)
            showToast(NSLocalizedString(
                session.isVisible ? "scoreboard_match_time_shown_toast" : "scoreboard_match_time_hidden_toast",
                value: session.isVisible ? "已显示比赛时间" : "已隐藏比赛时间",
                comment: ""
            ))
        case "toggleReceiverIndicator":
            guard gameType == .pingpongDoubles else { break }
            var profile = appearance.styleProfileV2
            profile.receiverIndicatorHidden.toggle()
            preferences.setScoreboardStyleProfileV2(profile, for: ScoreboardStyleID(scoreCoreGameType: gameType))
            showToast(NSLocalizedString(
                profile.receiverIndicatorHidden ? "receiver_indicator_hidden_toast" : "receiver_indicator_shown_toast",
                value: profile.receiverIndicatorHidden ? "已隐藏接发人标记" : "已显示接发人标记",
                comment: ""
            ))
        case "resync":
            watchLinkService.requestScoreResync()
            showMenu = false
        case "endLink":
            if let id = watchSessionId {
                if let update = watchLinkService.latestRemoteSnapshot { applyLinkedUpdate(update) }
                detachedLinkedFinishedRecordID = store.state.finished ? watchLinkService.finishedRecordId : nil
                watchLinkService.leaveSession(id)
                watchSessionId = nil
                store.continueStandaloneFromLink()
            }
            showMenu = false
        default:
            break
        }
    }

    private var officialBreakSupported: Bool {
        [
            .badminton, .badmintonDoubles,
            .pingpong, .pingpongDoubles,
            .pickleball, .pickleballDoubles,
            .squash, .shuttlecock
        ].contains(gameType)
    }

    private func startOfficialBreak(
        sport: OfficialBreakSport,
        kind: OfficialBreakKind,
        durationSeconds: Int,
        afterAction: OfficialBreakAfterAction,
        source: OfficialBreakSource = .official,
        subjectName: String? = nil,
        title: String? = nil,
        requiresPreference: Bool = true,
        countUp: Bool = false
    ) {
        guard (!requiresPreference || preferences.officialBreaksEnabled),
              officialBreakSession.state == nil else { return }
        officialBreakSession.begin(
            sport: sport,
            kind: kind,
            durationSeconds: durationSeconds,
            source: source,
            afterAction: afterAction,
            subjectName: subjectName,
            title: title,
            nowMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000),
            countUp: countUp
        )
        store.setScoreInputFrozen(true)
        if sendScoreboardIntent(.setOfficialBreakState(officialBreakSession.state)) {
            speakOfficialBreakCue(.start)
        }
    }

    private func completeOfficialBreak(_ action: OfficialBreakAfterAction) {
        // Scoring reducers emit completion after advancing the period/court;
        // consume the deferred action without applying the transition twice.
        _ = action
        officialBreakSession = OfficialBreakSession()
        store.setScoreInputFrozen(false)
        if terminalSetPresentation != nil {
            cancelTerminalSetPresentation()
            publishCurrentRallyState()
        }
        sendScoreboardIntent(.setOfficialBreakState(nil))
    }

    private func syncOfficialBreakFromState(_ remoteBreak: OfficialBreakState?) {
        guard officialBreakSupported,
              let replacement = CourtBreakRestoration.replacement(
                for: officialBreakSession.state,
                from: remoteBreak
              ) else { return }
        officialBreakSession = replacement
        store.setScoreInputFrozen(replacement.inputFrozen)
    }

    private func cancelOfficialBreak() {
        officialBreakSession = OfficialBreakSession()
        store.setScoreInputFrozen(false)
        sendScoreboardIntent(.setOfficialBreakState(nil))
        performUndo()
    }

    private func speakOfficialBreakCue(_ cue: OfficialBreakCue) {
        guard voiceAnnouncementEnabled,
              let breakState = officialBreakSession.state,
              OfficialBreakVoicePolicy.shouldSpeak(
                gameType: gameType,
                cue: cue,
                state: breakState,
                officialBreaksEnabled: preferences.officialBreaksEnabled
              ),
              let payload = OfficialBreakVoiceMapper.payload(
                gameType: gameType,
                cue: cue,
                state: breakState,
                leftName: store.state.leftName,
                rightName: store.state.rightName,
                leftScore: store.state.leftPoints,
                rightScore: store.state.rightPoints,
                servingSide: store.state.servingSide,
                serverName: store.state.doubles?.serverName,
                serverNumber: store.state.rules.useRallyScoring ? nil : store.state.doubles?.pickleballServerNumber,
                currentSet: store.state.currentSet
              ) else { return }
        ScoreVoiceAnnouncer.shared.speak(payload)
    }

    private var pingPongAdministrativeMenuItems: [ScoreboardMenuItem] {
        [
            ScoreboardMenuItem(
                title: NSLocalizedString("timeout", value: "暂停", comment: ""),
                action: "pingpongPause",
                group: .match,
                icon: "pause",
                sortOrder: 20
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("tool_red_yellow_card", value: "红黄牌", comment: ""),
                action: "pingpongCards",
                group: .match,
                iconAsset: AppCatalogIconAssets.tool("red_yellow_card"),
                sortOrder: 30
            )
        ]
    }

    private func pingPongTimeoutAvailable(side: MatchSide) -> Bool {
        !store.state.pingPongAdministrativeStatus(for: side).timeoutUsed
    }

    private func pingPongAdministrativeChoiceTitle(
        _ type: PingPongAdministrativeActionType,
        side: MatchSide
    ) -> String {
        let action: String = switch type {
        case .timeout: NSLocalizedString("timeout", value: "暂停", comment: "")
        case .medicalTimeout: NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
        case .yellowCard: NSLocalizedString("yellow_card", value: "黄牌", comment: "")
        case .redCard: NSLocalizedString("red_card", value: "红牌", comment: "")
        case .forfeit: NSLocalizedString("confirm_forfeit", value: "确认判负", comment: "")
        }
        let name = side == .left ? store.state.leftName : store.state.rightName
        return "\(name) · \(action)"
    }

    private var pingPongAdministrativeMarkerOverlay: some View {
        RallyAdministrativeMarkers(frames: courtFrames) { side, alignment in
            TableTennisAdministrativeCards(status: pingPongMarkerStatus(forScreen: side), alignment: alignment)
        }
    }

    private func pingPongMarkerStatus(forScreen screenSide: MatchSide) -> TableTennisAdministrativeMarkerStatus {
        let logicalSide = TeamScreenLayout(sidesSwapped: store.state.sidesSwapped).engineSide(onScreen: screenSide)
        let status = store.state.pingPongAdministrativeStatus(for: logicalSide)
        return .init(
            timeoutUsed: status.timeoutUsed,
            hasYellowCard: status.hasYellowCard,
            redCardCount: status.redCardCount
        )
    }

    private func selectPingPongPenaltySide(_ side: MatchSide) {
        pingPongPenaltySelectedSide = side
        showPingPongCardsDialog = false
        if store.state.pingPongPenaltyStage(for: side) == .report {
            VibrationManager.shared.vibrateLight()
            DispatchQueue.main.async { showPingPongPenaltyConfirmation = true }
        } else {
            confirmPingPongPenalty()
        }
    }

    private var pingPongPenaltyConfirmationTitle: String {
        guard let side = pingPongPenaltySelectedSide else { return "" }
        let name = side == .left ? store.state.leftName : store.state.rightName
        return "\(name) · \(pingPongPenaltyActionDescription(for: side))"
    }

    private var pingPongPenaltyConfirmButtonTitle: String {
        guard let side = pingPongPenaltySelectedSide else {
            return NSLocalizedString("confirm", value: "确认", comment: "")
        }
        return store.state.pingPongPenaltyStage(for: side) == .report
            ? NSLocalizedString("confirm_forfeit", value: "确认判负", comment: "")
            : NSLocalizedString("confirm", value: "确认", comment: "")
    }

    private var pingPongPenaltyConfirmationRole: ButtonRole? {
        guard let side = pingPongPenaltySelectedSide,
              store.state.pingPongPenaltyStage(for: side) == .report else { return nil }
        return .destructive
    }

    private func pingPongPenaltyActionDescription(for side: MatchSide) -> String {
        switch store.state.pingPongPenaltyStage(for: side) {
        case .yellow:
            return NSLocalizedString("yellow_card", value: "黄牌", comment: "")
        case .firstRed:
            return NSLocalizedString("first_red_penalty", value: "黄红牌，对手 +1", comment: "")
        case .secondRed:
            return NSLocalizedString("second_red_penalty", value: "第二张红牌，对手 +2", comment: "")
        case .report:
            return NSLocalizedString("report_referee_forfeit", value: "报告裁判并确认判负", comment: "")
        }
    }

    private func confirmPingPongPenalty() {
        guard let side = pingPongPenaltySelectedSide else { return }
        let stage = store.state.pingPongPenaltyStage(for: side)
        pingPongPenaltySelectedSide = nil
        if let actionType = stage.administrativeActionType {
            VibrationManager.shared.vibrateMedium()
            dispatch(.pingPongAdministrativeAction(type: actionType, side: side))
        } else {
            VibrationManager.shared.vibrateHeavy()
            dispatch(.pingPongForfeit(side: side))
        }
    }

    // MARK: - 羽毛球判罚（红黄牌/取消资格）+ 医疗中断

    private var isBadmintonGame: Bool {
        [.badminton, .badmintonDoubles].contains(gameType)
    }

    private var badmintonAdministrativeMenuItems: [ScoreboardMenuItem] {
        [
            ScoreboardMenuItem(
                title: NSLocalizedString("medical_break", value: "医疗中断", comment: ""),
                action: "bd_medical",
                group: .match,
                icon: "plus",
                sortOrder: 25
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("tool_red_yellow_card", value: "红黄牌", comment: ""),
                action: "bd_cards",
                group: .match,
                iconAsset: AppCatalogIconAssets.tool("red_yellow_card"),
                sortOrder: 30
            )
        ]
    }

    /// 中央小卡标记：黄牌累计张数 + 红牌 + 取消资格（黑卡），对齐安卓 resolveBadmintonMarkerStates。
    private var badmintonMisconductMarkerOverlay: some View {
        RallyAdministrativeMarkers(frames: courtFrames) { side, alignment in
            BadmintonMisconductCards(status: badmintonMarkerStatus(forScreen: side), alignment: alignment)
        }
    }

    private func badmintonMarkerStatus(forScreen screenSide: MatchSide) -> BadmintonMisconductMarkerStatus {
        let logicalSide = TeamScreenLayout(sidesSwapped: store.state.sidesSwapped).engineSide(onScreen: screenSide)
        let status = store.state.badmintonMisconductStatus(for: logicalSide)
        return .init(
            yellowCount: status.yellowCount,
            redCount: status.redCount,
            disqualified: status.disqualified
        )
    }

    private func closeBadmintonMisconduct() {
        showBadmintonMisconductDialog = false
        badmintonMisconductSide = nil
        badmintonMisconductKind = nil
        showBadmintonDisqualifyConfirmation = false
    }

    /// 确认判罚：取消资格需二次确认，其余直接落牌。
    private func confirmBadmintonMisconduct() {
        guard let side = badmintonMisconductSide, let kind = badmintonMisconductKind else { return }
        if kind == .disqualify {
            VibrationManager.shared.vibrateLight()
            showBadmintonDisqualifyConfirmation = true
            return
        }
        VibrationManager.shared.vibrateMedium()
        dispatch(.badmintonMisconduct(side: side, kind: kind))
        closeBadmintonMisconduct()
    }

    private func confirmBadmintonDisqualify() {
        guard let side = badmintonMisconductSide else { return }
        showBadmintonDisqualifyConfirmation = false
        VibrationManager.shared.vibrateHeavy()
        dispatch(.badmintonMisconduct(side: side, kind: .disqualify))
        closeBadmintonMisconduct()
    }

    private var badmintonDisqualifyConfirmName: String? {
        guard let side = badmintonMisconductSide else { return nil }
        return side == .left ? store.state.leftName : store.state.rightName
    }

    private var badmintonDisqualifyConfirmTitle: String {
        badmintonDisqualifyConfirmName ?? ""
    }

    private var badmintonDisqualifyConfirmMessage: String {
        String(
            format: NSLocalizedString(
                "tt_forfeit_confirm_message",
                value: "确认判 %@ 负？对方将直接赢得整场比赛。",
                comment: ""
            ),
            badmintonDisqualifyConfirmName ?? ""
        )
    }

    // MARK: - Multipliers / chrome state

    private var typographyPreference: ScoreboardTypographyPreference {
        typographySession.effectivePreference
    }

    private var isStyleEditing: Bool { styleEditorEntry.isEditing }

    private var isImmersiveBlocked: Bool {
        needsFoosballEnds || showMenu || showDisplaySettings || showPingPongPauseDialog || showPingPongCardsDialog
            || showPingPongPenaltyConfirmation || isEditMode || isStyleEditing
    }

    private var shouldShowChrome: Bool {
        !openingCourtLocked
            && immersiveChrome.shouldShowChrome(
                immersiveMode: appearance.immersiveMode,
                blocked: isEditMode || showDisplaySettings || showMenu,
                hiddenByStyleEditor: isStyleEditing
            )
    }

    private func revealImmersiveChrome() {
        immersiveChrome.reveal(
            immersiveMode: appearance.immersiveMode,
            blocked: isImmersiveBlocked,
            exitDeadline: exitGuard.deadline
        ) {
            !appearance.immersiveMode || isImmersiveBlocked || exitGuard.isArmed()
        }
    }

    private func updateImmersiveForBlocking() {
        immersiveChrome.updateForBlocking(
            immersiveMode: appearance.immersiveMode,
            blocked: isImmersiveBlocked,
            exitDeadline: exitGuard.deadline
        ) {
            !appearance.immersiveMode || isImmersiveBlocked || exitGuard.isArmed()
        }
    }

    private var appGameType: GameType {
        switch gameType {
        case .pingpong, .pingpongDoubles: .pingpong
        case .badminton, .badmintonDoubles: .badminton
        case .tennis, .tennisDoubles: .tennis
        case .pickleball, .pickleballDoubles: .pickleball
        case .volleyball: .volleyball
        case .airVolleyball: .airVolleyball
        case .beachVolleyball: .beachVolleyball
        case .foosball, .foosballDoubles: .foosball
        case .shuttlecock: .shuttlecock
        case .squash: .squash
        default: .simpleScore
        }
    }

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: {
                let leftSide = logicalSide(forScreen: .left)
                let rightSide = logicalSide(forScreen: .right)
                var compact = LocalScoreboardDisplayState(
                    gameID: store.gameType.rawValue,
                    title: photoTitle,
                    leftName: leftSide == .left ? store.state.leftName : store.state.rightName,
                    rightName: rightSide == .left ? store.state.leftName : store.state.rightName,
                    leftScore: "\(leftSide == .left ? store.state.leftPoints : store.state.rightPoints)",
                    rightScore: "\(rightSide == .left ? store.state.leftPoints : store.state.rightPoints)",
                    leftDetail: String.localizedStringWithFormat(NSLocalizedString("sync_sets_format", value: "%d 局", comment: ""), leftSide == .left ? store.state.leftSets : store.state.rightSets),
                    rightDetail: String.localizedStringWithFormat(NSLocalizedString("sync_sets_format", value: "%d 局", comment: ""), rightSide == .left ? store.state.leftSets : store.state.rightSets),
                    themeID: appearance.theme.rawValue,
                    fontID: typographyPreference.font.rawValue,
                    scoreMultiplier: typographyPreference.scoreMultiplier,
                    nameMultiplier: typographyPreference.nameMultiplier,
                    secondaryMultiplier: typographyPreference.secondaryMultiplier,
                    finished: store.state.finished,
                    keyPoint: LocalScoreboardKeyPoint.syncValue(
                        LocalScoreboardKeyPoint(
                            status: KeyPointResolver.rally(state: store.state),
                            sidesSwapped: store.state.sidesSwapped
                        ),
                        finished: store.state.finished,
                        isEditing: isEditMode
                    ),
                    revision: 0,
                    leftSets: leftSide == .left ? store.state.leftSets : store.state.rightSets,
                    rightSets: rightSide == .left ? store.state.leftSets : store.state.rightSets
                )
                let teamCourtNames = RallyDisplayProjectionResolver.teamCourtRoster(
                    gameType: gameType,
                    state: store.state
                )
                let layout: ScoreboardDisplayLayoutKind = teamCourtNames != nil
                    ? .teamCourt
                    : (isDoubles ? .doublesCourt : .twoSide)
                let displayPlayers = layout == .doublesCourt
                    ? doublesCourt?.displayPlayers(gameType: gameType, editing: isEditMode)
                    : nil
                var sportState: [String: ScoreboardDisplayValue] = [
                    "team0ScreenSide": .string(store.state.sidesSwapped ? "right" : "left"),
                    "servingSide": .string(store.state.servingSide == leftSide ? "left" : "right"),
                    "servingTeam": .string(store.state.servingSide == .left ? "team_0" : "team_1"),
                    "resultScoreLevel": .string(store.state.rules.maxSets == 1 ? "score" : "sets")
                ]
                // order 是本帧发出的玩家下标，匹克球交换同伴或换边后不一定等于逻辑名册下标。
                if gameType != .foosballDoubles, let server = displayPlayers?.first(where: { $0.isServer == true }) {
                    sportState["serverSlotIndex"] = .integer(server.order)
                }
                if gameType == .pingpongDoubles, let doubles = store.state.doubles {
                    sportState["receiverSlotIndex"] = .integer(doubles.receiverSlotIndex)
                }
                if [.pingpong, .pingpongDoubles].contains(gameType) {
                    let team0Status = store.state.pingPongAdministrativeStatus(for: .left)
                    let team1Status = store.state.pingPongAdministrativeStatus(for: .right)
                    sportState.merge([
                        "tableTennisTeam0TimeoutUsed": .boolean(team0Status.timeoutUsed),
                        "tableTennisTeam0Yellow": .boolean(team0Status.hasYellowCard),
                        "tableTennisTeam0RedCount": .integer(team0Status.redCardCount),
                        "tableTennisTeam1TimeoutUsed": .boolean(team1Status.timeoutUsed),
                        "tableTennisTeam1Yellow": .boolean(team1Status.hasYellowCard),
                        "tableTennisTeam1RedCount": .integer(team1Status.redCardCount)
                    ]) { _, new in new }
                }
                if isBadmintonGame {
                    // 对齐安卓 BadmintonDisplayKeys：逻辑队 0=红/1=蓝，键名逐字一致。
                    let team0Misconduct = store.state.badmintonMisconductStatus(for: .left)
                    let team1Misconduct = store.state.badmintonMisconductStatus(for: .right)
                    sportState.merge([
                        "badmintonTeam0YellowCount": .integer(team0Misconduct.yellowCount),
                        "badmintonTeam0RedCount": .integer(team0Misconduct.redCount),
                        "badmintonTeam0Disqualified": .boolean(team0Misconduct.disqualified),
                        "badmintonTeam1YellowCount": .integer(team1Misconduct.yellowCount),
                        "badmintonTeam1RedCount": .integer(team1Misconduct.redCount),
                        "badmintonTeam1Disqualified": .boolean(team1Misconduct.disqualified)
                    ]) { _, new in new }
                }
                if let teamCourtNames {
                    sportState["competitionFormat"] = .string("team")
                    sportState["teamCourtPlayers"] = .strings(teamCourtNames)
                }
                compact.externalState = ScoreboardDisplayState.enriched(
                    compact: compact,
                    layoutKind: layout,
                    players: displayPlayers,
                    sportState: sportState,
                    rest: (store.volleyballRest ?? officialBreakSession.state).map(ScoreboardDisplayRest.init)
                )
                if store.state.finished,
                   store.state.pingPongForfeitSide != nil,
                   let winnerSide = RallyFinishedScorePresentation.winnerSide(for: store.state),
                   var result = compact.externalState?.result {
                    result.winnerID = winnerSide == .left ? "team_0" : "team_1"
                    compact.externalState?.result = result
                }
                compact.externalState?.appearance = .init(
                    snapshot: appearance,
                    fontCode: typographyPreference.font.rawValue
                )
                compact.externalState?.appearance.fontSizeMultipliers = typographyPreference.resolvedElementMultipliers
                return compact
            },
            handleIntent: { intent in
                guard LocalScoreboardMutationPolicy.allowsMutation(
                    isEditing: isEditMode,
                    finished: store.state.finished,
                    scoringLocked: scoringLocked
                ) else { return }
                switch intent {
                case .addLeft: dispatch(.pointWon(logicalSide(forScreen: .left)))
                case .addRight: dispatch(.pointWon(logicalSide(forScreen: .right)))
                case .subtractLeft:
                    guard let side = rallyLocalSubtractSide(
                        onScreen: .left,
                        state: store.state,
                        presentedSidesSwapped: terminalSetPresentation?.sidesSwapped
                    ) else { return }
                    dispatch(.adjustPoints(side: side, delta: -1))
                case .subtractRight:
                    guard let side = rallyLocalSubtractSide(
                        onScreen: .right,
                        state: store.state,
                        presentedSidesSwapped: terminalSetPresentation?.sidesSwapped
                    ) else { return }
                    dispatch(.adjustPoints(side: side, delta: -1))
                case .undo:
                    performUndo()
                case .exchangeSides: dispatch(.exchangeSides)
                case .requestSnapshot: break
                }
            }
        )
    }

    private var screenLayout: TeamScreenLayout {
        TeamScreenLayout(sidesSwapped: terminalSetPresentation?.sidesSwapped ?? store.state.sidesSwapped)
    }

    private func logicalSide(forScreen side: MatchSide) -> MatchSide {
        screenLayout.engineSide(onScreen: side)
    }

    private func requestBack() {
        if pendingTimeout != nil { pendingTimeout = nil; return }
        if isCoScoringBoard {
            onNavigationBack?()
            return
        }
        if !exitGuard.armOrConfirm() {
            showToast(ScoreboardDoubleBackExitGuard.localizedPrompt)
            VibrationManager.shared.vibrateHeavy()
            revealImmersiveChrome()
            return
        }
        back()
    }

    private func back() {
        cancelTerminalSetPresentation()
        store.flush(completion: exitAfterMatchEnd)
    }

    private func finishMatch(early: Bool = false) {
        if early {
            store.requestEarlyFinish()
        } else {
            store.clearEarlyFinishRequest()
        }
        dispatch(.finish)
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        store.collaborativeMode || watchSessionId != nil || linkScoringLocked
    }

    private var matchEndKind: MatchEndKind {
        matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: appGameType)
    }

    private var matchEndHasProgress: Bool {
        store.hasMatchProgress
    }

    /// 目标制带局分项目（羽毛球/乒乓球/匹克球/排球等）的当前局分，按屏幕左–右顺序传入，换边后随之适配。
    private var matchEndScreenSetScores: (left: Int, right: Int)? {
        guard matchEndKind == .target, store.state.rules.maxSets > 0 else { return nil }
        let leftSide = logicalSide(forScreen: .left)
        return (displayedSets(for: leftSide), displayedSets(for: leftSide.opposite))
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            finishMatch(early: !matchEndLinkedLocked)
        case .pause:
            showMenu = false
            store.pauseForExit(onPaused: {
                suppressExitSnapshot = true
                exitAfterMatchEnd()
            }, onError: showToast)
        case .discard:
            showMenu = false
            suppressExitSnapshot = true
            store.discardForExit(onDiscarded: exitAfterMatchEnd) { message in
                suppressExitSnapshot = false
                showToast(message)
            }
        case .saveCompleted:
            break
        }
    }

    private func exitAfterMatchEnd() {
        if let id = watchSessionId {
            watchLinkService.leaveSessionIfMatchFinished(id)
        }
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    private func adjustPointsInEdit(side: MatchSide, delta: Int) {
        if delta < 0 {
            dispatch(.adjustPoints(side: side, delta: delta))
            return
        }
        let current = side == .left ? store.state.leftPoints : store.state.rightPoints
        let opponent = side == .left ? store.state.rightPoints : store.state.leftPoints
        guard store.state.rules.allowsPointAdjustment(
            currentScore: current,
            opponentScore: opponent,
            setNumber: store.state.currentSet,
            delta: delta
        ) else {
            showToast(NSLocalizedString("scoreboard_main_score_overflow", value: "大分超限", comment: ""))
            return
        }
        dispatch(.adjustPoints(side: side, delta: delta))
    }

    private func adjustSetsInEdit(side: MatchSide, delta: Int) {
        if delta < 0 {
            dispatch(.adjustSets(side: side, delta: delta))
            return
        }
        let left = store.state.leftSets + (side == .left ? delta : 0)
        let right = store.state.rightSets + (side == .right ? delta : 0)
        guard store.state.rules.matchCompletionMode.allowsSetScore(
            maxSets: store.state.rules.maxSets,
            leftSets: left,
            rightSets: right
        ) else {
            showToast(NSLocalizedString("scoreboard_set_score_overflow", value: "局分超限", comment: ""))
            return
        }
        dispatch(.adjustSets(side: side, delta: delta))
    }

    private func dispatch(
        _ intent: RallyMatchIntent,
        onApplied: (() -> Void)? = nil
    ) {
        guard !openingCourtLocked else { return }
        guard !scoringLocked else { return }
        switch intent {
        case .pointWon:
            cancelPendingOpeningAnnouncement()
        case .adjustPoints, .adjustSets, .exchangeSides, .reset:
            cancelPendingOpeningAnnouncement()
            ScoreVoiceAnnouncer.shared.cancelPendingScore()
        default:
            break
        }
        sendScoreboardIntent(intent, onTransition: { before, after, events in
            handleVoiceAnnouncement(before: before, after: after, events: events)
            handleEvents(events, before: before, after: after)
            onApplied?()
        })
    }

    @discardableResult
    private func sendScoreboardIntent(
        _ intent: RallyMatchIntent,
        onTransition: ((RallyMatchState, RallyMatchState, [RallyMatchEvent]) -> Void)? = nil
    ) -> Bool {
        guard let watchSessionId else {
            store.send(intent, onTransition: { before, after, events in
                onTransition?(before, after, events)
            })
            return true
        }
        let linkedIntent: LinkedScoreboardIntent = switch intent {
        case .finish: .finish
        default: .rally(intent)
        }
        do {
            guard let (before, after, update, timestamp) = try watchLinkService.submitCourtIntent(
                linkedIntent,
                sessionId: watchSessionId,
                checkpointState: { snapshot in
                    guard case .rally(let state) = snapshot else { return nil }
                    return state
                },
                projection: \.rallyState,
                onRejected: { before in
                    if case .setOfficialBreakState = intent { syncOfficialBreakFromState(before.officialBreakState) }
                }
            ) else { return false }
            guard store.applyCourtUpdate(
                update, state: after, installFreshStore: installFreshMatchStore
            ) else { return false }
            // The sequencer owns the state. Replay just the transition effects needed by this view.
            let transition = RallyMatchReducer().reduce(state: before, intent: intent, at: timestamp)
            onTransition?(before, after, transition.events)
            return true
        } catch {
            if case .setOfficialBreakState = intent { syncOfficialBreakFromState(store.state.officialBreakState) }
            showLinkedScoreSubmissionFailure()
            return false
        }
    }

    private func applyLinkedUpdate(_ update: PhoneWatchLinkService.LinkedSnapshotUpdate, startsNewMatch: Bool = false) {
        guard update.sessionId == watchSessionId, let state = update.snapshot.rallyState else { return }
        store.applyCourtUpdate(
            update, state: state, startsNewMatch: startsNewMatch, installFreshStore: installFreshMatchStore
        ) {
            cancelTerminalSetPresentation()
            showGameOverDialog = state.finished
            syncOfficialBreakFromState(state.finished ? nil : state.officialBreakState)
        }
    }

    private func showLinkedScoreSubmissionFailure() {
        showToast(NSLocalizedString(
            "scoreboard_save_failed",
            value: "保存失败，请稍后重试",
            comment: "Scoreboard persistence failed"
        ))
    }

    private func handleEvents(
        _ events: [RallyMatchEvent],
        before: RallyMatchState,
        after: RallyMatchState
    ) {
        var setToast: String?
        var sideToast: String?
        var matchFinished = false
        var terminalScore: (left: Int, right: Int)?

        for event in events {
            switch event {
            case .setCompleted(let winner, let setNumber, let leftPoints, let rightPoints, _, _):
                terminalScore = (leftPoints, rightPoints)
                let winnerName = winner == .left ? after.leftName : after.rightName
                setToast = String(
                    format: NSLocalizedString("set_ended_winner", value: "第%d局结束，%@获胜，比分 %d-%d", comment: ""),
                    setNumber,
                    winnerName,
                    leftPoints,
                    rightPoints
                )
            case .sidesExchanged:
                sideToast = NSLocalizedString("change_sides", value: "换边", comment: "")
            case .sidesExchangeReminder:
                sideToast = NSLocalizedString("please_change_sides_manually", value: "请手动换边", comment: "")
            case .matchFinished:
                matchFinished = true
            case .pointScored, .pointsAdjusted, .sideOut, .pickleballSecondServer:
                break
            case .pingPongAdministrativeAction(let action):
                let label: String
                switch action.type {
                case .timeout: label = NSLocalizedString("timeout", value: "暂停", comment: "")
                case .medicalTimeout: label = NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
                case .yellowCard: label = NSLocalizedString("yellow_card", value: "黄牌", comment: "")
                case .redCard: label = NSLocalizedString("red_card", value: "红牌", comment: "")
                case .forfeit: label = NSLocalizedString("confirm_forfeit", value: "确认判负", comment: "")
                }
                sideToast = label
                if action.type == .timeout || action.type == .medicalTimeout {
                    let subjectName = action.side == .left ? store.state.leftName : store.state.rightName
                    startOfficialBreak(
                        sport: .pingpong,
                        kind: action.type == .timeout ? .timeout : .medical,
                        durationSeconds: action.type == .timeout ? 60 : 600,
                        afterAction: .none,
                        source: .administrative,
                        subjectName: subjectName,
                        title: pingPongAdministrativeChoiceTitle(action.type, side: action.side),
                        requiresPreference: false
                    )
                }
            case .badmintonMisconduct(let action):
                // 对齐安卓：判罚出示后以卡种作即时提示（取消资格随后走判负完赛弹窗）。
                sideToast = BadmintonMisconductDialog.label(for: action.kind)
            case .officialBreakChanged:
                break
            case .matchReset:
                didSpeakOpeningAnnouncement = false
                speakOpeningAnnouncementIfNeeded()
            }
        }

        if preferences.officialBreaksEnabled, officialBreakSession.state == nil {
            let completedSet = events.contains { event in
                if case .setCompleted = event { return true }
                return false
            }
            if completedSet, !matchFinished {
                switch gameType {
                case .badminton, .badmintonDoubles:
                    startOfficialBreak(sport: .badminton, kind: .gameBreak, durationSeconds: 120, afterAction: .advanceAndExchange)
                case .pingpong, .pingpongDoubles:
                    startOfficialBreak(sport: .pingpong, kind: .gameBreak, durationSeconds: 60, afterAction: .advanceAndExchange)
                case .pickleball, .pickleballDoubles:
                    startOfficialBreak(sport: .pickleball, kind: .gameBreak, durationSeconds: 120, afterAction: .advanceAndExchange)
                case .squash:
                    startOfficialBreak(sport: .squash, kind: .gameBreak, durationSeconds: 90, afterAction: .advancePeriod)
                case .shuttlecock:
                    startOfficialBreak(sport: .shuttlecock, kind: .gameBreak, durationSeconds: 60, afterAction: .advanceAndExchange)
                default: break
                }
            } else if events.contains(where: { event in
                if case .pointScored = event { return true }
                return false
            }) {
                let midpoint = max(1, (after.rules.target(for: after.currentSet) + 1) / 2)
                let reachedMidpoint = max(after.leftPoints, after.rightPoints) == midpoint
                    && max(before.leftPoints, before.rightPoints) < midpoint
                if reachedMidpoint, [.badminton, .badmintonDoubles].contains(gameType) {
                    let action: OfficialBreakAfterAction = after.currentSet == after.rules.maxSets
                        ? .exchangeSides
                        : .none
                    startOfficialBreak(sport: .badminton, kind: .midGame, durationSeconds: 60, afterAction: action)
                } else if reachedMidpoint,
                          [.pickleball, .pickleballDoubles].contains(gameType),
                          after.currentSet == after.rules.maxSets {
                    startOfficialBreak(sport: .pickleball, kind: .midGame, durationSeconds: 60, afterAction: .exchangeSides)
                }
            }
        }

        if let terminalScore {
            beginTerminalSetPresentation(
                score: terminalScore,
                previousState: before,
                setToast: setToast,
                sideToast: sideToast,
                matchFinished: matchFinished
            )
        } else if let sideToast {
            showToast(sideToast)
            if matchFinished {
                showGameOverDialog = true
            }
        } else if matchFinished {
            showGameOverDialog = true
        }
    }

    private func beginTerminalSetPresentation(
        score: (left: Int, right: Int),
        previousState: RallyMatchState,
        setToast: String?,
        sideToast: String?,
        matchFinished: Bool
    ) {
        let presentation = RallyTerminalSetPresentation(
            leftPoints: score.left,
            rightPoints: score.right,
            leftSets: previousState.leftSets,
            rightSets: previousState.rightSets,
            sidesSwapped: previousState.sidesSwapped
        )
        terminalHold.begin(presentation) {
            publishCurrentRallyState()
            // 首局换边确认框和完赛结果面板都不叠加局末提示。
            if !matchFinished && !needsFoosballEnds {
                if let setToast {
                    showToast(setToast)
                }
                if let sideToast {
                    showToast(sideToast)
                }
            }
            if matchFinished {
                showGameOverDialog = true
            }
        }
    }

    private func displayedPoints(for side: MatchSide) -> Int {
        if let terminalSetPresentation {
            return side == .left ? terminalSetPresentation.leftPoints : terminalSetPresentation.rightPoints
        }
        return side == .left ? store.state.leftPoints : store.state.rightPoints
    }

    private func displayedSets(for side: MatchSide) -> Int {
        if let terminalSetPresentation {
            return side == .left ? terminalSetPresentation.leftSets : terminalSetPresentation.rightSets
        }
        return side == .left ? store.state.leftSets : store.state.rightSets
    }

    private func cancelTerminalSetPresentation() {
        terminalHold.cancel()
    }

    private func publishCurrentRallyState() {
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func handleVoiceAnnouncement(
        before: RallyMatchState,
        after: RallyMatchState,
        events: [RallyMatchEvent]
    ) {
        guard voiceAnnouncementEnabled,
              VoiceAnnouncementSupport.isSupported(gameType) else { return }

        let payloads = RallyVoiceAnnouncementMapper.payloads(
            gameType: gameType,
            before: before,
            after: after,
            events: events,
            completedSetScores: store.completedSetScores
        )
        ScoreVoiceAnnouncer.shared.speak(payloads)
    }

    private func speakOpeningAnnouncementIfNeeded() {
        guard voiceAnnouncementEnabled,
              !didSpeakOpeningAnnouncement,
              openingAnnouncementTask == nil,
              RallyVoiceAnnouncementMapper.openingPayload(gameType: gameType, state: store.state) != nil
        else { return }
        openingAnnouncementTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2_500))
            guard !Task.isCancelled,
                  voiceAnnouncementEnabled,
                  !didSpeakOpeningAnnouncement,
                  let payload = RallyVoiceAnnouncementMapper.openingPayload(gameType: gameType, state: store.state)
            else {
                openingAnnouncementTask = nil
                return
            }
            didSpeakOpeningAnnouncement = true
            openingAnnouncementTask = nil
            ScoreVoiceAnnouncer.shared.speak(payload)
        }
    }

    private func cancelPendingOpeningAnnouncement() {
        openingAnnouncementTask?.cancel()
        openingAnnouncementTask = nil
    }

    private var finishedWinnerName: String {
        switch RallyFinishedScorePresentation.winnerSide(for: store.state) {
        case .left: store.state.leftName
        case .right: store.state.rightName
        case nil: ""
        }
    }

    private func shareFinishedMatch() {
        let displayScores = RallyFinishedScorePresentation.scores(for: store.state)
        ScoreboardShareSupport.present(
            text: "\(store.state.leftName) \(displayScores.left) - \(displayScores.right) \(store.state.rightName)"
        )
    }

    private func startNewMatch() {
        if GroupLocalPersistence.shared.context(sessionID: store.sessionId.uuidString) != nil {
            store.persistSnapshot { success in
                if success { performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss) }
            }
            return
        }
        guard !scoringLocked, !isStartingNewMatch else { return }
        cancelTerminalSetPresentation()
        isStartingNewMatch = true
        if let watchSessionId {
            defer { isStartingNewMatch = false }
            watchLinkService.startNextCourtMatch(sessionId: watchSessionId, onFailure: showLinkedScoreSubmissionFailure) {
                applyLinkedUpdate($0, startsNewMatch: true)
            }
            return
        }
        store.persistRematch { freshStore in
            isStartingNewMatch = false
            if let freshStore { installFreshMatchStore(freshStore) }
        }
    }

    private func installFreshMatchStore(_ freshStore: RallySessionStore) {
        let finishedStore = store
        ParticipantIdentityStore.shared.copySelections(from: finishedStore.sessionId.uuidString, to: freshStore.sessionId.uuidString)
        detachedLinkedFinishedRecordID = nil
        store = freshStore
        bindMatchClock()
        didSpeakOpeningAnnouncement = false
        pendingDoublesFlash = nil
        flashSlots.removeAll()
        showGameOverDialog = false
        syncEditNamesFromState()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        speakOpeningAnnouncementIfNeeded()
    }

    private func bindMatchClock() {
        guard let matchClockSession else { return }
        let boundStore = store
        matchClockSession.bind(
            startedAt: boundStore.startedAt,
            isVisible: boundStore.showMatchTimeEnabled
        ) { [weak boundStore] visible in
            boundStore?.setShowMatchTimeEnabled(visible)
        }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    private func performUndo() {
        guard !store.collaborativeMode, !isStyleEditing, !isEditMode, !openingCourtLocked,
              officialBreakSession.state == nil, store.volleyballRest == nil,
              !linkScoringLocked,
              (!store.state.finished || terminalSetPresentation != nil) else { return }
        cancelTerminalSetPresentation()
        ScoreVoiceAnnouncer.shared.cancelPendingScore()
        if let watchSessionId {
            do {
                let result = try watchLinkService.submitLocalIntent(.undo(targetOpId: nil), sessionId: watchSessionId)
                if let update = watchLinkService.latestRemoteSnapshot { applyLinkedUpdate(update) }
                if store.state.finished { showGameOverDialog = true }
                showUndoResult(result.outcome == .accepted)
            } catch {
                if store.state.finished { showGameOverDialog = true }
                showLinkedScoreSubmissionFailure()
            }
            return
        }
        store.undo(completion: showUndoResult)
    }

    private func showUndoResult(_ success: Bool) {
        if success { VibrationManager.shared.vibrateMedium() }
        if success {
            showToast(NSLocalizedString("undone", value: "已撤销", comment: ""))
        } else {
            showToast(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
        }
    }
}
