//
//  MultiScoreboardView.swift
//  jifen
//
//  多人计分 / UNO：对齐鸿蒙/安卓 MultiScore（手势、自定义加减、草稿、结束比赛、UNO 回合面板）。
//

import RecordCore
import ScoreCore
import SwiftUI
import UIKit

private func defaultMultiPlayerNames(count: Int) -> [String] {
    (1...count).map { DefaultParticipantNames.numberedPlayer($0) }
}

private struct UnoSeriesDialogPresentation: Equatable {
    let completed: [UnoSeriesGame]
    let players: [UnoSeriesPlayer]
    let leader: UnoSeriesPlayer?
    let target: Int
    let reached: Bool
    let empty: Bool
    let undoable: Bool
    let initialAward: Bool
}

struct MultiScoreboardView: View {
    @Environment(\.dismiss) var dismiss
    var gameType: GameType = .multiScoreboard
    var defaultPlayerCount: Int = 4
    var targetScore: Int? = nil
    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var onNavigationBack: (() -> Void)?
    var room: NativeRoomProjectBridge?

    @State private var roomEditBase: MultiPlayerItem?
    @State private var roomDialogFrame: CoScoreProjectState?

    @State private var ledger: MultiScoreLedger
    private var players: [MultiPlayerItem] { ledger.players }
    private var history: [MultiScoreUndoEntry] { ledger.history }
    private var actions: [String] { ledger.actions }
    private var isRoundMode: Bool { ledger.rounds != nil }
    @State private var roundPanel: MultiRoundPanel?
    @State private var roundStyle: MultiScoreboardStyle
    @State private var restoreFailed = false
    @State private var resumeChecked = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var gameStartTime = Date()
    @State private var recordId: String
    @State private var initialParticipantSelections: [String: ParticipantSelection]?
    @State private var gameFinished = false
    @State private var finishedAt: Date?
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    /// 结束并丢弃后阻断退出路径回写草稿，避免清掉的快照被重新落盘。
    @State private var exitingAfterDiscard = false
    /// 结束比赛异步处理中，避免菜单返回 / 重复点击并发写快照。
    @State private var matchEndBusy = false
    @State private var finishedWinnerName = ""
    @State private var showMenu = false
    @State private var playerEditIndex: Int? = nil
    @State private var initialSetupApplied = false
    @State private var suppressedTapIndex: Int? = nil
    @State private var suppressedTapUntil: Date = .distantPast
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var exitGuard = ScoreboardDoubleBackExitGuard()
    @State private var toastMessage: String? = nil
    @State private var showFinishedRecordDetail = false
    @State private var unoRoundPlayerIndex: Int?
    @State private var uno = UnoBoardProgress()
    @State private var unoSeriesDialog: UnoSeriesDialogPresentation? = nil
    @State private var customAdjustEnabled = false
    @State private var customAdjustIndex: Int? = nil
    @State private var resolvedTargetScore: Int?
    @State private var appearance = ScoreboardAppearanceSnapshot.current()
    @State private var typographySession: ScoreboardTypographySession
    @State private var preferences = PreferencesManager.shared
    @State private var showDisplaySettings = false
    @State private var styleEditorEntry = ScoreboardStyleEditorEntry()
    @State private var immersiveChrome = ScoreboardImmersiveChromeController()
    @State private var resumeSaveGeneration = 0
    @State private var pendingTapIndex: Int?
    @State private var pendingTapAt: Date = .distantPast
    /// 分页锚点：当前页第一位玩家的全局席位；页码只影响视图，不进入比赛数据。
    @State private var anchorPlayer = 0
    /// 大屏当前屏锚点：与手机自己的页码完全独立（对齐安卓 castAnchorPlayer）。
    @State private var castAnchorPlayer = 0
    /// 当前分页数，供菜单决定是否显示“找人”。
    @State private var currentPageCount = 1
    @State private var showRoster = false
    @ObservedObject private var externalDisplay = ExternalDisplayCoordinator.shared
    @State private var useLandscapeLayout: Bool

    private let commonNamesManager = CommonNamesManager.shared
    private let doubleTapWindow: TimeInterval = 0.24

    init(
        gameType: GameType = .multiScoreboard,
        defaultPlayerCount: Int = 4,
        targetScore: Int? = nil,
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil,
        room: NativeRoomProjectBridge? = nil
    ) {
        self.gameType = gameType
        let safeCount = MultiScoreRules.normalizedPlayerCount(defaultPlayerCount, gameType: gameType)
        self.defaultPlayerCount = safeCount
        self.targetScore = targetScore
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack
        self.room = room

        let start = Date()
        _gameStartTime = State(initialValue: start)
        _recordId = State(initialValue: ScoreboardRecordIdentity.initial(
            prefix: gameType.canonicalScoreboardIdentifier,
            resuming: initialResumeSessionId
        ))
        let roundMode = room == nil && gameType == .multiScoreboard && initialSetup?.multiScoreMode == .rounds
        _roundStyle = State(initialValue: PreferencesManager.shared.multiRoundOptions.style)
        _ledger = State(initialValue: MultiScoreLedger(players: defaultMultiPlayerNames(count: safeCount).enumerated().map {
            MultiPlayerItem(id: $0.offset, name: $0.element, score: 0)
        }, rounds: roundMode ? [] : nil))
        #if DEBUG
        if MarketingScreenshotFixture.isRequested("multi") {
            let names = MarketingScreenshotFixture.names
            let scores = [12, 8, 15, 3]
            _ledger = State(initialValue: MultiScoreLedger(players: names.enumerated().map {
                MultiPlayerItem(id: $0.offset, name: $0.element, score: scores[$0.offset % scores.count])
            }))
        }
        #endif
        _typographySession = State(initialValue: ScoreboardTypographySession(
            styleID: ScoreboardStyleID(gameType: gameType)
        ))
        _resolvedTargetScore = State(initialValue: targetScore ?? (gameType == .uno ? 500 : nil))
        let adjust = initialSetup?.multiScoreCustomAdjustEnabled
            ?? (gameType == .multiScoreboard ? PreferencesManager.shared.multiScoreboardCustomAdjustEnabled : false)
        _customAdjustEnabled = State(initialValue: adjust)
        let layoutKey = gameType == .uno ? "uno_use_landscape_layout" : "multi_scoreboard_use_landscape_layout"
        _useLandscapeLayout = State(initialValue: UserDefaults.standard.object(forKey: layoutKey) as? Bool ?? true)
        _initialParticipantSelections = State(initialValue: initialResumeSessionId == nil
            ? (initialSetup?.participantSelections ?? [:]) : nil)
    }

    /// 多人计分与 UNO 各有自己的「彩色 / 纯色」样式，分开读取；其它项目固定默认样式。
    private var gridStyle: MultiScoreboardStyle {
        switch gameType {
        case .multiScoreboard: return isRoundMode ? roundStyle : preferences.multiScoreboardStyle
        case .uno: return preferences.unoScoreboardStyle
        default: return .default
        }
    }

    /// 这套样式只属于多人计分与 UNO：底色、空位、描边与投屏都要跟着它切换。
    private var hasProjectGridStyle: Bool {
        gameType == .multiScoreboard || gameType == .uno
    }

    private var showUnoRoundPanel: Bool { unoRoundPlayerIndex != nil }

    var body: some View {
        GeometryReader { safeGeometry in
            GeometryReader { geo in
                ZStack {
                    Group {
                        if hasProjectGridStyle, gridStyle.mode == .solid {
                            Color(hex: gridStyle.solidColor.hex)
                        } else {
                            appearance.theme.palette.background
                        }
                    }
                    .ignoresSafeArea()
                    .onTapGesture { revealImmersiveChrome() }

                    scoreboardGrid(geo: geo, safeArea: safeGeometry.safeAreaInsets)

                    if gameType == .uno,
                       !showDisplaySettings,
                       !showUnoRoundPanel,
                       unoSeriesDialog == nil,
                       playerEditIndex == nil,
                       customAdjustIndex == nil,
                       shouldShowChrome {
                        UnoTargetBadge(
                            targetScore: effectiveTargetScore,
                            gameNumber: max(1, uno.completedGames.count + (room != nil && gameFinished ? 0 : 1)),
                            typography: typographySession.effectivePreference
                        )
                    }

                    if room == nil, gameType == .multiScoreboard,
                       shouldShowChrome,
                       !showUnoRoundPanel,
                       playerEditIndex == nil,
                       customAdjustIndex == nil,
                       !showGameOverDialog {
                        VStack {
                            HStack {
                                MultiScoreCastPagingControl(
                                    playerCount: players.count,
                                    anchorPlayer: castAnchorPlayer,
                                    onAnchorPlayer: { castAnchorPlayer = $0 },
                                    isActive: externalDisplay.status != .disconnected
                                )
                                Spacer(minLength: 0)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 8)
                        .padding(.top, max(8, safeGeometry.safeAreaInsets.top + 8))
                        .allowsHitTesting(true)
                    }

                    if showMenu {
                        MenuDialog(
                            isVisible: true,
                            onClose: {
                                menuConfirm.clear()
                                showMenu = false
                            },
                            onMenuItemClick: handleMultiScoreMenuAction,
                            items: multiScoreMenuItems,
                            analyticsGameType: gameType
                        )
                    }

                    if let index = playerEditIndex, players.indices.contains(index) {
                        MultiScorePlayerEditor(
                            player: roomEditBase ?? players[index],
                            font: typographySession.effectivePreference.font,
                            useCardPlayerLabel: gameType == .uno,
                            onCancel: cancelPlayerEdit,
                            onSave: { confirmPlayerEdit(index: index, draft: $0) }
                        )
                        .id(index)
                        .zIndex(20)
                    }

                    if let initialWinner = unoRoundPlayerIndex {
                        UnoRoundPanel(
                            players: players,
                            initialWinner: initialWinner,
                            safeArea: safeGeometry.safeAreaInsets,
                            onCancel: closeUnoRoundPanel,
                            onConfirm: confirmUnoRound
                        )
                        .id(initialWinner)
                        .preference(key: CoScoringControlsHiddenKey.self, value: true)
                    }

                    if let dialog = unoSeriesDialog {
                        UnoSeriesDialog(
                            completed: dialog.completed,
                            players: dialog.players,
                            leader: dialog.leader,
                            target: dialog.target,
                            reached: dialog.reached,
                            empty: dialog.empty,
                            undoable: dialog.undoable,
                            initialAward: dialog.initialAward,
                            onNext: { startNextUnoSeriesGame() },
                            onKeep: { unoSeriesDialog = nil },
                            onUndo: {
                                unoSeriesDialog = nil
                                undoLast()
                            },
                            onFinish: { award in completeUnoSeriesFinish(award: award) }
                        )
                        .zIndex(40)
                    }

                    if let message = toastMessage {
                        VStack {
                            Spacer()
                            ToastView(message: message)
                                .padding(.bottom, 24)
                        }
                        .allowsHitTesting(false)
                        .zIndex(110)
                    }

                    if showGameOverDialog {
                        multiScoreGameOverDialog
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: showMenu)
                .animation(.easeInOut(duration: 0.2), value: playerEditIndex)
                .animation(.easeInOut(duration: 0.2), value: showUnoRoundPanel)
                .animation(.easeInOut(duration: 0.2), value: unoSeriesDialog != nil)
                .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
            }
            .ignoresSafeArea(.container)
        }
        .overlay {
            if let index = customAdjustIndex, players.indices.contains(index) {
                ScoreCustomAdjustPanel(
                    targetName: players[index].name,
                    currentScore: players[index].score,
                    onDismiss: { customAdjustIndex = nil },
                    onAdjust: { delta in
                        adjustScore(index: index, delta: delta)
                    }
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: customAdjustIndex)
        .cloudSyncSharingEntryOverlay(respectsSafeArea: true)
        .navigationTitle(gameType.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(useLandscapeLayout ? .landscape : .portrait)
        .simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    // 多人分页模式左右滑动改为翻页；UNO 与非分页多人板保留左滑撤销。
                    guard room == nil, MultiScorePaging.allowsSwipeUndo(gameType: gameType, playerCount: players.count),
                          playerEditIndex == nil,
                          customAdjustIndex == nil,
                          !showUnoRoundPanel,
                          unoSeriesDialog == nil,
                          value.translation.width < -50,
                          abs(value.translation.width) > abs(value.translation.height) else { return }
                    undoLast()
                }
        )
        .registerParticipantSetupOnAppear(recordID: recordId, selections: initialParticipantSelections)
        .keepsScreenAwake(appearance.keepScreenOn)
        .onAppear {
            typographySession.reload()
            if room == nil {
                applySetupIfNeeded()
                if !resumeChecked {
                    resumeChecked = true
                    restoreResumeIfNeeded()
                }
                guard !restoreFailed else { return }
                registerScoreboardSync()
                restoreUnoSeriesDialogIfNeeded()
            }
            appearance = .current(styleID: typographySession.styleID)
            revealImmersiveChrome()
        }
        .overlay {
            if let room { RoomSeriesChoiceView(room: room) }
        }
        .observeSpecialtyRoom(room) { root in
            let rules = MultiRoomRules(game: gameType == .uno ? "uno" : "multi_scoreboard")
            guard let match = rules.project(root) else { return }
            ledger.players = match.names.indices.map { MultiPlayerItem(id: $0, name: match.names[$0], score: match.scores[$0]) }
            gameFinished = match.finished
            uno.completedGames = RoomCardProgress.read(root)?.unoGames ?? []
            resolvedTargetScore = root["uno"]?["targetScore"]?.roomInt
            uno.roundCount = root["uno"]?["roundCount"]?.roomInt ?? 0
            customAdjustEnabled = root["customAdjustEnabled"]?.boolValue ?? false
            if roomDialogContextChanged(current: root) {
                cancelPlayerEdit()
                unoRoundPlayerIndex = nil
                customAdjustIndex = nil
            }
        }
        .onChange(of: preferences.scoreboardRevision) { _, _ in
            appearance = .current(styleID: typographySession.styleID)
            if !appearance.doubleTapSubtract { pendingTapIndex = nil }
            revealImmersiveChrome()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: typographySession.effectivePreference) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: styleEditorEntry.isEditing) { _, editing in
            if editing { pendingTapIndex = nil }
        }
        .onChange(of: gameFinished) { _, finished in
            if finished { pendingTapIndex = nil }
        }
        .onChange(of: showDisplaySettings) { _, presented in
            if presented { pendingTapIndex = nil }
        }
        .onChange(of: showMenu) { _, presented in
            if presented {
                flushRoundTap()
                pendingTapIndex = nil
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, isRoundMode, !gameFinished, !matchEndBusy {
                flushRoundTap()
                persistRecord(finished: false)
            }
        }
        .onDisappear {
            pendingTapIndex = nil
            if room == nil { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
            if !(isRoundMode && gameFinished) { persistRecord(finished: gameFinished) }
        }
        .scoreboardDisplaySettingsOverlay(
            isPresented: $showDisplaySettings,
            session: typographySession,
            metrics: gameType == .uno
                ? ScoreboardTypographyProfile.uno.adjustableMetrics
                : ScoreboardTypographyProfile.multi.adjustableMetrics
        )
        .scoreboardStyleEditorEntry(styleEditorEntry, typographySession: typographySession)
        .sheet(isPresented: $showRoster) {
            MultiScoreRosterSheet(players: players) { index in
                anchorPlayer = index
                showRoster = false
                revealImmersiveChrome()
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .scoreboardRecordDetailCover(isPresented: $showFinishedRecordDetail, recordID: recordId)
        .alert(NSLocalizedString("resume_load_failed_title", comment: ""), isPresented: .constant(restoreFailed)) {
            Button(NSLocalizedString("confirm", comment: "")) {
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            }
        }
        .sheet(item: $roundPanel, onDismiss: revealImmersiveChrome) { panel in
            MultiRoundPanelView(panel: panel, ledger: ledger, onChange: updateRoundEntry,
                onCancel: { roundPanel = nil },
                onConfirm: { commitRound(.settle(number: panel.number), finish: panel.finish, panelID: panel.id) })
        }
        .scoreboardRoomInvitation(
            enabled: !gameFinished && !isRoundMode,
            capture: {
                let rules = MultiRoomRules(game: gameType == .uno ? "uno" : "multi_scoreboard")
                let checkpoint = rules.boardSeed(names: players.map(\.name), scores: players.map(\.score),
                                                 startedAt: Int(CoScoringBoardInvitation.milliseconds(gameStartTime)),
                                                 target: effectiveTargetScore, roundCount: uno.roundCount, customAdjust: customAdjustEnabled)
                let count = max(0, UnoBoardProgress.timelineCount(actions) - 1)
                let progress = RoomCardProgress(revision: 0, unoGames: uno.completedGames, actionCount: count)
                return .specialty(rules, root: gameType == .uno
                    ? checkpoint.map { progress.writing(to: $0, revision: 0) } : checkpoint, recordID: recordId)
            },
            onLeaveBoard: onNavigationBack
        )
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: ledger.hasPendingRound ? .round : MatchEndSession.kind(for: gameType),
            hasProgress: multiScoreHasProgress,
            canPause: room == nil,
            canDiscard: room == nil,
            canSaveCompleted: ledger.hasPendingRound && ledger.roundNumber > 1,
            message: room != nil
                ? NSLocalizedString("match_end_linked", comment: "") : nil,
            completedRounds: ledger.rounds?.count
        ) { choice in
            applyMatchEndChoice(choice)
        }
    }

    // MARK: - Grid

    private func scoreboardGrid(geo: GeometryProxy, safeArea: EdgeInsets) -> some View {
        let top = hasProjectGridStyle ? safeArea.top : 0
        let available = MultiScoreGridGeometry(size: geo.size, topInset: top)
        let layout = MultiScorePaging.layout(
            gameType: gameType, playerCount: players.count, landscape: useLandscapeLayout,
            size: available.contentSize, anchorPlayer: anchorPlayer
        )
        let rows = layout.rows
        let showsSeatNumbers = layout.paginated
        let barHeight = MultiScorePaging.portraitBarHeight(size: geo.size, pageCount: layout.pageCount, rounds: isRoundMode)
        let blackBar = barHeight > 0
        let controlsHeight = ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize + 4
        let floatingClearance = layout.pageCount > 1 ? max(controlsHeight, isRoundMode ? 118 : safeArea.bottom + 48) : controlsHeight
        let footer = blackBar ? barHeight : (isRoundMode ? floatingClearance : 0)
        let geometry = MultiScoreGridGeometry(
            size: CGSize(width: geo.size.width, height: geo.size.height - footer), topInset: top
        )

        return ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    let last = rowIndex == rows.count - 1
                    let bottomInset: CGFloat = !blackBar && last && gameType == .multiScoreboard ? floatingClearance : 0
                    let cellHeight = geometry.rowHeight(at: rowIndex, rowCount: rows.count)
                        + (isRoundMode ? bottomInset : 0)
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { columnIndex, playerIndex in
                            if let playerIndex, players.indices.contains(playerIndex) {
                                playerPanel(
                                    index: playerIndex, player: players[playerIndex], height: cellHeight,
                                    seatNumber: showsSeatNumbers ? playerIndex + 1 : nil,
                                    scoreBottomInset: bottomInset,
                                    pagedRosterScores: layout.paginated ? players.map(\.score) : nil,
                                    nameInsets: EdgeInsets(
                                        top: rowIndex == 0 ? safeArea.top : 0,
                                        leading: columnIndex == 0 ? safeArea.leading : 0,
                                        bottom: 0,
                                        trailing: columnIndex == row.count - 1 ? safeArea.trailing : 0
                                    )
                                )
                                    .frame(maxWidth: .infinity)
                            } else {
                                extraCellPlaceholder(height: cellHeight)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .frame(height: cellHeight)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height - barHeight, alignment: .top)
            .contentShape(Rectangle())
            .simultaneousGesture(pagingGesture(layout: layout))
            .padding(.bottom, barHeight)
            .background(alignment: .bottom) {
                if blackBar { Color.black.frame(height: barHeight) }
            }
            .onAppear { currentPageCount = layout.pageCount }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                invalidateUnoRoundPanelIfNeeded()
            }
            .onChange(of: layout.pageCount) { _, count in currentPageCount = count }

            if layout.pageCount > 1 && !blackBar,
               shouldShowChrome,
               playerEditIndex == nil,
               customAdjustIndex == nil,
               !showUnoRoundPanel {
                MultiScorePagingControls(layout: layout) { target in
                    goToPage(target, layout: layout)
                }
                .padding(.bottom, isRoundMode ? 70 : max(4, safeArea.bottom + 4))
            }

            if shouldShowChrome, !showUnoRoundPanel, unoSeriesDialog == nil,
               playerEditIndex == nil, customAdjustIndex == nil {
                bottomControls(layout: layout, blackBar: blackBar)
                    .scoreboardEntryControls()
            }
        }
    }

    /// 翻页手势只认水平主轴，且不与格内上下滑动加减分抢手势。
    private func pagingGesture(layout: MultiScorePageLayout) -> some Gesture {
        DragGesture(minimumDistance: 50)
            .onEnded { value in
                guard layout.pageCount > 1,
                      playerEditIndex == nil,
                      customAdjustIndex == nil,
                      !showUnoRoundPanel,
                      abs(value.translation.width) >= 60,
                      abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                goToPage(layout.page + (value.translation.width < 0 ? 1 : -1), layout: layout)
            }
    }

    private func goToPage(_ target: Int, layout: MultiScorePageLayout) {
        guard layout.pageCount > 1 else { return }
        let clamped = min(max(0, target), layout.pageCount - 1)
        if clamped != layout.page { VibrationManager.shared.vibrateSelection() }
        anchorPlayer = min(clamped * layout.capacity, max(0, players.count - 1))
        revealImmersiveChrome()
    }

    private func extraCellPlaceholder(height: CGFloat) -> some View {
        (hasProjectGridStyle && gridStyle.mode == .solid
            ? Color(hex: gridStyle.solidColor.hex) : Color.white.opacity(0.05))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .onTapGesture { revealImmersiveChrome() }
    }

    private func bottomControls(layout: MultiScorePageLayout, blackBar: Bool) -> some View {
        let size: CGFloat = blackBar ? 48 : ScoreboardConstants.buttonSize
        let inset: CGFloat = blackBar ? 12 : ScoreboardConstants.buttonPadding
        let combined = blackBar && layout.pageCount > 1 && isRoundMode
        return VStack(spacing: 0) {
            Spacer()
            HStack(spacing: blackBar ? 0 : 8) {
                Button {
                    handleExitAttempt(fromMenu: false)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: ScoreboardConstants.buttonIconSize))
                        .foregroundColor(.white)
                        .frame(width: size, height: size)
                        .background(Circle().fill(blackBar ? Color.clear : appearance.palette.chrome))
                    .contentShape(Rectangle())
                }
                .modifier(ScoreboardBackButtonAccessibility(isBack: true))
                .padding(.leading, inset)
                .padding(.bottom, blackBar ? 0 : inset)

                Spacer(minLength: 0)
                if blackBar && layout.pageCount > 1 {
                    MultiScorePagingControls(layout: layout, compact: combined) { target in
                        goToPage(target, layout: layout)
                    }
                    if combined && !gameFinished {
                        Divider().frame(height: 18).overlay(Color.white.opacity(0.4))
                    }
                }
                if isRoundMode && !gameFinished {
                    HStack(spacing: 4) {
                        Button { presentRound(history: true) } label: {
                            if combined {
                                Image(systemName: "clock.arrow.circlepath").frame(width: 44, height: 44)
                                    .accessibilityLabel(MultiRoundText.title(ledger.roundNumber))
                            } else {
                                Label(MultiRoundText.title(ledger.roundNumber), systemImage: "clock.arrow.circlepath")
                                    .padding(.horizontal, 12).frame(minHeight: 44)
                            }
                        }
                        .accessibilityIdentifier("multi_round_history")
                        Button { presentRound() } label: {
                            Text(NSLocalizedString("multi_round_settle", comment: ""))
                                .padding(.horizontal, combined ? 4 : 14).frame(minHeight: 44)
                                .background(blackBar ? Color.clear : Theme.primary, in: Capsule())
                        }
                        .accessibilityIdentifier("multi_round_settle")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .buttonStyle(.plain)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .background(Color.black.opacity(blackBar ? 0 : 0.64), in: Capsule())
                    .padding(.bottom, blackBar ? 0 : inset)
                }
                Spacer(minLength: 0)

                Button {
                    VibrationManager.shared.vibrateMedium()
                    showMenu = true
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: ScoreboardConstants.buttonIconSize))
                        .foregroundColor(.white)
                        .frame(width: size, height: size)
                        .background(Circle().fill(blackBar ? Color.clear : appearance.palette.chrome))
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("scoreboard_menu_button")
                .padding(.trailing, inset)
                .padding(.bottom, blackBar ? 0 : inset)
            }
            .frame(height: blackBar ? 72 : nil)
        }
        .ignoresSafeArea(.all, edges: [.bottom, .leading, .trailing])
    }

    private static let playerTapDistanceTolerance: CGFloat = 8
    private static let playerSwipeScoreThreshold: CGFloat = 45

    private func playerPanel(
        index: Int,
        player: MultiPlayerItem,
        height: CGFloat,
        seatNumber: Int? = nil,
        scoreBottomInset: CGFloat = 0,
        pagedRosterScores: [Int]? = nil,
        nameInsets: EdgeInsets
    ) -> some View {
        MultiScorePlayerCell(
            gameType: gameType, player: player, height: height, seatNumber: seatNumber,
            scoreBottomInset: scoreBottomInset, nameInsets: nameInsets,
            typographyPreference: typographySession.effectivePreference, gridStyle: gridStyle,
            backgroundHex: gridStyle.backgroundHex(index: index),
            roundDelta: isRoundMode ? ledger.delta(at: index) : nil,
            pagedRosterScores: pagedRosterScores
        )
        .contentShape(Rectangle())
        .gesture(
            LongPressGesture(minimumDuration: 0.45, maximumDistance: Self.playerTapDistanceTolerance)
                .exclusively(before: DragGesture(minimumDistance: 0))
                .onEnded { gesture in
                    switch gesture {
                    case .first:
                        openPlayerEdit(index: index)
                    case .second(let drag):
                        let distance = hypot(drag.translation.width, drag.translation.height)
                        if distance <= Self.playerTapDistanceTolerance {
                            handlePlayerTap(index: index)
                        }
                    }
                }
        )
        .simultaneousGesture(playerGesture(index: index))
    }

    private func playerGesture(index: Int) -> some Gesture {
        DragGesture(minimumDistance: Self.playerSwipeScoreThreshold)
            .onEnded { value in
                guard !gameFinished, (room == nil || players.count <= 9), gameType != .uno, !customAdjustEnabled, playerEditIndex == nil else { return }
                if value.translation.height < -Self.playerSwipeScoreThreshold, abs(value.translation.width) < 60 {
                    adjustScore(index: index, delta: 1)
                } else if value.translation.height > Self.playerSwipeScoreThreshold, abs(value.translation.width) < 60 {
                    adjustScore(index: index, delta: -1)
                }
            }
    }

    private func handlePlayerTap(index: Int) {
        revealImmersiveChrome()
        if suppressedTapIndex == index, Date() < suppressedTapUntil {
            return
        }
        guard !gameFinished else { return }

        if gameType == .uno {
            openUnoRoundPanel(index: index)
            return
        }

        if customAdjustEnabled {
            roomDialogFrame = room?.projected
            VibrationManager.shared.vibrateLight()
            customAdjustIndex = index
            return
        }

        if !appearance.doubleTapSubtract {
            adjustScore(index: index, delta: 1)
            return
        }

        let now = Date()
        if pendingTapIndex == index,
           now.timeIntervalSince(pendingTapAt) <= doubleTapWindow {
            pendingTapIndex = nil
            adjustScore(index: index, delta: -1)
            return
        }

        flushRoundTap()
        pendingTapIndex = index
        pendingTapAt = now
        let capturedIndex = index
        DispatchQueue.main.asyncAfter(deadline: .now() + doubleTapWindow) {
            guard pendingTapIndex == capturedIndex, pendingTapAt == now else { return }
            pendingTapIndex = nil
            guard !gameFinished,
                  playerEditIndex == nil,
                  !showDisplaySettings,
                  !styleEditorEntry.isEditing else { return }
            adjustScore(index: capturedIndex, delta: 1)
        }
    }

    // MARK: - Menu

    private var multiScoreGameOverDialog: some View {
        let series = gameType == .uno && room == nil && gameFinished
            ? currentUnoSeries(award: uno.awardByPoints) : nil
        let standings = series.map { UnoSeriesRules.standings($0) }
        let names = standings?.map(\.name) ?? players.map(\.name)
        let scores = standings?.map(\.score) ?? players.map(\.score)
        let hasWins = series.map { UnoSeriesRules.hasWins($0) } ?? false
        // 普通多人板由弹窗推断赢家。UNO 未分胜负时显式传空集合，避免积分领先被误标为胜局。
        let winnerIndices: Set<Int>? = series.map { series in
            guard hasWins, let standings else { return [] }
            let winnerIds = UnoSeriesRules.winnerIds(series)
            return Set(standings.indices.filter { winnerIds.contains(standings[$0].id) })
        }
        return GameOverDialog(
            winnerName: standings?.first?.name ?? finishedWinnerName,
            gameType: gameType,
            multiNames: names,
            multiScores: scores,
            winnerIndices: winnerIndices,
            statusTitle: series != nil && !hasWins
                ? NSLocalizedString("card_series_pending", value: "未分胜负", comment: "") : nil,
            gameLabel: (series?.games.count ?? 0) > 1 && hasWins
                ? NSLocalizedString("uno_series_result", value: "UNO · 胜局", comment: "") : nil,
            shareRecordId: recordId,
            onNewGame: startNewMatch,
            onRecords: {
                persistRecord(finished: gameFinished)
                showFinishedRecordDetail = true
            },
            onShare: {
                let text = zip(names, scores)
                    .map { "\($0) \($1)" }
                    .joined(separator: " · ")
                ScoreboardShareSupport.present(text: text)
            },
            onExit: {
                persistRecord(finished: gameFinished)
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            }
        )
    }

    private var multiScoreMenuItems: [ScoreboardMenuItem] {
        let localUno = gameType == .uno && room == nil
        var items = ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: true,
            showExchangeSide: false,
            // 对齐安卓 MultiScoreScreen：UNO/多分数板菜单无哨子项。
            showWhistle: false,
            showScreenshot: true,
            showDisplaySettings: true,
            // UNO 本地多局系列赛提供“按积分结算”；普通多人板保持结算项。
            showSettleMatch: !isRoundMode && (gameType != .uno || localUno),
            // 多人板沿用安卓 3.4 文案：比分清零 / 结算记分 / 结束记分（UNO 保持原共用文案）。
            resetTitle: gameType == .uno
                ? nil
                : NSLocalizedString("multi_score_reset_scores", value: "比分清零", comment: ""),
            settleTitle: localUno
                ? NSLocalizedString("uno_series_award_menu", value: "按积分结算", comment: "")
                : (gameType == .uno
                    ? nil
                    : NSLocalizedString("multi_score_settle_match", value: "结算记分", comment: "")),
            endGameTitle: localUno
                ? NSLocalizedString("card_series_end", value: "结束系列赛", comment: "")
                : (gameType == .uno
                    ? nil
                    : NSLocalizedString("multi_score_end_scoring", value: "结束记分", comment: "")),
            resetConfirming: menuConfirm.resetConfirming,
            finishConfirming: menuConfirm.finishConfirming,
            settleConfirming: menuConfirm.settleConfirming
        )
        if isRoundMode {
            items.append(ScoreboardMenuItem(title: NSLocalizedString("multi_round_history", comment: ""),
                                            action: "roundHistory", group: .match, icon: "clock.arrow.circlepath"))
        }
        // 只有真的分页（>1 页）时才需要“找人”，对齐安卓 c8fb03f3。
        if currentPageCount > 1 {
            items.insert(
                ScoreboardMenuItem(
                    title: NSLocalizedString("multi_score_find_player_action", value: "找人", comment: ""),
                    action: "roster",
                    group: .match,
                    icon: "magnifyingglass",
                    keepDialogOpen: false,
                    enabled: true,
                    sortOrder: 1
                ),
                at: 0
            )
        }
        // 对齐安卓 ScoreboardMenuDialog：文案显示目标状态（当前横屏 → 竖屏，当前竖屏 → 横屏）。
        items.append(
            ScoreboardMenuItem(
                title: useLandscapeLayout
                    ? NSLocalizedString("multi_score_portrait", value: "竖屏", comment: "")
                    : NSLocalizedString("multi_score_landscape", value: "横屏", comment: ""),
                action: "layout",
                group: .tools,
                icon: "rotate.left"
            )
        )
        return items.filter { room == nil || $0.action != "undo" }
    }

    private func handleMultiScoreMenuAction(_ action: String) {
        menuConfirm.prepareForMenuTap(action)
        switch action {
        case "undo":
            if isRoundMode { showMenu = false }
            undoLast()
        case "reset":
            handleResetAttempt()
        case "endGame":
            handleEndGameAttempt()
        case "settleMatch":
            handleSettleAttempt()
        case "displaySettings":
            showMenu = false
            // 白名单项目打开新样式编辑器（对齐安卓 useStyleEditLabel 分叉）。
            if !styleEditorEntry.handleDisplaySettings(
                styleID: typographySession.styleID,
                typographySession: typographySession
            ) {
                showDisplaySettings = true
            }
        case "roundHistory":
            showMenu = false
            presentRound(history: true)
        case "roster":
            showMenu = false
            showRoster = true
        case "layout":
            toggleLayout()
        case "exit":
            handleExitAttempt(fromMenu: true)
        default:
            break
        }
    }

    private func handleEndGameAttempt() {
        // 协作房沿用既有终场上报路径；本地板统一接入结束比赛弹窗。
        if room != nil {
            if menuConfirm.armOrConfirm(.finish) {
                showMenu = false
                markFinished()
            } else {
                showTransientToast(ScoreboardMenuConfirmAction.finish.localizedToast)
            }
            return
        }
        guard !matchEndBusy else { return }
        showMenu = false
        showMatchEndDialog = true
    }

    private func handleSettleAttempt() {
        // 协作房沿用既有结算上报路径；本地板并入结束比赛弹窗。
        if room != nil {
            if menuConfirm.armOrConfirm(.settleMatch) {
                showMenu = false
                markFinished(manual: false)
            } else {
                showTransientToast(ScoreboardMenuConfirmAction.settleMatch.localizedToast)
            }
            return
        }
        guard !matchEndBusy else { return }
        showMenu = false
        showMatchEndDialog = true
    }

    private func handleResetAttempt() {
        if menuConfirm.armOrConfirm(.reset) {
            resetScores()
            showTransientToast(NSLocalizedString("has_been_reset", value: "已重置", comment: ""))
            showMenu = false
            return
        }
        showTransientToast(ScoreboardMenuConfirmAction.reset.localizedToast)
    }

    /// 本板真实进展：撤销历史 / 比分 / 流水 / 已完赛。无进展时结束只退出，不落库。
    private var multiScoreHasProgress: Bool {
        if isRoundMode {
            // 逐轮模式只改姓名或未结算第一轮并清空时，不算有可保存的比赛进展。
            return ledger.hasPendingRound || !(ledger.rounds?.isEmpty ?? true) || gameFinished
        }
        return !history.isEmpty
            || players.contains { $0.score != 0 }
            || !actions.isEmpty
            || gameFinished
    }

    private func applyMatchEndChoice(_ choice: MatchEndChoice) {
        guard !matchEndBusy, room == nil else { return }
        switch choice {
        case .save:
            if isRoundMode {
                if ledger.hasPendingRound { presentRound(finish: true) }
                else { commitRound(.finish, finish: true) }
                return
            }
            // 既有终场保存：普通多人板按累计唯一领先结算；UNO 走既有系列赛结算弹窗。
            if gameType == .uno {
                openUnoSeriesDialog(initialAward: false)
            } else {
                markFinished(manual: true)
            }
        case .pause:
            Task { @MainActor in
                matchEndBusy = true
                defer { matchEndBusy = false }
                guard persistRecord(finished: false) else {
                    showTransientToast(NSLocalizedString("scoreboard_save_failed", comment: ""))
                    return
                }
                guard let sessionID = ManualResumeSessionStore.sessionID(for: recordId) else {
                    performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
                    return
                }
                do {
                    try await MatchEndSession.pause(sessionID: sessionID)
                } catch {
                    ScoreboardPersistenceFailureReporter.report(
                        error, context: "Failed to pause multi scoreboard \(recordId)"
                    )
                    return
                }
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            }
        case .discard:
            Task { @MainActor in
                matchEndBusy = true
                exitingAfterDiscard = true
                defer { matchEndBusy = false }
                if let sessionID = ManualResumeSessionStore.sessionID(for: recordId) {
                    do {
                        try await MatchEndSession.discard(sessionID: sessionID)
                    } catch {
                        exitingAfterDiscard = false
                        ScoreboardPersistenceFailureReporter.report(
                            error, context: "Failed to discard multi scoreboard \(recordId)"
                        )
                        return
                    }
                }
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            }
        case .saveCompleted:
            if isRoundMode { commitRound(.completedOnly, finish: true) }
        }
    }

    private func flushRoundTap() {
        guard isRoundMode, let index = pendingTapIndex else { return }
        pendingTapIndex = nil
        adjustScore(index: index, delta: 1)
    }

    private func presentRound(history: Bool = false, finish: Bool = false) {
        guard isRoundMode, !gameFinished, !restoreFailed, roundPanel == nil else { return }
        flushRoundTap()
        roundPanel = MultiRoundPanel(number: ledger.roundNumber, history: history, finish: finish)
    }

    private func updateRoundEntry(_ seat: Int, _ delta: Int) {
        guard !gameFinished, let panel = roundPanel, !panel.history, panel.number == ledger.roundNumber,
              let total = ledger.total(at: seat, replacingDelta: delta),
              ledger.edit(seat: seat, total: total) else { return }
        publishAndScheduleSave()
    }

    @discardableResult
    private func commitRound(_ operation: MultiScoreLedger.Commit, finish: Bool, panelID: UUID? = nil) -> Bool {
        guard !matchEndBusy, !gameFinished, !restoreFailed, panelID == roundPanel?.id else { return false }
        matchEndBusy = true
        defer { matchEndBusy = false }
        var next = ledger
        guard next.commit(operation, save: { persistRecord(finished: finish, candidate: $0) }) else {
            showTransientToast(NSLocalizedString("scoreboard_save_failed", comment: ""))
            return false
        }
        resumeSaveGeneration += 1
        ledger = next
        roundPanel = nil
        if finish {
            gameFinished = true
            finishedWinnerName = MultiScoreRules.uniqueLeaderIndex(scores: players.map(\.score))
                .map { players[$0].name } ?? ""
            showGameOverDialog = true
        }
        VibrationManager.shared.vibrateMedium()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        return true
    }

    private func showTransientToast(_ message: String) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    private func markFinished(manual: Bool = true) {
        guard !gameFinished else { return }
        if let room {
            room.submitSpecialty(.sport(manual ? "finish" : "settle_match", 0, 0))
            return
        }
        gameFinished = true
        if let winnerIndex = MultiScoreRules.uniqueLeaderIndex(scores: players.map(\.score)) {
            finishedWinnerName = players[winnerIndex].name
        } else {
            finishedWinnerName = ""
        }
        persistRecord(finished: true)
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        showGameOverDialog = true
    }

    // MARK: - Layout helpers

    private func toggleLayout() {
        useLandscapeLayout.toggle()
        let key = gameType == .uno ? "uno_use_landscape_layout" : "multi_scoreboard_use_landscape_layout"
        UserDefaults.standard.set(useLandscapeLayout, forKey: key)
        if isRoundMode { showMenu = false; publishAndScheduleSave(); return }
        appendRecordAction("layout:\(useLandscapeLayout ? "landscape" : "portrait")")
        showMenu = false
    }

    private func openPlayerEdit(index: Int) {
        guard players.indices.contains(index), !gameFinished else { return }
        pendingTapIndex = nil
        customAdjustIndex = nil
        suppressedTapIndex = index
        suppressedTapUntil = Date().addingTimeInterval(0.5)
        roomEditBase = room == nil ? nil : players[index]
        roomDialogFrame = room?.projected
        playerEditIndex = index
        VibrationManager.shared.vibrateMedium()
        revealImmersiveChrome()
    }

    private func cancelPlayerEdit() {
        playerEditIndex = nil
        roomEditBase = nil
        roomDialogFrame = nil
    }

    private func confirmPlayerEdit(index: Int, draft: MultiPlayerItem) {
        guard players.indices.contains(index) else {
            cancelPlayerEdit()
            return
        }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showTransientToast(NSLocalizedString(
                "multi_score_rename_warning",
                value: "请输入玩家名称",
                comment: ""
            ))
            return
        }

        let old = roomEditBase ?? players[index]
        let newScore = MultiScoreRules.clampedScore(
            draft.score, roomUnoTarget: room != nil && gameType == .uno ? effectiveTargetScore : nil
        )
        if let room {
            if room.submitSpecialty(.playerEdit(seat: index, name: old.name == name ? nil : name,
                                                score: old.score == newScore ? nil : newScore), from: roomDialogFrame) {
                VibrationManager.shared.vibrateMedium()
            }
            cancelPlayerEdit()
            return
        }
        guard old.name != name || old.score != newScore else {
            cancelPlayerEdit()
            return
        }

        VibrationManager.shared.vibrateMedium()
        if isRoundMode {
            guard ledger.edit(seat: index, total: newScore, name: name) else { return }
            Task { await commonNamesManager.saveNameIfNeeded(name, .player) }
            cancelPlayerEdit()
            publishAndScheduleSave()
            return
        }
        captureUndo(restoresNames: old.name != name)
        if old.score != newScore {
            appendRecordAction("edit:\(index):\(newScore - old.score)")
        } else {
            appendRecordAction("rename:\(index)")
        }
        ledger.players[index].name = name
        ledger.players[index].score = newScore
        Task { await commonNamesManager.saveNameIfNeeded(name, .player) }
        cancelPlayerEdit()
        publishAndScheduleSave()
    }

    private var effectiveTargetScore: Int {
        resolvedTargetScore ?? (gameType == .uno ? 500 : Int.max)
    }

    // MARK: - UNO round

    private func openUnoRoundPanel(index: Int) {
        guard !gameFinished else { return }
        roomDialogFrame = room?.projected
        VibrationManager.shared.vibrateLight()
        unoRoundPlayerIndex = index
    }

    private func closeUnoRoundPanel() {
        unoRoundPlayerIndex = nil
        roomDialogFrame = nil
    }

    private func invalidateUnoRoundPanelIfNeeded() {
        if showUnoRoundPanel, roomDialogContextChanged() { closeUnoRoundPanel() }
    }

    /// 房间更新与提交前复查共用开窗时的版本，收到新帧时直接使用该帧。
    private func roomDialogContextChanged(current: RoomFields? = nil) -> Bool {
        guard let opened = roomDialogFrame, let room, let adapter = room.adapter as? NativeSpecialtyAdapter,
              let openingRoot = adapter.data(opened),
              let root = current ?? adapter.data(room.projected) else { return false }
        if openingRoot["resetAtVersion"] != root["resetAtVersion"] { return true }
        return adapter.rules.roundSettlementActions(openingRoot).contains {
            adapter.rules.revisionKey(openingRoot, action: $0) != adapter.rules.revisionKey(root, action: $0)
        }
    }

    @discardableResult
    private func acknowledgeRejectedRound() -> Bool {
        guard let room, let rejected = room.rejectedRoundAction else { return false }
        showTransientToast(NSLocalizedString("co_score_board_resync", value: "状态已变化，正在重新同步", comment: ""))
        room.acknowledgeRoundRejection(rejected)
        return true
    }

    private func confirmUnoRound(_ draft: UnoRoundDraft) {
        invalidateUnoRoundPanelIfNeeded()
        guard showUnoRoundPanel, !acknowledgeRejectedRound() else { return }
        guard players.indices.contains(draft.winnerIndex) else {
            showTransientToast(NSLocalizedString("uno_select_winner_toast", value: "请选择本局赢家", comment: ""))
            return
        }
        let delta = draft.total
        guard delta > 0 else {
            showTransientToast(NSLocalizedString(
                "uno_zero_score_toast",
                value: "本局分数不能为 0，请输入赢家手中剩余牌的分值",
                comment: ""
            ))
            return
        }
        if let room {
            let submitted = room.submitSpecialty(
                .uno(seat: draft.winnerIndex, numbers: draft.number, actions: draft.action20,
                     wild40: draft.wild40, wild50: draft.wild50),
                from: roomDialogFrame
            )
            acknowledgeRejectedRound()
            if submitted {
                VibrationManager.shared.vibrateMedium()
                closeUnoRoundPanel()
            }
            return
        }
        applyLocalDelta(index: draft.winnerIndex, delta: delta)
        uno.roundCount += 1
        appendRecordAction("uno_round:\(draft.winnerIndex):+\(delta)")
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        closeUnoRoundPanel()
        scheduleResumePersist()
        giveScoreFeedbackAndCheckTarget()
    }

    // MARK: - Scoring

    private func adjustScore(index: Int, delta: Int) {
        guard !gameFinished, players.indices.contains(index), delta != 0 else { return }
        if let room {
            if room.submitSpecialty(.score(seat: index, delta: delta), from: customAdjustIndex == nil ? nil : roomDialogFrame) {
                VibrationManager.shared.vibrateLight()
            }
            return
        }
        if isRoundMode {
            let (total, overflow) = players[index].score.addingReportingOverflow(delta)
            guard !overflow, ledger.edit(seat: index, total: total) else {
                showTransientToast(MultiRoundText.range)
                return
            }
            VibrationManager.shared.vibrateLight()
            publishAndScheduleSave()
            return
        }
        applyLocalDelta(index: index, delta: delta)
        appendRecordAction("adjust:\(index):\(delta > 0 ? "+" : "")\(delta)")
        giveScoreFeedbackAndCheckTarget()
        publishAndScheduleSave()
    }

    private func applyLocalDelta(index: Int, delta: Int) {
        captureUndo()
        ledger.players[index].score = MultiScoreRules.adjustedScore(players[index].score, delta: delta)
    }

    private func publishAndScheduleSave() {
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        scheduleResumePersist()
    }

    private func giveScoreFeedbackAndCheckTarget() {
        if gameType == .uno, room == nil, !gameFinished, unoTargetReached {
            VibrationManager.shared.vibrateHeavy()
            openUnoSeriesDialog(initialAward: false)
        } else {
            VibrationManager.shared.vibrateLight()
        }
    }

    // MARK: - UNO series

    private func currentUnoSeries(award: Bool = false) -> UnoSeriesState {
        uno.snapshot(players: players, actions: actions, target: effectiveTargetScore, award: award)
    }

    private var unoTargetReached: Bool {
        guard let leader = UnoSeriesRules.leader(players.map(\.unoPlayer)) else { return false }
        return leader.score >= effectiveTargetScore
    }

    private func openUnoSeriesDialog(initialAward: Bool = false) {
        guard gameType == .uno, room == nil, !gameFinished, !showGameOverDialog else { return }
        let series = currentUnoSeries(award: false)
        guard !series.games.isEmpty else {
            showTransientToast(NSLocalizedString(
                "card_series_no_hands",
                value: "还没记录任何一局，可返回退出。",
                comment: ""
            ))
            return
        }
        let empty = uno.completedGames.count == series.games.count
        let leader = empty ? nil : UnoSeriesRules.leader(series.current)
        let reached = leader.map { $0.score >= effectiveTargetScore } ?? false
        let sorted = series.current.sorted {
            $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id
        }
        unoSeriesDialog = UnoSeriesDialogPresentation(
            completed: uno.completedGames,
            players: sorted,
            leader: leader,
            target: effectiveTargetScore,
            reached: reached,
            empty: empty,
            undoable: !history.isEmpty,
            initialAward: initialAward && leader != nil
        )
    }

    private func restoreUnoSeriesDialogIfNeeded() {
        guard gameType == .uno, room == nil, !gameFinished, unoSeriesDialog == nil else { return }
        guard unoTargetReached else { return }
        DispatchQueue.main.async {
            guard self.gameType == .uno, self.room == nil, !self.gameFinished, self.unoSeriesDialog == nil,
                  self.unoTargetReached else { return }
            self.openUnoSeriesDialog(initialAward: false)
        }
    }

    private func startNextUnoSeriesGame() {
        guard gameType == .uno, room == nil else { return }
        let series = currentUnoSeries(award: false)
        guard !series.games.isEmpty else {
            unoSeriesDialog = nil
            return
        }
        uno.completedGames = series.games
        for index in players.indices {
            ledger.players[index].score = 0
        }
        ledger.history.removeAll()
        uno.finalized = false
        uno.awardByPoints = false
        unoSeriesDialog = nil
        showGameOverDialog = false
        VibrationManager.shared.vibrateMedium()
        publishAndScheduleSave()
    }

    private func completeUnoSeriesFinish(award: Bool) {
        guard gameType == .uno, room == nil, !gameFinished else { return }
        unoSeriesDialog = nil
        uno.awardByPoints = !unoTargetReached && award
        uno.finalized = true
        gameFinished = true
        let series = currentUnoSeries(award: uno.awardByPoints)
        finishedWinnerName = UnoSeriesRules.standings(series).first?.name ?? ""
        VibrationManager.shared.vibrateHeavy()
        persistRecord(finished: true)
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        showGameOverDialog = true
    }

    private func captureUndo(restoresNames: Bool = false) {
        let isUno = gameType == .uno
        ledger.history.append(.init(
            scores: players.map(\.score),
            names: restoresNames ? players.map(\.name) : nil,
            actionIndex: actions.count,
            unoRoundCount: uno.roundCount,
            completedUnoGames: isUno ? uno.completedGames : nil,
            unoSeriesActionBase: isUno ? uno.actionBase : nil,
            unoSeriesFinalized: isUno ? uno.finalized : nil,
            unoSeriesAwardByPoints: isUno ? uno.awardByPoints : nil
        ))
        if history.count > MultiScoreRules.historyLimit { ledger.history.removeFirst() }
    }

    private func undoLast() {
        if isRoundMode {
            guard !gameFinished, roundPanel == nil else { return }
            var previous = ledger
            guard previous.undoRoundOperation() else {
                showTransientToast(NSLocalizedString("no_undo_available", comment: ""))
                return
            }
            // An empty board normally skips autosave. Clear the old checkpoint when undoing
            // the very first edit, or it would come back on the next launch.
            if previous.actions.isEmpty, !persistRecord(finished: false, candidate: previous) {
                showTransientToast(NSLocalizedString("scoreboard_save_failed", comment: ""))
                return
            }
            ledger = previous
            VibrationManager.shared.vibrateLight()
            publishAndScheduleSave()
            showTransientToast(NSLocalizedString("undone", comment: ""))
            return
        }
        guard let last = ledger.history.popLast() else {
            showTransientToast(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
            return
        }
        for i in players.indices where last.scores.indices.contains(i) {
            ledger.players[i].score = last.scores[i]
        }
        if let names = last.names, names.count == players.count {
            for i in players.indices {
                ledger.players[i].name = names[i]
            }
        }
        if let actionIndex = last.actionIndex {
            if actions.indices.contains(actionIndex) { ledger.actions.remove(at: actionIndex) }
        } else if !actions.isEmpty {
            ledger.actions.removeLast()
        }
        if gameType == .uno {
            uno.restoreUndo(last)
            unoSeriesDialog = nil
        }
        VibrationManager.shared.vibrateLight()
        publishAndScheduleSave()
        showTransientToast(NSLocalizedString("undone", value: "已撤销", comment: "Undo done"))
    }

    private func resetScores() {
        if let room {
            room.submitSpecialty(.sport("reset", 0, 0))
            castAnchorPlayer = 0
            return
        }
        if isRoundMode {
            ledger = MultiScoreLedger(players: players.map { .init(id: $0.id, name: $0.name, score: 0) },
                                      actions: ["reset"], rounds: [])
            anchorPlayer = 0
            castAnchorPlayer = 0
            publishAndScheduleSave()
            return
        }
        captureUndo()
        for i in players.indices {
            ledger.players[i].score = 0
        }
        appendRecordAction("reset")
        anchorPlayer = 0
        castAnchorPlayer = 0
        gameFinished = false
        finishedAt = nil
        showGameOverDialog = false
        finishedWinnerName = ""
        uno = UnoBoardProgress(actionBase: gameType == .uno ? UnoBoardProgress.timelineCount(actions) : 1)
        unoSeriesDialog = nil
        publishAndScheduleSave()
    }

    private func startNewMatch() {
        let previousIdentityRecord = recordId
        if isRoundMode { ledger.rounds = [] }
        else { persistRecord(finished: true) }

        resumeSaveGeneration += 1
        recordId = ScoreboardRecordIdentity.next(prefix: gameType.canonicalScoreboardIdentifier)
        ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: recordId)
        gameStartTime = Date()
        ledger.history.removeAll()
        ledger.actions.removeAll()
        for index in players.indices {
            ledger.players[index].score = 0
        }
        gameFinished = false
        finishedAt = nil
        showGameOverDialog = false
        finishedWinnerName = ""
        uno = UnoBoardProgress()
        unoSeriesDialog = nil
        pendingTapIndex = nil
        playerEditIndex = nil
        customAdjustIndex = nil
        unoRoundPlayerIndex = nil
        anchorPlayer = 0
        castAnchorPlayer = 0
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    // MARK: - Appearance / sync

    private var isImmersiveBlocked: Bool {
        showMenu || showDisplaySettings || showUnoRoundPanel || playerEditIndex != nil || styleEditorEntry.isEditing
    }

    private var shouldShowChrome: Bool {
        immersiveChrome.shouldShowChrome(
            immersiveMode: appearance.immersiveMode,
            blocked: showMenu || showDisplaySettings || showUnoRoundPanel || playerEditIndex != nil,
            hiddenByStyleEditor: styleEditorEntry.isEditing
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

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: {
                let left = players.first ?? MultiPlayerItem(id: 0, name: "", score: 0)
                let right = players.dropFirst().first ?? MultiPlayerItem(id: 1, name: "", score: 0)
                var finalScoresById: [Int: Int] = [:]
                let unoSeries = gameType == .uno && room == nil
                    ? currentUnoSeries(award: gameFinished && uno.awardByPoints) : nil
                if gameFinished, let series = unoSeries {
                    finalScoresById = Dictionary(
                        uniqueKeysWithValues: UnoSeriesRules.standings(series).map { ($0.id, $0.score) }
                    )
                }
                let leftScore = finalScoresById[left.id] ?? left.score
                let rightScore = finalScoresById[right.id] ?? right.score
                var compact = LocalScoreboardDisplayState(
                    gameID: gameType.canonicalScoreboardIdentifier,
                    title: "",
                    leftName: left.name,
                    rightName: right.name,
                    leftScore: "\(leftScore)",
                    rightScore: "\(rightScore)",
                    leftDetail: String.localizedStringWithFormat(NSLocalizedString("sync_players_format", value: "共 %d 人", comment: ""), players.count),
                    rightDetail: gameType == .uno
                        ? String(format: NSLocalizedString("uno_target_badge", value: "目标 %d", comment: ""), effectiveTargetScore)
                        : nil,
                    themeID: appearance.theme.rawValue,
                    fontID: typographySession.effectivePreference.font.rawValue,
                    scoreMultiplier: typographySession.effectivePreference.scoreMultiplier,
                    nameMultiplier: typographySession.effectivePreference.nameMultiplier,
                    secondaryMultiplier: typographySession.effectivePreference.secondaryMultiplier,
                    finished: gameFinished,
                    revision: 0
                )
                let displayPlayers = players.enumerated().map { index, player in
                    ScoreboardDisplayPlayer(
                        id: "player_\(player.id)",
                        name: player.name,
                        score: finalScoresById[player.id] ?? player.score,
                        order: index
                    )
                }
                var sportState = ledger.roundDisplayFields(finished: gameFinished)
                if gameType == .uno {
                    sportState["unoTargetScore"] = .integer(effectiveTargetScore)
                    sportState["unoRoundCount"] = .integer(uno.roundCount)
                }
                if let series = unoSeries {
                    let number = gameFinished ? series.games.count : series.completedCount + 1
                    if number > 1 {
                        sportState["currentSet"] = .integer(number)
                        sportState["unoGameWins"] = .integers(players.map {
                            UnoSeriesRules.wins(series.games, id: $0.id)
                        })
                    }
                }
                compact.externalState = ScoreboardDisplayState.enriched(
                    compact: compact,
                    layoutKind: .multiGrid,
                    orientation: useLandscapeLayout ? .landscape : .portrait,
                    players: displayPlayers,
                    sportState: sportState
                )
                compact.externalState?.teams = displayPlayers.map {
                    ScoreboardDisplayTeam(
                        id: $0.id,
                        name: $0.name,
                        score: $0.score ?? 0,
                        order: $0.order
                    )
                }
                if gameFinished, let series = unoSeries {
                    let winners = UnoSeriesRules.winnerIds(series)
                    compact.externalState?.result = .init(
                        ended: true,
                        manualEnd: winners.isEmpty,
                        winnerID: winners.count == 1 ? "player_\(winners[0])" : "draw",
                        finalScores: Dictionary(uniqueKeysWithValues: displayPlayers.map {
                            ($0.id, .init(score: $0.score ?? 0))
                        })
                    )
                }
                let multipliers = compact.externalState?.appearance.fontSizeMultipliers
                compact.externalState?.appearance = .init(
                    snapshot: appearance,
                    fontCode: typographySession.effectivePreference.font.rawValue
                )
                compact.externalState?.appearance.fontSizeMultipliers = multipliers
                if hasProjectGridStyle, let displayAppearance = compact.externalState?.appearance {
                    compact.externalState?.appearance.style = gridStyle.displayStyle(
                        appearance: displayAppearance,
                        players: displayPlayers
                    )
                }
                return compact
            },
            handleIntent: { intent in
                guard LocalScoreboardMutationPolicy.allowsMutation(
                    isEditing: playerEditIndex != nil || roundPanel != nil || showMatchEndDialog || matchEndBusy,
                    finished: gameFinished,
                    scoringLocked: false
                ) else { return }
                switch intent {
                case .addLeft: if !players.isEmpty { adjustScore(index: 0, delta: 1) }
                case .addRight: if players.count > 1 { adjustScore(index: 1, delta: 1) }
                case .subtractLeft: if !players.isEmpty { adjustScore(index: 0, delta: -1) }
                case .subtractRight: if players.count > 1 { adjustScore(index: 1, delta: -1) }
                case .undo: undoLast()
                case .exchangeSides:
                    // Multi-player layouts, including two-player UNO, intentionally
                    // do not expose or accept the two-sided placement operation.
                    break
                case .requestSnapshot: break
                }
            }
        )
    }

    // MARK: - Setup / resume

    private func applySetupIfNeeded() {
        guard !initialSetupApplied else { return }
        initialSetupApplied = true
        guard let setup = initialSetup else { return }

        let allowedRange = MultiScoreRules.playerCountRange(gameType: gameType)
        let setupCount: Int
        if let count = setup.playerCount, allowedRange.contains(count) {
            setupCount = count
        } else {
            setupCount = defaultPlayerCount
        }
        var names = defaultMultiPlayerNames(count: setupCount)

        if let playerNames = setup.playerNames, !playerNames.isEmpty {
            for i in 0..<min(setupCount, playerNames.count) {
                let value = playerNames[i].trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    names[i] = value
                }
            }
        } else {
            let name1 = setup.team1Name.trimmingCharacters(in: .whitespacesAndNewlines)
            let name2 = setup.team2Name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name1.isEmpty { names[0] = name1 }
            if !name2.isEmpty && names.count > 1 { names[1] = name2 }
        }

        ledger.players = names.enumerated().map { MultiPlayerItem(id: $0.offset, name: $0.element, score: 0) }
        #if DEBUG
        if MarketingScreenshotFixture.isRequested("multi") {
            let scores = [12, 8, 15, 3]
            for index in players.indices { ledger.players[index].score = scores[index % scores.count] }
        }
        #endif
        if let flag = setup.multiScoreCustomAdjustEnabled {
            customAdjustEnabled = flag
        }
        if gameType == .uno {
            resolvedTargetScore = setup.targetScore ?? resolvedTargetScore ?? 500
        }
        onSetupConsumed?()
    }

    private func restoreResumeIfNeeded() {
        guard let resumeId = initialResumeSessionId else { return }
        guard let record = ManualResumeSessionStore.load(recordID: resumeId), record.gameType == gameType else {
            if gameType == .multiScoreboard { restoreFailed = true }
            return
        }
        let snapshot = record.stateSnapshot.flatMap { try? JSONDecoder().decode(MultiScoreResumeState.self, from: $0) }
        let storedMode = record.extraData?["multiScoreMode"]?.value as? String
        if gameType == .multiScoreboard, storedMode == MultiScoreMode.rounds.rawValue || snapshot?.rounds != nil {
            guard let snapshot, let saved = MultiScoreLedger.restoredRounds(snapshot, record: record.draftRecord)
            else { restoreFailed = true; return }
            ledger = saved
            roundStyle = snapshot.roundStyle ?? roundStyle
        } else {
            ledger.rounds = nil
        }

        recordId = record.id
        gameStartTime = record.startTime
        PlaySessionTracker.shared.bindResumedBoard(recordID: record.id, at: Date())
        ledger.actions = record.actions
        gameFinished = false
        finishedAt = nil
        showGameOverDialog = false

        if let resumeState = snapshot,
           MultiScoreRules.normalizedPlayerCount(resumeState.players.count, gameType: gameType) == resumeState.players.count {
            if !isRoundMode {
                ledger.players = resumeState.restoredPlayers
                ledger.history = resumeState.restoredHistory
            }
            ledger.actions = resumeState.intentTimeline
            uno = resumeState.progress(for: gameType)
            resolvedTargetScore = resumeState.targetScore ?? resolvedTargetScore
            customAdjustEnabled = resumeState.customAdjustEnabled
            useLandscapeLayout = resumeState.useLandscapeLayout
            return
        }

        if let playersData = record.extraData?["players"]?.value as? [Any] {
            let restored: [MultiPlayerItem] = playersData.enumerated().compactMap { index, raw in
                guard let dict = raw as? [String: Any] else { return nil }
                return MultiPlayerItem.restored(
                    index: index,
                    name: dict["name"] as? String,
                    score: (dict["finalScore"] as? Int) ?? (dict["score"] as? Int) ?? 0
                )
            }
            if !restored.isEmpty {
                ledger.players = restored
            }
        }

        if gameType == .uno {
            if let target = record.extraData?["unoTargetScore"]?.value as? Int {
                resolvedTargetScore = target
            }
            if let rounds = record.extraData?["unoRoundCount"]?.value as? Int {
                uno.roundCount = rounds
            }
            if let series = UnoSeriesRecordCodec.decodeExtra(record.extraData?["unoSeries"]) {
                let completed = max(0, min(series.completedCount, series.games.count))
                uno.completedGames = Array(series.games.prefix(completed))
                if series.current.count >= 2 {
                    ledger.players = series.current.enumerated().map { index, player in
                        MultiPlayerItem.restored(index: index, name: player.name, score: player.score)
                    }
                }
                uno.actionBase = 1
                uno.finalized = false
                uno.awardByPoints = false
            }
        }
        if let flag = record.extraData?["multiScoreCustomAdjustEnabled"]?.value as? Bool {
            customAdjustEnabled = flag
        }
    }

    private func scheduleResumePersist() {
        guard room == nil, !gameFinished else { return }
        resumeSaveGeneration += 1
        let generation = resumeSaveGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard generation == resumeSaveGeneration else { return }
            persistRecord(finished: false)
        }
    }

    private func appendRecordAction(_ action: String) {
        let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
        ledger.actions.append("\(timestamp)|\(action)")
    }

    @discardableResult
    private func persistRecord(finished: Bool, candidate: MultiScoreLedger? = nil) -> Bool {
        // 结束并丢弃后退出路径不再回写快照；协作房由房间检查点持有权威记录。
        guard !restoreFailed, !exitingAfterDiscard, room == nil else { return false }
        guard finished || candidate != nil || multiScoreHasProgress else { return true }
        if isRoundMode && gameFinished && finishedAt != nil { return true }
        let current = candidate ?? ledger
        let players = current.players
        let history = current.history
        let actions = current.actions
        let isFinished = finished || gameFinished
        let end = (isFinished ? finishedAt : nil) ?? Date()
        let isUno = gameType == .uno
        let resumeState = isRoundMode ? current.roundSnapshot(
            customAdjust: customAdjustEnabled, landscape: useLandscapeLayout, style: roundStyle
        ) : MultiScoreResumeState(
            players: players,
            undoHistory: history.map(\.scores),
            undoEntries: history,
            intentTimeline: actions,
            unoRoundCount: uno.roundCount,
            targetScore: isUno ? effectiveTargetScore : nil,
            customAdjustEnabled: customAdjustEnabled,
            useLandscapeLayout: useLandscapeLayout,
            completedUnoGames: isUno ? uno.completedGames : nil,
            unoSeriesActionBase: isUno ? uno.actionBase : nil,
            unoSeriesFinalized: isUno ? uno.finalized : nil,
            unoSeriesAwardByPoints: isUno ? uno.awardByPoints : nil
        )
        let baseRecord: ScoreboardRecord
        do {
            baseRecord = try resumeState.record(
                id: recordId, gameType: gameType, startTime: gameStartTime, end: end, finished: isFinished
            )
        } catch {
            ScoreboardPersistenceFailureReporter.report(
                error,
                context: "Failed to encode \(gameType.rawValue) record \(recordId)"
            )
            return false
        }
        let previous = ManualResumeSessionStore.load(recordID: recordId)?.draftRecord
        let record = PlaySessionRecordPreparer.prepare(
            baseRecord,
            previous: previous,
            now: isFinished ? end : Date()
        )
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: isFinished)
            if isFinished {
                finishedAt = end
                ScoreboardRecordsViewModel.shared.refreshRecords()
            }
            return true
        } catch {
            ScoreboardPersistenceFailureReporter.report(
                error,
                context: "Failed to save \(gameType.rawValue) record \(recordId)"
            )
            #if DEBUG
            print("[MultiScoreboardView] Failed to save record: \(error)")
            #endif
            return false
        }
    }

    private func saveBeforeExit() -> Bool {
        flushRoundTap()
        let success = persistRecord(finished: gameFinished)
        guard isRoundMode && !success else { return true }
        showTransientToast(NSLocalizedString("scoreboard_save_failed", comment: ""))
        return false
    }

    private func handleExitAttempt(fromMenu: Bool) {
        if room != nil, let onNavigationBack {
            onNavigationBack()
            return
        }
        VibrationManager.shared.vibrateHeavy()
        if fromMenu {
            if menuConfirm.armOrConfirm(.exit) {
                toastMessage = nil
                showMenu = false
                cancelPlayerEdit()
                guard saveBeforeExit() else { return }
                performScoreboardExit(
                    onNavigationBack: onNavigationBack,
                    dismiss: dismiss
                )
                return
            }
            showTransientToast(ScoreboardMenuConfirmAction.exit.localizedToast)
            return
        }

        if exitGuard.armOrConfirm() {
            toastMessage = nil
            cancelPlayerEdit()
            guard saveBeforeExit() else { return }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
            return
        }

        let prompt = ScoreboardDoubleBackExitGuard.localizedPrompt
        toastMessage = prompt
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if !exitGuard.isArmed(), toastMessage == prompt {
                toastMessage = nil
            }
        }
    }
}

#Preview {
    NavigationStack {
        MultiScoreboardView()
    }
}
