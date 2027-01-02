import RecordCore
import ScoreCore
import XCTest
@testable import jifen

@MainActor
final class NativeCueRoomTests: XCTestCase {
    private func fixture(_ name: String) throws -> CoScoreJSON {
        let source = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/android-cue-room-transitions.json")
        )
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
            // Legacy Android fixtures predate the list of balls already rewarded in this rack.
            // Modern encoders always send it. These actions must leave the list empty.
            if label.hasPrefix("nineBall"), var expected = expectedState.objectValue, expected["folkRewardedBalls"] == nil {
                expected["folkRewardedBalls"] = .array([])
                XCTAssertEqual(state, .object(expected), "\(label) \(action)")
            } else {
                XCTAssertEqual(state, expectedState, "\(label) \(action)")
            }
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

    func testSnookerDoublesDisplayKeepsSeatsAcrossShotsAndHandover() throws {
        var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue", maxSets: 3)
        setup.isSingles = false
        setup.team1Player1Name = "Red A"
        setup.team1Player2Name = "Red B"
        setup.team2Player1Name = "Blue A"
        setup.team2Player2Name = "Blue B"
        setup.snookerByShot = true
        setup.snookerRightSecond = true
        let adapter = NativeSpecialtyAdapter(CueRoomRules(game: "snooker"))
        let root = try XCTUnwrap(adapter.rules.seed(setup, at: 1))
        let seed = CoScoreProjectState(codec: adapter.rules.codec, payload: .object(root))
        let red = try XCTUnwrap(adapter.reduce(.sport("pot", 0, 1), project: seed, at: 2))
        let handover = try XCTUnwrap(adapter.reduce(.sport("handover", 0, 0), project: red, at: 3))
        for (project, shooter, waiting) in [(seed, 0, 3), (red, 1, 3), (handover, 3, 0)] {
            let state = try XCTUnwrap(adapter.display(project))
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
            let received = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
            for display in [state, received] {
                let roster = try XCTUnwrap(SnookerDisplayRoster(display))
                XCTAssertEqual(roster.names, ["Red A", "Red B", "Blue A", "Blue B"])
                XCTAssertEqual(roster.shooter, shooter)
                XCTAssertEqual(roster.waiting, waiting)
            }
        }
        var display = try XCTUnwrap(adapter.display(handover))
        display.sportState?["team0ScreenSide"] = .string("right")
        XCTAssertEqual(SnookerDisplayRoster(display)?.swapped, true)
        display.sportState?["snookerDoublesWaitingId"] = .integer(3)
        XCTAssertNil(SnookerDisplayRoster(display)?.waiting)
        display.sportState?["snookerDoublesPlayers"] = .strings(["A", "B"])
        XCTAssertNil(SnookerDisplayRoster(display))
    }

    func testSnookerFoulRedCountRoundTripsAndRejectsInvalidWire() throws {
        let rules = CueRoomRules(game: "snooker")
        let seed = rules.boardSeed(SnookerState.initial(maxFrames: 5), left: "A", right: "B",
                                   title: nil, startedAt: 100, actions: [])
        let intent = SnookerIntent.foul(pointsToOpponent: 5, switchTurn: false, redsPocketed: 2)
        let action = try XCTUnwrap(CueRoomRules.snookerAction(intent))
        let next = try XCTUnwrap(rules.apply(action, to: seed, at: 200))
        let projected = try XCTUnwrap(rules.project(next))
        XCTAssertEqual(projected.scores, [0, 5])
        XCTAssertEqual(projected.sport["redBallsRemaining"]?.intValue, 13)
        for count in [CoScoreJSON.number(1.5), .n(-1), .n(16), .string("3")] {
            XCTAssertNil(rules.apply(.snooker(.object(["kind": .string("Foul"), "pointsToOpponent": .n(5),
                "redsPocketed": count])), to: seed, at: 300))
        }
    }

    func testSnookerTurnFoulFrameAndResetMatchAndroid() throws {
        let rules = CueRoomRules(game: "snooker")
        let snapshot = try compare("snooker", rules: rules,
            actions: [.sport("pot", 0, 1), .sport("foul", 0, 5), .sport("settle", 1, 0), .sport("reset", 0, 0)])
        let actions = try roomSession(snapshot)["intentTimeline"]?.arrayValue
        XCTAssertEqual(actions?.count, 0)
        XCTAssertEqual(snapshot["labels"]?["resetRevision"]?.roomInt, 4)
    }

    func testNineBallSettlementReplaysAsFinishWithoutClaimingEarlyExit() throws {
        let rules = NineBallRoomRules()
        let seed = try XCTUnwrap(fixture("nineBallTransfer")["seed"]?.objectValue)
        let scored = try XCTUnwrap(rules.apply(.nineBallPenalty(seat: 2, amount: 2, receiver: "all",
            blackNine: false, name: nil), to: seed, at: 100))
        for (operation, early) in [("settle_match", false), ("finish", true)] {
            let final = try XCTUnwrap(rules.apply(.sport(operation, 0, 0), to: scored, at: 200))
            XCTAssertEqual(final["native"]?["labels"]?["manualEnd"], .bool(true))
            XCTAssertEqual(final["earlyFinishManually"], .bool(early))
            XCTAssertEqual(final["native"]?["session"]?["status"], .string("FINISHED"))
            XCTAssertEqual(rules.project(final)?.manualEnd, early)
            XCTAssertEqual(rules.project(final)?.scores, rules.project(scored)?.scores)
            XCTAssertNil(rules.apply(.sport(operation, 0, 0), to: final, at: 300))
        }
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

    private func nineBallRoot(intent: RoomFields, state: RoomFields) throws -> RoomFields {
        let seed = try XCTUnwrap(fixture("nineBallTransfer")["seed"]?.objectValue)
        var native = try XCTUnwrap(seed["native"]?.objectValue)
        var session = try XCTUnwrap(native["session"]?.objectValue)
        session["state"] = .object(state)
        session["version"] = .n(1)
        session["intentTimeline"] = .array([.object([
            "actorId": .string("co-scoring:1"),
            "at": .n(1_796_500_000_000),
            "intent": .object(intent)
        ])])
        native["session"] = .object(session)
        var root = seed
        root["native"] = .object(native)
        return root
    }

    private func nineBallPenaltyState(receiver: String = "all") throws -> RoomFields {
        let seed = try XCTUnwrap(fixture("nineBallTransfer")["seed"]?.objectValue)
        var state = try XCTUnwrap(seed["native"]?["session"]?["state"]?.objectValue)
        switch receiver {
        case "prev":
            state["playerPoints"] = .array([.n(-4), .n(0), .n(0), .n(4)])
            state["leftPoints"] = .n(-4)
            state["rightPoints"] = .n(0)
        case "opposite":
            state["playerPoints"] = .array([.n(-4), .n(0), .n(4), .n(0)])
            state["leftPoints"] = .n(-4)
            state["rightPoints"] = .n(0)
        default:
            state["playerPoints"] = .array([.n(-12), .n(4), .n(4), .n(4)])
            state["leftPoints"] = .n(-12)
            state["rightPoints"] = .n(4)
        }
        state["currentShooter"] = .n(1)
        var counts = try XCTUnwrap(state["playerCounts"]?.arrayValue)
        var seat0 = try XCTUnwrap(counts[0].arrayValue)
        seat0[5] = .n(1)
        counts[0] = .array(seat0)
        state["playerCounts"] = .array(counts)
        state["leftCounts"] = .array(seat0)
        return state
    }

    private func nineBallPenaltyIntent(receiver: String = "all", blackNine: Bool = false) -> RoomFields {
        [
            "type": .string("chase_transfer"),
            "kind": .string("ChaseTransfer"),
            "eventKind": .string("foul"),
            "side": .string("left"),
            "playerIndex": .n(0),
            "expectedRoundNumber": .n(1),
            "expectedBreakerPlayer": .n(2),
            "penaltyAmount": .n(4),
            "penaltyReceiver": .string(receiver),
            "blackNine": .bool(blackNine),
            "penaltyName": .string("four-foul")
        ]
    }

    func testSnookerRoomReplaysHarmonyOSSpecialPotWires() throws {
        let rules = CueRoomRules(game: "snooker")
        let at = 1_796_500_000_000
        var extraRed = try XCTUnwrap(fixture("snooker")["seed"]?.objectValue)
        extraRed = try XCTUnwrap(rules.apply(.snooker(.object([
            "type": .string("pot_ball"), "kind": .string("PotBall"), "points": .n(1)
        ])), to: extraRed, at: at))
        extraRed = try XCTUnwrap(rules.apply(.snooker(.object([
            "type": .string("pot_ball"), "kind": .string("PotBall"), "points": .n(1), "special": .string("extraRed")
        ])), to: extraRed, at: at + 1))
        var projection = try XCTUnwrap(rules.project(extraRed))
        XCTAssertEqual(projection.scores, [2, 0])
        XCTAssertEqual(projection.sport["redBallsRemaining"]?.intValue, 13)
        XCTAssertEqual(projection.sport["nextBallStage"]?.intValue, 1)
        extraRed = try XCTUnwrap(rules.apply(.sport("pot", 0, 7), to: extraRed, at: at + 2))
        projection = try XCTUnwrap(rules.project(extraRed))
        XCTAssertEqual(projection.scores, [9, 0])
        XCTAssertEqual(projection.sport["redBallsRemaining"]?.intValue, 13)
        XCTAssertEqual(projection.sport["nextBallStage"]?.intValue, 0)
        XCTAssertFalse(rules.timelineUnreadable(extraRed))
        let actions = rules.recordActions(extraRed)
        XCTAssertEqual(actions.map(\.operationCode), ["snooker_pot", "snooker_pot", "snooker_pot"])

        var free = try XCTUnwrap(fixture("snooker")["seed"]?.objectValue)
        free = try XCTUnwrap(rules.apply(.snooker(.object([
            "type": .string("pot_ball"), "kind": .string("PotBall"), "points": .n(1), "special": .string("free")
        ])), to: free, at: at))
        projection = try XCTUnwrap(rules.project(free))
        XCTAssertEqual(projection.scores, [1, 0])
        XCTAssertEqual(projection.sport["redBallsRemaining"]?.intValue, 15)
        XCTAssertEqual(projection.sport["nextBallStage"]?.intValue, 1)
        free = try XCTUnwrap(rules.apply(.sport("pot", 0, 7), to: free, at: at + 1))
        projection = try XCTUnwrap(rules.project(free))
        XCTAssertEqual(projection.scores, [8, 0])
        XCTAssertEqual(projection.sport["redBallsRemaining"]?.intValue, 15)
        XCTAssertEqual(projection.sport["nextBallStage"]?.intValue, 0)
        XCTAssertFalse(rules.timelineUnreadable(free))
    }

    func testSnookerRoomUndoUsesVersionAndNeverDropsOthersNewCommit() throws {
        let rules = CueRoomRules(game: "snooker")
        let at = 1_796_500_000_000
        var root = try XCTUnwrap(fixture("snooker")["seed"]?.objectValue)
        root = try XCTUnwrap(rules.apply(.sport("pot", 0, 1), to: root, at: at))
        root = try XCTUnwrap(rules.apply(.sport("pot", 0, 7), to: root, at: at + 1))
        let beforeUndo = try XCTUnwrap(rules.project(root))
        XCTAssertEqual(beforeUndo.scores, [8, 0])
        let version = try XCTUnwrap(root["session"]?["version"]?.roomInt)
        let undoAction = SpecialtyAction.snookerUndo(expectedVersion: version)
        XCTAssertEqual(rules.revisionKey(root, action: undoAction), .n(version))
        let undone = try XCTUnwrap(rules.apply(undoAction, to: root, at: at + 2))
        let afterUndo = try XCTUnwrap(rules.project(undone))
        XCTAssertEqual(afterUndo.scores, [1, 0])
        XCTAssertEqual(undone["session"]?["version"]?.roomInt, version + 1)
        XCTAssertEqual(undone["session"]?["intentTimeline"]?.arrayValue?.count, 1)
        let undoneState = try XCTUnwrap(rules.snookerMatch(undone))
        XCTAssertEqual(undoneState.leftScore, 1)
        XCTAssertEqual(undoneState.nextBallStage, .color)
        XCTAssertEqual(undoneState.redBallsRemaining, 14)
        XCTAssertFalse(rules.timelineUnreadable(undone))

        // A stale undo (another device already submitted at a newer version)
        // must be rejected instead of removing that newer commit.
        let newer = try XCTUnwrap(rules.apply(.sport("pot", 0, 1), to: root, at: at + 3))
        XCTAssertNil(rules.apply(undoAction, to: newer, at: at + 4))
        XCTAssertNotEqual(rules.revisionKey(newer, action: undoAction), rules.revisionKey(root, action: undoAction))
        XCTAssertEqual(rules.project(newer)?.scores, [9, 0])

        // Reloading the undone room still matches its replayed timeline.
        let restored = try XCTUnwrap(rules.apply(.sport("handover", 0, 0), to: undone, at: at + 5))
        XCTAssertFalse(rules.timelineUnreadable(restored))
    }

    func testNineBallRoomReplaysHarmonyOSPenaltyTransfer() throws {
        let rules = NineBallRoomRules()
        let root = try nineBallRoot(intent: nineBallPenaltyIntent(), state: try nineBallPenaltyState())
        let projection = try XCTUnwrap(rules.project(root))
        XCTAssertEqual(projection.scores, [-12, 4, 4, 4])
        XCTAssertEqual(projection.sport["chaseCurrentShooter"]?.intValue, 1)
        XCTAssertFalse(rules.timelineUnreadable(root))
        let actions = rules.recordActions(root)
        XCTAssertEqual(actions.count, 1)
        XCTAssertEqual(actions.first?.type, .foul)
        XCTAssertEqual(actions.first?.scoreChange, -12)
        XCTAssertEqual(actions.first?.scores, [-12, 4])
        let foul = try XCTUnwrap(actions.first)
        XCTAssertEqual(foul.nineBallPayload["chasePenaltyName"] as? String, "four-foul")
        XCTAssertEqual(foul.nineBallDeltas, [-12, 4, 4, 4])
        XCTAssertEqual(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
            operationCode: foul.operationCode, summary: foul.summary, payload: foul.operationPayload), "four-foul")
        XCTAssertEqual(actions.first?.participants.map(\.score), [-12, 4, 4, 4])
    }

    func testNineBallRoomPenaltyReceiversAndRackCompaction() throws {
        let rules = NineBallRoomRules()
        for (receiver, expected) in [("prev", [-4, 0, 0, 4]), ("opposite", [-4, 0, 4, 0])] {
            let root = try nineBallRoot(intent: nineBallPenaltyIntent(receiver: receiver), state: try nineBallPenaltyState(receiver: receiver))
            XCTAssertFalse(rules.timelineUnreadable(root))
            XCTAssertEqual(rules.project(root)?.scores, expected)
            XCTAssertEqual(rules.recordActions(root).first?.participants.map(\.score), expected)
        }

        var root = try nineBallRoot(intent: nineBallPenaltyIntent(), state: try nineBallPenaltyState())
        let start = 1_796_500_000_000
        for index in 0..<256 {
            root = try XCTUnwrap(rules.apply(.score(seat: 0, delta: 1), to: root, at: start + index + 1))
        }
        let session = try XCTUnwrap(root["native"]?["session"])
        XCTAssertEqual(session["version"]?.roomInt, 257)
        let timeline = try XCTUnwrap(session["intentTimeline"]?.arrayValue)
        XCTAssertEqual(timeline.count, 256)
        XCTAssertEqual(timeline.first?["intent"]?["kind"]?.stringValue, "DeltaTotal")
        XCTAssertEqual(session["replaySeedState"]?["playerPoints"], .array([.n(-12), .n(4), .n(4), .n(4)]))
        XCTAssertFalse(rules.timelineUnreadable(root))
        let replayActions = rules.recordActions(root)
        XCTAssertEqual(replayActions.count, 256)
        XCTAssertEqual(replayActions.last?.scores, [244, 4])
        XCTAssertEqual(rules.project(root)?.scores, [244, 4, 4, 4])
    }

    func testNineBallRoomHandoffDistinguishesDirectAndInterruptedWin() throws {
        let rules = NineBallRoomRules()
        let setup = SportsSetupResult(team1Name: "A", team2Name: "B",
            nineBallNormalWin: 4, nineBallRuleFamily: "folk", nineBallHandoffEnabled: true,
            nineBallHandoffDoubleEnabled: true, nineBallRuleVersion: 3,
            playerCount: 3, playerNames: ["A", "B", "C"])
        let seed = try XCTUnwrap(rules.seed(setup, at: 100))
        let handoff = try XCTUnwrap(NineBallChaseKind.allCases.firstIndex(of: .handoff))
        let win = try XCTUnwrap(NineBallChaseKind.allCases.firstIndex(of: .normalWin))
        let active = try XCTUnwrap(rules.apply(.nineBall(seat: 0, event: handoff, payer: nil, next: 1), to: seed, at: 101))
        let direct = SpecialtyAction.nineBall(seat: 1, event: win, payer: 2, next: nil)
        XCTAssertNotEqual(rules.revisionKey(seed, action: direct), rules.revisionKey(active, action: direct))
        for (action, expected) in [(direct, [-8, 8, 0]),
            (.nineBall(seat: 1, event: win, payer: 2, next: nil, interrupted: true), [0, 4, -4])] {
            let final = try XCTUnwrap(rules.apply(action, to: active, at: 102))
            XCTAssertEqual(rules.project(final)?.scores, expected)
            XCTAssertFalse(rules.timelineUnreadable(final))
            XCTAssertEqual(rules.recordActions(final).last?.participants.map(\.score), expected)
        }
    }

    func testNineBallRoomRecordRestoresRuleSettingsAndPendingHandoff() throws {
        let rules = NineBallRoomRules()
        let setup = SportsSetupResult(team1Name: "A", team2Name: "B",
            nineBallNormalWin: 4, nineBallRuleFamily: "folk", nineBallHandoffEnabled: true,
            nineBallHandoffDoubleEnabled: true, nineBallRuleVersion: 3,
            playerCount: 3, playerNames: ["A", "B", "C"])
        let seed = try XCTUnwrap(rules.seed(setup, at: 100))
        let handoff = try XCTUnwrap(NineBallChaseKind.allCases.firstIndex(of: .handoff))
        let active = try XCTUnwrap(rules.apply(.nineBall(seat: 2, event: handoff, payer: nil, next: 1), to: seed, at: 101))
        let record = try savedNineBallRoomRecord(active)
        XCTAssertEqual(record.extraData?["chaseRuleVersion"]?.value as? Int, 3)
        XCTAssertEqual(record.extraData?["chasePendingHandoffFrom"]?.value as? Int, 2)
        XCTAssertEqual(record.extraData?["chasePendingHandoffTo"]?.value as? Int, 1)
        XCTAssertEqual(record.extraData?["chasePendingHandoffRound"]?.value as? Int, 1)
        XCTAssertEqual(record.projectConfiguration?["nineBallHandoffDoubleEnabled"]?.value as? Bool, true)
        let again = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(again.nineBallNormalWin, 4)
        XCTAssertEqual(again.nineBallHandoffDoubleEnabled, true)
        XCTAssertEqual(again.nineBallHandoffEnabled, true)
        XCTAssertEqual(again.nineBallRuleVersion, 3)
        XCTAssertEqual(again.playerCount, 3)
        let next = try XCTUnwrap(rules.seed(again, at: 200))
        XCTAssertNil(rules.match(next)?.pendingHandoffFrom)
        let detail = try XCTUnwrap(NineBallChaseRecordViewData.build(record))
        XCTAssertEqual(detail.scenario, .folkScore)
        let event = try XCTUnwrap(detail.racks.first?.events.first)
        XCTAssertEqual(event.kind, "handoff")
        XCTAssertEqual(event.actor, 2)
        XCTAssertEqual(event.to, 1)
    }

    func testNineBallRoomRecordRetainsOrdinaryAndDoubledTransferDetails() throws {
        let rules = NineBallRoomRules()
        let setup = SportsSetupResult(team1Name: "A", team2Name: "B",
            nineBallNormalWin: 4, nineBallRuleFamily: "folk", nineBallHandoffEnabled: true,
            nineBallHandoffDoubleEnabled: true, nineBallRuleVersion: 3,
            playerCount: 3, playerNames: ["A", "B", "C"])
        let seed = try XCTUnwrap(rules.seed(setup, at: 100))
        let handoff = try XCTUnwrap(NineBallChaseKind.allCases.firstIndex(of: .handoff))
        let win = try XCTUnwrap(NineBallChaseKind.allCases.firstIndex(of: .normalWin))
        let active = try XCTUnwrap(rules.apply(.nineBall(seat: 0, event: handoff, payer: nil, next: 2), to: seed, at: 101))
        for interrupted in [true, false] {
            let final = try XCTUnwrap(rules.apply(.nineBall(seat: 2, event: win, payer: 1, next: nil,
                interrupted: interrupted), to: active, at: 102))
            let record = try savedNineBallRoomRecord(final)
            XCTAssertNil(record.extraData?["chasePendingHandoffFrom"]?.value as? Int)
            let detail = try XCTUnwrap(NineBallChaseRecordViewData.build(record))
            XCTAssertEqual(detail.racks.map(\.number), [1])
            let rack = try XCTUnwrap(detail.racks.first)
            XCTAssertEqual(rack.events.map(\.kind), ["handoff", "normal_win"])
            let event = try XCTUnwrap(rack.win)
            XCTAssertEqual(event.actor, 2)
            XCTAssertEqual(event.doubled, !interrupted)
            XCTAssertEqual(event.payers, interrupted ? [1] : [0])
            XCTAssertEqual(event.delta, interrupted ? [0, -4, 4] : [-8, 0, 8])
            XCTAssertEqual(record.detailedActions?.last?.scoreChange, interrupted ? 4 : 8)
        }
    }

    func testLegacyRoomRecordReadsBareCodesAndZeroBasedParticipantSnapshots() throws {
        let rules = NineBallRoomRules()
        let seed = try XCTUnwrap(fixture("nineBallTransfer")["seed"]?.objectValue)
        var record = try savedNineBallRoomRecord(seed)
        record.extraData = nil
        record.projectConfiguration = ["playerCount": AnyCodable(3)]
        let scores = [-4, 0, 4]
        let participants = scores.enumerated().map {
            ParticipantScoreSnapshot(id: "player_\($0.offset)", name: "P\($0.offset)", score: $0.element, role: "player")
        }
        record.detailedActions = [
            .init(type: .stateChanged, scores: [0, 0], roundNumber: 1, operationCode: "nine_ball_handoff"),
            .init(type: .scoreChanged, scores: [-4, 0], roundNumber: 3, scoreChange: 4,
                  participants: participants, operationCode: "nine_ball_normal_win")
        ]
        let detail = try XCTUnwrap(NineBallChaseRecordViewData.build(record))
        XCTAssertEqual(detail.timeline.map(\.kind), ["handoff", "normal_win"])
        XCTAssertEqual(detail.timeline.last?.actor, 2)
        XCTAssertEqual(detail.timeline.last?.payers, [0])
        XCTAssertEqual(detail.timeline.last?.delta, scores)
        XCTAssertEqual(ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
            operationCode: "nine_ball_foul", summary: nil, payload: "four-foul"), "four-foul")
    }

    private func savedNineBallRoomRecord(_ root: RoomFields) throws -> ScoreboardRecord {
        let rules = NineBallRoomRules()
        let record = try XCTUnwrap(CoScoringRoomRecord.make(id: UUID(), gameType: rules.game,
            project: .init(codec: rules.codec, payload: .object(root)), end: Date(timeIntervalSince1970: 1)))
        return try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
    }

    func testNineBallRoomPenaltyRulesSeedReadWriteAndRecord() throws {
        let rules = NineBallRoomRules()
        let penaltyRules = NineBallPenaltyRules(enabled: true, black: true, link: .win, value: 4, receiver: .all)
        let setup = SportsSetupResult(
            team1Name: "A", team2Name: "B",
            nineBallBigGold: 10, nineBallSmallGold: 7, nineBallGoldenNine: 4, nineBallNormalWin: 5,
            nineBallBallInHand: 1, nineBallFoul: 1, nineBallBreakerPlayer: 0,
            nineBallSmallGoldAllPay: false, nineBallGoldRetainsBreak: true,
            nineBallFolkBreakRule: "winner", nineBallRuleFamily: "folk", nineBallPointScheme: "14710",
            nineBallHandoffEnabled: true, nineBallThirdFoul: 2, nineBallBreakRule: "winner", nineBallTotalRacks: 10,
            nineBallPenaltyRules: penaltyRules,
            nineBallRuleVersion: 3, playerCount: 4, playerNames: ["A", "B", "C", "D"]
        )
        var root = try XCTUnwrap(rules.seed(setup, at: 1_796_500_000_000))
        XCTAssertEqual(rules.penaltyRules(root), penaltyRules)
        XCTAssertTrue(rules.canBlackNine(root, player: 0))
        XCTAssertFalse(rules.canBlackNine(root, player: 1))
        XCTAssertFalse(rules.timelineUnreadable(root))

        // A non-breaker may commit black gold. The point recipient may differ
        // from the next breaker, even under winner-breaks.
        let ended = try XCTUnwrap(rules.apply(.nineBallPenalty(
            seat: 1, amount: 4, receiver: "prev", blackNine: false, name: "黑金", blackGold: true, endRack: true
        ), to: root, at: 1_796_500_000_010))
        XCTAssertFalse(rules.timelineUnreadable(ended))
        XCTAssertEqual(rules.project(ended)?.scores, [4, -4, 0, 0])
        XCTAssertTrue(rules.canBlackNine(ended, player: 2))
        XCTAssertFalse(rules.canBlackNine(ended, player: 1))
        let foul = try XCTUnwrap(rules.recordActions(ended).last)
        XCTAssertEqual(foul.nineBallPayload["chasePenaltyName"] as? String, "黑金")
        XCTAssertEqual(foul.nineBallPayload["chaseEndsRound"] as? Bool, true)
        XCTAssertEqual(foul.nineBallPayload["nextBreaker"] as? Int, 2)
        XCTAssertNil(rules.apply(.nineBallPenalty(seat: 0, amount: 4, receiver: "next", blackNine: true,
                                                 name: nil, blackGold: true), to: root, at: 1_796_500_000_011))
        XCTAssertNil(rules.apply(.nineBallPenalty(seat: 0, amount: 4, receiver: "next", blackNine: false,
                                                 name: nil, endRack: true), to: root, at: 1_796_500_000_012))
        XCTAssertNil(rules.apply(.nineBallPenalty(seat: 1, amount: 0, receiver: "next", blackNine: false,
                                                 name: nil, blackGold: true), to: root, at: 1_796_500_000_013))

        XCTAssertNil(rules.apply(.nineBallPenalty(seat: 1, amount: 5, receiver: "all", blackNine: true, name: "黑金九"),
                                 to: root, at: 1_796_500_000_100))
        root = try XCTUnwrap(rules.apply(.nineBallPenalty(seat: 0, amount: 5, receiver: "all", blackNine: true, name: "黑金九"),
                                         to: root, at: 1_796_500_000_101))
        XCTAssertFalse(rules.timelineUnreadable(root))
        XCTAssertEqual(rules.project(root)?.scores, [-15, 5, 5, 5])
        XCTAssertEqual(rules.recordActions(root).last?.type, .foul)
        XCTAssertEqual(rules.recordActions(root).last?.nineBallPayload["chasePenaltyName"] as? String, "黑金九")
        XCTAssertFalse(rules.canBlackNine(root, player: 0))

        root = try XCTUnwrap(rules.apply(.nineBallPenalty(seat: 0, amount: 2, receiver: "next", blackNine: false, name: "延迟"),
                                         to: root, at: 1_796_500_000_102))
        XCTAssertEqual(rules.project(root)?.scores, [-17, 7, 5, 5])
        XCTAssertEqual(rules.recordActions(root).last?.nineBallPayload["chasePenaltyName"] as? String, "延迟")
        let record = try savedNineBallRoomRecord(root)
        XCTAssertEqual(ScoreboardRecordConfiguration.setup(from: record).nineBallPenaltyRules, penaltyRules)
        XCTAssertEqual(rules.penaltyRules(root), penaltyRules)
        let projectedRules = NineBallPenaltyRules.decode(
            jsonString: rules.project(root)?.sport["chasePenaltyRules"]?.stringValue
        )
        XCTAssertEqual(projectedRules, penaltyRules)
    }

    func testNineBallRoomCaptureBlocksBlackNineForCurrentRackChaseActionAndResetClearsIt() throws {
        let rules = NineBallRoomRules()
        let penaltyRules = NineBallPenaltyRules(enabled: true, black: true, link: .win, value: 4, receiver: .all)
        let setup = SportsSetupResult(
            team1Name: "A", team2Name: "B",
            nineBallBigGold: 10, nineBallSmallGold: 7, nineBallGoldenNine: 4, nineBallNormalWin: 5,
            nineBallBallInHand: 1, nineBallFoul: 1, nineBallBreakerPlayer: 0,
            nineBallSmallGoldAllPay: false, nineBallGoldRetainsBreak: true,
            nineBallFolkBreakRule: "winner", nineBallRuleFamily: "folk", nineBallPointScheme: "14710",
            nineBallHandoffEnabled: true, nineBallThirdFoul: 2, nineBallBreakRule: "winner", nineBallTotalRacks: 10,
            nineBallPenaltyRules: penaltyRules,
            nineBallRuleVersion: 3, playerCount: 4, playerNames: ["A", "B", "C", "D"]
        )
        let seed = try XCTUnwrap(rules.seed(setup, at: 1_796_500_000_000))
        let state = try XCTUnwrap(rules.match(seed))
        func row(_ code: String, round: Int?) -> CoScoreJSON {
            var value: RoomFields = ["actionType": .string("SCORE_CHANGE"), "description": .string(code)]
            if let round { value["roundNumber"] = .n(round) }
            return .object(value)
        }
        // A shot-only row or a breaker edit is not a chase action.
        let shotOnly = try XCTUnwrap(rules.boardSeed(state, playerNames: ["A", "B", "C", "D"], startedAt: 1_796_500_000_001,
            actions: [row("nine_ball_shot_pot", round: 1), row("nine_ball_breaker_changed", round: 1)]))
        XCTAssertTrue(rules.canBlackNine(shotOnly, player: 0))
        // The last chase action in the current rack keeps black nine blocked after capture.
        let blocked = try XCTUnwrap(rules.boardSeed(state, playerNames: ["A", "B", "C", "D"], startedAt: 1_796_500_000_002,
            actions: [row("nine_ball_transfer_foul", round: 1), row("nine_ball_shot_pot", round: 1)]))
        XCTAssertFalse(rules.canBlackNine(blocked, player: 0))
        XCTAssertFalse(rules.canBlackNine(blocked, player: 1))
        XCTAssertEqual(NineBallRoomRules.blockedBlackNineRack([row("nine_ball_transfer_foul", round: 1)], round: 1), 1)
        // A chase action from an earlier rack (roundNumber differs from the captured rack) does not block it.
        XCTAssertNil(NineBallRoomRules.blockedBlackNineRack([row("nine_ball_transfer_normal_win", round: 1)], round: 2))
        let otherRack = try XCTUnwrap(rules.boardSeed(state, playerNames: ["A", "B", "C", "D"], startedAt: 1_796_500_000_003,
            actions: [row("nine_ball_transfer_normal_win", round: 1), row("nine_ball_penalty_foul", round: 2)]))
        XCTAssertTrue(rules.canBlackNine(otherRack, player: 0))
        XCTAssertNil(otherRack["native"]?.objectValue?["labels"]?.objectValue?["blockedBlackNineRack"])
        XCTAssertFalse(rules.timelineUnreadable(blocked))
        // Reset drops the captured label with the old rack window.
        let reset = try XCTUnwrap(rules.apply(.sport("reset", 0, 0), to: blocked, at: 1_796_500_000_005))
        XCTAssertTrue(rules.canBlackNine(reset, player: 0))
        XCTAssertNil(reset["native"]?.objectValue?["labels"]?.objectValue?["blockedBlackNineRack"])
        XCTAssertEqual(rules.project(reset)?.scores, [0, 0, 0, 0])
    }

    func testNineBallRoomBlackNineIgnoresNonChaseTimelineAndReplaysRackEndingPenalty() throws {
        let rules = NineBallRoomRules()
        let penaltyRules = NineBallPenaltyRules(enabled: true, black: true, link: .win, value: 4, receiver: .all)
        let setup = SportsSetupResult(team1Name: "A", team2Name: "B",
            nineBallRuleFamily: "folk", nineBallPenaltyRules: penaltyRules,
            nineBallRuleVersion: 3, playerCount: 4, playerNames: ["A", "B", "C", "D"])
        let seed = try XCTUnwrap(rules.seed(setup, at: 100))
        let broke = try XCTUnwrap(rules.apply(.sport("breaker", 1, 0), to: seed, at: 101))
        // HarmonyOS ignores SetBreaker's generated intent kind and falls back to labels.
        XCTAssertTrue(rules.canBlackNine(broke, player: 1))
        let adjusted = try XCTUnwrap(rules.apply(.score(seat: 0, delta: 1), to: broke, at: 102))
        XCTAssertTrue(rules.canBlackNine(adjusted, player: 1))
        let ended = try XCTUnwrap(rules.apply(.nineBallPenalty(
            seat: 1, amount: 4, receiver: "all", blackNine: true, name: "黑九", blackGold: false, endRack: true
        ), to: adjusted, at: 103))
        XCTAssertEqual(rules.project(ended)?.scores, [5, -12, 4, 4])
        XCTAssertTrue(rules.canBlackNine(ended, player: 2))
        XCTAssertEqual(rules.project(ended)?.sport["chaseRoundNumber"]?.intValue, 2)
        // Round-trip the room snapshot like a reconnect and replay its record.
        let data = try JSONEncoder().encode(CoScoreJSON.object(ended))
        let restored = try XCTUnwrap(try JSONDecoder().decode(CoScoreJSON.self, from: data).objectValue)
        XCTAssertFalse(rules.timelineUnreadable(restored))
        XCTAssertTrue(rules.canBlackNine(restored, player: 2))
        let action = try XCTUnwrap(rules.recordActions(restored).last)
        XCTAssertEqual(action.nineBallPayload["chasePenaltyName"] as? String, "黑九")
        XCTAssertEqual(action.nineBallPayload["chaseEndsRound"] as? Bool, true)
        XCTAssertEqual(action.nineBallPayload["nextBreaker"] as? Int, 2)
        XCTAssertEqual(action.roundNumber, 1)
        // A breaker edit after the rack-ending penalty still replays the chase event.
        let rebroken = try XCTUnwrap(rules.apply(.sport("breaker", 3, 0), to: restored, at: 104))
        XCTAssertTrue(rules.canBlackNine(rebroken, player: 3))
        XCTAssertFalse(rules.timelineUnreadable(rebroken))
        let win = try XCTUnwrap(NineBallChaseKind.allCases.firstIndex(of: .normalWin))
        let won = try XCTUnwrap(rules.apply(.nineBall(seat: 3, event: win, payer: nil, next: nil), to: rebroken, at: 105))
        XCTAssertEqual(rules.project(won)?.sport["chaseRoundNumber"]?.intValue, 3)
        XCTAssertFalse(rules.timelineUnreadable(won))
    }

    func testNineBallRoomCaptureStripsShotTableAndKeepsPenaltyReplayScoreOnly() throws {
        let rules = NineBallRoomRules()
        let penaltyRules = NineBallPenaltyRules(enabled: true, black: true, link: .win, value: 4, receiver: .all)
        var local = NineBallChaseState.initial(
            config: NineBallChaseConfig(penaltyRules: penaltyRules, shotBallCount: 9),
            playerCount: 4, playerNames: ["A", "B", "C", "D"], ruleVersion: 3, breakerPlayer: 0
        )
        XCTAssertNotNil(local.table)
        local.table?.shots = 1
        let root = try XCTUnwrap(rules.boardSeed(local, playerNames: ["A", "B", "C", "D"],
            startedAt: 100, actions: []))
        let matched = try XCTUnwrap(rules.match(root))
        XCTAssertNil(matched.table)
        XCTAssertNil(matched.config.shotBallCount)
        guard let session = root["native"]?["session"] else { return XCTFail("missing session") }
        XCTAssertNil(session["state"]?["table"])
        XCTAssertNil(session["replaySeedState"]?["table"])

        // Legacy/peer snapshots carrying a table must still stay score-only.
        var legacy = root
        var native = try XCTUnwrap(legacy["native"]?.objectValue)
        var body = try XCTUnwrap(native["session"]?.objectValue)
        let table = try XCTUnwrap(RoomSessionEnvelope.encode(NineBallShotTable.start(9)!))
        for key in ["state", "replaySeedState"] {
            var state = try XCTUnwrap(body[key]?.objectValue)
            state["table"] = .object(table)
            if var config = state["config"]?.objectValue {
                config["shotBallCount"] = .n(9)
                state["config"] = .object(config)
            }
            body[key] = .object(state)
        }
        native["session"] = .object(body)
        legacy["native"] = .object(native)
        XCTAssertNil(rules.match(legacy)?.table)
        XCTAssertFalse(rules.timelineUnreadable(legacy))

        let ended = try XCTUnwrap(rules.apply(.nineBallPenalty(
            seat: 0, amount: 4, receiver: "all", blackNine: true, name: "黑九", blackGold: false, endRack: true
        ), to: legacy, at: 101))
        XCTAssertEqual(rules.project(ended)?.scores, [-12, 4, 4, 4])
        XCTAssertEqual(rules.project(ended)?.sport["chaseRoundNumber"]?.intValue, 2)
        XCTAssertFalse(rules.timelineUnreadable(ended))
        let foul = try XCTUnwrap(rules.recordActions(ended).last)
        XCTAssertEqual(foul.nineBallPayload["chaseEndsRound"] as? Bool, true)
        XCTAssertEqual(foul.type, .foul)
        XCTAssertEqual(foul.operationCode, "nine_ball_foul")
        XCTAssertNil(ended["native"]?["session"]?["state"]?["table"])
    }

    func testNineBallRoomPenaltyRejectsTournamentFamilyGoldButKeepsNormalPenalty() throws {
        let rules = NineBallRoomRules()
        let penaltyRules = NineBallPenaltyRules(enabled: true, black: true, link: .win, value: 4, receiver: .all)
        let state = NineBallChaseState.initial(
            config: NineBallChaseConfig(ruleFamily: .tournament, penaltyRules: penaltyRules),
            playerCount: 2, playerNames: ["A", "B"], ruleVersion: 2, breakerPlayer: 0
        )
        let root = try XCTUnwrap(rules.boardSeed(state, playerNames: ["A", "B"], startedAt: 100, actions: []))
        XCTAssertNil(rules.apply(.nineBallPenalty(seat: 0, amount: 4, receiver: "next", blackNine: false,
                                                 name: nil, blackGold: true), to: root, at: 101))
        let normal = try XCTUnwrap(rules.apply(.nineBallPenalty(seat: 0, amount: 2, receiver: "next",
                                                               blackNine: false, name: "犯规"),
                                              to: root, at: 102))
        XCTAssertEqual(rules.project(normal)?.scores, [-2, 2])
    }

    func testUnreadableRoomTimelineBlocksWritesAndKeepsSnapshotReadable() throws {
        let rules = NineBallRoomRules()
        var badIntent = nineBallPenaltyIntent()
        badIntent["penaltyReceiver"] = .string("bogus")
        let root = try nineBallRoot(intent: badIntent, state: try nineBallPenaltyState())
        XCTAssertTrue(rules.timelineUnreadable(root))
        XCTAssertNotNil(rules.project(root))
        XCTAssertTrue(rules.recordActions(root).isEmpty)
        let adapter = try XCTUnwrap(NativeSpecialtyRoomCatalog.adapter(for: "nine_ball"))
        let project = CoScoreProjectState(codec: rules.codec, payload: .object(root))
        XCTAssertTrue(adapter.accepts(project))
        XCTAssertNil(adapter.reduce(.score(seat: 0, delta: 1), project: project, at: 1_796_500_000_000))

        let validRoot = try nineBallRoot(intent: nineBallPenaltyIntent(), state: try nineBallPenaltyState())
        let validProject = CoScoreProjectState(codec: rules.codec, payload: .object(validRoot))
        let next = try XCTUnwrap(adapter.reduce(.score(seat: 0, delta: 1), project: validProject, at: 1_796_500_000_000))
        XCTAssertEqual(rules.project(try XCTUnwrap(adapter.data(next)))?.scores, [-11, 4, 4, 4])
    }

    func testCardRoomMatchesAndroidStateAndRecordRows() throws {
        let source = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/android-card-room-transitions.json")
        )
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
                // 3.6 card rooms keep the settled round LIVE until next_game/finish;
                // a round winner blocks further scoring until the host chooses.
                if rules.pendingWinner(state) != nil, key == "shengjiScore" {
                    XCTAssertNil(rules.apply(action, to: state, at: at), "\(key) \(action)")
                    continue
                }
                state = try XCTUnwrap(rules.apply(action, to: state, at: at), "\(key) \(action)")
                XCTAssertEqual(state["game"]?["state"], expected["state"], "\(key) \(action)")
                var actualSettings = try XCTUnwrap(state["settings"]?.objectValue)
                var expectedSettings = try XCTUnwrap(expected["settings"]?.objectValue)
                if game == "guandan" || game == "shengji" {
                    XCTAssertEqual(state["game"]?["status"], .string("LIVE"), "\(key) \(action)")
                    XCTAssertEqual(actualSettings["finishedAt"], .number(0), "\(key) \(action)")
                    expectedSettings["finishedAt"] = .number(0)
                }
                XCTAssertEqual(CoScoreJSON.object(actualSettings), CoScoreJSON.object(expectedSettings), "\(key) \(action)")
                if game == "guandan" || game == "shengji", rules.pendingWinner(state) != nil {
                    let projection = try XCTUnwrap(rules.project(state))
                    XCTAssertFalse(projection.finished, "\(key) \(action)")
                    XCTAssertTrue(projection.controls.contains(where: { $0.action == .sport("next_game", 0, 0) }),
                                  "\(key) \(action)")
                    XCTAssertTrue(projection.controls.contains(where: { $0.action == .sport("finish", 0, 0) }),
                                  "\(key) \(action)")
                }
            }
        }
    }

    func testCardRoomSeriesAwaitsNextGameOrFinish() throws {
        let source = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/android-card-room-transitions.json")
        )
        let fixtures = try JSONDecoder().decode(CoScoreJSON.self, from: Data(contentsOf: source))
        let rules = CardRoomRules(game: "guandan")
        let seed = try XCTUnwrap(fixtures["guandanPass"]?["seed"]?.objectValue)
        let settled = try XCTUnwrap(rules.apply(.sport("settle", 0, 3), to: seed, at: 140))
        XCTAssertEqual(settled["game"]?["status"], .string("LIVE"))
        XCTAssertEqual(settled["settings"]?["finishedAt"], .number(0))
        XCTAssertNil(RoomCardProgress.read(settled)?.cardRounds)
        let settledProjection = try XCTUnwrap(rules.project(settled))
        XCTAssertFalse(settledProjection.finished)
        XCTAssertTrue(settledProjection.controls.contains(where: { $0.action == .sport("next_game", 0, 0) }))
        XCTAssertTrue(settledProjection.controls.contains(where: { $0.action == .sport("finish", 0, 0) }))

        let next = try XCTUnwrap(rules.apply(.sport("next_game", 0, 0), to: settled, at: 150))
        XCTAssertEqual(next["game"]?["status"], .string("LIVE"))
        XCTAssertEqual(next["settings"]?["finishedAt"], .number(0))
        XCTAssertEqual(RoomCardProgress.read(next)?.cardRounds?.count, 1)
        let nextProjection = try XCTUnwrap(rules.project(next))
        XCTAssertFalse(nextProjection.finished)
        XCTAssertEqual(nextProjection.sport["currentSet"], .integer(2))
        XCTAssertEqual(nextProjection.sets, [1, 0])
        let played = try XCTUnwrap(rules.apply(.sport("settle", 1, 2), to: next, at: 161))
        for (award, expected) in [(0, [1, 0]), (1, [1, 1])] {
            let end = try XCTUnwrap(rules.apply(.sport("finish", 0, award), to: played, at: 170))
            let projection = try XCTUnwrap(rules.project(end))
            XCTAssertEqual(projection.sport["currentSet"], .integer(2))
            XCTAssertEqual(projection.scores, expected)
            XCTAssertEqual(projection.sets, expected)
            XCTAssertEqual(RoomCardProgress.read(end)?.cardRounds?.last?.right, 4)
            XCTAssertNil(rules.apply(.sport("next_game", 0, 0), to: end, at: 180))
        }

        let finished = try XCTUnwrap(rules.apply(.sport("finish", 0, 1), to: settled, at: 160))
        XCTAssertEqual(finished["game"]?["status"], .string("FINISHED"))
        XCTAssertEqual(finished["settings"]?["finishedAt"], .number(160))
        XCTAssertEqual(RoomCardProgress.read(finished)?.cardRounds?.count, 1)
        let finishedProjection = try XCTUnwrap(rules.project(finished))
        XCTAssertTrue(finishedProjection.finished)
    }

}
