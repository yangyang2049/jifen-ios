import Foundation
import Combine
import ScoreCore

/// 篮球协同计分桥接：本地原生板 <-> 服务端 basketball.clock.v1 检查点。
///
/// 提交策略（对齐 Android ProjectBoardCoScoring）：
/// - 服务端 revision 是唯一真相；本地只把待确认操作叠加在最新快照上。
/// - 同一操作失败（断线/5xx）保留 opId 重试；版本冲突用最新快照重放，opId 不变。
/// - 收到 ack 才清队列；低版本快照不回退 UI。
@MainActor
final class CoScoringBasketballBridge: ObservableObject {
    enum Phase: Equatable {
        case idle
        case syncing
        case synced
        case readOnly
        case reconnecting
        case failed(String)
    }

    struct PendingOp {
        let id: String
        let intent: BasketballMatchIntent
        let createdAt = Int64(Date().timeIntervalSince1970 * 1_000)
    }

    let store: BasketballSessionStore
    let gameType: String
    private let session: CoScoringSession
    private var base: BasketballProjectCheckpoint
    private var baseRevision: Int
    private var pending: [PendingOp] = []
    private var inFlight: String?
    private var retryTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var readOnly = true
    @Published private(set) var retryTick = 0
    /// 未确认操作数（与 Android pendingOpCount 对齐，用于同步面板）。 */
    @Published private(set) var pendingCount = 0
    /// 恢复的冻结提交遇到他人改动：无法判断是否已提交，暂停编辑待用户核对。
    @Published private(set) var recoveryConflict = false
    /// 撤销权限/换项目时丢弃的本地计分预览，保留到用户点「已核对」。
    @Published private(set) var pendingReview: String?
    private let bridgeID = UUID()
    private var identity: CoScorePendingIdentity?
    private var projectStartRevision = 0
    /// 从日志恢复的队头提交：载荷是累计检查点，不能再基于新快照重放。
    private var restoredTail: CoScorePendingCommit?
    private var restoredHead: CoScorePendingCommit?
    private var sentCommit: CoScorePendingCommit?

    /// 房主断线时仍在本机继续计分，面板显示 Android 同款离线提示。
    var isOfflineScoring: Bool {
        isHost && session.room?.started == true && !session.joined
    }

    var isHost: Bool { session.room?.role == .host }

    /// 只读协作端的原生比分展示（Android CoScoringReadOnlyBoard 同口径：无计分键）。
    var readOnlyDisplayState: ScoreboardDisplayState? {
        let now = Int64(Date().timeIntervalSince1970 * 1_000)
        let participants = CoScoreBasketballDisplay.participants(
            gameType: gameType,
            state: store.state,
            updatedAt: now,
            clockStarted: store.basketballClockStarted
        )
        guard let shared = participants.first?.objectValue?["metadata"]?.objectValue?["displayState"]?.objectValue else {
            return nil
        }
        return DisplayStateWireCodec.decode(shared.mapValues { $0.anyValue })
    }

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

    init?(gameType: String, checkpoint: BasketballProjectCheckpoint, revision: Int,
          session: CoScoringSession? = nil) {
        guard let store = BasketballSessionStore(collaborative: checkpoint, gameType: gameType) else {
            return nil
        }
        let session = session ?? .shared
        self.store = store
        self.gameType = gameType
        self.session = session
        self.base = checkpoint
        self.baseRevision = revision
        store.collaborativeObserver = { [weak self] _, intent in
            self?.enqueue(intent)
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
                    // 重连后保持同一 opId 重发在途操作（服务端幂等，按 opId 结清）。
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
        updateWritability()
        if let snapshot = session.snapshot, snapshot.matchId == session.room?.matchId,
           let remote = snapshot.projectState,
           let checkpoint = CoScoreBasketballCodec.decode(remote, gameType: gameType) {
            self.base = checkpoint
            self.baseRevision = session.snapshot?.revision ?? revision
            store.applyCollaborativeCheckpoint(checkpoint)
        }
        projectStartRevision = session.snapshot?.projectStartRevision ?? session.recovery?.projectStartRevision ?? 0
        identity = session.room.flatMap { session.pendingIdentity(for: $0) }
        session.registerProjectBridge(bridgeID, identity: identity, projectStartRevision: projectStartRevision,
            callbacks: .init(
                onSnapshotUpdated: { [weak self] in self?.handle($0) },
                onSnapshotConflict: { [weak self] in self?.handleConflict($0) },
                onWriteRejected: { [weak self] in self?.handleRejected($0) },
                onPermissionChanged: { [weak self] in self?.applyWritability($0) },
                drainPending: { [weak self] timeout in
                    guard let self else { return true }
                    return await self.awaitPendingDrain(timeout: timeout)
                },
                detach: { [weak self] in self?.detach() }
            ))
        restorePending()
        phase = readOnly ? .readOnly : .synced
    }

    private func refreshPendingCount() {
        pendingCount = pending.count + (restoredHead == nil ? 0 : 1) + (restoredTail == nil ? 0 : 1)
    }

    func detach() {
        retryTask?.cancel()
        retryTask = nil
        session.unregisterProjectBridge(bridgeID)
        store.collaborativeObserver = nil
        store.collaborativeWritable = false
        readOnly = true
        cancellables.removeAll()
    }

    private func updateWritability() {
        applyWritability(session.canWrite)
    }

    private func applyWritability(_ writable: Bool) {
        readOnly = !writable
        store.collaborativeWritable = writable
        if !writable {
            // 降权/离开：立即清空待发写入，不能继续重发旧权限下的操作。
            if !pending.isEmpty || restoredHead != nil { pendingReview = pendingPreview() }
            pending.removeAll()
            restoredHead = nil
            restoredTail = nil
            sentCommit = nil
            inFlight = nil
            retryTask?.cancel()
            retryTask = nil
            refreshPendingCount()
            clearJournal()
        }
        if writable, phase == .readOnly {
            phase = .synced
        } else if !writable, phase != .reconnecting {
            phase = .readOnly
        }
    }

    /// 结束房间前等待本机未确认计分结清；超时返回 false，由会话保留房间。
    func awaitPendingDrain(timeout: TimeInterval) async -> Bool {
        if pendingCount == 0 { return true }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if pendingCount == 0 { return true }
            if !session.canWrite {
                pending.removeAll()
                restoredHead = nil
                restoredTail = nil
                sentCommit = nil
                inFlight = nil
                refreshPendingCount()
                clearJournal()
                return pendingCount == 0
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return pendingCount == 0
    }

    // MARK: - 本地操作 -> 提交

    private func enqueue(_ intent: BasketballMatchIntent) {
        guard session.isActiveProjectBridge(bridgeID), !readOnly, !recoveryConflict, restoredHead == nil, !session.isEnding else {
            // 本地 store 可能已应用该意图；被拒绝时退回权威投影。
            if recoveryConflict { store.applyCollaborativeCheckpoint(base) }
            return
        }
        pending.append(PendingOp(id: UUID().uuidString, intent: intent))
        guard persistLiveQueue() != nil else {
            pending.removeLast()
            session.showToast(NSLocalizedString("scoreboard_save_failed", comment: ""))
            store.applyCollaborativeCheckpoint(Self.projected(base: base, pending: pending) ?? base)
            return
        }
        refreshPendingCount()
        // 以「最新服务端快照 + 全部未确认操作」作为本地显示，避免本地与服务端分叉。
        if let working = Self.projected(base: base, pending: pending) {
            store.applyCollaborativeCheckpoint(working)
        }
        sendNextIfPossible()
    }


    private func applyPending(_ operation: PendingOp, to checkpoint: BasketballProjectCheckpoint) -> BasketballProjectCheckpoint? {
        return Self.apply(operation.intent, to: checkpoint, at: operation.createdAt)
    }

    private func commit(_ operation: PendingOp, from checkpoint: BasketballProjectCheckpoint) -> CoScorePendingCommit {
        return CoScorePendingCommit(opId: operation.id, expectedRevision: baseRevision,
            project: CoScoreBasketballCodec.encode(gameType: gameType, state: checkpoint.state,
                anchorEpochMs: checkpoint.anchorEpochMs, clockStarted: checkpoint.clockStarted),
            participants: CoScoreBasketballDisplay.participants(gameType: gameType, state: checkpoint.state,
                updatedAt: Int64(Date().timeIntervalSince1970 * 1_000), clockStarted: checkpoint.clockStarted))
    }

    private func persistLiveQueue() -> CoScorePendingCommit? {
        guard let first = pending.first else { return nil }
        let frozen = sentCommit.flatMap { $0.opId == first.id ? $0 : nil }
        let headCheckpoint = frozen.flatMap { CoScoreBasketballCodec.decode($0.project, gameType: gameType) } ?? applyPending(first, to: base)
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
            // 权限被撤销：放弃未确认操作，保持只读展示。
            if !pending.isEmpty || restoredHead != nil { pendingReview = pendingPreview() }
            pending.removeAll()
            restoredHead = nil
            restoredTail = nil
            sentCommit = nil
            inFlight = nil
            phase = .readOnly
            refreshPendingCount()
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
            projectedAfterDrop()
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

    /// 断线/丢确认时保持同一 opId 重发；不做新操作前不会重复计分（服务端按 opId 幂等）。
    private func scheduleInFlightRetry(opId: String) {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self, self.inFlight == opId else { return }
            self.resendInFlight()
        }
    }

    private func resendInFlight() {
        guard session.isActiveProjectBridge(bridgeID), let id = inFlight,
              session.connectionState == .connected,
              session.canWrite else { return }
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
        guard pending.first(where: { $0.id == id }) != nil,
              let head = pending.first(where: { $0.id == id }).flatMap({ Self.apply($0.intent, to: base, at: $0.createdAt) })
        else { return }
        phase = .syncing
        session.sendProjectCommit(
            opId: id,
            expectedRevision: baseRevision,
            projectState: CoScoreBasketballCodec.encode(
                gameType: gameType,
                state: head.state,
                anchorEpochMs: head.anchorEpochMs,
                clockStarted: head.clockStarted
            ),
            participants: CoScoreBasketballDisplay.participants(
                gameType: gameType,
                state: head.state,
                updatedAt: Int64(Date().timeIntervalSince1970 * 1_000),
                clockStarted: head.clockStarted
            ),
            bridge: bridgeID
        )
        scheduleInFlightRetry(opId: id)
    }

    // MARK: - 服务端事件

    private func handle(_ snapshot: CoScoreSnapshot) {
        guard snapshot.matchId == session.room?.matchId,
              let remote = snapshot.projectState,
              let checkpoint = CoScoreBasketballCodec.decode(remote, gameType: gameType) else {
            return
        }
        if let ack = snapshot.ackOpId, ack == inFlight {
            // 旧 ACK 只结清该操作；不把更低 revision 的快照回退到 UI。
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
                projectedAfterDrop()
            }
            sendNextIfPossible()
            if pendingCount == 0 { phase = readOnly ? .readOnly : .synced }
            return
        }
        guard snapshot.revision >= baseRevision else { return }
        let advanced = snapshot.revision > baseRevision
        base = checkpoint
        baseRevision = snapshot.revision
        projectedAfterDrop()
        if inFlight == nil {
            phase = readOnly ? .readOnly : .synced
            sendNextIfPossible()
        } else if inFlight != nil, advanced {
            // 新连接首帧/对端更新后仍无本方 ACK：用同一 opId 重发（服务端幂等）。
            retryTask?.cancel()
            retryTask = nil
            resendInFlight()
        }
    }

    private func handleConflict(_ snapshot: CoScoreSnapshot) {
        guard snapshot.matchId == session.room?.matchId,
              snapshot.revision >= baseRevision,
              let remote = snapshot.projectState,
              let checkpoint = CoScoreBasketballCodec.decode(remote, gameType: gameType) else { return }
        base = checkpoint
        baseRevision = snapshot.revision
        if restoredHead != nil {
            // 恢复的累计检查点无法在新快照上重算：暂停发送，留待用户核对。
            retainReview()
            recoveryConflict = true
            retryTask?.cancel()
            retryTask = nil
            inFlight = nil
            store.applyCollaborativeCheckpoint(base)
            return
        }
        if let working = Self.projected(base: base, pending: pending) {
            store.applyCollaborativeCheckpoint(working)
        }
        if inFlight != nil {
            // 保留同一个 opId，用最新版本重放；服务端按事务顺序接受。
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
        case "INVALID_PROJECT_STATE", "STALE_GUEST_SEAT":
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
            // 短暂故障：保留队列，连接恢复后重试。
            inFlight = nil
            phase = .reconnecting
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.sendNextIfPossible()
            }
        }
    }

    /// 断线重连后由房间恢复流程调用。
    func retryPending() {
        sendNextIfPossible()
    }

    // MARK: - 待确认操作日志（与 S1 / 专项桥接同一约定）

    /// 从同一账号/房间/角色/席位/协议/项目代次的日志恢复队头。只恢复冻结
    /// 提交本身，不重放 reducer，也不再基于新快照重算这份累计检查点。
    private func restorePending() {
        guard let identity,
              session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision),
              let record = session.loadPending(identity, projectStartRevision: projectStartRevision) else { return }
        pendingReview = record.review
        guard let command = record.head else { return }
        restoredHead = command
        restoredTail = record.tail
        refreshPendingCount()
        projectedAfterDrop()
        if session.connectionState == .connected { sendNextIfPossible() }
    }

    private func pendingPreview() -> String? {
        let state = store.state
        return "\(state.leftScore) : \(state.rightScore)"
    }

    private func retainReview() {
        if !pending.isEmpty || restoredHead != nil { pendingReview = pendingPreview() }
    }

    private func clearJournal() {
        guard session.isActiveProjectBridge(bridgeID), let identity else { return }
        session.clearPendingForRoom(identity: identity, matchId: session.room?.matchId ?? "")
    }

    /// 用户在核对提示里选择：放弃本地待确认计分，或保留待确认并重试。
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
            projectedAfterDrop()
        } else {
            recoveryConflict = false
            sendNextIfPossible()
        }
    }

    private func projectedAfterDrop() {
        if !recoveryConflict, let pending = restoredTail ?? restoredHead,
           let checkpoint = CoScoreBasketballCodec.decode(pending.project, gameType: gameType) {
            store.applyCollaborativeCheckpoint(checkpoint)
        } else if let working = Self.projected(base: base, pending: pending) {
            store.applyCollaborativeCheckpoint(working)
        } else {
            store.applyCollaborativeCheckpoint(base)
        }
        phase = readOnly ? .readOnly : .synced
    }

    func acknowledgeReview() {
        pendingReview = nil
    }

    // MARK: - 纯投影

    /// 把一个原生 reducer 意图叠加到检查点上（时钟锚点按开始/停止重新钉住）。
    static func apply(
        _ intent: BasketballMatchIntent,
        to incoming: BasketballProjectCheckpoint,
        at timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> BasketballProjectCheckpoint? {
        let now = max(timestamp, incoming.anchorEpochMs)
        let checkpoint = incoming.advanced(to: now)
        let reducer = BasketballMatchReducer()
        let result = reducer.reduce(state: checkpoint.state, intent: intent, at: now)
        guard result.accepted else { return nil }
        var next = BasketballProjectCheckpoint(
            state: result.state,
            anchorEpochMs: checkpoint.anchorEpochMs,
            clockStarted: checkpoint.clockStarted
        )
        let before = checkpoint.state
        let after = result.state
        if after.gameRunning != before.gameRunning
            || after.timeoutActiveSide != before.timeoutActiveSide
            || after.gameTimeSeconds != before.gameTimeSeconds
            || intent == .reset {
            next.anchorEpochMs = now
        }
        if after.gameRunning || after.shotRunning || after.timeoutActiveSide != nil {
            next.clockStarted = true
        }
        if intent == .reset {
            next.clockStarted = false
            next.anchorEpochMs = now
        }
        return next
    }

    static func projected(
        base: BasketballProjectCheckpoint,
        pending: [PendingOp]
    ) -> BasketballProjectCheckpoint? {
        var checkpoint = base
        for op in pending {
            guard let next = apply(op.intent, to: checkpoint, at: op.createdAt) else { return nil }
            checkpoint = next
        }
        return checkpoint
    }

    private static func apply(
        _ intent: BasketballMatchIntent,
        to base: BasketballProjectCheckpoint,
        pending: [PendingOp]
    ) -> BasketballProjectCheckpoint? {
        var checkpoint = base
        for op in pending {
            guard let next = apply(op.intent, to: checkpoint, at: op.createdAt) else { return nil }
            checkpoint = next
        }
        return apply(intent, to: checkpoint)
    }
}
