import Foundation

/// One room's local pending project writes. The remote revision is the only authority:
/// a restored command keeps its original opId and base revision, and is resent only
/// by a still-authorized device holding the same account/room/role/seat/protocol.
nonisolated struct CoScorePendingIdentity: Codable, Equatable, Hashable, Sendable {
    var accountId: String
    var matchId: String
    var role: String
    var guestSeatId: String?
    var protocolVersion: Int

    init(accountId: String, matchId: String, role: CoScoreRole, guestSeatId: String?, protocolVersion: Int) {
        self.accountId = accountId
        self.matchId = matchId
        self.role = role.rawValue
        self.guestSeatId = role == .guest ? (guestSeatId ?? "") : nil
        self.protocolVersion = protocolVersion
    }

    var scopeKey: String {
        [accountId, matchId, role, guestSeatId ?? "", String(protocolVersion)]
            .map { "\($0.utf8.count):\($0)" }.joined(separator: "|")
    }

    var isValid: Bool {
        !accountId.isEmpty && !matchId.isEmpty && protocolVersion >= 1
            && (role == CoScoreRole.host.rawValue || role == CoScoreRole.guest.rawValue)
            && (role == CoScoreRole.host.rawValue ? guestSeatId == nil : !(guestSeatId ?? "").isEmpty)
    }

    func matches(accountId: String, room: CoScoringSession.RoomState) -> Bool {
        self.accountId == accountId && matchId == room.matchId && role == room.role.rawValue
            && guestSeatId == (room.role == .guest ? (room.guestSeatId ?? "") : nil)
            && protocolVersion == room.protocolVersion
    }
}

/// The protocol accepts at most two retained commits for a project: the original
/// head (which may already be applied) and one cumulative unsent tail whose base
/// is exactly the next revision. The tail is opaque and never reduced again.
nonisolated struct CoScorePendingCommit: Codable, Equatable, Sendable {
    var opId: String
    var expectedRevision: Int
    var project: CoScoreProjectState
    var participants: [CoScoreJSON]
    /// True for a pending command already loaded from the journal. Its payload
    /// is a cumulative checkpoint and must not be reduced again after a conflict.
    var restored: Bool = false
}

nonisolated struct CoScorePendingRoomRecord: Codable, Equatable, Sendable {
    var identity: CoScorePendingIdentity
    /// projectStartRevision of the current game, not the advancing score revision.
    var projectStartRevision: Int
    var commands: [CoScorePendingCommit]
    /// Bounded local score previews/notice for discarded or unreplayable commands.
    var review: String?

    init(identity: CoScorePendingIdentity, projectStartRevision: Int,
         commands: [CoScorePendingCommit], review: String? = nil) {
        self.identity = identity
        self.projectStartRevision = projectStartRevision
        self.commands = commands
        self.review = review
    }

    /// Complete, immutable validation for a record read from disk. Any ambiguity
    /// invalidates replay instead of guessing how many points were accepted.
    func validated() -> Self? {
        guard identity.isValid, projectStartRevision >= 0, commands.count <= 2,
              !commands.isEmpty || review != nil else { return nil }
        if let review {
            let trimmed = review.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed == review, !trimmed.isEmpty, trimmed.count <= 480 else { return nil }
        }
        var ids = Set<String>()
        for command in commands {
            let opId = command.opId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard opId == command.opId, !opId.isEmpty, opId.count <= 160, ids.insert(opId).inserted,
                  command.expectedRevision >= projectStartRevision,
                  !command.project.codec.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  case .object = command.project.payload,
                  !command.participants.isEmpty else { return nil }
        }
        if commands.count == 2 {
            let (next, overflow) = commands[0].expectedRevision.addingReportingOverflow(1)
            guard !overflow, commands[1].expectedRevision == next else { return nil }
        }
        return self
    }

    var hasCommand: Bool { !commands.isEmpty }
    var head: CoScorePendingCommit? { commands.first }
    var tail: CoScorePendingCommit? { commands.count > 1 ? commands.last : nil }

    /// Only live edits may be rebased onto a newer authoritative snapshot.
    /// Once a restored or cumulative head reaches the wire it is frozen: a
    /// conflict can be compared, discarded, retried as-is, or be examined.
    func updating(commands newCommands: [CoScorePendingCommit], review: String? = nil) -> Self? {
        CoScorePendingRoomRecord(identity: identity, projectStartRevision: projectStartRevision,
            commands: newCommands, review: review ?? self.review).validated()
    }

    /// All commits belong to one project generation. A restored head keeps its
    /// payload and base; only a new live command may be appended as its tail.
    func withNewLiveCommand(_ command: CoScorePendingCommit) -> Self? {
        guard let head, head.restored else {
            var cmd = command
            cmd.restored = false
            return updating(commands: [cmd])
        }
        guard command.opId != head.opId else { return nil }
        var next = command
        next.expectedRevision = head.expectedRevision + 1
        return updating(commands: [head, next])
    }

    /// Adds a new live edit after the current tail, compacting everything but
    /// the untouched head and the new cumulative checkpoint. Returns nil when
    /// the edit could not be saved as a safe two-command journal.
    func appendingLive(_ command: CoScorePendingCommit) -> Self? {
        let nextCommands: [CoScorePendingCommit]
        if let head = head {
            var cumulative = command
            cumulative.expectedRevision = max(head.expectedRevision,
                (tail?.expectedRevision ?? head.expectedRevision) + 1)
            nextCommands = [head, cumulative]
        } else {
            nextCommands = [command]
        }
        return updating(commands: nextCommands)
    }
}

/// One private JSON file per account, atomically replaced. Records are scoped by
/// account/room/role/seat/protocol/project generation so a stale write can never
/// be claimed by another identity.
nonisolated final class CoScorePendingJournal: @unchecked Sendable {
    private let directory: URL
    private let queue = DispatchQueue(label: "com.jifen.coScoring.pendingJournal")

    init(directory: URL) {
        self.directory = directory
    }

    private func fileURL(_ accountId: String) -> URL {
        let encoded = accountId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "anonymous"
        return directory.appendingPathComponent("pending-room-\(encoded).json")
    }

    private func read(_ url: URL) -> Data? {
        try? Data(contentsOf: url)
    }

    func load(for identity: CoScorePendingIdentity) -> CoScorePendingRoomRecord? {
        guard identity.isValid else { return nil }
        return queue.sync {
            let url = fileURL(identity.accountId)
            guard let raw = read(url) else { return nil }
            guard let decoded = try? JSONDecoder().decode(CoScorePendingRoomRecord.self, from: raw),
                  decoded.identity == identity, let valid = decoded.validated() else { return nil }
            return valid
        }
    }

    /// Returns false when the atomic write fails. A failed save never erases a
    /// previously durable checkpoint.
    @discardableResult
    func save(_ record: CoScorePendingRoomRecord) -> Bool {
        guard record.identity.isValid, let valid = record.validated(),
              let encoded = try? JSONEncoder().encode(valid) else { return false }
        return queue.sync {
            let url = fileURL(valid.identity.accountId)
            let existing = read(url)
            if existing == encoded { return true }
            if !valid.hasCommand && valid.review == nil {
                if existing == nil { return true }
                return (try? FileManager.default.removeItem(at: url)) != nil
            }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try encoded.write(to: url, options: .atomic)
                return true
            } catch {
                return false
            }
        }
    }

    /// Clears only when the stored record still belongs to the expected room.
    @discardableResult
    func clear(for identity: CoScorePendingIdentity, matchId: String) -> Bool {
        guard identity.isValid, identity.matchId == matchId else { return false }
        return queue.sync {
            let url = fileURL(identity.accountId)
            guard let raw = read(url) else { return true }
            guard let decoded = try? JSONDecoder().decode(CoScorePendingRoomRecord.self, from: raw),
                  decoded.identity.matchId == matchId else { return false }
            return (try? FileManager.default.removeItem(at: url)) != nil
        }
    }

    /// Clears this account's room checkpoint only as the explicit reset path,
    /// including malformed files whose match cannot be read.
    func reset(accountId: String) {
        queue.sync {
            let url = fileURL(accountId)
            if read(url) != nil { try? FileManager.default.removeItem(at: url) }
        }
    }
}
