import Combine
import LinkCore
import OSLog
import RecordCore
import ScoreCore
import SessionCore
import SwiftUI
import UIKit

struct NineBallChaseScoreboardView: View {
    @Environment(\.scoreboardUsageHintCoordinator) private var usageHints
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.scoreboardEntryPresentation) private var entryPresentation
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
    @State private var folkClockNow = Date()
    @State private var folkTimeClock: NineBallFolkTimeClock
    private let folkClockTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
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
    @State private var advancedShotActionID: UUID?
    @State private var penaltyPlayer: Int?
    @State private var pendingShotPenalty: NineBallShotPenaltyRequest?
    @State private var roomPenaltyRules: NineBallPenaltyRules?
    @State private var pendingTransfer: NineBallPendingTransfer?
    @State private var correctingSmallGoldPayer = false
    @State private var showBreakerPicker = false
    @State private var showBreakerIntro = false
    @State private var showOpeningBreakerDialog = false
    @State private var openingBreakerEligible = false
    @State private var exitGuard = ScoreboardDoubleBackExitGuard()
    @State private var toastPresenter: ScoreboardToastPresenter
    @State private var immersiveChrome = ScoreboardImmersiveChromeController()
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
              last.id != advancedShotActionID,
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

    private var isImmersiveBlocked: Bool {
        showDisplaySettings || showMenu || showEditPanel || hasChaseDialog
    }

    private var shouldShowChrome: Bool {
        hasPortraitShotNavigation
            || immersiveChrome.shouldShowChrome(
                immersiveMode: appearance.immersiveMode,
                blocked: isImmersiveBlocked
            )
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
            title: NSLocalizedString("edit", comment: "") + " / " + NSLocalizedString("score_custom_adjust_decrement", comment: ""),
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
        _toastPresenter = State(initialValue: ScoreboardToastPresenter(initialMessage: initialToastMessage))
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
        var restoredFolkElapsedMs: Int64 = 0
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
            if room == nil, initialSetup?.linkedWatchSessionId == nil,
               (initial.folkRulesConfig?.timeLimitMinutes ?? 0) > 0 {
                let startMs = Int64((start.timeIntervalSince1970 * 1_000).rounded())
                let lastActionMs = restoredDetailedActions.compactMap(\.epochMilliseconds).max()
                let lastTimelineMs = bundle.timeline.last?.epochMilliseconds
                restoredFolkElapsedMs = NineBallFolkTimeClock.restoredAccumulatedMs(
                    storedElapsedMs: recordContext?.folkTimeElapsedMs,
                    startedAtMs: startMs,
                    lastActionMs: lastActionMs,
                    bundleUpdatedAtMs: lastTimelineMs
                )
            }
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
        _folkTimeClock = State(initialValue: NineBallFolkTimeClock(
            accumulatedMs: restoredFolkElapsedMs,
            runningSinceMs: nil
        ))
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
    /// 入口统一先展示首次使用说明，关闭后才放行首局开球人弹窗。
    private var entryOpeningPopupsAllowed: Bool { entryPresentation?.openingPopupsAllowed ?? true }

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

    private func cornerNavigation(blackBar: Bool = false) -> some View {
        HStack {
            Button(action: requestBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: ScoreboardConstants.buttonIconSize))
                    .foregroundColor(.white)
                    .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                    .background(Circle().fill(blackBar ? Color.clear : appearance.palette.chrome))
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
                    .background(Circle().fill(blackBar ? Color.clear : appearance.palette.chrome))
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
                        onNext: {
                            advancedShotActionID = completedNineRack?.action.id
                            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                        },
                        onOpenPlayerPanel: { player in activeChasePlayer = player },
                        topSafeInset: topSafeInset,
                        bottomSafeInset: bottomSafeInset,
                        horizontalSafeInset: horizontalSafeInset,
                        portraitLayout: portraitLayout,
                        openingPending: showOpeningBreakerDialog || showBreakerPicker || showBreakerIntro,
                        portraitNavigation: cornerNavigation(blackBar: portraitLayout && (state.playerCount >= 3 || proxy.size.width < 620)),
                        folkTimeExpired: folkTimeExpired,
                        folkElapsedSeconds: folkElapsedSeconds
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                let roomControls = room != nil && !portraitLayout && rows.count == 1 && state.playerCount >= 3
                let controlInset = ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize
                // 三/四人竖屏独立黑色导航栏不属于任何玩家，避免点击空白处触发记分。
                let hasBar = portraitLayout && state.playerCount >= 3 && !showEditPanel
                let fourBarHeight = Theme.NineBall.fourPortraitBarHeight(bottomSafeInset: bottomSafeInset)
                let clearance = hasBar ? fourBarHeight : Theme.NineBall.statsClearance
                let gridBottom = portraitLayout ? (hasBar ? fourBarHeight : bottomSafeInset + clearance) : 0
                // 四人竖屏胶囊仅在本机民间 limit 存在时显示（高 24、距安全区 4），首行顶部预留 inset + 28；
                // 3 人竖屏保留原 32 高胶囊预留。
                let fourCapsuleVisible = hasBar && state.playerCount == 4 && folkProgressText != nil
                let hasPortraitRack = portraitLayout && state.playerCount > 2 && state.playerCount != 4
                    && state.usesRackRules && !state.finished && !showEditPanel
                let gridTop = topSafeInset + (fourCapsuleVisible
                    ? Theme.NineBall.fourPortraitProgressReserve
                    : (hasPortraitRack ? Theme.padding + Theme.NineBall.rackHeight : 0))
                let columns = max(1, rows.first?.count ?? 0)
                let sharedWidthLimit = state.playerCount > 2 && !showEditPanel
                    ? ScoreboardPlayerGridLayout.nineBallScoreWidthLimit(
                        scores: (0..<state.playerCount).map { displayedEditingScore(for: $0) },
                        columns: columns, columnWidth: proxy.size.width / CGFloat(columns),
                        edgeInset: horizontalSafeInset, font: typographySession.effectivePreference.font
                    ) : nil
                VStack(spacing: spacing) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                        let cellWidth = (
                            proxy.size.width - spacing * CGFloat(max(0, row.count - 1))
                        ) / CGFloat(max(1, row.count))
                        let cellHeight = (
                            max(0, proxy.size.height - gridTop - gridBottom - spacing * CGFloat(max(0, rows.count - 1)))
                        ) / CGFloat(max(1, rows.count))
                        let top = rowIndex == 0 ? gridTop : 0
                        let bottom = !hasBar && rowIndex == rows.count - 1 ? gridBottom : 0
                        HStack(spacing: spacing) {
                            ForEach(Array(row.enumerated()), id: \.offset) { columnIndex, screenIndex in
                                nineBallPlayerColumn(
                                    player: logicalPlayer(forScreenIndex: screenIndex),
                                    screenIndex: screenIndex,
                                    width: cellWidth,
                                    height: cellHeight + top + bottom,
                                    sharedWidthLimit: sharedWidthLimit,
                                    leadingSafeInset: columnIndex == 0 ? horizontalSafeInset : 0,
                                    trailingSafeInset: columnIndex == row.count - 1 ? horizontalSafeInset : 0,
                                    topSafeInset: top + (roomControls ? controlInset - Theme.sm : 0),
                                    bottomSafeInset: bottom,
                                    portraitLayout: portraitLayout
                                )
                            }
                        }
                    }
                    if hasBar {
                        cornerNavigation(blackBar: true)
                            .scoreboardEntryControls(opening: hasChaseDialog || !shouldShowChrome, reservesSpace: true)
                            .padding(.top, Theme.NineBall.portraitBarPadding)
                            .padding(.bottom, max(Theme.NineBall.portraitBarPadding, bottomSafeInset))
                            .frame(maxWidth: .infinity)
                            .background(Color.black)
                    }
                }
                }
            }
            .overlay(alignment: .top) {
                GeometryReader { overlayProxy in
                    let overlayPortrait = overlayProxy.size.width < overlayProxy.size.height
                    let overlayWindowInsets = activeWindowSafeAreaInsets
                    let overlayTopInset = overlayPortrait
                        ? max(overlayProxy.safeAreaInsets.top, overlayWindowInsets.top)
                        : 0
                    VStack(spacing: 0) {
                        if overlayPortrait, state.playerCount == 4, shotTable == nil, !showEditPanel,
                           let progress = folkProgressText {
                            Text(progress)
                                .textCase(pairBoardLabelCase)
                                .font(.system(size: 15, weight: .medium).monospacedDigit())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.67)
                                .padding(.horizontal, 12)
                                .frame(height: 24)
                                .background(Theme.NineBall.rackBackground, in: Capsule())
                                .padding(.top, overlayTopInset + 4)
                                .allowsHitTesting(false)
                                .accessibilityIdentifier("nine_rack_status")
                        } else if state.usesRackRules, !state.finished, !showEditPanel, shotTable == nil {
                            Text(folkProgressText
                                 ?? NineBallChaseText.rackLabel(state.roundNumber, total: state.isTournament ? state.config.totalRacks : 0))
                                .textCase(pairBoardLabelCase)
                                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(.horizontal, Theme.Inset.field).frame(height: Theme.NineBall.rackHeight)
                                .background(Theme.NineBall.rackBackground, in: Capsule())
                                .padding(.top, overlayTopInset + Theme.padding)
                                .allowsHitTesting(false)
                                .accessibilityIdentifier("nine_rack_status")
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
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
                    ScoreboardEditDoneButton(identifier: "scoreboard_edit_done") {
                        guard !scoringLocked else { return }
                        applyPlayerEdits()
                        revealImmersiveChrome()
                    }
                    .disabled(scoringLocked)
                }

                if !hasPortraitShotNavigation && (windowIsLandscape || state.playerCount < 3) && !showEditPanel && !hasChaseDialog {
                    VStack {
                        Spacer()
                        let hasStatsBar = state.playerCount == 2 && windowIsLandscape && shotTable == nil
                        cornerNavigation().padding(.bottom, hasStatsBar ? Theme.Inset.panelBottom : Theme.NineBall.navigationInset)
                            .scoreboardEntryControls()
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
                .zIndex(NineBallScoreboardLayerZIndex.gameOver)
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
                dialogs.action(player: player)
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
                                     blackNine: blackNine, name: name, shotBalls: balls,
                                     gold: gold, endRack: endRack, joined: joined)
                    },
                    onClose: closePenaltyDialog
                )
                .zIndex(NineBallScoreboardLayerZIndex.penaltyDialog)
            }
            if let pending = pendingTransfer {
                dialogs.transfer(pending)
                    .zIndex(NineBallScoreboardLayerZIndex.transferDialog)
            }
            if showBreakerPicker {
                dialogs.breakerPicker
                    .zIndex(NineBallScoreboardLayerZIndex.breakerPicker)
            }
            if entryOpeningPopupsAllowed, showOpeningBreakerDialog {
                NineBallOpeningBreakerDialog(
                    names: (0..<state.playerCount).map(playerName),
                    breaker: state.breakerPlayer
                ) { player in
                    chooseOpeningBreaker(player)
                }
                .zIndex(NineBallScoreboardLayerZIndex.openingBreaker)
            }
            if entryOpeningPopupsAllowed, showBreakerIntro {
                dialogs.breakerIntro
                    .zIndex(NineBallScoreboardLayerZIndex.breakerIntro)
            }
            if let toastMessage = toastPresenter.message {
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
            if room == nil && watchSessionId == nil {
                PlaySessionTracker.shared.bindActiveBoard(
                    recordID: recordID,
                    isResume: initialResumeSessionId != nil
                )
            }
            appearance = .current(styleID: typographySession.styleID)
            if let watchSessionId,
               let update = watchLinkService.attachPage(sessionId: watchSessionId) {
                applyAuthoritativeNineBall(update)
            }
            resumeFolkClockIfNeeded()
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
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background, .inactive:
                pauseFolkClockAndSync(persist: !suppressExitSnapshot && watchSessionId == nil)
            case .active:
                resumeFolkClockIfNeeded()
            @unknown default:
                break
            }
        }
        .onReceive(folkClockTimer) { now in
            handleFolkClockTick(now)
        }
        .onChange(of: state.roundNumber) { previous, current in
            // 到点打完当前局：简易计分在每局结束时检查时间上限（对齐鸿蒙 `checkFolkEnd`）。
            guard current > previous, isTimedFolkLocal, !state.finished, state.table == nil,
                  let rules = state.folkRulesConfig, rules.timeFinishCurrentRack else { return }
            let now = Date()
            let elapsed = folkTimeClock.elapsedSeconds(at: nowMilliseconds(now))
            guard rules.timeExpired(elapsed) else { return }
            pauseFolkClockAndSync(at: now, persist: false)
            manualFinishRequested = false
            send(.finishMatch)
        }
        .onChange(of: state.finished) { _, finished in
            guard room == nil else { return }
            if finished {
                pauseFolkClockAndSync(persist: false)
                // 到点/到限立即结束会绕过弹窗自身的确认流程，必须收起残留弹窗，
                // 否则它们与终局弹窗叠层并抢占交互。
                dismissTransientDialogsOnFinish()
                showGameOverDialog = true
            } else {
                resumeFolkClockIfNeeded()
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
                resetMatchDialogs()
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
            pauseFolkClockAndSync(persist: !skipSave && !suppressExitSnapshot)
            if room == nil && watchSessionId == nil {
                PlaySessionTracker.shared.unbindBoard(recordID: recordID)
            }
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
        .scoreboardRecordDetailCover(
            isPresented: $showFinishedRecordDetail,
            recordID: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId) ?? recordID
        )
        .scoreboardRoomInvitation(
            enabled: watchSessionId == nil && !state.finished,
            capture: {
                if hasLocalOnlyCoScoringRules {
                    showNineBallToast(NSLocalizedString(
                        "nine_ball_local_room_limit",
                        value: "九球民间规则（指定球奖励、局数/分数限制或逐杆模式）暂仅支持本机计分",
                        comment: ""
                    ))
                    return nil
                }
                let rules = NineBallRoomRules()
                let checkpoint = rules.boardSeed(state, playerNames: playerNames,
                                                 startedAt: Int(CoScoringBoardInvitation.milliseconds(startedAt)),
                                                 actions: CoScoringBoardActionRows.encode(detailedActions))
                return .specialty(rules, root: checkpoint, recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private var isTimedFolkLocal: Bool {
        room == nil && watchSessionId == nil && (state.folkRulesConfig?.timeLimitMinutes ?? 0) > 0
    }

    private func nowMilliseconds(_ date: Date = Date()) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1_000).rounded())
    }

    private func resumeFolkClockIfNeeded(at date: Date = Date()) {
        guard isTimedFolkLocal, !state.finished, scenePhase == .active else { return }
        folkClockNow = date
        folkTimeClock.resume(at: nowMilliseconds(date))
    }

    private func pauseFolkClockAndSync(at date: Date = Date(), persist: Bool) {
        guard isTimedFolkLocal else { return }
        folkClockNow = date
        let elapsed = folkTimeClock.pause(at: nowMilliseconds(date))
        sessionStore.updateFolkTimeElapsedMs(elapsed, persist: persist)
    }

    private var folkElapsedSeconds: Int {
        guard isTimedFolkLocal else { return 0 }
        return folkTimeClock.elapsedSeconds(at: nowMilliseconds(folkClockNow))
    }

    private var folkTimeExpired: Bool {
        guard isTimedFolkLocal, let rules = state.folkRulesConfig else { return false }
        return rules.timeExpired(folkElapsedSeconds)
    }

    /// 民间追分结束条件进度（对齐鸿蒙 `folkProgress`）：有局数上限时显示 当前/上限，
    /// 有目标分时追加「目标 N 分」，有时间上限时显示倒计时或时间已到状态。
    private var folkProgressText: String? {
        guard room == nil, watchSessionId == nil else { return nil }
        return NineBallChaseText.folkProgressText(state: state, elapsedSeconds: folkElapsedSeconds)
    }

    /// 到点立即结束（对齐鸿蒙 `checkFolkTimeTick`）：仅民间规则、本机、未结束时触发。
    private func handleFolkClockTick(_ now: Date) {
        folkClockNow = now
        guard isTimedFolkLocal, folkTimeClock.isRunning, !state.finished, !scoringLocked,
              let rules = state.folkRulesConfig else { return }
        let elapsed = folkTimeClock.elapsedSeconds(at: nowMilliseconds(now))
        guard rules.shouldEndImmediately(elapsed) else { return }
        pauseFolkClockAndSync(at: now, persist: false)
        manualFinishRequested = false
        send(.finishMatch)
    }

    /// 指定球奖励、局数/目标分限制与逐杆模式暂仅支持本机计分（对齐鸿蒙 `hasLocalOnlyCoScoringRules`）。
    private var hasLocalOnlyCoScoringRules: Bool {
        let folk = state.folkRulesConfig
        return folk?.enabled == true || folk?.hasLimit == true || (state.config.shotBallCount ?? 0) > 0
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
        case 2: return Theme.NineBall.thirdPlayer
        default: return Theme.NineBall.fourthPlayer
        }
    }

    private func nineBallPlayerColumn(
        player: Int,
        screenIndex: Int,
        width: CGFloat,
        height: CGFloat,
        sharedWidthLimit: CGFloat?,
        leadingSafeInset: CGFloat,
        trailingSafeInset: CGFloat,
        topSafeInset: CGFloat,
        bottomSafeInset: CGFloat,
        portraitLayout: Bool
    ) -> some View {
        let usableHeight = max(1, height - topSafeInset - bottomSafeInset)
        let compact = usableHeight < 340 || width < 230
        let fourPortrait = portraitLayout && state.playerCount == 4
        let fourPortraitMetrics = fourPortrait ? NineBallFourPortraitStatMetrics.resolve(panelHeight: usableHeight) : nil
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
                scoreAvailableWidth: sharedWidthLimit == nil ? nil : .greatestFiniteMagnitude,
                reservedHeight: showEditPanel ? 44 : (compact ? 48 : 58),
                isLargeScreen: Theme.usesPadLayout
            )
        )
        let regularScoreSize = min(typography.linkedScoreSize, sharedWidthLimit ?? .greatestFiniteMagnitude)
        let displayedScoreSize = showEditPanel
            ? ScoreboardLayoutMetrics.editMainScoreFontSize(regularSize: regularScoreSize)
            : regularScoreSize
        return ZStack {
            VStack(spacing: showEditPanel ? typography.nameToScoreSpacing : 0) {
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
                                    .foregroundStyle(Theme.NineBall.gold)
                                    .padding(.horizontal, Theme.Inset.compact)
                                    .padding(.vertical, Theme.Inset.tight)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Theme.NineBall.gold.opacity(0.85), lineWidth: 1)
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
                .fixedSize(horizontal: false, vertical: portraitLayout && state.playerCount > 2 && !showEditPanel)
                .padding(.horizontal, state.playerCount == 2 && !portraitLayout && state.usesRackRules && !showEditPanel ? Theme.NineBall.rackTitleInset : Theme.spacing)
                .padding(.top, {
                    if showEditPanel { return topSafeInset }
                    if let metrics = fourPortraitMetrics {
                        return topSafeInset + metrics.nameTopExtra
                    }
                    let baseTop = topSafeInset + (compact ? Theme.spacing : Theme.Inset.block)
                    let capsuleVisible = state.usesRackRules && !state.finished && !showEditPanel && shotTable == nil
                    // 三人横屏整排同步避让中间的局次标签，保证比分基线一致。
                    let needsCapsuleClearance = capsuleVisible && (
                        (portraitLayout && state.playerCount == 2 && player == 0)
                        || (!portraitLayout && state.playerCount == 3)
                    )
                    return needsCapsuleClearance ? baseTop + 40 : baseTop
                }())

                if showEditPanel {
                    nineBallScoreContent(
                        player: player,
                        scoreText: scoreText,
                        displayedScoreSize: min(displayedScoreSize, max(1, usableHeight - 56 - typography.nameToScoreSpacing) * 0.8)
                    )
                    .padding(.horizontal, Theme.xs)
                } else {
                    GeometryReader { scoreArea in
                        let scoreFactor: CGFloat = fourPortrait ? 0.9 : 0.85
                        let scoreFloor: CGFloat = fourPortrait ? 24 : 1
                        nineBallScoreContent(
                            player: player,
                            scoreText: scoreText,
                            displayedScoreSize: max(scoreFloor, min(displayedScoreSize, scoreArea.size.height * scoreFactor))
                        )
                        .padding(.horizontal, Theme.xs)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }

                if !showEditPanel && state.playerCount == 2 && !portraitLayout {
                    let counts = state.scoringKinds.map { state.playerCounts[player][NineBallChaseKind.allCases.firstIndex(of: $0) ?? 0] }
                    DisplayChaseStatsStrip(stats: counts, bandHeight: 54, fontCode: typographySession.effectivePreference.font.rawValue,
                                           scoreboardLabels: state.scoringKinds.map(\.chaseTitle))
                        .clipShape(UnevenRoundedRectangle(
                            topLeadingRadius: screenIndex == 0 ? 27 : 0,
                            bottomLeadingRadius: screenIndex == 0 ? 27 : 0,
                            bottomTrailingRadius: screenIndex == 1 ? 27 : 0,
                            topTrailingRadius: screenIndex == 1 ? 27 : 0
                        ))
                        .padding(screenIndex == 0 ? .leading : .trailing, Theme.NineBall.statsSideInset)
                        .padding(.bottom, Theme.Inset.field)
                } else if !showEditPanel {
                    // 安卓 NineBallScoreScreen ChaseStatGrid（edgeToEdge 横排 3-4 人）：
                    // 3 列 × 2 行、1pt 缝隙、白 11% 直角格、标签 13pt/白 78%、数值 16pt Bold；
                    // 4 人竖屏按面板高度分级压缩（<220 -> 56pt / 220..<260 -> 68pt / >=260 -> 85pt）。
                    VStack(spacing: portraitLayout ? 0 : 1) {
                        chaseStatRow(
                            player: player,
                            kinds: Array(state.scoringKinds.prefix((state.scoringKinds.count + 1) / 2)),
                            compact: compact,
                            fourPortraitMetrics: fourPortraitMetrics
                        )
                        chaseStatRow(
                            player: player,
                            kinds: Array(state.scoringKinds.dropFirst((state.scoringKinds.count + 1) / 2)),
                            compact: compact,
                            fourPortraitMetrics: fourPortraitMetrics
                        )
                    }
                    .frame(height: fourPortraitMetrics?.barHeight)
                }
            }
            .padding(.leading, leadingSafeInset)
            .padding(.trailing, trailingSafeInset)
            .padding(.bottom, bottomSafeInset)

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

    private func chaseStatRow(
        player: Int,
        kinds: [NineBallChaseKind],
        compact: Bool,
        fourPortraitMetrics: NineBallFourPortraitStatMetrics? = nil
    ) -> some View {
        let labelSize = fourPortraitMetrics?.labelFont ?? 13
        let labelMinScale = fourPortraitMetrics?.labelMinScale ?? 0.6
        let valueSize = fourPortraitMetrics?.valueFont ?? 16
        let verticalPad = fourPortraitMetrics?.verticalPadding ?? (compact ? Theme.Inset.mini : Theme.Inset.compact)
        return HStack(spacing: 1) {
            ForEach(kinds, id: \.self) { kind in
                let index = NineBallChaseKind.allCases.firstIndex(of: kind) ?? 0
                VStack(spacing: 0) {
                    Text(kind.gridTitle)
                        .textCase(state.playerCount == 2 ? pairBoardLabelCase : nil)
                        .font(.system(size: labelSize, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(labelMinScale)
                    Text("\(state.playerCounts[player][index])")
                        .font(typographySession.effectivePreference.font.swiftUIFont(size: valueSize, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .frame(
                    maxWidth: .infinity,
                    minHeight: fourPortraitMetrics == nil ? (compact ? 33 : 40) : 0,
                    maxHeight: fourPortraitMetrics == nil ? nil : .infinity
                )
                .padding(.horizontal, Theme.xs)
                .padding(.vertical, verticalPad)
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
                    .sharedScoreSize(displayedScoreSize)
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
            .scoreboardEditControlRow()
        } else {
            Text(scoreText)
                .font(typographySession.effectivePreference.font.swiftUIFont(size: displayedScoreSize))
                .sharedScoreSize(displayedScoreSize)
                .lineLimit(1)
                .monospacedDigit()
        }
    }

    private var dialogs: NineBallChaseDialogs {
        NineBallChaseDialogs(
            state: state, scoringLocked: scoringLocked, penaltyPanelEnabled: penaltyPanelEnabled,
            playerName: playerName, activeChasePlayer: $activeChasePlayer, penaltyPlayer: $penaltyPlayer,
            pendingTransfer: $pendingTransfer, correctingSmallGoldPayer: $correctingSmallGoldPayer,
            showBreakerPicker: $showBreakerPicker, showBreakerIntro: $showBreakerIntro,
            beginChaseEvent: beginChaseEvent, confirmTransfer: confirmTransfer,
            selectBreaker: selectBreaker, onOpeningFlowCompleted: onOpeningFlowCompleted,
            folkRewardEnabled: room == nil && watchSessionId == nil,
            awardFolkReward: awardFolkReward
        )
    }

    private func awardFolkReward(player: Int, ball: Int) {
        guard !scoringLocked, !state.finished, state.table == nil else { return }
        let intent = NineBallChaseIntent.folkReward(player: player, ball: ball)
        guard NineBallChaseReducer().reduce(state: state, intent: intent, at: 0).accepted else { return }
        send(intent)
    }

    private func selectBreaker(_ player: Int) {
        if openingBreakerEligible, state.canChooseOpeningBreaker {
            if player != state.breakerPlayer {
                send(.setOpeningBreaker(player: player))
            }
        } else {
            send(NineBallChaseIntent.setBreaker(player: player)
                .checkingRack(roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer))
        }
    }

    private func confirmTransfer(_ pending: NineBallPendingTransfer) {
        let latest = NineBallChaseReducer().reduce(state: state, intent: pending.intent, at: 0)
        guard latest.accepted else { return }
        guard let intent = pending.consume(from: &pendingTransfer) else {
            showNineBallRetryToast()
            return
        }
        send(intent, expectedContext: pending.context)
    }

    private func beginChaseEvent(_ kind: NineBallChaseKind, player: Int) {
        guard !scoringLocked, !state.finished, !state.isChaseEventUnavailable(kind, player: player) else { return }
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

    private func closePenaltyDialog() {
        penaltyPlayer = nil
        pendingShotPenalty = nil
    }

    private func dismissTransientDialogsOnFinish() {
        activeChasePlayer = nil
        penaltyPlayer = nil
        pendingShotPenalty = nil
        pendingTransfer = nil
        showBreakerPicker = false
        showOpeningBreakerDialog = false
        showBreakerIntro = false
        correctingSmallGoldPayer = false
        showMenu = false
    }

    /// 本机和手表再开一场都清空旧局操作，开球引导仍按各自入口决定。
    private func resetMatchDialogs() {
        editPlayerNames.removeAll()
        editPlayerScores.removeAll()
        activeChasePlayer = nil
        closePenaltyDialog()
        pendingTransfer = nil
        correctingSmallGoldPayer = false
        showBreakerPicker = false
    }

    private func applyPenalty(player: Int, amount: Int, receiver: NineBallPenaltyReceiver,
                              blackNine: Bool, name: String,
                              shotBalls: [Int]? = nil, gold: Bool = false, endRack: Bool = false, joined: Bool = false) -> Bool {
        guard !scoringLocked, !state.finished else { return false }
        let penalty = NineBallPenaltyRecord(name: name, amount: amount, receiver: receiver, blackNine: blackNine, blackGold: gold, endRack: endRack)
        if let request = pendingShotPenalty, request.player == player {
            return submitShotPenalty(request, penalty: penalty, balls: shotBalls ?? request.balls,
                                     joined: joined, closeDialog: true)
        }
        let intent = NineBallChaseIntent.penaltyFoul(player: player, amount: amount, receiver: receiver, blackNine: blackNine)
        guard NineBallChaseReducer().reduce(state: state, intent: intent, at: 0).accepted else {
            showNineBallToast(NineBallPenaltyStrings.invalid)
            return false
        }
        send(intent, penalty: penalty)
        return true
    }

    // A room projection or a restored rack can also change the round number.
    // Give feedback only for an accepted input from this board.
    private func didSubmitPlay(_ intent: NineBallChaseIntent) {
        switch intent {
        case .shotTransfer, .chaseEvent, .chaseTransfer, .checkedChaseTransfer,
             .penaltyFoul, .tournamentEvent, .checkedTournamentEvent, .adminCorrect:
            VibrationManager.shared.vibrateMedium()
        case .folkReward:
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
                let projector = NineBallRecordProjector(
                    next: next, playerName: playerName, penalty: penalty, shot: shot,
                    shotBalls: shotBalls, joinedPayload: joinedPayload
                )
                for event in events {
                    let output = projector.project(
                        event, intent: intent, writesLocalHistory: writesLocalHistory,
                        showOpeningBreakerDialog: showOpeningBreakerDialog
                    )
                    if let action = output.action { detailedActions.append(action) }
                    if let toast = output.toast { showNineBallToast(toast) }
                    if writesLocalHistory, case .totalsAdjusted = event, case .adminCorrect = intent {
                        playerNames = (0..<4).map { next.resolvedName(at: $0, fallback: playerNames[safe: $0]) }
                        sessionStore.updateParticipants((0..<next.playerCount).map {
                            .init(id: "player_\($0 + 1)", name: playerNames[$0], role: "player")
                        })
                    }
                }
                if writesLocalHistory {
                    if case .resetScores = intent, isTimedFolkLocal {
                        folkClockNow = Date()
                        folkTimeClock.reset(runningAt: scenePhase == .active ? nowMilliseconds(folkClockNow) : nil)
                    }
                    persistRecordContext(replacedLastAction: replacesLastShot)
                }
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
        pauseFolkClockAndSync(persist: false)
        sessionStore.persistSnapshot { success in
            guard success else {
                resumeFolkClockIfNeeded()
                return
            }
            Task { @MainActor in
                do {
                    try await MatchEndSession.pause(sessionID: sessionStore.sessionId)
                    suppressExitSnapshot = true
                    performScoreboardExit(
                        onNavigationBack: onNavigationBack,
                        dismiss: dismiss
                    )
                } catch {
                    resumeFolkClockIfNeeded()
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
        guard room != nil else {
            showMenu = false
            showMatchEndDialog = true
            return
        }
        if menuConfirm.armOrConfirm(.finish) {
            markFinished()
            showMenu = false
            return
        }
        showNineBallToast(ScoreboardMenuConfirmAction.finish.localizedToast)
    }

    private func confirmSettle() {
        guard let room else {
            showMenu = false
            showMatchEndDialog = true
            return
        }
        if menuConfirm.armOrConfirm(.settleMatch) {
            room.submitSpecialty(.sport("settle_match", 0, 0))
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
            let penalty = NineBallPenaltyRecord(name: name, amount: amount, receiver: receiver,
                                                blackNine: black, blackGold: gold, endRack: black || gold)
            _ = submitShotPenalty(request, penalty: penalty, balls: request.balls,
                                  joined: request.joinPrevious, closeDialog: false)
            return
        }
        VibrationManager.shared.vibrateLight()
        pendingShotPenalty = request
        penaltyPlayer = request.player
    }

    private func submitShotPenalty(
        _ request: NineBallShotPenaltyRequest, penalty: NineBallPenaltyRecord,
        balls: [Int], joined: Bool, closeDialog: Bool
    ) -> Bool {
        let intent = NineBallChaseIntent.shotTransfer(
            player: request.player, kind: .foul, payer: nil, continuePlayer: nil,
            shotBalls: balls, joinPrevious: joined,
            penaltyAmount: penalty.amount, penaltyReceiver: penalty.receiver, penaltyName: penalty.name,
            blackNine: penalty.blackNine, overrideShotWin: false,
            roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer,
            blackGold: penalty.blackGold, endRack: penalty.endRack
        )
        guard NineBallChaseReducer().reduce(state: state, intent: intent, at: 0).accepted else {
            showNineBallToast(NineBallPenaltyStrings.invalid)
            return false
        }
        if closeDialog { closePenaltyDialog() }
        send(intent, penalty: penalty, shotBalls: balls, joinPrevious: joined)
        return true
    }

    private func persistRecordContext(replacedLastAction: Bool = false) {
        sessionStore.updateRecordContext(
            actionLog: actionLog,
            detailedActions: detailedActions,
            actionCount: actionCount,
            replacedLastAction: replacedLastAction,
            folkTimeElapsedMs: isTimedFolkLocal ? folkTimeClock.elapsedMs(at: nowMilliseconds()) : nil
        )
    }
    private func showNineBallToast(_ message: String) {
        toastPresenter.show(message)
    }

    private func showNineBallRetryToast() {
        showNineBallToast(NSLocalizedString("nine_ball_state_changed_retry", value: "对局已更新，请重新选择", comment: ""))
    }
    private func requestBack() {
        if room != nil {
            exit()
            return
        }
        if !exitGuard.armOrConfirm() {
            showNineBallToast(ScoreboardDoubleBackExitGuard.localizedPrompt)
            VibrationManager.shared.vibrateHeavy()
            revealImmersiveChrome()
            return
        }
        exit()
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

    private func exit() {
        if room != nil, let onNavigationBack {
            onNavigationBack()
            return
        }
        if let id = watchSessionId {
            watchLinkService.leaveSessionIfMatchFinished(id)
        }
        let skipSave = watchSessionId != nil || suppressExitSnapshot
        pauseFolkClockAndSync(persist: !skipSave)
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
                let nextTimedFolk = room == nil && watchSessionId == nil
                    && (freshState.folkRulesConfig?.timeLimitMinutes ?? 0) > 0
                folkClockNow = newStartedAt
                folkTimeClock.reset(runningAt: nextTimedFolk ? nowMilliseconds(newStartedAt) : nil)
                if room == nil && watchSessionId == nil {
                    PlaySessionTracker.shared.bindActiveBoard(
                        recordID: newRecordID,
                        isResume: false,
                        atMs: nowMilliseconds(newStartedAt)
                    )
                }
                // 再来一局沿用原座位的人员绑定，否则新记录无法归到“我”名下，
                // “我的记录”会漏掉这一场（与台球/斗地主/射箭/拳击/多人计分一致）。
                ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: newRecordID)
                playerNames = Array((activeNames + Array(repeating: "", count: 4)).prefix(4))
                actionCount = 0
                actionLog.removeAll()
                detailedActions.removeAll()
                resetMatchDialogs()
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
        let completed = completedNineRack
        var snapshot = NineBallDisplayProjection.snapshot(
            state: state, playerName: playerName, appearance: appearance,
            typography: typographySession.effectivePreference, windowIsLandscape: windowIsLandscape,
            roomPenaltyRules: roomPenaltyRules, shotTable: completed?.table ?? shotTable
        )
        if let round = completed?.action.roundNumber {
            snapshot.externalState?.sportState?["chaseRoundNumber"] = .integer(round)
        }
        return snapshot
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
            extra: {
                var values: [String: Any] = [
                    "playerNames": Array(playerNames.prefix(state.playerCount)),
                    "players": activePlayers,
                    "billiardsNaturalCompletion": state.finished && !manualFinishRequested,
                ]
                if isTimedFolkLocal {
                    values["folkTimeElapsedMs"] = folkTimeClock.elapsedMs(at: nowMilliseconds())
                }
                return values.merging(state.nineBallRecordExtras) { _, current in current }
            }(),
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

struct NineBallFourPortraitStatMetrics: Equatable {
    let barHeight: CGFloat
    let labelFont: CGFloat
    let labelMinScale: CGFloat
    let valueFont: CGFloat
    let verticalPadding: CGFloat
    let nameTopExtra: CGFloat

    static func resolve(panelHeight: CGFloat) -> NineBallFourPortraitStatMetrics {
        if panelHeight < 220 {
            return NineBallFourPortraitStatMetrics(
                barHeight: 56,
                labelFont: 10,
                labelMinScale: 0.8,
                valueFont: 13,
                verticalPadding: 1,
                nameTopExtra: 2
            )
        }
        if panelHeight < 260 {
            return NineBallFourPortraitStatMetrics(
                barHeight: 68,
                labelFont: 13,
                labelMinScale: 0.6,
                valueFont: 16,
                verticalPadding: 2,
                nameTopExtra: 8
            )
        }
        return NineBallFourPortraitStatMetrics(
            barHeight: 85,
            labelFont: 13,
            labelMinScale: 0.6,
            valueFont: 16,
            verticalPadding: 4,
            nameTopExtra: 8
        )
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private extension Array {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
