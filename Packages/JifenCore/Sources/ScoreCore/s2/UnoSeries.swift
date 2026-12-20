import Foundation

/// One completed or open UNO game inside a multi-game series. `from`/`to` are
/// half-open indexes into the match action timeline (which includes the start
/// event at index 0), matching HarmonyOS `helpers/unoSeries.ts`.
public enum UnoSeriesOutcome: String, Codable, Equatable, Sendable {
    case target, agreed, partial
}

public struct UnoSeriesScore: Codable, Equatable, Sendable {
    public var playerId: Int
    public var name: String
    public var finalScore: Int

    public init(playerId: Int, name: String, finalScore: Int) {
        self.playerId = playerId
        self.name = name
        self.finalScore = finalScore
    }
}

public struct UnoSeriesGame: Codable, Equatable, Sendable {
    public var from: Int
    public var to: Int
    public var hands: Int
    public var scores: [UnoSeriesScore]
    public var outcome: UnoSeriesOutcome
    public var winnerId: Int?

    private enum CodingKeys: String, CodingKey {
        case from, to, hands, scores, outcome, winnerId
    }

    public init(
        from: Int,
        to: Int,
        hands: Int,
        scores: [UnoSeriesScore],
        outcome: UnoSeriesOutcome,
        winnerId: Int? = nil
    ) {
        self.from = from
        self.to = to
        self.hands = hands
        self.scores = scores
        self.outcome = outcome
        self.winnerId = winnerId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            from: try container.decodeIfPresent(Int.self, forKey: .from) ?? 1,
            to: try container.decodeIfPresent(Int.self, forKey: .to) ?? 1,
            hands: try container.decodeIfPresent(Int.self, forKey: .hands) ?? 0,
            scores: try container.decodeIfPresent([UnoSeriesScore].self, forKey: .scores) ?? [],
            outcome: try container.decodeIfPresent(UnoSeriesOutcome.self, forKey: .outcome) ?? .partial,
            winnerId: try container.decodeIfPresent(Int.self, forKey: .winnerId)
        )
    }
}

public struct UnoSeriesPlayer: Codable, Equatable, Sendable {
    public var id: Int
    public var name: String
    public var score: Int

    public init(id: Int, name: String, score: Int) {
        self.id = id
        self.name = name
        self.score = score
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, score
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decodeIfPresent(Int.self, forKey: .id) ?? 0,
            name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
            score: try container.decodeIfPresent(Int.self, forKey: .score) ?? 0
        )
    }
}

/// Cross-platform `extraData.unoSeries` payload. `current` always keeps the
/// live seat order; `completedCount` marks how many `games` are closed.
public struct UnoSeriesState: Codable, Equatable, Sendable {
    public var games: [UnoSeriesGame]
    public var current: [UnoSeriesPlayer]
    public var completedCount: Int

    private enum CodingKeys: String, CodingKey {
        case games, current, completedCount
    }

    public init(games: [UnoSeriesGame] = [], current: [UnoSeriesPlayer] = [], completedCount: Int = 0) {
        self.games = games
        self.current = current
        self.completedCount = completedCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            games: try container.decodeIfPresent([UnoSeriesGame].self, forKey: .games) ?? [],
            current: try container.decodeIfPresent([UnoSeriesPlayer].self, forKey: .current) ?? [],
            completedCount: try container.decodeIfPresent(Int.self, forKey: .completedCount) ?? 0
        )
    }
}

public enum UnoSeriesRules {
    /// A unique positive top score leads the open game. Ties and all-zero
    /// boards have no leader, matching HarmonyOS `unoLeader`.
    public static func leader(_ players: [UnoSeriesPlayer]) -> UnoSeriesPlayer? {
        guard let best = players.map(\.score).max(), best > 0 else { return nil }
        let leaders = players.filter { $0.score == best }
        return leaders.count == 1 ? leaders[0] : nil
    }

    public static func snapshot(
        completed: [UnoSeriesGame],
        players: [UnoSeriesPlayer],
        nextAction: Int,
        totalHands: Int,
        target: Int,
        award: Bool,
        initialFrom: Int = 1
    ) -> UnoSeriesState {
        let from = completed.last?.to ?? max(0, initialFrom)
        var games = completed
        if nextAction > from {
            let leader = leader(players)
            let reached = leader.map { $0.score >= target } ?? false
            let winner = reached || award ? leader : nil
            let outcome: UnoSeriesOutcome = reached ? .target : (winner != nil ? .agreed : .partial)
            let completedHands = completed.reduce(0) { $0 + $1.hands }
            games.append(
                UnoSeriesGame(
                    from: from,
                    to: nextAction,
                    hands: max(0, totalHands - completedHands),
                    scores: players.map {
                        UnoSeriesScore(playerId: $0.id, name: $0.name, finalScore: $0.score)
                    },
                    outcome: outcome,
                    winnerId: winner?.id
                )
            )
        }
        return UnoSeriesState(
            games: games,
            current: players,
            completedCount: completed.count
        )
    }

    public static func wins(_ games: [UnoSeriesGame], id: Int) -> Int {
        games.filter { $0.winnerId == id }.count
    }

    public static func hasWins(_ series: UnoSeriesState) -> Bool {
        series.games.contains { $0.winnerId != nil }
    }

    /// One game stands for the whole match and shows its own points; multiple
    /// games switch to games-won once any game has a winner, otherwise keep
    /// cumulative points. A started-but-empty next game keeps the finished
    /// game's scores matched by player id.
    public static func standings(_ series: UnoSeriesState) -> [UnoSeriesPlayer] {
        let games = series.games
        if games.count <= 1 {
            let scores = games.count == 1 ? games[0].scores : []
            return series.current.map { player in
                let row = scores.first { $0.playerId == player.id }
                return UnoSeriesPlayer(
                    id: player.id,
                    name: player.name.isEmpty ? (row?.name ?? "") : player.name,
                    score: row?.finalScore ?? player.score
                )
            }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }
        }
        let byWins = hasWins(series)
        return series.current.map { player in
            UnoSeriesPlayer(
                id: player.id,
                name: player.name,
                score: byWins ? wins(games, id: player.id) : player.score
            )
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }
    }

    public static func winnerIds(_ series: UnoSeriesState) -> [Int] {
        guard hasWins(series) else { return [] }
        let table = standings(series)
        guard let best = table.first?.score else { return [] }
        return table.filter { $0.score == best }.map(\.id)
    }
}
