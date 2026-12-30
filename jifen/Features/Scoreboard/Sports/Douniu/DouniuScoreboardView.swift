import SwiftUI
import PersistenceCore

/// 斗牛计分页：1V1 与 3/4 人车轮战，共享目标分、分制、撤销、暂停恢复、记录与投屏。
struct DouniuScoreboardView: View {
    private enum Panel: Equatable {
        case none
        case menu
        case log
        case cast
        case rules
        case finish
        case restart
        case editNames
    }

    let initialSetup: SportsSetupResult?
    let initialResumeSessionId: String?
    let onSetupConsumed: (() -> Void)?
    let onNavigationBack: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @AppStorage("douniu.preferLandscape") private var preferLandscape = false
    @State private var state: DouniuState
    @State private var recordID: String
    @State private var showMatchTime: Bool
    @State private var startedAt: Date
    @State private var finishedAt: Date?
    @State private var panel: Panel = .none
    @State private var hintText = ""
    @State private var hintTask: Task<Void, Never>?
    @State private var showFinishedRecordDetail = false
    @State private var showPersistenceError = false
    @State private var appearance = ScoreboardAppearanceSnapshot.current(styleID: ScoreboardStyleID(gameType: .douniu))
    @State private var typographySession = ScoreboardTypographySession(styleID: ScoreboardStyleID(gameType: .douniu))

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

        let now = Date()
        let nowMs = Int64(now.timeIntervalSince1970 * 1_000)
        var resolvedRecordID = ScoreboardRecordIdentity.initial(
            prefix: GameType.douniu.canonicalScoreboardIdentifier,
            resuming: initialResumeSessionId
        )
        var resolvedState: DouniuState?
        var resolvedStart = now
        var resolvedShowTime = initialSetup?.showMatchTime ?? false

        if case let .douniu(resume, restored) = restore ?? ManualGameRestore.load(.douniu, id: initialResumeSessionId) {
            resolvedRecordID = resume.recordId
            resolvedStart = resume.startTime
            resolvedShowTime = (resume.extraData?["showMatchTime"]?.value as? Bool) ?? false
            resolvedState = restored
        }

        if resolvedState == nil {
            let config = DouniuSession.config(from: initialSetup)
            let names = DouniuSession.names(from: initialSetup, config: config)
            resolvedState = DouniuRules.createState(
                config: config,
                names: names,
                now: nowMs,
                id: resolvedRecordID
            )
        }
        let initialState = resolvedState ?? DouniuRules.createState(config: DouniuConfig(), names: [], now: nowMs, id: resolvedRecordID)
        _state = State(initialValue: initialState)
        _recordID = State(initialValue: resolvedRecordID)
        _showMatchTime = State(initialValue: resolvedShowTime)
        _startedAt = State(initialValue: resolvedStart)
        _finishedAt = State(initialValue: initialState.finished
            ? Date(timeIntervalSince1970: TimeInterval(max(initialState.endedAt, initialState.lastActionAt)) / 1_000)
            : nil)
    }

    @State private var hasSavedOpening = false

    // MARK: - Derived state

    private var names: [String] { state.players.map(\.name) }
    private var hasProgress: Bool { DouniuRules.hasProgress(state) }
    private var canFinish: Bool { hasProgress && !state.finished }
    private var canUndo: Bool { DouniuRules.canUndo(state) }

    private func name(for playerId: Int) -> String {
        if let player = state.players.first(where: { $0.id == playerId }), !player.name.isEmpty {
            return player.name
        }
        return "#\(playerId)"
    }

    private func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            let boardBlocked = panel != .none || state.finished
            DouniuBoardView(
                state: state,
                showMatchTime: showMatchTime,
                canUndo: canUndo,
                hintText: hintText,
                onScore: { playerId, valueIndex in
                    applyScore(playerId: playerId, valueIndex: valueIndex)
                },
                onMiss: { playerId in
                    applyMiss(playerId: playerId)
                },
                onUndo: { undoLast() },
                onRecords: { panel = .log },
                onBack: { handleBack() },
                onMenu: { panel = .menu }
            )
            .accessibilityHidden(boardBlocked)
            .allowsHitTesting(!boardBlocked)

            overlays

        }
        .preferredColorScheme(.dark)
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .scoreboardRecordDetailCover(isPresented: $showFinishedRecordDetail, recordID: recordID)
        .alert(
            NSLocalizedString("common_places_save_failed", value: "保存失败", comment: ""),
            isPresented: $showPersistenceError
        ) {
            Button(NSLocalizedString("common_ok", value: "好", comment: ""), role: .cancel) {}
        }
        .onAppear {
            if !hasSavedOpening {
                hasSavedOpening = initialResumeSessionId != nil || persistRecord(finished: false)
            }
            onSetupConsumed?()
            registerScoreboardSync()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onDisappear {
            hintTask?.cancel()
            hintText = ""
            LocalScoreboardSyncCoordinator.shared.unregisterHost()
        }
        .lockOrientation(preferLandscape ? .landscape : .portrait, overridesIPadPreference: true)
    }

    @ViewBuilder
    private var overlays: some View {
        if panel == .menu && !state.finished {
            MenuDialog(
                isVisible: true,
                onClose: {
                    if panel == .menu { panel = .none }
                },
                onMenuItemClick: { action in
                    handleMenu(action)
                },
                items: menuItems()
            )
        } else if panel == .cast {
            castOverlay
        } else if panel == .log {
            dimmedOverlay {
                DouniuLogPanel(state: state) { panel = .none }
            }
        } else if panel == .rules {
            dimmedOverlay {
                DouniuRulesPopup(config: state.config) { panel = .none }
            }
        } else if panel == .editNames {
            DouniuEditNamesPopup(
                names: names,
                onCancel: { panel = .none },
                onSave: { updated in
                    applyNames(updated)
                    panel = .none
                }
            )
        } else if panel == .finish {
                MatchEndDialog(kind: .target, hasProgress: hasProgress,
                               onChoice: handleEndOptions, onClose: { panel = .none })
        } else if panel == .restart {
            DouniuConfirmPopup(
                title: NSLocalizedString("douniu_menu_restart", value: "重新开始", comment: "Douniu restart"),
                message: NSLocalizedString("douniu_restart_confirm", value: "本场按提前结束保存，并开始新一场。", comment: "Douniu restart confirm"),
                confirmLabel: NSLocalizedString("douniu_menu_restart", value: "重新开始", comment: "Douniu restart"),
                confirmID: "douniu_restart_confirm",
                onCancel: { panel = .none },
                onConfirm: {
                    panel = .none
                    restartMatch()
                }
            )
        } else if state.finished {
            dimmedOverlay {
                DouniuResultPanel(
                    state: state,
                    canUndo: canUndo,
                    onClose: { exitScoreboard() },
                    onDetail: { showFinishedRecordDetail = true },
                    onAgain: { startNewMatch() },
                    onUndo: { undoLast() }
                )
            }
        }
    }

    private func dimmedOverlay<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea()
            content()
        }
    }

    @ViewBuilder
    private var castOverlay: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(NSLocalizedString("display_connection_tab_cast", value: "投屏", comment: ""))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.white)
                    Spacer()
                    Button {
                        panel = .none
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("douniu_cast_close")
                }
                .padding(.horizontal, Theme.padding)
                CastConnectionView()
            }
        }
    }

    // MARK: - Actions

    private func applyScore(playerId: Int, valueIndex: Int) {
        guard panel == .none, !state.finished,
              let next = DouniuRules.score(
                state: state,
                actorId: playerId,
                valueIndex: valueIndex,
                now: nowMs()
              ),
              next != state else { return }
        let wasWheel = state.config.mode == .wheel
        state = next
        if next.finished {
            finishedAt = Date(timeIntervalSince1970: TimeInterval(max(next.endedAt, next.lastActionAt)) / 1_000)
            VibrationManager.shared.vibrateHeavy()
        } else {
            VibrationManager.shared.vibrateLight()
        }
        publishSnapshot()
        persistRecord(finished: next.finished)
        let actor = name(for: playerId)
        let points = next.events.last?.points ?? 0
        if next.finished {
            showHint(String(
                format: NSLocalizedString("douniu_hint_finish", value: "%@ 获胜", comment: "Douniu winner hint"),
                actor
            ))
        } else if wasWheel {
            showHint(String(
                format: NSLocalizedString("douniu_hint_stay", value: "%@ +%d · 留场", comment: "Douniu stay hint"),
                actor,
                points
            ))
        } else {
            showHint("\(actor) +\(points)")
        }
    }

    private func applyMiss(playerId: Int) {
        guard panel == .none, state.config.mode == .wheel, !state.finished,
              let next = DouniuRules.miss(state: state, actorId: playerId, now: nowMs()),
              next != state else { return }
        let actor = name(for: playerId)
        state = next
        finishedAt = nil
        VibrationManager.shared.vibrateLight()
        publishSnapshot()
        persistRecord(finished: false)
        showHint(String(
            format: NSLocalizedString("douniu_hint_turn", value: "%1$@ 未进 · %2$@ 进攻 · %3$@ 防守", comment: "Douniu turn hint"),
            actor,
            name(for: next.attackerId),
            name(for: next.defenderId)
        ))
    }

    private func undoLast() {
        guard let next = DouniuRules.undo(state: state) else { return }
        let draft = DouniuSession.makeRecord(state: next, showMatchTime: showMatchTime)
        do {
            if state.finished, let finished = ScoreboardRecordManager.shared.loadRecord(id: recordID) {
                try ScoreboardLifecyclePersistence.reopen(draft, replacing: finished)
            } else {
                try ScoreboardLifecyclePersistence.save(draft, finished: false)
            }
        } catch {
            reportPersistenceFailure(error)
            return
        }
        panel = .none
        state = next
        finishedAt = nil
        VibrationManager.shared.vibrateLight()
        publishSnapshot()
        showHint(NSLocalizedString("douniu_undo_hint", value: "已撤销", comment: "Douniu undo hint"))
    }

    @State private var leavingSession = false

    private func handleEndOptions(_ choice: MatchEndChoice) {
        guard !leavingSession else { return }
        if choice == .save {
            finishEarly()
            return
        }
        guard choice == .pause || choice == .discard,
              let id = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        if choice == .pause {
            guard persistRecord(finished: false) else { return }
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

    private func finishEarly() {
        guard let next = DouniuRules.finishEarly(state: state, now: nowMs()) else { return }
        panel = .none
        state = next
        finishedAt = Date(timeIntervalSince1970: TimeInterval(max(next.endedAt, next.lastActionAt)) / 1_000)
        VibrationManager.shared.vibrateHeavy()
        publishSnapshot()
        persistRecord(finished: true)
    }

    private func restartMatch() {
        panel = .none
        if hasProgress && !state.finished, let archived = DouniuRules.finishEarly(state: state, now: nowMs()) {
            let end = Date(timeIntervalSince1970: TimeInterval(max(archived.endedAt, archived.lastActionAt)) / 1_000)
            let record = DouniuSession.makeRecord(state: archived, showMatchTime: showMatchTime, endDate: end)
            do {
                try ScoreboardLifecyclePersistence.save(record, finished: true)
                ScoreboardRecordsViewModel.shared.refreshRecords()
            } catch {
                reportPersistenceFailure(error)
                return
            }
        }
        startNewMatch()
    }

    private func startNewMatch() {
        VibrationManager.shared.vibrateMedium()
        let now = Date()
        let newID = ScoreboardRecordIdentity.next(prefix: GameType.douniu.canonicalScoreboardIdentifier)
        let next = DouniuRules.createState(
            config: state.config,
            names: state.players.map(\.name),
            now: Int64(now.timeIntervalSince1970 * 1_000),
            id: newID
        )
        do {
            try ScoreboardLifecyclePersistence.save(
                DouniuSession.makeRecord(state: next, showMatchTime: showMatchTime), finished: false)
        } catch {
            reportPersistenceFailure(error)
            return
        }
        recordID = newID
        startedAt = now
        finishedAt = nil
        panel = .none
        hintText = ""
        state = next
        publishSnapshot()
    }

    private func applyNames(_ updated: [String]) {
        let sanitized = updated.enumerated().map { index, raw -> String in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return DouniuSession.defaultName(forSeatIndex: index)
        }
        state = DouniuRules.renamePlayers(state: state, names: sanitized)
        publishSnapshot()
        persistRecord(finished: state.finished)
    }

    private func handleBack() {
        if panel != .none {
            panel = .none
            return
        }
        exitScoreboard()
    }

    private func exitScoreboard() {
        let isFinished = state.finished
        if isFinished || hasProgress { guard persistRecord(finished: isFinished) else { return } }
        if !isFinished, !hasProgress,
           let sessionID = ManualResumeSessionStore.sessionID(for: recordID) {
            Task { try? await MatchEndSession.discard(sessionID: sessionID) }
        }
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    // MARK: - Hint / toast

    private func showHint(_ message: String) {
        hintTask?.cancel()
        hintText = message
        hintTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            if hintText == message { hintText = "" }
        }
    }

    // MARK: - Menu

    private func menuItems() -> [ScoreboardMenuItem] {
        var items: [ScoreboardMenuItem] = [
            ScoreboardMenuItem(
                title: NSLocalizedString("undo", value: "撤销", comment: ""),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward",
                enabled: canUndo
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("scoreboard_rotate_orientation", value: "旋转方向", comment: ""),
                action: "layout",
                group: .match,
                icon: "rotate.left"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("douniu_records_panel_title", value: "本场记录", comment: "Douniu match log"),
                action: "records",
                group: .match,
                icon: "list.bullet.rectangle"
            )
        ]
        if hasProgress {
            items.append(ScoreboardMenuItem(
                title: NSLocalizedString("douniu_menu_restart", value: "重新开始", comment: "Douniu restart"),
                action: "restart",
                group: .match,
                icon: "arrow.clockwise"
            ))
        }
        items.append(ScoreboardMenuItem(
            title: NSLocalizedString(canFinish ? "finish_game" : "exit_game", value: canFinish ? "结束比赛" : "退出比赛", comment: ""),
            action: "finish",
            group: .match,
            icon: canFinish ? "checkmark.circle" : "xmark.circle"
        ))
        items.append(ScoreboardMenuItem(
            title: NSLocalizedString("douniu_rules_title", value: "规则说明", comment: "Douniu rules"),
            action: "rules",
            group: .tools,
            icon: "book"
        ))
        items.append(ScoreboardMenuItem(
            title: NSLocalizedString("douniu_edit_names", value: "修改名称", comment: "Douniu edit names"),
            action: "edit",
            group: .tools,
            icon: "pencil"
        ))
        items.append(ScoreboardMenuItem(
            title: NSLocalizedString("display_connection_tab_cast", value: "投屏", comment: ""),
            action: "cast",
            group: .tools,
            icon: "airplayvideo"
        ))
        return items
    }

    private func handleMenu(_ action: String) {
        if action != "undo" { VibrationManager.shared.vibrateMedium() }
        panel = .none
        switch action {
        case "undo":
            undoLast()
        case "layout":
            preferLandscape.toggle()
        case "records":
            panel = .log
        case "restart":
            if hasProgress { panel = .restart } else { startNewMatch() }
        case "finish":
            if canFinish { panel = .finish } else { exitScoreboard() }
        case "rules":
            panel = .rules
        case "edit":
            panel = .editNames
        case "cast":
            panel = .cast
        default:
            break
        }
    }

    // MARK: - Persistence

    private func reportPersistenceFailure(_ error: Error) {
        ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save douniu record \(recordID)")
        showPersistenceError = true
    }

    @discardableResult
    private func persistRecord(finished: Bool) -> Bool {
        guard !leavingSession else { return false }
        let isFinished = finished || state.finished
        let record = DouniuSession.makeRecord(state: state, showMatchTime: showMatchTime, endDate: finishedAt)
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: isFinished)
            if isFinished {
                ScoreboardRecordsViewModel.shared.refreshRecords()
            }
            return true
        } catch {
            reportPersistenceFailure(error)
            return false
        }
    }

    // MARK: - Cast / external display

    private func publishSnapshot() {
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(snapshot: syncSnapshot) { intent in
            guard LocalScoreboardMutationPolicy.allowsMutation(
                isEditing: false,
                finished: state.finished,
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

    private func syncSnapshot() -> LocalScoreboardDisplayState {
        let preference = typographySession.effectivePreference
        let finish = state.finished
        let displayPlayers = DouniuDisplayProjection.displayPlayers(from: state)
        let first = displayPlayers.first
        let second = displayPlayers.dropFirst().first
        let leftDetail: String? = state.config.mode == .wheel
            ? String(
                format: NSLocalizedString("sync_players_format", value: "共 %d 人", comment: ""),
                state.players.count
            )
            : nil
        var compact = LocalScoreboardDisplayState(
            gameID: GameType.douniu.canonicalScoreboardIdentifier,
            title: DouniuDisplayProjection.title(for: state),
            leftName: first?.name ?? "",
            rightName: second?.name ?? "",
            leftScore: "\(first?.score ?? 0)",
            rightScore: "\(second?.score ?? 0)",
            leftDetail: leftDetail,
            rightDetail: nil,
            themeID: appearance.theme.rawValue,
            fontID: preference.font.rawValue,
            scoreMultiplier: preference.scoreMultiplier,
            nameMultiplier: preference.nameMultiplier,
            secondaryMultiplier: preference.secondaryMultiplier,
            finished: finish,
            revision: UInt64(state.events.count)
        )
        var value = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .multiGrid,
            orientation: state.config.mode == .wheel ? .landscape : .portrait,
            players: displayPlayers,
            sportState: DouniuDisplayProjection.sportFields(from: state, showMatchTime: showMatchTime)
        )
        value.teams = displayPlayers.map {
            ScoreboardDisplayTeam(id: $0.id, name: $0.name, score: $0.score ?? 0, order: $0.order)
        }
        let multipliers = value.appearance.fontSizeMultipliers
        value.appearance = .init(snapshot: appearance, fontCode: preference.font.rawValue)
        value.appearance.fontSizeMultipliers = multipliers
        if finish {
            let winnerID = state.winnerId > 0 ? "player_\(state.winnerId)" : "draw"
            value.result = ScoreboardDisplayResult(
                ended: true,
                winnerID: winnerID,
                finalScores: Dictionary(uniqueKeysWithValues: displayPlayers.map {
                    ($0.id, ScoreboardDisplayFinalScore(score: $0.score ?? 0))
                })
            )
        }
        compact.externalState = value
        return compact
    }
}

// MARK: - In-session log panel

private struct DouniuLogPanel: View {
    let state: DouniuState
    let onClose: () -> Void

    private var model: DouniuRecordModel {
        DouniuRecordModel(
            state: state,
            config: state.config,
            names: state.players.map(\.name),
            scores: state.players.map(\.score),
            finished: state.finished,
            winnerId: state.winnerId,
            endReason: state.endReason,
            events: state.events,
            players: DouniuRules.playerViews(state).sorted { $0.id < $1.id },
            showMatchTime: false,
            degraded: false
        )
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(NSLocalizedString("douniu_records_panel_title", value: "本场记录", comment: "Douniu match log"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("douniu_log_close")
            }
            ScrollView {
                DouniuRecordDetailSection(model: model, recap: false)
            }
            .frame(maxHeight: 560)
        }
        .douniuPanel(maxWidth: 620, inset: Theme.padding)
        .accessibilityIdentifier("douniu_log_panel")
    }
}

// MARK: - Result panel

private struct DouniuResultPanel: View {
    let state: DouniuState
    let canUndo: Bool
    let onClose: () -> Void
    let onDetail: () -> Void
    let onAgain: () -> Void
    let onUndo: () -> Void

    private var players: [DouniuPlayerView] {
        DouniuRules.playerViews(state).sorted { left, right in
            if left.rank != right.rank { return left.rank < right.rank }
            return left.id < right.id
        }
    }

    private var title: String {
        if state.endReason == .natural, state.winnerId > 0 {
            let winner = state.players.first { $0.id == state.winnerId }?.name ?? "#\(state.winnerId)"
            return String(
                format: NSLocalizedString("douniu_result_win", value: "%@ 获胜", comment: "Douniu winner"),
                winner
            )
        }
        return NSLocalizedString("douniu_result_early", value: "提前结束", comment: "Douniu ended early")
    }

    var body: some View {
        GeometryReader { proxy in
            let split = proxy.size.width > proxy.size.height && proxy.size.width >= 490
            Group {
                if split {
                    HStack(spacing: 20) {
                        statistics(compact: true)
                        VStack(spacing: 8) {
                            againButton
                            detailButton
                            undoButton
                            popupButton(NSLocalizedString("exit", value: "退出", comment: ""),
                                        id: "douniu_result_close", primary: false, action: onClose)
                        }
                        .frame(width: min(176, proxy.size.width * 0.29))
                    }
                    .douniuPanel(maxWidth: 620, inset: 14)
                } else {
                    VStack(spacing: 12) {
                        HStack {
                            Text(NSLocalizedString("douniu_result_title", value: "比赛结束", comment: "Douniu match over"))
                                .font(.system(size: 20, weight: .bold))
                            Spacer()
                            Button(action: onClose) {
                                Text(NSLocalizedString("exit", value: "退出", comment: ""))
                                    .font(.system(size: 16))
                                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("douniu_result_close")
                        }
                        .foregroundStyle(Color.white)
                        statistics(compact: false)
                        HStack(spacing: 10) {
                            undoButton
                            detailButton
                        }
                        againButton
                    }
                    .douniuPanel(maxWidth: 420)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("douniu_result_panel")
        }
    }

    private func statistics(compact: Bool) -> some View {
        ViewThatFits(in: .vertical) {
            ranking(compact: compact).fixedSize(horizontal: false, vertical: true)
            ScrollView { ranking(compact: compact) }
        }
    }

    private func ranking(compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 14) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            VStack(spacing: compact ? 4 : 8) {
                ForEach(players) { player in
                    HStack(spacing: 10) {
                        Text("\(player.rank)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.72))
                            .frame(width: 22)
                        Circle()
                            .fill(Color(hex: player.color))
                            .frame(width: 10, height: 10)
                        Text(player.name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        if player.isWinner {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.yellow)
                        }
                        Spacer()
                        Text("\(player.score)")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white)
                    }
                    .padding(.horizontal, Theme.spacing)
                    .padding(.vertical, compact ? Theme.xs : Theme.sm)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private var undoButton: some View {
        if canUndo {
            popupButton(NSLocalizedString("undo", value: "撤销", comment: ""),
                        id: "douniu_result_undo", primary: false, action: onUndo)
        }
    }

    private var detailButton: some View {
        popupButton(NSLocalizedString("douniu_view_record", value: "查看记录", comment: "Douniu view record"),
                    id: "douniu_result_detail", primary: false, action: onDetail)
    }

    private var againButton: some View {
        popupButton(NSLocalizedString("douniu_again", value: "再来一场", comment: "Douniu play again"),
                    id: "douniu_result_again", primary: true, action: onAgain)
    }

    private func popupButton(_ title: String, id: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(primary ? Theme.primary : Color.white.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Confirm popup

private struct DouniuConfirmPopup: View {
    let title: String
    let message: String
    let confirmLabel: String
    let confirmID: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Color.white)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(Color.white.opacity(0.78))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(action: onCancel) {
                    Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("douniu_confirm_cancel")
                Button(action: onConfirm) {
                    Text(confirmLabel)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(confirmID)
            }
        }
        .douniuPanel(maxWidth: 360)
        .accessibilityIdentifier("douniu_confirm_popup")
    }
}

// MARK: - Edit names popup

private struct DouniuEditNamesPopup: View {
    let onCancel: () -> Void
    let onSave: ([String]) -> Void
    @State private var draftNames: [String]

    init(names: [String], onCancel: @escaping () -> Void, onSave: @escaping ([String]) -> Void) {
        self.onCancel = onCancel
        self.onSave = onSave
        _draftNames = State(initialValue: names)
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(NSLocalizedString("douniu_edit_names", value: "修改名称", comment: "Douniu edit names"))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Color.white)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(draftNames.indices, id: \.self) { index in
                        HStack(spacing: 0) {
                            Text("\(index + 1)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Color.white)
                                .frame(width: 38, height: 44)
                                .background(Color(hex: DouniuRules.colorHex(for: index + 1)))
                            TextField("", text: Binding(
                                get: { draftNames.indices.contains(index) ? draftNames[index] : "" },
                                set: { value in
                                    if draftNames.indices.contains(index) { draftNames[index] = value }
                                }
                            ))
                            .textFieldStyle(.plain)
                            .font(.system(size: 16))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, Theme.Inset.control)
                            .frame(height: 44)
                            .accessibilityIdentifier("douniu_edit_name_\(index + 1)")
                        }
                        .background(Color.white.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .frame(maxHeight: 280)
            HStack(spacing: 10) {
                Button(action: onCancel) {
                    Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("douniu_edit_cancel")
                Button {
                    onSave(draftNames)
                } label: {
                    Text(NSLocalizedString("save", value: "保存", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("douniu_edit_save")
            }
        }
        .douniuPanel(maxWidth: 360)
        .accessibilityIdentifier("douniu_edit_popup")
    }
}

// MARK: - Rules popup

private struct DouniuRulesPopup: View {
    let config: DouniuConfig
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(NSLocalizedString("douniu_rules_title", value: "规则说明", comment: "Douniu rules"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("douniu_rules_close")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ruleRow(
                        title: NSLocalizedString("douniu_mode_duel", value: "1V1", comment: "Douniu duel"),
                        detail: NSLocalizedString(
                            "douniu_rules_duel",
                            value: "双方均可命中得分，没有未进按钮；先达到目标分者获胜。",
                            comment: "Douniu duel rules"
                        ),
                        selected: config.mode == .duel
                    )
                    ruleRow(
                        title: NSLocalizedString("douniu_mode_wheel", value: "车轮战", comment: "Douniu winner stays"),
                        detail: NSLocalizedString(
                            "douniu_rules_wheel",
                            value: "只有进攻方可以出手：命中则留场，防守方下场、轮休首位补位；未进则与防守方交换攻防，轮休顺序不变。",
                            comment: "Douniu wheel rules"
                        ),
                        selected: config.mode == .wheel
                    )
                    ruleRow(
                        title: NSLocalizedString("douniu_rules_scoring_title", value: "分制与目标分", comment: "Douniu scoring rules title"),
                        detail: String(
                            format: NSLocalizedString(
                                "douniu_rules_scoring_detail",
                                value: "当前 %1$@，先到 %2$d 分；达到或超过目标分即获胜，比分保留真实得分。",
                                comment: "Douniu scoring detail"
                            ),
                            scoringLabel,
                            config.target
                        ),
                        selected: false
                    )
                    ruleRow(
                        title: NSLocalizedString("douniu_rules_undo_title", value: "撤销与提前结束", comment: "Douniu undo rules title"),
                        detail: NSLocalizedString(
                            "douniu_rules_undo_detail",
                            value: "可撤销最近一次得分或未进；提前结束按当前比分保存且不判定胜者，提前结束后不可撤销。",
                            comment: "Douniu undo rules detail"
                        ),
                        selected: false
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 420)
        }
        .douniuPanel(maxWidth: 460)
        .accessibilityIdentifier("douniu_rules_popup")
    }

    private var scoringLabel: String {
        config.scoringSystem == .oneTwo
            ? NSLocalizedString("douniu_rule_scoring_1_2", value: "1/2 分制", comment: "Douniu 1/2 scoring")
            : NSLocalizedString("douniu_rule_scoring_2_3", value: "2/3 分制", comment: "Douniu 2/3 scoring")
    }

    private func ruleRow(title: String, detail: String, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(selected ? Theme.accentForeground : Color.white)
                if selected {
                    Text(NSLocalizedString("douniu_rules_current", value: "当前", comment: "Douniu current rule badge"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.accentForeground)
                        .padding(.horizontal, Theme.Inset.small)
                        .padding(.vertical, Theme.Inset.tight)
                        .background(Theme.accentForeground.opacity(0.16), in: Capsule())
                }
            }
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.76))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.spacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private extension View {
    func douniuPanel(maxWidth: CGFloat, inset: CGFloat = 20) -> some View {
        padding(inset)
            .frame(maxWidth: maxWidth)
            .background(Theme.scoreboardDialogSurface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(Theme.Inset.block)
            .accessibilityElement(children: .contain)
    }
}
