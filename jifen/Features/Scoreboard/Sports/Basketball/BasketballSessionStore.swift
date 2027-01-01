import Foundation
import Observation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore

@MainActor
@Observable
final class BasketballSessionStore {
    private typealias ResumeBundle = ScoreSessionResumeBundle<BasketballMatchState, BasketballMatchEvent, BasketballMatchIntent>
    private static let clockStartedFlag = "basketballClockStarted"

    @ObservationIgnored private var machine: ScoreSessionMachine<BasketballMatchReducer>
    private let resumeRepository: ResumeSessionRepository
    @ObservationIgnored private var clockEnabled = false
    private var clockTask: Task<Void, Never>?
    private var recordContext: ScoreSessionRecordContext
    @ObservationIgnored private var persistenceTask: Task<Void, Never>?
    private var hasPersistedFinishedRecord = false
    /// 统一结束弹窗选择「提前结束并保存」时为 true：终场记录标 endedEarly 且不判胜者。
    private(set) var earlyFinishRequested = false
    @ObservationIgnored private var suppressPersistence = false
    /// 是否存在真实进展（得分、计时、节次、暂停或操作流水）。
    var hasMatchProgress: Bool {
        !recordContext.detailedActions.isEmpty
            || state.leftScore > 0 || state.rightScore > 0
            || state.currentPeriod > 1 || state.periodEnded
            || state.overtimeStartScore > 0
            || state.timeoutActiveSide != nil
            || state.shotTimeElapsedMs > 0
            || basketballClockStarted
    }
    func requestEarlyFinish() { earlyFinishRequested = true }
    func clearEarlyFinishRequest() { earlyFinishRequested = false }
    /// 结束并丢弃前调用：阻止后续排队写入，并等待在途写入结束。
    func prepareForDiscard() async {
        suppressPersistence = true
        let pending = persistenceTask
        _ = await pending?.value
    }

    /// 丢弃草稿失败后恢复持久化，避免后续计分与退出不再落盘。
    func cancelDiscardPreparation() {
        suppressPersistence = false
    }
    private var gameClockAnchor: ContinuousClock.Instant?
    private var timeoutClockAnchor: ContinuousClock.Instant?

    private(set) var state: BasketballMatchState
    /// 协同计分模式：由房间快照驱动，不写本地草稿/记录。
    @ObservationIgnored var collaborativeMode = false
    /// 协作端当前是否可写（房主授权后为 true）。只读时所有计分入口在此统一拦截。
    @ObservationIgnored var collaborativeWritable = true
    /// 本地接受的共享操作（非 tick）回调，由协作桥接提交到服务端。
    @ObservationIgnored var collaborativeObserver: ((BasketballMatchState, BasketballMatchIntent) -> Void)?
    private(set) var mainClockExpirationCount = 0
    private(set) var basketballClockStarted: Bool
    var actionTimeline: [DetailedScoreAction] { recordContext.detailedActions }
    let sessionId: UUID
    let startedAt: Date

    /// HOS-aligned screen placement derived from engine `sidesSwapped`.
    var teamScreenLayout: TeamScreenLayout {
        TeamScreenLayout(sidesSwapped: state.sidesSwapped)
    }

    func teamID(onScreen side: MatchSide) -> TeamID {
        teamScreenLayout.teamID(on: side)
    }

    func geometricSide(for team: TeamID) -> MatchSide {
        TeamScreenLayout.identityEngineSide(for: team)
    }

    convenience init(
        leftName: String,
        rightName: String,
        gameMode: BasketballGameMode = .fiveVFive,
        ruleSet: BasketballRuleSet = .fiba,
        periodDurationSeconds: Int? = nil,
        overtimeDurationSeconds: Int? = nil,
        resumeRepository: ResumeSessionRepository? = nil
    ) {
        var initial = BasketballMatchEngine.initial(
            leftName: leftName,
            rightName: rightName,
            gameMode: gameMode,
            ruleSet: ruleSet,
            periodDurationSeconds: periodDurationSeconds,
            overtimeDurationSeconds: overtimeDurationSeconds
        )
        #if DEBUG
        if MarketingScreenshotFixture.isRequested("basketball") {
            initial.leftScore = 71
            initial.rightScore = 68
            initial.currentPeriod = 4
            initial.gameTimeSeconds = 580
            initial.shotTimeSeconds = 4
        }
        #endif
        let gameType: ScoreCore.GameType = gameMode == .threeXThree ? .threeBasketball : .basketball
        let session = ScoreSession<BasketballMatchState, BasketballMatchEvent>(
            gameType: gameType,
            ruleFamily: .s2,
            reducerType: ScoreboardKernelRegistry.descriptor(for: gameType).reducerType,
            state: initial,
            participants: [
                .init(id: TeamID.team0.rawValue, name: initial.leftName, role: "team"),
                .init(id: TeamID.team1.rawValue, name: initial.rightName, role: "team")
            ],
            metadata: .init(extras: ["startedAtEpochMilliseconds": String(Int64(Date().timeIntervalSince1970 * 1_000))])
        )
        self.init(session: session, resumeRepository: resumeRepository)
    }

    private init(
        session: ScoreSession<BasketballMatchState, BasketballMatchEvent>,
        resumeRepository: ResumeSessionRepository? = nil
    ) {
        sessionId = session.sessionId
        let startedMilliseconds = session.metadata.extras["startedAtEpochMilliseconds"].flatMap(Int64.init)
        startedAt = startedMilliseconds.map { Date(timeIntervalSince1970: TimeInterval($0) / 1_000) } ?? Date()
        machine = ScoreSessionMachine(
            seedSession: session,
            reducer: BasketballMatchReducer(),
            shouldFinish: { _, state in state.finished }
        )
        self.resumeRepository = resumeRepository ?? ResumeSessionRepository()
        state = session.state
        let restoredActions = ScoreboardRecordManager.shared
            .getRecordById(session.sessionId.uuidString)?.detailedActions ?? []
        var initialContext = ScoreSessionRecordContext(
            detailedActions: restoredActions,
            actionCount: restoredActions.count
        )
        initialContext.presentationFlags[Self.clockStartedFlag] = false
        initialContext.basketballClockTicks = 0
        recordContext = initialContext
        basketballClockStarted = false
    }

    private init(resumeBundle: ResumeBundle) {
        let session = resumeBundle.currentSession
        sessionId = session.sessionId
        let startedMilliseconds = session.metadata.extras["startedAtEpochMilliseconds"].flatMap(Int64.init)
        startedAt = startedMilliseconds.map { Date(timeIntervalSince1970: TimeInterval($0) / 1_000) } ?? Date()
        machine = ScoreSessionMachine(
            resumeBundle: resumeBundle,
            reducer: BasketballMatchReducer(),
            shouldFinish: { _, state in state.finished }
        )
        resumeRepository = ResumeSessionRepository()
        state = session.state
        var restoredContext: ScoreSessionRecordContext
        if let decoded = ScoreSessionRecordContext.decode(resumeBundle.auxiliaryPayload) {
            restoredContext = decoded
        } else {
            let restoredActions = ScoreboardRecordManager.shared
                .getRecordById(session.sessionId.uuidString)?.detailedActions ?? []
            restoredContext = ScoreSessionRecordContext(
                detailedActions: restoredActions,
                actionCount: restoredActions.count
            )
        }
        let restoredClockStarted = restoredContext.presentationFlags[Self.clockStartedFlag]
            ?? Self.inferLegacyClockStarted(from: session.state)
        restoredContext.presentationFlags[Self.clockStartedFlag] = restoredClockStarted
        if restoredContext.basketballClockTicks == nil {
            restoredContext.basketballClockTicks = Self.countClockTicks(in: session.events)
        }
        if let gaps = restoredContext.backgroundGaps, !gaps.isEmpty {
            PlaySessionTracker.shared.restoreBackgroundGaps(recordID: session.sessionId.uuidString, gaps: gaps)
        }
        recordContext = restoredContext
        basketballClockStarted = restoredClockStarted
    }

    convenience init?(restoring sessionId: UUID) {
        guard let bundle = ScoreSessionPersistenceSupport.loadLiveResumeBundle(
            sessionId: sessionId,
            as: ResumeBundle.self
        ) else {
            return nil
        }
        self.init(resumeBundle: bundle)
    }

    /// 从协作房间的篮球检查点创建计分板（不写本地草稿）。
    convenience init?(collaborative incoming: BasketballProjectCheckpoint, gameType: String, at now: Int64) {
        let checkpoint = incoming.advanced(to: now)
        let remainder = max(0, min(999, now - max(0, checkpoint.anchorEpochMs)))
        guard gameType == "basketball" || gameType == "three_basketball" else { return nil }
        let resolved: ScoreCore.GameType = gameType == "three_basketball" ? .threeBasketball : .basketball
        let descriptor = ScoreboardKernelRegistry.descriptor(for: resolved)
        let participants: [SessionParticipant] = [
            .init(id: TeamID.team0.rawValue, name: checkpoint.state.leftName, role: "team"),
            .init(id: TeamID.team1.rawValue, name: checkpoint.state.rightName, role: "team")
        ]
        let session = ScoreSession<BasketballMatchState, BasketballMatchEvent>(
            gameType: resolved,
            ruleFamily: .s2,
            reducerType: descriptor.reducerType,
            state: checkpoint.state,
            participants: participants,
            metadata: .init(extras: [
                "startedAtEpochMilliseconds": String(Int64(Date().timeIntervalSince1970 * 1_000))
            ])
        )
        self.init(session: session, resumeRepository: nil)
        collaborativeMode = true
        basketballClockStarted = checkpoint.clockStarted
        gameClockAnchor = checkpoint.state.gameRunning ? ContinuousClock.now : nil
        timeoutClockAnchor = checkpoint.state.timeoutActiveSide != nil ? ContinuousClock.now - Duration.milliseconds(remainder) : nil
    }

    /// 用服务端权威检查点替换本地状态（不进入撤销栈、不落本地记录）。
    func applyCollaborativeCheckpoint(_ incoming: BasketballProjectCheckpoint, at now: Int64) {
        let checkpoint = incoming.advanced(to: now)
        let remainder = max(0, min(999, now - max(0, checkpoint.anchorEpochMs)))
        let current = machine.currentSession
        let participants: [SessionParticipant] = [
            .init(id: TeamID.team0.rawValue, name: checkpoint.state.leftName, role: "team"),
            .init(id: TeamID.team1.rawValue, name: checkpoint.state.rightName, role: "team")
        ]
        let next = ScoreSession<BasketballMatchState, BasketballMatchEvent>(
            sessionId: current.sessionId,
            gameType: current.gameType,
            ruleFamily: current.ruleFamily,
            reducerType: current.reducerType,
            version: current.version &+ 1,
            state: checkpoint.state,
            events: [],
            status: current.status,
            participants: participants,
            metadata: current.metadata
        )
        machine = ScoreSessionMachine(
            seedSession: next,
            reducer: BasketballMatchReducer(),
            shouldFinish: { _, state in state.finished }
        )
        state = checkpoint.state
        basketballClockStarted = checkpoint.clockStarted
        gameClockAnchor = checkpoint.state.gameRunning ? ContinuousClock.now : nil
        timeoutClockAnchor = checkpoint.state.timeoutActiveSide != nil ? ContinuousClock.now - Duration.milliseconds(remainder) : nil
        recordContext.presentationFlags[Self.clockStartedFlag] = checkpoint.clockStarted
        updateClockTaskState()
    }

    func makeFreshMatchStore() -> BasketballSessionStore {
        BasketballSessionStore(
            leftName: state.leftName,
            rightName: state.rightName,
            gameMode: state.gameMode,
            ruleSet: state.ruleSet,
            periodDurationSeconds: state.periodDurationSeconds,
            overtimeDurationSeconds: state.overtimeDurationSeconds,
            resumeRepository: resumeRepository
        )
    }

    func send(_ intent: BasketballMatchIntent, recordsUndo: Bool = true) {
        if collaborativeMode, !collaborativeWritable { return }
        if !intent.isBasketballClockTick {
            refreshClockFromAnchor()
        }
        if apply(intent, recordsUndo: recordsUndo) {
            enqueuePersistence()
            if collaborativeMode, !intent.isBasketballClockTick {
                collaborativeObserver?(state, intent)
            }
        }
    }

    private func apply(
        _ intent: BasketballMatchIntent,
        recordsUndo: Bool,
        at now: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> Bool {
        let result = if recordsUndo {
            machine.dispatch(actorId: "phone", intent: intent, at: now)
        } else {
            machine.dispatchNonUndoable(actorId: "phone", intent: intent, at: now)
        }
        guard case .accepted(let session, _) = result else { return false }
        let mainClockExpired = Self.mainClockExpires(from: state, with: intent)
        if mainClockExpired {
            mainClockExpirationCount += 1
        }
        if state.finished, session.status == .live {
            recordContext.reopenedResumeID = UUID()
        }
        let previousGameSeconds = state.gameTimeSeconds
        state = session.state
        synchronizeClockAnchors()
        if recordsUndo {
            recordContext.pushUndoCheckpoint()
        }
        updateClockStarted(after: intent, acceptedState: session.state)
        if intent.isBasketballClockTick, intent != .tickTimeout {
            let ticks = max(0, previousGameSeconds - state.gameTimeSeconds)
            recordContext.basketballClockTicks = (recordContext.basketballClockTicks ?? 0) + ticks
        }
        if !intent.isBasketballClockTick {
            append(intent: intent, at: now, state: session.state)
        } else if mainClockExpired {
            appendPeriodBoundary(at: now)
        }
        synchronizeParticipants(for: session.state)
        return true
    }

    // Detect expiration before the reducer stops the clock or changes the phase.
    static func mainClockExpires(from state: BasketballMatchState, with intent: BasketballMatchIntent) -> Bool {
        let elapsed: Int
        switch intent {
        case .tickClock: elapsed = 1_000
        case .advanceClock(let milliseconds): elapsed = milliseconds
        default: return false
        }
        return state.gameRunning && state.gameTimeMs > 0 && elapsed >= state.gameTimeMs
            && !state.periodEnded && !state.finished
            && !(state.gameMode == .threeXThree && state.isOvertime)
    }

    func undo(completion: ((Bool) -> Void)? = nil) {
        if collaborativeMode, !collaborativeWritable { completion?(false); return }
        refreshClockFromAnchor()
        let intent = machine.intentTimeline().last?.intent
        let preservesTiming = intent.map(BasketballMatchEngine.preservesTimingOnUndo) ?? false
        let clockTicksBeforeUndo = recordContext.basketballClockTicks
        let hadStartedClock = basketballClockStarted
        let wasFinished = state.finished
        let latestPeriodBoundary = recordContext.detailedActions.last { $0.operationCode == "basketball_period_end" }
        guard machine.undo(actorId: "phone", mergingState: { before, current in
            if preservesTiming {
                return BasketballMatchEngine.mergeUndoTiming(before, current)
            }
            return BasketballMatchEngine.mergeUndoConfiguration(before, current)
        }) else {
            completion?(false)
            return
        }
        let session = machine.currentSession
        state = session.state
        synchronizeClockAnchors()
        synchronizeParticipants(for: session.state)
        if !recordContext.restoreLastUndoCheckpoint() {
            // Older snapshots have the event stream, but no record checkpoint.
            rebuildRecordContext(from: session.events)
        }
        if preservesTiming {
            recordContext.basketballClockTicks = clockTicksBeforeUndo
            if (state.periodEnded || state.finished), let boundaryAt = latestPeriodBoundary?.epochMilliseconds {
                appendPeriodBoundary(at: boundaryAt)
            }
        } else if recordContext.basketballClockTicks == nil {
            recordContext.basketballClockTicks = Self.countClockTicks(in: session.events)
        }
        let restoredClockStarted = recordContext.presentationFlags[Self.clockStartedFlag]
            ?? Self.inferLegacyClockStarted(from: session.state)
        if wasFinished, session.status == .live {
            recordContext.reopenedResumeID = UUID()
        }
        basketballClockStarted = restoredClockStarted || (preservesTiming && hadStartedClock)
        recordContext.presentationFlags[Self.clockStartedFlag] = basketballClockStarted
        enqueuePersistence()
        completion?(true)
    }

    var needsLiveClockTick: Bool {
        (state.timeoutActiveSide != nil && state.timeoutRemainingSeconds > 0)
            || (state.gameRunning && !state.finished && !state.periodEnded)
    }

    var isClockLoopRunning: Bool { clockTask != nil }

    func startClock() {
        clockEnabled = true
        synchronizeClockAnchors()
        refreshClockFromAnchor(force: true)
        updateClockTaskState()
    }

    func stopClock() {
        clockEnabled = false
        refreshClockFromAnchor()
        clockTask?.cancel()
        clockTask = nil
    }

    private func updateClockTaskState() {
        guard clockEnabled, needsLiveClockTick else {
            clockTask?.cancel()
            clockTask = nil
            return
        }
        guard clockTask == nil else { return }
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
                guard let self else { return }
                self.refreshClockFromAnchor(force: false)
                if !self.clockEnabled || !self.needsLiveClockTick {
                    self.clockTask = nil
                    return
                }
            }
        }
    }

    /// A normal foul creates a dead ball in Android 3.1: both clocks stop,
    /// while the current shot-clock value is preserved. Edit corrections use
    /// the raw intent and therefore do not disturb the live clocks.
    func addFoul(_ side: MatchSide, stopClocks: Bool = true) {
        if collaborativeMode, !collaborativeWritable { return }
        let shouldStop = stopClocks && (state.gameRunning || state.shotRunning)
        send(.addFoul(side: side))
        if shouldStop {
            send(.setClockRunning(false), recordsUndo: false)
        }
    }

    func persistSnapshot(completion: ((Bool) -> Void)? = nil) {
        refreshClockFromAnchor()
        enqueuePersistence(completion: completion, forceFailurePresentation: true)
    }

    func flush(completion: @escaping () -> Void) {
        refreshClockFromAnchor()
        let pending = persistenceTask
        Task {
            _ = await pending?.value
            completion()
        }
    }

    func roomInvitationCheckpoint(at wallTime: Int64) -> BasketballProjectCheckpoint {
        let now = ContinuousClock.now
        refreshClockFromAnchor(at: now, wallClockMilliseconds: wallTime)
        let runningAnchor = state.timeoutActiveSide != nil ? timeoutClockAnchor : gameClockAnchor
        let remainder: Int64 = runningAnchor.map { anchor in
            let elapsed = anchor.duration(to: now).components
            return max(0, elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000)
        } ?? 0
        return BasketballProjectCheckpoint(state: state, anchorEpochMs: max(0, wallTime - remainder),
                                           clockStarted: basketballClockStarted)
    }

    func refreshClockFromAnchor(
        at now: ContinuousClock.Instant = ContinuousClock.now,
        wallClockMilliseconds: Int64 = Int64(Date().timeIntervalSince1970 * 1_000),
        force: Bool = true
    ) {
        if state.timeoutActiveSide != nil, state.timeoutRemainingSeconds > 0 {
            gameClockAnchor = nil
            let anchor = timeoutClockAnchor ?? now
            let elapsed = anchor.duration(to: now)
            let ticks = min(6_000, max(0, Int(elapsed.components.seconds)))
            timeoutClockAnchor = anchor.advanced(by: .seconds(ticks))
            catchUpClock(.tickTimeout, ticks: ticks, elapsed: elapsed, at: wallClockMilliseconds)
            return
        }

        timeoutClockAnchor = nil
        guard state.gameRunning else {
            gameClockAnchor = nil
            return
        }
        let anchor = gameClockAnchor ?? now
        let elapsed = anchor.duration(to: now).components
        let milliseconds = Int(elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000)
        guard milliseconds > 0 else { return }
        if !force {
            let gameChanged = BasketballClockDisplay.units(state.gameTimeMs, threshold: 60)
                != BasketballClockDisplay.units(state.gameTimeMs - milliseconds, threshold: 60)
            let shotChanged = state.shotRunning && BasketballClockDisplay.units(state.shotTimeMs, threshold: 5)
                != BasketballClockDisplay.units(state.shotTimeMs - milliseconds, threshold: 5)
            guard gameChanged || shotChanged else { return }
        }
        gameClockAnchor = anchor.advanced(by: .milliseconds(milliseconds))
        let previous = state
        // When resuming after the buzzer, timestamp the boundary at clock expiry.
        let expiredBy = state.gameMode == .threeXThree && state.isOvertime
            ? 0 : max(0, milliseconds - state.gameTimeMs)
        let eventTime = wallClockMilliseconds - Int64(expiredBy)
        if apply(.advanceClock(milliseconds: milliseconds), recordsUndo: false, at: eventTime),
           previous.gameTimeSeconds != state.gameTimeSeconds || previous.shotTimeSeconds != state.shotTimeSeconds {
            enqueuePersistence()
        }
    }

    private func catchUpClock(_ intent: BasketballMatchIntent, ticks: Int, elapsed: Duration, at now: Int64) {
        guard ticks > 0 else { return }
        let components = elapsed.components
        let elapsedMilliseconds = components.seconds * 1_000 + components.attoseconds / 1_000_000_000_000_000
        var changed = false
        for second in 1...ticks {
            let tickTime = now - elapsedMilliseconds + Int64(second) * 1_000
            guard apply(intent, recordsUndo: false, at: tickTime) else { break }
            changed = true
        }
        // Catch-up is a single recovery update, even if the final tick ends the match.
        if changed { enqueuePersistence() }
    }

    private func synchronizeClockAnchors() {
        let now = ContinuousClock.now
        if state.timeoutActiveSide != nil, state.timeoutRemainingSeconds > 0 {
            timeoutClockAnchor = timeoutClockAnchor ?? now
            gameClockAnchor = nil
        } else {
            timeoutClockAnchor = nil
            gameClockAnchor = state.gameRunning ? (gameClockAnchor ?? now) : nil
        }
        updateClockTaskState()
    }

    private func synchronizeParticipants(for state: BasketballMatchState) {
        let participants: [SessionParticipant] = [
            .init(id: TeamID.team0.rawValue, name: state.leftName, role: "team"),
            .init(id: TeamID.team1.rawValue, name: state.rightName, role: "team")
        ]
        guard machine.currentSession.participants != participants else { return }
        machine.updateParticipants(participants)
    }

    private func append(intent: BasketballMatchIntent, at milliseconds: Int64, state: BasketballMatchState) {
        let overtimeCount = Self.completedOvertimeTransitions(in: recordContext.detailedActions)
        guard let action = Self.detailedAction(
            intent: intent,
            at: milliseconds,
            state: state,
            priorOvertimeTransitions: overtimeCount
        ) else {
            return
        }
        recordContext.detailedActions.append(action)
        recordContext.actionCount = recordContext.detailedActions.count
    }

    private static func completedOvertimeTransitions(in actions: [DetailedScoreAction]) -> Int {
        var count = 0
        for action in actions {
            if action.type == .reset {
                count = 0
            } else if action.type == .periodFinished, action.operationCode == "overtime" {
                count += 1
            }
        }
        return count
    }

    private static func detailedAction(
        intent: BasketballMatchIntent,
        at milliseconds: Int64,
        state: BasketballMatchState,
        priorOvertimeTransitions: Int
    ) -> DetailedScoreAction? {
        let action: DetailedScoreAction
        let gameTimeSeconds = state.gameTimeSeconds
        // 节次字段被夹在 1...4；加时赛按进入加时次数记为 5（OT1）、6（OT2）…，复盘可独立成节。
        let periodNumber: Int = state.isOvertime
            ? (4 + max(1, priorOvertimeTransitions))
            : state.currentPeriod
        switch intent {
        case .addPoints(let side, let points, _):
            action = .init(type: .scoreChanged, epochMilliseconds: milliseconds, team: side == .left ? .team1 : .team2, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, scoreChange: points, operationCode: "basketball_score_\(points)")
        case .adjustScore(let side, let delta):
            action = .init(type: .scoreChanged, epochMilliseconds: milliseconds, team: side == .left ? .team1 : .team2, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, scoreChange: delta, operationCode: "score_adjust")
        case .addFoul(let side), .removeFoul(let side):
            action = .init(type: .foul, epochMilliseconds: milliseconds, team: side == .left ? .team1 : .team2, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, operationCode: String(describing: intent))
        case .useTimeout(let side):
            action = .init(type: .timeout, epochMilliseconds: milliseconds, team: side == .left ? .team1 : .team2, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, operationCode: "timeout")
        case .endTimeout:
            action = .init(type: .timeout, epochMilliseconds: milliseconds, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, operationCode: "timeout_end")
        case .advanceToNextPeriod, .enterOvertime:
            // 记录“刚结束的一节”：Q4 -> OT1 记第 4 节结束，OT1 -> OT2 记第 5 节结束。
            let finishedPeriod: Int = state.isOvertime
                ? (4 + priorOvertimeTransitions)
                : max(1, state.currentPeriod - 1)
            action = .init(type: .periodFinished, epochMilliseconds: milliseconds, scores: [state.leftScore, state.rightScore], periodNumber: finishedPeriod, gameTimeSeconds: gameTimeSeconds, operationCode: state.isOvertime ? "overtime" : "period_finished")
        case .exchangeSides:
            action = .init(type: .sideChanged, epochMilliseconds: milliseconds, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, operationCode: "exchange_sides")
        case .reset:
            action = .init(type: .reset, epochMilliseconds: milliseconds, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, operationCode: "reset")
        case .finish:
            action = .init(type: .matchFinished, epochMilliseconds: milliseconds, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, winner: state.leftScore == state.rightScore ? nil : (state.leftScore > state.rightScore ? .team1 : .team2), operationCode: "finish")
        case .tickClock, .advanceClock, .tickTimeout, .setTiming:
            return nil
        default:
            action = .init(type: .stateChanged, epochMilliseconds: milliseconds, scores: [state.leftScore, state.rightScore], periodNumber: periodNumber, gameTimeSeconds: gameTimeSeconds, operationCode: String(describing: intent))
        }
        return action
    }

    private func appendPeriodBoundary(at milliseconds: Int64) {
        let overtimeCount = Self.completedOvertimeTransitions(in: recordContext.detailedActions)
        guard let boundary = Self.recordPeriodBoundary(
            at: milliseconds, state: state, priorOvertimeTransitions: overtimeCount
        ), !recordContext.detailedActions.contains(where: {
            $0.operationCode == "basketball_period_end" && $0.epochMilliseconds == milliseconds
                && $0.periodNumber == boundary.periodNumber
        }) else { return }
        recordContext.detailedActions.append(boundary)
        recordContext.actionCount = recordContext.detailedActions.count
    }

    private static func recordPeriodBoundary(
        at milliseconds: Int64,
        state: BasketballMatchState,
        priorOvertimeTransitions: Int
    ) -> DetailedScoreAction? {
        guard state.gameMode == .fiveVFive else { return nil }
        let periodNumber = state.isOvertime ? (4 + max(1, priorOvertimeTransitions)) : state.currentPeriod
        return .init(type: .stateChanged, epochMilliseconds: milliseconds,
                     scores: [state.leftScore, state.rightScore], periodNumber: periodNumber,
                     operationCode: "basketball_period_end")
    }

    private func rebuildRecordContext(from events: [BasketballMatchEvent]) {
        let presentationFlags = recordContext.presentationFlags
        var actions: [DetailedScoreAction] = []
        var overtimeCount = 0
        for event in events {
            guard case .stateChanged(let at, let intent, let before, let after) = event else {
                continue
            }
            let action: DetailedScoreAction?
            if Self.mainClockExpires(from: before, with: intent) {
                action = Self.recordPeriodBoundary(at: at, state: after, priorOvertimeTransitions: overtimeCount)
            } else {
                action = Self.detailedAction(intent: intent, at: at, state: after, priorOvertimeTransitions: overtimeCount)
            }
            if let action {
                actions.append(action)
                if action.type == .reset {
                    overtimeCount = 0
                } else if action.type == .periodFinished, action.operationCode == "overtime" {
                    overtimeCount += 1
                }
            }
        }
        recordContext = ScoreSessionRecordContext(
            detailedActions: actions,
            actionCount: actions.count,
            presentationFlags: presentationFlags,
            reopenedResumeID: recordContext.reopenedResumeID
        )
    }

    private static func countClockTicks(in events: [BasketballMatchEvent]) -> Int {
        events.count { event in
            if case .stateChanged(_, .tickClock, _, _) = event { return true }
            return false
        }
    }

    private func updateClockStarted(
        after intent: BasketballMatchIntent,
        acceptedState: BasketballMatchState
    ) {
        switch intent {
        case .setClockRunning(true):
            if acceptedState.gameRunning || acceptedState.shotRunning {
                basketballClockStarted = true
            }
        case .endTimeout:
            if acceptedState.gameRunning || acceptedState.shotRunning {
                basketballClockStarted = true
            }
        case .reset:
            basketballClockStarted = false
        default:
            break
        }
        recordContext.presentationFlags[Self.clockStartedFlag] = basketballClockStarted
    }

    /// Drafts written before `basketballClockStarted` existed need a conservative
    /// one-time inference. Live updates never use this heuristic, so scoring before
    /// the first tip-off does not incorrectly mark the clock as started.
    private static func inferLegacyClockStarted(from state: BasketballMatchState) -> Bool {
        let initial = BasketballMatchEngine.initial(
            leftName: state.leftName,
            rightName: state.rightName,
            gameMode: state.gameMode,
            ruleSet: state.ruleSet,
            periodDurationSeconds: state.periodDurationSeconds,
            overtimeDurationSeconds: state.overtimeDurationSeconds
        )
        return state.gameRunning
            || state.shotRunning
            || state.gameTimeSeconds < initial.gameTimeSeconds
            || state.leftScore > 0
            || state.rightScore > 0
            || state.currentPeriod > 1
            || state.isOvertime
    }

    private func enqueuePersistence(
        completion: ((Bool) -> Void)? = nil,
        forceFailurePresentation: Bool = false
    ) {
        // 协同房间的真相在服务端；本机不生成草稿或重复记录。
        if collaborativeMode || suppressPersistence { completion?(true); return }
        var context = recordContext
        context.captureBackgroundGaps(for: sessionId)
        machine.setResumeAuxiliaryPayload(context.encoded)
        let bundle = machine.resumeBundle()
        let pending = persistenceTask
        ScoreSessionPersistenceSupport.beginQueuedWrite()
        persistenceTask = Task {
            defer { ScoreSessionPersistenceSupport.finishQueuedWrite() }
            _ = await pending?.value
            guard !self.suppressPersistence else {
                completion?(true)
                return
            }
            guard !CoScoringDraftHandoff.blocksLocalWrites(sessionId) else {
                completion?(true)
                return
            }
            if bundle.currentSession.status == .live {
                hasPersistedFinishedRecord = false
            }
            do {
                let reachedFinishedCommit = try await ScoreSessionPersistenceSupport.persist(
                    bundle,
                    repository: resumeRepository,
                    alreadyPersistedFinishedRecord: hasPersistedFinishedRecord,
                    reopenedResumeID: context.reopenedResumeID,
                    makeFinishedRecord: { session in
                        try self.makeFinishedRecord(session, context: context)
                    },
                    onCleanupFailure: { [sessionId] error in
                        ScoreboardPersistenceFailureReporter.report(
                            error,
                            context: "Failed to clean finished basketball resume \(sessionId.uuidString)"
                        )
                    },
                    removeResume: ScoreSessionPersistenceSupport.finishedResumeRemover(
                        for: bundle.currentSession, repository: resumeRepository
                    )
                )
                if reachedFinishedCommit {
                    hasPersistedFinishedRecord = true
                }
                completion?(true)
            } catch {
                ScoreboardPersistenceFailureReporter.report(
                    error,
                    context: "Failed to persist basketball session \(sessionId.uuidString)",
                    forcePresentation: forceFailurePresentation
                )
                completion?(false)
            }
        }
    }

    private func makeFinishedRecord(
        _ session: ScoreSession<BasketballMatchState, BasketballMatchEvent>,
        context: ScoreSessionRecordContext
    ) throws -> ScoreboardRecord? {
        let state = session.state
        guard session.status == .finished, state.finished else { return nil }
        let appGameType: GameType = state.gameMode.appGameType
        let snapshot = try JSONEncoder().encode(session)
        let finishEvent = session.events.last { event in
            guard case .stateChanged(_, _, let before, let after) = event else { return false }
            return !before.finished && after.finished
        }
        let endTime: Date
        if case .stateChanged(let milliseconds, _, _, _)? = finishEvent {
            endTime = Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
        } else {
            endTime = context.detailedActions.matchFinishedAt ?? Date()
        }
        let winner = state.finished && state.leftScore != state.rightScore ? (state.leftScore > state.rightScore ? "left" : "right") : nil
        let record = ScoreboardRecord(
            id: sessionId.uuidString,
            gameType: appGameType,
            startTime: startedAt,
            endTime: endTime,
            duration: endTime.timeIntervalSince(startedAt),
            team1Name: state.leftName,
            team2Name: state.rightName,
            team1FinalScore: state.leftScore,
            team2FinalScore: state.rightScore,
            winner: winner,
            detailedActions: context.detailedActions,
            setResults: ScoreboardRecordActionAdapter.setResults(from: context.detailedActions),
            totalScoreChanges: context.actionCount,
            extraData: state.gameMode == .threeXThree && state.isOvertime ? [
                "basketballIsOT": AnyCodable(true),
                "basketballOTStartScore": AnyCodable(state.overtimeStartScore)
            ] : nil,
            projectConfiguration: [
                "basketballMode": AnyCodable(state.gameMode == .threeXThree ? "three_x_three" : "five_v_five"),
                "basketballRuleSet": AnyCodable(state.ruleSet.rawValue),
                "basketballPeriodSeconds": AnyCodable(state.periodDurationSeconds),
                "basketballOvertimeSeconds": AnyCodable(state.overtimeDurationSeconds)
            ],
            stateSnapshot: snapshot,
            status: .finished
        )
        return earlyFinishRequested
            ? MatchEndSession.finalizedRecordForSave(record, early: true)
            : record
    }
}
private extension BasketballMatchIntent {
    var isBasketballClockTick: Bool {
        switch self {
        case .tickClock, .advanceClock, .tickTimeout: true
        default: false
        }
    }
}
