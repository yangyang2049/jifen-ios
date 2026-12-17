import RecordCore
import PersistenceCore
import ScoreCore
import SwiftUI

/// 个人本机三人台球计分板：车轮战与三人黑八（分组五球 / 花色计分）。
struct ThreePoolScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    let initialSetup: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)?
    var onNavigationBack: (() -> Void)?

    @State private var mode: ThreePoolMode
    @State private var names: [String]
    @State private var rotation: RotationMatch?
    @State private var three: ThreeEightMatch?
    @State private var recordID: String
    @State private var startedAt: Date
    @State private var finishedAt: Date?
    @State private var showGameOver = false
    @State private var showFinishedRecordDetail = false
    @State private var showPersistenceError = false
    @State private var toastMessage: String?
    @State private var selectedGroup: Int?
    @State private var selectedSuit: Int?
    @State private var showFoulOptions = false
    @State private var foulDeduct = false
    @State private var foulFreeSuit: Int?
    @State private var pendingFoulReturn = false
    @State private var pendingTransfer = false
    @State private var appearance = ScoreboardAppearanceSnapshot.current(styleID: ScoreboardStyleID(gameType: .eightBall))
    @State private var typographySession = ScoreboardTypographySession(styleID: ScoreboardStyleID(gameType: .eightBall))
    @State private var restoredFromResume = false
    @State private var didPlayOpeningDrawSound = false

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
        var restoredFinishedAt: Date?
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

        _mode = State(initialValue: resolvedMode)
        _names = State(initialValue: resolvedNames)
        _rotation = State(initialValue: restoredRotation)
        _three = State(initialValue: restoredThree)
        _recordID = State(initialValue: resolvedRecordID)
        _startedAt = State(initialValue: resolvedStart)
        _finishedAt = State(initialValue: restoredFinishedAt)
        _showGameOver = State(initialValue: restoredFinishedAt != nil)
        _restoredFromResume = State(initialValue: resumedSession)
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(spacing: 16) {
                        if mode == .rotation {
                            rotationContent
                        } else {
                            threeContent
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }
            if let toastMessage {
                VStack {
                    Spacer()
                    Text(toastMessage)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.78))
                        .clipShape(Capsule())
                        .padding(.bottom, 24)
                }
                .allowsHitTesting(false)
            }
            if showGameOver {
                gameOverOverlay
            }
        }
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
        .onAppear {
            onSetupConsumed?()
            registerScoreboardSync()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            playOpeningDrawSoundIfNeeded()
        }
        .onDisappear {
            LocalScoreboardSyncCoordinator.shared.unregisterHost()
            stopDrawSound()
        }
        .alert(
            NSLocalizedString("common_places_save_failed", value: "保存失败", comment: ""),
            isPresented: $showPersistenceError
        ) {
            Button(NSLocalizedString("common_ok", value: "好", comment: ""), role: .cancel) {}
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                exit()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("back", value: "返回", comment: ""))

            VStack(alignment: .leading, spacing: 2) {
                Text(modeTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(playerNames.joined(separator: " · "))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            if finishedAt == nil {
                Button {
                    undoLast()
                } label: {
                    Text(NSLocalizedString("undo", value: "撤销", comment: ""))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(canUndo ? Theme.textPrimary : Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(Theme.dialogControlBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canUndo)
                Button {
                    finishMatch()
                } label: {
                    Text(NSLocalizedString("three_pool_finish", value: "结束比赛", comment: ""))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(canFinish ? Theme.primary : Theme.textSecondary.opacity(0.4))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canFinish)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var playerNames: [String] { names }

    private var modeTitle: String {
        switch mode {
        case .rotation:
            return NSLocalizedString("three_pool_rotation_title", value: "车轮战", comment: "")
        case .three:
            return NSLocalizedString("three_pool_three_title", value: "三人黑八", comment: "")
        case .race:
            return NSLocalizedString("three_pool_mode_race", value: "抢局", comment: "")
        }
    }

    private var canUndo: Bool {
        if finishedAt != nil { return false }
        switch mode {
        case .rotation: return !(rotation?.racks.isEmpty ?? true)
        case .three: return !(three?.shots.isEmpty ?? true)
        case .race: return false
        }
    }

    private var canFinish: Bool {
        guard finishedAt == nil else { return false }
        if mode == .rotation {
            return !(rotation?.racks.isEmpty ?? true)
        }
        return !(three?.shots.isEmpty ?? true)
    }

    private var currentScores: [Int] {
        if mode == .rotation {
            return rotation?.scores ?? [0, 0, 0]
        }
        guard let three, let totals = try? three.totals() else { return [0, 0, 0] }
        return totals
    }

    private var winnerName: String? {
        guard finishedAt != nil else { return nil }
        if mode == .rotation, let seat = rotation?.winnerSeat {
            return names.indices.contains(seat) ? names[seat] : nil
        }
        if mode == .three, let seat = three?.winnerSeat {
            return names.indices.contains(seat) ? names[seat] : nil
        }
        return nil
    }

    // MARK: - Rotation

    @ViewBuilder
    private var rotationContent: some View {
        let match = rotation ?? RotationMatch(id: recordID, start: Int64(startedAt.timeIntervalSince1970 * 1_000), names: names)
        let lineup = match.lineup
        let stats = match.stats
        scoreCards(scores: match.scores, stats: stats)
        infoPanel {
            HStack {
                Text(String(format: NSLocalizedString("three_pool_rack_format", value: "第 %d 局", comment: ""), match.number))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(String(format: NSLocalizedString("three_pool_rotation_bench_format", value: "轮休：%@", comment: ""), names[safe: lineup.bench] ?? ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(String(format: NSLocalizedString("three_pool_rotation_breaker_format", value: "开球：%@", comment: ""), names[safe: lineup.breaker] ?? ""))
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if match.between {
            let next = match.nextLineup()
            infoPanel {
                Text(NSLocalizedString("three_pool_rotation_awaiting", value: "局末确认", comment: ""))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                let active = next.active.compactMap { names[safe: $0] }
                Text(String(format: NSLocalizedString("three_pool_next_round", value: "下一局：%@", comment: ""), active.joined(separator: " vs ")))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(format: NSLocalizedString("three_pool_rotation_bench_format", value: "轮休：%@", comment: ""), names[safe: next.bench] ?? ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(format: NSLocalizedString("three_pool_rotation_breaker_format", value: "开球：%@", comment: ""), names[safe: next.breaker] ?? ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    rotation = (rotation ?? match).advance()
                    clearSelection()
                    persistRecord(finished: false)
                    publishSnapshot()
                } label: {
                    Text(NSLocalizedString("three_pool_rotation_next_round", value: "下一局", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        } else if finishedAt == nil {
            infoPanel {
                Text(NSLocalizedString("three_pool_rotation_pick_winner", value: "选择本局胜者", comment: ""))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 12) {
                    ForEach(lineup.active, id: \.self) { seat in
                        Button {
                            rotation = (rotation ?? match).win(seat: seat, now: nowMs())
                            clearSelection()
                            persistRecord(finished: false)
                            publishSnapshot()
                        } label: {
                            Text(String(format: NSLocalizedString("three_pool_rotation_winner_format", value: "%@ 胜", comment: ""), names[safe: seat] ?? ""))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(Theme.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Three-eight

    @ViewBuilder
    private var threeContent: some View {
        let match = three ?? ThreeEightMatch(id: recordID, start: Int64(startedAt.timeIntervalSince1970 * 1_000), names: names, rules: .standard)
        let rack = try? match.currentRack()
        let totals = (try? match.totals()) ?? [0, 0, 0]
        let between = (try? match.between()) ?? false
        scoreCards(scores: totals, stats: [], rack: rack, rules: match.rules)
        infoPanel {
            HStack {
                Text(String(format: NSLocalizedString("three_pool_rack_format", value: "第 %d 局", comment: ""), match.number))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(String(format: NSLocalizedString("three_pool_break_format", value: "开球：%@", comment: ""), names[safe: match.breaker] ?? ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            if let rack {
                if match.rules.five {
                    Text(String(format: NSLocalizedString("three_pool_five_rule_badge", value: "分组五球 · %@", comment: ""),
                                match.rules.randomGroups
                                ? NSLocalizedString("three_pool_random_groups", value: "随机分组", comment: "")
                                : NSLocalizedString("three_pool_assign_by_seat", value: "按顺序分组", comment: "")))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if rack.done {
                    Text(NSLocalizedString("three_pool_rack_complete", value: "本局完成", comment: ""))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.primary)
                }
            }
        }
        if between {
            nextRackPanel(match: match, rack: rack)
        } else if finishedAt == nil, let rack {
            actionsPanel(match: match, rack: rack)
        }
    }

    private func nextRackPanel(match: ThreeEightMatch, rack: ThreeRack?) -> some View {
        let suggested = (try? match.nextBreaker()) ?? 0
        let chosen = match.chosenNext ?? suggested
        return infoPanel {
            Text(NSLocalizedString("three_pool_between_banner", value: "本局结束，确认后进入下一局", comment: ""))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(NSLocalizedString("three_pool_choose_next", value: "指定下局开球", comment: ""))
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { seat in
                    let selected = chosen == seat
                    Button {
                        three = try? match.chooseNext(seat)
                        persistRecord(finished: false)
                        publishSnapshot()
                    } label: {
                        Text(names[safe: seat] ?? "")
                            .font(.system(size: 14, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(selected ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                if let next = try? match.advance() {
                    three = next
                    playDrawSoundIfNeeded(next)
                    clearSelection()
                    persistRecord(finished: false)
                    publishSnapshot()
                }
            } label: {
                Text(NSLocalizedString("three_pool_rotation_next_round", value: "下一局", comment: ""))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Theme.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func actionsPanel(match: ThreeEightMatch, rack: ThreeRack) -> some View {
        let active = rack.active
        let activeName = names[safe: active] ?? ""
        infoPanel {
            HStack(spacing: 8) {
                Circle().fill(Theme.primary).frame(width: 8, height: 8)
                Text(String(format: NSLocalizedString("three_pool_active_format", value: "轮到：%@", comment: ""), activeName))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if !match.rules.five {
                    Text(suitLabel(rack.groups[safe: active] ?? nil))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            if !match.rules.five, let kind = rack.clearanceKind, rack.clearanceBonus > 0 {
                Text(String(format: NSLocalizedString("three_pool_clearance_hint", value: "清台奖励 +%d 可用", comment: ""), rack.clearanceBonus))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if match.rules.five {
                fiveBallControls(match: match, rack: rack)
            } else {
                suitControls(match: match, rack: rack)
            }

            // 通用操作：未进 / 犯规 / 更正击球人
            HStack(spacing: 8) {
                actionButton(
                    NSLocalizedString("three_pool_shot_miss", value: "未进", comment: ""),
                    emphasized: false,
                    disabled: false
                ) {
                    shoot(match, kind: .miss, rack: rack)
                }
                actionButton(
                    NSLocalizedString("three_pool_shot_foul", value: "犯规", comment: ""),
                    emphasized: false,
                    disabled: false
                ) {
                    requestFoul(match: match, rack: rack)
                }
                actionButton(
                    NSLocalizedString("three_pool_shot_transfer", value: "更正击球人", comment: ""),
                    emphasized: false,
                    disabled: false
                ) {
                    pendingTransfer = true
                    pendingFoulReturn = false
                    showFoulOptions = false
                }
            }

            if pendingTransfer {
                inlineChoicePanel(
                    title: NSLocalizedString("three_pool_transfer_title", value: "更正为哪位击球人", comment: "")
                ) {
                    HStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { seat in
                            if seat != active {
                                choiceButton(names[safe: seat] ?? "", selected: false) {
                                    pendingTransfer = false
                                    shoot(match, kind: .transfer, seat: seat, rack: rack)
                                }
                            }
                        }
                    }
                }
            }
            if pendingFoulReturn {
                inlineChoicePanel(
                    title: NSLocalizedString("three_pool_foul_return_title", value: "选择退哪颗球", comment: "")
                ) {
                    let sunkBalls = rack.seatBalls(active).filter { $0 < 0 }.map { -$0 }
                    HStack(spacing: 8) {
                        ForEach(sunkBalls, id: \.self) { ball in
                            choiceButton("\(ball)", selected: false) {
                                pendingFoulReturn = false
                                shoot(match, kind: .foul, ball: ball, rack: rack)
                            }
                        }
                    }
                }
            }
            if showFoulOptions {
                inlineChoicePanel(
                    title: NSLocalizedString("three_pool_foul_title", value: "犯规处理", comment: "")
                ) {
                    if match.rules.five {
                        HStack(spacing: 8) {
                            choiceButton(NSLocalizedString("three_pool_foul_no_deduct", value: "只换手", comment: ""), selected: !foulDeduct) {
                                foulDeduct = false
                            }
                            choiceButton(NSLocalizedString("three_pool_return_ball", value: "退一球", comment: ""), selected: foulDeduct) {
                                foulDeduct = true
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        choiceButton(NSLocalizedString("three_pool_foul_free_suit_none", value: "不指定花色", comment: ""), selected: foulFreeSuit == nil) {
                            foulFreeSuit = nil
                        }
                        choiceButton(NSLocalizedString("three_pool_suit_solid", value: "全色", comment: ""), selected: foulFreeSuit == 0) {
                            foulFreeSuit = 0
                        }
                        choiceButton(NSLocalizedString("three_pool_suit_stripe", value: "花色", comment: ""), selected: foulFreeSuit == 1) {
                            foulFreeSuit = 1
                        }
                    }
                    actionButton(NSLocalizedString("confirm", value: "确认", comment: ""), emphasized: true, disabled: false) {
                        showFoulOptions = false
                        let options = ThreeFoulOptions(deduct: foulDeduct, freeSuit: foulFreeSuit)
                        shoot(match, kind: .foul, foul: options, rack: rack)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func fiveBallControls(match: ThreeEightMatch, rack: ThreeRack) -> some View {
        let active = rack.active
        let needsGroup = !match.rules.randomGroups && rack.groups[safe: active] == nil
        if needsGroup {
            Text(NSLocalizedString("three_pool_choose_group_title", value: "选择组别", comment: ""))
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { group in
                    choiceButton(String(format: NSLocalizedString("three_pool_group_format", value: "组 %d", comment: ""), group + 1),
                                 selected: selectedGroup == group) {
                        selectedGroup = group
                    }
                }
            }
        }
        if match.rules.randomGroups {
            let balls = rack.seatBalls(active)
            if !balls.isEmpty {
                Text(NSLocalizedString("three_pool_tap_ball_hint", value: "点击本方球号记进球", comment: ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(balls, id: \.self) { value in
                        if value > 0 {
                            Button {
                                shoot(match, kind: .pot, ball: value, rack: rack)
                            } label: {
                                ballChip(value, sunk: false)
                            }
                            .buttonStyle(.plain)
                            .disabled(!rack.canRecordPot)
                        } else {
                            ballChip(-value, sunk: true)
                        }
                    }
                }
            }
        } else {
            actionButton(
                NSLocalizedString("three_pool_shot_pot", value: "进球", comment: ""),
                emphasized: true,
                disabled: !rack.canRecordPot || (needsGroup && selectedGroup == nil)
            ) {
                shoot(match, kind: .pot, group: needsGroup ? selectedGroup : nil, rack: rack)
            }
        }
    }

    @ViewBuilder
    private func suitControls(match: ThreeEightMatch, rack: ThreeRack) -> some View {
        if rack.needsSuit {
            Text(NSLocalizedString("three_pool_choose_suit_title", value: "选择花色", comment: ""))
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                choiceButton(NSLocalizedString("three_pool_suit_solid", value: "全色", comment: ""), selected: selectedSuit == 0) {
                    selectedSuit = 0
                }
                choiceButton(NSLocalizedString("three_pool_suit_stripe", value: "花色", comment: ""), selected: selectedSuit == 1) {
                    selectedSuit = 1
                }
            }
        }
        HStack(spacing: 8) {
            actionButton(
                NSLocalizedString("three_pool_shot_pot", value: "进球", comment: ""),
                emphasized: true,
                disabled: !rack.canRecordPot || (rack.needsSuit && selectedSuit == nil)
            ) {
                shoot(match, kind: .pot, group: rack.needsSuit ? selectedSuit : nil, rack: rack)
            }
            let bonus = rack.clearanceBonus
            actionButton(
                String(format: NSLocalizedString("three_pool_priority_eight_format", value: "先手黑八 +%d", comment: ""), 2 + bonus),
                emphasized: false,
                disabled: !rack.canRecordEight
            ) {
                shoot(match, kind: .priorityEight, clearance: bonus, rack: rack)
            }
            actionButton(
                String(format: NSLocalizedString("three_pool_rotation_eight_format", value: "轮换黑八 +%d", comment: ""), 1 + bonus),
                emphasized: false,
                disabled: !rack.canRecordEight
            ) {
                shoot(match, kind: .rotationEight, clearance: bonus, rack: rack)
            }
        }
    }

    private func requestFoul(match: ThreeEightMatch, rack: ThreeRack) {
        pendingTransfer = false
        showFoulOptions = false
        pendingFoulReturn = false
        if match.rules.five {
            if match.rules.returnBall {
                let sunk = rack.seatBalls(rack.active).filter { $0 < 0 }
                if !sunk.isEmpty {
                    pendingFoulReturn = true
                    return
                }
            }
            shoot(match, kind: .foul, rack: rack)
        } else {
            foulDeduct = false
            foulFreeSuit = nil
            showFoulOptions = true
        }
    }

    // MARK: - Shared score cards

    @ViewBuilder
    private func scoreCards(
        scores: [Int],
        stats: [RotationStats],
        rack: ThreeRack? = nil,
        rules: ThreeEightRules? = nil
    ) -> some View {
        HStack(spacing: 10) {
            ForEach(0..<min(3, names.count), id: \.self) { seat in
                VStack(spacing: 6) {
                    Text(names[safe: seat] ?? "")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("\(scores[safe: seat] ?? 0)")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.primary)
                        .minimumScaleFactor(0.7)
                    if let rack, let rules {
                        if rules.five {
                            if let group = rack.groups[safe: seat] ?? nil {
                                Text(String(format: NSLocalizedString("three_pool_group_format", value: "组 %d", comment: ""), group + 1))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                            } else {
                                Text(String(format: NSLocalizedString("three_pool_points_format", value: "本局 %d 分", comment: ""), rack.scores[safe: seat] ?? 0))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        } else {
                            Text(suitLabel(rack.groups[safe: seat] ?? nil))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        if rack.places.contains(seat) {
                            Text(String(format: NSLocalizedString("three_pool_rank_format", value: "第 %d 名", comment: ""), (rack.rank(of: seat) ?? 0) + 1))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.primary)
                        }
                    } else if stats.indices.contains(seat) {
                        Text(String(format: NSLocalizedString("three_pool_stats_format", value: "%d胜 %d负", comment: ""),
                                    stats[seat].wins, stats[seat].losses))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func suitLabel(_ suit: Int?) -> String {
        switch suit {
        case 0: return NSLocalizedString("three_pool_suit_solid", value: "全色", comment: "")
        case 1: return NSLocalizedString("three_pool_suit_stripe", value: "花色", comment: "")
        default: return NSLocalizedString("three_pool_suit_unset", value: "未定色", comment: "")
        }
    }

    private func ballChip(_ value: Int, sunk: Bool) -> some View {
        Text("\(value)")
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(sunk ? Theme.textSecondary : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(sunk ? Theme.dialogControlBackground : Theme.primary.opacity(0.86))
            .clipShape(Circle())
            .opacity(sunk ? 0.55 : 1)
    }

    private func infoPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func inlineChoicePanel<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.dialogControlBackground.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func actionButton(
        _ title: String,
        emphasized: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: emphasized ? .semibold : .medium))
                .foregroundStyle(emphasized ? Color.white : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(emphasized ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .opacity(disabled ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func choiceButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private var gameOverOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                Text(winnerName.map {
                    String(format: NSLocalizedString("three_pool_winner_format", value: "%@ 获胜", comment: ""), $0)
                } ?? NSLocalizedString("three_pool_match_finished", value: "比赛结束", comment: ""))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: 12) {
                    ForEach(0..<min(3, names.count), id: \.self) { seat in
                        VStack(spacing: 4) {
                            Text(names[safe: seat] ?? "")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                            Text("\(currentScores[safe: seat] ?? 0)")
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.primary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Button {
                    showGameOver = false
                    saveRecord(finished: true)
                    showFinishedRecordDetail = true
                } label: {
                    Text(NSLocalizedString("three_pool_view_records", value: "查看记录", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                HStack(spacing: 10) {
                    Button {
                        startNewMatch()
                    } label: {
                        Text(NSLocalizedString("three_pool_play_again", value: "再来一场", comment: ""))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    Button {
                        ScoreboardShareSupport.present(text: shareText)
                    } label: {
                        Text(NSLocalizedString("share", value: "分享", comment: ""))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    Button {
                        exit()
                    } label: {
                        Text(NSLocalizedString("exit", value: "退出", comment: ""))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .frame(maxWidth: 340)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
    }

    private var shareText: String {
        let scores = currentScores.prefix(3).map(String.init).joined(separator: " - ")
        return "\(modeTitle): \(names.prefix(3).joined(separator: " / "))  \(scores)"
    }

    // MARK: - Operations

    private func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    private func clearSelection() {
        selectedGroup = nil
        selectedSuit = nil
        showFoulOptions = false
        pendingFoulReturn = false
        pendingTransfer = false
    }

    private func shoot(
        _ match: ThreeEightMatch,
        kind: ThreeShot,
        seat: Int? = nil,
        group: Int? = nil,
        clearance: Int = 0,
        foul: ThreeFoulOptions? = nil,
        ball: Int? = nil,
        rack: ThreeRack
    ) {
        guard let next = try? match.shoot(
            kind: kind,
            seat: seat,
            group: group,
            now: nowMs(),
            clearance: clearance,
            foul: foul,
            ball: ball
        ), next != match else {
            return
        }
        three = next
        clearSelection()
        persistRecord(finished: false)
        publishSnapshot()
        if (try? next.between()) == true {
            toast(NSLocalizedString("three_pool_rack_complete", value: "本局完成", comment: ""))
        }
    }

    private func undoLast() {
        guard finishedAt == nil else { return }
        if mode == .rotation, let match = rotation {
            rotation = match.undo()
        } else if mode == .three, let match = three {
            three = match.undo()
        }
        clearSelection()
        persistRecord(finished: false)
        publishSnapshot()
    }

    private func finishMatch() {
        guard canFinish else { return }
        let now = Date()
        finishedAt = now
        if mode == .rotation, let match = rotation {
            rotation = match.finish(now: Int64(now.timeIntervalSince1970 * 1_000))
        } else if mode == .three, let match = three {
            three = try? match.finish(now: Int64(now.timeIntervalSince1970 * 1_000))
        }
        clearSelection()
        saveRecord(finished: true)
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        showGameOver = true
    }

    private func startNewMatch() {
        let now = Date()
        let startMs = Int64(now.timeIntervalSince1970 * 1_000)
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.eightBall.canonicalScoreboardIdentifier)
        startedAt = now
        finishedAt = nil
        showGameOver = false
        clearSelection()
        if mode == .rotation {
            let rules = rotation?.rules ?? .standard
            rotation = RotationMatch(id: recordID, start: startMs, names: names, rules: rules)
        } else {
            let rules = three?.rules ?? .standard
            three = ThreeEightMatch(id: recordID, start: startMs, names: names, rules: rules)
            if let match = three { playDrawSoundIfNeeded(match) }
        }
        publishSnapshot()
    }

    // MARK: - Draw sound

    /// 抽球开球音效，与鸿蒙 `SoundType.POOL_BREAK` 同一份资源。
    /// 素材：Pool_Table_Break.WAV by AmberdeMeillon (CC0)，混合了合成的抽球与落位声。
    /// https://freesound.org/people/AmberdeMeillon/sounds/443052/
    private static let drawSoundName = "pool_break"

    /// 只有随机分组五球会抽球；续赛恢复、撤销和按顺序分组都不播。
    private func playDrawSoundIfNeeded(_ match: ThreeEightMatch) {
        guard match.draws != nil else { return }
        SoundManager.shared.playSound(Self.drawSoundName)
    }

    private func playOpeningDrawSoundIfNeeded() {
        guard !restoredFromResume, !didPlayOpeningDrawSound, mode == .three, let match = three else { return }
        didPlayOpeningDrawSound = true
        playDrawSoundIfNeeded(match)
    }

    private func stopDrawSound() {
        SoundManager.shared.stopIfPlaying([Self.drawSoundName])
    }

    private func exit() {
        persistRecord(finished: finishedAt != nil)
        if finishedAt == nil,
           !ThreePoolDraftPolicy.hasProgress(mode: mode, rotation: rotation, three: three),
           let sessionID = ManualResumeSessionStore.sessionID(for: recordID) {
            Task { try? await ResumeSessionRepository().remove(sessionId: sessionID) }
        }
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    private func toast(_ message: String) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toastMessage == message { toastMessage = nil }
        }
    }

    // MARK: - Persistence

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

    private func persistRecord(finished: Bool) {
        saveRecord(finished: finished)
    }

    private func saveRecord(finished: Bool) {
        let hasProgress = ThreePoolDraftPolicy.hasProgress(mode: mode, rotation: rotation, three: three)
        let isFinished = finished || finishedAt != nil
        guard hasProgress || isFinished else { return }
        guard let record = makeRecord(finished: isFinished) else { return }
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
            orientation: .portrait,
            players: displayPlayers,
            sportState: [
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
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
