import Foundation
import RecordCore
import ScoreCore
import Testing
@testable import LinkCore

/// 验收：传统网球提前结束（盘 > 局 > 小分）与抢七单局（始终小分）在独立手表与联动模式下的投影口径。
struct WatchTennisEarlyFinishProjectorTests {
    @Test func regularTennisWithCompletedSetsKeepsSetsAndGamesForLocalAndLinked() {
        var state = TennisMatchState(
            leftName: "甲",
            rightName: "乙",
            rules: TennisRuleSet(maxSets: 3, gamesPerSet: 6, autoChangeSides: false)
        )
        state.leftSets = 1
        state.rightSets = 0
        state.leftGames = 2
        state.rightGames = 4
        state.leftPoints = 3
        state.rightPoints = 1

        for source in [RecordSource.watchLocal, .linkedWatch] {
            let projection = MatchRecordProjector.project(
                snapshot: .tennis(state),
                gameType: .tennis,
                winnerSide: nil,
                participantNames: [],
                source: source
            )
            #expect(projection.team1SetScore == 1)
            #expect(projection.team2SetScore == 0)
            #expect(projection.team1FinalScore == 2)
            #expect(projection.team2FinalScore == 4)
            #expect(projection.winnerIdentity == .team(.team0))
        }
    }

    @Test func regularTennisEarlyFinishBeforeFirstSetUsesGamesInsteadOfPoints() {
        var state = TennisMatchState(
            leftName: "甲",
            rightName: "乙",
            rules: TennisRuleSet(maxSets: 3, gamesPerSet: 6, autoChangeSides: false)
        )
        state.leftSets = 0
        state.rightSets = 0
        state.leftGames = 3
        state.rightGames = 1
        state.leftPoints = 1
        state.rightPoints = 3

        for source in [RecordSource.watchLocal, .linkedWatch] {
            let projection = MatchRecordProjector.project(
                snapshot: .tennis(state),
                gameType: .tennis,
                winnerSide: nil,
                participantNames: [],
                source: source
            )
            #expect(projection.team1SetScore == 0)
            #expect(projection.team2SetScore == 0)
            #expect(projection.team1FinalScore == 3)
            #expect(projection.team2FinalScore == 1)
            #expect(projection.winnerIdentity == nil)
        }
    }

    @Test func regularTennisEarlyFinishBeforeFirstGameFallsBackToCurrentPoints() {
        var state = TennisMatchState(
            leftName: "甲",
            rightName: "乙",
            rules: TennisRuleSet(maxSets: 3, gamesPerSet: 6, autoChangeSides: false)
        )
        state.leftSets = 0
        state.rightSets = 0
        state.leftGames = 0
        state.rightGames = 0
        state.leftPoints = 3
        state.rightPoints = 2

        for source in [RecordSource.watchLocal, .linkedWatch] {
            let projection = MatchRecordProjector.project(
                snapshot: .tennis(state),
                gameType: .tennis,
                winnerSide: nil,
                participantNames: [],
                source: source
            )
            #expect(projection.team1SetScore == 0)
            #expect(projection.team2SetScore == 0)
            #expect(projection.team1FinalScore == 3)
            #expect(projection.team2FinalScore == 2)
            #expect(projection.winnerIdentity == nil)
        }
    }

    @Test func regularTennisZeroZeroZeroEarlyFinishProjectsZeros() {
        let state = TennisMatchState(
            leftName: "甲",
            rightName: "乙",
            rules: TennisRuleSet(maxSets: 3, gamesPerSet: 6, autoChangeSides: false)
        )

        for source in [RecordSource.watchLocal, .linkedWatch] {
            let projection = MatchRecordProjector.project(
                snapshot: .tennis(state),
                gameType: .tennis,
                winnerSide: nil,
                participantNames: [],
                source: source
            )
            #expect(projection.team1SetScore == 0)
            #expect(projection.team2SetScore == 0)
            #expect(projection.team1FinalScore == 0)
            #expect(projection.team2FinalScore == 0)
            #expect(projection.winnerIdentity == nil)
        }
    }

    @Test func tiebreakOnlyAlwaysUsesPointsAndNilSetScores() {
        var state = TennisMatchState(
            leftName: "甲",
            rightName: "乙",
            rules: TennisRuleSet(setScoringMode: .tiebreakOnly, autoChangeSides: false)
        )
        state.leftSets = 1
        state.rightSets = 0
        state.leftGames = 2
        state.rightGames = 1
        state.leftPoints = 5
        state.rightPoints = 3

        for source in [RecordSource.watchLocal, .linkedWatch] {
            let projection = MatchRecordProjector.project(
                snapshot: .tennis(state),
                gameType: .tennis,
                winnerSide: nil,
                participantNames: [],
                source: source
            )
            #expect(projection.team1SetScore == nil)
            #expect(projection.team2SetScore == nil)
            #expect(projection.team1FinalScore == 5)
            #expect(projection.team2FinalScore == 3)
            #expect(projection.winnerIdentity == .team(.team0))
            #expect(projection.projectConfiguration["setScoringMode"] == "tiebreak_only")
            #expect(projection.projectConfiguration["gamesPerSet"] == nil)
        }
    }

    @Test func watchLocalDoublesEarlyFinishKeepsGamesAndConfiguration() {
        var state = TennisMatchState(
            leftName: "红队",
            rightName: "蓝队",
            rules: TennisRuleSet(maxSets: 3, gamesPerSet: 6, autoChangeSides: false),
            doublesPlayerNames: ["A1", "B1", "A2", "B2"]
        )
        state.leftGames = 4
        state.rightGames = 2
        state.leftPoints = 1
        state.rightPoints = 2

        let record = MatchRecordProjector.canonicalRecord(
            id: "watch-tennis-doubles-early",
            kind: .sport(.tennisDoubles),
            source: .watchLocal,
            snapshot: .tennis(state),
            gameType: .tennisDoubles,
            winnerSide: nil,
            startEpochMilliseconds: 1_000,
            endEpochMilliseconds: 121_000,
            durationSeconds: 120,
            participantNames: [],
            detailedActions: [],
            totalScoreChanges: 10
        )

        #expect(record.team1SetScore == 0)
        #expect(record.team2SetScore == 0)
        #expect(record.team1FinalScore == 4)
        #expect(record.team2FinalScore == 2)
        #expect(record.projectConfiguration["gamesPerSet"] == "6")
        #expect(record.participants?.count == 4)
    }
}
