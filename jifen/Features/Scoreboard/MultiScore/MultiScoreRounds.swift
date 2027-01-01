import Foundation

struct MultiRoundOptions: Codable, Equatable {
    var count = 4
    var style = MultiScoreboardStyle.default
    var customAdjust = false
}

enum MultiScoreMode: String, Codable, Hashable {
    case continuous
    case rounds = "round_based"

    static func initial(setup: SportsSetupResult?, isRoom: Bool, preferred: Self) -> Self {
        guard !isRoom else { return .continuous }
        guard let setup else { return preferred }
        return setup.multiScoreMode ?? .continuous
    }
}

struct MultiRoundResult: Equatable, Codable, Identifiable {
    let players: [MultiPlayerItem]
    let deltas: [Int]
    /// Includes the settlement marker. Earlier audit events survive even after the undo window expires.
    let actionCount: Int
    var id: Int { actionCount }
}

/// Seat order is stable. A settlement freezes the totals already shown on the board.
/// A nil rounds array is the old continuous/UNO format, while an empty one is round 1.
struct MultiScoreLedger: Equatable {
    var players: [MultiPlayerItem]
    var history: [MultiScoreUndoEntry] = []
    var actions: [String] = []
    var rounds: [MultiRoundResult]?

    var roundNumber: Int { (rounds?.count ?? 0) + 1 }
    var hasPendingRound: Bool {
        guard let rounds else { return false }
        return actions.dropFirst(rounds.last?.actionCount ?? 0).contains {
            $0.contains("|adjust:") || $0.contains("|edit:")
        }
    }

    func delta(at seat: Int) -> Int {
        players[seat].score - (rounds?.last?.players[seat].score ?? 0)
    }

    func total(at seat: Int, replacingDelta value: Int) -> Int? {
        guard rounds != nil, players.indices.contains(seat), (-19998...19998).contains(value) else { return nil }
        let total = players[seat].score - delta(at: seat) + value
        return MultiScoreRules.scoreRange.contains(total) ? total : nil
    }

    private mutating func capture(_ action: String, rename: Bool = false) {
        history.append(.init(scores: players.map(\.score), names: rename ? players.map(\.name) : nil,
                             actionIndex: actions.count))
        if history.count > MultiScoreRules.historyLimit { history.removeFirst() }
        actions.append("\(Int64(Date().timeIntervalSince1970 * 1000))|\(action)")
    }

    @discardableResult
    mutating func edit(seat: Int, total: Int, name: String? = nil) -> Bool {
        guard rounds != nil, players.indices.contains(seat), MultiScoreRules.scoreRange.contains(total) else { return false }
        let newName = (name ?? players[seat].name).trimmingCharacters(in: .whitespacesAndNewlines)
        let change = total - players[seat].score
        let rename = players[seat].name != newName
        guard !newName.isEmpty, rename || change != 0 else { return false }
        capture(change == 0 ? "rename:\(seat)" : "adjust:\(seat):\(change)", rename: rename)
        players[seat].name = newName
        players[seat].score = total
        return true
    }

    mutating func undoRoundOperation() -> Bool {
        guard rounds != nil, let prior = history.last, let index = prior.actionIndex,
              index == actions.count - 1, prior.scores.count == players.count else { return false }
        if rounds?.last?.actionCount == actions.count { rounds?.removeLast() }
        actions.removeLast()
        history.removeLast()
        for seat in players.indices {
            players[seat].score = prior.scores[seat]
            if let names = prior.names { players[seat].name = names[seat] }
        }
        return true
    }

    enum Commit {
        case settle(number: Int)
        case completedOnly
        case finish
    }

    /// Save the candidate before presenting its new round number or closing the match.
    mutating func commit(_ operation: Commit, save: (Self) -> Bool) -> Bool {
        guard rounds != nil else { return false }
        var candidate = self
        switch operation {
        case .settle(let number):
            guard number == roundNumber else { return false }
            candidate.capture("round:\(number)")
            let result = MultiRoundResult(players: players, deltas: players.indices.map { delta(at: $0) },
                                          actionCount: candidate.actions.count)
            candidate.rounds?.append(result)
        case .completedOnly:
            guard let last = rounds?.last, hasPendingRound else { return false }
            for seat in players.indices { candidate.players[seat].score = last.players[seat].score }
            candidate.actions = Array(actions.prefix(last.actionCount))
            candidate.history.removeAll()
        case .finish:
            guard !hasPendingRound, let completed = rounds, !completed.isEmpty else { return false }
        }
        guard save(candidate) else { return false }
        self = candidate
        return true
    }

    static func restoredRounds(_ state: MultiScoreResumeState) -> Self? {
        guard let rounds = state.rounds, MultiScoreCapacity.isValid(state.players.count) else { return nil }
        let seats = state.players.indices
        func valid(_ players: [MultiPlayerItem]) -> Bool {
            players.count == seats.count && players.enumerated().allSatisfy {
                $0.offset == $0.element.id && MultiScoreRules.scoreRange.contains($0.element.score)
                    && !$0.element.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
        guard valid(state.players) else { return nil }
        var previous: MultiRoundResult?
        for (i, row) in rounds.enumerated() {
            guard valid(row.players), row.deltas.count == seats.count,
                  row.actionCount > (previous?.actionCount ?? 0), row.actionCount <= state.intentTimeline.count,
                  state.intentTimeline[row.actionCount - 1].hasSuffix("|round:\(i + 1)"),
                  seats.allSatisfy({ row.deltas[$0] == row.players[$0].score - (previous?.players[$0].score ?? 0) })
            else { return nil }
            previous = row
        }
        let history = state.restoredHistory
        guard history.count <= state.intentTimeline.count, history.enumerated().allSatisfy({ index, entry in
            entry.scores.count == seats.count && entry.scores.allSatisfy(MultiScoreRules.scoreRange.contains)
                && (entry.names == nil || entry.names?.count == seats.count)
                && entry.actionIndex == state.intentTimeline.count - history.count + index
        }) else { return nil }
        // A decodable but inconsistent checkpoint must not overwrite a recoverable draft.
        var scores = Array(repeating: 0, count: seats.count)
        var settled = 0
        let historyStart = state.intentTimeline.count - history.count
        for (index, raw) in state.intentTimeline.enumerated() {
            if index >= historyStart, history[index - historyStart].scores != scores { return nil }
            if index == 0, raw == "reset" { continue }
            let parts = raw.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, Int64(parts[0]) != nil else { return nil }
            let fields = parts[1].split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count >= 2, let number = Int(fields[1]) else { return nil }
            switch fields[0] {
            case "round":
                guard settled < rounds.count, number == settled + 1, rounds[settled].actionCount == index + 1,
                      rounds[settled].players.map(\.score) == scores else { return nil }
                settled += 1
            case "adjust", "edit":
                guard fields.count == 3, seats.contains(number), let change = Int(fields[2]),
                      (-19998...19998).contains(change) else { return nil }
                scores[number] += change
                guard MultiScoreRules.scoreRange.contains(scores[number]) else { return nil }
            case "rename":
                guard fields.count == 2, seats.contains(number) else { return nil }
            default:
                return nil
            }
        }
        guard settled == rounds.count, scores == state.players.map(\.score) else { return nil }
        return Self(players: state.players, history: history, actions: state.intentTimeline, rounds: rounds)
    }
}

extension MultiScoreLedger {
    func roundDisplayFields(finished: Bool) -> [String: ScoreboardDisplayValue] {
        guard let rounds else { return [:] }
        return [
            "multiScoreMode": .string(MultiScoreMode.rounds.rawValue),
            "multiScoreCurrentRound": .integer(finished ? max(1, rounds.count) : roundNumber),
            "multiScoreRoundDeltas": .integers(finished ? rounds.last?.deltas ?? [] : players.indices.map { delta(at: $0) })
        ]
    }

    func roundSnapshot(customAdjust: Bool, landscape: Bool, style: MultiScoreboardStyle?) -> MultiScoreResumeState {
        MultiScoreResumeState(
            players: players, undoHistory: history.map(\.scores), undoEntries: history, intentTimeline: actions,
            unoRoundCount: 0, targetScore: nil, customAdjustEnabled: customAdjust, useLandscapeLayout: landscape,
            rounds: rounds, roundStyle: style
        )
    }

    static func restoredRounds(_ state: MultiScoreResumeState, record: ScoreboardRecord) -> Self? {
        guard record.gameType == .multiScoreboard, let restored = restoredRounds(state),
              (record.extraData?["multiScoreRoundCount"]?.value as? Int ?? restored.rounds?.count) == restored.rounds?.count
        else { return nil }
        return restored
    }

    /// The records list can also finish a paused game without opening the board.
    static func draftForSaving(_ record: ScoreboardRecord, completedOnly: Bool) throws -> ScoreboardRecord {
        guard record.gameType == .multiScoreboard else { return record }
        let state = record.stateSnapshot.flatMap { try? JSONDecoder().decode(MultiScoreResumeState.self, from: $0) }
        guard state?.rounds != nil || record.extraData?["multiScoreMode"]?.value as? String == MultiScoreMode.rounds.rawValue
        else { return record }
        guard let state, var ledger = restoredRounds(state, record: record) else { throw CocoaError(.coderReadCorrupt) }
        let operation: Commit = completedOnly ? .completedOnly :
            (ledger.hasPendingRound ? .settle(number: ledger.roundNumber) : .finish)
        guard ledger.commit(operation, save: { _ in true }) else { throw CocoaError(.coderReadCorrupt) }
        let updated = ledger.roundSnapshot(customAdjust: state.customAdjustEnabled, landscape: state.useLandscapeLayout,
                                           style: state.roundStyle)
        let rebuilt = try updated.record(id: record.id, gameType: .multiScoreboard, startTime: record.startTime,
                                         end: Date(), finished: false)
        var result = record
        result.extraData = (record.extraData ?? [:]).merging(rebuilt.extraData ?? [:]) { _, new in new }
        result.stateSnapshot = rebuilt.stateSnapshot
        result.actions = rebuilt.actions
        result.team1FinalScore = rebuilt.team1FinalScore
        result.team2FinalScore = rebuilt.team2FinalScore
        result.totalScoreChanges = rebuilt.totalScoreChanges
        result.detailedActions = ScoreboardRecordActionAdapter.actions(for: result)
        return result
    }
}
