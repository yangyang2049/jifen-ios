import LinkCore
import OSLog
import RecordCore
import ScoreCore
import SessionCore
import SwiftUI
import UIKit

func nineBallLogicalPlayerIndex(
    forScreenIndex screenIndex: Int,
    playerCount: Int,
    sidesSwapped: Bool
) -> Int {
    guard playerCount == 2, sidesSwapped else { return screenIndex }
    return screenIndex == 0 ? 1 : 0
}

enum NineBallUndoPolicy {
    static func isAllowed(finished: Bool, gameOverPresented: Bool) -> Bool {
        !finished && !gameOverPresented
    }

    @discardableResult
    static func performIfAllowed(
        finished: Bool,
        gameOverPresented: Bool,
        undo: () -> Bool
    ) -> Bool {
        guard isAllowed(finished: finished, gameOverPresented: gameOverPresented) else {
            return false
        }
        return undo()
    }
}

/// The visible rack reviewed by a tap or confirmation. The store checks this
/// against its synchronous queue projection before reserving any undo frame.
struct NineBallTransferContext: Equatable {
    let ruleVersion: Int
    let roundNumber: Int
    let breakerPlayer: Int
    let handoffPayer: Int?
    let handoffRecipient: Int?

    init(state: NineBallChaseState) {
        ruleVersion = state.ruleVersion
        roundNumber = state.roundNumber
        breakerPlayer = state.breakerPlayer
        handoffPayer = state.activeHandoffPayer
        handoffRecipient = handoffPayer == nil ? nil : state.currentShooter
    }

    func matches(_ state: NineBallChaseState) -> Bool {
        // A foul or a new handoff can change who pays without changing the rack.
        (ruleVersion == 2 || ruleVersion == 3) && self == Self(state: state)
    }

    func validatedIntent(_ intent: NineBallChaseIntent, in state: NineBallChaseState) -> NineBallChaseIntent? {
        switch intent {
        case .chaseTransfer, .tournamentEvent: return matches(state) ? intent : nil
        default: return intent
        }
    }
}

struct NineBallPenaltyRecord: Equatable {
    let name: String
    let amount: Int
    let receiver: NineBallPenaltyReceiver
    let blackNine: Bool
    var blackGold = false
    var endRack = false
}

struct NineBallPendingTransfer: Equatable {
    let id = UUID()
    let player: Int
    let kind: NineBallChaseKind
    let context: NineBallTransferContext
    var payer: Int?
    var continuePlayer: Int?
    /// 接杆人在获胜前是否已经中途换手（仅让杆翻倍确认使用）。
    var handoffInterrupted: Bool = false

    var intent: NineBallChaseIntent {
        .chaseTransfer(player: player, kind: kind, payer: payer, continuePlayer: continuePlayer,
                       handoffInterrupted: handoffInterrupted)
    }

    /// Consume the visible confirmation synchronously, before the store queues it.
    /// Handoff leaves the rack context unchanged, so rack validation alone cannot
    /// reject a second tap on the same confirmation.
    func consume(from pending: inout Self?) -> NineBallChaseIntent? {
        guard pending == self else { return nil }
        pending = nil
        return intent
    }
}

enum NineBallScoreboardLayerZIndex {
    static let chaseDialog: Double = 30
    static let penaltyDialog: Double = 35
    static let shotBoard: Double = 38
    static let transferDialog: Double = 40
    static let breakerPicker: Double = 45
    static let openingBreaker: Double = 47
    static let breakerIntro: Double = 50
    static let toast: Double = 100
}

struct NineBallChaseScoreboardView: View {
    @Environment(\.scoreboardUsageHintCoordinator) private var usageHints
    @Environment(\.dismiss) private var dismiss
    @Environment(PhoneWatchLinkService.self) private var watchLinkService
    let initialSetup: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)?
    var onNavigationBack: (() -> Void)?
    var onOpeningFlowCompleted: (() -> Void)?
    var room: NativeRoomProjectBridge?
    @State private var sessionStore: BilliardsSessionStore<NineBallChaseReducer>
    @State private var actionLog: [String] = []
    @State private var detailedActions: [DetailedScoreAction] = []
    @State private var appearance = ScoreboardAppearanceSnapshot.current()
    @State private var typographySession = ScoreboardTypographySession(
        styleID: ScoreboardStyleID(gameType: .nineBall)
    )
    @State private var preferences = PreferencesManager.shared
    @State private var actionCount = 0
    @State private var startedAt: Date
    @State private var recordID: String
    @State private var initialParticipantSelections: [String: ParticipantSelection]?
    @State private var playerNames: [String]
    @State private var showMenu: Bool
    @State private var showDisplaySettings = false
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var showFinishedRecordDetail = false
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var manualOrientation: UIInterfaceOrientationMask?
    @State private var windowIsLandscape = true
    @State private var showEditPanel = false
    @State private var editPlayerNames: [String] = []
    @State private var editPlayerScores: [String] = []
    @State private var activeChasePlayer: Int?
    @State private var shotDialogPresented = false
    @State private var penaltyPlayer: Int?
    @State private var pendingFoulShot: NineBallShot?
    @State private var pendingShotPenalty: NineBallShotPenaltyRequest?
    @State private var roomPenaltyRules: NineBallPenaltyRules?
    @State private var pendingTransfer: NineBallPendingTransfer?
    @State private var correctingSmallGoldPayer = false
    @State private var showBreakerPicker = false
    @State private var showBreakerIntro = false
    @State private var showOpeningBreakerDialog = false
    @State private var openingBreakerEligible = false
    @State private var exitConfirmDeadline: Date?
    @State private var showToast: Bool
    @State private var toastMessage: String
    @State private var chromeVisible = true
    @State private var immersiveGeneration = 0
    @State private var watchSessionId: UUID?
    @State private var manualFinishRequested = false
    @State private var isStartingNewMatch = false

    private var linkedMatch: BilliardsWatchLink? {
        watchSessionId.map { BilliardsWatchLink(sessionId: $0, service: watchLinkService) }
    }

    private var scoringLocked: Bool {
        watchSessionId != nil
            && !watchLinkService.canEditLinkedMatch
    }

    private var hasChaseDialog: Bool {
        shotDialogPresented || activeChasePlayer != nil || penaltyPlayer != nil || pendingTransfer != nil
            || showBreakerPicker || showOpeningBreakerDialog || showBreakerIntro
    }

    private var usageGuide: ScoreboardUsageHintDescriptor.PoolGuide? {
        .nine(version: state.ruleVersion, config: state.config, hasTable: shotTable != nil)
    }

    private var shotTable: NineBallShotTable? {
        guard room == nil, watchSessionId == nil, state.usesRackRules, !state.isTournament else { return nil }
        return state.table
    }

    /// Android `completedNineRack`: the engine already opened the next rack, but the
    /// shot panel keeps the completed rack summary until "Next rack" is tapped.
    private var completedNineRack: NineBallCompletedRack? {
        guard let table = shotTable,
              let last = detailedActions.reversed().first(where: { $0.roundNumber != nil && $0.nineBallShotBalls != nil }),
              let shotBalls = last.nineBallShotBalls,
              let round = last.roundNumber,
              round == state.roundNumber - 1 else { return nil }
        let kind = last.nineBallEventKind
        let settlement = ["normal_win", "big_gold", "small_gold", "golden_nine"]
        guard shotBalls.contains(9) || (shotBalls.isEmpty && kind.map(settlement.contains) == true) else {
            return nil
        }
        var owners = Array(repeating: -1, count: 9)
        for action in detailedActions.reversed() {
            guard let actionRound = action.roundNumber else { continue }
            guard actionRound == round else { break }
            guard let actor = action.nineBallActor else { continue }
            for ball in action.nineBallShotBalls ?? [] where (1...9).contains(ball) {
                owners[ball - 1] = actor
            }
        }
        var finished = table
        finished.owners = owners
        return NineBallCompletedRack(table: finished, action: last)
    }

    private func hasJoinablePot(player: Int, balls: [Int]) -> Bool {
        guard let last = detailedActions.last,
              let previousBalls = last.nineBallShotBalls, !previousBalls.isEmpty else { return false }
        let joined = previousBalls + [9]
        return last.nineBallEventKind == "pot"
            && last.nineBallActor == player
            && last.roundNumber == state.roundNumber
            && balls.count >= joined.count && balls.count <= joined.count + 1
            && Array(balls.prefix(joined.count)) == joined
    }

    private var shotRackDeltas: [Int: [Int]] {
        var result: [Int: [Int]] = [:]
        for action in detailedActions {
            guard let shot = NineBallShot.decode(fromPayload: action.operationPayload) else { continue }
            var deltas = result[shot.rack] ?? Array(repeating: 0, count: 4)
            if let data = action.operationPayload?.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let raw = (object["deltas"] as? [NSNumber])?.map(\.intValue)
                    ?? (object["deltas"] as? [Int]) ?? []
                if raw.isEmpty == false {
                    for index in 0..<min(4, raw.count) { deltas[index] += raw[index] }
                    result[shot.rack] = deltas
                    continue
                }
            }
            if let team = action.team, let index = RecordTeam.allCases.firstIndex(of: team) {
                deltas[index] += action.scoreChange ?? 0
            }
            result[shot.rack] = deltas
        }
        return result
    }

    /// Rooms carry penalty rules in labels; local sessions carry them in config.
    private var storedPenaltyRules: NineBallPenaltyRules? {
        room != nil ? (roomPenaltyRules ?? state.config.penaltyRules) : state.config.penaltyRules
    }

    private var effectivePenaltyRules: NineBallPenaltyRules {
        storedPenaltyRules ?? .default
    }

    private var penaltyPanelEnabled: Bool {
        !state.isTournament && effectivePenaltyRules.enabled
    }

    private func canBlackNine(_ player: Int, joinPrevious: Bool = false) -> Bool {
        let rules = storedPenaltyRules ?? .default
        if state.config.ruleFamily == .tournament || !rules.enabled || !rules.black { return false }
        if state.ruleVersion == 1 { return true }
        if let room, let adapter = room.adapter as? NativeSpecialtyAdapter,
           let root = adapter.data(room.projected) {
            return NineBallRoomRules().canBlackNine(root, player: player)
        }
        guard player == state.breakerPlayer else { return false }
        if let table = shotTable {
            return table.opening && table.shots == (joinPrevious ? 1 : 0)
        }
        // No scoring action has been recorded in the current rack yet.
        return !detailedActions.contains { action in
            action.roundNumber == state.roundNumber
                && NineBallRoomRules.isChaseActionCode(action.operationCode)
        }
    }

    private var canShowOpeningBreakerCue: Bool {
        openingBreakerEligible && !showEditPanel && !scoringLocked && state.canChooseOpeningBreaker
    }

    private var hasPortraitShotNavigation: Bool {
        !windowIsLandscape && shotTable != nil
    }

    private var shouldShowChrome: Bool {
        hasPortraitShotNavigation
            || !appearance.immersiveMode
            || chromeVisible
            || showDisplaySettings
            || showMenu
            || showEditPanel
            || hasChaseDialog
    }

    private var nineBallMenuItems: [ScoreboardMenuItem] {
        var items = ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: true,
            showExchangeSide: false,
            showWhistle: true,
            showScreenshot: true,
            showSettleMatch: true,
            resetConfirming: menuConfirm.resetConfirming,
            exchangeConfirming: menuConfirm.exchangeConfirming,
            finishConfirming: menuConfirm.finishConfirming,
            settleConfirming: menuConfirm.settleConfirming,
            scoringEnabled: !scoringLocked,
            extraItems: (state.usesRackRules ? [
                ScoreboardMenuItem(
                    title: NSLocalizedString("nine_ball_current_breaker", value: "本局开球人", comment: ""),
                    action: "nineBallBreaker",
                    group: .match,
                    iconAsset: "ic_snooker_cue",
                    enabled: !state.finished
                )
            ] : []) + WatchLinkMenuSupport.extraItems(
                entryEnabled: room == nil && AppFeatureFlags.watchLinkEntryEnabled,
                sessionId: watchSessionId
            )
        )
        items.insert(ScoreboardMenuItem(
            title: NSLocalizedString("edit", value: "编辑", comment: ""),
            action: "scoreboardEdit",
            group: .match,
            icon: "pencil",
            enabled: !scoringLocked
        ), at: 0)
        items.append(ScoreboardMenuItem(
            title: windowIsLandscape
                ? NSLocalizedString("multi_score_portrait", value: "竖屏", comment: "")
                : NSLocalizedString("multi_score_landscape", value: "横屏", comment: ""),
            action: "layout",
            group: .match,
            icon: "rotate.left"
        ))
        return items.filter { room == nil || $0.action != "undo" }
    }

    private var nineBallActionRows: [[NineBallChaseKind]] {
        if state.isTournament { return [[.normalWin, .foul], [.bigGold, .smallGold]] }
        return [[.normalWin, .foul], [.bigGold, .smallGold, .goldenNine]]
    }

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil,
        onOpeningFlowCompleted: (() -> Void)? = nil,
        initialShowMenu: Bool = false,
        initialToastMessage: String? = nil,
        room: NativeRoomProjectBridge? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack
        self.onOpeningFlowCompleted = onOpeningFlowCompleted
        self.room = room
        _showMenu = State(initialValue: initialShowMenu)
        _showToast = State(initialValue: initialToastMessage != nil)
        _toastMessage = State(initialValue: initialToastMessage ?? "")
        let projectedConfiguration = initialSetup?.billiardsConfiguration(for: .nineBall)
        let config: NineBallChaseConfig
        let projectedNames: [String]
        if case let .some(.nineBall(names, points)) = projectedConfiguration {
            config = points
            projectedNames = names
        } else {
            config = NineBallChaseConfig.preset()
            projectedNames = []
        }
        let defaultNames = DefaultParticipantNames.nineBallPlayerNames
        var names = (0..<4).map { index in
            projectedNames[safe: index]?.nonEmpty ?? defaultNames[index]
        }
        var initial = NineBallChaseState.initial(
            config: config,
            playerCount: projectedNames.isEmpty ? 2 : projectedNames.count,
            playerNames: names,
            // Fresh starts are v3 unless the setup asked for classic cumulative scoring.
            ruleVersion: initialSetup?.nineBallRuleVersion ?? 3,
            breakerPlayer: initialSetup?.nineBallBreakerPlayer ?? 0
        )
        var start = Date()
        var id = UUID().uuidString
        var actions = 0
        var restoredHistory: [NineBallChaseState] = []
        var restoredActionLog: [String] = []
        var restoredDetailedActions: [DetailedScoreAction] = []
        var showFinished = false
        var resumeBundle: BilliardsSessionStore<NineBallChaseReducer>.ResumeBundle?

        if let initialResumeSessionId,
           let sessionId = UUID(uuidString: initialResumeSessionId),
           let bundle = BilliardsSessionStore<NineBallChaseReducer>.decodeResumeBundle(sessionId: sessionId) {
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
            names = (0..<4).map { initial.resolvedName(at: $0, fallback: names[safe: $0]) }
            showFinished = initial.finished
        }

        let store = resumeBundle.map {
            BilliardsSessionStore(resumeBundle: $0, reducer: NineBallChaseReducer())
        } ?? BilliardsSessionStore(
            gameType: .nineBall,
            state: initial,
            reducer: NineBallChaseReducer(),
            participants: (0..<initial.playerCount).map {
                .init(id: "player_\($0 + 1)", name: names[$0], role: "player")
            },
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
        _playerNames = State(initialValue: names)
        _showGameOverDialog = State(initialValue: showFinished)
        _initialParticipantSelections = State(initialValue: initialResumeSessionId == nil ? (initialSetup?.participantSelections ?? [:]) : nil)
        _watchSessionId = State(initialValue: initialSetup?.linkedWatchSessionId)
        let offersOpeningBreaker = room == nil
            && initialResumeSessionId == nil
            && initialSetup?.linkedWatchSessionId == nil
            && initialSetup?.startOnWatch != true
            && initial.usesRackRules
        _openingBreakerEligible = State(initialValue: offersOpeningBreaker)
        _showOpeningBreakerDialog = State(initialValue: offersOpeningBreaker && initial.canChooseOpeningBreaker)
    }

    private var state: NineBallChaseState { sessionStore.state }

    private var activeWindowSafeAreaInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first
        return scene?.windows.first(where: \.isKeyWindow)?.safeAreaInsets
            ?? scene?.windows.first?.safeAreaInsets
            ?? .zero
    }

    private func nineBallGridRows(containerSize: CGSize) -> [[Int]] {
        ScoreboardPlayerGridLayout.nineBallRows(
            playerCount: state.playerCount,
            containerSize: containerSize,
            forceWide: containerSize.width >= containerSize.height
        )
    }

    private var cornerNavigation: some View {
        HStack {
            Button(action: requestBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: ScoreboardConstants.buttonIconSize))
                    .foregroundColor(.white)
                    .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                    .background(Circle().fill(appearance.palette.chrome))
            }
            .buttonStyle(.plain)
            .modifier(ScoreboardBackButtonAccessibility(isBack: true))

            Spacer()

            Button {
                VibrationManager.shared.vibrateMedium()
                showMenu = true
                revealImmersiveChrome()
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: ScoreboardConstants.buttonIconSize))
                    .foregroundColor(.white)
                    .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                    .background(Circle().fill(appearance.palette.chrome))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("scoreboard_menu_button")
        }
        .padding(.horizontal, ScoreboardConstants.buttonPadding)
    }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                let spacing: CGFloat = 0
                let rows = nineBallGridRows(containerSize: proxy.size)
                let windowInsets = activeWindowSafeAreaInsets
                let horizontalSafeInset = max(
                    max(proxy.safeAreaInsets.leading, windowInsets.left),
                    max(proxy.safeAreaInsets.trailing, windowInsets.right)
                )
                let bottomSafeInset = max(proxy.safeAreaInsets.bottom, windowInsets.bottom)
                let portraitLayout = proxy.size.width < proxy.size.height
                let topSafeInset = portraitLayout ? max(proxy.safeAreaInsets.top, windowInsets.top) : 0
                if let shotTable, !showEditPanel {
                    NineBallShotPanelView(
                        state: state,
                        table: shotTable,
                        names: (0..<state.playerCount).map(playerName),
                        handoffEnabled: state.scoringKinds.contains(.handoff),
                        penaltyEnabled: effectivePenaltyRules.enabled && !state.isTournament,
                        seatColor: { identityPlayerBackground($0) },
                        completed: completedNineRack,
                        canJoinLastPot: { player, balls in hasJoinablePot(player: player, balls: balls) },
                        canBlackNine: { join in
                            canBlackNine(state.currentShooter ?? state.breakerPlayer, joinPrevious: join)
                        },
                        onChangeBreaker: shotTable.shots == 0 && completedNineRack == nil
                            ? { openOpeningBreakerPicker() } : nil,
                        onSubmit: { request in submitShot(request) },
                        onPenalty: { request in handleShotPenalty(request) },
                        onUndo: { undo() },
                        onFinish: { finishFromCompletedRack() },
                        onNext: {},
                        onOpenPlayerPanel: { player in activeChasePlayer = player },
                        topSafeInset: topSafeInset,
                        bottomSafeInset: bottomSafeInset,
                        horizontalSafeInset: horizontalSafeInset,
                        portraitLayout: portraitLayout,
                        portraitNavigation: cornerNavigation
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                // Keep names and statistics clear of the floating room controls, even as chrome fades.
                let roomControls = room != nil && !portraitLayout && rows.count == 1 && state.playerCount >= 3
                let controlInset = ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize
                VStack(spacing: spacing) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                        let cellWidth = (
                            proxy.size.width - spacing * CGFloat(max(0, row.count - 1))
                        ) / CGFloat(max(1, row.count))
                        let cellHeight = (
                            max(0, proxy.size.height - topSafeInset - bottomSafeInset - spacing * CGFloat(max(0, rows.count - 1)))
                        ) / CGFloat(max(1, rows.count))
                        let top = rowIndex == 0 ? topSafeInset : 0
                        let bottom = rowIndex == rows.count - 1 ? bottomSafeInset : 0
                        HStack(spacing: spacing) {
                            ForEach(Array(row.enumerated()), id: \.offset) { columnIndex, screenIndex in
                                nineBallPlayerColumn(
                                    player: logicalPlayer(forScreenIndex: screenIndex),
                                    screenIndex: screenIndex,
                                    width: cellWidth,
                                    height: cellHeight + top + bottom,
                                    leadingSafeInset: columnIndex == 0 ? horizontalSafeInset : 0,
                                    trailingSafeInset: columnIndex == row.count - 1 ? horizontalSafeInset : 0,
                                    topSafeInset: top + (roomControls ? controlInset - 8 : 0),
                                    bottomSafeInset: bottom + (roomControls ? controlInset + 4 : 0),
                                    portraitLayout: portraitLayout
                                )
                            }
                        }
                    }
                }
                }
            }
            .allowsHitTesting(!hasChaseDialog || shotDialogPresented)
            .accessibilityHidden(hasChaseDialog && !shotDialogPresented)
            .onPreferenceChange(NineBallShotDialogPresented.self) { shotDialogPresented = $0 }
            .background(appearance.theme.palette.background).ignoresSafeArea()
            .onGeometryChange(for: Bool.self) { $0.size.width >= $0.size.height } action: {
                windowIsLandscape = $0
            }

            if shouldShowChrome {
                if showEditPanel {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Button {
                                guard !scoringLocked else { return }
                                applyPlayerEdits()
                                revealImmersiveChrome()
                            } label: {
                                Image(systemName: "checkmark")
                                    .font(.system(size: ScoreboardConstants.buttonIconSize))
                                    .foregroundColor(Theme.textOnPrimary)
                                    .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                                    .background(Circle().fill(Theme.primary))
                            }
                            .buttonStyle(.plain)
                            .disabled(scoringLocked)
                            .accessibilityIdentifier("scoreboard_edit_done")
                            .accessibilityLabel(NSLocalizedString("done", value: "完成", comment: ""))
                        }
                    }
                    .padding(.trailing, ScoreboardConstants.buttonPadding)
                    .padding(.bottom, ScoreboardConstants.buttonPadding)
                }

                if !hasPortraitShotNavigation && !showEditPanel && !hasChaseDialog {
                    VStack {
                        Spacer()
                        cornerNavigation.padding(.bottom, 8)
                    }
                }
            }

            if !shouldShowChrome {
                ImmersiveCornerRevealZones(onReveal: revealImmersiveChrome)
            }

            if showGameOverDialog {
                GameOverDialog(
                    winnerName: finishedWinnerName,
                    gameType: .nineBall,
                    leftName: state.playerCount == 2 ? playerName(0) : nil,
                    rightName: state.playerCount == 2 ? playerName(1) : nil,
                    leftScore: state.playerCount == 2 ? state.playerPoints[0] : nil,
                    rightScore: state.playerCount == 2 ? state.playerPoints[1] : nil,
                    multiNames: (0..<state.playerCount).map { playerName($0) },
                    multiScores: Array(state.playerPoints.prefix(state.playerCount)),
                    newGameLabel: scoringLocked ? TwoSideScoreboardText.linkedNewGameOnWatch : nil,
                    newGameDisabled: scoringLocked || isStartingNewMatch,
                    shareRecordId: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId) ?? recordID,
                    onNewGame: {
                        startNewMatch()
                    },
                    onRecords: {
                        if !scoringLocked, !saveRecord() { return }
                        showFinishedRecordDetail = true
                    },
                    onShare: {
                        let names = (0..<state.playerCount).map { playerName($0) }
                        let scores = Array(state.playerPoints.prefix(state.playerCount))
                        let text = zip(names, scores).map { "\($0) \($1)" }.joined(separator: " · ")
                        ScoreboardShareSupport.present(text: text)
                    },
                    onExit: exit
                )
            }

            MenuDialog(
                isVisible: showMenu,
                onClose: {
                    menuConfirm.clear()
                    showMenu = false
                },
                onMenuItemClick: { action in
                    if scoringLocked, action != "layout",
                       !ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked(action) {
                        showMenu = false
                        return
                    }
                    menuConfirm.prepareForMenuTap(action)
                    switch action {
                    case "scoreboardEdit":
                        showMenu = false
                        openEditPanel()
                        revealImmersiveChrome()
                    case "undo":
                        if undo() {
                            showNineBallToast(NSLocalizedString("undone", value: "已撤销", comment: "Undo done"))
                        } else {
                            showNineBallToast(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
                        }
                    case "reset": confirmReset()
                    case "endGame": confirmFinish()
                    case "settleMatch": confirmSettle()
                    case ScoreboardMenuActionID.exchangeSide.rawValue:
                        if menuConfirm.armOrConfirm(.exchangeSide) {
                            send(.exchangeSides)
                        } else {
                            showNineBallToast(ScoreboardMenuConfirmAction.exchangeSide.localizedToast)
                        }
                    case "layout":
                        showMenu = false
                        manualOrientation = windowIsLandscape ? .portrait : .landscape
                    case "displaySettings": showDisplaySettings = true; showMenu = false
                    case "resync":
                        watchLinkService.requestScoreResync()
                        showMenu = false
                    case "nineBallBreaker":
                        showMenu = false
                        showBreakerPicker = true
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
                        showMenu = false
                    default: break
                    }
                },
                showEndGame: true,
                showExchangeSide: false,
                items: nineBallMenuItems,
                analyticsGameType: .nineBall
            )

            if let player = activeChasePlayer {
                nineBallActionDialog(player: player)
                    .zIndex(NineBallScoreboardLayerZIndex.chaseDialog)
            }
            if let player = penaltyPlayer {
                NineBallPenaltyPanelView(
                    player: player,
                    names: (0..<state.playerCount).map(playerName),
                    state: state,
                    rules: effectivePenaltyRules,
                    canBlack: canBlackNine(player, joinPrevious: pendingShotPenalty?.joinPrevious == true),
                    classic: state.ruleVersion == 1,
                    goldenNine: state.config.goldenNine,
                    normalWin: state.config.normalWin,
                    foul: state.config.foul,
                    shot: pendingShotPenalty != nil,
                    allowRackEnd: state.usesRackRules,
                    roomPenalty: room != nil,
                    joinPrevious: pendingShotPenalty?.joinPrevious ?? false,
                    initialBalls: pendingShotPenalty?.balls ?? [],
                    editingWhite: pendingShotPenalty?.action == .editWhite,
                    initialBlackNine: pendingShotPenalty?.blackNine,
                    onApply: { amount, receiver, blackNine, name, balls, gold, endRack, joined in
                        applyPenalty(player: player, amount: amount, receiver: receiver,
                                     blackNine: blackNine, name: name, shot: pendingFoulShot, shotBalls: balls,
                                     gold: gold, endRack: endRack, joined: joined)
                    },
                    onClose: { penaltyPlayer = nil; pendingFoulShot = nil; pendingShotPenalty = nil }
                )
                .zIndex(NineBallScoreboardLayerZIndex.penaltyDialog)
            }
            if let pending = pendingTransfer {
                nineBallTransferDialog(pending)
                    .zIndex(NineBallScoreboardLayerZIndex.transferDialog)
            }
            if showBreakerPicker {
                nineBallBreakerDialog
                    .zIndex(NineBallScoreboardLayerZIndex.breakerPicker)
            }
            if showOpeningBreakerDialog {
                NineBallOpeningBreakerDialog(
                    names: (0..<state.playerCount).map(playerName),
                    breaker: state.breakerPlayer
                ) { player in
                    chooseOpeningBreaker(player)
                }
                .zIndex(NineBallScoreboardLayerZIndex.openingBreaker)
            }
            if showBreakerIntro {
                nineBallBreakerIntro
                    .zIndex(NineBallScoreboardLayerZIndex.breakerIntro)
            }
            if showToast {
                ToastView(message: toastMessage)
                    .allowsHitTesting(false)
                    .zIndex(NineBallScoreboardLayerZIndex.toast)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .animation(.easeInOut(duration: 0.2), value: activeChasePlayer)
        .ignoresSafeArea(.all)
        .simultaneousGesture(TapGesture().onEnded { revealImmersiveChrome() })
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.55).onEnded { _ in
            guard !showEditPanel, !hasChaseDialog else { return }
            VibrationManager.shared.vibrateMedium()
            showMenu = true
            revealImmersiveChrome()
        })
        .simultaneousGesture(DragGesture(minimumDistance: 36).onEnded { value in
            guard room == nil, !scoringLocked,
                  NineBallUndoPolicy.isAllowed(
                    finished: state.finished,
                    gameOverPresented: showGameOverDialog
                  ),
                  !showEditPanel,
                  !hasChaseDialog,
                  value.translation.width < -60,
                  abs(value.translation.width) > abs(value.translation.height) else { return }
            if undo() {
                showNineBallToast(NSLocalizedString("undone", value: "已撤销", comment: ""))
            } else {
                showNineBallToast(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
            }
        })
        .navigationBarBackButtonHidden(true).toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(!windowIsLandscape)
        .lockOrientation(manualOrientation ?? .landscape, overridesIPadPreference: manualOrientation != nil)
        .registerParticipantSetupOnAppear(recordID: recordID, selections: initialParticipantSelections)
        .keepsScreenAwake(appearance.keepScreenOn)
        .onAppear {
            onSetupConsumed?()
            typographySession.reload()
            if room == nil { registerSync() }
            appearance = .current(styleID: typographySession.styleID)
            if let watchSessionId,
               let update = watchLinkService.attachPage(sessionId: watchSessionId) {
                applyAuthoritativeNineBall(update)
            }
            revealImmersiveChrome()
            if !showOpeningBreakerDialog {
                usageHints?.usePoolGuide(usageGuide)
                showBreakerIntroductionIfNeeded()
            }
        }
        .onChange(of: usageGuide, initial: true) { _, guide in
            usageHints?.usePoolGuide(guide)
        }
        .onChange(of: preferences.scoreboardRevision) { _, _ in
            appearance = .current(styleID: typographySession.styleID)
            revealImmersiveChrome()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: showMenu) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showDisplaySettings) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: activeChasePlayer) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: shotDialogPresented) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: penaltyPlayer) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: pendingTransfer) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showBreakerPicker) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showOpeningBreakerDialog) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showBreakerIntro) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: typographySession.effectivePreference) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: showEditPanel) { _, _ in updateImmersiveForBlocking() }
        .observeSpecialtyRoom(room) { root in
            guard let match = NineBallRoomRules().match(root) else { return }
            sessionStore.installRoomProjection(match)
            playerNames = match.playerNames
            roomPenaltyRules = NineBallRoomRules().penaltyRules(root)
        }
        .onChange(of: state.finished) { _, finished in
            guard room == nil else { return }
            if finished {
                pendingShotPenalty = nil
                showGameOverDialog = true
            }
        }
        .onChange(of: state) { _, newState in
            if let pendingTransfer, !pendingTransfer.context.matches(newState) {
                self.pendingTransfer = nil
                showNineBallRetryToast()
            }
            if !newState.canChooseOpeningBreaker {
                showOpeningBreakerDialog = false
            }
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: sessionStore.persistenceFailureSignal) { _, signal in
            if signal > 0 {
                showNineBallToast(NSLocalizedString("scoreboard_save_failed", value: "保存失败，请稍后重试", comment: ""))
            }
        }
        .onChange(of: watchLinkService.latestRemoteSnapshot) { previous, update in
            guard let watchSessionId, let update, update.sessionId == watchSessionId,
                  let remote = update.snapshot.nineBallState else { return }
            if update.beginsMatch(after: previous) {
                let previousRecordID = recordID
                startedAt = Date()
                recordID = ScoreboardRecordIdentity.next(prefix: GameType.nineBall.canonicalScoreboardIdentifier)
                sessionStore = sessionStore.makeLinkedMatchStore(state: remote, startedAt: startedAt, recordID: recordID)
                ParticipantIdentityStore.shared.copySelections(from: previousRecordID, to: recordID)
                actionCount = 0
                actionLog.removeAll()
                editPlayerNames.removeAll()
                editPlayerScores.removeAll()
                activeChasePlayer = nil
                penaltyPlayer = nil
                pendingShotPenalty = nil
                pendingFoulShot = nil
                pendingTransfer = nil
                correctingSmallGoldPayer = false
                showBreakerPicker = false
                showBreakerIntro = remote.usesRackRules && !UserDefaults.standard.bool(forKey: "nineBall14710BreakerIntroSeen")
                showEditPanel = false
            }
            applyAuthoritativeNineBall(update)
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
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndKind,
            hasProgress: sessionStore.hasMatchProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
        .scoreboardDisplaySettingsOverlay(
            isPresented: $showDisplaySettings,
            session: typographySession,
            metrics: ScoreboardTypographyProfile.nineBall.adjustableMetrics
        )
        .fullScreenCover(isPresented: $showFinishedRecordDetail) {
            NavigationStack {
                ScoreboardRecordDetailPage(recordId: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId) ?? recordID)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ModalCloseButton { showFinishedRecordDetail = false }
                        }
                    }
            }
        }
        .scoreboardRoomInvitation(
            enabled: watchSessionId == nil && !state.finished,
            capture: {
                let rules = NineBallRoomRules()
                let checkpoint = rules.boardSeed(state, playerNames: playerNames,
                                                 startedAt: Int(CoScoringBoardInvitation.milliseconds(startedAt)),
                                                 actions: CoScoringBoardActionRows.encode(detailedActions))
                return .specialty(rules, root: checkpoint, recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private var finishedWinnerName: String {
        let active = Array(state.playerPoints.prefix(state.playerCount))
        guard let best = active.max(), active.filter({ $0 == best }).count == 1,
              let index = active.firstIndex(of: best) else { return "" }
        return playerName(index)
    }

    private func logicalPlayer(forScreenIndex screenIndex: Int) -> Int {
        nineBallLogicalPlayerIndex(
            forScreenIndex: screenIndex,
            playerCount: state.playerCount,
            sidesSwapped: state.sidesSwapped
        )
    }

    private func playerBackground(_ screenIndex: Int) -> Color {
        let identityIndex = state.playerCount == 2 ? logicalPlayer(forScreenIndex: screenIndex) : screenIndex
        return identityPlayerBackground(identityIndex)
    }

    private func identityPlayerBackground(_ identityIndex: Int) -> Color {
        switch identityIndex {
        case 0: return appearance.theme.palette.left
        case 1: return appearance.theme.palette.right
        case 2: return Color(hex: "3DA447")
        default: return Color(hex: "9B6B43")
        }
    }

    private func nineBallPlayerColumn(
        player: Int,
        screenIndex: Int,
        width: CGFloat,
        height: CGFloat,
        leadingSafeInset: CGFloat,
        trailingSafeInset: CGFloat,
        topSafeInset: CGFloat,
        bottomSafeInset: CGFloat,
        portraitLayout: Bool
    ) -> some View {
        let usableHeight = max(1, height - topSafeInset - bottomSafeInset)
        let compact = usableHeight < 340 || width < 230
        let editOffset = showEditPanel
            ? ScoreboardLayoutMetrics.editContentVerticalOffset(panelHeight: height)
            : 0
        let usableWidth = max(1, width - leadingSafeInset - trailingSafeInset)
        let scoreText = displayedEditingScore(for: player)
        let detailText = state.playerCounts[player].map(String.init).joined(separator: " ")
        let typography = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .nineBall,
                containerSize: CGSize(width: usableWidth, height: usableHeight),
                nameText: playerName(player),
                scoreText: scoreText,
                secondaryText: detailText,
                preference: typographySession.effectivePreference,
                horizontalPadding: compact ? 8 : 14,
                reservedHeight: showEditPanel ? 44 : (compact ? 48 : 58),
                isLargeScreen: Theme.usesPadLayout
            )
        )
        let regularScoreSize = typography.scoreFontSize
        let displayedScoreSize = showEditPanel
            ? ScoreboardLayoutMetrics.editMainScoreFontSize(regularSize: regularScoreSize)
            : regularScoreSize
        return ZStack {
            VStack(spacing: 0) {
                Group {
                    if showEditPanel {
                        ScoreboardNameEditorField(
                            placeholder: NSLocalizedString("multi_score_player_default", value: "玩家", comment: ""),
                            text: Binding(
                                get: { editPlayerNames[safe: player] ?? "" },
                                set: { if editPlayerNames.indices.contains(player) { editPlayerNames[player] = $0 } }
                            ),
                            nameType: ScoreboardCommonNamePolicy.nameType(for: .nineBall),
                            scoreboardFont: typographySession.effectivePreference.font,
                            textColor: appearance.palette.control,
                            accessibilityIdentifier: "nine_ball_player_\(player)_name_editor"
                        )
                    } else {
                        HStack(spacing: compact ? 6 : 8) {
                            if state.usesRackRules {
                                if player == state.breakerPlayer, canShowOpeningBreakerCue {
                                    Button {
                                        VibrationManager.shared.vibrateLight()
                                        openOpeningBreakerPicker()
                                    } label: {
                                        Image("ic_snooker_cue")
                                            .renderingMode(.template)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: compact ? 18 : 24, height: compact ? 18 : 24)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(NSLocalizedString("nine_ball_opening_breaker_title", value: "首局谁开球？", comment: ""))
                                    .accessibilityIdentifier("nine_opening_breaker_cue_\(player)")
                                } else {
                                    Image("ic_snooker_cue")
                                        .renderingMode(.template)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: compact ? 18 : 24, height: compact ? 18 : 24)
                                        .opacity(player == state.breakerPlayer ? 1 : 0)
                                        .accessibilityHidden(true)
                                }
                            }
                            Text(playerName(player))
                                .minimumScaleFactor(0.6)
                            if state.hasPendingHandoff(for: player) {
                                Text("×2")
                                    .font(.system(size: compact ? 10 : 12, weight: .bold))
                                    .foregroundStyle(Color(hex: "F5C451"))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color(hex: "F5C451").opacity(0.85), lineWidth: 1)
                                    )
                                    .accessibilityIdentifier("nine_ball_handoff_badge_\(player)")
                            }
                        }
                    }
                }
                .font(typographySession.effectivePreference.font.swiftUIFont(
                    size: typography.nameFontSize,
                    weight: .semibold
                ))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.top, topSafeInset + (compact ? 12 : 20))
                .offset(y: editOffset)

                if !showEditPanel || portraitLayout {
                    GeometryReader { scoreArea in
                        nineBallScoreContent(
                            player: player,
                            scoreText: scoreText,
                            displayedScoreSize: max(1, min(displayedScoreSize, scoreArea.size.height * 0.85))
                        )
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    Spacer(minLength: 0)
                }

                if !showEditPanel {
                    // 安卓 NineBallScoreScreen ChaseStatGrid（edgeToEdge 横排 3-4 人）：
                    // 3 列 × 2 行、1pt 缝隙、白 11% 直角格、标签 13pt/白 78%、数值 16pt Bold。
                    VStack(spacing: portraitLayout ? 0 : 1) {
                        chaseStatRow(player: player, kinds: Array(state.scoringKinds.prefix((state.scoringKinds.count + 1) / 2)), compact: compact)
                        chaseStatRow(player: player, kinds: Array(state.scoringKinds.dropFirst((state.scoringKinds.count + 1) / 2)), compact: compact)
                    }
                }
            }
            .padding(.leading, leadingSafeInset)
            .padding(.trailing, trailingSafeInset)
            .padding(.bottom, bottomSafeInset)

            if showEditPanel && !portraitLayout {
                nineBallScoreContent(player: player, scoreText: scoreText, displayedScoreSize: displayedScoreSize)
                    .padding(.leading, leadingSafeInset)
                    .padding(.trailing, trailingSafeInset)
                    .offset(y: (compact ? -4 : -8) + editOffset)
            }
        }
        .foregroundStyle(appearance.theme.palette.foreground)
        .frame(width: width, height: height)
        .background(playerBackground(screenIndex))
        .contentShape(Rectangle())
        .onTapGesture {
            guard LocalScoreboardMutationPolicy.allowsMutation(
                isEditing: showEditPanel,
                finished: state.finished,
                scoringLocked: scoringLocked
            ) else { return }
            VibrationManager.shared.vibrateSelection()
            activeChasePlayer = player
        }
        .accessibilityIdentifier("nine_ball_player_\(player)_tile")
        .accessibilityValue(state.usesRackRules && player == state.breakerPlayer
            ? NSLocalizedString("nine_ball_current_breaker", value: "本局开球人", comment: "") : "")
    }

    private func chaseStatRow(player: Int, kinds: [NineBallChaseKind], compact: Bool) -> some View {
        HStack(spacing: 1) {
            ForEach(kinds, id: \.self) { kind in
                let index = NineBallChaseKind.allCases.firstIndex(of: kind) ?? 0
                VStack(spacing: 0) {
                    Text(chaseTitle(kind))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("\(state.playerCounts[player][index])")
                        .font(typographySession.effectivePreference.font.swiftUIFont(size: 16, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: compact ? 33 : 40)
                .padding(.horizontal, 4)
                .padding(.vertical, compact ? 3 : 5)
                .background(.white.opacity(0.11))
                .accessibilityIdentifier("nine_ball_player_\(player)_count_\(kind.rawValue)")
            }
        }
    }

    @ViewBuilder
    private func nineBallScoreContent(player: Int, scoreText: String, displayedScoreSize: CGFloat) -> some View {
        if showEditPanel {
            HStack(spacing: state.playerCount > 2 ? 4 : 12) {
                Button {
                    VibrationManager.shared.vibrateSelection()
                    adjustEditingScore(player: player, delta: -1)
                } label: {
                    Image(systemName: "minus")
                        .frame(
                            width: ScoreboardConstants.minimumTouchTarget,
                            height: ScoreboardConstants.minimumTouchTarget
                        )
                        .background(.black.opacity(0.2), in: Capsule())
                }
                Text(scoreText)
                    .font(typographySession.effectivePreference.font.swiftUIFont(size: displayedScoreSize))
                    .minimumScaleFactor(0.2)
                    .lineLimit(1)
                    .monospacedDigit()
                Button {
                    VibrationManager.shared.vibrateSelection()
                    adjustEditingScore(player: player, delta: 1)
                } label: {
                    Image(systemName: "plus")
                        .frame(
                            width: ScoreboardConstants.minimumTouchTarget,
                            height: ScoreboardConstants.minimumTouchTarget
                        )
                        .background(.black.opacity(0.2), in: Capsule())
                }
            }
            .buttonStyle(.plain)
        } else {
            Text(scoreText)
                .font(typographySession.effectivePreference.font.swiftUIFont(size: displayedScoreSize))
                .minimumScaleFactor(0.42)
                .lineLimit(1)
                .monospacedDigit()
        }
    }

    private func nineBallActionDialog(player: Int) -> some View {
        let classic = state.ruleVersion == 1
        let showHandoff = !state.isTournament && (classic || state.scoringKinds.contains(.handoff))
        return nineBallDialog(
            title: playerName(player),
            identifier: "nine_ball_action_dialog",
            onClose: { activeChasePlayer = nil },
            closeIdentifier: "nine_ball_action_close",
            hasActions: penaltyPanelEnabled || showHandoff
        ) {
            VStack(spacing: 10) {
                ForEach(nineBallActionRows.indices, id: \.self) { rowIndex in
                    HStack(spacing: 10) {
                        ForEach(nineBallActionRows[rowIndex], id: \.self) { kind in
                            nineBallActionButton(kind, player: player)
                        }
                    }
                }
            }
        } actions: {
            if penaltyPanelEnabled || showHandoff {
                HStack(spacing: 10) {
                    if penaltyPanelEnabled {
                        Button {
                            VibrationManager.shared.vibrateSelection()
                            activeChasePlayer = nil
                            penaltyPlayer = player
                        } label: {
                            Text(NineBallPenaltyStrings.title)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
                        }
                        .disabled(scoringLocked || state.finished)
                        .accessibilityIdentifier("nine_ball_action_penalty")
                    }
                    if showHandoff {
                        Button {
                            beginChaseEvent(classic ? .ballInHand : .handoff, player: player)
                        } label: {
                            Text(classic ? "\(chaseTitle(.handoff)) +\(state.config.ballInHand)" : chaseTitle(.handoff))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
                        }
                        .disabled(scoringLocked || state.finished)
                        .accessibilityIdentifier(classic ? "nine_ball_action_ball_in_hand" : "nine_ball_action_handoff")
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
        }
    }

    private func nineBallActionButton(_ kind: NineBallChaseKind, player: Int) -> some View {
        Button {
            beginChaseEvent(kind, player: player)
        } label: {
            VStack(spacing: 0) {
                Text(chaseTitle(kind))
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(nineBallActionBandColor(kind))
                Text(ScoreAdditionTypography.attributedLabel(
                    chasePointDescription(kind, player: player),
                    numberFontSize: 16
                ))
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 74)
            .background(nineBallActionBackground(kind))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(scoringLocked || state.finished || isChaseEventUnavailable(kind, player: player))
        .opacity(isChaseEventUnavailable(kind, player: player) ? 0.4 : 1)
        .accessibilityHint(isChaseEventUnavailable(kind, player: player)
            ? NSLocalizedString("nine_ball_correct_breaker_hint", value: "请更正本局开球人", comment: "") : "")
        .accessibilityIdentifier("nine_ball_action_\(kind.rawValue)")
    }

    private func nineBallDialog<Content: View>(
        title: String,
        identifier: String,
        onClose: (() -> Void)?,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        nineBallDialog(title: title, identifier: identifier, onClose: onClose, content: content) {
            EmptyView()
        }
    }

    private func nineBallDialog<Content: View, Actions: View>(
        title: String,
        identifier: String,
        onClose: (() -> Void)?,
        closeIdentifier: String? = nil,
        hasActions: Bool = true,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        GeometryReader { proxy in
            let width = Theme.dialogWidth(availableWidth: proxy.size.width, phonePreferredWidth: 400, padPreferredWidth: 480)
            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { onClose?() }
                AdaptiveSetupDialogLayout(maxHeight: max(150, proxy.size.height - 32), initialActionsHeight: hasActions && Actions.self != EmptyView.self ? 64 : 0) {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, onClose == nil ? 22 : 52)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                } content: { maxContentHeight in
                    AdaptiveSetupDialogScrollView(maxHeight: maxContentHeight, bottomClearance: 0) {
                        content().padding(.horizontal, 18).padding(.bottom, 17)
                    }
                } actions: {
                    actions()
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width)
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topTrailing) {
                    if let onClose {
                        ScoreboardDialogCloseButton(action: onClose, accessibilityIdentifier: closeIdentifier ?? "\(identifier)_close")
                            .padding(4)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(identifier)
            }
        }
    }

    private var nineBallBreakerIntro: some View {
        nineBallDialog(
            title: String.localizedStringWithFormat(NSLocalizedString(
                "nine_ball_breaker_intro_title", value: "第 %1$d 局 · %2$@开球", comment: ""
            ), state.roundNumber, playerName(state.breakerPlayer)),
            identifier: "nine_ball_breaker_intro",
            onClose: nil
        ) {
            VStack(spacing: 16) {
                Image("ic_snooker_cue")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text(NSLocalizedString("nine_ball_breaker_intro_message", value: "球杆标记表示本局开球人，不代表当前击球人。", comment: ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } actions: {
            nineBallPrimaryButton(NSLocalizedString("got_it", value: "知道了", comment: "")) {
                UserDefaults.standard.set(true, forKey: "nineBall14710BreakerIntroSeen")
                showBreakerIntro = false
                onOpeningFlowCompleted?()
            }
            .accessibilityIdentifier("nine_ball_breaker_intro_ack")
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 17)
        }
    }

    private var nineBallBreakerDialog: some View {
        nineBallDialog(
            title: NSLocalizedString("nine_ball_current_breaker", value: "本局开球人", comment: ""),
            identifier: "nine_ball_breaker_dialog",
            onClose: { showBreakerPicker = false }
        ) {
            VStack(spacing: 8) {
                ForEach(0..<state.playerCount, id: \.self) { player in
                    Button {
                        VibrationManager.shared.vibrateSelection()
                        if openingBreakerEligible, state.canChooseOpeningBreaker {
                            if player != state.breakerPlayer {
                                send(.setOpeningBreaker(player: player))
                            }
                        } else {
                            send(NineBallChaseIntent.setBreaker(player: player)
                                .checkingRack(roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer))
                        }
                        showBreakerPicker = false
                    } label: {
                        HStack {
                            Text(playerName(player))
                            Spacer()
                            if player == state.breakerPlayer { Image(systemName: "checkmark") }
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(player == state.breakerPlayer ? Color(hex: "83DA98") : .white)
                        .padding(.horizontal, 13)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nine_ball_breaker_\(player)")
                }
            }
        }
    }

    /// 从预览事件中提取让杆翻倍结果：(让杆人, 获胜总得分, 单份基数 T)。
    private func handoffDoubleOutcome(
        _ preview: ReduceResult<NineBallChaseState, NineBallChaseEvent>
    ) -> (payer: Int, total: Int, base: Int)? {
        for event in preview.events {
            if case .chaseTransferred(_, _, let deltas, let payer, _, _, _, _, let doubled) = event,
               doubled == true, let payer,
               let winIndex = deltas.enumerated().max(by: { $0.element < $1.element })?.offset,
               deltas[winIndex] > 0 {
                let total = deltas[winIndex]
                return (payer, total, total / 2)
            }
        }
        return nil
    }

    private func nineBallTransferDialog(_ pending: NineBallPendingTransfer) -> some View {
        let preview = NineBallChaseReducer().reduce(state: state, intent: pending.intent, at: 0)
        let deltas = (0..<state.playerCount).map { preview.state.playerPoints[$0] - state.playerPoints[$0] }
        let singleSmall = pending.kind == .smallGold && !state.config.smallGoldAllPay
        let isWin = pending.kind.endsRack
        let asksVisitChoice = isWin && state.hasPendingHandoff(for: pending.player)
        let doubleOutcome = preview.accepted ? handoffDoubleOutcome(preview) : nil
        let doubled = doubleOutcome != nil
        let showPayerOptions = !doubled && (
            pending.kind == .normalWin ||
            (singleSmall && (correctingSmallGoldPayer || !preview.accepted))
        )
        let showSmallGoldSummary = singleSmall && !doubled &&
            !(correctingSmallGoldPayer || !preview.accepted)
        let deltaPlayers: [Int] = doubled
            ? Array(0..<state.playerCount)
            : (0..<state.playerCount).filter { deltas[$0] != 0 }
        return nineBallDialog(
            title: "\(playerName(pending.player)) · \(chaseTitle(pending.kind))",
            identifier: "nine_ball_transfer_dialog",
            onClose: {
                pendingTransfer = nil
                activeChasePlayer = nil
            }
        ) {
            VStack(spacing: 10) {
                if asksVisitChoice {
                    // C+：接杆人获胜时选择直接获胜或中途已换手。
                    HStack(spacing: 10) {
                        nineBallVisitChoiceButton(
                            title: NSLocalizedString("nine_ball_handoff_direct_win", value: "直接获胜", comment: ""),
                            selected: !pending.handoffInterrupted,
                            identifier: "nine_ball_handoff_direct"
                        ) {
                            pendingTransfer?.handoffInterrupted = false
                        }
                        nineBallVisitChoiceButton(
                            title: NSLocalizedString("nine_ball_handoff_changed_hand", value: "中途已换手", comment: ""),
                            selected: pending.handoffInterrupted,
                            identifier: "nine_ball_handoff_interrupted"
                        ) {
                            pendingTransfer?.handoffInterrupted = true
                        }
                    }
                }

                if showPayerOptions {
                    nineBallReviewLabel(NSLocalizedString("nine_ball_payer", value: "付分人", comment: ""))
                    nineBallPlayerOptions(pending, continuing: false)
                } else if showSmallGoldSummary {
                    nineBallReviewLabel(NSLocalizedString("nine_ball_breaker_pays", value: "开球人付分", comment: ""))
                    HStack(spacing: 7) {
                        Text(playerName(pending.payer ?? state.breakerPlayer))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        if preview.accepted {
                            Text("−\(state.config.smallGold)").foregroundStyle(Color(hex: "F09892"))
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.right").accessibilityHidden(true)
                            Spacer(minLength: 4)
                            Text(playerName(pending.player))
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Text("+\(state.config.smallGold)").foregroundStyle(Color(hex: "83DA98"))
                        } else {
                            Spacer()
                        }
                        Button(NSLocalizedString("nine_ball_correct", value: "更正", comment: "")) {
                            VibrationManager.shared.vibrateSelection()
                            correctingSmallGoldPayer.toggle()
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: "83DA98"))
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                } else if pending.kind == .handoff {
                    nineBallReviewLabel(NSLocalizedString("nine_ball_continue_player", value: "选择继续击球的选手", comment: ""))
                    nineBallPlayerOptions(pending, continuing: true)
                    if state.isHandoffDoubleEnabled {
                        Text(NSLocalizedString(
                            "nine_ball_handoff_confirm_hint",
                            value: "让杆后，接杆选手继续击球；若其直接获胜，让杆人按当前规则双倍支付。",
                            comment: ""
                        ))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let outcome = doubleOutcome {
                    Text(state.playerCount == 2
                         ? String.localizedStringWithFormat(
                            NSLocalizedString("nine_ball_handoff_formula_two",
                                              value: "让杆翻倍 · %1$d × 2 = %2$d", comment: ""),
                            outcome.base, outcome.total)
                         : String.localizedStringWithFormat(
                            NSLocalizedString("nine_ball_handoff_formula_many",
                                              value: "%1$@ 独付 · %2$d × 2 = %3$d", comment: ""),
                            playerName(outcome.payer), outcome.base, outcome.total))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: "F5C451"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("nine_ball_handoff_formula")
                }

                if !preview.accepted {
                    Text(NSLocalizedString("nine_ball_correct_breaker_hint", value: "请更正本局开球人", comment: ""))
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: "F09892"))
                } else if (doubled || !singleSmall) && pending.kind != .handoff && !deltaPlayers.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(deltaPlayers, id: \.self) { player in
                            VStack(spacing: 5) {
                                Text(playerName(player))
                                    .font(.system(size: 13))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                Text(signedChaseDelta(deltas[player]))
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(deltas[player] > 0 ? Color(hex: "83DA98") : Color(hex: "F09892"))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 49)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }

                if preview.accepted && pending.kind.endsRack {
                    HStack {
                        Text(NSLocalizedString("nine_ball_next_breaker", value: "下局开球", comment: ""))
                            .foregroundStyle(Color.white.opacity(0.65))
                        Spacer()
                        Text(playerName(preview.state.breakerPlayer))
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .foregroundStyle(.white)
                    }
                    .font(.system(size: 12))
                    .padding(11)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        } actions: {
            GeometryReader { proxy in
                HStack(spacing: 10) {
                    Button {
                        pendingTransfer = nil
                        activeChasePlayer = nil
                    } label: {
                        Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: (proxy.size.width - 10) / 3, height: 44)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nine_ball_transfer_cancel")
                    nineBallPrimaryButton(String.localizedStringWithFormat(
                        NSLocalizedString("nine_ball_confirm_event_format", value: "确认%@", comment: ""), chaseTitle(pending.kind)
                    )) {
                        let latest = NineBallChaseReducer().reduce(state: state, intent: pending.intent, at: 0)
                        guard latest.accepted else { return }
                        guard let intent = pending.consume(from: &pendingTransfer) else {
                            showNineBallRetryToast()
                            return
                        }
                        send(intent, expectedContext: pending.context)
                    }
                    .disabled(!preview.accepted)
                    .opacity(preview.accepted ? 1 : 0.4)
                    .accessibilityIdentifier("nine_ball_transfer_confirm")
                }
            }
            .frame(height: 44)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 18)
            .padding(.bottom, 17)
        }
    }

    private func nineBallVisitChoiceButton(title: String, selected: Bool, identifier: String,
                                           action: @escaping () -> Void) -> some View {
        Button {
            VibrationManager.shared.vibrateSelection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(selected ? .white : Color.white.opacity(0.72))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    selected ? Theme.primary : Color.white.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 12)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func nineBallReviewLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color.white.opacity(0.65))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nineBallPlayerOptions(_ pending: NineBallPendingTransfer, continuing: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach((0..<state.playerCount).filter { $0 != pending.player }, id: \.self) { player in
                let selected = (continuing ? pending.continuePlayer : pending.payer) == player
                Button {
                    VibrationManager.shared.vibrateSelection()
                    if continuing { pendingTransfer?.continuePlayer = player }
                    else { pendingTransfer?.payer = player }
                } label: {
                    HStack(spacing: 4) {
                        Text(playerName(player)).lineLimit(1).minimumScaleFactor(0.6)
                        if selected { Image(systemName: "checkmark").font(.system(size: 10)) }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Color(hex: "83DA98") : .white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Color.white.opacity(selected ? 0.13 : 0.06), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(selected ? Color(hex: "83DA98") : Color.white.opacity(0.12), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nine_ball_\(continuing ? "continue" : "payer")_\(player)")
            }
        }
    }

    private func nineBallPrimaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Theme.primary, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func signedChaseDelta(_ value: Int) -> String {
        value > 0 ? "+\(value)" : value < 0 ? "−\(-value)" : "0"
    }

    private func nineBallActionBackground(_ kind: NineBallChaseKind) -> Color {
        switch kind {
        case .normalWin:
            Color(hex: "30D158").opacity(0.45)
        case .foul:
            Color(hex: "D64F4F").opacity(0.45)
        default:
            Color.white.opacity(0.26)
        }
    }

    private func nineBallActionBandColor(_ kind: NineBallChaseKind) -> Color {
        switch kind {
        case .normalWin:
            Color(hex: "30D158").opacity(0.75)
        case .foul:
            Color(hex: "D64F4F").opacity(0.75)
        default:
            Color.white.opacity(0.42)
        }
    }

    private func chasePointDescription(_ kind: NineBallChaseKind, player: Int) -> String {
        let value: Int
        switch kind {
        case .bigGold: value = state.config.bigGold
        case .smallGold: value = state.config.smallGold
        case .goldenNine: value = state.config.goldenNine
        case .normalWin: value = state.config.normalWin
        case .ballInHand: value = state.config.ballInHand
        case .foul: value = state.config.foul
        case .handoff: return NSLocalizedString("nine_ball_no_score", value: "不计分", comment: "")
        }
        if state.isTournament {
            if kind == .foul {
                let points = state.rackFouls[player] == 2 ? state.config.thirdFoul : state.config.foul
                return String.localizedStringWithFormat(nineBallText("nine_ball_foul_opponent_points", "Opponent +%d"), points)
                    + (state.rackFouls[player] == 2 ? " · " + nineBallText("nine_ball_third_foul", "Third-foul loss") : "")
            }
            return "+\(value)"
        }
        if state.usesRackRules {
            if kind == .foul {
                return String.localizedStringWithFormat(NSLocalizedString(
                    state.playerCount == 2 ? "nine_ball_foul_transfer_opponent_format" : "nine_ball_foul_transfer_next_format",
                    value: state.playerCount == 2 ? "本人 −%1$d  对手 +%1$d" : "本人 −%1$d  下家 +%1$d",
                    comment: ""
                ), value)
            }
            return "+\(state.previewWinPoints(player: player, kind: kind))"
        }
        if kind == .foul, state.playerCount > 2 { return "-\(value)" }
        if kind == .foul { return String.localizedStringWithFormat(NSLocalizedString("nine_ball_foul_opponent_points", value: "对手 +%d", comment: ""), value) }
        return "+\(value)"
    }
    private func chaseTitle(_ kind: NineBallChaseKind) -> String {
        switch kind {
        case .bigGold: NSLocalizedString("nine_ball_big_gold", value: "大金", comment: "")
        case .smallGold: NSLocalizedString("nine_ball_small_gold", value: "小金", comment: "")
        case .goldenNine: NSLocalizedString("nine_ball_golden_nine", value: "黄金九", comment: "")
        case .normalWin: NSLocalizedString("nine_ball_normal_win", value: "普胜", comment: "")
        case .ballInHand: NSLocalizedString("nine_ball_ball_in_hand", value: "自由球", comment: "")
        case .foul: NSLocalizedString("nine_ball_foul", value: "犯规", comment: "")
        case .handoff: NSLocalizedString("nine_ball_handoff", value: "让杆", comment: "")
        }
    }

    private func isChaseEventUnavailable(_ kind: NineBallChaseKind, player: Int) -> Bool {
        guard state.usesRackRules else { return false }
        if kind == .bigGold { return player != state.breakerPlayer }
        if state.isTournament { return !state.scoringKinds.contains(kind) }
        return kind == .smallGold && state.playerCount == 2 && !state.config.smallGoldAllPay && player == state.breakerPlayer
    }

    private func beginChaseEvent(_ kind: NineBallChaseKind, player: Int) {
        guard !scoringLocked, !state.finished, !isChaseEventUnavailable(kind, player: player) else { return }
        if state.ruleVersion == 1 {
            send(.chaseEvent(player: player, kind: kind))
            activeChasePlayer = nil
            return
        }
        if state.isTournament {
            activeChasePlayer = nil
            send(.tournamentEvent(player: player, kind: kind), expectedContext: NineBallTransferContext(state: state))
            return
        }
        let pending = NineBallPendingTransfer(
            player: player,
            kind: kind,
            context: NineBallTransferContext(state: state),
            payer: kind == .smallGold && !state.config.smallGoldAllPay ? state.breakerPlayer
                : kind == .normalWin ? (player + state.playerCount - 1) % state.playerCount : nil,
            continuePlayer: kind == .handoff ? (player + state.playerCount - 1) % state.playerCount : nil
        )
        activeChasePlayer = nil
        // C+：让杆操作本身、以及接杆人直接获胜（2 人局原本一键提交）都需要确认弹窗，
        // 用于展示让杆翻倍或选择“中途已换手”。
        let asksHandoffDouble = kind == .handoff
            ? state.isHandoffDoubleEnabled
            : (kind.endsRack && state.hasPendingHandoff(for: player))
        if (state.playerCount == 2 || kind == .foul) && !asksHandoffDouble {
            let preview = NineBallChaseReducer().reduce(state: state, intent: pending.intent, at: 0)
            guard preview.accepted else {
                showNineBallToast(NSLocalizedString("nine_ball_correct_breaker_hint", value: "请更正本局开球人", comment: ""))
                return
            }
            send(pending.intent, expectedContext: pending.context)
        } else {
            VibrationManager.shared.vibrateSelection()
            correctingSmallGoldPayer = kind == .smallGold && pending.payer == player
            pendingTransfer = pending
        }
    }
    private func playerName(_ index: Int) -> String {
        playerNames[safe: index] ?? DefaultParticipantNames.nineBallPlayerNames[safe: index]
            ?? DefaultParticipantNames.numberedPlayer(index + 1)
    }
    private func openEditPanel() {
        guard !showEditPanel else { return }
        editPlayerNames = (0..<state.playerCount).map(playerName)
        editPlayerScores = Array(state.playerPoints.prefix(state.playerCount)).map(String.init)
        showEditPanel = true
    }

    private func adjustEditingScore(player: Int, delta: Int) {
        guard showEditPanel, !scoringLocked, editPlayerScores.indices.contains(player) else { return }
        let current = Int(editPlayerScores[player]) ?? state.playerPoints[safe: player] ?? 0
        editPlayerScores[player] = String(min(9_999, max(state.isTournament ? 0 : -9_999, current + delta)))
    }

    private func applyPlayerEdits() {
        guard !scoringLocked else {
            showEditPanel = false
            return
        }
        if state.isTournament && editPlayerScores.prefix(state.playerCount).contains(where: { Int($0).map { $0 < 0 } ?? true }) {
            showNineBallToast(nineBallText("nine_ball_nonnegative", "Tournament scores must be nonnegative integers."))
            return
        }
        let names = (0..<state.playerCount).map { index in
            let candidate = editPlayerNames[safe: index]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return candidate.isEmpty ? playerName(index) : candidate
        }
        let scores = (0..<state.playerCount).map { index in
            min(9_999, max(-9_999, Int(editPlayerScores[safe: index] ?? "") ?? state.playerPoints[index]))
        }
        if !state.isTournament && state.usesRackRules && scores.reduce(0, +) != 0 {
            showNineBallToast(nineBallText("nine_ball_unbalanced_edit", "The edited scores do not total zero."))
        }
        if let room {
            VibrationManager.shared.vibrateMedium()
            let deltas = scores.indices.map { scores[$0] - state.playerPoints[$0] }
            for seat in 0..<state.playerCount {
                if names[seat] != playerName(seat) {
                    room.submitSpecialty(.rename(seat: seat, name: names[seat]))
                }
                if deltas[seat] != 0 { room.submitSpecialty(.score(seat: seat, delta: deltas[seat])) }
            }
            showEditPanel = false
            return
        }
        if linkedMatch == nil {
            playerNames = Array((names + Array(playerNames.dropFirst(state.playerCount))).prefix(4))
        }
        send(.adminCorrect(playerNames: names, playerPoints: scores))
        showGameOverDialog = false
        showEditPanel = false
    }

    private func displayedEditingScore(for player: Int) -> String {
        guard showEditPanel else { return "\(state.playerPoints[player])" }
        return editPlayerScores[safe: player] ?? "\(state.playerPoints[player])"
    }
    private func applyPenalty(player: Int, amount: Int, receiver: NineBallPenaltyReceiver,
                              blackNine: Bool, name: String, shot: NineBallShot? = nil,
                              shotBalls: [Int]? = nil, gold: Bool = false, endRack: Bool = false, joined: Bool = false) -> Bool {
        guard !scoringLocked, !state.finished else { return false }
        let penalty = NineBallPenaltyRecord(name: name, amount: amount, receiver: receiver, blackNine: blackNine, blackGold: gold, endRack: endRack)
        if let request = pendingShotPenalty, request.player == player {
            let effectiveBalls = shotBalls ?? request.balls
            let intent = NineBallChaseIntent.shotTransfer(
                player: player, kind: .foul, payer: nil, continuePlayer: nil,
                shotBalls: effectiveBalls, joinPrevious: joined,
                penaltyAmount: amount, penaltyReceiver: receiver, penaltyName: name,
                blackNine: blackNine, overrideShotWin: false,
                roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer, blackGold: gold, endRack: endRack
            )
            guard NineBallChaseReducer().reduce(state: state, intent: intent, at: 0).accepted else {
                showNineBallToast(NineBallPenaltyStrings.invalid)
                return false
            }
            pendingShotPenalty = nil
            penaltyPlayer = nil
            send(intent, penalty: penalty, shotBalls: effectiveBalls, joinPrevious: joined)
            return true
        }
        let intent = NineBallChaseIntent.penaltyFoul(player: player, amount: amount, receiver: receiver, blackNine: blackNine)
        guard NineBallChaseReducer().reduce(state: state, intent: intent, at: 0).accepted else {
            showNineBallToast(NineBallPenaltyStrings.invalid)
            return false
        }
        var recordedShot = shot
        recordedShot?.penaltyName = name
        send(intent, penalty: penalty, shot: recordedShot)
        return true
    }

    // A room projection or a restored rack can also change the round number.
    // Give feedback only for an accepted input from this board.
    private func didSubmitPlay(_ intent: NineBallChaseIntent) {
        switch intent {
        case .shotTransfer, .chaseEvent, .chaseTransfer, .checkedChaseTransfer,
             .penaltyFoul, .tournamentEvent, .checkedTournamentEvent, .adminCorrect:
            VibrationManager.shared.vibrateMedium()
        default:
            break
        }
    }

    private func send(_ intent: NineBallChaseIntent, expectedContext: NineBallTransferContext? = nil,
                      penalty: NineBallPenaltyRecord? = nil, shot: NineBallShot? = nil,
                      shotBalls: [Int]? = nil, joinPrevious: Bool = false) {
        guard !scoringLocked else { return }
        let transferContext: NineBallTransferContext?
        switch intent {
        case .chaseTransfer, .tournamentEvent: transferContext = expectedContext ?? NineBallTransferContext(state: state)
        default: transferContext = nil
        }
        if let room {
            guard let adapter = room.adapter as? NativeSpecialtyAdapter,
                  let root = adapter.data(room.projected), let projected = NineBallRoomRules().match(root) else { return }
            let checked: NineBallChaseIntent
            if let transferContext {
                guard let valid = transferContext.validatedIntent(intent, in: projected) else {
                    pendingTransfer = nil
                    activeChasePlayer = nil
                    showNineBallRetryToast()
                    return
                }
                checked = valid.checkingRack(roundNumber: transferContext.roundNumber, breakerPlayer: transferContext.breakerPlayer)
            } else {
                checked = intent
            }
            if let action = NineBallRoomRules.action(checked, in: projected, penaltyName: penalty?.name,
                                                    blackGold: penalty?.blackGold ?? false, endRack: penalty?.endRack ?? false),
               room.submitSpecialty(action) {
                didSubmitPlay(checked)
            }
            return
        }
        sessionStore.sendDerived(
            { reservedState in
                guard let transferContext else { return intent }
                guard let validated = transferContext.validatedIntent(intent, in: reservedState) else {
                    pendingTransfer = nil
                    activeChasePlayer = nil
                    showNineBallRetryToast()
                    return nil
                }
                return validated.checkingRack(
                    roundNumber: transferContext.roundNumber,
                    breakerPlayer: transferContext.breakerPlayer
                )
            },
            linked: linkedMatch,
            completion: { intent, _, next, events in
                didSubmitPlay(intent)
                let writesLocalHistory = linkedMatch == nil
                let previousJoinedAction: DetailedScoreAction? = joinPrevious && writesLocalHistory
                    ? detailedActions.last : nil
                let replacesLastShot = previousJoinedAction?.nineBallShotBalls != nil
                let joinedPayload: [String: Any]? = previousJoinedAction.flatMap { action in
                    let object = action.nineBallPayload
                    return object.isEmpty ? nil : object
                }
                if writesLocalHistory {
                    if replacesLastShot {
                        if !actionLog.isEmpty { actionLog.removeLast() }
                        detailedActions.removeLast()
                    } else {
                        actionCount += 1
                    }
                    actionLog.append(ReducerScoreboardRecordPersistence.snapshot(code: String(describing: intent), scores: next.playerPoints))
                } else {
                    readLinkedRecordContext()
                }
                func recordLocalAction(_ action: @autoclosure () -> DetailedScoreAction) {
                    if writesLocalHistory { detailedActions.append(action()) }
                }
                func payloadJSON(_ fields: [String: Any]) -> String? {
                    (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]))
                        .flatMap { String(data: $0, encoding: .utf8) }
                }
                for event in events {
                    switch event {
                    case .chaseApplied(let player, let scorePlayer, let kind, let delta):
                        var payload: String?
                        if penalty != nil || shot != nil {
                            var fields: [String: Any] = [:]
                            if let item = penalty {
                                fields["penaltyAmount"] = item.amount
                                fields["penaltyReceiver"] = item.receiver.rawValue
                                fields["blackNine"] = item.blackNine
                                fields["penaltyName"] = item.name
                            }
                            if let shot, let object = nineBallShotObject(shot) {
                                fields["chaseShot"] = object
                            }
                            payload = (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]))
                                .flatMap { String(data: $0, encoding: .utf8) }
                        }
                        let baseSummary = penalty.map {
                            "\(playerName(player)) · \($0.name)：\(playerName(scorePlayer)) \(signedChaseDelta(delta))"
                        }
                        recordLocalAction(nineBallDetailedAction(
                            type: kind == .foul ? .foul : .scoreChanged,
                            team: RecordTeam.allCases.indices.contains(scorePlayer)
                                ? RecordTeam.allCases[scorePlayer]
                                : nil,
                            delta: delta,
                            code: penalty == nil
                                ? "nine_ball_\(kind.rawValue)_actor_\(player + 1)_score_\(scorePlayer + 1)"
                                : "nine_ball_penalty_foul",
                            payload: payload,
                            summary: (penalty != nil || shot != nil)
                                ? appendShotSummary(baseSummary ?? "", shot: shot) : nil
                        ))
                    case .chaseTransferred(let player, let kind, let deltas, let payer, let continuePlayer, let roundBefore, let breakerBefore, let nextBreaker, let doubled):
                        var payload: [String: Any] = [
                            "ruleVersion": next.ruleVersion, "actor": player, "deltas": deltas,
                            "chasePlayerDeltas": deltas,
                            "chaseHandoffDoubled": doubled == true,
                            "roundNumber": roundBefore, "breakerBefore": breakerBefore,
                            "nextBreaker": nextBreaker
                        ]
                        if let payer {
                            payload["payer"] = payer
                            payload["chasePayerPlayer"] = payer
                        }
                        if let continuePlayer {
                            payload["continuePlayer"] = continuePlayer
                            payload["chaseContinuePlayer"] = continuePlayer
                        }
                        if let penalty {
                            payload["penaltyAmount"] = penalty.amount
                            payload["penaltyReceiver"] = penalty.receiver.rawValue
                            payload["blackNine"] = penalty.blackNine
                            if penalty.blackGold { payload["blackGold"] = true }
                            if penalty.endRack { payload["endRack"] = true }
                            payload["penaltyName"] = penalty.name
                        }
                        if let shot, let object = nineBallShotObject(shot) {
                            payload["chaseShot"] = object
                        }
                        let payloadString = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]))
                            .flatMap { String(data: $0, encoding: .utf8) }
                        let summary: String
                        if kind == .handoff, let continuePlayer {
                            summary = String.localizedStringWithFormat(
                                NSLocalizedString("nine_ball_handoff_summary_format", value: "%1$@让杆，%2$@继续击球", comment: ""),
                                playerName(player), playerName(continuePlayer)
                            )
                        } else {
                            let changes = (0..<next.playerCount).filter { deltas[$0] != 0 }
                                .map { "\(playerName($0)) \(signedChaseDelta(deltas[$0]))" }.joined(separator: " · ")
                            let third = next.isTournament && kind == .foul && next.roundNumber > roundBefore
                            let label = penalty?.name ?? (third ? nineBallText("nine_ball_third_foul", "Third-foul loss") : chaseTitle(kind))
                            summary = "\(playerName(player)) · \(label)：\(changes)"
                        }
                        let finalSummary = appendShotSummary(summary, shot: shot)
                        recordLocalAction(nineBallDetailedAction(
                            type: kind == .foul ? .foul : (kind == .handoff ? .stateChanged : .scoreChanged),
                            team: RecordTeam.allCases.indices.contains(player) ? RecordTeam.allCases[player] : nil,
                            delta: deltas[player],
                            code: penalty != nil ? "nine_ball_penalty_foul" : "nine_ball_\(next.isTournament ? "tournament" : "transfer")_\(kind.rawValue)",
                            roundNumber: roundBefore, payload: payloadString, summary: finalSummary
                        ))
                        showNineBallToast(finalSummary)
                    case .shotApplied(let player, let kind, let balls, let continuePlayer, let roundBefore, let breakerBefore, let nextBreaker, let endsRound):
                        var fields: [String: Any] = [
                            "ruleVersion": next.ruleVersion,
                            "playerId": player + 1,
                            "actor": player,
                            "chaseEventKind": kind.rawValue,
                            "chaseShotBalls": balls,
                            "chasePlayerDeltas": [0, 0, 0, 0],
                            "chaseContinuePlayer": continuePlayer,
                            "chaseBreakerPlayer": breakerBefore,
                            "chaseNextBreakerPlayer": nextBreaker,
                            "chaseEndsRound": endsRound,
                            "roundNumber": roundBefore
                        ]
                        if let joinedPayload { fields["chaseJoinedPot"] = joinedPayload }
                        let summary: String
                        switch kind {
                        case .pot:
                            summary = String(format: nineBallText("nine_ball_shot_summary_pot", "进球 %@"), balls.map(String.init).joined(separator: ", "))
                        case .miss:
                            summary = nineBallText("nine_ball_shot_summary_miss", "未进换人")
                        default:
                            summary = String(format: nineBallText("nine_ball_shot_summary_correct", "改为 %@ 击球"), playerName(continuePlayer ?? player))
                        }
                        recordLocalAction(nineBallDetailedAction(
                            type: kind == .pot ? .scoreChanged : .stateChanged,
                            team: RecordTeam.allCases.indices.contains(player) ? RecordTeam.allCases[player] : nil,
                            delta: 0,
                            code: "nine_ball_shot_\(kind.rawValue)",
                            roundNumber: roundBefore,
                            payload: payloadJSON(fields),
                            summary: summary
                        ))
                        // A potted ball is already marked on the rail, including its owner.
                        if kind != .pot { showNineBallToast(summary) }
                    case .shotTransferred(let player, let kind, let deltas, let payer, let continuePlayer, let roundBefore, let breakerBefore, let nextBreaker, let endsRound, let penaltyName, let doubled):
                        let effectiveBalls: [Int]? = shotBalls.map { kind == .foul && !endsRound ? $0.filter { $0 != 9 } : $0 }
                        var fields: [String: Any] = [
                            "ruleVersion": next.ruleVersion,
                            "playerId": player + 1,
                            "actor": player,
                            "chaseEventKind": kind.rawValue,
                            "chasePlayerDeltas": deltas,
                            "chaseBreakerPlayer": breakerBefore,
                            "chaseNextBreakerPlayer": nextBreaker,
                            "chaseEndsRound": endsRound,
                            "chaseHandoffDoubled": doubled == true,
                            "roundNumber": roundBefore,
                            "breakerBefore": breakerBefore,
                            "nextBreaker": nextBreaker,
                            "deltas": deltas
                        ]
                        if let effectiveBalls { fields["chaseShotBalls"] = effectiveBalls }
                        if let payer { fields["chasePayerPlayer"] = payer; fields["payer"] = payer }
                        if let continuePlayer { fields["chaseContinuePlayer"] = continuePlayer; fields["continuePlayer"] = continuePlayer }
                        let resolvedPenaltyName = penaltyName ?? penalty?.name
                        if let resolvedPenaltyName { fields["chasePenaltyName"] = resolvedPenaltyName; fields["penaltyName"] = resolvedPenaltyName }
                        if let penalty {
                            fields["penaltyAmount"] = penalty.amount
                            fields["penaltyReceiver"] = penalty.receiver.rawValue
                            fields["blackNine"] = penalty.blackNine
                            if penalty.blackGold { fields["blackGold"] = true }
                            if penalty.endRack { fields["endRack"] = true }
                        }
                        if let joinedPayload { fields["chaseJoinedPot"] = joinedPayload }
                        let summary: String
                        if kind == .handoff, let continuePlayer {
                            summary = String.localizedStringWithFormat(
                                NSLocalizedString("nine_ball_handoff_summary_format", value: "%1$@让杆，%2$@继续击球", comment: ""),
                                playerName(player), playerName(continuePlayer)
                            )
                        } else {
                            let changes = (0..<next.playerCount).filter { deltas[$0] != 0 }
                                .map { "\(playerName($0)) \(signedChaseDelta(deltas[$0]))" }.joined(separator: " · ")
                            let third = next.isTournament && kind == .foul && next.roundNumber > roundBefore
                            let label = resolvedPenaltyName ?? (third ? nineBallText("nine_ball_third_foul", "Third-foul loss") : NineBallShotStrings.kindTitle(kind))
                            summary = "\(playerName(player)) · \(label)：\(changes)"
                        }
                        recordLocalAction(nineBallDetailedAction(
                            type: kind == .foul ? .foul : (kind == .handoff ? .stateChanged : .scoreChanged),
                            team: RecordTeam.allCases.indices.contains(player) ? RecordTeam.allCases[player] : nil,
                            delta: deltas[player],
                            code: resolvedPenaltyName != nil && kind == .foul
                                ? "nine_ball_penalty_foul"
                                : "nine_ball_\(next.isTournament ? "tournament" : "transfer")_\(kind.rawValue)",
                            roundNumber: roundBefore,
                            payload: payloadJSON(fields),
                            summary: summary
                        ))
                        showNineBallToast(summary)
                    case .breakerChanged(let player):
                        let summary = String.localizedStringWithFormat(
                            NSLocalizedString("nine_ball_breaker_changed_format", value: "本局改为%@开球", comment: ""), playerName(player)
                        )
                        recordLocalAction(nineBallDetailedAction(
                            type: .stateChanged, code: "nine_ball_breaker_changed",
                            roundNumber: next.roundNumber, payload: nineBallShotPayloadString(shot), summary: summary
                        ))
                        if !showOpeningBreakerDialog {
                            showNineBallToast(summary)
                        }
                    case .sidesExchanged:
                        recordLocalAction(nineBallDetailedAction(type: .sideChanged, code: "exchange_side"))
                    case .totalsAdjusted:
                        let type: DetailedScoreActionType
                        if case .resetScores = intent { type = .reset } else { type = .stateChanged }
                        recordLocalAction(nineBallDetailedAction(type: type, code: type == .reset ? "reset" : "nine_ball_edit"))
                        if writesLocalHistory, case .adminCorrect = intent {
                            playerNames = (0..<4).map { next.resolvedName(at: $0, fallback: playerNames[safe: $0]) }
                            sessionStore.updateParticipants((0..<next.playerCount).map {
                                .init(id: "player_\($0 + 1)", name: playerNames[$0], role: "player")
                            })
                        }
                    case .matchFinished:
                        recordLocalAction(nineBallDetailedAction(type: .matchFinished, code: "finish"))
                    }
                }
                if writesLocalHistory { persistRecordContext(replacedLastAction: replacesLastShot) }
            },
            afterFinalized: { _, _, next, _ in
                if next.finished { _ = saveRecord() }
            }
        )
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
        matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .nineBall)
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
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
                    showNineBallToast(UserFacingError.message(for: error))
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
                showNineBallToast(UserFacingError.message(for: error))
                return
            }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }
    private func confirmReset() {
        if linkedMatch != nil {
            showNineBallToast(BilliardsWatchLink.resetUnavailableMessage)
            showMenu = false
            return
        }
        if menuConfirm.armOrConfirm(.reset) {
            send(.resetScores)
            showGameOverDialog = false
            showNineBallToast(NSLocalizedString("has_been_reset", value: "已重置", comment: ""))
            showMenu = false
            return
        }
        showNineBallToast(ScoreboardMenuConfirmAction.reset.localizedToast)
    }
    private func confirmFinish() {
        if menuConfirm.armOrConfirm(.finish) {
            if room != nil {
                markFinished()
            } else {
                showMatchEndDialog = true
            }
            showMenu = false
            return
        }
        showNineBallToast(ScoreboardMenuConfirmAction.finish.localizedToast)
    }
    private func confirmSettle() {
        if menuConfirm.armOrConfirm(.settleMatch) {
            if let room {
                room.submitSpecialty(.sport("settle_match", 0, 0))
            } else {
                showMatchEndDialog = true
            }
            showMenu = false
            return
        }
        showNineBallToast(ScoreboardMenuConfirmAction.settleMatch.localizedToast)
    }
    /// 逐杆面板「结束本场」确认后结算（对齐安卓 settleMatch(manualEnd = false)）：
    /// 已完成的一局按自然完赛落库，不置 manualFinishRequested。
    private func finishFromCompletedRack() {
        guard !scoringLocked, !state.finished else { return }
        VibrationManager.shared.vibrateHeavy()
        if let room {
            room.submitSpecialty(.sport("settle_match", 0, 0))
        } else {
            send(.finishMatch)
        }
    }
    private func undo() -> Bool {
        guard room == nil else { return false }
        guard !scoringLocked else { return false }
        return NineBallUndoPolicy.performIfAllowed(
            finished: state.finished,
            gameOverPresented: showGameOverDialog
        ) {
            return sessionStore.undo(linked: linkedMatch) { success, restored in
                guard success else { return }
                VibrationManager.shared.vibrateMedium()
                if linkedMatch != nil {
                    readLinkedRecordContext()
                } else {
                    actionLog = sessionStore.recordContext.actionLog
                    detailedActions = sessionStore.recordContext.detailedActions
                    actionCount = sessionStore.recordContext.actionCount
                }
                showGameOverDialog = restored.finished
            }
        }
    }

    private func nineBallShotObject(_ shot: NineBallShot) -> Any? {
        guard let data = try? JSONEncoder().encode(shot) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func nineBallShotPayloadString(_ shot: NineBallShot?) -> String? {
        guard let shot, let object = nineBallShotObject(shot) else { return nil }
        return (try? JSONSerialization.data(withJSONObject: ["chaseShot": object], options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) }
    }

    private func appendShotSummary(_ summary: String, shot: NineBallShot?) -> String {
        guard let shot else { return summary }
        let detail = NineBallShotStrings.summary(shot, name: playerName)
        return summary.isEmpty ? detail : "\(summary) · \(detail)"
    }

    private func submitShot(_ request: NineBallShotRequest) -> Bool {
        guard !scoringLocked, !state.finished else { return false }
        let intent = NineBallChaseIntent.shotTransfer(
            player: request.player, kind: request.kind, payer: request.payer,
            continuePlayer: request.continuePlayer, shotBalls: request.balls,
            joinPrevious: request.joinPrevious, penaltyAmount: request.penaltyAmount,
            penaltyReceiver: request.penaltyReceiver, penaltyName: request.penaltyName,
            blackNine: request.blackNine, overrideShotWin: request.overrideShotWin,
            roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer
        )
        guard NineBallChaseReducer().reduce(state: state, intent: intent, at: 0).accepted else {
            showNineBallRetryToast()
            return false
        }
        var penalty: NineBallPenaltyRecord?
        if let amount = request.penaltyAmount, let receiver = request.penaltyReceiver {
            penalty = NineBallPenaltyRecord(
                name: request.penaltyName ?? NineBallPenaltyStrings.title,
                amount: amount, receiver: receiver, blackNine: request.blackNine
            )
        }
        send(intent, penalty: penalty, shotBalls: request.balls, joinPrevious: request.joinPrevious)
        return true
    }

    private func handleShotPenalty(_ request: NineBallShotPenaltyRequest) {
        guard !scoringLocked, !state.finished else { return }
        if request.action == .confirmWhite {
            let rules = effectivePenaltyRules
            let black = request.blackNine ?? false
            let gold = request.balls.contains(9) && state.canBlackGold(player: request.player, join: request.joinPrevious)
            let name = gold ? NineBallPenaltyStrings.gold : black ? NineBallPenaltyStrings.black : nineBallText("npen_reason_white", "白球落袋/飞球")
            let amount = gold ? rules.goldAmount(normalWin: state.config.normalWin) : black
                ? rules.blackAmount(goldenNine: state.config.goldenNine, normalWin: state.config.normalWin)
                : max(1, state.config.foul)
            let receiver: NineBallPenaltyReceiver = black || gold ? rules.shotReceiver(gold: gold, count: state.playerCount) : .next
            let intent = NineBallChaseIntent.shotTransfer(
                player: request.player, kind: .foul, payer: nil, continuePlayer: nil,
                shotBalls: request.balls, joinPrevious: request.joinPrevious,
                penaltyAmount: amount, penaltyReceiver: receiver, penaltyName: name,
                blackNine: black, overrideShotWin: false,
                roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer, blackGold: gold, endRack: black || gold
            )
            guard NineBallChaseReducer().reduce(state: state, intent: intent, at: 0).accepted else {
                showNineBallToast(NineBallPenaltyStrings.invalid)
                return
            }
            send(intent, penalty: NineBallPenaltyRecord(name: name, amount: amount, receiver: receiver, blackNine: black, blackGold: gold, endRack: black || gold),
                 shotBalls: request.balls, joinPrevious: request.joinPrevious)
            return
        }
        VibrationManager.shared.vibrateLight()
        pendingShotPenalty = request
        pendingFoulShot = nil
        penaltyPlayer = request.player
    }

    private func nineBallDetailedAction(
        type: DetailedScoreActionType,
        team: RecordTeam? = nil,
        delta: Int? = nil,
        code: String,
        roundNumber: Int? = nil,
        payload: String? = nil,
        summary: String? = nil
    ) -> DetailedScoreAction {
        let participants = (0..<state.playerCount).map { index in
            ParticipantScoreSnapshot(
                id: "player_\(index + 1)",
                name: playerName(index),
                score: state.playerPoints[index],
                role: state.playerCounts[index].map(String.init).joined(separator: ",")
            )
        }
        return DetailedScoreAction(
            type: type,
            epochMilliseconds: ReducerScoreboardRecordPersistence.nowMilliseconds(),
            team: team,
            scores: Array(state.playerPoints.prefix(state.playerCount)),
            roundNumber: roundNumber,
            scoreChange: delta,
            participants: participants,
            operationCode: code,
            operationPayload: payload,
            summary: summary
        )
    }

    private func persistRecordContext(replacedLastAction: Bool = false) {
        sessionStore.updateRecordContext(
            actionLog: actionLog,
            detailedActions: detailedActions,
            actionCount: actionCount,
            replacedLastAction: replacedLastAction
        )
    }
    private func showNineBallToast(_ message: String) {
        toastMessage = message
        showToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { showToast = false }
    }
    private func showNineBallRetryToast() {
        showNineBallToast(NSLocalizedString("nine_ball_state_changed_retry", value: "对局已更新，请重新选择", comment: ""))
    }
    private func requestBack() {
        if room != nil {
            exit()
            return
        }
        let now = Date()
        if exitConfirmDeadline.map({ now <= $0 }) != true {
            exitConfirmDeadline = now.addingTimeInterval(2)
            toastMessage = NSLocalizedString("press_again_to_exit", value: "再按一次退出", comment: "")
            showToast = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                showToast = false
            }
            VibrationManager.shared.vibrateHeavy()
            revealImmersiveChrome()
            return
        }
        exitConfirmDeadline = nil
        exit()
    }

    private func revealImmersiveChrome() {
        chromeVisible = true
        immersiveGeneration += 1
        guard appearance.immersiveMode,
              !showDisplaySettings,
              !showMenu,
              !showEditPanel,
              !hasChaseDialog else { return }
        let hideDelay: TimeInterval
        if let exitConfirmDeadline, Date() <= exitConfirmDeadline {
            hideDelay = max(exitConfirmDeadline.timeIntervalSinceNow, 0) + 0.05
        } else {
            hideDelay = 1.5
        }
        let generation = immersiveGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + hideDelay) {
            guard generation == immersiveGeneration,
                  appearance.immersiveMode,
                  !showDisplaySettings,
                  !showMenu,
                  !showEditPanel,
                  !hasChaseDialog else { return }
            if let exitConfirmDeadline, Date() <= exitConfirmDeadline { return }
            chromeVisible = false
        }
    }

    private func updateImmersiveForBlocking() {
        if showMenu
            || showDisplaySettings
            || showEditPanel
            || hasChaseDialog
            || !appearance.immersiveMode {
            immersiveGeneration += 1
            chromeVisible = true
        } else {
            revealImmersiveChrome()
        }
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
                isEditing: showEditPanel || hasChaseDialog,
                finished: state.finished,
                scoringLocked: scoringLocked
            ) else { return }
            switch intent {
            case .addLeft: beginChaseEvent(.normalWin, player: logicalPlayer(forScreenIndex: 0))
            case .addRight: beginChaseEvent(.normalWin, player: logicalPlayer(forScreenIndex: 1))
            case .subtractLeft, .subtractRight, .undo: _ = undo()
            case .exchangeSides: send(.exchangeSides)
            case .requestSnapshot: break
            }
        }
    }

    private func applyAuthoritativeNineBall(_ update: PhoneWatchLinkService.LinkedSnapshotUpdate) {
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
        playerNames = (0..<4).map { state.resolvedName(at: $0, fallback: playerNames[safe: $0]) }
    }

    private func showBreakerIntroductionIfNeeded() {
        if state.usesRackRules,
           !UserDefaults.standard.bool(forKey: "nineBall14710BreakerIntroSeen") {
            showBreakerIntro = true
        } else {
            onOpeningFlowCompleted?()
        }
    }

    private func openOpeningBreakerPicker() {
        guard canShowOpeningBreakerCue, room == nil,
              !showOpeningBreakerDialog, !showBreakerIntro else { return }
        showOpeningBreakerDialog = true
    }

    private func chooseOpeningBreaker(_ player: Int) {
        guard showOpeningBreakerDialog, canShowOpeningBreakerCue,
              (0..<state.playerCount).contains(player) else { return }
        if player != state.breakerPlayer {
            send(.setOpeningBreaker(player: player))
        }
        guard state.breakerPlayer == player else { return }
        showOpeningBreakerDialog = false
        showBreakerIntroductionIfNeeded()
    }

    private func startNewMatch() {
        let previousIdentityRecord = recordID
        guard !scoringLocked, !isStartingNewMatch else { return }
        if let watchSessionId {
            do {
                try watchLinkService.startNextIntentMatch(sessionId: watchSessionId)
            } catch {
                showNineBallToast(error.localizedDescription)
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
            let activeNames = (0..<state.playerCount).map { playerName($0) }
            // Existing values can be explicit custom choices, including the old default of 8.
            let freshConfig = state.config
            let freshState = NineBallChaseState.initial(
                config: freshConfig,
                playerCount: state.playerCount,
                playerNames: activeNames,
                // A classic match stays classic on rematch; legacy v2 sessions keep
                // upgrading to the current rack-aware rules.
                ruleVersion: state.ruleVersion == 1 ? 1 : 3,
                breakerPlayer: state.initialBreakerPlayer
            )
            let freshStore = BilliardsSessionStore(
                gameType: .nineBall,
                state: freshState,
                reducer: NineBallChaseReducer(),
                participants: activeNames.indices.map {
                    .init(id: "player_\($0 + 1)", name: activeNames[$0], role: "player")
                },
                startedAt: newStartedAt,
                recordID: newRecordID
            )
            freshStore.persistSnapshot { freshSaved in
                isStartingNewMatch = false
                guard freshSaved else { return }
                sessionStore = freshStore
                startedAt = newStartedAt
                recordID = newRecordID
                // 再来一局沿用原座位的人员绑定，否则新记录无法归到“我”名下，
                // “我的记录”会漏掉这一场（与台球/斗地主/射箭/拳击/多人计分一致）。
                ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: newRecordID)
                playerNames = Array((activeNames + Array(repeating: "", count: 4)).prefix(4))
                actionCount = 0
                actionLog.removeAll()
                detailedActions.removeAll()
                editPlayerNames.removeAll()
                editPlayerScores.removeAll()
                activeChasePlayer = nil
                penaltyPlayer = nil
                pendingShotPenalty = nil
                pendingFoulShot = nil
                pendingTransfer = nil
                correctingSmallGoldPayer = false
                showBreakerPicker = false
                openingBreakerEligible = room == nil && freshState.usesRackRules
                    && (try? GroupBilliardsPersistence.shared.source(recordID: newRecordID)) == nil
                showOpeningBreakerDialog = openingBreakerEligible && freshState.canChooseOpeningBreaker
                showBreakerIntro = false
                if !showOpeningBreakerDialog { showBreakerIntroductionIfNeeded() }
                showEditPanel = false
                manualFinishRequested = false
                showGameOverDialog = false
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
        }
    }
    private func syncSnapshot() -> LocalScoreboardDisplayState {
        let leftPlayer = state.playerCount == 2 ? logicalPlayer(forScreenIndex: 0) : 0
        let rightPlayer = state.playerCount == 2 ? logicalPlayer(forScreenIndex: 1) : 1
        var compact = LocalScoreboardDisplayState(
            gameID: GameType.nineBall.canonicalScoreboardIdentifier,
            title: GameType.nineBall.displayName,
            leftName: playerName(leftPlayer),
            rightName: playerName(rightPlayer),
            leftScore: "\(state.playerPoints[leftPlayer])",
            rightScore: "\(state.playerPoints[rightPlayer])",
            leftDetail: nil,
            rightDetail: nil,
            themeID: appearance.theme.rawValue,
            fontID: typographySession.effectivePreference.font.rawValue,
            scoreMultiplier: typographySession.effectivePreference.scoreMultiplier,
            nameMultiplier: typographySession.effectivePreference.nameMultiplier,
            secondaryMultiplier: typographySession.effectivePreference.secondaryMultiplier,
            finished: state.finished,
            revision: 0
        )
        let displayPlayers = (0..<state.playerCount).map { index in
            ScoreboardDisplayPlayer(
                id: "player_\(index)",
                name: playerName(index),
                score: state.playerPoints[index],
                order: index
            )
        }
        compact.externalState = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: state.playerCount > 2 ? .multiGrid : .twoSide,
            orientation: windowIsLandscape ? .landscape : .portrait,
            players: state.playerCount > 2 ? displayPlayers : nil,
            sportState: [
                "chaseRuleVersion": .integer(state.ruleVersion),
                "chaseRoundNumber": .integer(state.roundNumber),
                "chaseBreakerPlayer": .integer(state.breakerPlayer),
                "chasePlayerPoints": .integers(state.playerPoints),
                "chaseSmallGoldAllPay": .boolean(state.config.smallGoldAllPay),
                "chaseGoldRetainsBreak": .boolean(state.config.goldRetainsBreak),
                "chaseFolkBreakRule": .string(state.config.effectiveFolkBreakRule.rawValue),
                "chaseRuleFamily": .string(state.config.ruleFamily.rawValue),
                "chasePointScheme": .string(state.config.pointScheme.rawValue),
                "chaseBreakRule": .string(state.config.breakRule.rawValue),
                "chaseHandoffEnabled": .boolean(state.config.handoffEnabled),
                "chaseHandoffDoubleEnabled": .boolean(state.config.handoffDoubleEnabled == true),
                "chasePendingHandoffFrom": .integer(state.pendingHandoffFrom ?? -1),
                "chasePendingHandoffTo": .integer(state.pendingHandoffTo ?? -1),
                "chasePendingHandoffRound": .integer(state.pendingHandoffRound ?? -1),
                "chaseTotalRacks": .integer(state.config.totalRacks),
                "chaseRackFouls": .integers(state.rackFouls),
                "chasePenaltyRules": .string((roomPenaltyRules ?? state.config.penaltyRules)?.jsonString ?? ""),
                "chasePlayerCount": .integer(state.playerCount),
                "chasePlayerNames": .strings((0..<state.playerCount).map(playerName)),
                "chasePoints": .integerMap([
                    "big_gold": state.config.bigGold,
                    "small_gold": state.config.smallGold,
                    "golden_nine": state.config.goldenNine,
                    "normal_win": state.config.normalWin,
                    "ball_in_hand": state.config.ballInHand,
                    "foul": state.config.foul,
                    "third_foul": state.config.thirdFoul
                ]),
                // 对齐安卓 NineBallScoreScreen：playerCounts 按逻辑玩家顺序，left/right 为 2 人局回退。
                "chasePlayerCounts": .integersArrays(state.playerCounts),
                "chaseLeftCounts": .integers(state.playerCounts.indices.contains(0) ? state.playerCounts[0] : []),
                "chaseRightCounts": .integers(state.playerCounts.indices.contains(1) ? state.playerCounts[1] : []),
                "multiGridColumns": .integer(state.playerCount > 2 ? state.playerCount : 2)
            ]
        )
        if let currentShooter = state.currentShooter {
            compact.externalState?.sportState?["chaseCurrentShooter"] = .integer(currentShooter)
        }
        if state.playerCount > 2 {
            compact.externalState?.teams = displayPlayers.map {
                ScoreboardDisplayTeam(id: $0.id, name: $0.name, score: $0.score ?? 0, order: $0.order)
            }
            if state.finished, let best = state.playerPoints.prefix(state.playerCount).max() {
                let winners = (0..<state.playerCount).filter { state.playerPoints[$0] == best }
                compact.externalState?.result = ScoreboardDisplayResult(
                    ended: true,
                    winnerID: winners.count == 1 ? "player_\(winners[0])" : "draw"
                )
            }
        }
        let multipliers = compact.externalState?.appearance.fontSizeMultipliers
        compact.externalState?.appearance = .init(
            snapshot: appearance,
            fontCode: typographySession.effectivePreference.font.rawValue
        )
        compact.externalState?.appearance.fontSizeMultipliers = multipliers
        return compact
    }
    @discardableResult
    private func saveRecord() -> Bool {
        guard room == nil else { return true }
        if watchSessionId != nil { return true }
        if state.finished, sessionStore.hasCommittedFinishedRecord {
            return true
        }
        let activePlayers: [[String: Any]] = (0..<state.playerCount).map { index in
            ["name": playerName(index), "finalScore": state.playerPoints[index]]
        }
        let winnerIdentity: ScoreboardWinnerIdentity? = {
            guard state.finished,
                  let highestScore = state.playerPoints.prefix(state.playerCount).max() else {
                return nil
            }
            let leaders = (0..<state.playerCount).filter {
                state.playerPoints[$0] == highestScore
            }
            return leaders.count == 1 ? .participant(index: leaders[0]) : nil
        }()
        let success = ReducerScoreboardRecordPersistence.saveRecord(
            id: recordID, gameType: .nineBall, startedAt: startedAt,
            leftName: playerName(0), rightName: playerName(1),
            left: state.playerPoints[0], right: state.playerPoints[1],
            winnerIdentity: winnerIdentity,
            actionCount: actionCount, actions: actionLog, detailedActions: detailedActions, undoStates: sessionStore.undoStates, finished: state.finished, snapshot: state,
            sessionSnapshotData: sessionStore.encodedResumeBundle,
            extra: [
                "playerNames": Array(playerNames.prefix(state.playerCount)),
                "players": activePlayers,
                "billiardsNaturalCompletion": state.finished && !manualFinishRequested,
            ].merging(state.nineBallRecordExtras) { _, current in current },
            projectConfiguration: state.nineBallRecordConfiguration,
            finishedSessionId: sessionStore.sessionId,
            finishedCommitCoordinator: sessionStore.finishedCommitCoordinator,
            replaceCommittedFinishedRecord: sessionStore.shouldReplaceCommittedFinishedRecord
        )
        if success, state.finished, actionCount > 0 {
            sessionStore.markFinishedRecordCommitted()
        }
        if !success {
            showNineBallToast(NSLocalizedString("scoreboard_save_failed", value: "保存失败，请稍后重试", comment: ""))
        }
        return success
    }
}

struct NineBallOpeningBreakerDialog: View {
    let names: [String]
    let breaker: Int
    let onCancel: (() -> Void)?
    let choose: (Int) -> Void
    @State private var selected: Int
    @State private var result: Int?
    @State private var highlighted: Int?
    @State private var task: Task<Void, Never>?

    private let breakerGreen = Color(hex: "2F8542")

    init(names: [String], breaker: Int, onCancel: (() -> Void)? = nil, choose: @escaping (Int) -> Void) {
        self.names = names
        self.breaker = breaker
        self.onCancel = onCancel
        self.choose = choose
        _selected = State(initialValue: min(max(0, breaker), max(0, names.count - 1)))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
            Group {
                if let result {
                    resultContent(result)
                } else {
                    choicesContent
                }
            }
            .padding(names.count == 3 ? 16 : 20)
            .frame(maxWidth: 340)
            .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if let onCancel, result == nil, highlighted == nil {
                    ScoreboardDialogCloseButton(action: onCancel, accessibilityIdentifier: "nine_opening_breaker_close")
                        .padding(4)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("nine_opening_breaker_dialog")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear {
            task?.cancel()
            task = nil
        }
    }

    private var choicesContent: some View {
        VStack(spacing: 14) {
            Text(NSLocalizedString("nine_ball_opening_breaker_title", value: "首局谁开球？", comment: ""))
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: names.count == 3 ? 1 : 2),
                spacing: 8
            ) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    Button {
                        guard highlighted == nil else { return }
                            VibrationManager.shared.vibrateSelection()
                        selected = index
                    } label: {
                        Text(name)
                            .font(.system(size: 15))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 10)
                            .background(
                                highlighted == index ? breakerGreen : Color.white.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        highlighted == nil && index == selected
                                            ? Color(hex: "83DA98") : Color.clear,
                                        lineWidth: 1
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(index == (highlighted ?? selected) ? .isSelected : [])
                    .accessibilityIdentifier("nine_opening_breaker_\(index)")
                }
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                Button(action: drawBreaker) {
                    Text(NSLocalizedString("nine_ball_opening_breaker_random", value: "随机选一人", comment: ""))
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(highlighted != nil)
                .accessibilityIdentifier("nine_opening_breaker_random")

                Button(action: confirm) {
                    Text(NSLocalizedString("ok", value: "确定", comment: ""))
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(breakerGreen, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(highlighted != nil)
                .accessibilityIdentifier("nine_opening_breaker_confirm")
            }
        }
    }

    private func resultContent(_ player: Int) -> some View {
        VStack(spacing: 14) {
            Text(names[safe: player] ?? "")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Image("ic_snooker_cue")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
                Text(NSLocalizedString("nine_ball_opening_breaker_break", value: "开球", comment: ""))
                    .font(.system(size: 20, weight: .medium))
            }
            .foregroundStyle(Color(hex: "83DA98"))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("nine_opening_breaker_result")
    }

    private func drawBreaker() {
        guard result == nil, highlighted == nil, names.count >= 2 else { return }
            VibrationManager.shared.vibrateMedium()
        let order = names.count == 4 ? [0, 1, 3, 2] : Array(names.indices)
        let winnerIndex = Int.random(in: 0..<order.count)
        let winner = order[winnerIndex]
        task?.cancel()
        task = Task { @MainActor in
            for step in 0...10 {
                guard !Task.isCancelled else { return }
                let remaining = 10 - step
                highlighted = order[(winnerIndex + order.count - remaining % order.count) % order.count]
                if remaining == 0 {
                    try? await Task.sleep(nanoseconds: 160_000_000)
                    break
                }
                try? await Task.sleep(nanoseconds: UInt64(65 + step * 10) * 1_000_000)
            }
            guard !Task.isCancelled else { return }
            result = winner
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            choose(winner)
        }
    }

    private func confirm() {
        guard result == nil, highlighted == nil else { return }
            VibrationManager.shared.vibrateMedium()
        let player = selected
        result = player
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            choose(player)
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private extension Array {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
