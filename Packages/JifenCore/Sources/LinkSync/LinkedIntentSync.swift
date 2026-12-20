import Foundation
import LinkCore
import RecordCore
import ScoreCore

public enum LinkedScoreboardIntent: Codable, Equatable, Sendable {
    case rally(RallyMatchIntent)
    case tennis(TennisMatchIntent)
    case archery(ArcheryMatchIntent)
    case eightBall(EightBallIntent)
    case nineBall(NineBallChaseIntent)
    case snooker(SnookerIntent)
    case football(FootballMatchIntent)
    case shotTraining(ShotTrainingIntent)
    case undo(targetOpId: UUID?)
    case finish
    case nextMatch(matchId: UUID, matchGeneration: UInt64)

    /// Counts dropped score edits without counting a finish request, name edit, or clock control.
    public var isScoring: Bool {
        switch self {
        // 九球「转让」（handoff）只选择后续击球人、不动比分，不算得分；必须
        // 排在宽匹配之前，否则会被下面的 chase/tournament 宽 case 吞掉。
        // 带分值的 chase/tournament 事件保持 isScoring，不能误伤。
        case .nineBall(.chaseEvent(_, .handoff)),
             .nineBall(.chaseTransfer(_, .handoff, _, _, _)), .nineBall(.tournamentEvent(_, .handoff)),
             .nineBall(.checkedChaseTransfer(_, .handoff, _, _, _, _, _)), .nineBall(.checkedTournamentEvent(_, .handoff, _, _)):
            false
        case .rally(.pointWon), .rally(.adjustPoints), .rally(.adjustSets),
             // 乒乓红牌 / 羽毛球红牌都会给对方加分，属于得分操作（黄牌仅记录、
             // 判负/取消资格走 finish 语义）。
             .rally(.pingPongAdministrativeAction(.redCard, _)),
             .rally(.badmintonMisconduct(_, .red)),
             .tennis(.pointWon), .tennis(.adjustPoints), .tennis(.adjustGames), .tennis(.adjustSets),
             .archery(.recordArrow), .archery(.completeSet), .archery(.adjustArrowSum), .archery(.adjustSetPoints),
             .eightBall(.addRack), .eightBall(.applyPot), .eightBall(.adminAdjust),
             .nineBall(.chaseEvent), .nineBall(.chaseTransfer), .nineBall(.penaltyFoul), .nineBall(.tournamentEvent),
             .nineBall(.checkedChaseTransfer), .nineBall(.checkedTournamentEvent),
             .nineBall(.deltaTotal), .nineBall(.adminSetTotals), .nineBall(.adminCorrect),
             .snooker(.potBallAsSide), .snooker(.foulFromSide), .snooker(.potBall),
             .snooker(.foul), .snooker(.settleFrame), .snooker(.adminCorrect),
             .football(.goal), .football(.subtractGoal),
             .shotTraining(.recordShot), .shotTraining(.undoLastShot):
            true
        default:
            false
        }
    }

    var needsAuthoritativeSnapshot: Bool {
        switch self {
        case .undo, .finish, .nextMatch: true
        default: false
        }
    }

    // These sport-specific controls bypass the shared finish, undo, and next-match policy.
    var usesSportSpecificSessionControl: Bool {
        switch self {
        case .rally(.finish), .rally(.reset), .tennis(.finish), .tennis(.reset),
             .archery(.finish), .archery(.reset), .eightBall(.finishMatch), .eightBall(.reset),
             .nineBall(.finishMatch), .nineBall(.resetScores), .snooker(.finishMatch), .snooker(.reset),
             .football(.finish), .football(.reset),
             .shotTraining(.finish), .shotTraining(.reset), .shotTraining(.undoLastShot):
            true
        default:
            false
        }
    }
}

public struct LinkOperation: Codable, Equatable, Identifiable, Sendable {
    public let opId: UUID
    public let handle: LinkedMatchHandle
    public let origin: LinkPeer
    public let clientSeq: UInt64
    public let baseRevision: UInt64
    public let createdAtEpochMilliseconds: Int64
    public let intent: LinkedScoreboardIntent
    public var id: UUID { opId }

    public init(
        opId: UUID,
        handle: LinkedMatchHandle,
        origin: LinkPeer,
        clientSeq: UInt64,
        baseRevision: UInt64,
        createdAtEpochMilliseconds: Int64,
        intent: LinkedScoreboardIntent
    ) {
        self.opId = opId
        self.handle = handle
        self.origin = origin
        self.clientSeq = clientSeq
        self.baseRevision = baseRevision
        self.createdAtEpochMilliseconds = createdAtEpochMilliseconds
        self.intent = intent
    }

    // M5 wire layout: [op/session/match UUID bytes, generation, origin,
    // client sequence, base revision, created-at milliseconds, typed intent].
    // Packed binary UUIDs avoid repeating three long UUID strings in commits.
    public func encode(to encoder: Encoder) throws {
        var fields = encoder.unkeyedContainer()
        var ids = withUnsafeBytes(of: opId.uuid) { Data($0) }
        ids.append(withUnsafeBytes(of: handle.sessionId.uuid) { Data($0) })
        ids.append(withUnsafeBytes(of: handle.matchId.uuid) { Data($0) })
        try fields.encode(ids)
        try fields.encode(handle.matchGeneration)
        try fields.encode(origin)
        try fields.encode(clientSeq)
        try fields.encode(baseRevision)
        try fields.encode(createdAtEpochMilliseconds)
        try fields.encode(intent)
    }

    public init(from decoder: Decoder) throws {
        var fields = try decoder.unkeyedContainer()
        let ids = try fields.decode(Data.self)
        let generation = try fields.decode(UInt64.self)
        guard ids.count == 48, generation > 0 else {
            throw DecodingError.dataCorruptedError(in: fields, debugDescription: "Invalid linked operation identity")
        }
        let (opId, sessionId, matchId) = ids.withUnsafeBytes { bytes in
            (
                UUID(uuid: bytes.loadUnaligned(fromByteOffset: 0, as: uuid_t.self)),
                UUID(uuid: bytes.loadUnaligned(fromByteOffset: 16, as: uuid_t.self)),
                UUID(uuid: bytes.loadUnaligned(fromByteOffset: 32, as: uuid_t.self))
            )
        }
        self.init(
            opId: opId,
            handle: LinkedMatchHandle(sessionId: sessionId, matchId: matchId, matchGeneration: generation),
            origin: try fields.decode(LinkPeer.self),
            clientSeq: try fields.decode(UInt64.self),
            baseRevision: try fields.decode(UInt64.self),
            createdAtEpochMilliseconds: try fields.decode(Int64.self),
            intent: try fields.decode(LinkedScoreboardIntent.self)
        )
    }
}

public enum LinkOperationOutcome: String, Codable, Equatable, Sendable {
    case accepted
    case rejected
}

/// Stable wire codes. Presentation and diagnostics can map these to localized copy.
public enum LinkOperationRejectionReason: String, Codable, Sendable {
    case matchFinished
    case sessionInactive
    case invalidBaseRevision
    case reducerRejected
    case intentFamilyMismatch
    case undoTargetUnavailable
    case invalidNextMatch
    case unsupportedSessionControl
}

public struct LinkOperationCommitPayload: Codable, Equatable, Sendable {
    public let committedRevision: UInt64
    public let op: LinkOperation
    public let outcome: LinkOperationOutcome
    public let effectiveEpochMilliseconds: Int64
    public let timeWasClamped: Bool
    public let rejectionReason: String?
    public let stateHash: UInt64
    public let authoritativeSnapshot: LinkedScoreboardSnapshot?
    public let deltaActions: [DetailedScoreAction]
    /// 权威端当前可撤销目标的提示（L-P1-3）：checkpoint 安装会重置手表本地
    /// 重放步，撤销按钮据此判断手机端是否真有可撤目标。旧对端载荷缺该键时
    /// 解码为 nil，手表回退到本地解析。
    public let latestUndoableOperationId: UUID?

    private enum CodingKeys: String, CodingKey {
        case committedRevision = "v"
        case op = "op"
        case outcome = "o"
        case effectiveEpochMilliseconds = "t"
        case timeWasClamped = "c"
        case rejectionReason = "e"
        case stateHash = "h"
        case authoritativeSnapshot = "s"
        case deltaActions = "a"
        case latestUndoableOperationId = "u"
    }

    public init(
        committedRevision: UInt64,
        op: LinkOperation,
        outcome: LinkOperationOutcome,
        effectiveEpochMilliseconds: Int64,
        timeWasClamped: Bool,
        rejectionReason: String? = nil,
        stateHash: UInt64,
        authoritativeSnapshot: LinkedScoreboardSnapshot? = nil,
        deltaActions: [DetailedScoreAction] = [],
        latestUndoableOperationId: UUID? = nil
    ) {
        self.committedRevision = committedRevision
        self.op = op
        self.outcome = outcome
        self.effectiveEpochMilliseconds = effectiveEpochMilliseconds
        self.timeWasClamped = timeWasClamped
        self.rejectionReason = rejectionReason
        self.stateHash = stateHash
        self.authoritativeSnapshot = authoritativeSnapshot
        self.deltaActions = deltaActions
        self.latestUndoableOperationId = latestUndoableOperationId
    }
}

extension LinkOperationCommitPayload: LinkOperationJournalOutcome {
    public var journalOperationID: UUID { op.opId }
    public var journalOperationHandle: LinkedMatchHandle { op.handle }
}

/// The small part of a journal receipt needed to reconcile one submitted Watch operation.
public struct LinkProcessedOperation: Codable, Equatable, Sendable {
    public let opId: UUID
    public let clientSeq: UInt64
    public let committedRevision: UInt64
    public let outcome: LinkOperationOutcome
    public let rejectionReason: String?

    public init(commit: LinkOperationCommitPayload) {
        opId = commit.op.opId
        clientSeq = commit.op.clientSeq
        committedRevision = commit.committedRevision
        outcome = commit.outcome
        rejectionReason = commit.rejectionReason
    }
}

public struct LinkAuthoritativeCheckpoint: Codable, Equatable, Sendable {
    public let handle: LinkedMatchHandle
    public let committedRevision: UInt64
    public let watchClientSeq: UInt64
    public let effectiveEpochMilliseconds: Int64
    public let snapshot: LinkedScoreboardSnapshot
    public let stateHash: UInt64
    public let watchResults: [LinkProcessedOperation]
    /// 权威端当前可撤销目标（见 LinkOperationCommitPayload 同名字段）。
    public let latestUndoableOperationId: UUID?

    public init(
        handle: LinkedMatchHandle,
        committedRevision: UInt64,
        watchClientSeq: UInt64,
        effectiveEpochMilliseconds: Int64,
        snapshot: LinkedScoreboardSnapshot,
        stateHash: UInt64,
        watchResults: [LinkProcessedOperation],
        latestUndoableOperationId: UUID? = nil
    ) {
        self.handle = handle
        self.committedRevision = committedRevision
        self.watchClientSeq = watchClientSeq
        self.effectiveEpochMilliseconds = effectiveEpochMilliseconds
        self.snapshot = snapshot
        self.stateHash = stateHash
        self.watchResults = watchResults
        self.latestUndoableOperationId = latestUndoableOperationId
    }
}

public enum LinkIntentTransition<State> {
    case accepted(state: State, deltaActions: [DetailedScoreAction] = [])
    case rejected(LinkOperationRejectionReason)
}
