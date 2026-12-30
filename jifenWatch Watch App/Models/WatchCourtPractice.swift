import Foundation
import RecordCore
import ScoreCore

enum WatchCourtPractice: String, Identifiable {
    case douniu, shooting
    var id: String { rawValue }
    var gameType: WatchGameType { self == .douniu ? .douniu : .footballShootingTraining }
    var draftKey: String { "watch.practice.v1." + rawValue }
}

/// Standalone play only. The finished record uses the existing durable Watch transfer queue.
enum WatchPracticeDraft: Codable, Equatable {
    case court(DouniuState)
    case shooting(id: String, state: FootballShootingTrainingState, endedAt: Int64? = nil)

    var finished: Bool {
        switch self {
        case .court(let state): state.finished
        case .shooting(_, let state, _): state.finished
        }
    }

    func record(at now: Int64) -> WatchScoreboardRecord? {
        guard finished else { return nil }
        switch self {
        case .court(let state):
            let players = state.players.map { RecordParticipantScore(name: $0.name, score: $0.score) }
            guard players.count >= 2 else { return nil }
            return WatchScoreboardRecord(canonical: CanonicalMatchRecord(
                id: state.id, kind: .sport(.douniu), source: .watchLocal,
                startEpochMilliseconds: state.startedAt, endEpochMilliseconds: state.endedAt,
                durationSeconds: Double(max(0, state.endedAt - state.startedAt)) / 1000,
                team1Name: players[0].name, team2Name: players[1].name,
                team1FinalScore: players[0].score, team2FinalScore: players[1].score,
                winnerIdentity: state.winnerId > 0 ? .participant(index: state.winnerId - 1) : nil,
                totalScoreChanges: state.players.reduce(0) { $0 + $1.makes },
                participants: players, projectConfiguration: ["douniuSnapshot": DouniuRules.serializeState(state)]
            ))
        case .shooting(let id, let state, let endedAt):
            guard let data = try? JSONEncoder().encode(state), let snapshot = String(data: data, encoding: .utf8) else { return nil }
            let startMillis = state.startTime.timeIntervalSince1970 * 1000
            let start = Int64(startMillis.rounded())
            let minEnd = Int64(ceil(startMillis))
            let end = max(minEnd, endedAt ?? now)
            let counts = state.counts
            return WatchScoreboardRecord(canonical: CanonicalMatchRecord(
                id: id, kind: .sport(.footballShootingTraining), source: .watchLocal,
                startEpochMilliseconds: start, endEpochMilliseconds: end,
                durationSeconds: Double(max(0, end - start)) / 1000,
                team1Name: NSLocalizedString("football_shooting_miss", comment: ""),
                team2Name: NSLocalizedString("football_shooting_made", comment: ""),
                team1FinalScore: counts.totalMiss, team2FinalScore: counts.totalMade,
                totalScoreChanges: counts.totalShots, projectConfiguration: ["shootingSnapshot": snapshot]
            ))
        }
    }
}
