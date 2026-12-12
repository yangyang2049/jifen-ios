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

    init?(gameType: String, checkpoint: BasketballProjectCheckpoint, revision: Int) {
        guard let store = BasketballSessionStore(collaborative: checkpoint, gameType: gameType) else {
            return nil
        }
        self.store = store
        self.gameType = gameType
        self.session = CoScoringSession.shared
        self.base = checkpoint
        self.baseRevision = revision
        store.collaborativeObserver = { [weak self] _, intent in
            self?.enqueue(intent)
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
        session.onPermissionChanged = { [weak self] writable in
            self?.applyWritability(writable)
        }
        session.drainPending = { [weak self] timeout in
            guard let self else { return true }
            return await self.awaitPendingDrain(timeout: timeout)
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
        phase = readOnly ? .readOnly : .synced
    }

    private func refreshPendingCount() {
        pendingCount = pending.count
    }

    func detach() {
        retryTask?.cancel()
        retryTask = nil
        store.collaborativeObserver = nil
        session.onSnapshotUpdated = nil
        session.onSnapshotConflict = nil
        session.onWriteRejected = nil
        session.onPermissionChanged = nil
        session.drainPending = nil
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
            pending.removeAll()
            inFlight = nil
            retryTask?.cancel()
            retryTask = nil
            refreshPendingCount()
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
                inFlight = nil
                refreshPendingCount()
                return pendingCount == 0
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return pendingCount == 0
    }

    // MARK: - 本地操作 -> 提交

    private func enqueue(_ intent: BasketballMatchIntent) {
        guard !readOnly, !session.isEnding else { return }
        pending.append(PendingOp(id: UUID().uuidString, intent: intent))
        refreshPendingCount()
        // 以「最新服务端快照 + 全部未确认操作」作为本地显示，避免本地与服务端分叉。
        if let working = Self.projected(base: base, pending: pending) {
            store.applyCollaborativeCheckpoint(working)
        }
        sendNextIfPossible()
    }

    private func sendNextIfPossible() {
        guard inFlight == nil, !pending.isEmpty else {
            if pending.isEmpty, phase == .syncing { phase = readOnly ? .readOnly : .synced }
            return
        }
        guard session.canWrite else {
            // 权限被撤销：放弃未确认操作，保持只读展示。
            pending.removeAll()
            inFlight = nil
            phase = .readOnly
            return
        }
        guard session.connectionState == .connected else {
            phase = .reconnecting
            return
        }
        // 只把队头意图叠加到权威快照上；后续排队操作只用于本地 UI 投影。
        guard let head = Self.apply(pending[0].intent, to: base) else { return }
        let op = pending[0]
        inFlight = op.id
        phase = .syncing
        session.sendProjectCommit(
            opId: op.id,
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
            )
        )
        scheduleInFlightRetry(opId: op.id)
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
        guard let id = inFlight,
              pending.first(where: { $0.id == id }) != nil,
              session.connectionState == .connected,
              session.canWrite,
              let head = pending.first(where: { $0.id == id }).flatMap({ Self.apply($0.intent, to: base) })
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
            )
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
            inFlight = nil
            refreshPendingCount()
            retryTask?.cancel()
            retryTask = nil
            if snapshot.revision >= baseRevision {
                base = checkpoint
                baseRevision = snapshot.revision
                if let working = Self.projected(base: base, pending: pending) {
                    store.applyCollaborativeCheckpoint(working)
                }
            }
            sendNextIfPossible()
            if pending.isEmpty { phase = readOnly ? .readOnly : .synced }
            return
        }
        guard snapshot.revision >= baseRevision else { return }
        let advanced = snapshot.revision > baseRevision
        base = checkpoint
        baseRevision = snapshot.revision
        if let working = Self.projected(base: base, pending: pending) {
            store.applyCollaborativeCheckpoint(working)
        }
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
        if let working = Self.projected(base: base, pending: pending) {
            store.applyCollaborativeCheckpoint(working)
        }
        if inFlight != nil {
            // 保留同一个 opId，用最新版本重放；服务端按事务顺序接受。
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
        case "INVALID_PROJECT_STATE", "STALE_GUEST_SEAT":
            pending.removeAll()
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

    // MARK: - 纯投影

    /// 把一个原生 reducer 意图叠加到检查点上（时钟锚点按开始/停止重新钉住）。
    static func apply(
        _ intent: BasketballMatchIntent,
        to incoming: BasketballProjectCheckpoint
    ) -> BasketballProjectCheckpoint? {
        let now = Int64(Date().timeIntervalSince1970 * 1_000)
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
            guard let next = apply(op.intent, to: checkpoint) else { return nil }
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
            guard let next = apply(op.intent, to: checkpoint) else { return nil }
            checkpoint = next
        }
        return apply(intent, to: checkpoint)
    }
}
