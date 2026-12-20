import Foundation
import Testing
import ScoreCore

@Suite struct CardSeriesTests {
    @Test func openRoundAndPassOutcomeMatchHarmonyOS() {
        let open = CardSeriesRules.rounds(
            completed: [], from: 1, actionCount: 4, lastActionIsGameEnd: false,
            hands: 2, played: true, left: 4, right: 2, passed: nil, award: false
        )
        #expect(open.count == 1)
        #expect(open[0].outcome == .partial)
        #expect(open[0].winner == nil)
        #expect(open[0].from == 1)
        #expect(open[0].to == 4)
        #expect(open[0].hands == 2)
        #expect(CardSeriesRules.seriesScore(open) == nil)

        let passed = CardSeriesRules.rounds(
            completed: open, from: 4, actionCount: 8, lastActionIsGameEnd: false,
            hands: 1, played: true, left: 14, right: 9, passed: .team2, award: false
        )
        #expect(passed.count == 2)
        #expect(passed[1].outcome == .pass)
        #expect(passed[1].winner == .team2)
        #expect(passed[1].from == 4)
        #expect(passed[1].to == 8)

        let wins = CardSeriesRules.wins([
            CardRound(from: 1, to: 4, left: 5, right: 3, hands: 2, outcome: .agreed, winner: .team1),
            passed[1]
        ])
        #expect(wins.left == 1)
        #expect(wins.right == 1)
        #expect(wins.winner == nil)
        #expect(CardSeriesRules.seriesScore(passed) == ["0", "1"])
    }

    @Test func lastGameEndIsExcludedAndAwardUsesLeader() {
        let awarded = CardSeriesRules.rounds(
            completed: [], from: 1, actionCount: 6, lastActionIsGameEnd: true,
            hands: 2, played: true, left: 10, right: 4, passed: nil, award: true
        )
        #expect(awarded[0].to == 5)
        #expect(awarded[0].outcome == .agreed)
        #expect(awarded[0].winner == .team1)

        let kept = CardSeriesRules.rounds(
            completed: [], from: 1, actionCount: 6, lastActionIsGameEnd: true,
            hands: 2, played: true, left: 10, right: 4, passed: nil, award: false
        )
        #expect(kept[0].outcome == .partial)
        #expect(kept[0].winner == nil)
        #expect(CardSeriesRules.seriesScore(kept) == nil)
    }

    @Test func draftSnapshotsDropOnlyOpenPartialRound() {
        let completed = [
            CardRound(from: 1, to: 5, left: 4, right: 2, hands: 1, outcome: .agreed, winner: .team1)
        ]
        let withPartial = completed + [
            CardRound(from: 5, to: 7, left: 4, right: 3, hands: 1, outcome: .partial, winner: nil)
        ]
        #expect(CardSeriesRules.completedRounds(withPartial, pending: nil) == completed)
        #expect(CardSeriesRules.completedRounds(withPartial, pending: .team2) == completed)
        #expect(CardSeriesRules.completedRounds(completed, pending: nil) == completed)
        #expect(CardSeriesRules.roundStart(completed) == 5)
        #expect(CardSeriesRules.roundStart([]) == 1)
    }

    @Test func roundCodecToleratesAlternateSideNamesAndMissingFields() throws {
        let json = """
        [{"from":1,"to":4,"left":7,"right":4,"hands":1,"outcome":"agreed","winner":"team_0"},
         {"from":4,"to":9,"left":2,"right":5,"hands":2,"outcome":"partial"}]
        """
        let rounds = try JSONDecoder().decode([CardRound].self, from: Data(json.utf8))
        #expect(rounds[0].winner == .team1)
        #expect(rounds[1].outcome == .partial)
        #expect(rounds[1].winner == nil)
        let data = try JSONEncoder().encode(rounds)
        #expect(try JSONDecoder().decode([CardRound].self, from: data) == rounds)
    }
}
