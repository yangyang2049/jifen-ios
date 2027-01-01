import ScoreCore
import XCTest
@testable import jifen

final class RecordStandingsAndAlignmentTests: XCTestCase {

    // MARK: - RecordStandings

    func testRankRecordPlayersSharesRankOnTie() {
        let players = [
            RecordStandingPlayer(playerId: 0, seatIndex: 0, name: "A", finalScore: 20),
            RecordStandingPlayer(playerId: 1, seatIndex: 1, name: "B", finalScore: 20),
            RecordStandingPlayer(playerId: 2, seatIndex: 2, name: "C", finalScore: 10),
        ]
        let standings = RecordStandings.rankRecordPlayers(players)
        XCTAssertEqual(standings.map(\.rank), [1, 1, 3])
        XCTAssertEqual(standings.map(\.decided), [false, false, false])
    }

    func testRankRecordPlayersBreaksTopTieOnlyWithValidSubsetWinnerIds() {
        let players = [
            RecordStandingPlayer(playerId: 1, seatIndex: 0, name: "A", finalScore: 15),
            RecordStandingPlayer(playerId: 2, seatIndex: 1, name: "B", finalScore: 15),
            RecordStandingPlayer(playerId: 3, seatIndex: 2, name: "C", finalScore: 8),
        ]
        let decided = RecordStandings.rankRecordPlayers(players, winnerIds: [2])
        XCTAssertEqual(decided.map(\.playerId), [2, 1, 3])
        XCTAssertEqual(decided.map(\.rank), [1, 2, 3])
        XCTAssertEqual(decided.map(\.decided), [true, false, false])

        // Winner id listing ALL tied top players does not break the tie.
        let allTied = RecordStandings.rankRecordPlayers(players, winnerIds: [1, 2])
        XCTAssertEqual(allTied.map(\.rank), [1, 1, 3])
        XCTAssertEqual(allTied.map(\.decided), [false, false, false])

        // Non-leader winner id cannot promote a lower-scoring player.
        let invalidWinner = RecordStandings.rankRecordPlayers(players, winnerIds: [3])
        XCTAssertEqual(invalidWinner.map(\.rank), [1, 1, 3])
        XCTAssertEqual(invalidWinner.map(\.decided), [false, false, false])
    }

    func testMahjongPlayersRejectsIncompleteSeatsAndReadsHandsFromBothFormats() {
        // Only 2 players when playerCount is 4 -> incomplete summary, must return empty.
        let incomplete: [String: AnyCodable] = [
            "playerCount": AnyCodable(4),
            "players": AnyCodable([
                ["name": "东家", "finalScore": 120],
                ["name": "南家", "finalScore": 80],
            ])
        ]
        XCTAssertTrue(RecordStandings.mahjongPlayers(extraData: incomplete).isEmpty)

        // Complete 4-seat native iOS Mahjong record.
        let complete: [String: AnyCodable] = [
            "playerCount": AnyCodable(4),
            "players": AnyCodable([
                ["name": "东家", "finalScore": 112],
                ["name": "南家", "finalScore": 96],
                ["name": "西家", "finalScore": 104],
                ["name": "北家", "finalScore": 88],
            ]),
            "mahjongDraft": AnyCodable([
                "session": ["handNumber": 5]
            ])
        ]
        let roster = RecordStandings.mahjongPlayers(extraData: complete)
        XCTAssertEqual(roster.count, 4)
        XCTAssertEqual(RecordStandings.mahjongHandsPlayed(extraData: complete), 4)
    }

    func testMahjongListPresentationShowsLeaderTieDrawAndDraftHands() {
        let now = Date()
        let soleWinner = ScoreboardRecordSummary(
            id: "mj-sole",
            gameType: .mahjong,
            timestamp: now.timeIntervalSince1970,
            team1Name: "东家",
            team2Name: "南家",
            team1FinalScore: 120,
            team2FinalScore: 90,
            extraData: [
                "playerCount": AnyCodable(4),
                "players": AnyCodable([
                    ["name": "东家", "finalScore": 120],
                    ["name": "南家", "finalScore": 90],
                    ["name": "西家", "finalScore": 100],
                    ["name": "北家", "finalScore": 90],
                ])
            ],
            status: .finished
        )
        let solePres = RecordListPresentation(soleWinner)
        XCTAssertTrue(solePres.title.contains("东家"))
        XCTAssertTrue(solePres.score?.contains("120") == true)
        XCTAssertNil(solePres.matchupPair)

        let draw = ScoreboardRecordSummary(
            id: "mj-draw",
            gameType: .mahjong,
            timestamp: now.timeIntervalSince1970,
            team1Name: "东家",
            team2Name: "南家",
            team1FinalScore: 100,
            team2FinalScore: 100,
            extraData: [
                "playerCount": AnyCodable(4),
                "players": AnyCodable([
                    ["name": "东家", "finalScore": 100],
                    ["name": "南家", "finalScore": 100],
                    ["name": "西家", "finalScore": 100],
                    ["name": "北家", "finalScore": 100],
                ])
            ],
            status: .finished
        )
        let drawPres = RecordListPresentation(draw)
        XCTAssertEqual(drawPres.title, NSLocalizedString("game_over_draw", value: "Draw", comment: ""))

        let draft = ScoreboardRecordSummary(
            id: "mj-draft",
            gameType: .mahjong,
            timestamp: now.timeIntervalSince1970,
            team1Name: "东家",
            team2Name: "南家",
            team1FinalScore: 108,
            team2FinalScore: 92,
            extraData: [
                "mahjongDraft": AnyCodable(["session": ["handNumber": 4]])
            ],
            status: .draft
        )
        let draftPres = RecordListPresentation(draft)
        XCTAssertTrue(draftPres.isDraft)
        XCTAssertTrue(draftPres.score?.contains("3") == true)
    }

    // MARK: - MatchEndSession Target Early Finish & Mahjong Free Kind

    func testTargetEarlyFinishClearsNestedRabbitAndDouniuWinners() {
        let now = Date()
        let douniuDraft = ScoreboardRecord(
            id: "dn-early",
            gameType: .douniu,
            startTime: now.addingTimeInterval(-300),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 8,
            team2FinalScore: 5,
            winner: "participant:0",
            winnerIdentity: .participant(index: 0),
            extraData: [
                "winnerPlayerIds": AnyCodable([1]),
                "douniu": AnyCodable([
                    "endReason": "none",
                    "winnerPlayerIds": [1]
                ])
            ],
            status: .draft
        )
        let formal = MatchEndSession.formalizedDraftRecord(douniuDraft, endTime: now)
        XCTAssertTrue(formal.endedEarly)
        XCTAssertNil(formal.winner)
        XCTAssertNil(formal.winnerIdentity)
        XCTAssertEqual(formal.extraData?["winnerPlayerIds"]?.value as? [Int], [])
        let douniuDict = formal.extraData?["douniu"]?.value as? [String: Any]
        XCTAssertEqual(douniuDict?["endReason"] as? String, "early")
        XCTAssertEqual(douniuDict?["winnerPlayerIds"] as? [Int], [])

        let rabbitDraft = ScoreboardRecord(
            id: "rb-early",
            gameType: .eightBall,
            startTime: now.addingTimeInterval(-300),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 6,
            team2FinalScore: 3,
            winner: "participant:0",
            winnerIdentity: .participant(index: 0),
            extraData: [
                "billiardsMode": AnyCodable("rabbit"),
                "winnerPlayerIds": AnyCodable([1]),
                "rabbit": AnyCodable([
                    "endedReason": "none",
                    "winnerPlayerIds": [1]
                ])
            ],
            status: .draft
        )
        let formalRabbit = MatchEndSession.formalizedDraftRecord(rabbitDraft, endTime: now)
        XCTAssertTrue(formalRabbit.endedEarly)
        XCTAssertNil(formalRabbit.winner)
        XCTAssertNil(formalRabbit.winnerIdentity)
        XCTAssertEqual(formalRabbit.extraData?["winnerPlayerIds"]?.value as? [Int], [])
        let rabbitDict = formalRabbit.extraData?["rabbit"]?.value as? [String: Any]
        XCTAssertEqual(rabbitDict?["endedReason"] as? String, "early")
        XCTAssertEqual(rabbitDict?["winnerPlayerIds"] as? [Int], [])
    }

    func testMahjongFormalizedDraftIsFreeAndDoesNotAssignTwoTeamWinner() {
        let now = Date()
        let draft = ScoreboardRecord(
            id: "mj-formal",
            gameType: .mahjong,
            startTime: now.addingTimeInterval(-600),
            team1Name: "东家",
            team2Name: "南家",
            team1FinalScore: 120,
            team2FinalScore: 80,
            extraData: [
                "playerCount": AnyCodable(4),
                "players": AnyCodable([
                    ["name": "东家", "finalScore": 120],
                    ["name": "南家", "finalScore": 80],
                    ["name": "西家", "finalScore": 100],
                    ["name": "北家", "finalScore": 100],
                ])
            ],
            status: .draft
        )
        XCTAssertEqual(MatchEndSession.kind(for: .mahjong), .free)
        let formal = MatchEndSession.formalizedDraftRecord(draft, endTime: now)
        XCTAssertFalse(formal.endedEarly)
        XCTAssertNil(formal.winner)
        XCTAssertNil(formal.winnerIdentity)
    }

    // MARK: - Segment Name Lines & PairHistoryRow Next Seat

    func testSegmentNameLinesSplitsDoublesAndKeepsSingles() {
        XCTAssertEqual(
            RecordDetailLayoutHelper.segmentNameLines(
                gameType: .tennis,
                scoreCoreGameType: .tennisDoubles,
                name: "Alice / Bob"
            ),
            ["Alice", "Bob"]
        )
        XCTAssertEqual(
            RecordDetailLayoutHelper.segmentNameLines(
                gameType: .badminton,
                scoreCoreGameType: .badmintonDoubles,
                name: "甲／乙"
            ),
            ["甲", "乙"]
        )
        XCTAssertEqual(
            RecordDetailLayoutHelper.segmentNameLines(
                gameType: .tennis,
                scoreCoreGameType: .tennis,
                name: "Alice / Bob"
            ),
            ["Alice / Bob"]
        )
        XCTAssertEqual(
            RecordDetailLayoutHelper.segmentNameLines(
                gameType: .archery,
                name: "A / B",
                competitionFormat: "mixed_doubles"
            ),
            ["A", "B"]
        )
    }

    func testPairHistoryRowInferredNextSeatSkipsNonPlayingEvents() {
        let shots: [PairShot] = [
            PairShot(rack: 1, stroke: 1, seat: 0, kind: .miss),
            PairShot(rack: 1, stroke: 0, seat: 0, kind: .remaining, choice: 5),
            PairShot(rack: 1, stroke: 2, seat: 2, kind: .pot, balls: [1]),
            PairShot(rack: 1, stroke: 0, seat: 2, kind: .correct, choice: 3),
            PairShot(rack: 1, stroke: 3, seat: 3, kind: .rerack, choice: 1),
            PairShot(rack: 1, stroke: 4, seat: 1, kind: .win),
        ]
        XCTAssertEqual(PairHistoryRow.inferredNextSeat(in: shots, at: 0), 2)
        XCTAssertEqual(PairHistoryRow.inferredNextSeat(in: shots, at: 1), -1)
        XCTAssertEqual(PairHistoryRow.inferredNextSeat(in: shots, at: 2), 2)
        XCTAssertEqual(PairHistoryRow.inferredNextSeat(in: shots, at: 3), 3)
        XCTAssertEqual(PairHistoryRow.inferredNextSeat(in: shots, at: 4), 1)
        XCTAssertEqual(PairHistoryRow.inferredNextSeat(in: shots, at: 5), -1)
    }
}
