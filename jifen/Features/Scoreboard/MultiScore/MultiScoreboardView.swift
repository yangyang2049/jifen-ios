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

enum MultiScoreRules {
    static let scoreRange = -9999 ... 9999

    static func normalizedPlayerCount(_ requested: Int, gameType: GameType) -> Int {
        let range = gameType == .uno ? 2 ... 10 : MultiScoreCapacity.minPlayers ... MultiScoreCapacity.maxPlayers
        return min(range.upperBound, max(range.lowerBound, requested))
    }

    static func adjustedScore(_ current: Int, delta: Int) -> Int {
        scoreRange.clamp(current + delta)
    }

    static func uniqueLeaderIndex(scores: [Int]) -> Int? {
        guard let best = scores.max(), scores.filter({ $0 == best }).count == 1 else { return nil }
        return scores.firstIndex(of: best)
    }

    static func targetWinnerIndex(scores: [Int], target: Int) -> Int? {
        scores.firstIndex { $0 >= target }
    }
}

struct MultiPlayerItem: Identifiable, Codable, Equatable {
    let id: Int
    var name: String
    var score: Int
}

struct MultiScoreUndoEntry: Codable, Equatable {
    let scores: [Int]
    var names: [String]?
    var actionIndex: Int?
    var unoRoundCount: Int?
    var completedUnoGames: [UnoSeriesGame]?
    var unoSeriesActionBase: Int?
    var unoSeriesFinalized: Bool?
    var unoSeriesAwardByPoints: Bool?
}

struct MultiScoreResumeState: Codable, Equatable {
    var schemaVersion = 1
    let players: [MultiPlayerItem]
    let undoHistory: [[Int]]
    var undoEntries: [MultiScoreUndoEntry]?
    let intentTimeline: [String]
    let unoRoundCount: Int
    let targetScore: Int?
    let customAdjustEnabled: Bool
    let useLandscapeLayout: Bool
    var completedUnoGames: [UnoSeriesGame]?
    var unoSeriesActionBase: Int?
    var unoSeriesFinalized: Bool?
    var unoSeriesAwardByPoints: Bool?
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

    @State private var players: [MultiPlayerItem]
    @State private var history: [MultiScoreUndoEntry] = []
    @State private var actions: [String] = []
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
    @State private var playerEditName = ""
    @State private var playerEditScore = 0
    @State private var initialSetupApplied = false
    @State private var suppressedTapIndex: Int? = nil
    @State private var suppressedTapUntil: Date = .distantPast
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var exitClickTime: TimeInterval = 0
    @State private var toastMessage: String? = nil
    @State private var showUnoRoundPanel = false
    @State private var showFinishedRecordDetail = false
    @State private var unoRoundPlayerIndex: Int? = nil
    @State private var unoSelectedWinnerIndex: Int = 0
    @State private var unoNumberTotalText = ""
    @State private var unoAction20 = 0
    @State private var unoWild40 = 0
    @State private var unoWild50 = 0
    @State private var unoRoundCount = 0
    @State private var completedUnoGames: [UnoSeriesGame] = []
    @State private var unoSeriesActionBase = 1
    @State private var unoSeriesFinalized = false
    @State private var unoSeriesAwardByPoints = false
    @State private var unoSeriesDialog: UnoSeriesDialogPresentation? = nil
    @State private var customAdjustEnabled = false
    @State private var customAdjustIndex: Int? = nil
    @State private var resolvedTargetScore: Int?
    @State private var appearance = ScoreboardAppearanceSnapshot.current()
    @State private var typographySession: ScoreboardTypographySession
    @State private var preferences = PreferencesManager.shared
    @State private var showDisplaySettings = false
    @State private var styleEditorEntry = ScoreboardStyleEditorEntry()
    @State private var chromeVisible = true
    @State private var immersiveGeneration = 0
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
    @State private var rosterQuery = ""
    @ObservedObject private var externalDisplay = ExternalDisplayCoordinator.shared
    @State private var useLandscapeLayout: Bool
    @FocusState private var unoNumberFieldFocused: Bool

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
        _players = State(initialValue: defaultMultiPlayerNames(count: safeCount).enumerated().map {
            MultiPlayerItem(id: $0.offset, name: $0.element, score: 0)
        })
        #if DEBUG
        if MarketingScreenshotFixture.isRequested("multi") {
            let names = MarketingScreenshotFixture.names
            let scores = [12, 8, 15, 3]
            _players = State(initialValue: names.enumerated().map {
                MultiPlayerItem(id: $0.offset, name: $0.element, score: scores[$0.offset % scores.count])
            })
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
        case .multiScoreboard: return preferences.multiScoreboardStyle
        case .uno: return preferences.unoScoreboardStyle
        default: return .default
        }
    }

    /// 这套样式只属于多人计分与 UNO：底色、空位、描边与投屏都要跟着它切换。
    private var hasProjectGridStyle: Bool {
        gameType == .multiScoreboard || gameType == .uno
    }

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
                        unoTargetBadge
                    }

                    if shouldShowChrome,
                       !showUnoRoundPanel,
                       unoSeriesDialog == nil,
                       playerEditIndex == nil,
                       customAdjustIndex == nil {
                        bottomControls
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
                        playerEditOverlay(index: index)
                    }

                    if showUnoRoundPanel {
                        unoRoundOverlay(safeArea: safeGeometry.safeAreaInsets)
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
                restoreResumeIfNeeded()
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
            players = match.names.indices.map { MultiPlayerItem(id: $0, name: match.names[$0], score: match.scores[$0]) }
            gameFinished = match.finished
            completedUnoGames = RoomCardProgress.read(root)?.unoGames ?? []
            resolvedTargetScore = root["uno"]?["targetScore"]?.roomInt
            unoRoundCount = root["uno"]?["roundCount"]?.roomInt ?? 0
            customAdjustEnabled = root["customAdjustEnabled"]?.boolValue ?? false
            if let opened = roomDialogFrame, let room,
               let adapter = room.adapter as? NativeSpecialtyAdapter,
                let openingRoot = adapter.data(opened),
                roomDialogContextChanged(adapter: adapter, openingRoot: openingRoot, root: root) {
                cancelPlayerEdit()
                showUnoRoundPanel = false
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
            if presented { pendingTapIndex = nil }
        }
        .onDisappear {
            pendingTapIndex = nil
            if room == nil { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
            persistRecord(finished: gameFinished)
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
            rosterSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showFinishedRecordDetail) {
            NavigationStack {
                ScoreboardRecordDetailPage(recordId: recordId)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ModalCloseButton { showFinishedRecordDetail = false }
                        }
                    }
            }
        }
        .scoreboardRoomInvitation(
            enabled: !gameFinished,
            capture: {
                let rules = MultiRoomRules(game: gameType == .uno ? "uno" : "multi_scoreboard")
                let checkpoint = rules.boardSeed(names: players.map(\.name), scores: players.map(\.score),
                                                 startedAt: Int(CoScoringBoardInvitation.milliseconds(gameStartTime)),
                                                 target: effectiveTargetScore, roundCount: unoRoundCount, customAdjust: customAdjustEnabled)
                let count = max(0, unoSeriesTimelineCount() - 1)
                let progress = RoomCardProgress(revision: 0, unoGames: completedUnoGames, actionCount: count)
                return .specialty(rules, root: gameType == .uno
                    ? checkpoint.map { progress.writing(to: $0, revision: 0) } : checkpoint, recordID: recordId)
            },
            onLeaveBoard: onNavigationBack
        )
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: MatchEndSession.kind(for: gameType),
            hasProgress: multiScoreHasProgress,
            canPause: room == nil,
            canDiscard: room == nil,
            message: room != nil
                ? NSLocalizedString("match_end_linked", comment: "") : nil
        ) { choice in
            applyMatchEndChoice(choice)
        }
    }

    // MARK: - Grid

    private func scoreboardGrid(geo: GeometryProxy, safeArea: EdgeInsets) -> some View {
        let geometry = MultiScoreGridGeometry(
            size: geo.size,
            topInset: gameType == .multiScoreboard ? safeArea.top : 0
        )
        let layout = MultiScorePaging.layout(
            gameType: gameType,
            playerCount: players.count,
            landscape: useLandscapeLayout,
            size: geometry.contentSize,
            anchorPlayer: anchorPlayer
        )
        let rows = layout.rows
        let showsSeatNumbers = layout.paginated
        // 姓名与分数分区后，比分区也要避开底部返回/菜单和分页控件。
        // 全部卡片使用相同净空，控件显隐时字号与位置保持稳定。
        let baseBottomInset: CGFloat = gameType == .multiScoreboard
            ? ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize + 4
            : (layout.pageCount > 1 ? 20 : 0)
        let scoreBottomInset: CGFloat = layout.pageCount > 1
            ? max(baseBottomInset, safeArea.bottom + 48)
            : baseBottomInset

        return ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    let cellHeight = geometry.rowHeight(at: rowIndex, rowCount: rows.count)
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { columnIndex, playerIndex in
                            if let playerIndex, players.indices.contains(playerIndex) {
                                playerPanel(
                                    index: playerIndex, player: players[playerIndex], height: cellHeight,
                                    seatNumber: showsSeatNumbers ? playerIndex + 1 : nil,
                                    scoreBottomInset: scoreBottomInset,
                                    nameInsets: EdgeInsets(
                                        top: rowIndex == 0 ? safeArea.top : 0,
                                        leading: columnIndex == 0 ? safeArea.leading : 0,
                                        bottom: 0,
                                        trailing: columnIndex == row.count - 1 ? safeArea.trailing : 0
                                    )
                                )
                                    .frame(maxWidth: .infinity)
                            } else {
                                extraCellPlaceholder(height: cellHeight, showEmoji: true)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .frame(height: cellHeight)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .contentShape(Rectangle())
            .simultaneousGesture(pagingGesture(layout: layout))
            .onAppear { currentPageCount = layout.pageCount }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                invalidateUnoRoundPanelIfNeeded()
            }
            .onChange(of: layout.pageCount) { _, count in currentPageCount = count }

            if layout.pageCount > 1,
               shouldShowChrome,
               playerEditIndex == nil,
               customAdjustIndex == nil,
               !showUnoRoundPanel {
                pagingControls(layout: layout)
                    .padding(.bottom, max(4, safeArea.bottom + 4))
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

    private func pagingControls(layout: MultiScorePageLayout) -> some View {
        HStack(spacing: 14) {
            Button {
                goToPage(layout.page - 1, layout: layout)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(layout.page > 0 ? 1 : 0.3))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(layout.page == 0)
            .accessibilityLabel(NSLocalizedString("multi_score_previous_page", value: "上一页", comment: ""))
            .accessibilityIdentifier("multi_score_previous_page")

            HStack(spacing: 6) {
                ForEach(0 ..< layout.pageCount, id: \.self) { index in
                    Circle()
                        .fill(Color.white.opacity(index == layout.page ? 0.95 : 0.32))
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pagingDescription(layout))

            Button {
                goToPage(layout.page + 1, layout: layout)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(layout.page + 1 < layout.pageCount ? 1 : 0.3))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(layout.page + 1 >= layout.pageCount)
            .accessibilityLabel(NSLocalizedString("multi_score_next_page", value: "下一页", comment: ""))
            .accessibilityIdentifier("multi_score_next_page")
        }
        .padding(.horizontal, 8)
        .background(Capsule().fill(Color.black.opacity(0.28)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("multi_score_paging_controls")
    }

    private func pagingDescription(_ layout: MultiScorePageLayout) -> String {
        String(
            format: NSLocalizedString(
                "multi_score_page_description",
                value: "第 %d 页，共 %d 页，玩家 %d 至 %d",
                comment: ""
            ),
            layout.page + 1,
            layout.pageCount,
            layout.start + 1,
            layout.start + layout.count
        )
    }

    private func goToPage(_ target: Int, layout: MultiScorePageLayout) {
        guard layout.pageCount > 1 else { return }
        let clamped = min(max(0, target), layout.pageCount - 1)
        if clamped != layout.page { VibrationManager.shared.vibrateSelection() }
        anchorPlayer = min(clamped * layout.capacity, max(0, players.count - 1))
        revealImmersiveChrome()
    }

    private func extraCellPlaceholder(height: CGFloat, showEmoji: Bool) -> some View {
        (hasProjectGridStyle && gridStyle.mode == .solid
            ? Color(hex: gridStyle.solidColor.hex) : Color.white.opacity(0.05))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .onTapGesture { revealImmersiveChrome() }
    }

    private var bottomControls: some View {
        VStack {
            Spacer()
            HStack {
                Button {
                    handleExitAttempt(fromMenu: false)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: ScoreboardConstants.buttonIconSize))
                        .foregroundColor(.white)
                        .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                        .background(Circle().fill(appearance.palette.chrome))
                }
                .modifier(ScoreboardBackButtonAccessibility(isBack: true))
                .padding(.leading, ScoreboardConstants.buttonPadding)
                .padding(.bottom, ScoreboardConstants.buttonPadding)

                Spacer()

                Button {
                    VibrationManager.shared.vibrateMedium()
                    showMenu = true
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: ScoreboardConstants.buttonIconSize))
                        .foregroundColor(.white)
                        .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                        .background(Circle().fill(appearance.palette.chrome))
                }
                .accessibilityIdentifier("scoreboard_menu_button")
                .padding(.trailing, ScoreboardConstants.buttonPadding)
                .padding(.bottom, ScoreboardConstants.buttonPadding)
            }
        }
        .ignoresSafeArea(.all, edges: [.bottom, .leading, .trailing])
    }

    private var unoTargetBadge: some View {
        GeometryReader { proxy in
            let targetText = String(
                format: NSLocalizedString("uno_target_badge", value: "目标 %d", comment: ""),
                effectiveTargetScore
            )
            let badgeText = String(
                format: NSLocalizedString("uno_series_round_format", value: "第 %d 局", comment: ""),
                max(1, completedUnoGames.count + (room != nil && gameFinished ? 0 : 1))
            ) + " · " + targetText
            let secondarySize = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .uno,
                    containerSize: CGSize(width: min(proxy.size.width * 0.5, 320), height: max(80, proxy.size.height * 0.22)),
                    nameText: "",
                    scoreText: "",
                    secondaryText: badgeText,
                    preference: typographySession.effectivePreference,
                    horizontalPadding: 20,
                    isLargeScreen: Theme.usesPadLayout
                )
            ).secondaryFontSize
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Text("🎴")
                            .font(.system(size: max(13, secondarySize * 0.45)))
                        Text(badgeText)
                            .font(typographySession.effectivePreference.font.swiftUIFont(
                                size: max(13, secondarySize * 0.45),
                                weight: .medium
                            ))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.35)))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("uno_target_badge")
                    Spacer()
                }
                .frame(height: ScoreboardConstants.buttonSize)
                .padding(.bottom, ScoreboardConstants.buttonPadding)
            }
        }
        .allowsHitTesting(false)
    }

    private func playerPanel(
        index: Int,
        player: MultiPlayerItem,
        height: CGFloat,
        seatNumber: Int? = nil,
        scoreBottomInset: CGFloat = 0,
        nameInsets: EdgeInsets
    ) -> some View {
        GeometryReader { panelGeo in
            let baseNameTopInset = seatNumber == nil ? 12.0 : 28.0
            let nameTopInset = baseNameTopInset + nameInsets.top
            // The grid already gives the first row extra height for its safe
            // area. Typography uses the same content height for every row.
            let contentSize = CGSize(
                width: panelGeo.size.width,
                height: max(1, panelGeo.size.height - (gameType == .multiScoreboard ? nameInsets.top : 0))
            )
            let minimumNameScoreGap: CGFloat = 8
            let typography = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: gameType == .uno ? .uno : .multi,
                    containerSize: MultiScorePaging.scoreContentSize(contentSize, bottomInset: scoreBottomInset),
                    nameText: player.name,
                    scoreText: "\(player.score)",
                    secondaryText: "",
                    preference: typographySession.effectivePreference,
                    horizontalPadding: 12,
                    reservedHeight: gameType == .uno ? 44 : baseNameTopInset + minimumNameScoreGap,
                    isLargeScreen: Theme.usesPadLayout
                )
            )
            let nameScoreGap = max(minimumNameScoreGap, typography.nameToScoreSpacing)
            let customFont = typographySession.effectivePreference.font.postScriptName
                .flatMap { UIFont(name: $0, size: 100) }
            let nameLineHeight = (customFont?.withSize(typography.nameFontSize)
                ?? UIFont.systemFont(ofSize: typography.nameFontSize, weight: .medium)).lineHeight
            let scoreLineHeight = (customFont?.withSize(typography.scoreFontSize)
                ?? UIFont.systemFont(ofSize: typography.scoreFontSize, weight: .bold)).lineHeight
            let scoreAreaHeight = panelGeo.size.height - nameTopInset - nameLineHeight
                - nameScoreGap - scoreBottomInset
            // 下移只使用比分区的剩余留白，不侵占姓名或底部悬浮控件的净空。
            let scoreDownshift = min(18, max(0, (scoreAreaHeight - scoreLineHeight - 2) / 2))
            let nameLabel = Text(player.name)
                .font(typographySession.effectivePreference.font.swiftUIFont(
                    size: typography.nameFontSize,
                    weight: .medium
                ))
                .foregroundColor(Color(hex: gridStyle.foregroundHex))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Theme.sm)
            let scoreLabel = Text("\(player.score)")
                .font(typographySession.effectivePreference.font.swiftUIFont(size: typography.scoreFontSize))
                .foregroundColor(Color(hex: gridStyle.foregroundHex))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityIdentifier("multi_score_value_\(player.id)")
            ZStack {
                if let seatNumber {
                    // 分页时的全局席位编号（末页仍是 46～50 号），不写回比赛数据。
                    Text("\(seatNumber)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: gridStyle.foregroundHex).opacity(0.62))
                        .padding(.top, 6 + nameInsets.top)
                        .padding(.trailing, 8 + nameInsets.trailing)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }

                if gameType == .multiScoreboard {
                    // 姓名独占顶部一行，分数在其下方的剩余区域略向下对齐。
                    // 固定间隔也参与字号预算，放大字号时不会相互覆盖。
                    VStack(spacing: nameScoreGap) {
                        nameLabel
                            .padding(.leading, nameInsets.leading)
                            .padding(.trailing, nameInsets.trailing)
                            .frame(maxWidth: .infinity)
                            .fixedSize(horizontal: false, vertical: true)
                        scoreLabel
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .offset(y: scoreDownshift)
                    }
                    .padding(.top, nameTopInset)
                    .padding(.bottom, scoreBottomInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    nameLabel
                        .padding(.top, seatNumber == nil ? 12 : 28)
                        .padding(nameInsets)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    scoreLabel
                        .padding(.bottom, scoreBottomInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: height)
        .background(panelColor(index: index))
        .overlay {
            if hasProjectGridStyle, gridStyle.mode == .solid {
                Rectangle().strokeBorder(Color(hex: gridStyle.foregroundHex).opacity(0.1), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            LongPressGesture(minimumDuration: 0.45)
                .exclusively(before: TapGesture())
                .onEnded { gesture in
                    switch gesture {
                    case .first: openPlayerEdit(index: index)
                    case .second: handlePlayerTap(index: index)
                    }
                }
        )
        .simultaneousGesture(playerGesture(index: index))
    }

    private func playerGesture(index: Int) -> some Gesture {
        DragGesture(minimumDistance: 40)
            .onEnded { value in
                guard !gameFinished, (room == nil || players.count <= 9), gameType != .uno, !customAdjustEnabled, playerEditIndex == nil else { return }
                if value.translation.height < -40, abs(value.translation.width) < 60 {
                    adjustScore(index: index, delta: 1)
                } else if value.translation.height > 40, abs(value.translation.width) < 60 {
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

        pendingTapIndex = index
        pendingTapAt = now
        let capturedIndex = index
        DispatchQueue.main.asyncAfter(deadline: .now() + doubleTapWindow) {
            guard pendingTapIndex == capturedIndex else { return }
            pendingTapIndex = nil
            guard !gameFinished,
                  playerEditIndex == nil,
                  !showDisplaySettings,
                  !styleEditorEntry.isEditing else { return }
            adjustScore(index: capturedIndex, delta: 1)
        }
    }

    // MARK: - Roster（找人）

    private var rosterSheet: some View {
        let query = rosterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = players.enumerated().filter { pair in
            let seat = String(pair.offset + 1)
            guard !query.isEmpty else { return true }
            if seat == query || seat.hasPrefix(query) { return true }
            return pair.element.name.localizedCaseInsensitiveContains(query)
        }

        return VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(Theme.textSecondary)
                TextField(
                    NSLocalizedString("multi_score_find_player", value: "搜索姓名或输入编号", comment: ""),
                    text: $rosterQuery
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("multi_score_find_player_field")
                if !rosterQuery.isEmpty {
                    Button {
                        rosterQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.md)
            .padding(.vertical, Theme.sm)
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(Theme.md)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(matches), id: \.element.id) { index, player in
                        Button {
                            VibrationManager.shared.vibrateSelection()
                            anchorPlayer = index
                            showRoster = false
                            revealImmersiveChrome()
                        } label: {
                            HStack(spacing: Theme.sm) {
                                Text("\(index + 1)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Theme.textSecondary)
                                    .frame(width: 28, alignment: .trailing)
                                Text(player.name)
                                    .font(.system(size: 16))
                                    .foregroundColor(Theme.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Spacer(minLength: Theme.sm)
                                Text("\(player.score)")
                                    .font(.system(size: 16, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundColor(Theme.textPrimary)
                            }
                            .padding(.horizontal, Theme.md)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("multi_score_roster_row_\(index)")

                        Divider().padding(.leading, 44)
                    }

                    if matches.isEmpty {
                        Text(NSLocalizedString("multi_score_find_player_no_result", value: "没有匹配结果", comment: ""))
                            .font(.system(size: 14))
                            .foregroundColor(Theme.textSecondary)
                            .padding(Theme.lg)
                    }
                }
            }
        }
        .background(Theme.dialogSurfaceBackground)
    }

    // MARK: - Menu

    @ViewBuilder
    private var multiScoreGameOverDialog: some View {
        if gameType == .uno, room == nil, gameFinished {
            let series = currentUnoSeries(award: unoSeriesAwardByPoints)
            let standings = UnoSeriesRules.standings(series)
            let winnerIds = UnoSeriesRules.winnerIds(series)
            let winnerIndices = Set(standings.indices.filter { winnerIds.contains(standings[$0].id) })
            let hasWins = UnoSeriesRules.hasWins(series)
            let names = standings.map(\.name)
            let scores = standings.map(\.score)
            GameOverDialog(
                winnerName: standings.first?.name ?? finishedWinnerName,
                gameType: gameType,
                multiNames: names,
                multiScores: scores,
                winnerIndices: hasWins ? winnerIndices : [],
                statusTitle: hasWins
                    ? nil
                    : NSLocalizedString("card_series_pending", value: "未分胜负", comment: ""),
                gameLabel: series.games.count > 1 && hasWins
                    ? NSLocalizedString("uno_series_result", value: "UNO · 胜局", comment: "")
                    : nil,
                shareRecordId: recordId,
                onNewGame: {
                    startNewMatch()
                },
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
                    performScoreboardExit(
                        onNavigationBack: onNavigationBack,
                        dismiss: dismiss
                    )
                }
            )
        } else {
            GameOverDialog(
                winnerName: finishedWinnerName,
                gameType: gameType,
                multiNames: players.map(\.name),
                multiScores: players.map(\.score),
                shareRecordId: recordId,
                onNewGame: {
                    startNewMatch()
                },
                onRecords: {
                    persistRecord(finished: gameFinished)
                    showFinishedRecordDetail = true
                },
                onShare: {
                    let text = zip(players.map(\.name), players.map(\.score))
                        .map { "\($0) \($1)" }
                        .joined(separator: " · ")
                    ScoreboardShareSupport.present(text: text)
                },
                onExit: {
                    persistRecord(finished: gameFinished)
                    performScoreboardExit(
                        onNavigationBack: onNavigationBack,
                        dismiss: dismiss
                    )
                }
            )
        }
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
            showSettleMatch: gameType != .uno || localUno,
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
        // 旋转方向与结算同属“赛后操作”一类，放在「结束比赛」之后（orderedMatchItems 会把结算置底）。
        // 对齐安卓 ScoreboardMenuDialog：文案显示目标状态（当前横屏 → 竖屏，当前竖屏 → 横屏）。
        items.append(
            ScoreboardMenuItem(
                title: useLandscapeLayout
                    ? NSLocalizedString("multi_score_portrait", value: "竖屏", comment: "")
                    : NSLocalizedString("multi_score_landscape", value: "横屏", comment: ""),
                action: "layout",
                group: .match,
                icon: "rotate.left"
            )
        )
        return items.filter { room == nil || $0.action != "undo" }
    }

    private func handleMultiScoreMenuAction(_ action: String) {
        menuConfirm.prepareForMenuTap(action)
        switch action {
        case "undo":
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
        case "roster":
            showMenu = false
            rosterQuery = ""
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
        !history.isEmpty
            || players.contains { $0.score != 0 }
            || !actions.isEmpty
            || gameFinished
    }

    private func applyMatchEndChoice(_ choice: MatchEndChoice) {
        guard !matchEndBusy, room == nil else { return }
        switch choice {
        case .save:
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
                persistRecord(finished: false)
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
            break
        }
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
        appendRecordAction("layout:\(useLandscapeLayout ? "landscape" : "portrait")")
        showMenu = false
    }

    private func panelColor(index: Int) -> Color {
        Color(hex: gridStyle.backgroundHex(index: index))
    }

    private func playerPlaceholder(_ index: Int) -> String {
        DefaultParticipantNames.numberedPlayer(index + 1)
    }

    private func openPlayerEdit(index: Int) {
        guard players.indices.contains(index), !gameFinished else { return }
        pendingTapIndex = nil
        customAdjustIndex = nil
        suppressedTapIndex = index
        suppressedTapUntil = Date().addingTimeInterval(0.5)
        roomEditBase = room == nil ? nil : players[index]
        roomDialogFrame = room?.projected
        playerEditName = players[index].name
        playerEditScore = players[index].score
        playerEditIndex = index
        VibrationManager.shared.vibrateMedium()
        revealImmersiveChrome()
    }

    private func cancelPlayerEdit() {
        playerEditIndex = nil
        playerEditName = ""
        roomEditBase = nil
        roomDialogFrame = nil
    }

    private func confirmPlayerEdit(index: Int) {
        guard players.indices.contains(index) else {
            cancelPlayerEdit()
            return
        }
        let name = playerEditName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showTransientToast(NSLocalizedString(
                "multi_score_rename_warning",
                value: "请输入玩家名称",
                comment: ""
            ))
            return
        }

        let old = roomEditBase ?? players[index]
        let newScore = if room != nil, gameType == .uno {
            min(max(9_999, effectiveTargetScore), max(-9_999, playerEditScore))
        } else {
            MultiScoreRules.scoreRange.clamp(playerEditScore)
        }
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
        captureUndo(restoresNames: old.name != name)
        if old.score != newScore {
            appendRecordAction("edit:\(index):\(newScore - old.score)")
        } else {
            appendRecordAction("rename:\(index)")
        }
        players[index].name = name
        players[index].score = newScore
        Task { await commonNamesManager.saveNameIfNeeded(name, .player) }
        cancelPlayerEdit()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        scheduleResumePersist()
    }

    private func playerEditAdjustButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button {
            VibrationManager.shared.vibrateLight()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 56, height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    private func playerEditOverlay(index: Int) -> some View {
        GeometryReader { proxy in
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: 320,
                padPreferredWidth: 420
            )

            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { cancelPlayerEdit() }

                VStack(spacing: 16) {
                    Text(NSLocalizedString("multi_score_edit_title", value: "编辑玩家", comment: ""))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)

                    ScoreboardNameEditorField(
                        placeholder: NSLocalizedString("multi_score_rename_placeholder", value: "玩家名称", comment: ""),
                        text: $playerEditName,
                        nameType: .player,
                        scoreboardFont: typographySession.effectivePreference.font,
                        onSubmit: { confirmPlayerEdit(index: index) },
                        accessibilityIdentifier: "multi_score_player_name_editor"
                    )

                    VStack(spacing: 8) {
                        Text(NSLocalizedString("multi_score_edit_score_label", value: "分数", comment: ""))
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.65))

                        HStack(spacing: 12) {
                            playerEditAdjustButton(systemName: "minus") {
                                playerEditScore = MultiScoreRules.adjustedScore(playerEditScore, delta: -1)
                            }
                            Text("\(playerEditScore)")
                                .font(typographySession.effectivePreference.font.swiftUIFont(size: 30))
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                            playerEditAdjustButton(systemName: "plus") {
                                playerEditScore = MultiScoreRules.adjustedScore(playerEditScore, delta: 1)
                            }
                        }
                    }

                    HStack(spacing: 16) {
                        Button {
                            cancelPlayerEdit()
                        } label: {
                            Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            confirmPlayerEdit(index: index)
                        } label: {
                            Text(NSLocalizedString("confirm", value: "确定", comment: ""))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.textOnPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Capsule().fill(Theme.primary))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(24)
                .frame(width: dialogWidth)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.7)))
            }
        }
        .zIndex(20)
    }

    private var effectiveTargetScore: Int {
        resolvedTargetScore ?? (gameType == .uno ? 500 : Int.max)
    }

    // MARK: - UNO round overlay

    private var unoRoundTotal: Int {
        let number = Int(unoNumberTotalText).map { max(0, min(9999, $0)) } ?? 0
        return UnoRoundScore.total(number: number, action20: unoAction20, wild40: unoWild40, wild50: unoWild50)
    }

    private func unoRoundOverlay(safeArea: EdgeInsets) -> some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { showUnoRoundPanel = false }

            VStack(spacing: 0) {
                Spacer(minLength: 12)
                VStack(alignment: .leading, spacing: 14) {
                    Capsule()
                        .fill(Color.white.opacity(0.32))
                        .frame(width: 44, height: 5)
                        .frame(maxWidth: .infinity)

                    HStack {
                        Text(NSLocalizedString("uno_round_sheet_title", value: "UNO 结算", comment: ""))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                        Spacer()
                        Text(String(
                            format: NSLocalizedString("uno_round_total_format", value: "本局 %d 分", comment: ""),
                            unoRoundTotal
                        ))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.primary)
                    }

                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(NSLocalizedString("uno_round_winner", value: "本局赢家", comment: ""))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.scoreboardDialogTextSecondary)

                            LazyVGrid(
                                columns: [GridItem(.flexible()), GridItem(.flexible())],
                                spacing: 8
                            ) {
                                ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
                                    Button {
                                        unoSelectedWinnerIndex = index
                                        VibrationManager.shared.vibrateLight()
                                    } label: {
                                        Text(player.name)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.7)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: ScoreboardConstants.minimumTouchTarget)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(unoSelectedWinnerIndex == index ? Theme.primary : Theme.scoreboardDialogControl)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                        Divider().overlay(Color.white.opacity(0.12))

                        VStack(spacing: 10) {
                            HStack {
                                Text(NSLocalizedString("uno_number_total", value: "数字牌合计", comment: ""))
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                Spacer()
                                TextField("0", text: $unoNumberTotalText)
                                    .keyboardType(.numberPad)
                                    .focused($unoNumberFieldFocused)
                                    .onChange(of: unoNumberTotalText) { _, value in
                                        unoNumberTotalText = normalizedDecimalDigits(value, limit: 4)
                                    }
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                                    .padding(.horizontal, 10)
                                    .frame(height: 38)
                                    .background(Theme.scoreboardDialogControl)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .toolbar {
                                        ToolbarItemGroup(placement: .keyboard) {
                                            Spacer()
                                            Button(NSLocalizedString("done", value: "完成", comment: "")) {
                                                unoNumberFieldFocused = false
                                            }
                                        }
                                    }
                            }

                            unoCountStepper(
                                title: NSLocalizedString("uno_action_20_count", value: "20 分功能牌张数", comment: ""),
                                hint: NSLocalizedString("uno_action_20_hint", value: "+2 / 跳过 / 反转 x20", comment: ""),
                                value: $unoAction20
                            )
                            unoCountStepper(
                                title: NSLocalizedString("uno_wild_40_count", value: "40 分万能牌张数", comment: ""),
                                hint: NSLocalizedString("uno_wild_40_hint", value: "洗手牌 / 自定义万能牌 x40", comment: ""),
                                value: $unoWild40
                            )
                            unoCountStepper(
                                title: NSLocalizedString("uno_wild_50_count", value: "50 分万能牌张数", comment: ""),
                                hint: NSLocalizedString("uno_wild_50_hint", value: "万能牌 / +4 x50", comment: ""),
                                value: $unoWild50
                            )
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }

                    HStack(spacing: 12) {
                        Button {
                            unoNumberFieldFocused = false
                            showUnoRoundPanel = false
                        } label: {
                            Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Theme.scoreboardDialogControl)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            unoNumberFieldFocused = false
                            if confirmUnoRound() {
                                showUnoRoundPanel = false
                                roomDialogFrame = nil
                            }
                        } label: {
                            Text(NSLocalizedString("uno_confirm_round", value: "确认记分", comment: ""))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.textOnPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Theme.primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
                .frame(maxWidth: 900)
                .background(Theme.scoreboardDialogSurface)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.leading, max(16, safeArea.leading))
                .padding(.trailing, max(16, safeArea.trailing))
                .padding(.bottom, max(16, safeArea.bottom))
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func unoCountStepper(title: String, hint: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                }
                Spacer()
                HStack(spacing: 0) {
                    Button {
                        guard value.wrappedValue > 0 else { return }
                        VibrationManager.shared.vibrateLight()
                        value.wrappedValue -= 1
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)

                    Text("\(value.wrappedValue)")
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                        .frame(minWidth: 32, alignment: .center)

                    Button {
                        guard value.wrappedValue < 20 else { return }
                        VibrationManager.shared.vibrateLight()
                        value.wrappedValue += 1
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                .background(Theme.scoreboardDialogControl)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func openUnoRoundPanel(index: Int) {
        guard !gameFinished else { return }
        roomDialogFrame = room?.projected
        VibrationManager.shared.vibrateLight()
        unoRoundPlayerIndex = index
        unoSelectedWinnerIndex = index
        unoNumberTotalText = ""
        unoAction20 = 0
        unoWild40 = 0
        unoWild50 = 0
        showUnoRoundPanel = true
    }

    private func invalidateUnoRoundPanelIfNeeded() {
        guard showUnoRoundPanel, let room, let adapter = room.adapter as? NativeSpecialtyAdapter,
              let opened = roomDialogFrame, let openingRoot = adapter.data(opened),
              let current = adapter.data(room.projected),
              roomDialogContextChanged(adapter: adapter, openingRoot: openingRoot, root: current) else { return }
        showUnoRoundPanel = false
        roomDialogFrame = nil
    }

    private func roomDialogContextChanged(adapter: NativeSpecialtyAdapter, openingRoot: RoomFields,
                                          root: RoomFields) -> Bool {
        if openingRoot["resetAtVersion"] != root["resetAtVersion"] { return true }
        return adapter.rules.roundSettlementActions(openingRoot).contains {
            adapter.rules.revisionKey(openingRoot, action: $0) != adapter.rules.revisionKey(root, action: $0)
        }
    }

    private func confirmUnoRound() -> Bool {
        invalidateUnoRoundPanelIfNeeded()
        guard showUnoRoundPanel else { return false }
        if let rejected = room?.rejectedRoundAction {
            showTransientToast(NSLocalizedString("co_score_board_resync", value: "状态已变化，正在重新同步", comment: ""))
            room?.acknowledgeRoundRejection(rejected)
            return false
        }
        guard players.indices.contains(unoSelectedWinnerIndex) else {
            showTransientToast(NSLocalizedString("uno_select_winner_toast", value: "请选择本局赢家", comment: ""))
            return false
        }
        let number = Int(unoNumberTotalText).map { max(0, min(9999, $0)) } ?? 0
        let delta = UnoRoundScore.total(
            number: number,
            action20: unoAction20,
            wild40: unoWild40,
            wild50: unoWild50
        )
        guard delta > 0 else {
            showTransientToast(NSLocalizedString(
                "uno_zero_score_toast",
                value: "本局分数不能为 0，请输入赢家手中剩余牌的分值",
                comment: ""
            ))
            return false
        }
        if let room {
            let submitted = room.submitSpecialty(.uno(seat: unoSelectedWinnerIndex, numbers: number, actions: unoAction20,
                                      wild40: unoWild40, wild50: unoWild50), from: roomDialogFrame)
            if let rejected = room.rejectedRoundAction {
                showTransientToast(NSLocalizedString("co_score_board_resync", value: "状态已变化，正在重新同步", comment: ""))
                room.acknowledgeRoundRejection(rejected)
            }
            if submitted { VibrationManager.shared.vibrateMedium() }
            return submitted
        }
        captureUndo()
        players[unoSelectedWinnerIndex].score = MultiScoreRules.adjustedScore(
            players[unoSelectedWinnerIndex].score,
            delta: delta
        )
        unoRoundCount += 1
        appendRecordAction("uno_round:\(unoSelectedWinnerIndex):+\(delta)")
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        showUnoRoundPanel = false
        scheduleResumePersist()
        giveScoreFeedbackAndCheckTarget()
        return true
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
        captureUndo()
        players[index].score = MultiScoreRules.adjustedScore(players[index].score, delta: delta)
        appendRecordAction("adjust:\(index):\(delta > 0 ? "+" : "")\(delta)")
        giveScoreFeedbackAndCheckTarget()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        scheduleResumePersist()
    }

    private func giveScoreFeedbackAndCheckTarget() {
        if gameType == .uno, room == nil, !gameFinished,
           let leader = UnoSeriesRules.leader(unoSeriesPlayers()), leader.score >= effectiveTargetScore {
            VibrationManager.shared.vibrateHeavy()
            openUnoSeriesDialog(initialAward: false)
        } else {
            VibrationManager.shared.vibrateLight()
        }
    }

    // MARK: - UNO series

    private func recordActionBody(_ raw: String) -> String {
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        return parts.count >= 2 ? parts.dropFirst().joined(separator: "|") : raw
    }

    /// Mirrors the detailed action timeline (synthetic start at index 0). Layout
    /// toggles stay in the raw record but never enter the recap timeline.
    private func unoSeriesTimelineCount() -> Int {
        1 + actions.filter { !recordActionBody($0).hasPrefix("layout:") }.count
    }

    private func unoSeriesPlayers() -> [UnoSeriesPlayer] {
        players.map { UnoSeriesPlayer(id: $0.id, name: $0.name, score: $0.score) }
    }

    private func currentUnoSeries(award: Bool = false) -> UnoSeriesState {
        UnoSeriesRules.snapshot(
            completed: completedUnoGames,
            players: unoSeriesPlayers(),
            nextAction: unoSeriesTimelineCount(),
            totalHands: unoRoundCount,
            target: effectiveTargetScore,
            award: award,
            initialFrom: unoSeriesActionBase
        )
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
        let empty = completedUnoGames.count == series.games.count
        let leader = empty ? nil : UnoSeriesRules.leader(unoSeriesPlayers())
        let reached = leader.map { $0.score >= effectiveTargetScore } ?? false
        let sorted = unoSeriesPlayers().sorted {
            $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id
        }
        unoSeriesDialog = UnoSeriesDialogPresentation(
            completed: completedUnoGames,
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
        guard let leader = UnoSeriesRules.leader(unoSeriesPlayers()),
              leader.score >= effectiveTargetScore else { return }
        DispatchQueue.main.async {
            guard self.gameType == .uno, self.room == nil, !self.gameFinished, self.unoSeriesDialog == nil,
                  let currentLeader = UnoSeriesRules.leader(self.unoSeriesPlayers()),
                  currentLeader.score >= self.effectiveTargetScore else { return }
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
        completedUnoGames = series.games
        for index in players.indices {
            players[index].score = 0
        }
        history.removeAll()
        unoSeriesFinalized = false
        unoSeriesAwardByPoints = false
        unoSeriesDialog = nil
        showGameOverDialog = false
        VibrationManager.shared.vibrateMedium()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        scheduleResumePersist()
    }

    private func completeUnoSeriesFinish(award: Bool) {
        guard gameType == .uno, room == nil, !gameFinished else { return }
        unoSeriesDialog = nil
        let reached = UnoSeriesRules.leader(unoSeriesPlayers())
            .map { $0.score >= effectiveTargetScore } ?? false
        unoSeriesAwardByPoints = reached ? false : award
        unoSeriesFinalized = true
        gameFinished = true
        let series = currentUnoSeries(award: unoSeriesAwardByPoints)
        finishedWinnerName = UnoSeriesRules.standings(series).first?.name ?? ""
        VibrationManager.shared.vibrateHeavy()
        persistRecord(finished: true)
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        showGameOverDialog = true
    }

    private func captureUndo(restoresNames: Bool = false) {
        let isUno = gameType == .uno
        history.append(.init(
            scores: players.map(\.score),
            names: restoresNames ? players.map(\.name) : nil,
            actionIndex: actions.count,
            unoRoundCount: unoRoundCount,
            completedUnoGames: isUno ? completedUnoGames : nil,
            unoSeriesActionBase: isUno ? unoSeriesActionBase : nil,
            unoSeriesFinalized: isUno ? unoSeriesFinalized : nil,
            unoSeriesAwardByPoints: isUno ? unoSeriesAwardByPoints : nil
        ))
        if history.count > 50 { history.removeFirst() }
    }

    private func undoLast() {
        guard let last = history.popLast() else {
            showTransientToast(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
            return
        }
        for i in players.indices where last.scores.indices.contains(i) {
            players[i].score = last.scores[i]
        }
        if let names = last.names, names.count == players.count {
            for i in players.indices {
                players[i].name = names[i]
            }
        }
        if let actionIndex = last.actionIndex {
            if actions.indices.contains(actionIndex) { actions.remove(at: actionIndex) }
        } else if !actions.isEmpty {
            actions.removeLast()
        }
        if gameType == .uno {
            if let games = last.completedUnoGames { completedUnoGames = games }
            if let base = last.unoSeriesActionBase { unoSeriesActionBase = max(1, base) }
            if let finalized = last.unoSeriesFinalized { unoSeriesFinalized = finalized }
            if let award = last.unoSeriesAwardByPoints { unoSeriesAwardByPoints = award }
            unoSeriesDialog = nil
            if let priorRoundCount = last.unoRoundCount {
                unoRoundCount = max(0, priorRoundCount)
            } else if unoRoundCount > 0 {
                unoRoundCount -= 1
            }
        }
        VibrationManager.shared.vibrateLight()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        scheduleResumePersist()
        showTransientToast(NSLocalizedString("undone", value: "已撤销", comment: "Undo done"))
    }

    private func resetScores() {
        if let room {
            room.submitSpecialty(.sport("reset", 0, 0))
            castAnchorPlayer = 0
            return
        }
        captureUndo()
        for i in players.indices {
            players[i].score = 0
        }
        appendRecordAction("reset")
        anchorPlayer = 0
        castAnchorPlayer = 0
        gameFinished = false
        finishedAt = nil
        showGameOverDialog = false
        finishedWinnerName = ""
        unoRoundCount = 0
        if gameType == .uno {
            completedUnoGames.removeAll()
            unoSeriesFinalized = false
            unoSeriesAwardByPoints = false
            unoSeriesDialog = nil
            unoSeriesActionBase = unoSeriesTimelineCount()
        }
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        scheduleResumePersist()
    }

    private func startNewMatch() {
        let previousIdentityRecord = recordId
        persistRecord(finished: true)

        resumeSaveGeneration += 1
        recordId = ScoreboardRecordIdentity.next(prefix: gameType.canonicalScoreboardIdentifier)
        ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: recordId)
        gameStartTime = Date()
        history.removeAll()
        actions.removeAll()
        for index in players.indices {
            players[index].score = 0
        }
        gameFinished = false
        finishedAt = nil
        showGameOverDialog = false
        finishedWinnerName = ""
        unoRoundCount = 0
        completedUnoGames.removeAll()
        unoSeriesActionBase = 1
        unoSeriesFinalized = false
        unoSeriesAwardByPoints = false
        unoSeriesDialog = nil
        pendingTapIndex = nil
        playerEditIndex = nil
        customAdjustIndex = nil
        showUnoRoundPanel = false
        anchorPlayer = 0
        castAnchorPlayer = 0
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    // MARK: - Appearance / sync

    private var shouldShowChrome: Bool {
        !styleEditorEntry.isEditing
            && (!appearance.immersiveMode || chromeVisible || showMenu || showDisplaySettings || showUnoRoundPanel || playerEditIndex != nil)
    }

    private func revealImmersiveChrome() {
        chromeVisible = true
        immersiveGeneration += 1
        guard appearance.immersiveMode,
              !showMenu,
              !showDisplaySettings,
              !showUnoRoundPanel,
              playerEditIndex == nil,
              !styleEditorEntry.isEditing else { return }
        let generation = immersiveGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard generation == immersiveGeneration,
                  appearance.immersiveMode,
                  !showMenu,
                  !showDisplaySettings,
                  !showUnoRoundPanel,
                  playerEditIndex == nil,
                  !styleEditorEntry.isEditing else { return }
            chromeVisible = false
        }
    }

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: {
                let left = players.first ?? MultiPlayerItem(id: 0, name: "", score: 0)
                let right = players.dropFirst().first ?? MultiPlayerItem(id: 1, name: "", score: 0)
                var finalScoresById: [Int: Int] = [:]
                let unoSeries = gameType == .uno && room == nil
                    ? currentUnoSeries(award: gameFinished && unoSeriesAwardByPoints) : nil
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
                var sportState: [String: ScoreboardDisplayValue] = [:]
                if gameType == .uno {
                    sportState["unoTargetScore"] = .integer(effectiveTargetScore)
                    sportState["unoRoundCount"] = .integer(unoRoundCount)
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
                    isEditing: playerEditIndex != nil,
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

        let allowedRange: ClosedRange<Int> = gameType == .uno
            ? 2...10
            : MultiScoreCapacity.minPlayers...MultiScoreCapacity.maxPlayers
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

        players = names.enumerated().map { MultiPlayerItem(id: $0.offset, name: $0.element, score: 0) }
        #if DEBUG
        if MarketingScreenshotFixture.isRequested("multi") {
            let scores = [12, 8, 15, 3]
            for index in players.indices { players[index].score = scores[index % scores.count] }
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
        guard let resumeId = initialResumeSessionId,
              let record = ManualResumeSessionStore.load(recordID: resumeId),
              record.gameType == gameType else { return }

        recordId = record.id
        gameStartTime = record.startTime
        PlaySessionTracker.shared.bindResumedBoard(recordID: record.id, at: Date())
        actions = record.actions
        gameFinished = false
        finishedAt = nil
        showGameOverDialog = false

        if let data = record.stateSnapshot,
           let resumeState = try? JSONDecoder().decode(MultiScoreResumeState.self, from: data),
           MultiScoreRules.normalizedPlayerCount(resumeState.players.count, gameType: gameType) == resumeState.players.count {
            players = resumeState.players.enumerated().map { index, player in
                let trimmed = player.name.trimmingCharacters(in: .whitespacesAndNewlines)
                return MultiPlayerItem(
                    id: index,
                    name: trimmed.isEmpty ? playerPlaceholder(index) : trimmed,
                    score: MultiScoreRules.scoreRange.clamp(player.score)
                )
            }
            let entries = resumeState.undoEntries ?? resumeState.undoHistory.map { MultiScoreUndoEntry(scores: $0) }
            history = Array(entries.suffix(50))
            actions = resumeState.intentTimeline
            unoRoundCount = max(0, resumeState.unoRoundCount)
            resolvedTargetScore = resumeState.targetScore ?? resolvedTargetScore
            customAdjustEnabled = resumeState.customAdjustEnabled
            useLandscapeLayout = resumeState.useLandscapeLayout
            if gameType == .uno {
                completedUnoGames = resumeState.completedUnoGames ?? []
                unoSeriesActionBase = max(1, resumeState.unoSeriesActionBase ?? 1)
                unoSeriesFinalized = resumeState.unoSeriesFinalized ?? false
                unoSeriesAwardByPoints = resumeState.unoSeriesAwardByPoints ?? false
            }
            return
        }

        if let playersData = record.extraData?["players"]?.value as? [Any] {
            let restored: [MultiPlayerItem] = playersData.enumerated().compactMap { index, raw in
                guard let dict = raw as? [String: Any] else { return nil }
                let name = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let score = (dict["finalScore"] as? Int)
                    ?? (dict["score"] as? Int)
                    ?? 0
                return MultiPlayerItem(
                    id: index,
                    name: (name?.isEmpty == false ? name! : playerPlaceholder(index)),
                    score: MultiScoreRules.scoreRange.clamp(score)
                )
            }
            if !restored.isEmpty {
                players = restored
            }
        }

        if gameType == .uno {
            if let target = record.extraData?["unoTargetScore"]?.value as? Int {
                resolvedTargetScore = target
            }
            if let rounds = record.extraData?["unoRoundCount"]?.value as? Int {
                unoRoundCount = rounds
            }
            if let series = UnoSeriesRecordCodec.decodeExtra(record.extraData?["unoSeries"]) {
                let completed = max(0, min(series.completedCount, series.games.count))
                completedUnoGames = Array(series.games.prefix(completed))
                if series.current.count >= 2 {
                    players = series.current.enumerated().map { index, player in
                        let trimmed = player.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        return MultiPlayerItem(
                            id: index,
                            name: trimmed.isEmpty ? playerPlaceholder(index) : trimmed,
                            score: MultiScoreRules.scoreRange.clamp(player.score)
                        )
                    }
                }
                unoSeriesActionBase = 1
                unoSeriesFinalized = false
                unoSeriesAwardByPoints = false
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
        actions.append("\(timestamp)|\(action)")
    }

    private func persistRecord(finished: Bool) {
        // 结束并丢弃后退出路径不再回写快照；协作房由房间检查点持有权威记录。
        guard !exitingAfterDiscard, room == nil else { return }
        let hasProgress = !history.isEmpty
            || players.contains { $0.score != 0 }
            || !actions.isEmpty
            || finished
            || gameFinished
        guard hasProgress else { return }

        let isFinished = finished || gameFinished
        if isFinished, finishedAt == nil { finishedAt = Date() }
        let end = (isFinished ? finishedAt : nil) ?? Date()
        let isUno = gameType == .uno
        let unoAward = isFinished && unoSeriesFinalized ? unoSeriesAwardByPoints : false
        let unoSeriesState = isUno ? currentUnoSeries(award: unoAward) : nil
        let unoStandings = unoSeriesState.map { UnoSeriesRules.standings($0) } ?? []
        let useSeriesStandings = isUno && isFinished && !unoStandings.isEmpty
        let recordPlayers: [UnoSeriesPlayer] = useSeriesStandings
            ? unoStandings
            : players.map { UnoSeriesPlayer(id: $0.id, name: $0.name, score: $0.score) }
        let playersPayload: [[String: Any]] = recordPlayers.map { player in
            var payload: [String: Any] = [
                "name": player.name,
                "finalScore": player.score,
                "score": player.score,
            ]
            if isUno { payload["playerId"] = player.id }
            return payload
        }
        var extraData: [String: AnyCodable] = [
            "players": AnyCodable(playersPayload),
            "playerCount": AnyCodable(players.count),
        ]
        if gameType == .multiScoreboard {
            extraData["multiScoreCustomAdjustEnabled"] = AnyCodable(customAdjustEnabled)
        }
        if let unoSeriesState {
            extraData["unoTargetScore"] = AnyCodable(effectiveTargetScore)
            extraData["unoRoundCount"] = AnyCodable(unoRoundCount)
            if let encoded = UnoSeriesRecordCodec.encode(unoSeriesState) {
                extraData["unoSeries"] = AnyCodable(encoded)
            }
            let winnerIds = isFinished ? UnoSeriesRules.winnerIds(unoSeriesState) : []
            extraData["winnerPlayerIds"] = AnyCodable(winnerIds)
        }

        var winner: String?
        var winnerIdentity: ScoreboardWinnerIdentity?
        if isFinished {
            if isUno {
                if let unoSeriesState {
                    let ids = UnoSeriesRules.winnerIds(unoSeriesState)
                    if ids.count == 1,
                       let index = recordPlayers.firstIndex(where: { $0.id == ids[0] }) {
                        winnerIdentity = .participant(index: index)
                        winner = winnerIdentity?.legacyToken
                    }
                }
            } else if let index = MultiScoreRules.uniqueLeaderIndex(scores: players.map(\.score)) {
                winner = "\(index)"
            }
        }

        let resumeState = MultiScoreResumeState(
            players: players,
            undoHistory: history.map(\.scores),
            undoEntries: history,
            intentTimeline: actions,
            unoRoundCount: unoRoundCount,
            targetScore: isUno ? effectiveTargetScore : nil,
            customAdjustEnabled: customAdjustEnabled,
            useLandscapeLayout: useLandscapeLayout,
            completedUnoGames: isUno ? completedUnoGames : nil,
            unoSeriesActionBase: isUno ? unoSeriesActionBase : nil,
            unoSeriesFinalized: isUno ? unoSeriesFinalized : nil,
            unoSeriesAwardByPoints: isUno ? unoSeriesAwardByPoints : nil
        )
        let snapshotData: Data
        do {
            snapshotData = try JSONEncoder().encode(resumeState)
        } catch {
            ScoreboardPersistenceFailureReporter.report(
                error,
                context: "Failed to encode \(gameType.rawValue) record \(recordId)"
            )
            return
        }
        let scoreCoreGameType: ScoreCore.GameType = gameType == .uno ? .uno : .multiScoreboard

        let baseRecord = ScoreboardRecord(
            id: recordId,
            gameType: gameType,
            startTime: gameStartTime,
            endTime: isFinished ? end : nil,
            duration: end.timeIntervalSince(gameStartTime),
            team1Name: recordPlayers.first?.name ?? gameType.displayName,
            team2Name: recordPlayers.dropFirst().first?.name ?? "",
            team1FinalScore: recordPlayers.first?.score ?? 0,
            team2FinalScore: recordPlayers.dropFirst().first?.score ?? 0,
            team1SetScore: nil,
            team2SetScore: nil,
            winner: winner,
            winnerIdentity: winnerIdentity,
            actions: actions,
            totalScoreChanges: max(actions.count, history.count),
            extraData: extraData,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(scoreCoreGameType.rawValue)
            ],
            stateSnapshot: snapshotData,
            status: isFinished ? .finished : .draft
        )
        let previous = ManualResumeSessionStore.load(recordID: recordId)?.draftRecord
        let record = PlaySessionRecordPreparer.prepare(
            baseRecord,
            previous: previous,
            now: isFinished ? end : Date()
        )
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: isFinished)
            if isFinished {
                ScoreboardRecordsViewModel.shared.refreshRecords()
            }
        } catch {
            ScoreboardPersistenceFailureReporter.report(
                error,
                context: "Failed to save \(gameType.rawValue) record \(recordId)"
            )
            #if DEBUG
            print("[MultiScoreboardView] Failed to save record: \(error)")
            #endif
        }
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
                persistRecord(finished: gameFinished)
                performScoreboardExit(
                    onNavigationBack: onNavigationBack,
                    dismiss: dismiss
                )
                return
            }
            showTransientToast(ScoreboardMenuConfirmAction.exit.localizedToast)
            return
        }

        let currentTime = Date().timeIntervalSince1970 * 1000
        if currentTime - exitClickTime < 2000 && exitClickTime > 0 {
            exitClickTime = 0
            toastMessage = nil
            cancelPlayerEdit()
            persistRecord(finished: gameFinished)
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
            return
        }

        exitClickTime = currentTime
        toastMessage = NSLocalizedString("press_again_to_exit", comment: "Press again to exit")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if Date().timeIntervalSince1970 * 1000 - exitClickTime >= 2000 {
                toastMessage = nil
                exitClickTime = 0
            }
        }
    }
}

private extension ClosedRange where Bound == Int {
    func clamp(_ value: Int) -> Int {
        Swift.min(upperBound, Swift.max(lowerBound, value))
    }
}

#Preview {
    NavigationStack {
        MultiScoreboardView()
    }
}
