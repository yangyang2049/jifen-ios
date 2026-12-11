import Combine
import Foundation
import LinkSync
import ScoreCore

/// S1 (`s1-rally-v1` / `s1-line-v1`) collaborative bridge.
///
/// Mirrors the basketball bridge contract:
/// - the server snapshot + revision is the only authority;
/// - a local intent is never written to the local record/persistence path;
/// - one in-flight op keeps its stable `opId` for retries;
/// - conflicts rebase the head intent on the authoritative snapshot and resend
///   with the same `opId`;
/// - an ack with a lower revision still settles the queue, but never rolls the
///   visible score back.
@MainActor
final class CoScoringS1Bridge: ObservableObject {
    enum Phase: Equatable {
        case idle
        case syncing
        case synced
        case readOnly
        case reconnecting
        case failed(String)
    }

    struct PendingOp {
        enum Intent {
            case rally(RallyMatchIntent)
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
    private var base: CoScoreS1Checkpoint
    private var baseRevision: Int
    private var pending: [PendingOp] = []
    private var inFlight: String?
    private var retryTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private weak var lineViewModel: LineScoreViewModel?

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var readOnly = true
    @Published private(set) var pendingCount = 0
    /// Bumped after every authoritative/projected state application. SwiftUI
    /// line boards observe this to refresh without owning the checkpoint.
    @Published private(set) var revisionTick = 0

    var statusText: String {
        switch phase {
        case .idle:
            return readOnly
                ? NSLocalizedString("co_score_board_read_only", value: "只读 · 等待房主授权", comment: "")
                : NSLocalizedString("co_score_board_ready", value: "协同计分中", comment: "")
        case .syncing:
            return NSLocalizedString("co_score_board_syncing", value: "同步中…", comment: "")
        case .synced:
            return readOnly
                ? NSLocalizedString("co_score_board_read_only", value: "只读 · 等待房主授权", comment: "")
                : NSLocalizedString("co_score_board_synced", value: "已同步", comment: "")
        case .readOnly:
            return NSLocalizedString("co_score_board_read_only", value: "只读 · 等待房主授权", comment: "")
        case .reconnecting:
            return NSLocalizedString("co_score_board_reconnecting", value: "连接中断，正在重连…", comment: "")
        case .failed(let message):
            return message
        }
    }

    /// The display frame shared by the local read-only screen and the remote
    /// display. It includes pending local ops so the UI does not flicker before
    /// the server ack, but it never writes a display-only patch to the server.
    var projectedDisplayState: ScoreboardDisplayState? {
        guard let projected = projectedCheckpoint() else { return nil }
        return CoScoreS1Display.displayState(
            checkpoint: projected,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1_000)
        )
    }

    init?(gameType: ScoreCore.GameType, checkpoint: CoScoreS1Checkpoint, revision: Int) {
        guard CoScoreS1ProjectCatalog.supports(gameType),
              checkpoint.gameType == gameType else { return nil }
        self.gameType = gameType
        self.kind = checkpoint.kind
        self.session = CoScoringSession.shared
        self.base = checkpoint
        self.baseRevision = revision
        switch checkpoint.payload {
        case .rally(let state):
            self.rallyStore = RallySessionStore(gameType: gameType, state: state)
        case .line:
            self.rallyStore = nil
        }
        session.onSnapshotUpdated = { [weak self] snapshot in
            self?.handle(snapshot)
        }
        session.onSnapshotConflict = { [weak self] snapshot in
            self?.handleConflict(snapshot)
        }
        session.onWriteRejected = { [weak self] code in
            self?.handleRejected(code)
        }
        session.drainPending = { [weak self] timeout in
            guard let self else { return true }
            let deadline = ContinuousClock.now + .milliseconds(Int(timeout * 1_000))
            while !self.pending.isEmpty && ContinuousClock.now < deadline {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
            }
            return self.pending.isEmpty
        }
        session.$room
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateWritability() }
            .store(in: &cancellables)
        session.$connectionState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                if state == .connected {
                    if self.phase == .reconnecting {
                        self.phase = self.readOnly ? .readOnly : .synced
                    }
                    if self.inFlight != nil {
                        self.resendInFlight()
                    } else {
                        self.sendNextIfPossible()
                    }
                } else if state == .reconnecting || state == .disconnected {
                    if !self.pending.isEmpty || self.inFlight != nil {
                        self.phase = .reconnecting
                    }
                }
            }
            .store(in: &cancellables)
        configureRallyStore()
        if let remote = session.snapshot?.projectState,
           let decoded = CoScoreS1WireCodec.decode(remote, gameType: gameType) {
            base = decoded
            baseRevision = session.snapshot?.revision ?? revision
            applyProjectionToBoard()
        }
        updateWritability()
        phase = readOnly ? .readOnly : .synced
    }

    func detach() {
        retryTask?.cancel()
        retryTask = nil
        if rallyStore?.collaborativeObserver != nil {
            rallyStore?.collaborativeObserver = nil
        }
        (lineViewModel as? FootballViewModel)?.submitLinkedIntent = nil
        lineViewModel?.collaborativeObserver = nil
        if session.onSnapshotUpdated != nil { session.onSnapshotUpdated = nil }
        session.drainPending = nil
        session.onSnapshotConflict = nil
        session.onWriteRejected = nil
        cancellables.removeAll()
    }

    /// Attach the native line board (simple score / football score layer).
    func attach(lineViewModel: LineScoreViewModel) {
        self.lineViewModel = lineViewModel
        lineViewModel.collaborativeMode = true
        lineViewModel.collaborativeWritable = !readOnly
        lineViewModel.collaborativeObserver = { [weak self] intent in
            self?.enqueue(.line(intent))
        }
        applyProjectionToBoard()
    }

    // MARK: - Local intent -> queue

    func attach(football: FootballViewModel) {
        lineViewModel = football
        football.collaborativeMode = true
        football.submitLinkedIntent = { [weak self] linked in
            guard let self, !self.readOnly else { return false }
            switch linked {
            case .football(let intent): return self.enqueue(.football(intent))
            case .finish: return self.enqueue(.football(.finish))
            default: return false
            }
        }
        applyProjectionToBoard()
    }

    private func configureRallyStore() {
        guard let rallyStore else { return }
        rallyStore.collaborativeMode = true
        rallyStore.collaborativeWritable = !readOnly
        rallyStore.collaborativeObserver = { [weak self] intent in
            self?.enqueue(.rally(intent))
        }
    }

    @discardableResult
    private func enqueue(_ intent: PendingOp.Intent) -> Bool {
        let createdAt = Int64(Date().timeIntervalSince1970 * 1_000)
        guard !readOnly, !session.isEnding, let current = projectedCheckpoint(), Self.apply(intent, to: current, at: createdAt) != nil else { return false }
        pending.append(PendingOp(id: UUID().uuidString, intent: intent, createdAt: createdAt))
        refreshPendingCount()
        applyProjectionToBoard()
        sendNextIfPossible()
        return true
    }

    private func refreshPendingCount() {
        pendingCount = pending.count
    }

    private func updateWritability() {
        let writable = session.canWrite && CoScoringProjectSupport.supportsCollaborativeWrite(gameType.rawValue)
        readOnly = !writable
        rallyStore?.collaborativeWritable = writable
        lineViewModel?.collaborativeWritable = writable
        if writable, phase == .readOnly {
            phase = .synced
        } else if !writable, phase != .reconnecting {
            phase = .readOnly
        }
    }

    // MARK: - Send

    private func sendNextIfPossible() {
        guard inFlight == nil, !pending.isEmpty else {
            if pending.isEmpty, phase == .syncing { phase = readOnly ? .readOnly : .synced }
            return
        }
        guard session.canWrite else {
            pending.removeAll()
            inFlight = nil
            refreshPendingCount()
            applyProjectionToBoard()
            phase = .readOnly
            return
        }
        guard session.connectionState == .connected else {
            phase = .reconnecting
            return
        }
        let head = pending[0]
        guard let projected = Self.apply(head.intent, to: base, at: head.createdAt) else {
            pending.removeFirst()
            refreshPendingCount()
            applyProjectionToBoard()
            sendNextIfPossible()
            return
        }
        inFlight = head.id
        phase = .syncing
        commit(opId: head.id, checkpoint: projected)
        scheduleInFlightRetry(opId: head.id)
    }

    private func resendInFlight() {
        guard let id = inFlight,
              let head = pending.first(where: { $0.id == id }),
              session.connectionState == .connected,
              session.canWrite,
              let projected = Self.apply(head.intent, to: base, at: head.createdAt) else { return }
        phase = .syncing
        commit(opId: id, checkpoint: projected)
        scheduleInFlightRetry(opId: id)
    }

    private func commit(opId: String, checkpoint: CoScoreS1Checkpoint) {
        let now = Int64(Date().timeIntervalSince1970 * 1_000)
        session.sendProjectCommit(
            opId: opId,
            expectedRevision: baseRevision,
            projectState: CoScoreS1WireCodec.encode(checkpoint),
            participants: CoScoreS1Display.participants(checkpoint: checkpoint, updatedAt: now)
        )
    }

    private func scheduleInFlightRetry(opId: String) {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self, self.inFlight == opId else { return }
            self.resendInFlight()
        }
    }

    // MARK: - Server events

    private func handle(_ snapshot: CoScoreSnapshot) {
        guard let remote = snapshot.projectState,
              let checkpoint = CoScoreS1WireCodec.decode(remote, gameType: gameType) else { return }
        if let ack = snapshot.ackOpId, ack == inFlight {
            pending.removeAll { $0.id == ack }
            inFlight = nil
            refreshPendingCount()
            retryTask?.cancel()
            retryTask = nil
            if snapshot.revision >= baseRevision {
                base = checkpoint
                baseRevision = snapshot.revision
            }
            applyProjectionToBoard()
            sendNextIfPossible()
            if pending.isEmpty { phase = readOnly ? .readOnly : .synced }
            return
        }
        guard snapshot.revision >= baseRevision else { return }
        let advanced = snapshot.revision > baseRevision
        base = checkpoint
        baseRevision = snapshot.revision
        applyProjectionToBoard()
        if inFlight == nil {
            phase = readOnly ? .readOnly : .synced
            sendNextIfPossible()
        } else if advanced {
            retryTask?.cancel()
            retryTask = nil
            resendInFlight()
        }
    }

    private func handleConflict(_ snapshot: CoScoreSnapshot) {
        guard let remote = snapshot.projectState,
              let checkpoint = CoScoreS1WireCodec.decode(remote, gameType: gameType) else { return }
        base = checkpoint
        baseRevision = snapshot.revision
        applyProjectionToBoard()
        if inFlight != nil {
            retryTask?.cancel()
            retryTask = nil
            inFlight = nil
            sendNextIfPossible()
        }
    }

    private func handleRejected(_ code: String?) {
        retryTask?.cancel()
        retryTask = nil
        switch code {
        case "NOT_ALLOWED":
            pending.removeAll()
            inFlight = nil
            refreshPendingCount()
            updateWritability()
            phase = .readOnly
            applyProjectionToBoard()
            session.showToast(NSLocalizedString(
                "co_score_board_not_allowed",
                value: "房主已撤销写权限，当前为只读",
                comment: ""
            ))
        case "SESSION_ENDED":
            pending.removeAll()
            inFlight = nil
            refreshPendingCount()
            phase = .failed(NSLocalizedString("co_score_session_ended", value: "房间已结束", comment: ""))
        case "INVALID_PROJECT_STATE", "STALE_GUEST_SEAT", "PROJECT_STATE_MISMATCH":
            pending.removeAll()
            inFlight = nil
            refreshPendingCount()
            phase = .failed(NSLocalizedString("co_score_board_resync", value: "状态已变化，正在重新同步", comment: ""))
            Task { await session.reconnectIfNeeded() }
        default:
            inFlight = nil
            phase = .reconnecting
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.sendNextIfPossible()
            }
        }
    }

    // MARK: - Projection

    private func projectedCheckpoint() -> CoScoreS1Checkpoint? {
        var checkpoint = base
        for op in pending {
            if let next = Self.apply(op.intent, to: checkpoint, at: op.createdAt) { checkpoint = next }
        }
        return checkpoint
    }

    private func applyProjectionToBoard() {
        guard let projected = projectedCheckpoint() else { return }
        if let football = lineViewModel as? FootballViewModel, let state = FootballRoomClock.state(projected) {
            football.applyLinkedState(state)
            revisionTick &+= 1
            return
        }
        switch projected.payload {
        case .rally(let state):
            rallyStore?.applyCollaborativeState(state)
        case .line(let state):
            lineViewModel?.applyCollaborativeState(state)
        }
        revisionTick &+= 1
    }

    /// Pure reducer projection from one checkpoint. The version advances by
    /// one per accepted operation, matching the Android session core.

    /// Android/Harmony record actions: the checkpoint stays opaque to the
    /// server, but the opposite client derives doubles rotation and record
    /// rows from these score actions.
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


    /// Table-tennis/badminton administrative events stay in the checkpoint
    /// actions so the opposite native board can derive the same card markers
    /// and forfeit result as the acting phone.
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
        // Android's S1 screen hides undo / exchange / reset / finish /
        // settle / name editing while co-scoring is active. Simple score only
        // exposes score +/- intents; rejecting everything else here prevents a
        // local path from bypassing that list.
        if case .football(let action) = intent {
            return FootballRoomClock.apply(action, to: checkpoint, at: now)
        }
        if checkpoint.gameType == .simpleScore {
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
        case (.rally(let state), .rally(let rallyIntent)):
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
            next.settings.frozenAt = 0
            next.actions = []
            next.seed = next.payload
            next.intentTimeline = []
        }
        return next
    }

    /// Android `DualSideIntentEnvelopeJsonCodec` intent kinds are stable JSON
    /// (`kind` + side/delta). Keeping the timeline lets Android replay from the
    /// original seed instead of treating every checkpoint as a new seed.
    private static func intentJSON(_ intent: PendingOp.Intent) -> CoScoreJSON {
        switch intent {
        case .football: return .null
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
