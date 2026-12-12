import RecordCore
import ScoreCore
import XCTest
@testable import jifen

@MainActor
final class NativeCueRoomTests: XCTestCase {
    private func fixture(_ name: String) throws -> CoScoreJSON {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/android-cue-room-transitions.json")
        let values = try JSONDecoder().decode(CoScoreJSON.self, from: Data(contentsOf: source))
        return try XCTUnwrap(values[name])
    }

    private func roomSession(_ root: RoomFields) throws -> CoScoreJSON {
        try XCTUnwrap(root["native"]?["session"] ?? root["session"])
    }

    @discardableResult
    private func compare(_ label: String, rules: any SpecialtyRules, actions: [SpecialtyAction]) throws -> RoomFields {
        let fixture = try fixture(label)
        let states = try XCTUnwrap(fixture["results"]?.arrayValue)
        var payload = try XCTUnwrap(fixture["seed"]?.objectValue)
        XCTAssertEqual(actions.count, states.count)
        for (index, test) in zip(actions, states).enumerated() {
            let (action, expectedState) = test
            let new = try XCTUnwrap(rules.apply(action, to: payload, at: index + 1), "\(label) \(action)")
            let state = try roomSession(new)["state"]
            XCTAssertEqual(state, expectedState, "\(label) \(action)")
            XCTAssertNotNil(rules.project(new))
            payload = new
        }
        return payload
    }

    func testBoxingKeepsTiedRoundsAndTotalFromAndroid() throws {
        let actions: [SpecialtyAction] = [.boxing(left: 9, right: 9), .boxing(left: 8, right: 10), .boxing(left: 10, right: 8)]
        let rules = BoxingRoomRules()
        let snapshot = try compare("boxing", rules: rules, actions: actions)
        XCTAssertEqual(rules.project(snapshot)?.scores, [27, 27])
        XCTAssertEqual(rules.project(snapshot)?.sets, [1, 1])
        XCTAssertEqual(rules.project(snapshot)?.finished, true)
        XCTAssertNil(rules.apply(actions[0], to: snapshot, at: 9))
    }

    func testEightBallRackCorrectionKeepsOtherSide() throws {
        let rules = CueRoomRules(game: "eight_ball")
        let snapshot = try compare("eightBall", rules: rules,
            actions: [.sport("rack", 0, 1), .sport("rack", 1, 1), .score(seat: 0, delta: -1)])
        XCTAssertEqual(rules.project(snapshot)?.scores, [1, 1])
        XCTAssertNil(rules.apply(.score(seat: 0, delta: -1), to: snapshot, at: 8))
    }

    func testCueTimelineCompactsExactlyOneRetainedOperation() throws {
        let rules = CueRoomRules(game: "eight_ball")
        var snapshot = try XCTUnwrap(fixture("eightBall")["seed"]?.objectValue)
        for at in 1...257 {
            snapshot = try XCTUnwrap(rules.apply(.sport("exchange", 0, 0), to: snapshot, at: at))
        }
        let session = try roomSession(snapshot)
        let timeline = try XCTUnwrap(session["intentTimeline"]?.arrayValue)
        XCTAssertEqual(session["version"]?.roomInt, 257)
        XCTAssertEqual(timeline.count, 256)
        XCTAssertEqual(timeline.first?["actorId"]?.stringValue, "co-scoring:2")
        XCTAssertEqual(session["replaySeedState"]?["sidesSwapped"]?.boolValue, true)
        XCTAssertEqual(session["state"]?["sidesSwapped"]?.boolValue, true)
    }

    func testSnookerTurnFoulFrameAndResetMatchAndroid() throws {
        let rules = CueRoomRules(game: "snooker")
        let snapshot = try compare("snooker", rules: rules,
            actions: [.sport("pot", 0, 1), .sport("foul", 0, 5), .sport("settle", 1, 0), .sport("reset", 0, 0)])
        let actions = try roomSession(snapshot)["intentTimeline"]?.arrayValue
        XCTAssertEqual(actions?.count, 0)
        XCTAssertEqual(snapshot["labels"]?["resetRevision"]?.roomInt, 4)
    }

    func testNineBallAcceptsLegacyAndCurrentAndroidRoomEnvelopes() throws {
        let rules = NineBallRoomRules()
        let foul = try XCTUnwrap(NineBallChaseKind.allCases.firstIndex(of: .foul))
        let win = try XCTUnwrap(NineBallChaseKind.allCases.firstIndex(of: .normalWin))
        try compare("nineBallLegacy", rules: rules, actions: [.nineBall(seat: 2, event: foul, payer: nil, next: nil)])
        try compare("nineBallV2", rules: rules, actions: [.nineBall(seat: 0, event: win, payer: nil, next: nil)])
        try compare("nineBallTournament", rules: rules, actions: Array(repeating: .nineBall(seat: 0, event: foul, payer: nil, next: nil), count: 3))
        let action: SpecialtyAction = .nineBall(seat: 3, event: win, payer: 2, next: nil)
        let snapshot = try compare("nineBallTransfer", rules: rules, actions: [action])
        let initial = try XCTUnwrap(fixture("nineBallTransfer")["seed"]?.objectValue)
        XCTAssertNotEqual(rules.revisionKey(snapshot, action: action), rules.revisionKey(initial, action: action))
    }
    func testRoomRecordReplaysCueAndBoxingOperations() throws {
        let tests: [(String, any SpecialtyRules, SpecialtyAction, String)] = [
            ("eightBall", CueRoomRules(game: "eight_ball"), .sport("rack", 0, 1), "eight_ball_rack"),
            ("snooker", CueRoomRules(game: "snooker"), .sport("pot", 0, 1), "snooker_pot"),
            ("nineBallTransfer", NineBallRoomRules(), .nineBall(seat: 3, event: 3, payer: 2, next: nil), "nine_ball_normal_win"),
            ("boxing", BoxingRoomRules(), .boxing(left: 9, right: 9), "boxing_round_end")
        ]
        for (fixtureName, rules, action, code) in tests {
            let seed = try XCTUnwrap(fixture(fixtureName)["seed"]?.objectValue)
            let at = 1_796_500_000_000
            var payload = try XCTUnwrap(rules.apply(action, to: seed, at: at))
            if rules.game == "boxing" {
                var settings = try XCTUnwrap(payload["settings"]?.objectValue)
                settings["actions"] = .array([])
                payload["settings"] = .object(settings)
            }
            let record = try XCTUnwrap(CoScoringRoomRecord.make(id: UUID(), gameType: rules.game,
                project: .init(codec: rules.codec, payload: .object(payload)), end: Date(timeIntervalSince1970: 1_796_500_005)))
            XCTAssertTrue(record.detailedActions?.contains(where: { $0.operationCode == code }) == true, fixtureName)
        }
    }

    func testCardRoomMatchesAndroidStateAndRecordRows() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/android-card-room-transitions.json")
        let fixtures = try JSONDecoder().decode(CoScoreJSON.self, from: Data(contentsOf: source))
        let cases: [(String, String, [SpecialtyAction])] = [
            ("doudizhu", "doudizhu", [.landlord(seat: 0, otherWinners: false, base: 2, multiplier: 1), .score(seat: 3, delta: 1)]),
            ("guandan", "guandan", [.sport("settle", 0, 2), .sport("settle", 0, 1), .sport("settle", 0, 1)]),
            ("guandanPass", "guandan", [.sport("settle", 0, 3)]),
            ("guandanStart", "guandan", [.sport("settle", 0, 2), .sport("settle", 1, 1)]),
            ("shengjiDealer", "shengji", [.sport("dealer", 0, 0), .sport("settle", 1, 0), .sport("settle", 0, 2)]),
            ("shengjiScore", "shengji", [.score(seat: 0, delta: 2), .score(seat: 0, delta: 2), .score(seat: 0, delta: -1)])
        ]
        for (key, game, actions) in cases {
            let rules = CardRoomRules(game: game)
            let fixture = try XCTUnwrap(fixtures[key])
            var state = try XCTUnwrap(fixture["seed"]?.objectValue)
            let steps = try XCTUnwrap(fixture["steps"]?.arrayValue)
            XCTAssertEqual(actions.count, steps.count)
            for (action, expected) in zip(actions, steps) {
                let at = try XCTUnwrap(expected["at"]?.roomInt)
                if action == .sport("settle", 1, 0) {
                    XCTAssertTrue(rules.project(state)?.controls.contains(where: { $0.action == action }) == true)
                }
                state = try XCTUnwrap(rules.apply(action, to: state, at: at), "\(key) \(action)")
                XCTAssertEqual(state["game"]?["state"], expected["state"], "\(key) \(action)")
                XCTAssertEqual(state["settings"], expected["settings"], "\(key) \(action)")
            }
        }
    }

}
