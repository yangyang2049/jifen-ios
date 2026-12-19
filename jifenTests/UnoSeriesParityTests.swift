import XCTest
import ScoreCore
import RecordCore
@testable import jifen

final class UnoSeriesParityTests: XCTestCase {
    func testUnoSeriesRecordCodecRoundTripsExtraData() throws {
        let series = UnoSeriesState(
            games: [
                UnoSeriesGame(
                    from: 1, to: 4, hands: 2,
                    scores: [
                        UnoSeriesScore(playerId: 0, name: "A", finalScore: 520),
                        UnoSeriesScore(playerId: 1, name: "B", finalScore: 300)
                    ],
                    outcome: .target,
                    winnerId: 0
                )
            ],
            current: [
                UnoSeriesPlayer(id: 0, name: "A", score: 0),
                UnoSeriesPlayer(id: 1, name: "B", score: 0)
            ],
            completedCount: 1
        )
        let encoded = try XCTUnwrap(UnoSeriesRecordCodec.encode(series))
        let decoded = try XCTUnwrap(UnoSeriesRecordCodec.decode(encoded))
        XCTAssertEqual(decoded, series)
        let data = try JSONEncoder().encode(AnyCodable(["series": encoded, "flag": true] as [String: Any]))
        let saved = try JSONDecoder().decode([String: AnyCodable].self, from: data)
        XCTAssertEqual(saved["flag"]?.value as? Bool, true)
        let extra = try XCTUnwrap(UnoSeriesRecordCodec.decodeExtra(saved["series"]))
        XCTAssertEqual(extra, series)
        let legacy = #"{"games":[{"from":true,"winnerId":false,"scores":[{"playerId":false,"name":"A","finalScore":true}]}],"completedCount":true}"#
        let repaired = try XCTUnwrap(UnoSeriesRecordCodec.decode(legacy))
        XCTAssertEqual(repaired.games.first?.scores.first?.finalScore, 1)
        XCTAssertEqual(repaired.games.first?.winnerId, 0)
        XCTAssertEqual(extra.games.first?.winnerId, 0)
        XCTAssertEqual(extra.completedCount, 1)
    }

    func testRecordRecapUsesPersistedUnoGames() {
        let actions: [DetailedScoreAction] = [
            .init(type: .matchStarted, epochMilliseconds: 1_000, scores: [0, 0], operationCode: "multi_score_started"),
            .init(type: .scoreChanged, epochMilliseconds: 2_000, team: .team1, scores: [520, 300], scoreChange: 520, operationCode: "uno_round"),
            .init(type: .roundFinished, epochMilliseconds: 3_000, team: .team1, scores: [520, 300], operationCode: "uno_round"),
            .init(type: .scoreChanged, epochMilliseconds: 4_000, team: .team2, scores: [80, 160], scoreChange: 160, operationCode: "uno_round"),
            .init(type: .roundFinished, epochMilliseconds: 5_000, team: .team2, scores: [80, 160], operationCode: "uno_round")
        ]
        let series = UnoSeriesState(
            games: [
                UnoSeriesGame(
                    from: 1, to: 3, hands: 2,
                    scores: [
                        UnoSeriesScore(playerId: 0, name: "A", finalScore: 520),
                        UnoSeriesScore(playerId: 1, name: "B", finalScore: 300)
                    ],
                    outcome: .target,
                    winnerId: 0
                ),
                UnoSeriesGame(
                    from: 3, to: 5, hands: 2,
                    scores: [
                        UnoSeriesScore(playerId: 0, name: "A", finalScore: 80),
                        UnoSeriesScore(playerId: 1, name: "B", finalScore: 160)
                    ],
                    outcome: .agreed,
                    winnerId: 1
                )
            ],
            current: [
                UnoSeriesPlayer(id: 0, name: "A", score: 80),
                UnoSeriesPlayer(id: 1, name: "B", score: 160)
            ],
            completedCount: 1
        )
        let record = ScoreboardRecord(
            id: "uno-series-recap",
            gameType: .uno,
            startTime: Date(timeIntervalSince1970: 1),
            endTime: Date(timeIntervalSince1970: 5),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 1,
            detailedActions: actions,
            totalScoreChanges: 4,
            extraData: [
                "unoSeries": AnyCodable(UnoSeriesRecordCodec.encode(series) as Any),
                "winnerPlayerIds": AnyCodable([Int]())
            ],
            status: .finished
        )
        let presentation = ScoreboardRecordPresentation(record: record)
        XCTAssertEqual(presentation.recap.count, 2)
        XCTAssertEqual(presentation.recap[0].number, 1)
        XCTAssertEqual(presentation.recap[0].result?.scores, [520, 300])
        XCTAssertEqual(presentation.recap[0].result?.winner, .team1)
        XCTAssertEqual(presentation.recap[0].outcomeText, String(
            format: NSLocalizedString("uno_series_win_format", comment: ""), "A"
        ))
        XCTAssertEqual(presentation.recap[0].actions.count, 2)
        XCTAssertEqual(presentation.recap[1].result?.scores, [80, 160])
        XCTAssertEqual(presentation.recap[1].result?.winner, .team2)
        XCTAssertEqual(presentation.recap[1].outcomeText, String(
            format: NSLocalizedString("uno_series_award_format", comment: ""), "B"
        ))
        XCTAssertEqual(presentation.recap[1].actions.count, 2)
        XCTAssertEqual(presentation.recapGroupingQuality, .explicit)
        var raw = record
        raw.detailedActions = nil
        raw.actions = ["uno_round:1:+300", "uno_round:0:+520", "layout:portrait",
                       "uno_round:0:+80", "uno_round:1:+160"]
        let replay = ScoreboardRecordPresentation(record: raw)
        XCTAssertEqual(replay.recap[0].actions.last?.scores.prefix(2).map { $0 }, [520, 300])
        XCTAssertEqual(replay.recap[1].actions.map { Array($0.scores.prefix(2)) }, [[80, 0], [80, 160]])
    }

    func testMultiScoreResumeAndUndoRoundTripUnoSeriesFields() throws {
        let games = [
            UnoSeriesGame(
                from: 1, to: 4, hands: 2,
                scores: [
                    UnoSeriesScore(playerId: 0, name: "A", finalScore: 520),
                    UnoSeriesScore(playerId: 1, name: "B", finalScore: 300)
                ],
                outcome: .target,
                winnerId: 0
            )
        ]
        let undo = MultiScoreUndoEntry(
            scores: [10, 20],
            names: ["A", "B"],
            actionIndex: 3,
            unoRoundCount: 2,
            completedUnoGames: games,
            unoSeriesActionBase: 1,
            unoSeriesFinalized: false,
            unoSeriesAwardByPoints: true
        )
        let state = MultiScoreResumeState(
            players: [
                MultiPlayerItem(id: 0, name: "A", score: 10),
                MultiPlayerItem(id: 1, name: "B", score: 20)
            ],
            undoHistory: [[0, 0]],
            undoEntries: [undo],
            intentTimeline: ["1000|uno_round"],
            unoRoundCount: 2,
            targetScore: 500,
            customAdjustEnabled: false,
            useLandscapeLayout: true,
            completedUnoGames: games,
            unoSeriesActionBase: 1,
            unoSeriesFinalized: false,
            unoSeriesAwardByPoints: true
        )
        let decoded = try JSONDecoder().decode(
            MultiScoreResumeState.self,
            from: JSONEncoder().encode(state)
        )
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.completedUnoGames, games)
        XCTAssertEqual(decoded.undoEntries?.first?.completedUnoGames, games)
        XCTAssertEqual(decoded.undoEntries?.first?.unoSeriesAwardByPoints, true)

        let legacy = """
        {"schemaVersion":1,"players":[{"id":0,"name":"A","score":10},{"id":1,"name":"B","score":20}],
         "undoHistory":[],"intentTimeline":[],"unoRoundCount":1,"targetScore":500,
         "customAdjustEnabled":false,"useLandscapeLayout":true}
        """
        let old = try JSONDecoder().decode(MultiScoreResumeState.self, from: Data(legacy.utf8))
        XCTAssertNil(old.completedUnoGames)
        XCTAssertNil(old.unoSeriesActionBase)
        XCTAssertNil(old.unoSeriesFinalized)
        XCTAssertNil(old.unoSeriesAwardByPoints)
    }
}
