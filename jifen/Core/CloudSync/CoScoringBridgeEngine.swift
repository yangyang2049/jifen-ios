import Combine
import Foundation

/// 协同计分三类桥接（Basketball / S1 / NativeRoom）共享的同步阶段状态。
enum CoScoringBridgePhase: Equatable {
    case idle
    case syncing
    case synced
    case readOnly
    case reconnecting
    case failed(String)

    func statusText(readOnly: Bool, recoveryConflict: Bool = false) -> String {
        if recoveryConflict {
            return NSLocalizedString("co_score_pending_review_title", value: "待确认的计分", comment: "")
        }
        switch self {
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
}

/// 桥接引擎的领域适配钩子：把协议编解码、状态投影与 UI 绑定留给各自桥接器，
/// 将队列/台账/重试/ACK/冲突/权限回收/换项目代次门控统一收口到引擎内。
@MainActor
struct CoScoringBridgeHooks<Checkpoint, Op> {
    let decode: (CoScoreProjectState) -> Checkpoint?
    let encode: (Checkpoint) -> CoScoreProjectState
    let participants: (Checkpoint) -> [CoScoreJSON]
    let apply: (Op, Checkpoint) -> Checkpoint?
    let canWrite: () -> Bool
    let preview: (Checkpoint) -> String?
    let onProjectionChanged: (Checkpoint) -> Void
    let onWritabilityChanged: (Bool) -> Void
    let onStateChanged: () -> Void
    var onRebaseCompleted: ((_ dropped: [Op], _ remainingCount: Int) -> Void)? = nil
    var showNotAllowedToast: Bool = true
    var reconnectOnUnknownRejection: Bool = false
}

/// 协同计分统一提交/恢复引擎。
///
/// 统一修复三套旧桥接复制粘贴造成的行为漂移：
/// 1. `handle(_:)` / `handleConflict(_:)` 统一校验 `matchId`、`projectStartRevision` 代次与 `revision >= baseRevision`；
/// 2. 收到 ACK 统一调用 `session.reconcilePendingWithAcknowledgement`；
/// 3. 在途重试统一封顶（`maxRetryCount = 4`），避免断网或丢包时 1.5s 无限空转；
/// 4. 统一处理 `NOT_ALLOWED`、`SESSION_ENDED`、`INVALID_PROJECT_STATE`、`STALE_GUEST_SEAT`、
///    `PROJECT_STATE_MISMATCH`、`PROJECT_CHANGED` 拒绝码。
@MainActor
final class CoScoringBridgeEngine<Checkpoint, Op> {
    struct PendingEntry {
        let id: String
        let op: Op
    }

    nonisolated static var defaultMaxRetryCount: Int { 4 }

    let bridgeID = UUID()
    let session: CoScoringSession
    let matchID: String
    let identity: CoScorePendingIdentity?
    let projectStartRevision: Int

    private let hooks: CoScoringBridgeHooks<Checkpoint, Op>
    private let maxRetryCount: Int
    private let retryIntervalNanoseconds: UInt64

    private(set) var base: Checkpoint
    private(set) var baseRevision: Int
    private(set) var phase: CoScoringBridgePhase = .idle
    private(set) var readOnly = true
    private(set) var pendingCount = 0
    private(set) var recoveryConflict = false
    private(set) var pendingReview: String?

    private var pending: [PendingEntry] = []
    /// 从待确认日志恢复的冻结提交（队头 + 可选累计队尾），不可基于新快照重放。
    private var restored: [CoScorePendingCommit] = []
    private var inFlightOpID: String?
    private var sentCommit: CoScorePendingCommit?
    private var retryTask: Task<Void, Never>?
    private var retryCount = 0
    private var attached = true
    private var cancellables = Set<AnyCancellable>()

    /// 测试可见：暴露当前重试计数，用于验证重试封顶策略。
    var debugRetryCount: Int { retryCount }

    init(
        session: CoScoringSession,
        initialBase: Checkpoint,
        initialRevision: Int,
        maxRetryCount: Int = defaultMaxRetryCount,
        retryIntervalNanoseconds: UInt64 = 1_500_000_000,
        hooks: CoScoringBridgeHooks<Checkpoint, Op>
    ) {
        self.session = session
        self.matchID = session.room?.matchId ?? ""
        self.base = initialBase
        self.baseRevision = initialRevision
        self.maxRetryCount = max(1, maxRetryCount)
        self.retryIntervalNanoseconds = retryIntervalNanoseconds
        self.hooks = hooks
        self.projectStartRevision = session.snapshot?.projectStartRevision
            ?? session.recovery?.projectStartRevision ?? 0
        self.identity = session.room.flatMap { session.pendingIdentity(for: $0) }
    }

    /// 完成订阅、房间注册与日志恢复。调用方在构造完自身引用后立刻调用。
    func start() {
        if let snapshot = session.snapshot,
           matchesRoom(snapshot.matchId),
           let remote = snapshot.projectState,
           let decoded = hooks.decode(remote) {
            base = decoded
            baseRevision = snapshot.revision
        }

        session.$room
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateWritability()
            }
            .store(in: &cancellables)

        session.$connectionState
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self, self.attached else { return }
                if state == .connected {
                    self.retryCount = 0
                    if self.phase == .reconnecting {
                        self.phase = self.readOnly ? .readOnly : .synced
                        self.hooks.onStateChanged()
                    }
                    if self.inFlightOpID != nil {
                        self.resendInFlight()
                    } else {
                        self.sendNextIfPossible()
                    }
                } else if state == .reconnecting || state == .disconnected {
                    if self.hasAnyPending || self.inFlightOpID != nil {
                        self.phase = .reconnecting
                        self.hooks.onStateChanged()
                    }
                }
            }
            .store(in: &cancellables)

        updateWritability(notifyProjection: false)
        session.registerProjectBridge(
            bridgeID,
            identity: identity,
            projectStartRevision: projectStartRevision,
            callbacks: .init(
                onSnapshotUpdated: { [weak self] in self?.handle($0) },
                onSnapshotConflict: { [weak self] in self?.handleConflict($0) },
                onWriteRejected: { [weak self] in self?.handleRejected($0) },
                onPermissionChanged: { [weak self] writable in
                    self?.applyWritability(writable && (self?.hooks.canWrite() ?? false), notifyProjection: true)
                },
                pendingPreview: { [weak self] in
                    self?.pendingPreviewForHandoff()
                },
                drainPending: { [weak self] timeout in
                    guard let self else { return true }
                    return await self.awaitPendingDrain(timeout: timeout)
                },
                detach: { [weak self] in self?.detach() }
            )
        )

        restorePending()
        if phase == .idle {
            phase = readOnly ? .readOnly : .synced
        }
        applyProjection()
        hooks.onStateChanged()
    }

    func detach() {
        attached = false
        dropAllPending(retainReview: true, clearJournal: false)
        session.unregisterProjectBridge(bridgeID)
        readOnly = true
        cancellables.removeAll()
        hooks.onWritabilityChanged(false)
        hooks.onStateChanged()
    }

    /// 当前乐观投影状态（服务端权威快照 + 待确认本地队列 / 恢复检查点）。
    func projectedCheckpoint() -> Checkpoint {
        if !recoveryConflict, let restoredCheckpoint = latestRestoredCheckpoint() {
            return restoredCheckpoint
        }
        var current = base
        for entry in pending {
            if let next = hooks.apply(entry.op, current) {
                current = next
            }
        }
        return current
    }

    @discardableResult
    func enqueue(_ op: Op, validateBeforeAppend: Bool = false) -> Bool {
        guard attached,
              session.isActiveProjectBridge(bridgeID),
              !readOnly,
              !recoveryConflict,
              restored.isEmpty,
              !session.isEnding,
              matchesCurrentRoom(),
              hooks.canWrite() else {
            if recoveryConflict {
                applyProjection()
            }
            return false
        }
        if let identity, !session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision) {
            return false
        }
        if validateBeforeAppend {
            let current = projectedCheckpoint()
            guard hooks.apply(op, current) != nil else { return false }
        }

        pending.append(PendingEntry(id: UUID().uuidString, op: op))
        guard persistLiveQueue() != nil else {
            pending.removeLast()
            session.showToast(NSLocalizedString("scoreboard_save_failed", comment: ""))
            applyProjection()
            return false
        }
        refreshPendingCount()
        applyProjection()
        hooks.onStateChanged()
        sendNextIfPossible()
        return true
    }

    func retryPending() {
        guard attached, session.isActiveProjectBridge(bridgeID), !recoveryConflict else { return }
        cancelRetry()
        retryCount = 0
        if inFlightOpID != nil {
            resendInFlight()
        } else {
            sendNextIfPossible()
        }
    }

    func resolvePending(discard: Bool) {
        guard attached, session.isActiveProjectBridge(bridgeID) else { return }
        if recoveryConflict, !discard { return }
        if discard {
            dropAllPending(retainReview: false, clearJournal: true)
            phase = readOnly ? .readOnly : .synced
            applyProjection()
            hooks.onStateChanged()
        } else {
            recoveryConflict = false
            retryCount = 0
            hooks.onStateChanged()
            sendNextIfPossible()
        }
    }

    func acknowledgeReview() {
        pendingReview = nil
        if !matchID.isEmpty {
            session.clearCarriedPendingReview(for: matchID)
        }
        hooks.onStateChanged()
    }

    func awaitPendingDrain(timeout: TimeInterval) async -> Bool {
        if pendingCount == 0 { return true }
        var triggeredExhaustedRetry = false
        func triggerRetryIfExhausted() {
            guard !triggeredExhaustedRetry,
                  !recoveryConflict,
                  inFlightOpID == nil,
                  retryTask == nil,
                  session.connectionState == .connected,
                  matchesCurrentRoom(),
                  hooks.canWrite() else { return }
            triggeredExhaustedRetry = true
            retryPending()
        }
        triggerRetryIfExhausted()
        let deadline = ContinuousClock.now + .milliseconds(Int(timeout * 1_000))
        while attached, pendingCount > 0, ContinuousClock.now < deadline {
            if !hooks.canWrite() || !matchesCurrentRoom() {
                dropAllPending(retainReview: true, clearJournal: true)
                applyProjection()
                hooks.onStateChanged()
                return pendingCount == 0
            }
            triggerRetryIfExhausted()
            do {
                try await Task.sleep(for: .milliseconds(75))
            } catch {
                return false
            }
        }
        return pendingCount == 0
    }

    // MARK: - 权限与房间校验

    private var hasAnyPending: Bool { !pending.isEmpty || !restored.isEmpty }

    private var activeHeadOpID: String? { restored.first?.opId ?? pending.first?.id }

    private func matchesRoom(_ candidateMatchID: String) -> Bool {
        if !matchID.isEmpty { return candidateMatchID == matchID }
        return candidateMatchID == session.room?.matchId
    }

    private func matchesCurrentRoom() -> Bool {
        if !matchID.isEmpty { return session.room?.matchId == matchID }
        return session.room != nil
    }

    private func updateWritability(notifyProjection: Bool = true) {
        let writable = attached && matchesCurrentRoom() && hooks.canWrite()
        applyWritability(writable, notifyProjection: notifyProjection)
    }

    private func applyWritability(_ writable: Bool, notifyProjection: Bool) {
        let wasReadOnly = readOnly
        readOnly = !writable
        hooks.onWritabilityChanged(writable)
        if !writable {
            let hadPending = hasAnyPending
            dropAllPending(retainReview: true, clearJournal: true)
            if phase != .reconnecting {
                phase = .readOnly
            }
            if notifyProjection && hadPending {
                applyProjection()
            }
        } else if phase == .readOnly {
            phase = .synced
        }
        if wasReadOnly != readOnly || !writable {
            hooks.onStateChanged()
        }
    }

    // MARK: - 队列持久化与发送

    private func makeCommit(opId: String, checkpoint: Checkpoint) -> CoScorePendingCommit {
        CoScorePendingCommit(
            opId: opId,
            expectedRevision: baseRevision,
            project: hooks.encode(checkpoint),
            participants: hooks.participants(checkpoint)
        )
    }

    private func persistLiveQueue() -> CoScorePendingCommit? {
        guard let first = pending.first else { return nil }
        let frozen = sentCommit.flatMap { $0.opId == first.id ? $0 : nil }
        let headCheckpoint = frozen.flatMap { hooks.decode($0.project) } ?? hooks.apply(first.op, base)
        guard let headCheckpoint else { return nil }
        let head = frozen ?? makeCommit(opId: first.id, checkpoint: headCheckpoint)
        var checkpoint = headCheckpoint
        var tail: CoScorePendingCommit?
        for entry in pending.dropFirst() {
            guard let next = hooks.apply(entry.op, checkpoint) else { continue }
            checkpoint = next
            tail = makeCommit(opId: entry.id, checkpoint: checkpoint)
        }
        return session.savePendingQueue(
            identity,
            generation: projectStartRevision,
            head: head,
            tail: tail,
            review: pendingReview,
            bridge: bridgeID
        ) ? head : nil
    }

    private func sendNextIfPossible() {
        guard attached, session.isActiveProjectBridge(bridgeID) else { return }
        guard !recoveryConflict, inFlightOpID == nil, hasAnyPending else {
            if !hasAnyPending, phase == .syncing {
                phase = readOnly ? .readOnly : .synced
                hooks.onStateChanged()
            }
            return
        }
        guard retryCount < maxRetryCount else { return }
        guard matchesCurrentRoom(), hooks.canWrite() else {
            dropAllPending(retainReview: true, clearJournal: true)
            phase = .readOnly
            applyProjection()
            hooks.onStateChanged()
            return
        }
        guard session.connectionState == .connected else {
            phase = .reconnecting
            hooks.onStateChanged()
            return
        }

        if let restoredHead = restored.first {
            guard let identity,
                  session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision) else { return }
            guard session.sendPending(
                restoredHead,
                identity: identity,
                projectStartRevision: projectStartRevision,
                bridge: bridgeID
            ) else { return }
            inFlightOpID = restoredHead.opId
            sentCommit = restoredHead
            phase = .syncing
            hooks.onStateChanged()
            scheduleRetryAfterSend(opId: restoredHead.opId)
            return
        }

        var dropped: [Op] = []
        while let first = pending.first,
              sentCommit?.opId != first.id,
              hooks.apply(first.op, base) == nil {
            retainReview()
            dropped.append(first.op)
            pending.removeFirst()
        }
        if !dropped.isEmpty {
            hooks.onRebaseCompleted?(dropped, pending.count)
        }
        refreshPendingCount()
        if pending.isEmpty {
            clearJournal()
            phase = readOnly ? .readOnly : .synced
            applyProjection()
            hooks.onStateChanged()
            return
        }

        guard let command = persistLiveQueue() else { return }
        if let identity {
            guard session.sendPending(
                command,
                identity: identity,
                projectStartRevision: projectStartRevision,
                bridge: bridgeID
            ) else { return }
        } else {
            session.sendProjectCommit(
                opId: command.opId,
                expectedRevision: command.expectedRevision,
                projectState: command.project,
                participants: command.participants,
                bridge: bridgeID
            )
        }
        sentCommit = command
        inFlightOpID = command.opId
        phase = .syncing
        hooks.onStateChanged()
        scheduleRetryAfterSend(opId: command.opId)
    }

    private func enterRetryExhaustedState() {
        retryTask = nil
        inFlightOpID = nil
        phase = .failed(NSLocalizedString(
            "co_score_request_failed",
            value: "操作失败，请稍后重试",
            comment: ""
        ))
        hooks.onStateChanged()
    }

    private func scheduleRetryAfterSend(opId: String) {
        cancelRetry()
        retryCount += 1
        let exhausted = retryCount >= maxRetryCount
        let interval = retryIntervalNanoseconds
        retryTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: interval)
            } catch {
                return
            }
            guard !Task.isCancelled, let self, self.attached, self.inFlightOpID == opId else { return }
            if exhausted {
                // 达到重试上限后保留冻结的 sentCommit（原 opId/载荷不变），释放 inFlightOpID 并进入
                // 可恢复失败态，供用户或重连/结束流程重新发起幂等发送。
                self.enterRetryExhaustedState()
                return
            }
            self.resendInFlight()
        }
    }

    private func resendInFlight() {
        guard attached,
              session.isActiveProjectBridge(bridgeID),
              !recoveryConflict,
              let opId = inFlightOpID,
              matchesCurrentRoom(),
              session.connectionState == .connected,
              hooks.canWrite() else { return }
        guard retryCount < maxRetryCount else { return }

        if let restoredHead = restored.first, restoredHead.opId == opId, let identity {
            guard session.sendPending(
                restoredHead,
                identity: identity,
                projectStartRevision: projectStartRevision,
                bridge: bridgeID
            ) else { return }
            phase = .syncing
            hooks.onStateChanged()
            scheduleRetryAfterSend(opId: opId)
            return
        }

        if let sentCommit, sentCommit.opId == opId {
            if let identity {
                guard session.sendPending(
                    sentCommit,
                    identity: identity,
                    projectStartRevision: projectStartRevision,
                    bridge: bridgeID
                ) else { return }
            } else {
                session.sendProjectCommit(
                    opId: sentCommit.opId,
                    expectedRevision: sentCommit.expectedRevision,
                    projectState: sentCommit.project,
                    participants: sentCommit.participants,
                    bridge: bridgeID
                )
            }
            phase = .syncing
            hooks.onStateChanged()
            scheduleRetryAfterSend(opId: opId)
            return
        }

        guard let head = pending.first(where: { $0.id == opId }),
              let checkpoint = hooks.apply(head.op, base) else { return }
        let command = makeCommit(opId: opId, checkpoint: checkpoint)
        session.sendProjectCommit(
            opId: command.opId,
            expectedRevision: command.expectedRevision,
            projectState: command.project,
            participants: command.participants,
            bridge: bridgeID
        )
        sentCommit = command
        phase = .syncing
        hooks.onStateChanged()
        scheduleRetryAfterSend(opId: opId)
    }

    // MARK: - 服务端事件处理

    private func handle(_ snapshot: CoScoreSnapshot) {
        guard attached,
              matchesRoom(snapshot.matchId),
              let remote = snapshot.projectState,
              let checkpoint = hooks.decode(remote) else { return }

        let generation = snapshot.projectStartRevision ?? projectStartRevision
        if generation != projectStartRevision {
            // 已切换至新项目：立即作废旧项目队列，禁止跨代次重发。
            dropAllPending(retainReview: true, clearJournal: true)
            applyProjection()
            hooks.onStateChanged()
            return
        }

        let ack = snapshot.ackOpId ?? snapshot.opId
        let matchesHead = ack != nil && (ack == inFlightOpID || ack == activeHeadOpID)
        if matchesHead, let ack {
            let expectedRevision: Int? = {
                if let sentCommit, sentCommit.opId == ack { return sentCommit.expectedRevision }
                if let restoredHead = restored.first, restoredHead.opId == ack { return restoredHead.expectedRevision }
                return baseRevision
            }()
            // 与 CoScoringSession.reconcilePendingWithAcknowledgement 保持一致：
            // 仅当确认版本严格高于该笔提交的 expectedRevision 时才结清队头。
            guard let expectedRevision, snapshot.revision > expectedRevision else { return }
            session.reconcilePendingWithAcknowledgement(snapshot, operationID: ack)
            cancelRetry()
            retryCount = 0
            pending.removeAll { $0.id == ack }
            if restored.first?.opId == ack {
                restored.removeFirst()
            }
            sentCommit = nil
            inFlightOpID = nil
            if snapshot.revision >= baseRevision {
                base = checkpoint
                baseRevision = snapshot.revision
            }
            if !restored.isEmpty {
                refreshPendingCount()
            } else {
                rebasePendingOnBase()
            }
            if !hasAnyPending {
                clearJournal()
            }
            applyProjection()
            sendNextIfPossible()
            if pendingCount == 0 {
                phase = readOnly ? .readOnly : .synced
            }
            hooks.onStateChanged()
            return
        }

        guard snapshot.revision >= baseRevision else { return }
        let advanced = snapshot.revision > baseRevision
        base = checkpoint
        baseRevision = snapshot.revision
        if !hasAnyPending {
            applyProjection()
            phase = readOnly ? .readOnly : .synced
            hooks.onStateChanged()
            return
        }
        if !restored.isEmpty {
            // 恢复的冻结检查点不能基于新快照重算；收到未包含本方 ACK 的高版本时：
            // - 未达重试上限且在途：取消定时器并原样重发；
            // - 已达上限仍处末次超时窗口：保留末次超时任务，绝不 cancelRetry 导致卡死；
            // - 已耗尽：保持可恢复失败态，不得误报 synced 或超额发送。
            if advanced {
                if inFlightOpID != nil {
                    if retryCount < maxRetryCount {
                        cancelRetry()
                        resendInFlight()
                    } else if retryTask == nil {
                        enterRetryExhaustedState()
                    }
                } else if retryCount < maxRetryCount {
                    sendNextIfPossible()
                } else {
                    hooks.onStateChanged()
                }
            }
            return
        }
        if sentCommit == nil {
            rebasePendingOnBase()
        }
        applyProjection()
        if inFlightOpID == nil {
            if retryCount >= maxRetryCount {
                hooks.onStateChanged()
            } else {
                phase = readOnly ? .readOnly : .synced
                hooks.onStateChanged()
                sendNextIfPossible()
            }
        } else if advanced {
            if retryCount < maxRetryCount {
                cancelRetry()
                resendInFlight()
            } else if retryTask == nil {
                enterRetryExhaustedState()
            } else {
                hooks.onStateChanged()
            }
        } else {
            hooks.onStateChanged()
        }
    }

    private func handleConflict(_ snapshot: CoScoreSnapshot) {
        guard attached,
              matchesRoom(snapshot.matchId),
              let remote = snapshot.projectState,
              let checkpoint = hooks.decode(remote) else { return }

        let generation = snapshot.projectStartRevision ?? projectStartRevision
        if generation != projectStartRevision {
            dropAllPending(retainReview: true, clearJournal: true)
            applyProjection()
            hooks.onStateChanged()
            return
        }

        guard snapshot.revision >= baseRevision else { return }
        let advanced = snapshot.revision > baseRevision
        base = checkpoint
        baseRevision = snapshot.revision

        if !restored.isEmpty {
            // 恢复的累计检查点遇到他人改动：暂停编辑，由用户核对决定是否放弃。
            retainReview()
            recoveryConflict = true
            cancelRetry()
            inFlightOpID = nil
            applyProjection()
            hooks.onStateChanged()
            return
        }

        guard !pending.isEmpty else {
            applyProjection()
            hooks.onStateChanged()
            return
        }

        guard advanced || inFlightOpID != nil || sentCommit != nil else { return }
        cancelRetry()
        retryCount = 0
        inFlightOpID = nil
        sentCommit = nil
        rebasePendingOnBase()
        applyProjection()
        hooks.onStateChanged()
        sendNextIfPossible()
    }

    private func handleRejected(_ code: String?) {
        guard attached else { return }
        cancelRetry()
        switch code {
        case "NOT_ALLOWED":
            dropAllPending(retainReview: true, clearJournal: true)
            readOnly = true
            hooks.onWritabilityChanged(false)
            phase = .readOnly
            applyProjection()
            hooks.onStateChanged()
            if hooks.showNotAllowedToast {
                session.showToast(NSLocalizedString(
                    "co_score_board_not_allowed",
                    value: "房主已撤销写权限，当前为只读",
                    comment: ""
                ))
            }
        case "SESSION_ENDED":
            dropAllPending(retainReview: true, clearJournal: true)
            phase = .failed(NSLocalizedString("co_score_session_ended", value: "房间已结束", comment: ""))
            applyProjection()
            hooks.onStateChanged()
        case "INVALID_PROJECT_STATE", "STALE_GUEST_SEAT", "PROJECT_STATE_MISMATCH":
            dropAllPending(retainReview: true, clearJournal: true)
            phase = .failed(NSLocalizedString("co_score_board_resync", value: "状态已变化，正在重新同步", comment: ""))
            applyProjection()
            hooks.onStateChanged()
            Task { await session.reconnectIfNeeded() }
        case "PROJECT_CHANGED":
            dropAllPending(retainReview: true, clearJournal: true)
            applyProjection()
            hooks.onStateChanged()
        default:
            inFlightOpID = nil
            phase = .reconnecting
            hooks.onStateChanged()
            if hooks.reconnectOnUnknownRejection {
                Task { await session.reconnectIfNeeded() }
            } else if retryCount < maxRetryCount {
                let interval = retryIntervalNanoseconds
                retryCount += 1
                retryTask = Task { [weak self] in
                    do {
                        try await Task.sleep(nanoseconds: interval)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled, let self, self.attached else { return }
                    self.sendNextIfPossible()
                }
            }
        }
    }

    // MARK: - 内部辅助

    private func rebasePendingOnBase() {
        var state = base
        var dropped: [Op] = []
        pending = pending.filter { entry in
            guard let next = hooks.apply(entry.op, state) else {
                dropped.append(entry.op)
                return false
            }
            state = next
            return true
        }
        refreshPendingCount()
        if !dropped.isEmpty {
            hooks.onRebaseCompleted?(dropped, pending.count)
        }
        if pending.isEmpty && restored.isEmpty {
            clearJournal()
        }
    }

    private func pendingPreviewForHandoff() -> String? {
        if hasAnyPending {
            return hooks.preview(projectedCheckpoint())
        }
        return pendingReview
    }

    private func restorePending() {
        if let identity,
           session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision),
           let record = session.loadPending(identity, projectStartRevision: projectStartRevision) {
            pendingReview = record.review
            if !record.commands.isEmpty,
               record.commands.allSatisfy({ hooks.decode($0.project) != nil }) {
                restored = record.commands
                refreshPendingCount()
                applyProjection()
                hooks.onStateChanged()
                if session.connectionState == .connected {
                    sendNextIfPossible()
                }
                return
            }
        }
        // 同房间换项目后旧桥被替换：交接旧桥未确认计分预览到新桥，且绝不重发旧项目操作。
        if pendingReview == nil,
           !matchID.isEmpty,
           let carried = session.currentCarriedPendingReview(for: matchID) {
            pendingReview = carried
            hooks.onStateChanged()
        }
    }

    private func latestRestoredCheckpoint() -> Checkpoint? {
        guard let last = restored.last else { return nil }
        return hooks.decode(last.project)
    }

    private func retainReview() {
        guard hasAnyPending else { return }
        pendingReview = hooks.preview(projectedCheckpoint())
    }

    private func dropAllPending(retainReview shouldRetain: Bool, clearJournal shouldClear: Bool) {
        if shouldRetain {
            retainReview()
        }
        cancelRetry()
        retryCount = 0
        recoveryConflict = false
        pending.removeAll()
        restored.removeAll()
        sentCommit = nil
        inFlightOpID = nil
        refreshPendingCount()
        if shouldClear {
            clearJournal()
        }
    }

    private func clearJournal() {
        guard session.isActiveProjectBridge(bridgeID), let identity else { return }
        let roomMatchID = !matchID.isEmpty ? matchID : (session.room?.matchId ?? "")
        session.clearPendingForRoom(identity: identity, matchId: roomMatchID)
    }

    private func refreshPendingCount() {
        pendingCount = pending.count + restored.count
    }

    private func cancelRetry() {
        retryTask?.cancel()
        retryTask = nil
    }

    private func applyProjection() {
        hooks.onProjectionChanged(projectedCheckpoint())
    }
}
