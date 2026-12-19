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

    private struct Edit {
        let id: String
        let apply: Transform?
        /// Present when this command came back from the pending journal. Its
        /// payload is a cumulative checkpoint and must not be reduced again.
        let restored: CoScorePendingCommit?
        /// Settlement bound to a hand/series decision, kept so a dropped
        /// command can be reported even after the round context has moved on.
        var roundAction: SpecialtyAction? = nil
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
    private var revision: Int
    private var edits: [Edit] = []
    private var sentHead: CoScorePendingCommit?
    private var retry: Task<Void, Never>?
    private var retryCount = 0
    private var subscriptions = Set<AnyCancellable>()
    private let session: CoScoringSession
    private var attached = true
    private let bridgeID = UUID()
    private var identity: CoScorePendingIdentity?
    private var projectStartRevision = 0

    init?(adapter: any NativeRoomProjectAdapter, snapshot: CoScoreSnapshot, session: CoScoringSession? = nil) {
        let session = session ?? .shared
        guard let project = snapshot.projectState, adapter.accepts(project),
              let room = session.room, room.matchId == snapshot.matchId else { return nil }
        self.adapter = adapter
        self.session = session
        isHost = room.role == .host
        matchID = room.matchId
        revision = snapshot.revision
        confirmed = project
        projected = project
        readOnly = !session.canWrite
        projectStartRevision = snapshot.projectStartRevision ?? session.recovery?.projectStartRevision ?? 0
        identity = session.pendingIdentity(for: room)
        session.registerProjectBridge(bridgeID, identity: identity, projectStartRevision: projectStartRevision,
            callbacks: .init(
                onSnapshotUpdated: { [weak self] in self?.receive($0, conflict: false) },
                onSnapshotConflict: { [weak self] in self?.receive($0, conflict: true) },
                onWriteRejected: { [weak self] in self?.rejected($0) },
                drainPending: { [weak self] timeout in
                    let deadline = ContinuousClock.now + .milliseconds(Int(timeout * 1000))
                    while let self, self.attached, self.pendingCount > 0, ContinuousClock.now < deadline {
                        do { try await Task.sleep(for: .milliseconds(75)) } catch { return false }
                    }
                    return self?.pendingCount == 0
                },
                detach: { [weak self] in self?.detach() }
            ))
        session.$room.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            self.readOnly = self.session.room?.matchId != self.matchID || !self.session.canWrite
            if self.readOnly { self.dropEdits(review: true) }
        }.store(in: &subscriptions)
        session.$connectionState.receive(on: DispatchQueue.main).sink { [weak self] connection in
            guard let self, self.attached, connection == .connected else { return }
            self.sendHead()
        }.store(in: &subscriptions)
        restorePending()
    }

    /// 当前项目起始版本；房间抬头限免结算按 `matchId:startRevision` 去重。
    var startRevision: Int { projectStartRevision }

    var statusText: String {
        if recoveryConflict { return NSLocalizedString("co_score_pending_review_title", comment: "") }
        if readOnly { return NSLocalizedString("co_score_board_read_only", comment: "") }
        if pendingCount > 0 { return NSLocalizedString("co_score_board_syncing", comment: "") }
        return NSLocalizedString("co_score_board_synced", comment: "")
    }

    @discardableResult
    func enqueue(_ transform: @escaping Transform, roundAction: SpecialtyAction? = nil) -> Bool {
        guard attached, !readOnly, !recoveryConflict, session.room?.matchId == matchID,
              session.canWrite, !session.isEnding, edits.first?.restored == nil,
              let next = transform(projected), next != projected, adapter.accepts(next) else { return false }
        if let identity, !session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision) {
            return false
        }
        let edit = Edit(id: UUID().uuidString, apply: transform, restored: nil, roundAction: roundAction)
        edits.append(edit)
        guard persistLiveQueue() != nil else {
            edits.removeLast()
            session.showToast(NSLocalizedString("scoreboard_save_failed", comment: ""))
            return false
        }
        pendingCount = edits.count
        rejectedRoundAction = nil
        projected = next
        if edits.count == 1 { sendHead() }
        return true
    }

    private func receive(_ snapshot: CoScoreSnapshot, conflict: Bool) {
        guard attached, snapshot.matchId == matchID, let project = snapshot.projectState, adapter.accepts(project) else { return }
        let generation = snapshot.projectStartRevision ?? projectStartRevision
        if generation != projectStartRevision {
            // Another game is authoritative. Never resend this game's queue to it.
            dropEdits(review: true)
            return
        }
        if conflict { handleConflict(snapshot, project: project); return }
        let ack = snapshot.ackOpId ?? snapshot.opId
        let acknowledged = edits.first.map { $0.id == ack } == true
        if acknowledged {
            session.reconcilePendingWithAcknowledgement(snapshot, operationID: ack)
        }
        if snapshot.revision < revision {
            if acknowledged { settleHead() }
            return
        }
        let advanced = snapshot.revision > revision
        revision = snapshot.revision
        confirmed = project
        if acknowledged {
            settleHead()
            return
        }
        if edits.isEmpty {
            projected = confirmed
            return
        }
        if edits.first?.restored != nil {
            // A snapshot without our opId does not prove the restored head was
            // accepted. Resend it unchanged; never rebase a frozen checkpoint.
            if advanced { resendRestoredHead() }
            return
        }
        guard advanced else { return }
        if sentHead == nil { rebase() }
        sendHead()
    }

    private func settleHead() {
        retry?.cancel()
        retry = nil
        retryCount = 0
        edits.removeFirst()
        sentHead = nil
        pendingCount = edits.count
        if let remaining = edits.last?.restored {
            projected = remaining.project
        } else {
            rebase()
        }
        sendHead()
    }

    private func handleConflict(_ snapshot: CoScoreSnapshot, project: CoScoreProjectState) {
        guard snapshot.revision >= revision else { return }
        let advanced = snapshot.revision > revision
        revision = snapshot.revision
        confirmed = project
        guard let head = edits.first else {
            projected = confirmed
            return
        }
        if head.restored != nil {
            pendingReview = localPreview()
            projected = confirmed
            recoveryConflict = true
            retry?.cancel()
            return
        }
        // A conflict can arrive after a broadcast of the same revision.
        guard advanced || sentHead != nil else { return }
        sentHead = nil
        rebase()
        sendHead()
    }

    private func rebase() {
        var state = confirmed
        var staleRound: SpecialtyAction?
        edits = edits.filter { edit in
            if edit.restored != nil { return false }
            guard let apply = edit.apply, let next = apply(state), next != state, adapter.accepts(next) else {
                if staleRound == nil { staleRound = edit.roundAction }
                return false
            }
            state = next
            return true
        }
        pendingCount = edits.count
        if edits.isEmpty { rejectedRoundAction = staleRound }
        projected = state
        if edits.isEmpty { clearJournal() }
    }

    private func persistLiveQueue() -> CoScorePendingCommit? {
        guard let first = edits.first else { return nil }
        let head: CoScorePendingCommit
        if let sentHead, sentHead.opId == first.id {
            head = sentHead
        } else {
            guard let checkpoint = first.apply?(confirmed) else { return nil }
            head = .init(opId: first.id, expectedRevision: revision, project: checkpoint,
                         participants: adapter.participants(checkpoint))
        }
        var checkpoint = head.project
        var tail: CoScorePendingCommit?
        for edit in edits.dropFirst() {
            guard let next = edit.apply?(checkpoint), next != checkpoint, adapter.accepts(next) else { continue }
            checkpoint = next
            tail = .init(opId: edit.id, expectedRevision: revision, project: next,
                         participants: adapter.participants(next))
        }
        return session.savePendingQueue(identity, generation: projectStartRevision,
                                        head: head, tail: tail, review: pendingReview, bridge: bridgeID) ? head : nil
    }

    private func sendHead() {
        retry?.cancel()
        guard attached, !recoveryConflict, session.room?.matchId == matchID, session.canWrite,
              session.connectionState == .connected, let head = edits.first else { return }
        if let identity, !session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision) {
            return
        }
        guard let command = head.restored ?? persistLiveQueue() else { return }
        if let identity {
            guard session.sendPending(command, identity: identity,
                projectStartRevision: projectStartRevision, bridge: bridgeID) else { return }
        } else {
            session.sendProjectCommit(opId: command.opId, expectedRevision: command.expectedRevision,
                projectState: command.project, participants: command.participants, bridge: bridgeID)
        }
        sentHead = command
        retryCount += 1
        guard retryCount < 4 else { return }
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            guard let self, self.attached, self.edits.first?.id == command.opId else { return }
            self.sendHead()
        }
    }

    private func resendRestoredHead() {
        guard let head = edits.first, let restored = head.restored, let identity,
              !recoveryConflict, session.connectionState == .connected, session.canWrite else { return }
        retryCount += 1
        guard retryCount < 4 else { return }
        _ = session.sendPending(restored, identity: identity,
            projectStartRevision: projectStartRevision, bridge: bridgeID)
        retry?.cancel()
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            guard let self, self.attached, self.edits.first?.id == restored.opId else { return }
            self.sendHead()
        }
    }

    private func rejected(_ code: String?) {
        switch code {
        case "NOT_ALLOWED":
            dropEdits(review: true)
            readOnly = true
        case "SESSION_ENDED":
            dropEdits(review: true)
        case "STALE_GUEST_SEAT", "INVALID_PROJECT_STATE", "PROJECT_STATE_MISMATCH":
            dropEdits(review: true)
            Task { await session.reconnectIfNeeded() }
        case "PROJECT_CHANGED":
            dropEdits(review: true)
        default:
            Task { await session.reconnectIfNeeded() }
        }
    }

    private func dropEdits(review: Bool = false) {
        if review, !edits.isEmpty { pendingReview = localPreview() }
        retry?.cancel()
        retry = nil
        retryCount = 0
        recoveryConflict = false
        edits.removeAll()
        rejectedRoundAction = nil
        sentHead = nil
        pendingCount = 0
        projected = confirmed
        clearJournal()
    }

    private func localPreview() -> String? {
        guard let state = adapter.display(projected) else { return nil }
        return state.teams.prefix(2).map { String($0.score) }.joined(separator: " : ")
    }

    private func clearJournal() {
        guard session.isActiveProjectBridge(bridgeID), let identity else { return }
        session.clearPendingForRoom(identity: identity, matchId: matchID)
    }

    private func restorePending() {
        guard let identity, session.pendingWritesAllowed(identity, projectStartRevision: projectStartRevision),
              let record = session.loadPending(identity, projectStartRevision: projectStartRevision) else { return }
        pendingReview = record.review
        guard !record.commands.isEmpty, record.commands.allSatisfy({ adapter.accepts($0.project) }) else { return }
        edits = record.commands.map { Edit(id: $0.opId, apply: nil, restored: $0) }
        pendingCount = edits.count
        projected = record.tail?.project ?? record.commands[0].project
        if session.connectionState == .connected { sendHead() }
    }

    /// User decided what to do with a restored conflict or review preview.
    func resolvePending(discard: Bool) {
        guard session.isActiveProjectBridge(bridgeID) else { return }
        if recoveryConflict, !discard { return }
        if discard {
            dropEdits()
        } else {
            recoveryConflict = false
            sendHead()
        }
    }

    func acknowledgeReview() {
        pendingReview = nil
    }

    func acknowledgeRoundRejection(_ action: SpecialtyAction) {
        if rejectedRoundAction == action { rejectedRoundAction = nil }
    }

    func rejectRound(_ action: SpecialtyAction) {
        rejectedRoundAction = action
    }

    func detach() {
        attached = false
        readOnly = true
        retry?.cancel()
        subscriptions.removeAll()
        session.unregisterProjectBridge(bridgeID)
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
