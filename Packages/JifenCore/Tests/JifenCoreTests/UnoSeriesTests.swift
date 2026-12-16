import Foundation
import Testing
import ScoreCore

@Suite struct UnoSeriesTests {
    @Test func snapshotRequiresPositiveUniqueLeaderAndTracksOutcome() {
        let players = [
            UnoSeriesPlayer(id: 0, name: "A", score: 0),
            UnoSeriesPlayer(id: 1, name: "B", score: 0)
        ]
        #expect(UnoSeriesRules.leader(players) == nil)

        let tied = [
            UnoSeriesPlayer(id: 0, name: "A", score: 300),
            UnoSeriesPlayer(id: 1, name: "B", score: 300)
        ]
        #expect(UnoSeriesRules.leader(tied) == nil)

        let empty = UnoSeriesRules.snapshot(
            completed: [], players: players, nextAction: 1, totalHands: 0, target: 500, award: false
        )
        #expect(empty.games.isEmpty)
        #expect(empty.completedCount == 0)
        #expect(!UnoSeriesRules.hasWins(empty))
        #expect(UnoSeriesRules.winnerIds(empty).isEmpty)

        let partial = UnoSeriesRules.snapshot(
            completed: [],
            players: [UnoSeriesPlayer(id: 0, name: "A", score: 120), UnoSeriesPlayer(id: 1, name: "B", score: 40)],
            nextAction: 3, totalHands: 2, target: 500, award: false
        )
        #expect(partial.games.count == 1)
        #expect(partial.games[0].outcome == .partial)
        #expect(partial.games[0].winnerId == nil)
        #expect(partial.games[0].hands == 2)
        #expect(partial.games[0].from == 1)
        #expect(partial.games[0].to == 3)

        let agreed = UnoSeriesRules.snapshot(
            completed: [],
            players: [UnoSeriesPlayer(id: 0, name: "A", score: 120), UnoSeriesPlayer(id: 1, name: "B", score: 40)],
            nextAction: 3, totalHands: 2, target: 500, award: true
        )
        #expect(agreed.games[0].outcome == .agreed)
        #expect(agreed.games[0].winnerId == 0)
    }

    @Test func targetReachedGameAndNextGameCarryWins() {
        let firstPlayers = [
            UnoSeriesPlayer(id: 0, name: "A", score: 520),
            UnoSeriesPlayer(id: 1, name: "B", score: 300)
        ]
        let first = UnoSeriesRules.snapshot(
            completed: [], players: firstPlayers, nextAction: 7, totalHands: 4, target: 500, award: false
        )
        #expect(first.games.count == 1)
        #expect(first.completedCount == 0)
        #expect(first.games[0].outcome == .target)
        #expect(first.games[0].winnerId == 0)
        #expect(first.games[0].hands == 4)
        #expect(UnoSeriesRules.winnerIds(first) == [0])
        // A single game shows its points, never 1-0 wins.
        #expect(UnoSeriesRules.standings(first).map(\.score) == [520, 300])

        let committed = first.games
        let resetPlayers = [
            UnoSeriesPlayer(id: 0, name: "A", score: 0),
            UnoSeriesPlayer(id: 1, name: "B", score: 0)
        ]
        let idle = UnoSeriesRules.snapshot(
            completed: committed, players: resetPlayers, nextAction: 7, totalHands: 4, target: 500, award: false
        )
        #expect(idle.games.count == 1)
        #expect(idle.completedCount == 1)
        #expect(UnoSeriesRules.standings(idle).map(\.score) == [520, 300])

        let secondPlayers = [
            UnoSeriesPlayer(id: 0, name: "A", score: 80),
            UnoSeriesPlayer(id: 1, name: "B", score: 160)
        ]
        let second = UnoSeriesRules.snapshot(
            completed: committed, players: secondPlayers, nextAction: 9, totalHands: 6, target: 500, award: false
        )
        #expect(second.games.count == 2)
        #expect(second.games[1].from == 7)
        #expect(second.games[1].to == 9)
        #expect(second.games[1].hands == 2)
        #expect(second.games[1].outcome == .partial)
        #expect(second.completedCount == 1)
        #expect(UnoSeriesRules.hasWins(second))
        #expect(UnoSeriesRules.standings(second).map(\.score) == [1, 0])
        #expect(UnoSeriesRules.winnerIds(second) == [0])

        var tiedSeries = second
        tiedSeries.games[1].winnerId = 1
        tiedSeries.games[1].outcome = .agreed
        #expect(UnoSeriesRules.standings(tiedSeries).map(\.score) == [1, 1])
        #expect(UnoSeriesRules.winnerIds(tiedSeries) == [0, 1])
    }

    @Test func noWinsKeepsCumulativePointsAcrossSeveralGames() {
        var series = UnoSeriesRules.snapshot(
            completed: [],
            players: [UnoSeriesPlayer(id: 0, name: "A", score: 100), UnoSeriesPlayer(id: 1, name: "B", score: 60)],
            nextAction: 3, totalHands: 1, target: 500, award: false
        )
        series.games.append(
            UnoSeriesGame(
                from: 3, to: 5, hands: 1,
                scores: [
                    UnoSeriesScore(playerId: 0, name: "A", finalScore: 240),
                    UnoSeriesScore(playerId: 1, name: "B", finalScore: 300)
                ],
                outcome: .partial
            )
        )
        series.current = [
            UnoSeriesPlayer(id: 0, name: "A", score: 240),
            UnoSeriesPlayer(id: 1, name: "B", score: 300)
        ]
        #expect(!UnoSeriesRules.hasWins(series))
        #expect(UnoSeriesRules.standings(series).map(\.score) == [300, 240])
        #expect(UnoSeriesRules.winnerIds(series).isEmpty)
    }

    @Test func seriesCodecMatchesHarmonyOSShapeAndToleratesMissingFields() throws {
        let json = """
        {
          "games": [
            {"from":1,"to":7,"hands":4,
             "scores":[{"playerId":0,"name":"A","finalScore":520},{"playerId":1,"name":"B","finalScore":300}],
             "outcome":"target","winnerId":0},
            {"from":7,"to":9,"hands":2,
             "scores":[{"playerId":0,"name":"A","finalScore":80},{"playerId":1,"name":"B","finalScore":160}],
             "outcome":"partial"}
          ],
          "current": [{"id":0,"name":"A","score":80},{"id":1,"name":"B","score":160}],
          "completedCount": 1
        }
        """
        let decoded = try JSONDecoder().decode(UnoSeriesState.self, from: Data(json.utf8))
        #expect(decoded.games.count == 2)
        #expect(decoded.games[0].winnerId == 0)
        #expect(decoded.games[1].winnerId == nil)
        #expect(decoded.completedCount == 1)
        #expect(decoded.current.map(\.id) == [0, 1])

        let encoded = try JSONEncoder().encode(decoded)
        let object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        #expect(object?["completedCount"] as? Int == 1)
        let games = object?["games"] as? [[String: Any]]
        #expect(games?.count == 2)
        #expect(games?[0]["winnerId"] as? Int == 0)

        let minimal = try JSONDecoder().decode(
            UnoSeriesState.self,
            from: Data("{\"current\":[{\"name\":\"A\"}]}".utf8)
        )
        #expect(minimal.games.isEmpty)
        #expect(minimal.completedCount == 0)
        #expect(minimal.current[0].score == 0)
    }
}
