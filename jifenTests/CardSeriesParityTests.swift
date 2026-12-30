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

    func testRecordRecapUsesPersistedCardRounds() throws {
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
        record = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(CardSeriesRecordCodec.decodeExtra(record.extraData?["cardRounds"]), rounds)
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
        var legacy = record
        legacy.detailedActions = actions + [
            .init(type: .roundFinished, epochMilliseconds: 4_000, scores: [2, 4], operationCode: "guandan_upgrade")
        ]
        let continuation = CardRound(from: 2, to: 4, left: 2, right: 4, hands: 1, outcome: .partial)
        legacy.extraData = ["cardRounds": AnyCodable(CardSeriesRecordCodec.encodeRounds([rounds[0], continuation]))]
        let secondGame = ScoreboardRecordPresentation(record: legacy).recap[1]
        XCTAssertEqual(secondGame.actions.map(\.scores), [[2, 4]])
        record.status = .draft
        record.detailedActions = nil
        let draft = ScoreboardRecordPresentation(record: record)
        XCTAssertEqual(draft.recap.last?.outcomeText, NSLocalizedString("card_series_current", comment: ""))
        XCTAssertEqual(draft.recap.last?.actions, [])
    }

    func testShengjiRecapDisplaysLocalIndicesAndRoomRanksWithoutChangingSeriesWins() {
        var record = ScoreboardRecord(
            id: "shengji-recap", gameType: .shengji, startTime: Date(), endTime: Date(),
            team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 0,
            totalScoreChanges: 2,
            extraData: ["canonicalGameType": AnyCodable(jifen.GameType.shengji.canonicalScoreboardIdentifier)],
            status: .finished
        )
        let passed = NSLocalizedString("shengji_pass_a", value: "过A", comment: "")
        XCTAssertEqual(CardRecordRankDisplay.line([0, 2], in: record), "2 : 4")
        XCTAssertEqual(CardRecordRankDisplay.line([9, 12], in: record), "J : A")
        XCTAssertEqual(CardRecordRankDisplay.line([13, 3], in: record), "\(passed) : 5")
        XCTAssertEqual(record.displayScore(), "1 : 0")
        record.extraData = ["sessionVersion": AnyCodable(1)]
        XCTAssertEqual(CardRecordRankDisplay.line([2, 4], in: record), "2 : 4")
        XCTAssertEqual(CardRecordRankDisplay.line([15, 5], in: record), "\(passed) : 5")
    }

    func testLegacySeriesDrawIgnoresLastGameWinner() throws {
        let legacy = #"[{"from":true,"to":7,"hands":5,"outcome":"pass","winner":"TEAM1"},{"from":7,"to":9,"hands":true,"outcome":"agreed","winner":"TEAM2"}]"#
        let payload = try JSONDecoder().decode(AnyCodable.self, from: Data(legacy.utf8))
        XCTAssertEqual(CardSeriesRecordCodec.decodeExtra(payload).map(\.hands), [5, 1])
        for game in [jifen.GameType.guandan, .shengji] {
            let record = ScoreboardRecord(
                id: "series-draw", gameType: game, startTime: Date(), endTime: Date(),
                team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 1,
                winnerIdentity: .team(.team1), totalScoreChanges: 6,
                extraData: ["cardRounds": payload], status: .finished
            )
            XCTAssertNil(record.resolvedWinnerIdentity)
            XCTAssertNil(ScoreboardRecordSummary(from: record).resolvedWinnerIdentity)
        }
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

    func testGuandanTripleALoseRecapActionAndSummaryDisplay() throws {
        let loseAction = DetailedScoreAction(
            type: .stateChanged,
            epochMilliseconds: 2_000,
            team: .team1,
            scores: [14, 5],
            roundNumber: 1,
            operationCode: "gd_triple_a_lose"
        )
        let actions: [DetailedScoreAction] = [
            .init(type: .matchStarted, epochMilliseconds: 1_000, scores: [2, 2], operationCode: "guandan_match_started"),
            .init(type: .roundFinished, epochMilliseconds: 2_000, team: .team2, scores: [14, 5], roundNumber: 1, scoreChange: 1, winner: .team2, operationCode: "guandan_upgrade"),
            .init(type: .stateChanged, epochMilliseconds: 2_000, team: .team1, scores: [14, 5], roundNumber: 1, scoreChange: 3, operationCode: "gd_pass_a_fail_triple"),
            loseAction,
            .init(type: .matchFinished, epochMilliseconds: 2_000, scores: [14, 5], winner: .team2, operationCode: "guandan_match_finished")
        ]
        let singleRound = CardRound(
            from: 1, to: 4, left: 14, right: 5, hands: 1,
            outcome: .pass, winner: .team2, endReason: CardRound.endReasonTripleALose
        )
        let record = ScoreboardRecord(
            id: "guandan-triple-a-lose",
            gameType: .guandan,
            startTime: Date(timeIntervalSince1970: 1),
            endTime: Date(timeIntervalSince1970: 2),
            team1Name: "红队",
            team2Name: "蓝队",
            team1FinalScore: 14,
            team2FinalScore: 5,
            winnerIdentity: .team(.team1),
            detailedActions: actions,
            totalScoreChanges: 1,
            extraData: [
                "guandanTripleAEnabled": AnyCodable(true),
                "guandanTripleAFailAction": AnyCodable("lose"),
                "guandanFinishReason": AnyCodable("triple_a_lose"),
                "guandanRedRank": AnyCodable("A"),
                "guandanBlueRank": AnyCodable("5"),
                "guandanFinalWinner": AnyCodable("blue"),
                "guandanRedAFailCount": AnyCodable(3),
                "guandanBlueAFailCount": AnyCodable(0),
                "cardRounds": AnyCodable(CardSeriesRecordCodec.encodeRounds([singleRound]))
            ],
            status: .finished
        )

        XCTAssertEqual(record.displayScore(), "A3 : 5")
        XCTAssertEqual(ScoreboardRecordSummary(from: record).displayScore(), "A3 : 5")
        XCTAssertEqual(CardRecordRankDisplay.actionLine(loseAction, in: record), "A3 : 5")
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.guandanOperationTitle(
                operationCode: "gd_triple_a_lose",
                teamName: "红队",
                scoreChange: nil,
                payload: nil
            ),
            String.localizedStringWithFormat(
                NSLocalizedString("record_guandan_triple_a_lose", value: "%@ 三A不过直接判负", comment: ""),
                "红队"
            )
        )

        let presentation = ScoreboardRecordPresentation(record: record)
        XCTAssertEqual(presentation.recap.count, 1)
        XCTAssertEqual(presentation.recap[0].resultScoreText, "A3 : 5")
        XCTAssertEqual(
            presentation.recap[0].outcomeText,
            String(
                format: NSLocalizedString("guandan_triple_a_lose_headline", value: "三 A 不过判负 · %@ 获胜", comment: ""),
                "蓝队"
            )
        )

        // Multi-game series keeps win counts in summary and A3 in the forfeit round.
        let secondRound = CardRound(
            from: 4, to: 5, left: 14, right: 7, hands: 1,
            outcome: .pass, winner: .team1, endReason: GuandanFinishReason.passA.rawValue
        )
        var multi = record
        multi.team1FinalScore = 1
        multi.team2FinalScore = 1
        multi.extraData?["cardRounds"] = AnyCodable(CardSeriesRecordCodec.encodeRounds([singleRound, secondRound]))
        XCTAssertEqual(multi.displayScore(), "1 : 1")
        let multiRecap = ScoreboardRecordPresentation(record: multi).recap
        XCTAssertEqual(multiRecap.count, 2)
        XCTAssertEqual(multiRecap[0].resultScoreText, "A3 : 5")
        XCTAssertEqual(multiRecap[1].resultScoreText, "A : 7")
    }

    @MainActor
    func testGuandanRoomCardRulesTripleALoseFlowAndPersistence() throws {
        let rules = CardRoomRules(game: "guandan")
        var setup = SportsSetupResult(team1Name: "红队", team2Name: "蓝队")
        setup.guandanTripleA = true
        setup.guandanPassACondition = "not_last"
        setup.guandanTripleAFallbackRank = "J"
        setup.guandanTripleAFailAction = "lose"
        var root = try XCTUnwrap(rules.seed(setup, at: 1_000))

        // Reach A for Red (2 -> 5 -> 8 -> J -> A).
        for stepAt in [2_000, 3_000, 4_000, 5_000] {
            root = try XCTUnwrap(rules.apply(.sport("settle", 0, 3), to: root, at: stepAt))
        }
        // Fail A 3 times with +1 each (not_last requires +2/+3).
        root = try XCTUnwrap(rules.apply(.sport("settle", 0, 1), to: root, at: 6_000))
        root = try XCTUnwrap(rules.apply(.sport("settle", 0, 1), to: root, at: 7_000))
        // 3rd failure: Blue wins +1 (2 -> 3), Red forfeits at A3.
        root = try XCTUnwrap(rules.apply(.sport("settle", 1, 1), to: root, at: 8_000))

        let match = try XCTUnwrap(rules.guandanMatch(root))
        XCTAssertEqual(match.phase, .finished)
        XCTAssertEqual(match.finalWinner, .blue)
        XCTAssertEqual(match.finishReason, .tripleALose)
        XCTAssertEqual(match.redAFailCount, 3)
        XCTAssertEqual(rules.pendingWinner(root), .team2)

        let pendingView = try XCTUnwrap(rules.project(root))
        XCTAssertEqual(pendingView.sport["leftDisplayScore"]?.stringValue, "A3")
        XCTAssertEqual(pendingView.sport["rightDisplayScore"]?.stringValue, "3")
        let logCodes = (root["settings"]?["actions"]?.arrayValue ?? []).compactMap { $0["cardRecordOpCode"]?.stringValue }
        XCTAssertTrue(logCodes.contains("gd_triple_a_lose"))

        // Next round preserves tripleAFailAction == .lose and records endReason on round 1.
        let nextRoot = try XCTUnwrap(rules.apply(.sport("next_game", 0, 0), to: root, at: 9_000))
        let nextMatch = try XCTUnwrap(rules.guandanMatch(nextRoot))
        XCTAssertEqual(nextMatch.tripleAFailAction, .lose)
        XCTAssertNil(nextMatch.finishReason)
        let savedRounds = try XCTUnwrap(RoomCardProgress.read(nextRoot)?.cardRounds)
        XCTAssertEqual(savedRounds.count, 1)
        XCTAssertEqual(savedRounds[0].endReason, CardRound.endReasonTripleALose)
        XCTAssertEqual(savedRounds[0].winner, .team2)

        // Finishing the single game keeps A3 vs 3 in projection and writes extraData in room record.
        let finishedRoot = try XCTUnwrap(rules.apply(.sport("finish", 0, 0), to: root, at: 9_000))
        let finishedView = try XCTUnwrap(rules.project(finishedRoot))
        XCTAssertTrue(finishedView.finished)
        XCTAssertEqual(finishedView.sport["leftDisplayScore"]?.stringValue, "A3")
        XCTAssertEqual(finishedView.sport["rightDisplayScore"]?.stringValue, "3")

        let packed = try XCTUnwrap(RoomWirePacking.pack(finishedRoot))
        let project = CoScoreProjectState(codec: rules.codec, payload: packed)
        let roomRecord = try XCTUnwrap(CoScoringRoomRecord.make(
            id: UUID(),
            gameType: "guandan",
            project: project,
            end: Date(timeIntervalSince1970: 10)
        ))
        XCTAssertEqual(roomRecord.extraData?["guandanTripleAFailAction"]?.value as? String, "lose")
        XCTAssertEqual(roomRecord.extraData?["guandanFinishReason"]?.value as? String, "triple_a_lose")
        XCTAssertEqual(roomRecord.displayScore(), "A3 : 3")

        // Reset preserves tripleAFailAction == .lose.
        let resetRoot = try XCTUnwrap(rules.apply(.sport("reset", 0, 0), to: nextRoot, at: 10_000))
        XCTAssertEqual(rules.guandanMatch(resetRoot)?.tripleAFailAction, .lose)
    }
}
