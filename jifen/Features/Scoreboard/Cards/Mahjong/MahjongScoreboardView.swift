import ScoreCore
import SwiftUI

/// 原生 SwiftUI 麻将本机记分板。
struct MahjongScoreboardView: View {
    let initialSetup: MahjongSetupResult
    let startsRestored: Bool
    let onClose: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    @State private var session: MahjongSessionState
    @State private var style: MultiScoreboardStyle
    @State private var draft: MahjongFormDraft
    @State private var showSheet = false
    @State private var showLedger = false
    @State private var fromDraw = false
    @State private var showMenu = false
    @State private var showStylePicker = false
    @State private var showCasting = false
    @State private var showInstructions = false
    @State private var showMatchEndDialog = false
    @State private var showGameOverDialog = false
    @State private var showFinishedRecordDetail = false
    @State private var showSaveFailedAlert = false
    @State private var showRoundLimitAlert = false
    @State private var roundLimitDismissedAtOrdinal = -1
    @State private var seatChangeIndex: Int? = nil
    @State private var hideChrome = false
    @State private var sheetError = ""
    @State private var toastMessage: String? = nil
    @State private var exitGuard = ScoreboardDoubleBackExitGuard()
    @State private var gameStartTime = Date()
    @State private var recordID: String = ScoreboardRecordIdentity.next(prefix: "mahjong")
    @State private var isLandscape = false

    private let reducer = MahjongReducer()

    init(initialSetup: MahjongSetupResult, onClose: @escaping () -> Void) {
        self.initialSetup = initialSetup
        self.startsRestored = false
        self.onClose = onClose
        let initialSession = createMahjongSession(initialSetup)
        _session = State(initialValue: initialSession)
        _style = State(initialValue: MultiScoreboardStyle.fromMahjongColor(initialSetup.tableOptions.color))
        _draft = State(initialValue: createMahjongForm(action: .selfDraw, session: initialSession))
    }

    init(
        restoredRecordID: String,
        restoredStartTime: Date,
        restoredSession: MahjongSessionState,
        onClose: @escaping () -> Void
    ) {
        self.initialSetup = restoredSession.setup
        self.startsRestored = true
        self.onClose = onClose
        _session = State(initialValue: restoredSession)
        _style = State(initialValue: MultiScoreboardStyle.fromMahjongColor(restoredSession.setup.tableOptions.color))
        _draft = State(initialValue: createMahjongForm(action: .selfDraw, session: restoredSession))
        _recordID = State(initialValue: restoredRecordID)
        _gameStartTime = State(initialValue: restoredStartTime)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                MahjongBoardGridView(
                    setup: session.setup,
                    session: session,
                    style: style,
                    hideActions: hideChrome,
                    onQuick: { action, seat in openSettlementForWinner(action: action, seat: seat, generic: false) },
                    onTileTap: { seat in openSettlementForWinner(action: .discardWin, seat: seat, generic: true) },
                    onSeatRename: { seat in seatChangeIndex = seat }
                )

                if !hideChrome {
                    floatingBottomChrome(isCompactPortrait: geo.size.width < 600 && geo.size.height > geo.size.width)
                }

                if showSheet {
                    MahjongActionSheetView(
                        session: session,
                        draft: $draft,
                        showLedger: showLedger,
                        isRoom: false,
                        errorMessage: sheetError,
                        onSwitchAction: { action in openSettlement(action: action) },
                        onDismiss: { closeSettlement(closeAll: true) },
                        onCancel: { closeSettlement(closeAll: false) },
                        onSubmit: submitSettlement
                    )
                    .zIndex(30)
                }

                if showMenu {
                    MenuDialog(
                        isVisible: true,
                        onClose: { showMenu = false },
                        onMenuItemClick: handleMenuAction,
                        items: menuItems,
                        analyticsGameType: .mahjong
                    )
                    .zIndex(40)
                }

                if showGameOverDialog {
                    GameOverDialog(
                        winnerName: finishedWinnerName,
                        gameType: .mahjong,
                        multiNames: session.setup.playerNames,
                        multiScores: session.scores,
                        shareRecordId: recordID,
                        onNewGame: restartSameSetup,
                        onRecords: { showFinishedRecordDetail = true },
                        onShare: {
                            let text = zip(session.setup.playerNames, session.scores)
                                .map { "\($0) \($1)" }
                                .joined(separator: " · ")
                            ScoreboardShareSupport.present(text: text)
                        },
                        onExit: {
                            showGameOverDialog = false
                            exitBoard()
                        }
                    )
                    .zIndex(50)
                }

                if let toastMessage {
                    ToastView(message: toastMessage)
                        .padding(.bottom, Theme.Inset.toastClearance)
                        .allowsHitTesting(false)
                        .zIndex(80)
                }
            }
            .onChange(of: geo.size) { _, size in
                let landscape = size.width > size.height
                if landscape != isLandscape {
                    isLandscape = landscape
                    publishDisplay()
                }
            }
            .onAppear {
                isLandscape = geo.size.width > geo.size.height
            }
        }
        .background(Color.black.ignoresSafeArea())
        .modifier(ScoreboardEntrySurface(orientation: nil))
        .statusBarHidden()
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .cloudSyncSharingEntryOverlay(respectsSafeArea: true)
        .sheet(isPresented: $showStylePicker) {
            MultiScoreboardStylePicker(style: $style, previewLayout: .mahjongFourSeat)
        }
        .onChange(of: style) { _, newStyle in
            let color = newStyle.mahjongColorString
            session.setup.tableOptions.color = color
            MahjongSetupMemory.updateColor(color, for: session.setup.ruleset)
            persistDraft()
            publishDisplay()
        }
        .sheet(isPresented: $showCasting) {
            CastConnectionView()
        }
        .sheet(isPresented: Binding(
            get: { seatChangeIndex != nil },
            set: { if !$0 { seatChangeIndex = nil } }
        )) {
            if let initialSeat = seatChangeIndex {
                MahjongSeatChangeSheet(
                    initialSeat: initialSeat,
                    playerNames: session.setup.playerNames,
                    onConfirm: { seat, newName in
                        seatChangeIndex = nil
                        submitSeatChange(seat: seat, name: newName)
                    }
                )
            }
        }
        .scoreboardRecordDetailCover(isPresented: $showFinishedRecordDetail, recordID: recordID)
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: .free,
            hasProgress: !session.ledger.isEmpty,
            canPause: !session.ledger.isEmpty,
            canDiscard: true,
            onChoice: handleMatchEndChoice
        )
        .alert(
            NSLocalizedString("mahjong_rounds_complete", value: "已达设定圈数", comment: ""),
            isPresented: $showRoundLimitAlert
        ) {
            Button(NSLocalizedString("mahjong_end_match", value: "结束整场", comment: "")) {
                finishMatch()
            }
            Button(NSLocalizedString("mahjong_resume_scoring", value: "继续记分", comment: ""), role: .cancel) {
                session.roundLimitAcknowledged = true
                roundLimitDismissedAtOrdinal = session.roundOrdinal
                persistDraft()
            }
        } message: {
            Text(NSLocalizedString("mahjong_rounds_complete_msg", value: "已达到预设圈数，是否结束本桌并保存记录？", comment: ""))
        }
        .alert(
            NSLocalizedString("mahjong_instructions_title", value: "麻将记分说明", comment: ""),
            isPresented: $showInstructions
        ) {
            Button(NSLocalizedString("got_it", value: "知道了", comment: ""), role: .cancel) {}
        } message: {
            Text(NSLocalizedString(
                "mahjong_instructions_body",
                value: "点击牌桌任意玩家的胡/自/杠按钮或直接点击该席区域即可记分；长按玩家区域可中途换人改名。菜单中可查看流水、流局结算、手动调分、切换桌面样式与投屏。",
                comment: ""
            ))
        }
        .alert(
            NSLocalizedString("mahjong_save_record_failed_title", value: "写入记录失败", comment: ""),
            isPresented: $showSaveFailedAlert
        ) {
            Button(NSLocalizedString("got_it", value: "知道了", comment: ""), role: .cancel) {}
        } message: {
            Text(NSLocalizedString("mahjong_save_record_failed_message", value: "仍可在麻将的本机战绩中查看本桌流水。", comment: ""))
        }
        .onAppear {
            registerDisplayHost()
            publishDisplay()
            // 麻将走独立入口，不经过 ScoreboardLaunchView，需要自行驱动游玩会话时钟：
            // 退后台超过 10 分钟的记录区间由 PlaySessionTracker 供归档扣时使用。
            PlaySessionTracker.shared.beginBoardSession(
                resumedRecordID: startsRestored ? recordID : nil,
                at: Date()
            )
            PlaySessionTracker.shared.bindActiveBoard(
                recordID: recordID,
                isResume: startsRestored
            )
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background, .inactive:
                PlaySessionTracker.shared.pauseBoardClock()
            case .active:
                PlaySessionTracker.shared.resumeBoardClock()
            @unknown default:
                break
            }
        }
        .onDisappear {
            PlaySessionTracker.shared.endBoardSession()
            LocalScoreboardSyncCoordinator.shared.unregisterHost()
            OrientationLock.shared.unlock()
        }
    }

    // MARK: - Bottom Chrome

    private func floatingBottomChrome(isCompactPortrait: Bool) -> some View {
        HStack(spacing: 12) {
            Button(action: handleExitTap) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(isCompactPortrait ? Color.clear : Color.black.opacity(0.32)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mahjong_back_button")

            Spacer()

            Text(String(
                format: NSLocalizedString("mahjong_hand_base_pill_fmt", value: "第 %1$d 手 · 底分 %2$d", comment: ""),
                session.handNumber,
                session.setup.baseScore
            ))
            .font(.footnote.weight(.medium).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.spacing)
            .padding(.vertical, Theme.Inset.small)
            .background(Capsule().fill(Color.black.opacity(0.45)))
            .allowsHitTesting(false)
            .accessibilityIdentifier("mahjong_hand_pill")

            Spacer()

            Button {
                VibrationManager.shared.vibrateMedium()
                showMenu = true
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(isCompactPortrait ? Color.clear : Color.black.opacity(0.32)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("scoreboard_menu_button")
        }
        .padding(.horizontal, Theme.Inset.large)
        .padding(.bottom, isCompactPortrait ? 14 : 18)
    }

    // MARK: - Menu

    private var menuItems: [ScoreboardMenuItem] {
        var items: [ScoreboardMenuItem] = [
            ScoreboardMenuItem(
                title: NSLocalizedString("cast_screen", value: "投屏", comment: ""),
                action: "cast",
                group: .tools,
                icon: "tv"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("undo", value: "撤销", comment: ""),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward",
                enabled: !session.finished && !session.ledger.isEmpty
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("mahjong_ledger", value: "流水", comment: ""),
                action: "ledger",
                group: .match,
                icon: "list.bullet.rectangle"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("mahjong_action_adjust", value: "手动调分", comment: ""),
                action: "adjust",
                group: .match,
                icon: "slider.horizontal.3",
                enabled: !session.finished
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("mahjong_settle_draw", value: "流局结算", comment: ""),
                action: "draw",
                group: .match,
                icon: "arrow.triangle.2.circlepath",
                enabled: !session.finished
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("mahjong_rotate", value: "旋转屏幕", comment: ""),
                action: "rotate",
                group: .tools,
                icon: "rotate.right"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("mahjong_end_match", value: "结束整场", comment: ""),
                action: "finish",
                group: .match,
                icon: "flag.checkered",
                enabled: !session.finished
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("screenshot", value: "截屏分享", comment: ""),
                action: "screenshot",
                group: .tools,
                icon: "camera"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("multi_score_style", value: "样式", comment: ""),
                action: "style",
                group: .tools,
                icon: "paintpalette"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("mahjong_instructions", value: "操作说明", comment: ""),
                action: "instructions",
                group: .tools,
                icon: "info.circle"
            )
        ]
        if session.finished {
            items.removeAll { ["undo", "adjust", "draw", "finish"].contains($0.action) }
        }
        return items
    }

    private func handleMenuAction(_ action: String) {
        showMenu = false
        switch action {
        case "cast":
            showCasting = true
        case "undo":
            performUndo()
        case "ledger":
            showLedger = true
            showSheet = true
        case "adjust":
            openSettlement(action: .adjustment)
        case "draw":
            openSettlement(action: .draw)
        case "rotate":
            OrientationLock.shared.rotate(to: isLandscape ? .portrait : .landscapeRight)
        case "finish":
            showMatchEndDialog = true
        case "screenshot":
            hideChrome = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                ScreenshotSaveCoordinator.shared.prepareForCapture()
                ScreenshotSaveCoordinator.shared.captureCurrentWindowAndSubmit()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    hideChrome = false
                }
            }
        case "style":
            showStylePicker = true
        case "instructions":
            showInstructions = true
        default:
            break
        }
    }

    // MARK: - Actions

    private func openSettlement(action: MahjongActionType) {
        guard !session.finished else { return }
        showLedger = false
        fromDraw = showSheet && (draft.action == .draw || fromDraw)
            && [.notenPenalty, .flowerPigPenalty, .kongRefund].contains(action)
        draft = createMahjongForm(action: action, session: session)
        sheetError = ""
        showSheet = true
    }

    private func openSettlementForWinner(action: MahjongActionType, seat: Int, generic: Bool) {
        guard !session.finished else { return }
        if mahjongCapabilities(session.setup.ruleset).continueAfterWin,
           session.currentHandWinnerIndexes.contains(seat) {
            return
        }
        showLedger = false
        fromDraw = false
        var next = createMahjongFormForWinner(action: action, session: session, winnerIndex: seat)
        next.generic = generic
        draft = next
        sheetError = ""
        showSheet = true
    }

    private func closeSettlement(closeAll: Bool) {
        if fromDraw && !closeAll && !showLedger {
            fromDraw = false
            openSettlement(action: .draw)
            return
        }
        showSheet = false
        showLedger = false
        fromDraw = false
        sheetError = ""
    }

    private func submitSettlement() {
        let intent = mahjongFormIntent(form: draft, session: session)
        let result = reducer.record(session, intent: intent)
        guard result.accepted else {
            sheetError = mahjongReasonText(result.reason)
            return
        }
        session = result.state
        let backToDraw = fromDraw
        fromDraw = false
        sheetError = ""
        if backToDraw {
            draft = createMahjongForm(action: .draw, session: session)
            showSheet = true
        } else {
            showSheet = false
        }
        VibrationManager.shared.vibrateMedium()
        persistDraft()
        publishDisplay()
        if session.roundLimitReached && !session.roundLimitAcknowledged && roundLimitDismissedAtOrdinal < 0 {
            roundLimitDismissedAtOrdinal = session.roundOrdinal
            showRoundLimitAlert = true
        }
    }

    private func performUndo() {
        let result = reducer.undo(session)
        guard result.accepted else {
            showToast(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
            return
        }
        session = result.state
        if !session.roundLimitReached { roundLimitDismissedAtOrdinal = -1 }
        VibrationManager.shared.vibrateLight()
        persistDraft()
        publishDisplay()
        showToast(NSLocalizedString("undone", value: "已撤销", comment: ""))
    }

    private func submitSeatChange(seat: Int, name: String) {
        let intent = MahjongSettlementIntent(actionType: .seatChange, seatIndex: seat, seatName: name)
        let result = reducer.record(session, intent: intent)
        guard result.accepted else {
            showToast(mahjongReasonText(result.reason))
            return
        }
        session = result.state
        VibrationManager.shared.vibrateLight()
        persistDraft()
        publishDisplay()
        showToast(String(
            format: NSLocalizedString("mahjong_seat_changed_toast", value: "已更换为 %@", comment: ""),
            name
        ))
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            finishMatch()
        case .pause:
            persistDraft()
            exitBoard()
        case .discard:
            MahjongArchive.removeDraft(recordID: recordID)
            exitBoard()
        case .saveCompleted:
            break
        }
    }

    private func persistDraft() {
        MahjongArchive.saveDraft(recordID: recordID, session: session, startTime: gameStartTime)
    }

    private func finishMatch() {
        let result = reducer.finish(session)
        guard result.accepted else { return }
        session = result.state
        VibrationManager.shared.vibrateHeavy()
        saveFinishedRecord()
        publishDisplay()
        showSheet = false
        showGameOverDialog = true
    }

    private func restartSameSetup() {
        session = createMahjongSession(session.setup)
        recordID = ScoreboardRecordIdentity.next(prefix: "mahjong")
        gameStartTime = Date()
        roundLimitDismissedAtOrdinal = -1
        showGameOverDialog = false
        showSheet = false
        PlaySessionTracker.shared.bindActiveBoard(recordID: recordID, isResume: false)
        publishDisplay()
    }

    private var finishedWinnerName: String {
        guard let best = session.scores.max() else { return "" }
        let winners = session.scores.indices.filter { session.scores[$0] == best }
        return winners.map { session.setup.playerNames[$0] }.joined(separator: "、")
    }

    private func handleExitTap() {
        if session.finished || session.ledger.isEmpty {
            exitBoard()
            return
        }
        if exitGuard.armOrConfirm() {
            exitBoard()
            return
        }
        showToast(ScoreboardDoubleBackExitGuard.localizedPrompt)
    }

    private func exitBoard() {
        LocalScoreboardSyncCoordinator.shared.unregisterHost()
        OrientationLock.shared.unlock()
        onClose()
    }

    private func showToast(_ text: String) {
        toastMessage = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if toastMessage == text { toastMessage = nil }
        }
    }

    // MARK: - Persistence & Cast Display

    private func saveFinishedRecord() {
        guard !session.ledger.isEmpty else { return }
        do {
            try MahjongArchive.saveNative(recordID: recordID, session: session, startTime: gameStartTime, endTime: Date())
        } catch {
            showSaveFailedAlert = true
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save native mahjong record \(recordID)")
        }
    }

    private func registerDisplayHost() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: { buildDisplaySnapshot() },
            handleIntent: { _ in }
        )
    }

    private func publishDisplay() {
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func buildDisplaySnapshot() -> LocalScoreboardDisplayState {
        let count = session.scores.count
        let handDeltas = (0..<count).map { idx in
            session.ledger.reduce(0) { sum, entry in
                entry.handNumber == session.handNumber && idx < entry.deltas.count ? sum + entry.deltas[idx] : sum
            }
        }
        let lastEvent = session.ledger.last.map { mahjongLedgerDescription($0, names: session.setup.playerNames) } ?? ""
        let selfDraws = session.currentHandWinnerIndexes.filter { mahjongSelfDrawn(session, seatIndex: $0) }
        let frame = MahjongDisplayFrame(
            names: session.setup.playerNames,
            scores: session.scores,
            last: session.lastDeltas,
            deltas: handDeltas,
            won: session.currentHandWinnerIndexes,
            hand: session.handNumber,
            dealer: session.dealerIndex,
            streak: session.dealerStreak,
            rotations: session.roundOrdinal,
            base: session.setup.baseScore,
            cap: mahjongCapTier(session.setup) ?? 0,
            sichuan: session.setup.ruleset == .sichuanBloodBattle,
            ended: session.finished,
            landscape: isLandscape,
            event: lastEvent,
            color: style.mahjongColorString,
            selfDraws: selfDraws
        )
        return frame.snapshot() ?? LocalScoreboardDisplayState(
            gameID: "mahjong",
            title: session.setup.ruleset == .sichuanBloodBattle ? MahjongEntry.sichuan.title : MahjongEntry.normal.title,
            leftName: session.setup.playerNames.first ?? "",
            rightName: session.setup.playerNames.dropFirst().first ?? "",
            leftScore: "\(session.scores.first ?? 0)",
            rightScore: "\(session.scores.dropFirst().first ?? 0)",
            leftDetail: nil, rightDetail: nil, themeID: "default", fontID: "default",
            scoreMultiplier: 1, nameMultiplier: 1, secondaryMultiplier: 1,
            finished: session.finished, revision: UInt64(session.ledger.count)
        )
    }
}

// MARK: - Mid-Game Seat Change Sheet

struct MahjongSeatChangeSheet: View {
    let initialSeat: Int
    let playerNames: [String]
    let onConfirm: (Int, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedSeat: Int
    @State private var nameInput: String

    private var winds: [String] { MahjongSetupMemory.localizedDefaultSeats() }

    init(initialSeat: Int, playerNames: [String], onConfirm: @escaping (Int, String) -> Void) {
        self.initialSeat = initialSeat
        self.playerNames = playerNames
        self.onConfirm = onConfirm
        _selectedSeat = State(initialValue: initialSeat)
        _nameInput = State(initialValue: playerNames.indices.contains(initialSeat) ? playerNames[initialSeat] : "")
    }

    private var canConfirm: Bool {
        let trimmed = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && playerNames.indices.contains(selectedSeat) && playerNames[selectedSeat] != trimmed
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.lg) {
                Text(NSLocalizedString("mahjong_seat_change_desc", value: "分数跟座位不跟人，新玩家将继承该座位的当前分数。", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)

                HStack(spacing: 8) {
                    ForEach(0..<min(4, playerNames.count), id: \.self) { index in
                        let selected = selectedSeat == index
                        Button {
                            selectedSeat = index
                            nameInput = playerNames[index]
                        } label: {
                            VStack(spacing: 4) {
                                Text(winds[index])
                                    .font(.headline)
                                Text(playerNames[index])
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? Theme.textOnPrimary : Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 60)
                            .background(selected ? Theme.primary : Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }

                TextField(
                    NSLocalizedString("mahjong_new_player_name", value: "新玩家姓名", comment: ""),
                    text: $nameInput
                )
                .padding(.horizontal, Theme.Inset.field)
                .frame(height: 46)
                .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 12))

                Spacer()
            }
            .padding(Theme.lg)
            .background(Theme.dialogSurfaceBackground)
            .navigationTitle(NSLocalizedString("mahjong_action_seat_change", value: "换人", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("cancel", comment: "")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("confirm", value: "确认", comment: "")) {
                        onConfirm(selectedSeat, nameInput.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .fontWeight(.semibold)
                    .disabled(!canConfirm)
                }
            }
        }
        .presentationDetents([.height(340)])
    }
}
