import Combine
import RecordCore
import PersistenceCore
import ScoreCore
import SwiftUI

/// 黑八 2V2 双打计分板。横屏、红队/蓝队各两人，规则与记录由流1 规则引擎
/// (`PairMatch` / `PoolDoubles`) 提供，持久化与投屏快照由 `PairDoublesRecordSupport` 落地。
struct PoolDoublesScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scoreboardEntryPresentation) private var entryPresentation
    let initialSetup: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)?
    var onNavigationBack: (() -> Void)?

    private enum Panel: Equatable {
        case none, menu, log, edit, finish, teams, breaker, result, help, cast
    }

    private enum Picker: Equatable {
        case none
        case potBalls, foulBalls
        case assign, foul, black
        case special, dry, spot
        case correct, remaining(Int), handicap
        case decisionWin, decisionLoss
    }

    @State private var match: PairMatch
    @State private var flipped: Bool
    @State private var recordID: String
    @State private var startedAt: Date
    @State private var finishedAt: Date?
    @State private var restoredFromResume: Bool

    @State private var panel: Panel = .none
    @State private var picker: Picker = .none
    @State private var foulDraft: PairShotDetail?
    @State private var foulBalls: [Int] = []
    @State private var decisionCalledPocket: Bool?
    @State private var seconds: Int = 0

    @State private var showFinishedRecordDetail = false
    @State private var showPersistenceError = false
    @State private var toastMessage: String?
    @State private var clockCancellable: AnyCancellable?
    @State private var appearance = ScoreboardAppearanceSnapshot.current(styleID: ScoreboardStyleID(gameType: .eightBall))
    @State private var typographySession = ScoreboardTypographySession(styleID: ScoreboardStyleID(gameType: .eightBall))

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        restore: ManualGameRestore? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack

        let fallbackNames = PairDoublesRulesFactory.fallbackNames()
        var resolvedRules: PairRules = initialSetup?.poolDoublesRules ?? PairRules(names: fallbackNames)

        var resolvedRecordID = ScoreboardRecordIdentity.initial(
            prefix: GameType.eightBall.canonicalScoreboardIdentifier,
            resuming: initialResumeSessionId
        )
        var resolvedStart = Date()
        var restoredMatch: PairMatch?
        var restoredFlipped = false
        var resumed = false

        if case let .doubles(state, match, flipped) = restore ?? ManualGameRestore.load(.eightBall, id: initialResumeSessionId) {
            resumed = true
            resolvedRecordID = state.recordId
            resolvedStart = state.startTime
            restoredMatch = match
            restoredFlipped = flipped
            resolvedRules = match.rules
        }
        let startMatch = restoredMatch ?? PoolDoubles.start(rules: resolvedRules, first: 0)

        _match = State(initialValue: startMatch)
        _flipped = State(initialValue: restoredFlipped)
        _recordID = State(initialValue: resolvedRecordID)
        _startedAt = State(initialValue: resolvedStart)
        _finishedAt = State(initialValue: nil)
        _restoredFromResume = State(initialValue: resumed)
    }

    // MARK: - Derived state

    /// 入口统一先展示首次使用说明，关闭后才放行随机分组/开球人弹窗。
    private var entryOpeningPopupsAllowed: Bool { entryPresentation?.openingPopupsAllowed ?? true }

    private var isEnded: Bool { finishedAt != nil || match.done }
    private var hasPlay: Bool { match.shots.contains { $0.kind != .correct && $0.kind != .remaining && $0.kind != .handicap } }
    private var canFinish: Bool { hasPlay && !isEnded }
    private var shooter: Int { PairDoublesDerive.shooter(match) }
    private var waitSeat: Int { PairDoublesDerive.waitSeat(match) }
    private struct ClearanceCelebration: Equatable {
        let side: Int
        let kind: PairClearance
        let points: Double
    }

    @State private var suitRevealShot: Int?
    @State private var batonSeat = -1
    @State private var batonTask: Task<Void, Never>?
    @State private var clearanceCelebration: ClearanceCelebration?
    @State private var deferSummaryForClearance = false
    @State private var clearanceTask: Task<Void, Never>?

    private func clearCelebration() {
        clearanceTask?.cancel()
        clearanceTask = nil
        clearanceCelebration = nil
        deferSummaryForClearance = false
    }

    private func showClearanceCelebration(side: Int, kind: PairClearance, points: Double, deferSummary: Bool) {
        clearanceTask?.cancel()
        clearanceCelebration = ClearanceCelebration(side: side, kind: kind, points: points)
        deferSummaryForClearance = deferSummary && !reduceMotion
        let durationMs = deferSummary ? 1400 : 1800
        clearanceTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(reduceMotion ? 1100 : durationMs))
            } catch {
                return
            }
            withAnimation(.easeOut(duration: 0.22)) {
                clearanceCelebration = nil
                deferSummaryForClearance = false
            }
        }
    }

    private func updateBaton(_ seat: Int = -1) {
        batonTask?.cancel()
        batonSeat = seat
        guard seat >= 0 else { return }
        batonTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            batonSeat = -1
        }
    }

    private var targetLabel: String {
        pairTextFormat("pair_target", "Race to %1$d", max(1, match.rules.target))
    }

    private var timeLabel: String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    private var statusLabel: String {
        if match.behind { return pairText("pair_h_behind", "Behind the line") }
        if match.free { return pairText("pair_h_free", "Ball in hand") }
        if batonSeat >= 0, let last = match.shots.last(where: { $0.kind != .correct && $0.kind != .remaining && $0.kind != .handicap }) {
            let from = match.rules.names.indices.contains(last.seat) ? match.rules.names[last.seat] : ""
            let to = match.rules.names.indices.contains(batonSeat) ? match.rules.names[batonSeat] : ""
            let verb = last.kind == .spot ? pairText("pair_h_spot", "黑八复位") : pairText("pair_h_pot", "进球")
            return pairPlayerAction(from, verb) + " · " + pairPlayerAction(to, pairText("pair_h_receive", "接杆"))
        }
        return ""
    }


    private var potLabel: String {
        if !match.opening && PoolDoubles.groupCleared(match) {
            return pairText("pair_play_black", "8-ball")
        }
        return pairText("trio_pot_number", "Potted")
    }

    private var missLabel: String { pairText("trio_miss", "Miss") }

    private var foulLabel: String { pairText("trio_foul", "Foul") }

    private var blackLabel: String { pairText("trio_black", "8-ball") }
    private var showBlackAction: Bool { !match.rules.trackBalls }

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            let boardBlocked = panel != .none || picker != .none || isEnded
            PairDoublesBoardView(
                match: match,
                flipped: flipped,
                shooter: panel == .breaker || panel == .teams ? -1 : shooter,
                waitSeat: panel == .teams ? -1 : waitSeat,
                batonSeat: batonSeat,
                statusLabel: statusLabel,
                pendingTeams: panel == .teams,
                revealShot: boardBlocked ? nil : suitRevealShot,
                raceLabel: targetLabel,
                timeLabel: timeLabel,
                potLabel: potLabel,
                missLabel: missLabel,
                foulLabel: foulLabel,
                blackLabel: blackLabel,
                showBlackAction: showBlackAction,
                onBack: handleBack,
                onMenu: {
                    VibrationManager.shared.vibrateMedium()
                    panel = .menu
                },
                onRecords: { panel = .log },
                onPot: pot,
                onMiss: miss,
                onFoul: openFoul,
                onBlack: openBlack,
                onAdjustRemaining: openRemaining
            )
            .onChange(of: boardBlocked) { _, blocked in
                if blocked { suitRevealShot = nil }
            }
            .allowsHitTesting(!boardBlocked)
            .accessibilityHidden(boardBlocked)

            if panel == .menu {
                MenuDialog(
                    isVisible: true,
                    onClose: { if panel == .menu { panel = .none } },
                    onMenuItemClick: handleMenu(action:), items: menuItems()
                )
            }

            if panel == .log {
                dimmedOverlay {
                    PairDoublesLogPanel(
                        rules: match.rules,
                        shots: match.shots,
                        onClose: { panel = .none }
                    )
                }
            }

            if panel == .edit {
                PairDoublesEditNamesPopup(
                    names: match.rules.names,
                    singles: match.rules.singles,
                    onCancel: { panel = .none },
                    onSave: { updated in
                        applyNames(updated)
                        panel = .none
                    }
                )
            }

            if panel == .finish {
                MatchEndDialog(kind: .target, hasProgress: !PairDoublesRecordCalls.emptyDraftCleanupNeeded(match: match),
                               onChoice: handleEndOptions, onClose: { panel = .none })
            }

            if entryOpeningPopupsAllowed, panel == .teams {
                PairDoublesTeamsDrawPopup(
                    names: match.rules.names,
                    onCancel: exitScoreboard,
                    onConfirm: { red, blue in acceptTeams(red: red, blue: blue) }
                )
            }

            if entryOpeningPopupsAllowed, panel == .breaker {
                PairDoublesBreakerPickerPopup(
                    names: match.rules.names,
                    singles: match.rules.singles,
                    onChoose: chooseBreaker,
                    onCancel: exitScoreboard
                )
            }

            if isEnded && !deferSummaryForClearance {
                dimmedOverlay {
                    PairDoublesSummaryPanel(
                        match: match,
                        flipped: flipped,
                        onAgain: startNewMatch,
                        onDetail: { showFinishedRecordDetail = true },
                        onUndo: undoLast,
                        onExit: exitScoreboard
                    )
                }
            }

            if let celebration = clearanceCelebration {
                PairDoublesClearanceBanner(
                    teamName: PairDoublesDerive.displaySideName(match, side: celebration.side),
                    side: celebration.side,
                    kind: celebration.kind,
                    points: PoolDoubles.showsRewardPoints(match.rules) ? celebration.points : nil
                )
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .allowsHitTesting(false)
            }

            if panel == .help {
                dimmedOverlay { helpPanel }
            }

            if panel == .cast {
                BilliardsCastOverlay(
                    title: pairText("display_connection_tab_cast", "Cast"),
                    onClose: { panel = .none }
                )
            }

            pickerOverlay

            if let toastMessage, panel == .none, picker == .none {
                Text(toastMessage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, Theme.padding)
                    .padding(.vertical, Theme.Inset.row)
                    .background(Color.black.opacity(0.82), in: Capsule())
                    .padding(.top, Theme.Inset.small)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .lockOrientation(.landscape)
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .scoreboardRecordDetailCover(isPresented: $showFinishedRecordDetail, recordID: recordID)
        .alert(
            pairText("common_places_save_failed", "Save failed"),
            isPresented: $showPersistenceError
        ) {
            Button(pairText("common_ok", "OK"), role: .cancel) {}
        }
        .onAppear {
            onSetupConsumed?()
            registerScoreboardSync()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            startClock()
            if !restoredFromResume && match.shots.isEmpty && !match.done && panel == .none {
                panel = match.rules.randomTeams ? .teams : .breaker
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                startClock()
            } else {
                stopClock()
            }
        }
        .onChange(of: finishedAt) { _, ended in
            if let ended {
                stopClock()
                seconds = max(0, Int(ended.timeIntervalSince(startedAt)))
            } else if scenePhase == .active {
                startClock()
            }
        }
        .onDisappear {
            stopClock()
            suitRevealShot = nil
            clearCelebration()
            updateBaton()
            LocalScoreboardSyncCoordinator.shared.unregisterHost()
        }
    }

    private var helpPanel: some View {
        VStack(spacing: 10) {
            Text(pairText("rotation_help", "Help"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.white)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(pairText("pair_guide", "Partners alternate after every legal pot. A miss or foul passes play to the other team; the next partner shoots when play returns."))
                    Text(pairText("pair_help", "The break leaves the table open. Choose solids or stripes on the next legal pot. A break foul usually gives the opponent ball in hand behind the head string. Clear your group before potting the 8."))
                    Text(pairText("pair_tips", "The shooter is highlighted in yellow. Tap a score to log a pot or swipe down for a miss. Use the menu to undo or correct the shooter."))
                }
            }
            PairDoublesPopupButton(label: pairText("back", "Back"), id: "pair_help_back") {
                panel = .none
            }
        }
    }

    @ViewBuilder
    private func dimmedOverlay<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        BilliardsDimmedOverlay(opacity: 0.45, content: content)
    }

    // MARK: - Picker overlays

    @ViewBuilder
    private var pickerOverlay: some View {
        switch picker {
        case .none:
            EmptyView()
        case .potBalls:
            PairDoublesTrackPickerPopup(
                match: match,
                flipped: flipped,
                onFoul: { detail, balls in
                    foulDraft = detail
                    foulBalls = balls
                    picker = .foulBalls
                },
                onCancel: closePicker,
                onConfirm: { kind, choice, balls, detail in
                    play(kind, choice: choice, balls: balls, detail: detail)
                }
            )
        case .foulBalls:
            PairDoublesFoulDetailPopup(
                initialDetail: foulDraft, initialBalls: foulBalls,
                match: match,
                flipped: flipped,
                onCancel: closePicker,
                onConfirm: { detail, balls, choice in
                    if case let .kind(kind) = PoolDoubles.detailedKind(match, balls: balls, detail: detail) {
                        play(kind, choice: choice, balls: balls, detail: detail)
                    }
                }
            )
        case .assign:
            PairDoublesOptionPopup(
                title: pairText("pair_assign", "Choose group"),
                note: match.rules.trackBalls ? nil : pairText(
                    "pair_remaining_intro",
                    "This shot counts as one ball. Tap a group to adjust the count after a pot on the break or multiple pots."
                ),
                options: [
                    PairDoublesOption(title: pairText("trio_solid", "Solids"), action: { play(.solid) }),
                    PairDoublesOption(title: pairText("trio_stripe", "Stripes"), action: { play(.stripe) }),
                    PairDoublesOption(title: pairText("pair_safe", "Safety"), action: { play(.safe) })
                ],
                onCancel: closePicker
            )
        case .foul:
            foulOptionsPopup
        case .black:
            blackOptionsPopup
        case .special:
            PairDoublesOptionPopup(
                title: pairText("pair_special", "Re-rack or spot the 8"),
                options: [
                    PairDoublesOption(title: pairText("pair_dry", "Dry break with fewer than four balls to a rail"), action: {
                        if match.warned { propose(loss: true) } else { picker = .dry }
                    }),
                    PairDoublesOption(title: pairText("pair_spot_foul", "8 pocketed on a break foul"), action: { picker = .spot })
                ],
                onCancel: closePicker
            )
        case .dry:
            PairDoublesOptionPopup(
                title: pairText("pair_dry", "Dry break"),
                options: [
                    PairDoublesOption(title: pairText("pair_accept", "Accept table with ball in hand"), action: { play(.accept) }),
                    PairDoublesOption(title: pairText("pair_repeat", "Original breaker retries with a warning"), action: { play(.rerack, choice: match.breaker) }),
                    PairDoublesOption(title: pairTextFormat("pair_retry", "Opponent breaks · %1$@", opponentName()), action: {
                        play(.rerack, choice: opponentSeat())
                    })
                ],
                onCancel: closePicker
            )
        case .spot:
            PairDoublesOptionPopup(
                title: pairText("pair_spot_foul", "8 pocketed on a break foul"),
                options: [
                    PairDoublesOption(title: pairText("pair_behind", "Ball in hand behind the head string"), action: { play(.foul) }),
                    PairDoublesOption(title: pairText("pair_stay", "Play the cue ball from where it lies"), action: { play(.stay) })
                ],
                onCancel: closePicker
            )
        case .correct:
            PairDoublesSeatChoicePopup(
                title: pairText("pair_correct", "Correct shooter"),
                seats: match.rules.singles ? [0, 2] : [0, 1, 2, 3],
                names: match.rules.names,
                selected: shooter,
                excludeSeat: shooter,
                singles: match.rules.singles,
                onPick: { seat in play(.correct, choice: seat) },
                onCancel: closePicker
            )
        case .remaining(let side):
            PairDoublesRemainingPopup(
                side: side,
                current: (match.remaining?.indices.contains(side) == true) ? (match.remaining?[side] ?? 0) : 0,
                onPick: { count in setRemaining(side: side, count: count) },
                onCancel: closePicker
            )
        case .handicap:
            PairDoublesHandicapPickerPopup(
                match: match,
                onConfirm: { balls in play(.handicap, balls: balls) },
                onCancel: closePicker
            )
        case .decisionWin, .decisionLoss:
            PairDoublesDecisionPopup(
                won: picker == .decisionWin,
                nextSeats: decisionWillFinish ? [] : nextSeats(won: decisionWinnerSide),
                names: match.rules.names,
                calledPocket: decisionCalledPocket,
                clearanceHint: picker == .decisionWin ? decisionClearanceHint : nil,
                onConfirm: confirmDecision,
                onCancel: closePicker
            )
        }
    }

    private var foulOptionsPopup: some View {
        PairDoublesOptionPopup(
            title: foulTitle,
            options: foulOptions,
            onCancel: closePicker
        )
    }

    private var blackOptionsPopup: some View {
        PairDoublesOptionPopup(
            title: match.opening
                ? pairText("pair_black_break", "8 on the break")
                : pairText("trio_black", "8-ball"),
            options: blackOptions,
            onCancel: closePicker
        )
    }

    private var foulTitle: String {
        match.opening
            ? pairText("pair_break_fault", "Break foul")
            : pairText("trio_foul", "Foul")
    }

    private var foulOptions: [PairDoublesOption] {
        if match.opening {
            return [
                PairDoublesOption(
                    title: pairText("pair_behind", "Ball in hand behind the head string"),
                    detail: pairText("pair_scratch", "Cue ball pocketed or off the table"),
                    action: { openFoulEditor() }
                ),
                PairDoublesOption(
                    title: pairText("pair_special", "Re-rack or spot the 8"),
                    detail: pairText("pair_break_detail", "Illegal dry break or 8 pocketed on a foul"),
                    action: { picker = .special }
                )
            ]
        }
        return [
            PairDoublesOption(
                title: pairText("pair_free", "Opponent has ball in hand"),
                detail: pairText("pair_normal", "Scratch, wrong ball first or playing out of turn"),
                action: { openFoulEditor() }
            ),
            PairDoublesOption(
                title: pairText("pair_loss", "Loss of rack"),
                detail: pairText("pair_illegal", "Early 8, foul on a potted 8 or 8 off the table"),
                danger: true,
                action: { propose(loss: true) }
            )
        ]
    }

    private var blackOptions: [PairDoublesOption] {
        if match.opening {
            return [
                PairDoublesOption(title: pairText("pair_spot", "Spot the 8 and continue"), action: { play(.spot) }),
                PairDoublesOption(title: pairText("pair_spot_foul", "8 pocketed on a break foul"), action: { picker = .spot })
            ]
        }
        var options: [PairDoublesOption] = []
        if match.rules.callBlack {
            options.append(PairDoublesOption(
                title: pairText("pair_correct_pocket", "Correct pocket"),
                detail: pairText("pair_win", "Group cleared, 8 legally potted"),
                action: { propose(loss: false, calledPocket: true) }
            ))
            options.append(PairDoublesOption(
                title: pairText("pair_wrong_pocket", "Wrong pocket"),
                detail: pairText("pair_wrong_pocket_hint", "8-ball in the wrong pocket"),
                danger: true,
                action: { propose(loss: true, calledPocket: false) }
            ))
        } else {
            options.append(PairDoublesOption(
                title: pairText("pair_win", "Group cleared, 8 legally potted"),
                action: { propose(loss: false, calledPocket: nil) }
            ))
        }
        options.append(PairDoublesOption(
            title: pairText("pair_loss", "Loss of rack"),
            detail: pairText("pair_illegal", "Early 8, foul on a potted 8 or 8 off the table"),
            danger: true,
            action: { propose(loss: true) }
        ))
        options.append(PairDoublesOption(
            title: pairText("pair_black_miss", "Missed 8, pass play"),
            action: { play(.blackMiss) }
        ))
        options.append(PairDoublesOption(
            title: pairText("pair_black_foul", "Foul without potting the 8"),
            action: { picker = .foul }
        ))
        return options
    }

    // MARK: - Menu

    private func menuItems() -> [ScoreboardMenuItem] {
        [
            ScoreboardMenuItem(
                title: pairText("trio_undo", "Undo"),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward",
                keepDialogOpen: true,
                enabled: !match.shots.isEmpty
            ),
            ScoreboardMenuItem(
                title: pairText("rotation_records", "Match records"),
                action: "records",
                group: .match,
                icon: "list.bullet.rectangle"
            ),
            ScoreboardMenuItem(
                title: pairText("finish_game", "End match"),
                action: "finish",
                group: .match,
                icon: "xmark.circle"
            ),
            ScoreboardMenuItem(
                title: pairText("rotation_edit", "Edit names"),
                action: "edit",
                group: .tools,
                icon: "square.and.pencil"
            ),
            ScoreboardMenuItem(
                title: pairText("pair_correct", "Correct shooter"),
                action: "correct",
                group: .tools,
                icon: "pencil"
            ),
            ScoreboardMenuItem(
                title: pairText("pair_swap", "Swap sides"),
                action: "swap",
                group: .tools,
                icon: "arrow.left.arrow.right"
            ),
            ScoreboardMenuItem(
                title: pairText("display_connection_tab_cast", "Cast"),
                action: "cast",
                group: .tools,
                icon: "tv"
            ),
            ScoreboardMenuItem(
                title: pairText("rotation_help", "Help"),
                action: "help",
                group: .tools,
                icon: "info.circle"
            )
        ]
    }

    private func handleMenu(action: String) {
        switch action {
        case "undo":
            undoLast()
        case "records":
            panel = .log
        case "finish":
            panel = .finish
        case "edit":
            panel = .edit
        case "correct":
            picker = .correct
        case "swap":
            flipped.toggle()
            persistRecord(finished: false)
            publishSnapshot()
        case "cast":
            panel = .cast
        case "help":
            panel = .help
        default:
            break
        }
    }

    // MARK: - Shot actions

    private func pot() {
        guard picker == .none, panel == .none else { return }
        if PoolDoubles.frontHandicapPending(match) > 0 {
            picker = .handicap
            return
        }
        if match.rules.trackBalls {
            picker = .potBalls
            return
        }
        if PoolDoubles.groupCleared(match) {
            picker = .black
        } else if match.opening || match.solid >= 0 {
            play(.pot)
        } else {
            picker = .assign
        }
    }

    private func miss() {
        guard picker == .none, panel == .none else { return }
        let onBlack = !match.opening && PoolDoubles.groupCleared(match)
        play(onBlack ? .blackMiss : .miss)
    }

    private func openRemaining(_ side: Int) {
        guard picker == .none, panel == .none, !isEnded,
              let remaining = match.remaining, remaining.indices.contains(side) else { return }
        suitRevealShot = nil
        picker = .remaining(side)
    }

    private func setRemaining(side: Int, count: Int) {
        guard !isEnded else { return }
        picker = .none
        var candidate = match
        let before = candidate.shots.count
        PoolDoubles.setRemaining(&candidate, side: side, count: count)
        guard candidate.shots.count > before else { return }
        match = candidate
        VibrationManager.shared.vibrateLight()
        persistRecord(finished: false)
        publishSnapshot()
    }

    private func openFoul() {
        guard picker == .none, panel == .none else { return }
        foulDraft = nil; foulBalls = []
        picker = match.rules.trackBalls ? .foulBalls : .foul
    }

    private func openBlack() {
        guard picker == .none, panel == .none else { return }
        picker = .black
    }

    private func openFoulEditor() {
        if match.rules.trackBalls {
            picker = .foulBalls
        } else {
            play(.foul)
        }
    }

    private func propose(loss: Bool, calledPocket: Bool? = nil) {
        decisionCalledPocket = calledPocket
        picker = loss ? .decisionLoss : .decisionWin
    }

    private var decisionWinnerSide: Int {
        picker == .decisionLoss ? 1 - match.side : match.side
    }

    private var decisionClearanceHint: String? {
        guard let clearance = PoolDoubles.winClearance(match) else { return nil }
        return PairDoublesDerive.clearanceWinHint(match: match, clearance: clearance)
    }

    private var decisionWillFinish: Bool {
        let winner = decisionWinnerSide
        let current = match.score.indices.contains(winner) ? match.score[winner] : 0
        return current + 1 >= match.rules.target
    }

    private func nextSeats(won: Int) -> [Int] {
        guard !match.rules.singles else { return [] }
        let side = PoolDoubles.nextBreakSide(match, won: won)
        return [side * 2, side * 2 + 1]
    }

    private func confirmDecision(choice: Int, calledPocket: Bool?) {
        let won = picker == .decisionWin
        let resolvedChoice: Int
        if choice >= 0 {
            resolvedChoice = choice
        } else {
            let winner = won ? match.side : 1 - match.side
            resolvedChoice = PoolDoubles.nextBreakSide(match, won: winner) * 2
        }
        let detail: PairShotDetail? = calledPocket == nil ? nil : PairShotDetail(
            white: .onTable,
            black: .pocketed,
            off: [],
            foul: false,
            reasons: [],
            calledPocket: calledPocket
        )
        play(won ? .win : .loss, choice: resolvedChoice, detail: detail)
    }

    private func opponentSeat() -> Int {
        let opponentSide = 1 - match.side
        return opponentSide * 2
    }

    private func opponentName() -> String {
        let seat = opponentSeat()
        return match.rules.names.indices.contains(seat) ? match.rules.names[seat] : ""
    }

    private func play(_ kind: PairKind, choice: Int = -1, balls: [Int] = [], detail: PairShotDetail? = nil) {
        guard !isEnded else { return }
        clearCelebration()
        var candidate = match
        let before = candidate.shots.count
        PoolDoubles.play(&candidate, kind: kind, choice: choice, balls: balls, detail: detail)
        guard candidate.shots.count > before else { return }
        suitRevealShot = match.solid < 0 && candidate.solid >= 0 && !candidate.done ? candidate.shots.count : nil
        match = candidate
        updateBaton(kind == .correct ? -1 : PairDoublesDerive.batonSeat(candidate))
        panel = .none
        picker = (!candidate.done && PoolDoubles.frontHandicapPending(candidate) > 0) ? .handicap : .none
        decisionCalledPocket = nil

        if !candidate.done, !candidate.lastBackHandicapBalls.isEmpty {
            let beneficiary = PoolDoubles.beneficiarySide(candidate.rules)
            if beneficiary >= 0 {
                let sideName = PairDoublesDerive.displaySideName(candidate, side: beneficiary)
                let ballList = candidate.lastBackHandicapBalls.map(String.init).joined(separator: ", ")
                toast(pairTextFormat(
                    "race_handicap_back_notice",
                    "%1$@'s last %2$d ball(s) (%3$@) are waived. Remove them and play the 8-ball.",
                    sideName, candidate.lastBackHandicapBalls.count, ballList
                ))
            }
        }

        let latestShot = candidate.shots.last
        let winClearance = kind == .win ? latestShot?.clearance : nil
        let winPoints = winClearance.map { latestShot?.points ?? PoolDoubles.clearancePoints(candidate.rules, clearance: $0) } ?? 1

        if candidate.done {
            VibrationManager.shared.vibrateHeavy()
            finish()
            if let winClearance, let latestShot {
                showClearanceCelebration(side: latestShot.seat >> 1, kind: winClearance, points: winPoints, deferSummary: true)
            }
        } else {
            if let winClearance, let latestShot {
                showClearanceCelebration(side: latestShot.seat >> 1, kind: winClearance, points: winPoints, deferSummary: false)
            }
            VibrationManager.shared.vibrateLight()
            persistRecord(finished: false)
            publishSnapshot()
        }
    }

    // MARK: - Flow control

    private func acceptTeams(red: [Int], blue: [Int]) {
        guard red.count == 2, blue.count == 2 else { return }
        let names = match.rules.names
        let ordered = [names[red[0]], names[red[1]], names[blue[0]], names[blue[1]]]
        let rules = PairDoublesRulesFactory.rules(named: ordered, from: match.rules)
        match = PoolDoubles.start(rules: rules, first: 0)
        panel = .breaker
        persistRecord(finished: false)
        publishSnapshot()
    }

    private func chooseBreaker(_ seat: Int) {
        let rules = match.rules
        match = PoolDoubles.start(rules: rules, first: seat)
        panel = .none
        VibrationManager.shared.vibrateMedium()
        persistRecord(finished: false)
        publishSnapshot()
    }

    private func applyNames(_ updated: [String]) {
        let cleaned = PairDoublesRulesFactory.resolveNames(updated)
        var next = match
        next.rules = PairDoublesRulesFactory.rules(named: cleaned, from: match.rules)
        match = next
        persistRecord(finished: false)
        publishSnapshot()
    }

    private func handleBack() {
        if panel != .none || picker != .none {
            panel = .none
            picker = .none
            return
        }
        exitScoreboard()
    }

    private func closePicker() {
        picker = .none
        decisionCalledPocket = nil
    }

    private func startNewMatch() {
        suitRevealShot = nil
        clearCelebration()
        updateBaton()
        VibrationManager.shared.vibrateMedium()
        let now = Date()
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.eightBall.canonicalScoreboardIdentifier)
        startedAt = now
        finishedAt = nil
        let rules = match.rules
        match = PoolDoubles.start(rules: rules, first: 0)
        flipped = false
        panel = rules.randomTeams ? .teams : .breaker
        seconds = 0
        persistRecord(finished: false)
        publishSnapshot()
    }

    // MARK: - Undo / finish / exit

    private func undoLast() {
        suitRevealShot = nil
        clearCelebration()
        guard !match.shots.isEmpty else { return }
        if isEnded {
            reopenResult()
            return
        }
        VibrationManager.shared.vibrateLight()
        let current = match
        updateBaton()
        match = PoolDoubles.replay(
            rules: current.rules,
            first: current.first,
            shots: Array(current.shots.dropLast())
        )
        persistRecord(finished: false)
        publishSnapshot()
    }

    @MainActor
    private func reopenResult() {
        guard let end = finishedAt else { return }
        guard let restored = PairDoublesRecordCalls.reopenFinished(
            recordID: recordID, startedAt: startedAt, endedAt: end
        ) else {
            toast(pairText("save_failed", "Save failed"))
            return
        }
        match = restored
        finishedAt = nil
        panel = .none
        publishSnapshot()
    }

    @State private var leavingSession = false

    private func handleEndOptions(_ choice: MatchEndChoice) {
        guard !leavingSession else { return }
        if choice == .save {
            finish()
            return
        }
        guard choice == .pause || choice == .discard,
              let id = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        if choice == .pause {
            guard saveRecord(finished: false) else { return }
        }
        leavingSession = true
        Task { @MainActor in
            do {
                if choice == .pause {
                    try await MatchEndSession.pause(sessionID: id)
                } else {
                    try await MatchEndSession.discard(sessionID: id)
                }
                ScoreboardRecordsViewModel.shared.refreshRecords()
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            } catch {
                leavingSession = false
                ScoreboardPersistenceFailureReporter.report(error, context: "Ending scoreboard session")
            }
        }
    }

    private func finish() {
        suitRevealShot = nil
        clearCelebration()
        updateBaton()
        let now = Date()
        finishedAt = now
        panel = .none
        picker = .none
        VibrationManager.shared.vibrateHeavy()
        saveRecord(finished: true)
        publishSnapshot()
    }

    private func exitScoreboard() {
        persistRecord(finished: isEnded)
        if !isEnded,
           PairDoublesRecordCalls.emptyDraftCleanupNeeded(match: match),
           let sessionID = ManualResumeSessionStore.sessionID(for: recordID) {
            Task { try? await ResumeSessionRepository().remove(sessionId: sessionID) }
        }
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    // MARK: - Persistence

    private func persistRecord(finished: Bool) {
        saveRecord(finished: finished)
    }

    @discardableResult
    private func saveRecord(finished: Bool) -> Bool {
        guard !leavingSession else { return false }
        let isFinished = finished || finishedAt != nil
        guard !PairDoublesRecordCalls.emptyDraftCleanupNeeded(match: match) || isFinished else { return false }
        let record = PairDoublesRecordCalls.makeRecord(
            match: match,
            flipped: flipped,
            recordID: recordID,
            startedAt: startedAt,
            endedAt: finishedAt,
            note: nil
        )
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: isFinished)
            if isFinished {
                ScoreboardRecordsViewModel.shared.refreshRecords()
            }
            return true
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save doubles record \(recordID)")
            showPersistenceError = true
            return false
        }
    }

    // MARK: - Sync / cast

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(snapshot: syncSnapshot) { intent in
            guard LocalScoreboardMutationPolicy.allowsMutation(
                isEditing: false,
                finished: finishedAt != nil,
                scoringLocked: false
            ) else { return }
            switch intent {
            case .undo:
                undoLast()
            case .requestSnapshot:
                break
            default:
                break
            }
        }
    }

    private func publishSnapshot() {
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func syncSnapshot() -> LocalScoreboardDisplayState {
        let startMs: Int64 = panel == .teams || panel == .breaker ? 0 : Int64(startedAt.timeIntervalSince1970 * 1_000)
        let endMs = finishedAt.map { Int64($0.timeIntervalSince1970 * 1_000) }
        let preference = typographySession.effectivePreference
        return PairDoublesRecordCalls.syncSnapshot(
            match: match,
            flipped: flipped,
            startMs: startMs,
            endMs: endMs,
            finished: finishedAt != nil,
            themeID: appearance.theme.rawValue,
            fontID: preference.font.rawValue,
            scoreMultiplier: preference.scoreMultiplier,
            nameMultiplier: preference.nameMultiplier,
            secondaryMultiplier: preference.secondaryMultiplier,
            revision: UInt64(match.shots.count)
        )
    }

    // MARK: - Clock

    private func startClock() {
        stopClock()
        let origin = startedAt
        let anchor = finishedAt ?? Date()
        seconds = max(0, Int(anchor.timeIntervalSince(origin)))
        guard finishedAt == nil, scenePhase == .active else { return }
        clockCancellable = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { _ in
                seconds = max(0, Int(Date().timeIntervalSince(origin)))
            }
    }

    private func stopClock() {
        clockCancellable?.cancel()
        clockCancellable = nil
    }

    private func toast(_ message: String) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toastMessage == message { toastMessage = nil }
        }
    }
}
