import XCTest
import ScoreCore
import RecordCore
@testable import jifen

final class CardSeriesParityTests: XCTestCase {
    func testGuandanDisplayStateCarriesSeriesWinsAndRound() throws {
        let state = GuandanMatchState.initial(redName: "Red", blueName: "Blue")
        let snapshot = guandanLocalDisplayState(
            state: state,
            typography: .default(font: .default),
            themeID: "default",
            seriesWins: CardSeriesWins(left: 2, right: 1, winner: .team1),
            roundNumber: 3
        )
        XCTAssertEqual(snapshot.leftSets, 2)
        XCTAssertEqual(snapshot.rightSets, 1)
        let format = NSLocalizedString("card_series_wins_format", comment: "")
        XCTAssertEqual(snapshot.leftDetail, String(format: format, 2))
        XCTAssertEqual(snapshot.rightDetail, String(format: format, 1))
        let external = try XCTUnwrap(snapshot.externalState)
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(external))
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.sportInt("currentSet"), 3)
        XCTAssertEqual(decoded.teams.map(\.sets), [2, 1])
        XCTAssertEqual(decoded.sportString("resultScoreLevel"), "sets")
    }

    func testRecordRecapUsesPersistedCardRounds() {
        let actions: [DetailedScoreAction] = [
            .init(type: .matchStarted, epochMilliseconds: 1_000, scores: [2, 2], operationCode: "guandan_match_started"),
            .init(type: .roundFinished, epochMilliseconds: 2_000, team: .team1, scores: [4, 2], scoreChange: 2, operationCode: "guandan_rank_upgrade"),
            .init(type: .matchFinished, epochMilliseconds: 3_000, scores: [4, 3], operationCode: "guandan_match_finished")
        ]
        let rounds = [
            CardRound(from: 1, to: 2, left: 4, right: 2, hands: 1, outcome: .agreed, winner: .team1),
            CardRound(from: 2, to: 3, left: 4, right: 3, hands: 0, outcome: .partial)
        ]
        var record = ScoreboardRecord(
            id: "card-series-recap",
            gameType: .guandan,
            startTime: Date(timeIntervalSince1970: 1),
            endTime: Date(timeIntervalSince1970: 3),
            team1Name: "Red",
            team2Name: "Blue",
            team1FinalScore: 1,
            team2FinalScore: 0,
            detailedActions: actions,
            totalScoreChanges: 1,
            extraData: ["cardRounds": AnyCodable(CardSeriesRecordCodec.encodeRounds(rounds))],
            status: .finished
        )
        let presentation = ScoreboardRecordPresentation(record: record)
        XCTAssertEqual(presentation.recap.count, 2)
        XCTAssertEqual(presentation.recap[0].number, 1)
        XCTAssertEqual(presentation.recap[0].result?.scores, [4, 2])
        XCTAssertEqual(presentation.recap[0].result?.winner, .team1)
        XCTAssertEqual(presentation.recap[0].outcomeText, String(
            format: NSLocalizedString("card_series_award", comment: ""), "Red"
        ))
        XCTAssertEqual(presentation.recap[0].actions.count, 1)
        XCTAssertEqual(presentation.recap[1].result?.scores, [4, 3])
        XCTAssertEqual(presentation.recap[1].outcomeText, NSLocalizedString("card_series_partial", comment: ""))
        XCTAssertEqual(presentation.recap[1].actions.count, 1)
        XCTAssertEqual(presentation.recapGroupingQuality, .explicit)
        record.status = .draft
        record.detailedActions = nil
        let draft = ScoreboardRecordPresentation(record: record)
        XCTAssertEqual(draft.recap.last?.outcomeText, NSLocalizedString("card_series_current", comment: ""))
        XCTAssertEqual(draft.recap.last?.actions, [])
    }

    func testGuandanResumeStateRoundTripsSeriesFields() throws {
        let rounds = [
            CardRound(from: 1, to: 4, left: 5, right: 3, hands: 2, outcome: .pass, winner: .team2)
        ]
        let wrapper = GuandanResumeState(
            state: .initial(redName: "Red", blueName: "Blue"),
            undoHistory: [],
            intentTimeline: [],
            actionCount: 2,
            completedRounds: rounds,
            seriesFinalized: false,
            seriesAwardByRank: true,
            pendingPassWinner: "red"
        )
        let decoded = try JSONDecoder().decode(GuandanResumeState.self, from: JSONEncoder().encode(wrapper))
        XCTAssertEqual(decoded.completedRounds, rounds)
        XCTAssertEqual(decoded.seriesFinalized, false)
        XCTAssertEqual(decoded.seriesAwardByRank, true)
        XCTAssertEqual(decoded.pendingPassWinner, "red")

        let legacy = """
        {"state":{"redTeam":{"name":"Red","currentRank":"2"},"blueTeam":{"name":"Blue","currentRank":"2"},"phase":"playing"}}
        """
        let legacyData = Data(legacy.utf8)
        if let old = try? JSONDecoder().decode(GuandanResumeState.self, from: legacyData) {
            XCTAssertNil(old.completedRounds)
            XCTAssertNil(old.seriesFinalized)
        }
    }
}
