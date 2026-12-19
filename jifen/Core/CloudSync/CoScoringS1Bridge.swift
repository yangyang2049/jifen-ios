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
    var canControlFootballClock: Bool { !readOnly && session.isHost }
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
    /// 恢复的冻结提交遇到他人改动：无法判断是否已提交，暂停编辑待用户核对。
    @Published private(set) var recoveryConflict = false
    @Published private(set) var pendingReview: String?
    private let bridgeID = UUID()
    private var identity: CoScorePendingIdentity?
    private var projectStartRevision = 0
    private var restoredTail: CoScorePendingCommit?
    private var restoredHead: CoScorePendingCommit?
    private var sentCommit: CoScorePendingCommit?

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

    init?(gameType: ScoreCore.GameType, checkpoint: CoScoreS1Checkpoint, revision: Int,
          session: CoScoringSession? = nil) {
        guard CoScoreS1ProjectCatalog.supports(gameType),
              checkpoint.gameType == gameType else { return nil }
        let session = session ?? .shared
        self.gameType = gameType
        self.kind = checkpoint.kind
        self.session = session
        self.base = checkpoint
        self.baseRevision = revision
        switch checkpoint.payload {
        case .rally(let state):
            self.rallyStore = RallySessionStore(gameType: gameType, state: state)
        case .line:
            self.rallyStore = nil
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
        projectStartRevision = session.snapshot?.projectStartRevision ?? session.recovery?.projectStartRevision ?? 0
        identity = session.room.flatMap { session.pendingIdentity(for: $0) }
        session.registerProjectBridge(bridgeID, identity: identity, projectStartRevision: projectStartRevision,
            callbacks: .init(
                onSnapshotUpdated: { [weak self] in self?.handle($0) },
                onSnapshotConflict: { [weak self] in self?.handleConflict($0) },
                onWriteRejected: { [weak self] in self?.handleRejected($0) },
                drainPending: { [weak self] timeout in
                    guard let self else { return true }
                    let deadline = ContinuousClock.now + .milliseconds(Int(timeout * 1_000))
                    while self.pendingCount > 0 && ContinuousClock.now < deadline {
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
                    }
                    return self.pendingCount == 0
                },
                detach: { [weak self] in self?.detach() }
            ))
        restorePending()
        phase = readOnly ? .readOnly : .synced
    }

    func detach() {
        retryTask?.cancel()
        retryTask = nil
        session.unregisterProjectBridge(bridgeID)
        if rallyStore?.collaborativeObserver != nil {
            rallyStore?.collaborativeObserver = nil
        }
        (lineViewModel as? FootballViewModel)?.submitLinkedIntent = nil
        lineViewModel?.collaborativeObserver = nil
        lineViewModel?.collaborativeWritable = false
        rallyStore?.collaborativeWritable = false
        readOnly = true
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
            case .football(let intent):
                guard Self.allowsFootballIntent(intent, isHost: self.session.isHost) else { return false }
                return self.enqueue(.football(intent))
            case .finish:
                guard self.session.isHost else { return false }
                return self.enqueue(.football(.finish))
            default: return false
            }
        }
        applyProjectionToBoard()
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
        rallyStore.collaborativeObserver = { [weak self] intent in
            self?.enqueue(.rally(intent))
        }
    }

    @discardableResult
    private func enqueue(_ intent: PendingOp.Intent) -> Bool {
        let createdAt = Int64(Date().timeIntervalSince1970 * 1_000)
        guard session.isActiveProjectBridge(bridgeID), !readOnly, !recoveryConflict, restoredHead == nil, !session.isEnding,
              let current = projectedCheckpoint(), Self.apply(intent, to: current, at: createdAt) != nil else {
            if recoveryConflict { applyProjectionToBoard() }
            return false
        }
        pending.append(PendingOp(id: UUID().uuidString, intent: intent, createdAt: createdAt))
        guard persistLiveQueue() != nil else {
            pending.removeLast()
            session.showToast(NSLocalizedString("scoreboard_save_failed", comment: ""))
            return false
        }
        refreshPendingCount()
        applyProjectionToBoard()
        sendNextIfPossible()
        return true
    }

    private func refreshPendingCount() {
        pendingCount = pending.count + (restoredHead == nil ? 0 : 1) + (restoredTail == nil ? 0 : 1)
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
        if !writable, !pending.isEmpty || restoredHead != nil {
            pendingReview = pendingPreview()
            pending.removeAll()
            restoredHead = nil
            restoredTail = nil
            sentCommit = nil
            inFlight = nil
            retryTask?.cancel()
            retryTask = nil
            refreshPendingCount()
            clearJournal()
            applyProjectionToBoard()
        }
    }

    // MARK: - Send


    private func applyPending(_ operation: PendingOp, to checkpoint: CoScoreS1Checkpoint) -> CoScoreS1Checkpoint? {
        return Self.apply(operation.intent, to: checkpoint, at: operation.createdAt)
    }

    private func commit(_ operation: PendingOp, from checkpoint: CoScoreS1Checkpoint) -> CoScorePendingCommit {
        return CoScorePendingCommit(opId: operation.id, expectedRevision: baseRevision,
            project: CoScoreS1WireCodec.encode(checkpoint),
            participants: CoScoreS1Display.participants(checkpoint: checkpoint,
                updatedAt: Int64(Date().timeIntervalSince1970 * 1_000)))
    }

    private func persistLiveQueue() -> CoScorePendingCommit? {
        guard let first = pending.first else { return nil }
        let frozen = sentCommit.flatMap { $0.opId == first.id ? $0 : nil }
        let headCheckpoint = frozen.flatMap { CoScoreS1WireCodec.decode($0.project, gameType: gameType) } ?? applyPending(first, to: base)
        guard let headCheckpoint else { return nil }
        let head = frozen ?? commit(first, from: headCheckpoint)
        var checkpoint = headCheckpoint
        var tail: CoScorePendingCommit?
        for operation in pending.dropFirst() {
            guard let next = applyPending(operation, to: checkpoint) else { continue }
            checkpoint = next
            tail = commit(operation, from: checkpoint)
        }
        return session.savePendingQueue(identity, generation: projectStartRevision,
                                        head: head, tail: tail, review: pendingReview, bridge: bridgeID) ? head : nil
    }

    private func sendNextIfPossible() {
        guard session.isActiveProjectBridge(bridgeID) else { return }
        guard !recoveryConflict, inFlight == nil, restoredHead != nil || !pending.isEmpty else {
            if pending.isEmpty, phase == .syncing { phase = readOnly ? .readOnly : .synced }
            return
        }
        guard session.canWrite else {
            if !pending.isEmpty || restoredHead != nil { pendingReview = pendingPreview() }
            pending.removeAll()
            restoredHead = nil
            restoredTail = nil
            sentCommit = nil
            inFlight = nil
            refreshPendingCount()
            applyProjectionToBoard()
            phase = .readOnly
            clearJournal()
            return
        }
        guard session.connectionState == .connected else {
            phase = .reconnecting
            return
        }
        if let restored = restoredHead {
            guard let identity,
                  session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision) else { return }
            inFlight = restored.opId
            sentCommit = restored
            phase = .syncing
            session.sendPending(restored, identity: identity,
                                 projectStartRevision: projectStartRevision, bridge: bridgeID)
            scheduleInFlightRetry(opId: restored.opId)
            return
        }
        while let first = pending.first, sentCommit?.opId != first.id, applyPending(first, to: base) == nil {
            retainReview()
            pending.removeFirst()
        }
        refreshPendingCount()
        if pending.isEmpty {
            clearJournal()
            applyProjectionToBoard()
            phase = readOnly ? .readOnly : .synced
            return
        }
        guard let command = persistLiveQueue() else { return }
        if let identity {
            guard session.sendPending(command, identity: identity,
                projectStartRevision: projectStartRevision, bridge: bridgeID) else { return }
        } else {
            session.sendProjectCommit(opId: command.opId, expectedRevision: command.expectedRevision,
                projectState: command.project, participants: command.participants, bridge: bridgeID)
        }
        sentCommit = command
        inFlight = command.opId
        phase = .syncing
        scheduleInFlightRetry(opId: command.opId)
    }

    private func resendInFlight() {
        guard session.isActiveProjectBridge(bridgeID), let id = inFlight, session.connectionState == .connected, session.canWrite else { return }
        if let restored = restoredHead, restored.opId == id, let identity {
            phase = .syncing
            session.sendPending(restored, identity: identity,
                                 projectStartRevision: projectStartRevision, bridge: bridgeID)
            scheduleInFlightRetry(opId: id)
            return
        }
        if let sentCommit, sentCommit.opId == id, let identity {
            phase = .syncing
            session.sendPending(sentCommit, identity: identity,
                                 projectStartRevision: projectStartRevision, bridge: bridgeID)
            scheduleInFlightRetry(opId: id)
            return
        }
        guard let head = pending.first(where: { $0.id == id }),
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
            participants: CoScoreS1Display.participants(checkpoint: checkpoint, updatedAt: now),
            bridge: bridgeID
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
            if restoredHead?.opId == ack {
                restoredHead = restoredTail
                restoredTail = nil
            }
            sentCommit = nil
            inFlight = nil
            refreshPendingCount()
            retryTask?.cancel()
            retryTask = nil
            if pending.isEmpty && restoredHead == nil { clearJournal() }
            if snapshot.revision >= baseRevision {
                base = checkpoint
                baseRevision = snapshot.revision
            }
            applyProjectionToBoard()
            sendNextIfPossible()
            if pendingCount == 0 { phase = readOnly ? .readOnly : .synced }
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
        if restoredHead != nil { retainReview() }
        base = checkpoint
        baseRevision = snapshot.revision
        if restoredHead != nil {
            recoveryConflict = true
            retryTask?.cancel()
            retryTask = nil
            inFlight = nil
            applyProjectionToBoard()
            return
        }
        applyProjectionToBoard()
        if inFlight != nil {
            retryTask?.cancel()
            retryTask = nil
            inFlight = nil
            sentCommit = nil
            sendNextIfPossible()
        }
    }

    private func handleRejected(_ code: String?) {
        retryTask?.cancel()
        retryTask = nil
        switch code {
        case "NOT_ALLOWED":
            retainReview()
            pending.removeAll()
            restoredHead = nil
            restoredTail = nil
            sentCommit = nil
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
            retainReview()
            pending.removeAll()
            restoredHead = nil
            restoredTail = nil
            sentCommit = nil
            inFlight = nil
            refreshPendingCount()
            phase = .failed(NSLocalizedString("co_score_session_ended", value: "房间已结束", comment: ""))
        case "INVALID_PROJECT_STATE", "STALE_GUEST_SEAT", "PROJECT_STATE_MISMATCH":
            retainReview()
            pending.removeAll()
            restoredHead = nil
            restoredTail = nil
            sentCommit = nil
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

    // MARK: - 待确认操作日志（与篮球 / 专项桥接同一约定）

    private func restorePending() {
        guard let identity,
              session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision),
              let record = session.loadPending(identity, projectStartRevision: projectStartRevision) else { return }
        pendingReview = record.review
        guard let command = record.head else { return }
        restoredHead = command
        restoredTail = record.tail
        refreshPendingCount()
        applyProjectionToBoard()
        if session.connectionState == .connected { sendNextIfPossible() }
    }

    private func pendingPreview() -> String? {
        switch projectedCheckpoint()?.payload {
        case .rally(let state): return "\(state.leftPoints) : \(state.rightPoints)"
        case .line(let state): return "\(state.leftScore) : \(state.rightScore)"
        default: return nil
        }
    }

    private func retainReview() {
        if !pending.isEmpty || restoredHead != nil { pendingReview = pendingPreview() }
    }

    private func clearJournal() {
        guard session.isActiveProjectBridge(bridgeID), let identity else { return }
        session.clearPendingForRoom(identity: identity, matchId: session.room?.matchId ?? "")
    }

    func resolvePending(discard: Bool) {
        guard session.isActiveProjectBridge(bridgeID) else { return }
        if recoveryConflict, !discard { return }
        if discard {
            pending.removeAll()
            restoredHead = nil
            restoredTail = nil
            sentCommit = nil
            inFlight = nil
            recoveryConflict = false
            retryTask?.cancel()
            retryTask = nil
            clearJournal()
            refreshPendingCount()
            applyProjectionToBoard()
            phase = readOnly ? .readOnly : .synced
        } else {
            recoveryConflict = false
            sendNextIfPossible()
        }
    }

    func acknowledgeReview() {
        pendingReview = nil
    }

    private func projectedCheckpoint() -> CoScoreS1Checkpoint? {
        if !recoveryConflict, let pending = restoredTail ?? restoredHead,
           let checkpoint = CoScoreS1WireCodec.decode(pending.project, gameType: gameType) {
            return checkpoint
        }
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
