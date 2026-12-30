import Foundation
import RecordCore
import ScoreCore

enum MultiScoreRules {
    static let scoreRange = -9999 ... 9999

    static let historyLimit = 50

    static func playerCountRange(gameType: GameType) -> ClosedRange<Int> {
        gameType == .uno ? 2 ... 10 : MultiScoreCapacity.minPlayers ... MultiScoreCapacity.maxPlayers
    }

    static func normalizedPlayerCount(_ requested: Int, gameType: GameType) -> Int {
        let range = playerCountRange(gameType: gameType)
        return min(range.upperBound, max(range.lowerBound, requested))
    }

    /// 只有协同 UNO 编辑允许把上限扩展到房间目标分。
    static func clampedScore(_ value: Int, roomUnoTarget: Int? = nil) -> Int {
        let ceiling = max(scoreRange.upperBound, roomUnoTarget ?? scoreRange.upperBound)
        return min(ceiling, max(scoreRange.lowerBound, value))
    }

    static func adjustedScore(_ current: Int, delta: Int) -> Int {
        clampedScore(current + delta)
    }

    static func uniqueLeaderIndex(scores: [Int]) -> Int? {
        guard let best = scores.max(), scores.filter({ $0 == best }).count == 1 else { return nil }
        return scores.firstIndex(of: best)
    }

    static func targetWinnerIndex(scores: [Int], target: Int) -> Int? {
        scores.firstIndex { $0 >= target }
    }
}

struct MultiPlayerItem: Identifiable, Codable, Equatable {
    let id: Int
    var name: String
    var score: Int

    var unoPlayer: UnoSeriesPlayer {
        UnoSeriesPlayer(id: id, name: name, score: score)
    }

    static func restored(index: Int, name: String?, score: Int) -> Self {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Self(
            id: index,
            name: trimmed.isEmpty ? DefaultParticipantNames.numberedPlayer(index + 1) : trimmed,
            score: MultiScoreRules.clampedScore(score)
        )
    }
}

struct MultiScoreUndoEntry: Codable, Equatable {
    let scores: [Int]
    var names: [String]?
    var actionIndex: Int?
    var unoRoundCount: Int?
    var completedUnoGames: [UnoSeriesGame]?
    var unoSeriesActionBase: Int?
    var unoSeriesFinalized: Bool?
    var unoSeriesAwardByPoints: Bool?
}

struct MultiScoreResumeState: Codable, Equatable {
    var schemaVersion = 1
    let players: [MultiPlayerItem]
    let undoHistory: [[Int]]
    var undoEntries: [MultiScoreUndoEntry]?
    let intentTimeline: [String]
    let unoRoundCount: Int
    let targetScore: Int?
    let customAdjustEnabled: Bool
    let useLandscapeLayout: Bool
    var rounds: [MultiRoundResult]?
    var roundStyle: MultiScoreboardStyle?
    var completedUnoGames: [UnoSeriesGame]?
    var unoSeriesActionBase: Int?
    var unoSeriesFinalized: Bool?
    var unoSeriesAwardByPoints: Bool?
}

/// Board-only progress. The persisted v1 snapshot and undo keys remain flat for older clients.
struct UnoBoardProgress: Equatable {
    var roundCount = 0
    var completedGames: [UnoSeriesGame] = []
    var actionBase = 1
    var finalized = false
    var awardByPoints = false

    /// The recap starts with a synthetic action at index 0. Layout toggles are raw history only.
    static func timelineCount(_ actions: [String]) -> Int {
        actions.reduce(into: 1) { count, raw in
            let start = raw.firstIndex(of: "|").map { raw.index(after: $0) } ?? raw.startIndex
            if !raw[start...].hasPrefix("layout:") { count += 1 }
        }
    }

    func snapshot(players: [MultiPlayerItem], actions: [String], target: Int, award: Bool) -> UnoSeriesState {
        UnoSeriesRules.snapshot(
            completed: completedGames,
            players: players.map(\.unoPlayer),
            nextAction: Self.timelineCount(actions),
            totalHands: roundCount,
            target: target,
            award: award,
            initialFrom: actionBase
        )
    }

    mutating func restoreUndo(_ entry: MultiScoreUndoEntry) {
        if let games = entry.completedUnoGames { completedGames = games }
        if let base = entry.unoSeriesActionBase { actionBase = max(1, base) }
        if let value = entry.unoSeriesFinalized { finalized = value }
        if let value = entry.unoSeriesAwardByPoints { awardByPoints = value }
        if let priorRoundCount = entry.unoRoundCount {
            roundCount = max(0, priorRoundCount)
        } else if roundCount > 0 {
            roundCount -= 1
        }
    }
}

extension MultiScoreResumeState {
    var restoredPlayers: [MultiPlayerItem] {
        players.enumerated().map { index, player in
            MultiPlayerItem.restored(index: index, name: player.name, score: player.score)
        }
    }

    var restoredHistory: [MultiScoreUndoEntry] {
        let entries = undoEntries ?? undoHistory.map { MultiScoreUndoEntry(scores: $0) }
        return Array(entries.suffix(MultiScoreRules.historyLimit))
    }

    func progress(for gameType: GameType) -> UnoBoardProgress {
        var progress = UnoBoardProgress(roundCount: max(0, unoRoundCount))
        if gameType == .uno {
            progress.completedGames = completedUnoGames ?? []
            progress.actionBase = max(1, unoSeriesActionBase ?? 1)
            progress.finalized = unoSeriesFinalized ?? false
            progress.awardByPoints = unoSeriesAwardByPoints ?? false
        }
        return progress
    }

    /// Keep the seat-ordered resume payload separate from the ranked rows of a finished UNO record.
    func record(
        id recordId: String, gameType: GameType, startTime gameStartTime: Date,
        end: Date, finished isFinished: Bool
    ) throws -> ScoreboardRecord {
        let isUno = gameType == .uno
        let effectiveTargetScore = targetScore ?? 500
        let uno = progress(for: gameType)
        let unoSeriesState = isUno ? uno.snapshot(
            players: players, actions: intentTimeline, target: effectiveTargetScore,
            award: isFinished && uno.finalized && uno.awardByPoints
        ) : nil
        let unoStandings = unoSeriesState.map { UnoSeriesRules.standings($0) } ?? []
        let useSeriesStandings = isUno && isFinished && !unoStandings.isEmpty
        let recordPlayers: [UnoSeriesPlayer] = useSeriesStandings
            ? unoStandings
            : players.map(\.unoPlayer)
        let playersPayload: [[String: Any]] = recordPlayers.map { player in
            var payload: [String: Any] = [
                "name": player.name,
                "finalScore": player.score,
                "score": player.score,
            ]
            if isUno { payload["playerId"] = player.id }
            return payload
        }
        var extraData: [String: AnyCodable] = [
            "players": AnyCodable(playersPayload),
            "playerCount": AnyCodable(players.count),
        ]
        if gameType == .multiScoreboard {
            extraData["multiScoreCustomAdjustEnabled"] = AnyCodable(customAdjustEnabled)
            if let rounds {
                extraData["multiScoreMode"] = AnyCodable(MultiScoreMode.rounds.rawValue)
                extraData["multiScoreRoundCount"] = AnyCodable(rounds.count)
            }
        }
        let winnerIds = isFinished ? unoSeriesState.map { UnoSeriesRules.winnerIds($0) } ?? [] : []
        if let unoSeriesState {
            extraData["unoTargetScore"] = AnyCodable(effectiveTargetScore)
            extraData["unoRoundCount"] = AnyCodable(unoRoundCount)
            if let encoded = UnoSeriesRecordCodec.encode(unoSeriesState) {
                extraData["unoSeries"] = AnyCodable(encoded)
            }
            extraData["winnerPlayerIds"] = AnyCodable(winnerIds)
        }

        var winner: String?
        var winnerIdentity: ScoreboardWinnerIdentity?
        if isFinished {
            if isUno {
                if winnerIds.count == 1,
                   let index = recordPlayers.firstIndex(where: { $0.id == winnerIds[0] }) {
                    winnerIdentity = .participant(index: index)
                    winner = winnerIdentity?.legacyToken
                }
            } else if let index = MultiScoreRules.uniqueLeaderIndex(scores: players.map(\.score)) {
                winner = "\(index)"
            }
        }

        let scoreCoreGameType: ScoreCore.GameType = gameType == .uno ? .uno : .multiScoreboard

        return ScoreboardRecord(
            id: recordId,
            gameType: gameType,
            startTime: gameStartTime,
            endTime: isFinished ? end : nil,
            duration: end.timeIntervalSince(gameStartTime),
            team1Name: recordPlayers.first?.name ?? gameType.displayName,
            team2Name: recordPlayers.dropFirst().first?.name ?? "",
            team1FinalScore: recordPlayers.first?.score ?? 0,
            team2FinalScore: recordPlayers.dropFirst().first?.score ?? 0,
            team1SetScore: nil,
            team2SetScore: nil,
            winner: winner,
            winnerIdentity: winnerIdentity,
            actions: intentTimeline,
            totalScoreChanges: max(intentTimeline.count, undoEntries?.count ?? undoHistory.count),
            extraData: extraData,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(scoreCoreGameType.rawValue)
            ],
            stateSnapshot: try JSONEncoder().encode(self),
            status: isFinished ? .finished : .draft
        )
    }
}
