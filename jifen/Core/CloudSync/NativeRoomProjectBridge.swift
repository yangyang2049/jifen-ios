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
        let id = UUID().uuidString
        let apply: Transform
    }

    let adapter: any NativeRoomProjectAdapter
    let matchID: String
    let isHost: Bool
    @Published private(set) var confirmed: CoScoreProjectState
    @Published private(set) var projected: CoScoreProjectState
    @Published private(set) var readOnly: Bool
    @Published private(set) var pendingCount = 0
    private var revision: Int
    private var edits: [Edit] = []
    private var retry: Task<Void, Never>?
    private var subscriptions = Set<AnyCancellable>()
    private let session: CoScoringSession
    private var attached = true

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
        session.onSnapshotUpdated = { [weak self] in self?.receive($0, conflict: false) }
        session.onSnapshotConflict = { [weak self] in self?.receive($0, conflict: true) }
        session.onWriteRejected = { [weak self] in self?.rejected($0) }
        session.drainPending = { [weak self] timeout in
            let deadline = ContinuousClock.now + .milliseconds(Int(timeout * 1000))
            while let self, !self.edits.isEmpty {
                guard self.attached, ContinuousClock.now < deadline else { return false }
                do { try await Task.sleep(for: .milliseconds(75)) } catch { return false }
            }
            return true
        }
        session.$room.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            self.readOnly = self.session.room?.matchId != self.matchID || !self.session.canWrite
            if self.readOnly { self.dropEdits() }
        }.store(in: &subscriptions)
        session.$connectionState.receive(on: DispatchQueue.main).sink { [weak self] connection in
            if connection == .connected { self?.sendHead() }
        }.store(in: &subscriptions)
    }

    var statusText: String {
        if readOnly { return NSLocalizedString("co_score_board_read_only", comment: "") }
        if pendingCount > 0 { return NSLocalizedString("co_score_board_syncing", comment: "") }
        return NSLocalizedString("co_score_board_synced", comment: "")
    }

    @discardableResult
    func enqueue(_ transform: @escaping Transform) -> Bool {
        guard attached, session.room?.matchId == matchID, session.canWrite, !session.isEnding,
              let next = transform(projected), next != projected, adapter.accepts(next) else { return false }
        edits.append(Edit(apply: transform))
        pendingCount = edits.count
        projected = next
        if edits.count == 1 { sendHead() }
        return true
    }

    private func receive(_ snapshot: CoScoreSnapshot, conflict: Bool) {
        guard attached, snapshot.matchId == matchID, let project = snapshot.projectState, adapter.accepts(project) else { return }
        let ack = snapshot.ackOpId ?? snapshot.opId
        let acknowledged = !conflict && edits.first.map { $0.id == ack } == true
        if acknowledged { edits.removeFirst() }
        let advanced = snapshot.revision > revision
        if snapshot.revision >= revision {
            revision = snapshot.revision
            confirmed = project
        }
        guard acknowledged || advanced || conflict else { return }
        rebase()
        sendHead()
    }

    private func rebase() {
        var state = confirmed
        edits = edits.filter { edit in
            guard let next = edit.apply(state), next != state, adapter.accepts(next) else { return false }
            state = next
            return true
        }
        pendingCount = edits.count
        projected = state
    }

    private func sendHead() {
        retry?.cancel()
        guard attached, session.room?.matchId == matchID, session.canWrite, session.connectionState == .connected,
              let head = edits.first, let next = head.apply(confirmed) else { return }
        session.sendProjectCommit(opId: head.id, expectedRevision: revision, projectState: next,
                                  participants: adapter.participants(next))
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            guard self?.edits.first?.id == head.id else { return }
            self?.sendHead()
        }
    }

    private func rejected(_ code: String?) {
        if ["NOT_ALLOWED", "SESSION_ENDED", "STALE_GUEST_SEAT", "INVALID_PROJECT_STATE", "PROJECT_STATE_MISMATCH"].contains(code ?? "") {
            dropEdits()
            if code == "NOT_ALLOWED" { readOnly = true }
        }
        Task { await session.reconnectIfNeeded() }
    }

    private func dropEdits() {
        retry?.cancel()
        edits.removeAll()
        pendingCount = 0
        projected = confirmed
    }

    func detach() {
        attached = false
        retry?.cancel()
        subscriptions.removeAll()
        session.onSnapshotUpdated = nil
        session.onSnapshotConflict = nil
        session.onWriteRejected = nil
        session.drainPending = nil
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
