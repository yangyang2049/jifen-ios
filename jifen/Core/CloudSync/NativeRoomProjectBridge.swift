import Combine
import Foundation

@MainActor
protocol NativeRoomProjectAdapter: AnyObject {
    var gameType: String { get }
    func accepts(_ project: CoScoreProjectState) -> Bool
    func display(_ project: CoScoreProjectState) -> ScoreboardDisplayState?
    func participants(_ project: CoScoreProjectState) -> [CoScoreJSON]
}

@MainActor
final class NativeRoomProjectBridge: ObservableObject {
    typealias Transform = (CoScoreProjectState) -> CoScoreProjectState?

    private struct EditOp {
        let apply: Transform
        /// Settlement bound to a hand/series decision, kept so a dropped
        /// command can be reported even after the round context has moved on.
        let roundAction: SpecialtyAction?
    }

    let adapter: any NativeRoomProjectAdapter
    let matchID: String
    let isHost: Bool
    @Published private(set) var confirmed: CoScoreProjectState
    @Published private(set) var projected: CoScoreProjectState
    @Published private(set) var readOnly: Bool
    @Published private(set) var pendingCount = 0
    /// A restored command collided with another device's revision. We cannot
    /// know whether it was applied, so editing stays blocked for review.
    @Published private(set) var recoveryConflict = false
    /// Non-replayable local score preview retained after permission/project
    /// invalidation; the user acknowledges it explicitly.
    @Published private(set) var pendingReview: String?
    /// A settlement whose round context became stale when its edit was rebased.
    @Published private(set) var rejectedRoundAction: SpecialtyAction?

    private let session: CoScoringSession
    private var engine: CoScoringBridgeEngine<CoScoreProjectState, EditOp>!

    init?(adapter: any NativeRoomProjectAdapter, snapshot: CoScoreSnapshot, session: CoScoringSession? = nil) {
        let session = session ?? .shared
        guard let project = snapshot.projectState, adapter.accepts(project),
              let room = session.room, room.matchId == snapshot.matchId else { return nil }
        self.adapter = adapter
        self.session = session
        isHost = room.role == .host
        matchID = room.matchId
        confirmed = project
        projected = project
        readOnly = !session.canWrite

        self.engine = CoScoringBridgeEngine(
            session: session,
            initialBase: project,
            initialRevision: snapshot.revision,
            hooks: .init(
                decode: { incoming in
                    adapter.accepts(incoming) ? incoming : nil
                },
                encode: { $0 },
                participants: { adapter.participants($0) },
                apply: { edit, state in
                    guard let next = edit.apply(state), next != state, adapter.accepts(next) else { return nil }
                    return next
                },
                canWrite: { [weak session, matchID = room.matchId] in
                    session?.room?.matchId == matchID && session?.canWrite == true
                },
                preview: { state in
                    guard let display = adapter.display(state) else { return nil }
                    return display.teams.prefix(2).map { String($0.score) }.joined(separator: " : ")
                },
                onProjectionChanged: { [weak self] nextProjected in
                    guard let self else { return }
                    self.confirmed = self.engine.base
                    self.projected = nextProjected
                },
                onWritabilityChanged: { [weak self] writable in
                    if !writable {
                        self?.rejectedRoundAction = nil
                    }
                },
                onStateChanged: { [weak self] in
                    self?.syncPublishedState()
                },
                onRebaseCompleted: { [weak self] dropped, remaining in
                    guard let self else { return }
                    if remaining == 0 {
                        self.rejectedRoundAction = dropped.compactMap(\.roundAction).first
                    }
                },
                showNotAllowedToast: false,
                reconnectOnUnknownRejection: true
            )
        )

        self.engine.start()
        syncPublishedState()
    }

    private func syncPublishedState() {
        confirmed = engine.base
        readOnly = engine.readOnly
        pendingCount = engine.pendingCount
        recoveryConflict = engine.recoveryConflict
        pendingReview = engine.pendingReview
    }

    /// 当前项目起始版本；房间抬头限免结算按 `matchId:startRevision` 去重。
    var startRevision: Int { engine.projectStartRevision }

    var statusText: String {
        if recoveryConflict { return NSLocalizedString("co_score_pending_review_title", comment: "") }
        if readOnly { return NSLocalizedString("co_score_board_read_only", comment: "") }
        if pendingCount > 0 { return NSLocalizedString("co_score_board_syncing", comment: "") }
        return NSLocalizedString("co_score_board_synced", comment: "")
    }

    @discardableResult
    func enqueue(_ transform: @escaping Transform, roundAction: SpecialtyAction? = nil) -> Bool {
        let accepted = engine.enqueue(
            EditOp(apply: transform, roundAction: roundAction),
            validateBeforeAppend: true
        )
        if accepted {
            rejectedRoundAction = nil
        }
        return accepted
    }

    /// User decided what to do with a restored conflict or review preview.
    func resolvePending(discard: Bool) {
        if discard {
            rejectedRoundAction = nil
        }
        engine.resolvePending(discard: discard)
    }

    func acknowledgeReview() {
        engine.acknowledgeReview()
    }

    func acknowledgeRoundRejection(_ action: SpecialtyAction) {
        if rejectedRoundAction == action { rejectedRoundAction = nil }
    }

    func rejectRound(_ action: SpecialtyAction) {
        rejectedRoundAction = action
    }

    func detach() {
        rejectedRoundAction = nil
        engine.detach()
    }
}

@MainActor enum CoScoringRoomParticipants {
    static func encode(_ state: ScoreboardDisplayState, at time: Int64) -> [CoScoreJSON] {
        guard let wire = DisplayStateWireCodec.encode(state, atWallClockMilliseconds: time) else { return [] }
        let players = state.players ?? []
        let usesPlayers = !players.isEmpty
        let rows: [(id: String, name: String, score: Int, color: String?, sets: Int?, games: Int?)]
        if usesPlayers {
            rows = players.map { ($0.id, $0.name, $0.score ?? 0, $0.color, nil, nil) }
        } else {
            rows = state.teams.map { ($0.id, $0.name, $0.score, $0.color, $0.sets, $0.games) }
        }
        return rows.enumerated().map { index, seat in
            var fields: [String: CoScoreJSON] = [
                "id": .string(seat.id), "type": .string(usesPlayers ? "player" : "team"),
                "name": .string(seat.name), "score": .n(seat.score), "order": .n(index),
                "color": .string(seat.color ?? (index == 0 ? CoScoreS1Display.team0Color : CoScoreS1Display.team1Color))
            ]
            if let sets = seat.sets { fields["sets"] = .n(sets) }
            if let games = seat.games { fields["games"] = .n(games) }
            if index == 0 { fields["metadata"] = .object(["displayState": CoScoreJSON(any: wire)]) }
            return .object(fields)
        }
    }
}

extension NativeRoomProjectAdapter {
    func participants(_ project: CoScoreProjectState) -> [CoScoreJSON] {
        guard let state = display(project) else { return [] }
        return CoScoringRoomParticipants.encode(state, at: Int64(state.updatedAt))
    }
}
