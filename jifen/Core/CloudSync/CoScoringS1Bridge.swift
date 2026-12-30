import Combine
import Foundation
import LinkSync
import ScoreCore

/// S1 (`s1-rally-v1` / `s1-line-v1`) collaborative bridge.
///
/// 队列/台账/重试/冲突/权限回收统一委托给 `CoScoringBridgeEngine`，
/// 本文件仅保留 S1 检查点投影、Rally/Line/Football 视图绑定与 S1 规则编解码。
@MainActor
final class CoScoringS1Bridge: ObservableObject {
    typealias Phase = CoScoringBridgePhase

    struct PendingOp {
        enum Intent {
            case rally(RallyMatchIntent)
            case volleyballTimeout(VolleyballTimeoutIntent)
            case line(LineScoreIntent)
            case football(FootballMatchIntent)
        }

        let id: String
        let intent: Intent
        let createdAt: Int64
    }

    let gameType: ScoreCore.GameType
    let kind: CoScoreS1ProjectKind
    let rallyStore: RallySessionStore?

    private let session: CoScoringSession
    private var engine: CoScoringBridgeEngine<CoScoreS1Checkpoint, PendingOp>!
    private weak var lineViewModel: LineScoreViewModel?

    var canControlFootballClock: Bool { !readOnly && session.isHost }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var readOnly = true
    @Published private(set) var pendingCount = 0
    /// Bumped after every authoritative/projected state application. SwiftUI
    /// line boards observe this to refresh without owning the checkpoint.
    @Published private(set) var revisionTick = 0
    /// 恢复的冻结提交遇到他人改动：无法判断是否已提交，暂停编辑待用户核对。
    @Published private(set) var recoveryConflict = false
    @Published private(set) var pendingReview: String?

    var statusText: String {
        phase.statusText(readOnly: readOnly)
    }

    var debugRetryCount: Int { engine.debugRetryCount }

    /// The display frame shared by the local read-only screen and the remote
    /// display. It includes pending local ops so the UI does not flicker before
    /// the server ack, but it never writes a display-only patch to the server.
    var projectedDisplayState: ScoreboardDisplayState? {
        var projected = engine.projectedCheckpoint()
        if VolleyballTimeouts.supports(gameType) {
            projected.settings.volleyballTimeouts = engine.base.settings.volleyballTimeouts
        }
        return CoScoreS1Display.displayState(
            checkpoint: projected,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1_000)
        )
    }

    init?(
        gameType: ScoreCore.GameType,
        checkpoint: CoScoreS1Checkpoint,
        revision: Int,
        session: CoScoringSession? = nil
    ) {
        guard CoScoreS1ProjectCatalog.supports(gameType),
              checkpoint.gameType == gameType else { return nil }
        let session = session ?? .shared
        self.gameType = gameType
        self.kind = checkpoint.kind
        self.session = session
        switch checkpoint.payload {
        case .rally(let state):
            self.rallyStore = RallySessionStore(gameType: gameType, state: state)
        case .line:
            self.rallyStore = nil
        }

        self.engine = CoScoringBridgeEngine(
            session: session,
            initialBase: checkpoint,
            initialRevision: revision,
            hooks: .init(
                decode: { CoScoreS1WireCodec.decode($0, gameType: gameType) },
                encode: { CoScoreS1WireCodec.encode($0) },
                participants: { cp in
                    CoScoreS1Display.participants(
                        checkpoint: cp,
                        updatedAt: Int64(Date().timeIntervalSince1970 * 1_000)
                    )
                },
                apply: { op, cp in
                    Self.apply(op.intent, to: cp, at: op.createdAt)
                },
                canWrite: { [weak session] in
                    (session?.canWrite == true)
                        && CoScoringProjectSupport.supportsCollaborativeWrite(gameType.rawValue)
                },
                preview: { cp in
                    switch cp.payload {
                    case .rally(let state): return "\(state.leftPoints) : \(state.rightPoints)"
                    case .line(let state): return "\(state.leftScore) : \(state.rightScore)"
                    }
                },
                onProjectionChanged: { [weak self] cp in
                    self?.applyProjectionToBoard(cp)
                },
                onWritabilityChanged: { [weak self] writable in
                    self?.rallyStore?.collaborativeWritable = writable
                    self?.lineViewModel?.collaborativeWritable = writable
                },
                onStateChanged: { [weak self] in
                    self?.syncPublishedState()
                },
                showNotAllowedToast: true
            )
        )

        configureRallyStore()
        self.engine.start()
        syncPublishedState()
    }

    private func syncPublishedState() {
        phase = engine.phase
        readOnly = engine.readOnly
        pendingCount = engine.pendingCount
        recoveryConflict = engine.recoveryConflict
        pendingReview = engine.pendingReview
    }

    func detach() {
        if rallyStore?.collaborativeObserver != nil {
            rallyStore?.collaborativeObserver = nil
        }
        rallyStore?.volleyballTimeoutObserver = nil
        (lineViewModel as? FootballViewModel)?.submitLinkedIntent = nil
        lineViewModel?.collaborativeObserver = nil
        lineViewModel?.collaborativeWritable = false
        rallyStore?.collaborativeWritable = false
        engine.detach()
    }

    /// Attach the native line board (simple score / football score layer).
    func attach(lineViewModel: LineScoreViewModel) {
        self.lineViewModel = lineViewModel
        lineViewModel.collaborativeMode = true
        lineViewModel.collaborativeWritable = !readOnly
        lineViewModel.collaborativeObserver = { [weak self] intent in
            self?.enqueue(.line(intent))
        }
        applyProjectionToBoard(engine.projectedCheckpoint())
    }

    func attach(football: FootballViewModel) {
        lineViewModel = football
        football.collaborativeMode = true
        football.submitLinkedIntent = { [weak self] linked in
            guard let self, !self.readOnly else { return false }
            switch linked {
            case .football(let intent):
                guard Self.allowsFootballIntent(intent, isHost: self.session.isHost) else { return false }
                return self.enqueue(.football(intent))
            case .finish:
                guard self.session.isHost else { return false }
                return self.enqueue(.football(.finish))
            default:
                return false
            }
        }
        applyProjectionToBoard(engine.projectedCheckpoint())
    }

    static func allowsFootballIntent(_ intent: FootballMatchIntent, isHost: Bool) -> Bool {
        switch intent {
        case .goal, .subtractGoal, .setNames, .exchangeSides: return true
        default: return isHost
        }
    }

    private func configureRallyStore() {
        guard let rallyStore else { return }
        rallyStore.collaborativeMode = true
        rallyStore.collaborativeWritable = !readOnly
        rallyStore.volleyballTimeoutObserver = { [weak self] intent in
            self?.enqueue(.volleyballTimeout(intent))
        }
        rallyStore.collaborativeObserver = { [weak self] intent in
            self?.enqueue(.rally(intent))
        }
    }

    @discardableResult
    private func enqueue(_ intent: PendingOp.Intent) -> Bool {
        let op = PendingOp(
            id: UUID().uuidString,
            intent: intent,
            createdAt: Int64(Date().timeIntervalSince1970 * 1_000)
        )
        return engine.enqueue(op, validateBeforeAppend: true)
    }

    func resolvePending(discard: Bool) {
        engine.resolvePending(discard: discard)
    }

    func acknowledgeReview() {
        engine.acknowledgeReview()
    }

    private func applyProjectionToBoard(_ projected: CoScoreS1Checkpoint) {
        if let football = lineViewModel as? FootballViewModel, let state = FootballRoomClock.state(projected) {
            football.applyLinkedState(state)
            revisionTick &+= 1
            return
        }
        switch projected.payload {
        case .rally(let state):
            // Counts change only after the server accepts a timeout, including on reconnect.
            let confirmed = VolleyballTimeouts(engine.base.settings.volleyballTimeouts ?? [])
            rallyStore?.applyCollaborativeState(state, timeouts: confirmed)
        case .line(let state):
            lineViewModel?.applyCollaborativeState(state)
        }
        revisionTick &+= 1
    }

    // MARK: - 纯 S1 规则投影与动作编码

    private static func rallyActions(
        _ events: [RallyMatchEvent],
        before: RallyMatchState,
        after: RallyMatchState,
        at now: Int64
    ) -> [CoScoreJSON] {
        events.compactMap { event in
            switch event {
            case .pointScored(let side, let left, let right):
                return scoreActionJSON(side: side, delta: 1, leftScore: left, rightScore: right,
                                       leftSets: before.leftSets, rightSets: before.rightSets, at: now)
            case .pointsAdjusted(let side, let delta, let left, let right):
                return scoreActionJSON(side: side, delta: delta, leftScore: left, rightScore: right,
                                       leftSets: after.leftSets, rightSets: after.rightSets, at: now)
            case .setCompleted(let side, let set, let left, let right, let leftSets, let rightSets):
                return .object(["timestamp": .n(Int(now)), "actionType": .string("SET_END"),
                    "team": .string(side == .left ? "TEAM1" : "TEAM2"),
                    "team1Score": .n(left), "team2Score": .n(right), "team1SetScore": .n(leftSets), "team2SetScore": .n(rightSets),
                    "description": .string("set_completed_\(set)"), "setNumber": .n(set)])
            default: return nil
            }
        }
    }

    private static func scoreAction(
        intent: LineScoreIntent,
        state: LineScoreState,
        at now: Int64
    ) -> CoScoreJSON? {
        let side: MatchSide?
        let delta: Int
        switch intent {
        case .pointWon(let value): side = value; delta = 1
        case .adjust(let value, let valueDelta): side = value; delta = valueDelta
        default: return nil
        }
        guard let side, delta != 0 else { return nil }
        return scoreActionJSON(side: side, delta: delta, leftScore: state.leftScore, rightScore: state.rightScore, at: now)
    }

    private static func courtAction(
        intent: RallyMatchIntent,
        before: RallyMatchState,
        after: RallyMatchState,
        at now: Int64
    ) -> CoScoreJSON? {
        let side: MatchSide
        let opCode: String
        switch intent {
        case .pingPongAdministrativeAction(let type, let valueSide):
            side = valueSide
            switch type {
            case .timeout: opCode = "tt_timeout"
            case .medicalTimeout: opCode = "tt_medical"
            case .yellowCard: opCode = "tt_yellow"
            case .redCard: opCode = "tt_red"
            case .forfeit: opCode = "tt_forfeit"
            }
        case .pingPongForfeit(let valueSide):
            side = valueSide
            opCode = "tt_forfeit"
        case .badmintonMisconduct(let valueSide, let kind):
            side = valueSide
            opCode = kind.rawValue
        default:
            return nil
        }
        let beforeScore = side == .left ? before.rightPoints : before.leftPoints
        let afterScore = side == .left ? after.rightPoints : after.leftPoints
        let penalty = max(0, afterScore - beforeScore)
        var object: [String: CoScoreJSON] = [
            "timestamp": .number(Double(now)),
            "actionType": .string("TABLE_TENNIS_EVENT"),
            "team": .string(side == .left ? "TEAM1" : "TEAM2"),
            "team1Score": .number(Double(after.leftPoints)),
            "team2Score": .number(Double(after.rightPoints)),
            "team1SetScore": .number(Double(after.leftSets)),
            "team2SetScore": .number(Double(after.rightSets)),
            "cardRecordOpCode": .string(opCode),
            "description": .string(opCode)
        ]
        if penalty > 0 {
            object["scoreChange"] = .number(Double(penalty))
            object["cardRecordPayload"] = .string("penalty_points=\(penalty)")
        }
        return .object(object)
    }

    private static func scoreActionJSON(
        side: MatchSide,
        delta: Int,
        leftScore: Int,
        rightScore: Int,
        leftSets: Int? = nil,
        rightSets: Int? = nil,
        at now: Int64
    ) -> CoScoreJSON {
        var row: [String: CoScoreJSON] = [
            "timestamp": .n(Int(now)), "actionType": .string(delta > 0 ? "SCORE_ADD" : "SCORE_SUBTRACT"),
            "team": .string(side == .left ? "TEAM1" : "TEAM2"),
            "team1Score": .n(leftScore), "team2Score": .n(rightScore),
            "description": .string(delta > 0 ? "score_add" : "score_subtract"), "scoreChange": .n(abs(delta))
        ]
        if let leftSets, let rightSets {
            row["team1SetScore"] = .n(leftSets); row["team2SetScore"] = .n(rightSets)
        }
        return .object(row)
    }

    static func apply(
        _ intent: PendingOp.Intent,
        to checkpoint: CoScoreS1Checkpoint,
        at now: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> CoScoreS1Checkpoint? {
        if case .football(let action) = intent {
            return FootballRoomClock.apply(action, to: checkpoint, at: now)
        }
        if checkpoint.gameType == .simpleScore || checkpoint.gameType == .billiards {
            guard case .line(let lineIntent) = intent else { return nil }
            switch lineIntent {
            case .pointWon, .adjust:
                break
            case .setNames, .exchangeSides, .finish, .reset:
                return nil
            }
        }
        var next = checkpoint
        switch (checkpoint.payload, intent) {
        case (.rally(let state), .volleyballTimeout(let request)):
            let current = VolleyballTimeouts(checkpoint.settings.volleyballTimeouts ?? [])
            guard let ledger = current.applying(request, game: checkpoint.gameType, state: state) else { return nil }
            next.settings.volleyballTimeouts = ledger.events.isEmpty ? nil : ledger.events
            next.version += 1
            return next
        case (.rally(let state), .rally(let rallyIntent)):
            if VolleyballTimeouts.supports(checkpoint.gameType),
               VolleyballTimeouts(checkpoint.settings.volleyballTimeouts ?? []).active(in: state.currentSet) != nil {
                return nil
            }
            let result = RallyMatchReducer().reduce(state: state, intent: rallyIntent, at: now)
            guard result.accepted, result.state != state || !result.events.isEmpty else { return nil }
            next.payload = .rally(state: result.state)
            next.actions.append(contentsOf: rallyActions(result.events, before: state, after: result.state, at: now))
            if let action = courtAction(
                intent: rallyIntent,
                before: state,
                after: result.state,
                at: now
            ) {
                next.actions.append(action)
            }
        case (.line(let state), .line(let lineIntent)):
            let result = LineScoreReducer().reduce(state: state, intent: lineIntent, at: now)
            guard result.accepted, result.state != state || !result.events.isEmpty else { return nil }
            next.payload = .line(state: result.state)
            if let action = scoreAction(intent: lineIntent, state: result.state, at: now) {
                next.actions.append(action)
            }
            if result.state.finished, !state.finished {
                next.actions.append(.object([
                    "timestamp": .n(Int(now)), "actionType": .string("GAME_END"),
                    "team1Score": .n(result.state.leftScore), "team2Score": .n(result.state.rightScore),
                    "description": .string("finish")
                ]))
            }
        default:
            return nil
        }
        next.version = checkpoint.version + 1
        let entry = intentJSON(intent)
        if entry.objectValue?["kind"]?.stringValue == "Unknown" {
            // Native-only court events have no replay opcode. Anchor the next replay in this full state.
            next.seed = next.payload
            next.intentTimeline = []
        } else {
            var wire = entry.objectValue ?? [:]
            if checkpoint.payload.sidesSwapped, let side = wire["side"]?.stringValue {
                wire["side"] = .string(side == "LEFT" ? "RIGHT" : "LEFT")
            }
            next.intentTimeline.append(.object(["actorId": .string("co-scoring"), "at": .number(Double(now)),
                                                "intent": .object(wire)]))
        }
        next.settings.startedAt = checkpoint.settings.startedAt
        if case .line(let state) = next.payload, state.finished, !checkpoint.payload.finished {
            next.settings.frozenAt = now
        } else if case .line = next.payload, !next.payload.finished {
            next.settings.frozenAt = 0
        }
        if case .rally(let state) = next.payload,
           state.finished, !checkpoint.payload.finished {
            next.settings.frozenAt = now
        } else if case .rally = next.payload, !next.payload.finished {
            next.settings.frozenAt = 0
        }
        if intent.isReset {
            next.settings.startedAt = now
            next.settings.volleyballTimeouts = nil
            next.settings.frozenAt = 0
            next.actions = []
            next.seed = next.payload
            next.intentTimeline = []
        }
        return next
    }

    private static func intentJSON(_ intent: PendingOp.Intent) -> CoScoreJSON {
        switch intent {
        case .football, .volleyballTimeout: return .null
        case .line(let value):
            switch value {
            case .pointWon(let side):
                return .object(["kind": .string("PointWon"), "side": .string(side == .left ? "LEFT" : "RIGHT")])
            case .adjust(let side, let delta):
                return .object([
                    "kind": .string("AdjustPoints"),
                    "side": .string(side == .left ? "LEFT" : "RIGHT"),
                    "delta": .number(Double(delta))
                ])
            case .setNames(let left, let right):
                return .object(["kind": .string("SetSideNames"), "leftName": .string(left), "rightName": .string(right)])
            case .exchangeSides:
                return .object(["kind": .string("ExchangeSides")])
            case .finish:
                return .object(["kind": .string("Finish")])
            case .reset:
                return .object(["kind": .string("Reset")])
            }
        case .rally(let value):
            switch value {
            case .pointWon(let side):
                return .object(["kind": .string("PointWon"), "side": .string(side == .left ? "LEFT" : "RIGHT")])
            case .adjustPoints(let side, let delta):
                return .object([
                    "kind": .string("AdjustPoints"),
                    "side": .string(side == .left ? "LEFT" : "RIGHT"),
                    "delta": .number(Double(delta))
                ])
            case .setNames(let left, let right):
                return .object(["kind": .string("SetSideNames"), "leftName": .string(left), "rightName": .string(right)])
            case .exchangeSides:
                return .object(["kind": .string("ExchangeSides")])
            case .finish:
                return .object(["kind": .string("Finish")])
            case .reset:
                return .object(["kind": .string("Reset")])
            default:
                return .object(["kind": .string("Unknown")])
            }
        }
    }
}

private extension CoScoringS1Bridge.PendingOp.Intent {
    var isReset: Bool {
        switch self {
        case .rally(.reset), .line(.reset): true
        default: false
        }
    }
}

private extension CoScoreS1Checkpoint {
    var finished: Bool { payload.finished }
}
