import LinkCore
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import XCTest
@testable import jifen

@MainActor
final class ScoreboardRecordV4Tests: XCTestCase {
    func testThreeBasketballOvertimeStartScoreUsesSavedRecordOrLegacySnapshot() {
        var record = makeRecord(gameType: .threeBasketball)
        XCTAssertNil(record.threeBasketballOvertimeStartScore)
        record.stateSnapshot = Data(#"{"state":{"isOvertime":true,"overtimeStartScore":14}}"#.utf8)
        XCTAssertEqual(record.threeBasketballOvertimeStartScore, 14)
        record.stateSnapshot = nil
        record.extraData = ["basketballIsOT": AnyCodable(true), "basketballOTStartScore": AnyCodable(0)]
        XCTAssertEqual(record.threeBasketballOvertimeStartScore, 0)
        record.status = .draft
        XCTAssertNil(record.threeBasketballOvertimeStartScore)
    }

    func testEveryCatalogScoreboardReopensItsCloudPayloadInTheNativeDetailModel() throws {
        for item in GameCatalog.scoreboardItems {
            let native = makeRecord(id: "cloud-catalog-" + item.gameType.canonicalScoreboardIdentifier, gameType: item.gameType)
            let envelope = try PersonalRecordAdapter.envelope(native)
            let restored = try XCTUnwrap(PersonalCloudRecordDecoder.scoreboard(envelope), item.gameType.rawValue)
            XCTAssertEqual(restored.gameType, native.gameType)
            XCTAssertEqual(restored.id, native.id)
            XCTAssertEqual(restored.team1FinalScore, native.team1FinalScore)
            XCTAssertEqual(restored.team2FinalScore, native.team2FinalScore)
            XCTAssertEqual(restored.startTime, native.startTime)
            XCTAssertEqual(restored.duration, native.duration)
        }
    }

    func testIOSCloudDetailRestoresFullRecordAndUsesCommonAnnotation() throws {
        var native = makeRecord()
        native.detailedActions = [
            .init(type: .matchStarted, epochMilliseconds: 1_700_000_000_000, scores: [0, 0]),
            .init(type: .scoreChanged, epochMilliseconds: 1_700_000_001_000, team: .team1, scores: [1, 0], setNumber: 1, scoreChange: 1),
            .init(type: .setFinished, epochMilliseconds: 1_700_000_060_000, scores: [11, 7], setNumber: 1, winner: .team1)
        ]
        native.setResults = ScoreboardRecordActionAdapter.setResults(from: native.detailedActions!)
        native.projectConfiguration = ["isSingles": AnyCodable(true)]
        native.stateSnapshot = Data("original snapshot".utf8)
        native.note = "old note"
        var envelope = try PersonalRecordAdapter.envelope(native)
        envelope.note = "cloud annotation"
        let restored = try XCTUnwrap(PersonalCloudRecordDecoder.scoreboard(envelope))
        XCTAssertEqual(restored.detailedActions, native.detailedActions)
        XCTAssertEqual(restored.setResults, native.setResults)
        XCTAssertEqual(restored.stateSnapshot, native.stateSnapshot)
        XCTAssertEqual(restored.projectConfiguration?["isSingles"]?.value as? Bool, true)
        XCTAssertEqual(restored.note, "cloud annotation")
        XCTAssertEqual(restored.startTime, native.startTime)
        XCTAssertEqual(restored.duration, native.duration)
        let detail = ScoreboardRecordPresentation(record: restored)
        XCTAssertEqual(detail.actions.count, 3)
        XCTAssertFalse(detail.recap.isEmpty)
        XCTAssertTrue(detail.canShowTrend)
        XCTAssertEqual(envelope.nativePayload["note"]?.string, "old note", "Rendering must not change the cached original")
    }

    func testAndroidAndHarmonyCloudDetailsNormalizeRecordedUnitsActionsAndSets() throws {
        for platform in ["android", "harmonyos"] {
            let envelope = PersonalRecordEnvelope(libraryId: "library", recordKey: "foreign", kind: "score", project: "pingpong",
                playedAt: 1_700_000_000_000, participantMode: "individual", participants: [],
                summary: ["leftScore": .integer(11), "rightScore": .integer(7), "durationMs": .integer(60_000)],
                origin: .init(platform: platform, nativeSchemaVersion: 1), nativePayload: [
                    "team1Name": .string("甲"), "team2Name": .string("乙"), "startTime": .integer(1_700_000_000_000),
                    "endTime": .integer(1_700_000_060_000), "duration": .integer(60_000),
                    "team1FinalScore": .integer(11), "team2FinalScore": .integer(7), "team1SetScore": .integer(1), "team2SetScore": .integer(0),
                    "winner": .string("TEAM1"), "extraData": .object(["isSingles": .bool(true)]),
                    "actions": .array([
                        .object(["timestamp": .integer(1_700_000_000_000), "actionType": .string("GAME_START"), "team1Score": .integer(0), "team2Score": .integer(0)]),
                        .object(["timestamp": .integer(1_700_000_001_000), "actionType": .string("SCORE_ADD"), "team": .string("TEAM1"), "team1Score": .integer(1), "team2Score": .integer(0), "scoreChange": .integer(1), "setNumber": .integer(1)]),
                        .object(["timestamp": .integer(1_700_000_060_000), "actionType": .string("SET_END"), "team": .string("TEAM1"), "team1Score": .integer(11), "team2Score": .integer(7), "setNumber": .integer(1)])]),
                    "sets": .array([.object(["setNumber": .integer(1), "team1Score": .integer(11), "team2Score": .integer(7), "winner": .string("TEAM1")])])
                ], assetIds: [])
            let restored = try XCTUnwrap(PersonalCloudRecordDecoder.scoreboard(envelope), platform)
            XCTAssertEqual(restored.duration, 60)
            XCTAssertEqual(restored.startTime.timeIntervalSince1970, 1_700_000_000)
            XCTAssertEqual(restored.endTime?.timeIntervalSince1970, 1_700_000_060)
            XCTAssertEqual(restored.detailedActions?.map(\.type), [.matchStarted, .scoreChanged, .setFinished])
            XCTAssertEqual(restored.detailedActions?[1].team, .team1)
            XCTAssertEqual(restored.setResults?.first?.scores, [11, 7])
            XCTAssertEqual(restored.resolvedWinnerRecordTeam, .team1)
            XCTAssertEqual(restored.displayScore(), "1 : 0")
            XCTAssertEqual(RecordListPresentation(envelope).score, restored.displayScore(), "Cloud list and detail must use the same score hierarchy")
            XCTAssertNil(restored.stateSnapshot, "A foreign replay snapshot cannot be reinterpreted as an iOS session")
        }
    }

    func testForeignTimerCloudDetailsPreserveActionsAndConvertClockMilliseconds() throws {
        for platform in ["android", "harmonyos"] {
            var envelope = PersonalRecordEnvelope(libraryId: "library", recordKey: "foreign-timer", kind: "timer", project: "chess",
                playedAt: 1_700_000_000_000, participantMode: "none", participants: [], summary: ["durationMs": .integer(65_000)],
                origin: .init(platform: platform, nativeSchemaVersion: 1), nativePayload: [
                    "id": .string("foreign-timer"), "startTime": .integer(1_700_000_000_000), "winner": .string("PLAYER2"),
                    "actions": .array([
                        .object(["timestamp": .integer(1_700_000_000_000), "actionType": .string("GAME_START"), "player1Time": .integer(300_000), "player2Time": .integer(300_000)]),
                        .object(["timestamp": .integer(1_700_000_003_500), "actionType": .string("PLAYER_SWITCH"), "fromPlayer": .string("PLAYER1"), "toPlayer": .string("PLAYER2"), "player1Time": .integer(296_500), "player2Time": .integer(300_000)]),
                        .object(["timestamp": .integer(1_700_000_004_000), "actionType": .string("GAME_PAUSE")]),
                        .object(["timestamp": .integer(1_700_000_004_500), "actionType": .string("future-action")]),
                        .object(["actionType": .string("GAME_END")])])
                ], assetIds: [])
            let before = envelope.nativePayload
            let timer = try XCTUnwrap(PersonalCloudRecordDecoder.timer(envelope))
            XCTAssertEqual(timer.duration, 65)
            XCTAssertEqual(timer.winner, BoardTimerParticipantNames.name(for: .chess, playerID: 2))
            XCTAssertEqual(timer.actions?.map(\.type), [.start, .move, .pause])
            XCTAssertEqual(timer.actions?[1].elapsed, 3.5)
            XCTAssertEqual(timer.actions?[1].actor, BoardTimerParticipantNames.name(for: .chess, playerID: 1))
            XCTAssertEqual(timer.actions?[1].leftRemaining, 297)
            XCTAssertEqual(timer.actions?[1].rightRemaining, 300)
            XCTAssertNil(timer.actions?[2].leftRemaining)
            XCTAssertEqual(envelope.nativePayload, before)
            envelope.recordKey = "another-timer"
            let mismatch = try XCTUnwrap(PersonalCloudRecordDecoder.timer(envelope))
            XCTAssertNil(mismatch.actions)
            XCTAssertNil(mismatch.winner)
        }
    }

    func testCloudDetailDoesNotInventHistoryOrTrustMismatchedNativeIdentity() throws {
        let native = makeRecord()
        var envelope = try PersonalRecordAdapter.envelope(native)
        envelope.recordKey = "another-record"
        XCTAssertNil(PersonalCloudRecordDecoder.scoreboard(envelope))
        envelope.recordKey = native.id
        envelope.nativePayload = [:]
        XCTAssertNil(PersonalCloudRecordDecoder.scoreboard(envelope))
        envelope.origin.platform = "android"
        XCTAssertNil(PersonalCloudRecordDecoder.scoreboard(envelope))
        envelope.kind = "timer"; envelope.project = "chess"; envelope.summary["durationMs"] = .integer(65_000)
        let timer = try XCTUnwrap(PersonalCloudRecordDecoder.timer(envelope))
        XCTAssertEqual(timer.duration, 65)
        XCTAssertNil(timer.actions)
    }

    func testCloudReplayDoesNotCopyIdentityFromSameIDInAnotherMergedLibrary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = ParticipantIdentityStore(fileURL: root.appendingPathComponent("identity.json"))
        let native = makeRecord()
        let libraryA = identity.ledger.libraryId
        try identity.registerRecord(native.id, selections: ["side:0": .init(name: "A", personRef: identity.person)])
        try identity.adopt(libraryId: libraryA, accountId: "A", person: .init(id: "person-a", kind: .account))
        try identity.beginAccount("B")
        let libraryB = identity.ledger.libraryId
        try identity.completeAccountLink(masterId: "B", sourceId: "A", mode: "merge")
        try identity.recordReceived(key: native.id, libraryId: libraryB)
        var envelope = try PersonalRecordAdapter.envelope(native, identity: identity)
        envelope.libraryId = libraryB
        envelope.participants = [.init(seatKey: "side:1", kind: "PERSON", nameSnapshot: "B", personRef: identity.person)]
        let setup = try XCTUnwrap(PersonalCloudRecordDecoder.replaySetup(native, envelope: envelope, identity: identity))
        XCTAssertNil(setup.participantSelections?["side:0"])
        XCTAssertEqual(setup.participantSelections?["side:1"]?.personRef, identity.person)
        XCTAssertEqual(identity.libraryId(for: native.id), libraryA, "Viewing a cloud record must not import over the native one")
    }

    func testSyncedIOSListKeepsNativeSetScoreAndNames() throws {
        var record = makeRecord()
        record.team1SetScore = 2
        record.team2SetScore = 1
        let local = RecordListPresentation(ScoreboardRecordSummary(from: record))
        let synced = RecordListPresentation(try PersonalRecordAdapter.envelope(record))
        XCTAssertEqual(synced.title, local.title)
        XCTAssertEqual(synced.score, "2 : 1")
        XCTAssertEqual(synced.gameType, local.gameType)
        XCTAssertEqual(synced.time, local.time)
        XCTAssertEqual(synced.duration, local.duration)
    }

    func testForeignMultiplayerListUsesAllNamesAndScores() {
        let record = PersonalRecordEnvelope(libraryId: "library", recordKey: "multi", kind: "score",
            project: "multi_scoreboard", playedAt: 1_700_000_000_000, participantMode: "individual", participants: [],
            summary: ["title": .string("multi_scoreboard"), "leftScore": .integer(0), "rightScore": .integer(0),
                "players": .array([.object(["name": .string("A"), "score": .integer(20)]),
                    .object(["name": .string("B"), "score": .integer(-5)]),
                    .object(["name": .string("C"), "score": .integer(8)])])],
            origin: .init(platform: "android", nativeSchemaVersion: 1), nativePayload: [:], assetIds: [])
        let row = RecordListPresentation(record)
        XCTAssertEqual(row.gameType, .multiScoreboard)
        XCTAssertEqual(row.title, "A vs B vs C")
        XCTAssertEqual(row.score, "20 : -5 : 8")
        XCTAssertEqual(row.participantCount, 3)
    }

    func testGroupListKeepsGroupTitleAndBothDoublesSides() {
        let record = PersonalRecordEnvelope(libraryId: "group:one", recordKey: "result", kind: "score",
            project: "badminton_doubles", playedAt: 1_700_000_000_000, participantMode: "individual",
            participants: [
                .init(seatKey: "A:0", kind: "PERSON", nameSnapshot: "A1", sideKey: "A"),
                .init(seatKey: "A:1", kind: "PERSON", nameSnapshot: "A2", sideKey: "A"),
                .init(seatKey: "B:0", kind: "PERSON", nameSnapshot: "B1", sideKey: "B"),
                .init(seatKey: "B:1", kind: "PERSON", nameSnapshot: "B2", sideKey: "B")],
            summary: ["title": .string("周末羽毛球"), "leftScore": .integer(2), "rightScore": .integer(1)],
            origin: .init(nativeSchemaVersion: 1, sourceSystem: "group"), nativePayload: [:], assetIds: [])
        let row = RecordListPresentation(record)
        XCTAssertEqual(row.gameType, .badminton)
        XCTAssertEqual(row.title, "周末羽毛球")
        XCTAssertEqual(row.names, "A1 / A2 vs B1 / B2")
        XCTAssertEqual(row.score, "2 : 1")
    }

    func testForeignTimerListShowsDurationWithoutInventingAScore() {
        let record = PersonalRecordEnvelope(libraryId: "library", recordKey: "timer", kind: "timer",
            project: "chess", playedAt: 1_700_000_000_000, participantMode: "none", participants: [],
            summary: ["title": .string("chess"), "durationMs": .integer(65_000)],
            origin: .init(platform: "harmony", nativeSchemaVersion: 1), nativePayload: [:], assetIds: [])
        let row = RecordListPresentation(record)
        XCTAssertEqual(row.title, jifen.GameType.chess.displayName)
        XCTAssertEqual(row.duration, 65)
        XCTAssertNil(row.score)
    }

    func testTournamentAnotherMatchKeepsActivePresetAndRecordTitle() {
        let record = makeConfigurationRecord(gameType: .nineBall, configuration: [
            "nineBallRuleVersion": AnyCodable(3), "nineBallRuleFamily": AnyCodable("tournament"),
            "nineBallPointScheme": AnyCodable("14710"), "nineBallThirdFoul": AnyCodable(5),
            "nineBallBreakRule": AnyCodable("alternate"), "nineBallTotalRacks": AnyCodable(3),
            "nineBallHandoffEnabled": AnyCodable(false)
        ])
        let setup = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(setup.nineBallRuleFamily, "tournament")
        XCTAssertEqual(setup.nineBallThirdFoul, 5)
        XCTAssertEqual(setup.nineBallTotalRacks, 3)
        XCTAssertEqual(setup.nineBallBreakRule, "alternate")
        XCTAssertEqual(setup.nineBallHandoffEnabled, false)
        XCTAssertEqual(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(operationCode: "nine_ball_tournament_foul", summary: "Third foul, opponent +2"), "Third foul, opponent +2")
    }

    func testNineBallTransferTitlesUseFullSavedSummaryOnlyForNewOperations() {
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
                operationCode: "nine_ball_transfer_big_gold",
                summary: "  甲 大金：甲 +20，乙 −10，丙 −10  "
            ),
            "甲 大金：甲 +20，乙 −10，丙 −10"
        )
        XCTAssertNil(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
            operationCode: "big_gold", summary: "旧记录不改写"
        ))
        XCTAssertNil(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
            operationCode: "nine_ball_transfer_handoff", summary: "  "
        ))
        XCTAssertEqual(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
            operationCode: "nine_ball_breaker_changed", summary: "本局改为乙开球"
        ), "本局改为乙开球")
        XCTAssertEqual(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
            operationCode: "nine_ball_shot_pot", summary: " 进 1, 3 号球  "
        ), "进 1, 3 号球")
        XCTAssertEqual(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
            operationCode: "nine_ball_shot_miss", summary: "未进"
        ), "未进")
        XCTAssertNil(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
            operationCode: "nine_ball_shot_unknown", summary: "  "
        ))
    }

    func testNineBallLegacyBadgeOnlyReadsVersionAndNeverChangesStoredScores() throws {
        var record = makeRecord(gameType: .nineBall)
        record.team1FinalScore = 17
        record.team2FinalScore = 3
        record.actions = ["甲 小金 +7"]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(record)
        XCTAssertTrue(record.isLegacyNineBallRecord)
        XCTAssertTrue(ScoreboardRecordSummary(from: record).isLegacyNineBallRecord)
        XCTAssertEqual(try encoder.encode(record), before)

        record.extraData = ["chaseRuleVersion": AnyCodable(2)]
        XCTAssertFalse(record.isLegacyNineBallRecord)
        XCTAssertFalse(ScoreboardRecordSummary(from: record).isLegacyNineBallRecord)
        XCTAssertEqual(record.team1FinalScore, 17)
        XCTAssertEqual(record.team2FinalScore, 3)
        XCTAssertEqual(record.actions, ["甲 小金 +7"])
    }

    func testNineBallReplayGroupsShotsAndPenaltyTransfersByRack() throws {
        var record = makeRecord(gameType: .nineBall)
        XCTAssertNil(NineBallRecordReplay(record))
        record.projectConfiguration = ["nineBallShotBallCount": AnyCodable(6)]
        record.detailedActions = [
            .init(type: .scoreChanged, scores: [3, -3], roundNumber: 2,
                operationPayload: #"{"roundNumber":1,"deltas":[3,-3],"chaseShot":{"rack":1,"index":1,"player":0,"kind":"normal_win","balls":[9]}}"#),
            .init(type: .foul, scores: [1, -1], roundNumber: 2, operationCode: "nine_ball_penalty_foul",
                operationPayload: #"{"roundNumber":2,"deltas":[-2,2],"penaltyName":"Clock"}"#)
        ]
        let replay = try XCTUnwrap(NineBallRecordReplay(record))
        XCTAssertEqual(replay.racks.map(\.number), [1, 2])
        XCTAssertEqual(replay.racks.map { $0.actions.count }, [1, 1])
        let penalty = try XCTUnwrap(replay.racks.last?.actions.first)
        XCTAssertEqual(NineBallRecordReplay.deltas(penalty), [-2, 2])
        XCTAssertTrue(record.competitionDisplayName.contains(NSLocalizedString("nine_ball_shot_size_6", comment: "")))
        XCTAssertEqual(ScoreboardRecordSummary(from: record).competitionDisplayName, record.competitionDisplayName)
    }

    func testNineBallEndingFoulUsesOnlyPlayedNextRack() throws {
        var record = makeRecord(gameType: .nineBall)
        record.extraData = ["chaseRuleVersion": AnyCodable(3), "chaseShotBallCount": AnyCodable(9),
                            "chaseRoundNumber": AnyCodable(2)]
        let ending = DetailedScoreAction(type: .foul, team: .team1, scores: [-4, 4], roundNumber: 1,
            operationPayload: #"{"chaseEventKind":"foul","chaseEndsRound":true,"chaseShotBalls":[9],"chaseContinuePlayer":1}"#)
        let next = DetailedScoreAction(type: .scoreChanged, team: .team1, scores: [-4, 4], roundNumber: 2,
            operationPayload: #"{"chaseEventKind":"pot","chaseBreakerPlayer":0,"chaseShotBalls":[1]}"#)
        record.detailedActions = [ending]
        let last = try XCTUnwrap(NineBallChaseRecordViewData.build(record)?.racks.first)
        XCTAssertNil(last.nextBreaker)
        record.detailedActions = [ending, next]
        let first = try XCTUnwrap(NineBallChaseRecordViewData.build(record)?.racks.first)
        XCTAssertEqual(first.nextBreaker, 0)
    }

    func testNineBallLegacyTwoPlayerFoulOnlyCreditsOpponentWithEvidence() throws {
        func legacyEvent(scores: [Int], scoreChange: Int, payload: String) throws -> NineChaseEvent {
            var record = makeRecord(gameType: .nineBall)
            record.extraData = ["chaseRuleVersion": AnyCodable(1)]
            record.detailedActions = [
                DetailedScoreAction(
                    type: .foul, team: .team1, scores: scores, scoreChange: scoreChange,
                    operationPayload: payload
                )
            ]
            let view = try XCTUnwrap(NineBallChaseRecordViewData.build(record))
            XCTAssertTrue(view.scenario == .legacy)
            return try XCTUnwrap(view.timeline.first)
        }

        // 无犯规模式与对手增分证据：保留犯规者，不把正值记到任何人
        let unknown = try legacyEvent(
            scores: [3, 0], scoreChange: 3,
            payload: #"{"chaseEventKind":"foul","chasePenaltyName":"旧版罚分"}"#
        )
        XCTAssertEqual(unknown.kind, "foul")
        XCTAssertEqual(unknown.actor, 0)
        XCTAssertEqual(unknown.receiver, -1)
        XCTAssertTrue(unknown.delta.isEmpty)
        XCTAssertNil(unknown.amount)

        // 明确 opponent_bonus：记给对手
        let opponent = try legacyEvent(
            scores: [0, 3], scoreChange: 3,
            payload: #"{"chaseEventKind":"foul","chaseFoulMode":"opponent_bonus"}"#
        )
        XCTAssertEqual(opponent.actor, 0)
        XCTAssertEqual(opponent.receiver, 1)
        XCTAssertEqual(opponent.delta, [0, 3])
        XCTAssertEqual(opponent.amount, 3)

        // 旧记录无模式，但快照显示只有对手增分：记给对手
        let evidence = try legacyEvent(
            scores: [0, 3], scoreChange: 3,
            payload: #"{"chaseEventKind":"foul"}"#
        )
        XCTAssertEqual(evidence.actor, 0)
        XCTAssertEqual(evidence.receiver, 1)
        XCTAssertTrue(evidence.delta.isEmpty)
        XCTAssertEqual(evidence.amount, 3)
    }

    func testUndoJoinedNineBallShotRestoresOriginalLogEntry() throws {
        let pot = DetailedScoreAction(type: .scoreChanged, team: .team1, operationCode: "nine_ball_shot_pot")
        let joined = DetailedScoreAction(type: .scoreChanged, team: .team1, operationCode: "nine_ball_transfer_big_gold")
        var context = ScoreSessionRecordContext(actionLog: ["pot"], detailedActions: [pot])
        context.pushUndoCheckpoint()
        context.preserveReplacedActionForUndo()
        context.actionLog = ["combined"]
        context.detailedActions = [joined]

        var restored = try XCTUnwrap(ScoreSessionRecordContext.decode(context.encoded))
        XCTAssertTrue(restored.restoreLastUndoCheckpoint())
        XCTAssertEqual(restored.actionLog, ["pot"])
        XCTAssertEqual(restored.detailedActions, [pot])
        XCTAssertEqual(restored.actionCount, 1)
    }

    func testThreePoolRematchRoundTripsRecordAndDisplay() throws {
        var record = makeRecord(gameType: .eightBall)
        let match = RotationMatch(id: record.id, start: 0, names: ["A", "B", "C"])
            .win(seat: 0, now: 1)
            .advance(keep: true)
        XCTAssertEqual(match.rotationDisplayFields["rotationRematch"], .boolean(true))
        XCTAssertEqual(match.rotationDisplayFields["rotationBreaker"], .integer(1))
        XCTAssertEqual(match.rotationDisplayFields["rotationBench"], .integer(2))
        let second = match.win(seat: 1, now: 2)
        XCTAssertEqual(second.rotationDisplayFields["rotationRematch"], .boolean(false))
        XCTAssertEqual(second.rotationDisplayFields["rotationWinner"], .integer(1))
        record.extraData = [
            "billiardsRotation": try XCTUnwrap(ThreePoolRulesCodec.anyCodable(match.rules)),
            "threePoolActions": try XCTUnwrap(ThreePoolRulesCodec.anyCodable(second.actions())),
            "players": AnyCodable(match.names.map { ["name": $0] })
        ]
        let saved = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
        let stats = try XCTUnwrap(ThreePoolRecordStatistics(saved))
        XCTAssertEqual(stats.rotation?.racks, second.racks)
    }

    func testThreePoolStatisticsRestoreRotationPairings() throws {
        var record = makeRecord(gameType: .eightBall)
        let match = RotationMatch(id: record.id, start: 0, names: ["A", "B", "C"])
            .win(seat: 0, now: 1)
        record.extraData = [
            "billiardsRotation": try XCTUnwrap(ThreePoolRulesCodec.anyCodable(match.rules)),
            "threePoolActions": try XCTUnwrap(ThreePoolRulesCodec.anyCodable(match.actions())),
            "players": AnyCodable(match.names.map { ["name": $0] })
        ]
        let saved = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
        let stats = try XCTUnwrap(ThreePoolRecordStatistics(saved))
        let rotation = try XCTUnwrap(stats.rotation)
        XCTAssertEqual(rotation.racks.map(\.winner), [0])
        XCTAssertEqual(rotation.racks.map(\.loser), [1])
        XCTAssertEqual(rotation.stats.map(\.wins), [1, 0, 0])

        let legacyBoxedActions = try JSONSerialization.jsonObject(with: JSONEncoder().encode(match.actions()))
        record.extraData?["threePoolActions"] = AnyCodable(legacyBoxedActions)
        let legacy = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
        let legacyStats = try XCTUnwrap(ThreePoolRecordStatistics(legacy))
        XCTAssertEqual(legacyStats.rotation?.racks, rotation.racks)
    }

    func testNineBallRuleVersionResolvesExtraBeforeConfigurationAndSnapshot() throws {
        var record = makeRecord(gameType: .nineBall)
        record.projectConfiguration = ["nineBallRuleVersion": AnyCodable(2)]
        XCTAssertFalse(record.isLegacyNineBallRecord)
        record.extraData = ["chaseRuleVersion": AnyCodable(1)]
        XCTAssertTrue(record.isLegacyNineBallRecord)

        record.extraData = nil
        record.projectConfiguration = nil
        record.stateSnapshot = try JSONSerialization.data(withJSONObject: ["state": ["ruleVersion": 2]])
        XCTAssertFalse(record.isLegacyNineBallRecord)
        let summary = ScoreboardRecordSummary(from: record)
        XCTAssertFalse(summary.isLegacyNineBallRecord)
        XCTAssertFalse(try JSONDecoder().decode(ScoreboardRecordSummary.self, from: JSONEncoder().encode(summary)).isLegacyNineBallRecord)
        XCTAssertFalse(makeRecord(gameType: .snooker).isLegacyNineBallRecord)
    }

    func testNineBallAnotherMatchRestoresBreakerAndTransferOptions() {
        let record = makeConfigurationRecord(gameType: .nineBall, configuration: [
            "nineBallRuleVersion": AnyCodable(2),
            "nineBallBreakerPlayer": AnyCodable(2),
            "nineBallHandoffDoubleEnabled": AnyCodable(true),
            "nineBallSmallGoldAllPay": AnyCodable(true),
            "nineBallGoldRetainsBreak": AnyCodable(false),
            "nineBallGoldenNine": AnyCodable(4)
        ])
        let setup = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(setup.nineBallBreakerPlayer, 2)
        XCTAssertEqual(setup.nineBallHandoffDoubleEnabled, true)
        XCTAssertEqual(setup.nineBallSmallGoldAllPay, true)
        XCTAssertEqual(setup.nineBallGoldRetainsBreak, false)
        XCTAssertEqual(setup.nineBallGoldenNine, 4)
    }

    func testNineBallRestartRespectsDisabledAndLegacyHandoffRules() {
        let disabled = makeConfigurationRecord(gameType: .nineBall, configuration: [
            "nineBallRuleVersion": AnyCodable(3), "chaseHandoffDoubleEnabled": AnyCodable(false)
        ])
        XCTAssertEqual(ScoreboardRecordConfiguration.setup(from: disabled).nineBallHandoffDoubleEnabled, false)
        XCTAssertNil(ScoreboardRecordConfiguration.setup(from: makeRecord(gameType: .nineBall)).nineBallHandoffDoubleEnabled)
    }

    func testFootballLegacySyntheticSetScoreNeverReplacesRealGoalScore() {
        let record = ScoreboardRecord(
            id: "football-2-0",
            gameType: .football,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "主队",
            team2Name: "客队",
            team1FinalScore: 2,
            team2FinalScore: 0,
            team1SetScore: 1,
            team2SetScore: 1,
            totalScoreChanges: 2
        )

        XCTAssertFalse(record.shouldDisplaySecondaryScore)
        XCTAssertEqual(record.primaryScore.left, 2)
        XCTAssertEqual(record.primaryScore.right, 0)
        XCTAssertFalse(record.primaryScore.usesSetScore)
    }

    func testMahjongRecapSurvivesRecordRoundTripAndIgnoresIncompleteHands() throws {
        var record = makeRecord(gameType: .mahjong)
        XCTAssertNil(MahjongRecap(record: record))
        let hand = MahjongRecapHand(hand: 1, net: [3,-9,5,1], scores: [13,1,15,11], lines: ["抢杠胡"])
        let encoded = try JSONEncoder().encode([hand])
        record.extraData = ["mahjongHands": AnyCodable(String(decoding: encoded, as: UTF8.self)),
                            "mahjongSeats": AnyCodable(["东","南","西","北"])]
        let copy = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
        let recap = try XCTUnwrap(MahjongRecap(record: copy))
        XCTAssertEqual(recap.hands.first?.net, [3,-9,5,1])
        XCTAssertEqual(recap.hands.first?.scores, [13,1,15,11])
        record.extraData?["mahjongSeats"] = AnyCodable(["东","南"])
        XCTAssertNil(MahjongRecap(record: record))
    }

    func testArcheryReadsBothMobileRosterFormats() {
        for format in [CompetitionFormat.team, .mixedDoubles] {
            let count = format == .team ? 3 : 2
            let red = (1...count).map { "A\($0)" }
            let blue = (1...count).map { "B\($0)" }
            for source in [["archeryTeam0Players":AnyCodable(red),"archeryTeam1Players":AnyCodable(blue)],
                           ["teamCourtPlayers":AnyCodable(red + blue)]] {
                var config = source
                config["competitionFormat"] = AnyCodable(format.rawValue)
                config["team0ScreenSide"] = AnyCodable("right")
                config["archeryFirstSetStartingShooter"] = AnyCodable("right")
                let record = makeConfigurationRecord(gameType: .archery, configuration: config)
                let setup = ScoreboardRecordConfiguration.setup(from: record)
                XCTAssertEqual(setup.archeryPlayers, red + blue)
                XCTAssertEqual(setup.servingSide, "right")
                let draft = ManualScoreboardResumeState(record: record, scoreCoreGameType: .archeryDual)
                let model = ArcheryViewModel()
                model.restoreMatchFields(from: draft)
                XCTAssertEqual(model.match.archers, red + blue)
                XCTAssertTrue(model.match.sidesSwapped)
            }
        }
    }

    func testArcheryTeamRestoresFormatAndRoster() {
        for format in [CompetitionFormat.mixedDoubles, .team] {
            let count = format == .team ? 3 : 2
            var config = ["competitionFormat": AnyCodable(format.rawValue),
                          "servingSide": AnyCodable(MatchSide.right.rawValue)]
            for side in 1...2 {
                for i in 1...count { config["team\(side)Player\(i)Name"] = AnyCodable("P\(side)\(i)") }
            }
            let record = makeConfigurationRecord(gameType: .archery, configuration: config)
            let setup = ScoreboardRecordConfiguration.setup(from: record)
            var draft = ManualScoreboardResumeState(record: record, scoreCoreGameType: .archeryDual)
            draft.extraData = ["leftSets": AnyCodable(4), "rightSets": AnyCodable(4),
                               "currentShooterIsLeft": AnyCodable(false), "sidesSwapped": AnyCodable(true)]
            let model = ArcheryViewModel()
            model.restoreMatchFields(from: draft)
            XCTAssertEqual(model.match.arrowsPerSet, 1)
            XCTAssertEqual(model.match.activeArcher, "P21")
            XCTAssertTrue(model.match.sidesSwapped)
            XCTAssertEqual(model.match.leftName, record.team1Name)
            let store = ArcherySessionStore(leftName: "A", rightName: "B")
            store.configureOpening(leftName: "A", rightName: "B", openingIsLeft: false, setup: setup)
            XCTAssertEqual(store.state.arrowsPerSet, count * 2)
            XCTAssertEqual(store.state.activeArcher, "P21")
            XCTAssertTrue(store.apply(.recordArrow(side: nil, value: 8)).accepted)
            XCTAssertEqual(store.state.activeArcher, "P11")
            XCTAssertTrue(store.undo())
            XCTAssertEqual(store.state.activeArcher, "P21")
        }
    }

    func testArcheryOpeningShooterRestoresForAnotherMatch() {
        let record = makeConfigurationRecord(
            gameType: .archery,
            configuration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.archeryDual.rawValue),
                "servingSide": AnyCodable(MatchSide.right.rawValue)
            ]
        )

        XCTAssertEqual(ScoreboardRecordConfiguration.setup(from: record).servingSide, MatchSide.right.rawValue)
    }

    func testRejectedArcheryEditPreservesFullUndoHistory() {
        let store = ArcherySessionStore(leftName: "Left", rightName: "Right")
        let initial = store.state
        for index in 1...100 {
            XCTAssertTrue(store.apply(.setNames(left: "Left \(index)", right: "Right")).accepted)
        }
        let history = store.resumeHistory
        XCTAssertEqual(history.count, 100)

        XCTAssertFalse(store.apply(.adjustArrowSum(side: .left, delta: -1)).accepted)
        XCTAssertEqual(store.resumeHistory, history)
        for _ in 1...100 {
            XCTAssertTrue(store.undo())
        }
        XCTAssertEqual(store.state, initial)
        XCTAssertFalse(store.undo())
    }

    func testSnookerMatchTitleRestoresAndOverridesParticipantTitle() {
        let record = makeConfigurationRecord(
            gameType: .snooker,
            configuration: ["matchTitle": AnyCodable("  城市大师赛   决赛  ")]
        )

        XCTAssertEqual(record.configuredMatchTitle, "城市大师赛 决赛")
        XCTAssertEqual(record.displayMatchTitle, "城市大师赛 决赛")
        XCTAssertEqual(
            ScoreboardRecordConfiguration.setup(from: record).matchTitle,
            "城市大师赛 决赛"
        )
    }

    func testMatchTitleIsIgnoredForNonSnookerRecords() {
        let record = makeConfigurationRecord(
            gameType: .billiards,
            configuration: ["matchTitle": AnyCodable("不应显示")]
        )

        XCTAssertNil(record.configuredMatchTitle)
        XCTAssertEqual(record.displayMatchTitle, "红队 vs 蓝队")
    }

    func testRecordNoteTrimsAndTruncatesAtGraphemeBoundaries() {
        let emoji = String(repeating: "👨‍👩‍👧‍👦", count: 100)
        let normalized = ScoreboardRecordNote.normalize("  \(emoji)  ")

        XCTAssertNotNil(normalized)
        XCTAssertLessThanOrEqual(normalized?.unicodeScalars.count ?? 0, 300)
        XCTAssertTrue(normalized?.last == "👨‍👩‍👧‍👦" || normalized?.last == nil)
    }

    func testLegacyRecordDecodesWithoutNoteAndNewRecordRoundTripsNote() throws {
        var record = makeRecord()
        XCTAssertNil(record.note)
        record.note = "赛后复盘 👋"

        let decoded = try decoder().decode(ScoreboardRecord.self, from: encode(record))
        XCTAssertEqual(decoded.note, "赛后复盘 👋")
    }

    func testLegacyRecordDecodesWithoutCorrectionAndCorrectionRoundTrips() throws {
        let old = makeRecord()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encode(old)) as? [String: Any])
        XCTAssertNil(object["correction"])

        let decodedOld = try decoder().decode(ScoreboardRecord.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decodedOld.correction)

        var record = makeRecord()
        record.correction = RecordScoreCorrection(
            correctedAt: Date(timeIntervalSince1970: 1_700_000_100),
            previousTeam1FinalScore: 11,
            previousTeam2FinalScore: 7,
            previousTeam1SetScore: 2,
            previousTeam2SetScore: 1
        )
        let decoded = try decoder().decode(ScoreboardRecord.self, from: encode(record))
        XCTAssertEqual(decoded.correction, record.correction)
    }

    func testScoreCorrectionRewritesWinnerPreservesOriginalValuesAndReplayFields() throws {
        var record = makeRecord()
        record.team1SetScore = 2
        record.team2SetScore = 1
        record.stateSnapshot = Data("snapshot".utf8)

        // 局分优先：局分反转时胜者跟随局分
        let flipped = ScoreboardRecordCorrection.applied(
            to: record,
            team1FinalScore: 5,
            team2FinalScore: 11,
            team1SetScore: 1,
            team2SetScore: 2
        )
        XCTAssertEqual(flipped.winnerTeamID, .team1)
        XCTAssertEqual(flipped.correction?.previousTeam1FinalScore, 11)
        XCTAssertEqual(flipped.correction?.previousTeam2FinalScore, 7)
        XCTAssertEqual(flipped.correction?.previousTeam1SetScore, 2)
        XCTAssertEqual(flipped.correction?.previousTeam2SetScore, 1)
        XCTAssertEqual(flipped.stateSnapshot, record.stateSnapshot)

        // 局分相同回退当局分；平局清空胜者
        let tie = ScoreboardRecordCorrection.applied(
            to: record,
            team1FinalScore: 8,
            team2FinalScore: 8,
            team1SetScore: nil,
            team2SetScore: nil
        )
        XCTAssertNil(tie.winnerTeamID)
        XCTAssertNil(tie.winner)
        XCTAssertNil(tie.team1SetScore)

        // 二次纠错不覆盖首次留痕
        let twice = ScoreboardRecordCorrection.applied(
            to: flipped,
            team1FinalScore: 9,
            team2FinalScore: 3,
            team1SetScore: 2,
            team2SetScore: 0
        )
        XCTAssertEqual(twice.correction?.previousTeam1FinalScore, 11)
        XCTAssertEqual(twice.winnerTeamID, .team0)
    }

    func testV3RecordDecodesWithoutV4Fields() throws {
        let old = makeRecord(schemaVersion: 3, actions: ["left +1"])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encode(old)) as? [String: Any])
        object.removeValue(forKey: "detailedActions")
        object.removeValue(forKey: "setResults")
        object["schemaVersion"] = 3

        let decoded = try decoder().decode(ScoreboardRecord.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.schemaVersion, 3)
        XCTAssertNil(decoded.detailedActions)
        XCTAssertNil(decoded.setResults)
        XCTAssertEqual(decoded.actions, ["left +1"])
    }

    func testV4DetailedActionsRoundTrip() throws {
        let action = DetailedScoreAction(
            type: .scoreChanged,
            epochMilliseconds: 1_700_000_000_000,
            team: .team1,
            scores: [1, 0],
            setScores: [0, 0],
            setNumber: 1,
            scoreChange: 1,
            operationCode: "point"
        )
        let result = RecordSetResult(number: 1, scores: [11, 7], winner: .team1)
        var record = makeRecord()
        record.detailedActions = [action]
        record.setResults = [result]

        let decoded = try decoder().decode(ScoreboardRecord.self, from: encode(record))
        XCTAssertEqual(decoded.schemaVersion, 4)
        XCTAssertEqual(decoded.detailedActions, [action])
        XCTAssertEqual(decoded.setResults, [result])
    }

    func testDoudizhuRecordDetailShowsThreeSignedScoresRolesAndWinnerChanges() {
        let record = ScoreboardRecord(
            id: "doudizhu-detail",
            gameType: .doudizhu,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 8,
            team2FinalScore: -4,
            totalScoreChanges: 1,
            extraData: [
                "players": AnyCodable([
                    ["name": "甲", "finalScore": 8] as [String: Any],
                    ["name": "乙", "finalScore": -4] as [String: Any],
                    ["name": "丙", "finalScore": -4] as [String: Any]
                ])
            ]
        )
        let action = DetailedScoreAction(
            type: .roundFinished,
            scores: [8, -4, -4],
            roundNumber: 1,
            scoreChange: 8,
            winner: .team1,
            landlord: .team1,
            winners: [.team1],
            losers: [.team2, .team3],
            farmers: [.team2, .team3],
            participants: [
                .init(id: "player_1", name: "甲", score: 8, role: "landlord"),
                .init(id: "player_2", name: "乙", score: -4, role: "farmer"),
                .init(id: "player_3", name: "丙", score: -4, role: "farmer")
            ],
            operationCode: "doudizhu_round_landlord_1_farmers_2_3"
        )

        XCTAssertEqual(DoudizhuRecordDetailPolicy.scoreLine(for: action), "+8 / -4 / -4")
        XCTAssertEqual(DoudizhuRecordDetailPolicy.scoreLine(scores: [0, 2, -2]), "0 / +2 / -2")
        XCTAssertEqual(DoudizhuRecordDetailPolicy.winnerNames(for: action, record: record), ["甲"])
        let details = DoudizhuRecordDetailPolicy.scoreDetails(for: action, record: record)
        XCTAssertEqual(details.map(\.team), [.team1, .team2, .team3])
        XCTAssertEqual(details.map(\.playerName), ["甲", "乙", "丙"])
        XCTAssertEqual(details.map(\.role), [.landlord, .farmer, .farmer])
        XCTAssertEqual(details.map(\.scoreChange), [8, -4, -4])
        XCTAssertEqual(details.map(\.isWinner), [true, false, false])
    }

    func testDoudizhuRecordDetailProjectsTwoFarmerWinnersAndLandlordLoss() {
        let record = ScoreboardRecord(
            id: "doudizhu-farmers",
            gameType: .doudizhu,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: -6,
            team2FinalScore: 3,
            totalScoreChanges: 1,
            extraData: [
                "players": AnyCodable([
                    ["name": "甲", "finalScore": -6] as [String: Any],
                    ["name": "乙", "finalScore": 3] as [String: Any],
                    ["name": "丙", "finalScore": 3] as [String: Any]
                ])
            ]
        )
        let action = DetailedScoreAction(
            type: .roundFinished,
            scores: [-6, 3, 3],
            roundNumber: 1,
            scoreChange: 3,
            loser: .team1,
            landlord: .team1,
            winners: [.team2, .team3],
            losers: [.team1],
            farmers: [.team2, .team3],
            participants: [
                .init(id: "player_1", name: "甲", score: -6, role: "landlord"),
                .init(id: "player_2", name: "乙", score: 3, role: "farmer"),
                .init(id: "player_3", name: "丙", score: 3, role: "farmer")
            ],
            operationCode: "doudizhu_round_landlord_1_farmers_2_3"
        )

        XCTAssertEqual(DoudizhuRecordDetailPolicy.winnerNames(for: action, record: record), ["乙", "丙"])
        let details = DoudizhuRecordDetailPolicy.scoreDetails(for: action, record: record)
        XCTAssertEqual(details.map(\.team), [.team2, .team3, .team1])
        XCTAssertEqual(details.map(\.role), [.farmer, .farmer, .landlord])
        XCTAssertEqual(details.map(\.scoreChange), [3, 3, -6])
        XCTAssertEqual(details.map(\.isWinner), [true, true, false])
    }

    func testUserDefaultsBlobMigratesToIndividualAtomicFilesAndKeepsBackup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("record-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        let records = [makeRecord(id: "one", actions: ["left +1"]), makeRecord(id: "two", actions: ["right +1"])]

        try store.migrateIfNeeded(legacyData: encode(records))
        let migrated = store.loadRecords()

        XCTAssertEqual(Set(migrated.map(\.id)), ["one", "two"])
        XCTAssertTrue(migrated.allSatisfy {
            $0.schemaVersion == ScoreboardRecord.currentSchemaVersion
                && $0.detailedActions?.isEmpty == false
        })
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("scoreboard-records-v3-backup.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("index.json").path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".record.json") }.count, 2)
    }

    func testInterruptedLegacyMigrationRebuildsSummariesFromTheWrittenRecords() throws {
        let root = temporaryRecordRoot("summary-legacy-migration")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        let first = makeRecordWithStart(id: "first", startTime: 1_700_000_000)
        let second = makeRecordWithStart(id: "second", startTime: 1_700_000_001)
        try store.save(first)
        try store.save(second)
        let blockedURL = try recordBodyURL(in: root, id: second.id, decoder: decoder())
        try FileManager.default.removeItem(at: blockedURL)
        try FileManager.default.createDirectory(at: blockedURL, withIntermediateDirectories: false)
        var updated = first
        updated.team1FinalScore = 21
        let legacyData = try encode([updated, second])

        XCTAssertThrowsError(try store.migrateIfNeeded(legacyData: legacyData))

        let reopened = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertEqual(reopened.loadRecord(id: first.id)?.team1FinalScore, 21)
        XCTAssertEqual(reopened.loadSummaries().map(\.team1FinalScore), [21])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("migration-v4-complete").path))

        try FileManager.default.removeItem(at: blockedURL)
        try reopened.migrateIfNeeded(legacyData: legacyData)
        XCTAssertEqual(reopened.loadSummaries().map(\.id), [second.id, first.id])
        XCTAssertEqual(reopened.loadSummaries().last?.team1FinalScore, 21)
    }

    func testCorruptedRecordIsSkippedWithoutLosingHealthyRecord() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("record-corrupt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecord(id: "healthy"))
        try Data("not-json".utf8).write(to: root.appendingPathComponent("broken.record.json"), options: .atomic)

        XCTAssertEqual(store.loadRecords().map(\.id), ["healthy"])
    }

    func testRecordStorePropagatesSaveFailureInsteadOfSilentlyDroppingRecord() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("record-save-failure-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("not-a-directory".utf8).write(to: root, options: .atomic)
        let store = ScoreboardRecordFileStore(rootURL: root)

        XCTAssertThrowsError(try store.save(makeRecord(id: "must-not-disappear")))
    }

    func testFinishedSessionCommitWritesRecordBeforeRemovingResume() async throws {
        let sessionId = UUID()
        let record = makeRecord(id: sessionId.uuidString)
        var storedRecord: ScoreboardRecord?
        var events: [String] = []
        let coordinator = FinishedSessionCommitCoordinator(
            recordLookup: { _ in storedRecord },
            recordWriter: { value in
                events.append("record")
                storedRecord = value
            },
            resumeRemover: { _ in
                events.append("resume")
            }
        )

        let result = try await coordinator.commit(record, sessionId: sessionId)

        XCTAssertEqual(events, ["record", "resume"])
        XCTAssertTrue(result.recordWritten)
        XCTAssertNil(result.cleanupError)
        XCTAssertEqual(storedRecord?.id, record.id)
    }

    func testFinishedSessionCommitRecordFailureNeverRemovesResume() async {
        enum ProbeError: Error { case recordWrite }
        let sessionId = UUID()
        let record = makeRecord(id: sessionId.uuidString)
        var events: [String] = []
        let coordinator = FinishedSessionCommitCoordinator(
            recordLookup: { _ in nil },
            recordWriter: { _ in
                events.append("record")
                throw ProbeError.recordWrite
            },
            resumeRemover: { _ in
                events.append("resume")
            }
        )

        do {
            _ = try await coordinator.commit(record, sessionId: sessionId)
            XCTFail("Expected the formal record failure to propagate")
        } catch ProbeError.recordWrite {
            // Expected. The resume is still the recovery source.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(events, ["record"])
    }

    func testManualResumeRecoversPrefixedRecordIDForStartupReconciliation() throws {
        let sessionID = UUID()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("manual-resume-record-id-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let recordID = "football_\(sessionID.uuidString.lowercased())"
        let record = makeRecord(id: recordID, gameType: .football)
        let payload = try JSONEncoder().encode(ManualScoreboardResumeState(
            record: record,
            scoreCoreGameType: .football
        ))
        let envelope = ResumeSessionEnvelope(
            sessionId: sessionID,
            gameType: .football,
            startedAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            participants: [],
            scoreSummary: "1 : 0",
            payloadKind: .manualState,
            payload: payload
        )
        let snapshotURL = ResumeSessionRepository.snapshotURL(
            sessionId: sessionID,
            rootURL: root
        )
        try FileManager.default.createDirectory(
            at: snapshotURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(envelope).write(to: snapshotURL, options: .atomic)

        XCTAssertEqual(
            ManualResumeSessionStore.recordID(for: sessionID, rootURL: root),
            recordID
        )
    }

    func testFinishedSessionCleanupFailureRetriesWithoutRewritingRecord() async throws {
        enum ProbeError: Error { case cleanup }
        let sessionId = UUID()
        let record = makeRecord(id: sessionId.uuidString)
        var storedRecord: ScoreboardRecord?
        var cleanupShouldFail = true
        var events: [String] = []
        let coordinator = FinishedSessionCommitCoordinator(
            recordLookup: { _ in storedRecord },
            recordWriter: { value in
                events.append("record")
                storedRecord = value
            },
            resumeRemover: { _ in
                events.append("resume")
                if cleanupShouldFail { throw ProbeError.cleanup }
            },
            cleanupRetryScheduler: { _, _ in }
        )

        let first = try await coordinator.commit(record, sessionId: sessionId)
        XCTAssertTrue(first.recordWritten)
        XCTAssertNotNil(first.cleanupError)

        cleanupShouldFail = false
        let retry = try await coordinator.commit(record, sessionId: sessionId)

        XCTAssertFalse(retry.recordWritten)
        XCTAssertNil(retry.cleanupError)
        XCTAssertEqual(events, ["record", "resume", "resume"])
    }

    func testRecordIndexWriteFailureKeepsResumeAvailableForRetry() async throws {
        let sessionId = UUID()
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("record-index-failure-resume-\(UUID().uuidString)", isDirectory: true)
        let recordRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("record-index-failure-store-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: resumeRoot)
            try? FileManager.default.removeItem(at: recordRoot)
        }
        let resumeRepository = ResumeSessionRepository(rootURL: resumeRoot)
        let liveSession = ScoreSession<LineScoreState, LineScoreEvent>(
            sessionId: sessionId,
            gameType: .simpleScore,
            ruleFamily: .s1,
            reducerType: "line/v1",
            state: LineScoreState(
                leftName: "A",
                rightName: "B",
                rules: .freeCounter,
                leftScore: 1,
                rightScore: 0
            )
        )
        try await resumeRepository.save(liveSession)

        try FileManager.default.createDirectory(at: recordRoot, withIntermediateDirectories: true)
        // A directory at the index path lets the atomic record file write
        // succeed while forcing the subsequent index replacement to fail.
        try FileManager.default.createDirectory(
            at: recordRoot.appendingPathComponent("index.json"),
            withIntermediateDirectories: true
        )
        let recordStore = ScoreboardRecordFileStore(rootURL: recordRoot)
        let record = makeRecord(id: sessionId.uuidString)
        let coordinator = FinishedSessionCommitCoordinator(
            recordLookup: { _ in nil },
            recordWriter: { try recordStore.save($0) },
            resumeRemover: { id in try await resumeRepository.remove(sessionId: id) },
            cleanupRetryScheduler: { _, _ in }
        )

        do {
            _ = try await coordinator.commit(record, sessionId: sessionId)
            XCTFail("Expected the record index write to fail")
        } catch {
            // Expected: the durable phase is incomplete, so cleanup never runs.
        }

        let restored: ScoreSession<LineScoreState, LineScoreEvent>? = try await resumeRepository.load(
            sessionId: sessionId
        )
        XCTAssertNotNil(restored)
        let liveSessionIDs = try await resumeRepository.liveEntries().map(\.sessionId)
        XCTAssertEqual(liveSessionIDs, [sessionId])
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: recordRoot.path)
                .filter { $0.hasSuffix(".record.json") }
                .count,
            1,
            "The injected fault must occur after the record file write"
        )
    }

    func testReducerFinishedRecordUsesCoordinatorAndSchedulesCleanup() async {
        let sessionId = UUID()
        var writtenRecord: ScoreboardRecord?
        let cleanup = expectation(description: "resume cleanup scheduled after record write")
        let coordinator = FinishedSessionCommitCoordinator(
            recordLookup: { _ in writtenRecord },
            recordWriter: { record in writtenRecord = record },
            resumeRemover: { _ in cleanup.fulfill() }
        )
        let state = EightBallState.initial(targetPoints: 5)

        let success = ReducerScoreboardRecordPersistence.saveRecord(
            id: sessionId.uuidString,
            gameType: .eightBall,
            startedAt: Date(),
            leftName: "A",
            rightName: "B",
            left: 1,
            right: 0,
            actionCount: 1,
            actions: ["finish"],
            finished: true,
            snapshot: state,
            finishedSessionId: sessionId,
            finishedCommitCoordinator: coordinator
        )

        XCTAssertTrue(success)
        XCTAssertEqual(writtenRecord?.id, sessionId.uuidString)
        await fulfillment(of: [cleanup], timeout: 2)
    }

    func testReducerFinishedRecordReplacementOverwritesSnapshotAfterTerminalUndo() async throws {
        let sessionId = UUID()
        var storedRecord: ScoreboardRecord? = makeRecord(
            id: sessionId.uuidString,
            actions: ["old-finish"],
            gameType: .snooker
        )
        var writeCount = 0
        let cleanup = expectation(description: "replacement record cleanup scheduled")
        let coordinator = FinishedSessionCommitCoordinator(
            recordLookup: { _ in storedRecord },
            recordWriter: { record in
                writeCount += 1
                storedRecord = record
            },
            resumeRemover: { _ in cleanup.fulfill() }
        )
        var replacementState = SnookerState.initial(striker: .left, maxFrames: 1)
        replacementState.leftScore = 23
        replacementState.leftFrames = 1
        replacementState.finished = true

        let success = ReducerScoreboardRecordPersistence.saveRecord(
            id: sessionId.uuidString,
            gameType: .snooker,
            startedAt: Date(timeIntervalSince1970: 1),
            leftName: "甲",
            rightName: "乙",
            left: replacementState.leftScore,
            right: replacementState.rightScore,
            leftSets: replacementState.leftFrames,
            rightSets: replacementState.rightFrames,
            actionCount: 2,
            actions: ["point", "new-finish"],
            finished: true,
            snapshot: replacementState,
            finishedSessionId: sessionId,
            finishedCommitCoordinator: coordinator,
            replaceCommittedFinishedRecord: true
        )

        XCTAssertTrue(success)
        XCTAssertEqual(writeCount, 1, "The prior formal record must be overwritten exactly once")
        XCTAssertEqual(storedRecord?.actions, ["point", "new-finish"])
        XCTAssertEqual(storedRecord?.team1FinalScore, 23)
        let snapshotData = try XCTUnwrap(storedRecord?.stateSnapshot)
        XCTAssertEqual(
            try JSONDecoder().decode(SnookerState.self, from: snapshotData),
            replacementState
        )
        await fulfillment(of: [cleanup], timeout: 2)
    }

    func testCatalogDrivenRecordPoliciesCover30PublicEntriesAnd35ExactGameTypes() throws {
        let publicGameTypes = GameCatalog.scoreboardItems.map(\.gameType)
        XCTAssertEqual(publicGameTypes.count, 31)
        XCTAssertEqual(Set(publicGameTypes).count, 31)

        let exactGameTypes = ScoreCore.GameType.allCases
        XCTAssertEqual(exactGameTypes.count, 37)
        let mappedExactTypes = try exactGameTypes.map { exactType in
            try XCTUnwrap(jifen.GameType(scoreCoreGameType: exactType), "Missing public catalog mapping for \(exactType)")
        }
        // `.mahjong` 由 MahjongEntry 独立入口控制，不在静态 scoreboardItems（31 项）里。
        XCTAssertEqual(Set(mappedExactTypes), Set(publicGameTypes).union([.mahjong]))

        for game in publicGameTypes {
            let policy = ScoreboardRecordProjectPolicy.policy(for: game)
            XCTAssertEqual(
                policy.detailLayout,
                game == .multiScoreboard ? .multiScoreTimeline : .standard,
                "Unexpected detail layout for \(game)"
            )
            var record = makeRecord(id: "catalog-\(game.rawValue)", gameType: game)
            record.detailedActions = [
                .init(type: .scoreChanged, scores: [1, 0], scoreChange: 1)
            ]
            XCTAssertEqual(
                ScoreboardRecordPresentation(record: record).canShowTrend,
                policy.trendAllowed,
                "Trend presentation diverged from catalog policy for \(game)"
            )
        }

        let reachablePublicTypes = Set(publicGameTypes).union([.mahjong])
        for exactType in exactGameTypes {
            let publicType = try XCTUnwrap(jifen.GameType(scoreCoreGameType: exactType))
            XCTAssertTrue(reachablePublicTypes.contains(publicType), "\(exactType) is not reachable from GameCatalog")
            XCTAssertTrue(
                RecordsProjectFilter(gameType: publicType, scope: .exact(exactType))
                    .matches(scoreCoreGameType: exactType),
                "Exact record filter does not match \(exactType)"
            )
        }

        XCTAssertEqual(
            ScoreboardRecordProjectPolicy.policy(for: .multiScoreboard).detailLayout,
            .multiScoreTimeline
        )
        XCTAssertEqual(ScoreboardRecordProjectPolicy.policy(for: .tennis).recapKind, .tennisSets)
        XCTAssertEqual(ScoreboardRecordProjectPolicy.policy(for: .basketball).recapKind, .periods)
        XCTAssertEqual(ScoreboardRecordProjectPolicy.policy(for: .boxing).recapKind, .rounds)
        XCTAssertEqual(ScoreboardRecordProjectPolicy.policy(for: .multiScoreboard).recapKind, .ranking)
    }

    func testMultiScoreDetailBuilderParsesLegacyAdjustmentsAndFiltersLayout() {
        var record = makeRecord(gameType: .multiScoreboard)
        record.extraData = [
            "players": AnyCodable([
                ["name": "同名", "score": 4],
                ["name": "同名", "score": -2],
                ["name": "第三位", "score": 5]
            ])
        ]
        record.actions = [
            "1700000001000|adjust:0:+3",
            "1700000001000|adjust:1:-2",
            "1700000002000|edit:2:+5",
            "1700000002500|layout:landscape",
            "1700000003000|reset",
            "1700000004000|undo",
            "1700000005000|finish",
            "1700000006000|adjust:9:+1",
            "legacy_state"
        ]

        let rows = MultiScoreRecordDetailBuilder.build(record: record)

        XCTAssertEqual(rows.count, 8)
        XCTAssertEqual(rows[0].event, .scoreAdjustment(participantName: "同名", delta: 3))
        XCTAssertEqual(rows[1].event, .scoreAdjustment(participantName: "同名", delta: -2))
        XCTAssertNotEqual(rows[0].id, rows[1].id)
        XCTAssertEqual(rows[2].event, .scoreAdjustment(participantName: "第三位", delta: 5))
        XCTAssertEqual(rows[3].event, .reset)
        XCTAssertEqual(rows[4].event, .undo)
        XCTAssertEqual(rows[5].event, .matchFinished)
        XCTAssertEqual(rows[6].event, .scoreAdjustment(participantName: nil, delta: 1))
        XCTAssertEqual(rows[7].event, .stateChanged)
    }

    func testMultiScoreDetailBuilderSupportsUntimedLegacyAndStructuredFallback() {
        var record = makeRecord(gameType: .multiScoreboard)
        record.extraData = [
            "players": AnyCodable([
                ["name": "甲", "score": 1],
                ["name": "乙", "score": 2],
                ["name": "丙", "score": 3]
            ])
        ]
        record.actions = ["adjust:0:+1"]

        let untimed = MultiScoreRecordDetailBuilder.build(record: record)
        XCTAssertEqual(untimed.first?.epochMilliseconds, nil)
        XCTAssertEqual(untimed.first?.event, .scoreAdjustment(participantName: "甲", delta: 1))

        record.actions = ["1700000000000|layout:portrait"]
        record.detailedActions = [
            .init(type: .matchStarted, epochMilliseconds: 1_700_000_000_000),
            .init(
                type: .scoreChanged,
                epochMilliseconds: 1_700_000_001_000,
                team: .team3,
                scoreChange: -4
            ),
            .init(type: .matchFinished, epochMilliseconds: 1_700_000_002_000)
        ]

        let structured = MultiScoreRecordDetailBuilder.build(record: record)
        XCTAssertEqual(structured.map(\.event), [
            .matchStarted,
            .scoreAdjustment(participantName: "丙", delta: -4),
            .matchFinished
        ])
    }

    func testBasketballDetailsNeverShowScoreTrend() {
        for gameType in [jifen.GameType.basketball, .threeBasketball, .basketballTraining, .douniu] {
            var record = makeRecord(id: "no-trend-\(gameType.rawValue)", gameType: gameType)
            record.detailedActions = [
                .init(type: .scoreChanged, scores: [1, 0], scoreChange: 1),
                .init(type: .scoreChanged, scores: [1, 1], scoreChange: 1)
            ]

            XCTAssertFalse(ScoreboardRecordPresentation(record: record).canShowTrend, "\(gameType)")
        }
    }

    func testTrendUsesRealScoreChangesAndResetStartsNewSegment() {
        var record = makeRecord()
        record.detailedActions = [
            .init(type: .scoreChanged, scores: [1, 0], scoreChange: 1),
            .init(type: .foul, scores: [1, 0]),
            .init(type: .scoreChanged, scores: [1, 1], scoreChange: 1),
            .init(type: .reset, scores: [1, 1]),
            .init(type: .scoreChanged, scores: [0, 1], scoreChange: 1),
            .init(type: .scoreChanged, scores: [1, 1], scoreChange: 1)
        ]
        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.trendTabs.count, 2)
        XCTAssertEqual(
            presentation.trendTabs[0].points.map { [$0.left, $0.right] },
            [[0, 0], [1, 0], [1, 1]]
        )
        XCTAssertEqual(
            presentation.trendTabs[1].points.map { [$0.left, $0.right] },
            [[0, 0], [0, 1], [1, 1]]
        )
        XCTAssertNotEqual(presentation.trendTabs[0].title, presentation.trendTabs[1].title)
        XCTAssertTrue(presentation.canShowTrend)
    }

    func testTrendFallsBackAcrossPeriodSetAndRoundNumbers() {
        var record = makeRecord()
        record.detailedActions = [
            .init(type: .scoreChanged, scores: [1, 0], setNumber: 1, scoreChange: 1),
            .init(type: .scoreChanged, scores: [0, 1], periodNumber: 2, scoreChange: 1),
            .init(type: .scoreChanged, scores: [2, 0], roundNumber: 3, scoreChange: 1),
        ]

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.trendTabs.count, 1)
        XCTAssertEqual(
            presentation.trendTabs[0].points.map { [$0.left, $0.right] },
            [[0, 0], [1, 0], [0, 1], [2, 0]]
        )
        XCTAssertEqual(presentation.recap.count, 1)
        XCTAssertNil(presentation.recap.first?.number)
        XCTAssertEqual(presentation.recap.first?.actions.count, 3)
        XCTAssertEqual(presentation.recapGroupingQuality, .overallFallback)
    }

    func testTrendGeometryUsesOnlyTheSelectedTabPointCount() {
        let shortTab = ScoreboardTrendChartGeometry.xPositions(pointCount: 3, width: 200)
        let longTab = ScoreboardTrendChartGeometry.xPositions(pointCount: 9, width: 200)

        XCTAssertEqual(shortTab.first, 8)
        XCTAssertEqual(shortTab.last, 192)
        XCTAssertEqual(longTab.first, 8)
        XCTAssertEqual(longTab.last, 192)
        XCTAssertEqual(shortTab[1], 100)
    }

    func testTrendIncludesFoulUndoAndAdministrativeChangesInOriginalOrder() {
        var record = makeRecord(gameType: .snooker)
        record.detailedActions = [
            .init(type: .scoreChanged, epochMilliseconds: 1_000, scores: [1, 0], setNumber: 1, scoreChange: 1),
            .init(type: .foul, epochMilliseconds: 1_000, scores: [1, 4], setNumber: 1, scoreChange: 4),
            .init(type: .serveChanged, epochMilliseconds: 1_000, scores: [1, 4], setNumber: 1),
            .init(type: .undo, epochMilliseconds: 1_000, scores: [1, 0], setNumber: 1),
            .init(type: .stateChanged, epochMilliseconds: 1_000, scores: [3, 2], setNumber: 1, operationCode: "snooker_edit"),
            .init(type: .sideChanged, epochMilliseconds: 1_000, scores: [3, 2], setNumber: 1),
            .init(type: .setFinished, epochMilliseconds: 2_000, scores: [3, 2], setNumber: 1)
        ]

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.trendTabs.count, 1)
        XCTAssertEqual(
            presentation.trendTabs[0].points.map { [$0.left, $0.right] },
            [[0, 0], [1, 0], [1, 4], [1, 0], [3, 2]]
        )
    }

    func testTrendParsesLegacyLineScoreIntentsWhenDetailedActionsAreEmpty() {
        var record = makeRecord(
            actions: [
                "1000|adjust(side: ScoreCore.MatchSide.left, delta: 3)",
                "2000|pointWon(ScoreCore.MatchSide.right)",
                "3000|exchangeSides",
                "4000|finish"
            ],
            gameType: .simpleScore
        )
        record.detailedActions = []

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(
            presentation.trendTabs.first?.points.map { [$0.left, $0.right] },
            [[0, 0], [3, 0], [3, 1]]
        )
        XCTAssertTrue(presentation.canShowTrend)
    }

    func testTrendUsesStableLineScoreSnapshotsAndSplitsReset() {
        let record = makeRecord(
            actions: [
                "1000|snapshot|score_adjust|2,0",
                "2000|snapshot|undo|0,0",
                "3000|snapshot|score_adjust|0,1",
                "4000|snapshot|reset|0,0",
                "5000|snapshot|score_adjust|3,0",
                "6000|snapshot|finish|3,0"
            ],
            gameType: .billiards
        )

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.trendTabs.count, 2)
        XCTAssertEqual(
            presentation.trendTabs[0].points.map { [$0.left, $0.right] },
            [[0, 0], [2, 0], [0, 0], [0, 1]]
        )
        XCTAssertEqual(
            presentation.trendTabs[1].points.map { [$0.left, $0.right] },
            [[0, 0], [3, 0]]
        )
    }

    func testLineScoreViewModelRecordsExactSnapshotsForScoreUndoAndReset() {
        let controller = BaseScoreboardController.simpleScore()
        let viewModel = LineScoreViewModel(controller: controller, rules: .freeCounter)

        viewModel.adjustScore(isLeft: true, delta: 3)
        XCTAssertTrue(viewModel.undo())
        viewModel.adjustScore(isLeft: false, delta: 2)
        viewModel.reset()

        let bodies = controller.getGameActions().map { raw in
            raw.split(separator: "|", maxSplits: 1).dropFirst().first.map(String.init) ?? raw
        }
        XCTAssertEqual(bodies, [
            "snapshot|score_adjust|3,0",
            "snapshot|undo|0,0",
            "snapshot|score_adjust|0,2",
            "snapshot|reset|0,0"
        ])
    }

    func testLineScoreFinishUndoResumeAndRefinishKeepsOneTerminalAction() {
        let controller = BaseScoreboardController.simpleScore()
        let viewModel = LineScoreViewModel(controller: controller, rules: .freeCounter)
        viewModel.adjustScore(isLeft: true, delta: 2)
        viewModel.endGame()

        XCTAssertTrue(viewModel.gameFinished)
        XCTAssertTrue(viewModel.undo())
        XCTAssertFalse(viewModel.gameFinished)

        let resume = LineScoreResumeState(
            state: viewModel.sessionState,
            undoHistory: viewModel.resumeHistory,
            intentTimeline: controller.getGameActions()
        )
        let restoredController = BaseScoreboardController.simpleScore()
        restoredController.gameActions = resume.intentTimeline
        let restored = LineScoreViewModel(controller: restoredController, rules: .freeCounter)
        restored.restoreSession(resume)
        restored.endGame()

        let bodies = restoredController.getGameActions().map(actionBody)
        XCTAssertEqual(bodies.filter { $0.contains("|finish|") }.count, 1)
        XCTAssertEqual(restored.leftTeam.score, 2)
        XCTAssertTrue(restored.gameFinished)
        XCTAssertEqual(restored.persistenceRevision, 1)
    }

    func testBoxingAndArcheryUndoRollbackTerminalRecordActionsAcrossResume() {
        let boxingController = BaseScoreboardController.boxing()
        let boxing = BoxingViewModel(controller: boxingController)
        boxing.setMaxRounds(1)
        boxing.addRoundScore(leftPoints: 10, rightPoints: 9)
        XCTAssertTrue(boxing.gameFinished)
        XCTAssertTrue(boxing.undo())

        let boxingResume = BoxingResumeState(
            state: BoxingMatchState(
                leftName: boxing.leftTeam.name,
                rightName: boxing.rightTeam.name,
                maxRounds: boxing.maxRounds,
                leftTotal: boxing.leftTeam.score,
                rightTotal: boxing.rightTeam.score,
                leftRoundsWon: boxing.leftTeam.sets ?? 0,
                rightRoundsWon: boxing.rightTeam.sets ?? 0,
                currentRound: boxing.currentRound,
                sidesSwapped: boxing.sidesSwapped,
                finished: boxing.gameFinished
            ),
            undoHistory: boxing.resumeHistory,
            intentTimeline: boxingController.getGameActions()
        )
        let restoredBoxingController = BaseScoreboardController.boxing()
        restoredBoxingController.gameActions = boxingResume.intentTimeline
        let restoredBoxing = BoxingViewModel(controller: restoredBoxingController)
        restoredBoxing.restoreSession(boxingResume)
        restoredBoxing.addRoundScore(leftPoints: 10, rightPoints: 8)
        XCTAssertEqual(
            restoredBoxingController.getGameActions().map(actionBody).filter { $0.hasPrefix("round ") }.count,
            1
        )
        XCTAssertTrue(restoredBoxing.gameFinished)

        let archeryController = BaseScoreboardController(config: .init(gameType: .archery))
        let archery = ArcheryViewModel(controller: archeryController)
        archery.recordArrow(value: 10)
        archery.endGame()
        XCTAssertTrue(archery.gameFinished)
        XCTAssertTrue(archery.undo())
        XCTAssertFalse(archery.gameFinished)
        XCTAssertFalse(archery.detailedActions.contains { $0.type == .matchFinished })

        let archeryResume = ArcheryResumeState(
            state: archery.match,
            undoHistory: archery.resumeHistory,
            intentTimeline: archeryController.getGameActions(),
            detailedActions: archery.detailedActions,
            recordUndoCheckpoints: archery.recordUndoCheckpoints
        )
        let restoredArcheryController = BaseScoreboardController(config: .init(gameType: .archery))
        restoredArcheryController.gameActions = archeryResume.intentTimeline
        let restoredArchery = ArcheryViewModel(controller: restoredArcheryController)
        restoredArchery.restoreSession(archeryResume)
        restoredArchery.endGame()
        XCTAssertEqual(
            restoredArchery.detailedActions.filter { $0.type == .matchFinished }.count,
            1
        )
    }

    func testReducerAdaptersOwnTemplateMenuSnapshotsWithoutLegacyDuplicates() {
        let lineController = BaseScoreboardController.simpleScore()
        let line = LineScoreViewModel(controller: lineController, rules: .freeCounter)
        XCTAssertTrue(line.recordsExchangeActionInternally)
        XCTAssertTrue(line.recordsResetActionInternally)
        XCTAssertTrue(line.recordsUndoActionInternally)
        line.exchangeSides()
        line.reset()
        XCTAssertEqual(lineController.getGameActions().map(actionBody), [
            "snapshot|exchange_side|0,0",
            "snapshot|reset|0,0"
        ])

        let boxingController = BaseScoreboardController.boxing()
        let boxing = BoxingViewModel(controller: boxingController)
        boxing.exchangeSides()
        boxing.reset()
        XCTAssertEqual(boxingController.getGameActions().map(actionBody), [
            "snapshot|exchange_side|0,0|0,0",
            "snapshot|reset|0,0|0,0"
        ])

        let archeryController = BaseScoreboardController(config: .init(gameType: .archery))
        let archery = ArcheryViewModel(controller: archeryController)
        archery.exchangeSides()
        archery.reset()
        archery.endGame()
        XCTAssertEqual(archeryController.getGameActions().map(actionBody), [
            "snapshot|exchange_sides|0,0|0,0",
            "snapshot|reset|0,0|0,0",
            "snapshot|finish|0,0|0,0"
        ])
        XCTAssertEqual(archery.detailedActions.filter { $0.type == .sideChanged }.count, 1)
        XCTAssertEqual(archery.detailedActions.filter { $0.type == .reset }.count, 1)
        XCTAssertEqual(archery.detailedActions.filter { $0.type == .matchFinished }.count, 1)
    }

    func testLineAndBoxingPersistenceRevisionAdvancesOnlyForAcceptedMutationsAndUndo() {
        let line = LineScoreViewModel(
            controller: BaseScoreboardController.simpleScore(),
            rules: .freeCounter
        )
        XCTAssertEqual(line.persistenceRevision, 0)
        line.adjustScore(isLeft: true, delta: 0)
        XCTAssertEqual(line.persistenceRevision, 0)
        line.adjustScore(isLeft: true, delta: 1)
        XCTAssertEqual(line.persistenceRevision, 1)
        XCTAssertTrue(line.undo())
        XCTAssertEqual(line.persistenceRevision, 2)

        let boxing = BoxingViewModel(controller: BaseScoreboardController.boxing())
        XCTAssertEqual(boxing.persistenceRevision, 0)
        boxing.addRoundScore(leftPoints: 10, rightPoints: 9)
        XCTAssertEqual(boxing.persistenceRevision, 1)
        XCTAssertTrue(boxing.undo())
        XCTAssertEqual(boxing.persistenceRevision, 2)
    }

    func testArcheryAndBoxingNameEditsRoundTripThroughAuthoritativeResumeState() throws {
        let archeryController = BaseScoreboardController(config: .init(gameType: .archery))
        let archery = ArcheryViewModel(controller: archeryController)
        let originalArcheryName = archery.match.leftName
        archery.startEditName(isLeft: true)
        archery.updateInput(isLeft: true, value: "  新射手  ")
        archery.confirmEditName(isLeft: true)

        XCTAssertEqual(archery.match.leftName, "新射手")
        XCTAssertEqual(archery.leftTeam.name, "新射手")
        XCTAssertEqual(archery.persistenceRevision, 1)
        XCTAssertEqual(archery.resumeHistory.count, 1)
        XCTAssertEqual(archery.recordUndoCheckpoints.count, 1)
        XCTAssertEqual(archery.detailedActions.last?.operationCode, "archery_edit_names")
        XCTAssertEqual(
            archeryController.getGameActions().map(actionBody),
            ["snapshot|archery_edit_names|0,0|0,0"]
        )

        let archerySnapshot = ArcheryResumeState(
            state: archery.match,
            undoHistory: archery.resumeHistory,
            intentTimeline: archeryController.getGameActions(),
            detailedActions: archery.detailedActions,
            recordUndoCheckpoints: archery.recordUndoCheckpoints
        )
        let decodedArchery = try JSONDecoder().decode(
            ArcheryResumeState.self,
            from: JSONEncoder().encode(archerySnapshot)
        )
        let restoredArcheryController = BaseScoreboardController(config: .init(gameType: .archery))
        restoredArcheryController.gameActions = decodedArchery.intentTimeline
        let restoredArchery = ArcheryViewModel(controller: restoredArcheryController)
        restoredArchery.restoreSession(decodedArchery)
        XCTAssertEqual(restoredArchery.match.leftName, "新射手")
        XCTAssertTrue(restoredArchery.undo())
        XCTAssertEqual(restoredArchery.match.leftName, originalArcheryName)

        let boxingController = BaseScoreboardController.boxing()
        let boxing = BoxingViewModel(controller: boxingController)
        let originalBoxingName = boxing.matchState.rightName
        boxing.startEditName(isLeft: false)
        boxing.updateInput(isLeft: false, value: "  蓝拳手  ")
        boxing.confirmEditName(isLeft: false)

        XCTAssertEqual(boxing.matchState.rightName, "蓝拳手")
        XCTAssertEqual(boxing.rightTeam.name, "蓝拳手")
        XCTAssertEqual(boxing.persistenceRevision, 1)
        XCTAssertEqual(
            boxingController.getGameActions().map(actionBody),
            ["snapshot|edit_names|0,0|0,0"]
        )

        let boxingSnapshot = BoxingResumeState(
            state: boxing.matchState,
            undoHistory: boxing.resumeHistory,
            intentTimeline: boxingController.getGameActions()
        )
        let decodedBoxing = try JSONDecoder().decode(
            BoxingResumeState.self,
            from: JSONEncoder().encode(boxingSnapshot)
        )
        let restoredBoxingController = BaseScoreboardController.boxing()
        restoredBoxingController.gameActions = decodedBoxing.intentTimeline
        let restoredBoxing = BoxingViewModel(controller: restoredBoxingController)
        restoredBoxing.restoreSession(decodedBoxing)
        XCTAssertEqual(restoredBoxing.matchState.rightName, "蓝拳手")
        XCTAssertTrue(restoredBoxing.undo())
        XCTAssertEqual(restoredBoxing.matchState.rightName, originalBoxingName)
    }

    func testTrendRejectsNegativeAllZeroAndMultiplayerRecords() {
        var negative = makeRecord(gameType: .simpleScore)
        negative.detailedActions = [
            .init(type: .scoreChanged, scores: [-1, 0], scoreChange: -1)
        ]
        XCTAssertFalse(ScoreboardRecordPresentation(record: negative).canShowTrend)

        var allZero = makeRecord(gameType: .billiards)
        allZero.detailedActions = [
            .init(type: .scoreChanged, scores: [0, 0], scoreChange: 0)
        ]
        XCTAssertFalse(ScoreboardRecordPresentation(record: allZero).canShowTrend)

        var multiplayer = makeRecord(gameType: .nineBall)
        multiplayer.extraData = [
            "players": AnyCodable([
                ["name": "A", "score": 1],
                ["name": "B", "score": 0],
                ["name": "C", "score": 0]
            ])
        ]
        multiplayer.detailedActions = [
            .init(type: .scoreChanged, scores: [1, 0, 0], scoreChange: 1)
        ]
        XCTAssertFalse(ScoreboardRecordPresentation(record: multiplayer).canShowTrend)

        for gameType in [jifen.GameType.pingpong, .archery, .snooker] {
            var negativeByProject = makeRecord(gameType: gameType)
            negativeByProject.detailedActions = [
                .init(type: .scoreChanged, scores: [1, 0], setNumber: 1, scoreChange: 1),
                .init(type: .stateChanged, scores: [1, -1], setNumber: 1)
            ]
            XCTAssertFalse(
                ScoreboardRecordPresentation(record: negativeByProject).canShowTrend,
                "\(gameType)"
            )
        }
    }

    func testTrendIncludesBoundaryWhenItCarriesTheOnlyFinalScoreChange() {
        var record = makeRecord(gameType: .pingpong)
        record.detailedActions = [
            .init(type: .scoreChanged, scores: [10, 8], setNumber: 1, scoreChange: 1),
            .init(type: .setFinished, scores: [11, 8], setNumber: 1)
        ]

        XCTAssertEqual(
            ScoreboardRecordPresentation(record: record).trendTabs.first?.points.map {
                [$0.left, $0.right]
            },
            [[0, 0], [10, 8], [11, 8]]
        )
    }

    func testTrendTrimsLegacyTrailingPostSetScoreDrop() {
        var record = makeRecord(gameType: .pingpong)
        record.detailedActions = [
            .init(type: .scoreChanged, epochMilliseconds: 1_000, scores: [9, 8], setNumber: 1, scoreChange: 1),
            .init(type: .scoreChanged, epochMilliseconds: 2_000, scores: [10, 8], setNumber: 1, scoreChange: 1),
            .init(type: .scoreChanged, epochMilliseconds: 3_000, scores: [0, 0], setNumber: 2, scoreChange: 1),
            .init(type: .setFinished, epochMilliseconds: 3_000, scores: [10, 8], setNumber: 1)
        ]

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(
            presentation.trendTabs.first?.points.map { [$0.left, $0.right] },
            [[0, 0], [9, 8], [10, 8]]
        )
    }

    func testRecapGroupsRallySetsAndRepairsTerminalPointAdvancedToNextSet() {
        var record = makeRecord(gameType: .pingpong)
        let actions: [DetailedScoreAction] = [
            .init(type: .matchStarted, epochMilliseconds: 1_000, scores: [0, 0]),
            .init(type: .scoreChanged, epochMilliseconds: 2_000, team: .team1, scores: [20, 19], setNumber: 1, scoreChange: 1, operationCode: "set_one_point"),
            // Some legacy Rally records stamped the terminal point with the
            // already-advanced currentSet. The adjacent boundary is authoritative.
            .init(type: .scoreChanged, epochMilliseconds: 3_000, team: .team1, scores: [21, 19], setNumber: 2, scoreChange: 1, operationCode: "set_one_terminal"),
            .init(type: .setFinished, epochMilliseconds: 3_000, scores: [21, 19], setScores: [1, 0], setNumber: 1, winner: .team1, operationCode: "set_completed"),
            .init(type: .scoreChanged, epochMilliseconds: 4_000, team: .team2, scores: [0, 1], setNumber: 2, scoreChange: 1, operationCode: "set_two_point"),
            .init(type: .setFinished, epochMilliseconds: 5_000, scores: [11, 8], setScores: [1, 1], setNumber: 2, winner: .team2, operationCode: "set_completed"),
            .init(type: .matchFinished, epochMilliseconds: 6_000, scores: [11, 8], setScores: [1, 1])
        ]
        record.detailedActions = actions
        record.setResults = ScoreboardRecordActionAdapter.setResults(from: actions)

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.recap.map(\.number), [1, 2])
        XCTAssertEqual(presentation.timelineSections, presentation.recap)
        XCTAssertEqual(presentation.recapGroupingQuality, .explicit)
        XCTAssertEqual(
            presentation.recap[0].actions.compactMap(\.operationCode),
            ["set_one_point", "set_one_terminal", "set_completed"]
        )
        XCTAssertTrue(presentation.recap[1].actions.contains { $0.type == .matchFinished })
        XCTAssertEqual(
            presentation.trendTabs.map(\.id),
            ["sets-0-1-trend-0", "sets-0-2-trend-0"]
        )
        XCTAssertEqual(
            presentation.trendTabs[0].points.map { [$0.left, $0.right] },
            [[0, 0], [20, 19], [21, 19]]
        )
        XCTAssertEqual(
            presentation.trendTabs[1].points.map { [$0.left, $0.right] },
            [[0, 0], [0, 1], [11, 8]]
        )
    }

    func testRecapRepairsOnlyTheTerminalScoreAdjacentToEachSameTimestampBoundary() {
        var record = makeRecord(gameType: .pingpong)
        let actions: [DetailedScoreAction] = [
            .init(type: .scoreChanged, epochMilliseconds: 3_000, scores: [11, 8], setNumber: 2, scoreChange: 1, operationCode: "set_one_terminal"),
            .init(type: .setFinished, epochMilliseconds: 3_000, scores: [11, 8], setNumber: 1, operationCode: "set_one_finished"),
            .init(type: .scoreChanged, epochMilliseconds: 3_000, scores: [11, 9], setNumber: 3, scoreChange: 1, operationCode: "set_two_terminal"),
            .init(type: .setFinished, epochMilliseconds: 3_000, scores: [11, 9], setNumber: 2, operationCode: "set_two_finished")
        ]
        record.detailedActions = actions

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.recap.map(\.number), [1, 2])
        XCTAssertEqual(
            presentation.recap[0].actions.compactMap(\.operationCode),
            ["set_one_terminal", "set_one_finished"]
        )
        XCTAssertEqual(
            presentation.recap[1].actions.compactMap(\.operationCode),
            ["set_two_terminal", "set_two_finished"]
        )
    }

    func testMatchFinishedAlwaysStaysInTheLastSegmentEvenWithAdvancedLegacyNumber() {
        var record = makeRecord(gameType: .pingpong)
        record.detailedActions = [
            .init(type: .scoreChanged, scores: [11, 8], setNumber: 1, scoreChange: 1),
            .init(type: .setFinished, scores: [11, 8], setNumber: 1),
            .init(type: .scoreChanged, scores: [11, 7], setNumber: 2, scoreChange: 1),
            .init(type: .setFinished, scores: [11, 7], setNumber: 2),
            .init(type: .matchFinished, scores: [11, 7], setNumber: 3)
        ]

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.recap.map(\.number), [1, 2])
        XCTAssertTrue(presentation.recap[1].actions.contains { $0.type == .matchFinished })
    }

    func testSetResultsSelectsTheNumberAxisForEachFinishedActionType() {
        let actions: [DetailedScoreAction] = [
            .init(type: .setFinished, setNumber: nil, gameNumber: 3, roundNumber: 30, periodNumber: 300),
            .init(type: .roundFinished, setNumber: 4, gameNumber: 40, roundNumber: 5, periodNumber: 500),
            .init(type: .periodFinished, setNumber: 6, gameNumber: 60, roundNumber: 600, periodNumber: 7)
        ]

        XCTAssertEqual(ScoreboardRecordActionAdapter.setResults(from: actions).map(\.number), [3, 5, 7])
    }

    func testTennisRecapInfersUnnumberedPointsFromSetBoundaries() {
        var record = makeRecord(gameType: .tennis)
        let actions: [DetailedScoreAction] = [
            .init(type: .matchStarted, epochMilliseconds: 1_000, scores: [0, 0]),
            .init(type: .scoreChanged, epochMilliseconds: 2_000, scores: [1, 0], operationCode: "set_one_point"),
            .init(type: .stateChanged, epochMilliseconds: 3_000, scores: [6, 4], operationCode: "game_completed"),
            .init(type: .setFinished, epochMilliseconds: 3_000, scores: [6, 4], setScores: [1, 0], setNumber: 1, winner: .team1),
            .init(type: .scoreChanged, epochMilliseconds: 4_000, scores: [0, 1], operationCode: "set_two_point"),
            .init(type: .setFinished, epochMilliseconds: 5_000, scores: [4, 6], setScores: [1, 1], setNumber: 2, winner: .team2),
            .init(type: .matchFinished, epochMilliseconds: 6_000, scores: [4, 6], setScores: [1, 1])
        ]
        record.detailedActions = actions
        record.setResults = ScoreboardRecordActionAdapter.setResults(from: actions)

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.recap.map(\.number), [1, 2])
        XCTAssertTrue(presentation.recap[0].actions.contains { $0.operationCode == "set_one_point" })
        XCTAssertTrue(presentation.recap[1].actions.contains { $0.operationCode == "set_two_point" })
        XCTAssertTrue(presentation.recap[1].actions.contains { $0.type == .matchFinished })
    }

    func testBasketballRecapUsesPeriodsAndSharesTimelineGroups() {
        var record = makeRecord(gameType: .basketball)
        let actions: [DetailedScoreAction] = [
            .init(type: .scoreChanged, epochMilliseconds: 1_000, scores: [2, 0], periodNumber: 1, scoreChange: 2),
            .init(type: .periodFinished, epochMilliseconds: 2_000, scores: [20, 18], periodNumber: 1),
            .init(type: .scoreChanged, epochMilliseconds: 3_000, scores: [22, 18], periodNumber: 2, scoreChange: 2),
            .init(type: .periodFinished, epochMilliseconds: 4_000, scores: [40, 35], periodNumber: 2),
            .init(type: .matchFinished, epochMilliseconds: 5_000, scores: [40, 35])
        ]
        record.detailedActions = actions
        record.setResults = ScoreboardRecordActionAdapter.setResults(from: actions)

        let presentation = ScoreboardRecordPresentation(record: record)

        XCTAssertEqual(presentation.recap.map(\.number), [1, 2])
        XCTAssertEqual(presentation.timelineSections, presentation.recap)
        XCTAssertEqual(presentation.recap.map { $0.result?.number }, [1, 2])
    }

    func testStableProjectOperationsInferEightBallFramesAndShengjiRounds() {
        var eightBall = makeRecord(gameType: .eightBall)
        eightBall.detailedActions = [
            .init(type: .scoreChanged, scores: [0, 0], operationCode: "eight_ball_pot_3"),
            .init(type: .scoreChanged, scores: [1, 0], operationCode: "eight_ball_rack"),
            .init(type: .scoreChanged, scores: [1, 0], operationCode: "eight_ball_pot_6"),
            .init(type: .scoreChanged, scores: [1, 1], operationCode: "eight_ball_rack")
        ]
        let eightBallPresentation = ScoreboardRecordPresentation(record: eightBall)
        XCTAssertEqual(eightBallPresentation.recap.map(\.number), [1, 2])
        XCTAssertEqual(eightBallPresentation.recapGroupingQuality, .inferred)

        var shengji = makeRecord(gameType: .shengji)
        shengji.detailedActions = [
            .init(type: .scoreChanged, scores: [3, 2], operationCode: "resolveRound(winner:left,delta:1)"),
            .init(type: .scoreChanged, scores: [3, 4], operationCode: "resolveRound(winner:right,delta:2)")
        ]
        let shengjiPresentation = ScoreboardRecordPresentation(record: shengji)
        XCTAssertEqual(shengjiPresentation.recap.map(\.number), [1, 2])
        XCTAssertEqual(shengjiPresentation.recapGroupingQuality, .inferred)
    }

    func testEventsRankingEmptyAndUnreliableLegacyRecordsDoNotInventFirstSegment() {
        for gameType in [jifen.GameType.billiards, .football, .threeBasketball, .nineBall, .simpleScore] {
            var record = makeRecord(gameType: gameType)
            record.detailedActions = [.init(type: .scoreChanged, scores: [1, 0], scoreChange: 1)]
            let presentation = ScoreboardRecordPresentation(record: record)
            XCTAssertEqual(presentation.recap.count, 1, gameType.rawValue)
            XCTAssertNil(presentation.recap.first?.number, gameType.rawValue)
            XCTAssertEqual(presentation.recapGroupingQuality, .unsegmented, gameType.rawValue)
        }
        XCTAssertEqual(ScoreboardRecordProjectPolicy.policy(for: .billiards).recapKind, .events)

        var ranking = makeRecord(gameType: .multiScoreboard)
        ranking.detailedActions = [.init(type: .scoreChanged, scores: [1, 2, 3])]
        let rankingPresentation = ScoreboardRecordPresentation(record: ranking)
        XCTAssertNil(rankingPresentation.recap.first?.number)
        XCTAssertEqual(rankingPresentation.recapGroupingQuality, .unsegmented)

        let emptyPresentation = ScoreboardRecordPresentation(record: makeRecord())
        XCTAssertTrue(emptyPresentation.recap.isEmpty)
        XCTAssertTrue(emptyPresentation.timelineSections.isEmpty)

        let legacyPresentation = ScoreboardRecordPresentation(
            record: makeRecord(actions: ["left +1"])
        )
        XCTAssertEqual(legacyPresentation.recap.count, 1)
        XCTAssertNil(legacyPresentation.recap.first?.number)
        XCTAssertEqual(legacyPresentation.recapGroupingQuality, .overallFallback)
    }





    func testTiebreakOnlyTennisConfigurationAndLegacyOverviewOmitGames() {
        for coreType in [ScoreCore.GameType.tennis, .tennisDoubles] {
            let state = TennisMatchState(
                leftName: "甲",
                rightName: "乙",
                rules: TennisRuleSet(
                    maxSets: 1,
                    tieBreakPoints: 10,
                    setScoringMode: .tiebreakOnly
                ),
                doublesPlayerNames: coreType == .tennisDoubles
                    ? ["甲A", "乙A", "甲B", "乙B"]
                    : nil
            )
            let configuration = ScoreboardRecordConfiguration.tennis(
                gameType: coreType,
                state: state,
                voiceAnnouncement: false
            )
            let record = ScoreboardRecord(
                id: coreType.rawValue,
                gameType: .tennis,
                startTime: Date(timeIntervalSince1970: 1),
                team1Name: "甲",
                team2Name: "乙",
                team1FinalScore: 10,
                team2FinalScore: 8,
                team1SetScore: 0,
                team2SetScore: 0,
                totalScoreChanges: 18,
                projectConfiguration: configuration
            )

            XCTAssertNil(configuration["gamesPerSet"], coreType.rawValue)
            XCTAssertTrue(record.isTennisTiebreakOnly, coreType.rawValue)
            XCTAssertFalse(record.shouldDisplaySecondaryScore, coreType.rawValue)
        }
    }

    func testLegacyTiebreakOnlySnapshotRestoresFormatWithoutGamesMetadata() throws {
        let state = TennisMatchState(
            leftName: "甲",
            rightName: "乙",
            rules: TennisRuleSet(
                maxSets: 1,
                tieBreakPoints: 10,
                setScoringMode: .tiebreakOnly
            )
        )
        let session = ScoreSession<TennisMatchState, TennisMatchEvent>(
            gameType: .tennisDoubles,
            ruleFamily: .s1,
            reducerType: ScoreboardKernelRegistry.descriptor(for: .tennisDoubles).reducerType,
            state: state
        )
        var record = ScoreboardRecord(
            id: "legacy-tiebreak-snapshot",
            gameType: .tennis,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 10,
            team2FinalScore: 8,
            team1SetScore: 0,
            team2SetScore: 0,
            totalScoreChanges: 18
        )
        record.stateSnapshot = try JSONEncoder().encode(session)

        XCTAssertTrue(record.isTennisTiebreakOnly)
        XCTAssertEqual(record.tennisTieBreakPoints, 10)
        XCTAssertFalse(record.shouldDisplaySecondaryScore)
        XCTAssertEqual(record.resolvedScoreCoreGameType, .tennisDoubles)
        let setup = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(setup.setScoringMode, "tiebreak_only")
        XCTAssertEqual(setup.tieBreakPoints, 10)
        XCTAssertNil(setup.gamesPerSet)
    }





    func testTiebreakOnlyTennisPresentationOmitsRedundantMatchFinishedAction() {
        for coreType in [ScoreCore.GameType.tennis, .tennisDoubles] {
            let scoreAction = DetailedScoreAction(
                type: .scoreChanged,
                scores: [7, 2],
                scoreChange: 1,
                operationCode: "point"
            )
            let finishedAction = DetailedScoreAction(
                type: .matchFinished,
                scores: [7, 2],
                winner: .team1,
                operationCode: "finish"
            )
            let record = ScoreboardRecord(
                id: "presentation-\(coreType.rawValue)",
                gameType: .tennis,
                startTime: Date(timeIntervalSince1970: 1),
                team1Name: "甲",
                team2Name: "乙",
                team1FinalScore: 7,
                team2FinalScore: 2,
                detailedActions: [scoreAction, finishedAction],
                totalScoreChanges: 7,
                projectConfiguration: [
                    "scoreCoreGameType": AnyCodable(coreType.rawValue),
                    "setScoringMode": AnyCodable("tiebreak_only"),
                    "tieBreakPoints": AnyCodable(7)
                ]
            )

            let presentation = ScoreboardRecordPresentation(record: record)

            XCTAssertEqual(presentation.actions.map(\.type), [.scoreChanged], coreType.rawValue)
            XCTAssertEqual(presentation.recap.first?.actions.map(\.type), [.scoreChanged], coreType.rawValue)
        }
    }

    func testPingPongServiceIntervalsSurviveLocalAndLinkedRecordSetup() throws {
        for coreType in [ScoreCore.GameType.pingpong, .pingpongDoubles] {
            for (points, enabled) in [(21, true), (21, false), (11, true)] {
                var draft = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
                draft.pointsPerSet = points
                draft.autoChangeSides = false
                draft.pingPongServeEveryFive = enabled
                let store = RallySessionStore(
                    leftName: "Red", rightName: "Blue", gameType: coreType, rules: draft.pingPongRules
                )
                let local = ScoreboardRecordConfiguration.rally(
                    gameType: coreType, state: store.state, voiceAnnouncement: false
                )
                let linked = MatchRecordProjector.project(
                    snapshot: .rally(store.state), gameType: coreType, winnerSide: nil,
                    participantNames: ["Red", "Blue"]
                ).projectConfiguration.mapValues { AnyCodable($0) }
                for configuration in [local, linked] {
                    let record = makeConfigurationRecord(gameType: .pingpong, configuration: configuration)
                    let restored = ScoreboardRecordConfiguration.setup(from: record)
                    XCTAssertEqual(restored.pingPongRules.usesFivePointService, points == 21 && enabled)
                    if points == 21 && enabled { XCTAssertEqual(restored.autoChangeSides, false) }
                }
            }
        }
    }

    func testAllTenSinglesAndDoublesModesRoundTripStableIdentityAndSetup() throws {
        let rallyModes: [(ScoreCore.GameType, RallyRuleSet)] = [
            (.pingpong, .pingPong(maxSets: 5, matchCompletionMode: .playAll)),
            (.pingpongDoubles, .pingPong(maxSets: 5, matchCompletionMode: .playAll)),
            (.badminton, .badminton(maxSets: 5, matchCompletionMode: .playAll)),
            (.badmintonDoubles, .badminton(maxSets: 5, matchCompletionMode: .playAll)),
            (.pickleball, .pickleball(maxSets: 5, matchCompletionMode: .playAll)),
            (.pickleballDoubles, .pickleball(maxSets: 5, matchCompletionMode: .playAll)),
            (.foosball, .foosball(maxSets: 5)),
            (.foosballDoubles, .foosball(maxSets: 5))
        ]
        let doublesParticipants: [SessionParticipant] = [
            .init(id: "left-top", name: "红A", role: "player"),
            .init(id: "left-bottom", name: "红B", role: "player"),
            .init(id: "right-top", name: "蓝A", role: "player"),
            .init(id: "right-bottom", name: "蓝B", role: "player")
        ]

        for (coreType, rules) in rallyModes {
            let appType = try XCTUnwrap(jifen.GameType(scoreCoreGameType: coreType))
            let store = RallySessionStore(
                leftName: "红队",
                rightName: "蓝队",
                gameType: coreType,
                rules: rules,
                participants: coreType.isDoublesScoreboard ? doublesParticipants : nil,
                openingServer: .right,
                voiceAnnouncementEnabled: true,
                showMatchTimeEnabled: true
            )
            let configuration = ScoreboardRecordConfiguration.rally(
                gameType: coreType,
                state: store.state,
                voiceAnnouncement: true,
                showMatchTime: true
            )
            let record = makeConfigurationRecord(gameType: appType, configuration: configuration)
            let setup = ScoreboardRecordConfiguration.setup(from: record)

            XCTAssertEqual(record.resolvedScoreCoreGameType, coreType, coreType.rawValue)
            XCTAssertEqual(setup.isSingles, !coreType.isDoublesScoreboard, coreType.rawValue)
            XCTAssertEqual(setup.maxSets, rules.maxSets, coreType.rawValue)
            XCTAssertEqual(setup.pointsPerSet, rules.pointsToWinSet, coreType.rawValue)
            XCTAssertEqual(setup.servingSide, MatchSide.right.rawValue, coreType.rawValue)
            XCTAssertEqual(setup.voiceAnnouncement, true, coreType.rawValue)
            XCTAssertEqual(setup.showMatchTime, true, coreType.rawValue)
            if coreType.isDoublesScoreboard {
                XCTAssertEqual(
                    [setup.team1Player1Name, setup.team2Player1Name, setup.team1Player2Name, setup.team2Player2Name],
                    ["红A", "蓝A", "红B", "蓝B"],
                    coreType.rawValue
                )
            }
        }

        for coreType in [ScoreCore.GameType.tennis, .tennisDoubles] {
            let doublesNames = coreType == .tennisDoubles ? ["红A", "蓝A", "红B", "蓝B"] : nil
            let rules = TennisRuleSet(
                maxSets: 5,
                tieBreakPoints: 10,
                gamesPerSet: 4,
                matchCompletionMode: .playAll,
                usesNoAdScoring: true,
                autoChangeSides: false
            )
            let state = TennisMatchState(
                leftName: "红队",
                rightName: "蓝队",
                rules: rules,
                openingServer: .right,
                doublesPlayerNames: doublesNames
            )
            let appType = try XCTUnwrap(jifen.GameType(scoreCoreGameType: coreType))
            let record = makeConfigurationRecord(
                gameType: appType,
                configuration: ScoreboardRecordConfiguration.tennis(
                    gameType: coreType,
                    state: state,
                    voiceAnnouncement: true
                )
            )
            let setup = ScoreboardRecordConfiguration.setup(from: record)

            XCTAssertEqual(record.resolvedScoreCoreGameType, coreType)
            XCTAssertEqual(setup.isSingles, coreType == .tennis)
            XCTAssertEqual(setup.maxSets, 5)
            XCTAssertEqual(setup.tieBreakPoints, 10)
            XCTAssertEqual(setup.gamesPerSet, 4)
            XCTAssertEqual(setup.matchCompletionMode, .playAll)
            XCTAssertEqual(setup.tennisDeuceMode, "no_ad")
            XCTAssertEqual(setup.autoChangeSides, false)
            XCTAssertEqual(setup.servingSide, MatchSide.right.rawValue)
            if coreType == .tennisDoubles {
                XCTAssertEqual(
                    [setup.team1Player1Name, setup.team2Player1Name, setup.team1Player2Name, setup.team2Player2Name],
                    ["红A", "蓝A", "红B", "蓝B"]
                )
            }
        }
    }

    func testTableTennisAdministrativeRecordTitlesMatchAndroid31() {
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.tableTennisAdministrativeTitle(
                operationCode: "yellow_card",
                teamName: "甲"
            ),
            String.localizedStringWithFormat(NSLocalizedString("record_tt_yellow", comment: ""), "甲")
        )
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.tableTennisAdministrativeTitle(
                operationCode: "tt_red",
                teamName: "乙"
            ),
            String.localizedStringWithFormat(NSLocalizedString("record_tt_red", comment: ""), "乙")
        )
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.tableTennisAdministrativeTitle(
                operationCode: "timeout",
                teamName: "甲"
            ),
            String.localizedStringWithFormat(NSLocalizedString("record_tt_timeout", comment: ""), "甲")
        )
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.tableTennisAdministrativeTitle(
                operationCode: "medical_timeout",
                teamName: "乙"
            ),
            String.localizedStringWithFormat(NSLocalizedString("record_tt_medical", comment: ""), "乙")
        )
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.tableTennisAdministrativeTitle(
                operationCode: "forfeit",
                teamName: "甲"
            ),
            String.localizedStringWithFormat(NSLocalizedString("record_tt_forfeit", comment: ""), "甲")
        )
        XCTAssertNil(
            ScoreboardRecordActionTitlePolicy.tableTennisAdministrativeTitle(
                operationCode: "point",
                teamName: "甲"
            )
        )
    }

    func testShotTrainingRecordTitlesUseCrossEndTokens() {
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: "training_start"),
            NSLocalizedString("game_started", comment: "")
        )
        for points in 1...3 {
            XCTAssertEqual(
                ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: "training_\(points)pt_made"),
                String.localizedStringWithFormat(
                    NSLocalizedString("record_training_shot", comment: ""),
                    points,
                    NSLocalizedString("shot_training_made", comment: "")
                )
            )
            XCTAssertEqual(
                ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: "training_\(points)pt_miss"),
                String.localizedStringWithFormat(
                    NSLocalizedString("record_training_shot", comment: ""),
                    points,
                    NSLocalizedString("shot_training_miss", comment: "")
                )
            )
        }
        XCTAssertEqual(
            ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: "training_rate_60"),
            String.localizedStringWithFormat(NSLocalizedString("record_training_end_rate", comment: ""), 60)
        )
        XCTAssertNil(ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: "point"))
        XCTAssertNil(ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: "training_start_x"))
        XCTAssertNil(ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: "training_4pt_made"))
        XCTAssertNil(ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: "training_rate_high"))
        XCTAssertNil(ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: nil))
    }

    func testOldRecordModeInferenceSupportsRawSessionAndResumeBundleButLeavesUnknownUnclassified() throws {
        let state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .badminton())
        let session = ScoreSession<RallyMatchState, RallyMatchEvent>(
            gameType: .badmintonDoubles,
            ruleFamily: .s1,
            reducerType: ScoreboardKernelRegistry.descriptor(for: .badmintonDoubles).reducerType,
            state: state
        )
        var rawRecord = makeConfigurationRecord(gameType: .badminton, configuration: nil)
        rawRecord.stateSnapshot = try JSONEncoder().encode(session)
        XCTAssertEqual(rawRecord.resolvedScoreCoreGameType, .badmintonDoubles)

        let bundle = ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>(
            replaySeed: session,
            currentSession: session,
            undoFrames: [],
            timeline: []
        )
        var bundleRecord = makeConfigurationRecord(gameType: .badminton, configuration: nil)
        bundleRecord.stateSnapshot = try JSONEncoder().encode(bundle)
        XCTAssertEqual(bundleRecord.resolvedScoreCoreGameType, .badmintonDoubles)

        let unknown = makeConfigurationRecord(gameType: .badminton, configuration: nil)
        XCTAssertNil(unknown.resolvedScoreCoreGameType)
        XCTAssertEqual(unknown.competitionDisplayName, jifen.GameType.badminton.displayName)
    }

    func testGuandanUnoAndCustomAdjustmentConfigurationRestoresFromRecord() {
        let record = ScoreboardRecord(
            id: "configuration-special",
            gameType: .guandan,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 2,
            team2FinalScore: 1,
            totalScoreChanges: 1,
            extraData: [
                "guandanTripleAEnabled": AnyCodable(true),
                "guandanPassACondition": AnyCodable("double_up"),
                "guandanTripleAFallbackRank": AnyCodable("K"),
                "guandanTripleAFailAction": AnyCodable("lose"),
                "multiScoreCustomAdjustEnabled": AnyCodable(true),
                "unoTargetScore": AnyCodable(700)
            ],
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.guandan.rawValue)
            ]
        )
        let setup = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(setup.guandanTripleA, true)
        XCTAssertEqual(setup.guandanPassACondition, "double_up")
        XCTAssertEqual(setup.guandanTripleAFallbackRank, "K")
        XCTAssertEqual(setup.guandanTripleAFailAction, "lose")
        XCTAssertEqual(setup.multiScoreCustomAdjustEnabled, true)
        XCTAssertEqual(setup.targetScore, 700)
    }

    /// 向后兼容：旧版 iOS 记录用 `guandanTripleA` 键，升级后读取端必须仍能识别。
    func testGuandanLegacyTripleAKeyStillRestores() {
        let record = ScoreboardRecord(
            id: "legacy-guandan",
            gameType: .guandan,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 2,
            team2FinalScore: 1,
            totalScoreChanges: 1,
            extraData: [
                "guandanTripleA": AnyCodable(true),
                "guandanPassACondition": AnyCodable("double_up"),
                "guandanTripleAFallbackRank": AnyCodable("K")
            ],
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.guandan.rawValue)
            ]
        )
        let setup = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(setup.guandanTripleA, true)
        XCTAssertEqual(setup.guandanPassACondition, "double_up")
        XCTAssertEqual(setup.guandanTripleAFallbackRank, "K")
    }

    /// 向后兼容：旧版 iOS 记录用 `voiceAnnouncement` 键（影响所有抢分运动 + 网球），
    /// 升级后读取端必须仍能识别（`voiceAnnouncementEnabled` 优先，缺失时回退旧键）。
    func testLegacyVoiceAnnouncementKeyStillRestores() {
        let record = ScoreboardRecord(
            id: "legacy-voice",
            gameType: .tennis,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "红队",
            team2Name: "蓝队",
            team1FinalScore: 0,
            team2FinalScore: 0,
            totalScoreChanges: 0,
            extraData: [
                "voiceAnnouncement": AnyCodable(true)
            ],
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.tennis.rawValue)
            ]
        )
        let setup = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(setup.voiceAnnouncement, true)
    }

    /// 跨端回退：安卓 guandan 记录无 stateSnapshot blob，仅 extraData 摊平 guandanFinalWinner，
    /// resolvedWinnerIdentity 必须据此恢复胜者（否则回 nil，即 BUG-1 的跨端后果）。
    func testGuandanWinnerResolvesFromFlattenedExtraDataWhenNoStateSnapshot() {
        let record = ScoreboardRecord(
            id: "android-guandan",
            gameType: .guandan,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 2,
            team2FinalScore: 1,
            totalScoreChanges: 1,
            extraData: [
                "guandanFinalWinner": AnyCodable("red")
            ],
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.guandan.rawValue)
            ]
        )
        XCTAssertEqual(record.resolvedWinnerIdentity, .team(.team0))

        // 蓝方胜者映射为 team1
        var blueRecord = record
        blueRecord.extraData = [
            "guandanFinalWinner": AnyCodable("blue")
        ]
        XCTAssertEqual(blueRecord.resolvedWinnerIdentity, .team(.team1))
    }

    func testWinnerResolutionUsesPositionsForDuplicateNamesAndSupportsMultipleWinners() {
        XCTAssertEqual(
            GameOverWinnerResolver.indices(
                explicit: nil,
                multiScores: [],
                leftScore: "11",
                rightScore: "7",
                participantNames: ["同名", "同名"],
                winnerName: "同名"
            ),
            [0]
        )
        XCTAssertEqual(
            GameOverWinnerResolver.indices(
                explicit: nil,
                multiScores: [12, 12, 5],
                leftScore: nil,
                rightScore: nil,
                participantNames: [],
                winnerName: ""
            ),
            [0, 1]
        )
        XCTAssertEqual(
            GameOverWinnerResolver.indices(
                explicit: nil,
                multiScores: [8, 8, 8],
                leftScore: nil,
                rightScore: nil,
                participantNames: [],
                winnerName: ""
            ),
            []
        )
    }

    func testCompletedMatchChineseResourcesUsePlayAnotherMatchWording() throws {
        _ = try LocalizationTestSupport.requireRepositoryRoot()
        let expected: [String: String] = [
            "en": "Play Again",
            "zh-Hans": "再来一场",
            "zh-Hant": "再來一場"
        ]
        for (locale, expectedValue) in expected {
            let path = try XCTUnwrap(LocalizationTestSupport.localizablePaths[locale])
            let values = try LocalizationTestSupport.valuesByKey(relativePath: path)
            XCTAssertEqual(values["play_again"], expectedValue, "\(locale) play_again wording")
        }
    }

    func testAnyCodableEncodesNestedPlayerPayloadWithNegativeScores() throws {
        let payload = AnyCodable([
            ["name": "甲", "score": -3, "finalScore": -3] as [String: Any],
            ["name": "乙", "score": 12, "finalScore": 12] as [String: Any],
        ])

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(AnyCodable.self, from: data)
        let players = try XCTUnwrap(decoded.value as? [Any])
        let first = try XCTUnwrap(players.first as? [String: Any])

        XCTAssertEqual(first["name"] as? String, "甲")
        XCTAssertEqual(first["score"] as? Int, -3)
    }

    func testLifecyclePersistenceNormalizesDraftAndFinishedMetadata() {
        let draftSource = makeRecord()
        let draft = ScoreboardLifecyclePersistence.normalizedRecord(
            draftSource,
            finished: false
        )
        XCTAssertEqual(draft.status.rawValue, ScoreboardRecordStatus.draft.rawValue)
        XCTAssertNil(draft.endTime)
        XCTAssertNil(draft.winner)

        var unfinishedSource = makeRecord()
        unfinishedSource.endTime = nil
        unfinishedSource.status = .draft
        let fallbackEnd = Date(timeIntervalSince1970: 1_700_000_120)
        let finished = ScoreboardLifecyclePersistence.normalizedRecord(
            unfinishedSource,
            finished: true,
            finishedAt: fallbackEnd
        )
        XCTAssertEqual(finished.status.rawValue, ScoreboardRecordStatus.finished.rawValue)
        XCTAssertEqual(finished.endTime, fallbackEnd)
        XCTAssertEqual(finished.winner, "left")
    }

    func testClearAllStoredDataRemovesIndexedOrphanAndCorruptArtifacts() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScoreboardRecordFileStoreClearTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("not-json".utf8).write(
            to: root.appendingPathComponent("orphan.record.json"),
            options: .atomic
        )
        try Data("not-json".utf8).write(
            to: root.appendingPathComponent("index.json"),
            options: .atomic
        )
        try Data("legacy".utf8).write(
            to: root.appendingPathComponent("scoreboard-records-v3-backup.json"),
            options: .atomic
        )

        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.clearAllStoredData()

        let remaining = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ).map(\.lastPathComponent)
        XCTAssertEqual(remaining, ["migration-v4-complete"])
        XCTAssertTrue(store.loadRecords().isEmpty)
    }

    func testSingleRecordLookupDoesNotDependOnTheAggregateIndex() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("record-lookup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.save(makeRecord(id: "healthy"))
        try Data("broken-index".utf8).write(to: root.appendingPathComponent("index.json"))
        try Data("broken-record".utf8).write(to: root.appendingPathComponent("unrelated.record.json"))

        XCTAssertEqual(store.loadRecord(id: "healthy")?.team1FinalScore, 11)
        XCTAssertNil(store.loadRecord(id: "missing"))
        XCTAssertTrue(store.delete(id: "healthy"))
        XCTAssertNil(store.loadRecord(id: "healthy"))
    }

    func testPersonalSummaryUsesLiveIdentityWithoutReopeningRecordFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("summary-identity-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = ParticipantIdentityStore(fileURL: root.appendingPathComponent("identity.json"))
        let record = makeRecord(id: "mine")
        let summary = ScoreboardRecordSummary(from: record)
        XCTAssertEqual(summary.personalRecordSeatNames, ["side:0": "A", "side:1": "B"])
        XCTAssertFalse(PersonalRecordAdapter.isMine(summary, identity: identity))
        try identity.registerRecord(record.id, selections: ["side:0": .init(name: "A", personRef: identity.person)])
        XCTAssertTrue(PersonalRecordAdapter.isMine(summary, identity: identity))
        let renamed = makeRecord(id: record.id, team1Name: "Someone else")
        XCTAssertFalse(PersonalRecordAdapter.isMine(ScoreboardRecordSummary(from: renamed), identity: identity))
        let alias = try identity.link(name: "B")
        try identity.installClaims([.init(libraryId: identity.ledger.libraryId, recordKey: record.id,
            seatKey: "side:1", aliasId: alias.id, nameSnapshot: "B")])
        XCTAssertFalse(PersonalRecordAdapter.isMine(summary, identity: identity))
    }

    func testTimerFileMigrationKeepsAllHistoryAndUpdatesSameID() throws {
        let suite = "timer-migration-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let records = (0..<600).map { GameRecordSummary(id: "timer-\($0)", gameType: .chess, timestamp: Double($0), duration: 60) }
        defaults.set(try JSONEncoder().encode(records), forKey: "timer_records")
        let manager = TimerRecordManager(defaults: defaults, rootURL: root)
        XCTAssertEqual(manager.getRecords().count, 600)
        XCTAssertNil(defaults.data(forKey: "timer_records"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 600)
        var changed = manager.getRecords()
        changed[0].duration = 120
        manager.saveRecords(changed)
        let restored = TimerRecordManager(defaults: defaults, rootURL: root)
        XCTAssertEqual(restored.getRecords().first?.duration, 120)
        XCTAssertEqual(restored.getRecords().count, 600)
        XCTAssertTrue(restored.clearAllRecords())
        XCTAssertTrue(TimerRecordManager(defaults: defaults, rootURL: root).getRecords().isEmpty)
    }

    func testFailedTimerMigrationPreservesLegacySourceForRetry() throws {
        let suite = "timer-migration-failure-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let record = GameRecordSummary(id: "timer", gameType: .chess, timestamp: 1)
        let source = try JSONEncoder().encode([record])
        defaults.set(source, forKey: "timer_records")
        try Data("not-a-directory".utf8).write(to: root)
        XCTAssertTrue(TimerRecordManager(defaults: defaults, rootURL: root).getRecords().isEmpty)
        XCTAssertEqual(defaults.data(forKey: "timer_records"), source)
        try FileManager.default.removeItem(at: root)
        XCTAssertEqual(TimerRecordManager(defaults: defaults, rootURL: root).getRecords().map(\.id), ["timer"])
    }

    func testCorruptTimerLegacyIsBackedUpWithoutBlockingNewRecords() throws {
        let suite = "timer-corrupt-legacy-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let corrupt = Data("corrupt-legacy-json".utf8)
        defaults.set(corrupt, forKey: "timer_records")
        let manager = TimerRecordManager(defaults: defaults, rootURL: root)
        manager.saveRecords([GameRecordSummary(id: "new", gameType: .chess, timestamp: 1)])
        XCTAssertEqual(manager.getRecords().map(\.id), ["new"])
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("legacy-corrupt.json")), corrupt)
        XCTAssertNil(defaults.data(forKey: "timer_records"))
    }

    // MARK: - Record summary index (list reads one file, record bodies stay closed)

    func testSummaryTimestampAndOrderingMatchThePersistedRecordsAfterRebuild() throws {
        let root = temporaryRecordRoot("summary-timestamp")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        let earlier = makeRecordWithStart(id: "a", startTime: 1_700_000_000.125)
        let later = makeRecordWithStart(id: "z", startTime: 1_700_000_000.875)
        try store.save(earlier)
        try store.save(later)

        let expected = store.loadRecords().map { ScoreboardRecordSummary(from: $0) }
        XCTAssertEqual(expected.first?.timestamp, 1_700_000_000)
        XCTAssertEqual(store.loadSummaries(), expected)

        let indexURL = root.appendingPathComponent("index.json")
        try FileManager.default.removeItem(at: indexURL)
        XCTAssertEqual(store.loadSummaries(), expected)
    }

    func testVersionOneSummaryIndexIsRebuiltWithThePersistedTimestamp() throws {
        struct PreviousSummaryIndex: Encodable {
            let version = 1
            let entries: [ScoreboardRecordSummaryIndexEntry]
        }

        let root = temporaryRecordRoot("summary-version-one")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        let record = makeRecordWithStart(id: "record", startTime: 1_700_000_000.875)
        try store.save(record)
        let expected = try Data(contentsOf: root.appendingPathComponent("index.json"))
        let bodyURL = try recordBodyURL(in: root, id: record.id, decoder: decoder())
        let oldEntry = ScoreboardRecordSummaryIndexEntry(
            fileName: bodyURL.lastPathComponent,
            summary: ScoreboardRecordSummary(from: record)
        )
        let indexURL = root.appendingPathComponent("index.json")
        try encode(PreviousSummaryIndex(entries: [oldEntry])).write(to: indexURL, options: .atomic)

        let reopened = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertEqual(reopened.loadSummaries().first?.timestamp, 1_700_000_000)
        XCTAssertEqual(try Data(contentsOf: indexURL), expected)
    }

    func testLocalAndCloudRecordsUseTheSameDayKeyAcrossYears() throws {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())
        let january = try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: 1, day: 2, hour: 12)))
        let december = try XCTUnwrap(calendar.date(from: DateComponents(year: year - 1, month: 12, day: 31, hour: 12)))
        let recent = makeRecordWithStart(id: "recent", startTime: january.timeIntervalSince1970)
        let previous = makeRecordWithStart(id: "previous", startTime: december.timeIntervalSince1970)
        let local = RecordsTabRecordItem.scoreboard(ScoreboardRecordSummary(from: recent))
        let timer = RecordsTabRecordItem.timer(
            GameRecordSummary(id: "timer", gameType: .chess, timestamp: january.timeIntervalSince1970)
        )
        let cloud = RecordsTabRecordItem.cloud(.init(
            libraryId: "library", recordKey: "cloud", kind: "score", project: "pingpong",
            playedAt: Int64(january.timeIntervalSince1970 * 1_000),
            participantMode: "individual", participants: [], summary: [:],
            origin: .init(nativeSchemaVersion: 1), nativePayload: [:], assetIds: []
        ))

        XCTAssertGreaterThan(local.dateString, RecordsTabRecordItem.scoreboard(ScoreboardRecordSummary(from: previous)).dateString)
        XCTAssertEqual(local.dateString, timer.dateString)
        XCTAssertEqual(local.dateString, cloud.dateString)
        XCTAssertEqual(ScoreboardRecordSummary(from: recent).date, local.dateString)
    }

    func testSummaryIndexServesTheListWithoutReopeningRecordFiles() throws {
        let root = temporaryRecordRoot("summary-index-read")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(id: "older", startTime: 1_700_000_000))
        try store.save(makeRecordWithStart(id: "newer", startTime: 1_700_000_500))

        // Damage every record body: a list read must still answer from the one
        // lightweight index instead of opening and decoding the files.
        for url in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        where url.lastPathComponent.hasSuffix(".record.json") {
            try Data("not-json".utf8).write(to: url, options: .atomic)
        }

        XCTAssertEqual(store.loadSummaries().map(\.id), ["newer", "older"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("index.json").path))
    }

    func testSummaryEqualityDetectsSameIDContentChanges() {
        var record = makeRecord(id: "same")
        let original = ScoreboardRecordSummary(from: record)
        XCTAssertEqual(original, ScoreboardRecordSummary(from: record))

        // A score correction keeps the record id; the row must still differ.
        record.team2FinalScore = 9
        XCTAssertNotEqual(original, ScoreboardRecordSummary(from: record))

        let renamed = makeRecord(id: "same", team1Name: "Someone else")
        XCTAssertNotEqual(original, ScoreboardRecordSummary(from: renamed))

        var seated = makeRecord(id: "same")
        seated.extraData = [
            "players": AnyCodable([AnyCodable(["name": AnyCodable("A"), "score": AnyCodable(11)])])
        ]
        let seatedSummary = ScoreboardRecordSummary(from: seated)
        XCTAssertNotEqual(original, seatedSummary)
        XCTAssertEqual(seatedSummary, ScoreboardRecordSummary(from: seated), "nested AnyCodable values compare by content")

        // 文字备注不参与摘要：只改备注不得让列表行看起来变了。
        var noted = makeRecord(id: "same")
        noted.note = ScoreboardRecordNote.normalize("只改备注")
        XCTAssertEqual(original, ScoreboardRecordSummary(from: noted))
    }

    func testFailedSummaryIndexWriteKeepsTheRecordAndRebuildsOnRestart() throws {
        let root = temporaryRecordRoot("summary-index-failure")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(id: "kept", startTime: 1_700_000_000))

        store.testFailureHook = { $0 == .indexReplacement }
        let corrected = makeRecordWithStart(id: "corrected", startTime: 1_700_000_300, team1FinalScore: 21, team2FinalScore: 19)
        XCTAssertThrowsError(try store.save(corrected)) { error in
            XCTAssertTrue(
                error is ScoreboardRecordIndexWriteFailure,
                "only the derived index may fail once the record body has landed"
            )
        }
        store.testFailureHook = nil

        // The authoritative body is durable, and because the index was
        // invalidated before it, the next read rebuilds instead of serving the
        // old rows - immediately and after a restart.
        XCTAssertEqual(store.loadRecord(id: "corrected")?.team1FinalScore, 21)
        let summaries = store.loadSummaries()
        XCTAssertEqual(summaries.map(\.id), ["corrected", "kept"])
        XCTAssertEqual(summaries.first?.team1FinalScore, 21)

        let restarted = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertEqual(restarted.loadSummaries().first?.team1FinalScore, 21)
    }

    func testInterruptedSummaryIndexWriteRecoversFromRecordFilesOnRestart() throws {
        let root = temporaryRecordRoot("summary-index-interrupted")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(id: "first", startTime: 1_700_000_000))

        // A directory where the index belongs: the body still lands while the
        // index can be neither invalidated nor replaced - the interrupted state.
        let indexURL = root.appendingPathComponent("index.json")
        try FileManager.default.removeItem(at: indexURL)
        try FileManager.default.createDirectory(at: indexURL, withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.save(makeRecordWithStart(id: "second", startTime: 1_700_000_900))) { error in
            XCTAssertTrue(
                error is ScoreboardRecordIndexWriteFailure,
                "a path that provably cannot hold an index must not reject the body write"
            )
        }
        XCTAssertNotNil(store.loadRecord(id: "second"))

        try FileManager.default.removeItem(at: indexURL)
        let restarted = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertEqual(restarted.loadSummaries().map(\.id), ["second", "first"])
    }

    func testIndexInvalidationFailureKeepsThePreviousRecordAndSummary() throws {
        let root = temporaryRecordRoot("summary-index-stale")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(
            id: "kept",
            startTime: 1_700_000_000,
            team1FinalScore: 11,
            team2FinalScore: 7
        ))

        // The index is a regular file that cannot be replaced and its state
        // cannot be confirmed, so the change is refused before the body write:
        // record and summary both stay on the previous value.
        store.testFailureHook = { $0 == .indexInvalidation }
        XCTAssertThrowsError(try store.save(makeRecordWithStart(
            id: "kept",
            startTime: 1_700_000_000,
            team1FinalScore: 21,
            team2FinalScore: 19
        ))) { error in
            XCTAssertTrue(error is ScoreboardRecordIndexInvalidationFailure)
        }
        store.testFailureHook = nil

        XCTAssertEqual(store.loadRecord(id: "kept")?.team1FinalScore, 11, "the body keeps the previous score")
        XCTAssertEqual(store.loadRecord(id: "kept")?.team2FinalScore, 7)
        let summaries = store.loadSummaries()
        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries.first?.team1FinalScore, 11, "the previous summary is preserved")

        let restarted = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertEqual(restarted.loadSummaries().first?.team1FinalScore, 11)
    }

    func testAbsentIndexPathIsNotTreatedAsAStaleIndex() throws {
        let root = temporaryRecordRoot("summary-index-absent")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(id: "kept", startTime: 1_700_000_000, team1FinalScore: 11, team2FinalScore: 7))

        // Nothing on disk can be trusted back: the index file is gone and both
        // index writes fail. A missing path is not a stale index, so the
        // authoritative write must still go through instead of being refused.
        let indexURL = root.appendingPathComponent("index.json")
        try FileManager.default.removeItem(at: indexURL)
        store.testFailureHook = { $0 == .indexInvalidation || $0 == .indexReplacement }
        XCTAssertThrowsError(try store.save(makeRecordWithStart(
            id: "kept",
            startTime: 1_700_000_000,
            team1FinalScore: 21,
            team2FinalScore: 19
        ))) { error in
            XCTAssertTrue(error is ScoreboardRecordIndexWriteFailure, "the change is published, not rejected")
        }
        store.testFailureHook = nil

        XCTAssertEqual(store.loadRecord(id: "kept")?.team1FinalScore, 21)
        XCTAssertEqual(store.loadSummaries().first?.team1FinalScore, 21)
    }

    func testClearAllStoredDataRefusesWhenTheIndexCannotBeInvalidated() throws {
        let root = temporaryRecordRoot("summary-index-clear")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(id: "kept", startTime: 1_700_000_000))

        // A recursive clear that fails halfway would leave a valid index
        // describing files that are already gone, so the reset is refused
        // while the index cannot be invalidated.
        store.testFailureHook = { $0 == .indexInvalidation }
        XCTAssertThrowsError(try store.clearAllStoredData()) { error in
            XCTAssertTrue(error is ScoreboardRecordIndexInvalidationFailure)
        }
        store.testFailureHook = nil

        XCTAssertEqual(store.loadSummaries().map(\.id), ["kept"])
        XCTAssertNotNil(store.loadRecord(id: "kept"))

        // With the placeholder writable again the same reset succeeds.
        try store.clearAllStoredData()
        XCTAssertTrue(store.loadSummaries().isEmpty)
        XCTAssertNil(store.loadRecord(id: "kept"))
    }
    func testRecordRemovalFailureKeepsTheSurvivingRecordIndexed() throws {
        let root = temporaryRecordRoot("summary-index-remove")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        let first = makeRecordWithStart(id: "first", startTime: 1_700_000_000)
        let second = makeRecordWithStart(id: "second", startTime: 1_700_000_500)
        try store.save(first)
        try store.save(second)

        store.testFailureHook = { $0 == .recordRemoval("second") }
        let removedAll = store.removeRecords([first, second])
        store.testFailureHook = nil

        XCTAssertFalse(removedAll, "one removal failed")
        XCTAssertNil(store.loadRecord(id: "first"))
        XCTAssertNotNil(store.loadRecord(id: "second"), "the record that could not be removed is still on disk")
        XCTAssertEqual(store.loadSummaries().map(\.id), ["second"], "and it keeps its row in the derived index")

        let restarted = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertEqual(restarted.loadSummaries().map(\.id), ["second"])
    }

    func testTemporarilyUnreadableRecordKeepsItsRowAndIsRetried() throws {
        let root = temporaryRecordRoot("summary-index-unreadable-body")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(id: "healthy", startTime: 1_700_000_100))
        try store.save(makeRecordWithStart(id: "held", startTime: 1_700_000_200))

        let bodyDecoder = JSONDecoder()
        bodyDecoder.dateDecodingStrategy = .iso8601
        let heldURL = try recordBodyURL(in: root, id: "held", decoder: bodyDecoder)
        let heldBody = try Data(contentsOf: heldURL)
        try Data("not-json".utf8).write(to: heldURL, options: .atomic)

        // A body that exists but cannot be read keeps its row: the list still
        // shows it, the full read retries it, and the index stays trusted.
        XCTAssertEqual(store.loadSummaries().map(\.id), ["held", "healthy"])
        XCTAssertEqual(store.loadRecords().map(\.id), ["healthy"])
        XCTAssertEqual(store.loadSummaries().map(\.id), ["held", "healthy"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: heldURL.path))

        try heldBody.write(to: heldURL, options: .atomic)
        XCTAssertEqual(store.loadRecords().map(\.id), ["held", "healthy"])
    }

    func testIncompleteRebuildIsNotPersistedAsAVersionedIndex() throws {
        let root = temporaryRecordRoot("summary-index-incomplete")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(id: "healthy", startTime: 1_700_000_100))
        try store.save(makeRecordWithStart(id: "held", startTime: 1_700_000_200))

        let bodyDecoder = JSONDecoder()
        bodyDecoder.dateDecodingStrategy = .iso8601
        let heldURL = try recordBodyURL(in: root, id: "held", decoder: bodyDecoder)
        let heldBody = try Data(contentsOf: heldURL)
        try Data("not-json".utf8).write(to: heldURL, options: .atomic)

        // An untrusted index (an earlier build's plain entries array) plus one
        // unreadable body: the rebuild may answer with the readable row, but it
        // must not persist a version that is missing the other one.
        let indexURL = root.appendingPathComponent("index.json")
        let completeIndex = try Data(contentsOf: indexURL)
        try Data("[{\"id\":\"held\",\"fileName\":\"x.record.json\"}]".utf8)
            .write(to: indexURL, options: .atomic)

        XCTAssertEqual(store.loadSummaries().map(\.id), ["healthy"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: heldURL.path), "repairing must not delete the record")

        try heldBody.write(to: heldURL, options: .atomic)
        XCTAssertEqual(store.loadSummaries().map(\.id), ["held", "healthy"], "the retry picks the row up again")
        XCTAssertEqual(try Data(contentsOf: indexURL), completeIndex)
    }

    func testUnlistableDirectoryIsNotPersistedAsAnEmptyLibrary() throws {
        let root = temporaryRecordRoot("summary-index-unreadable")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? FileManager.default.removeItem(at: root)
        }
        let store = ScoreboardRecordFileStore(rootURL: root)
        try store.migrateIfNeeded(legacyData: nil)
        try store.save(makeRecordWithStart(id: "kept", startTime: 1_700_000_000))
        let indexURL = root.appendingPathComponent("index.json")
        try FileManager.default.removeItem(at: indexURL)

        // Write + execute without read: the store cannot list the directory but
        // can still read a known path. Some volumes ignore this; skip there.
        try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: root.path)
        try XCTSkipIf(
            (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil,
            "directory read permissions are not enforced on this volume"
        )

        XCTAssertTrue(store.loadSummaries().isEmpty)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: indexURL.path),
            "a failed directory read must never be recorded as an empty library"
        )

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        XCTAssertEqual(store.loadSummaries().map(\.id), ["kept"])
    }

    private func recordBodyURL(in root: URL, id: String, decoder: JSONDecoder) throws -> URL {
        let bodies = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix(".record.json") }
        return try XCTUnwrap(bodies.first { url in
            (try? Data(contentsOf: url))
                .flatMap { try? decoder.decode(ScoreboardRecord.self, from: $0) }?.id == id
        })
    }

    /// L-P1-5 验收：手表独立记录导入账本的实际读写回归。
    func testWatchIngestLedgerSurvivesRestartAndGuardsDeletedRecordFromRedelivery() throws {
        let root = temporaryRecordRoot("watch-ingest-ledger")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        let record = makeRecordWithStart(id: "w_ledger", startTime: 1_700_000_000)
        try store.save(record)
        XCTAssertTrue(store.markWatchRecordIngested(id: record.id))
        XCTAssertTrue(store.hasIngestedWatchRecord(id: record.id))

        // 删除手机端记录后重复投递：账本仍在，记录不复活。
        XCTAssertTrue(store.delete(id: record.id))
        XCTAssertNil(store.loadRecord(id: record.id))
        XCTAssertTrue(store.hasIngestedWatchRecord(id: record.id))

        // 进程重启（新实例重读账本文件）语义不变。
        let reopened = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertTrue(reopened.hasIngestedWatchRecord(id: record.id))
        XCTAssertFalse(reopened.hasIngestedWatchRecord(id: "w_other"))
    }

    func testWatchIngestLedgerResetsWithClearAllStoredData() throws {
        let root = temporaryRecordRoot("watch-ingest-clear")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertTrue(store.markWatchRecordIngested(id: "w_reset"))

        try store.clearAllStoredData()
        // 同一实例的缓存必须随 rootURL 删除一起失效。
        XCTAssertFalse(store.hasIngestedWatchRecord(id: "w_reset"))
        let reopened = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertFalse(reopened.hasIngestedWatchRecord(id: "w_reset"))
    }

    func testExistingRecordRegistersIntoWatchIngestLedgerWithoutRewrite() throws {
        // 升级前导入的记录没有账本条目：按“已存在即登记并 ACK”处理，
        // 不重写文件，且登记幂等。
        let root = temporaryRecordRoot("watch-ingest-existing")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        var record = makeRecordWithStart(id: "w_upgrade", startTime: 1_700_000_000)
        record.team1FinalScore = 21
        try store.save(record)
        let savedBody = try Data(contentsOf: recordBodyURL(in: root, id: record.id, decoder: decoder()))

        XCTAssertFalse(store.hasIngestedWatchRecord(id: record.id))
        XCTAssertNotNil(store.loadRecord(id: record.id))

        XCTAssertTrue(store.markWatchRecordIngested(id: record.id))
        XCTAssertTrue(store.hasIngestedWatchRecord(id: record.id))
        XCTAssertTrue(store.markWatchRecordIngested(id: record.id))
        let reopenedBody = try Data(contentsOf: recordBodyURL(in: root, id: record.id, decoder: decoder()))
        XCTAssertEqual(savedBody, reopenedBody)
        XCTAssertEqual(store.loadRecord(id: record.id)?.team1FinalScore, 21)
    }

    func testWatchIngestLedgerPersistenceFailureIsReportedNotAcked() throws {
        let root = temporaryRecordRoot("watch-ingest-failure")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        // 账本写入路径被目录占位：持久化失败必须返回 false（不 ACK），
        // 让手表保留待发重投，而不是 ACK 后丢失记账。
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("watch-ingest-ledger.json"),
            withIntermediateDirectories: false
        )
        XCTAssertFalse(store.markWatchRecordIngested(id: "w_fail"))
        XCTAssertFalse(store.hasIngestedWatchRecord(id: "w_fail"))
    }

    func testWatchIngestLedgerReadFailureFailsClosedWithoutWipingExistingEntries() throws {
        let root = temporaryRecordRoot("watch-ingest-corrupt")
        defer { try? FileManager.default.removeItem(at: root) }
        let ledgerURL = root.appendingPathComponent("watch-ingest-ledger.json")
        let initialStore = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertTrue(initialStore.markWatchRecordIngested(id: "w_keep"))

        let corrupt = Data("corrupt-ledger".utf8)
        try corrupt.write(to: ledgerURL, options: .atomic)
        let reopened = ScoreboardRecordFileStore(rootURL: root)
        XCTAssertThrowsError(try reopened.hasIngestedWatchRecordThrowing(id: "w_keep"))
        XCTAssertFalse(reopened.markWatchRecordIngested(id: "w_new"))
        XCTAssertEqual(try Data(contentsOf: ledgerURL), corrupt)
    }

    func testWatchStandaloneRecordIngestorPreservesNotesAndDeleteTombstonesPreUpgradeRecord() throws {
        let manager = ScoreboardRecordManager.shared
        let editedId = "w_e2e_edited_\(UUID().uuidString)"
        let preUpgradeId = "w_e2e_preupgrade_\(UUID().uuidString)"
        defer {
            _ = manager.deleteRecord(editedId)
            _ = manager.deleteRecord(preUpgradeId)
        }

        let initialPayload = WatchRecordTransferPayload(
            id: editedId, kind: .sport(.badminton), source: .watchLocal,
            startEpochMilliseconds: 1_700_000_000_000, endEpochMilliseconds: 1_700_000_060_000,
            durationSeconds: 60, team1Name: "甲", team2Name: "乙",
            team1FinalScore: 11, team2FinalScore: 8
        )
        XCTAssertEqual(try WatchStandaloneRecordIngestor.ingest(initialPayload), editedId)
        var edited = try XCTUnwrap(manager.getRecordById(editedId))
        edited.note = "保留手机备注"
        edited.team1FinalScore = 21
        try manager.saveScoreboardRecord(edited)

        let duplicatePayload = WatchRecordTransferPayload(
            id: editedId, kind: .sport(.badminton), source: .watchLocal,
            startEpochMilliseconds: 1_700_000_000_000, endEpochMilliseconds: 1_700_000_060_000,
            durationSeconds: 60, team1Name: "甲", team2Name: "乙",
            team1FinalScore: 11, team2FinalScore: 8
        )
        XCTAssertEqual(try WatchStandaloneRecordIngestor.ingest(duplicatePayload), editedId)
        let afterDuplicate = try XCTUnwrap(manager.getRecordById(editedId))
        XCTAssertEqual(afterDuplicate.note, "保留手机备注")
        XCTAssertEqual(afterDuplicate.team1FinalScore, 21)

        // 模拟升级前已导入（未在账本中）：删除后重投不得复活。
        let legacy = makeRecord(id: preUpgradeId, gameType: .badminton)
        try manager.saveScoreboardRecord(legacy)
        XCTAssertTrue(manager.deleteRecord(preUpgradeId))
        XCTAssertTrue(manager.hasIngestedWatchRecord(id: preUpgradeId))

        let legacyRedelivery = WatchRecordTransferPayload(
            id: preUpgradeId, kind: .sport(.badminton), source: .watchLocal,
            startEpochMilliseconds: 1_700_000_100_000, endEpochMilliseconds: 1_700_000_160_000,
            durationSeconds: 60, team1Name: "A", team2Name: "B",
            team1FinalScore: 11, team2FinalScore: 7
        )
        XCTAssertEqual(try WatchStandaloneRecordIngestor.ingest(legacyRedelivery), preUpgradeId)
        XCTAssertNil(manager.getRecordById(preUpgradeId))
    }

    private func temporaryRecordRoot(_ label: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeRecordWithStart(
        id: String,
        startTime: TimeInterval,
        team1FinalScore: Int = 11,
        team2FinalScore: Int = 7
    ) -> ScoreboardRecord {
        ScoreboardRecord(
            id: id,
            gameType: .pingpong,
            startTime: Date(timeIntervalSince1970: startTime),
            endTime: Date(timeIntervalSince1970: startTime + 60),
            duration: 60,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: team1FinalScore,
            team2FinalScore: team2FinalScore,
            winner: "left",
            actions: [],
            totalScoreChanges: 0
        )
    }

    private func makeRecord(
        id: String = "record",
        schemaVersion: Int = 4,
        actions: [String] = [],
        gameType: jifen.GameType = .pingpong,
        team1Name: String = "A"
    ) -> ScoreboardRecord {
        var record = ScoreboardRecord(
            id: id,
            gameType: gameType,
            startTime: Date(timeIntervalSince1970: 1_700_000_000),
            endTime: Date(timeIntervalSince1970: 1_700_000_060),
            duration: 60,
            team1Name: team1Name,
            team2Name: "B",
            team1FinalScore: 11,
            team2FinalScore: 7,
            winner: "left",
            actions: actions,
            totalScoreChanges: actions.count
        )
        record.schemaVersion = schemaVersion
        return record
    }

    private func makeConfigurationRecord(
        gameType: jifen.GameType,
        configuration: [String: AnyCodable]?
    ) -> ScoreboardRecord {
        ScoreboardRecord(
            id: UUID().uuidString,
            gameType: gameType,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "红队",
            team2Name: "蓝队",
            team1FinalScore: 0,
            team2FinalScore: 0,
            totalScoreChanges: 0,
            projectConfiguration: configuration
        )
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func actionBody(_ raw: String) -> String {
        raw.split(separator: "|", maxSplits: 1).dropFirst().first.map(String.init) ?? raw
    }

    // MARK: - B5 提前结束判定（斗牛 endReason == "early" 且不误伤兔子）

    func testDouniuLegacyEndReasonEarlyMarksRecordEndedEarlyWithoutWinner() {
        var record = makeRecord(id: "b5-douniu-early", gameType: .douniu)
        record.extraData = [
            "douniu": AnyCodable(["endReason": "early", "mode": "wheel"]),
            "players": AnyCodable([
                ["playerId": 0, "name": "甲", "finalScore": 12] as [String: Any],
                ["playerId": 1, "name": "乙", "finalScore": 8] as [String: Any]
            ]),
            "winnerPlayerIds": AnyCodable([0])
        ]
        XCTAssertTrue(record.endedEarly)
        XCTAssertTrue(ScoreboardRecordSummary(from: record).endedEarly)
        XCTAssertNil(record.resolvedWinnerIdentity)

        // RecordStandings does not mark tiebreak decided when endedEarly
        var tiedEarly = record
        tiedEarly.extraData?["players"] = AnyCodable([
            ["playerId": 0, "name": "甲", "finalScore": 12] as [String: Any],
            ["playerId": 1, "name": "乙", "finalScore": 12] as [String: Any]
        ])
        let standings = RecordStandings.standings(for: tiedEarly)
        XCTAssertTrue(standings.allSatisfy { !$0.decided })
    }

    func testRabbitRackEndedReasonIsNotTreatedAsWholeMatchEndedEarly() {
        var record = makeRecord(id: "b5-rabbit-rack", gameType: .eightBall)
        record.extraData = [
            "rabbit": AnyCodable(["endedReason": "early", "racks": 3])
        ]
        XCTAssertFalse(record.endedEarly)
        XCTAssertFalse(ScoreboardRecordSummary(from: record).endedEarly)
    }

    // MARK: - C1/C2 列表展示（麻将完赛局数与本地化 vs 分隔符）

    func testMahjongFinishedListPresentationIncludesHandsMetaText() throws {
        let hands = [
            MahjongRecapHand(hand: 1, net: [4, -4, 0, 0], scores: [4, -4, 0, 0], lines: ["胡牌"]),
            MahjongRecapHand(hand: 2, net: [2, -2, 0, 0], scores: [6, -6, 0, 0], lines: ["胡牌"]),
            MahjongRecapHand(hand: 3, net: [4, -4, 0, 0], scores: [10, -10, 0, 0], lines: ["胡牌"])
        ]
        let encodedHands = String(decoding: try JSONEncoder().encode(hands), as: UTF8.self)
        var record = makeRecord(id: "c1-mahjong-hands", gameType: .mahjong)
        record.extraData = [
            "players": AnyCodable([
                ["name": "东", "finalScore": 10] as [String: Any],
                ["name": "南", "finalScore": -10] as [String: Any],
                ["name": "西", "finalScore": 0] as [String: Any],
                ["name": "北", "finalScore": 0] as [String: Any]
            ]),
            "mahjongHands": AnyCodable(encodedHands)
        ]
        let presentation = RecordListPresentation(ScoreboardRecordSummary(from: record))
        XCTAssertEqual(
            presentation.mahjongHandsText,
            String.localizedStringWithFormat(NSLocalizedString("record_mahjong_hands", value: "%1$d 局", comment: ""), 3)
        )
    }

    func testRecordListPresentationUsesLocalizedVsSeparator() {
        let record = makeConfigurationRecord(
            gameType: .snooker,
            configuration: ["matchTitle": AnyCodable("决赛")]
        )
        let presentation = RecordListPresentation(ScoreboardRecordSummary(from: record))
        XCTAssertEqual(presentation.names, "红队\(RecordListPresentation.vsSeparator)蓝队")
        XCTAssertTrue(RecordListPresentation.vsSeparator.hasPrefix(" ") && RecordListPresentation.vsSeparator.hasSuffix(" "))
        XCTAssertFalse(RecordListPresentation.vsSeparator.contains("  "))
    }
}
