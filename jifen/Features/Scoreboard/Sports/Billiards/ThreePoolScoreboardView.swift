import RecordCore
import PersistenceCore
import ScoreCore
import SwiftUI

/// 个人本机三人台球计分板：车轮战与三人黑八（分组五球 / 花色计分）。
/// 横屏布局、操作面板与结算面板对齐 Android RotationBoard / ThreeBoard 与鸿蒙 RotationScoreboard。
struct ThreePoolScoreboardView: View {
    @Environment(\.scoreboardUsageHintCoordinator) private var usageHints
    @Environment(\.dismiss) private var dismiss
    let initialSetup: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)?
    var onNavigationBack: (() -> Void)?

    private enum Panel: Equatable {
        case none, log, menu, edit, finish, cast
    }

    private enum Choice: Equatable {
        case none, number, respot, group, suit, foul, confirmEight, eight, transfer
    }

    @State private var mode: ThreePoolMode
    @State private var names: [String]
    @State private var rotation: RotationMatch?
    // 局末选择只是预览，查看记录再返回时保留，确认后才写入对局。
    @State private var rotationKeep = false
    @State private var three: ThreeEightMatch?
    @State private var recordID: String
    @State private var startedAt: Date
    @State private var finishedAt: Date?
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var earlyFinishRequested = false
    @State private var restoredFromResume = false

    @State private var panel: Panel = .none
    @State private var choice: Choice = .none
    @State private var targetSeat = 0
    @State private var favoriteFoulDeduct = 0
    @State private var favoriteFreeDeduct = 0

    @State private var drawAt: Int64 = 0
    @State private var dealing = false
    @State private var drawTimer: DispatchWorkItem?
    @State private var didPlayOpeningDrawSound = false
    @State private var drawSoundReady = false

    @State private var showFinishedRecordDetail = false
    @State private var showPersistenceError = false
    @State private var toastMessage: String?
    @State private var appearance = ScoreboardAppearanceSnapshot.current(styleID: ScoreboardStyleID(gameType: .eightBall))
    @State private var typographySession = ScoreboardTypographySession(styleID: ScoreboardStyleID(gameType: .eightBall))

    private static let foulDeductKey = "three_eight_suit_foul_deduct_v1"
    private static let freeDeductKey = "three_eight_suit_free_deduct_v1"
    private static let drawSoundName = "pool_break"

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack

        let defaults = DefaultParticipantNames.resolve(for: .eightBall)
        let fallbackNames = [defaults.left, defaults.right, DefaultParticipantNames.numberedPlayer(3)]
        var resolvedMode: ThreePoolMode = initialSetup?.threePoolMode ?? .rotation
        var resolvedNames = initialSetup?.threePoolNames ?? fallbackNames
        var rotationRules = initialSetup?.threePoolRotationRules ?? .standard
        var threeRules = initialSetup?.threePoolThreeEightRules ?? .standard
        var resolvedRecordID = ScoreboardRecordIdentity.initial(
            prefix: GameType.eightBall.canonicalScoreboardIdentifier,
            resuming: initialResumeSessionId
        )
        var resolvedStart = Date()
        var restoredRotation: RotationMatch?
        var restoredThree: ThreeEightMatch?
        var resumedSession = false

        if let resumeId = initialResumeSessionId, let state = ManualResumeSessionStore.load(recordID: resumeId) {
            resumedSession = true
            resolvedRecordID = state.recordId
            resolvedStart = state.startTime
            if let data = state.stateSnapshot,
               let resume = try? JSONDecoder().decode(ThreePoolResumeState.self, from: data) {
                resolvedMode = ThreePoolMode(raw: resume.mode)
                resolvedNames = resume.names.count >= 3 ? resume.names : fallbackNames
                restoredRotation = resume.rotation
                restoredThree = resume.three
                if let rules = resume.rotation?.rules { rotationRules = rules }
                if let rules = resume.three?.rules { threeRules = rules }
            } else if let decodedMode = ThreePoolRecordDecoder.mode(extraData: state.extraData) {
                resolvedMode = decodedMode
                let storedNames = ThreePoolRecordDecoder.names(extraData: state.extraData)
                if storedNames.count >= 3 { resolvedNames = storedNames }
                if let rules = ThreePoolRecordDecoder.rotationRules(extraData: state.extraData) {
                    rotationRules = rules
                }
                if let rules = ThreePoolRecordDecoder.threeEightRules(extraData: state.extraData) {
                    threeRules = rules
                }
            }
        }

        let startMs = Int64(resolvedStart.timeIntervalSince1970 * 1_000)
        if resolvedMode == .rotation, restoredRotation == nil {
            restoredRotation = RotationMatch(
                id: resolvedRecordID,
                start: startMs,
                names: resolvedNames,
                rules: rotationRules
            )
        }
        if resolvedMode == .three, restoredThree == nil {
            restoredThree = ThreeEightMatch(
                id: resolvedRecordID,
                start: startMs,
                names: resolvedNames,
                rules: threeRules
            )
        }
        let resumedEndMs = resolvedMode == .rotation ? restoredRotation?.end : restoredThree?.end

        _mode = State(initialValue: resolvedMode)
        _names = State(initialValue: resolvedNames)
        _rotation = State(initialValue: restoredRotation)
        _three = State(initialValue: restoredThree)
        _recordID = State(initialValue: resolvedRecordID)
        _startedAt = State(initialValue: resolvedStart)
        _finishedAt = State(initialValue: resumedEndMs.map { Date(timeIntervalSince1970: TimeInterval($0) / 1_000) })
        _restoredFromResume = State(initialValue: resumedSession)
    }

    // MARK: - Derived state

    private var isEnded: Bool {
        switch mode {
        case .rotation: return rotation?.end != nil
        case .three: return three?.end != nil
        case .race: return true
        }
    }

    private var isBetween: Bool {
        switch mode {
        case .rotation: return rotation?.between ?? false
        case .three: return (try? three?.between()) ?? false
        case .race: return false
        }
    }

    private var isEmpty: Bool {
        switch mode {
        case .rotation: return rotation?.racks.isEmpty ?? true
        case .three: return three?.shots.isEmpty ?? true
        case .race: return true
        }
    }

    private var canFinish: Bool { !isEmpty && !isEnded }

    private var currentScores: [Int] {
        if mode == .rotation {
            return rotation?.scores ?? [0, 0, 0]
        }
        guard let three else { return [0, 0, 0] }
        return (try? three.totals()) ?? [0, 0, 0]
    }

    private var winnerName: String? {
        guard isEnded else { return nil }
        if mode == .rotation, let seat = rotation?.winnerSeat {
            return names.indices.contains(seat) ? names[seat] : nil
        }
        if mode == .three, let seat = three?.winnerSeat {
            return names.indices.contains(seat) ? names[seat] : nil
        }
        return nil
    }

    private var modeTitle: String {
        switch mode {
        case .rotation:
            return NSLocalizedString("rotation_title", value: "车轮战", comment: "")
        case .three:
            return NSLocalizedString("trio_title", value: "三人黑八", comment: "")
        case .race:
            return NSLocalizedString("three_pool_mode_race", value: "抢局", comment: "")
        }
    }

    private var initialThree: ThreeEightMatch {
        three ?? ThreeEightMatch(
            id: recordID,
            start: Int64(startedAt.timeIntervalSince1970 * 1_000),
            names: names,
            rules: initialSetup?.threePoolThreeEightRules ?? .standard
        )
    }

    private var initialRotation: RotationMatch {
        rotation ?? RotationMatch(
            id: recordID,
            start: Int64(startedAt.timeIntervalSince1970 * 1_000),
            names: names,
            rules: initialSetup?.threePoolRotationRules ?? .standard
        )
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            let boardBlocked = dealing || panel != .none || choice != .none || isEnded || isBetween
            board
                .allowsHitTesting(!boardBlocked)
                .accessibilityHidden(boardBlocked)

            if panel == .menu && !isEnded {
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
            }

            if panel == .cast {
                castOverlay
            } else if panel == .log {
                dimmedOverlay {
                    if mode == .three {
                        ThreeLogPanel(match: initialThree) { panel = .none }
                    } else {
                        RotationLogPanel(match: initialRotation, keep: rotationKeep) { panel = .none }
                    }
                }
            } else if panel == .edit {
                ThreePoolEditNamesPopup(
                    names: names,
                    onCancel: { panel = .none },
                    onSave: { updated in
                        applyNames(updated)
                        panel = .none
                    }
                )
            } else if panel == .finish {
                ThreePoolConfirmPopup(
                    title: NSLocalizedString("finish_game", value: "结束比赛", comment: ""),
                    message: finishMessage,
                    confirmLabel: NSLocalizedString("finish_game", value: "结束比赛", comment: ""),
                    cancelLabel: NSLocalizedString("cancel", value: "取消", comment: ""),
                    confirmID: "trio_finish_confirm",
                    onCancel: { panel = .none },
                    onConfirm: {
                        panel = .none
                        finish()
                    }
                )
            } else if isEnded {
                dimmedOverlay {
                    if mode == .three {
                        ThreeSummaryPanel(
                            match: initialThree,
                            ready: true,
                            onClose: { exitScoreboard() },
                            onDetail: { showFinishedRecordDetail = true },
                            onAgain: { startNewMatch() }
                        )
                    } else {
                        RotationSummaryPanel(
                            match: initialRotation,
                            ready: true,
                            onClose: { exitScoreboard() },
                            onDetail: { showFinishedRecordDetail = true },
                            onAgain: { startNewMatch() }
                        )
                    }
                }
            } else if isBetween {
                dimmedOverlay {
                    if mode == .three {
                        ThreeResultPanel(
                            match: initialThree,
                            onRecords: { panel = .log },
                            onFinish: { showMatchEndDialog = true },
                            onUndo: { undoLast() },
                            onAdvance: { advanceThreeFromResult() },
                            onChooseNext: { seat in chooseNextBreaker(seat) }
                        )
                    } else {
                        RotationResultPanel(
                            match: initialRotation,
                            keep: $rotationKeep,
                            onRecords: { panel = .log },
                            onUndo: { undoLast() },
                            onFinish: { showMatchEndDialog = true },
                            onAdvance: advanceRotationFromResult
                        )
                    }
                }
            }

            choicePopup

            if let toastMessage, isBetween, panel == .none {
                Text(toastMessage)
                    .accessibilityIdentifier("three_pool_toast")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color.black.opacity(0.82), in: Capsule())
                    .padding(.top, 6)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .lockOrientation(.landscape)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $showFinishedRecordDetail) {
            NavigationStack {
                ScoreboardRecordDetailPage(recordId: recordID)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ModalCloseButton { showFinishedRecordDetail = false }
                        }
                    }
            }
        }
        .alert(
            NSLocalizedString("common_places_save_failed", value: "保存失败", comment: ""),
            isPresented: $showPersistenceError
        ) {
            Button(NSLocalizedString("common_ok", value: "好", comment: ""), role: .cancel) {}
        }
        .onAppear {
            usageHints?.usePoolGuide(.eight(mode, rules: three?.rules ?? .standard))
            onSetupConsumed?()
            registerScoreboardSync()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            loadFoulPreferences()
            prepareDrawAudio()
            beginInitialDrawIfNeeded()
        }
        .onDisappear {
            cancelDraw()
            LocalScoreboardSyncCoordinator.shared.unregisterHost()
        }
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndKind,
            hasProgress: ThreePoolDraftPolicy.hasProgress(mode: mode, rotation: rotation, three: three),
            canPause: true,
            canDiscard: true,
            onChoice: handleMatchEndChoice
        )
    }

    // MARK: - Board

    @ViewBuilder
    private var board: some View {
        if mode == .rotation {
            let match = initialRotation
            let lineup = match.lineup
            ThreePoolBoardView<EmptyView>.rotation(
                names: names, scores: match.scores,
                bench: lineup.bench, breaker: lineup.breaker, rack: match.number,
                start: match.start, end: match.end, winner: match.between ? match.racks.last?.winner : nil,
                rematch: match.isPlayingRematch,
                onSeat: handleSeat,
                onRecords: { panel = .log },
                onBack: handleBack,
                onMenu: {
                    VibrationManager.shared.vibrateMedium()
                    panel = .menu
                },
                onEdit: {
                    VibrationManager.shared.vibrateLight()
                    panel = .edit
                }
            )
        } else {
            let match = initialThree
            let rack = try? match.currentRack()
            let ended = match.end != nil
            let scores = ended ? ((try? match.totals()) ?? [0, 0, 0]) : (rack?.scores ?? [0, 0, 0])
            let bench = rack?.places.first ?? -1
            let active = rack?.active ?? match.breaker
            let groups = (rack?.groups ?? [nil, nil, nil]).map { $0 ?? -1 }
            let balls = (!ended && match.draws != nil) ? (rack?.balls ?? []) : []
            let ranks = [0, 1, 2].map { rack?.rank(of: $0) ?? -1 }
            let groupsForBoard = (!ended && match.rules.five && match.rules.randomGroups) ? groups : groups
            let hasBallsForBoard = !ended && match.rules.five && match.rules.randomGroups
            ThreePoolBoardView(
                names: names,
                scores: scores,
                bench: bench,
                breaker: active,
                rack: match.number,
                startMs: match.start + (match.drawDelayMs ?? 0),
                endMs: match.end ?? -1,
                winner: -1,
                controls: true,
                trio: true,
                trioFive: match.rules.five,
                trioShootingBlack: rack?.shootingBlack ?? false,
                trioOpener: match.breaker,
                trioGroups: groupsForBoard,
                trioBalls: hasBallsForBoard ? balls : [],
                trioRanks: ranks,
                drawAt: drawAt,
                undoEnabled: !isEmpty,
                topRightUndo: true,
                rackLabel: rackLabel(match.number),
                summaryLabel: NSLocalizedString("rotation_summary", value: "整场结算", comment: ""),
                benchLabel: NSLocalizedString("rotation_bench", value: "轮休", comment: ""),
                winsLabel: NSLocalizedString("rotation_wins_short", value: "胜", comment: ""),
                breakLabel: NSLocalizedString("rotation_break", value: "开球", comment: ""),
                recordsLabel: NSLocalizedString("rotation_records", value: "本场记录", comment: ""),
                backLabel: NSLocalizedString("back", value: "返回", comment: ""),
                menuLabel: NSLocalizedString("three_pool_menu", value: "更多", comment: ""),
                editLabel: NSLocalizedString("rotation_edit", value: "修改名称", comment: ""),
                undoLabel: NSLocalizedString("trio_undo", value: "撤销", comment: ""),
                positionLabel: NSLocalizedString("trio_position", value: "第 %1$d 位", comment: ""),
                waitingLabel: NSLocalizedString("trio_waiting", value: "待分配", comment: ""),
                solidLabel: NSLocalizedString("trio_solid", value: "全色", comment: ""),
                stripeLabel: NSLocalizedString("trio_stripe", value: "花色", comment: ""),
                shootingBlackLabel: NSLocalizedString("trio_shooting_black", value: "打黑八", comment: ""),
                placeLabel: NSLocalizedString("trio_place", value: "第 %1$d 名", comment: ""),
                onNumber: { number in pickNumbers([number]) },
                onSeat: handleSeat,
                onRecords: { panel = .log },
                onBack: handleBack,
                onMenu: {
                    VibrationManager.shared.vibrateMedium()
                    panel = .menu
                },
                onTopRight: {
                    if !isEnded {
                        undoLast()
                    }
                }
            ) {
                if !isEnded {
                    threeTools(match: match, rack: rack)
                }
            }
        }
    }

    private func rackLabel(_ round: Int) -> String {
        String(format: NSLocalizedString("rotation_rack", value: "第 %1$d 局", comment: ""), round)
    }

    private func dimmedOverlay<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Color.black.opacity(0.58).ignoresSafeArea()
            content()
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Three tools

    @ViewBuilder
    private func threeTools(match: ThreeEightMatch, rack: ThreeRack?) -> some View {
        let current = rack
        let shootingBlack = current?.shootingBlack ?? false
        let canPot = current?.canRecordPot ?? false
        let canEight = current?.canRecordEight ?? false
        let showBlueEightButton = !match.rules.five && !shootingBlack
        GeometryReader { proxy in
            let scale = min(1.6, max(0.8, threePoolBoardScale(width: proxy.size.width, height: proxy.size.height)))
            let barWidth = min(proxy.size.width - 136 * scale, (showBlueEightButton ? 640 : 560) * scale)
            let rowWidth = max(0, barWidth - 8 * scale)
            VStack {
                Spacer()
                HStack(spacing: 0) {
                    if shootingBlack {
                        toolButton(
                            label: NSLocalizedString("trio_pot_black", value: "打进黑八", comment: ""),
                            primary: true,
                            enabled: canEight,
                            id: "trio_eight"
                        ) { openEight() }
                    } else {
                        toolButton(
                            label: NSLocalizedString("trio_pot", value: "进球 +1", comment: ""),
                            primary: true,
                            enabled: canPot,
                            id: "trio_pot"
                        ) { pot() }
                    }
                    toolButton(
                        label: missLabel(match: match),
                        primary: false,
                        enabled: current != nil,
                        id: "trio_miss"
                    ) { shoot(match, kind: .miss) }
                    toolButton(
                        label: foulLabel(match: match, rack: current),
                        primary: false,
                        enabled: current != nil,
                        id: "trio_foul"
                    ) { openFoul() }
                    if showBlueEightButton {
                        toolButton(
                            label: NSLocalizedString("trio_black", value: "黑八", comment: ""),
                            primary: false,
                            enabled: canEight,
                            id: "trio_eight"
                        ) { openEight() }
                    }
                }
                .frame(width: rowWidth)
                .padding(4 * scale)
                .background(BilliardsScoreboardPalette.dock)
                .clipShape(Capsule())
                .contentShape(Rectangle())
                .onTapGesture {}
                .padding(.bottom, 10 * scale)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        .allowsHitTesting(panel == .none && choice == .none && !isEnded && !isBetween && !dealing)
    }

    private func toolButton(label: String, primary: Bool, enabled: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(primary ? ThreePoolPalette.dark : Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 40)
                .background(primary ? Color.white : Color.clear)
                .clipShape(Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .disabled(!enabled && (id == "trio_pot" || id == "trio_eight"))
        .accessibilityIdentifier(id)
    }

    private func missLabel(match: ThreeEightMatch) -> String {
        let suffix = !match.rules.five && match.rules.deductMiss ? " −1" : ""
        return NSLocalizedString("trio_switch", value: "未进", comment: "") + suffix
    }

    private func foulLabel(match: ThreeEightMatch, rack: ThreeRack?) -> String {
        let minus = match.rules.five && match.rules.returnBall && ((rack?.scores[safe: rack?.active ?? 0] ?? 0) > 0)
        if minus && !(rack?.balls.isEmpty ?? true) {
            return NSLocalizedString("trio_foul_return", value: "犯规 · 退球", comment: "")
        }
        return NSLocalizedString(minus ? "trio_foul_minus" : "trio_foul", value: minus ? "犯规 −1" : "犯规", comment: "")
    }

    // MARK: - Choice popup

    @ViewBuilder
    private var choicePopup: some View {
        if choice == .none {
            EmptyView()
        } else if mode == .three {
            let match = initialThree
            let rack = try? match.currentRack()
            let active = rack?.active ?? match.breaker
            let activeName = names.indices.contains(active) ? names[active] : ""
            switch choice {
            case .number, .respot:
                let respot = choice == .respot
                let options = (rack?.seatBalls(active) ?? [])
                    .filter { respot ? $0 < 0 : $0 > 0 }
                    .map { abs($0) }
                ThreePoolNumberPopup(
                    playerName: activeName,
                    title: NSLocalizedString(respot ? "trio_return_number" : "trio_pick_number", value: respot ? "选择退回的球" : "选择进球", comment: ""),
                    options: options,
                    prefix: respot ? "trio_respot" : "trio_pick",
                    multiple: !respot,
                    onCancel: { choice = .none },
                    onConfirm: { pickNumbers($0) }
                )
            case .group:
                let existing = (rack?.groups ?? [nil, nil, nil]).compactMap { $0 }
                let available = [0, 1, 2].filter { !existing.contains($0) }
                ThreePoolGroupPopup(
                    options: available,
                    onCancel: { choice = .none },
                    onPick: { group in shoot(match, kind: .pot, group: group) }
                )
            case .suit:
                ThreePoolSuitPopup(
                    playerName: activeName,
                    hint: NSLocalizedString("trio_suit_hint", value: "首球定色，换手换色", comment: ""),
                    onCancel: { choice = .none },
                    onPick: { suit in shoot(match, kind: .pot, group: suit) }
                )
            case .foul:
                ThreePoolFoulPopup(
                    names: names,
                    active: active,
                    isFive: match.rules.five,
                    hint: foulChoiceHint(match: match, rack: rack),
                    initialDeductFoul: favoriteFoulDeduct,
                    initialDeductFreeBall: favoriteFreeDeduct,
                    onCancel: { choice = .none },
                    onConfirm: { deduct, freeSuit in
                        confirmFoul(match, deduct: deduct, freeSuit: freeSuit)
                    }
                )
            case .confirmEight:
                ThreePoolConfirmEightPopup(
                    playerName: activeName,
                    message: confirmEightMessage(match: match, rack: rack),
                    onCancel: { choice = .none },
                    onProceed: {
                        VibrationManager.shared.vibrateLight()
                        choice = .eight
                    }
                )
            case .eight:
                if let rack {
                    ThreePoolEightPopup(
                        playerName: activeName,
                        rack: rack,
                        hint: eightChoiceHint(rack: rack),
                        onCancel: { choice = .none },
                        onConfirm: { priority in
                            guard choice == .eight else { return }
                            shoot(match, kind: priority ? .priorityEight : .rotationEight, clearance: rack.clearanceBonus)
                        }
                    )
                }
            case .transfer:
                ThreePoolTransferPopup(
                    names: names,
                    active: active,
                    onCancel: { choice = .none },
                    onPick: { seat in
                        shoot(match, kind: .transfer, seat: seat)
                    }
                )
            default:
                EmptyView()
            }
        }
    }

    // MARK: - Actions

    private func handleBack() {
        if choice != .none {
            choice = .none
        } else if panel != .none {
            panel = .none
        } else {
            VibrationManager.shared.vibrateHeavy()
            exitScoreboard()
        }
    }

    private func handleSeat(_ seat: Int) {
        if mode == .rotation {
            guard let match = rotation, match.between == false, match.end == nil else { return }
            let next = match.win(seat: seat, now: nowMs())
            applyRotation(next, persist: true)
            return
        }
        guard let match = three, match.end == nil else { return }
        guard let rack = try? match.currentRack() else { return }
        if rack.active == seat {
            pot()
        } else {
            VibrationManager.shared.vibrateSelection()
            targetSeat = seat
            choice = .transfer
        }
    }

    private func pot() {
        guard mode == .three, let match = three, let rack = try? match.currentRack() else { return }
        if rack.shootingBlack {
            openEight()
            return
        }
        guard rack.canRecordPot else { return }
        if rack.needsSuit {
            VibrationManager.shared.vibrateLight()
            choice = .suit
            return
        }
        if !rack.balls.isEmpty {
            VibrationManager.shared.vibrateLight()
            choice = .number
            return
        }
        if match.rules.five && (rack.groups[safe: rack.active] ?? nil) == nil {
            VibrationManager.shared.vibrateLight()
            choice = .group
            return
        }
        shoot(match, kind: .pot)
    }

    private func pickNumbers(_ numbers: [Int]) {
        guard mode == .three, let match = three, !dealing, panel == .none, !numbers.isEmpty else { return }
        let respot = choice == .respot
        let kind: ThreeShot = respot ? .foul : .pot
        let picks = respot ? Array(numbers.prefix(1)) : numbers
        let now = nowMs()
        guard let next = try? match.shoot(
            kind: kind, now: now, ball: picks.count == 1 ? picks.first : nil,
            batch: picks.count > 1 ? picks : nil
        ), next != match else { return }
        applyThree(next, allowDraw: false)
    }

    private func openFoul() {
        guard mode == .three, let match = three, let rack = try? match.currentRack() else { return }
        if match.rules.five {
            if !rack.balls.isEmpty && match.rules.returnBall && rack.scores[safe: rack.active, default: 0] > 0 {
                VibrationManager.shared.vibrateLight()
                choice = .respot
                return
            }
            shoot(match, kind: .foul)
            return
        }
        VibrationManager.shared.vibrateLight()
        choice = .foul
    }

    private func confirmFoul(_ match: ThreeEightMatch, deduct: Int, freeSuit: Int?) {
        guard choice == .foul, mode == .three, !match.rules.five else { return }
        guard let next = try? match.shoot(
            kind: .foul,
            now: nowMs(),
            foul: ThreeFoulOptions(deduct: deduct, freeSuit: freeSuit)
        ), next != match else { return }
        applyThree(next, allowDraw: false)
        let free = freeSuit != nil
        if deduct != (free ? favoriteFreeDeduct : favoriteFoulDeduct) {
            if free {
                favoriteFreeDeduct = deduct
                UserDefaults.standard.set(deduct, forKey: Self.freeDeductKey)
            } else {
                favoriteFoulDeduct = deduct
                UserDefaults.standard.set(deduct, forKey: Self.foulDeductKey)
            }
        }
    }

    private func openEight() {
        guard mode == .three, let match = three, !match.rules.five, let rack = try? match.currentRack() else { return }
        guard rack.canRecordEight else { return }
        VibrationManager.shared.vibrateLight()
        choice = rack.shootingBlack ? .eight : .confirmEight
    }

    private func shoot(_ match: ThreeEightMatch, kind: ThreeShot, seat: Int? = nil, group: Int? = nil, clearance: Int = 0, ball: Int? = nil) {
        guard mode == .three else { return }
        choice = .none
        guard let next = try? match.shoot(
            kind: kind,
            seat: seat,
            group: group,
            now: nowMs(),
            clearance: clearance,
            ball: ball
        ), next != match else { return }
        applyThree(next, allowDraw: false)
    }

    private func undoLast() {
        guard !isEnded else { return }
        panel = .none
        choice = .none
        if mode == .rotation, let match = rotation {
            applyRotation(match.undo(), persist: true)
        } else if mode == .three, let match = three {
            cancelDraw()
            applyThree(match.undo(), allowDraw: false)
        }
    }

    private func advanceRotationFromResult(keep: Bool) {
        guard let match = rotation, match.between else { return }
        applyRotation(match.advance(keep: keep), persist: true)
    }

    private func advanceThreeFromResult() {
        guard let match = three, (try? match.between()) == true else { return }
        guard let next = try? match.advance() else { return }
        applyThree(next, allowDraw: true)
    }

    private func chooseNextBreaker(_ seat: Int) {
        guard let match = three, let next = try? match.chooseNext(seat) else { return }
        applyThree(next, allowDraw: false)
    }

    private func finish() {
        guard canFinish else { return }
        let now = Date()
        let nowMsValue = Int64(now.timeIntervalSince1970 * 1_000)
        panel = .none
        choice = .none
        finishedAt = now
        if mode == .rotation, let match = rotation {
            rotation = match.finish(now: nowMsValue)
        } else if mode == .three, let match = three {
            three = try? match.finish(now: nowMsValue)
        }
        VibrationManager.shared.vibrateHeavy()
        saveRecord(finished: true)
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndKind: MatchEndKind {
        switch mode {
        case .rotation, .three: return .free
        case .race: return .target
        }
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            earlyFinishRequested = matchEndKind == .target
            finish()
        case .pause:
            pauseMatchAndExit()
        case .discard:
            discardMatchAndExit()
        case .saveCompleted:
            break
        }
    }

    /// 保存进度并退出：先落盘最新草稿并隐藏首页入口，再退出页面。
    private func pauseMatchAndExit() {
        persistRecord(finished: false)
        guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else {
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            return
        }
        Task { @MainActor in
            do {
                try await MatchEndSession.pause(sessionID: sessionID)
                suppressExitSnapshot = true
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            } catch {
                showPersistenceError = true
            }
        }
    }

    /// 结束并丢弃：停止草稿写回并清除会话，不生成正式记录。
    private func discardMatchAndExit() {
        suppressExitSnapshot = true
        guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else {
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            return
        }
        Task { @MainActor in
            do {
                try await MatchEndSession.discard(sessionID: sessionID)
            } catch {
                suppressExitSnapshot = false
                showPersistenceError = true
                return
            }
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
        }
    }

    private func startNewMatch() {
        VibrationManager.shared.vibrateMedium()
        let now = Date()
        let startMs = Int64(now.timeIntervalSince1970 * 1_000)
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.eightBall.canonicalScoreboardIdentifier)
        startedAt = now
        finishedAt = nil
        panel = .none
        choice = .none
        drawAt = 0
        dealing = false
        if mode == .rotation {
            let rules = rotation?.rules ?? .standard
            rotationKeep = false
            rotation = RotationMatch(id: recordID, start: startMs, names: names, rules: rules)
            three = nil
            publishSnapshot()
        } else {
            let rules = three?.rules ?? .standard
            let next = ThreeEightMatch(id: recordID, start: startMs, names: names, rules: rules)
            rotation = nil
            if next.draws != nil {
                beginDraw(next, first: true)
            } else {
                three = next
                publishSnapshot()
            }
        }
        saveRecord(finished: false)
    }

    private func applyNames(_ updated: [String]) {
        let defaults = DefaultParticipantNames.resolve(for: .eightBall)
        let fallback = [defaults.left, defaults.right, DefaultParticipantNames.numberedPlayer(3)]
        let cleaned: [String] = (0..<3).map { index in
            let raw = updated.indices.contains(index) ? updated[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return raw.isEmpty ? fallback[index] : raw
        }
        names = cleaned
        if mode == .rotation, let match = rotation {
            applyRotation(match.withNames(cleaned), persist: true)
        } else if mode == .three, let match = three {
            applyThree(match.withNames(cleaned), allowDraw: false)
        }
    }

    private func applyRotation(_ next: RotationMatch, persist: Bool) {
        let old = rotation
        if old?.racks.count != next.racks.count { rotationKeep = false }
        panel = .none
        choice = .none
        rotation = next
        if old?.end == nil, next.end != nil {
            VibrationManager.shared.vibrateHeavy()
        } else if old?.between == false, next.between {
            VibrationManager.shared.vibrateMedium()
        } else if old != nil {
            VibrationManager.shared.vibrateLight()
        }
        if persist {
            persistRecord(finished: false)
            publishSnapshot()
        }
    }

    private func applyThree(_ next: ThreeEightMatch, allowDraw: Bool) {
        panel = .none
        choice = .none
        let old = three
        if allowDraw, next.draws != nil {
            let advanced = old.map { next.number > $0.number && (next.draws?.count ?? 0) > ($0.draws?.count ?? 0) } ?? false
            if advanced {
                VibrationManager.shared.vibrateMedium()
                beginDraw(next, first: false)
                return
            }
        }
        three = next
        let wasBetween = old.flatMap { try? $0.between() } ?? false
        let isNowBetween = (try? next.between()) == true
        if old?.end == nil, next.end != nil {
            VibrationManager.shared.vibrateHeavy()
        } else if !wasBetween, isNowBetween {
            VibrationManager.shared.vibrateMedium()
        } else if old != nil {
            VibrationManager.shared.vibrateLight()
        }
        if !wasBetween, isNowBetween {
            toast(threePoolRackEndTitle(next.number))
        }
        persistRecord(finished: false)
        publishSnapshot()
    }

    // MARK: - Draw

    private func beginInitialDrawIfNeeded() {
        guard !restoredFromResume, mode == .three, let match = three, match.draws != nil else { return }
        beginDraw(match, first: true)
    }

    private func beginDraw(_ next: ThreeEightMatch, first: Bool) {
        cancelDraw()
        let now = nowMs()
        let lead: Int64 = first ? 800 : 500
        let start = now + lead
        drawAt = start
        var updated = next
        if first { updated.start = start }
        updated.drawDelayMs = (updated.drawDelayMs ?? 0) + Int64(ThreePoolDrawTimeline.durationMs) + (first ? 0 : lead)
        three = updated
        dealing = true
        persistRecord(finished: false)
        publishSnapshot()

        if !first || !didPlayOpeningDrawSound {
            didPlayOpeningDrawSound = true
            let soundWork = DispatchWorkItem { [start] in
                guard drawAt == start else { return }
                let delay = Int(start - nowMs())
                if delay > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(delay) / 1_000) {
                        guard drawAt == start, nowMs() < start + Int64(ThreePoolDrawTimeline.landedMs) else { return }
                        SoundManager.shared.playSound(Self.drawSoundName)
                    }
                } else if nowMs() < start + Int64(ThreePoolDrawTimeline.landedMs) {
                    SoundManager.shared.playSound(Self.drawSoundName)
                }
            }
            drawTimer = soundWork
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(lead) / 1_000, execute: soundWork)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(lead + Int64(ThreePoolDrawTimeline.durationMs)) / 1_000) {
            if drawAt == start {
                dealing = false
            }
        }
    }

    private func cancelDraw() {
        drawTimer?.cancel()
        drawTimer = nil
        drawAt = 0
        dealing = false
        SoundManager.shared.stopIfPlaying([Self.drawSoundName])
    }

    private func prepareDrawAudio() {
        guard mode == .three, three?.draws != nil else { return }
        drawSoundReady = true
    }

    // MARK: - Menu

    private var finishMessage: String {
        if mode == .three {
            let rules = three?.rules ?? .standard
            return NSLocalizedString(
                rules.five ? "trio_end_five" : "trio_end_suit",
                value: rules.five ? "只结算已决出名次的局，当前击球记录会保存" : "按当前总分结算，包含本局",
                comment: ""
            )
        }
        let count = rotation?.racks.count ?? 0
        return String(format: NSLocalizedString("rotation_confirm_end", value: "只结算已完成的 %1$d 局", comment: ""), count)
    }

    private func menuItems() -> [ScoreboardMenuItem] {
        let threeMode = mode == .three
        return [
            ScoreboardMenuItem(
                title: NSLocalizedString(threeMode ? "trio_undo" : "rotation_previous", value: threeMode ? "撤销" : "撤销上一局", comment: ""),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward",
                enabled: !isEmpty
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("rotation_records", value: "本场记录", comment: ""),
                action: "records",
                group: .match,
                icon: "list.bullet.rectangle"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString(canFinish ? "finish_game" : "rotation_exit", value: canFinish ? "结束比赛" : "退出比赛", comment: ""),
                action: "finish",
                group: .match,
                icon: canFinish ? "checkmark.circle" : "xmark.circle"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("rotation_edit", value: "修改名称", comment: ""),
                action: "edit",
                group: .tools,
                icon: "pencil"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("scoreboard_usage_hint_menu", comment: ""),
                action: "usageHint",
                group: .tools,
                icon: "info.circle",
                keepDialogOpen: true
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("display_connection_tab_cast", value: "投屏", comment: ""),
                action: "cast",
                group: .tools,
                icon: "airplayvideo"
            )
        ]
    }

    private func handleMenu(_ action: String) {
        if action != "undo" { VibrationManager.shared.vibrateMedium() }
        panel = .none
        switch action {
        case "undo":
            undoLast()
        case "records":
            panel = .log
        case "finish":
            if canFinish { showMatchEndDialog = true } else { exitScoreboard() }
        case "edit":
            panel = .edit
        case "cast":
            panel = .cast
        default:
            break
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
                    .accessibilityIdentifier("cast_close")
                }
                .padding(.horizontal, 16)
                CastConnectionView()
            }
        }
    }

    private func toast(_ message: String) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toastMessage == message { toastMessage = nil }
        }
    }

    private func loadFoulPreferences() {
        favoriteFoulDeduct = min(2, max(0, UserDefaults.standard.integer(forKey: Self.foulDeductKey)))
        favoriteFreeDeduct = min(2, max(0, UserDefaults.standard.integer(forKey: Self.freeDeductKey)))
    }

    private func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    // MARK: - Hint strings

    private func foulChoiceHint(match: ThreeEightMatch, rack: ThreeRack?) -> String {
        guard let rack else { return "" }
        let suit = rack.groups[safe: rack.active] ?? nil
        if suit == nil {
            return NSLocalizedString("trio_foul_open", value: "首颗进球时选择花色", comment: "")
        }
        let nextSuit = rack.groups[safe: (rack.active + 1) % 3] ?? (1 - (suit ?? 0))
        if rack.remainingBallsOfSuit(nextSuit ?? 0) == 0 {
            return NSLocalizedString("trio_shooting_black", value: "打黑八", comment: "")
        }
        return NSLocalizedString((nextSuit ?? 0) == 0 ? "trio_solid" : "trio_stripe", value: (nextSuit ?? 0) == 0 ? "全色" : "花色", comment: "")
    }

    private func confirmEightMessage(match: ThreeEightMatch, rack: ThreeRack?) -> String {
        guard let rack else { return "" }
        let suit = NSLocalizedString((rack.groups[safe: rack.active] ?? nil) == 0 ? "trio_solid" : "trio_stripe", value: "局内花色", comment: "")
        return threePoolLocalizedFormat(
            "trio_eight_warning", "%1$s 本局剩余：%2$d 颗。仍要记录黑八吗？",
            arguments: [suit, rack.remainingSuitBalls]
        )
    }

    private func eightChoiceHint(rack: ThreeRack?) -> String {
        guard let rack else { return "" }
        return String(
            format: NSLocalizedString("trio_visit", value: "已换手 %1$d 次 · 连续 %2$d 杆", comment: ""),
            rack.changes,
            rack.streak
        )
    }

    // MARK: - Exit & persistence

    private func exitScoreboard() {
        if !suppressExitSnapshot {
            persistRecord(finished: isEnded)
            if !isEnded,
               !ThreePoolDraftPolicy.hasProgress(mode: mode, rotation: rotation, three: three),
               let sessionID = ManualResumeSessionStore.sessionID(for: recordID) {
                Task { try? await ResumeSessionRepository().remove(sessionId: sessionID) }
            }
        }
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    private func persistRecord(finished: Bool) {
        saveRecord(finished: finished)
    }

    private func saveRecord(finished: Bool) {
        let hasProgress = ThreePoolDraftPolicy.hasProgress(mode: mode, rotation: rotation, three: three)
        let isFinished = finished || finishedAt != nil
        guard hasProgress || isFinished else { return }
        guard let rawRecord = makeRecord(finished: isFinished) else { return }
        let early = earlyFinishRequested && isFinished
        let record = MatchEndSession.finalizedRecordForSave(rawRecord, early: early)
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: isFinished)
            if isFinished {
                ScoreboardRecordsViewModel.shared.refreshRecords()
            }
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save three-pool record \(recordID)")
            showPersistenceError = true
        }
    }

    private func makeRecord(finished: Bool) -> ScoreboardRecord? {
        let isFinished = finished || finishedAt != nil
        let end = finishedAt ?? Date()
        let scores = currentScores
        let playerPayload: [[String: Any]] = (0..<3).map { seat in
            [
                "name": names[safe: seat] ?? "",
                "finalScore": scores[safe: seat] ?? 0,
                "score": scores[safe: seat] ?? 0,
                "playerId": seat
            ]
        }
        var extraData: [String: AnyCodable] = [
            "billiardsMode": AnyCodable(mode.rawValue),
            "playerCount": AnyCodable(3),
            "players": AnyCodable(playerPayload)
        ]
        var rotationActions: [ThreeAction] = []
        var threeActions: [ThreeAction] = []
        if mode == .rotation, let match = rotation {
            if let encoded = ThreePoolRulesCodec.anyCodable(match.rules) {
                extraData["billiardsRotation"] = encoded
            }
            extraData["rotationAwaitingNextRack"] = AnyCodable(match.between)
            rotationActions = match.actions()
            if let json = ThreePoolRulesCodec.jsonValue(rotationActions) {
                extraData["threePoolActions"] = AnyCodable(json)
            }
        } else if mode == .three, let match = three {
            if let encoded = ThreePoolRulesCodec.anyCodable(match.rules) {
                extraData["threeEight"] = encoded
            }
            extraData["threeRack"] = AnyCodable(match.number)
            extraData["threeBreaker"] = AnyCodable(match.breaker)
            if let draws = match.draws { extraData["threeDraws"] = AnyCodable(draws) }
            if let delay = match.drawDelayMs { extraData["threeDrawDelayMs"] = AnyCodable(delay) }
            if let next = match.chosenNext { extraData["threeNextBreaker"] = AnyCodable(next) }
            threeActions = match.shots
            if let json = ThreePoolRulesCodec.jsonValue(threeActions) {
                extraData["threePoolActions"] = AnyCodable(json)
            }
        }

        var winner: String?
        var winnerIdentity: ScoreboardWinnerIdentity?
        var winnerSeat: Int?
        if isFinished {
            if mode == .rotation {
                winnerSeat = rotation?.winnerSeat
            } else {
                winnerSeat = three?.winnerSeat
            }
            if let seat = winnerSeat, seat >= 0, seat < 3 {
                winnerIdentity = .participant(index: seat)
                winner = winnerIdentity?.legacyToken
                extraData["winnerPlayerIds"] = AnyCodable([seat])
            }
        }

        let resumeState = ThreePoolResumeState(
            mode: mode.rawValue,
            names: names,
            rotation: rotation,
            three: three
        )
        let snapshotData: Data
        do {
            snapshotData = try JSONEncoder().encode(resumeState)
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to encode three-pool state \(recordID)")
            return nil
        }
        let totalChanges = mode == .rotation ? (rotation?.racks.count ?? 0) : (three?.shots.count ?? 0)
        return ScoreboardRecord(
            id: recordID,
            gameType: .eightBall,
            startTime: startedAt,
            endTime: isFinished ? end : nil,
            duration: end.timeIntervalSince(startedAt),
            team1Name: names[safe: 0] ?? "",
            team2Name: names[safe: 1] ?? "",
            team1FinalScore: scores[safe: 0] ?? 0,
            team2FinalScore: scores[safe: 1] ?? 0,
            team1SetScore: nil,
            team2SetScore: nil,
            winner: winner,
            winnerIdentity: winnerIdentity,
            actions: [],
            detailedActions: nil,
            setResults: nil,
            totalScoreChanges: totalChanges,
            extraData: extraData,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.eightBall.rawValue)
            ],
            stateSnapshot: snapshotData,
            status: isFinished ? .finished : .draft
        )
    }

    private func publishSnapshot() {
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    // MARK: - Cast / external display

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

    private func syncSnapshot() -> LocalScoreboardDisplayState {
        let scores = currentScores
        let finish = finishedAt != nil
        let preference = typographySession.effectivePreference
        var compact = LocalScoreboardDisplayState(
            gameID: GameType.eightBall.canonicalScoreboardIdentifier,
            title: modeTitle,
            leftName: names[safe: 0] ?? "",
            rightName: names[safe: 1] ?? "",
            leftScore: "\(scores[safe: 0] ?? 0)",
            rightScore: "\(scores[safe: 1] ?? 0)",
            leftDetail: String.localizedStringWithFormat(NSLocalizedString("sync_players_format", value: "共 %d 人", comment: ""), 3),
            rightDetail: nil,
            themeID: appearance.theme.rawValue,
            fontID: preference.font.rawValue,
            scoreMultiplier: preference.scoreMultiplier,
            nameMultiplier: preference.nameMultiplier,
            secondaryMultiplier: preference.secondaryMultiplier,
            finished: finish,
            revision: UInt64(three?.shots.count ?? rotation?.racks.count ?? 0)
        )
        let displayPlayers = (0..<3).map { seat in
            ScoreboardDisplayPlayer(
                id: "player_\(seat)",
                name: names[safe: seat] ?? "",
                score: scores[safe: seat] ?? 0,
                order: seat
            )
        }
        var value = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .multiGrid,
            orientation: mode == .rotation ? .landscape : .portrait,
            players: displayPlayers,
            sportState: rotation?.rotationDisplayFields ?? [
                "unoTargetScore": .integer(0),
                "unoRoundCount": .integer(0)
            ]
        )
        value.teams = displayPlayers.map {
            ScoreboardDisplayTeam(id: $0.id, name: $0.name, score: $0.score ?? 0, order: $0.order)
        }
        let multipliers = value.appearance.fontSizeMultipliers
        value.appearance = .init(snapshot: appearance, fontCode: preference.font.rawValue)
        value.appearance.fontSizeMultipliers = multipliers
        if finish {
            value.result = ScoreboardDisplayResult(
                ended: true,
                winnerID: winnerName.flatMap { name in
                    displayPlayers.first(where: { $0.name == name })?.id
                } ?? "draw",
                finalScores: Dictionary(uniqueKeysWithValues: displayPlayers.map {
                    ($0.id, ScoreboardDisplayFinalScore(score: $0.score ?? 0))
                })
            )
        }
        compact.externalState = value
        return compact
    }
}

private extension Array {
    subscript(safe index: Int, default defaultValue: Element) -> Element {
        indices.contains(index) ? self[index] : defaultValue
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
