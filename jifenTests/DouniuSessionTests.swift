import Foundation
import RecordCore
import ScoreCore
import XCTest
@testable import jifen

final class DouniuSessionTests: XCTestCase {
    func testOpeningAndRematchSurviveSerializedResume() throws {
        for state in [duelState(id: UUID().uuidString), wheelState(count: 4, id: UUID().uuidString)] {
            let record = DouniuSession.makeRecord(state: state, showMatchTime: true)
            let saved = ManualScoreboardResumeState(record: record, scoreCoreGameType: .douniu)
            let decoded = try JSONDecoder().decode(ManualScoreboardResumeState.self, from: JSONEncoder().encode(saved))
            guard case let .douniu(_, restored) = ManualGameRestore.resolve(decoded) else { return XCTFail("missing opening") }
            XCTAssertEqual(restored, state)
        }
    }

    func testMissOnlyProgressSurvivesStaleSnapshotAndCorruptionFailsClosed() throws {
        let opening = wheelState(count: 4)
        let current = try XCTUnwrap(DouniuRules.miss(state: opening, actorId: opening.attackerId, now: 6000))
        let record = DouniuSession.makeRecord(state: current, showMatchTime: false)
        var saved = ManualScoreboardResumeState(record: record, scoreCoreGameType: .douniu)
        saved.stateSnapshot = try JSONEncoder().encode(opening)
        guard case let .douniu(_, restored) = ManualGameRestore.resolve(saved) else { return XCTFail("no fallback") }
        XCTAssertEqual(restored.events, current.events)
        saved.extraData = nil
        saved.stateSnapshot = Data([0])
        guard case .failed = ManualGameRestore.resolve(saved) else { return XCTFail("invalid draft") }
    }

    func testSetupModeSwitchKeepsWheelRosterAndCustomTarget() {
        var draft = SportsSetupDraft()
        draft.selectDouniuMode(.wheel)
        XCTAssertEqual(draft.douniuTarget, 7)
        draft.douniuWheelPlayerCount = 4
        draft.douniuFourthName = "D"
        draft.selectDouniuMode(.duel)
        XCTAssertEqual(draft.douniuTarget, 15)
        XCTAssertEqual(draft.makeResult(gameType: .douniu, usesDoublesPlayerInputs: false).douniuPlayerCount, 2)
        draft.douniuCustomTargetText = "18"
        draft.selectDouniuMode(.wheel)
        let result = draft.makeResult(gameType: .douniu, usesDoublesPlayerInputs: false)
        XCTAssertEqual(result.douniuTarget, 18)
        XCTAssertEqual(result.douniuPlayerCount, 4)
        XCTAssertEqual(result.team4Name, "D")
    }

    // MARK: Helpers

    private func duelState(
        target: Int = 15,
        system: DouniuScoringSystem = .oneTwo,
        now: Int64 = 1000,
        id: String = "match"
    ) -> DouniuState {
        DouniuRules.createState(
            config: DouniuConfig(mode: .duel, playerCount: 2, target: target, scoringSystem: system),
            names: ["A", "B"],
            now: now,
            id: id
        )
    }

    private func wheelState(
        count: Int,
        target: Int = 7,
        system: DouniuScoringSystem = .oneTwo,
        now: Int64 = 5000,
        id: String = "wheel"
    ) -> DouniuState {
        let names = Array(["A", "B", "C", "D"].prefix(count))
        return DouniuRules.createState(
            config: DouniuConfig(mode: .wheel, playerCount: count, target: target, scoringSystem: system),
            names: names,
            now: now,
            id: id
        )
    }

    private func douniuExtra(_ record: ScoreboardRecord) -> [String: Any] {
        (record.extraData?["douniu"]?.value as? [String: Any]) ?? [:]
    }

    private func playersPayload(_ record: ScoreboardRecord) -> [[String: Any]] {
        (record.extraData?["players"]?.value as? [[String: Any]]) ?? []
    }

    private func recordWithoutSnapshots(_ record: ScoreboardRecord) -> ScoreboardRecord {
        var extra = record.extraData ?? [:]
        var nested = (extra["douniu"]?.value as? [String: Any]) ?? [:]
        nested.removeValue(forKey: "snapshot")
        extra["douniu"] = AnyCodable(nested)
        return ScoreboardRecord(
            id: record.id,
            gameType: record.gameType,
            startTime: record.startTime,
            endTime: record.endTime,
            duration: record.duration,
            team1Name: record.team1Name,
            team2Name: record.team2Name,
            team1FinalScore: record.team1FinalScore,
            team2FinalScore: record.team2FinalScore,
            winner: record.winner,
            winnerIdentity: record.winnerIdentity,
            actions: record.actions,
            totalScoreChanges: record.totalScoreChanges,
            extraData: extra,
            projectConfiguration: record.projectConfiguration,
            stateSnapshot: nil,
            status: record.status
        )
    }

    // MARK: Setup bridge

    func testConfigFromSetupDefaultsAndNormalizes() {
        XCTAssertEqual(
            DouniuSession.config(from: nil),
            DouniuConfig(mode: .duel, playerCount: 2, target: 15, scoringSystem: .oneTwo)
        )

        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.douniuMode = "wheel"
        setup.douniuPlayerCount = 4
        setup.douniuTarget = 0
        setup.douniuScoringSystem = "2_3"
        XCTAssertEqual(
            DouniuSession.config(from: setup),
            DouniuConfig(mode: .wheel, playerCount: 4, target: 7, scoringSystem: .twoThree)
        )

        setup.douniuMode = "bogus"
        setup.douniuPlayerCount = 4
        setup.douniuTarget = 21
        setup.douniuScoringSystem = "bogus"
        XCTAssertEqual(
            DouniuSession.config(from: setup),
            DouniuConfig(mode: .duel, playerCount: 2, target: 21, scoringSystem: .oneTwo)
        )

        setup.douniuMode = "wheel"
        setup.douniuPlayerCount = nil
        setup.douniuTarget = nil
        XCTAssertEqual(
            DouniuSession.config(from: setup),
            DouniuConfig(mode: .wheel, playerCount: 3, target: 7, scoringSystem: .oneTwo)
        )

        setup.douniuMode = "duel"
        setup.douniuPlayerCount = 4
        setup.douniuTarget = 1500
        XCTAssertEqual(
            DouniuSession.config(from: setup),
            DouniuConfig(mode: .duel, playerCount: 2, target: 999, scoringSystem: .oneTwo)
        )
    }

    func testNamesFromSetupTrimsAndFillsSeats() {
        let duelConfig = DouniuConfig(mode: .duel, playerCount: 2, target: 15, scoringSystem: .oneTwo)
        let defaults = DouniuSession.names(from: nil, config: duelConfig)
        XCTAssertEqual(defaults.count, 2)
        XCTAssertFalse(defaults[0].isEmpty)
        XCTAssertFalse(defaults[1].isEmpty)
        let pair = DefaultParticipantNames.resolve(for: .douniu)
        XCTAssertEqual(defaults, [pair.left, pair.right])

        var setup = SportsSetupResult(team1Name: " 甲 ", team2Name: "   ")
        setup.team3Name = "丙"
        let wheel4Config = DouniuConfig(mode: .wheel, playerCount: 4, target: 7, scoringSystem: .oneTwo)
        let wheel4Names = DouniuSession.names(from: setup, config: wheel4Config)
        XCTAssertEqual(wheel4Names.count, 4)
        XCTAssertEqual(wheel4Names[0], "甲")
        XCTAssertEqual(wheel4Names[1], pair.right)
        XCTAssertEqual(wheel4Names[2], "丙")
        XCTAssertEqual(wheel4Names[3], DouniuSession.defaultName(forSeatIndex: 3))
        XCTAssertTrue(wheel4Names.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })

        let wheel3Config = DouniuConfig(mode: .wheel, playerCount: 3, target: 7, scoringSystem: .oneTwo)
        XCTAssertEqual(DouniuSession.names(from: setup, config: wheel3Config), ["甲", pair.right, "丙"])
    }

    // MARK: makeRecord

    func testMakeRecordFinishedNaturalDuel() {
        var state = DouniuRules.createState(
            config: DouniuConfig(mode: .duel, playerCount: 2, target: 5, scoringSystem: .twoThree),
            names: ["A", "B"],
            now: 1000,
            id: "match1"
        )
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 1010)!
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 1, now: 1020)!

        let record = DouniuSession.makeRecord(state: state, showMatchTime: true)
        XCTAssertEqual(record.id, "match1")
        XCTAssertEqual(record.gameType, .douniu)
        XCTAssertEqual(record.startTime, Date(timeIntervalSince1970: 1.0))
        XCTAssertEqual(record.endTime, Date(timeIntervalSince1970: 1.020))
        XCTAssertEqual(record.duration ?? 0, 0.020, accuracy: 0.0001)
        XCTAssertEqual(record.team1Name, "A")
        XCTAssertEqual(record.team2Name, "B")
        XCTAssertEqual(record.team1FinalScore, 5)
        XCTAssertEqual(record.team2FinalScore, 0)
        XCTAssertEqual(record.totalScoreChanges, 2)
        XCTAssertEqual(record.status, .finished)
        XCTAssertEqual(record.winnerIdentity, .participant(index: 0))
        XCTAssertEqual(record.winner, "player_0")
        XCTAssertEqual(record.projectConfiguration?["scoreCoreGameType"]?.value as? String, "douniu")
        XCTAssertEqual(record.stateSnapshot, Data(DouniuRules.serializeState(state).utf8))

        XCTAssertEqual(record.extraData?["playerCount"]?.value as? Int, 2)
        XCTAssertEqual(record.extraData?["targetScore"]?.value as? Int, 5)
        XCTAssertEqual(record.extraData?["showMatchTime"]?.value as? Bool, true)
        XCTAssertEqual(record.extraData?["ruleProfileVersion"]?.value as? Int, 1)
        XCTAssertEqual(record.extraData?["winnerPlayerIds"]?.value as? [Int] ?? [], [1])
        XCTAssertFalse((record.extraData ?? [:]).keys.contains("endedEarly"))
        XCTAssertEqual(record.extraData?["douniuMode"]?.value as? String, "duel")
        XCTAssertEqual(record.extraData?["douniuPlayerCount"]?.value as? Int, 2)
        XCTAssertEqual(record.extraData?["douniuTarget"]?.value as? Int, 5)
        XCTAssertEqual(record.extraData?["douniuScoringSystem"]?.value as? String, "2_3")

        let players = playersPayload(record)
        XCTAssertEqual(players.count, 2)
        XCTAssertEqual(Set(players[0].keys), Set(["playerId", "name", "finalScore", "score", "makes", "misses", "stops", "pointsByValue"]))
        XCTAssertEqual(players[0]["playerId"] as? Int, 1)
        XCTAssertEqual(players[0]["name"] as? String, "A")
        XCTAssertEqual(players[0]["finalScore"] as? Int, 5)
        XCTAssertEqual(players[0]["score"] as? Int, 5)
        XCTAssertEqual(players[0]["makes"] as? Int, 2)
        XCTAssertEqual(players[0]["misses"] as? Int, 0)
        XCTAssertEqual(players[0]["stops"] as? Int, 0)
        XCTAssertEqual(players[0]["pointsByValue"] as? [Int], [1, 1])
        XCTAssertEqual(players[1]["playerId"] as? Int, 2)
        XCTAssertEqual(players[1]["name"] as? String, "B")
        XCTAssertEqual(players[1]["finalScore"] as? Int, 0)

        let nested = douniuExtra(record)
        XCTAssertEqual(
            Set(nested.keys),
            Set(["rulesVersion", "mode", "playerCount", "target", "scoringSystem", "snapshot",
                 "winnerPlayerIds", "endReason", "totalBalls", "showMatchTime"])
        )
        XCTAssertEqual(nested["rulesVersion"] as? Int, 1)
        XCTAssertEqual(nested["mode"] as? String, "duel")
        XCTAssertEqual(nested["playerCount"] as? Int, 2)
        XCTAssertEqual(nested["target"] as? Int, 5)
        XCTAssertEqual(nested["scoringSystem"] as? String, "2_3")
        XCTAssertEqual(nested["snapshot"] as? String, DouniuRules.serializeState(state))
        XCTAssertEqual(nested["winnerPlayerIds"] as? [Int] ?? [], [1])
        XCTAssertEqual(nested["endReason"] as? String, "natural")
        XCTAssertEqual(nested["totalBalls"] as? Int, 2)
        XCTAssertEqual(nested["showMatchTime"] as? Bool, true)
    }

    func testMakeRecordDraftWheelFourPlayers() {
        var state = wheelState(count: 4, target: 7, system: .oneTwo, now: 5000, id: "wdraft")
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 5100)!
        let record = DouniuSession.makeRecord(state: state, showMatchTime: false)

        XCTAssertEqual(record.status, .draft)
        XCTAssertNil(record.endTime)
        XCTAssertNil(record.duration)
        XCTAssertNil(record.winner)
        XCTAssertNil(record.winnerIdentity)
        XCTAssertEqual(record.team1Name, "A")
        XCTAssertEqual(record.team2Name, "B")
        XCTAssertEqual(record.team1FinalScore, 1)
        XCTAssertEqual(record.team2FinalScore, 0)
        XCTAssertEqual(record.totalScoreChanges, 1)
        XCTAssertEqual(record.extraData?["douniuMode"]?.value as? String, "wheel")
        XCTAssertEqual(record.extraData?["douniuPlayerCount"]?.value as? Int, 4)
        XCTAssertEqual(record.extraData?["douniuTarget"]?.value as? Int, 7)
        XCTAssertEqual(record.extraData?["douniuScoringSystem"]?.value as? String, "1_2")
        XCTAssertEqual(record.extraData?["winnerPlayerIds"]?.value as? [Int] ?? [-1], [])
        XCTAssertFalse((record.extraData ?? [:]).keys.contains("endedEarly"))

        let players = playersPayload(record)
        XCTAssertEqual(players.count, 4, "3rd and 4th seats live in extraData players")
        XCTAssertEqual(players.map { $0["name"] as? String }, ["A", "B", "C", "D"])
        XCTAssertEqual(players.map { $0["playerId"] as? Int }, [1, 2, 3, 4])
        XCTAssertEqual(players.map { $0["finalScore"] as? Int ?? -1 }, [1, 0, 0, 0])
        XCTAssertEqual(players[0]["pointsByValue"] as? [Int], [1, 0])
        XCTAssertEqual(douniuExtra(record)["totalBalls"] as? Int, 1)
        XCTAssertEqual(douniuExtra(record)["endReason"] as? String, "none")
    }

    func testMakeRecordEarlyHasNoWinner() {
        var state = wheelState(count: 4, target: 7, now: 5000, id: "wearly")
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 5100)!
        let early = DouniuRules.finishEarly(state: state, now: 5200)!
        let record = DouniuSession.makeRecord(state: early, showMatchTime: true)

        XCTAssertEqual(record.status, .finished)
        XCTAssertNil(record.winner)
        XCTAssertNil(record.winnerIdentity)
        XCTAssertEqual(record.extraData?["endedEarly"]?.value as? Bool, true)
        XCTAssertEqual(record.extraData?["winnerPlayerIds"]?.value as? [Int] ?? [-1], [])
        XCTAssertEqual(douniuExtra(record)["endReason"] as? String, "early")
        XCTAssertEqual(douniuExtra(record)["winnerPlayerIds"] as? [Int] ?? [-1], [])
        XCTAssertEqual(record.endTime, Date(timeIntervalSince1970: 5.2))
        XCTAssertEqual(record.duration ?? 0, 0.2, accuracy: 0.0001)
    }

    func testMakeRecordEndDateOverride() {
        var state = duelState(target: 5, system: .twoThree, now: 1000, id: "m")
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 1010)!
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 1, now: 1020)!
        let customEnd = Date(timeIntervalSince1970: 99)
        let record = DouniuSession.makeRecord(state: state, showMatchTime: false, endDate: customEnd)
        XCTAssertEqual(record.endTime, customEnd)
        XCTAssertEqual(record.duration ?? 0, 98.0, accuracy: 0.0001)
        XCTAssertEqual(record.extraData?["showMatchTime"]?.value as? Bool, false)
    }

    // MARK: restore

    func testRestoreFromSnapshotAndFallbacks() {
        var state = duelState(target: 5, system: .twoThree, now: 1000, id: "match1")
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 1010)!
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 1, now: 1020)!
        let record = DouniuSession.makeRecord(state: state, showMatchTime: true)
        XCTAssertEqual(DouniuSession.restore(from: record), state)

        var wheel = wheelState(count: 4, now: 5000, id: "wdraft")
        wheel = DouniuRules.score(state: wheel, actorId: 1, valueIndex: 1, now: 5100)!
        let draftRecord = DouniuSession.makeRecord(state: wheel, showMatchTime: false)
        XCTAssertEqual(DouniuSession.restore(from: draftRecord), wheel)

        let early = DouniuRules.finishEarly(state: wheel, now: 5200)!
        let earlyRecord = DouniuSession.makeRecord(state: early, showMatchTime: true)
        XCTAssertEqual(DouniuSession.restore(from: earlyRecord), early)

        XCTAssertNil(DouniuSession.restore(from: nil))
        let otherRecord = ScoreboardRecord(
            id: "o", gameType: .basketball, startTime: Date(),
            team1Name: "A", team2Name: "B", team1FinalScore: 0, team2FinalScore: 0,
            totalScoreChanges: 0
        )
        XCTAssertNil(DouniuSession.restore(from: otherRecord))

        // Empty state id is bound to the record id.
        var noID = DouniuRules.createState(
            config: DouniuConfig(mode: .duel, playerCount: 2, target: 15, scoringSystem: .oneTwo),
            names: ["A", "B"], now: 1
        )
        noID = DouniuRules.score(state: noID, actorId: 1, valueIndex: 0, now: 2)!
        let noIDRecord = DouniuSession.makeRecord(state: noID, showMatchTime: false)
        let boundRecord = ScoreboardRecord(
            id: "recX", gameType: .douniu, startTime: noIDRecord.startTime,
            team1Name: noIDRecord.team1Name, team2Name: noIDRecord.team2Name,
            team1FinalScore: noIDRecord.team1FinalScore, team2FinalScore: noIDRecord.team2FinalScore,
            totalScoreChanges: noIDRecord.totalScoreChanges, extraData: noIDRecord.extraData,
            stateSnapshot: noIDRecord.stateSnapshot, status: .draft
        )
        var expectedNoID = noID
        expectedNoID.id = "recX"
        XCTAssertEqual(DouniuSession.restore(from: boundRecord), expectedNoID)

        // Corrupt nested snapshot falls back to stateSnapshot.
        var extra = draftRecord.extraData ?? [:]
        var nested = (extra["douniu"]?.value as? [String: Any]) ?? [:]
        nested["snapshot"] = "{broken"
        extra["douniu"] = AnyCodable(nested)
        let fallbackRecord = ScoreboardRecord(
            id: "wdraft", gameType: .douniu, startTime: draftRecord.startTime,
            team1Name: "A", team2Name: "B", team1FinalScore: 2, team2FinalScore: 0,
            totalScoreChanges: 1, extraData: extra, stateSnapshot: draftRecord.stateSnapshot,
            status: .draft
        )
        XCTAssertEqual(DouniuSession.restore(from: fallbackRecord), wheel)

        // Both snapshots corrupt -> nil.
        let brokenRecord = ScoreboardRecord(
            id: "wdraft", gameType: .douniu, startTime: draftRecord.startTime,
            team1Name: "A", team2Name: "B", team1FinalScore: 2, team2FinalScore: 0,
            totalScoreChanges: 1, extraData: extra, stateSnapshot: Data("bad".utf8),
            status: .draft
        )
        XCTAssertNil(DouniuSession.restore(from: brokenRecord))
    }

    func testShowMatchTimePrecedence() {
        var state = duelState(id: "m")
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 1010)!
        XCTAssertTrue(DouniuSession.showMatchTime(from: DouniuSession.makeRecord(state: state, showMatchTime: true)))
        XCTAssertFalse(DouniuSession.showMatchTime(from: DouniuSession.makeRecord(state: state, showMatchTime: false)))
        XCTAssertFalse(DouniuSession.showMatchTime(from: nil))

        let topOnly = ScoreboardRecord(
            id: "t", gameType: .douniu, startTime: Date(),
            team1Name: "A", team2Name: "B", team1FinalScore: 0, team2FinalScore: 0,
            totalScoreChanges: 0, extraData: ["showMatchTime": AnyCodable(true)], status: .draft
        )
        XCTAssertTrue(DouniuSession.showMatchTime(from: topOnly))

        var nestedFalse = topOnly
        nestedFalse.extraData?["douniu"] = AnyCodable(["showMatchTime": false] as [String: Any])
        XCTAssertFalse(DouniuSession.showMatchTime(from: nestedFalse), "Nested douniu flag takes precedence")
    }

    // MARK: recordModel

    func testRecordModelRestoredAndDegraded() {
        var state = duelState(target: 5, system: .twoThree, now: 1000, id: "match1")
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 1010)!
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 1, now: 1020)!
        let record = DouniuSession.makeRecord(state: state, showMatchTime: true)
        guard let model = DouniuSession.recordModel(from: record) else {
            return XCTFail("Expected record model")
        }
        XCTAssertFalse(model.degraded)
        XCTAssertEqual(model.state, state)
        XCTAssertEqual(model.config, state.config)
        XCTAssertEqual(model.names, ["A", "B"])
        XCTAssertEqual(model.scores, [5, 0])
        XCTAssertTrue(model.finished)
        XCTAssertEqual(model.winnerId, 1)
        XCTAssertEqual(model.endReason, .natural)
        XCTAssertEqual(model.events, state.events)
        XCTAssertEqual(model.players.count, 2)
        XCTAssertEqual(model.players.map(\.role), [.attack, .defense])
        XCTAssertEqual(model.players.map(\.isWinner), [true, false])
        XCTAssertTrue(model.showMatchTime)

        let otherRecord = ScoreboardRecord(
            id: "o", gameType: .basketball, startTime: Date(),
            team1Name: "A", team2Name: "B", team1FinalScore: 0, team2FinalScore: 0,
            totalScoreChanges: 0
        )
        XCTAssertNil(DouniuSession.recordModel(from: otherRecord))

        // Degraded wheel draft (no snapshots at all).
        var wheel = wheelState(count: 4, target: 7, now: 5000, id: "wdraft")
        wheel = DouniuRules.score(state: wheel, actorId: 1, valueIndex: 0, now: 5100)!
        let draftRecord = DouniuSession.makeRecord(state: wheel, showMatchTime: false)
        let degradedRecord = recordWithoutSnapshots(draftRecord)
        guard let degraded = DouniuSession.recordModel(from: degradedRecord) else {
            return XCTFail("Expected degraded record model")
        }
        XCTAssertTrue(degraded.degraded)
        XCTAssertNil(degraded.state)
        XCTAssertTrue(degraded.players.isEmpty)
        XCTAssertTrue(degraded.events.isEmpty)
        XCTAssertEqual(degraded.config, DouniuConfig(mode: .wheel, playerCount: 4, target: 7, scoringSystem: .oneTwo))
        XCTAssertEqual(degraded.names, ["A", "B", "C", "D"])
        XCTAssertEqual(degraded.scores, [1, 0, 0, 0])
        XCTAssertFalse(degraded.finished)
        XCTAssertEqual(degraded.winnerId, 0)
        XCTAssertEqual(degraded.endReason, .none)
        XCTAssertFalse(degraded.showMatchTime)

        // Degraded early finish record.
        let earlyData: [String: AnyCodable] = [
            "douniuMode": AnyCodable("duel"),
            "douniuPlayerCount": AnyCodable(2),
            "douniuTarget": AnyCodable(15),
            "endedEarly": AnyCodable(true),
            "players": AnyCodable([
                ["playerId": 1, "name": "X", "finalScore": 2],
                ["playerId": 2, "name": "Y", "finalScore": 1]
            ])
        ]
        let earlyRecord = ScoreboardRecord(
            id: "de", gameType: .douniu, startTime: Date(),
            team1Name: "", team2Name: "", team1FinalScore: 0, team2FinalScore: 0,
            totalScoreChanges: 1, extraData: earlyData, status: .finished
        )
        guard let earlyModel = DouniuSession.recordModel(from: earlyRecord) else {
            return XCTFail("Expected degraded early model")
        }
        XCTAssertTrue(earlyModel.degraded)
        XCTAssertTrue(earlyModel.finished)
        XCTAssertEqual(earlyModel.endReason, .early)
        XCTAssertEqual(earlyModel.winnerId, 0)
        XCTAssertEqual(earlyModel.names, ["X", "Y"])
        XCTAssertEqual(earlyModel.scores, [2, 1])

        // Degraded natural finish from team fields + participant winner identity.
        let minimalRecord = ScoreboardRecord(
            id: "min", gameType: .douniu, startTime: Date(),
            team1Name: "T1", team2Name: "T2", team1FinalScore: 3, team2FinalScore: 4,
            winner: "player_2", winnerIdentity: .participant(index: 2),
            totalScoreChanges: 2,
            extraData: [
                "douniuMode": AnyCodable("wheel"),
                "douniuPlayerCount": AnyCodable(4),
                "douniuTarget": AnyCodable(11),
                "douniuScoringSystem": AnyCodable("2_3")
            ],
            status: .finished
        )
        guard let minimal = DouniuSession.recordModel(from: minimalRecord) else {
            return XCTFail("Expected minimal degraded model")
        }
        XCTAssertTrue(minimal.degraded)
        XCTAssertEqual(minimal.config, DouniuConfig(mode: .wheel, playerCount: 4, target: 11, scoringSystem: .twoThree))
        XCTAssertEqual(minimal.names.count, 4)
        XCTAssertEqual(Array(minimal.names.prefix(2)), ["T1", "T2"])
        XCTAssertEqual(minimal.names[3], DouniuSession.defaultName(forSeatIndex: 3))
        XCTAssertEqual(minimal.scores, [3, 4, 0, 0])
        XCTAssertTrue(minimal.finished)
        XCTAssertEqual(minimal.winnerId, 3)
        XCTAssertEqual(minimal.endReason, .natural)
    }

    // MARK: displayName & setup

    func testDisplayNameForDuelAndWheel() {
        var duel = duelState(now: 1000, id: "d")
        duel = DouniuRules.score(state: duel, actorId: 1, valueIndex: 0, now: 1010)!
        let duelRecord = DouniuSession.makeRecord(state: duel, showMatchTime: false)
        XCTAssertEqual(
            DouniuSession.displayName(for: duelRecord),
            NSLocalizedString("douniu_record_title_duel", value: "斗牛 · 1V1", comment: "")
        )

        var wheel3 = wheelState(count: 3, now: 1000, id: "w3")
        wheel3 = DouniuRules.score(state: wheel3, actorId: 1, valueIndex: 0, now: 1010)!
        let wheel3Record = DouniuSession.makeRecord(state: wheel3, showMatchTime: false)
        let expectedWheel3 = String(
            format: NSLocalizedString("douniu_record_title_wheel", value: "斗牛 · %d人车轮战", comment: ""),
            3
        )
        XCTAssertEqual(DouniuSession.displayName(for: wheel3Record), expectedWheel3)

        var wheel4 = wheelState(count: 4, now: 1000, id: "w4")
        wheel4 = DouniuRules.score(state: wheel4, actorId: 1, valueIndex: 0, now: 1010)!
        let wheel4Record = DouniuSession.makeRecord(state: wheel4, showMatchTime: false)
        let expectedWheel4 = String(
            format: NSLocalizedString("douniu_record_title_wheel", value: "斗牛 · %d人车轮战", comment: ""),
            4
        )
        XCTAssertEqual(DouniuSession.displayName(for: wheel4Record), expectedWheel4)
        XCTAssertTrue(DouniuSession.displayName(for: wheel4Record)?.contains("4") ?? false)

        let degraded = recordWithoutSnapshots(wheel4Record)
        XCTAssertEqual(DouniuSession.displayName(for: degraded), expectedWheel4, "Degraded records still resolve the wheel title")

        let otherRecord = ScoreboardRecord(
            id: "o", gameType: .basketball, startTime: Date(),
            team1Name: "A", team2Name: "B", team1FinalScore: 0, team2FinalScore: 0,
            totalScoreChanges: 0
        )
        XCTAssertNil(DouniuSession.displayName(for: otherRecord))
    }

    func testSetupFromRecordRestoresSeatsAndRules() {
        let earlyBase = wheelState(count: 4, target: 7, system: .oneTwo, now: 5000, id: "wearly")
        let scored = DouniuRules.score(state: earlyBase, actorId: 1, valueIndex: 1, now: 5100)!
        let early = DouniuRules.finishEarly(state: scored, now: 5200)!
        let earlyRecord = DouniuSession.makeRecord(state: early, showMatchTime: true)
        guard let wheelSetup = DouniuSession.setup(from: earlyRecord) else {
            return XCTFail("Expected setup from wheel record")
        }
        XCTAssertEqual(wheelSetup.team1Name, "A")
        XCTAssertEqual(wheelSetup.team2Name, "B")
        XCTAssertEqual(wheelSetup.team3Name, "C")
        XCTAssertEqual(wheelSetup.team4Name, "D")
        XCTAssertEqual(wheelSetup.douniuMode, "wheel")
        XCTAssertEqual(wheelSetup.douniuPlayerCount, 4)
        XCTAssertEqual(wheelSetup.douniuTarget, 7)
        XCTAssertEqual(wheelSetup.douniuScoringSystem, "1_2")
        XCTAssertEqual(wheelSetup.showMatchTime, true)

        var duel = duelState(target: 5, system: .twoThree, now: 1000, id: "match1")
        duel = DouniuRules.score(state: duel, actorId: 1, valueIndex: 0, now: 1010)!
        duel = DouniuRules.score(state: duel, actorId: 1, valueIndex: 1, now: 1020)!
        let duelRecord = DouniuSession.makeRecord(state: duel, showMatchTime: true)
        guard let duelSetup = DouniuSession.setup(from: duelRecord) else {
            return XCTFail("Expected setup from duel record")
        }
        XCTAssertEqual(duelSetup.team1Name, "A")
        XCTAssertEqual(duelSetup.team2Name, "B")
        XCTAssertNil(duelSetup.team3Name)
        XCTAssertNil(duelSetup.team4Name)
        XCTAssertEqual(duelSetup.douniuMode, "duel")
        XCTAssertEqual(duelSetup.douniuPlayerCount, 2)
        XCTAssertEqual(duelSetup.douniuTarget, 5)
        XCTAssertEqual(duelSetup.douniuScoringSystem, "2_3")
        XCTAssertEqual(duelSetup.showMatchTime, true)

        // Degraded record falls back to extra fields + player payload.
        let degraded = recordWithoutSnapshots(earlyRecord)
        guard let degradedSetup = DouniuSession.setup(from: degraded) else {
            return XCTFail("Expected setup from degraded record")
        }
        XCTAssertEqual(degradedSetup.team1Name, "A")
        XCTAssertEqual(degradedSetup.team2Name, "B")
        XCTAssertEqual(degradedSetup.team3Name, "C")
        XCTAssertEqual(degradedSetup.team4Name, "D")
        XCTAssertEqual(degradedSetup.douniuMode, "wheel")
        XCTAssertEqual(degradedSetup.douniuPlayerCount, 4)
        XCTAssertEqual(degradedSetup.douniuTarget, 7)
        XCTAssertEqual(degradedSetup.douniuScoringSystem, "1_2")

        let otherRecord = ScoreboardRecord(
            id: "o", gameType: .basketball, startTime: Date(),
            team1Name: "A", team2Name: "B", team1FinalScore: 0, team2FinalScore: 0,
            totalScoreChanges: 0
        )
        XCTAssertNil(DouniuSession.setup(from: otherRecord))
    }
}