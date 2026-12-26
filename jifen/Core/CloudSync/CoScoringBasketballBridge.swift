import Foundation
import Combine
import ScoreCore

/// 篮球协同计分桥接：本地原生板 <-> 服务端 basketball.clock.v1 检查点。
///
/// 队列/台账/重试/冲突/权限回收统一委托给 `CoScoringBridgeEngine`，
/// 本文件仅负责篮球检查点投影、store 绑定与纯 reducer 规则。
@MainActor
final class CoScoringBasketballBridge: ObservableObject {
    typealias Phase = CoScoringBridgePhase

    struct PendingOp {
        let id: String
        let intent: BasketballMatchIntent
        let createdAt: Int64
    }

    let store: BasketballSessionStore
    let gameType: String
    private let session: CoScoringSession
    private var engine: CoScoringBridgeEngine<BasketballProjectCheckpoint, PendingOp>!

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var readOnly = true
    @Published private(set) var retryTick = 0
    /// 未确认操作数（与 Android pendingOpCount 对齐，用于同步面板）。
    @Published private(set) var pendingCount = 0
    /// 恢复的冻结提交遇到他人改动：无法判断是否已提交，暂停编辑待用户核对。
    @Published private(set) var recoveryConflict = false
    /// 撤销权限/换项目时丢弃的本地计分预览，保留到用户点「已核对」。
    @Published private(set) var pendingReview: String?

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
        phase.statusText(readOnly: readOnly)
    }

    var debugRetryCount: Int { engine.debugRetryCount }

    init?(
        gameType: String,
        checkpoint: BasketballProjectCheckpoint,
        revision: Int,
        session: CoScoringSession? = nil
    ) {
        let session = session ?? .shared
        guard let store = BasketballSessionStore(
            collaborative: checkpoint,
            gameType: gameType,
            at: session.basketballNow
        ) else {
            return nil
        }
        self.store = store
        self.gameType = gameType
        self.session = session

        self.engine = CoScoringBridgeEngine(
            session: session,
            initialBase: checkpoint,
            initialRevision: revision,
            hooks: .init(
                decode: { CoScoreBasketballCodec.decode($0, gameType: gameType) },
                encode: { cp in
                    CoScoreBasketballCodec.encode(
                        gameType: gameType,
                        state: cp.state,
                        anchorEpochMs: cp.anchorEpochMs,
                        clockStarted: cp.clockStarted
                    )
                },
                participants: { [weak session] cp in
                    CoScoreBasketballDisplay.participants(
                        gameType: gameType,
                        state: cp.state,
                        updatedAt: session?.basketballNow ?? Int64(Date().timeIntervalSince1970 * 1_000),
                        clockStarted: cp.clockStarted
                    )
                },
                apply: { op, cp in
                    Self.apply(op.intent, to: cp, at: op.createdAt)
                },
                canWrite: { [weak session] in
                    session?.canWrite == true
                },
                preview: { cp in
                    "\(cp.state.leftScore) : \(cp.state.rightScore)"
                },
                onProjectionChanged: { [weak self] cp in
                    guard let self else { return }
                    self.store.applyCollaborativeCheckpoint(cp, at: self.session.basketballNow)
                },
                onWritabilityChanged: { [weak self] writable in
                    self?.store.collaborativeWritable = writable
                },
                onStateChanged: { [weak self] in
                    self?.syncPublishedState()
                },
                showNotAllowedToast: true
            )
        )

        store.collaborativeObserver = { [weak self] _, intent in
            guard let self else { return }
            let op = PendingOp(id: UUID().uuidString, intent: intent, createdAt: self.session.basketballNow)
            self.engine.enqueue(op, validateBeforeAppend: false)
        }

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
        store.collaborativeObserver = nil
        store.collaborativeWritable = false
        engine.detach()
    }

    /// 结束房间前等待本机未确认计分结清；超时返回 false，由会话保留房间。
    func awaitPendingDrain(timeout: TimeInterval) async -> Bool {
        await engine.awaitPendingDrain(timeout: timeout)
    }

    /// 断线重连后由房间恢复流程调用。
    func retryPending() {
        engine.retryPending()
    }

    /// 用户在核对提示里选择：放弃本地待确认计分，或保留待确认并重试。
    func resolvePending(discard: Bool) {
        engine.resolvePending(discard: discard)
    }

    func acknowledgeReview() {
        engine.acknowledgeReview()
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
}
